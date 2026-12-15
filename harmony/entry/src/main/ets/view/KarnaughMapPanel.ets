import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
import { common } from '@kit.AbilityKit';
import { TruthTable } from '../core/TruthTable';
import {
  KarnaughCell,
  KarnaughMap,
  KarnaughValueKind,
  MAX_KARNAUGH_VARIABLES
} from '../core/KarnaughMap';
import {
  KarnaughGroup,
  KarnaughGrouper,
  KarnaughGrouping
} from '../core/KarnaughGrouper';

const CELL_WIDTH: number = 76;
const CELL_HEIGHT: number = 50;
const HEADER_WIDTH: number = 96;
const HEADER_HEIGHT: number = 36;

const GROUP_COLORS: string[] = [
  '#38bdf8', '#4ade80', '#fbbf24', '#f472b6',
  '#a78bfa', '#fb923c', '#2dd4bf', '#f87171'
];
const LIGHT_GROUP_TINTS: string[] = [
  '#e0f2fe', '#dcfce7', '#fef3c7', '#fce7f3',
  '#ede9fe', '#ffedd5', '#ccfbf1', '#fee2e2'
];
const LIGHT_GROUP_SELECTED_TINTS: string[] = [
  '#bae6fd', '#bbf7d0', '#fde68a', '#fbcfe8',
  '#ddd6fe', '#fed7aa', '#99f6e4', '#fecaca'
];
const GROUP_TINTS: string[] = [
  '#0d2637', '#0f2b1e', '#33270d', '#31141f',
  '#201a35', '#331f0d', '#0d2b29', '#331818'
];
const GROUP_SELECTED_TINTS: string[] = [
  '#16405c', '#184731', '#544015', '#521f33',
  '#352b58', '#543214', '#154845', '#522626'
];

/**
 * Embeddable Karnaugh-map panel. Renders one selected output column of a
 * TruthTable on a Gray-code grid with native ArkUI components; the grid and
 * output selector scroll independently so wide or tall maps stay usable.
 * Prime-implicant groups are overlaid on their cells and listed as term chips.
 */
@Component
export struct KarnaughMapPanel {
  table: TruthTable | null = null;
  onBackToTable: () => void = () => {};

  @State lightMode: boolean = false;
  @State english: boolean = false;
  private preferencesStore: PreferencesStore = new PreferencesStore();
  @State outputNames: string[] = [];
  @State selectedOutput: number = 0;
  @State hasMap: boolean = false;
  @State summary: string = '';
  @State notice: string = '';
  @State groupTerms: string[] = [];
  @State expressionText: string = '';
  @State selectionText: string = '';
  @State groupingNote: string = '';
  @State selectedGroup: number = -1;
  private currentMap: KarnaughMap | null = null;
  private currentGrouping: KarnaughGrouping | null = null;
  private cellGroupIndexes: Map<number, number[]> = new Map<number, number[]>();

  aboutToAppear(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    this.preferencesStore.open(context);
    this.lightMode = resolveLightMode(this.preferencesStore, context);
    this.english = isEnglishLanguage(this.preferencesStore);
    this.collectOutputs();
    this.rebuild(0);
  }

  private palette(): PreferencePalette {
    return paletteFor(this.lightMode);
  }

  private t(zh: string, en: string): string {
    return pickLocalized(this.english, zh, en);
  }

  private collectOutputs(): void {
    const table: TruthTable | null = this.table;
    if (table === null || table === undefined) {
      this.outputNames = [];
      return;
    }
    const inputCount: number = table.inputNames.length;
    let outputCount: number = 0;
    if (table.rows.length > 0) {
      outputCount = table.rows[0].outputs.length;
    }
    const names: string[] = new Array<string>(outputCount);
    for (let j: number = 0; j < outputCount; j++) {
      const columnAt: number = inputCount + j;
      names[j] = columnAt < table.columns.length ? table.columns[columnAt] : 'out' + j;
    }
    this.outputNames = names;
  }

