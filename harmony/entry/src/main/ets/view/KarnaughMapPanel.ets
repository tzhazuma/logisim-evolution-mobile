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

const BACKGROUND_COLOR: string = '#0b1220';
const PANEL_COLOR: string = '#111c2e';
const BORDER_COLOR: string = '#23334d';
const CELL_WIDTH: number = 76;
const CELL_HEIGHT: number = 50;
const HEADER_WIDTH: number = 96;
const HEADER_HEIGHT: number = 36;

const GROUP_COLORS: string[] = [
  '#38bdf8', '#4ade80', '#fbbf24', '#f472b6',
  '#a78bfa', '#fb923c', '#2dd4bf', '#f87171'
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

  @State outputNames: string[] = [];
  @State selectedOutput: number = 0;
  @State hasMap: boolean = false;
  @State summary: string = '最多支持 ' + MAX_KARNAUGH_VARIABLES + ' 个变量';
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
    this.collectOutputs();
    this.rebuild(0);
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
      this.notice = '没有可用的真值表数据，无法生成 Karnaugh 图。';
      return;
    }
    try {
      const built: KarnaughMap = new KarnaughMap(table, outputIndex);
      this.currentMap = built;
      this.hasMap = true;
      this.summary = '输出 ' + built.outputName + ' · ' + built.variableCount + ' 变量 · ' +
        built.rowAxis.codes.length + ' 行 × ' + built.colAxis.codes.length + ' 列';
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
      this.groupingNote = grouping.hasDontCares ? '（X 按无关项参与合并）' :
        (grouping.groups.length === 0 ? '（无包含 1 的组）' : '');
      this.updateSelectionText();
    } catch (err) {
      this.groupingNote = '分组不可用：' + KarnaughMapPanel.describe(err);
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
      this.selectionText = '没有可选的素蕴含项组';
      return;
    }
    const index: number = this.selectedGroup;
    if (index < 0 || index >= grouping.groups.length) {
      this.selectionText = '点击组标签或单元格选择/取消组';
      return;
    }
    const group: KarnaughGroup = grouping.groups[index];
    this.selectionText = '选中组 ' + (index + 1) + ': ' + group.term +
      '（' + group.cellCount() + ' 格）';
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

  private static valueColor(kind: KarnaughValueKind): string {
    if (kind === KarnaughValueKind.ONE) {
      return '#4ade80';
    }
    if (kind === KarnaughValueKind.ZERO) {
      return '#94a3b8';
    }
    if (kind === KarnaughValueKind.UNKNOWN) {
      return '#60a5fa';
    }
    if (kind === KarnaughValueKind.ERROR) {
      return '#f87171';
    }
    return '#e2e8f0';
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
          return GROUP_SELECTED_TINTS[selected % GROUP_SELECTED_TINTS.length];
        }
        return GROUP_TINTS[groups[0] % GROUP_TINTS.length];
      }
      return GROUP_TINTS[groups[0] % GROUP_TINTS.length];
    }
    return cell.kind === KarnaughValueKind.ONE ? '#10281c' :
      cell.row % 2 === 0 ? '#0e1728' : '#0b1220';
  }

  private cellBorderColor(cell: KarnaughCell): string {
    const groups: number[] = this.cellGroupsAt(cell);
    if (groups.length === 0) {
      return BORDER_COLOR;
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
      map.rowAxis.variables.join(', ') : '（无）';
    const colLabel: string = map.colAxis.variables.length > 0 ?
      map.colAxis.variables.join(', ') : '（无）';
    return '行变量：' + rowLabel + '（Gray ' + map.rowAxis.codes.join(' → ') +
      '） · 列变量：' + colLabel + '（Gray ' + map.colAxis.codes.join(' → ') + '）';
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
      .fontColor('#cbd5e1')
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
          .fontColor(KarnaughMapPanel.valueColor(cell.kind))
          .maxLines(1)
        Text(cell.assignment)
          .fontSize(8)
          .fontColor('#64748b')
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
      Text('选择输出列')
        .fontSize(11)
        .fontColor('#7c8ba1')
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 4 })
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.outputNames, (name: string, index: number) => {
            Text(name)
              .fontSize(12)
              .fontWeight(index === this.selectedOutput ? 700 : 400)
              .fontColor(index === this.selectedOutput ? '#0b1220' : '#cbd5e1')
              .backgroundColor(index === this.selectedOutput ? '#7dd3fc' : PANEL_COLOR)
              .border({ width: 1, color: BORDER_COLOR })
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
        .fontColor('#94a3b8')
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 4 })

      Text('SOP: ' + (this.expressionText.length > 0 ? this.expressionText : '0') +
        (this.groupingNote.length > 0 ? '  ' + this.groupingNote : ''))
        .fontSize(12)
        .fontWeight(600)
        .fontColor('#7dd3fc')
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
                  .fontColor('#0b1220')
                  .backgroundColor(KarnaughMapPanel.groupColor(index))
                  .borderRadius(5)
                  .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                Text(term)
                  .fontSize(12)
                  .fontColor(this.selectedGroup === index ? '#e2e8f0' : '#cbd5e1')
                  .maxLines(1)
              }
              .backgroundColor(this.selectedGroup === index ?
                GROUP_SELECTED_TINTS[index % GROUP_SELECTED_TINTS.length] : PANEL_COLOR)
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
        .fontColor('#94a3b8')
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
          .backgroundColor('#16233a')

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

      Text('单元格为所选输出列的值（0 / 1 / X / E），右上角编号为覆盖该格的组；点击单元格或组标签切换选中组')
        .fontSize(10)
        .fontColor('#7c8ba1')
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
          Text('Karnaugh 图')
            .fontSize(17)
            .fontWeight(700)
            .fontColor('#e2e8f0')
          Text(this.summary)
            .fontSize(11)
            .fontColor('#8fa2ba')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('返回表格')
          .fontSize(13)
          .fontColor('#cbd5e1')
          .backgroundColor(PANEL_COLOR)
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
          Text('无法显示 Karnaugh 图')
            .fontSize(16)
            .fontWeight(600)
            .fontColor('#fbbf24')
            .margin({ bottom: 8 })
          Text(this.notice)
            .fontSize(13)
            .fontColor('#cbd5e1')
            .lineHeight(20)
            .textAlign(TextAlign.Center)
          Text('返回真值表')
            .fontSize(13)
            .fontColor('#cbd5e1')
            .backgroundColor(PANEL_COLOR)
            .border({ width: 1, color: BORDER_COLOR })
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
        .backgroundColor('#1a2333')
        .border({ width: 1, color: '#3b4a63' })
        .borderRadius(12)
        .layoutWeight(1)
        .width('92%')
      } else if (this.hasMap && this.currentMap !== null) {
        this.mapView(this.currentMap)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(BACKGROUND_COLOR)
  }
}
