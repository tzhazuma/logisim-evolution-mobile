import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
/**
 * Logisim Mobile - FPGA Commander panel.
 *
 * Uses FpgaBoardCatalog / FpgaBoardModel / FpgaConstraints to let the user
 * choose one of the bundled boards (rawfile boards/*.xml), extract top-level
 * circuit ports, auto-assign board pins, edit or clear assignments, run DRC
 * and export a plain-text or CSV constraint listing through the system
 * document picker.
 */

import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { CircProject } from '../core/CircProject';
import { CircFileStore, CircFileError, CircFileErrorKind } from '../core/CircFileStore';
import { FpgaBoardCatalog, FpgaCatalogBoardEntry } from '../core/FpgaBoardCatalog';
import { FpgaNetlist, FpgaNetlistAnalysis, buildFpgaNetlist } from '../core/FpgaNetlist';
import { generateFpgaVhdl, generateFpgaVerilog } from '../core/FpgaHdlGenerator';
import { CircTextExporter } from './CircDocumentExport';
import { FpgaBoardEditorPanel } from './FpgaBoardEditorPanel';
import {
  FpgaBoard,
  FpgaBoardPin,
  FpgaPinDirection,
  parseFpgaBoardXml
} from '../core/FpgaBoardModel';
import {
  FpgaConstraint,
  FpgaDrcReport,
  FpgaPortSpec,
  formatFpgaConstraintList,
  formatFpgaDrcReport,
  fpgaPortSpecsFromProject,
  generateFpgaConstraints,
  runFpgaDrc
} from '../core/FpgaConstraints';

const PANEL_BG: string = '#0b1220';
const CARD_BG: string = '#111c2e';
const CARD_DARK: string = '#0b1422';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const ERROR_TEXT: string = '#f87171';
const OK_TEXT: string = '#4ade80';
const PICKER_CANCELLED_CODE: number = 13900042;
const UTF8: string = 'utf-8';
const BOARDS_CATALOG_RAWFILE: string = 'board-catalog.json';

class FpgaPortRow {
  readonly index: number;
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly pinsText: string;
  readonly ioText: string;
  readonly componentText: string;
  readonly key: string;

  constructor(index: number, name: string, direction: string, width: number,
    pinsText: string, ioText: string, componentText: string) {
    this.index = index;
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.pinsText = pinsText;
    this.ioText = ioText;
    this.componentText = componentText;
    this.key = index + ':' + name + ':' + direction + ':' + width + ':' +
      pinsText + ':' + ioText + ':' + componentText;
  }
}

@Component
struct FpgaActionChip {
  label: string = '';
  highlighted: boolean = false;
  disabled: boolean = false;
  @State lightMode: boolean = false;
  onTap: () => void = () => {};

  aboutToAppear(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    const store: PreferencesStore = new PreferencesStore();
    store.open(context);
    this.lightMode = resolveLightMode(store, context);
  }

  private palette(): PreferencePalette {
    return paletteFor(this.lightMode);
  }

  build() {
    Text(this.label)
      .fontSize(12)
      .fontWeight(this.highlighted ? 700 : 400)
      .fontColor(this.disabled ? this.palette().placeholder : (this.highlighted ? this.palette().onAccent : this.palette().label))
      .backgroundColor(this.highlighted ? this.palette().accent : this.palette().card)
      .borderRadius(9)
      .border({ width: 1, color: this.palette().border })
      .padding({ left: 11, right: 11, top: 8, bottom: 8 })
      .margin({ right: 6, bottom: 6 })
      .onClick(() => {
        if (!this.disabled) {
          this.onTap();
        }
      })
  }
}

@Component
export struct FpgaCommanderPanel {
  @State lightMode: boolean = false;
  @State english: boolean = false;
  private preferencesStore: PreferencesStore = new PreferencesStore();

  private palette(): PreferencePalette {
    return paletteFor(this.lightMode);
  }

  private refreshPreferences(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    this.preferencesStore.open(context);
    this.lightMode = resolveLightMode(this.preferencesStore, context);
    this.english = isEnglishLanguage(this.preferencesStore);
  }

  private t(zh: string, en: string): string {
    return pickLocalized(this.english, zh, en);
  }


  project: CircProject | null = null;
  circuitName: string = '';
  onBack: () => void = () => {};

  @State catalogEntries: FpgaCatalogBoardEntry[] = [];
  @State boardChooserOpen: boolean = false;
  @State selectedBoardId: string = '';
  @State boardSummary: string = '';
  @State boardWarnings: string = '';
  @State rows: FpgaPortRow[] = [];
  @State drcText: string = '';
  @State hdlText: string = '';
  @State drcSummary: string = '';
  @State drcOk: boolean = true;
  @State status: string = '';
  @State statusError: boolean = false;
  @State busy: boolean = false;
  @State exporting: boolean = false;
  @State editingIndex: number = -1;
  @State editingText: string = '';
  @State portCount: number = 0;
  @State portsMessage: string = '';
  @State editorOpen: boolean = false;
  @State editorBoardId: string = '';
  @State editorRawfilePath: string = '';
  @State reportGenerating: boolean = false;
  @State reportText: string = '';

  private boardCache: Map<string, FpgaBoard> = new Map<string, FpgaBoard>();
  private selectedBoard: FpgaBoard | null = null;
  private specs: FpgaPortSpec[] = [];
  private reportGenerationCounter: number = 0;
  private lastReportText: string = '';
  private lastDrcReport: FpgaDrcReport | null = null;
  private lastDrcErrorText: string = '';
  private autoAssignRuns: number = 0;
  private lastAutoAssignedPorts: number = -1;
  private lastAutoAssignedPins: number = 0;
  private lastConstraintExportName: string = '';
  private lastHdlExportName: string = '';
  private lastReportExportName: string = '';

  aboutToAppear(): void {
    this.refreshPreferences();
    this.extractProjectPorts();
    this.loadCatalog();
  }

  private setStatus(message: string, error: boolean): void {
    this.status = message;
    this.statusError = error;
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }

  // -------------------------------------------------------------------------------------------
  // Catalog and board loading

