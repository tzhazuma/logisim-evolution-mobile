import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { ComponentNode, Evaluator } from '../core/ComponentNode';
import { CircProject } from '../core/CircProject';
import type { CircCircuit, CircComponent, CircPoint } from '../core/CircProject';
import { writeCircProject } from '../core/CircXmlWriter';
import {
  CircuitMappingResult,
  PinBinding,
  ProbeBinding
} from '../core/CircSimulationMapper';
import { mapExpandedProject } from '../core/ExpandedProjectMapper';
import { Simulator, SimulationResult } from '../core/Simulator';
import {
  ColumnExpression,
  deriveBooleanExpressions
} from '../core/BooleanExpression';
import {
  AnalysisTable,
  AnalysisTableError,
  AnalysisTableFormat,
  analysisFormatFromFileName,
  parseAnalysisTable
} from '../core/AnalysisTableIO';
import {
  ExpressionCircuitBuilder,
  GeneratedCircuitResult
} from '../core/ExpressionCircuitBuilder';
import { MAX_TRUTH_TABLE_INPUTS, Row as TruthTableRow, TruthTable } from '../core/TruthTable';
import { Value } from '../core/Value';
import { KarnaughMapPanel } from './KarnaughMapPanel';

const BACKGROUND_COLOR: string = '#0b1220';
const PANEL_COLOR: string = '#111c2e';
const BORDER_COLOR: string = '#23334d';
const PICKER_CANCELLED_CODE: number = 13900042;
const MAX_IMPORT_BYTES: number = 2 * 1024 * 1024;
const MAX_PREVIEW_COMPONENTS: number = 120;

class PickedTableFile {
  readonly uri: string;
  readonly name: string;
  readonly text: string;

  constructor(uri: string, name: string, text: string) {
    this.uri = uri;
    this.name = name;
    this.text = text;
  }
}

function fileNameFromUri(uri: string): string {
  let raw: string = uri;
  const slash: number = raw.lastIndexOf('/');
  if (slash >= 0) {
    raw = raw.substring(slash + 1);
  }
  const query: number = raw.indexOf('?');
  if (query >= 0) {
    raw = raw.substring(0, query);
  }
  try {
    return decodeURIComponent(raw);
  } catch (err) {
    return raw;
  }
}

function safeBaseName(name: string): string {
  let out: string = '';
  for (let i: number = 0; i < name.length; i++) {
    const ch: string = name.charAt(i);
    const code: number = name.charCodeAt(i);
    const bad: boolean = ch === '/' || ch === '\\' || ch === ':' || ch === '*' ||
      ch === '?' || ch === '"' || ch === '<' || ch === '>' || ch === '|' ||
      code < 32;
    out += bad ? '_' : ch;
  }
  out = out.trim();
  return out.length > 0 ? out : 'truth-table';
}

function stripExtension(name: string): string {
  const dot: number = name.lastIndexOf('.');
  if (dot > 0) {
    return name.substring(0, dot);
  }
  return name;
}

function describeErrorValue(err: Object): string {
  const error: Error = err as Error;
  if (error !== null && error !== undefined && error.message !== undefined &&
    error.message.length > 0) {
    return error.message;
  }
  return String(err);
}

function pickerMessage(err: Error, action: string): string {
  const error: BusinessError = err as BusinessError;
  const message: string = error.message;
  const detail: string = message === undefined || message.length === 0 ?
    '错误码 ' + error.code : message;
  return action + '失败：' + detail;
}

/** Picks one CSV/TXT truth table through the system document picker. */
async function pickTableFile(context: common.Context): Promise<PickedTableFile | null> {
  const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
  options.maxSelectNumber = 1;
  options.fileSuffixFilters = [
    '真值表 CSV (.csv)|.csv',
    '真值表 TXT (.txt)|.txt'
  ];
  let uri: string = '';
  try {
    const uris: string[] = await new picker.DocumentViewPicker(context).select(options);
    if (uris.length === 0) {
      return null;
    }
    uri = uris[0];
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    if (error.code === PICKER_CANCELLED_CODE) {
      return null;
    }
    throw new Error(pickerMessage(err as Error, '打开文件选择器'));
  }

  let file: fileIo.File | null = null;
  try {
    file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
    const stat: fileIo.Stat = await fileIo.stat(file.fd);
    if (stat.size > MAX_IMPORT_BYTES) {
      throw new Error('文件过大：' + stat.size + ' 字节，超过上限 ' +
        MAX_IMPORT_BYTES + ' 字节');
    }
    let text: string = '';
    if (stat.size > 0) {
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      const readLength: number = await fileIo.read(file.fd, buffer);
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      text = decoder.decodeToString(new Uint8Array(buffer, 0, readLength));
    }
    return new PickedTableFile(uri, fileNameFromUri(uri), text);
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    const message: string = error.message;
    const detail: string = message !== undefined && message.length > 0 ?
      message : describeErrorValue(err as Object);
    throw new Error('读取真值表文件失败：' + detail);
  } finally {
    if (file !== null) {
      try {
        await fileIo.close(file);
      } catch (err) {
        // Content was already read; close failure cannot be acted on here.
      }
    }
  }
}

