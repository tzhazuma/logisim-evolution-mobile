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
  APPEARANCE_CLASSIC,
  APPEARANCE_EVOLUTION,
  APPEARANCE_POSITIONS,
  SHAPE_KINDS,
  appearanceShapeSummary,
  copyAppearanceShape,
  copyAppearanceShapes,
  defaultAppearanceShape,
  effectiveAppearanceMode,
  effectivePinLabel,
  pinLabelOverride,
  pinPositionOverride,
  previewAppearanceLines,
  readAppearanceShapes,
  readCircuitAppearance,
  resetAppearance,
  validateAppearanceShape,
  withAppearanceMode,
  withAppearanceOverrides,
  withAppearanceShapes
} from '../core/CircuitAppearance';
import type {
  AppearancePinEntry,
  AppearanceShape,
  AppearanceShapesState,
  AppearanceState
} from '../core/CircuitAppearance';
import { bringToFront, sendToBack } from '../core/CircZOrder';
import type { CircZOrderResult } from '../core/CircZOrder';
import { computeCircuitStats, formatCircuitStats } from '../core/CircStatistics';
import type { CircuitStats } from '../core/CircStatistics';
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
import { WireEdit } from '../core/WireEdit';
import type { WireIssue } from '../core/WireEdit';
import {
  CircAlignMode,
  CircDistributeAxis,
  alignSelection,
  batchEditSelection,
  deleteSelection,
  distributeSelection,
  moveSelection,
  rotateSelection,
  sanitizeSelection,
  selectionSummary
} from '../core/CircSelectionOps';
import type {
  CircBatchEditOptions,
  CircEditResult,
  CircSelectionSummary,
  CircTransformResult
} from '../core/CircSelectionOps';
import {
  CircEditChip,
  componentsInRect,
  formatWireIssueSummary,
  formatWireText,
  hitWireIndex,
  hitWireVertex,
  midpointOfWire,
  rectFromPoints,
  snapPointToGrid,
  splitPointForWire
} from './CircEditUiSupport';
import type { WireVertexHit, WorldRect } from './CircEditUiSupport';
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
import {
  CircPdfExporter,
  CircPngSharer,
  CircPdfPrinter,
  CircTextExporter
} from './CircDocumentExport';
import type { PrintedPdfFile } from './CircDocumentExport';
import {
  CircPdfOptions,
  CircPrintOrientation,
  CircPrintPaper,
  CircPrintScaleMode,
  circPdfPageInfo
} from './CircPdfBuilder';
import type { CircPdfPageInfo } from './CircPdfBuilder';
import { CircDirectoryExporter } from './CircDirectoryExport';
import type { DirectoryExportResult } from './CircDirectoryExport';
import { CircJpegExporter } from './JpegCircuitExporter';
import { CircGifExporter } from './GifCircuitExporter';
import {
  CircBatchExporter,
  CircBatchFormat,
  CircBatchFrame,
  CircBatchItem
} from './BatchCircuitExporter';
import { SvgCircuitExporter } from './SvgCircuitExporter';
import { TikzCircuitExporter } from './TikzCircuitExporter';
import { SIM_SPEEDS, SimulationController } from './SimulationController';
import { PreferencesStore } from '../store/PreferencesStore';
import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { TruthTablePanel } from './TruthTablePanel';
import { TestVectorPanel } from './TestVectorPanel';
import { HexEditorPanel } from './HexEditorPanel';
import type { MemoryDefinition } from '../core/MemoryComponents';
import {
  CatalogEntry,
  EDIT_GRID,
  EditBox,
  defaultComponentAttributes,
  loadComponentCatalog,
  pointInEditBox
} from './CircEditSupport';
import { CircPropertyPanel } from './CircEditPanel';
import {
  DeviceGeometry,
  computeDeviceEditBox,
  computeDeviceGeometry
} from './CircDeviceGeometry';
import { paintDevice } from './CircDevicePainter';
import type { DevicePaintOptions } from './CircDevicePainter';
import { FavoritesCatalogPanel, CircLibraryManagerPanel } from './CircWorkflowPanels';
import { ComponentFavoritesStore } from '../store/ComponentFavoritesStore';
import {
  ANNOTATION_IMAGE,
  ANNOTATION_LIBRARY,
  ANNOTATION_TEXT,
  DEFAULT_COLOR,
  DEFAULT_HALIGN,
  DEFAULT_SCALE,
  DEFAULT_VALIGN,
  annotationBounds,
  annotationImageHeight,
  annotationImageSourceName,
  annotationImageWidth,
  imageAnnotationAttributes,
  isAnnotationComponent,
  isImageAnnotation,
  isTextAnnotation,
  isValidAnnotationColor,
  normalizeHAlign,
  normalizeImageScale,
  normalizeVAlign,
  parseAnnotationFont,
  textAnnotationAttributes
} from '../core/CircAnnotationSupport';
import type { AnnotationBounds, AnnotationFont } from '../core/CircAnnotationSupport';
import {
  PokeTarget,
  collectInstancePokeTargets,
  collectScopePokeTargets,
  describePokeTarget,
  isPokeableComponentName,
  pokeMappedComponent
} from '../core/CircPokeSupport';
import type { PokeResult } from '../core/CircPokeSupport';
import { buildCircuitTree } from '../core/CircuitTree';
import type { CircuitTreeNode } from '../core/CircuitTree';
import {
  buildHierarchyRows,
  buildHierarchyTree,
  findHierarchyNode,
  hierarchyScopeLines
} from '../core/HierarchyModel';
import type { HierarchyNode, HierarchyRow } from '../core/HierarchyModel';
import {
  addProjectLibrary,
  listProjectLibraries,
  removeProjectLibrary,
  setProjectMainCircuit
} from '../core/ProjectLibraryManager';
import type { LibraryInfo } from '../core/ProjectLibraryManager';
import { subscribeWideLayout } from './ResponsiveHelper';
import type { WideLayoutSubscription } from './ResponsiveHelper';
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

interface GifAnimationResult {
  bytes: Uint8Array;
  frameCount: number;
}

interface BatchDirectoryPayload {
  items: CircBatchItem[];
  baseName: string;
}

@Component
struct CircActionButton {
  label: string = '';
  highlighted: boolean = false;
  onTap: () => void = () => {};
  @StorageProp('wideLayout') wideLayout: boolean = false;

  build() {
    Column() {
      Text(this.label)
        .fontSize(13)
        .fontColor(this.highlighted ? '#0b1220' : '#cbd5e1')
        .fontWeight(this.highlighted ? 700 : 400)
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ top: 9, bottom: 9 })
        .backgroundColor(this.highlighted ? '#38bdf8' : '#111c2e')
        .borderRadius(9)
        .accessibilityText(this.label)
        .accessibilityLevel('yes')
        .onClick(() => {
          this.onTap();
        })
    }
    .width(this.wideLayout ? '12.5%' : '25%')
    .padding({ left: 3, right: 3, top: 3, bottom: 3 })
  }
}

interface SvgPathSample {
  points: number[];
  closed: boolean;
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
  @State lightMode: boolean = false;
  @State english: boolean = false;
  @State showPinValues: boolean = true;
  @State showWireValues: boolean = true;
  @State showGrid: boolean = true;
  @State snapToGridEnabled: boolean = true;
  @State gridSize: number = EDIT_GRID;
  @State editMode: boolean = false;
  @State catalogOpen: boolean = false;
  @State catalogEntries: CatalogEntry[] = [];
  @State catalogError: string = '';
  @State favoriteKeys: string[] = [];
  @State libraryPanelOpen: boolean = false;
  @State libraryRows: LibraryInfo[] = [];
  @State libraryStatus: string = '';
  private favoritesStore: ComponentFavoritesStore = new ComponentFavoritesStore();
  @State selectedIndex: number = -1;
  @State selectedIndices: number[] = [];
  @State selectedName: string = '';
  @State selectionSummaryText: string = '';
  @State multiSelectMode: boolean = false;
  @State wireToolMode: boolean = false;
  @State selectedWireIndex: number = -1;
  @State selectedWireText: string = '';
  @State wireIssueText: string = '导线诊断：-';
  @State wireIssueCount: number = 0;
  @State labelValue: string = '';
  @State facingValue: string = 'east';
  @State widthValue: string = '';
  @State inputsValue: string = '';
  @State canUndo: boolean = false;
  @State canRedo: boolean = false;
  @State historyPanelOpen: boolean = false;
  @State historyUndoLabels: string[] = [];
  @State historyRedoLabels: string[] = [];
  @State statsPanelOpen: boolean = false;
  @State statsLines: string[] = [];
  @State appearanceOpen: boolean = false;
  @State appearanceMode: string = APPEARANCE_CLASSIC;
  @State appearanceModeExplicit: boolean = false;
  @State appearanceSymbolLabel: string = '';
  @State appearancePins: AppearancePinEntry[] = [];
  @State appearanceSelectedPin: number = -1;
  @State appearancePinLabel: string = '';
  @State appearancePinPosition: string = 'auto';
  @State appearanceHasAppear: boolean = false;
  @State appearanceOverridesPresent: boolean = false;
  @State appearancePreview: string[] = [];
  @State appearanceMessage: string = '';
  @State appearanceShapes: AppearanceShape[] = [];
  @State appearanceShapeUnsupported: number = 0;
  @State appearanceSelectedShape: number = -1;
  @State appearanceEditX: string = '0';
  @State appearanceEditY: string = '0';
  @State appearanceEditWidth: string = '80';
  @State appearanceEditHeight: string = '60';
  @State appearanceEditRadius: string = '-1';
  @State appearanceEditPoints: string = '0,0 40,30 80,0';
  @State appearanceEditText: string = 'Label';
  @State appearanceEditStroke: string = '#000000';
  @State appearanceEditFill: string = '#ffffff';
  @State appearanceEditStrokeWidth: string = '1';
  @State appearanceEditFontFamily: string = 'SansSerif';
  @State appearanceEditFontSize: string = '12';
  @State appearanceEditFontStyle: string = 'plain';
  @State appearanceEditFontWeight: string = 'plain';
  @State appearanceEditTextAnchor: string = 'start';
  @State appearanceEditFacing: string = 'east';
  @State appearanceEditDir: string = 'in';
  @State appearanceEditPin: string = '0,0';
  @State appearanceEditPathD: string = 'M0,0 Q40,30 80,0';
  @State appearanceEditControlX: string = '40';
  @State appearanceEditControlY: string = '30';
  @State appearanceEditHref: string = '';
  @State appearanceEditScale: string = 'fit';
  @State hierarchyOpen: boolean = false;
  @State hierarchyRows: HierarchyRow[] = [];
  @State hierarchyBreadcrumb: string = '';
  @State hierarchyReadonly: boolean = false;
  @State hierarchyDetailLines: string[] = [];
  @State hierarchyPokeTargets: PokeTarget[] = [];
  @State hierarchyPokeValues: string[] = [];
  @State pokePanelOpen: boolean = false;
  @State pokePanelTitle: string = '';
  @State pokePanelTargets: PokeTarget[] = [];
  @State pokePanelValues: string[] = [];
  @State annotationPanelOpen: boolean = false;
  @State annotationMode: string = 'text';
  @State annotationEditIndex: number = -1;
  @State annotationTextValue: string = 'Text';
  @State annotationFontValue: string = 'SansSerif plain 12';
  @State annotationColorValue: string = '#000000';
  @State annotationHAlignValue: string = 'center';
  @State annotationVAlignValue: string = 'base';
  @State annotationImageSourceValue: string = '';
  @State annotationImageWidthValue: string = '80';
  @State annotationImageHeightValue: string = '60';
  @State annotationScaleValue: string = 'fit';
  @State mergeChooser: boolean = false;
  @State mergeCircuitNames: string[] = [];
  @State mergeSourceLabel: string = '';
  @State dirty: boolean = false;
  @State saveStateText: string = '已保存';
  @State showRecent: boolean = false;
  @State recentItems: RecentProject[] = [];
  @State optionsOpen: boolean = false;
  private optionsInitial: SimulationOptionsConfig = defaultSimulationOptions();
  @State printPanelOpen: boolean = false;
  @State printPaper: CircPrintPaper = CircPrintPaper.A4;
  @State printOrientation: CircPrintOrientation = CircPrintOrientation.AUTO;
  @State printScale: CircPrintScaleMode = CircPrintScaleMode.FIT_PAGE;
  @State exportOptionsOpen: boolean = false;
  @State exportScale: number = 1;
  @State gifDelayCentis: number = 50;
  @State gifAnimated: boolean = false;
  @State gifFrameCount: number = 12;
  @State gifUseHalfSteps: boolean = true;
  @State gifStepsPerFrame: number = 1;
  @State gifLoopForever: boolean = true;
  @State isWide: boolean = false;
  private wideSub: WideLayoutSubscription | null = null;

  onBack: () => void = () => {};
  initialProject: CircProject | null = null;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private appearanceCanvasCtx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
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
  private hierarchyRoot: HierarchyNode | null = null;
  private hierarchyScope: HierarchyNode | null = null;
  private hierarchyRootCircuit: string = '';
  private pokePanelSourceCircuit: string = '';
  private controller: SimulationController = new SimulationController();
  private preferencesStore: PreferencesStore = new PreferencesStore();
  private userChangedSpeed: boolean = false;
  private editor: CircProjectEditor | null = null;
  private merger: CircProjectMerger | null = null;
  private pendingMergeProject: CircProject | null = null;
  private historyActions: string[] = [];
  private redoActions: string[] = [];
  private historyLabels: string[] = [];
  private redoLabels: string[] = [];
  private catalogLoaded: boolean = false;
  private dragIndex: number = -1;
  private dragMoved: boolean = false;
  private dragLoc: CircPoint | null = null;
  private dragOrigX: number = 0;
  private dragOrigY: number = 0;
  private dragStartWorldX: number = 0;
  private dragStartWorldY: number = 0;
  private dragDeltaX: number = 0;
  private dragDeltaY: number = 0;
  private marqueeActive: boolean = false;
  private marqueeStart: CircPoint = { x: 0, y: 0 };
  private marqueeEnd: CircPoint = { x: 0, y: 0 };
  private wireAnchor: CircPoint | null = null;
  private wireDragFrom: CircPoint | null = null;
  private wireDragFromIndex: number = -1;
  private wireDragFromIsFrom: boolean = false;
  private wireSplitPoint: CircPoint | null = null;

  project: CircProject | null = null;
  circuit: CircCircuit | null = null;
  mapping: CircuitMappingResult | null = null;
  simulator: Simulator | null = null;
  simulation: SimulationResult | null = null;

