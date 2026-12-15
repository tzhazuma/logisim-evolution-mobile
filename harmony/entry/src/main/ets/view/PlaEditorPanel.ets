import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
import { common } from '@kit.AbilityKit';
/**
 * Logisim Mobile - embeddable PLA product-term table editor.
 *
 * Mount it with a live Gates PLA evaluator (plaState / evaluator), a
 * standalone PlaTable, or neither (a default 2x2 table).  Every accepted edit
 * writes straight into the live PlaTable returned by PlaEvaluator.getTable(),
 * so the real ComponentNode evaluator sees the new table immediately.
 */

import { PlaTable } from '../core/PlaTable';
import { PlaEvaluator } from '../core/StandardComponents';

const PANEL_BG: string = '#0b1220';
const CARD_BG: string = '#111c2e';
const BORDER: string = '#23334d';
const TEXT: string = '#e2e8f0';
const MUTED: string = '#8fa2ba';
const ACCENT: string = '#38bdf8';
const ERROR_TEXT: string = '#f87171';
const CELL_SIZE: number = 26;
const CELL_GAP: number = 4;
const HEADER_WIDTH: number = 54;
const ACTION_WIDTH: number = 52;
const SEPARATOR_WIDTH: number = 16;

class PlaCellView {
  readonly row: number;
  readonly col: number;
  readonly bit: string;

  constructor(row: number, col: number, bit: string) {
    this.row = row;
    this.col = col;
    this.bit = bit;
  }
}

class PlaRowView {
  readonly index: number;
  readonly inputCells: PlaCellView[];
  readonly outputCells: PlaCellView[];
  readonly key: string;

  constructor(index: number, inputCells: PlaCellView[], outputCells: PlaCellView[]) {
    this.index = index;
    this.inputCells = inputCells;
    this.outputCells = outputCells;
    let text: string = 'r' + index + ':';
    for (let i: number = 0; i < inputCells.length; i++) {
      text += inputCells[i].bit;
    }
    text += '|';
    for (let j: number = 0; j < outputCells.length; j++) {
      text += outputCells[j].bit;
    }
    this.key = text;
  }
}

@Component
export struct PlaEditorPanel {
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


  /** Live Gates PLA evaluator (real component state). */
  plaState: PlaEvaluator | null = null;
  /** Alias for plaState, convenient for callers that name it evaluator. */
  evaluator: PlaEvaluator | null = null;
  /** Standalone editable table used when no live evaluator is supplied. */
  table: PlaTable | null = null;
  /** Alias for table, e.g. StandardComponents.plaTable(node). */
  plaTable: PlaTable | null = null;
  /** Called when the user taps the back button. */
  onBack: () => void = () => {};
  /** Called after every accepted edit or table replacement. */
  onTableChanged: (table: PlaTable) => void = () => {};

  @State rowsView: PlaRowView[] = [];
  @State inputLabels: string[] = [];
  @State outputLabels: string[] = [];
  @State inputNegatedView: boolean[] = [];
  @State outputNegatedView: boolean[] = [];
  @State inWidthText: string = '2';
  @State outWidthText: string = '2';
  @State standardText: string = '';
  @State latexText: string = '';
  @State summary: string = 'PLA 2 输入 × 0 项 × 2 输出';
  @State status: string = '';
  @State statusError: boolean = false;

  private live: PlaEvaluator | null = null;
  private model: PlaTable | null = null;
  private ready: boolean = false;

  aboutToAppear(): void {
    this.refreshPreferences();
    this.initialize();
  }

  /** Re-reads the live state and refreshes the panel; safe to call externally. */
  refreshFromState(): void {
    this.initialize();
  }

