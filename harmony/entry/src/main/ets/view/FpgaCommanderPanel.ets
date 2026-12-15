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
  @State status: string = '正在载入 FPGA 开发板目录…';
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
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const raw: Uint8Array = await context.resourceManager.getRawFileContent(BOARDS_CATALOG_RAWFILE);
      const decoder: util.TextDecoder = util.TextDecoder.create(UTF8);
      const text: string = decoder.decodeToString(raw);
      const parsed: FpgaBoardCatalog = FpgaBoardCatalog.parse(text);
      this.catalogEntries = parsed.entries.slice();
      this.setStatus('已载入 ' + parsed.entries.length + ' 个开发板，请选择板卡', false);
    } catch (err) {
      this.catalogEntries = [];
      this.setStatus('开发板目录加载失败：' + FpgaCommanderPanel.describe(err), true);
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
      throw new Error('板卡 XML 根名称 ' + board.name + ' 与目录名称 ' + entry.name + ' 不一致');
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
    this.setStatus('正在载入开发板 ' + entry.id + '…', false);
    try {
      const board: FpgaBoard = await this.loadBoardModel(entry);
      this.applySelectedBoard(entry, board);
    } catch (err) {
      this.setStatus('开发板加载失败：' + FpgaCommanderPanel.describe(err), true);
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
    this.boardWarnings = warnings.length > 0 ? '警告：' + warnings : '';
    this.editingIndex = -1;
    this.editingText = '';
    this.lastDrcReport = null;
    this.lastDrcErrorText = '';
    if (this.specs.length > 0) {
      this.doAutoAssignWithStatus('已选择 ' + board.name + ' · ');
    } else {
      this.refreshRows();
      this.setStatus('已选择开发板 ' + board.id, false);
    }
  }

  private formatBoardSummary(board: FpgaBoard): string {
    const clockMhz: string = (board.clock.frequencyHz / 1000000).toFixed(2);
    let standards: string = '—';
    if (board.ioStandards.length > 0) {
      standards = board.ioStandards.join(', ');
    }
    const lines: string[] = [];
    lines.push(board.name + '（' + board.id + '）');
    lines.push('FPGA：' + board.fpga.vendor + ' ' + board.fpga.family + ' ' +
      board.fpga.part + ' · 封装 ' + board.fpga.packageName + ' · 速度 ' +
      board.fpga.speedGrade);
    lines.push('时钟：' + board.clock.pin + ' @ ' + clockMhz + ' MHz（' +
      board.clock.ioStandard + '，' + board.clock.pullBehavior + '）');
    lines.push('资源：' + board.components.length + ' 个组件 · ' +
      board.pins.length + ' 个引脚（' + board.uniquePinCount() + ' 个唯一引脚）');
    lines.push('IO 标准：' + standards);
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
      this.portsMessage = '未提供电路工程';
      return;
    }
    try {
      const extracted: FpgaPortSpec[] = fpgaPortSpecsFromProject(project, this.circuitName);
      this.specs = extracted;
      this.portCount = extracted.length;
      this.portsMessage = extracted.length === 0 ?
        '当前工程没有顶层 Pin 端口' : '已提取 ' + extracted.length + ' 个顶层端口';
      this.refreshRows();
    } catch (err) {
      this.portsMessage = '端口提取失败：' + FpgaCommanderPanel.describe(err);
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
      this.setStatus('请先选择开发板', true);
      return;
    }
    if (this.specs.length === 0) {
      this.setStatus('当前工程没有顶层端口', true);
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
      this.setStatus(prefix + '已自动分配 ' + this.specs.length + ' 个端口（' +
        pinCount + ' 个引脚）', false);
    } catch (err) {
      this.setStatus('自动分配失败：' + FpgaCommanderPanel.describe(err), true);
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
        spec.pins.join(', ') : '（未分配）';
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
    this.setStatus('已更新 ' + spec.name + ' 的引脚分配', false);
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
    this.setStatus('已清除 ' + spec.name + ' 的引脚分配', false);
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
    this.setStatus('已清空全部引脚分配', false);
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
        'DRC 通过：' + report.warningCount + ' 个警告' :
        ('DRC：' + report.errorCount + ' 个错误，' + report.warningCount + ' 个警告');
    } catch (err) {
      this.lastDrcReport = null;
      this.lastDrcErrorText = FpgaCommanderPanel.describe(err);
      this.drcText = 'DRC 执行失败：' + this.lastDrcErrorText;
      this.drcOk = false;
      this.drcSummary = 'DRC 执行失败';
    }
  }

  private runDrc(): void {
    if (this.selectedBoard === null) {
      this.setStatus('请先选择开发板', true);
      return;
    }
    if (this.specs.length === 0) {
      this.drcText = '';
      this.drcSummary = '';
      this.setStatus('当前工程没有可检查的端口', true);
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
      this.setStatus('请先选择开发板再导出约束', true);
      return;
    }
    if (this.specs.length === 0) {
      this.setStatus('当前工程没有可导出的端口', true);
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
      options.fileSuffixChoices = csv ? ['CSV 表格 (.csv)|.csv'] : ['文本文件 (.txt)|.txt'];
      let uri: string = '';
      try {
        const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
        if (uris.length === 0) {
          this.setStatus('已取消导出', false);
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.setStatus('已取消导出', false);
          return;
        }
        throw err as Error;
      }
      const store: CircFileStore = new CircFileStore(context);
      await store.writeText(uri, text);
      this.lastConstraintExportName = fileName;
      this.setStatus('已导出：' + fileName, false);
    } catch (err) {
      if (err instanceof CircFileError &&
        (err as CircFileError).kind === CircFileErrorKind.Cancelled) {
        this.setStatus('已取消导出', false);
      } else {
        this.setStatus('导出失败：' + FpgaCommanderPanel.describe(err), true);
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
      this.setStatus('当前没有可生成 HDL 的工程', true);
      return;
    }
    this.exporting = true;
    this.setStatus(vhdl ? '正在生成 VHDL…' : '正在生成 Verilog…', false);
    try {
      const netlist: FpgaNetlist = FpgaNetlist.build(project, this.circuitName);
      const analysis: FpgaNetlistAnalysis = netlist.analysis;
      this.hdlText = analysis.toText();
      if (!analysis.isValid()) {
        this.setStatus('网表分析未通过：' + analysis.unsupported.length +
          ' 个不支持组件，' + analysis.errors.length + ' 个错误', true);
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
      const choices: string[] = vhdl ? ['VHDL 源码 (.vhd)|.vhd'] :
        ['Verilog 源码 (.v)|.v'];
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const uri: string | null = await CircTextExporter.saveText(context, text, base,
        suffix, defaultName, choices);
      if (uri === null) {
        this.setStatus('已取消导出', false);
        return;
      }
      const warningNote: string = analysis.warnings.length > 0 ?
        '（' + analysis.warnings.length + ' 个警告）' : '';
      const exportedHdlName: string = CircTextExporter.fileName(base, suffix, defaultName);
      this.lastHdlExportName = exportedHdlName;
      this.setStatus('已导出：' + exportedHdlName + warningNote, false);
    } catch (err) {
      this.setStatus('HDL 导出失败：' + FpgaCommanderPanel.describe(err), true);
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
    this.setStatus('已取消生成流程报告', false);
  }

  private async generateReport(): Promise<void> {
    this.reportGenerationCounter++;
    const token: number = this.reportGenerationCounter;
    this.reportGenerating = true;
    this.setStatus('正在生成流程报告…', false);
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
      this.setStatus('已生成流程报告', false);
    } catch (err) {
      if (token !== this.reportGenerationCounter) {
        return;
      }
      this.reportGenerating = false;
      const message: string = '生成流程报告失败：' + FpgaCommanderPanel.describe(err);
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

    lines.push('FPGA 流程报告');
    lines.push('生成时间：' + stamp);
    lines.push(board !== null ? '开发板：' + board.name + '（' + board.id + '）' :
      '开发板：未选择');
    lines.push(circuit.length > 0 ? '电路：' + circuit : '电路：（未提供）');
    lines.push('');

    // 1. Board
    lines.push('[一、开发板信息]');
    if (board === null) {
      lines.push('开发板：未选择');
    } else {
      lines.push('开发板 ID：' + board.id);
      lines.push('名称：' + board.name);
      lines.push('厂商：' + board.fpga.vendor);
      lines.push('系列：' + board.fpga.family);
      lines.push('型号：' + board.fpga.part);
      lines.push('封装：' + board.fpga.packageName);
      lines.push('速度等级：' + board.fpga.speedGrade);
      const clockMhz: string = (board.clock.frequencyHz / 1000000).toFixed(2);
      lines.push('时钟：' + board.clock.pin + ' @ ' + clockMhz + ' MHz（' +
        board.clock.ioStandard + '，' + board.clock.pullBehavior + '）');
      lines.push('资源摘要：' + board.components.length + ' 个组件 · ' +
        board.pins.length + ' 个引脚（' + board.uniquePinCount() + ' 个唯一引脚）');
      const standards: string = board.ioStandards.length > 0 ?
        board.ioStandards.join(', ') : '—';
      lines.push('IO 标准：' + standards);
      if (board.warnings.length > 0) {
        const warningTexts: string[] = [];
        for (let i: number = 0; i < board.warnings.length; i++) {
          warningTexts.push(board.warnings[i].message);
        }
        lines.push('开发板警告：' + warningTexts.join('; '));
      }
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 2. Ports and constraints
    lines.push('[二、电路端口与约束]');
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
      lines.push('未提取到顶层端口（未提供工程或电路中没有 Pin 端口）');
    } else {
      for (let i: number = 0; i < specs.length; i++) {
        const spec: FpgaPortSpec = specs[i];
        const pinsText: string = spec.pins.length > 0 ? spec.pins.join(', ') : '（未分配）';
        lines.push('  ' + spec.name + ' · ' + spec.direction + ' · ' + spec.width +
          ' bit → ' + pinsText);
      }
      lines.push('已分配端口：' + assignedPorts + ' / ' + specs.length +
        '，未分配端口：' + unassignedPorts + '，已分配引脚：' + assignedPins);
    }
    let constraintError: string = '';
    if (board !== null && specs.length > 0) {
      try {
        const constraints: FpgaConstraint[] = generateFpgaConstraints(board, specs);
        lines.push('约束导出文本（exportText）：');
        lines.push(formatFpgaConstraintList(constraints).trimEnd());
        lines.push('约束导出 CSV（exportCsv）：');
        lines.push(this.buildCsv(board, constraints).trimEnd());
      } catch (err) {
        constraintError = FpgaCommanderPanel.describe(err);
        lines.push('约束导出失败：' + constraintError);
      }
    } else {
      lines.push('（无可用约束导出）');
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 3. Auto assign
    lines.push('[三、自动分配操作]');
    lines.push('自动分配执行次数：' + this.autoAssignRuns);
    if (this.lastAutoAssignedPorts >= 0) {
      lines.push('最近一次自动分配：' + this.lastAutoAssignedPorts + ' 个端口，' +
        this.lastAutoAssignedPins + ' 个引脚');
    } else {
      lines.push('最近一次自动分配：未执行');
    }
    lines.push('当前未分配端口：' + unassignedPorts + ' 个');
    lines.push('');

    // 4. DRC
    lines.push('[四、DRC 状态]');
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
      lines.push('DRC 执行失败：' + drcError);
    }
    if (drc === null) {
      lines.push('DRC 状态：尚未运行 DRC');
    } else {
      if (drc.errorCount > 0) {
        lines.push('DRC 状态：发现 ' + drc.errorCount + ' 个错误，' +
          drc.warningCount + ' 个警告');
      } else if (drc.warningCount > 0) {
        lines.push('DRC 状态：通过（' + drc.warningCount + ' 个警告）');
      } else {
        lines.push('DRC 状态：通过（无违规项）');
      }
      lines.push('违规列表：');
      if (drc.issues.length === 0) {
        lines.push('（无违规项）');
      } else {
        lines.push(formatFpgaDrcReport(drc).trimEnd());
      }
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 5. Netlist
    lines.push('[五、网表分析]');
    let netlistKnown: boolean = false;
    let netlistValid: boolean = false;
    let netlistError: string = '';
    if (project === null) {
      lines.push('未提供工程，无法分析网表');
    } else {
      try {
        const netlist: FpgaNetlist = buildFpgaNetlist(project, circuit);
        const analysis: FpgaNetlistAnalysis = netlist.analysis;
        netlistKnown = true;
        netlistValid = analysis.isValid();
        lines.push('单元：' + analysis.cellCount + ' · 网络：' + analysis.netCount +
          ' · 端口：' + analysis.portCount);
        lines.push('不支持组件：' + analysis.unsupported.length + ' · 警告：' +
          analysis.warnings.length + ' · 错误：' + analysis.errors.length);
        lines.push(netlistValid ? 'HDL 可导出：是（VHDL / Verilog）' :
          'HDL 可导出：否（存在不支持组件或错误）');
        lines.push('网表分析详情：');
        lines.push(analysis.toText().trimEnd());
      } catch (err) {
        netlistError = FpgaCommanderPanel.describe(err);
        lines.push('网表分析失败：' + netlistError);
      }
    }
    lines.push('');
    if (!(await this.reportYield(token))) {
      return null;
    }

    // 6. HDL and exports
    lines.push('[六、HDL 导出]');
    let hdlStatus: string = '未知（需先完成网表分析）';
    if (netlistKnown) {
      hdlStatus = netlistValid ? '可用（VHDL / Verilog）' : '不可用';
    }
    const hdlPossible: boolean = netlistKnown && netlistValid;
    lines.push('HDL 导出可用性：' + hdlStatus);
    lines.push('最近导出的 HDL 文件：' +
      (this.lastHdlExportName.length > 0 ? this.lastHdlExportName : '（尚未导出）'));
    lines.push('最近导出的约束文件：' +
      (this.lastConstraintExportName.length > 0 ? this.lastConstraintExportName :
        '（尚未导出）'));
    lines.push('最近导出的报告文件：' +
      (this.lastReportExportName.length > 0 ? this.lastReportExportName :
        '（尚未导出）'));
    lines.push('');

    // 7. Steps checklist
    lines.push('[七、流程步骤清单]');
    const okMark: string = '[✓]';
    const pendingMark: string = '[ ]';
    const errorMark: string = '[!]';
    // board
    if (board !== null) {
      lines.push('  ' + okMark + ' 选择开发板：已完成');
    } else {
      lines.push('  ' + pendingMark + ' 选择开发板：尚未选择开发板');
    }
    // ports
    if (specs.length > 0) {
      lines.push('  ' + okMark + ' 提取电路端口：已提取 ' + specs.length + ' 个端口');
    } else {
      lines.push('  ' + pendingMark + ' 提取电路端口：未提供工程或没有顶层端口');
    }
    // assignment
    if (specs.length > 0) {
      if (unassignedPorts === 0) {
        lines.push('  ' + okMark + ' 引脚分配：' + specs.length + ' 个端口已全部分配');
      } else {
        lines.push('  ' + pendingMark + ' 引脚分配：' + unassignedPorts + ' 个端口未分配');
      }
    } else {
      lines.push('  ' + pendingMark + ' 引脚分配：待完成');
    }
    // DRC
    if (drc === null) {
      lines.push('  ' + pendingMark + ' DRC 检查：尚未运行 DRC');
    } else if (drc.errorCount > 0) {
      lines.push('  ' + errorMark + ' DRC 检查：' + drc.errorCount + ' 个错误，' +
        drc.warningCount + ' 个警告');
    } else {
      lines.push('  ' + okMark + ' DRC 检查：' +
        (drc.warningCount > 0 ? '通过（' + drc.warningCount + ' 个警告）' : '通过（无违规项）'));
    }
    // netlist
    if (project === null) {
      lines.push('  ' + pendingMark + ' 网表分析：未提供工程，无法分析网表');
    } else if (netlistError.length > 0) {
      lines.push('  ' + errorMark + ' 网表分析：网表分析失败：' + netlistError);
    } else if (netlistValid) {
      lines.push('  ' + okMark + ' 网表分析：网表有效，可导出 HDL');
    } else {
      lines.push('  ' + errorMark + ' 网表分析：网表分析未通过');
    }
    // HDL export
    if (this.lastHdlExportName.length > 0) {
      lines.push('  ' + okMark + ' HDL 导出：已导出 ' + this.lastHdlExportName);
    } else if (hdlPossible) {
      lines.push('  ' + pendingMark + ' HDL 导出：网表通过后可导出 HDL');
    } else if (netlistKnown) {
      lines.push('  ' + errorMark + ' HDL 导出：网表分析未通过');
    } else {
      lines.push('  ' + pendingMark + ' HDL 导出：需先完成网表分析');
    }
    // exports
    const exported: string = this.lastConstraintExportName.length > 0 ?
      this.lastConstraintExportName : this.lastReportExportName;
    if (exported.length > 0) {
      lines.push('  ' + okMark + ' 约束 / 报告导出：已导出 ' + exported);
    } else {
      lines.push('  ' + pendingMark + ' 约束 / 报告导出：尚未导出约束或报告');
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
      this.setStatus('当前没有可导出的流程报告', true);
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
        ['文本文件 (.txt)|.txt']);
      if (uri === null) {
        this.setStatus('已取消导出', false);
        return;
      }
      const exportedName: string = CircTextExporter.fileName(base + '_fpga_flow_report',
        '.txt', 'fpga_flow_report.txt');
      this.lastReportExportName = exportedName;
      this.setStatus('已导出：' + exportedName, false);
    } catch (err) {
      this.setStatus('导出失败：' + FpgaCommanderPanel.describe(err), true);
    } finally {
      this.exporting = false;
    }
  }

  // -------------------------------------------------------------------------------------------
  // UI

  private openBoardEditor(): void {
    if (this.selectedBoard === null) {
      this.setStatus('请先选择开发板', true);
      return;
    }
    if (this.editorRawfilePath.length === 0) {
      this.setStatus('开发板缺少 rawfile 路径', true);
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
          Text(this.circuitName.length > 0 ? '电路：' + this.circuitName : 'FPGA 引脚约束')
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
              Text('开发板')
                .fontSize(13)
                .fontWeight(700)
                .fontColor(this.palette().text)
                .layoutWeight(1)
              Text(this.boardChooserOpen ? '收起列表' : '选择开发板')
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
                  Text('没有可用的开发板条目')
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
                      Text(entry.rawfilePath + ' · ' + entry.ioPinCount + ' 个引脚')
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
              Text('尚未选择开发板（请选择一个板卡）')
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
              label: '编辑板卡',
              disabled: this.busy || this.selectedBoard === null,
              onTap: (): void => {
                this.openBoardEditor();
              }
            })
            FpgaActionChip({
              label: '自动分配引脚',
              disabled: this.busy,
              onTap: (): void => {
                this.doAutoAssign();
              }
            })
            FpgaActionChip({
              label: '运行 DRC',
              disabled: this.busy,
              onTap: (): void => {
                this.runDrc();
              }
            })
            FpgaActionChip({
              label: '流程报告',
              disabled: this.reportGenerating || this.exporting,
              onTap: (): void => {
                this.generateReport();
              }
            })
            FpgaActionChip({
              label: '导出文本',
              disabled: this.exporting,
              onTap: (): void => {
                this.exportConstraints(false);
              }
            })
            FpgaActionChip({
              label: '导出 CSV',
              disabled: this.exporting,
              onTap: (): void => {
                this.exportConstraints(true);
              }
            })
            FpgaActionChip({
              label: '导出 VHDL',
              disabled: this.exporting || this.busy,
              onTap: (): void => {
                this.exportHdl(true);
              }
            })
            FpgaActionChip({
              label: '导出 Verilog',
              disabled: this.exporting || this.busy,
              onTap: (): void => {
                this.exportHdl(false);
              }
            })
            FpgaActionChip({
              label: '清空分配',
              onTap: (): void => {
                this.clearAll();
              }
            })
          }
          .width('100%')

          Text('引脚分配（' + this.portCount + ' 个端口）')
            .fontSize(12)
            .fontColor(this.palette().muted)
            .width('100%')

          if (this.rows.length === 0) {
            Text(this.portsMessage.length > 0 ? this.portsMessage : '当前工程没有顶层 Pin 端口')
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
                    Text('引脚：' + row.pinsText)
                      .fontSize(11)
                      .fontColor(this.palette().text)
                      .width('100%')
                    Text('IO 标准：' + row.ioText)
                      .fontSize(11)
                      .fontColor(this.palette().muted)
                      .width('100%')
                    Text('板卡组件：' + row.componentText)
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
                    Text('编辑 ' + row.name + '（按 bit 顺序输入板卡引脚，逗号分隔；留空清除）')
                      .fontSize(11)
                      .fontColor(this.palette().muted)
                      .width('100%')
                    TextInput({ text: this.editingText, placeholder: '引脚1, 引脚2, …' })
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
                Text('正在生成流程报告…')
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
