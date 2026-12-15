import type { PreferencePalette } from './PreferenceApplier';
import {
  isEnglishLanguage,
  paletteFor,
  pickLocalized,
  resolveLightMode
} from './PreferenceApplier';
import { PreferencesStore } from '../store/PreferencesStore';
/**
 * Logisim Mobile - embeddable test vector panel.
 *
 * Loads a UTF-8 test vector text file through the system document picker,
 * parses it with TestVectorModel, validates column-to-pin bindings and executes
 * rows through TestVectorRunner (ExpandedProjectMapper + Simulator /
 * TimedSimulation). Rows update incrementally so Stop/Reset stay responsive.
 */

import { common } from '@kit.AbilityKit';
import { CircProject } from '../core/CircProject';
import {
  TestVectorMismatch,
  TestVectorCellReport,
  TestVectorRowReport,
  TestVectorRowStatus,
  TestVectorRunner,
  TestVectorSummary
} from '../core/TestVectorEvaluator';
import {
  parseTestVector,
  TestVector
} from '../core/TestVectorModel';
import { TestVectorPickResult, pickTestVectorFile } from './TestVectorPicker';

const BACKGROUND_COLOR: string = '#0b1220';
const PANEL_COLOR: string = '#111c2e';
const BORDER_COLOR: string = '#23334d';
const ROWS_PER_TICK: number = 30;

@Component
struct TestVectorButton {
  label: string = '';
  active: boolean = true;
  highlighted: boolean = false;
  disabledColor: string = '#4b5b73';
  textColor: string = '#cbd5e1';
  highlightBg: string = '#7dd3fc';
  highlightText: string = '#0b1220';
  buttonBg: string = PANEL_COLOR;
  onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(13)
      .fontWeight(this.highlighted ? 700 : 400)
      .fontColor(!this.active ? this.disabledColor : (this.highlighted ? this.highlightText : this.textColor))
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .width('100%')
      .padding({ top: 9, bottom: 9 })
      .backgroundColor(this.highlighted && this.active ? this.highlightBg : this.buttonBg)
      .borderRadius(9)
      .onClick(() => {
        if (this.active) {
          this.onTap();
        }
      })
  }
}

@Component
export struct TestVectorPanel {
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

  @State status: string = 'Test vector file not loaded yet';
  @State loaded: boolean = false;
  @State fileName: string = '';
  @State running: boolean = false;
  @State summaryText: string = '';
  @State errorMessage: string = '';
  @State reports: TestVectorRowReport[] = [];

  private runner: TestVectorRunner | null = null;
  private runGeneration: number = 0;

  aboutToDisappear(): void {
    this.cancelRun();
  }

  /** Picks and loads one test vector text file. */
  async loadFile(): Promise<void> {
    this.cancelRun();
    this.runner = null;
    this.loaded = false;
    this.reports = [];
    this.errorMessage = '';
    this.summaryText = '';

    let context: common.UIAbilityContext;
    try {
      context = getContext(this) as common.UIAbilityContext;
    } catch (err) {
      this.errorMessage = this.t('无法获取应用上下文', 'Unable to obtain app context');
      this.status = this.t('加载失败', 'Load failed');
      return;
    }

    let picked: TestVectorPickResult | null = null;
    try {
      picked = await pickTestVectorFile(context);
    } catch (err) {
      this.errorMessage = this.describe(err);
      this.status = this.t('加载失败', 'Load failed');
      return;
    }
    if (picked === null) {
      this.status = this.t('已取消选择测试向量文件', 'Test vector file selection cancelled');
      return;
    }

    this.fileName = TestVectorPanel.fileNameOf(picked.uri);
    try {
      const vector: TestVector = parseTestVector(picked.text);
      if (this.project === null) {
        throw new Error(this.t('没有可用于测试的电路工程', 'No circuit project available for testing'));
      }
      const runner: TestVectorRunner =
        new TestVectorRunner(this.project, this.circuitName, vector);
      this.runner = runner;
      this.reports = runner.getReports();
      this.loaded = true;
      this.summaryText = this.t('共 ', '') + vector.rows.length + this.t(' 行 · ', ' rows · ') +
        vector.columns.length + this.t(' 列', ' columns');
      this.status = this.t('已加载 ', 'Loaded ') + this.fileName + this.t('，点击“运行”开始', '; tap "Run" to start');
    } catch (err) {
      this.loaded = false;
      this.runner = null;
      this.reports = [];
      this.errorMessage = this.describe(err);
      this.status = this.t('测试向量无效', 'Invalid test vector');
    }
  }

