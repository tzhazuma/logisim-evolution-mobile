import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { CircFileStore, CircFileError, CircFileErrorKind } from '../core/CircFileStore';
import { CircProject } from '../core/CircProject';
import type { CircCircuit, CircComponent, CircPoint, CircWire } from '../core/CircProject';
import { CircXmlReader } from '../core/CircXmlReader';
import { CircXmlWriter } from '../core/CircXmlWriter';
import { AutoSaveSession, AUTO_SAVE_DELAY_MS } from '../store/AutoSaveSession';
import type { SaveReason } from '../store/AutoSaveSession';
import { SystemTimerScheduler } from '../store/AutoSaveController';
import { CircuitStore } from '../store/CircuitStore';
import { DEFAULT_RECENT_LIMIT, RecentProjects } from '../store/RecentProjects';
import type { RecentProject } from '../store/RecentProjects';
import {
  CIRC_DOC_COMPLETED_KEY,
  CIRC_DOC_DRAFT_KEY,
  CIRC_DOC_RECENT_ID_PREFIX,
  CIRC_DOC_RECENT_KEY,
  CIRC_DOC_RECENT_KIND,
  CIRC_DOC_SNAPSHOT_KEY,
  CircDocumentDraftCodec
} from '../store/CircDocumentDraft';
import type { CircDocumentDraft } from '../store/CircDocumentDraft';
import { CircProjectEditor } from '../core/CircProjectEditor';
import {
  readCircuitSimulationOptions,
  writeCircuitSimulationOptions
} from '../core/CircSimulationOptionsStore';
import {
  SimulationOptionsConfig,
  defaultSimulationOptions
} from '../core/SimulationOptions';
import { SimulationOptionsPanel } from './SimulationOptionsPanel';
import type { CircComponentChanges } from '../core/CircProjectEditor';
import { CircProjectMerger, exportSubcircuitProject } from '../core/CircProjectMerger';
import { PlaEditorPanel } from './PlaEditorPanel';
import { FpgaCommanderPanel } from './FpgaCommanderPanel';
import { PlaEvaluator, StandardComponents } from '../core/StandardComponents';
import type { PlaTable } from '../core/PlaTable';
import type { MergeResult } from '../core/CircProjectMerger';
import { captureInputPinStates, restoreInputPinStates } from '../core/CircPinStateRestore';
import type { PinRestoreResult, SavedPinState } from '../core/CircPinStateRestore';
import {
  CircuitMappingResult,
  MappedComponent,
  MappedWiringState,
  PinBinding,
  ProbeBinding
} from '../core/CircSimulationMapper';
import { mapExpandedProject } from '../core/ExpandedProjectMapper';
import type { Point } from '../core/Net';
import { Simulator, SimulationResult } from '../core/Simulator';
import { TimedSimulation, TimedSnapshot } from '../core/TimedSimulation';
import { Value } from '../core/Value';
import { ClockState } from '../core/WiringStateComponents';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { ChronogramPanel } from './ChronogramPanel';
import { CircPngExporter } from './CircImageExport';
import { CircPdfExporter, CircPngSharer, CircTextExporter } from './CircDocumentExport';
import { SvgCircuitExporter } from './SvgCircuitExporter';
import { TikzCircuitExporter } from './TikzCircuitExporter';
import { SIM_SPEEDS, SimulationController } from './SimulationController';
import { TruthTablePanel } from './TruthTablePanel';
import { TestVectorPanel } from './TestVectorPanel';
import { HexEditorPanel } from './HexEditorPanel';
import type { MemoryDefinition } from '../core/MemoryComponents';
import {
  CatalogEntry,
  EditBox,
  defaultComponentAttributes,
  editComponentBox,
  loadComponentCatalog,
  pointInEditBox,
  snapToGrid
} from './CircEditSupport';
import { CircCatalogPanel, CircPropertyPanel } from './CircEditPanel';
import {
  CircCircuitChoicePanel,
  describeMergeFailure,
  formatExportMessage,
  formatMergeMessage,
  mergeCircuitChoices,
  suggestCircFileName
} from './CircProjectMergeSupport';

const EXAMPLE_FILE: string = 'half-adder.circ';
const UTF8: string = 'utf-8';
const MIN_ZOOM: number = 0.3;
const MAX_ZOOM: number = 3.0;
const PIN_HIT_PAD: number = 12;
const BACKGROUND_COLOR: string = '#070d17';
const IMAGE_PADDING: number = 24;
const IMAGE_MAX_DIM: number = 4096;
const IMAGE_MAX_SCALE: number = 2;
const ACTION_EDIT: string = 'edit';
const ACTION_MERGE: string = 'merge';

interface Box {
  x: number;
  y: number;
  w: number;
  h: number;
}

interface ExportCanvas {
  offscreen: OffscreenCanvas;
  ctx: OffscreenCanvasRenderingContext2D;
  width: number;
  height: number;
}

@Component
struct CircActionButton {
  label: string = '';
  highlighted: boolean = false;
  onTap: () => void = () => {};

  build() {
    Column() {
      Text(this.label)
        .fontSize(13)
        .fontColor(this.highlighted ? '#0b1220' : '#cbd5e1')
        .fontWeight(this.highlighted ? 700 : 400)
        .textAlign(TextAlign.Center)
        .maxLines(1)
        .width('100%')
        .padding({ top: 9, bottom: 9 })
        .backgroundColor(this.highlighted ? '#38bdf8' : '#111c2e')
        .borderRadius(9)
        .onClick(() => {
          this.onTap();
        })
    }
    .width('25%')
    .padding({ left: 3, right: 3, top: 3, bottom: 3 })
  }
}

/**
 * View and controller for one parsed .circ document mapped onto the
 * Simulator. Draws the original circuit geometry, toggles input pins on tap
 * and re-simulates after every change.
 */
@Component
export struct CircDocumentPanel {
  @State status: string = '正在加载示例电路…';
  @State outputText: string = 'S = -   C = -';
  @State simText: string = '未仿真';
  @State circuitNames: string[] = [];
  @State circuitChooser: boolean = false;
  @State analysisMode: string = '';
  @State hexChoiceIds: string[] = [];
  @State hexMemory: MemoryDefinition | null = null;
  @State plaLabels: string[] = [];
  @State plaActive: PlaEvaluator | null = null;
  private plaEvaluators: PlaEvaluator[] = [];
  private plaIndices: number[] = [];
  private plaActiveIndex: number = -1;
  @State running: boolean = false;
  @State tickCount: number = 0;
  @State elapsedMs: number = 0;
  @State speedIndex: number = 1;
  @State editMode: boolean = false;
  @State catalogOpen: boolean = false;
  @State catalogEntries: CatalogEntry[] = [];
  @State catalogError: string = '';
  @State selectedIndex: number = -1;
  @State selectedName: string = '';
  @State labelValue: string = '';
  @State facingValue: string = 'east';
  @State widthValue: string = '';
  @State inputsValue: string = '';
  @State canUndo: boolean = false;
  @State canRedo: boolean = false;
  @State mergeChooser: boolean = false;
  @State mergeCircuitNames: string[] = [];
  @State mergeSourceLabel: string = '';
  @State dirty: boolean = false;
  @State saveStateText: string = '已保存';
  @State showRecent: boolean = false;
  @State recentItems: RecentProject[] = [];
  @State optionsOpen: boolean = false;
  private optionsInitial: SimulationOptionsConfig = defaultSimulationOptions();

  onBack: () => void = () => {};
  initialProject: CircProject | null = null;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private store: CircFileStore | null = null;
  private draftStore: CircuitStore = new CircuitStore();
  private autoSession: AutoSaveSession | null = null;
  private documentSource: string = EXAMPLE_FILE;
  private lastDraftContentKey: string = '';
  private lastDraftEnvelope: string = '';
  private cleanContentKey: string = '';
  private cleanEnvelope: string = '';
  private recoveryPromptPending: boolean = false;
  private recoveryChecked: boolean = false;
  private timedSimulation: TimedSimulation | null = null;
  private controller: SimulationController = new SimulationController();
  private editor: CircProjectEditor | null = null;
  private merger: CircProjectMerger | null = null;
  private pendingMergeProject: CircProject | null = null;
  private historyActions: string[] = [];
  private redoActions: string[] = [];
  private catalogLoaded: boolean = false;
  private dragIndex: number = -1;
  private dragMoved: boolean = false;
  private dragLoc: CircPoint | null = null;
  private dragOrigX: number = 0;
  private dragOrigY: number = 0;
  private dragStartWorldX: number = 0;
  private dragStartWorldY: number = 0;

  project: CircProject | null = null;
  circuit: CircCircuit | null = null;
  mapping: CircuitMappingResult | null = null;
  simulator: Simulator | null = null;
  simulation: SimulationResult | null = null;

  private wireNetIds: number[] = [];
  private ready: boolean = false;
  private viewFitted: boolean = false;
  private busy: boolean = false;
  private exportingImage: boolean = false;
  private exportingPdf: boolean = false;
  private exportingSvg: boolean = false;
  private exportingTikz: boolean = false;
  private sharingPng: boolean = false;

  private zoom: number = 1;
  private panX: number = 0;
  private panY: number = 0;

  private downX: number = 0;
  private downY: number = 0;
  private lastX: number = 0;
  private lastY: number = 0;
  private moved: boolean = false;

  private pinching: boolean = false;
  private pinchStartDist: number = 1;
  private pinchStartZoom: number = 1;
  private pinchAnchorX: number = 0;
  private pinchAnchorY: number = 0;

  aboutToAppear(): void {
    this.loadCatalog();
    this.ensureAutoSave();
    this.loadStoredRecentItems();
    this.loadInitialDocument();
  }

  onPageHide(): void {
    this.flushDraftForLifecycle('hide');
  }

  aboutToDisappear(): void {
    this.flushDraftForLifecycle('hide');
    this.cancelEditDrag();
    this.stopAuto();
    this.controller.bind(null, 1);
    this.analysisMode = '';
  }

  private async loadInitialDocument(): Promise<void> {
    if (this.initialProject !== null) {
      this.setProject(this.initialProject);
    } else {
      await this.loadExample();
    }
    this.checkRecoveryIfNeeded();
  }

