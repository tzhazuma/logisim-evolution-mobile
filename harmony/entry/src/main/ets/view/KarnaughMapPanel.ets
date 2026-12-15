import { TruthTable } from '../core/TruthTable';
import {
  KarnaughCell,
  KarnaughMap,
  KarnaughValueKind,
  MAX_KARNAUGH_VARIABLES
} from '../core/KarnaughMap';

const BACKGROUND_COLOR: string = '#0b1220';
const PANEL_COLOR: string = '#111c2e';
const BORDER_COLOR: string = '#23334d';
const CELL_WIDTH: number = 76;
const CELL_HEIGHT: number = 50;
const HEADER_WIDTH: number = 96;
const HEADER_HEIGHT: number = 36;

/**
 * Embeddable Karnaugh-map panel. Renders one selected output column of a
 * TruthTable on a Gray-code grid with native ArkUI components; the grid and
 * output selector scroll independently so wide or tall maps stay usable.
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
  private currentMap: KarnaughMap | null = null;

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
    this.hasMap = false;
    this.notice = '';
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
    } catch (err) {
      this.notice = KarnaughMapPanel.describe(err);
    }
  }

  private selectOutput(index: number): void {
    this.rebuild(index);
  }

  /** Switches the panel back to the truth-table view. */
  backToTable(): void {
    this.onBackToTable();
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
    .width(CELL_WIDTH)
    .height(CELL_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(cell.kind === KarnaughValueKind.ONE ? '#10281c' :
      cell.row % 2 === 0 ? '#0e1728' : '#0b1220')
    .border({ width: 1, color: BORDER_COLOR })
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
        .padding({ left: 16, right: 16, top: 8, bottom: 6 })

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
                  }, (cell: KarnaughCell) => cell.row + ':' + cell.col + ':' + cell.assignment)
                }
              }, (rowCells: KarnaughCell[], rowIndex: number) => 'r' + rowIndex)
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

      Text('单元格为所选输出列在该输入组合下的值（0 / 1 / X / E），下方小字为对应输入组合（按真值表输入顺序）')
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