/** Asks the system picker for a save URI and writes UTF-8 text; false on cancel. */
async function saveTextFile(context: common.Context, suggestedName: string,
  suffixChoices: string[], text: string): Promise<boolean> {
  const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
  options.newFileNames = [suggestedName];
  options.fileSuffixChoices = suffixChoices;
  let uri: string = '';
  try {
    const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
    if (uris.length === 0) {
      return false;
    }
    uri = uris[0];
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    if (error.code === PICKER_CANCELLED_CODE) {
      return false;
    }
    throw new Error(pickerMessage(err as Error, '打开保存对话框'));
  }
  let file: fileIo.File | null = null;
  try {
    const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE |
      fileIo.OpenMode.TRUNC;
    file = await fileIo.open(uri, mode);
    await fileIo.write(file.fd, text);
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    const message: string = error.message;
    const detail: string = message !== undefined && message.length > 0 ?
      message : describeErrorValue(err as Object);
    throw new Error('写入文件失败：' + detail);
  } finally {
    if (file !== null) {
      try {
        await fileIo.close(file);
      } catch (err) {
        // The write already completed; close failure cannot be acted on here.
      }
    }
  }
  return true;
}

interface InputBitBinding {
  pinIndex: number;
  bitIndex: number;
}

class OutputColumn {
  readonly label: string;
  readonly width: number;
  readonly netId: number;

  constructor(label: string, width: number, netId: number) {
    this.label = label;
    this.width = width;
    this.netId = netId;
  }
}

class ExpressionItem {
  readonly label: string;
  readonly expression: string;
  readonly available: boolean;
  readonly minimized: boolean;
  readonly message: string;
  readonly termCount: number;
  readonly literalCount: number;

  constructor(source: ColumnExpression) {
    this.label = source.label;
    this.expression = source.expression;
    this.available = source.available;
    this.minimized = source.minimized;
    this.message = source.message;
    this.termCount = source.termCount;
    this.literalCount = source.literalCount;
  }
}

class TableRowData {
  readonly index: number;
  readonly inputs: string[];
  readonly outputs: string[];

  constructor(index: number, inputs: string[], outputs: string[]) {
    this.index = index;
    this.inputs = inputs.slice();
    this.outputs = outputs.slice();
  }
}

/**
 * Evaluator that drives the mapped circuit's input pins for one truth-table
 * assignment, runs the Simulator once and reads every mapped output.
 */
class CircuitTruthEvaluator implements Evaluator {
  private readonly simulator: Simulator;
  private readonly inputPins: PinBinding[];
  private readonly bindings: InputBitBinding[];
  private readonly outputs: OutputColumn[];

  constructor(simulator: Simulator, inputPins: PinBinding[],
    bindings: InputBitBinding[], outputs: OutputColumn[]) {
    this.simulator = simulator;
    this.inputPins = inputPins.slice();
    this.bindings = bindings.slice();
    this.outputs = outputs.slice();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const pinStates: boolean[][] = new Array<boolean[]>(this.inputPins.length);
    for (let i: number = 0; i < this.inputPins.length; i++) {
      pinStates[i] = this.inputPins[i].getState();
    }
    for (let s: number = 0; s < this.bindings.length; s++) {
      const binding: InputBitBinding = this.bindings[s];
      const value: Value = s < inputs.length ? inputs[s] : Value.FALSE;
      pinStates[binding.pinIndex][binding.bitIndex] = value.equals(Value.TRUE);
    }
    for (let i: number = 0; i < this.inputPins.length; i++) {
      this.inputPins[i].setState(pinStates[i]);
    }

    const result: SimulationResult = this.simulator.run();
    const out: Value[] = new Array<Value>(this.outputs.length);
    for (let j: number = 0; j < this.outputs.length; j++) {
      const column: OutputColumn = this.outputs[j];
      if (column.netId < 0) {
        out[j] = Value.unknown(column.width);
        continue;
      }
      const value: Value | undefined = result.values.get(column.netId);
      if (value === undefined) {
        out[j] = Value.unknown(column.width);
      } else if (value.width() !== column.width) {
        out[j] = Value.error(column.width);
      } else {
        out[j] = value;
      }
    }
    return out;
  }
}

/**
 * Embeddable truth-table panel. Enumerates every input assignment of one
 * circuit through TruthTable, ExpandedProjectMapper and Simulator, and shows
 * input/output values with 0/1/X/E cells.
 */
@Component
export struct TruthTablePanel {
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
  onProjectGenerated: (project: CircProject, circuitName: string) => void = () => {};