  private wireNetIds: number[] = [];
  private wireColorCache: Map<number, string> = new Map<number, string>();
  private wireColorSim: SimulationResult | null = null;
  private ready: boolean = false;
  private viewFitted: boolean = false;
  private busy: boolean = false;
  private exportingImage: boolean = false;
  private exportingPdf: boolean = false;
  private exportingSvg: boolean = false;
  private exportingTikz: boolean = false;
  private exportingJpeg: boolean = false;
  private exportingGif: boolean = false;
  private exportingBatch: boolean = false;
  private sharingPng: boolean = false;
  private printingPdf: boolean = false;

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
    this.refreshPreferences();
    this.wideSub = subscribeWideLayout((wide: boolean): void => {
      this.isWide = wide;
    });
    this.openFavoritesStore();
    this.loadCatalog();
    this.ensureAutoSave();
    this.loadStoredRecentItems();
    this.loadInitialDocument();
  }

  onPageHide(): void {
    this.flushDraftForLifecycle('hide');
  }

  aboutToDisappear(): void {
    if (this.wideSub !== null) {
      this.wideSub.dispose();
      this.wideSub = null;
    }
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

  private refreshPreferences(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    this.preferencesStore.open(context);
    this.lightMode = resolveLightMode(this.preferencesStore, context);
    this.english = isEnglishLanguage(this.preferencesStore);
    this.showPinValues = this.preferencesStore.getShowPinValues();
    this.showWireValues = this.preferencesStore.getShowWireValues();
    this.showGrid = this.preferencesStore.getShowGrid();
    this.snapToGridEnabled = this.preferencesStore.getSnapToGrid();
    this.gridSize = this.preferencesStore.getGridSize();
    if (!this.userChangedSpeed) {
      this.applyPreferenceSpeed();
    }
    if (this.ready) {
      this.redraw();
    }
  }

  private applyPreferenceSpeed(): void {
    this.controller.setSpeedIndex(this.preferencesStore.getSimSpeedIndex());
    this.speedIndex = this.controller.speedIndex();
  }

  private palette(): PreferencePalette {
    return paletteFor(this.lightMode);
  }

  private screenBgColor(): string {
    return this.lightMode ? '#f1f5f9' : '#0b1220';
  }

  private cardColor(): string {
    return this.palette().card;
  }

  private textColor(): string {
    return this.palette().text;
  }

  private mutedColor(): string {
    return this.palette().muted;
  }

  private accentColor(): string {
    return this.lightMode ? '#0369a1' : '#7dd3fc';
  }

  private canvasBgColor(): string {
    return this.lightMode ? '#f8fafc' : BACKGROUND_COLOR;
  }

  private componentFillColor(): string {
    return this.palette().componentFill;
  }

  private labelColor(): string {
    return this.palette().label;
  }

  private wireFallbackColor(): string {
    return this.lightMode ? '#94a3b8' : '#475569';
  }

  private t(zh: string, en: string): string {
    return pickLocalized(this.english, zh, en);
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
      this.preferencesStore.getAutoSaveDelayMs(AUTO_SAVE_DELAY_MS),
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
      this.hierarchyOpen = false;
      this.circuitChooser = false;
      this.mergeChooser = false;
      this.catalogOpen = false;
      this.libraryPanelOpen = false;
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

  private openFavoritesStore(): void {
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      this.favoritesStore.open(context);
      this.favoriteKeys = this.favoritesStore.allKeys();
    } catch (err) {
      this.favoriteKeys = [];
    }
  }

  private toggleCatalogFavorite(entry: CatalogEntry): void {
    let added: boolean = false;
    try {
      added = this.favoritesStore.toggle(entry.library, entry.componentName);
    } catch (err) {
      this.status = '收藏失败：' + CircDocumentPanel.describe(err);
      return;
    }
    this.favoriteKeys = this.favoritesStore.allKeys();
    this.status = (added ? '已收藏 ' : '已取消收藏 ') + entry.componentName;
  }

  private refreshLibraryRows(): void {
    const project: CircProject | null = this.project;
    this.libraryRows = project !== null ? listProjectLibraries(project) : [];
  }

  private projectCircuitNames(): string[] {
    const project: CircProject | null = this.project;
    return project !== null ? project.circuitNames() : [];
  }

  private projectMainName(): string {
    const project: CircProject | null = this.project;
    return project !== null ? project.mainName : '';
  }

  private librarySummary(): string {
    const project: CircProject | null = this.project;
    if (project === null) {
      return '';
    }
    const mainText: string = project.mainName.length > 0 ? project.mainName : '-';
    return '当前 ' + project.libraries.length + ' 个库，主电路：' + mainText;
  }

  openLibraryManager(): void {
    if (this.project === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    this.stopAuto();
    this.cancelEditDrag();
    this.hierarchyOpen = false;
    this.circuitChooser = false;
    this.mergeChooser = false;
    this.catalogOpen = false;
    this.optionsOpen = false;
    this.showRecent = false;
    this.printPanelOpen = false;
    this.refreshLibraryRows();
    this.libraryStatus = this.librarySummary();
    this.libraryPanelOpen = true;
    this.redraw();
  }

  private closeLibraryManager(): void {
    this.libraryPanelOpen = false;
    this.redraw();
  }

  private handleAddLibrary(canonical: string): void {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.libraryStatus = '没有可用的电路工程';
      return;
    }
    let id: string = '';
    try {
      id = addProjectLibrary(project, canonical);
    } catch (err) {
      this.libraryStatus = '添加失败：' + CircDocumentPanel.describe(err);
      this.status = this.libraryStatus;
      this.redraw();
      return;
    }
    this.refreshLibraryRows();
    const message: string = '已添加库 #' + canonical + '（id=' + id + '）';
    this.rebuildAfterEdit(message);
    this.libraryStatus = message + ' · ' + this.librarySummary();
  }

  private handleRemoveLibrary(libraryName: string): void {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.libraryStatus = '没有可用的电路工程';
      return;
    }
    try {
      removeProjectLibrary(project, libraryName);
    } catch (err) {
      this.libraryStatus = '删除失败：' + CircDocumentPanel.describe(err);
      this.status = this.libraryStatus;
      this.redraw();
      return;
    }
    this.refreshLibraryRows();
    const message: string = '已删除库 ' + libraryName;
    this.rebuildAfterEdit(message);
    this.libraryStatus = message + ' · ' + this.librarySummary();
  }

  private handleSetMainCircuit(circuitName: string): void {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.libraryStatus = '没有可用的电路工程';
      return;
    }
    try {
      setProjectMainCircuit(project, circuitName);
    } catch (err) {
      this.libraryStatus = '设置失败：' + CircDocumentPanel.describe(err);
      this.status = this.libraryStatus;
      this.redraw();
      return;
    }
    this.refreshLibraryRows();
    const message: string = '已将 ' + circuitName + ' 设为主电路';
    this.rebuildAfterEdit(message);
    this.libraryStatus = message + ' · ' + this.librarySummary();
  }

  private openSimulationOptions(): void {
    this.printPanelOpen = false;
    if (this.project === null || this.circuit === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    this.stopAuto();
    this.cancelEditDrag();
    this.hierarchyOpen = false;
    this.circuitChooser = false;
    this.mergeChooser = false;
    this.catalogOpen = false;
    this.libraryPanelOpen = false;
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
    this.hierarchyOpen = false;
    this.circuitChooser = false;
    this.optionsOpen = false;
    this.libraryPanelOpen = false;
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

  private recordEditAction(label: string = '编辑'): void {
    this.historyActions.push(ACTION_EDIT);
    this.historyLabels.push(label);
    this.redoActions.length = 0;
    this.redoLabels.length = 0;
    this.syncHistoryState();
    if (this.historyPanelOpen) {
      this.refreshHistoryLabels();
    }
  }

  private clearWireSelection(): void {
    this.selectedWireIndex = -1;
    this.selectedWireText = '';
    this.wireSplitPoint = null;
  }

  private clearSelection(): void {
    this.selectedIndices = [];
    this.selectedIndex = -1;
    this.selectedName = '';
    this.selectionSummaryText = '';
    this.labelValue = '';
    this.facingValue = 'east';
    this.widthValue = '';
    this.inputsValue = '';
    this.clearWireSelection();
  }

  private cancelEditDrag(): void {
    this.dragIndex = -1;
    this.dragMoved = false;
    this.dragLoc = null;
    this.dragDeltaX = 0;
    this.dragDeltaY = 0;
    this.marqueeActive = false;
    this.wireDragFrom = null;
    this.wireDragFromIndex = -1;
    this.wireDragFromIsFrom = false;
  }

  private refreshSelectionFields(): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || this.selectedIndex < 0 ||
      this.selectedIndex >= circuit.components.length) {
      this.selectedName = '';
      this.labelValue = '';
      this.facingValue = 'east';
      this.widthValue = '';
      this.inputsValue = '';
      return;
    }
    const component: CircComponent = circuit.components[this.selectedIndex];
    this.selectedName = component.name;
    this.labelValue = CircDocumentPanel.attr(component, 'label', '');
    this.facingValue = CircDocumentPanel.attr(component, 'facing', 'east');
    this.widthValue = CircDocumentPanel.attr(component, 'width', '');
    this.inputsValue = CircDocumentPanel.attr(component, 'inputs', '');
  }

  /** Re-sanitizes component and wire selections against the current circuit. */
  private updateSelectionState(): void {
    const circuit: CircCircuit | null = this.circuit;
    const sanitized: number[] = circuit !== null ?
      sanitizeSelection(circuit.components.length, this.selectedIndices) : [];
    this.selectedIndices = sanitized;
    if (sanitized.length === 1) {
      this.selectedIndex = sanitized[0];
      this.refreshSelectionFields();
      this.selectionSummaryText = '已选 1 个组件';
    } else if (sanitized.length > 1 && circuit !== null) {
      this.selectedIndex = -1;
      this.selectedName = '';
      this.labelValue = '';
      this.facingValue = 'east';
      this.widthValue = '';
      this.inputsValue = '';
      const summary: CircSelectionSummary = selectionSummary(circuit, sanitized);
      this.selectionSummaryText = '已选 ' + summary.count + ' 个组件';
    } else {
      this.selectedIndex = -1;
      this.selectedName = '';
      this.labelValue = '';
      this.facingValue = 'east';
      this.widthValue = '';
      this.inputsValue = '';
      this.selectionSummaryText = '';
    }
    if (circuit !== null) {
      if (this.selectedWireIndex >= circuit.wires.length || this.selectedWireIndex < 0) {
        this.clearWireSelection();
      } else {
        this.selectedWireText = '导线 #' + this.selectedWireIndex + ' ' +
          formatWireText(circuit.wires[this.selectedWireIndex]);
      }
    } else {
      this.clearWireSelection();
    }
  }

  private selectComponent(index: number): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      this.clearSelection();
      return;
    }
    this.selectedIndices = [index];
    this.selectedIndex = index;
    this.clearWireSelection();
    this.refreshSelectionFields();
    this.selectionSummaryText = '已选 1 个组件';
  }

  private toggleMultiSelection(index: number): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      return;
    }
    const next: number[] = this.selectedIndices.slice();
    const position: number = next.indexOf(index);
    if (position >= 0) {
      next.splice(position, 1);
    } else {
      next.push(index);
    }
    this.selectedIndices = sanitizeSelection(circuit.components.length, next);
    this.clearWireSelection();
    this.updateSelectionState();
  }

  private selectWire(index: number, tapPoint: CircPoint): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || index < 0 || index >= circuit.wires.length) {
      this.clearWireSelection();
      return;
    }
    this.clearSelection();
    this.selectedWireIndex = index;
    const wire: CircWire = circuit.wires[index];
    this.wireSplitPoint = splitPointForWire(wire, tapPoint, EDIT_GRID);
    this.selectedWireText = '导线 #' + index + ' ' + formatWireText(wire);
  }

  private wireHitTolerance(): number {
    return Math.max(8, 14 / Math.max(0.1, this.zoom));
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
      this.multiSelectMode = false;
      this.wireToolMode = false;
      this.wireAnchor = null;
      this.clearSelection();
    } else {
      this.stopAuto();
      this.refreshWireDiagnostics();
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
    if (this.catalogOpen) {
      this.libraryPanelOpen = false;
    }
    this.cancelEditDrag();
    this.redraw();
  }

  private componentGeometry(component: CircComponent, index: number): DeviceGeometry {
    const facingOverride: string = component.name === 'Pin' ? this.pinFacing(component, index) : '';
    return computeDeviceGeometry(component, facingOverride, false);
  }

  private componentEditBox(component: CircComponent, loc: CircPoint,
    index: number): EditBox {
    const facingOverride: string = component.name === 'Pin' ? this.pinFacing(component, index) : '';
    return computeDeviceEditBox(component, loc, facingOverride, false);
  }

  private hitComponent(point: CircPoint): number {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return -1;
    }
    for (let i: number = circuit.components.length - 1; i >= 0; i--) {
      const component: CircComponent = circuit.components[i];
      if (isAnnotationComponent(component)) {
        const bounds: AnnotationBounds | null = annotationBounds(component,
          component.loc.x, component.loc.y);
        if (bounds !== null && point.x >= bounds.minX && point.x <= bounds.maxX &&
          point.y >= bounds.minY && point.y <= bounds.maxY) {
          return i;
        }
        continue;
      }
      const box: EditBox = this.componentEditBox(component, component.loc, i);
      if (pointInEditBox(point, box)) {
        return i;
      }
    }
    return -1;
  }

  private beginEditTouch(sx: number, sy: number): void {
    this.cancelEditDrag();
    const point: CircPoint = this.toWorld(sx, sy);
    if (this.wireToolMode) {
      const circuit: CircCircuit | null = this.circuit;
      if (circuit !== null) {
        const vertex: WireVertexHit | null =
          hitWireVertex(circuit.wires, point, this.wireHitTolerance());
        if (vertex !== null) {
          this.wireDragFrom = vertex.point;
          this.wireDragFromIndex = vertex.wireIndex;
          this.wireDragFromIsFrom = vertex.from;
        }
      }
      return;
    }
    const hit: number = this.hitComponent(point);
    if (hit < 0) {
      if (this.multiSelectMode) {
        this.marqueeActive = true;
        this.marqueeStart = point;
        this.marqueeEnd = point;
        this.redraw();
      }
      return;
    }
    if (!this.multiSelectMode || this.selectedIndices.indexOf(hit) < 0) {
      if (!this.multiSelectMode) {
        this.selectComponent(hit);
      }
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit !== null && hit < circuit.components.length) {
      const component: CircComponent = circuit.components[hit];
      this.dragIndex = hit;
      this.dragMoved = false;
      this.dragLoc = null;
      this.dragDeltaX = 0;
      this.dragDeltaY = 0;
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
    const nx: number = this.snapNumber(this.dragOrigX + (point.x - this.dragStartWorldX));
    const ny: number = this.snapNumber(this.dragOrigY + (point.y - this.dragStartWorldY));
    const dx: number = nx - this.dragOrigX;
    const dy: number = ny - this.dragOrigY;
    this.dragMoved = dx !== 0 || dy !== 0;
    if (this.dragMoved && this.multiSelectMode && this.selectedIndices.indexOf(this.dragIndex) < 0) {
      const circuit: CircCircuit | null = this.circuit;
      if (circuit !== null) {
        const next: number[] = this.selectedIndices.slice();
        next.push(this.dragIndex);
        this.selectedIndices = sanitizeSelection(circuit.components.length, next);
        this.clearWireSelection();
        this.updateSelectionState();
      }
    }
    this.dragDeltaX = dx;
    this.dragDeltaY = dy;
    if (this.dragLoc === null || this.dragLoc.x !== nx || this.dragLoc.y !== ny) {
      this.dragLoc = { x: nx, y: ny };
      this.redraw();
    }
  }

  private finishEditDrag(): void {
    const index: number = this.dragIndex;
    const moved: boolean = this.dragMoved;
    const loc: CircPoint | null = this.dragLoc;
    const dx: number = this.dragDeltaX;
    const dy: number = this.dragDeltaY;
    const selection: number[] = this.selectedIndices.slice();
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    this.cancelEditDrag();
    if (!moved || loc === null || index < 0 || editor === null) {
      this.redraw();
      return;
    }
    try {
      if (selection.length > 1 && selection.indexOf(index) >= 0 && circuit !== null) {
        const result: CircTransformResult = moveSelection(circuit, selection, dx, dy);
        if (result.movedComponents > 0 && editor.applyCircuitEdit(result.circuit)) {
          this.recordEditAction('移动组件');
          this.rebuildAfterEdit('已移动 ' + result.movedComponents + ' 个组件');
        } else {
          this.redraw();
        }
      } else if (editor.moveComponent(index, loc.x, loc.y)) {
        this.recordEditAction('移动组件');
        this.rebuildAfterEdit('已移动组件 #' + index);
      } else {
        this.redraw();
      }
    } catch (err) {
      this.status = '移动失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private updateMarquee(sx: number, sy: number): void {
    if (!this.marqueeActive) {
      return;
    }
    const point: CircPoint = this.toWorld(sx, sy);
    if (this.marqueeEnd.x !== point.x || this.marqueeEnd.y !== point.y) {
      this.marqueeEnd = point;
      this.redraw();
    }
  }

  private finishMarquee(): void {
    const started: boolean = this.marqueeActive;
    const start: CircPoint = this.marqueeStart;
    const end: CircPoint = this.marqueeEnd;
    const circuit: CircCircuit | null = this.circuit;
    this.cancelEditDrag();
    if (!started || circuit === null) {
      this.redraw();
      return;
    }
    const rect: WorldRect = rectFromPoints(start, end);
    const inside: number[] = componentsInRect(circuit, rect);
    if (inside.length === 0) {
      if (!this.multiSelectMode) {
        this.clearSelection();
      }
      this.status = '框选未命中组件';
      this.redraw();
      return;
    }
    let next: number[] = inside;
    if (this.multiSelectMode) {
      next = this.selectedIndices.slice();
      for (let i: number = 0; i < inside.length; i++) {
        if (next.indexOf(inside[i]) < 0) {
          next.push(inside[i]);
        }
      }
    }
    this.selectedIndices = sanitizeSelection(circuit.components.length, next);
    this.clearWireSelection();
    this.updateSelectionState();
    this.status = '已选中 ' + this.selectedIndices.length + ' 个组件';
    this.redraw();
  }

  private handleEditTap(sx: number, sy: number): void {
    if (this.wireToolMode) {
      this.handleWireTap(sx, sy);
      return;
    }
    const point: CircPoint = this.toWorld(sx, sy);
    const hit: number = this.hitComponent(point);
    if (hit >= 0) {
      if (this.multiSelectMode) {
        this.toggleMultiSelection(hit);
      } else {
        this.selectComponent(hit);
      }
      this.redraw();
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    const wireHit: number = circuit !== null ?
      hitWireIndex(circuit.wires, point, this.wireHitTolerance()) : -1;
    if (wireHit >= 0) {
      this.selectWire(wireHit, point);
    } else {
      this.clearSelection();
    }
    this.redraw();
  }

  private handleWireTap(sx: number, sy: number): void {
    const circuit: CircCircuit | null = this.circuit;
    const editor: CircProjectEditor | null = this.editor;
    if (circuit === null || editor === null) {
      return;
    }
    const point: CircPoint = this.toWorld(sx, sy);
    const wireHit: number = hitWireIndex(circuit.wires, point, this.wireHitTolerance());
    if (wireHit >= 0 && this.wireAnchor === null) {
      this.selectWire(wireHit, point);
      this.redraw();
      return;
    }
    const snapped: CircPoint = this.snapPoint(point);
    if (this.wireAnchor === null) {
      this.wireAnchor = snapped;
      this.status = '连线起点 ' + WireEdit.formatPoint(snapped) + '，请点击终点';
      this.redraw();
      return;
    }
    const anchor: CircPoint = this.wireAnchor;
    if (WireEdit.pointEquals(anchor, snapped)) {
      this.status = '终点不能与起点重合';
      this.redraw();
      return;
    }
    if (!WireEdit.isOrthogonal(anchor, snapped)) {
      this.status = '导线需水平或垂直（起点 ' + WireEdit.formatPoint(anchor) + '）';
      this.redraw();
      return;
    }
    try {
      const index: number = editor.addWire(anchor, snapped);
      this.recordEditAction('添加导线');
      this.wireAnchor = null;
      this.clearSelection();
      this.selectedWireIndex = index;
      this.selectedWireText = '导线 #' + index + ' ' +
        formatWireText(circuit.wires[index]);
      this.rebuildAfterEdit('已添加导线 #' + index);
    } catch (err) {
      this.status = '添加导线失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private finishWireVertexDrag(): void {
    const from: CircPoint | null = this.wireDragFrom;
    const wireIndex: number = this.wireDragFromIndex;
    const fromIsFrom: boolean = this.wireDragFromIsFrom;
    const target: CircPoint = this.snapPoint(this.toWorld(this.lastX, this.lastY));
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    this.cancelEditDrag();
    if (from === null || editor === null || circuit === null) {
      this.redraw();
      return;
    }
    if (WireEdit.pointEquals(from, target)) {
      this.status = '导线端点未移动';
      this.redraw();
      return;
    }
    let sharedCount: number = 0;
    for (let i: number = 0; i < circuit.wires.length; i++) {
      const wire: CircWire = circuit.wires[i];
      if (WireEdit.pointEquals(wire.from, from) || WireEdit.pointEquals(wire.to, from)) {
        sharedCount++;
      }
    }
    try {
      let changed: boolean = false;
      if (sharedCount <= 1 && wireIndex >= 0 && wireIndex < circuit.wires.length) {
        changed = editor.moveWireEndpoint(wireIndex, fromIsFrom, target);
      } else {
        changed = editor.moveWireVertex(from, target);
      }
      if (changed) {
        this.recordEditAction('移动导线');
        this.selectedWireIndex = wireIndex >= 0 && wireIndex < circuit.wires.length ?
          wireIndex : this.selectedWireIndex;
        this.rebuildAfterEdit('已移动导线端点至 ' + WireEdit.formatPoint(target));
      } else {
        this.status = '导线端点未移动';
        this.redraw();
      }
    } catch (err) {
      this.status = '移动导线端点失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private deleteSelectedWire(): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null || this.selectedWireIndex < 0 ||
      this.selectedWireIndex >= circuit.wires.length) {
      this.status = '请先选择一条导线';
      return;
    }
    const removed: number = this.selectedWireIndex;
    try {
      if (editor.deleteWire(removed)) {
        this.recordEditAction('删除导线');
        this.clearWireSelection();
        this.rebuildAfterEdit('已删除导线 #' + removed);
      }
    } catch (err) {
      this.status = '删除导线失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private splitSelectedWire(): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null || this.selectedWireIndex < 0 ||
      this.selectedWireIndex >= circuit.wires.length) {
      this.status = '请先选择一条导线';
      return;
    }
    const index: number = this.selectedWireIndex;
    const wire: CircWire = circuit.wires[index];
    let point: CircPoint | null = this.wireSplitPoint;
    if (point === null || !WireEdit.isStrictlyInside(wire, point)) {
      point = midpointOfWire(wire);
    }
    if (point === null) {
      this.status = '该导线太短，无法在内部添加拐点';
      return;
    }
    const splitAt: CircPoint = point;
    try {
      if (editor.splitWire(index, splitAt)) {
        this.recordEditAction('拆分导线');
        this.wireSplitPoint = null;
        this.selectedWireIndex = index;
        this.rebuildAfterEdit('已在 ' + WireEdit.formatPoint(splitAt) + ' 拆分导线 #' + index);
      }
    } catch (err) {
      this.status = '拆分导线失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private simplifyCollinearWires(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null) {
      this.status = '没有可编辑的电路';
      return;
    }
    try {
      if (editor.simplifyCollinear()) {
        this.recordEditAction('合并共线导线');
        this.clearWireSelection();
        this.rebuildAfterEdit('已合并共线导线');
      } else {
        this.status = '没有可合并的共线导线';
        this.redraw();
      }
    } catch (err) {
      this.status = '合并导线失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private refreshWireDiagnostics(): void {
    const editor: CircProjectEditor | null = this.editor;
    let issues: WireIssue[] = [];
    if (editor !== null) {
      try {
        issues = editor.diagnoseWires();
      } catch (err) {
        issues = [];
      }
    }
    this.wireIssueCount = issues.length;
    this.wireIssueText = formatWireIssueSummary(issues);
  }

  private wireDiagnosticSuffix(): string {
    return this.wireIssueCount > 0 ? '；' + this.wireIssueText : '';
  }

  private toggleMultiSelectMode(): void {
    if (!this.editMode) {
      this.status = '请先进入编辑模式';
      return;
    }
    this.multiSelectMode = !this.multiSelectMode;
    this.cancelEditDrag();
    this.status = this.multiSelectMode ?
      '多选模式：点击组件切换选择，空白处拖拽框选' : '单选模式';
    this.redraw();
  }

  private toggleWireToolMode(): void {
    if (!this.editMode) {
      this.status = '请先进入编辑模式';
      return;
    }
    this.wireToolMode = !this.wireToolMode;
    this.cancelEditDrag();
    this.wireAnchor = null;
    this.status = this.wireToolMode ?
      '连线工具：点击两点添加导线，拖拽端点移动，点选导线后操作' : '已退出连线工具';
    this.redraw();
  }

  private applyComponentEdits(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null || this.selectedIndex < 0) {
      this.status = '请先选择一个组件';
      return;
    }
    if (this.isSelectedAnnotation()) {
      this.openEditAnnotationSelection();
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
        this.recordEditAction('编辑属性');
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
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    const indices: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (indices.length === 0) {
      this.status = '请先选择一个组件';
      return;
    }
    try {
      if (indices.length === 1) {
        if (editor.rotateComponent(indices[0])) {
          this.recordEditAction('旋转组件');
          this.rebuildAfterEdit('已旋转组件 #' + indices[0]);
        }
      } else {
        const updated: CircCircuit = rotateSelection(circuit, indices);
        if (editor.applyCircuitEdit(updated)) {
          this.recordEditAction('旋转组件');
          this.rebuildAfterEdit('已旋转 ' + indices.length + ' 个组件');
        }
      }
    } catch (err) {
      this.status = '旋转失败：' + CircDocumentPanel.describe(err);
    }
  }

  private deleteSelected(): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    const indices: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (indices.length === 0) {
      this.status = '请先选择一个组件';
      return;
    }
    try {
      if (indices.length === 1) {
        const removed: number = indices[0];
        if (editor.deleteComponent(removed)) {
          this.recordEditAction('删除组件');
          this.clearSelection();
          this.rebuildAfterEdit('已删除组件 #' + removed);
        }
      } else {
        const updated: CircCircuit = deleteSelection(circuit, indices);
        if (editor.applyCircuitEdit(updated)) {
          this.recordEditAction('删除组件');
          const count: number = indices.length;
          this.clearSelection();
          this.rebuildAfterEdit('已删除 ' + count + ' 个组件');
        }
      }
    } catch (err) {
      this.status = '删除失败：' + CircDocumentPanel.describe(err);
    }
  }

  private alignSelectionAction(mode: CircAlignMode, label: string): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    const indices: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (indices.length < 2) {
      this.status = '对齐至少需要选择两个组件';
      return;
    }
    try {
      const result: CircTransformResult = alignSelection(circuit, indices, mode, EDIT_GRID);
      if (result.movedComponents === 0) {
        this.status = '对齐后位置没有变化';
        this.redraw();
        return;
      }
      if (editor.applyCircuitEdit(result.circuit)) {
        this.recordEditAction('对齐组件');
        this.rebuildAfterEdit('已' + label + ' ' + result.movedComponents + ' 个组件');
      }
    } catch (err) {
      this.status = '对齐失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private distributeSelectionAction(axis: CircDistributeAxis, label: string): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    const indices: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (indices.length < 3) {
      this.status = '分布至少需要选择三个组件';
      return;
    }
    try {
      const result: CircTransformResult =
        distributeSelection(circuit, indices, axis, EDIT_GRID);
      if (result.movedComponents === 0) {
        this.status = '分布后位置没有变化';
        this.redraw();
        return;
      }
      if (editor.applyCircuitEdit(result.circuit)) {
        this.recordEditAction('分布组件');
        this.rebuildAfterEdit('已' + label + ' ' + result.movedComponents + ' 个组件');
      }
    } catch (err) {
      this.status = '分布失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private moveSelectionBy(dx: number, dy: number): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    const indices: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (indices.length === 0) {
      this.status = '请先选择组件';
      return;
    }
    try {
      const result: CircTransformResult = moveSelection(circuit, indices, dx, dy);
      if (result.movedComponents === 0) {
        this.status = '位置没有变化';
        this.redraw();
        return;
      }
      if (editor.applyCircuitEdit(result.circuit)) {
        this.recordEditAction('移动组件');
        this.rebuildAfterEdit('已移动 ' + result.movedComponents + ' 个组件');
      }
    } catch (err) {
      this.status = '移动失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private applyBatchFacing(facing: string): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    const indices: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (indices.length < 2) {
      this.status = '批量属性至少需要选择两个组件';
      return;
    }
    try {
      const options: CircBatchEditOptions = { facing: facing };
      const result: CircEditResult = batchEditSelection(circuit, indices, options);
      if (result.report.changedComponents === 0) {
        this.status = '批量朝向没有变化（跳过 ' + result.report.skippedComponents + ' 个）';
        this.redraw();
        return;
      }
      if (editor.applyCircuitEdit(result.circuit)) {
        this.recordEditAction('批量朝向');
        this.rebuildAfterEdit('已批量设置 ' + result.report.changedComponents +
          ' 个组件朝向为 ' + facing);
      }
    } catch (err) {
      this.status = '批量属性失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private bringSelectedToFront(): void {
    this.reorderSelected(true);
  }

  private sendSelectedToBack(): void {
    this.reorderSelected(false);
  }

  private reorderSelected(front: boolean): void {
    const editor: CircProjectEditor | null = this.editor;
    const circuit: CircCircuit | null = this.circuit;
    if (editor === null || circuit === null) {
      this.status = '请先加载并进入编辑模式';
      return;
    }
    const selection: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (selection.length === 0) {
      this.status = '请先选择组件';
      return;
    }
    try {
      const result: CircZOrderResult = front ?
        bringToFront(circuit, selection) : sendToBack(circuit, selection);
      if (!result.changed) {
        this.status = front ? '所选组件已在最前' : '所选组件已在最后';
        return;
      }
      if (!editor.applyCircuitEdit(result.circuit)) {
        this.status = '层级调整失败';
        return;
      }
      this.recordEditAction(front ? '置顶组件' : '置底组件');
      this.selectedIndices = result.selectedIndices;
      this.rebuildAfterEdit(front ? '已置顶 ' + selection.length + ' 个组件' :
        '已置底 ' + selection.length + ' 个组件');
    } catch (err) {
      this.status = '层级调整失败：' + CircDocumentPanel.describe(err);
      this.redraw();
    }
  }

  private openHistoryPanel(): void {
    this.historyPanelOpen = true;
    this.hierarchyOpen = false;
    this.statsPanelOpen = false;
    this.mergeChooser = false;
    this.libraryPanelOpen = false;
    this.circuitChooser = false;
    this.catalogOpen = false;
    this.showRecent = false;
    this.printPanelOpen = false;
    this.optionsOpen = false;
    this.refreshHistoryLabels();
    this.redraw();
  }

  private refreshHistoryLabels(): void {
    this.historyUndoLabels = this.historyLabels.slice().reverse();
    this.historyRedoLabels = this.redoLabels.slice().reverse();
  }

  private jumpHistorySteps(steps: number, undoing: boolean): void {
    for (let i: number = 0; i < steps; i++) {
      if (undoing) {
        if (this.historyActions.length === 0) {
          break;
        }
        this.undoEdit();
      } else {
        if (this.redoActions.length === 0) {
          break;
        }
        this.redoEdit();
      }
    }
    this.refreshHistoryLabels();
  }

  private clearHistoryAction(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null) {
      this.status = '没有可清空的编辑历史';
      return;
    }
    editor.clearHistory();
    if (this.merger !== null) {
      this.merger.clearHistory();
    }
    this.historyActions.length = 0;
    this.redoActions.length = 0;
    this.historyLabels.length = 0;
    this.redoLabels.length = 0;
    this.syncHistoryState();
    this.refreshHistoryLabels();
    this.status = '已清空编辑历史（当前电路与自动保存状态保持不变）';
  }

  private openStatsPanel(): void {
    const project: CircProject | null = this.project;
    const circuit: CircCircuit | null = this.circuit;
    if (project === null || circuit === null) {
      this.status = '没有可统计的电路';
      return;
    }
    try {
      const stats: CircuitStats = computeCircuitStats(project, circuit);
      this.statsLines = formatCircuitStats(stats);
    } catch (err) {
      this.status = '统计失败：' + CircDocumentPanel.describe(err);
      return;
    }
    this.hierarchyOpen = false;
    this.statsPanelOpen = true;
    this.historyPanelOpen = false;
    this.mergeChooser = false;
    this.libraryPanelOpen = false;
    this.circuitChooser = false;
    this.catalogOpen = false;
    this.showRecent = false;
    this.printPanelOpen = false;
    this.optionsOpen = false;
    this.appearanceOpen = false;
    this.redraw();
  }

  private refreshAppearancePanel(): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    const state: AppearanceState = readCircuitAppearance(circuit);
    this.appearanceMode = state.mode;
    this.appearanceModeExplicit = state.modeExplicit;
    this.appearanceSymbolLabel = state.symbolLabel;
    this.appearancePins = state.pins.slice();
    this.appearanceHasAppear = state.hasCustomAppearXml;
    this.appearanceOverridesPresent = state.hasOverrides;
    const shapesState: AppearanceShapesState = readAppearanceShapes(circuit);
    this.appearanceShapes = copyAppearanceShapes(shapesState.shapes);
    this.appearanceShapeUnsupported = shapesState.unsupportedCount;
    if (this.appearanceSelectedShape >= this.appearanceShapes.length) {
      this.appearanceSelectedShape = this.appearanceShapes.length - 1;
    }
    if (this.appearanceSelectedShape >= 0 &&
      this.appearanceSelectedShape < this.appearanceShapes.length) {
      this.loadAppearanceShapeFields(this.appearanceShapes[this.appearanceSelectedShape]);
    }
    this.appearancePreview = previewAppearanceLines(circuit);
    let selectedFound: boolean = false;
    for (let i: number = 0; i < this.appearancePins.length; i++) {
      if (this.appearancePins[i].index === this.appearanceSelectedPin) {
        selectedFound = true;
        this.appearancePinLabel = this.appearancePins[i].labelOverride;
        this.appearancePinPosition = this.appearancePins[i].position;
      }
    }
    if (!selectedFound) {
      if (this.appearancePins.length > 0) {
        this.appearanceSelectedPin = this.appearancePins[0].index;
        this.appearancePinLabel = this.appearancePins[0].labelOverride;
        this.appearancePinPosition = this.appearancePins[0].position;
      } else {
        this.appearanceSelectedPin = -1;
        this.appearancePinLabel = '';
        this.appearancePinPosition = 'auto';
      }
    }
  }

  private openAppearancePanel(): void {
    if (this.project === null || this.circuit === null) {
      this.status = '没有可用的电路工程';
      return;
    }
    this.hierarchyOpen = false;
    this.statsPanelOpen = false;
    this.historyPanelOpen = false;
    this.mergeChooser = false;
    this.libraryPanelOpen = false;
    this.circuitChooser = false;
    this.catalogOpen = false;
    this.showRecent = false;
    this.printPanelOpen = false;
    this.optionsOpen = false;
    this.exportOptionsOpen = false;
    this.appearanceMessage = '';
    this.appearanceOpen = true;
    this.refreshAppearancePanel();
    this.redraw();
  }

  private applyAppearanceCircuit(updated: CircCircuit, label: string, message: string): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null) {
      this.status = '当前文档尚未就绪';
      return;
    }
    try {
      if (editor.applyCircuitEdit(updated)) {
        this.recordEditAction(label);
        this.rebuildAfterEdit(message);
        this.refreshAppearancePanel();
      } else {
        this.status = '外观没有变化';
      }
    } catch (err) {
      this.status = '外观更新失败：' + CircDocumentPanel.describe(err);
    }
  }

  private setAppearanceMode(mode: string): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return;
    }
    const label: string = mode === APPEARANCE_CLASSIC ? '经典' : 'Evolution';
    this.applyAppearanceCircuit(withAppearanceMode(circuit, mode), '切换外观模式',
      '已切换外观模式：' + label);
  }

  private selectAppearancePin(index: number): void {
    this.appearanceSelectedPin = index;
    for (let i: number = 0; i < this.appearancePins.length; i++) {
      if (this.appearancePins[i].index === index) {
        this.appearancePinLabel = this.appearancePins[i].labelOverride;
        this.appearancePinPosition = this.appearancePins[i].position;
        return;
      }
    }
    this.appearancePinLabel = '';
    this.appearancePinPosition = 'auto';
  }

  private cycleAppearancePinPosition(): void {
    let next: number = 0;
    for (let i: number = 0; i < APPEARANCE_POSITIONS.length; i++) {
      if (APPEARANCE_POSITIONS[i] === this.appearancePinPosition) {
        next = (i + 1) % APPEARANCE_POSITIONS.length;
        break;
      }
    }
    this.appearancePinPosition = APPEARANCE_POSITIONS[next];
  }

  private applyAppearanceOverrides(): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return;
    }
    const labels: Map<number, string> = new Map<number, string>();
    const positions: Map<number, string> = new Map<number, string>();
    for (let i: number = 0; i < this.appearancePins.length; i++) {
      const entry: AppearancePinEntry = this.appearancePins[i];
      let labelValue: string = entry.labelOverride;
      let positionValue: string = entry.position;
      if (entry.index === this.appearanceSelectedPin) {
        labelValue = this.appearancePinLabel.trim();
        positionValue = this.appearancePinPosition;
      }
      if (labelValue.length > 0) {
        labels.set(entry.index, labelValue);
      }
      if (positionValue !== 'auto') {
        positions.set(entry.index, positionValue);
      }
    }
    const updated: CircCircuit = withAppearanceOverrides(circuit, this.appearanceSymbolLabel,
      labels, positions);
    this.applyAppearanceCircuit(updated, '编辑外观覆盖', '已保存外观覆盖');
  }

  private resetAppearanceDefaults(): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return;
    }
    this.appearanceSymbolLabel = '';
    this.appearanceSelectedPin = -1;
    this.appearancePinLabel = '';
    this.appearancePinPosition = 'auto';
    this.appearanceSelectedShape = -1;
    this.appearanceShapes = [];
    this.applyAppearanceCircuit(resetAppearance(circuit), '重置默认外观', '已重置为默认外观');
    this.drawAppearancePreview();
  }

  private loadAppearanceShapeFields(shape: AppearanceShape): void {
    this.appearanceEditX = String(shape.x);
    this.appearanceEditY = String(shape.y);
    this.appearanceEditWidth = String(shape.width);
    this.appearanceEditHeight = String(shape.height);
    this.appearanceEditRadius = String(shape.cornerRadius);
    this.appearanceEditPoints = shape.points;
    this.appearanceEditText = shape.text;
    this.appearanceEditStroke = shape.stroke;
    this.appearanceEditFill = shape.fill;
    this.appearanceEditStrokeWidth = String(shape.strokeWidth);
    this.appearanceEditFontFamily = shape.fontFamily;
    this.appearanceEditFontSize = String(shape.fontSize);
    this.appearanceEditFontStyle = shape.fontStyle;
    this.appearanceEditFontWeight = shape.fontWeight;
    this.appearanceEditTextAnchor = shape.textAnchor;
    this.appearanceEditFacing = shape.facing;
    this.appearanceEditDir = shape.dir;
    this.appearanceEditPin = shape.pin;
    this.appearanceEditPathD = shape.pathD;
    this.appearanceEditControlX = String(shape.controlX);
    this.appearanceEditControlY = String(shape.controlY);
    this.appearanceEditHref = shape.href;
    this.appearanceEditScale = shape.scale;
  }

  private selectedAppearanceShapeUnknown(): boolean {
    const shape: AppearanceShape | null = this.selectedAppearanceShape();
    return shape !== null && shape.unknown;
  }

  private selectedAppearanceShape(): AppearanceShape | null {
    if (this.appearanceSelectedShape < 0 ||
      this.appearanceSelectedShape >= this.appearanceShapes.length) {
      return null;
    }
    return this.appearanceShapes[this.appearanceSelectedShape];
  }

  private shapeEditorKeys(): string[] {
    const shape: AppearanceShape | null = this.selectedAppearanceShape();
    if (shape === null || shape.unknown) {
      return [];
    }
    if (shape.kind === 'rect') {
      return ['x', 'y', 'width', 'height', 'cornerRadius', 'stroke', 'fill', 'strokeWidth'];
    }
    if (shape.kind === 'ellipse') {
      return ['cx', 'cy', 'rx', 'ry', 'stroke', 'fill', 'strokeWidth'];
    }
    if (shape.kind === 'line') {
      return ['x1', 'y1', 'x2', 'y2', 'stroke', 'fill', 'strokeWidth'];
    }
    if (shape.kind === 'polyline' || shape.kind === 'polygon') {
      return ['points', 'stroke', 'fill', 'strokeWidth'];
    }
    if (shape.kind === 'text') {
      return ['x', 'y', 'text', 'fill', 'fontFamily', 'fontSize', 'fontStyle',
        'fontWeight', 'textAnchor'];
    }
    if (shape.kind === 'circ-anchor') {
      return ['x', 'y', 'facing'];
    }
    if (shape.kind === 'circ-port') {
      return ['x', 'y', 'dir', 'pin'];
    }
    if (shape.kind === 'path') {
      return ['pathD', 'stroke', 'fill', 'strokeWidth'];
    }
    if (shape.kind === 'curve') {
      return ['x1', 'y1', 'controlX', 'controlY', 'x2', 'y2', 'stroke', 'fill', 'strokeWidth'];
    }
    if (shape.kind === 'image') {
      return ['x', 'y', 'width', 'height', 'href', 'scale'];
    }
    return [];
  }

  private shapeFieldLabel(key: string): string {
    if (key === 'x') return 'X';
    if (key === 'y') return 'Y';
    if (key === 'width') return '宽';
    if (key === 'height') return '高';
    if (key === 'cornerRadius') return '圆角（-1 为无圆角）';
    if (key === 'cx') return '中心 X';
    if (key === 'cy') return '中心 Y';
    if (key === 'rx') return '半径 X';
    if (key === 'ry') return '半径 Y';
    if (key === 'x1') return '起点 X1';
    if (key === 'y1') return '起点 Y1';
    if (key === 'x2') return '终点 X2';
    if (key === 'y2') return '终点 Y2';
    if (key === 'points') return '顶点（x,y 空格分隔）';
    if (key === 'text') return '文本';
    if (key === 'stroke') return '描边色（#RRGGBB 或 none）';
    if (key === 'fill') return '填充色（#RRGGBB 或 none）';
    if (key === 'strokeWidth') return '线宽';
    if (key === 'fontFamily') return '字体';
    if (key === 'fontSize') return '字号';
    if (key === 'fontStyle') return '字形（plain/italic）';
    if (key === 'fontWeight') return '粗细（plain/bold）';
    if (key === 'textAnchor') return '对齐（start/middle/end）';
    if (key === 'facing') return '朝向（east/south/west/north）';
    if (key === 'dir') return '方向（in/out）';
    if (key === 'pin') return '引脚坐标（x,y）';
    if (key === 'pathD') return '路径 d（SVG 子集，如 M0,0 Q40,30 80,0）';
    if (key === 'controlX') return '控制点 X';
    if (key === 'controlY') return '控制点 Y';
    if (key === 'href') return '图片地址（href / xlink:href）';
    if (key === 'scale') return '缩放（如 fit/cover/stretch）';
    return key;
  }

  private shapeFieldValue(key: string): string {
    if (key === 'x') return this.appearanceEditX;
    if (key === 'y') return this.appearanceEditY;
    if (key === 'width') return this.appearanceEditWidth;
    if (key === 'height') return this.appearanceEditHeight;
    if (key === 'cornerRadius') return this.appearanceEditRadius;
    if (key === 'cx') return this.appearanceEditX;
    if (key === 'cy') return this.appearanceEditY;
    if (key === 'rx') return this.appearanceEditWidth;
    if (key === 'ry') return this.appearanceEditHeight;
    if (key === 'x1') return this.appearanceEditX;
    if (key === 'y1') return this.appearanceEditY;
    if (key === 'x2') return this.appearanceEditWidth;
    if (key === 'y2') return this.appearanceEditHeight;
    if (key === 'points') return this.appearanceEditPoints;
    if (key === 'text') return this.appearanceEditText;
    if (key === 'stroke') return this.appearanceEditStroke;
    if (key === 'fill') return this.appearanceEditFill;
    if (key === 'strokeWidth') return this.appearanceEditStrokeWidth;
    if (key === 'fontFamily') return this.appearanceEditFontFamily;
    if (key === 'fontSize') return this.appearanceEditFontSize;
    if (key === 'fontStyle') return this.appearanceEditFontStyle;
    if (key === 'fontWeight') return this.appearanceEditFontWeight;
    if (key === 'textAnchor') return this.appearanceEditTextAnchor;
    if (key === 'facing') return this.appearanceEditFacing;
    if (key === 'dir') return this.appearanceEditDir;
    if (key === 'pin') return this.appearanceEditPin;
    if (key === 'pathD') return this.appearanceEditPathD;
    if (key === 'controlX') return this.appearanceEditControlX;
    if (key === 'controlY') return this.appearanceEditControlY;
    if (key === 'href') return this.appearanceEditHref;
    if (key === 'scale') return this.appearanceEditScale;
    return '';
  }

  private setShapeFieldValue(key: string, value: string): void {
    if (key === 'x' || key === 'cx' || key === 'x1') {
      this.appearanceEditX = value;
    } else if (key === 'y' || key === 'cy' || key === 'y1') {
      this.appearanceEditY = value;
    } else if (key === 'width' || key === 'rx' || key === 'x2') {
      this.appearanceEditWidth = value;
    } else if (key === 'height' || key === 'ry' || key === 'y2') {
      this.appearanceEditHeight = value;
    } else if (key === 'cornerRadius') {
      this.appearanceEditRadius = value;
    } else if (key === 'points') {
      this.appearanceEditPoints = value;
    } else if (key === 'text') {
      this.appearanceEditText = value;
    } else if (key === 'stroke') {
      this.appearanceEditStroke = value;
    } else if (key === 'fill') {
      this.appearanceEditFill = value;
    } else if (key === 'strokeWidth') {
      this.appearanceEditStrokeWidth = value;
    } else if (key === 'fontFamily') {
      this.appearanceEditFontFamily = value;
    } else if (key === 'fontSize') {
      this.appearanceEditFontSize = value;
    } else if (key === 'fontStyle') {
      this.appearanceEditFontStyle = value;
    } else if (key === 'fontWeight') {
      this.appearanceEditFontWeight = value;
    } else if (key === 'textAnchor') {
      this.appearanceEditTextAnchor = value;
    } else if (key === 'facing') {
      this.appearanceEditFacing = value;
    } else if (key === 'dir') {
      this.appearanceEditDir = value;
    } else if (key === 'pin') {
      this.appearanceEditPin = value;
    } else if (key === 'pathD') {
      this.appearanceEditPathD = value;
    } else if (key === 'controlX') {
      this.appearanceEditControlX = value;
    } else if (key === 'controlY') {
      this.appearanceEditControlY = value;
    } else if (key === 'href') {
      this.appearanceEditHref = value;
    } else if (key === 'scale') {
      this.appearanceEditScale = value;
    }
  }

  private parseShapeIntField(raw: string, label: string): number {
    const trimmed: string = raw.trim();
    if (!/^-?\d+$/.test(trimmed)) {
      throw new Error(label + ' 必须为整数：' + raw);
    }
    return Number(trimmed);
  }

  private buildShapeFromEditor(shape: AppearanceShape): AppearanceShape {
    const edited: AppearanceShape = copyAppearanceShape(shape);
    const st: string = shape.kind;
    if (st === 'rect') {
      edited.x = this.parseShapeIntField(this.appearanceEditX, 'X');
      edited.y = this.parseShapeIntField(this.appearanceEditY, 'Y');
      edited.width = this.parseShapeIntField(this.appearanceEditWidth, '宽');
      edited.height = this.parseShapeIntField(this.appearanceEditHeight, '高');
      edited.cornerRadius = this.parseShapeIntField(this.appearanceEditRadius, '圆角');
      edited.stroke = this.appearanceEditStroke.trim();
      edited.fill = this.appearanceEditFill.trim();
      edited.strokeWidth = this.parseShapeIntField(this.appearanceEditStrokeWidth, '线宽');
    } else if (st === 'ellipse') {
      edited.cx = this.parseShapeIntField(this.appearanceEditX, '中心 X');
      edited.cy = this.parseShapeIntField(this.appearanceEditY, '中心 Y');
      edited.rx = this.parseShapeIntField(this.appearanceEditWidth, '半径 X');
      edited.ry = this.parseShapeIntField(this.appearanceEditHeight, '半径 Y');
      edited.stroke = this.appearanceEditStroke.trim();
      edited.fill = this.appearanceEditFill.trim();
      edited.strokeWidth = this.parseShapeIntField(this.appearanceEditStrokeWidth, '线宽');
    } else if (st === 'line') {
      edited.x1 = this.parseShapeIntField(this.appearanceEditX, 'X1');
      edited.y1 = this.parseShapeIntField(this.appearanceEditY, 'Y1');
      edited.x2 = this.parseShapeIntField(this.appearanceEditWidth, 'X2');
      edited.y2 = this.parseShapeIntField(this.appearanceEditHeight, 'Y2');
      edited.stroke = this.appearanceEditStroke.trim();
      edited.fill = this.appearanceEditFill.trim();
      edited.strokeWidth = this.parseShapeIntField(this.appearanceEditStrokeWidth, '线宽');
    } else if (st === 'polyline' || st === 'polygon') {
      edited.points = this.appearanceEditPoints.trim();
      edited.stroke = this.appearanceEditStroke.trim();
      edited.fill = this.appearanceEditFill.trim();
      edited.strokeWidth = this.parseShapeIntField(this.appearanceEditStrokeWidth, '线宽');
    } else if (st === 'text') {
      edited.x = this.parseShapeIntField(this.appearanceEditX, 'X');
      edited.y = this.parseShapeIntField(this.appearanceEditY, 'Y');
      edited.text = this.appearanceEditText;
      edited.fill = this.appearanceEditFill.trim();
      edited.fontFamily = this.appearanceEditFontFamily.trim();
      edited.fontSize = this.parseShapeIntField(this.appearanceEditFontSize, '字号');
      edited.fontStyle = this.appearanceEditFontStyle.trim();
      edited.fontWeight = this.appearanceEditFontWeight.trim();
      edited.textAnchor = this.appearanceEditTextAnchor.trim();
    } else if (st === 'circ-anchor') {
      edited.x = this.parseShapeIntField(this.appearanceEditX, 'X');
      edited.y = this.parseShapeIntField(this.appearanceEditY, 'Y');
      edited.facing = this.appearanceEditFacing.trim();
    } else if (st === 'circ-port') {
      edited.x = this.parseShapeIntField(this.appearanceEditX, 'X');
      edited.y = this.parseShapeIntField(this.appearanceEditY, 'Y');
      edited.dir = this.appearanceEditDir.trim();
      edited.pin = this.appearanceEditPin.trim();
    } else if (st === 'path') {
      edited.pathD = this.appearanceEditPathD.trim();
      edited.stroke = this.appearanceEditStroke.trim();
      edited.fill = this.appearanceEditFill.trim();
      edited.strokeWidth = this.parseShapeIntField(this.appearanceEditStrokeWidth, '线宽');
    } else if (st === 'curve') {
      edited.x1 = this.parseShapeIntField(this.appearanceEditX, 'X1');
      edited.y1 = this.parseShapeIntField(this.appearanceEditY, 'Y1');
      edited.controlX = this.parseShapeIntField(this.appearanceEditControlX, '控制点 X');
      edited.controlY = this.parseShapeIntField(this.appearanceEditControlY, '控制点 Y');
      edited.x2 = this.parseShapeIntField(this.appearanceEditWidth, 'X2');
      edited.y2 = this.parseShapeIntField(this.appearanceEditHeight, 'Y2');
      edited.stroke = this.appearanceEditStroke.trim();
      edited.fill = this.appearanceEditFill.trim();
      edited.strokeWidth = this.parseShapeIntField(this.appearanceEditStrokeWidth, '线宽');
    } else if (st === 'image') {
      edited.x = this.parseShapeIntField(this.appearanceEditX, 'X');
      edited.y = this.parseShapeIntField(this.appearanceEditY, 'Y');
      edited.width = this.parseShapeIntField(this.appearanceEditWidth, '宽');
      edited.height = this.parseShapeIntField(this.appearanceEditHeight, '高');
      edited.href = this.appearanceEditHref.trim();
      edited.scale = this.appearanceEditScale.trim();
    }
    return edited;
  }

  private applyAppearanceShapes(shapes: AppearanceShape[], label: string,
    message: string): void {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return;
    }
    try {
      const updated: CircCircuit = withAppearanceShapes(circuit, shapes);
      this.applyAppearanceCircuit(updated, label, message);
      this.drawAppearancePreview();
    } catch (err) {
      this.status = '外观更新失败：' + CircDocumentPanel.describe(err);
    }
  }

  private selectAppearanceShape(index: number): void {
    this.appearanceSelectedShape = index;
    const shape: AppearanceShape | null = this.selectedAppearanceShape();
    if (shape !== null) {
      this.loadAppearanceShapeFields(shape);
    }
    this.drawAppearancePreview();
  }

  private addAppearanceShape(kind: string): void {
    const shapes: AppearanceShape[] = copyAppearanceShapes(this.appearanceShapes);
    shapes.push(defaultAppearanceShape(kind));
    this.appearanceSelectedShape = shapes.length - 1;
    this.loadAppearanceShapeFields(shapes[shapes.length - 1]);
    this.applyAppearanceShapes(shapes, '添加自定义图形', '已添加图形：' + kind);
  }

  private applyAppearanceShapeEdit(): void {
    const shape: AppearanceShape | null = this.selectedAppearanceShape();
    if (shape === null) {
      return;
    }
    try {
      if (shape.unknown) {
        this.status = '该节点未支持编辑，将原样保留';
        return;
      }
      const edited: AppearanceShape = this.buildShapeFromEditor(shape);
      const error: string = validateAppearanceShape(edited);
      if (error.length > 0) {
        this.status = '图形无效：' + error;
        return;
      }
      const shapes: AppearanceShape[] = copyAppearanceShapes(this.appearanceShapes);
      shapes[this.appearanceSelectedShape] = edited;
      this.applyAppearanceShapes(shapes, '编辑自定义图形', '已保存自定义图形');
    } catch (err) {
      this.status = '图形无效：' + CircDocumentPanel.describe(err);
    }
  }

  private deleteAppearanceShape(index: number): void {
    const shapes: AppearanceShape[] = copyAppearanceShapes(this.appearanceShapes);
    if (index < 0 || index >= shapes.length) {
      return;
    }
    shapes.splice(index, 1);
    this.appearanceSelectedShape = shapes.length === 0 ? -1 : Math.min(index, shapes.length - 1);
    this.applyAppearanceShapes(shapes, '删除自定义图形', '已删除图形');
  }

  private moveAppearanceShape(index: number, delta: number): void {
    const shapes: AppearanceShape[] = copyAppearanceShapes(this.appearanceShapes);
    const target: number = index + delta;
    if (index < 0 || index >= shapes.length || target < 0 || target >= shapes.length) {
      return;
    }
    const moved: AppearanceShape = shapes[index];
    shapes[index] = shapes[target];
    shapes[target] = moved;
    this.appearanceSelectedShape = target;
    this.applyAppearanceShapes(shapes, '调整图形顺序', '已调整图形顺序');
  }

  private drawAppearancePreview(): void {
    const ctx: CanvasRenderingContext2D = this.appearanceCanvasCtx;
    const width: number = ctx.width > 0 ? ctx.width : 320;
    const height: number = ctx.height > 0 ? ctx.height : 170;
    ctx.clearRect(0, 0, width, height);
    ctx.fillStyle = '#0f172a';
    ctx.fillRect(0, 0, width, height);
    ctx.strokeStyle = '#334155';
    ctx.lineWidth = 1;
    ctx.strokeRect(1, 1, width - 2, height - 2);
    let title: string = '';
    if (this.circuit !== null) {
      title = this.appearanceSymbolLabel.length > 0 ?
        this.appearanceSymbolLabel : this.circuit.name;
    }
    ctx.fillStyle = '#7dd3fc';
    ctx.font = '13px sans-serif';
    ctx.textAlign = 'left';
    ctx.fillText(title, 10, 18);
    if (this.appearanceShapes.length === 0) {
      ctx.strokeStyle = '#94a3b8';
      ctx.lineWidth = 2;
      ctx.strokeRect(width / 2 - 70, height / 2 - 30, 140, 60);
      ctx.fillStyle = '#e2e8f0';
      ctx.textAlign = 'center';
      ctx.fillText(title, width / 2, height / 2 + 5);
      ctx.textAlign = 'left';
      return;
    }
    let minX: number = Number.MAX_VALUE;
    let minY: number = Number.MAX_VALUE;
    let maxX: number = -Number.MAX_VALUE;
    let maxY: number = -Number.MAX_VALUE;
    for (let i: number = 0; i < this.appearanceShapes.length; i++) {
      const s: AppearanceShape = this.appearanceShapes[i];
      if (s.unknown) {
        continue;
      }
      if (s.kind === 'rect' || s.kind === 'text') {
        minX = Math.min(minX, s.x);
        minY = Math.min(minY, s.y - (s.kind === 'text' ? s.fontSize : 0));
        maxX = Math.max(maxX, s.x + (s.kind === 'rect' ? s.width : 20));
        maxY = Math.max(maxY, s.y + (s.kind === 'rect' ? s.height : 0));
      } else if (s.kind === 'ellipse') {
        minX = Math.min(minX, s.cx - s.rx);
        minY = Math.min(minY, s.cy - s.ry);
        maxX = Math.max(maxX, s.cx + s.rx);
        maxY = Math.max(maxY, s.cy + s.ry);
      } else if (s.kind === 'line') {
        minX = Math.min(minX, Math.min(s.x1, s.x2));
        minY = Math.min(minY, Math.min(s.y1, s.y2));
        maxX = Math.max(maxX, Math.max(s.x1, s.x2));
        maxY = Math.max(maxY, Math.max(s.y1, s.y2));
      } else if (s.kind === 'polyline' || s.kind === 'polygon') {
        const nums: number[] = this.parsePointsNumbers(s.points);
        for (let p: number = 0; p + 1 < nums.length; p += 2) {
          minX = Math.min(minX, nums[p]);
          minY = Math.min(minY, nums[p + 1]);
          maxX = Math.max(maxX, nums[p]);
          maxY = Math.max(maxY, nums[p + 1]);
        }
      } else if (s.kind === 'circ-anchor' || s.kind === 'circ-port') {
        minX = Math.min(minX, s.x - 4);
        minY = Math.min(minY, s.y - 4);
        maxX = Math.max(maxX, s.x + 4);
        maxY = Math.max(maxY, s.y + 4);
      } else if (s.kind === 'path') {
        const sample: SvgPathSample | null = this.sampleSvgPath(s.pathD);
        if (sample !== null) {
          for (let p: number = 0; p + 1 < sample.points.length; p += 2) {
            minX = Math.min(minX, sample.points[p]);
            minY = Math.min(minY, sample.points[p + 1]);
            maxX = Math.max(maxX, sample.points[p]);
            maxY = Math.max(maxY, sample.points[p + 1]);
          }
        }
      } else if (s.kind === 'curve') {
        minX = Math.min(minX, s.x1, s.controlX, s.x2);
        minY = Math.min(minY, s.y1, s.controlY, s.y2);
        maxX = Math.max(maxX, s.x1, s.controlX, s.x2);
        maxY = Math.max(maxY, s.y1, s.controlY, s.y2);
      } else if (s.kind === 'image') {
        minX = Math.min(minX, s.x);
        minY = Math.min(minY, s.y);
        maxX = Math.max(maxX, s.x + s.width);
        maxY = Math.max(maxY, s.y + s.height);
      }
    }
    if (minX > maxX || minY > maxY) {
      minX = 0;
      minY = 0;
      maxX = 80;
      maxY = 60;
    }
    const padX: number = 24;
    const padTop: number = 30;
    const padBottom: number = 16;
    const worldW: number = Math.max(1, maxX - minX);
    const worldH: number = Math.max(1, maxY - minY);
    const scale: number = Math.min((width - padX * 2) / worldW,
      (height - padTop - padBottom) / worldH);
    const originX: number = padX - minX * scale +
      ((width - padX * 2) - worldW * scale) / 2;
    const originY: number = padTop - minY * scale +
      ((height - padTop - padBottom) - worldH * scale) / 2;
    for (let i: number = 0; i < this.appearanceShapes.length; i++) {
      this.drawPreviewShape(ctx, this.appearanceShapes[i], originX, originY, scale);
    }
  }

  private parsePointsNumbers(points: string): number[] {
    const out: number[] = [];
    const tokens: string[] = points.trim().split(/[ ,\n\r\t]+/);
    for (let i: number = 0; i + 1 < tokens.length; i += 2) {
      const x: number = Number(tokens[i]);
      const y: number = Number(tokens[i + 1]);
      if (!Number.isNaN(x) && !Number.isNaN(y)) {
        out.push(x);
        out.push(y);
      }
    }
    return out;
  }

  private drawPreviewShape(ctx: CanvasRenderingContext2D, shape: AppearanceShape,
    originX: number, originY: number, scale: number): void {
    if (shape.unknown) {
      return;
    }
    const fill: string = shape.fill === 'none' ? 'rgba(0,0,0,0)' : shape.fill;
    const stroke: string = shape.stroke === 'none' ? 'rgba(0,0,0,0)' : shape.stroke;
    const lineWidth: number = Math.max(1, shape.strokeWidth * scale);
    if (shape.kind === 'rect') {
      const rx: number = originX + shape.x * scale;
      const ry: number = originY + shape.y * scale;
      const rw: number = shape.width * scale;
      const rh: number = shape.height * scale;
      ctx.fillStyle = fill;
      ctx.fillRect(rx, ry, rw, rh);
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lineWidth;
      ctx.strokeRect(rx, ry, rw, rh);
    } else if (shape.kind === 'ellipse') {
      const cx: number = originX + shape.cx * scale;
      const cy: number = originY + shape.cy * scale;
      const rx: number = shape.rx * scale;
      const ry: number = shape.ry * scale;
      ctx.save();
      ctx.translate(cx, cy);
      ctx.scale(1, ry / rx);
      ctx.beginPath();
      ctx.arc(0, 0, rx, 0, Math.PI * 2);
      ctx.restore();
      ctx.fillStyle = fill;
      ctx.fill();
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lineWidth;
      ctx.stroke();
    } else if (shape.kind === 'line') {
      ctx.beginPath();
      ctx.moveTo(originX + shape.x1 * scale, originY + shape.y1 * scale);
      ctx.lineTo(originX + shape.x2 * scale, originY + shape.y2 * scale);
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lineWidth;
      ctx.stroke();
    } else if (shape.kind === 'polyline' || shape.kind === 'polygon') {
      const nums: number[] = this.parsePointsNumbers(shape.points);
      if (nums.length < 4) {
        return;
      }
      ctx.beginPath();
      ctx.moveTo(originX + nums[0] * scale, originY + nums[1] * scale);
      for (let p: number = 2; p + 1 < nums.length; p += 2) {
        ctx.lineTo(originX + nums[p] * scale, originY + nums[p + 1] * scale);
      }
      if (shape.kind === 'polygon') {
        ctx.closePath();
        ctx.fillStyle = fill;
        ctx.fill();
      }
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lineWidth;
      ctx.stroke();
    } else if (shape.kind === 'text') {
      ctx.fillStyle = shape.fill === 'none' ? '#ffffff' : shape.fill;
      ctx.font = String(Math.max(8, Math.round(shape.fontSize * scale))) + 'px sans-serif';
      ctx.textAlign = shape.textAnchor === 'middle' ? 'center' :
        (shape.textAnchor === 'end' ? 'right' : 'left');
      ctx.fillText(shape.text, originX + shape.x * scale, originY + shape.y * scale);
      ctx.textAlign = 'left';
    } else if (shape.kind === 'circ-anchor') {
      const px: number = originX + shape.x * scale;
      const py: number = originY + shape.y * scale;
      ctx.strokeStyle = '#38bdf8';
      ctx.lineWidth = 1.5;
      ctx.beginPath();
      ctx.arc(px, py, 5, 0, Math.PI * 2);
      ctx.moveTo(px - 8, py);
      ctx.lineTo(px + 8, py);
      ctx.moveTo(px, py - 8);
      ctx.lineTo(px, py + 8);
      ctx.stroke();
    } else if (shape.kind === 'circ-port') {
      const px: number = originX + shape.x * scale;
      const py: number = originY + shape.y * scale;
      ctx.fillStyle = shape.dir === 'out' ? '#f59e0b' : '#22c55e';
      ctx.beginPath();
      ctx.arc(px, py, 5, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#e2e8f0';
      ctx.font = '10px sans-serif';
      ctx.textAlign = 'center';
      ctx.fillText(shape.dir === 'out' ? 'O' : 'I', px, py + 3);
      ctx.textAlign = 'left';
    } else if (shape.kind === 'path') {
      const sample: SvgPathSample | null = this.sampleSvgPath(shape.pathD);
      if (sample === null || sample.points.length < 2) {
        ctx.fillStyle = '#64748b';
        ctx.font = '10px sans-serif';
        ctx.textAlign = 'left';
        ctx.fillText('path', originX + 4, originY + 14);
        return;
      }
      ctx.beginPath();
      ctx.moveTo(originX + sample.points[0] * scale, originY + sample.points[1] * scale);
      for (let p: number = 2; p + 1 < sample.points.length; p += 2) {
        ctx.lineTo(originX + sample.points[p] * scale, originY + sample.points[p + 1] * scale);
      }
      if (sample.closed) {
        ctx.closePath();
      }
      if (shape.fill !== 'none') {
        ctx.fillStyle = fill;
        ctx.fill();
      }
      if (shape.stroke !== 'none') {
        ctx.strokeStyle = stroke;
        ctx.lineWidth = lineWidth;
        ctx.stroke();
      }
    } else if (shape.kind === 'curve') {
      const x0: number = originX + shape.x1 * scale;
      const y0: number = originY + shape.y1 * scale;
      const qx: number = originX + shape.controlX * scale;
      const qy: number = originY + shape.controlY * scale;
      const x1: number = originX + shape.x2 * scale;
      const y1: number = originY + shape.y2 * scale;
      ctx.beginPath();
      ctx.moveTo(x0, y0);
      for (let step: number = 1; step <= 16; step++) {
        const t: number = step / 16;
        const u: number = 1 - t;
        ctx.lineTo(u * u * x0 + 2 * u * t * qx + t * t * x1,
          u * u * y0 + 2 * u * t * qy + t * t * y1);
      }
      if (shape.fill !== 'none') {
        ctx.fillStyle = fill;
        ctx.fill();
      }
      if (shape.stroke !== 'none') {
        ctx.strokeStyle = stroke;
        ctx.lineWidth = lineWidth;
        ctx.stroke();
      }
    } else if (shape.kind === 'image') {
      const rx: number = originX + shape.x * scale;
      const ry: number = originY + shape.y * scale;
      const rw: number = shape.width * scale;
      const rh: number = shape.height * scale;
      ctx.fillStyle = '#1e293b';
      ctx.fillRect(rx, ry, rw, rh);
      ctx.strokeStyle = '#94a3b8';
      ctx.lineWidth = 1.5;
      ctx.strokeRect(rx, ry, rw, rh);
      ctx.beginPath();
      ctx.moveTo(rx, ry);
      ctx.lineTo(rx + rw, ry + rh);
      ctx.moveTo(rx, ry + rh);
      ctx.lineTo(rx + rw, ry);
      ctx.stroke();
      ctx.fillStyle = '#cbd5e1';
      ctx.textAlign = 'center';
      ctx.font = String(Math.max(7, Math.min(11, rw / 6))) + 'px sans-serif';
      ctx.fillText('Image', rx + rw / 2, ry + rh / 2 - 2);
      ctx.font = String(Math.max(6, Math.min(9, rw / 8))) + 'px sans-serif';
      ctx.fillText(shape.href.length === 0 ? '(no href)' : annotationImageSourceName(shape.href),
        rx + rw / 2, ry + rh / 2 + 12);
      ctx.textAlign = 'left';
    }
  }

  private sampleSvgPath(d: string): SvgPathSample | null {
    const out: SvgPathSample = { points: [], closed: false };
    let cx: number = 0;
    let cy: number = 0;
    let startX: number = 0;
    let startY: number = 0;
    let lastCtrlX: number = 0;
    let lastCtrlY: number = 0;
    let lastCmd: string = '';
    let cmd: string = '';
    let i: number = 0;
    let guard: number = 0;
    const n: number = d.length;
    while (i < n && guard++ < 8192) {
      const ch: string = d.charAt(i);
      if (ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === ',') {
        i++;
        continue;
      }
      if ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')) {
        cmd = ch;
        i++;
        if (cmd === 'Z' || cmd === 'z') {
          out.closed = true;
          cx = startX;
          cy = startY;
          lastCmd = cmd;
        }
        continue;
      }
      const first: number[] | null = this.readSvgNumber(d, i);
      if (first === null) {
        return out.points.length > 0 ? out : null;
      }
      i = first[1];
      const x: number = first[0];
      if (cmd.length === 0) {
        return null;
      }
      const rel: boolean = cmd >= 'a' && cmd <= 'z';
      const up: string = cmd.toUpperCase();
      if (up === 'M') {
        const second: number[] | null = this.readSvgNumber(d, i);
        if (second === null) {
          return out.points.length > 0 ? out : null;
        }
        i = second[1];
        const y: number = second[0];
        cx = rel ? cx + x : x;
        cy = rel ? cy + y : y;
        startX = cx;
        startY = cy;
        out.points.push(cx, cy);
        cmd = rel ? 'l' : 'L';
        lastCmd = up;
        continue;
      }
      if (up === 'H') {
        cx = rel ? cx + x : x;
        out.points.push(cx, cy);
        lastCmd = up;
        continue;
      }
      if (up === 'V') {
        cy = rel ? cy + x : x;
        out.points.push(cx, cy);
        lastCmd = up;
        continue;
      }
      const second: number[] | null = this.readSvgNumber(d, i);
      if (second === null) {
        return out.points.length > 0 ? out : null;
      }
      i = second[1];
      const y: number = second[0];
      if (up === 'L') {
        cx = rel ? cx + x : x;
        cy = rel ? cy + y : y;
        out.points.push(cx, cy);
        lastCmd = up;
        continue;
      }
      if (up === 'Q' || up === 'T') {
        let qx: number = 0;
        let qy: number = 0;
        let ex: number = 0;
        let ey: number = 0;
        if (up === 'Q') {
          const third: number[] | null = this.readSvgNumber(d, i);
          if (third === null) {
            return out.points.length > 0 ? out : null;
          }
          i = third[1];
          const fourth: number[] | null = this.readSvgNumber(d, i);
          if (fourth === null) {
            return out.points.length > 0 ? out : null;
          }
          i = fourth[1];
          qx = rel ? cx + x : x;
          qy = rel ? cy + y : y;
          ex = rel ? cx + third[0] : third[0];
          ey = rel ? cy + fourth[0] : fourth[0];
        } else {
          qx = (lastCmd === 'Q' || lastCmd === 'T') ? 2 * cx - lastCtrlX : cx;
          qy = (lastCmd === 'Q' || lastCmd === 'T') ? 2 * cy - lastCtrlY : cy;
          ex = rel ? cx + x : x;
          ey = rel ? cy + y : y;
        }
        lastCtrlX = qx;
        lastCtrlY = qy;
        this.sampleQuad(out.points, cx, cy, qx, qy, ex, ey);
        cx = ex;
        cy = ey;
        lastCmd = up;
        continue;
      }
      if (up === 'C' || up === 'S') {
        let c1x: number = 0;
        let c1y: number = 0;
        let c2x: number = 0;
        let c2y: number = 0;
        let ex: number = 0;
        let ey: number = 0;
        if (up === 'C') {
          const third: number[] | null = this.readSvgNumber(d, i);
          const fourth: number[] | null = third === null ? null : this.readSvgNumber(d, third[1]);
          const fifth: number[] | null = fourth === null ? null : this.readSvgNumber(d, fourth[1]);
          const sixth: number[] | null = fifth === null ? null : this.readSvgNumber(d, fifth[1]);
          if (third === null || fourth === null || fifth === null || sixth === null) {
            return out.points.length > 0 ? out : null;
          }
          i = sixth[1];
          c1x = rel ? cx + x : x;
          c1y = rel ? cy + y : y;
          c2x = rel ? cx + third[0] : third[0];
          c2y = rel ? cy + fourth[0] : fourth[0];
          ex = rel ? cx + fifth[0] : fifth[0];
          ey = rel ? cy + sixth[0] : sixth[0];
        } else {
          c1x = (lastCmd === 'C' || lastCmd === 'S') ? 2 * cx - lastCtrlX : cx;
          c1y = (lastCmd === 'C' || lastCmd === 'S') ? 2 * cy - lastCtrlY : cy;
          c2x = rel ? cx + x : x;
          c2y = rel ? cy + y : y;
          const third: number[] | null = this.readSvgNumber(d, i);
          const fourth: number[] | null = third === null ? null : this.readSvgNumber(d, third[1]);
          if (third === null || fourth === null) {
            return out.points.length > 0 ? out : null;
          }
          i = fourth[1];
          ex = rel ? cx + third[0] : third[0];
          ey = rel ? cy + fourth[0] : fourth[0];
        }
        lastCtrlX = c2x;
        lastCtrlY = c2y;
        this.sampleCubic(out.points, cx, cy, c1x, c1y, c2x, c2y, ex, ey);
        cx = ex;
        cy = ey;
        lastCmd = up;
        continue;
      }
      return out.points.length > 0 ? out : null;
    }
    return out;
  }

  private readSvgNumber(text: string, start: number): number[] | null {
    let i: number = start;
    const n: number = text.length;
    while (i < n && (text.charAt(i) === ' ' || text.charAt(i) === ',' ||
      text.charAt(i) === '\t' || text.charAt(i) === '\n' || text.charAt(i) === '\r')) {
      i++;
    }
    const begin: number = i;
    if (i < n && (text.charAt(i) === '+' || text.charAt(i) === '-')) {
      i++;
    }
    let dot: boolean = false;
    while (i < n) {
      const c: string = text.charAt(i);
      if (c >= '0' && c <= '9') {
        i++;
      } else if (c === '.' && !dot) {
        dot = true;
        i++;
      } else {
        break;
      }
    }
    if (i < n && (text.charAt(i) === 'e' || text.charAt(i) === 'E')) {
      const save: number = i;
      i++;
      if (i < n && (text.charAt(i) === '+' || text.charAt(i) === '-')) {
        i++;
      }
      const digitsStart: number = i;
      while (i < n && text.charAt(i) >= '0' && text.charAt(i) <= '9') {
        i++;
      }
      if (i === digitsStart) {
        i = save;
      }
    }
    if (i === begin) {
      return null;
    }
    const value: number = Number(text.substring(begin, i));
    if (Number.isNaN(value)) {
      return null;
    }
    return [value, i];
  }

  private sampleQuad(points: number[], x0: number, y0: number, cx: number, cy: number,
    x1: number, y1: number): void {
    for (let step: number = 1; step <= 12; step++) {
      const t: number = step / 12;
      const u: number = 1 - t;
      points.push(u * u * x0 + 2 * u * t * cx + t * t * x1,
        u * u * y0 + 2 * u * t * cy + t * t * y1);
    }
  }

  private sampleCubic(points: number[], x0: number, y0: number, c1x: number, c1y: number,
    c2x: number, c2y: number, x1: number, y1: number): void {
    for (let step: number = 1; step <= 16; step++) {
      const t: number = step / 16;
      const u: number = 1 - t;
      points.push(u * u * u * x0 + 3 * u * u * t * c1x + 3 * u * t * t * c2x + t * t * t * x1,
        u * u * u * y0 + 3 * u * u * t * c1y + 3 * u * t * t * c2y + t * t * t * y1);
    }
  }

  /* ---------------------------------------------------------------- */
  /* Canvas annotations (upstream Base Text/Image components)          */
  /* ---------------------------------------------------------------- */

  private isSelectedAnnotation(): boolean {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || this.selectedIndex < 0 ||
      this.selectedIndex >= circuit.components.length) {
      return false;
    }
    return isAnnotationComponent(circuit.components[this.selectedIndex]);
  }

  private openAddTextAnnotation(): void {
    if (!this.editMode || this.editor === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    this.annotationMode = 'text';
    this.annotationEditIndex = -1;
    this.annotationTextValue = 'Text';
    this.annotationFontValue = 'SansSerif plain 12';
    this.annotationColorValue = DEFAULT_COLOR;
    this.annotationHAlignValue = DEFAULT_HALIGN;
    this.annotationVAlignValue = DEFAULT_VALIGN;
    this.annotationPanelOpen = true;
    this.hierarchyOpen = false;
    this.pokePanelOpen = false;
    this.status = '编辑文字注释后保存';
  }

  private openAddImageAnnotation(): void {
    if (!this.editMode || this.editor === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    this.annotationMode = 'image';
    this.annotationEditIndex = -1;
    this.annotationImageSourceValue = '';
    this.annotationImageWidthValue = '80';
    this.annotationImageHeightValue = '60';
    this.annotationScaleValue = DEFAULT_SCALE;
    this.annotationPanelOpen = true;
    this.hierarchyOpen = false;
    this.pokePanelOpen = false;
    this.status = '编辑图片注释后保存';
  }

  private openEditAnnotationSelection(): void {
    const circuit: CircCircuit | null = this.circuit;
    if (!this.editMode || circuit === null || this.selectedIndex < 0 ||
      this.selectedIndex >= circuit.components.length) {
      this.status = '请先在编辑模式选择一个注释';
      return;
    }
    const component: CircComponent = circuit.components[this.selectedIndex];
    if (!isAnnotationComponent(component)) {
      this.status = '当前选中组件不是文字或图片注释';
      return;
    }
    this.annotationEditIndex = this.selectedIndex;
    if (isTextAnnotation(component)) {
      this.annotationMode = 'text';
      this.annotationTextValue = component.attributes['text'] ?? '';
      this.annotationFontValue = component.attributes['font'] ?? 'SansSerif plain 12';
      this.annotationColorValue = component.attributes['color'] ?? DEFAULT_COLOR;
      this.annotationHAlignValue = normalizeHAlign(component.attributes['halign']);
      this.annotationVAlignValue = normalizeVAlign(component.attributes['valign']);
    } else {
      this.annotationMode = 'image';
      this.annotationImageSourceValue = component.attributes['image'] ?? '';
      this.annotationImageWidthValue = String(annotationImageWidth(component));
      this.annotationImageHeightValue = String(annotationImageHeight(component));
      this.annotationScaleValue = normalizeImageScale(component.attributes['scale']);
    }
    this.annotationPanelOpen = true;
    this.hierarchyOpen = false;
    this.pokePanelOpen = false;
    this.status = '编辑注释 #' + String(this.selectedIndex);
  }

  private annotationPlacementLoc(): CircPoint {
    const width: number = this.canvasCtx.width;
    const height: number = this.canvasCtx.height;
    let wx: number = 100;
    let wy: number = 100;
    if (width > 0 && height > 0) {
      const point: CircPoint = this.toWorld(width / 2, height / 2);
      wx = this.snapNumber(point.x);
      wy = this.snapNumber(point.y);
    } else {
      wx = this.snapNumber(this.panX * -1 / Math.max(0.1, this.zoom) + 100);
      wy = this.snapNumber(this.panY * -1 / Math.max(0.1, this.zoom) + 100);
    }
    return { x: wx, y: wy };
  }

  private submitAnnotationPanel(): void {
    const editor: CircProjectEditor | null = this.editor;
    if (editor === null) {
      this.status = '请先进入编辑模式';
      return;
    }
    try {
      if (this.annotationMode === 'text') {
        if (!isValidAnnotationColor(this.annotationColorValue)) {
          this.status = '颜色格式无效，请使用 #rrggbb';
          return;
        }
        const attributes: Record<string, string> = textAnnotationAttributes(
          this.annotationTextValue, this.annotationFontValue, this.annotationColorValue,
          this.annotationHAlignValue, this.annotationVAlignValue);
        if (this.annotationEditIndex >= 0) {
          if (editor.updateComponentAttributes(this.annotationEditIndex, attributes)) {
            this.recordEditAction('编辑文字注释');
            this.annotationPanelOpen = false;
            this.rebuildAfterEdit('已更新文字注释');
          } else {
            this.status = '文字注释没有变化';
          }
        } else {
          const loc: CircPoint = this.annotationPlacementLoc();
          const libName: string = editor.resolveLibraryName(ANNOTATION_LIBRARY);
          const index: number = editor.addComponent(libName, ANNOTATION_TEXT, loc, attributes);
          this.recordEditAction('添加文字注释');
          this.annotationPanelOpen = false;
          this.selectComponent(index);
          this.rebuildAfterEdit('已添加文字注释 #' + String(index));
        }
      } else {
        const width: number = Number(this.annotationImageWidthValue.trim());
        const height: number = Number(this.annotationImageHeightValue.trim());
        if (!Number.isFinite(width) || !Number.isFinite(height) ||
          width < 1 || height < 1 || width > 4096 || height > 4096 ||
          !Number.isInteger(width) || !Number.isInteger(height)) {
          this.status = '图片宽高需为 1..4096 的整数';
          return;
        }
        const attributes: Record<string, string> = imageAnnotationAttributes(
          this.annotationImageSourceValue, width, height, this.annotationScaleValue);
        if (this.annotationEditIndex >= 0) {
          if (editor.updateComponentAttributes(this.annotationEditIndex, attributes)) {
            this.recordEditAction('编辑图片注释');
            this.annotationPanelOpen = false;
            this.rebuildAfterEdit('已更新图片注释');
          } else {
            this.status = '图片注释没有变化';
          }
        } else {
          const loc: CircPoint = this.annotationPlacementLoc();
          const libName: string = editor.resolveLibraryName(ANNOTATION_LIBRARY);
          const index: number = editor.addComponent(libName, ANNOTATION_IMAGE, loc, attributes);
          this.recordEditAction('添加图片注释');
          this.annotationPanelOpen = false;
          this.selectComponent(index);
          this.rebuildAfterEdit('已添加图片注释 #' + String(index));
        }
      }
    } catch (err) {
      this.status = '注释编辑失败：' + CircDocumentPanel.describe(err);
    }
  }

  /* ---------------------------------------------------------------- */
  /* Hierarchy / subcircuit state interaction                           */
  /* ---------------------------------------------------------------- */

  private applyPokeMapped(mappedId: string, component: CircComponent | null): void {
    const result: PokeResult = pokeMappedComponent(this.mapping, mappedId, component);
    if (result.changed) {
      this.runSimulation();
    }
    if (this.hierarchyOpen) {
      this.refreshHierarchyPanel();
    }
    this.status = result.message;
    this.redraw();
  }

  private pokeHierarchyTarget(target: PokeTarget): void {
    const project: CircProject | null = this.project;
    const node: HierarchyNode | null = this.hierarchyScope;
    if (project === null || node === null) {
      return;
    }
    const circuit: CircCircuit | null = project.circuit(node.circuitName);
    if (circuit === null || target.componentIndex < 0 ||
      target.componentIndex >= circuit.components.length) {
      return;
    }
    this.applyPokeMapped(target.mappedId, circuit.components[target.componentIndex]);
  }

  private pokePanelTarget(target: PokeTarget): void {
    const project: CircProject | null = this.project;
    if (project === null) {
      return;
    }
    const circuit: CircCircuit | null = project.circuit(this.pokePanelSourceCircuit);
    if (circuit === null || target.componentIndex < 0 ||
      target.componentIndex >= circuit.components.length) {
      return;
    }
    this.applyPokeMapped(target.mappedId, circuit.components[target.componentIndex]);
    this.refreshPokePanelValues();
  }

  private refreshPokePanelValues(): void {
    const values: string[] = [];
    for (let i: number = 0; i < this.pokePanelTargets.length; i++) {
      values.push(describePokeTarget(this.mapping, this.pokePanelTargets[i], this.simulation));
    }
    this.pokePanelValues = values;
  }

  private openInstancePokePanel(component: CircComponent, index: number): void {
    const project: CircProject | null = this.project;
    if (project === null || project.circuit(component.name) === null) {
      this.status = '该组件不支持 Poke: ' + component.name;
      this.redraw();
      return;
    }
    const targets: PokeTarget[] = collectInstancePokeTargets(
      project, this.mapping, component, index);
    this.pokePanelSourceCircuit = component.name;
    this.pokePanelTitle = '子电路实例 ' + component.name + ' 交互';
    this.pokePanelTargets = targets;
    const values: string[] = [];
    for (let i: number = 0; i < targets.length; i++) {
      values.push(describePokeTarget(this.mapping, targets[i], this.simulation));
    }
    this.pokePanelValues = values;
    this.pokePanelOpen = true;
    this.hierarchyOpen = false;
    this.annotationPanelOpen = false;
    this.status = targets.length === 0 ?
      '该子电路没有可从外部 Poke 的控件（边界输入由上级网络驱动）' :
      this.pokePanelTitle;
    this.redraw();
  }

  private pokeAtWorld(point: CircPoint): boolean {
    const circuit: CircCircuit | null = this.circuit;
    const mapping: CircuitMappingResult | null = this.mapping;
    if (circuit === null || mapping === null) {
      return false;
    }
    for (let i: number = circuit.components.length - 1; i >= 0; i--) {
      const component: CircComponent = circuit.components[i];
      if (isAnnotationComponent(component)) {
        continue;
      }
      if (component.name === 'Pin') {
        const pin: PinBinding | null = mapping.pinAt(i);
        if (pin === null || pin.output) {
          continue;
        }
        const box: Box = this.pinBox(component, i);
        if (point.x >= box.x - PIN_HIT_PAD && point.x <= box.x + box.w + PIN_HIT_PAD &&
          point.y >= box.y - PIN_HIT_PAD && point.y <= box.y + box.h + PIN_HIT_PAD) {
          this.applyPokeMapped('c' + String(i), component);
          return true;
        }
        continue;
      }
      const box: EditBox = this.componentEditBox(component, component.loc, i);
      if (pointInEditBox(point, box)) {
        if (isPokeableComponentName(component.name)) {
          this.applyPokeMapped('c' + String(i), component);
          return true;
        }
        if (this.project !== null && this.project.circuit(component.name) !== null) {
          this.openInstancePokePanel(component, i);
          return true;
        }
        this.status = '该组件不支持 Poke: ' + component.name;
        this.redraw();
        return true;
      }
    }
    return false;
  }

  /* ---------------------------------------------------------------- */
  /* Hierarchy / subcircuit scope navigation (read-only inspection)   */
  /* ---------------------------------------------------------------- */

  private openHierarchyPanel(): void {
    this.hierarchyOpen = true;
    this.annotationPanelOpen = false;
    this.pokePanelOpen = false;
    this.statsPanelOpen = false;
    this.historyPanelOpen = false;
    this.mergeChooser = false;
    this.libraryPanelOpen = false;
    this.circuitChooser = false;
    this.catalogOpen = false;
    this.showRecent = false;
    this.printPanelOpen = false;
    this.optionsOpen = false;
    this.exportOptionsOpen = false;
    this.hierarchyRoot = null;
    this.hierarchyScope = null;
    this.hierarchyRootCircuit = '';
    this.refreshHierarchyPanel();
  }

  private toggleHierarchyPanel(): void {
    if (this.hierarchyOpen) {
      this.hierarchyOpen = false;
    } else {
      this.openHierarchyPanel();
    }
  }

  private exitHierarchyScope(toTop: boolean): void {
    const root: HierarchyNode | null = this.hierarchyRoot;
    const scope: HierarchyNode | null = this.hierarchyScope;
    if (root === null) {
      return;
    }
    if (toTop || scope === null || scope.parent === null) {
      this.hierarchyScope = root;
    } else {
      this.hierarchyScope = scope.parent;
    }
    this.refreshHierarchyPanel();
  }

  private selectHierarchyNode(nodeKey: string): void {
    const node: HierarchyNode | null = findHierarchyNode(this.hierarchyRoot, nodeKey);
    if (node === null) {
      return;
    }
    this.hierarchyScope = node;
    this.refreshHierarchyPanel();
  }

  private refreshHierarchyPanel(): void {
    if (!this.hierarchyOpen) {
      return;
    }
    const project: CircProject | null = this.project;
    const circuit: CircCircuit | null = this.circuit;
    if (project === null || circuit === null) {
      this.hierarchyRows = [];
      this.hierarchyBreadcrumb = '当前没有可显示的电路层级';
      this.hierarchyReadonly = false;
      this.hierarchyDetailLines = [];
      return;
    }
    if (this.hierarchyRoot === null || this.hierarchyRootCircuit !== circuit.name) {
      this.hierarchyRoot = buildHierarchyTree(project, circuit.name);
      this.hierarchyRootCircuit = circuit.name;
      this.hierarchyScope = this.hierarchyRoot;
    }
    const root: HierarchyNode | null = this.hierarchyRoot;
    if (root === null) {
      this.hierarchyRows = [];
      this.hierarchyBreadcrumb = '当前没有可显示的电路层级';
      this.hierarchyReadonly = false;
      this.hierarchyDetailLines = [];
      return;
    }
    const previous: HierarchyNode | null = this.hierarchyScope;
    const found: HierarchyNode | null = previous === null ? null :
      findHierarchyNode(root, previous.key);
    const scope: HierarchyNode = found !== null ? found : root;
    this.hierarchyScope = scope;
    this.hierarchyBreadcrumb = '路径：' + scope.path;
    this.hierarchyReadonly = !scope.root;
    this.hierarchyRows = buildHierarchyRows(project, root, scope, this.mapping, this.simulation);
    this.hierarchyDetailLines = hierarchyScopeLines(project, scope, this.mapping, this.simulation);
    const targets: PokeTarget[] = collectScopePokeTargets(project, this.mapping, scope);
    const values: string[] = [];
    for (let i: number = 0; i < targets.length; i++) {
      values.push(describePokeTarget(this.mapping, targets[i], this.simulation));
    }
    this.hierarchyPokeTargets = targets;
    this.hierarchyPokeValues = values;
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
        const undoneRaw: string | undefined = this.historyLabels.pop();
        this.redoLabels.push(undoneRaw !== undefined ? undoneRaw : '合并电路');
        this.rebuildAfterEdit('已撤销合并');
        return;
      }
      if (editor.undo()) {
        this.historyActions.pop();
        this.redoActions.push(ACTION_EDIT);
        const undoneRaw: string | undefined = this.historyLabels.pop();
        this.redoLabels.push(undoneRaw !== undefined ? undoneRaw : '编辑');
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
        const redoneRaw: string | undefined = this.redoLabels.pop();
        this.historyLabels.push(redoneRaw !== undefined ? redoneRaw : '合并电路');
        this.rebuildAfterEdit('已重做合并');
        return;
      }
      if (editor.redo()) {
        this.redoActions.pop();
        this.historyActions.push(ACTION_EDIT);
        const redoneRaw: string | undefined = this.redoLabels.pop();
        this.historyLabels.push(redoneRaw !== undefined ? redoneRaw : '编辑');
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
      const loc: CircPoint = { x: this.snapNumber(worldX), y: this.snapNumber(worldY) };
      const attributes: Record<string, string> =
        defaultComponentAttributes(circuit, entry.componentName);
      const index: number = editor.addComponent(libName, entry.componentName, loc, attributes);
      this.recordEditAction('放置组件');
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
    this.refreshWireDiagnostics();
    this.hierarchyRoot = null;
    this.hierarchyScope = null;
    this.hierarchyRootCircuit = '';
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
      const diagSuffix: string = this.wireDiagnosticSuffix();
      if (this.status.startsWith('仿真失败') || this.status.startsWith('仿真振荡') ||
        this.simText.startsWith('振荡') || this.simText === '仿真错误') {
        this.status = this.status + '；' + message + suffix + diagSuffix;
      } else {
        this.status = message + suffix + diagSuffix;
      }
    } catch (err) {
      this.timedSimulation = null;
      this.simulation = null;
      this.controller.bind(null, 1);
      this.status = '编辑后映射失败：' + CircDocumentPanel.describe(err) + '（可撤销）' +
        this.wireDiagnosticSuffix();
      this.simText = '映射失败';
      this.outputText = 'S = -   C = -';
    }
    this.updateSelectionState();
    this.syncHistoryState();
    this.submitDraft();
    if (this.hierarchyOpen) {
      this.refreshHierarchyPanel();
    }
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
      this.libraryPanelOpen = false;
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
      this.historyLabels.push('合并电路');
      this.redoActions.length = 0;
      this.redoLabels.length = 0;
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
  private buildExportCanvas(circuit: CircCircuit, scaleMultiplier: number = 1): ExportCanvas {
    const bounds: Box = this.circuitBounds(circuit);
    const contentW: number = bounds.w + IMAGE_PADDING * 2;
    const contentH: number = bounds.h + IMAGE_PADDING * 2;
    const longest: number = Math.max(1, Math.max(contentW, contentH));
    const fitScale: number = IMAGE_MAX_DIM / longest;
    const baseScale: number = Math.max(0.1, Math.min(IMAGE_MAX_SCALE, fitScale));
    const multiplier: number = Number.isFinite(scaleMultiplier) && scaleMultiplier > 0 ?
      scaleMultiplier : 1;
    let scale: number = baseScale * multiplier;
    const maxScaleForDim: number = IMAGE_MAX_DIM / longest;
    if (scale > maxScaleForDim) {
      scale = maxScaleForDim;
    }
    if (scale < 0.05) {
      scale = 0.05;
    }
    let pxW: number = Math.max(1, Math.ceil(contentW * scale));
    let pxH: number = Math.max(1, Math.ceil(contentH * scale));
    const maxPixels: number = 16000000;
    if (pxW * pxH > maxPixels) {
      const pixelFactor: number = Math.sqrt(maxPixels / (pxW * pxH));
      pxW = Math.max(1, Math.floor(pxW * pixelFactor));
      pxH = Math.max(1, Math.floor(pxH * pixelFactor));
      scale = Math.min(pxW / contentW, pxH / contentH);
    }
    const offscreen: OffscreenCanvas = new OffscreenCanvas(pxW, pxH, LengthMetricsUnit.PX);
    const ctx: OffscreenCanvasRenderingContext2D | undefined = offscreen.getContext('2d',
      new RenderingContextSettings(true));
    if (ctx === undefined) {
      throw new Error('无法创建离屏画布');
    }
    ctx.fillStyle = this.canvasBgColor();
    ctx.fillRect(0, 0, pxW, pxH);
    ctx.save();
    ctx.scale(scale, scale);
    ctx.translate(IMAGE_PADDING - bounds.x, IMAGE_PADDING - bounds.y);
    this.drawWires(ctx, circuit, null);
    this.drawComponents(ctx, circuit, null);
    ctx.restore();
    return { offscreen: offscreen, ctx: ctx, width: pxW, height: pxH };
  }

  /**
   * Renders one offscreen frame using a cloned mapping and simulation snapshot
   * without disturbing the live canvas mapping, simulation or wire colors.
   */
  private buildExportCanvasWithSimulation(circuit: CircCircuit, scaleMultiplier: number,
    frameMapping: CircuitMappingResult, frameSimulation: SimulationResult): ExportCanvas {
    const savedMapping: CircuitMappingResult | null = this.mapping;
    const savedSimulation: SimulationResult | null = this.simulation;
    const savedCircuit: CircCircuit | null = this.circuit;
    const savedWireNetIds: number[] = this.wireNetIds;
    const savedWireColorSim: SimulationResult | null = this.wireColorSim;
    this.mapping = frameMapping;
    this.simulation = frameSimulation;
    this.circuit = circuit;
    this.wireColorCache.clear();
    this.wireColorSim = frameSimulation;
    this.computeWireNets();
    try {
      return this.buildExportCanvas(circuit, scaleMultiplier);
    } finally {
      this.mapping = savedMapping;
      this.simulation = savedSimulation;
      this.circuit = savedCircuit;
      this.wireNetIds = savedWireNetIds;
      this.wireColorCache.clear();
      this.wireColorSim = savedWireColorSim;
    }
  }

  /**
   * Captures an animated GIF of the current circuit from a fresh expanded
   * mapping and TimedSimulation seeded with the current input Pin states, so
   * the user's running/paused simulation and simulation time are untouched.
   */
  private async captureAnimatedGif(project: CircProject, circuit: CircCircuit)
    : Promise<GifAnimationResult> {
    const name: string = circuit.name.length > 0 ? circuit.name : 'circuit';
    const frameCount: number = Math.max(4, Math.min(30, Math.trunc(this.gifFrameCount)));
    const steps: number = Math.max(1, Math.min(20, Math.trunc(this.gifStepsPerFrame)));
    const savedPins: SavedPinState[] = this.mapping !== null ?
      captureInputPinStates(this.mapping) : [];
    const frameMapping: CircuitMappingResult = mapExpandedProject(project, name);
    if (savedPins.length > 0) {
      restoreInputPinStates(frameMapping, savedPins);
    }
    const simOptions: SimulationOptionsConfig = readCircuitSimulationOptions(project, name);
    const timed: TimedSimulation = new TimedSimulation(frameMapping, simOptions);
    const halfStep: number = Math.max(1, CircDocumentPanel.clockHalfStepTicks(frameMapping));
    const frames: Uint8Array[] = [];
    let width: number = 0;
    let height: number = 0;
    for (let i: number = 0; i < frameCount; i++) {
      this.status = '正在捕获动画 GIF 帧 ' + String(i + 1) + '/' + String(frameCount) + '…';
      let snapshot: TimedSnapshot;
      if (i === 0) {
        snapshot = timed.resetTime();
      } else {
        const delta: number = this.gifUseHalfSteps ? halfStep * steps : steps;
        snapshot = timed.advanceTime(delta, delta);
      }
      const canvas: ExportCanvas = this.buildExportCanvasWithSimulation(circuit,
        this.exportScale, frameMapping, snapshot.result);
      if (i === 0) {
        width = canvas.width;
        height = canvas.height;
      }
      const rgba: Uint8Array = await CircGifExporter.captureFrame(canvas.ctx, canvas.width,
        canvas.height);
      frames.push(rgba);
    }
    if (frames.length === 0 || width <= 0 || height <= 0) {
      throw new Error('没有可导出的动画帧');
    }
    const loopCount: number = this.gifLoopForever ? 0 : 1;
    const bytes: Uint8Array = CircGifExporter.encodeFrames(width, height, frames,
      this.gifDelayCentis, loopCount);
    return { bytes: bytes, frameCount: frames.length };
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
    if (this.exportingPdf || this.exportingSvg || this.exportingTikz || this.exportingJpeg ||
      this.exportingGif || this.exportingBatch || this.sharingPng) {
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
      const canvas: ExportCanvas = this.buildExportCanvas(circuit, this.exportScale);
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
    if (this.exportingImage || this.exportingSvg || this.exportingTikz || this.exportingJpeg ||
      this.exportingGif || this.exportingBatch || this.sharingPng) {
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
      const canvas: ExportCanvas = this.buildExportCanvas(circuit, this.exportScale);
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

  /** Opens the compact print options panel for the current circuit. */
  openPrintPanel(): void {
    const circuit: CircCircuit | null = this.circuit;
    if (this.project === null || circuit === null) {
      this.status = '没有可打印的电路';
      return;
    }
    if (circuit.components.length === 0 && circuit.wires.length === 0) {
      this.status = '电路为空，没有可打印的内容';
      return;
    }
    this.optionsOpen = false;
    this.showRecent = false;
    this.catalogOpen = false;
    this.hierarchyOpen = false;
    this.circuitChooser = false;
    this.exportOptionsOpen = false;
    this.printPanelOpen = true;
    this.status = '选择打印选项';
  }

  closePrintPanel(): void {
    this.printPanelOpen = false;
  }

  /** Opens the compact export options panel (scale, GIF delay, directory batch). */
  openExportOptions(): void {
    this.optionsOpen = false;
    this.showRecent = false;
    this.catalogOpen = false;
    this.hierarchyOpen = false;
    this.circuitChooser = false;
    this.printPanelOpen = false;
    this.exportOptionsOpen = true;
    this.status = '导出选项';
  }

  closeExportOptions(): void {
    this.exportOptionsOpen = false;
  }

  /** Page description shown in the print preview panel. */
  private printPreviewInfo(): string {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return '白底打印预览 · 无电路';
    }
    const bounds: Box = this.circuitBounds(circuit);
    const info: CircPdfPageInfo = circPdfPageInfo(bounds.w + IMAGE_PADDING * 2,
      bounds.h + IMAGE_PADDING * 2, this.currentPrintOptions());
    return '白底打印预览 · ' + info.paperLabel + ' ' + info.orientationLabel + ' · ' +
      String(info.pageWidth) + '×' + String(info.pageHeight) + ' pt · 页边距 ' +
      String(info.margin) + ' pt · ' + info.scaleLabel;
  }

  private currentPrintOptions(): CircPdfOptions {
    return {
      paper: this.printPaper,
      orientation: this.printOrientation,
      scaleMode: this.printScale
    };
  }

  private printBusy(): boolean {
    return this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingJpeg || this.exportingGif || this.exportingBatch || this.sharingPng ||
      this.printingPdf;
  }

  private canPrintCircuit(): boolean {
    if (this.project === null) {
      this.status = '没有可打印的电路';
      return false;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可打印的 PDF';
      return false;
    }
    if (this.printBusy()) {
      this.status = '正在导出、分享或打印，请稍候';
      return false;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return false;
    }
    return true;
  }

  private async buildPrintReadyPdf(): Promise<PrintedPdfFile | null> {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      this.status = '电路为空，没有可打印的 PDF';
      return null;
    }
    const canvas: ExportCanvas = this.buildExportCanvas(circuit);
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    return await CircPdfPrinter.buildPrintPdf(context, canvas.ctx, canvas.width, canvas.height,
      CircDocumentPanel.exportName(circuit), this.currentPrintOptions());
  }

  /**
   * Generates a print-ready PDF with the chosen options and opens the system
   * print preview. When the print service is unavailable, falls back to the
   * system share panel so the PDF can still be printed or saved.
   */
  async printPdf(): Promise<void> {
    if (!this.canPrintCircuit()) {
      return;
    }
    this.printingPdf = true;
    this.status = '正在生成打印 PDF…';
    let file: PrintedPdfFile | null = null;
    try {
      file = await this.buildPrintReadyPdf();
    } catch (err) {
      this.printingPdf = false;
      this.status = '生成打印 PDF 失败：' + CircDocumentPanel.describe(err);
      return;
    }
    if (file === null) {
      this.printingPdf = false;
      return;
    }
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const pdfFile: PrintedPdfFile = file;
    this.status = '正在打开系统打印预览…';
    try {
      await CircPdfPrinter.printPdfFile(context, pdfFile.path, (state: string): void => {
        if (state === 'succeed') {
          this.status = '打印完成';
        } else if (state === 'fail') {
          this.status = '打印失败';
        } else if (state === 'cancel') {
          this.status = '已取消打印';
        } else if (state === 'blocked') {
          this.status = '打印任务被阻塞，请检查打印服务';
        }
        if (state === 'succeed' || state === 'fail' || state === 'cancel') {
          this.printingPdf = false;
        }
      });
      this.status = '已打开系统打印预览，请选择打印机并确认';
    } catch (err) {
      // Native print service rejected the job (permission, no print service, ...).
      const reason: string = CircPdfPrinter.describeError(err as Object);
      try {
        const stillOpen: boolean = await CircPdfPrinter.sharePdfFile(context, pdfFile.path,
          pdfFile.displayName, (): void => {
            this.status = '已关闭 PDF 分享面板';
            this.printingPdf = false;
          });
        this.status = stillOpen ?
          '系统打印不可用（' + reason + '），已打开分享面板发送 PDF' :
          '已关闭 PDF 分享面板';
      } catch (shareErr) {
        this.printingPdf = false;
        this.status = '系统打印不可用（' + reason + '），分享 PDF 失败：' +
          CircDocumentPanel.describe(shareErr);
      }
    }
  }

  /** Generates the print-ready PDF and opens the system share panel for it. */
  async sharePrintPdf(): Promise<void> {
    if (!this.canPrintCircuit()) {
      return;
    }
    this.printingPdf = true;
    this.status = '正在生成打印 PDF…';
    try {
      const file: PrintedPdfFile | null = await this.buildPrintReadyPdf();
      if (file === null) {
        this.printingPdf = false;
        return;
      }
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const stillOpen: boolean = await CircPdfPrinter.sharePdfFile(context, file.path,
        file.displayName, (): void => {
          this.status = '已关闭 PDF 分享面板';
          this.printingPdf = false;
        });
      if (stillOpen) {
        this.status = '已打开 PDF 分享面板，可选择打印服务或其他应用';
      }
    } catch (err) {
      this.printingPdf = false;
      this.status = '分享打印 PDF 失败：' + CircDocumentPanel.describe(err);
    }
  }

  /** Generates the print-ready PDF with the current options and saves it via picker. */
  async savePrintPdf(): Promise<void> {
    if (!this.canPrintCircuit()) {
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return;
    }
    this.printingPdf = true;
    this.status = '正在生成打印 PDF…';
    try {
      const canvas: ExportCanvas = this.buildExportCanvas(circuit);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircPdfPrinter.savePrintPdf(context, canvas.ctx,
        canvas.width, canvas.height, CircDocumentPanel.exportName(circuit),
        this.currentPrintOptions());
      if (uri === null) {
        this.status = '已取消保存打印 PDF';
        return;
      }
      this.status = '已保存打印 PDF ' + CircPdfExporter.fileName(circuit.name);
    } catch (err) {
      this.status = '保存打印 PDF 失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.printingPdf = false;
    }
  }

  /** Builds encoded batch items and base name for directory/ZIP batch export. */
  private async buildBatchDirectoryPayload(project: CircProject, kind: string)
    : Promise<BatchDirectoryPayload> {
    let baseName: string = project.mainName;
    if (baseName.length === 0) {
      const currentCircuit: CircCircuit | null = this.circuit;
      baseName = currentCircuit !== null ? currentCircuit.name : project.circuits[0].name;
    }
    if (baseName.length === 0) {
      baseName = 'circuits';
    }
    let items: CircBatchItem[] = [];
    if (kind === 'svg') {
      items = CircDirectoryExporter.buildSvgItems(project, this.mapping,
        this.currentCircuitName());
    } else {
      const frames: CircBatchFrame[] = [];
      for (let i: number = 0; i < project.circuits.length; i++) {
        const itemCircuit: CircCircuit = project.circuits[i];
        if (itemCircuit.components.length === 0 && itemCircuit.wires.length === 0) {
          continue;
        }
        const name: string = itemCircuit.name.length > 0 ? itemCircuit.name : 'circuit';
        this.status = '正在渲染批量导出 ' + String(i + 1) + '/' +
          String(project.circuits.length) + '：' + name;
        const canvas: ExportCanvas = this.buildExportCanvas(itemCircuit, this.exportScale);
        const rgba: Uint8Array = await CircGifExporter.captureFrame(canvas.ctx,
          canvas.width, canvas.height);
        frames.push(new CircBatchFrame(name, canvas.width, canvas.height, rgba));
      }
      if (frames.length === 0) {
        throw new Error('工程中没有可导出的电路');
      }
      const format: CircBatchFormat = kind === 'gif' ?
        CircBatchFormat.GIF : CircBatchFormat.JPEG;
      items = await CircBatchExporter.encodeFrames(frames, format, 90, this.gifDelayCentis);
    }
    if (items.length === 0) {
      throw new Error('工程中没有可导出的电路');
    }
    return { items: items, baseName: baseName };
  }

  /** Exports every non-empty project circuit as individual files into the app sandbox. */
  async exportBatchDirectory(kind: string): Promise<void> {
    this.stopAuto();
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    if (this.exportingBatch) {
      this.status = '正在批量导出，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingJpeg || this.exportingGif || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    if (project.circuits.length === 0) {
      this.status = '工程中没有可导出的电路';
      return;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.exportingBatch = true;
    this.status = '正在批量导出到目录…';
    try {
      const payload: BatchDirectoryPayload = await this.buildBatchDirectoryPayload(project, kind);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const result: DirectoryExportResult = await CircDirectoryExporter.writeItems(context,
        payload.items, payload.baseName);
      const summary: string = CircDirectoryExporter.summary(result);
      this.status = '已批量导出 ' + String(result.fileCount) + ' 个文件。目录：' +
        result.directory + '；文件：' + summary;
    } catch (err) {
      this.status = '批量目录导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingBatch = false;
    }
  }

  /**
   * Packs every non-empty project circuit into a ZIP archive and saves it
   * through the system document picker (works where folder pickers are absent).
   */
  async exportBatchDirectoryZip(kind: string): Promise<void> {
    this.stopAuto();
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    if (this.exportingBatch) {
      this.status = '正在批量导出，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingJpeg || this.exportingGif || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    if (project.circuits.length === 0) {
      this.status = '工程中没有可导出的电路';
      return;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.exportingBatch = true;
    this.status = '正在打包 ZIP（系统保存选择器）…';
    try {
      const payload: BatchDirectoryPayload = await this.buildBatchDirectoryPayload(project, kind);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircDirectoryExporter.saveZip(context, payload.items,
        payload.baseName);
      if (uri === null) {
        this.status = '已取消 ZIP 导出';
        return;
      }
      this.status = '已导出 ' + String(payload.items.length) + ' 个文件到 ZIP：' + uri;
    } catch (err) {
      this.status = '批量 ZIP 导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingBatch = false;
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
    if (this.exportingSvg || this.exportingImage || this.exportingPdf || this.exportingTikz ||
      this.exportingJpeg || this.exportingGif || this.exportingBatch) {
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
    if (this.exportingTikz || this.exportingImage || this.exportingPdf || this.exportingSvg ||
      this.exportingJpeg || this.exportingGif || this.exportingBatch) {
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
   * Renders the whole circuit into an offscreen canvas and saves it as JPEG
   * through the system save picker.
   */
  async exportJpeg(): Promise<void> {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可导出的 JPEG';
      return;
    }
    if (this.exportingJpeg) {
      this.status = '正在导出 JPEG，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingGif || this.exportingBatch || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.exportingJpeg = true;
    this.status = '正在导出 JPEG…';
    try {
      const canvas: ExportCanvas = this.buildExportCanvas(circuit, this.exportScale);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircJpegExporter.saveCanvas(context, canvas.ctx,
        canvas.width, canvas.height, CircDocumentPanel.exportName(circuit));
      if (uri === null) {
        this.status = '已取消导出 JPEG';
        return;
      }
      this.status = '已导出 JPEG ' + CircJpegExporter.fileName(circuit.name);
    } catch (err) {
      this.status = 'JPEG 导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingJpeg = false;
    }
  }

  /**
   * Renders the whole circuit into an offscreen canvas and saves a static
   * single-frame GIF89a through the system save picker.
   */
  async exportGif(): Promise<void> {
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null || (circuit.components.length === 0 && circuit.wires.length === 0)) {
      this.status = '电路为空，没有可导出的 GIF';
      return;
    }
    if (this.exportingGif) {
      this.status = '正在导出 GIF，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingJpeg || this.exportingBatch || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.exportingGif = true;
    this.status = this.gifAnimated ? '正在捕获动画 GIF…' : '正在导出 GIF…';
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      if (this.gifAnimated) {
        const result: GifAnimationResult = await this.captureAnimatedGif(project, circuit);
        this.status = '正在编码并保存动画 GIF…';
        const uri: string | null = await CircGifExporter.saveEncoded(context, result.bytes,
          CircDocumentPanel.exportName(circuit));
        if (uri === null) {
          this.status = '已取消导出 GIF';
          return;
        }
        this.status = '已导出动画 GIF ' + CircGifExporter.fileName(circuit.name) +
          '（' + String(result.frameCount) + ' 帧）';
        return;
      }
      const canvas: ExportCanvas = this.buildExportCanvas(circuit, this.exportScale);
      const uri: string | null = await CircGifExporter.saveCanvas(context, canvas.ctx,
        canvas.width, canvas.height, CircDocumentPanel.exportName(circuit),
        this.gifDelayCentis);
      if (uri === null) {
        this.status = '已取消导出 GIF';
        return;
      }
      this.status = '已导出 GIF ' + CircGifExporter.fileName(circuit.name);
    } catch (err) {
      this.status = 'GIF 导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingGif = false;
    }
  }

  /** Lets the user pick JPEG or GIF before batch exporting all project circuits. */
  private chooseBatchExport(): void {
    if (this.project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    if (this.exportingBatch) {
      this.status = '正在批量导出，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingJpeg || this.exportingGif || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    AlertDialog.show({
      title: '批量导出工程电路',
      message: '将工程内全部非空电路打包为 ZIP 文件',
      primaryButton: {
        value: 'JPEG ZIP',
        action: (): void => {
          this.exportBatch(CircBatchFormat.JPEG);
        }
      },
      secondaryButton: {
        value: 'GIF ZIP',
        action: (): void => {
          this.exportBatch(CircBatchFormat.GIF);
        }
      }
    });
  }

  /**
   * Renders every non-empty circuit in the project, encodes JPEG or static GIF
   * items and saves them together as a deterministic ZIP archive.
   */
  async exportBatch(format: CircBatchFormat): Promise<void> {
    this.stopAuto();
    const project: CircProject | null = this.project;
    if (project === null) {
      this.status = '没有可导出的电路';
      return;
    }
    if (this.exportingBatch) {
      this.status = '正在批量导出，请稍候';
      return;
    }
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingJpeg || this.exportingGif || this.sharingPng) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    if (project.circuits.length === 0) {
      this.status = '工程中没有可导出的电路';
      return;
    }
    if (this.ensureStore() === null) {
      this.status = '无法获取应用上下文';
      return;
    }
    this.exportingBatch = true;
    this.status = '正在批量导出…';
    try {
      const frames: CircBatchFrame[] = [];
      for (let i: number = 0; i < project.circuits.length; i++) {
        const itemCircuit: CircCircuit = project.circuits[i];
        if (itemCircuit.components.length === 0 && itemCircuit.wires.length === 0) {
          continue;
        }
        const name: string = itemCircuit.name.length > 0 ? itemCircuit.name : 'circuit';
        const canvas: ExportCanvas = this.buildExportCanvas(itemCircuit, this.exportScale);
        const rgba: Uint8Array = await CircGifExporter.captureFrame(canvas.ctx,
          canvas.width, canvas.height);
        frames.push(new CircBatchFrame(name, canvas.width, canvas.height, rgba));
      }
      if (frames.length === 0) {
        this.status = '工程中没有可导出的电路';
        return;
      }
      const items: CircBatchItem[] = await CircBatchExporter.encodeFrames(frames, format, 90,
        this.gifDelayCentis);
      let baseName: string = project.mainName;
      if (baseName.length === 0) {
        const currentCircuit: CircCircuit | null = this.circuit;
        baseName = currentCircuit !== null ? currentCircuit.name : project.circuits[0].name;
      }
      if (baseName.length === 0) {
        baseName = 'circuits';
      }
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircBatchExporter.saveZip(context, items, baseName);
      if (uri === null) {
        this.status = '已取消批量导出';
        return;
      }
      this.status = '已批量导出 ' + items.length + ' 个电路：' +
        CircBatchExporter.zipFileName(baseName);
    } catch (err) {
      this.status = '批量导出失败：' + CircDocumentPanel.describe(err);
    } finally {
      this.exportingBatch = false;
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
    if (this.exportingImage || this.exportingPdf || this.exportingSvg || this.exportingTikz ||
      this.exportingJpeg || this.exportingGif || this.exportingBatch) {
      this.status = '正在导出或分享，请稍候';
      return;
    }
    this.sharingPng = true;
    this.status = '正在准备分享图片…';
    try {
      const canvas: ExportCanvas = this.buildExportCanvas(circuit, this.exportScale);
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
        const box: Box = this.pinBox(component, i);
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
    if (this.hierarchyOpen) {
      this.refreshHierarchyPanel();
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
      this.userChangedSpeed = false;
      this.applyPreferenceSpeed();
      if (snapshot === null) {
        return;
      }
      this.applySnapshot(snapshot);
      this.status = this.t('已重置时间 @ tick 0 · 0 ms', 'Time reset @ tick 0 · 0 ms');
    } catch (err) {
      this.status = '重置失败：' + CircDocumentPanel.describe(err);
    }
    this.redraw();
  }

  selectSpeed(index: number): void {
    this.userChangedSpeed = true;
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
    ctx.fillStyle = this.canvasBgColor();
    ctx.fillRect(0, 0, w, h);

    const circuit: CircCircuit | null = this.circuit;
    if (circuit === null) {
      return;
    }
    let viewport: WorldRect | null = null;
    if (this.zoom > 0) {
      viewport = {
        minX: -this.panX / this.zoom,
        minY: -this.panY / this.zoom,
        maxX: (w - this.panX) / this.zoom,
        maxY: (h - this.panY) / this.zoom
      };
    }
    ctx.save();
    ctx.translate(this.panX, this.panY);
    ctx.scale(this.zoom, this.zoom);
    if (this.showGrid) {
      this.drawGrid(ctx, w, h);
    }
    this.drawWires(ctx, circuit, viewport);
    if (this.editMode) {
      this.drawWireEditHighlights(ctx, circuit);
    }
    this.drawComponents(ctx, circuit, viewport);
    if (this.editMode) {
      this.drawEditOverlays(ctx, circuit);
    }
    ctx.restore();
  }

  private drawGrid(ctx: CanvasRenderingContext2D, w: number, h: number): void {
    if (this.zoom <= 0 || this.gridSize <= 0) {
      return;
    }
    const step: number = this.gridSize;
    const left: number = Math.floor((-this.panX) / this.zoom / step) * step;
    const top: number = Math.floor((-this.panY) / this.zoom / step) * step;
    const right: number = (-this.panX + w) / this.zoom;
    const bottom: number = (-this.panY + h) / this.zoom;
    ctx.strokeStyle = this.lightMode ? '#e2e8f0' : '#16233a';
    ctx.lineWidth = 1 / this.zoom;
    ctx.beginPath();
    for (let x: number = left; x <= right; x += step) {
      ctx.moveTo(x, top);
      ctx.lineTo(x, bottom);
    }
    for (let y: number = top; y <= bottom; y += step) {
      ctx.moveTo(left, y);
      ctx.lineTo(right, y);
    }
    ctx.stroke();
  }

  private snapNumber(value: number): number {
    if (!this.snapToGridEnabled || this.gridSize <= 0) {
      return Math.round(value);
    }
    return Math.round(value / this.gridSize) * this.gridSize;
  }

  private snapPoint(point: CircPoint): CircPoint {
    if (!this.snapToGridEnabled || this.gridSize <= 0) {
      return { x: Math.round(point.x), y: Math.round(point.y) };
    }
    return snapPointToGrid(point, this.gridSize);
  }

  private displayLoc(component: CircComponent, index: number): CircPoint {
    if (this.editMode && this.dragIndex >= 0 && this.dragLoc !== null &&
      (index === this.dragIndex || this.selectedIndices.indexOf(index) >= 0)) {
      return {
        x: component.loc.x + this.dragDeltaX,
        y: component.loc.y + this.dragDeltaY
      };
    }
    return component.loc;
  }

  private drawOutlineRect(ctx: CanvasRenderer, x: number, y: number, w: number, h: number): void {
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + w, y);
    ctx.lineTo(x + w, y + h);
    ctx.lineTo(x, y + h);
    ctx.closePath();
  }

  private drawWireEditHighlights(ctx: CanvasRenderer, circuit: CircCircuit): void {
    const wires: CircWire[] = circuit.wires;
    if (this.wireToolMode) {
      ctx.fillStyle = '#94a3b8';
      for (let i: number = 0; i < wires.length; i++) {
        const wire: CircWire = wires[i];
        ctx.beginPath();
        ctx.arc(wire.from.x, wire.from.y, 3, 0, Math.PI * 2);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(wire.to.x, wire.to.y, 3, 0, Math.PI * 2);
        ctx.fill();
      }
    }
    if (this.selectedWireIndex >= 0 && this.selectedWireIndex < wires.length) {
      const selected: CircWire = wires[this.selectedWireIndex];
      ctx.lineCap = 'round';
      ctx.strokeStyle = '#f472b6';
      ctx.lineWidth = 7;
      ctx.beginPath();
      ctx.moveTo(selected.from.x, selected.from.y);
      ctx.lineTo(selected.to.x, selected.to.y);
      ctx.stroke();
      if (this.wireToolMode) {
        ctx.fillStyle = '#38bdf8';
        ctx.beginPath();
        ctx.arc(selected.from.x, selected.from.y, 5, 0, Math.PI * 2);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(selected.to.x, selected.to.y, 5, 0, Math.PI * 2);
        ctx.fill();
      }
      if (this.wireSplitPoint !== null) {
        ctx.fillStyle = '#fbbf24';
        ctx.beginPath();
        ctx.arc(this.wireSplitPoint.x, this.wireSplitPoint.y, 4, 0, Math.PI * 2);
        ctx.fill();
      }
    }
    if (this.wireAnchor !== null) {
      ctx.strokeStyle = '#4ade80';
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.arc(this.wireAnchor.x, this.wireAnchor.y, 6, 0, Math.PI * 2);
      ctx.stroke();
      ctx.fillStyle = '#4ade80';
      ctx.beginPath();
      ctx.arc(this.wireAnchor.x, this.wireAnchor.y, 2, 0, Math.PI * 2);
      ctx.fill();
    }
  }

  private drawEditOverlays(ctx: CanvasRenderer, circuit: CircCircuit): void {
    const indices: number[] = sanitizeSelection(circuit.components.length, this.selectedIndices);
    if (indices.length > 1) {
      let minX: number = Number.MAX_VALUE;
      let minY: number = Number.MAX_VALUE;
      let maxX: number = -Number.MAX_VALUE;
      let maxY: number = -Number.MAX_VALUE;
      for (let i: number = 0; i < indices.length; i++) {
        const component: CircComponent = circuit.components[indices[i]];
        const loc: CircPoint = this.displayLoc(component, indices[i]);
        minX = Math.min(minX, loc.x);
        maxX = Math.max(maxX, loc.x);
        minY = Math.min(minY, loc.y);
        maxY = Math.max(maxY, loc.y);
      }
      ctx.strokeStyle = '#38bdf8';
      ctx.lineWidth = 1.5;
      this.drawOutlineRect(ctx, minX - 50, minY - 50,
        Math.max(100, maxX - minX + 100), Math.max(100, maxY - minY + 100));
      ctx.stroke();
    }
    for (let i: number = 0; i < indices.length; i++) {
      const component: CircComponent = circuit.components[indices[i]];
      const loc: CircPoint = this.displayLoc(component, indices[i]);
      ctx.lineWidth = 2;
      ctx.strokeStyle = indices.length === 1 ? '#fbbf24' : '#fde68a';
      if (isAnnotationComponent(component)) {
        const bounds: AnnotationBounds | null = annotationBounds(component, loc.x, loc.y);
        if (bounds !== null) {
          ctx.strokeRect(bounds.minX - 3, bounds.minY - 3,
            bounds.maxX - bounds.minX + 6, bounds.maxY - bounds.minY + 6);
        }
        continue;
      }
      const box: EditBox = this.componentEditBox(component, loc, indices[i]);
      this.roundRect(ctx, box.x - 2, box.y - 2, box.w + 4, box.h + 4, 6);
      ctx.stroke();
    }
    if (this.marqueeActive) {
      const rect: WorldRect = rectFromPoints(this.marqueeStart, this.marqueeEnd);
      const width: number = rect.maxX - rect.minX;
      const height: number = rect.maxY - rect.minY;
      ctx.fillStyle = 'rgba(56, 189, 248, 0.14)';
      ctx.strokeStyle = '#38bdf8';
      ctx.lineWidth = 1.5;
      this.drawOutlineRect(ctx, rect.minX, rect.minY, width, height);
      ctx.fill();
      ctx.stroke();
    }
  }

  private applyProject(project: CircProject, circuitName: string, okMessage: string,
    resetDraft: boolean = true): void {
    this.stopAuto();
    this.controller.bind(null, 1);
    this.cancelEditDrag();
    this.multiSelectMode = false;
    this.wireToolMode = false;
    this.wireAnchor = null;
    this.wireIssueText = '导线诊断：-';
    this.wireIssueCount = 0;
    this.clearSelection();
    this.editMode = false;
    this.catalogOpen = false;
    this.libraryPanelOpen = false;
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
    this.historyLabels.length = 0;
    this.redoLabels.length = 0;
    this.historyPanelOpen = false;
    this.statsPanelOpen = false;
    this.appearanceOpen = false;
    this.appearancePins = [];
    this.appearancePreview = [];
    this.appearanceMessage = '';
    this.appearanceSelectedPin = -1;
    this.appearanceShapes = [];
    this.appearanceSelectedShape = -1;
    this.appearanceShapeUnsupported = 0;
    this.historyUndoLabels = [];
    this.historyRedoLabels = [];
    this.statsLines = [];
    this.hierarchyRoot = null;
    this.hierarchyScope = null;
    this.hierarchyRootCircuit = '';
    this.annotationPanelOpen = false;
    this.pokePanelOpen = false;
    this.hierarchyPokeTargets = [];
    this.hierarchyPokeValues = [];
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
      this.refreshWireDiagnostics();
      this.mapping = mapping;
      this.simulator = simulator;
      this.timedSimulation = new TimedSimulation(mapping, simOptions);
      this.timedSimulation.resetTime();
      this.controller.bind(this.timedSimulation, CircDocumentPanel.clockHalfStepTicks(mapping));
      if (!this.userChangedSpeed) {
        this.applyPreferenceSpeed();
      }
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
      if (this.hierarchyOpen) {
        this.refreshHierarchyPanel();
      }
    } catch (err) {
      this.timedSimulation = null;
      this.simulation = null;
      this.editor = null;
      this.merger = null;
      this.historyActions.length = 0;
      this.redoActions.length = 0;
      this.historyLabels.length = 0;
      this.redoLabels.length = 0;
      this.controller.bind(null, 1);
      this.tickCount = 0;
      this.elapsedMs = 0;
      this.syncHistoryState();
      this.status = '映射失败：' + CircDocumentPanel.describe(err);
      this.simText = '映射失败';
      this.outputText = 'S = -   C = -';
    }
    if (this.hierarchyOpen) {
      this.refreshHierarchyPanel();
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
          } else if (this.editMode && this.marqueeActive) {
            this.updateMarquee(tx, ty);
          } else if (this.editMode && this.wireDragFrom !== null) {
            this.redraw();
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
        if (this.editMode && this.wireDragFrom !== null) {
          this.finishWireVertexDrag();
        } else if (this.editMode && this.dragIndex >= 0) {
          this.finishEditDrag();
        } else if (this.editMode && this.marqueeActive) {
          this.finishMarquee();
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
    this.pokeAtWorld(p);
  }

  private pinBox(component: CircComponent, index: number): Box {
    return this.pinBoxAt(component, component.loc, index);
  }

  private pinFacing(component: CircComponent, index: number): string {
    const circuit: CircCircuit | null = this.circuit;
    if (circuit !== null) {
      const override: string = pinPositionOverride(circuit, index);
      if (override.length > 0) {
        return override;
      }
    }
    return CircDocumentPanel.attr(component, 'facing', 'east');
  }

  private pinBoxAt(component: CircComponent, loc: CircPoint, index: number): Box {
    const facing: string = this.pinFacing(component, index);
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

  private drawWires(ctx: CanvasRenderer, circuit: CircCircuit,
    viewport: WorldRect | null): void {
    const wires: CircWire[] = circuit.wires;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    const fallback: string = this.wireFallbackColor();
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      if (viewport !== null) {
        const minX: number = wire.from.x < wire.to.x ? wire.from.x : wire.to.x;
        const maxX: number = wire.from.x < wire.to.x ? wire.to.x : wire.from.x;
        const minY: number = wire.from.y < wire.to.y ? wire.from.y : wire.to.y;
        const maxY: number = wire.from.y < wire.to.y ? wire.to.y : wire.from.y;
        if (maxX < viewport.minX - 12 || minX > viewport.maxX + 12 ||
          maxY < viewport.minY - 12 || minY > viewport.maxY + 12) {
          continue;
        }
      }
      let color: string = fallback;
      if (i < this.wireNetIds.length) {
        color = this.netColor(this.wireNetIds[i], fallback);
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
    if (sim !== this.wireColorSim) {
      this.wireColorCache.clear();
      this.wireColorSim = sim;
    }
    const cached: string | undefined = this.wireColorCache.get(netId);
    if (cached !== undefined) {
      return cached;
    }
    const value: Value | undefined = sim.values.get(netId);
    if (value === undefined) {
      return fallback;
    }
    const color: string = CircDocumentPanel.valueColor(value.toBinaryString());
    this.wireColorCache.set(netId, color);
    return color;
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

  private drawComponents(ctx: CanvasRenderer, circuit: CircCircuit,
    viewport: WorldRect | null): void {
    const components: CircComponent[] = circuit.components;
    const evolution: boolean =
      effectiveAppearanceMode(circuit) === APPEARANCE_EVOLUTION;
    const baseStroke: string = evolution ? '#38bdf8' : (this.lightMode ? '#64748b' : '#94a3b8');
    for (let i: number = 0; i < components.length; i++) {
      const component: CircComponent = components[i];
      const loc: CircPoint = this.displayLoc(component, i);
      if (isAnnotationComponent(component)) {
        if (viewport !== null) {
          const annotationBox: AnnotationBounds | null =
            annotationBounds(component, loc.x, loc.y);
          if (annotationBox !== null &&
            (annotationBox.maxX < viewport.minX - 8 || annotationBox.minX > viewport.maxX + 8 ||
              annotationBox.maxY < viewport.minY - 8 || annotationBox.minY > viewport.maxY + 8)) {
            continue;
          }
        }
        this.drawAnnotation(ctx, component, loc);
        continue;
      }
      const geo: DeviceGeometry = this.componentGeometry(component, i);
      if (viewport !== null &&
        (loc.x + geo.right < viewport.minX - 12 || loc.x + geo.left > viewport.maxX + 12 ||
          loc.y + geo.bottom < viewport.minY - 12 || loc.y + geo.top > viewport.maxY + 12)) {
        continue;
      }
      const isPin: boolean = component.name === 'Pin';
      const valueText: string = this.componentValueText(i);
      let fill: string = this.componentFillColor();
      if (isPin && this.showPinValues && valueText.indexOf('1') >= 0) {
        fill = this.lightMode ? '#dcfce7' : '#123a25';
      }
      const override: string = isPin && this.circuit !== null ?
        pinLabelOverride(this.circuit, i) : '';
      const labelAttr: string = CircDocumentPanel.attr(component, 'label', '');
      const labelText: string = override.length > 0 ? override : labelAttr;
      const pinOutput: boolean = CircDocumentPanel.attr(component, 'output', 'false') === 'true' ||
        CircDocumentPanel.attr(component, 'type', 'input') === 'output';
      const options: DevicePaintOptions = {
        fillColor: fill,
        baseStrokeColor: baseStroke,
        mutedColor: this.mutedColor(),
        accentColor: '#38bdf8',
        bgColor: this.canvasBgColor(),
        labelText: labelText,
        valueText: valueText,
        showValue: isPin ? this.showPinValues : true,
        pinOutput: pinOutput,
        selected: false,
        evolution: evolution,
        lightMode: this.lightMode
      };
      paintDevice(ctx, geo, loc, options);
    }
  }

  private drawAnnotation(ctx: CanvasRenderer, component: CircComponent,
    loc: CircPoint): void {
    if (isTextAnnotation(component)) {
      const font: AnnotationFont = parseAnnotationFont(component.attributes['font']);
      const text: string = component.attributes['text'] ?? '';
      const computedBounds: AnnotationBounds | null =
        annotationBounds(component, loc.x, loc.y);
      if (computedBounds === null) {
        return;
      }
      const bounds: AnnotationBounds = computedBounds;
      const rawColor: string = component.attributes['color'] ?? '#000000';
      let color: string = rawColor;
      if (!this.lightMode && (rawColor === '#000000' || rawColor === '#000')) {
        color = '#e2e8f0';
      }
      const stylePrefix: string = (font.italic ? 'italic ' : '') + (font.bold ? 'bold ' : '');
      ctx.font = stylePrefix + String(font.size) + 'px ' + font.family;
      ctx.fillStyle = color;
      ctx.textBaseline = 'top';
      const halign: string = normalizeHAlign(component.attributes['halign']);
      if (halign === 'left') {
        ctx.textAlign = 'left';
      } else if (halign === 'right') {
        ctx.textAlign = 'right';
      } else {
        ctx.textAlign = 'center';
      }
      const lines: string[] = text.split('\n');
      const lineHeight: number = font.size * 1.25;
      const anchorX: number = halign === 'left' ? bounds.minX :
        (halign === 'right' ? bounds.maxX : (bounds.minX + bounds.maxX) / 2);
      for (let i: number = 0; i < lines.length; i++) {
        ctx.fillText(lines[i], anchorX, bounds.minY + i * lineHeight);
      }
      ctx.textAlign = 'left';
      ctx.textBaseline = 'middle';
      return;
    }
    if (!isImageAnnotation(component)) {
      return;
    }
    const computedBox: AnnotationBounds | null = annotationBounds(component, loc.x, loc.y);
    if (computedBox === null) {
      return;
    }
    const box: AnnotationBounds = computedBox;
    const width: number = Math.max(1, box.maxX - box.minX);
    const height: number = Math.max(1, box.maxY - box.minY);
    ctx.fillStyle = this.lightMode ? '#e2e8f0' : '#1e293b';
    ctx.fillRect(box.minX, box.minY, width, height);
    ctx.strokeStyle = '#94a3b8';
    ctx.lineWidth = 1.5;
    ctx.strokeRect(box.minX, box.minY, width, height);
    ctx.beginPath();
    ctx.moveTo(box.minX, box.minY);
    ctx.lineTo(box.maxX, box.maxY);
    ctx.moveTo(box.minX, box.maxY);
    ctx.lineTo(box.maxX, box.minY);
    ctx.stroke();
    const rawSource: string | undefined = component.attributes['image'];
    const labelSize: number = Math.min(12, Math.max(8, Math.min(width / 6, height / 3)));
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = String(labelSize) + 'px sans-serif';
    ctx.fillStyle = '#94a3b8';
    ctx.fillText('Image', box.minX + width / 2, box.minY + height / 2 - 4);
    ctx.font = String(Math.max(7, labelSize - 3)) + 'px sans-serif';
    ctx.fillText(annotationImageSourceName(rawSource), box.minX + width / 2,
      box.minY + height / 2 + labelSize + 2);
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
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
    const box: Box = this.pinBoxAt(component, loc, index);
    const text: string = this.showPinValues ? this.componentValueText(index) : '';
    const isInput: boolean = CircDocumentPanel.attr(component, 'output', 'false') !== 'true' &&
      CircDocumentPanel.attr(component, 'type', 'input') !== 'output';
    const color: string = this.showPinValues ? CircDocumentPanel.valueColor(text)
      : (this.lightMode ? '#64748b' : '#94a3b8');
    const override: string = this.circuit !== null ? pinLabelOverride(this.circuit, index) : '';
    const label: string = override.length > 0 ? override :
      CircDocumentPanel.attr(component, 'label', '');
    const radius: number = this.circuit !== null &&
      effectiveAppearanceMode(this.circuit) === APPEARANCE_EVOLUTION ? 8 : 3;
    this.roundRect(ctx, box.x, box.y, box.w, box.h, radius);
    if (!this.showPinValues) {
      ctx.fillStyle = this.componentFillColor();
    } else {
      ctx.fillStyle = text.indexOf('1') >= 0 ? (this.lightMode ? '#dcfce7' : '#123a25')
        : this.componentFillColor();
    }
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = isInput ? '#38bdf8' : color;
    ctx.stroke();

    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    if (this.showPinValues) {
      ctx.font = 'bold 18px sans-serif';
      ctx.fillStyle = color;
      ctx.fillText(text, box.x + box.w / 2, box.y + box.h / 2 - 4);
    }
    ctx.font = '11px sans-serif';
    ctx.fillStyle = this.labelColor();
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
    ctx.fillStyle = this.componentFillColor();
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
    ctx.fillStyle = this.labelColor();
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
    ctx.fillStyle = this.componentFillColor();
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
      ctx.fillStyle = this.canvasBgColor();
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
    ctx.fillStyle = this.mutedColor();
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
            .fontColor(this.textColor())
            .backgroundColor(this.cardColor())
            .borderRadius(9)
            .padding(8)
            .onClick(() => {
              this.analysisMode = '';
              this.hexMemory = null;
            })
          Text('存储器 HEX 编辑')
            .fontSize(17)
            .fontColor(this.textColor())
        }
        .width('100%')
        .padding(10)
        if (this.hexMemory === null) {
          Text('选择要编辑的 RAM / ROM')
            .fontSize(14)
            .fontColor(this.textColor())
            .padding(12)
          ForEach(this.hexChoiceIds, (id: string) => {
            Text(id)
              .fontSize(14)
              .fontColor(this.accentColor())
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
      .backgroundColor(this.screenBgColor())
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
              .fontColor(this.textColor())
              .backgroundColor(this.cardColor())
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
              .fontColor(this.textColor())
          }
          .width('100%')
          .padding(10)
          Text('选择要编辑的 PLA 器件')
            .fontSize(14)
            .fontColor(this.textColor())
            .padding(12)
          ForEach(this.plaLabels, (label: string, index: number) => {
            Text(label)
              .fontSize(14)
              .fontColor(this.accentColor())
              .width('100%')
              .padding(12)
              .onClick(() => {
                this.selectPla(index);
              })
          }, (label: string, index: number) => index + ':' + label)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.screenBgColor())
      }
    } else {
    Column() {
      Row() {
        Column() {
          Text(this.circuit !== null ? this.circuit.name + ' (.circ)' : this.t('Logisim 电路 (.circ)', 'Logisim circuit (.circ)'))
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.textColor())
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
              .fontColor(this.mutedColor())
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
        .fontColor(this.accentColor())
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 4 })

      Row({ space: 8 }) {
        Text(this.running ? this.t('运行中', 'Running') : this.t('已暂停', 'Paused'))
          .fontSize(11)
          .fontWeight(600)
          .fontColor(this.running ? '#4ade80' : '#fbbf24')
          .backgroundColor(this.running ? '#10281c' : '#2b2415')
          .borderRadius(9)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
        Text('tick ' + this.tickCount + ' · ' + this.elapsedMs + ' ms')
          .fontSize(11)
          .fontColor(this.mutedColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.t('速度 ', 'Speed ') + this.speedText())
          .fontSize(11)
          .fontColor(this.mutedColor())
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, bottom: 6 })

      if (this.annotationPanelOpen) {
        Scroll() {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text(this.annotationEditIndex >= 0 ? '编辑注释' : '添加注释')
                .fontSize(14)
                .fontWeight(600)
                .fontColor(this.textColor())
                .layoutWeight(1)
              Text('关闭')
                .fontSize(12)
                .fontColor(this.mutedColor())
                .padding(8)
                .onClick(() => {
                  this.annotationPanelOpen = false;
                  this.redraw();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            if (this.annotationMode === 'text') {
              Text('文本').fontSize(11).fontColor(this.mutedColor())
              TextInput({ text: this.annotationTextValue })
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .onChange((value: string): void => {
                  this.annotationTextValue = value;
                })
              Text('字体（族 样式 字号）').fontSize(11).fontColor(this.mutedColor())
              TextInput({ text: this.annotationFontValue })
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .onChange((value: string): void => {
                  this.annotationFontValue = value;
                })
              Text('颜色（#rrggbb）').fontSize(11).fontColor(this.mutedColor())
              TextInput({ text: this.annotationColorValue })
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .onChange((value: string): void => {
                  this.annotationColorValue = value;
                })
              Row({ space: 8 }) {
                Text('水平对齐').fontSize(11).fontColor(this.mutedColor())
                TextInput({ text: this.annotationHAlignValue })
                  .fontSize(13)
                  .fontColor(this.textColor())
                  .backgroundColor(this.cardColor())
                  .layoutWeight(1)
                  .onChange((value: string): void => {
                    this.annotationHAlignValue = value;
                  })
              }.width('100%')
              Row({ space: 8 }) {
                Text('垂直对齐').fontSize(11).fontColor(this.mutedColor())
                TextInput({ text: this.annotationVAlignValue })
                  .fontSize(13)
                  .fontColor(this.textColor())
                  .backgroundColor(this.cardColor())
                  .layoutWeight(1)
                  .onChange((value: string): void => {
                    this.annotationVAlignValue = value;
                  })
              }.width('100%')
            } else {
              Text('图片来源（文件路径或 data:image/...;base64,...）')
                .fontSize(11).fontColor(this.mutedColor())
              TextInput({ text: this.annotationImageSourceValue })
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .onChange((value: string): void => {
                  this.annotationImageSourceValue = value;
                })
              Row({ space: 8 }) {
                Column() {
                  Text('宽度').fontSize(11).fontColor(this.mutedColor())
                  TextInput({ text: this.annotationImageWidthValue })
                    .fontSize(13)
                    .fontColor(this.textColor())
                    .backgroundColor(this.cardColor())
                    .onChange((value: string): void => {
                      this.annotationImageWidthValue = value;
                    })
                }.layoutWeight(1)
                Column() {
                  Text('高度').fontSize(11).fontColor(this.mutedColor())
                  TextInput({ text: this.annotationImageHeightValue })
                    .fontSize(13)
                    .fontColor(this.textColor())
                    .backgroundColor(this.cardColor())
                    .onChange((value: string): void => {
                      this.annotationImageHeightValue = value;
                    })
                }.layoutWeight(1)
              }.width('100%')
              Text('缩放（fit/stretch/cover）').fontSize(11).fontColor(this.mutedColor())
              TextInput({ text: this.annotationScaleValue })
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .onChange((value: string): void => {
                  this.annotationScaleValue = value;
                })
              Text('Harmony 端图片注释显示占位框与来源名称，.circ 中保留原始来源字符串').fontSize(10)
                .fontColor(this.mutedColor())
            }
            Row({ space: 8 }) {
              Text('保存')
                .fontSize(13)
                .fontColor('#0b1220')
                .fontWeight(600)
                .backgroundColor(this.accentColor())
                .borderRadius(8)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .onClick(() => {
                  this.submitAnnotationPanel();
                })
              Text('取消')
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .onClick(() => {
                  this.annotationPanelOpen = false;
                  this.redraw();
                })
            }
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 12, right: 12, top: 8, bottom: 12 })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.pokePanelOpen) {
        Column() {
          Row({ space: 8 }) {
            Text(this.pokePanelTitle)
              .fontSize(14)
              .fontWeight(600)
              .fontColor(this.textColor())
              .layoutWeight(1)
            Text('关闭')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .padding(8)
              .onClick(() => {
                this.pokePanelOpen = false;
                this.redraw();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: 6, bottom: 4 })
          if (this.pokePanelTargets.length === 0) {
            Text('该子电路没有可从外部 Poke 的控件（边界输入由上级网络驱动）')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
              .padding(12)
          } else {
            Scroll() {
              Column() {
                ForEach(this.pokePanelTargets, (target: PokeTarget, index: number) => {
                  Text(target.label + ': ' +
                    (index < this.pokePanelValues.length && this.pokePanelValues[index].length > 0 ?
                      this.pokePanelValues[index] : '-') + '  [点击切换]')
                    .fontSize(12)
                    .fontColor(this.accentColor())
                    .width('100%')
                    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                    .border({ width: { bottom: 1 }, color: '#16233a' })
                    .onClick(() => {
                      this.pokePanelTarget(target);
                    })
                }, (target: PokeTarget, index: number) => target.mappedId + ':' + index)
              }
              .width('100%')
            }
            .width('100%')
            .layoutWeight(1)
          }
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.hierarchyOpen) {
        Column() {
          Row({ space: 8 }) {
            Text('层次与状态')
              .fontSize(14)
              .fontWeight(600)
              .fontColor(this.textColor())
              .layoutWeight(1)
            Text('关闭')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .padding(8)
              .onClick(() => {
                this.toggleHierarchyPanel();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: 6, bottom: 2 })

          Text(this.hierarchyBreadcrumb)
            .fontSize(11)
            .fontColor(this.accentColor())
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ left: 12, right: 12, top: 2, bottom: 4 })

          Row({ space: 8 }) {
            Text('返回上级')
              .fontSize(11)
              .fontColor(this.textColor())
              .backgroundColor(this.cardColor())
              .borderRadius(8)
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .onClick(() => {
                this.exitHierarchyScope(false);
              })
            Text('顶层')
              .fontSize(11)
              .fontColor(this.textColor())
              .backgroundColor(this.cardColor())
              .borderRadius(8)
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .onClick(() => {
                this.exitHierarchyScope(true);
              })
            if (this.hierarchyReadonly) {
              Text('只读检查')
                .fontSize(10)
                .fontColor('#fbbf24')
                .backgroundColor('#2b2415')
                .borderRadius(8)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: 2, bottom: 5 })

          Scroll() {
            Column() {
              if (this.hierarchyRows.length === 0) {
                Text('当前没有可显示的电路层级')
                  .fontSize(12)
                  .fontColor(this.mutedColor())
                  .width('100%')
                  .padding(12)
              }
              ForEach(this.hierarchyRows, (row: HierarchyRow, index: number) => {
                Text(row.text)
                  .fontSize(11)
                  .fontColor(row.color)
                  .width('100%')
                  .padding({
                    left: 12 + row.indent * 12,
                    right: 10,
                    top: 7,
                    bottom: 7
                  })
                  .border({ width: { bottom: 1 }, color: '#16233a' })
                  .onClick(() => {
                    if (row.nodeKey.length > 0) {
                      this.selectHierarchyNode(row.nodeKey);
                    }
                  })
              }, (row: HierarchyRow, index: number) => row.key + ':' + index)

              Text('—— 当前范围检查（只读） ——')
                .fontSize(11)
                .fontColor(this.accentColor())
                .width('100%')
                .padding({ left: 12, right: 12, top: 12, bottom: 4 })
              ForEach(this.hierarchyDetailLines, (line: string, index: number) => {
                Text(line)
                  .fontSize(11)
                  .fontColor(this.mutedColor())
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 2, bottom: 2 })
              }, (line: string, index: number) => index + ':' + line)
              Text('—— 交互 Poke（点击切换） ——')
                .fontSize(11)
                .fontColor(this.accentColor())
                .width('100%')
                .padding({ left: 12, right: 12, top: 12, bottom: 4 })
              if (this.hierarchyPokeTargets.length === 0) {
                Text('此范围没有可切换的输入控件')
                  .fontSize(11)
                  .fontColor(this.mutedColor())
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 2, bottom: 2 })
              }
              ForEach(this.hierarchyPokeTargets, (target: PokeTarget, index: number) => {
                Text(target.label + ': ' +
                  (index < this.hierarchyPokeValues.length && this.hierarchyPokeValues[index].length > 0 ?
                    this.hierarchyPokeValues[index] : '-') + '  [点击切换]')
                  .fontSize(11)
                  .fontColor(this.accentColor())
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                  .border({ width: { bottom: 1 }, color: '#16233a' })
                  .onClick(() => {
                    this.pokeHierarchyTarget(target);
                  })
              }, (target: PokeTarget, index: number) => target.mappedId + ':' + index)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ bottom: 12 })
          }
          .width('100%')
          .layoutWeight(1)
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.historyPanelOpen) {
        Column() {
          Row({ space: 8 }) {
            Text('撤销/重做历史')
              .fontSize(14)
              .fontWeight(600)
              .fontColor(this.textColor())
              .layoutWeight(1)
            Text('清空历史')
              .fontSize(12)
              .fontColor('#fca5a5')
              .backgroundColor('#2a1518')
              .borderRadius(8)
              .padding({ left: 8, right: 8, top: 5, bottom: 5 })
              .onClick(() => {
                this.clearHistoryAction();
              })
            Text('关闭')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .padding(8)
              .onClick(() => {
                this.historyPanelOpen = false;
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 12, right: 12, top: 6, bottom: 4 })

          Scroll() {
            Column() {
              if (this.historyUndoLabels.length === 0 && this.historyRedoLabels.length === 0) {
                Text('暂无编辑历史')
                  .fontSize(12)
                  .fontColor(this.mutedColor())
                  .width('100%')
                  .padding(12)
              }
              if (this.historyUndoLabels.length > 0) {
                Text('可撤销（点击跳转到该步）')
                  .fontSize(11)
                  .fontColor(this.accentColor())
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 6, bottom: 4 })
                ForEach(this.historyUndoLabels, (label: string, index: number) => {
                  Text('撤销 ' + (index + 1) + '：' + label)
                    .fontSize(13)
                    .fontColor(this.textColor())
                    .width('100%')
                    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                    .border({ width: { bottom: 1 }, color: '#16233a' })
                    .onClick(() => {
                      this.jumpHistorySteps(index + 1, true);
                    })
                }, (label: string, index: number) => 'u' + index + ':' + label)
              }
              if (this.historyRedoLabels.length > 0) {
                Text('可重做（点击前进到该步）')
                  .fontSize(11)
                  .fontColor(this.accentColor())
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 6, bottom: 4 })
                ForEach(this.historyRedoLabels, (label: string, index: number) => {
                  Text('重做 ' + (index + 1) + '：' + label)
                    .fontSize(13)
                    .fontColor(this.textColor())
                    .width('100%')
                    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                    .border({ width: { bottom: 1 }, color: '#16233a' })
                    .onClick(() => {
                      this.jumpHistorySteps(index + 1, false);
                    })
                }, (label: string, index: number) => 'r' + index + ':' + label)
              }
            }
            .width('100%')
          }
          .width('100%')
          .layoutWeight(1)
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.statsPanelOpen) {
        Scroll() {
          Column({ space: 8 }) {
            Row() {
              Text('电路统计')
                .fontSize(14)
                .fontWeight(600)
                .fontColor(this.textColor())
                .layoutWeight(1)
              Text('关闭')
                .fontSize(12)
                .fontColor(this.mutedColor())
                .padding(8)
                .onClick(() => {
                  this.statsPanelOpen = false;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            ForEach(this.statsLines, (line: string, index: number) => {
              Text(line)
                .fontSize(13)
                .fontColor(index === 0 ? '#7dd3fc' : '#e2e8f0')
                .width('100%')
            }, (line: string, index: number) => index + ':' + line)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 12, right: 12, top: 8, bottom: 12 })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.appearanceOpen) {
        Scroll() {
          Column({ space: 8 }) {
            Row() {
              Text('外观与布局')
                .fontSize(14)
                .fontWeight(600)
                .fontColor(this.textColor())
                .layoutWeight(1)
              Text('关闭')
                .fontSize(12)
                .fontColor(this.mutedColor())
                .padding(8)
                .onClick(() => {
                  this.appearanceOpen = false;
                  this.redraw();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('当前模式：' + this.appearanceMode +
              (this.appearanceModeExplicit ? '（已保存 appearance 属性）' : '（缺省 classic）'))
              .fontSize(12)
              .fontColor(this.accentColor())
              .width('100%')

            Row({ space: 8 }) {
              Text('经典 classic')
                .fontSize(12)
                .fontColor(this.appearanceMode === APPEARANCE_CLASSIC ? '#0b1220' : '#cbd5e1')
                .fontWeight(this.appearanceMode === APPEARANCE_CLASSIC ? 700 : 400)
                .backgroundColor(this.appearanceMode === APPEARANCE_CLASSIC ? '#38bdf8' : '#111c2e')
                .borderRadius(8)
                .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                .onClick(() => {
                  this.setAppearanceMode(APPEARANCE_CLASSIC);
                })
              Text('Evolution')
                .fontSize(12)
                .fontColor(this.appearanceMode === APPEARANCE_EVOLUTION ? '#0b1220' : '#cbd5e1')
                .fontWeight(this.appearanceMode === APPEARANCE_EVOLUTION ? 700 : 400)
                .backgroundColor(this.appearanceMode === APPEARANCE_EVOLUTION ? '#38bdf8' : '#111c2e')
                .borderRadius(8)
                .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                .onClick(() => {
                  this.setAppearanceMode(APPEARANCE_EVOLUTION);
                })
            }
            .width('100%')

            Text('符号标签（留空使用电路名）')
              .fontSize(11)
              .fontColor(this.mutedColor())
              .width('100%')
            TextInput({ text: this.appearanceSymbolLabel, placeholder: '符号标签' })
              .fontSize(13)
              .fontColor(this.textColor())
              .placeholderColor('#64748b')
              .backgroundColor(this.cardColor())
              .borderRadius(8)
              .onChange((value: string) => {
                this.appearanceSymbolLabel = value;
              })

            Text('引脚外观覆盖（点击选择引脚）')
              .fontSize(11)
              .fontColor(this.mutedColor())
              .width('100%')
            if (this.appearancePins.length === 0) {
              Text('当前电路没有 Pin 引脚')
                .fontSize(12)
                .fontColor(this.mutedColor())
                .width('100%')
            }
            ForEach(this.appearancePins, (pin: AppearancePinEntry) => {
              Row({ space: 6 }) {
                Text('#' + pin.index + ' ' + pin.name + ' · ' + effectivePinLabel(pin) +
                  ' · ' + pin.position)
                  .fontSize(12)
                  .fontColor(pin.index === this.appearanceSelectedPin ? '#0b1220' : '#cbd5e1')
                  .layoutWeight(1)
                Text(pin.index === this.appearanceSelectedPin ? '已选' : '选择')
                  .fontSize(11)
                  .fontColor(pin.index === this.appearanceSelectedPin ? '#0b1220' : '#7dd3fc')
              }
              .width('100%')
              .padding(8)
              .backgroundColor(pin.index === this.appearanceSelectedPin ? '#38bdf8' : '#111c2e')
              .borderRadius(8)
              .onClick(() => {
                this.selectAppearancePin(pin.index);
              })
            }, (pin: AppearancePinEntry) => String(pin.index))
            if (this.appearanceSelectedPin >= 0) {
              Text('选中引脚 #' + this.appearanceSelectedPin + ' 的显示标签覆盖')
                .fontSize(11)
                .fontColor(this.mutedColor())
                .width('100%')
              TextInput({ text: this.appearancePinLabel, placeholder: '留空使用原标签' })
                .fontSize(13)
                .fontColor(this.textColor())
                .placeholderColor('#64748b')
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .onChange((value: string) => {
                  this.appearancePinLabel = value;
                })
              Row({ space: 8 }) {
                Text('位置：' + this.appearancePinPosition)
                  .fontSize(12)
                  .fontColor(this.textColor())
                  .layoutWeight(1)
                Text('切换位置')
                  .fontSize(12)
                  .fontColor(this.accentColor())
                  .backgroundColor(this.cardColor())
                  .borderRadius(8)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.cycleAppearancePinPosition();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }

            Row({ space: 8 }) {
              Text('保存外观覆盖')
                .fontSize(12)
                .fontColor('#0b1220')
                .fontWeight(700)
                .backgroundColor('#38bdf8')
                .borderRadius(8)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  this.applyAppearanceOverrides();
                })
              Text('默认外观重置')
                .fontSize(12)
                .fontColor('#fca5a5')
                .backgroundColor('#2a1518')
                .borderRadius(8)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  this.resetAppearanceDefaults();
                })
            }
            .width('100%')

            Text('自定义图形符号外观（<appear>）')
              .fontSize(12)
              .fontWeight(600)
              .fontColor(this.accentColor())
              .width('100%')
            Text('支持 rect / ellipse / line / polyline / polygon / text / circ-anchor / circ-port；不支持的节点原样保留。')
              .fontSize(10)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SHAPE_KINDS, (kind: string) => {
                Text(kind)
                  .fontSize(10)
                  .fontColor('#0b1220')
                  .backgroundColor('#38bdf8')
                  .borderRadius(6)
                  .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                  .margin({ right: 4, bottom: 4 })
                  .onClick(() => {
                    this.addAppearanceShape(kind);
                  })
              }, (kind: string) => 'addshape:' + kind)
            }
            .width('100%')
            if (this.appearanceShapes.length === 0) {
              Text('当前没有自定义图形；下方预览默认符号。')
                .fontSize(11)
                .fontColor(this.mutedColor())
                .width('100%')
            }
            ForEach(this.appearanceShapes, (shape: AppearanceShape, index: number) => {
              Row({ space: 4 }) {
                Text('#' + (index + 1) + ' ' + appearanceShapeSummary(shape))
                  .fontSize(11)
                  .fontColor(index === this.appearanceSelectedShape ? '#0b1220' : '#cbd5e1')
                  .layoutWeight(1)
                  .maxLines(2)
                Text('选')
                  .fontSize(10)
                  .fontColor(index === this.appearanceSelectedShape ? '#0b1220' : '#7dd3fc')
                  .padding(4)
                  .onClick(() => {
                    this.selectAppearanceShape(index);
                  })
                Text('↑')
                  .fontSize(10)
                  .fontColor(index > 0 ? '#7dd3fc' : '#475569')
                  .padding(4)
                  .onClick(() => {
                    this.moveAppearanceShape(index, -1);
                  })
                Text('↓')
                  .fontSize(10)
                  .fontColor(index + 1 < this.appearanceShapes.length ? '#7dd3fc' : '#475569')
                  .padding(4)
                  .onClick(() => {
                    this.moveAppearanceShape(index, 1);
                  })
                Text('删')
                  .fontSize(10)
                  .fontColor('#fca5a5')
                  .padding(4)
                  .onClick(() => {
                    this.deleteAppearanceShape(index);
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding(6)
              .backgroundColor(index === this.appearanceSelectedShape ? '#38bdf8' : '#111c2e')
              .borderRadius(8)
            }, (shape: AppearanceShape, index: number) =>
              'shape:' + index + ':' + appearanceShapeSummary(shape))
            if (this.selectedAppearanceShape() !== null) {
              if (this.selectedAppearanceShapeUnknown()) {
                Text('该节点未支持编辑，将原样保留。')
                  .fontSize(11)
                  .fontColor('#fbbf24')
                  .width('100%')
              } else {
                ForEach(this.shapeEditorKeys(), (key: string) => {
                  Column({ space: 2 }) {
                    Text(this.shapeFieldLabel(key))
                      .fontSize(10)
                      .fontColor(this.mutedColor())
                      .width('100%')
                    TextInput({ text: this.shapeFieldValue(key) })
                      .fontSize(12)
                      .fontColor(this.textColor())
                      .placeholderColor('#64748b')
                      .backgroundColor(this.cardColor())
                      .borderRadius(6)
                      .height(34)
                      .onChange((value: string) => {
                        this.setShapeFieldValue(key, value);
                      })
                  }
                  .width('100%')
                }, (key: string) => 'sf:' + this.appearanceSelectedShape + ':' + key)
                Text('应用修改')
                  .fontSize(12)
                  .fontColor('#0b1220')
                  .fontWeight(700)
                  .backgroundColor('#38bdf8')
                  .borderRadius(8)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.applyAppearanceShapeEdit();
                  })
              }
            }
            Text('符号预览（只读）')
              .fontSize(11)
              .fontColor(this.mutedColor())
              .width('100%')
            Canvas(this.appearanceCanvasCtx)
              .width('100%')
              .height(170)
              .backgroundColor('#0f172a')
              .borderRadius(8)
              .onReady(() => {
                this.drawAppearancePreview();
              })

            Text(this.appearanceHasAppear ?
              '检测到 <appear> 自定义图形 XML：共 ' + this.appearanceShapes.length +
                ' 个图形，其中 ' + this.appearanceShapeUnsupported + ' 个未支持节点原样保留。' :
              '未检测到 <appear> 自定义图形；使用经典/Evolution 内置绘制。')
              .fontSize(11)
              .fontColor(this.appearanceHasAppear ? '#fbbf24' : '#64748b')
              .width('100%')

            ForEach(this.appearancePreview, (line: string, index: number) => {
              Text(line)
                .fontSize(11)
                .fontColor(index === 0 ? '#7dd3fc' : '#9fb3c8')
                .fontFamily('monospace')
                .width('100%')
            }, (line: string, index: number) => 'ap' + index + ':' + line)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 12, right: 12, top: 8, bottom: 12 })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.mergeChooser) {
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
      } else if (this.libraryPanelOpen) {
        Column() {
          CircLibraryManagerPanel({
            rows: this.libraryRows,
            statusText: this.libraryStatus,
            circuitNames: this.projectCircuitNames(),
            currentMain: this.projectMainName(),
            onAdd: (canonical: string): void => {
              this.handleAddLibrary(canonical);
            },
            onRemove: (libraryName: string): void => {
              this.handleRemoveLibrary(libraryName);
            },
            onSetMain: (circuitName: string): void => {
              this.handleSetMainCircuit(circuitName);
            },
            onClose: (): void => {
              this.closeLibraryManager();
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.circuitChooser) {
        Scroll() {
          Column() {
            if (this.project === null || this.project.circuits.length === 0) {
              Text('工程中没有电路')
                .fontSize(13)
                .fontColor(this.mutedColor())
                .width('100%')
                .padding(16)
            }
            ForEach(buildCircuitTree(this.project, this.currentCircuitName()),
              (node: CircuitTreeNode, index: number) => {
                Row({ space: 6 }) {
                  Text((node.depth > 0 ? '└ ' : '') + node.name)
                    .fontSize(14)
                    .fontColor(node.cycle ? '#fbbf24' : (node.current ? '#7dd3fc' : '#dbeafe'))
                    .fontWeight(node.current ? 700 : 400)
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (node.main) {
                    Text('[主]')
                      .fontSize(10)
                      .fontColor('#0b1220')
                      .backgroundColor('#4ade80')
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  }
                  if (node.current) {
                    Text('[当前]')
                      .fontSize(10)
                      .fontColor('#0b1220')
                      .backgroundColor('#38bdf8')
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  }
                  if (node.cycle) {
                    Text('[循环引用]')
                      .fontSize(10)
                      .fontColor('#fbbf24')
                      .backgroundColor('#2b2415')
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .padding({ left: 14 + node.depth * 18, right: 12, top: 12, bottom: 12 })
                .border({ width: { bottom: 1 }, color: '#16233a' })
                .onClick(() => {
                  if (!node.cycle && this.currentCircuitName() !== node.name) {
                    this.selectCircuit(node.name);
                  }
                })
              }, (node: CircuitTreeNode, index: number) =>
                node.name + '|' + index + '|' + node.depth + '|' +
                (node.main ? 'm' : '') + (node.current ? 'c' : '') + (node.cycle ? 'x' : ''))
          }
          .width('100%')
        }
        .layoutWeight(1)
      } else if (this.editMode && this.catalogOpen) {
        Column() {
          FavoritesCatalogPanel({
            entries: this.catalogEntries,
            errorText: this.catalogError,
            favoriteKeys: this.favoriteKeys,
            onPick: (entry: CatalogEntry): void => {
              this.placeCatalogEntry(entry);
            },
            onToggleFavorite: (entry: CatalogEntry): void => {
              this.toggleCatalogFavorite(entry);
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.exportOptionsOpen) {
        Scroll() {
          Column({ space: 10 }) {
            Row() {
              Text('导出选项')
                .fontSize(15)
                .fontWeight(600)
                .fontColor(this.textColor())
                .layoutWeight(1)
              Text('关闭')
                .fontSize(12)
                .fontColor(this.mutedColor())
                .padding(8)
                .onClick(() => {
                  this.closeExportOptions();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('图片缩放（PNG / JPEG / GIF）')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '0.5x',
                highlighted: this.exportScale === 0.5,
                onTap: (): void => {
                  this.exportScale = 0.5;
                }
              })
              CircActionButton({
                label: '1x',
                highlighted: this.exportScale === 1,
                onTap: (): void => {
                  this.exportScale = 1;
                }
              })
              CircActionButton({
                label: '2x',
                highlighted: this.exportScale === 2,
                onTap: (): void => {
                  this.exportScale = 2;
                }
              })
              CircActionButton({
                label: '4x',
                highlighted: this.exportScale === 4,
                onTap: (): void => {
                  this.exportScale = 4;
                }
              })
            }
            .width('100%')

            Text('GIF 模式')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '静态单帧',
                highlighted: !this.gifAnimated,
                onTap: (): void => {
                  this.gifAnimated = false;
                }
              })
              CircActionButton({
                label: '动画 GIF',
                highlighted: this.gifAnimated,
                onTap: (): void => {
                  this.gifAnimated = true;
                }
              })
            }
            .width('100%')

            Text('GIF 帧延迟')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '0.1 秒',
                highlighted: this.gifDelayCentis === 10,
                onTap: (): void => {
                  this.gifDelayCentis = 10;
                }
              })
              CircActionButton({
                label: '0.25 秒',
                highlighted: this.gifDelayCentis === 25,
                onTap: (): void => {
                  this.gifDelayCentis = 25;
                }
              })
              CircActionButton({
                label: '0.5 秒',
                highlighted: this.gifDelayCentis === 50,
                onTap: (): void => {
                  this.gifDelayCentis = 50;
                }
              })
              CircActionButton({
                label: '1 秒',
                highlighted: this.gifDelayCentis === 100,
                onTap: (): void => {
                  this.gifDelayCentis = 100;
                }
              })
              CircActionButton({
                label: '2 秒',
                highlighted: this.gifDelayCentis === 200,
                onTap: (): void => {
                  this.gifDelayCentis = 200;
                }
              })
            }
            .width('100%')

            Text('动画帧数（4–30）')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '4 帧',
                highlighted: this.gifFrameCount === 4,
                onTap: (): void => {
                  this.gifFrameCount = 4;
                }
              })
              CircActionButton({
                label: '8 帧',
                highlighted: this.gifFrameCount === 8,
                onTap: (): void => {
                  this.gifFrameCount = 8;
                }
              })
              CircActionButton({
                label: '12 帧',
                highlighted: this.gifFrameCount === 12,
                onTap: (): void => {
                  this.gifFrameCount = 12;
                }
              })
              CircActionButton({
                label: '20 帧',
                highlighted: this.gifFrameCount === 20,
                onTap: (): void => {
                  this.gifFrameCount = 20;
                }
              })
              CircActionButton({
                label: '30 帧',
                highlighted: this.gifFrameCount === 30,
                onTap: (): void => {
                  this.gifFrameCount = 30;
                }
              })
            }
            .width('100%')

            Text('帧间隔步进方式')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '时钟半周期',
                highlighted: this.gifUseHalfSteps,
                onTap: (): void => {
                  this.gifUseHalfSteps = true;
                }
              })
              CircActionButton({
                label: 'tick（时间戳）',
                highlighted: !this.gifUseHalfSteps,
                onTap: (): void => {
                  this.gifUseHalfSteps = false;
                }
              })
            }
            .width('100%')

            Text('每帧前进步数（1–20）')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '1',
                highlighted: this.gifStepsPerFrame === 1,
                onTap: (): void => {
                  this.gifStepsPerFrame = 1;
                }
              })
              CircActionButton({
                label: '2',
                highlighted: this.gifStepsPerFrame === 2,
                onTap: (): void => {
                  this.gifStepsPerFrame = 2;
                }
              })
              CircActionButton({
                label: '4',
                highlighted: this.gifStepsPerFrame === 4,
                onTap: (): void => {
                  this.gifStepsPerFrame = 4;
                }
              })
              CircActionButton({
                label: '8',
                highlighted: this.gifStepsPerFrame === 8,
                onTap: (): void => {
                  this.gifStepsPerFrame = 8;
                }
              })
            }
            .width('100%')

            Text('循环方式')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '无限循环',
                highlighted: this.gifLoopForever,
                onTap: (): void => {
                  this.gifLoopForever = true;
                }
              })
              CircActionButton({
                label: '播放一次',
                highlighted: !this.gifLoopForever,
                onTap: (): void => {
                  this.gifLoopForever = false;
                }
              })
            }
            .width('100%')

            Text('批量目录导出（逐个文件，写入应用沙箱）')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: 'JPEG 目录',
                onTap: (): void => {
                  this.exportBatchDirectory('jpeg');
                }
              })
              CircActionButton({
                label: 'GIF 目录',
                onTap: (): void => {
                  this.exportBatchDirectory('gif');
                }
              })
              CircActionButton({
                label: 'SVG 目录',
                onTap: (): void => {
                  this.exportBatchDirectory('svg');
                }
              })
            }
            .width('100%')

            Text('批量导出为 ZIP（系统保存选择器，可存到公共目录）')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: 'JPEG ZIP',
                onTap: (): void => {
                  this.exportBatchDirectoryZip('jpeg');
                }
              })
              CircActionButton({
                label: 'GIF ZIP',
                onTap: (): void => {
                  this.exportBatchDirectoryZip('gif');
                }
              })
              CircActionButton({
                label: 'SVG ZIP',
                onTap: (): void => {
                  this.exportBatchDirectoryZip('svg');
                }
              })
            }
            .width('100%')

            Text('打开导出目录说明')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Text('目录导出会把每个电路写成单独文件到应用沙箱 filesDir/circuit-exports/<名称>-<时间戳>/，状态栏会显示完整目录路径与文件列表。当前 SDK 的 DocumentViewPicker 不提供文件夹选择器，因此无法直接选择任意系统文件夹；需要存到公共目录时请使用上方「批量导出为 ZIP」，它会通过系统保存选择器写入你选择的位置，之后可在文件管理器中解压查看。')
              .fontSize(11)
              .fontColor(this.mutedColor())
              .width('100%')

            Text('当前缩放 ' + String(this.exportScale) + 'x · GIF 延迟 ' +
              String(this.gifDelayCentis) + ' 厘秒 · ' +
              (this.gifAnimated ? '动画 ' + String(this.gifFrameCount) + ' 帧' : '静态单帧') +
              '。动画 GIF 使用克隆映射与独立 TimedSimulation 从重置时刻逐帧捕获，不改变当前仿真的运行状态与时间。')
              .fontSize(11)
              .fontColor(this.mutedColor())
              .width('100%')
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 12 })
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.printPanelOpen) {
        Scroll() {
          Column({ space: 10 }) {
            Row() {
              Text('打印设置')
                .fontSize(15)
                .fontWeight(600)
                .fontColor(this.textColor())
                .layoutWeight(1)
              Text('关闭')
                .fontSize(12)
                .fontColor(this.mutedColor())
                .padding(8)
                .onClick(() => {
                  this.closePrintPanel();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('纸张')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: 'A4',
                highlighted: this.printPaper === CircPrintPaper.A4,
                onTap: (): void => {
                  this.printPaper = CircPrintPaper.A4;
                }
              })
              CircActionButton({
                label: 'Letter',
                highlighted: this.printPaper === CircPrintPaper.LETTER,
                onTap: (): void => {
                  this.printPaper = CircPrintPaper.LETTER;
                }
              })
            }
            .width('100%')

            Text('方向')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '自动',
                highlighted: this.printOrientation === CircPrintOrientation.AUTO,
                onTap: (): void => {
                  this.printOrientation = CircPrintOrientation.AUTO;
                }
              })
              CircActionButton({
                label: '纵向',
                highlighted: this.printOrientation === CircPrintOrientation.PORTRAIT,
                onTap: (): void => {
                  this.printOrientation = CircPrintOrientation.PORTRAIT;
                }
              })
              CircActionButton({
                label: '横向',
                highlighted: this.printOrientation === CircPrintOrientation.LANDSCAPE,
                onTap: (): void => {
                  this.printOrientation = CircPrintOrientation.LANDSCAPE;
                }
              })
            }
            .width('100%')

            Text('缩放')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              CircActionButton({
                label: '适应页面',
                highlighted: this.printScale === CircPrintScaleMode.FIT_PAGE,
                onTap: (): void => {
                  this.printScale = CircPrintScaleMode.FIT_PAGE;
                }
              })
              CircActionButton({
                label: '实际大小',
                highlighted: this.printScale === CircPrintScaleMode.ACTUAL_SIZE,
                onTap: (): void => {
                  this.printScale = CircPrintScaleMode.ACTUAL_SIZE;
                }
              })
            }
            .width('100%')

            Text('打印预览 / 打印机视图')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
            Column() {
              Text(this.printPreviewInfo())
                .fontSize(12)
                .fontColor('#0f172a')
                .width('100%')
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding(14)
            .backgroundColor('#ffffff')
            .borderRadius(8)

            Text('打印将生成白底单页 PDF 并调用系统打印服务；若设备不支持打印，可改用分享或保存 PDF。')
              .fontSize(11)
              .fontColor(this.mutedColor())
              .width('100%')

            Row({ space: 8 }) {
              Text('打印')
                .fontSize(13)
                .fontColor('#0b1220')
                .fontWeight(700)
                .backgroundColor('#38bdf8')
                .borderRadius(9)
                .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                .onClick(() => {
                  this.printPdf();
                })
              Text('分享 PDF')
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .borderRadius(9)
                .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                .onClick(() => {
                  this.sharePrintPdf();
                })
              Text('保存 PDF')
                .fontSize(13)
                .fontColor(this.textColor())
                .backgroundColor(this.cardColor())
                .borderRadius(9)
                .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                .onClick(() => {
                  this.savePrintPdf();
                })
            }
            .width('100%')
            .padding({ top: 4 })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 12 })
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
                .fontColor(this.textColor())
                .layoutWeight(1)
              Text('关闭')
                .fontSize(12)
                .fontColor(this.mutedColor())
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
                .fontColor(this.mutedColor())
                .padding(12)
            } else {
              ForEach(this.recentItems, (item: RecentProject) => {
                Row({ space: 8 }) {
                  Column() {
                    Text(item.name)
                      .fontSize(13)
                      .fontColor(this.textColor())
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
                    .fontColor(this.accentColor())
                    .backgroundColor(this.cardColor())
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
                .backgroundColor(this.cardColor())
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
          .backgroundColor(this.canvasBgColor())
          .accessibilityText(this.t('电路画布：点按输入引脚切换电平，拖动平移，双指缩放',
            'Circuit canvas: tap an input pin to toggle, drag to pan, pinch to zoom'))
          .accessibilityLevel('yes')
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
          if (this.selectedIndex >= 0 && this.isSelectedAnnotation()) {
            Row({ space: 8 }) {
              Text('注释: ' + this.selectedName)
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.textColor())
                .layoutWeight(1)
              Text('编辑注释')
                .fontSize(12)
                .fontColor(this.accentColor())
                .backgroundColor(this.cardColor())
                .borderRadius(8)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  this.openEditAnnotationSelection();
                })
              Text('删除')
                .fontSize(12)
                .fontColor('#fca5a5')
                .backgroundColor('#2a1518')
                .borderRadius(8)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick(() => {
                  this.deleteSelected();
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .alignItems(VerticalAlign.Center)
          } else if (this.selectedIndex >= 0) {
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
          } else if (this.selectedIndices.length > 1) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                Text(this.selectionSummaryText)
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(this.textColor())
                  .layoutWeight(1)
                Text('批量朝向')
                  .fontSize(11)
                  .fontColor(this.mutedColor())
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              Row({ space: 6 }) {
                CircEditChip({
                  label: '东',
                  onTap: (): void => {
                    this.applyBatchFacing('east');
                  }
                })
                CircEditChip({
                  label: '南',
                  onTap: (): void => {
                    this.applyBatchFacing('south');
                  }
                })
                CircEditChip({
                  label: '西',
                  onTap: (): void => {
                    this.applyBatchFacing('west');
                  }
                })
                CircEditChip({
                  label: '北',
                  onTap: (): void => {
                    this.applyBatchFacing('north');
                  }
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          } else if (this.selectedWireIndex >= 0) {
            Column({ space: 6 }) {
              Text(this.selectedWireText)
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.textColor())
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
              Row({ space: 6 }) {
                CircEditChip({
                  label: '删除导线',
                  danger: true,
                  onTap: (): void => {
                    this.deleteSelectedWire();
                  }
                })
                CircEditChip({
                  label: '拆分/加拐点',
                  onTap: (): void => {
                    this.splitSelectedWire();
                  }
                })
                CircEditChip({
                  label: '诊断',
                  onTap: (): void => {
                    this.refreshWireDiagnostics();
                    this.redraw();
                  }
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          } else {
            Text('编辑模式：点选组件可拖动/旋转/属性，点选导线可编辑；“多选”支持框选与对齐')
              .fontSize(12)
              .fontColor(this.mutedColor())
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16, top: 16 })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: 140, maxHeight: 260 })
        .backgroundColor(this.cardColor())
        .border({ width: { top: 1, bottom: 1 }, color: '#23334d' })
      }

      if (this.editMode) {
        Row({ space: 8 }) {
          Text(this.wireIssueText)
            .fontSize(11)
            .fontColor(this.wireIssueCount > 0 ? '#f87171' : '#4ade80')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.selectionSummaryText.length > 0) {
            Text(this.selectionSummaryText)
              .fontSize(11)
              .fontColor(this.accentColor())
              .maxLines(1)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 4, bottom: 2 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.refreshWireDiagnostics();
          this.redraw();
        })

        if (this.selectedIndices.length > 0) {
          Scroll() {
            Row({ space: 6 }) {
              CircEditChip({
                label: '左对齐',
                onTap: (): void => {
                  this.alignSelectionAction(CircAlignMode.LEFT, '左对齐');
                }
              })
              CircEditChip({
                label: '右对齐',
                onTap: (): void => {
                  this.alignSelectionAction(CircAlignMode.RIGHT, '右对齐');
                }
              })
              CircEditChip({
                label: '顶对齐',
                onTap: (): void => {
                  this.alignSelectionAction(CircAlignMode.TOP, '顶对齐');
                }
              })
              CircEditChip({
                label: '底对齐',
                onTap: (): void => {
                  this.alignSelectionAction(CircAlignMode.BOTTOM, '底对齐');
                }
              })
              CircEditChip({
                label: '水平居中',
                onTap: (): void => {
                  this.alignSelectionAction(CircAlignMode.CENTER_H, '水平居中');
                }
              })
              CircEditChip({
                label: '垂直居中',
                onTap: (): void => {
                  this.alignSelectionAction(CircAlignMode.CENTER_V, '垂直居中');
                }
              })
              CircEditChip({
                label: '水平分布',
                onTap: (): void => {
                  this.distributeSelectionAction(CircDistributeAxis.HORIZONTAL, '水平分布');
                }
              })
              CircEditChip({
                label: '垂直分布',
                onTap: (): void => {
                  this.distributeSelectionAction(CircDistributeAxis.VERTICAL, '垂直分布');
                }
              })
              CircEditChip({
                label: '←',
                onTap: (): void => {
                  this.moveSelectionBy(-EDIT_GRID, 0);
                }
              })
              CircEditChip({
                label: '→',
                onTap: (): void => {
                  this.moveSelectionBy(EDIT_GRID, 0);
                }
              })
              CircEditChip({
                label: '↑',
                onTap: (): void => {
                  this.moveSelectionBy(0, -EDIT_GRID);
                }
              })
              CircEditChip({
                label: '↓',
                onTap: (): void => {
                  this.moveSelectionBy(0, EDIT_GRID);
                }
              })
            }
            .padding({ left: 13, right: 13 })
          }
          .width('100%')
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .padding({ top: 2, bottom: 2 })
        }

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
            label: '多选',
            highlighted: this.multiSelectMode,
            onTap: (): void => {
              this.toggleMultiSelectMode();
            }
          })
          CircActionButton({
            label: '连线',
            highlighted: this.wireToolMode,
            onTap: (): void => {
              this.toggleWireToolMode();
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
          CircActionButton({
            label: '合并线',
            onTap: (): void => {
              this.simplifyCollinearWires();
            }
          })
          CircActionButton({
            label: '置顶',
            onTap: (): void => {
              this.bringSelectedToFront();
            }
          })
          CircActionButton({
            label: '置底',
            onTap: (): void => {
              this.sendSelectedToBack();
            }
          })
          CircActionButton({
            label: '历史',
            highlighted: this.historyPanelOpen,
            onTap: (): void => {
              if (this.historyPanelOpen) {
                this.historyPanelOpen = false;
              } else {
                this.openHistoryPanel();
              }
            }
          })
          CircActionButton({
            label: '统计',
            highlighted: this.statsPanelOpen,
            onTap: (): void => {
              if (this.statsPanelOpen) {
                this.statsPanelOpen = false;
              } else {
                this.openStatsPanel();
              }
            }
          })
          CircActionButton({
            label: '外观',
            highlighted: this.appearanceOpen,
            onTap: (): void => {
              if (this.appearanceOpen) {
                this.appearanceOpen = false;
                this.redraw();
              } else {
                this.openAppearancePanel();
              }
            }
          })
          CircActionButton({
            label: '文字',
            highlighted: this.annotationPanelOpen && this.annotationMode === 'text',
            onTap: (): void => {
              this.openAddTextAnnotation();
            }
          })
          CircActionButton({
            label: '图片',
            highlighted: this.annotationPanelOpen && this.annotationMode === 'image',
            onTap: (): void => {
              this.openAddImageAnnotation();
            }
          })
          CircActionButton({
            label: '改注释',
            onTap: (): void => {
              this.openEditAnnotationSelection();
            }
          })
        }
        .width('100%')
        .padding({ left: 13, right: 13, top: 2 })
      }

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        CircActionButton({
          label: this.running ? this.t('暂停', 'Pause') : this.t('开始', 'Start'),
          highlighted: this.running,
          onTap: (): void => {
            this.toggleRun();
          }
        })
        CircActionButton({
          label: this.t('单步', 'Step'),
          onTap: (): void => {
            this.stepSimulation();
          }
        })
        CircActionButton({
          label: this.t('半周期', 'Half cycle'),
          onTap: (): void => {
            this.stepHalfPeriod();
          }
        })
        CircActionButton({
          label: this.t('重置时间', 'Reset time'),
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
            this.libraryPanelOpen = false;
            this.circuitChooser = !this.circuitChooser;
          }
        })
        CircActionButton({
          label: '工程库',
          highlighted: this.libraryPanelOpen,
          onTap: (): void => {
            if (this.libraryPanelOpen) {
              this.closeLibraryManager();
            } else {
              this.openLibraryManager();
            }
          }
        })
        CircActionButton({
          label: '层次',
          highlighted: this.hierarchyOpen,
          onTap: (): void => {
            this.toggleHierarchyPanel();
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
          label: '打印',
          highlighted: this.printPanelOpen,
          onTap: (): void => {
            if (this.printPanelOpen) {
              this.closePrintPanel();
            } else {
              this.openPrintPanel();
            }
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
          label: 'JPEG',
          onTap: (): void => {
            this.exportJpeg();
          }
        })
        CircActionButton({
          label: 'GIF',
          onTap: (): void => {
            this.exportGif();
          }
        })
        CircActionButton({
          label: '批量',
          onTap: (): void => {
            this.chooseBatchExport();
          }
        })
        CircActionButton({
          label: '导出选项',
          highlighted: this.exportOptionsOpen,
          onTap: (): void => {
            if (this.exportOptionsOpen) {
              this.closeExportOptions();
            } else {
              this.openExportOptions();
            }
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
    .padding({ left: this.isWide ? 24 : 0, right: this.isWide ? 24 : 0 })
    .backgroundColor(this.screenBgColor())
    }
  }
}