  private async loadCatalog(): Promise<void> {
    this.setStatus(this.t('正在载入 FPGA 开发板目录…', 'Loading FPGA board catalog…'), false);
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const raw: Uint8Array = await context.resourceManager.getRawFileContent(BOARDS_CATALOG_RAWFILE);
      const decoder: util.TextDecoder = util.TextDecoder.create(UTF8);
      const text: string = decoder.decodeToString(raw);
      const parsed: FpgaBoardCatalog = FpgaBoardCatalog.parse(text);
      this.catalogEntries = parsed.entries.slice();
      this.setStatus(this.t('已载入 ', 'Loaded ') + parsed.entries.length + this.t(' 个开发板，请选择板卡', ' boards. Please select a board.'), false);
    } catch (err) {
      this.catalogEntries = [];
      this.setStatus(this.t('开发板目录加载失败：', 'Failed to load board catalog: ') + FpgaCommanderPanel.describe(err), true);
    }
  }

  private async loadBoardModel(entry: FpgaCatalogBoardEntry): Promise<FpgaBoard> {
    const cached: FpgaBoard | undefined = this.boardCache.get(entry.id);
    if (cached !== undefined) {
      return cached;
    }
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const raw: Uint8Array = await context.resourceManager.getRawFileContent(entry.rawfilePath);
    const decoder: util.TextDecoder = util.TextDecoder.create(UTF8);
    const text: string = decoder.decodeToString(raw);
    const board: FpgaBoard = parseFpgaBoardXml(text, entry.rawfilePath, entry.id);
    if (board.name !== entry.name) {
      throw new Error(this.t('板卡 XML 根名称 ', 'Board XML root name ') + board.name + this.t(' 与目录名称 ', ' does not match catalog name ') + entry.name);
    }
    this.boardCache.set(entry.id, board);
    return board;
  }

  private async selectBoard(entry: FpgaCatalogBoardEntry): Promise<void> {
    if (this.busy) {
      return;
    }
    this.boardChooserOpen = false;
    this.busy = true;
    this.setStatus(this.t('正在载入开发板 ', 'Loading board ') + entry.id + '…', false);
    try {
      const board: FpgaBoard = await this.loadBoardModel(entry);
      this.applySelectedBoard(entry, board);
    } catch (err) {
      this.setStatus(this.t('开发板加载失败：', 'Failed to load board: ') + FpgaCommanderPanel.describe(err), true);
    } finally {
      this.busy = false;
    }
  }

  private applySelectedBoard(entry: FpgaCatalogBoardEntry, board: FpgaBoard): void {
    this.selectedBoard = board;
    this.selectedBoardId = entry.id;
    this.editorBoardId = entry.id;
    this.editorRawfilePath = entry.rawfilePath;
    this.boardSummary = this.formatBoardSummary(board);
    let warnings: string = '';
    for (let i: number = 0; i < board.warnings.length; i++) {
      if (warnings.length > 0) {
        warnings += '; ';
      }
      warnings += board.warnings[i].message;
    }
    this.boardWarnings = warnings.length > 0 ? this.t('警告：', 'Warning: ') + warnings : '';
    this.editingIndex = -1;
    this.editingText = '';
    this.lastDrcReport = null;
    this.lastDrcErrorText = '';
    if (this.specs.length > 0) {
      this.doAutoAssignWithStatus(this.t('已选择 ', 'Selected ') + board.name + ' · ');
    } else {
      this.refreshRows();
      this.setStatus(this.t('已选择开发板 ', 'Selected board ') + board.id, false);
    }
  }

  private formatBoardSummary(board: FpgaBoard): string {
    const clockMhz: string = (board.clock.frequencyHz / 1000000).toFixed(2);
    let standards: string = '—';
    if (board.ioStandards.length > 0) {
      standards = board.ioStandards.join(', ');
    }
    const lines: string[] = [];
    lines.push(board.name + this.t('（', ' (') + board.id + this.t('）', ')'));
    lines.push('FPGA' + this.t('：', ': ') + board.fpga.vendor + ' ' + board.fpga.family + ' ' +
      board.fpga.part + this.t(' · 封装 ', ' · Package ') + board.fpga.packageName + this.t(' · 速度 ', ' · Speed ') +
      board.fpga.speedGrade);
    lines.push(this.t('时钟：', 'Clock: ') + board.clock.pin + ' @ ' + clockMhz + ' MHz' + this.t('（', ' (') +
      board.clock.ioStandard + this.t('，', ', ') + board.clock.pullBehavior + this.t('）', ')'));
    lines.push(this.t('资源：', 'Resources: ') + board.components.length + this.t(' 个组件 · ', ' components · ') +
      board.pins.length + this.t(' 个引脚（', ' pins (') + board.uniquePinCount() + this.t(' 个唯一引脚）', ' unique pins)'));
    lines.push(this.t('IO 标准：', 'IO standards: ') + standards);
    return lines.join('\n');
  }

  // -------------------------------------------------------------------------------------------
  // Circuit port extraction and automatic pin assignment

  private extractProjectPorts(): void {
    this.specs = [];
    this.rows = [];
    this.portCount = 0;
    this.drcText = '';
    this.drcSummary = '';
    this.lastDrcReport = null;
    this.lastDrcErrorText = '';
    const project: CircProject | null = this.project;
    if (project === null) {
      this.portsMessage = this.t('未提供电路工程', 'No circuit project provided');
      return;
    }
    try {
      const extracted: FpgaPortSpec[] = fpgaPortSpecsFromProject(project, this.circuitName);
      this.specs = extracted;
      this.portCount = extracted.length;
      this.portsMessage = extracted.length === 0 ?
        this.t('当前工程没有顶层 Pin 端口', 'No top-level Pin ports in this project') : this.t('已提取 ', 'Extracted ') + extracted.length + this.t(' 个顶层端口', ' top-level ports');
      this.refreshRows();
    } catch (err) {
      this.portsMessage = this.t('端口提取失败：', 'Port extraction failed: ') + FpgaCommanderPanel.describe(err);
      this.setStatus(this.portsMessage, true);
    }
  }

  private directionCompatible(portDirection: FpgaPinDirection,
    pinDirection: FpgaPinDirection): boolean {
    if (portDirection === 'input') {
      return pinDirection === 'input' || pinDirection === 'bidir';
    }
    if (portDirection === 'output') {
      return pinDirection === 'output' || pinDirection === 'bidir';
    }
    return pinDirection === 'bidir';
  }

  private autoAssignSpecs(board: FpgaBoard, source: FpgaPortSpec[]): FpgaPortSpec[] {
    const clockKey: string = board.clock.pin.trim().toUpperCase();
    const uniquePins: FpgaBoardPin[] = [];
    const seenPins: Set<string> = new Set<string>();
    for (let i: number = 0; i < board.pins.length; i++) {
      const key: string = board.pins[i].name.trim().toUpperCase();
      if (key.length > 0 && !seenPins.has(key)) {
        seenPins.add(key);
        uniquePins.push(board.pins[i]);
      }
    }
    const used: Set<string> = new Set<string>();
    const result: FpgaPortSpec[] = [];
    for (let i: number = 0; i < source.length; i++) {
      const spec: FpgaPortSpec = source[i];
      if (spec.name.trim().length === 0 || !Number.isSafeInteger(spec.width) ||
        spec.width < 1) {
        result.push(new FpgaPortSpec(spec.name, spec.direction, spec.width, [],
          spec.ioStandard, spec.pullBehavior, spec.source));
        continue;
      }
      const exact: FpgaBoardPin[] = [];
      const fallback: FpgaBoardPin[] = [];
      for (let p: number = 0; p < uniquePins.length; p++) {
        const pin: FpgaBoardPin = uniquePins[p];
        const key: string = pin.name.trim().toUpperCase();
        if (used.has(key) || key === clockKey) {
          continue;
        }
        if (!this.directionCompatible(spec.direction, pin.direction)) {
          continue;
        }
        if (pin.direction === spec.direction) {
          exact.push(pin);
        } else {
          fallback.push(pin);
        }
      }
      const selected: string[] = [];
      for (let p: number = 0; p < exact.length && selected.length < spec.width; p++) {
        const key: string = exact[p].name.trim().toUpperCase();
        selected.push(exact[p].name);
        used.add(key);
      }
      for (let p: number = 0; p < fallback.length && selected.length < spec.width; p++) {
        const key: string = fallback[p].name.trim().toUpperCase();
        selected.push(fallback[p].name);
        used.add(key);
      }
      result.push(new FpgaPortSpec(spec.name, spec.direction, spec.width, selected,
        spec.ioStandard, spec.pullBehavior, spec.source));
    }
    return result;
  }

  private doAutoAssignWithStatus(prefix: string): void {
    const board: FpgaBoard | null = this.selectedBoard;
    if (board === null) {
      this.setStatus(this.t('请先选择开发板', 'Please select a board first'), true);
      return;
    }
    if (this.specs.length === 0) {
      this.setStatus(this.t('当前工程没有顶层端口', 'No top-level ports in this project'), true);
      return;
    }
    try {
      this.specs = this.autoAssignSpecs(board, this.specs);
      this.editingIndex = -1;
      this.editingText = '';
      this.refreshRows();
      this.runDrcInternal();
      let pinCount: number = 0;
      for (let i: number = 0; i < this.specs.length; i++) {
        pinCount += this.specs[i].pins.length;
      }
      this.autoAssignRuns++;
      this.lastAutoAssignedPorts = this.specs.length;
      this.lastAutoAssignedPins = pinCount;
      this.setStatus(prefix + this.t('已自动分配 ', 'Auto-assigned ') + this.specs.length + this.t(' 个端口（', ' ports (') +
        pinCount + this.t(' 个引脚）', ' pins)'), false);
    } catch (err) {
      this.setStatus(this.t('自动分配失败：', 'Auto-assignment failed: ') + FpgaCommanderPanel.describe(err), true);
    }
  }

  private doAutoAssign(): void {
    this.doAutoAssignWithStatus('');
  }

  // -------------------------------------------------------------------------------------------
  // Assignment rows and editing

  private refreshRows(): void {
    const board: FpgaBoard | null = this.selectedBoard;
    const rows: FpgaPortRow[] = [];
    for (let i: number = 0; i < this.specs.length; i++) {
      const spec: FpgaPortSpec = this.specs[i];
      let ioText: string = spec.ioStandard.length > 0 ? spec.ioStandard : '—';
      let componentText: string = '—';
      if (board !== null && spec.pins.length > 0) {
        const standards: string[] = [];
        const components: string[] = [];
        for (let p: number = 0; p < spec.pins.length; p++) {
          const pin: FpgaBoardPin | null = board.findPin(spec.pins[p]);
          if (pin === null) {
            continue;
          }
          const standard: string = pin.explicitIoStandard !== null ?
            pin.explicitIoStandard : 'Default';
          if (standards.indexOf(standard) < 0) {
            standards.push(standard);
          }
          const component: string = pin.componentType +
            (pin.componentLabel.length > 0 ? ' · ' + pin.componentLabel : '');
          if (components.indexOf(component) < 0) {
            components.push(component);
          }
        }
        if (standards.length > 0) {
          ioText = standards.join(', ');
        }
        if (components.length > 0) {
          componentText = components.join(', ');
        }
      }
      const pinsText: string = spec.pins.length > 0 ?
        spec.pins.join(', ') : this.t('（未分配）', '(unassigned)');
      rows.push(new FpgaPortRow(i, spec.name, spec.direction, spec.width,
        pinsText, ioText, componentText));
    }
    this.rows = rows;
    this.portCount = this.specs.length;
  }

  private startEdit(index: number): void {
    if (index < 0 || index >= this.specs.length) {
      return;
    }
    this.editingIndex = index;
    this.editingText = this.specs[index].pins.join(', ');
  }

  private cancelEdit(): void {
    this.editingIndex = -1;
    this.editingText = '';
  }

  private applyEdit(): void {
    const index: number = this.editingIndex;
    if (index < 0 || index >= this.specs.length) {
      this.cancelEdit();
      return;
    }
    const spec: FpgaPortSpec = this.specs[index];
    const pins: string[] = [];
    const parts: string[] = this.editingText.split(',');
    for (let i: number = 0; i < parts.length; i++) {
      const pin: string = parts[i].trim();
      if (pin.length > 0) {
        pins.push(pin);
      }
    }
    const updated: FpgaPortSpec = new FpgaPortSpec(spec.name, spec.direction,
      spec.width, pins, spec.ioStandard, spec.pullBehavior, spec.source);
    const next: FpgaPortSpec[] = [];
    for (let i: number = 0; i < this.specs.length; i++) {
      next.push(i === index ? updated : this.specs[i]);
    }
    this.specs = next;
    this.editingIndex = -1;
    this.editingText = '';
    this.refreshRows();
    this.runDrcInternal();
    this.setStatus(this.t('已更新 ', 'Updated pin assignment for ') + spec.name, false);
  }

  private clearPort(index: number): void {
    if (index < 0 || index >= this.specs.length) {
      return;
    }
    const spec: FpgaPortSpec = this.specs[index];
    const updated: FpgaPortSpec = new FpgaPortSpec(spec.name, spec.direction,
      spec.width, [], spec.ioStandard, spec.pullBehavior, spec.source);
    const next: FpgaPortSpec[] = [];
    for (let i: number = 0; i < this.specs.length; i++) {
      next.push(i === index ? updated : this.specs[i]);
    }
    this.specs = next;
    if (this.editingIndex === index) {
      this.editingIndex = -1;
      this.editingText = '';
    }
    this.refreshRows();
    this.runDrcInternal();
    this.setStatus(this.t('已清除 ', 'Cleared pin assignment for ') + spec.name, false);
  }

  private clearAll(): void {
    const next: FpgaPortSpec[] = [];
    for (let i: number = 0; i < this.specs.length; i++) {
      const spec: FpgaPortSpec = this.specs[i];
      next.push(new FpgaPortSpec(spec.name, spec.direction, spec.width, [],
        spec.ioStandard, spec.pullBehavior, spec.source));
    }
    this.specs = next;
    this.editingIndex = -1;
    this.editingText = '';
    this.refreshRows();
    this.drcText = '';
    this.drcSummary = '';
    this.lastDrcReport = null;
    this.lastDrcErrorText = '';
    this.setStatus(this.t('已清空全部引脚分配', 'Cleared all pin assignments'), false);
  }

  // -------------------------------------------------------------------------------------------
  // DRC and export

  private runDrcInternal(): void {
    const board: FpgaBoard | null = this.selectedBoard;
    if (board === null) {
      return;
    }
    try {
      const report: FpgaDrcReport = runFpgaDrc(board, this.specs);
      this.lastDrcReport = report;
      this.lastDrcErrorText = '';
      this.drcText = formatFpgaDrcReport(report);
      this.drcOk = report.ok;
      this.drcSummary = report.ok ?
        this.t('DRC 通过：', 'DRC passed: ') + report.warningCount + this.t(' 个警告', ' warnings') :
        this.t('DRC：', 'DRC: ') + report.errorCount + this.t(' 个错误，', ' errors, ') + report.warningCount + this.t(' 个警告', ' warnings');
    } catch (err) {
      this.lastDrcReport = null;
      this.lastDrcErrorText = FpgaCommanderPanel.describe(err);
      this.drcText = this.t('DRC 执行失败：', 'DRC failed: ') + this.lastDrcErrorText;
      this.drcOk = false;
      this.drcSummary = this.t('DRC 执行失败', 'DRC failed');
    }
  }

  private runDrc(): void {
    if (this.selectedBoard === null) {
      this.setStatus(this.t('请先选择开发板', 'Please select a board first'), true);
      return;
    }
    if (this.specs.length === 0) {
      this.drcText = '';
      this.drcSummary = '';
      this.setStatus(this.t('当前工程没有可检查的端口', 'No ports to check in this project'), true);
      return;
    }
    this.runDrcInternal();
    this.setStatus(this.drcSummary, !this.drcOk);
  }

  private static csvEscape(value: string): string {
    if (value.indexOf(',') >= 0 || value.indexOf('"') >= 0 ||
      value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0) {
      return '"' + value.replace(/"/g, '""') + '"';
    }
    return value;
  }

  private buildCsv(board: FpgaBoard, constraints: FpgaConstraint[]): string {
    const lines: string[] = [];
    lines.push('port,bit,direction,width,board_pin,io_standard,pull_behavior,' +
      'component_type,component_label\n');
    for (let i: number = 0; i < constraints.length; i++) {
      const constraint: FpgaConstraint = constraints[i];
      for (let bit: number = 0; bit < constraint.width; bit++) {
        const pinName: string = bit < constraint.pins.length ?
          constraint.pins[bit] : '';
        const pin: FpgaBoardPin | null = pinName.length > 0 ?
          board.findPin(pinName) : null;
        const ioStandard: string = constraint.effectiveIoStandard;
        const pull: string = constraint.requestedPullBehavior;
        const componentType: string = pin !== null ? pin.componentType : '';
        const componentLabel: string = pin !== null ? pin.componentLabel : '';
        lines.push(FpgaCommanderPanel.csvEscape(constraint.port) + ',' +
          bit + ',' + constraint.direction + ',' + constraint.width + ',' +
          FpgaCommanderPanel.csvEscape(pinName) + ',' +
          FpgaCommanderPanel.csvEscape(ioStandard) + ',' +
          FpgaCommanderPanel.csvEscape(pull) + ',' +
          FpgaCommanderPanel.csvEscape(componentType) + ',' +
          FpgaCommanderPanel.csvEscape(componentLabel) + '\n');
      }
    }
    return lines.join('');
  }

  private exportFileName(csv: boolean): string {
    let base: string = this.circuitName.length > 0 ?
      this.circuitName : this.selectedBoardId;
    let safe: string = '';
    for (let i: number = 0; i < base.length; i++) {
      const ch: string = base.charAt(i);
      if (ch === '/' || ch === '\\' || ch === ':' || ch === '*' || ch === '?' ||
        ch === '"' || ch === '<' || ch === '>' || ch === '|') {
        safe += '_';
      } else {
        safe += ch;
      }
    }
    safe = safe.trim();
    if (safe.length === 0) {
      safe = 'fpga';
    }
    return safe + '_fpga_constraints' + (csv ? '.csv' : '.txt');
  }

  private async exportConstraints(csv: boolean): Promise<void> {
    if (this.exporting) {
      return;
    }
    const board: FpgaBoard | null = this.selectedBoard;
    if (board === null) {
      this.setStatus(this.t('请先选择开发板再导出约束', 'Select a board before exporting constraints'), true);
      return;
    }
    if (this.specs.length === 0) {
      this.setStatus(this.t('当前工程没有可导出的端口', 'No ports to export in this project'), true);
      return;
    }
    this.exporting = true;
    try {
      const constraints: FpgaConstraint[] = generateFpgaConstraints(board, this.specs);
      const text: string = csv ? this.buildCsv(board, constraints) :
        formatFpgaConstraintList(constraints);
      const fileName: string = this.exportFileName(csv);
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [fileName];
      options.fileSuffixChoices = csv ? [this.t('CSV 表格 (.csv)|.csv', 'CSV table (.csv)|.csv')] : [this.t('文本文件 (.txt)|.txt', 'Text file (.txt)|.txt')];
      let uri: string = '';
      try {
        const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
        if (uris.length === 0) {
          this.setStatus(this.t('已取消导出', 'Export cancelled'), false);
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.setStatus(this.t('已取消导出', 'Export cancelled'), false);
          return;
        }
        throw err as Error;
      }
      const store: CircFileStore = new CircFileStore(context);
      await store.writeText(uri, text);
      this.lastConstraintExportName = fileName;
      this.setStatus(this.t('已导出：', 'Exported: ') + fileName, false);
    } catch (err) {
      if (err instanceof CircFileError &&
        (err as CircFileError).kind === CircFileErrorKind.Cancelled) {
        this.setStatus(this.t('已取消导出', 'Export cancelled'), false);
      } else {
        this.setStatus(this.t('导出失败：', 'Export failed: ') + FpgaCommanderPanel.describe(err), true);
      }
    } finally {
      this.exporting = false;
    }
  }

  private async exportHdl(vhdl: boolean): Promise<void> {
    if (this.exporting || this.busy) {
      return;
    }
    const project: CircProject | null = this.project;
    if (project === null) {
      this.setStatus(this.t('当前没有可生成 HDL 的工程', 'No project available for HDL generation'), true);
      return;
    }
    this.exporting = true;
    this.setStatus(vhdl ? this.t('正在生成 VHDL…', 'Generating VHDL…') : this.t('正在生成 Verilog…', 'Generating Verilog…'), false);
    try {
      const netlist: FpgaNetlist = FpgaNetlist.build(project, this.circuitName);
      const analysis: FpgaNetlistAnalysis = netlist.analysis;
      this.hdlText = analysis.toText();
      if (!analysis.isValid()) {
        this.setStatus(this.t('网表分析未通过：', 'Netlist analysis failed: ') + analysis.unsupported.length +
          this.t(' 个不支持组件，', ' unsupported components, ') + analysis.errors.length + this.t(' 个错误', ' errors'), true);
        return;
      }
      let constraints: FpgaConstraint[] | null = null;
      const board: FpgaBoard | null = this.selectedBoard;
      if (board !== null && this.specs.length > 0) {
        try {
          constraints = generateFpgaConstraints(board, this.specs);
        } catch (err) {
          constraints = null;
        }
      }
      const text: string = vhdl ? generateFpgaVhdl(netlist, constraints) :
        generateFpgaVerilog(netlist, constraints);
      const base: string = this.circuitName.length > 0 ? this.circuitName : netlist.topName;
      const suffix: string = vhdl ? '.vhd' : '.v';
      const defaultName: string = vhdl ? 'circuit.vhd' : 'circuit.v';
      const choices: string[] = vhdl ? [this.t('VHDL 源码 (.vhd)|.vhd', 'VHDL source (.vhd)|.vhd')] :
        [this.t('Verilog 源码 (.v)|.v', 'Verilog source (.v)|.v')];
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircTextExporter.saveText(context, text, base,
        suffix, defaultName, choices);
      if (uri === null) {
        this.setStatus(this.t('已取消导出', 'Export cancelled'), false);
        return;
      }
      const warningNote: string = analysis.warnings.length > 0 ?
        this.t('（', ' (') + analysis.warnings.length + this.t(' 个警告）', ' warnings)') : '';
      const exportedHdlName: string = CircTextExporter.fileName(base, suffix, defaultName);
      this.lastHdlExportName = exportedHdlName;
      this.setStatus(this.t('已导出：', 'Exported: ') + exportedHdlName + warningNote, false);
    } catch (err) {
      this.setStatus(this.t('HDL 导出失败：', 'HDL export failed: ') + FpgaCommanderPanel.describe(err), true);
    } finally {
      this.exporting = false;
    }
  }


  // -------------------------------------------------------------------------------------------
  // Flow report

  private async reportYield(token: number): Promise<boolean> {
    await new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, 0);
    });
    return token === this.reportGenerationCounter && this.reportGenerating;
  }

  private cancelReportGeneration(): void {
    this.reportGenerationCounter++;
    this.reportGenerating = false;
    this.setStatus(this.t('已取消生成流程报告', 'Flow report generation cancelled'), false);
  }

  private async generateReport(): Promise<void> {
    this.reportGenerationCounter++;
    const token: number = this.reportGenerationCounter;
    this.reportGenerating = true;
    this.setStatus(this.t('正在生成流程报告…', 'Generating flow report…'), false);
    const ready: boolean = await this.reportYield(token);
    if (!ready) {
      return;
    }
    try {
      const report: string | null = await this.buildFlowReport(token);
      if (report === null || token !== this.reportGenerationCounter) {
        return;
      }
      this.lastReportText = report;
      this.reportText = report;
      this.reportGenerating = false;
      this.setStatus(this.t('已生成流程报告', 'Flow report generated'), false);
    } catch (err) {
      if (token !== this.reportGenerationCounter) {
        return;
      }
      this.reportGenerating = false;
      const message: string = this.t('生成流程报告失败：', 'Failed to generate flow report: ') + FpgaCommanderPanel.describe(err);
      this.setStatus(message, true);
    }
  }

  private async buildFlowReport(token: number): Promise<string | null> {
    const lines: string[] = [];
    const out: string[] = [];
    const board: FpgaBoard | null = this.selectedBoard;
    const circuit: string = this.circuitName;
    const project: CircProject | null = this.project;
    const specs: FpgaPortSpec[] = this.specs.slice();
    const stamp: string = new Date().toLocaleString();

    lines.push(this.t('FPGA 流程报告', 'FPGA Flow Report'));
    lines.push(this.t('生成时间：', 'Generated: ') + stamp);
    lines.push(board !== null ? this.t('开发板：', 'Board: ') + board.name + this.t('（', ' (') + board.id + this.t('）', ')') :
      this.t('开发板：未选择', 'Board: not selected'));
    lines.push(circuit.length > 0 ? this.t('电路：', 'Circuit: ') + circuit : this.t('电路：（未提供）', 'Circuit: (not provided)'));
    lines.push('');

    // 1. Board
    lines.push(this.t('[一、开发板信息]', '[1. Board information]'));
    if (board === null) {
      lines.push(this.t('开发板：未选择', 'Board: not selected'));
    } else {
      lines.push(this.t('开发板 ID：', 'Board ID: ') + board.id);
      lines.push(this.t('名称：', 'Name: ') + board.name);
      lines.push(this.t('厂商：', 'Vendor: ') + board.fpga.vendor);
      lines.push(this.t('系列：', 'Family: ') + board.fpga.family);
      lines.push(this.t('型号：', 'Part: ') + board.fpga.part);
      lines.push(this.t('封装：', 'Package: ') + board.fpga.packageName);
      lines.push(this.t('速度等级：', 'Speed grade: ') + board.fpga.speedGrade);
      const clockMhz: string = (board.clock.frequencyHz / 1000000).toFixed(2);
      lines.push(this.t('时钟：', 'Clock: ') + board.clock.pin + ' @ ' + clockMhz + ' MHz' + this.t('（', ' (') +
        board.clock.ioStandard + this.t('，', ', ') + board.clock.pullBehavior + this.t('）', ')'));
      lines.push(this.t('资源摘要：', 'Resources: ') + board.components.length + this.t(' 个组件 · ', ' components · ') +
        board.pins.length + this.t(' 个引脚（', ' pins (') + board.uniquePinCount() + this.t(' 个唯一引脚）', ' unique pins)'));
      const standards: string = board.ioStandards.length > 0 ?
        board.ioStandards.join(', ') : '—';
      lines.push(this.t('IO 标准：', 'IO standards: ') + standards);
      if (board.warnings.length > 0) {
        const warningTexts: string[] = [];
        for (let i: number = 0; i < board.warnings.length; i++) {
          warningTexts.push(board.warnings[i].message);
        }
        lines.push(this.t('开发板警告：', 'Board warnings: ') + warningTexts.join('; '));
      }
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 2. Ports and constraints
    lines.push(this.t('[二、电路端口与约束]', '[2. Circuit ports and constraints]'));
    let assignedPorts: number = 0;
    let assignedPins: number = 0;
    let unassignedPorts: number = 0;
    for (let i: number = 0; i < specs.length; i++) {
      const pins: string[] = specs[i].pins;
      if (pins.length === 0) {
        unassignedPorts++;
      } else {
        assignedPorts++;
        assignedPins += pins.length;
      }
    }
    if (specs.length === 0) {
      lines.push(this.t('未提取到顶层端口（未提供工程或电路中没有 Pin 端口）', 'No top-level ports extracted (no project provided or circuit has no Pin ports)'));
    } else {
      for (let i: number = 0; i < specs.length; i++) {
        const spec: FpgaPortSpec = specs[i];
        const pinsText: string = spec.pins.length > 0 ? spec.pins.join(', ') : this.t('（未分配）', '(unassigned)');
        lines.push('  ' + spec.name + ' · ' + spec.direction + ' · ' + spec.width +
          ' bit → ' + pinsText);
      }
      lines.push(this.t('已分配端口：', 'Assigned ports: ') + assignedPorts + ' / ' + specs.length +
        this.t('，未分配端口：', ', unassigned ports: ') + unassignedPorts + this.t('，已分配引脚：', ', assigned pins: ') + assignedPins);
    }
    let constraintError: string = '';
    if (board !== null && specs.length > 0) {
      try {
        const constraints: FpgaConstraint[] = generateFpgaConstraints(board, specs);
        lines.push(this.t('约束导出文本（exportText）：', 'Constraint export text (exportText): '));
        lines.push(formatFpgaConstraintList(constraints).trimEnd());
        lines.push(this.t('约束导出 CSV（exportCsv）：', 'Constraint export CSV (exportCsv): '));
        lines.push(this.buildCsv(board, constraints).trimEnd());
      } catch (err) {
        constraintError = FpgaCommanderPanel.describe(err);
        lines.push(this.t('约束导出失败：', 'Constraint export failed: ') + constraintError);
      }
    } else {
      lines.push(this.t('（无可用约束导出）', '(no constraint export available)'));
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 3. Auto assign
    lines.push(this.t('[三、自动分配操作]', '[3. Auto-assignment operations]'));
    lines.push(this.t('自动分配执行次数：', 'Auto-assignment runs: ') + this.autoAssignRuns);
    if (this.lastAutoAssignedPorts >= 0) {
      lines.push(this.t('最近一次自动分配：', 'Last auto-assignment: ') + this.lastAutoAssignedPorts + this.t(' 个端口，', ' ports, ') +
        this.lastAutoAssignedPins + this.t(' 个引脚', ' pins'));
    } else {
      lines.push(this.t('最近一次自动分配：未执行', 'Last auto-assignment: not run'));
    }
    lines.push(this.t('当前未分配端口：', 'Currently unassigned ports: ') + unassignedPorts);
    lines.push('');

    // 4. DRC
    lines.push(this.t('[四、DRC 状态]', '[4. DRC status]'));
    let drc: FpgaDrcReport | null = this.lastDrcReport;
    let drcError: string = this.lastDrcErrorText;
    if (drc === null && board !== null && specs.length > 0 && drcError.length === 0) {
      try {
        drc = runFpgaDrc(board, specs);
      } catch (err) {
        drcError = FpgaCommanderPanel.describe(err);
      }
    }
    if (drcError.length > 0) {
      lines.push(this.t('DRC 执行失败：', 'DRC failed: ') + drcError);
    }
    if (drc === null) {
      lines.push(this.t('DRC 状态：尚未运行 DRC', 'DRC status: not run yet'));
    } else {
      if (drc.errorCount > 0) {
        lines.push(this.t('DRC 状态：发现 ', 'DRC status: ') + drc.errorCount + this.t(' 个错误，', ' errors, ') +
          drc.warningCount + this.t(' 个警告', ' warnings'));
      } else if (drc.warningCount > 0) {
        lines.push(this.t('DRC 状态：通过（', 'DRC status: passed (') + drc.warningCount + this.t(' 个警告）', ' warnings)'));
      } else {
        lines.push(this.t('DRC 状态：通过（无违规项）', 'DRC status: passed (no violations)'));
      }
      lines.push(this.t('违规列表：', 'Violations:'));
      if (drc.issues.length === 0) {
        lines.push(this.t('（无违规项）', '(no violations)'));
      } else {
        lines.push(formatFpgaDrcReport(drc).trimEnd());
      }
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 5. Netlist
    lines.push(this.t('[五、网表分析]', '[5. Netlist analysis]'));
    let netlistKnown: boolean = false;
    let netlistValid: boolean = false;
    let netlistError: string = '';
    if (project === null) {
      lines.push(this.t('未提供工程，无法分析网表', 'No project provided; cannot analyze netlist'));
    } else {
      try {
        const netlist: FpgaNetlist = buildFpgaNetlist(project, circuit);
        const analysis: FpgaNetlistAnalysis = netlist.analysis;
        netlistKnown = true;
        netlistValid = analysis.isValid();
        lines.push(this.t('单元：', 'Cells: ') + analysis.cellCount + this.t(' · 网络：', ' · Nets: ') + analysis.netCount +
          this.t(' · 端口：', ' · Ports: ') + analysis.portCount);
        lines.push(this.t('不支持组件：', 'Unsupported components: ') + analysis.unsupported.length + this.t(' · 警告：', ' · Warnings: ') +
          analysis.warnings.length + this.t(' · 错误：', ' · Errors: ') + analysis.errors.length);
        lines.push(netlistValid ? this.t('HDL 可导出：是（VHDL / Verilog）', 'HDL exportable: yes (VHDL / Verilog)') :
          this.t('HDL 可导出：否（存在不支持组件或错误）', 'HDL exportable: no (unsupported components or errors present)'));
        lines.push(this.t('网表分析详情：', 'Netlist analysis details:'));
        lines.push(analysis.toText().trimEnd());
      } catch (err) {
        netlistError = FpgaCommanderPanel.describe(err);
        lines.push(this.t('网表分析失败：', 'Netlist analysis failed: ') + netlistError);
      }
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 6. HDL and exports
    lines.push(this.t('[六、HDL 导出]', '[6. HDL export]'));
    let hdlStatus: string = this.t('未知（需先完成网表分析）', 'unknown (netlist analysis required)');
    if (netlistKnown) {
      hdlStatus = netlistValid ? this.t('可用（VHDL / Verilog）', 'available (VHDL / Verilog)') : this.t('不可用', 'unavailable');
    }
    const hdlPossible: boolean = netlistKnown && netlistValid;
    lines.push(this.t('HDL 导出可用性：', 'HDL export availability: ') + hdlStatus);
    lines.push(this.t('最近导出的 HDL 文件：', 'Last exported HDL file: ') +
      (this.lastHdlExportName.length > 0 ? this.lastHdlExportName : this.t('（尚未导出）', '(not exported yet)')));
    lines.push(this.t('最近导出的约束文件：', 'Last exported constraint file: ') +
      (this.lastConstraintExportName.length > 0 ? this.lastConstraintExportName :
        this.t('（尚未导出）', '(not exported yet)')));
    lines.push(this.t('最近导出的报告文件：', 'Last exported report file: ') +
      (this.lastReportExportName.length > 0 ? this.lastReportExportName :
        this.t('（尚未导出）', '(not exported yet)')));
    lines.push('');

    // 7. Steps checklist
    lines.push(this.t('[七、流程步骤清单]', '[7. Flow steps checklist]'));
    const okMark: string = '[✓]';
    const pendingMark: string = '[ ]';
    const errorMark: string = '[!]';
    // board
    if (board !== null) {
      lines.push('  ' + okMark + this.t(' 选择开发板：已完成', ' Select board: done'));
    } else {
      lines.push('  ' + pendingMark + this.t(' 选择开发板：尚未选择开发板', ' Select board: not selected yet'));
    }
    // ports
    if (specs.length > 0) {
      lines.push('  ' + okMark + this.t(' 提取电路端口：已提取 ', ' Extract circuit ports: extracted ') + specs.length + this.t(' 个端口', ' ports'));
    } else {
      lines.push('  ' + pendingMark + this.t(' 提取电路端口：未提供工程或没有顶层端口', ' Extract circuit ports: no project or no top-level ports'));
    }
    // assignment
    if (specs.length > 0) {
      if (unassignedPorts === 0) {
        lines.push('  ' + okMark + this.t(' 引脚分配：', ' Pin assignment: ') + specs.length + this.t(' 个端口已全部分配', ' ports fully assigned'));
      } else {
        lines.push('  ' + pendingMark + this.t(' 引脚分配：', ' Pin assignment: ') + unassignedPorts + this.t(' 个端口未分配', ' ports unassigned'));
      }
    } else {
      lines.push('  ' + pendingMark + this.t(' 引脚分配：待完成', ' Pin assignment: pending'));
    }
    // DRC
    if (drc === null) {
      lines.push('  ' + pendingMark + this.t(' DRC 检查：尚未运行 DRC', ' DRC check: not run yet'));
    } else if (drc.errorCount > 0) {
      lines.push('  ' + errorMark + this.t(' DRC 检查：', ' DRC check: ') + drc.errorCount + this.t(' 个错误，', ' errors, ') +
        drc.warningCount + this.t(' 个警告', ' warnings'));
    } else {
      lines.push('  ' + okMark + this.t(' DRC 检查：', ' DRC check: ') +
        (drc.warningCount > 0 ? this.t('通过（', 'passed (') + drc.warningCount + this.t(' 个警告）', ' warnings)') : this.t('通过（无违规项）', 'passed (no violations)')));
    }
    // netlist
    if (project === null) {
      lines.push('  ' + pendingMark + this.t(' 网表分析：未提供工程，无法分析网表', ' Netlist analysis: no project provided'));
    } else if (netlistError.length > 0) {
      lines.push('  ' + errorMark + this.t(' 网表分析：网表分析失败：', ' Netlist analysis: failed: ') + netlistError);
    } else if (netlistValid) {
      lines.push('  ' + okMark + this.t(' 网表分析：网表有效，可导出 HDL', ' Netlist analysis: valid netlist, HDL can be exported'));
    } else {
      lines.push('  ' + errorMark + this.t(' 网表分析：网表分析未通过', ' Netlist analysis: did not pass'));
    }
    // HDL export
    if (this.lastHdlExportName.length > 0) {
      lines.push('  ' + okMark + this.t(' HDL 导出：已导出 ', ' HDL export: exported ') + this.lastHdlExportName);
    } else if (hdlPossible) {
      lines.push('  ' + pendingMark + this.t(' HDL 导出：网表通过后可导出 HDL', ' HDL export: available after netlist passes'));
    } else if (netlistKnown) {
      lines.push('  ' + errorMark + this.t(' HDL 导出：网表分析未通过', ' HDL export: netlist analysis did not pass'));
    } else {
      lines.push('  ' + pendingMark + this.t(' HDL 导出：需先完成网表分析', ' HDL export: netlist analysis required first'));
    }
    // exports
    const exported: string = this.lastConstraintExportName.length > 0 ?
      this.lastConstraintExportName : this.lastReportExportName;
    if (exported.length > 0) {
      lines.push('  ' + okMark + this.t(' 约束 / 报告导出：已导出 ', ' Constraints / report export: exported ') + exported);
    } else {
      lines.push('  ' + pendingMark + this.t(' 约束 / 报告导出：尚未导出约束或报告', ' Constraints / report export: no constraints or report exported yet'));
    }
    lines.push('');
    out.push(lines.join('\n'));
    return out.join('');
  }

  private async exportReport(): Promise<void> {
    if (this.exporting) {
      return;
    }
    if (this.lastReportText.length === 0) {
      this.setStatus(this.t('当前没有可导出的流程报告', 'No flow report available to export'), true);
      return;
    }
    this.exporting = true;
    try {
      let base: string = this.circuitName.length > 0 ? this.circuitName : this.selectedBoardId;
      if (base.length === 0) {
        base = 'fpga';
      }
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircTextExporter.saveText(context, this.lastReportText,
        base + '_fpga_flow_report', '.txt', 'fpga_flow_report.txt',
        [this.t('文本文件 (.txt)|.txt', 'Text file (.txt)|.txt')]);
      if (uri === null) {
        this.setStatus(this.t('已取消导出', 'Export cancelled'), false);
        return;
      }
      const exportedName: string = CircTextExporter.fileName(base + '_fpga_flow_report',
        '.txt', 'fpga_flow_report.txt');
      this.lastReportExportName = exportedName;
      this.setStatus(this.t('已导出：', 'Exported: ') + exportedName, false);
    } catch (err) {
      this.setStatus(this.t('导出失败：', 'Export failed: ') + FpgaCommanderPanel.describe(err), true);
    } finally {
      this.exporting = false;
    }
  }

  // -------------------------------------------------------------------------------------------
  // UI

  private openBoardEditor(): void {
    if (this.selectedBoard === null) {
      this.setStatus(this.t('请先选择开发板', 'Please select a board first'), true);
      return;
    }
    if (this.editorRawfilePath.length === 0) {
      this.setStatus(this.t('开发板缺少 rawfile 路径', 'Board is missing its rawfile path'), true);
      return;
    }
    this.editorOpen = true;
  }

  build() {
    Stack() {
      if (this.editorOpen && this.editorBoardId.length > 0) {
        FpgaBoardEditorPanel({
          boardId: this.editorBoardId,
          rawfilePath: this.editorRawfilePath,
          onBack: (): void => {
            this.editorOpen = false;
          }
        })
          .width('100%')
          .height('100%')
      } else {
        Column() {
          Row({ space: 10 }) {
        Text(this.t('← 返回', '← Back'))
          .fontSize(13)
          .fontColor(this.palette().label)
          .backgroundColor(this.palette().card)
          .borderRadius(9)
          .padding(8)
          .onClick(() => {
            this.onBack();
          })
        Column() {
          Text('FPGA Commander')
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.palette().text)
          Text(this.circuitName.length > 0 ? this.t('电路：', 'Circuit: ') + this.circuitName : this.t('FPGA 引脚约束', 'FPGA Pin Constraints'))
            .fontSize(11)
            .fontColor(this.palette().muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 8 })

      Scroll() {
        Column({ space: 8 }) {
          Column({ space: 3 }) {
            Text(this.status)
              .fontSize(11)
              .fontColor(this.statusError ? ERROR_TEXT : this.palette().muted)
              .width('100%')
            if (this.portsMessage.length > 0) {
              Text(this.portsMessage)
                .fontSize(11)
                .fontColor(this.palette().muted)
                .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 6 }) {
            Row() {
              Text(this.t('开发板', 'Board'))
                .fontSize(13)
                .fontWeight(700)
                .fontColor(this.palette().text)
                .layoutWeight(1)
              Text(this.boardChooserOpen ? this.t('收起列表', 'Hide list') : this.t('选择开发板', 'Choose board'))
                .fontSize(12)
                .fontColor(ACCENT)
                .backgroundColor(this.palette().panel)
                .borderRadius(8)
                .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                .onClick(() => {
                  if (!this.busy) {
                    this.boardChooserOpen = !this.boardChooserOpen;
                  }
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.boardChooserOpen) {
              Column() {
                if (this.catalogEntries.length === 0) {
                  Text(this.t('没有可用的开发板条目', 'No board entries available'))
                    .fontSize(12)
                    .fontColor(this.palette().muted)
                    .width('100%')
                    .padding(10)
                } else {
                  ForEach(this.catalogEntries, (entry: FpgaCatalogBoardEntry) => {
                    Column() {
                      Text(entry.id + ' · ' + entry.name)
                        .fontSize(13)
                        .fontColor(this.palette().text)
                        .width('100%')
                      Text(entry.rawfilePath + ' · ' + entry.ioPinCount + this.t(' 个引脚', ' pins'))
                        .fontSize(10)
                        .fontColor(this.palette().muted)
                        .width('100%')
                        .margin({ top: 2 })
                    }
                    .width('100%')
                    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                    .backgroundColor(this.selectedBoardId === entry.id ? (this.palette().light ? '#e0f2fe' : '#16263d') : this.palette().panel)
                    .borderRadius(8)
                    .margin({ bottom: 4 })
                    .onClick(() => {
                      this.selectBoard(entry);
                    })
                  }, (entry: FpgaCatalogBoardEntry) => entry.id)
                }
              }
              .width('100%')
            }

            if (this.selectedBoardId.length > 0) {
              Text(this.boardSummary)
                .fontSize(11)
                .fontColor(this.palette().label)
                .width('100%')
                .lineHeight(16)
            } else {
              Text(this.t('尚未选择开发板（请选择一个板卡）', 'No board selected (choose a board)'))
                .fontSize(12)
                .fontColor(this.palette().muted)
                .width('100%')
            }
            if (this.boardWarnings.length > 0) {
              Text(this.boardWarnings)
                .fontSize(10)
                .fontColor('#fbbf24')
                .width('100%')
            }
          }
          .width('100%')
          .padding(10)
          .backgroundColor(this.palette().card)
          .borderRadius(10)
          .border({ width: 1, color: this.palette().border })
          .alignItems(HorizontalAlign.Start)

          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            FpgaActionChip({
              label: this.t('编辑板卡', 'Edit board'),
              disabled: this.busy || this.selectedBoard === null,
              onTap: (): void => {
                this.openBoardEditor();
              }
            })
            FpgaActionChip({
              label: this.t('自动分配引脚', 'Auto-assign pins'),
              disabled: this.busy,
              onTap: (): void => {
                this.doAutoAssign();
              }
            })
            FpgaActionChip({
              label: this.t('运行 DRC', 'Run DRC'),
              disabled: this.busy,
              onTap: (): void => {
                this.runDrc();
              }
            })
            FpgaActionChip({
              label: this.t('流程报告', 'Flow report'),
              disabled: this.reportGenerating || this.exporting,
              onTap: (): void => {
                this.generateReport();
              }
            })
            FpgaActionChip({
              label: this.t('导出文本', 'Export text'),
              disabled: this.exporting,
              onTap: (): void => {
                this.exportConstraints(false);
              }
            })
            FpgaActionChip({
              label: this.t('导出 CSV', 'Export CSV'),
              disabled: this.exporting,
              onTap: (): void => {
                this.exportConstraints(true);
              }
            })
            FpgaActionChip({
              label: this.t('导出 VHDL', 'Export VHDL'),
              disabled: this.exporting || this.busy,
              onTap: (): void => {
                this.exportHdl(true);
              }
            })
            FpgaActionChip({
              label: this.t('导出 Verilog', 'Export Verilog'),
              disabled: this.exporting || this.busy,
              onTap: (): void => {
                this.exportHdl(false);
              }
            })
            FpgaActionChip({
              label: this.t('清空分配', 'Clear assignments'),
              onTap: (): void => {
                this.clearAll();
              }
            })
          }
          .width('100%')

          Text(this.t('引脚分配（', 'Pin assignments (') + this.portCount + this.t(' 个端口）', ' ports)'))
            .fontSize(12)
            .fontColor(this.palette().muted)
            .width('100%')

          if (this.rows.length === 0) {
            Text(this.portsMessage.length > 0 ? this.portsMessage : this.t('当前工程没有顶层 Pin 端口', 'No top-level Pin ports in this project'))
              .fontSize(12)
              .fontColor(this.palette().muted)
              .width('100%')
              .padding(10)
              .backgroundColor(this.palette().panel)
              .borderRadius(9)
          } else {
            ForEach(this.rows, (row: FpgaPortRow) => {
              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Column({ space: 2 }) {
                    Text(row.name + ' · ' + row.direction + ' · ' + row.width + ' bit')
                      .fontSize(13)
                      .fontWeight(600)
                      .fontColor(ACCENT)
                      .width('100%')
                    Text(this.t('引脚：', 'Pins: ') + row.pinsText)
                      .fontSize(11)
                      .fontColor(this.palette().text)
                      .width('100%')
                    Text(this.t('IO 标准：', 'IO standards: ') + row.ioText)
                      .fontSize(11)
                      .fontColor(this.palette().muted)
                      .width('100%')
                    Text(this.t('板卡组件：', 'Board components: ') + row.componentText)
                      .fontSize(11)
                      .fontColor(this.palette().muted)
                      .width('100%')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Column({ space: 4 }) {
                    Text(this.t('编辑', 'Edit'))
                      .fontSize(11)
                      .fontColor(this.palette().label)
                      .backgroundColor(this.palette().panel)
                      .borderRadius(8)
                      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                      .onClick(() => {
                        this.startEdit(row.index);
                      })
                    Text(this.t('清除', 'Clear'))
                      .fontSize(11)
                      .fontColor('#fca5a5')
                      .backgroundColor(this.palette().light ? '#fee2e2' : '#2a1518')
                      .borderRadius(8)
                      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                      .onClick(() => {
                        this.clearPort(row.index);
                      })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)

                if (this.editingIndex === row.index) {
                  Column({ space: 6 }) {
                    Text(this.t('编辑 ', 'Edit ') + row.name + this.t('（按 bit 顺序输入板卡引脚，逗号分隔；留空清除）', ' (enter board pins in bit order, comma separated; leave blank to clear)'))
                      .fontSize(11)
                      .fontColor(this.palette().muted)
                      .width('100%')
                    TextInput({ text: this.editingText, placeholder: this.t('引脚1, 引脚2, …', 'pin1, pin2, …') })
                      .fontSize(13)
                      .fontColor(this.palette().text)
                      .placeholderColor(this.palette().placeholder)
                      .backgroundColor(this.palette().panel)
                      .borderRadius(8)
                      .height(36)
                      .padding({ left: 10, right: 10 })
                      .onChange((value: string) => {
                        this.editingText = value;
                      })
                    Row({ space: 6 }) {
                      Text(this.t('保存', 'Save'))
                        .fontSize(12)
                        .fontColor(this.palette().onAccent)
                        .fontWeight(600)
                        .backgroundColor(ACCENT)
                        .borderRadius(8)
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .onClick(() => {
                          this.applyEdit();
                        })
                      Text(this.t('取消', 'Cancel'))
                        .fontSize(12)
                        .fontColor(this.palette().label)
                        .backgroundColor(this.palette().panel)
                        .borderRadius(8)
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .onClick(() => {
                          this.cancelEdit();
                        })
                    }
                  }
                  .width('100%')
                  .padding(8)
                  .backgroundColor(this.palette().panel)
                  .borderRadius(8)
                }
              }
              .width('100%')
              .padding(10)
              .backgroundColor(this.palette().card)
              .borderRadius(10)
              .border({ width: 1, color: this.palette().border })
              .alignItems(HorizontalAlign.Start)
            }, (row: FpgaPortRow) => row.key)
          }

          if (this.drcText.length > 0) {
            Column({ space: 4 }) {
              Row() {
                Text(this.t('DRC 结果', 'DRC results'))
                  .fontSize(12)
                  .fontColor(this.palette().muted)
                  .layoutWeight(1)
                if (this.drcSummary.length > 0) {
                  Text(this.drcSummary)
                    .fontSize(11)
                    .fontColor(this.drcOk ? OK_TEXT : ERROR_TEXT)
                }
              }
              .width('100%')
              Text(this.drcText)
                .fontSize(11)
                .fontColor(this.palette().label)
                .fontFamily('monospace')
                .width('100%')
            }
            .width('100%')
            .padding(10)
            .backgroundColor(this.palette().panel)
            .borderRadius(10)
            .border({ width: 1, color: this.palette().border })
            .alignItems(HorizontalAlign.Start)
          }
          if (this.hdlText.length > 0) {
            Column({ space: 4 }) {
              Text(this.t('HDL 网表分析', 'HDL netlist analysis'))
                .fontSize(12)
                .fontColor(this.palette().muted)
                .width('100%')
              Text(this.hdlText)
                .fontSize(11)
                .fontColor(this.palette().label)
                .fontFamily('monospace')
                .width('100%')
            }
            .width('100%')
            .padding(10)
            .backgroundColor(this.palette().panel)
            .borderRadius(10)
            .border({ width: 1, color: this.palette().border })
            .alignItems(HorizontalAlign.Start)
          }
          if (this.reportGenerating || this.reportText.length > 0) {
            Column({ space: 6 }) {
              Row() {
                Text(this.t('流程报告', 'Flow report'))
                  .fontSize(12)
                  .fontColor(this.palette().muted)
                  .layoutWeight(1)
                if (this.reportGenerating) {
                  Text(this.t('取消', 'Cancel'))
                    .fontSize(11)
                    .fontColor('#fca5a5')
                    .backgroundColor(this.palette().light ? '#fee2e2' : '#2a1518')
                    .borderRadius(8)
                    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                    .onClick(() => {
                      this.cancelReportGeneration();
                    })
                } else {
                  Text(this.t('刷新报告', 'Refresh report'))
                    .fontSize(11)
                    .fontColor(this.palette().label)
                    .backgroundColor(this.palette().card)
                    .borderRadius(8)
                    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                    .margin({ right: 6 })
                    .onClick(() => {
                      this.generateReport();
                    })
                  Text(this.t('导出报告', 'Export report'))
                    .fontSize(11)
                    .fontColor(this.palette().onAccent)
                    .fontWeight(600)
                    .backgroundColor(ACCENT)
                    .borderRadius(8)
                    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                    .onClick(() => {
                      this.exportReport();
                    })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              if (this.reportGenerating) {
                Text(this.t('正在生成流程报告…', 'Generating flow report…'))
                  .fontSize(11)
                  .fontColor(this.palette().muted)
                  .width('100%')
              }
              if (this.reportText.length > 0) {
                Text(this.reportText)
                  .fontSize(11)
                  .fontColor(this.palette().label)
                  .fontFamily('monospace')
                  .width('100%')
              }
            }
            .width('100%')
            .padding(10)
            .backgroundColor(this.palette().panel)
            .borderRadius(10)
            .border({ width: 1, color: this.palette().border })
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 4, bottom: 16 })
      }
      .layoutWeight(1)
      .width('100%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().panel)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().panel)
  }
}