  @State currentCircuit: string = '';
  @State status: string = '';
  @State notice: string = '';
  @State circuitNames: string[] = [];
  @State inputColumns: string[] = [];
  @State outputColumns: string[] = [];
  @State rows: TableRowData[] = [];
  @State expressions: ExpressionItem[] = [];
  @State showChooser: boolean = false;
  @State cellWidth: number = 64;
  @State tableWidth: number = 0;
  @State hasTable: boolean = false;
  @State showKarnaugh: boolean = false;
  @State working: boolean = false;
  @State tableOrigin: string = 'circuit';
  @State importedFileName: string = '';
  @State importError: string = '';
  @State showGenerated: boolean = false;
  @State hasGenerated: boolean = false;
  @State generatedTitle: string = '';
  @State generatedSummary: string = '';
  @State generatedOutputLines: string[] = [];
  @State generatedComponentLines: string[] = [];
  private currentTable: TruthTable | null = null;
  private generatedProject: CircProject | null = null;
  private generatedCircuitName: string = '';
  private busy: boolean = false;
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
  }

  aboutToAppear(): void {
    this.refreshPreferences();
    const names: string[] = this.project !== null ? this.project.circuitNames() : [];
    this.circuitNames = names;
    let selected: string = this.circuitName;
    if (selected.length === 0 && this.project !== null) {
      selected = this.project.mainName;
    }
    if (selected.length === 0 && names.length > 0) {
      selected = names[0];
    }
    this.rebuild(selected);
  }

  /** Regenerates the table for the currently selected circuit. */
  regenerate(): void {
    this.rebuild(this.currentCircuit);
  }

  /** Switches the panel to another circuit in the same project. */
  selectCircuit(name: string): void {
    this.showChooser = false;
    this.rebuild(name);
  }

  private rebuild(name: string): void {
    this.showChooser = false;
    this.notice = '';
    this.inputColumns = [];
    this.outputColumns = [];
    this.rows = [];
    this.expressions = [];
    this.tableWidth = 0;
    this.hasTable = false;
    this.showKarnaugh = false;
    this.tableOrigin = 'circuit';
    this.importedFileName = '';
    this.importError = '';
    this.clearGenerated();
    this.currentTable = null;

    const project: CircProject | null = this.project;
    if (project === null || project === undefined) {
      this.currentCircuit = name;
      this.status = this.t('未提供电路项目', 'No circuit project provided');
      this.notice = this.t('未提供电路项目，无法生成真值表。', 'No circuit project provided; cannot generate truth table.');
      return;
    }
    if (project.circuits.length === 0) {
      this.currentCircuit = name;
      this.status = this.t('项目中没有电路', 'No circuits in project');
      this.notice = this.t('项目中没有任何电路，无法生成真值表。', 'The project has no circuits; cannot generate truth table.');
      return;
    }

    let circuit: CircCircuit | null = project.circuit(name);
    if (circuit === null) {
      circuit = project.mainCircuit();
    }
    if (circuit === null) {
      this.currentCircuit = name;
      this.status = this.t('找不到电路', 'Circuit not found');
      this.notice = this.t('找不到名为 "', 'Cannot find circuit named "') + name + this.t('" 的电路，也无法回退到主电路。', '" and cannot fall back to main circuit.');
      return;
    }
    this.currentCircuit = circuit.name;
    this.circuitNames = project.circuitNames();

    try {
      const mapping: CircuitMappingResult = mapExpandedProject(project, circuit.name);
      const simulator: Simulator = new Simulator(mapping.nets, mapping.nodes());

      const inputPins: PinBinding[] = [];
      const outputPins: PinBinding[] = [];
      for (let i: number = 0; i < mapping.pins.length; i++) {
        const pin: PinBinding = mapping.pins[i];
        if (pin.output) {
          outputPins.push(pin);
        } else {
          inputPins.push(pin);
        }
      }

      let inputBits: number = 0;
      for (let i: number = 0; i < inputPins.length; i++) {
        inputBits += inputPins[i].width;
      }

      if (inputPins.length === 0 || inputBits === 0) {
        this.status = this.t('没有输入引脚', 'No input pins');
        this.notice = this.t('该电路没有输入引脚，无法枚举真值表组合。', 'This circuit has no input pins; cannot enumerate truth table combinations.');
        return;
      }
      if (inputBits > MAX_TRUTH_TABLE_INPUTS) {
        this.status = this.t('输入位数过多', 'Too many input bits');
        this.notice = this.t('输入位数过多：该电路共有 ', 'Too many input bits: this circuit has ') + inputBits + this.t(' 位输入，超过真值表上限 ', ' input bits, exceeding the truth table limit of ') +
          MAX_TRUTH_TABLE_INPUTS + this.t(' 位（最多 ', ' bits (at most ') + (1 << MAX_TRUTH_TABLE_INPUTS) +
          this.t(' 行）。请减少输入引脚位数后再生成。', ' rows). Reduce the number of input pin bits and try again.');
        return;
      }

      const inputNames: string[] = [];
      const bindings: InputBitBinding[] = [];
      const usedNames: Set<string> = new Set<string>();
      for (let pi: number = 0; pi < inputPins.length; pi++) {
        const pin: PinBinding = inputPins[pi];
        const base: string = pin.label.length > 0 ? pin.label : 'in' + pi;
        for (let bit: number = pin.width - 1; bit >= 0; bit--) {
          let candidate: string = pin.width > 1 ? base + '[' + bit + ']' : base;
          if (usedNames.has(candidate)) {
            let suffix: number = 2;
            while (usedNames.has(candidate + '#' + suffix)) {
              suffix += 1;
            }
            candidate = candidate + '#' + suffix;
          }
          usedNames.add(candidate);
          inputNames.push(candidate);
          const binding: InputBitBinding = { pinIndex: pi, bitIndex: bit };
          bindings.push(binding);
        }
      }

      const outputs: OutputColumn[] = [];
      const outputNames: string[] = [];
      const outputWidths: number[] = [];
      if (outputPins.length > 0) {
        for (let i: number = 0; i < outputPins.length; i++) {
          const pin: PinBinding = outputPins[i];
          const label: string = pin.label.length > 0 ? pin.label : 'out' + i;
          const column: OutputColumn = new OutputColumn(label, pin.width,
            TruthTablePanel.outputNetId(mapping, pin.componentId));
          outputs.push(column);
        }
      } else {
        for (let i: number = 0; i < mapping.probes.length; i++) {
          const probe: ProbeBinding = mapping.probes[i];
          const label: string = probe.label.length > 0 ? probe.label : 'probe' + i;
          const column: OutputColumn = new OutputColumn(label, probe.width,
            TruthTablePanel.outputNetId(mapping, probe.componentId));
          outputs.push(column);
        }
      }

      if (outputs.length === 0) {
        this.status = this.t('没有输出', 'No outputs');
        this.notice = this.t('该电路没有输出引脚或探针，无法显示真值表输出。', 'This circuit has no output pins or probes; cannot display truth table outputs.');
        return;
      }
      for (let i: number = 0; i < outputs.length; i++) {
        outputNames.push(outputs[i].label);
        outputWidths.push(outputs[i].width);
      }

      const evaluator: CircuitTruthEvaluator =
        new CircuitTruthEvaluator(simulator, inputPins, bindings, outputs);
      const table: TruthTable =
        new TruthTable(inputNames, evaluator, outputNames, outputWidths);

      const outputWidthsForDisplay: number[] = new Array<number>(outputs.length);
      for (let i: number = 0; i < outputs.length; i++) {
        outputWidthsForDisplay[i] = outputs[i].width;
      }
      this.setTableData(table, inputNames, outputNames, outputWidthsForDisplay,
        'circuit', '');
      this.status = this.t('已生成 ', 'Generated ') + table.rows.length + this.t(' 行 · ', ' rows · ') + inputNames.length +
        this.t(' 位输入 · ', ' input bits · ') + outputs.length + this.t(' 个输出', ' outputs');
    } catch (err) {
      this.status = this.t('生成失败', 'Generation failed');
      this.notice = this.t('生成真值表失败：', 'Truth table generation failed: ') + TruthTablePanel.describe(err);
    }
  }

  /** Replaces displayed table data from an evaluated or imported TruthTable. */
  private setTableData(table: TruthTable, inputNames: string[], outputNames: string[],
    outputWidths: number[], origin: string, fileName: string): void {
    const tableRows: TableRowData[] = new Array<TableRowData>(table.rows.length);
    for (let r: number = 0; r < table.rows.length; r++) {
      const row: TruthTableRow = table.rows[r];
      const inCells: string[] = new Array<string>(row.inputs.length);
      for (let i: number = 0; i < row.inputs.length; i++) {
        inCells[i] = row.inputs[i].toBinaryString();
      }
      const outCells: string[] = new Array<string>(row.outputs.length);
      for (let j: number = 0; j < row.outputs.length; j++) {
        outCells[j] = row.outputs[j].toBinaryString();
      }
      tableRows[r] = new TableRowData(r, inCells, outCells);
    }

    let maxChars: number = 2;
    for (let i: number = 0; i < inputNames.length; i++) {
      maxChars = Math.max(maxChars, inputNames[i].length);
    }
    for (let i: number = 0; i < outputNames.length; i++) {
      const width: number = i < outputWidths.length ? outputWidths[i] : 1;
      maxChars = Math.max(maxChars, outputNames[i].length, Math.min(width, 16));
    }
    const cellWidth: number = Math.min(220, Math.max(56, maxChars * 9 + 14));

    const derived: ColumnExpression[] = deriveBooleanExpressions(table);
    const expressionItems: ExpressionItem[] = new Array<ExpressionItem>(derived.length);
    for (let i: number = 0; i < derived.length; i++) {
      expressionItems[i] = new ExpressionItem(derived[i]);
    }

    this.clearGenerated();
    this.showChooser = false;
    this.showKarnaugh = false;
    this.notice = '';
    this.importError = '';
    this.tableOrigin = origin;
    this.importedFileName = fileName;
    this.inputColumns = inputNames;
    this.outputColumns = outputNames;
    this.rows = tableRows;
    this.expressions = expressionItems;
    this.cellWidth = cellWidth;
    this.tableWidth = cellWidth * (inputNames.length + outputNames.length) + 2;
    this.currentTable = table;
    this.hasTable = true;
  }

  private clearGenerated(): void {
    this.generatedProject = null;
    this.generatedCircuitName = '';
    this.hasGenerated = false;
    this.showGenerated = false;
    this.generatedTitle = '';
    this.generatedSummary = '';
    this.generatedOutputLines = [];
    this.generatedComponentLines = [];
  }

  private beginBusy(): boolean {
    if (this.busy) {
      this.status = this.t('正在处理，请稍候', 'Working, please wait');
      return false;
    }
    this.busy = true;
    this.working = true;
    return true;
  }

  private endBusy(): void {
    this.busy = false;
    if (!this.disposed) {
      this.working = false;
    }
  }

  private defaultBaseName(): string {
    if (this.tableOrigin === 'imported' && this.importedFileName.length > 0) {
      return safeBaseName(stripExtension(this.importedFileName));
    }
    if (this.currentCircuit.length > 0) {
      return safeBaseName(this.currentCircuit);
    }
    return 'truth-table';
  }

  private displayTitle(): string {
    if (this.tableOrigin === 'imported') {
      const label: string = this.importedFileName.length > 0 ?
        this.importedFileName : '导入';
      return this.t('真值表 · ', 'Truth Table · ') + label;
    }
    return this.currentCircuit.length > 0 ? this.t('真值表 · ', 'Truth Table · ') + this.currentCircuit : this.t('真值表', 'Truth Table');
  }

  /** Picks and parses a CSV/TXT truth table into the panel. */
  async importTable(): Promise<void> {
    if (!this.beginBusy()) {
      return;
    }
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const picked: PickedTableFile | null = await pickTableFile(context);
      if (this.disposed) {
        return;
      }
      if (picked === null) {
        this.status = this.t('已取消导入', 'Import cancelled');
        return;
      }
      const format: AnalysisTableFormat = analysisFormatFromFileName(picked.name);
      const analysis: AnalysisTable = parseAnalysisTable(picked.text, format);
      const table: TruthTable = analysis.toTruthTable();
      const widths: number[] = new Array<number>(analysis.outputNames.length);
      for (let i: number = 0; i < widths.length; i++) {
        widths[i] = 1;
      }
      this.circuitNames = this.project !== null ? this.project.circuitNames() : [];
      this.setTableData(table, analysis.inputNames, analysis.outputNames, widths,
        'imported', picked.name);
      this.status = this.t('已导入 ', 'Imported ') + analysis.rows.length + this.t(' 行 · ', ' rows · ') +
        analysis.inputNames.length + this.t(' 位输入 · ', ' input bits · ') +
        analysis.outputNames.length + this.t(' 个输出', ' outputs');
    } catch (err) {
      if (this.disposed) {
        return;
      }
      if (err instanceof AnalysisTableError) {
        this.importError = TruthTablePanel.describe(err);
        this.status = this.t('导入失败：', 'Import failed: ') + TruthTablePanel.describe(err);
      } else {
        this.importError = this.t('导入失败：', 'Import failed: ') + TruthTablePanel.describe(err);
        this.status = this.t('导入失败', 'Import failed');
      }
    } finally {
      this.endBusy();
    }
  }

  private async saveExportText(suggestedName: string, suffixChoices: string[],
    text: string, kindLabel: string): Promise<void> {
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const saved: boolean = await saveTextFile(context, suggestedName, suffixChoices, text);
    if (this.disposed) {
      return;
    }
    this.status = saved ? this.t('已导出 ', 'Exported ') + kindLabel + this.t('：', ': ') + suggestedName : this.t('已取消导出', 'Export cancelled');
  }

  /** Exports the current table (circuit or imported) as CSV. */
  async exportCsv(): Promise<void> {
    if (!this.beginBusy()) {
      return;
    }
    try {
      const table: TruthTable | null = this.currentTable;
      if (table === null) {
        this.status = this.t('没有可导出的真值表', 'No truth table to export');
        return;
      }
      let content: string = '';
      try {
        content = AnalysisTable.fromTruthTable(table).toCsv();
      } catch (err) {
        this.status = this.t('导出失败：', 'Export failed: ') + TruthTablePanel.describe(err);
        return;
      }
      await this.saveExportText(this.defaultBaseName() + '.csv',
        ['CSV 文本 (.csv)|.csv'], content, 'CSV');
    } catch (err) {
      if (!this.disposed) {
        this.status = this.t('导出失败：', 'Export failed: ') + TruthTablePanel.describe(err);
      }
    } finally {
      this.endBusy();
    }
  }

  /** Exports the current table (circuit or imported) as whitespace-separated TXT. */
  async exportTxt(): Promise<void> {
    if (!this.beginBusy()) {
      return;
    }
    try {
      const table: TruthTable | null = this.currentTable;
      if (table === null) {
        this.status = this.t('没有可导出的真值表', 'No truth table to export');
        return;
      }
      let content: string = '';
      try {
        content = AnalysisTable.fromTruthTable(table).toTxt();
      } catch (err) {
        this.status = this.t('导出失败：', 'Export failed: ') + TruthTablePanel.describe(err);
        return;
      }
      await this.saveExportText(this.defaultBaseName() + '.txt',
        ['文本真值表 (.txt)|.txt'], content, 'TXT');
    } catch (err) {
      if (!this.disposed) {
        this.status = this.t('导出失败：', 'Export failed: ') + TruthTablePanel.describe(err);
      }
    } finally {
      this.endBusy();
    }
  }

  /** Exports the current table as a LaTeX tabular environment. */
  async exportLatex(): Promise<void> {
    if (!this.beginBusy()) {
      return;
    }
    try {
      const table: TruthTable | null = this.currentTable;
      if (table === null) {
        this.status = this.t('没有可导出的真值表', 'No truth table to export');
        return;
      }
      let content: string = '';
      try {
        content = AnalysisTable.fromTruthTable(table).toLatex();
      } catch (err) {
        this.status = this.t('导出失败：', 'Export failed: ') + TruthTablePanel.describe(err);
        return;
      }
      await this.saveExportText(this.defaultBaseName() + '.tex',
        ['LaTeX 文档 (.tex)|.tex'], content, 'LaTeX');
    } catch (err) {
      if (!this.disposed) {
        this.status = this.t('导出失败：', 'Export failed: ') + TruthTablePanel.describe(err);
      }
    } finally {
      this.endBusy();
    }
  }

  /** Synthesizes a circuit from the current table's derived expressions. */
  generateCircuit(): void {
    if (this.busy) {
      this.status = this.t('正在处理，请稍候', 'Working, please wait');
      return;
    }
    const table: TruthTable | null = this.currentTable;
    if (table === null) {
      this.status = this.t('没有可生成电路的真值表', 'No truth table available to generate a circuit');
      return;
    }
    const circuitName: string = safeBaseName(this.defaultBaseName() + '_generated');
    try {
      const result: GeneratedCircuitResult =
        ExpressionCircuitBuilder.fromTruthTable(table, circuitName);
      this.generatedProject = result.project;
      this.generatedCircuitName = result.circuitName;
      this.importError = '';
      this.hasGenerated = true;
      this.showGenerated = true;
      this.showKarnaugh = false;
      this.showChooser = false;
      this.generatedTitle = this.t('已生成电路 · ', 'Generated circuit · ') + result.circuitName;
      this.generatedSummary = result.gateCount + ' 个门 · ' +
        result.componentCount + ' 个元件（含引脚与隧道）';
      const outputLines: string[] = new Array<string>(result.expressions.length);
      for (let i: number = 0; i < result.expressions.length; i++) {
        outputLines[i] = result.expressions[i].label + ' = ' +
          result.expressions[i].expression;
      }
      this.generatedOutputLines = outputLines;
      const componentLines: string[] = [];
      const circuit: CircCircuit | undefined = result.project.circuits.length > 0 ?
        result.project.circuits[0] : undefined;
      if (circuit !== undefined) {
        const components: CircComponent[] = circuit.components;
        const limit: number = Math.min(components.length, MAX_PREVIEW_COMPONENTS);
        for (let i: number = 0; i < limit; i++) {
          const comp: CircComponent = components[i];
          const loc: CircPoint = comp.loc;
          const label: string = comp.attributes['label'] !== undefined ?
            comp.attributes['label'] : '';
          componentLines.push(comp.name + (label.length > 0 ? ' [' + label + ']' : '') +
            ' @ (' + loc.x + ',' + loc.y + ')');
        }
        if (components.length > limit) {
          componentLines.push('… 其余 ' + (components.length - limit) + ' 个元件已省略');
        }
      }
      this.generatedComponentLines = componentLines;
      this.status = this.t('已生成等价电路：', 'Equivalent circuit generated: ') + result.circuitName;
      try {
        this.onProjectGenerated(result.project, result.circuitName);
      } catch (cbErr) {
        this.status = this.t('已生成电路，回调失败：', 'Circuit generated but callback failed: ') + TruthTablePanel.describe(cbErr);
      }
    } catch (err) {
      this.showGenerated = false;
      this.importError = this.t('生成电路失败：', 'Circuit generation failed: ') + TruthTablePanel.describe(err);
      this.status = this.t('生成电路失败', 'Circuit generation failed');
    }
  }

  /** Exports the generated CircProject through the system save picker. */
  async exportGeneratedCircuit(): Promise<void> {
    if (!this.beginBusy()) {
      return;
    }
    try {
      const project: CircProject | null = this.generatedProject;
      if (project === null) {
        this.status = this.t('尚未生成电路', 'No circuit generated yet');
        return;
      }
      const content: string = writeCircProject(project);
      const base: string = this.generatedCircuitName.length > 0 ?
        safeBaseName(this.generatedCircuitName) : this.defaultBaseName() + '_generated';
      await this.saveExportText(base + '.circ',
        ['Logisim 电路 (.circ)|.circ'], content, '生成电路');
    } catch (err) {
      if (!this.disposed) {
        this.status = this.t('导出失败：', 'Export failed: ') + TruthTablePanel.describe(err);
      }
    } finally {
      this.endBusy();
    }
  }

  /** Returns the most recently generated project, or null before generation. */
  getGeneratedProject(): CircProject | null {
    return this.generatedProject;
  }

  /** Returns the generated circuit name, or an empty string before generation. */
  getGeneratedCircuitName(): string {
    return this.generatedCircuitName;
  }

  /** Toggles the built-in generated circuit preview. */
  toggleGeneratedPreview(): void {
    if (this.generatedProject === null) {
      this.status = this.t('尚未生成电路', 'No circuit generated yet');
      return;
    }
    this.showGenerated = !this.showGenerated;
    if (this.showGenerated) {
      this.showKarnaugh = false;
      this.showChooser = false;
    }
  }

  private static outputNetId(mapping: CircuitMappingResult, componentId: string): number {
    const component = mapping.component(componentId);
    if (component === null) {
      return -1;
    }
    const port = component.portByUpstream(0);
    if (port === null) {
      return -1;
    }
    return port.netId;
  }

  private static describe(err: Object): string {
    return describeErrorValue(err);
  }

  private valueColor(text: string): string {
    if (text.indexOf('E') >= 0) {
      return this.palette().light ? '#b91c1c' : '#f87171';
    }
    if (text.indexOf('X') >= 0) {
      return this.palette().light ? '#1d4ed8' : '#60a5fa';
    }
    if (text.indexOf('1') >= 0) {
      return this.palette().light ? '#15803d' : '#4ade80';
    }
    return this.palette().muted;
  }

  @Builder
  tableCell(text: string, header: boolean) {
    Text(text)
      .width(this.cellWidth)
      .height(34)
      .fontSize(12)
      .fontWeight(header ? 600 : 400)
      .fontColor(header ? this.palette().label : this.valueColor(text))
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Clip })
  }

  build() {
    Column() {
      Row() {
        Column() {
          Text(this.displayTitle())
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.palette().text)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.status)
            .fontSize(11)
            .fontColor(this.palette().muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.t('返回', 'Back'))
          .fontSize(13)
          .fontColor(this.palette().label)
          .backgroundColor(this.palette().card)
          .borderRadius(9)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .onClick(() => {
            this.onBack();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      if (this.importError.length > 0) {
        Text(this.importError)
          .fontSize(11)
          .fontColor('#fca5a5')
          .backgroundColor('#2a1414')
          .border({ width: 1, color: '#7f1d1d' })
          .borderRadius(8)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .margin({ left: 16, right: 16, bottom: 6 })
          .width('92%')
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (this.showChooser) {
        Scroll() {
          Column() {
            ForEach(this.circuitNames, (name: string) => {
              Text(name === this.currentCircuit ? name + this.t('  (当前)', '  (current)') : name)
                .fontSize(15)
                .fontColor(name === this.currentCircuit ? this.palette().accent : this.palette().text)
                .width('100%')
                .padding(14)
                .border({ width: { bottom: 1 }, color: this.palette().border })
                .onClick(() => {
                  this.selectCircuit(name);
                })
            }, (name: string) => name)
          }
          .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
      } else if (this.notice.length > 0) {
        Column() {
          Text(this.t('无法生成真值表', 'Cannot generate truth table'))
            .fontSize(16)
            .fontWeight(600)
            .fontColor('#fbbf24')
            .margin({ bottom: 8 })
          Text(this.notice)
            .fontSize(13)
            .fontColor(this.palette().label)
            .lineHeight(20)
            .textAlign(TextAlign.Center)
        }
        .justifyContent(FlexAlign.Center)
        .padding(24)
        .margin(16)
        .backgroundColor('#1a2333')
        .border({ width: 1, color: '#3b4a63' })
        .borderRadius(12)
        .layoutWeight(1)
        .width('92%')
      } else if (this.showGenerated && this.hasGenerated && this.generatedProject !== null) {
        Column() {
          Scroll() {
            Column() {
              Text(this.generatedTitle)
                .fontSize(15)
                .fontWeight(600)
                .fontColor('#7dd3fc')
                .width('100%')
              Text(this.generatedSummary)
                .fontSize(12)
                .fontColor('#94a3b8')
                .width('100%')
                .margin({ top: 4, bottom: 8 })

              Text(this.t('输出表达式', 'Output expressions'))
                .fontSize(12)
                .fontWeight(600)
                .fontColor('#94a3b8')
                .width('100%')
                .margin({ bottom: 4 })
              ForEach(this.generatedOutputLines, (line: string, index: number) => {
                Text(line)
                  .fontSize(13)
                  .fontColor('#7dd3fc')
                  .width('100%')
                  .wordBreak(WordBreak.BREAK_ALL)
                  .margin({ bottom: 4 })
              }, (line: string, index: number) => index + ':' + line)

              Text(this.t('生成元件预览（共 ', 'Generated component preview (') + this.generatedComponentLines.length + this.t(' 行）', ' lines)'))
                .fontSize(12)
                .fontWeight(600)
                .fontColor('#94a3b8')
                .width('100%')
                .margin({ top: 8, bottom: 4 })
              ForEach(this.generatedComponentLines, (line: string, index: number) => {
                Text(line)
                  .fontSize(11)
                  .fontColor(this.palette().label)
                  .width('100%')
                  .margin({ bottom: 2 })
              }, (line: string, index: number) => index + ':' + line)
            }
            .width('100%')
            .padding(14)
            .alignItems(HorizontalAlign.Start)
          }
          .layoutWeight(1)
          .width('100%')

          Row({ space: 8 }) {
            Text(this.t('导出生成电路 (.circ)', 'Export generated circuit (.circ)'))
              .fontSize(13)
              .fontColor(this.palette().onAccent)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 9, bottom: 9 })
              .backgroundColor('#7dd3fc')
              .borderRadius(9)
              .opacity(this.working ? 0.5 : 1)
              .onClick(() => {
                this.exportGeneratedCircuit();
              })
            Text(this.t('返回表格', 'Back to table'))
              .fontSize(13)
              .fontColor(this.palette().label)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 9, bottom: 9 })
              .backgroundColor(this.palette().card)
              .borderRadius(9)
              .onClick(() => {
                this.showGenerated = false;
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 6, bottom: 8 })
        }
        .layoutWeight(1)
        .width('100%')
      } else if (this.showKarnaugh && this.hasTable && this.currentTable !== null) {
        KarnaughMapPanel({
          table: this.currentTable as TruthTable,
          onBackToTable: (): void => {
            this.showKarnaugh = false;
          }
        })
      } else {
        Column() {
          Text(this.t('输出逐位显示 0 / 1 / X / E；下方按输出列给出布尔表达式（SOP）', 'Outputs show 0 / 1 / X / E per bit; Boolean expressions (SOP) appear below per output column'))
            .fontSize(11)
            .fontColor('#7c8ba1')
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 6 })

          Column() {
            Text(this.t('布尔表达式（逐输出列）', 'Boolean expressions (per output column)'))
              .fontSize(12)
              .fontWeight(600)
              .fontColor('#94a3b8')
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 4 })
            Scroll() {
              Column() {
                ForEach(this.expressions, (item: ExpressionItem, index: number) => {
                  Column() {
                    Row() {
                      Text(item.label)
                        .fontSize(12)
                        .fontWeight(600)
                        .fontColor(this.palette().label)
                        .layoutWeight(1)
                      if (item.available && !item.minimized) {
                        Text(this.t('未最小化', 'Not minimized'))
                          .fontSize(10)
                          .fontColor('#fbbf24')
                          .backgroundColor('#3a2f14')
                          .borderRadius(6)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      }
                    }
                    .width('100%')

                    if (item.available) {
                      Text(item.label + ' = ' + item.expression)
                        .fontSize(13)
                        .fontColor('#7dd3fc')
                        .lineHeight(20)
                        .width('100%')
                        .wordBreak(WordBreak.BREAK_ALL)
                        .margin({ top: 4 })
                      if (item.message.length > 0) {
                        Text(item.message)
                          .fontSize(10)
                          .fontColor('#fbbf24')
                          .width('100%')
                          .wordBreak(WordBreak.BREAK_ALL)
                          .margin({ top: 2 })
                      }
                    } else {
                      Text(this.t('无法生成：', 'Cannot generate: ') + item.message)
                        .fontSize(12)
                        .fontColor('#fbbf24')
                        .lineHeight(18)
                        .width('100%')
                        .wordBreak(WordBreak.BREAK_ALL)
                        .margin({ top: 4 })
                    }
                  }
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .border({ width: { bottom: 1 }, color: this.palette().border })
                }, (item: ExpressionItem, index: number) => index + ':' + item.label)
              }
              .width('100%')
            }
            .scrollable(ScrollDirection.Vertical)
            .scrollBar(BarState.Auto)
            .constraintSize({ maxHeight: 180 })
            .width('100%')
          }
          .width('100%')
          .margin({ left: 16, right: 16, bottom: 8 })
          .backgroundColor(this.palette().card)
          .border({ width: 1, color: this.palette().border })
          .borderRadius(10)

          Scroll() {
            Column() {
              Row() {
                ForEach(this.inputColumns, (name: string, index: number) => {
                  this.tableCell(name, true)
                }, (name: string, index: number) => index + ':' + name)
                ForEach(this.outputColumns, (name: string, index: number) => {
                  this.tableCell(name, true)
                }, (name: string, index: number) => index + ':' + name)
              }
              .backgroundColor(this.palette().controlBg)

              Scroll() {
                Column() {
                  ForEach(this.rows, (row: TableRowData) => {
                    Row() {
                      ForEach(row.inputs, (cell: string, index: number) => {
                        this.tableCell(cell, false)
                      }, (cell: string, index: number) => index + ':' + cell)
                      ForEach(row.outputs, (cell: string, index: number) => {
                        this.tableCell(cell, false)
                      }, (cell: string, index: number) => index + ':' + cell)
                    }
                    .backgroundColor(row.index % 2 === 0 ? this.palette().inputBg : this.palette().bg)
                  }, (row: TableRowData) => row.index.toString())
                }
                .width(this.tableWidth)
              }
              .layoutWeight(1)
              .scrollable(ScrollDirection.Vertical)
              .scrollBar(BarState.Auto)
            }
            .width(this.tableWidth)
            .height('100%')
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Auto)
          .layoutWeight(1)
          .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
      }

      Column({ space: 6 }) {
        Row({ space: 8 }) {
          if (this.hasTable) {
            Text(this.showKarnaugh || this.showGenerated ? this.t('返回表格', 'Back to table') : this.t('K 图', 'K-map'))
              .fontSize(13)
              .fontColor(this.showKarnaugh || this.showGenerated ? this.palette().onAccent : this.palette().label)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 9, bottom: 9 })
              .backgroundColor(this.showKarnaugh || this.showGenerated ? '#7dd3fc' : this.palette().card)
              .borderRadius(9)
              .onClick(() => {
                this.showChooser = false;
                if (this.showGenerated) {
                  this.showGenerated = false;
                  this.showKarnaugh = false;
                } else {
                  this.showKarnaugh = !this.showKarnaugh;
                  if (this.showKarnaugh) {
                    this.showGenerated = false;
                  }
                }
              })
          }
          Text(this.t('切换电路', 'Switch circuit'))
            .fontSize(13)
            .fontColor(this.palette().label)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 9, bottom: 9 })
            .backgroundColor(this.palette().card)
            .borderRadius(9)
            .onClick(() => {
              this.showChooser = !this.showChooser;
            })
          Text(this.t('重新生成', 'Regenerate'))
            .fontSize(13)
            .fontColor(this.palette().label)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 9, bottom: 9 })
            .backgroundColor(this.palette().card)
            .borderRadius(9)
            .onClick(() => {
              this.regenerate();
            })
          if (this.hasTable) {
            Text(this.hasGenerated ? this.t('预览电路', 'Preview circuit') : this.t('生成电路', 'Generate circuit'))
              .fontSize(13)
              .fontColor(this.palette().label)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 9, bottom: 9 })
              .backgroundColor(this.palette().card)
              .borderRadius(9)
              .onClick(() => {
                if (this.hasGenerated) {
                  this.toggleGeneratedPreview();
                } else {
                  this.generateCircuit();
                }
              })
          }
        }
        .width('100%')

        Row({ space: 6 }) {
          Text(this.t('导入表', 'Import table'))
            .fontSize(11)
            .fontColor(this.palette().label)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 8, bottom: 8 })
            .backgroundColor(this.palette().card)
            .borderRadius(8)
            .opacity(this.working ? 0.5 : 1)
            .onClick(() => {
              this.importTable();
            })
          Text(this.t('导出CSV', 'Export CSV'))
            .fontSize(11)
            .fontColor(this.palette().label)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 8, bottom: 8 })
            .backgroundColor(this.palette().card)
            .borderRadius(8)
            .opacity(this.working ? 0.5 : 1)
            .onClick(() => {
              this.exportCsv();
            })
          Text(this.t('导出TXT', 'Export TXT'))
            .fontSize(11)
            .fontColor(this.palette().label)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 8, bottom: 8 })
            .backgroundColor(this.palette().card)
            .borderRadius(8)
            .opacity(this.working ? 0.5 : 1)
            .onClick(() => {
              this.exportTxt();
            })
          Text(this.t('导出TeX', 'Export TeX'))
            .fontSize(11)
            .fontColor(this.palette().label)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 8, bottom: 8 })
            .backgroundColor(this.palette().card)
            .borderRadius(8)
            .opacity(this.working ? 0.5 : 1)
            .onClick(() => {
              this.exportLatex();
            })
          Text(this.t('导出电路', 'Export circuit'))
            .fontSize(11)
            .fontColor(this.hasGenerated ? this.palette().label : '#4b5b73')
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 8, bottom: 8 })
            .backgroundColor(this.palette().card)
            .borderRadius(8)
            .opacity(this.working ? 0.5 : 1)
            .onClick(() => {
              this.exportGeneratedCircuit();
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().bg)
  }
}