  private rebuild(outputIndex: number): void {
    this.selectedOutput = outputIndex;
    this.currentMap = null;
    this.currentGrouping = null;
    this.cellGroupIndexes = new Map<number, number[]>();
    this.hasMap = false;
    this.notice = '';
    this.groupTerms = [];
    this.expressionText = '';
    this.selectionText = '';
    this.groupingNote = '';
    this.selectedGroup = -1;
    const table: TruthTable | null = this.table;
    if (table === null || table === undefined) {
      this.notice = this.t('没有可用的真值表数据，无法生成 Karnaugh 图。',
        'No truth table data available; cannot generate a Karnaugh map.');
      return;
    }
    try {
      const built: KarnaughMap = new KarnaughMap(table, outputIndex);
      this.currentMap = built;
      this.hasMap = true;
      this.summary = this.t('输出 ', 'Output ') + built.outputName + ' · ' + built.variableCount +
        this.t(' 变量 · ', ' variables · ') + built.rowAxis.codes.length +
        this.t(' 行 × ', ' rows × ') + built.colAxis.codes.length + this.t(' 列', ' cols');
      this.rebuildGroups(built);
    } catch (err) {
      this.notice = KarnaughMapPanel.describe(err);
    }
  }

  private rebuildGroups(map: KarnaughMap): void {
    this.currentGrouping = null;
    this.cellGroupIndexes = new Map<number, number[]>();
    this.groupTerms = [];
    this.expressionText = '';
    this.selectionText = '';
    this.groupingNote = '';
    this.selectedGroup = -1;
    try {
      const total: number = 1 << map.variableCount;
      const values: string[] = new Array<string>(total);
      for (let r: number = 0; r < map.rows.length; r++) {
        const rowCells: KarnaughCell[] = map.rows[r];
        for (let c: number = 0; c < rowCells.length; c++) {
          values[rowCells[c].tableRowIndex] = rowCells[c].valueText;
        }
      }
      const grouping: KarnaughGrouping =
        KarnaughGrouper.group(map.inputNames, values);
      this.currentGrouping = grouping;
      const terms: string[] = new Array<string>(grouping.groups.length);
      const lookup: Map<number, number[]> = new Map<number, number[]>();
      for (let g: number = 0; g < grouping.groups.length; g++) {
        const group: KarnaughGroup = grouping.groups[g];
        terms[g] = group.term;
        for (let i: number = 0; i < group.cells.length; i++) {
          const truthIndex: number = group.cells[i];
          let list: number[] | undefined = lookup.get(truthIndex);
          if (list === undefined) {
            list = [];
            lookup.set(truthIndex, list);
          }
          list.push(g);
        }
      }
      this.groupTerms = terms;
      this.cellGroupIndexes = lookup;
      this.expressionText = grouping.expression;
      this.groupingNote = grouping.hasDontCares ?
        this.t('（X 按无关项参与合并）', ' (X treated as dontcare)') :
        (grouping.groups.length === 0 ? this.t('（无包含 1 的组）', ' (no groups covering 1)') : '');
      this.updateSelectionText();
    } catch (err) {
      this.groupingNote = this.t('分组不可用：', 'Grouping unavailable: ') + KarnaughMapPanel.describe(err);
    }
  }

  private selectOutput(index: number): void {
    this.rebuild(index);
  }

  /** Switches the panel back to the truth-table view. */
  backToTable(): void {
    this.onBackToTable();
  }

  private updateSelectionText(): void {
    const grouping: KarnaughGrouping | null = this.currentGrouping;
    if (grouping === null) {
      this.selectionText = '';
      return;
    }
    if (grouping.groups.length === 0) {
      this.selectionText = this.t('没有可选的素蕴含项组', 'No prime implicant groups to select');
      return;
    }
    const index: number = this.selectedGroup;
    if (index < 0 || index >= grouping.groups.length) {
      this.selectionText = this.t('点击组标签或单元格选择/取消组',
        'Click a group chip or cell to select/deselect a group');
      return;
    }
    const group: KarnaughGroup = grouping.groups[index];
    this.selectionText = this.t('选中组 ', 'Selected group ') + (index + 1) + ': ' + group.term +
      this.t('（', ' (') + group.cellCount() + this.t(' 格）', ' cells)');
  }

  private toggleGroup(index: number): void {
    const grouping: KarnaughGrouping | null = this.currentGrouping;
    if (grouping === null || index < 0 || index >= grouping.groups.length) {
      this.selectedGroup = -1;
    } else {
      this.selectedGroup = this.selectedGroup === index ? -1 : index;
    }
    this.updateSelectionText();
  }

