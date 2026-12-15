import { ComponentNode, Evaluator } from '../core/ComponentNode';
import { CircProject } from '../core/CircProject';
import type { CircCircuit } from '../core/CircProject';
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
import { MAX_TRUTH_TABLE_INPUTS, Row as TruthTableRow, TruthTable } from '../core/TruthTable';
import { Value } from '../core/Value';
import { KarnaughMapPanel } from './KarnaughMapPanel';

const BACKGROUND_COLOR: string = '#0b1220';
const PANEL_COLOR: string = '#111c2e';
const BORDER_COLOR: string = '#23334d';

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
  project: CircProject | null = null;
  circuitName: string = '';
  onBack: () => void = () => {};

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
  private currentTable: TruthTable | null = null;

  aboutToAppear(): void {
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
    this.currentTable = null;

    const project: CircProject | null = this.project;
    if (project === null || project === undefined) {
      this.currentCircuit = name;
      this.status = '未提供电路项目';
      this.notice = '未提供电路项目，无法生成真值表。';
      return;
    }
    if (project.circuits.length === 0) {
      this.currentCircuit = name;
      this.status = '项目中没有电路';
      this.notice = '项目中没有任何电路，无法生成真值表。';
      return;
    }

    let circuit: CircCircuit | null = project.circuit(name);
    if (circuit === null) {
      circuit = project.mainCircuit();
    }
    if (circuit === null) {
      this.currentCircuit = name;
      this.status = '找不到电路';
      this.notice = '找不到名为 "' + name + '" 的电路，也无法回退到主电路。';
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
        this.status = '没有输入引脚';
        this.notice = '该电路没有输入引脚，无法枚举真值表组合。';
        return;
      }
      if (inputBits > MAX_TRUTH_TABLE_INPUTS) {
        this.status = '输入位数过多';
        this.notice = '输入位数过多：该电路共有 ' + inputBits + ' 位输入，超过真值表上限 ' +
          MAX_TRUTH_TABLE_INPUTS + ' 位（最多 ' + (1 << MAX_TRUTH_TABLE_INPUTS) +
          ' 行）。请减少输入引脚位数后再生成。';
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
        this.status = '没有输出';
        this.notice = '该电路没有输出引脚或探针，无法显示真值表输出。';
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
        maxChars = Math.max(maxChars, outputNames[i].length,
          Math.min(outputs[i].width, 16));
      }
      const cellWidth: number = Math.min(220, Math.max(56, maxChars * 9 + 14));

      const derived: ColumnExpression[] = deriveBooleanExpressions(table);
      const expressionItems: ExpressionItem[] = new Array<ExpressionItem>(derived.length);
      for (let i: number = 0; i < derived.length; i++) {
        expressionItems[i] = new ExpressionItem(derived[i]);
      }

      this.inputColumns = inputNames;
      this.outputColumns = outputNames;
      this.rows = tableRows;
      this.expressions = expressionItems;
      this.cellWidth = cellWidth;
      this.tableWidth = cellWidth * (inputNames.length + outputNames.length) + 2;
      this.currentTable = table;
      this.hasTable = true;
      this.status = '已生成 ' + tableRows.length + ' 行 · ' + inputNames.length +
        ' 位输入 · ' + outputs.length + ' 个输出';
    } catch (err) {
      this.status = '生成失败';
      this.notice = '生成真值表失败：' + TruthTablePanel.describe(err);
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
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }

  private static valueColor(text: string): string {
    if (text.indexOf('E') >= 0) {
      return '#f87171';
    }
    if (text.indexOf('X') >= 0) {
      return '#60a5fa';
    }
    if (text.indexOf('1') >= 0) {
      return '#4ade80';
    }
    return '#94a3b8';
  }

  @Builder
  tableCell(text: string, header: boolean) {
    Text(text)
      .width(this.cellWidth)
      .height(34)
      .fontSize(12)
      .fontWeight(header ? 600 : 400)
      .fontColor(header ? '#cbd5e1' : TruthTablePanel.valueColor(text))
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Clip })
  }

  build() {
    Column() {
      Row() {
        Column() {
          Text(this.currentCircuit.length > 0 ? '真值表 · ' + this.currentCircuit : '真值表')
            .fontSize(17)
            .fontWeight(700)
            .fontColor('#e2e8f0')
          Text(this.status)
            .fontSize(11)
            .fontColor('#8fa2ba')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('返回')
          .fontSize(13)
          .fontColor('#cbd5e1')
          .backgroundColor(PANEL_COLOR)
          .borderRadius(9)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .onClick(() => {
            this.onBack();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      if (this.showChooser) {
        Scroll() {
          Column() {
            ForEach(this.circuitNames, (name: string) => {
              Text(name === this.currentCircuit ? name + '  (当前)' : name)
                .fontSize(15)
                .fontColor(name === this.currentCircuit ? '#7dd3fc' : '#dbeafe')
                .width('100%')
                .padding(14)
                .border({ width: { bottom: 1 }, color: BORDER_COLOR })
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
          Text('无法生成真值表')
            .fontSize(16)
            .fontWeight(600)
            .fontColor('#fbbf24')
            .margin({ bottom: 8 })
          Text(this.notice)
            .fontSize(13)
            .fontColor('#cbd5e1')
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
      } else if (this.showKarnaugh && this.hasTable && this.currentTable !== null) {
        KarnaughMapPanel({
          table: this.currentTable as TruthTable,
          onBackToTable: (): void => {
            this.showKarnaugh = false;
          }
        })
      } else {
        Column() {
          Text('输出逐位显示 0 / 1 / X / E；下方按输出列给出布尔表达式（SOP）')
            .fontSize(11)
            .fontColor('#7c8ba1')
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 6 })

          Column() {
            Text('布尔表达式（逐输出列）')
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
                        .fontColor('#cbd5e1')
                        .layoutWeight(1)
                      if (item.available && !item.minimized) {
                        Text('未最小化')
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
                      Text('无法生成：' + item.message)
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
                  .border({ width: { bottom: 1 }, color: BORDER_COLOR })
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
          .backgroundColor(PANEL_COLOR)
          .border({ width: 1, color: BORDER_COLOR })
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
              .backgroundColor('#16233a')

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
                    .backgroundColor(row.index % 2 === 0 ? '#0e1728' : BACKGROUND_COLOR)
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

      Row({ space: 8 }) {
        if (this.hasTable) {
          Text(this.showKarnaugh ? '返回表格' : 'K 图')
            .fontSize(13)
            .fontColor(this.showKarnaugh ? '#0b1220' : '#cbd5e1')
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 9, bottom: 9 })
            .backgroundColor(this.showKarnaugh ? '#7dd3fc' : PANEL_COLOR)
            .borderRadius(9)
            .onClick(() => {
              this.showChooser = false;
              this.showKarnaugh = !this.showKarnaugh;
            })
        }
        Text('切换电路')
          .fontSize(13)
          .fontColor('#cbd5e1')
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 9, bottom: 9 })
          .backgroundColor(PANEL_COLOR)
          .borderRadius(9)
          .onClick(() => {
            this.showChooser = !this.showChooser;
          })
        Text('重新生成')
          .fontSize(13)
          .fontColor('#cbd5e1')
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 9, bottom: 9 })
          .backgroundColor(PANEL_COLOR)
          .borderRadius(9)
          .onClick(() => {
            this.regenerate();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(BACKGROUND_COLOR)
  }
}