  /** Starts or restarts executing all rows. */
  startRun(): void {
    const runner: TestVectorRunner | null = this.runner;
    if (runner === null || !this.loaded) {
      this.status = this.t('请先加载测试向量文件', 'Load a test vector file first');
      return;
    }
    this.runGeneration += 1;
    const generation: number = this.runGeneration;
    runner.reset();
    this.reports = runner.getReports();
    this.errorMessage = '';
    this.running = true;
    this.status = this.t('运行中…', 'Running…');
    this.summaryText = this.formatSummary(runner.summary());
    setTimeout((): void => {
      this.runChunk(generation);
    }, 0);
  }

  private runChunk(generation: number): void {
    if (generation !== this.runGeneration) {
      return;
    }
    const runner: TestVectorRunner | null = this.runner;
    if (runner === null || !this.running) {
      return;
    }
    let processed: number = 0;
    while (processed < ROWS_PER_TICK && !runner.isDone() && !runner.isStopped()) {
      runner.runNext();
      processed += 1;
    }
    const summary: TestVectorSummary = runner.summary();
    this.reports = runner.getReports();
    this.summaryText = this.formatSummary(summary);

    if (runner.isDone()) {
      this.running = false;
      if (summary.fail === 0 && summary.error === 0) {
        this.status = this.t('全部通过 (', 'All passed (') + summary.pass + '/' + summary.total + ')';
      } else {
        this.status = this.t('完成：通过 ', 'Done: passed ') + summary.pass + this.t('，失败 ', ', failed ') + summary.fail +
          this.t('，错误 ', ', errors ') + summary.error;
      }
      return;
    }
    if (runner.isStopped()) {
      this.running = false;
      this.status = this.t('已停止：已完成 ', 'Stopped: completed ') + (summary.total - summary.pending) +
        '/' + summary.total + this.t(' 行', ' rows');
      return;
    }
    setTimeout((): void => {
      this.runChunk(generation);
    }, 0);
  }

  /** Stops the current run, keeping finished row reports. */
  stopRun(): void {
    const runner: TestVectorRunner | null = this.runner;
    if (runner === null || !this.running) {
      return;
    }
    this.runGeneration += 1;
    runner.requestStop();
    this.running = false;
    const summary: TestVectorSummary = runner.summary();
    this.reports = runner.getReports();
    this.summaryText = this.formatSummary(summary);
    this.status = '已停止：已完成 ' + (summary.total - summary.pending) +
      '/' + summary.total + ' 行';
  }

  /** Clears all reports and discards live simulation state. */
  resetRun(): void {
    const runner: TestVectorRunner | null = this.runner;
    if (runner === null) {
      return;
    }
    this.runGeneration += 1;
    this.running = false;
    runner.reset();
    this.reports = runner.getReports();
    this.summaryText = this.formatSummary(runner.summary());
    this.status = this.t('已重置，点击“运行”重新开始', 'Reset; tap "Run" to start again');
  }

  private cancelRun(): void {
    this.runGeneration += 1;
    this.running = false;
    if (this.runner !== null) {
      this.runner.requestStop();
    }
  }

  private formatSummary(summary: TestVectorSummary): string {
    return this.t('共 ', '') + summary.total + this.t(' 行 · 通过 ', ' rows · pass ') + summary.pass +
      this.t(' · 失败 ', ' · fail ') + summary.fail + this.t(' · 错误 ', ' · error ') + summary.error +
      this.t(' · 待运行 ', ' · pending ') + summary.pending;
  }

  private static fileNameOf(uri: string): string {
    const slash: number = uri.lastIndexOf('/');
    const raw: string = slash >= 0 ? uri.substring(slash + 1) : uri;
    return raw.length > 0 ? raw : 'test-vector.txt';
  }