  private cellGroupsAt(cell: KarnaughCell): number[] {
    const list: number[] | undefined = this.cellGroupIndexes.get(cell.tableRowIndex);
    return list === undefined ? [] : list;
  }

  private cellInGroup(cell: KarnaughCell, groupIndex: number): boolean {
    const list: number[] = this.cellGroupsAt(cell);
    for (let i: number = 0; i < list.length; i++) {
      if (list[i] === groupIndex) {
        return true;
      }
    }
    return false;
  }

  private cellBadge(cell: KarnaughCell): string {
    const list: number[] = this.cellGroupsAt(cell);
    if (list.length === 0) {
      return '';
    }
    const parts: string[] = new Array<string>(list.length);
    for (let i: number = 0; i < list.length; i++) {
      parts[i] = String(list[i] + 1);
    }
    return parts.join(',');
  }

  private onCellClick(cell: KarnaughCell): void {
    const covering: number[] = this.cellGroupsAt(cell);
    if (covering.length === 0) {
      this.selectedGroup = -1;
      this.updateSelectionText();
      return;
    }
    let pos: number = -1;
    for (let i: number = 0; i < covering.length; i++) {
      if (covering[i] === this.selectedGroup) {
        pos = i;
        break;
      }
    }
    if (pos < 0) {
      this.selectedGroup = covering[0];
    } else if (pos + 1 < covering.length) {
      this.selectedGroup = covering[pos + 1];
    } else {
      this.selectedGroup = -1;
    }
    this.updateSelectionText();
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }

  private valueColor(kind: KarnaughValueKind): string {
    if (kind === KarnaughValueKind.ONE) {
      return this.lightMode ? '#16a34a' : '#4ade80';
    }
    if (kind === KarnaughValueKind.ZERO) {
      return this.lightMode ? '#475569' : '#94a3b8';
    }
    if (kind === KarnaughValueKind.UNKNOWN) {
      return this.lightMode ? '#2563eb' : '#60a5fa';
    }
    if (kind === KarnaughValueKind.ERROR) {
      return this.lightMode ? '#dc2626' : '#f87171';
    }
    return this.palette().text;
  }

  private static groupColor(index: number): string {
    return GROUP_COLORS[index % GROUP_COLORS.length];
  }

  private cellBackground(cell: KarnaughCell): string {
    const groups: number[] = this.cellGroupsAt(cell);
    if (groups.length > 0) {
      const selected: number = this.selectedGroup;
      if (selected >= 0) {
        if (this.cellInGroup(cell, selected)) {
          return this.lightMode ?
            LIGHT_GROUP_SELECTED_TINTS[selected % LIGHT_GROUP_SELECTED_TINTS.length] :
            GROUP_SELECTED_TINTS[selected % GROUP_SELECTED_TINTS.length];
        }
        return this.lightMode ? LIGHT_GROUP_TINTS[groups[0] % LIGHT_GROUP_TINTS.length] :
          GROUP_TINTS[groups[0] % GROUP_TINTS.length];
      }
      return this.lightMode ? LIGHT_GROUP_TINTS[groups[0] % LIGHT_GROUP_TINTS.length] :
        GROUP_TINTS[groups[0] % GROUP_TINTS.length];
    }
    return cell.kind === KarnaughValueKind.ONE ?
      (this.lightMode ? '#dcfce7' : '#10281c') :
      (cell.row % 2 === 0 ? this.palette().panel : this.palette().bg);
  }

  private cellBorderColor(cell: KarnaughCell): string {
    const groups: number[] = this.cellGroupsAt(cell);
    if (groups.length === 0) {
      return this.palette().border;
    }
    if (this.selectedGroup >= 0 && this.cellInGroup(cell, this.selectedGroup)) {
      return KarnaughMapPanel.groupColor(this.selectedGroup);
    }
    return KarnaughMapPanel.groupColor(groups[0]);
  }

  private cellBorderWidth(cell: KarnaughCell): number {
    if (this.selectedGroup >= 0 && this.cellInGroup(cell, this.selectedGroup)) {
      return 2;
    }
    return 1;
  }