  private ensureAutoSave(): boolean {
    if (this.autoSession !== null) {
      return true;
    }
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      this.draftStore.open(context);
    } catch (err) {
      return false;
    }
    if (!this.draftStore.isOpen()) {
      return false;
    }
    const session: AutoSaveSession = new AutoSaveSession(
      this.draftStore,
      new SystemTimerScheduler(),
      AUTO_SAVE_DELAY_MS,
      DEFAULT_RECENT_LIMIT,
      {
        projectKey: CIRC_DOC_DRAFT_KEY,
        snapshotKey: CIRC_DOC_SNAPSHOT_KEY,
        completedKey: CIRC_DOC_COMPLETED_KEY,
        recentKey: CIRC_DOC_RECENT_KEY,
        recentKind: CIRC_DOC_RECENT_KIND,
        recentIdPrefix: CIRC_DOC_RECENT_ID_PREFIX
      }
    );
    session.onStateChanged = (dirty: boolean, stateText: string): void => {
      this.dirty = dirty;
      this.saveStateText = stateText;
    };
    session.onRecentChanged = (items: RecentProject[]): void => {
      this.recentItems = items;
    };
    session.onSaved = (reason: SaveReason, name: string, json: string): void => {
      this.cleanEnvelope = json;
      this.cleanContentKey = this.lastDraftContentKey;
      if (reason === 'auto' && !this.status.startsWith('仿真失败') &&
        !this.status.startsWith('仿真振荡')) {
        this.status = '已自动保存草稿：' + name;
      }
    };
    this.autoSession = session;
    return true;
  }

  private loadStoredRecentItems(): void {
    const session: AutoSaveSession | null = this.autoSession;
    if (session !== null) {
      this.recentItems = session.loadStoredRecent();
    }
  }

  private serializeCurrentXml(): string {
    const project: CircProject | null = this.project;
    if (project === null) {
      return '';
    }
    try {
      return CircXmlWriter.write(project);
    } catch (err) {
      return '';
    }
  }

  /** Feeds the current project into the debounced auto-save session. */
  private submitDraft(): void {
    const session: AutoSaveSession | null = this.autoSession;
    const project: CircProject | null = this.project;
    if (session === null || project === null) {
      return;
    }
    const xml: string = this.serializeCurrentXml();
    if (xml.length === 0) {
      return;
    }
    const name: string = this.currentCircuitName();
    const source: string = this.documentSource;
    const contentKey: string = CircDocumentDraftCodec.contentKey(xml, name, source);
    if (contentKey === this.lastDraftContentKey) {
      return;
    }
    let envelope: string = '';
    if (contentKey === this.cleanContentKey && this.cleanEnvelope.length > 0) {
      envelope = this.cleanEnvelope;
    } else {
      envelope = CircDocumentDraftCodec.encode(xml, name, Date.now(), source);
    }
    this.lastDraftContentKey = contentKey;
    this.lastDraftEnvelope = envelope;
    session.noteModel(envelope, name);
  }

  /** Sets a clean baseline for a freshly loaded/selected document. */
  private resetDraftBaseline(): void {
    const session: AutoSaveSession | null = this.autoSession;
    const project: CircProject | null = this.project;
    if (session === null || project === null) {
      return;
    }
    const xml: string = this.serializeCurrentXml();
    if (xml.length === 0) {
      return;
    }
    const name: string = this.currentCircuitName();
    const source: string = this.documentSource;
    const contentKey: string = CircDocumentDraftCodec.contentKey(xml, name, source);
    const envelope: string = CircDocumentDraftCodec.encode(xml, name, Date.now(), source);
    this.lastDraftContentKey = contentKey;
    this.lastDraftEnvelope = envelope;
    this.cleanContentKey = contentKey;
    this.cleanEnvelope = envelope;
    session.initialize(envelope, name);
  }

  private flushDraftForLifecycle(reason: SaveReason): void {
    if (this.recoveryPromptPending) {
      return;
    }
    const session: AutoSaveSession | null = this.autoSession;
    if (session === null || this.project === null) {
      return;
    }
    this.submitDraft();
    session.flushNow(reason);
  }

  /** Explicit export success or normal workspace completion. */
  private completeWorkspace(recordRecent: boolean): void {
    const session: AutoSaveSession | null = this.autoSession;
    if (session === null) {
      return;
    }
    if (this.project !== null) {
      this.submitDraft();
    }
    session.completeAndClearDraft(recordRecent);
    this.cleanContentKey = this.lastDraftContentKey;
    this.cleanEnvelope = this.lastDraftEnvelope;
  }

  private finishWorkspace(): void {
    this.showRecent = false;
    this.completeWorkspace(true);
  }

  private recordCurrentAsRecent(): void {
    const session: AutoSaveSession | null = this.autoSession;
    if (session === null || this.project === null || this.lastDraftEnvelope.length === 0) {
      return;
    }
    session.adoptProject(this.lastDraftEnvelope, this.currentCircuitName(), true, 'recent');
  }

  private checkRecoveryIfNeeded(): void {
    if (this.recoveryChecked) {
      return;
    }
    this.recoveryChecked = true;
    const session: AutoSaveSession | null = this.autoSession;
    if (session === null) {
      return;
    }
    if (!session.hasPendingRecovery()) {
      if (session.hasCorruptRecovery()) {
        this.ignoreRecoveryDraft('已忽略损坏的未完成草稿');
      }
      return;
    }
    const snapshot = session.pendingRecovery();
    if (snapshot === null) {
      return;
    }
    const draft: CircDocumentDraft | null = CircDocumentDraftCodec.decode(snapshot.json);
    const project: CircProject | null = draft !== null ?
      CircDocumentDraftCodec.decodeProject(snapshot.json) : null;
    if (draft === null || project === null) {
      this.ignoreRecoveryDraft('已忽略损坏的未完成草稿');
      return;
    }
    const restoredDraft: CircDocumentDraft = draft;
    const restoredProject: CircProject = project;
    const circuitText: string = restoredDraft.circuitName.length > 0 ?
      restoredDraft.circuitName : restoredProject.mainName;
    const timeValue: number = snapshot.savedAt > 0 ? snapshot.savedAt : restoredDraft.savedAt;
    const timeText: string = this.formatRecentTime(timeValue);
    const sourceText: string = restoredDraft.sourceTemplate.length > 0 ?
      restoredDraft.sourceTemplate : '未知来源';
    this.recoveryPromptPending = true;
    setTimeout((): void => {
      AlertDialog.show({
        title: '恢复未完成的草稿',
        message: '上次编辑未正常结束，发现「' + circuitText + '」的草稿（' + timeText +
          '，来源 ' + sourceText + '）。是否恢复？',
        primaryButton: {
          value: '丢弃',
          fontColor: '#ef4444',
          action: (): void => {
            this.discardRecoveryDraft();
          }
        },
        secondaryButton: {
          value: '恢复',
          action: (): void => {
            this.restoreRecoveryDraft();
          }
        }
      });
    }, 0);
  }

  private ignoreRecoveryDraft(message: string): void {
    const session: AutoSaveSession | null = this.autoSession;
    if (session !== null) {
      session.discardRecovery();
      session.completeAndClearDraft(false);
    }
    this.status = message;
    if (this.project !== null) {
      this.redraw();
    }
  }

  private restoreRecoveryDraft(): void {
    this.recoveryPromptPending = false;
    const session: AutoSaveSession | null = this.autoSession;
    if (session === null) {
      return;
    }
    const snapshot = session.pendingRecovery();
    if (snapshot === null) {
      this.status = '没有可恢复的草稿';
      return;
    }
    const draft: CircDocumentDraft | null = CircDocumentDraftCodec.decode(snapshot.json);
    if (draft === null) {
      this.ignoreRecoveryDraft('草稿已损坏，已忽略');
      return;
    }
    let project: CircProject | null = CircDocumentDraftCodec.decodeProject(snapshot.json);
    if (project === null) {
      this.ignoreRecoveryDraft('草稿已损坏，已忽略');
      return;
    }
    const restoredProject: CircProject = project;
    this.documentSource = draft.sourceTemplate.length > 0 ?
      draft.sourceTemplate : 'recovered.circ';
    this.applyProject(restoredProject, draft.circuitName, '已恢复未完成草稿', false);
    this.submitDraft();
    const circuitText: string = draft.circuitName.length > 0 ?
      draft.circuitName : restoredProject.mainName;
    this.status = '已恢复草稿：' + circuitText + '（尚未导出）';
    this.redraw();
  }

  private discardRecoveryDraft(): void {
    this.recoveryPromptPending = false;
    const session: AutoSaveSession | null = this.autoSession;
    if (session !== null) {
      session.completeAndClearDraft(false);
    }
    this.cleanContentKey = this.lastDraftContentKey;
    this.cleanEnvelope = this.lastDraftEnvelope;
    this.status = '已丢弃未完成草稿，保留当前文档';
    if (this.project !== null) {
      this.redraw();
    }
  }

  private toggleRecent(): void {
    this.showRecent = !this.showRecent;
    if (this.showRecent) {
      this.circuitChooser = false;
      this.mergeChooser = false;
      this.catalogOpen = false;
      this.optionsOpen = false;
    }
    this.redraw();
  }

  private deleteRecent(id: string): void {
    const session: AutoSaveSession | null = this.autoSession;
    if (session === null) {
      return;
    }
    if (session.removeRecent(id)) {
      this.recentItems = session.recentList();
      this.status = '已移除最近文档';
    }
    this.redraw();
  }

  private openRecent(id: string): void {
    const session: AutoSaveSession | null = this.autoSession;
    if (session === null) {
      return;
    }
    const item: RecentProject | null = session.findRecent(id);
    if (item === null) {
      this.recentItems = session.recentList();
      this.status = '最近文档不存在';
      return;
    }
    const draft: CircDocumentDraft | null = CircDocumentDraftCodec.decode(item.payload);
    const project: CircProject | null = draft !== null ?
      CircDocumentDraftCodec.decodeProject(item.payload) : null;
    if (draft === null || project === null) {
      session.removeRecent(id);
      this.recentItems = session.recentList();
      this.status = '最近文档已损坏，已从列表移除';
      this.redraw();
      return;
    }
    const openedProject: CircProject = project;
    if (session.isDirty()) {
      this.flushDraftForLifecycle('switch');
    }
    this.showRecent = false;
    this.documentSource = draft.sourceTemplate.length > 0 ?
      draft.sourceTemplate : 'recent.circ';
    this.applyProject(openedProject, draft.circuitName, '已打开最近文档');
    this.recordCurrentAsRecent();
    const circuitText: string = draft.circuitName.length > 0 ?
      draft.circuitName : openedProject.mainName;
    this.status = '已打开最近文档：' + circuitText;
    this.redraw();
  }

  private pad2(value: number): string {
    return value < 10 ? '0' + value : '' + value;
  }

  private formatRecentTime(timestamp: number): string {
    if (timestamp <= 0) {
      return '未知时间';
    }
    const date: Date = new Date(timestamp);
    if (Number.isNaN(date.getTime())) {
      return '未知时间';
    }
    return date.getFullYear() + '-' + this.pad2(date.getMonth() + 1) + '-' +
      this.pad2(date.getDate()) + ' ' + this.pad2(date.getHours()) + ':' +
      this.pad2(date.getMinutes());
  }

  private recentSubtitle(item: RecentProject): string {
    const time: string = this.formatRecentTime(item.updatedAt);
    if (RecentProjects.isUnusable(item)) {
      return time + ' · 内容缺失';
    }
    const draft: CircDocumentDraft | null = CircDocumentDraftCodec.decode(item.payload);
    if (draft === null) {
      return time + ' · 已损坏';
    }
    const source: string = draft.sourceTemplate.length > 0 ?
      draft.sourceTemplate : '未知来源';
    return time + ' · ' + source + ' · ' + draft.circuitName;
  }

  private async loadCatalog(): Promise<void> {
    if (this.catalogLoaded) {
      return;
    }
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const entries: CatalogEntry[] = await loadComponentCatalog(context);
      this.catalogEntries = entries;
      this.catalogLoaded = true;
      this.catalogError = '';
    } catch (err) {
      this.catalogError = '器件目录加载失败：' + CircDocumentPanel.describe(err);
      this.status = this.catalogError;
    }
  }

  private currentCircuitName(): string {
    const circuit: CircCircuit | null = this.circuit;
    return circuit !== null ? circuit.name : '';
  }

  private openSimulationOptions(): void {
    if (this.project === null || this.circuit === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    this.stopAuto();
    this.cancelEditDrag();
    this.circuitChooser = false;
    this.mergeChooser = false;
    this.catalogOpen = false;
    this.showRecent = false;
    this.optionsInitial = readCircuitSimulationOptions(this.project, this.currentCircuitName());
    this.optionsOpen = true;
    this.redraw();
  }

  private closeSimulationOptions(): void {
    this.optionsOpen = false;
    this.redraw();
  }

  private applySimulationOptions(config: SimulationOptionsConfig): void {
    const project: CircProject | null = this.project;
    if (project === null || this.circuit === null) {
      this.optionsOpen = false;
      this.status = '没有可用的电路工程';
      return;
    }
    const name: string = this.currentCircuitName();
    let changed: boolean = false;
    try {
      changed = writeCircuitSimulationOptions(project, name, config);
    } catch (err) {
      this.status = '仿真选项无效：' + CircDocumentPanel.describe(err);
      return;
    }
    this.optionsOpen = false;
    if (changed) {
      this.rebuildAfterEdit('已更新仿真选项');
    } else {
      this.status = '仿真选项没有变化';
      this.redraw();
    }
  }

  private openAnalysis(mode: string): void {
    if (this.project === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    this.stopAuto();
    this.cancelEditDrag();
    this.circuitChooser = false;
    this.optionsOpen = false;
    this.analysisMode = mode;
  }

  private openHexEditor(): void {
    const mapping: CircuitMappingResult | null = this.mapping;
    if (this.project === null || mapping === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    this.hexChoiceIds = [];
    this.hexMemory = null;
    for (let i: number = 0; i < mapping.memories.length; i++) {
      if (mapping.memories[i].definition.supportsContents()) {
        this.hexChoiceIds.push(mapping.memories[i].componentId);
      }
    }
    if (this.hexChoiceIds.length === 0) {
      this.status = '当前电路没有可编辑的 RAM 或 ROM';
      return;
    }
    if (this.hexChoiceIds.length === 1) {
      this.selectHexMemory(this.hexChoiceIds[0]);
    }
    this.openAnalysis('hex');
  }

  private selectHexMemory(id: string): void {
    const mapping: CircuitMappingResult | null = this.mapping;
    const memory = mapping === null ? null : mapping.memoryById(id);
    if (memory !== null && memory.definition.supportsContents()) {
      this.hexMemory = memory.definition;
    }
  }

  private openPlaEditor(): void {
    const mapping: CircuitMappingResult | null = this.mapping;
    const circuit: CircCircuit | null = this.circuit;
    if (this.project === null || mapping === null || circuit === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    this.plaEvaluators = [];
    this.plaIndices = [];
    this.plaLabels = [];
    this.plaActive = null;
    this.plaActiveIndex = -1;
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      if (component.name !== 'PLA') {
        continue;
      }
      const mapped: MappedComponent | null = mapping.component('c' + i);
      if (mapped === null) {
        continue;
      }
      const state: PlaEvaluator | null = StandardComponents.plaStateFor(mapped.node);
      if (state === null) {
        continue;
      }
      const labelAttr: string | undefined = component.attributes['label'];
      const label: string = labelAttr !== undefined && labelAttr.length > 0 ?
        labelAttr : ('PLA #' + i);
      this.plaEvaluators.push(state);
      this.plaIndices.push(i);
      this.plaLabels.push(label);
    }
    if (this.plaEvaluators.length === 0) {
      this.status = '当前电路没有可编辑的标准 PLA 器件';
      return;
    }
    if (this.plaEvaluators.length === 1) {
      this.plaActive = this.plaEvaluators[0];
      this.plaActiveIndex = 0;
    }
    this.openAnalysis('pla');
  }

  private selectPla(choice: number): void {
    if (choice < 0 || choice >= this.plaEvaluators.length) {
      return;
    }
    this.plaActive = this.plaEvaluators[choice];
    this.plaActiveIndex = choice;
  }

  private finishPlaEditor(): void {
    const state: PlaEvaluator | null = this.plaActive;
    const editor: CircProjectEditor | null = this.editor;
    if (state === null || editor === null || this.plaActiveIndex < 0 ||
      this.plaActiveIndex >= this.plaIndices.length) {
      this.analysisMode = '';
      this.plaActive = null;
      return;
    }
    const index: number = this.plaIndices[this.plaActiveIndex];
    const updates: Record<string, string> = {};
    let changed: boolean = false;
    try {
      state.getTable().writeToAttributes(updates);
      changed = editor.updateComponentAttributes(index, updates);
    } catch (err) {
      this.status = 'PLA 更新失败：' + CircDocumentPanel.describe(err);
      changed = false;
    }
    this.analysisMode = '';
    this.plaActive = null;
    this.plaEvaluators = [];
    this.plaIndices = [];
    this.plaLabels = [];
    this.plaActiveIndex = -1;
    if (changed) {
      this.rebuildAfterEdit('已更新 PLA 表格');
    } else {
      this.status = 'PLA 表格没有变化';
      this.redraw();
    }
  }

  /** Loads the bundled rawfile example, parses it, maps it and simulates. */
  async loadExample(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.stopAuto();
    this.busy = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const raw: Uint8Array = await context.resourceManager.getRawFileContent(EXAMPLE_FILE);
      const decoder: util.TextDecoder = util.TextDecoder.create(UTF8);
      const text: string = decoder.decodeToString(raw);
      const project: CircProject = CircXmlReader.read(text);
      this.documentSource = EXAMPLE_FILE;
      this.applyProject(project, project.mainName, '已加载示例 ' + EXAMPLE_FILE);
    } catch (err) {
      this.status = '加载示例失败：' + CircDocumentPanel.describe(err);
      this.outputText = 'S = -   C = -';
      this.simText = '加载失败';
    } finally {
      this.busy = false;
    }
    this.redraw();
  }

  /** Parses .circ text and replaces the current document. */
  loadText(text: string, sourceLabel: string = ''): void {
    this.stopAuto();
    if (this.autoSession !== null && this.autoSession.isDirty()) {
      this.flushDraftForLifecycle('switch');
    }
    try {
      const project: CircProject = CircXmlReader.read(text);
      this.documentSource = sourceLabel.length > 0 ? sourceLabel : 'loaded.circ';
      this.applyProject(project, project.mainName,
        sourceLabel.length > 0 ? '已读取 ' + sourceLabel : '已读取 .circ 文档');
    } catch (err) {
      this.status = '解析失败：' + CircDocumentPanel.describe(err);
    }
    this.redraw();
  }

  /** Replaces the current document with an already parsed project. */
  setProject(project: CircProject, circuitName: string = ''): void {
    this.stopAuto();
    if (this.autoSession !== null && this.autoSession.isDirty()) {
      this.flushDraftForLifecycle('switch');
    }
    this.documentSource = 'initial-project';
    this.applyProject(project, circuitName, '已读取 .circ 文档');
    this.redraw();
  }

  /** Switches to another circuit in the current project. */
  selectCircuit(name: string): void {
    if (this.project !== null && this.project.circuit(name) !== null) {
      if (this.autoSession !== null && this.autoSession.isDirty()) {
        this.flushDraftForLifecycle('switch');
      }
      this.applyProject(this.project, name, '已切换电路');
      this.redraw();
    }
  }

  /* ---------------------------------------------------------------- */
  /* Structure editing                                                */
  /* ---------------------------------------------------------------- */

  private syncHistoryState(): void {
    this.canUndo = this.historyActions.length > 0;
    this.canRedo = this.redoActions.length > 0;
  }

  private recordEditAction(): void {
    this.historyActions.push(ACTION_EDIT);
    this.redoActions.length = 0;
    this.syncHistoryState();
  }

  private clearSelection(): void {
    this.selectedIndex = -1;
    this.selectedName = '';
    this.labelValue = '';
    this.facingValue = 'east';
    this.widthValue = '';
    this.inputsValue = '';
  }

  private cancelEditDrag(): void {
    this.dragIndex = -1;
    this.dragMoved = false;
    this.dragLoc = null;
  }

  private refreshSelectionFields(): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || this.selectedIndex < 0 ||
      this.selectedIndex >= circuit.components.length) {
      this.clearSelection();
      return;
    }
    const component: CircComponent = circuit.components[this.selectedIndex];
    this.selectedName = component.name;
    this.labelValue = CircDocumentPanel.attr(component, 'label', '');
    this.facingValue = CircDocumentPanel.attr(component, 'facing', 'east');
    this.widthValue = CircDocumentPanel.attr(component, 'width', '');
    this.inputsValue = CircDocumentPanel.attr(component, 'inputs', '');
  }

  private selectComponent(index: number): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      this.clearSelection();
      return;
    }
    this.selectedIndex = index;
    this.refreshSelectionFields();
  }

  toggleEditMode(): void {
    if (!this.editMode && this.editor === null) {
      this.status = '没有可编辑的电路';
      return;
    }
    this.editMode = !this.editMode;
    this.optionsOpen = false;
    this.cancelEditDrag();
    if (!this.editMode) {
      this.catalogOpen = false;
      this.clearSelection();
    } else {
      this.stopAuto();
    }
    this.redraw();
  }

  async toggleCatalog(): Promise<void> {
    if (!this.editMode) {
      this.status = '请先进入编辑模式';
      return;
    }
    if (!this.catalogOpen && !this.catalogLoaded) {
      await this.loadCatalog();
    }
    if (!this.catalogOpen && !this.catalogLoaded) {
      this.status = this.catalogError.length > 0 ? this.catalogError : '器件目录尚未就绪';
      return;
    }
    this.catalogOpen = !this.catalogOpen;
    this.cancelEditDrag();
    this.redraw();
  }

  private hitComponent(point: CircPoint): number {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return -1;
    }
    for (let i: number = circuit.components.length - 1; i >= 0; i--) {
      const component: CircComponent = circuit.components[i];
      const box: EditBox = editComponentBox(component, component.loc);
      if (pointInEditBox(point, box)) {
        return i;
      }
    }
    return -1;
  }

  private beginEditTouch(sx: number, sy: number): void {
    this.cancelEditDrag();
    const point: CircPoint = this.toWorld(sx, sy);
    const hit: number = this.hitComponent(point);
    if (hit < 0) {
      return;
    }
    this.selectComponent(hit);
    const circuit: CircCircuit | null = this.circuit;
    if (circuit !== null && hit < circuit.components.length) {
      const component: CircComponent = circuit.components[hit];
      this.dragIndex = hit;
      this.dragMoved = false;
      this.dragLoc = null;
      this.dragOrigX = component.loc.x;
      this.dragOrigY = component.loc.y;
      this.dragStartWorldX = point.x;
      this.dragStartWorldY = point.y;
    }
    this.redraw();
  }

  private updateEditDrag(sx: number, sy: number): void {
    if (this.dragIndex < 0) {
      return;
    }
    const point: CircPoint = this.toWorld(sx, sy);
    const nx: number = snapToGrid(this.dragOrigX + (point.x - this.dragStartWorldX));
    const ny: number = snapToGrid(this.dragOrigY + (point.y - this.dragStartWorldY));
    this.dragMoved = nx !== this.dragOrigX || ny !== this.dragOrigY;
    if (this.dragLoc === null || this.dragLoc.x !== nx || this.dragLoc.y !== ny) {
      this.dragLoc = { x: nx, y: ny };
      this.redraw();
    }
  }

  private finishEditDrag(): void {
    const index: number = this.dragIndex;
    const moved: boolean = this.dragMoved;
    const loc: CircPoint | null = this.dragLoc;
    const editor: CircProjectEditor | null = this.editor;
    this.cancelEditDrag();
    if (!moved || loc === null || index < 0 || editor === null) {
      this.redraw();
      return;
    }
    try {
      if (editor.moveComponent(index, loc.x, loc.y)) {
        this.recordEditAction();
        this.rebuildAfterEdit('已移动组件 #' + index);
      } else {
        this.redraw();
      }
    } catch (err) {
      this.status = '移动失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private handleEditTap(sx: number, sy: number): void {
    const point: CircPoint = this.toWorld(sx, sy);
    const hit: number = this.hitComponent(point);
    if (hit >= 0) {
      this.selectComponent(hit);
    } else {
      this.clearSelection();
    }
    this.redraw();
  }

  private applyComponentEdits(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null || this.selectedIndex < 0) {
      this.status = '请先选择一个组件';
      return;
    }
    const changes: CircComponentChanges = {
      label: this.labelValue,
      facing: this.facingValue
    };
    if (this.widthValue.trim().length > 0) {
      changes.width = this.widthValue;
    }
    if (this.inputsValue.trim().length > 0) {
      changes.inputs = this.inputsValue;
    }
    try {
      if (editor.updateComponent(this.selectedIndex, changes)) {
        this.recordEditAction();
        this.rebuildAfterEdit('已更新组件 #' + this.selectedIndex + ' 属性');
      } else {
        this.status = '属性没有变化';
      }
    } catch (err) {
      this.status = '属性无效：' + CircDocumentPanel.describe(err);
    }
  }

  private rotateSelected(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null || this.selectedIndex < 0) {
      this.status = '请先选择一个组件';
      return;
    }
    try {
      if (editor.rotateComponent(this.selectedIndex)) {
        this.recordEditAction();
        this.rebuildAfterEdit('已旋转组件 #' + this.selectedIndex);
      }
    } catch (err) {
      this.status = '旋转失败：' + CircDocumentPanel.describe(err);
    }
  }

  private deleteSelected(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null || this.selectedIndex < 0) {
      this.status = '请先选择一个组件';
      return;
    }
    const removed: number = this.selectedIndex;
    try {
      if (editor.deleteComponent(removed)) {
        this.recordEditAction();
        this.clearSelection();
        this.rebuildAfterEdit('已删除组件 #' + removed);
      }
    } catch (err) {
      this.status = '删除失败：' + CircDocumentPanel.describe(err);
    }
  }

  private undoEdit(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null || this.historyActions.length === 0) {
      this.status = '没有可撤销的编辑';
      return;
    }
    const action: string = this.historyActions[this.historyActions.length - 1];
    try {
      if (action === ACTION_MERGE) {
        const merger: CircProjectMerger | null = this.merger;
        if (merger === null || !merger.undo()) {
          this.status = '没有可撤销的编辑';
          return;
        }
        this.historyActions.pop();
        this.redoActions.push(ACTION_MERGE);
        this.rebuildAfterEdit('已撤销合并');
        return;
      }
      if (editor.undo()) {
        this.historyActions.pop();
        this.redoActions.push(ACTION_EDIT);
        this.rebuildAfterEdit('已撤销');
      } else {
        this.status = '没有可撤销的编辑';
      }
    } catch (err) {
      this.status = '撤销失败：' + CircDocumentPanel.describe(err);
    }
  }

  private redoEdit(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null || this.redoActions.length === 0) {
      this.status = '没有可重做的编辑';
      return;
    }
    const action: string = this.redoActions[this.redoActions.length - 1];
    try {
      if (action === ACTION_MERGE) {
        const merger: CircProjectMerger | null = this.merger;
        if (merger === null || !merger.redo()) {
          this.status = '没有可重做的编辑';
          return;
        }
        this.redoActions.pop();
        this.historyActions.push(ACTION_MERGE);
        this.rebuildAfterEdit('已重做合并');
        return;
      }
      if (editor.redo()) {
        this.redoActions.pop();
        this.historyActions.push(ACTION_EDIT);
        this.rebuildAfterEdit('已重做');
      } else {
        this.status = '没有可重做的编辑';
      }
    } catch (err) {
      this.status = '重做失败：' + CircDocumentPanel.describe(err);
    }
  }

  private placeCatalogEntry(entry: CatalogEntry): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先加载并进入编辑模式';
      return;
    }
    try {
      const libName: string = editor.resolveLibraryName(entry.library);
      let worldX: number = 200;
      let worldY: number = 200;
      if (this.ready && this.canvasCtx.width > 0 && this.canvasCtx.height > 0) {
        const center: CircPoint = this.toWorld(this.canvasCtx.width / 2, this.canvasCtx.height / 2);
        worldX = center.x;
        worldY = center.y;
      }
      const loc: CircPoint = { x: snapToGrid(worldX), y: snapToGrid(worldY) };
      const attributes: Record<string, string> =
        defaultComponentAttributes(circuit, entry.componentName);
      const index: number = editor.addComponent(libName, entry.componentName, loc, attributes);
      this.recordEditAction();
      this.catalogOpen = false;
      this.selectComponent(index);
      this.rebuildAfterEdit('已放置 ' + entry.componentName + ' #' + index);
    } catch (err) {
      this.status = '放置失败：' + CircDocumentPanel.describe(err);
    }
  }

  /**
   * Rebuilds mapping + TimedSimulation for the edited circuit, restores input
   * Pin states by original id (label fallback) and reports any failure.
   */
  private rebuildAfterEdit(message: string): void {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    const oldMapping: CircuitMappingResult | null = this.mapping;
    const savedPins: SavedPinState[] = oldMapping !== null ?
      captureInputPinStates(oldMapping) : [];
    const previousTicks: number = this.tickCount;
    const previousMillis: number = this.elapsedMs;
    const name: string = this.currentCircuitName();
    this.stopAuto();
    this.controller.bind(null, 1);
    this.cancelEditDrag();
    const circuit: CircCircuit | null = project.circuit(name);
    if (circuit === null) {
      this.status = '编辑后找不到当前电路';
      this.redraw();
      return;
    }
    this.circuit = circuit;
    this.circuitNames = project.circuitNames();
    let failureText: string = '';
    try {
      const mapping: CircuitMappingResult = mapExpandedProject(project, name);
      const restore: PinRestoreResult = restoreInputPinStates(mapping, savedPins);
      if (restore.failures.length > 0) {
        failureText = restore.failures.join('、');
      }
      const simOptions: SimulationOptionsConfig =
        readCircuitSimulationOptions(project, name);
      const simulator: Simulator = new Simulator(mapping.nets, mapping.nodes(), simOptions);
      const timed: TimedSimulation = new TimedSimulation(mapping, simOptions);
      timed.setTime(previousTicks, previousMillis);
      this.mapping = mapping;
      this.simulator = simulator;
      this.timedSimulation = timed;
      this.controller.bind(timed, CircDocumentPanel.clockHalfStepTicks(mapping));
      this.computeWireNets();
      this.simulation = null;
      this.runSimulation();
      this.tickCount = timed.ticks();
      this.elapsedMs = timed.millis();
      const suffix: string = failureText.length > 0 ?
        '；Pin 状态未恢复：' + failureText : '';
      if (this.status.startsWith('仿真失败') || this.status.startsWith('仿真振荡') ||
        this.simText.startsWith('振荡') || this.simText === '仿真错误') {
        this.status = this.status + '；' + message + suffix;
      } else {
        this.status = message + suffix;
      }
    } catch (err) {
      this.timedSimulation = null;
      this.simulation = null;
      this.controller.bind(null, 1);
      this.status = '编辑后映射失败：' + CircDocumentPanel.describe(err) + '（可撤销）';
      this.simText = '映射失败';
      this.outputText = 'S = -   C = -';
    }
    this.refreshSelectionFields();
    this.syncHistoryState();
    this.submitDraft();
    this.redraw();
  }

  /** Opens a .circ document through CircFileStore's system picker. */
  async openFile(): Promise<void> {
    this.stopAuto();
    const store: CircFileStore | null = this.ensureStore();
    if (store === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    try {
      const uri: string | null = await store.pickReadUri();
      if (uri === null) {
        this.status = '已取消打开';
        return;
      }
      const project: CircProject = await store.readProject(uri);
      if (this.autoSession !== null && this.autoSession.isDirty()) {
        this.flushDraftForLifecycle('switch');
      }
      this.documentSource = CircDocumentDraftCodec.sourceLabel(uri, 'opened.circ');
      this.applyProject(project, project.mainName, '已打开文档');
      this.recordCurrentAsRecent();
    } catch (err) {
      if (err instanceof CircFileError && err.kind === CircFileErrorKind.Cancelled) {
        this.status = '已取消打开';
      } else {
        this.status = '打开失败：' + CircDocumentPanel.describe(err);
      }
    }
    this.redraw();
  }

  /** Exports the current project through CircFileStore's save picker. */
  async exportFile(): Promise<void> {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const store: CircFileStore | null = this.ensureStore();
    if (store === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    try {
      const suggested: string = this.circuit !== null && this.circuit.name.length > 0 ?
        this.circuit.name : 'circuit';
      const uri: string | null = await store.pickAndWriteProject(project, suggested);
      if (uri === null) {
        this.status = '已取消导出';
        return;
      }
      this.completeWorkspace(true);
      this.status = '已导出 .circ 文档';
    } catch (err) {
      if (err instanceof CircFileError && err.kind === CircFileErrorKind.Cancelled) {
        this.status = '已取消导出';
      } else {
        this.status = '导出失败：' + CircDocumentPanel.describe(err);
      }
    }
  }

  /** Picks another .circ and opens the source-circuit chooser for merging. */
  async startMerge(): Promise<void> {
    if (this.project === null || this.editor === null) {
      this.status = '没有可合并的当前电路工程';
      return;
    }
    const store: CircFileStore | null = this.ensureStore();
    if (store === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.stopAuto();
    try {
      const sourceProject: CircProject | null = await store.pickAndReadProject();
      if (sourceProject === null) {
        this.status = '已取消合并';
        return;
      }
      const choices: string[] = mergeCircuitChoices(sourceProject);
      if (choices.length === 0) {
        this.status = '合并失败：所选 .circ 不包含任何电路';
        this.redraw();
        return;
      }
      this.pendingMergeProject = sourceProject;
      this.mergeCircuitNames = choices;
      this.mergeSourceLabel = sourceProject.source.length > 0 ?
        sourceProject.source + ' · 选择一个电路及依赖合并到当前工程' :
        '选择一个电路及依赖合并到当前工程';
      this.mergeChooser = true;
      this.circuitChooser = false;
      this.catalogOpen = false;
      this.status = '请选择要合并的电路';
    } catch (err) {
      if (err instanceof CircFileError && err.kind === CircFileErrorKind.Cancelled) {
        this.status = '已取消合并';
      } else {
        this.status = '合并失败：' + describeMergeFailure(err);
      }
    }
    this.redraw();
  }

  private cancelMerge(): void {
    this.pendingMergeProject = null;
    this.mergeCircuitNames = [];
    this.mergeSourceLabel = '';
    this.mergeChooser = false;
    this.status = '已取消合并';
    this.redraw();
  }

  private confirmMerge(circuitName: string): void {
    const sourceProject: CircProject | null = this.pendingMergeProject;
    const project: CircProject | null = this.project;
    this.pendingMergeProject = null;
    this.mergeCircuitNames = [];
    this.mergeSourceLabel = '';
    this.mergeChooser = false;
    if (sourceProject === null || project === null || this.editor === null) {
      this.status = '合并失败：当前工程已不可用';
      this.redraw();
      return;
    }
    if (this.merger === null) {
      this.merger = new CircProjectMerger(project);
    }
    try {
      const result: MergeResult = this.merger.merge(sourceProject, circuitName);
      this.historyActions.push(ACTION_MERGE);
      this.redoActions.length = 0;
      this.stopAuto();
      this.rebuildAfterEdit(formatMergeMessage(result));
    } catch (err) {
      this.status = '合并失败：' + describeMergeFailure(err);
      this.redraw();
    }
  }

  /** Exports the current circuit plus its recursive dependencies as one .circ. */
  async exportSubcircuitFile(): Promise<void> {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const store: CircFileStore | null = this.ensureStore();
    if (store === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    try {
      const circuitName: string = this.circuit !== null ? this.circuit.name : '';
      const exported: CircProject = exportSubcircuitProject(project, circuitName);
      const rootName: string = exported.mainName;
      const uri: string | null = await store.pickAndWriteProject(exported,
        suggestCircFileName(rootName));
      if (uri === null) {
        this.status = '已取消导出子电路';
        return;
      }
      this.completeWorkspace(true);
      this.status = formatExportMessage(exported, rootName);
    } catch (err) {
      if (err instanceof CircFileError && err.kind === CircFileErrorKind.Cancelled) {
        this.status = '已取消导出子电路';
      } else {
        this.status = '导出子电路失败：' + describeMergeFailure(err);
      }
    }
  }

  /**
   * Renders the circuit into an offscreen canvas, sized to the whole drawing
   * and capped at IMAGE_MAX_DIM pixels on its longest side.
   */
  private buildExportCanvas(circuit: CircCircuit): ExportCanvas {
    const bounds: Box = this.circuitBounds(circuit);
    const contentW: number = bounds.w + IMAGE_PADDING * 2;
    const contentH: number = bounds.h + IMAGE_PADDING * 2;
    const fitScale: number = IMAGE_MAX_DIM / Math.max(contentW, contentH);
    const scale: number = Math.max(0.1, Math.min(IMAGE_MAX_SCALE, fitScale));
    const pxW: number = Math.max(1, Math.ceil(contentW * scale));
    const pxH: number = Math.max(1, Math.ceil(contentH * scale));
    const offscreen: OffscreenCanvas = new OffscreenCanvas(pxW, pxH, LengthMetricsUnit.PX);
    const ctx: OffscreenCanvasRenderingContext2D | undefined = offscreen.getContext('2d',
      new RenderingContextSettings(true));
    if (ctx === undefined) {
      throw new Error('无法创建离屏画布');
    }
    ctx.fillStyle = BACKGROUND_COLOR;
    ctx.fillRect(0, 0, pxW, pxH);
    ctx.save();
    ctx.scale(scale, scale);
    ctx.translate(IMAGE_PADDING - bounds.x, IMAGE_PADDING - bounds.y);
    this.drawWires(ctx, circuit);
    this.drawComponents(ctx, circuit);
    ctx.restore();
    return { offscreen: offscreen, ctx: ctx, width: pxW, height: pxH };
  }

  private static exportName(circuit: CircCircuit): string {
    return circuit.name.length > 0 ? circuit.name : 'circuit';
  }

  /**
   * Renders the whole circuit into an offscreen canvas and saves it as PNG
   * through the system save picker.
   */
  async exportImage(): Promise<void> {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可导出的图片';
      return;
    }
    if (this.exportingImage) {
      this.status = '正在导出图片，请稍候';
      return;
    }
    if (this.exportingPdf || this.exportingSvg || this.exportingTikz || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.exportingImage = true;
    this.status = '正在导出图片…';
    try {
      const canvas: ExportCanvas = this.buildExportCanvas(circuit);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircPngExporter.saveCanvas(context, canvas.ctx,
        canvas.width, canvas.height, CircDocumentPanel.exportName(circuit));
      if (uri === null) {
        this.status = '已取消导出图片';
        return;
      }
      this.status = '已导出图片 ' + CircPngExporter.fileName(circuit.name);
    } catch (err) {
      this.status = '图片导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingImage = false;
    }
  }

  /**
   * Renders the whole circuit into an offscreen canvas and saves it as a
   * single-page PDF (auto portrait/landscape) through the system save picker.
   */
  async exportPdf(): Promise<void> {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可导出的 PDF';
      return;
    }
    if (this.exportingPdf) {
      this.status = '正在导出 PDF，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingSvg || this.exportingTikz || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.exportingPdf = true;
    this.status = '正在导出 PDF…';
    try {
      const canvas: ExportCanvas = this.buildExportCanvas(circuit);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircPdfExporter.saveCanvas(context, canvas.ctx,
        canvas.width, canvas.height, CircDocumentPanel.exportName(circuit));
      if (uri === null) {
        this.status = '已取消导出 PDF';
        return;
      }
      this.status = '已导出 PDF ' + CircPdfExporter.fileName(circuit.name);
    } catch (err) {
      this.status = 'PDF 导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingPdf = false;
    }
  }

  /**
   * Exports the whole circuit as a vector SVG 1.1 document through the system
   * save picker.
   */
  async exportSvg(): Promise<void> {
    this.stopAuto();
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可导出的 SVG';
      return;
    }
    if (this.exportingSvg || this.exportingImage || this.exportingPdf || this.exportingTikz) {
      this.status = '正在导出，请稍候';
      return;
    }
    this.exportingSvg = true;
    this.status = '正在导出 SVG…';
    try {
      const text: string = SvgCircuitExporter.export(circuit, this.mapping);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircTextExporter.saveText(context, text, circuit.name,
        '.svg', 'circuit.svg', ['SVG 矢量图 (.svg)|.svg']);
      if (uri === null) {
        this.status = '已取消导出 SVG';
        return;
      }
      this.status = '已导出 SVG ' + CircTextExporter.fileName(circuit.name, '.svg', 'circuit.svg');
    } catch (err) {
      this.status = 'SVG 导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingSvg = false;
    }
  }

  /**
   * Exports the whole circuit as a standalone LaTeX/TikZ document through the
   * system save picker.
   */
  async exportTikz(): Promise<void> {
    this.stopAuto();
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可导出的 TikZ';
      return;
    }
    if (this.exportingTikz || this.exportingImage || this.exportingPdf || this.exportingSvg) {
      this.status = '正在导出，请稍候';
      return;
    }
    this.exportingTikz = true;
    this.status = '正在导出 TikZ…';
    try {
      const text: string = TikzCircuitExporter.export(circuit, this.mapping);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircTextExporter.saveText(context, text, circuit.name,
        '.tex', 'circuit.tex', ['LaTeX/TikZ 文档 (.tex)|.tex']);
      if (uri === null) {
        this.status = '已取消导出 TikZ';
        return;
      }
      this.status = '已导出 TikZ ' + CircTextExporter.fileName(circuit.name, '.tex', 'circuit.tex');
    } catch (err) {
      this.status = 'TikZ 导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingTikz = false;
    }
  }

  /**
   * Renders the whole circuit as PNG in the app cache directory and opens the
   * system share panel for that temporary file URI.
   */
  async sharePng(): Promise<void> {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可分享的电路';
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可分享的图片';
      return;
    }
    if (this.sharingPng) {
      this.status = '正在分享图片，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    this.sharingPng = true;
    this.status = '正在准备分享图片…';
    try {
      const canvas: ExportCanvas = this.buildExportCanvas(circuit);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const stillOpen: boolean = await CircPngSharer.shareCanvas(context, canvas.ctx,
        canvas.width, canvas.height, CircDocumentPanel.exportName(circuit), (): void => {
          this.status = '已取消分享';
          this.sharingPng = false;
        });
      if (stillOpen) {
        this.status = '已打开分享面板，请选择接收应用';
      }
    } catch (err) {
      this.sharingPng = false;
      this.status = '分享失败：' + CircDocumentPanel.describe(err);
    }
  }

  /** Bounding box of all drawn circuit elements in circuit coordinates. */
  private circuitBounds(circuit: CircCircuit): Box {
    let minX: number = Number.MAX_VALUE;
    let maxX: number = -Number.MAX_VALUE;
    let minY: number = Number.MAX_VALUE;
    let maxY: number = -Number.MAX_VALUE;
    const components: CircComponent[] = circuit.components;
    for (let i: number = 0; i < components.length; i++) {
      const component: CircComponent = components[i];
      const loc: CircPoint = component.loc;
      if (component.name === 'Pin') {
        const box: Box = this.pinBox(component);
        minX = Math.min(minX, box.x);
        maxX = Math.max(maxX, box.x + box.w);
        minY = Math.min(minY, box.y);
        maxY = Math.max(maxY, box.y + box.h);
      } else if (component.name === 'Probe') {
        minX = Math.min(minX, loc.x + 26 - 20);
        maxX = Math.max(maxX, loc.x + 26 + 20);
        minY = Math.min(minY, loc.y - 20);
        maxY = Math.max(maxY, loc.y + 44);
      } else {
        const sizeText: string = CircDocumentPanel.attr(component, 'size', '50');
        const parsedSize: number = Number(sizeText);
        const size: number = Number.isFinite(parsedSize) && parsedSize > 0 ? parsedSize : 50;
        const halfH: number = Math.max(20, size * 0.6);
        minX = Math.min(minX, loc.x - size - 8);
        maxX = Math.max(maxX, loc.x + size);
        minY = Math.min(minY, loc.y - halfH - 8);
        maxY = Math.max(maxY, loc.y + halfH + 30);
      }
    }
    const wires: CircWire[] = circuit.wires;
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      minX = Math.min(minX, wire.from.x, wire.to.x);
      maxX = Math.max(maxX, wire.from.x, wire.to.x);
      minY = Math.min(minY, wire.from.y, wire.to.y);
      maxY = Math.max(maxY, wire.from.y, wire.to.y);
    }
    if (minX > maxX || minY > maxY) {
      return { x: 0, y: 0, w: 1, h: 1 };
    }
    return { x: minX, y: minY, w: Math.max(1, maxX - minX), h: Math.max(1, maxY - minY) };
  }

  /** Fits the circuit geometry into the canvas viewport. */
  fitView(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.canvasCtx.width;
    const h: number = this.canvasCtx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    if (this.circuit === null || (this.circuit.components.length === 0 &&
      this.circuit.wires.length === 0)) {
      this.zoom = 1;
      this.panX = w / 2;
      this.panY = h / 2;
      this.redraw();
      return;
    }
    let minX: number = Number.MAX_VALUE;
    let maxX: number = -Number.MAX_VALUE;
    let minY: number = Number.MAX_VALUE;
    let maxY: number = -Number.MAX_VALUE;
    const components: CircComponent[] = this.circuit.components;
    for (let i: number = 0; i < components.length; i++) {
      const loc: CircPoint = components[i].loc;
      minX = Math.min(minX, loc.x - 60);
      maxX = Math.max(maxX, loc.x + 60);
      minY = Math.min(minY, loc.y - 60);
      maxY = Math.max(maxY, loc.y + 60);
    }
    const wires: CircWire[] = this.circuit.wires;
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      minX = Math.min(minX, wire.from.x, wire.to.x);
      maxX = Math.max(maxX, wire.from.x, wire.to.x);
      minY = Math.min(minY, wire.from.y, wire.to.y);
      maxY = Math.max(maxY, wire.from.y, wire.to.y);
    }
    const bw: number = Math.max(1, maxX - minX);
    const bh: number = Math.max(1, maxY - minY);
    let z: number = Math.min((w - 32) / bw, (h - 32) / bh);
    z = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, z));
    this.zoom = z;
    this.panX = (w - bw * z) / 2 - minX * z;
    this.panY = (h - bh * z) / 2 - minY * z;
    this.redraw();
  }

  /** Converts a canvas point into upstream circuit coordinates. */
  toWorld(sx: number, sy: number): CircPoint {
    return { x: (sx - this.panX) / this.zoom, y: (sy - this.panY) / this.zoom };
  }

  /** Toggles bit 0 of the mapped input pin at the given component index. */
  togglePinAt(componentIndex: number): boolean {
    const mapping: CircuitMappingResult | null = this.mapping;
    const circuit: CircCircuit | null = this.circuit;
    if (mapping === null || circuit === null) {
      return false;
    }
    if (componentIndex < 0 || componentIndex >= circuit.components.length) {
      return false;
    }
    const pin: PinBinding | null = mapping.pinAt(componentIndex);
    if (pin === null || pin.output) {
      return false;
    }
    const state: boolean[] = pin.getState();
    for (let bit: number = 0; bit < state.length; bit++) {
      state[bit] = !state[bit];
      if (state[bit]) {
        break;
      }
    }
    pin.setState(state);
    this.runSimulation();
    this.status = '已切换输入 ' + pin.label + ' = ' + (pin.bit(0) ? '1' : '0');
    this.redraw();
    return true;
  }

  /** Re-runs the simulator on the current component states. */
  runSimulation(): void {
    const simulator: Simulator | null = this.simulator;
    const mapping: CircuitMappingResult | null = this.mapping;
    if (simulator === null || mapping === null) {
      this.simText = '未仿真';
      this.outputText = 'S = -   C = -';
      return;
    }
    try {
      const result: SimulationResult = this.timedSimulation !== null ?
        this.timedSimulation.simulate().result : simulator.run();
      this.applyResult(result);
      const timed: TimedSimulation | null = this.timedSimulation;
      if (timed !== null) {
        this.tickCount = timed.ticks();
        this.elapsedMs = timed.millis();
      }
    } catch (err) {
      this.simulation = null;
      this.simText = '仿真错误';
      this.outputText = 'S = -   C = -';
      this.status = '仿真失败：' + CircDocumentPanel.describe(err);
    }
  }

  private applyResult(result: SimulationResult): void {
    this.simulation = result;
    const mapping: CircuitMappingResult | null = this.mapping;
    if (mapping === null) {
      return;
    }
    let text: string = '';
    for (let i: number = 0; i < mapping.probes.length; i++) {
      const probe: ProbeBinding = mapping.probes[i];
      if (text.length > 0) {
        text += '   ';
      }
      text += (probe.label.length > 0 ? probe.label : probe.componentId) + ' = ' +
        mapping.readSimulatedProbe(probe.label, result).toBinaryString();
    }
    this.outputText = text;
    const a: string = CircDocumentPanel.pinText(mapping, 'A');
    const b: string = CircDocumentPanel.pinText(mapping, 'B');
    if (result.oscillatingNetIds.length > 0) {
      this.simText = '振荡';
      this.status = '仿真振荡：' + result.oscillatingNetIds.length + ' 条网络未稳定';
    } else {
      this.simText = '已稳定 · A=' + a + ' B=' + b;
    }
  }

  private applySnapshot(snapshot: TimedSnapshot): void {
    this.tickCount = snapshot.ticks;
    this.elapsedMs = snapshot.millis;
    this.applyResult(snapshot.result);
  }

  private stopAuto(): void {
    this.controller.pause();
    this.running = false;
  }

  private speedText(): string {
    return SIM_SPEEDS[this.controller.speedIndex()] + 'x';
  }

  /** Starts or pauses automatic one-tick advancement. */
  toggleRun(): void {
    if (this.controller.isRunning()) {
      this.stopAuto();
      this.status = '已暂停 @ tick ' + this.tickCount + ' · ' + this.elapsedMs + ' ms';
      this.redraw();
      return;
    }
    if (this.timedSimulation === null) {
      this.status = '尚未加载电路';
      return;
    }
    const started: boolean = this.controller.start(
      (snapshot: TimedSnapshot): void => {
        this.applySnapshot(snapshot);
        this.redraw();
      },
      (message: string): void => {
        this.running = false;
        this.status = '仿真失败：' + message;
        this.redraw();
      });
    if (!started) {
      this.status = '尚未加载电路';
      return;
    }
    this.running = true;
    this.status = '运行中 @ ' + this.speedText() + ' · ' + this.controller.intervalMs() + ' ms/tick';
    this.redraw();
  }

  /** Advances exactly one tick (1 tick / 1 ms) and pauses auto-advance. */
  stepSimulation(): void {
    this.stopAuto();
    if (this.timedSimulation === null) {
      this.status = '尚未加载电路';
      return;
    }
    try {
      const snapshot: TimedSnapshot | null = this.controller.step();
      if (snapshot === null) {
        return;
      }
      this.applySnapshot(snapshot);
      this.status = '单步 @ tick ' + snapshot.ticks + ' · ' + snapshot.millis + ' ms';
    } catch (err) {
      this.status = '仿真失败：' + CircDocumentPanel.describe(err);
    }
    this.redraw();
  }

  /** Advances one clock half-period (at least one tick) and pauses. */
  stepHalfPeriod(): void {
    this.stopAuto();
    if (this.timedSimulation === null) {
      this.status = '尚未加载电路';
      return;
    }
    try {
      const delta: number = this.controller.getHalfStepTicks();
      const snapshot: TimedSnapshot | null = this.controller.stepHalfPeriod();
      if (snapshot === null) {
        return;
      }
      this.applySnapshot(snapshot);
      this.status = '半周期 +' + delta + ' tick @ tick ' + snapshot.ticks + ' · ' +
        snapshot.millis + ' ms';
    } catch (err) {
      this.status = '仿真失败：' + CircDocumentPanel.describe(err);
    }
    this.redraw();
  }

  /** Stops auto-advance and resets Clock/POR time through resetTime(). */
  resetSimulationTime(): void {
    this.stopAuto();
    if (this.timedSimulation === null) {
      this.status = '尚未加载电路';
      return;
    }
    try {
      const snapshot: TimedSnapshot | null = this.controller.resetTime();
      this.running = false;
      if (snapshot === null) {
        return;
      }
      this.applySnapshot(snapshot);
      this.status = '已重置时间 @ tick 0 · 0 ms';
    } catch (err) {
      this.status = '重置失败：' + CircDocumentPanel.describe(err);
    }
    this.redraw();
  }

  selectSpeed(index: number): void {
    this.controller.setSpeedIndex(index);
    this.speedIndex = this.controller.speedIndex();
    if (this.running) {
      this.status = '运行中 @ ' + this.speedText() + ' · ' + this.controller.intervalMs() + ' ms/tick';
    }
  }

  private static clockHalfStepTicks(mapping: CircuitMappingResult): number {
    let best: number = 0;
    const entries: MappedWiringState[] = mapping.wiringStates;
    for (let i: number = 0; i < entries.length; i++) {
      const clock: ClockState | null = mapping.clockStateById(entries[i].componentId);
      if (clock !== null) {
        const half: number = Math.max(1, Math.floor(clock.getPeriodTicks() / 2));
        if (best === 0 || half < best) {
          best = half;
        }
      }
    }
    return best > 0 ? best : 1;
  }

  /** Redraws wires and components at the current pan/zoom. */
  redraw(): void {
    if (!this.ready) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.canvasCtx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    ctx.clearRect(0, 0, w, h);
    ctx.fillStyle = BACKGROUND_COLOR;
    ctx.fillRect(0, 0, w, h);

    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return;
    }
    ctx.save();
    ctx.translate(this.panX, this.panY);
    ctx.scale(this.zoom, this.zoom);
    this.drawWires(ctx, circuit);
    this.drawComponents(ctx, circuit);
    if (this.editMode && this.selectedIndex >= 0 &&
      this.selectedIndex < circuit.components.length) {
      const selected: CircComponent = circuit.components[this.selectedIndex];
      const loc: CircPoint = this.displayLoc(selected, this.selectedIndex);
      const box: EditBox = editComponentBox(selected, loc);
      ctx.lineWidth = 2;
      ctx.strokeStyle = '#fbbf24';
      this.roundRect(ctx, box.x - 2, box.y - 2, box.w + 4, box.h + 4, 6);
      ctx.stroke();
    }
    ctx.restore();
  }

  private displayLoc(component: CircComponent, index: number): CircPoint {
    if (this.editMode && index === this.dragIndex && this.dragLoc !== null) {
      return this.dragLoc;
    }
    return component.loc;
  }

  private applyProject(project: CircProject, circuitName: string, okMessage: string,
    resetDraft: boolean = true): void {
    this.stopAuto();
    this.controller.bind(null, 1);
    this.cancelEditDrag();
    this.clearSelection();
    this.editMode = false;
    this.catalogOpen = false;
    this.mergeChooser = false;
    this.optionsOpen = false;
    this.pendingMergeProject = null;
    this.mergeCircuitNames = [];
    this.mergeSourceLabel = '';
    this.hexChoiceIds = [];
    this.hexMemory = null;
    this.plaLabels = [];
    this.plaEvaluators = [];
    this.plaIndices = [];
    this.plaActive = null;
    this.plaActiveIndex = -1;
    this.historyActions.length = 0;
    this.redoActions.length = 0;
    let targetName: string = circuitName.length > 0 ? circuitName : project.mainName;
    if (project.circuit(targetName) === null) {
      targetName = project.mainName;
    }
    try {
      const mapping: CircuitMappingResult = mapExpandedProject(project, targetName);
      const simOptions: SimulationOptionsConfig =
        readCircuitSimulationOptions(project, targetName);
      const simulator: Simulator = new Simulator(mapping.nets, mapping.nodes(), simOptions);
      this.editor = new CircProjectEditor(project, targetName);
      this.merger = new CircProjectMerger(project);
      this.project = project;
      this.circuitNames = project.circuitNames();
      this.circuitChooser = false;
      this.circuit = project.circuit(targetName);
      if (this.circuit === null) {
        this.circuit = project.mainCircuit();
      }
      this.mapping = mapping;
      this.simulator = simulator;
      this.timedSimulation = new TimedSimulation(mapping, simOptions);
      this.timedSimulation.resetTime();
      this.controller.bind(this.timedSimulation, CircDocumentPanel.clockHalfStepTicks(mapping));
      this.computeWireNets();
      this.simulation = null;
      this.tickCount = 0;
      this.elapsedMs = 0;
      this.runSimulation();
      if (!this.status.startsWith('仿真失败') && !this.simText.startsWith('振荡')) {
        this.status = okMessage + '：' + (this.circuit !== null ? this.circuit.name : '');
      }
      this.syncHistoryState();
      if (resetDraft) {
        this.resetDraftBaseline();
      }
      this.fitView();
    } catch (err) {
      this.timedSimulation = null;
      this.simulation = null;
      this.editor = null;
      this.merger = null;
      this.historyActions.length = 0;
      this.redoActions.length = 0;
      this.controller.bind(null, 1);
      this.tickCount = 0;
      this.elapsedMs = 0;
      this.syncHistoryState();
      this.status = '映射失败：' + CircDocumentPanel.describe(err);
      this.simText = '映射失败';
      this.outputText = 'S = -   C = -';
    }
  }

  private computeWireNets(): void {
    this.wireNetIds = [];
    const circuit: CircCircuit | null = this.circuit;
    const mapping: CircuitMappingResult | null = this.mapping;
    if (circuit === null || mapping === null) {
      return;
    }
    const wires: CircWire[] = circuit.wires;
    for (let i: number = 0; i < wires.length; i++) {
      this.wireNetIds.push(-1);
    }
    for (let n: number = 0; n < mapping.nets.length; n++) {
      const points: Point[] = mapping.nets[n].getPoints();
      for (let i: number = 0; i < wires.length; i++) {
        if (this.wireNetIds[i] >= 0) {
          continue;
        }
        const wire: CircWire = wires[i];
        if (CircDocumentPanel.hasPoint(points, wire.from) &&
          CircDocumentPanel.hasPoint(points, wire.to)) {
          this.wireNetIds[i] = mapping.nets[n].id;
        }
      }
    }
  }

  private static hasPoint(points: Point[], point: CircPoint): boolean {
    for (let i: number = 0; i < points.length; i++) {
      if (points[i].x === point.x && points[i].y === point.y) {
        return true;
      }
    }
    return false;
  }

  private ensureStore(): CircFileStore | null {
    if (this.store === null) {
      try {
        const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
        this.store = new CircFileStore(context);
      } catch (err) {
        return null;
      }
    }
    return this.store;
  }

  private static pinText(mapping: CircuitMappingResult, label: string): string {
    const pin: PinBinding | null = mapping.findPin(label);
    if (pin === null) {
      return '-';
    }
    return pin.bit(0) ? '1' : '0';
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }

  /* ---------------------------------------------------------------- */
  /* Touch interaction                                                 */
  /* ---------------------------------------------------------------- */

  private handleTouch(event: TouchEvent): void {
    const touches: TouchObject[] = event.touches;
    if (event.type === TouchType.Down) {
      if (touches.length >= 2) {
        this.cancelEditDrag();
        this.beginPinch(touches);
        return;
      }
      if (touches.length === 1) {
        this.downX = touches[0].x;
        this.downY = touches[0].y;
        this.lastX = touches[0].x;
        this.lastY = touches[0].y;
        this.moved = false;
        if (this.editMode) {
          this.beginEditTouch(touches[0].x, touches[0].y);
        }
      }
      return;
    }
    if (event.type === TouchType.Move) {
      if (this.pinching) {
        if (touches.length >= 2) {
          this.updatePinch(touches);
        }
        return;
      }
      if (touches.length === 1) {
        const tx: number = touches[0].x;
        const ty: number = touches[0].y;
        if (!this.moved) {
          const dx0: number = tx - this.downX;
          const dy0: number = ty - this.downY;
          if (dx0 * dx0 + dy0 * dy0 > 64) {
            this.moved = true;
          }
        }
        if (this.moved) {
          if (this.editMode && this.dragIndex >= 0) {
            this.updateEditDrag(tx, ty);
          } else {
            this.panX += tx - this.lastX;
            this.panY += ty - this.lastY;
            this.redraw();
          }
        }
        this.lastX = tx;
        this.lastY = ty;
      }
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.pinching) {
        if (event.type === TouchType.Cancel) {
          this.pinching = false;
          return;
        }
        if (touches.length <= 1) {
          this.pinching = false;
          this.moved = true;
        }
        return;
      }
      if (event.type === TouchType.Cancel) {
        this.cancelEditDrag();
        this.moved = false;
        this.redraw();
        return;
      }
      if (this.moved) {
        if (this.editMode && this.dragIndex >= 0) {
          this.finishEditDrag();
        }
        this.moved = false;
        return;
      }
      if (this.editMode) {
        this.cancelEditDrag();
        this.handleEditTap(this.downX, this.downY);
      } else {
        this.handleTap(this.downX, this.downY);
      }
      this.moved = false;
    }
  }

  private beginPinch(touches: TouchObject[]): void {
    this.pinching = true;
    this.moved = true;
    const dx: number = touches[0].x - touches[1].x;
    const dy: number = touches[0].y - touches[1].y;
    const dist: number = Math.sqrt(dx * dx + dy * dy);
    this.pinchStartDist = dist > 1 ? dist : 1;
    this.pinchStartZoom = this.zoom;
    const cx: number = (touches[0].x + touches[1].x) / 2;
    const cy: number = (touches[0].y + touches[1].y) / 2;
    this.pinchAnchorX = (cx - this.panX) / this.zoom;
    this.pinchAnchorY = (cy - this.panY) / this.zoom;
  }

  private updatePinch(touches: TouchObject[]): void {
    const dx: number = touches[0].x - touches[1].x;
    const dy: number = touches[0].y - touches[1].y;
    const dist: number = Math.sqrt(dx * dx + dy * dy);
    let z: number = this.pinchStartZoom * (dist / this.pinchStartDist);
    z = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, z));
    const cx: number = (touches[0].x + touches[1].x) / 2;
    const cy: number = (touches[0].y + touches[1].y) / 2;
    this.zoom = z;
    this.panX = cx - this.pinchAnchorX * z;
    this.panY = cy - this.pinchAnchorY * z;
    this.redraw();
  }

  private handleTap(sx: number, sy: number): void {
    const p: CircPoint = this.toWorld(sx, sy);
    const circuit: CircCircuit | null = this.circuit;
    const mapping: CircuitMappingResult | null = this.mapping;
    if (circuit === null || mapping === null) {
      return;
    }
    for (let i: number = circuit.components.length - 1; i >= 0; i--) {
      const component: CircComponent = circuit.components[i];
      if (component.name !== 'Pin') {
        continue;
      }
      const pin: PinBinding | null = mapping.pinAt(i);
      if (pin === null || pin.output) {
        continue;
      }
      const box: Box = this.pinBox(component);
      if (p.x >= box.x - PIN_HIT_PAD && p.x <= box.x + box.w + PIN_HIT_PAD &&
        p.y >= box.y - PIN_HIT_PAD && p.y <= box.y + box.h + PIN_HIT_PAD) {
        this.togglePinAt(i);
        return;
      }
    }
  }

  private pinBox(component: CircComponent): Box {
    return this.pinBoxAt(component, component.loc);
  }

  private pinBoxAt(component: CircComponent, loc: CircPoint): Box {
    const facing: string = CircDocumentPanel.attr(component, 'facing', 'east');
    if (facing === 'west') {
      return { x: loc.x, y: loc.y - 20, w: 44, h: 40 };
    }
    if (facing === 'north') {
      return { x: loc.x - 20, y: loc.y, w: 40, h: 44 };
    }
    if (facing === 'south') {
      return { x: loc.x - 20, y: loc.y - 44, w: 40, h: 44 };
    }
    return { x: loc.x - 44, y: loc.y - 20, w: 44, h: 40 };
  }

  private static attr(component: CircComponent, name: string, fallback: string): string {
    const value: string | undefined = component.attributes[name];
    return value === undefined ? fallback : value;
  }

  /* ---------------------------------------------------------------- */
  /* Drawing                                                           */
  /* ---------------------------------------------------------------- */

  private drawWires(ctx: CanvasRenderer, circuit: CircCircuit): void {
    const wires: CircWire[] = circuit.wires;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      let color: string = '#475569';
      if (i < this.wireNetIds.length) {
        color = this.netColor(this.wireNetIds[i], '#475569');
      }
      ctx.strokeStyle = color;
      ctx.lineWidth = 4;
      ctx.beginPath();
      ctx.moveTo(wire.from.x, wire.from.y);
      ctx.lineTo(wire.to.x, wire.to.y);
      ctx.stroke();
    }
  }

  private netColor(netId: number, fallback: string): string {
    const sim: SimulationResult | null = this.simulation;
    if (sim === null || netId < 0) {
      return fallback;
    }
    const value: Value | undefined = sim.values.get(netId);
    if (value === undefined) {
      return fallback;
    }
    return CircDocumentPanel.valueColor(value.toBinaryString());
  }

  private static valueColor(text: string): string {
    if (text.length === 0) {
      return '#3b82f6';
    }
    if (text.indexOf('E') >= 0) {
      return '#ef4444';
    }
    if (text.indexOf('X') >= 0) {
      return '#3b82f6';
    }
    for (let i: number = 0; i < text.length; i++) {
      if (text.charAt(i) === '1') {
        return '#22c55e';
      }
    }
    return '#64748b';
  }

  private drawComponents(ctx: CanvasRenderer, circuit: CircCircuit): void {
    const components: CircComponent[] = circuit.components;
    for (let i: number = 0; i < components.length; i++) {
      const component: CircComponent = components[i];
      const loc: CircPoint = this.displayLoc(component, i);
      if (component.name === 'Pin') {
        this.drawPin(ctx, component, i, loc);
      } else if (component.name === 'Probe') {
        this.drawProbe(ctx, component, i, loc);
      } else {
        this.drawGate(ctx, component, i, loc);
      }
    }
  }

  private componentValueText(index: number): string {
    const mapping: CircuitMappingResult | null = this.mapping;
    if (mapping === null) {
      return 'X';
    }
    const pin: PinBinding | null = mapping.pinAt(index);
    if (pin !== null) {
      return pin.value().toBinaryString();
    }
    const probe: ProbeBinding | null = mapping.probeAt(index);
    if (probe !== null) {
      const mappedProbe: MappedComponent | null = mapping.component('c' + index);
      if (mappedProbe !== null) {
        const port = mappedProbe.portByUpstream(0);
        return port === null ? 'X' : this.netValueText(port.netId);
      }
    }
    const mapped: MappedComponent | null = mapping.component('c' + index);
    if (mapped !== null && mapped.ports.length > 0) {
      return this.netValueText(mapped.ports[0].netId);
    }
    return 'X';
  }

  private netValueText(netId: number): string {
    const sim: SimulationResult | null = this.simulation;
    if (sim === null || netId < 0) {
      return 'X';
    }
    const value: Value | undefined = sim.values.get(netId);
    if (value === undefined) {
      return 'X';
    }
    return value.toBinaryString();
  }

  private drawPin(ctx: CanvasRenderer, component: CircComponent, index: number,
    loc: CircPoint): void {
    const box: Box = this.pinBoxAt(component, loc);
    const text: string = this.componentValueText(index);
    const isInput: boolean = CircDocumentPanel.attr(component, 'output', 'false') !== 'true' &&
      CircDocumentPanel.attr(component, 'type', 'input') !== 'output';
    const color: string = CircDocumentPanel.valueColor(text);
    const label: string = CircDocumentPanel.attr(component, 'label', '');
    this.roundRect(ctx, box.x, box.y, box.w, box.h, 8);
    ctx.fillStyle = text.indexOf('1') >= 0 ? '#123a25' : '#111c2e';
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = isInput ? '#38bdf8' : color;
    ctx.stroke();

    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = 'bold 18px sans-serif';
    ctx.fillStyle = color;
    ctx.fillText(text, box.x + box.w / 2, box.y + box.h / 2 - 4);
    ctx.font = '11px sans-serif';
    ctx.fillStyle = '#cbd5e1';
    ctx.fillText(label, box.x + box.w / 2, box.y + box.h / 2 + 12);

    ctx.beginPath();
    ctx.arc(loc.x, loc.y, 4, 0, Math.PI * 2);
    ctx.fillStyle = color;
    ctx.fill();
  }

  private drawProbe(ctx: CanvasRenderer, component: CircComponent, index: number,
    loc: CircPoint): void {
    const text: string = this.componentValueText(index);
    const color: string = CircDocumentPanel.valueColor(text);
    ctx.beginPath();
    ctx.arc(loc.x + 26, loc.y, 16, 0, Math.PI * 2);
    ctx.fillStyle = '#111c2e';
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = color;
    ctx.stroke();
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = 'bold 13px sans-serif';
    ctx.fillStyle = color;
    ctx.fillText(text, loc.x + 26, loc.y);
    ctx.font = '12px sans-serif';
    ctx.fillStyle = '#cbd5e1';
    ctx.fillText(CircDocumentPanel.attr(component, 'label', ''), loc.x + 26, loc.y + 26);
  }

  private drawGate(ctx: CanvasRenderer, component: CircComponent, index: number,
    loc: CircPoint): void {
    const text: string = this.componentValueText(index);
    const color: string = CircDocumentPanel.valueColor(text);
    const name: string = component.name;
    const sizeText: string = CircDocumentPanel.attr(component, 'size', '50');
    const parsedSize: number = Number(sizeText);
    const size: number = Number.isFinite(parsedSize) && parsedSize > 0 ? parsedSize : 50;
    const halfH: number = Math.max(20, size * 0.6);
    const x0: number = loc.x - size;
    let x1: number = loc.x;

    ctx.lineWidth = 3;
    ctx.strokeStyle = color;
    ctx.fillStyle = '#16233a';
    ctx.beginPath();
    if (name === 'AND Gate' || name === 'NAND Gate') {
      ctx.moveTo(x0, loc.y - halfH);
      ctx.lineTo(loc.x - size * 0.45, loc.y - halfH);
      ctx.bezierCurveTo(loc.x - size * 0.1, loc.y - halfH, x1, loc.y - halfH * 0.5, x1, loc.y);
      ctx.bezierCurveTo(x1, loc.y + halfH * 0.5, loc.x - size * 0.1, loc.y + halfH,
        loc.x - size * 0.45, loc.y + halfH);
      ctx.lineTo(x0, loc.y + halfH);
      ctx.closePath();
    } else if (name === 'NOT Gate') {
      x1 = loc.x - 6;
      ctx.moveTo(x0, loc.y - halfH * 0.7);
      ctx.lineTo(x0, loc.y + halfH * 0.7);
      ctx.lineTo(x1, loc.y);
      ctx.closePath();
    } else {
      ctx.moveTo(x0, loc.y - halfH);
      ctx.quadraticCurveTo(x0 + size * 0.25, loc.y - halfH, loc.x - size * 0.35,
        loc.y - halfH * 0.35);
      ctx.quadraticCurveTo(x1, loc.y - halfH * 0.2, x1, loc.y);
      ctx.quadraticCurveTo(x1, loc.y + halfH * 0.2, loc.x - size * 0.35,
        loc.y + halfH * 0.35);
      ctx.quadraticCurveTo(x0 + size * 0.25, loc.y + halfH, x0, loc.y + halfH);
      ctx.quadraticCurveTo(x0 + size * 0.15, loc.y, x0, loc.y - halfH);
      ctx.closePath();
    }
    ctx.fill();
    ctx.stroke();

    if (name === 'NAND Gate' || name === 'NOR Gate' || name === 'NOT Gate') {
      ctx.beginPath();
      ctx.arc(x1 + 5, loc.y, 5, 0, Math.PI * 2);
      ctx.fillStyle = BACKGROUND_COLOR;
      ctx.fill();
      ctx.stroke();
    }

    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = 'bold 13px sans-serif';
    ctx.fillStyle = color;
    ctx.fillText(text, loc.x - size / 2, loc.y);

    ctx.textAlign = 'left';
    ctx.font = '11px sans-serif';
    ctx.fillStyle = '#94a3b8';
    ctx.fillText(name, x0, loc.y + halfH + 14);
  }

  private roundRect(ctx: CanvasRenderer, x: number, y: number, w: number, h: number, r: number): void {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + w - r, y);
    ctx.arcTo(x + w, y, x + w, y + r, r);
    ctx.lineTo(x + w, y + h - r);
    ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
    ctx.lineTo(x + r, y + h);
    ctx.arcTo(x, y + h, x, y + h - r, r);
    ctx.lineTo(x, y + r);
    ctx.arcTo(x, y, x + r, y, r);
    ctx.closePath();
  }

  build() {
    if (this.analysisMode === 'truth' && this.project !== null) {
      TruthTablePanel({
        project: this.project,
        circuitName: this.currentCircuitName(),
        onBack: (): void => {
          this.stopAuto();
          this.analysisMode = '';
        }
      })
    } else if (this.analysisMode === 'chrono' && this.project !== null) {
      ChronogramPanel({
        project: this.project as CircProject,
        circuitName: this.currentCircuitName(),
        onBack: (): void => {
          this.stopAuto();
          this.analysisMode = '';
        }
      })
    } else if (this.analysisMode === 'test' && this.project !== null) {
      TestVectorPanel({
        project: this.project,
        circuitName: this.currentCircuitName(),
        onBack: (): void => {
          this.analysisMode = '';
        }
      })
    } else if (this.analysisMode === 'hex' && this.project !== null) {
      Column() {
        Row({ space: 10 }) {
          Text('← 返回')
            .fontSize(13)
            .fontColor('#cbd5e1')
            .backgroundColor('#111c2e')
            .borderRadius(9)
            .padding(8)
            .onClick(() => {
              this.analysisMode = '';
              this.hexMemory = null;
            })
          Text('存储器 HEX 编辑')
            .fontSize(17)
            .fontColor('#e2e8f0')
        }
        .width('100%')
        .padding(10)
        if (this.hexMemory === null) {
          Text('选择要编辑的 RAM / ROM')
            .fontSize(14)
            .fontColor('#cbd5e1')
            .padding(12)
          ForEach(this.hexChoiceIds, (id: string) => {
            Text(id)
              .fontSize(14)
              .fontColor('#7dd3fc')
              .width('100%')
              .padding(12)
              .onClick(() => {
                this.selectHexMemory(id);
              })
          }, (id: string) => id)
        } else {
          HexEditorPanel({ memory: this.hexMemory })
            .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#0b1220')
    } else if (this.analysisMode === 'fpga' && this.project !== null) {
      FpgaCommanderPanel({
        project: this.project,
        circuitName: this.currentCircuitName(),
        onBack: (): void => {
          this.stopAuto();
          this.analysisMode = '';
        }
      })
        .width('100%')
        .height('100%')
    } else if (this.analysisMode === 'pla' && this.project !== null) {
      if (this.plaActive !== null) {
        PlaEditorPanel({
          plaState: this.plaActive,
          onBack: (): void => {
            this.finishPlaEditor();
          },
          onTableChanged: (_table: PlaTable): void => {
            this.status = 'PLA 表格已更新';
          }
        })
          .width('100%')
          .height('100%')
      } else {
        Column() {
          Row({ space: 10 }) {
            Text('← 返回')
              .fontSize(13)
              .fontColor('#cbd5e1')
              .backgroundColor('#111c2e')
              .borderRadius(9)
              .padding(8)
              .onClick(() => {
                this.analysisMode = '';
                this.plaEvaluators = [];
                this.plaIndices = [];
                this.plaLabels = [];
                this.plaActiveIndex = -1;
              })
            Text('PLA 表格编辑')
              .fontSize(17)
              .fontColor('#e2e8f0')
          }
          .width('100%')
          .padding(10)
          Text('选择要编辑的 PLA 器件')
            .fontSize(14)
            .fontColor('#cbd5e1')
            .padding(12)
          ForEach(this.plaLabels, (label: string, index: number) => {
            Text(label)
              .fontSize(14)
              .fontColor('#7dd3fc')
              .width('100%')
              .padding(12)
              .onClick(() => {
                this.selectPla(index);
              })
          }, (label: string, index: number) => index + ':' + label)
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#0b1220')
      }
    } else {
    Column() {
      Row() {
        Column() {
          Text(this.circuit !== null ? this.circuit.name + ' (.circ)' : 'Logisim 电路 (.circ)')
            .fontSize(17)
            .fontWeight(700)
            .fontColor('#e2e8f0')
          Row({ space: 6 }) {
            Text(this.saveStateText)
              .fontSize(10)
              .fontColor(this.saveStateText === '保存失败' ? '#f87171' :
                (this.dirty ? '#fbbf24' : '#4ade80'))
              .backgroundColor(this.saveStateText === '保存失败' ? '#2b1215' :
                (this.dirty ? '#2b2110' : '#10281c'))
              .borderRadius(8)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            Text(this.status)
              .fontSize(11)
              .fontColor('#8fa2ba')
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.simText)
          .fontSize(11)
          .fontColor(this.simText.startsWith('已稳定') ? '#4ade80' : '#f87171')
          .backgroundColor(this.simText.startsWith('已稳定') ? '#10281c' : '#2b1215')
          .borderRadius(9)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 6 })

      Text(this.outputText)
        .fontSize(15)
        .fontWeight(600)
        .fontColor('#7dd3fc')
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 4 })

      Row({ space: 8 }) {
        Text(this.running ? '运行中' : '已暂停')
          .fontSize(11)
          .fontWeight(600)
          .fontColor(this.running ? '#4ade80' : '#fbbf24')
          .backgroundColor(this.running ? '#10281c' : '#2b2415')
          .borderRadius(9)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
        Text('tick ' + this.tickCount + ' · ' + this.elapsedMs + ' ms')
          .fontSize(11)
          .fontColor('#9fb3c8')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('速度 ' + this.speedText())
          .fontSize(11)
          .fontColor('#9fb3c8')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, bottom: 6 })

      if (this.mergeChooser) {
        Column() {
          CircCircuitChoicePanel({
            title: '合并另一 .circ 的电路',
            subtitle: this.mergeSourceLabel,
            names: this.mergeCircuitNames,
            onPick: (name: string): void => {
              this.confirmMerge(name);
            },
            onCancel: (): void => {
              this.cancelMerge();
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.circuitChooser) {
        Scroll() {
          Column() {
            ForEach(this.circuitNames, (name: string) => {
              Text(name)
                .fontSize(16)
                .fontColor('#dbeafe')
                .width('100%')
                .padding(14)
                .onClick(() => {
                  this.selectCircuit(name);
                })
            }, (name: string) => name)
          }
          .width('100%')
        }
        .layoutWeight(1)
      } else if (this.editMode && this.catalogOpen) {
        Column() {
          CircCatalogPanel({
            entries: this.catalogEntries,
            errorText: this.catalogError,
            onPick: (entry: CatalogEntry): void => {
              this.placeCatalogEntry(entry);
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.optionsOpen) {
        SimulationOptionsPanel({
          initial: this.optionsInitial,
          onApply: (config: SimulationOptionsConfig): void => {
            this.applySimulationOptions(config);
          },
          onCancel: (): void => {
            this.closeSimulationOptions();
          }
        })
          .width('100%')
          .layoutWeight(1)
      } else if (this.showRecent) {
        Scroll() {
          Column() {
            Row() {
              Text('最近文档')
                .fontSize(14)
                .fontWeight(600)
                .fontColor('#e2e8f0')
                .layoutWeight(1)
              Text('关闭')
                .fontSize(12)
                .fontColor('#94a3b8')
                .padding(8)
                .onClick(() => {
                  this.showRecent = false;
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 4, bottom: 4 })
            if (this.recentItems.length === 0) {
              Text('暂无最近文档，编辑或导出后会自动记录')
                .fontSize(12)
                .fontColor('#64748b')
                .padding(12)
            } else {
              ForEach(this.recentItems, (item: RecentProject) => {
                Row({ space: 8 }) {
                  Column() {
                    Text(item.name)
                      .fontSize(13)
                      .fontColor('#e2e8f0')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.recentSubtitle(item))
                      .fontSize(10)
                      .fontColor(RecentProjects.isUnusable(item) ? '#f87171' : '#64748b')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .margin({ top: 2 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Text('打开')
                    .fontSize(11)
                    .fontColor('#7dd3fc')
                    .backgroundColor('#152238')
                    .borderRadius(8)
                    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                    .onClick(() => {
                      this.openRecent(item.id);
                    })
                  Text('移除')
                    .fontSize(11)
                    .fontColor('#fca5a5')
                    .backgroundColor('#2a1518')
                    .borderRadius(8)
                    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                    .onClick(() => {
                      this.deleteRecent(item.id);
                    })
                }
                .width('100%')
                .padding(10)
                .backgroundColor('#111c2e')
                .borderRadius(10)
                .margin({ bottom: 4 })
              }, (item: RecentProject) => item.id + ':' + item.updatedAt + ':' + item.payload.length)
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Canvas(this.canvasCtx)
          .width('100%')
          .layoutWeight(1)
          .backgroundColor(BACKGROUND_COLOR)
          .onReady(() => {
            this.ready = true;
            if (!this.viewFitted) {
              this.viewFitted = true;
              this.fitView();
            }
            this.redraw();
          })
          .onTouch((event: TouchEvent) => {
            this.handleTouch(event);
          })
      }

      if (this.editMode && !this.catalogOpen) {
        Column() {
          if (this.selectedIndex >= 0) {
            CircPropertyPanel({
              selectedIndex: this.selectedIndex,
              componentName: this.selectedName,
              labelValue: this.labelValue,
              facingValue: this.facingValue,
              widthValue: this.widthValue,
              inputsValue: this.inputsValue,
              onLabelChange: (value: string): void => {
                this.labelValue = value;
              },
              onFacingChange: (value: string): void => {
                this.facingValue = value;
              },
              onWidthChange: (value: string): void => {
                this.widthValue = value;
              },
              onInputsChange: (value: string): void => {
                this.inputsValue = value;
              },
              onApply: (): void => {
                this.applyComponentEdits();
              },
              onRotate: (): void => {
                this.rotateSelected();
              },
              onDelete: (): void => {
                this.deleteSelected();
              }
            })
          } else {
            Text('编辑模式：点选组件可拖动/旋转/编辑属性，点“目录”放置新器件')
              .fontSize(12)
              .fontColor('#8fa2ba')
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16, top: 16 })
          }
        }
        .width('100%')
        .height(160)
        .backgroundColor('#111c2e')
        .border({ width: { top: 1, bottom: 1 }, color: '#23334d' })
      }

      if (this.editMode) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          CircActionButton({
            label: '撤销',
            onTap: (): void => {
              this.undoEdit();
            }
          })
          CircActionButton({
            label: '重做',
            onTap: (): void => {
              this.redoEdit();
            }
          })
          CircActionButton({
            label: '目录',
            highlighted: this.catalogOpen,
            onTap: (): void => {
              this.toggleCatalog();
            }
          })
          CircActionButton({
            label: '旋转',
            onTap: (): void => {
              this.rotateSelected();
            }
          })
          CircActionButton({
            label: '删除',
            onTap: (): void => {
              this.deleteSelected();
            }
          })
        }
        .width('100%')
        .padding({ left: 13, right: 13, top: 2 })
      }

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        CircActionButton({
          label: this.running ? '暂停' : '开始',
          highlighted: this.running,
          onTap: (): void => {
            this.toggleRun();
          }
        })
        CircActionButton({
          label: '单步',
          onTap: (): void => {
            this.stepSimulation();
          }
        })
        CircActionButton({
          label: '半周期',
          onTap: (): void => {
            this.stepHalfPeriod();
          }
        })
        CircActionButton({
          label: '重置时间',
          onTap: (): void => {
            this.resetSimulationTime();
          }
        })
        CircActionButton({
          label: '0.5x',
          highlighted: this.speedIndex === 0,
          onTap: (): void => {
            this.selectSpeed(0);
          }
        })
        CircActionButton({
          label: '1x',
          highlighted: this.speedIndex === 1,
          onTap: (): void => {
            this.selectSpeed(1);
          }
        })
        CircActionButton({
          label: '2x',
          highlighted: this.speedIndex === 2,
          onTap: (): void => {
            this.selectSpeed(2);
          }
        })
        CircActionButton({
          label: '4x',
          highlighted: this.speedIndex === 3,
          onTap: (): void => {
            this.selectSpeed(3);
          }
        })
      }
      .width('100%')
      .padding({ left: 13, right: 13, top: 6 })

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        CircActionButton({
          label: '打开',
          onTap: (): void => {
            this.openFile();
          }
        })
        CircActionButton({
          label: '最近',
          highlighted: this.showRecent,
          onTap: (): void => {
            this.toggleRecent();
          }
        })
        CircActionButton({
          label: '合并',
          onTap: (): void => {
            this.startMerge();
          }
        })
        CircActionButton({
          label: '导出',
          onTap: (): void => {
            this.exportFile();
          }
        })
        CircActionButton({
          label: '导出子电路',
          onTap: (): void => {
            this.exportSubcircuitFile();
          }
        })
        CircActionButton({
          label: '适应视图',
          onTap: (): void => {
            this.fitView();
          }
        })
        CircActionButton({
          label: '电路',
          highlighted: this.circuitChooser,
          onTap: (): void => {
            this.stopAuto();
            this.circuitChooser = !this.circuitChooser;
          }
        })
        CircActionButton({
          label: '返回',
          onTap: (): void => {
            this.stopAuto();
            this.finishWorkspace();
            this.onBack();
          }
        })
        CircActionButton({
          label: '真值表',
          onTap: (): void => {
            this.openAnalysis('truth');
          }
        })
        CircActionButton({
          label: '波形',
          onTap: (): void => {
            this.openAnalysis('chrono');
          }
        })
        CircActionButton({
          label: '测试',
          onTap: (): void => {
            this.openAnalysis('test');
          }
        })
        CircActionButton({
          label: 'HEX',
          onTap: (): void => {
            this.openHexEditor();
          }
        })
        CircActionButton({
          label: 'PLA',
          onTap: (): void => {
            this.openPlaEditor();
          }
        })
        CircActionButton({
          label: 'FPGA',
          onTap: (): void => {
            this.openAnalysis('fpga');
          }
        })
        CircActionButton({
          label: '仿真选项',
          highlighted: this.optionsOpen,
          onTap: (): void => {
            if (this.optionsOpen) {
              this.closeSimulationOptions();
            } else {
              this.openSimulationOptions();
            }
          }
        })
        CircActionButton({
          label: '图片',
          onTap: (): void => {
            this.exportImage();
          }
        })
        CircActionButton({
          label: 'PDF',
          onTap: (): void => {
            this.exportPdf();
          }
        })
        CircActionButton({
          label: 'SVG',
          onTap: (): void => {
            this.exportSvg();
          }
        })
        CircActionButton({
          label: 'TikZ',
          onTap: (): void => {
            this.exportTikz();
          }
        })
        CircActionButton({
          label: '分享',
          onTap: (): void => {
            this.sharePng();
          }
        })
        CircActionButton({
          label: this.editMode ? '退出编辑' : '编辑',
          highlighted: this.editMode,
          onTap: (): void => {
            this.toggleEditMode();
          }
        })
      }
      .width('100%')
      .padding({ left: 13, right: 13, top: 2, bottom: 9 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0b1220')
    }
  }
}