  private initialize(): void {
    this.ready = false;
    this.live = null;
    this.model = null;
    try {
      let state: PlaEvaluator | null = this.plaState;
      if (state === null || state === undefined) {
        state = this.evaluator;
      }
      if (state !== null && state !== undefined) {
        this.live = state;
        this.model = state.getTable();
      } else if (this.table !== null && this.table !== undefined) {
        this.model = this.table;
      } else if (this.plaTable !== null && this.plaTable !== undefined) {
        this.model = this.plaTable;
      } else {
        this.model = new PlaTable(2, 2, []);
      }
      this.ready = true;
      this.refresh('已载入 PLA 表格（编辑会直接写回真实状态）');
    } catch (err) {
      this.ready = false;
      this.model = null;
      this.setStatus('初始化失败：' + PlaEditorPanel.describe(err), true);
    }
  }

  private refresh(message: string): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      this.rowsView = [];
      this.inputLabels = [];
      this.outputLabels = [];
      this.inputNegatedView = [];
      this.outputNegatedView = [];
      return;
    }
    this.inWidthText = String(model.inSize());
    this.outWidthText = String(model.outSize());
    this.inputNegatedView = model.inputNegations();
    this.outputNegatedView = model.outputNegations();
    const inSize: number = model.inSize();
    const outSize: number = model.outSize();
    const inLabels: string[] = new Array<string>(inSize);
    const outLabels: string[] = new Array<string>(outSize);
    for (let i: number = 0; i < inSize; i++) {
      const bit: number = inSize - 1 - i;
      inLabels[i] = (this.inputNegatedView[i] ? '¬' : '') + 'x' + bit;
    }
    for (let j: number = 0; j < outSize; j++) {
      const bit: number = outSize - 1 - j;
      outLabels[j] = (this.outputNegatedView[j] ? '¬' : '') + 'y' + bit;
    }
    this.inputLabels = inLabels;
    this.outputLabels = outLabels;
    const rows: PlaRowView[] = [];
    const terms = model.rows();
    for (let r: number = 0; r < terms.length; r++) {
      const inputCells: PlaCellView[] = new Array<PlaCellView>(inSize);
      const outputCells: PlaCellView[] = new Array<PlaCellView>(outSize);
      for (let i: number = 0; i < inSize; i++) {
        inputCells[i] = new PlaCellView(r, i, terms[r].inputs.charAt(i));
      }
      for (let j: number = 0; j < outSize; j++) {
        outputCells[j] = new PlaCellView(r, j, terms[r].outputs.charAt(j));
      }
      rows.push(new PlaRowView(r, inputCells, outputCells));
    }
    this.rowsView = rows;
    this.summary = 'PLA ' + inSize + ' 输入 × ' + terms.length + ' 项 × ' +
      outSize + ' 输出' + (this.live !== null ? ' · 已绑定真实组件' : ' · 独立表格');
    this.standardText = model.toStandardText();
    this.latexText = model.toLatex();
    this.status = message;
    this.statusError = false;
  }

  private setStatus(message: string, error: boolean): void {
    this.status = message;
    this.statusError = error;
  }

  private fail(prefix: string, err: Object): void {
    this.setStatus(prefix + PlaEditorPanel.describe(err), true);
  }

  private sync(message: string): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      if (this.live !== null) {
        this.live.setTable(model);
      }
      this.onTableChanged(model);
    } catch (err) {
      this.fail('写回失败：', err);
      return;
    }
    this.refresh(message);
  }

  private parseWidth(raw: string, label: string): number {
    const text: string = raw.trim();
    if (!/^\d+$/.test(text)) {
      throw new Error(label + '必须是整数');
    }
    const value: number = Number(text);
    if (!Number.isSafeInteger(value) || value < 1 || value > 64) {
      throw new Error(label + '必须在 1..64 之间');
    }
    return value;
  }

  private applyWidths(): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      const inWidth: number = this.parseWidth(this.inWidthText, '输入数量');
      const outWidth: number = this.parseWidth(this.outWidthText, '输出数量');
      model.resize(inWidth, outWidth);
      this.sync('已调整大小为 ' + inWidth + ' 输入 / ' + outWidth + ' 输出');
    } catch (err) {
      this.fail('调整行列失败：', err);
    }
  }

  private addTerm(): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      model.addTerm();
      this.sync('已新增产品项，共 ' + model.rowCount() + ' 项');
    } catch (err) {
      this.fail('新增产品项失败：', err);
    }
  }

  private removeTerm(index: number): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      model.removeTerm(index);
      this.sync('已删除第 ' + (index + 1) + ' 项，共 ' + model.rowCount() + ' 项');
    } catch (err) {
      this.fail('删除产品项失败：', err);
    }
  }

  private toggleInputBit(row: number, col: number): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      const bit: string = model.cycleInputBit(row, col);
      this.sync('第 ' + (row + 1) + ' 项输入位 ' + col + ' = ' + bit);
    } catch (err) {
      this.fail('修改输入位失败：', err);
    }
  }

  private toggleOutputBit(row: number, col: number): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      const bit: string = model.cycleOutputBit(row, col);
      this.sync('第 ' + (row + 1) + ' 项输出位 ' + col + ' = ' + bit);
    } catch (err) {
      this.fail('修改输出位失败：', err);
    }
  }

  private toggleInputNegation(col: number): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      const next: boolean = model.toggleInputNegated(col);
      this.sync('输入列 ' + col + ' 取反：' + (next ? '开' : '关'));
    } catch (err) {
      this.fail('切换输入取反失败：', err);
    }
  }

  private toggleOutputNegation(col: number): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      const next: boolean = model.toggleOutputNegated(col);
      this.sync('输出列 ' + col + ' 取反：' + (next ? '开' : '关'));
    } catch (err) {
      this.fail('切换输出取反失败：', err);
    }
  }

  private parseStandardText(): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      const parsed: PlaTable = PlaTable.parse(this.standardText, model.inSize(),
        model.outSize());
      model.copyFrom(parsed);
      this.sync('已解析标准文本，共 ' + model.rowCount() + ' 项');
    } catch (err) {
      this.fail('解析失败：', err);
    }
  }

  private generateTexts(): void {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return;
    }
    try {
      this.standardText = model.toStandardText();
      this.latexText = model.toLatex();
      this.setStatus('已生成标准文本与 LaTeX', false);
    } catch (err) {
      this.fail('生成失败：', err);
    }
  }

  private back(): void {
    this.onBack();
  }

  private tablePixelWidth(): number {
    const model: PlaTable | null = this.model;
    if (model === null) {
      return 240;
    }
    const bits: number = model.inSize() + model.outSize();
    return HEADER_WIDTH + bits * (CELL_SIZE + CELL_GAP) + SEPARATOR_WIDTH +
      ACTION_WIDTH + 24;
  }

  private cellBackground(bit: string, output: boolean): string {
    if (output) {
      if (bit === '1') {
        return '#14532d';
      }
      if (bit === 'X') {
        return '#1e3a5f';
      }
      return '#172033';
    }
    if (bit === '1') {
      return '#14532d';
    }
    if (bit === '-') {
      return '#3b2f12';
    }
    return '#172033';
  }

  private cellColor(bit: string): string {
    if (bit === '1') {
      return '#86efac';
    }
    if (bit === '0') {
      return '#cbd5e1';
    }
    if (bit === '-') {
      return '#fbbf24';
    }
    return '#93c5fd';
  }

  private static describe(err: Object): string {
    if (err instanceof Error) {
      const message: string = (err as Error).message;
      return message !== undefined && message.length > 0 ? message : '未知错误';
    }
    return String(err);
  }

  private handleAction(actionId: number): void {
    if (actionId === 0) {
      this.applyWidths();
    } else if (actionId === 1) {
      this.addTerm();
    } else if (actionId === 2) {
      this.parseStandardText();
    } else if (actionId === 3) {
      this.generateTexts();
    }
  }

  @Builder
  actionButton(label: string, accent: boolean, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(accent ? this.palette().onAccent : ACCENT)
      .backgroundColor(accent ? ACCENT : this.palette().controlBg)
      .borderRadius(8)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .onClick(() => {
        this.handleAction(actionId);
      })
  }

  @Builder
  headerCell(label: string, width: number, negated: boolean,
    col: number, isOutput: boolean) {
    Text(label)
      .width(width)
      .height(28)
      .fontSize(10)
      .fontWeight(600)
      .fontColor(negated ? '#fbbf24' : this.palette().label)
      .textAlign(TextAlign.Center)
      .backgroundColor(negated ? '#3b2f12' : this.palette().controlBg)
      .border({ width: 1, color: this.palette().border })
      .borderRadius(4)
      .onClick(() => {
        if (isOutput) {
          this.toggleOutputNegation(col);
        } else {
          this.toggleInputNegation(col);
        }
      })
  }

  @Builder
  bitCell(cell: PlaCellView, output: boolean) {
    Text(cell.bit)
      .width(CELL_SIZE)
      .height(CELL_SIZE)
      .fontSize(13)
      .fontWeight(700)
      .fontColor(this.cellColor(cell.bit))
      .textAlign(TextAlign.Center)
      .backgroundColor(this.cellBackground(cell.bit, output))
      .border({ width: 1, color: this.palette().border })
      .borderRadius(4)
      .onClick(() => {
        if (output) {
          this.toggleOutputBit(cell.row, cell.col);
        } else {
          this.toggleInputBit(cell.row, cell.col);
        }
      })
  }

  @Builder
  tableView() {
    Scroll() {
      Column({ space: 4 }) {
        Row({ space: CELL_GAP }) {
          Text('#')
            .width(HEADER_WIDTH)
            .height(28)
            .fontSize(10)
            .fontColor(this.palette().muted)
            .textAlign(TextAlign.Center)
          ForEach(this.inputLabels, (label: string, index: number) => {
            this.headerCell(label, CELL_SIZE, this.inputNegatedView[index],
              index, false)
          }, (label: string, index: number) => 'ih' + index + ':' + label)
          Text('|')
            .width(SEPARATOR_WIDTH)
            .height(28)
            .fontSize(11)
            .fontColor(this.palette().muted)
            .textAlign(TextAlign.Center)
          ForEach(this.outputLabels, (label: string, index: number) => {
            this.headerCell(label, CELL_SIZE, this.outputNegatedView[index],
              index, true)
          }, (label: string, index: number) => 'oh' + index + ':' + label)
          Text(this.t('操作', 'Actions'))
            .width(ACTION_WIDTH)
            .height(28)
            .fontSize(10)
            .fontColor(this.palette().muted)
            .textAlign(TextAlign.Center)
        }
        .padding({ left: 4, right: 4, top: 4 })

        if (this.rowsView.length === 0) {
          Text('暂无产品项，点按“新增项”添加一行（输入 0/1/-，输出 0/1/X）')
            .fontSize(11)
            .fontColor(this.palette().muted)
            .padding({ top: 14, bottom: 14 })
        } else {
          ForEach(this.rowsView, (row: PlaRowView) => {
            Row({ space: CELL_GAP }) {
              Text(String(row.index + 1))
                .width(HEADER_WIDTH)
                .height(CELL_SIZE)
                .fontSize(11)
                .fontColor(this.palette().muted)
                .textAlign(TextAlign.Center)
              ForEach(row.inputCells, (cell: PlaCellView) => {
                this.bitCell(cell, false)
              }, (cell: PlaCellView) => 'i' + cell.row + ':' + cell.col + ':' + cell.bit)
              Text('|')
                .width(SEPARATOR_WIDTH)
                .height(CELL_SIZE)
                .fontSize(11)
                .fontColor(this.palette().muted)
                .textAlign(TextAlign.Center)
              ForEach(row.outputCells, (cell: PlaCellView) => {
                this.bitCell(cell, true)
              }, (cell: PlaCellView) => 'o' + cell.row + ':' + cell.col + ':' + cell.bit)
              Text(this.t('删除', 'Delete'))
                .width(ACTION_WIDTH)
                .height(CELL_SIZE)
                .fontSize(11)
                .fontColor('#fca5a5')
                .textAlign(TextAlign.Center)
                .backgroundColor('#2a1518')
                .borderRadius(5)
                .onClick(() => {
                  this.removeTerm(row.index);
                })
            }
            .padding({ left: 4, right: 4 })
          }, (row: PlaRowView) => row.key)
        }
      }
      .width(this.tablePixelWidth())
      .padding({ bottom: 6 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Auto)
    .width('100%')
    .height(280)
    .backgroundColor(this.palette().inputBg)
    .border({ width: 1, color: this.palette().border })
    .borderRadius(8)
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Column() {
          Text(this.t('PLA 表格编辑器', 'PLA Table Editor'))
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.palette().text)
          Text(this.summary)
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
          .border({ width: 1, color: this.palette().border })
          .borderRadius(9)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .onClick(() => {
            this.back();
          })
      }
      .width('100%')

      Row({ space: 6 }) {
        Text(this.t('输入', 'Inputs'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        TextInput({ text: this.inWidthText, placeholder: '1..64' })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().inputBg)
          .borderRadius(8)
          .height(32)
          .width(52)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.inWidthText = value;
          })
        Text(this.t('输出', 'Outputs'))
          .fontSize(11)
          .fontColor(this.palette().muted)
        TextInput({ text: this.outWidthText, placeholder: '1..64' })
          .fontSize(12)
          .fontColor(this.palette().text)
          .placeholderColor(this.palette().placeholder)
          .backgroundColor(this.palette().inputBg)
          .borderRadius(8)
          .height(32)
          .width(52)
          .padding({ left: 6, right: 6 })
          .onChange((value: string) => {
            this.outWidthText = value;
          })
        this.actionButton('应用行列', true, 0)
        Text('')
          .layoutWeight(1)
        this.actionButton('新增项', false, 1)
      }
      .width('100%')

      Text('点按输入列/输出列表头切换取反（¬）；点按单元格循环输入 0→1→-→0、输出 0→1→X→0')
        .fontSize(10)
        .fontColor('#7c8ba1')
        .width('100%')

      if (this.ready) {
        this.tableView()
      }

      Scroll() {
        Column({ space: 6 }) {
          Text('标准文本（PlatTable 紧凑/灵活格式，0/1/x 与 # 注释）')
            .fontSize(11)
            .fontColor(this.palette().muted)
            .width('100%')
          TextArea({ text: this.standardText, placeholder: '例如：00 00\n01 10' })
            .fontSize(12)
            .fontColor(this.palette().text)
            .placeholderColor(this.palette().placeholder)
            .backgroundColor(this.palette().inputBg)
            .borderRadius(8)
            .height(76)
            .width('100%')
            .onChange((value: string) => {
              this.standardText = value;
            })
          Row({ space: 6 }) {
            this.actionButton('解析文本', false, 2)
            this.actionButton('生成标准文本 / LaTeX', false, 3)
          }
          .width('100%')
          if (this.latexText.length > 0) {
            Text('LaTeX')
              .fontSize(11)
              .fontColor(this.palette().muted)
              .width('100%')
            Scroll() {
              Text(this.latexText)
                .fontSize(11)
                .fontColor(this.palette().label)
                .width('100%')
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Auto)
            .width('100%')
            .padding(8)
            .backgroundColor(this.palette().inputBg)
            .border({ width: 1, color: this.palette().border })
            .borderRadius(8)
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
      .width('100%')

      if (this.status.length > 0) {
        Text(this.status)
          .fontSize(11)
          .fontColor(this.statusError ? ERROR_TEXT : this.palette().muted)
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor(this.palette().panel)
  }
}