  private axisSummary(map: KarnaughMap): string {
    const rowLabel: string = map.rowAxis.variables.length > 0 ?
      map.rowAxis.variables.join(', ') : this.t('（无）', '(none)');
    const colLabel: string = map.colAxis.variables.length > 0 ?
      map.colAxis.variables.join(', ') : this.t('（无）', '(none)');
    return this.t('行变量：', 'Row variables: ') + rowLabel + ' (Gray ' + map.rowAxis.codes.join(' → ') +
      this.t(') · 列变量：', ') · Column variables: ') + colLabel + ' (Gray ' + map.colAxis.codes.join(' → ') + ')';
  }

  private cornerLabel(map: KarnaughMap): string {
    if (map.rowAxis.variables.length === 0) {
      return map.colAxis.label();
    }
    if (map.colAxis.variables.length === 0) {
      return map.rowAxis.label();
    }
    return map.rowAxis.label() + ' ＼ ' + map.colAxis.label();
  }

  @Builder
  headerCell(text: string, width: number) {
    Text(text)
      .width(width)
      .height(HEADER_HEIGHT)
      .fontSize(12)
      .fontWeight(600)
      .fontColor(this.palette().label)
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Clip })
  }

  @Builder
  valueCell(cell: KarnaughCell) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        Text(cell.valueText)
          .fontSize(16)
          .fontWeight(700)
          .fontColor(this.valueColor(cell.kind))
          .maxLines(1)
        Text(cell.assignment)
          .fontSize(8)
          .fontColor(this.palette().muted)
          .maxLines(1)
          .margin({ top: 1 })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)

      if (this.cellBadge(cell).length > 0) {
        Text(this.cellBadge(cell))
          .fontSize(8)
          .fontWeight(700)
          .fontColor(KarnaughMapPanel.groupColor(this.cellGroupsAt(cell)[0]))
          .margin({ top: 2, right: 3 })
          .maxLines(1)
      }
    }
    .width(CELL_WIDTH)
    .height(CELL_HEIGHT)
    .backgroundColor(this.cellBackground(cell))
    .border({ width: this.cellBorderWidth(cell), color: this.cellBorderColor(cell) })
    .onClick(() => {
      this.onCellClick(cell);
    })
  }

  @Builder
  mapView(map: KarnaughMap) {
    Column() {
      Text(this.t('选择输出列', 'Select output column'))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 4 })
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.outputNames, (name: string, index: number) => {
            Text(name)
              .fontSize(12)
              .fontWeight(index === this.selectedOutput ? 700 : 400)
              .fontColor(index === this.selectedOutput ? this.palette().onAccent : this.palette().label)
              .backgroundColor(index === this.selectedOutput ? this.palette().accent : this.palette().card)
              .border({ width: 1, color: this.palette().border })
              .borderRadius(8)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .onClick(() => {
                this.selectOutput(index);
              })
          }, (name: string, index: number) => index + ':' + name)
        }
        .padding({ left: 16, right: 16 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .width('100%')

      Text(this.axisSummary(map))
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 4 })

      Text(this.t('SOP: ', 'SOP: ') + (this.expressionText.length > 0 ? this.expressionText : '0') +
        (this.groupingNote.length > 0 ? '  ' + this.groupingNote : ''))
        .fontSize(12)
        .fontWeight(600)
        .fontColor(this.palette().accent)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 4 })

      if (this.groupTerms.length > 0) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.groupTerms, (term: string, index: number) => {
              Row({ space: 4 }) {
                Text(String(index + 1))
                  .fontSize(10)
                  .fontWeight(700)
                  .fontColor(this.palette().onAccent)
                  .backgroundColor(KarnaughMapPanel.groupColor(index))
                  .borderRadius(5)
                  .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                Text(term)
                  .fontSize(12)
                  .fontColor(this.selectedGroup === index ? this.palette().text : this.palette().label)
                  .maxLines(1)
              }
              .backgroundColor(this.selectedGroup === index ?
                (this.lightMode ? LIGHT_GROUP_SELECTED_TINTS[index % LIGHT_GROUP_SELECTED_TINTS.length] :
                  GROUP_SELECTED_TINTS[index % GROUP_SELECTED_TINTS.length]) : this.palette().card)
              .border({
                width: this.selectedGroup === index ? 2 : 1,
                color: KarnaughMapPanel.groupColor(index)
              })
              .borderRadius(8)
              .padding({ left: 8, right: 10, top: 5, bottom: 5 })
              .onClick(() => {
                this.toggleGroup(index);
              })
            }, (term: string, index: number) =>
              index + ':' + term + ':' + this.selectedGroup)
          }
          .padding({ left: 16, right: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Auto)
        .width('100%')
      }

      Text(this.selectionText)
        .fontSize(11)
        .fontColor(this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 6 })

      Scroll() {
        Column() {
          Row() {
            this.headerCell(this.cornerLabel(map), HEADER_WIDTH)
            ForEach(map.colAxis.codes, (code: string, index: number) => {
              this.headerCell(code, CELL_WIDTH)
            }, (code: string, index: number) => 'c' + index + ':' + code)
          }
          .backgroundColor(this.palette().controlBg)

          Scroll() {
            Column() {
              ForEach(map.rows, (rowCells: KarnaughCell[], rowIndex: number) => {
                Row() {
                  this.headerCell(rowIndex < map.rowAxis.codes.length ?
                    map.rowAxis.codes[rowIndex] : '', HEADER_WIDTH)
                  ForEach(rowCells, (cell: KarnaughCell) => {
                    this.valueCell(cell)
                  }, (cell: KarnaughCell) => 'c' + cell.row + ':' + cell.col + ':' +
                    cell.valueText + ':' + this.cellBadge(cell) + ':' + this.selectedGroup)
                }
              }, (rowCells: KarnaughCell[], rowIndex: number) =>
                'r' + map.outputIndex + ':' + rowIndex)
            }
            .width(HEADER_WIDTH + map.colAxis.codes.length * CELL_WIDTH + 2)
          }
          .layoutWeight(1)
          .scrollable(ScrollDirection.Vertical)
          .scrollBar(BarState.Auto)
        }
        .width(HEADER_WIDTH + map.colAxis.codes.length * CELL_WIDTH + 2)
        .height('100%')
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .layoutWeight(1)
      .width('100%')

      Text(this.t('单元格为所选输出列的值（0 / 1 / X / E），右上角编号为覆盖该格的组；点击单元格或组标签切换选中组',
        'Cells show the selected output column value (0 / 1 / X / E); the top-right number is the covering group; click a cell or group chip to switch the selected group'))
        .fontSize(10)
        .fontColor(this.palette().muted)
        .width('100%')
        .padding({ left: 16, right: 16, top: 6, bottom: 10 })
    }
    .layoutWeight(1)
    .width('100%')
  }

  build() {
    Column() {
      Row() {
        Column() {
          Text(this.t('Karnaugh 图', 'Karnaugh map'))
            .fontSize(17)
            .fontWeight(700)
            .fontColor(this.palette().text)
          Text(this.summary.length > 0 ? this.summary :
            this.t('最多支持 ', 'Supports up to ') + MAX_KARNAUGH_VARIABLES + this.t(' 个变量', ' variables'))
            .fontSize(11)
            .fontColor(this.palette().muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.t('返回表格', 'Back to table'))
          .fontSize(13)
          .fontColor(this.palette().label)
          .backgroundColor(this.palette().card)
          .borderRadius(9)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .onClick(() => {
            this.backToTable();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      if (this.notice.length > 0) {
        Column() {
          Text(this.t('无法显示 Karnaugh 图', 'Unable to display Karnaugh map'))
            .fontSize(16)
            .fontWeight(600)
            .fontColor('#fbbf24')
            .margin({ bottom: 8 })
          Text(this.notice)
            .fontSize(13)
            .fontColor(this.palette().label)
            .lineHeight(20)
            .textAlign(TextAlign.Center)
          Text(this.t('返回真值表', 'Back to truth table'))
            .fontSize(13)
            .fontColor(this.palette().label)
            .backgroundColor(this.palette().card)
            .border({ width: 1, color: this.palette().border })
            .borderRadius(9)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .margin({ top: 14 })
            .onClick(() => {
              this.backToTable();
            })
        }
        .justifyContent(FlexAlign.Center)
        .padding(24)
        .margin(16)
        .backgroundColor(this.palette().card)
        .border({ width: 1, color: this.palette().border })
        .borderRadius(12)
        .layoutWeight(1)
        .width('92%')
      } else if (this.hasMap && this.currentMap !== null) {
        this.mapView(this.currentMap)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().bg)
  }
}