  private describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }

  private rowStatusLabel(status: TestVectorRowStatus): string {
    if (status === TestVectorRowStatus.Pass) {
      return this.t('通过', 'Pass');
    }
    if (status === TestVectorRowStatus.Fail) {
      return this.t('失败', 'Fail');
    }
    if (status === TestVectorRowStatus.Error) {
      return this.t('错误', 'Error');
    }
    return this.t('待运行', 'Pending');
  }

  private statusColor(status: TestVectorRowStatus): string {
    if (status === TestVectorRowStatus.Pass) {
      return '#4ade80';
    }
    if (status === TestVectorRowStatus.Fail) {
      return '#f87171';
    }
    if (status === TestVectorRowStatus.Error) {
      return '#fbbf24';
    }
    return '#7c8ba1';
  }

  private statusBackground(status: TestVectorRowStatus): string {
    const light: boolean = this.palette().light;
    if (status === TestVectorRowStatus.Pass) {
      return light ? '#dcfce7' : '#12301f';
    }
    if (status === TestVectorRowStatus.Fail) {
      return light ? '#fee2e2' : '#3a1c20';
    }
    if (status === TestVectorRowStatus.Error) {
      return light ? '#fef3c7' : '#3a2f14';
    }
    return this.palette().controlBg;
  }

  private cellColor(cell: TestVectorCellReport): string {
    if (cell.compared) {
      return cell.pass ? '#4ade80' : '#f87171';
    }
    return '#94a3b8';
  }

  @Builder
  rowCard(report: TestVectorRowReport) {
    Column() {
      Row() {
        Text(this.t('行 ', 'Row ') + report.lineNumber)
          .fontSize(11)
          .fontColor(this.palette().muted)
        if (report.set > 0) {
          Text('<set> ' + report.set)
            .fontSize(10)
            .fontColor(this.palette().muted)
            .backgroundColor(this.palette().controlBg)
            .borderRadius(5)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .margin({ left: 6 })
        }
        if (report.seq > 0) {
          Text('<seq> ' + report.seq)
            .fontSize(10)
            .fontColor(this.palette().muted)
            .backgroundColor(this.palette().controlBg)
            .borderRadius(5)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .margin({ left: 4 })
        }
        Text('')
          .layoutWeight(1)
        Text(this.rowStatusLabel(report.status))
          .fontSize(11)
          .fontWeight(600)
          .fontColor(this.statusColor(report.status))
          .backgroundColor(this.statusBackground(report.status))
          .borderRadius(6)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      }
      .width('100%')

      Scroll() {
        Row({ space: 6 }) {
          ForEach(report.cells, (cell: TestVectorCellReport, index: number) => {
            Column() {
              Text(cell.columnName)
                .fontSize(10)
                .fontColor(this.palette().muted)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(cell.expected)
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.palette().text)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: 2 })
              if (cell.compared) {
                Text(cell.actual)
                  .fontSize(11)
                  .fontColor(this.cellColor(cell))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 1 })
              } else if (report.status !== TestVectorRowStatus.Pending &&
                cell.actual.length > 0) {
                Text(cell.actual)
                  .fontSize(11)
                  .fontColor(this.palette().placeholder)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 1 })
              }
            }
            .width(78)
            .padding({ left: 4, right: 4, top: 5, bottom: 5 })
            .backgroundColor(this.palette().inputBg)
            .borderRadius(6)
          }, (cell: TestVectorCellReport, index: number) =>
            index + ':' + cell.columnName + ':' + cell.expected + ':' +
              cell.actual + ':' + cell.pass)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .margin({ top: 8 })

      ForEach(report.mismatches, (mismatch: TestVectorMismatch, index: number) => {
        Text('· ' + mismatch.columnName + ': ' + mismatch.reason)
          .fontSize(11)
          .fontColor('#fca5a5')
          .width('100%')
          .wordBreak(WordBreak.BREAK_ALL)
          .margin({ top: 5 })
      }, (mismatch: TestVectorMismatch, index: number) => index + ':' +
        mismatch.columnName + ':' + mismatch.actual)

      if (report.errorMessage.length > 0) {
        Text(report.errorMessage)
          .fontSize(11)
          .fontColor('#fbbf24')
          .width('100%')
          .wordBreak(WordBreak.BREAK_ALL)
          .margin({ top: 5 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(this.palette().card)
    .border({
      width: 1,
      color: report.status === TestVectorRowStatus.Fail ? '#7f1d1d' :
        (report.status === TestVectorRowStatus.Error ? '#78350f' : this.palette().border)
    })
    .borderRadius(10)
    .margin({ bottom: 8 })
  }


  aboutToAppear(): void {
    this.refreshPreferences();
  }

  build() {
    Column() {
      Row() {
        Column() {
          Text(this.circuitName.length > 0 ?
            this.t('测试向量 · ', 'Test Vector · ') + this.circuitName : this.t('测试向量', 'Test Vector'))
            .fontSize(17)
            .fontWeight(700)
            .fontColor('#e2e8f0')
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

      if (!this.loaded) {
        Column() {
          Text(this.t('加载测试向量文本', 'Load test vector text'))
            .fontSize(16)
            .fontWeight(600)
            .fontColor(this.palette().text)
          Text(this.t('首行为表头，例如 A B S C 或 A[4] B[4] Y[4]，可包含 <set> 和 <seq> 列；# 为注释。数据支持 0/1/X/Z、<DC>、<FLOAT> 以及 0x/0o/0b/十进制。',
            'First row is the header, e.g. A B S C or A[4] B[4] Y[4]; may include <set> and <seq> columns; # starts a comment. Data supports 0/1/X/Z, <DC>, <FLOAT>, and 0x/0o/0b/decimal.'))
            .fontSize(12)
            .fontColor(this.palette().muted)
            .lineHeight(19)
            .textAlign(TextAlign.Center)
            .margin({ top: 8 })
          if (this.errorMessage.length > 0) {
            Text(this.errorMessage)
              .fontSize(12)
              .fontColor('#fca5a5')
              .lineHeight(19)
              .textAlign(TextAlign.Center)
              .wordBreak(WordBreak.BREAK_ALL)
              .backgroundColor('#3a1c20')
              .borderRadius(8)
              .padding(10)
              .margin({ top: 12 })
              .width('100%')
          }
          Column() {
            TestVectorButton({
              label: this.t('选择测试向量文件', 'Choose test vector file'),
              active: !this.running,
              highlighted: true,
              disabledColor: this.palette().placeholder,
              textColor: this.palette().label,
              highlightBg: this.palette().accent,
              highlightText: this.palette().onAccent,
              buttonBg: this.palette().panel,
              onTap: (): void => {
                this.loadFile();
              }
            })
          }
          .width('100%')
          .margin({ top: 14 })
        }
        .justifyContent(FlexAlign.Center)
        .padding(20)
        .margin(16)
        .backgroundColor(this.palette().card)
        .border({ width: 1, color: this.palette().border })
        .borderRadius(12)
        .layoutWeight(1)
        .width('92%')
      } else {
        Column() {
          Text(this.fileName + ' · ' + this.summaryText)
            .fontSize(11)
            .fontColor(this.palette().muted)
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 6 })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Scroll() {
            Column() {
              if (this.reports.length === 0) {
                Text(this.t('文件没有数据行', 'File has no data rows'))
                  .fontSize(13)
                  .fontColor(this.palette().muted)
                  .margin({ top: 30 })
              }
              ForEach(this.reports, (report: TestVectorRowReport) => {
                this.rowCard(report)
              }, (report: TestVectorRowReport) => report.rowIndex + ':' +
                report.status + ':' + report.mismatches.length + ':' +
                report.errorMessage)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 4, bottom: 8 })
          }
          .layoutWeight(1)
          .width('100%')
          .scrollable(ScrollDirection.Vertical)
          .scrollBar(BarState.Auto)
        }
        .layoutWeight(1)
        .width('100%')
      }

      Row({ space: 8 }) {
        Column() {
          TestVectorButton({
            label: this.t('运行', 'Run'),
            disabledColor: this.palette().placeholder,
            textColor: this.palette().label,
            highlightBg: this.palette().accent,
            highlightText: this.palette().onAccent,
            buttonBg: this.palette().panel,
            active: this.loaded && !this.running,
            highlighted: true,
            onTap: (): void => {
              this.startRun();
            }
          })
        }
        .layoutWeight(1)

        Column() {
          TestVectorButton({
            label: this.t('停止', 'Stop'),
            disabledColor: this.palette().placeholder,
            textColor: this.palette().label,
            highlightBg: this.palette().accent,
            highlightText: this.palette().onAccent,
            buttonBg: this.palette().panel,
            active: this.loaded && this.running,
            highlighted: false,
            onTap: (): void => {
              this.stopRun();
            }
          })
        }
        .layoutWeight(1)

        Column() {
          TestVectorButton({
            label: this.t('重置', 'Reset'),
            disabledColor: this.palette().placeholder,
            textColor: this.palette().label,
            highlightBg: this.palette().accent,
            highlightText: this.palette().onAccent,
            buttonBg: this.palette().panel,
            active: this.loaded,
            highlighted: false,
            onTap: (): void => {
              this.resetRun();
            }
          })
        }
        .layoutWeight(1)

        Column() {
          TestVectorButton({
            label: this.t('加载文件', 'Load file'),
            disabledColor: this.palette().placeholder,
            textColor: this.palette().label,
            highlightBg: this.palette().accent,
            highlightText: this.palette().onAccent,
            buttonBg: this.palette().panel,
            active: !this.running,
            highlighted: false,
            onTap: (): void => {
              this.loadFile();
            }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().bg)
  }
}
