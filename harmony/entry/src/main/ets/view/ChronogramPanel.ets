/**
 * Logisim Mobile - embeddable ArkUI Chronogram panel.
 *
 * Runs a mapped CircProject with TimedSimulation and records every Pin's
 * changing value into SignalTrace. Acquisition follows the upstream log
 * options: Step, Real-time and Clock modes, clock source/discipline, and
 * Coarse/Fine granularity with a validated per-signal history limit. All Pin
 * timelines are drawn on one Canvas; a collapsible signal panel handles
 * per-signal selection and independent label filtering, a draggable time
 * cursor reports each visible signal's held value at a tick, and CSV /
 * WaveDrom JSON exports write the visible signals through the system document
 * picker.
 */

import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CircFileError, CircFileErrorKind, CircFileStore } from '../core/CircFileStore';
import { CircProject } from '../core/CircProject';
import {
  CircuitMappingResult,
  MappedComponent,
  MappedPort,
  MappedWiringState,
  PinBinding
} from '../core/CircSimulationMapper';
import { mapExpandedProject } from '../core/ExpandedProjectMapper';
import {
  buildChronogramCsv,
  ChronogramCsvColumn,
  matchesFilter,
  normalizeFilter,
  rebuildTraceHistory,
  traceValueAtTick
} from '../core/ChronogramModel';
import {
  AcquisitionMode,
  ClockDiscipline,
  ClockSourceOption,
  ChronogramOptions,
  createDefaultOptions,
  DEFAULT_GATE_DELAY,
  DEFAULT_HISTORY_LIMIT,
  DEFAULT_TIME_SCALE,
  disciplineLabel,
  Granularity,
  granularityLabel,
  historyLimitLabel,
  MAX_GATE_DELAY,
  MAX_HISTORY_LIMIT,
  MAX_TIME_SCALE,
  MAX_UNLIMITED_SAMPLES,
  MIN_GATE_DELAY,
  MIN_HISTORY_LIMIT,
  MIN_TIME_SCALE,
  modeLabel,
  parseGranularity,
  parseHistoryLimit,
  parseMode,
  parsePositiveInt,
  RealTimeAccumulator,
  shouldCaptureClock,
  stepSubSteps,
  traceCapacityFor
} from '../core/ChronogramOptions';
import {
  buildWaveDromJson,
  WaveDromColumn,
  WaveDromExportOptions
} from '../core/ChronogramWaveDrom';
import { SimulationResult } from '../core/Simulator';
import { SignalTrace, TraceSample, TraceTimeRange } from '../core/SignalTrace';
import { TimedSimulation, TimedSnapshot } from '../core/TimedSimulation';
import { Value } from '../core/Value';

const BACKGROUND_COLOR: string = '#070d17';
const ROW_EVEN_COLOR: string = '#0b1422';
const ROW_ODD_COLOR: string = '#0d1829';
const GRID_COLOR: string = '#16233a';
const LABEL_COLOR: string = '#dbeafe';
const MUTED_COLOR: string = '#7c8ba1';
const ONE_COLOR: string = '#4ade80';
const ZERO_COLOR: string = '#94a3b8';
const UNKNOWN_COLOR: string = '#f59e0b';
const ERROR_COLOR: string = '#f87171';
const BUS_COLOR: string = '#38bdf8';
const CURSOR_COLOR: string = '#fbbf24';

const MAX_TICKS: number = 20000;
const TICK_INTERVAL_MS: number = 60;
const MIN_PX_PER_TICK: number = 4;
const MAX_PX_PER_TICK: number = 160;
const DEFAULT_PX_PER_TICK: number = 24;
const ZOOM_FACTOR: number = 1.25;
const LEFT_WIDTH: number = 116;
const TOP_HEIGHT: number = 26;
const RIGHT_PAD: number = 10;
const BOTTOM_PAD: number = 8;
const PICKER_CANCELLED_CODE: number = 13900042;

/** One Pin row: its display metadata and the SignalTrace key it records under. */
interface ChronogramRow {
  label: string;
  width: number;
  output: boolean;
  traceId: number;
  netId: number;
  lastText: string;
}

/** One row in the signal multi-select panel. */
class SignalPanelItem {
  readonly index: number;
  readonly label: string;
  readonly width: number;
  readonly output: boolean;
  readonly selected: boolean;

  constructor(index: number, label: string, width: number, output: boolean, selected: boolean) {
    this.index = index;
    this.label = label;
    this.width = width;
    this.output = output;
    this.selected = selected;
  }
}

/** One selectable clock source in the options panel. */
class ClockOptionItem {
  readonly id: string;
  readonly label: string;

  constructor(id: string, label: string) {
    this.id = id;
    this.label = label;
  }
}

/** One visible signal's value at the current time cursor. */
class CursorValueItem {
  readonly index: number;
  readonly label: string;
  readonly value: string;
  readonly width: number;

  constructor(index: number, label: string, value: string, width: number) {
    this.index = index;
    this.label = label;
    this.value = value;
    this.width = width;
  }
}

/**
 * Embeddable Chronogram view.
 *
 * Usage from a parent page:
 *   ChronogramPanel({
 *     project: project,
 *     circuitName: project.mainName,
 *     onBack: (): void => { ... }
 *   })
 */
@Component
export struct ChronogramPanel {
  project: CircProject = new CircProject();
  circuitName: string = '';
  onBack: () => void = () => {};

  @State status: string = '正在准备时序仿真…';
  @State running: boolean = false;
  @State latestTick: number = 0;
  @State sampleCount: number = 0;
  @State zoomText: string = DEFAULT_PX_PER_TICK + ' px/tick';
  @State pinCount: number = 0;
  @State cursorTick: number = -1;
  @State selectedCount: number = 0;
  @State visibleCount: number = 0;
  @State signalItems: SignalPanelItem[] = [];
  @State cursorItems: CursorValueItem[] = [];
  @State signalsExpanded: boolean = false;
  @State filterText: string = '';
  @State optionsExpanded: boolean = false;
  @State optionMode: string = 'step';
  @State optionGranularity: string = 'coarse';
  @State optionDiscipline: string = 'dual';
  @State optionClockId: string = '';
  @State optionClockLabel: string = '无可用时钟';
  @State optionTimeScaleText: string = String(DEFAULT_TIME_SCALE);
  @State optionGateDelayText: string = String(DEFAULT_GATE_DELAY);
  @State optionHistoryText: string = String(DEFAULT_HISTORY_LIMIT);
  @State optionError: string = '';
  @State historyLimitSummary: string = historyLimitLabel(DEFAULT_HISTORY_LIMIT);
  @State clockItems: ClockOptionItem[] = [];
  @State clockSourceCount: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private mapping: CircuitMappingResult | null = null;
  private timedSimulation: TimedSimulation | null = null;
  private trace: SignalTrace = new SignalTrace(traceCapacityFor(1, DEFAULT_HISTORY_LIMIT));
  private rows: ChronogramRow[] = [];
  private timerId: number = -1;
  private ready: boolean = false;
  private busyExport: boolean = false;
  private options: ChronogramOptions = createDefaultOptions();
  private clockOptions: ClockSourceOption[] = [];
  private realAccumulator: RealTimeAccumulator = new RealTimeAccumulator();
  private lastClockText: string = 'X';
  private lastRealTimeMs: number = 0;

  private pxPerTick: number = DEFAULT_PX_PER_TICK;
  private followLatest: boolean = true;
  private viewEndTick: number = 0;
  private touchActive: boolean = false;
  private cursorDragActive: boolean = false;
  private lastTouchX: number = 0;
  private selectedFlags: boolean[] = [];

  aboutToAppear(): void {
    this.loadProject(this.project, this.circuitName);
  }

  aboutToDisappear(): void {
    this.stopTimer();
    this.running = false;
  }

  /** Entry point for loading or replacing the circuit shown by this panel. */
  loadProject(project: CircProject, circuitName: string): void {
    this.stopTimer();
    this.running = false;
    this.rows = [];
    this.mapping = null;
    this.timedSimulation = null;
    this.trace = new SignalTrace(traceCapacityFor(1, this.options.historyLimit));
    this.clockOptions = [];
    this.clockItems = [];
    this.clockSourceCount = 0;
    this.optionClockId = '';
    this.optionClockLabel = '无可用时钟';
    this.lastClockText = 'X';
    this.realAccumulator.reset();
    this.latestTick = 0;
    this.sampleCount = 0;
    this.pinCount = 0;
    this.cursorTick = -1;
    this.selectedFlags = [];
    this.filterText = '';
    this.selectedCount = 0;
    this.visibleCount = 0;
    this.signalItems = [];
    this.cursorItems = [];
    this.followLatest = true;
    this.viewEndTick = 0;
    this.project = project;
    this.circuitName = circuitName;

    if (project === null || project === undefined) {
      this.status = '没有可用的电路工程';
      this.refreshViewState();
      this.redraw();
      return;
    }
    try {
      const mapping: CircuitMappingResult = mapExpandedProject(project, circuitName);
      const timed: TimedSimulation = new TimedSimulation(mapping);
      const rows: ChronogramRow[] = ChronogramPanel.buildRows(mapping);
      this.mapping = mapping;
      this.timedSimulation = timed;
      this.rows = rows;
      this.trace = new SignalTrace(traceCapacityFor(rows.length, this.options.historyLimit));
      this.pinCount = rows.length;
      this.syncClockSources(mapping);
      this.selectedFlags = [];
      for (let i: number = 0; i < rows.length; i++) {
        this.selectedFlags.push(true);
      }
      if (rows.length === 0) {
        this.status = '电路中没有 Pin，无法记录时序';
        this.refreshViewState();
        this.redraw();
        return;
      }
      const snapshot: TimedSnapshot = timed.resetTime();
      this.realAccumulator.reset();
      this.lastRealTimeMs = Date.now();
      this.lastClockText = this.currentClockText();
      this.recordSnapshot(snapshot, true);
      this.latestTick = snapshot.ticks;
      this.sampleCount = this.trace.size();
      this.status = '就绪：' + rows.length + ' 个 Pin · ' + modeLabel(this.options.mode) +
        ' / ' + granularityLabel(this.options.granularity) + ' · 历史 ' + this.historyLimitSummary;
      this.refreshViewState();
    } catch (err) {
      this.mapping = null;
      this.timedSimulation = null;
      this.rows = [];
      this.clockOptions = [];
      this.clockItems = [];
      this.clockSourceCount = 0;
      this.optionClockId = '';
      this.optionClockLabel = '无可用时钟';
      this.lastClockText = 'X';
      this.selectedFlags = [];
      this.filterText = '';
      this.cursorTick = -1;
      this.refreshViewState();
      this.status = '映射失败：' + ChronogramPanel.describe(err);
    }
    this.redraw();
  }

  /** Starts or pauses automatic ticking. */
  toggleRun(): void {
    if (this.running) {
      this.stopTimer();
      this.running = false;
      this.status = '已暂停 @ tick ' + this.latestTick;
      this.redraw();
      return;
    }
    if (this.timedSimulation === null) {
      this.status = '尚未加载电路';
      return;
    }
    if (this.rows.length === 0) {
      this.status = '电路中没有 Pin，无法记录时序';
      return;
    }
    if (this.options.mode === AcquisitionMode.Clock && this.options.clockSourceId.length === 0) {
      this.status = '时钟模式需要先在采集选项中选择时钟源';
      this.redraw();
      return;
    }
    if (!this.canAdvance()) {
      this.status = this.limitMessage();
      return;
    }
    this.followLatest = true;
    this.running = true;
    this.stopTimer();
    this.lastRealTimeMs = Date.now();
    this.realAccumulator.reset();
    this.status = '运行中 · ' + modeLabel(this.options.mode) + ' / ' +
      granularityLabel(this.options.granularity);
    this.timerId = setInterval((): void => {
      this.onTimerTick();
    }, TICK_INTERVAL_MS);
    this.redraw();
  }

  /** Advances one acquisition step in the current mode while paused. */
  singleStep(): void {
    if (this.running) {
      this.stopTimer();
      this.running = false;
    }
    if (this.timedSimulation === null) {
      this.status = '尚未加载电路';
      return;
    }
    if (this.rows.length === 0) {
      this.status = '电路中没有 Pin，无法记录时序';
      this.redraw();
      return;
    }
    if (this.options.mode === AcquisitionMode.Clock && this.options.clockSourceId.length === 0) {
      this.status = '时钟模式需要先在采集选项中选择时钟源';
      this.redraw();
      return;
    }
    if (!this.canAdvance()) {
      this.status = this.limitMessage();
      this.redraw();
      return;
    }
    if (this.stepOnce()) {
      this.status = modeLabel(this.options.mode) + ' / ' +
        granularityLabel(this.options.granularity) + ' @ tick ' + this.latestTick +
        ' · ' + this.latestTick + ' ms';
    }
    this.redraw();
  }

  /** Clears the recorded trace and resets clocks to time zero. */
  clearTrace(): void {
    this.stopTimer();
    this.running = false;
    if (this.timedSimulation === null) {
      this.status = '尚未加载电路';
      this.redraw();
      return;
    }
    try {
      this.trace = new SignalTrace(traceCapacityFor(this.rows.length, this.options.historyLimit));
      for (let i: number = 0; i < this.rows.length; i++) {
        this.rows[i].lastText = '';
      }
      const snapshot: TimedSnapshot = this.timedSimulation.resetTime();
      this.realAccumulator.reset();
      this.lastRealTimeMs = Date.now();
      this.lastClockText = this.currentClockText();
      this.recordSnapshot(snapshot, true);
      this.latestTick = snapshot.ticks;
      this.sampleCount = this.trace.size();
      this.followLatest = true;
      this.viewEndTick = 0;
      this.cursorTick = -1;
      this.refreshViewState();
      this.status = '已清空，时钟已归零';
    } catch (err) {
      this.status = '重置失败：' + ChronogramPanel.describe(err);
    }
    this.redraw();
  }

  /** Zooms in: more pixels per tick. */
  zoomIn(): void {
    const next: number = Math.min(MAX_PX_PER_TICK, this.pxPerTick * ZOOM_FACTOR);
    this.pxPerTick = next;
    this.zoomText = Math.round(next) + ' px/tick';
    this.followLatest = true;
    this.redraw();
  }

  /** Zooms out: fewer pixels per tick, showing a longer window. */
  zoomOut(): void {
    const next: number = Math.max(MIN_PX_PER_TICK, this.pxPerTick / ZOOM_FACTOR);
    this.pxPerTick = next;
    this.zoomText = Math.round(next) + ' px/tick';
    this.followLatest = true;
    this.redraw();
  }

  /** Jumps back to the newest tick. */
  jumpToLatest(): void {
    this.followLatest = true;
    this.viewEndTick = this.latestTick;
    this.redraw();
  }

  /** Exports the retained SignalTrace samples as CSV via the document picker. */
  async exportCsv(): Promise<void> {
    if (this.busyExport) {
      return;
    }
    if (this.trace.size() === 0) {
      this.status = '没有可导出的样本';
      this.toast('没有可导出的样本');
      return;
    }
    if (this.rows.length === 0) {
      this.status = '电路中没有 Pin，无法导出';
      this.toast('电路中没有 Pin');
      return;
    }
    if (this.selectedCount === 0) {
      this.status = '未选择任何信号，请先在信号面板中勾选';
      this.toast('未选择任何信号');
      return;
    }
    const visible: number[] = this.currentVisibleIndices();
    if (visible.length === 0) {
      this.status = '当前过滤下没有可见信号，请清空或修改过滤条件';
      this.toast('当前过滤下没有可见信号');
      return;
    }
    const columns: ChronogramCsvColumn[] = [];
    for (let i: number = 0; i < visible.length; i++) {
      const row: ChronogramRow = this.rows[visible[i]];
      const column: ChronogramCsvColumn = { label: row.label, traceId: row.traceId };
      columns.push(column);
    }
    const range: TraceTimeRange | null = this.trace.timeRange();
    const startTick: number = range !== null ? range.start : 0;
    const endTick: number = Math.max(this.latestTick, range !== null ? range.end : 0);
    const csv: string = buildChronogramCsv(this.trace, columns, startTick, endTick);
    const rowCount: number = endTick >= startTick ? endTick - startTick + 1 : 0;
    this.busyExport = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [ChronogramPanel.csvFileName(this.circuitName)];
      options.fileSuffixChoices = ['CSV 文本 (.csv)|.csv'];
      let uri: string = '';
      try {
        const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
        if (uris.length === 0) {
          this.status = '已取消导出';
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.status = '已取消导出';
          return;
        }
        throw err as Error;
      }
      const store: CircFileStore = new CircFileStore(context);
      await store.writeText(uri, csv);
      this.status = '已导出 ' + columns.length + ' 个可见信号 · ' + rowCount + ' 个 tick';
      this.toast('CSV 已保存');
    } catch (err) {
      if (err instanceof CircFileError &&
        (err as CircFileError).kind === CircFileErrorKind.Cancelled) {
        this.status = '已取消导出';
      } else {
        this.status = '导出失败：' + ChronogramPanel.describe(err);
      }
    } finally {
      this.busyExport = false;
    }
  }

  /** Exports the retained visible signals as WaveDrom JSON via the document picker. */
  async exportWaveDrom(): Promise<void> {
    if (this.busyExport) {
      return;
    }
    if (this.trace.size() === 0) {
      this.status = '没有可导出的样本';
      this.toast('没有可导出的样本');
      return;
    }
    if (this.rows.length === 0) {
      this.status = '电路中没有 Pin，无法导出';
      this.toast('电路中没有 Pin');
      return;
    }
    if (this.selectedCount === 0) {
      this.status = '未选择任何信号，请先在信号面板中勾选';
      this.toast('未选择任何信号');
      return;
    }
    const visible: number[] = this.currentVisibleIndices();
    if (visible.length === 0) {
      this.status = '当前过滤下没有可见信号，请清空或修改过滤条件';
      this.toast('当前过滤下没有可见信号');
      return;
    }
    const columns: WaveDromColumn[] = [];
    for (let i: number = 0; i < visible.length; i++) {
      const row: ChronogramRow = this.rows[visible[i]];
      const column: WaveDromColumn = {
        label: row.label,
        traceId: row.traceId,
        width: row.width
      };
      columns.push(column);
    }
    const range: TraceTimeRange | null = this.trace.timeRange();
    const startTick: number = range !== null ? range.start : 0;
    const endTick: number = Math.max(this.latestTick, range !== null ? range.end : 0);
    const waveOptions: WaveDromExportOptions = {
      startTick: startTick,
      endTick: endTick,
      period: 1,
      title: (this.circuitName.length > 0 ? this.circuitName : 'circuit') + ' Chronogram'
    };
    const json: string = buildWaveDromJson(this.trace, columns, waveOptions);
    const ticks: number = endTick >= startTick ? endTick - startTick + 1 : 0;
    this.busyExport = true;
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [ChronogramPanel.waveDromFileName(this.circuitName)];
      options.fileSuffixChoices = ['WaveDrom JSON (.json)|.json'];
      let uri: string = '';
      try {
        const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
        if (uris.length === 0) {
          this.status = '已取消导出';
          return;
        }
        uri = uris[0];
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        if (error.code === PICKER_CANCELLED_CODE) {
          this.status = '已取消导出';
          return;
        }
        throw err as Error;
      }
      const store: CircFileStore = new CircFileStore(context);
      await store.writeText(uri, json);
      this.status = '已导出 WaveDrom · ' + columns.length + ' 个可见信号 · ' + ticks + ' tick';
      this.toast('WaveDrom JSON 已保存');
    } catch (err) {
      if (err instanceof CircFileError &&
        (err as CircFileError).kind === CircFileErrorKind.Cancelled) {
        this.status = '已取消导出';
      } else {
        this.status = '导出失败：' + ChronogramPanel.describe(err);
      }
    } finally {
      this.busyExport = false;
    }
  }

  private onTimerTick(): void {
    if (!this.running) {
      return;
    }
    if (this.options.mode === AcquisitionMode.RealTime) {
      this.onRealTimeTimerTick();
      return;
    }
    if (!this.canAdvance()) {
      this.stopTimer();
      this.running = false;
      this.status = this.limitMessage();
      this.redraw();
      return;
    }
    if (!this.stepOnce()) {
      this.stopTimer();
      this.running = false;
      this.redraw();
      return;
    }
    this.redraw();
  }

  private onRealTimeTimerTick(): void {
    const timed: TimedSimulation | null = this.timedSimulation;
    if (timed === null) {
      return;
    }
    const now: number = Date.now();
    let elapsed: number = now - this.lastRealTimeMs;
    this.lastRealTimeMs = now;
    if (elapsed <= 0) {
      return;
    }
    if (elapsed > 2000) {
      elapsed = 2000;
    }
    const advance = this.realAccumulator.add(elapsed, this.options.timeScale);
    if (advance.ticks <= 0) {
      return;
    }
    if (!this.canAdvanceTicks(advance.ticks)) {
      this.stopTimer();
      this.running = false;
      this.status = '已达到时间上限 ' + MAX_TICKS + '，自动暂停';
      this.redraw();
      return;
    }
    if (!this.advanceRealTimeTicks(advance.ticks)) {
      this.stopTimer();
      this.running = false;
    }
    this.redraw();
  }

  private limitMessage(): string {
    if (this.timedSimulation !== null && this.timedSimulation.ticks() >= MAX_TICKS) {
      return '已达到时间上限 ' + MAX_TICKS + '，请清空后继续';
    }
    if (this.options.historyLimit > 0) {
      return '已达到时间上限，自动暂停';
    }
    return '样本已达上限 ' + MAX_UNLIMITED_SAMPLES + '，请清空或暂停导出';
  }

  private canAdvanceTicks(delta: number): boolean {
    if (this.timedSimulation === null) {
      return false;
    }
    return this.timedSimulation.ticks() + delta <= MAX_TICKS;
  }

  private canAdvance(): boolean {
    if (this.timedSimulation === null) {
      return false;
    }
    if (this.timedSimulation.ticks() >= MAX_TICKS) {
      return false;
    }
    if (this.options.historyLimit > 0) {
      return true;
    }
    return this.trace.size() + this.rows.length <= MAX_UNLIMITED_SAMPLES;
  }

  private stepOnce(): boolean {
    const timed: TimedSimulation | null = this.timedSimulation;
    if (timed === null) {
      return false;
    }
    try {
      if (this.options.mode === AcquisitionMode.RealTime) {
        return this.advanceRealTimeTicks(1);
      }
      if (this.options.mode === AcquisitionMode.Clock) {
        return this.advanceClockTick();
      }
      return this.advanceStepTicks();
    } catch (err) {
      this.status = '仿真失败：' + ChronogramPanel.describe(err);
      return false;
    }
  }

  private advanceStepTicks(): boolean {
    const timed: TimedSimulation | null = this.timedSimulation;
    if (timed === null) {
      return false;
    }
    const chunks: number[] = stepSubSteps(this.options);
    let last: TimedSnapshot | null = null;
    for (let i: number = 0; i < chunks.length; i++) {
      const delta: number = chunks[i];
      const snapshot: TimedSnapshot = timed.advanceTime(delta, delta);
      last = snapshot;
      if (this.options.granularity === Granularity.Fine || i === chunks.length - 1) {
        this.recordSnapshot(snapshot, false);
      }
      this.afterAdvance(snapshot);
    }
    return last !== null;
  }

  private advanceRealTimeTicks(ticks: number): boolean {
    const timed: TimedSimulation | null = this.timedSimulation;
    if (timed === null) {
      return false;
    }
    if (this.options.granularity === Granularity.Fine && ticks > 1) {
      for (let i: number = 0; i < ticks; i++) {
        const snapshot: TimedSnapshot = timed.advanceTime(1, 1);
        this.recordSnapshot(snapshot, false);
        this.afterAdvance(snapshot);
      }
      return true;
    }
    const snapshot: TimedSnapshot = timed.advanceTime(ticks, ticks);
    this.recordSnapshot(snapshot, false);
    this.afterAdvance(snapshot);
    return true;
  }

  private advanceClockTick(): boolean {
    const timed: TimedSimulation | null = this.timedSimulation;
    if (timed === null) {
      return false;
    }
    const before: string = this.currentClockText();
    const snapshot: TimedSnapshot = timed.advanceTime(1, 1);
    const after: string = this.currentClockText();
    this.lastClockText = after;
    if (shouldCaptureClock(this.options, before, after)) {
      this.recordSnapshot(snapshot, false);
    }
    this.afterAdvance(snapshot);
    return true;
  }

  private afterAdvance(snapshot: TimedSnapshot): void {
    this.latestTick = snapshot.ticks;
    this.sampleCount = this.trace.size();
    if (this.followLatest) {
      this.viewEndTick = this.latestTick;
    }
  }

  private currentClockText(): string {
    const mapping: CircuitMappingResult | null = this.mapping;
    if (mapping === null || this.options.clockSourceId.length === 0) {
      return 'X';
    }
    const id: string = this.options.clockSourceId;
    for (let i: number = 0; i < mapping.wiringStates.length; i++) {
      const entry: MappedWiringState = mapping.wiringStates[i];
      if (entry.componentId === id) {
        const clock = entry.clockState();
        if (clock !== null) {
          return clock.getValue().toBinaryString();
        }
      }
    }
    return 'X';
  }

  private recordSnapshot(snapshot: TimedSnapshot, force: boolean): void {
    const result: SimulationResult = snapshot.result;
    for (let i: number = 0; i < this.rows.length; i++) {
      const row: ChronogramRow = this.rows[i];
      const value: Value = ChronogramPanel.readPinValue(row, result);
      const text: string = value.toBinaryString();
      if (force || text !== row.lastText) {
        this.trace.record(snapshot.ticks, row.traceId, value);
        row.lastText = text;
      }
    }
  }

  private toggleOptionsPanel(): void {
    this.optionsExpanded = !this.optionsExpanded;
  }

  private setModeOption(mode: AcquisitionMode): void {
    if (this.options.mode === mode) {
      return;
    }
    this.options.mode = mode;
    this.optionMode = String(mode);
    this.realAccumulator.reset();
    this.lastRealTimeMs = Date.now();
    if (mode === AcquisitionMode.Clock && this.options.clockSourceId.length === 0) {
      this.status = '已切换到时钟模式：当前电路没有可用时钟源（轨迹与选择已保留）';
    } else {
      this.status = '采集模式：' + modeLabel(mode) + '（轨迹与选择已保留）';
    }
    this.refreshViewState();
    this.redraw();
  }

  private setGranularityOption(granularity: Granularity): void {
    if (this.options.granularity === granularity) {
      return;
    }
    this.options.granularity = granularity;
    this.optionGranularity = String(granularity);
    this.status = '粒度：' + granularityLabel(granularity) + '（轨迹与选择已保留）';
    this.refreshViewState();
    this.redraw();
  }

  private setDisciplineOption(discipline: ClockDiscipline): void {
    if (this.options.clockDiscipline === discipline) {
      return;
    }
    this.options.clockDiscipline = discipline;
    this.optionDiscipline = String(discipline);
    this.status = '时钟判据：' + disciplineLabel(discipline) + '（轨迹与选择已保留）';
    this.refreshViewState();
    this.redraw();
  }

  private chooseClockSource(id: string): void {
    let label: string = '';
    for (let i: number = 0; i < this.clockOptions.length; i++) {
      if (this.clockOptions[i].id === id) {
        label = this.clockOptions[i].label;
        break;
      }
    }
    if (label.length === 0) {
      return;
    }
    this.options.clockSourceId = id;
    this.optionClockId = id;
    this.optionClockLabel = label;
    this.lastClockText = this.currentClockText();
    this.realAccumulator.reset();
    this.status = '时钟源：' + label + '（轨迹与选择已保留）';
    this.refreshViewState();
    this.redraw();
  }

  private onTimeScaleChange(text: string): void {
    this.optionTimeScaleText = text;
  }

  private onGateDelayChange(text: string): void {
    this.optionGateDelayText = text;
  }

  private onHistoryTextChange(text: string): void {
    this.optionHistoryText = text;
    const result = parseHistoryLimit(text);
    this.optionError = result.valid ? '' : result.error;
  }

  private applyTimingOptions(): void {
    const scale = parsePositiveInt(this.optionTimeScaleText, MIN_TIME_SCALE, MAX_TIME_SCALE,
      '时间步长');
    if (!scale.valid) {
      this.optionError = scale.error;
      this.status = '采集时序无效：' + scale.error;
      return;
    }
    const gate = parsePositiveInt(this.optionGateDelayText, MIN_GATE_DELAY, MAX_GATE_DELAY,
      '门延迟');
    if (!gate.valid) {
      this.optionError = gate.error;
      this.status = '采集时序无效：' + gate.error;
      return;
    }
    this.optionError = '';
    this.options.timeScale = scale.value;
    this.options.gateDelay = gate.value;
    this.optionTimeScaleText = String(scale.value);
    this.optionGateDelayText = String(gate.value);
    this.realAccumulator.reset();
    this.status = '采集时序：步长 ' + scale.value + ' tick，门延迟 ' + gate.value +
      ' tick（轨迹与选择已保留）';
    this.refreshViewState();
    this.redraw();
  }

  private applyHistoryLimit(): void {
    const result = parseHistoryLimit(this.optionHistoryText);
    if (!result.valid) {
      this.optionError = result.error;
      this.status = '历史上限无效：' + result.error;
      return;
    }
    this.optionError = '';
    this.options.historyLimit = result.value;
    this.optionHistoryText = result.value === 0 ? '0' : String(result.value);
    const ids: number[] = [];
    for (let i: number = 0; i < this.rows.length; i++) {
      ids.push(this.rows[i].traceId);
    }
    this.trace = rebuildTraceHistory(this.trace, ids, result.value, MAX_UNLIMITED_SAMPLES);
    this.sampleCount = this.trace.size();
    this.historyLimitSummary = historyLimitLabel(result.value);
    this.status = '历史上限：' + this.historyLimitSummary + '（轨迹与选择已保留）';
    this.refreshViewState();
    this.redraw();
  }

  private onOptionAction(actionId: number): void {
    if (actionId === 0) {
      this.setModeOption(AcquisitionMode.Step);
    } else if (actionId === 1) {
      this.setModeOption(AcquisitionMode.RealTime);
    } else if (actionId === 2) {
      this.setModeOption(AcquisitionMode.Clock);
    } else if (actionId === 3) {
      this.setGranularityOption(Granularity.Coarse);
    } else if (actionId === 4) {
      this.setGranularityOption(Granularity.Fine);
    } else if (actionId === 5) {
      this.setDisciplineOption(ClockDiscipline.Dual);
    } else if (actionId === 6) {
      this.setDisciplineOption(ClockDiscipline.Rising);
    } else if (actionId === 7) {
      this.setDisciplineOption(ClockDiscipline.Falling);
    } else if (actionId === 8) {
      this.setDisciplineOption(ClockDiscipline.High);
    } else if (actionId === 9) {
      this.setDisciplineOption(ClockDiscipline.Low);
    } else if (actionId === 10) {
      this.applyTimingOptions();
    } else if (actionId === 11) {
      this.applyHistoryLimit();
    }
  }

  private syncClockSources(mapping: CircuitMappingResult): void {
    const options: ClockSourceOption[] = [];
    const items: ClockOptionItem[] = [];
    for (let i: number = 0; i < mapping.wiringStates.length; i++) {
      const entry: MappedWiringState = mapping.wiringStates[i];
      if (entry.clockState() === null) {
        continue;
      }
      let label: string = entry.label.trim();
      if (label.length === 0) {
        label = entry.componentName + ' #' + (options.length + 1);
      }
      const clockOption: ClockSourceOption = { id: entry.componentId, label: label };
      options.push(clockOption);
      items.push(new ClockOptionItem(entry.componentId, label));
    }
    this.clockOptions = options;
    this.clockItems = items;
    this.clockSourceCount = options.length;
    let selected: string = '';
    let selectedLabel: string = '';
    for (let i: number = 0; i < options.length; i++) {
      if (options[i].id === this.options.clockSourceId) {
        selected = options[i].id;
        selectedLabel = options[i].label;
        break;
      }
    }
    if (selected.length === 0 && options.length > 0) {
      selected = options[0].id;
      selectedLabel = options[0].label;
    }
    this.options.clockSourceId = selected;
    this.optionClockId = selected;
    this.optionClockLabel = selectedLabel.length > 0 ? selectedLabel : '无可用时钟';
    if (selected.length === 0) {
      this.lastClockText = 'X';
    }
  }

  private stopTimer(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 1800 });
  }

  private handleTouch(event: TouchEvent): void {
    const touches: TouchObject[] = event.touches;
    if (event.type === TouchType.Down) {
      if (touches.length === 1) {
        const tx: number = touches[0].x;
        const ty: number = touches[0].y;
        if (this.isInPlot(tx, ty) && this.rows.length > 0 && this.latestTick >= 0) {
          this.cursorDragActive = true;
          this.touchActive = false;
          this.updateCursorFromX(tx);
        } else {
          this.touchActive = true;
          this.cursorDragActive = false;
          this.lastTouchX = tx;
        }
      } else if (touches.length >= 2) {
        this.cursorDragActive = false;
        this.touchActive = true;
        this.lastTouchX = touches[0].x;
      }
      return;
    }
    if (event.type === TouchType.Move) {
      if (this.cursorDragActive && touches.length >= 1) {
        this.updateCursorFromX(touches[0].x);
        return;
      }
      if (!this.touchActive || touches.length < 1) {
        return;
      }
      const tx: number = touches[0].x;
      const dx: number = tx - this.lastTouchX;
      this.lastTouchX = tx;
      if (dx !== 0 && this.latestTick > 0) {
        if (this.followLatest) {
          this.viewEndTick = this.latestTick;
          this.followLatest = false;
        }
        this.viewEndTick = ChronogramPanel.clamp(this.viewEndTick - dx / this.pxPerTick,
          0, this.latestTick);
        this.redraw();
      }
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.touchActive = false;
      this.cursorDragActive = false;
      if (this.viewEndTick >= this.latestTick) {
        this.followLatest = true;
      }
    }
  }

  private isInPlot(x: number, y: number): boolean {
    const w: number = this.canvasCtx.width;
    return x >= LEFT_WIDTH && x <= Math.max(LEFT_WIDTH + 10, w - RIGHT_PAD) &&
      y >= TOP_HEIGHT;
  }

  private viewEndTickNow(): number {
    return this.followLatest ? this.latestTick :
      ChronogramPanel.clamp(this.viewEndTick, 0, this.latestTick);
  }

  private viewStartTickNow(): number {
    const w: number = this.canvasCtx.width;
    const plotLeft: number = LEFT_WIDTH;
    const plotRight: number = Math.max(plotLeft + 10, w - RIGHT_PAD);
    const plotWidth: number = plotRight - plotLeft;
    const endTick: number = this.viewEndTickNow();
    return Math.max(0, endTick - plotWidth / this.pxPerTick);
  }

  private tickFromX(x: number): number {
    const tick: number = this.viewStartTickNow() + (x - LEFT_WIDTH) / this.pxPerTick;
    return Math.round(ChronogramPanel.clamp(tick, 0, Math.max(0, this.latestTick)));
  }

  private updateCursorFromX(x: number): void {
    if (this.rows.length === 0) {
      return;
    }
    const tick: number = this.tickFromX(x);
    if (tick !== this.cursorTick) {
      this.cursorTick = tick;
      this.refreshViewState();
    }
    this.redraw();
  }

  private currentVisibleIndices(): number[] {
    const out: number[] = [];
    const count: number = Math.min(this.rows.length, this.selectedFlags.length);
    const needle: string = normalizeFilter(this.filterText);
    for (let i: number = 0; i < count; i++) {
      if (!this.selectedFlags[i]) {
        continue;
      }
      if (needle.length > 0 && this.rows[i].label.toLowerCase().indexOf(needle) < 0) {
        continue;
      }
      out.push(i);
    }
    return out;
  }

  private refreshViewState(): void {
    if (this.rows.length === 0) {
      this.selectedCount = 0;
      this.visibleCount = 0;
      this.signalItems = [];
      this.cursorItems = [];
      return;
    }
    let selectedCount: number = 0;
    for (let i: number = 0; i < this.rows.length; i++) {
      if (i < this.selectedFlags.length && this.selectedFlags[i]) {
        selectedCount++;
      }
    }
    this.selectedCount = selectedCount;
    const items: SignalPanelItem[] = [];
    for (let i: number = 0; i < this.rows.length; i++) {
      const row: ChronogramRow = this.rows[i];
      if (matchesFilter(row.label, this.filterText)) {
        const selected: boolean = i < this.selectedFlags.length && this.selectedFlags[i];
        items.push(new SignalPanelItem(i, row.label, row.width, row.output, selected));
      }
    }
    this.signalItems = items;

    const visible: number[] = this.currentVisibleIndices();
    this.visibleCount = visible.length;
    const cursorValues: CursorValueItem[] = [];
    if (this.cursorTick >= 0) {
      for (let i: number = 0; i < visible.length; i++) {
        const index: number = visible[i];
        const row: ChronogramRow = this.rows[index];
        const value: Value | null = traceValueAtTick(this.trace, row.traceId, this.cursorTick);
        const text: string = value === null ? '-' : value.toBinaryString();
        cursorValues.push(new CursorValueItem(index, row.label, text, row.width));
      }
    }
    this.cursorItems = cursorValues;
  }

  private toggleSignal(index: number): void {
    if (index < 0 || index >= this.selectedFlags.length) {
      return;
    }
    this.selectedFlags[index] = !this.selectedFlags[index];
    this.refreshViewState();
    this.redraw();
  }

  private selectAllSignals(): void {
    for (let i: number = 0; i < this.selectedFlags.length; i++) {
      this.selectedFlags[i] = true;
    }
    this.refreshViewState();
    this.redraw();
  }

  private selectNoSignals(): void {
    for (let i: number = 0; i < this.selectedFlags.length; i++) {
      this.selectedFlags[i] = false;
    }
    this.refreshViewState();
    this.redraw();
  }

  private setFilter(text: string): void {
    this.filterText = text;
    this.refreshViewState();
    this.redraw();
  }

  private toggleSignalPanel(): void {
    this.signalsExpanded = !this.signalsExpanded;
  }

  private redraw(): void {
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
    ctx.fillStyle = BACKGROUND_COLOR;
    ctx.fillRect(0, 0, w, h);

    if (this.rows.length === 0) {
      ChronogramPanel.drawEmptyMessage(ctx, '没有可显示的 Pin', w, h);
      return;
    }
    if (this.selectedCount === 0) {
      ChronogramPanel.drawEmptyMessage(ctx, '未选择任何信号，请在信号面板中勾选', w, h);
      return;
    }
    const visible: number[] = this.currentVisibleIndices();
    if (visible.length === 0) {
      ChronogramPanel.drawEmptyMessage(ctx, '没有匹配过滤条件的已选信号', w, h);
      return;
    }

    const plotLeft: number = LEFT_WIDTH;
    const plotRight: number = Math.max(plotLeft + 10, w - RIGHT_PAD);
    const plotWidth: number = plotRight - plotLeft;
    const rowArea: number = Math.max(10, h - TOP_HEIGHT - BOTTOM_PAD);
    const rowHeight: number = Math.min(34, Math.max(12, rowArea / visible.length));
    const endTick: number = this.viewEndTickNow();
    if (this.followLatest) {
      this.viewEndTick = endTick;
    }
    const spanTicks: number = plotWidth / this.pxPerTick;
    const startTick: number = Math.max(0, endTick - spanTicks);
    const xOf = (tick: number): number => plotLeft + (tick - startTick) * this.pxPerTick;

    this.drawTimeAxis(ctx, plotLeft, plotRight, TOP_HEIGHT, h - BOTTOM_PAD,
      startTick, endTick, xOf);

    for (let vi: number = 0; vi < visible.length; vi++) {
      const row: ChronogramRow = this.rows[visible[vi]];
      const y: number = TOP_HEIGHT + vi * rowHeight;
      ctx.fillStyle = vi % 2 === 0 ? ROW_EVEN_COLOR : ROW_ODD_COLOR;
      ctx.fillRect(0, y, w, rowHeight);
      let valueText: string = row.lastText;
      if (this.cursorTick >= 0) {
        const held: Value | null = traceValueAtTick(this.trace, row.traceId, this.cursorTick);
        valueText = held === null ? '-' : held.toBinaryString();
      }
      this.drawRowLabel(ctx, row, valueText, y, rowHeight, plotLeft);
      this.drawRowWave(ctx, row, y, rowHeight, plotLeft, plotRight,
        startTick, endTick, xOf);
      ctx.strokeStyle = GRID_COLOR;
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(0, y + rowHeight);
      ctx.lineTo(w, y + rowHeight);
      ctx.stroke();
    }

    ctx.strokeStyle = GRID_COLOR;
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(plotLeft, TOP_HEIGHT);
    ctx.lineTo(plotLeft, h - BOTTOM_PAD);
    ctx.stroke();

    if (this.cursorTick >= 0) {
      this.drawCursor(ctx, xOf(this.cursorTick), TOP_HEIGHT, h - BOTTOM_PAD,
        plotLeft, plotRight);
    }
  }

  private static drawEmptyMessage(ctx: CanvasRenderingContext2D, message: string,
    w: number, h: number): void {
    ctx.fillStyle = MUTED_COLOR;
    ctx.font = '13px sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(message, w / 2, h / 2);
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
  }

  private drawCursor(ctx: CanvasRenderingContext2D, x: number, top: number,
    bottom: number, plotLeft: number, plotRight: number): void {
    if (x < plotLeft - 0.0001 || x > plotRight + 0.0001) {
      return;
    }
    ctx.strokeStyle = CURSOR_COLOR;
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(x, top);
    ctx.lineTo(x, bottom);
    ctx.stroke();

    ctx.fillStyle = CURSOR_COLOR;
    ctx.beginPath();
    ctx.moveTo(x, top + 1);
    ctx.lineTo(x - 4, top - 7);
    ctx.lineTo(x + 4, top - 7);
    ctx.closePath();
    ctx.fill();

    const label: string = 'tick ' + this.cursorTick;
    ctx.font = '10px sans-serif';
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
    const labelWidth: number = label.length * 6 + 6;
    let labelX: number = x + 4;
    if (labelX + labelWidth > plotRight) {
      labelX = Math.max(plotLeft, x - 4 - labelWidth);
    }
    ctx.fillStyle = '#2a2208';
    ctx.fillRect(labelX, 7, labelWidth, 12);
    ctx.fillStyle = CURSOR_COLOR;
    ctx.fillText(label, labelX + 3, 16);
  }

  private drawTimeAxis(ctx: CanvasRenderingContext2D, plotLeft: number, plotRight: number,
    top: number, bottom: number, startTick: number, endTick: number,
    xOf: (tick: number) => number): void {
    let step: number = 10;
    if (this.pxPerTick >= 48) {
      step = 1;
    } else if (this.pxPerTick >= 18) {
      step = 2;
    } else if (this.pxPerTick >= 8) {
      step = 5;
    }
    let t: number = Math.ceil(startTick / step) * step;
    ctx.font = '10px sans-serif';
    ctx.textBaseline = 'alphabetic';
    ctx.textAlign = 'left';
    while (t <= endTick + 0.0001) {
      const x: number = xOf(t);
      if (x >= plotLeft && x <= plotRight) {
        ctx.strokeStyle = GRID_COLOR;
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.moveTo(x, top);
        ctx.lineTo(x, bottom);
        ctx.stroke();
        ctx.fillStyle = MUTED_COLOR;
        ctx.fillText(String(t), x + 3, 16);
      }
      t += step;
    }
    ctx.fillStyle = MUTED_COLOR;
    ctx.textAlign = 'left';
    ctx.fillText('tick', 8, 16);
  }

  private drawRowLabel(ctx: CanvasRenderingContext2D, row: ChronogramRow,
    valueText: string, y: number, rowHeight: number, plotLeft: number): void {
    const textY: number = y + rowHeight / 2 + 4;
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
    ctx.font = '11px sans-serif';
    const marker: string = row.output ? '▸ ' : '◂ ';
    ctx.fillStyle = row.output ? '#7dd3fc' : '#a5b4fc';
    ctx.fillText(marker + ChronogramPanel.trimLabel(row.label, 9), 6, textY);
    ctx.textAlign = 'right';
    ctx.fillStyle = ChronogramPanel.valueColor(row.width, valueText);
    ctx.fillText(valueText.length > 0 ? valueText : '-', plotLeft - 6, textY);
    ctx.textAlign = 'left';
  }

  private drawRowWave(ctx: CanvasRenderingContext2D, row: ChronogramRow,
    y: number, rowHeight: number, plotLeft: number, plotRight: number,
    startTick: number, endTick: number, xOf: (tick: number) => number): void {

    const count: number = this.trace.historyCount(row.traceId);
    if (count === 0) {
      return;
    }
    const yHigh: number = y + 5;
    const yLow: number = y + rowHeight - 5;
    const yMid: number = (yHigh + yLow) / 2;
    let prevY: number = -1;
    let prevDrawn: boolean = false;
    let startIndex: number = this.trace.lastIndexAtOrBefore(row.traceId, startTick);
    if (startIndex < 0) {
      startIndex = 0;
    }

    for (let i: number = startIndex; i < count; i++) {
      const sample: TraceSample | null = this.trace.historyAt(row.traceId, i);
      if (sample === null) {
        break;
      }
      const nextSample: TraceSample | null = i + 1 < count ?
        this.trace.historyAt(row.traceId, i + 1) : null;
      const nextTime: number = nextSample !== null ? nextSample.time : endTick + 1;
      if (nextTime <= startTick) {
        prevDrawn = false;
        continue;
      }
      if (sample.time > endTick + 0.0001) {
        break;
      }
      const x1: number = Math.max(plotLeft, xOf(sample.time));
      const x2: number = Math.min(plotRight, xOf(nextTime));
      if (x2 <= x1) {
        continue;
      }
      const text: string = sample.value.toBinaryString();
      if (row.width <= 1) {
        let levelY: number = yMid;
        if (text === '1') {
          levelY = yHigh;
        } else if (text === '0') {
          levelY = yLow;
        }
        if (prevDrawn && prevY !== levelY) {
          ctx.strokeStyle = ChronogramPanel.levelColor(text);
          ctx.lineWidth = 1.6;
          ctx.beginPath();
          ctx.moveTo(x1, prevY);
          ctx.lineTo(x1, levelY);
          ctx.stroke();
        }
        ctx.strokeStyle = ChronogramPanel.levelColor(text);
        ctx.lineWidth = 1.6;
        ctx.beginPath();
        ctx.moveTo(x1, levelY);
        ctx.lineTo(x2, levelY);
        ctx.stroke();
        prevY = levelY;
        prevDrawn = true;
      } else {
        ctx.strokeStyle = BUS_COLOR;
        ctx.lineWidth = 1.4;
        ctx.beginPath();
        ctx.moveTo(x1, yHigh);
        ctx.lineTo(x2, yHigh);
        ctx.moveTo(x1, yLow);
        ctx.lineTo(x2, yLow);
        if (!prevDrawn) {
          ctx.moveTo(x1, yHigh);
          ctx.lineTo(x1, yLow);
        }
        ctx.moveTo(x2, yHigh);
        ctx.lineTo(x2, yLow);
        ctx.stroke();
        if (x2 - x1 >= 24 && rowHeight >= 16) {
          ctx.fillStyle = '#bae6fd';
          ctx.font = '9px sans-serif';
          ctx.textAlign = 'left';
          ctx.textBaseline = 'middle';
          ctx.fillText(ChronogramPanel.trimLabel(sample.value.toHexString(), 10),
            x1 + 3, yMid);
        }
        prevY = yMid;
        prevDrawn = true;
      }
    }
  }

  private static buildRows(mapping: CircuitMappingResult): ChronogramRow[] {
    const rows: ChronogramRow[] = [];
    const pins: PinBinding[] = mapping.pins;
    for (let i: number = 0; i < pins.length; i++) {
      const pin: PinBinding = pins[i];
      let netId: number = -1;
      if (pin.componentIndex >= 0 && pin.componentIndex < mapping.components.length) {
        const component: MappedComponent = mapping.components[pin.componentIndex];
        const port: MappedPort | null = component.portByUpstream(0);
        if (port !== null) {
          netId = port.netId;
        }
      }
      const traceId: number = netId >= 0 ? netId : 1000000 + pin.componentIndex;
      const label: string = pin.label.length > 0 ? pin.label : 'P' + pin.componentIndex;
      const row: ChronogramRow = {
        label: label,
        width: pin.width,
        output: pin.output,
        traceId: traceId,
        netId: netId,
        lastText: ''
      };
      rows.push(row);
    }
    return rows;
  }

  private static readPinValue(row: ChronogramRow, result: SimulationResult): Value {
    if (row.netId < 0) {
      return Value.unknown(row.width);
    }
    const value: Value | undefined = result.values.get(row.netId);
    return value === undefined ? Value.unknown(row.width) : value;
  }

  private static levelColor(text: string): string {
    if (text === '1') {
      return ONE_COLOR;
    }
    if (text === '0') {
      return ZERO_COLOR;
    }
    if (text.indexOf('E') >= 0) {
      return ERROR_COLOR;
    }
    return UNKNOWN_COLOR;
  }

  private static valueColor(width: number, text: string): string {
    if (width > 1) {
      return BUS_COLOR;
    }
    return ChronogramPanel.levelColor(text);
  }

  private static trimLabel(text: string, maxChars: number): string {
    if (text.length <= maxChars) {
      return text;
    }
    if (maxChars <= 1) {
      return text.substring(0, 1);
    }
    return text.substring(0, maxChars - 1) + '…';
  }

  private static clamp(value: number, low: number, high: number): number {
    if (value < low) {
      return low;
    }
    if (value > high) {
      return high;
    }
    return value;
  }

  private static csvFileName(circuitName: string): string {
    let cleaned: string = '';
    for (let i: number = 0; i < circuitName.length; i++) {
      const ch: string = circuitName.charAt(i);
      const code: number = circuitName.charCodeAt(i);
      const isDigit: boolean = code >= 48 && code <= 57;
      const isUpper: boolean = code >= 65 && code <= 90;
      const isLower: boolean = code >= 97 && code <= 122;
      if (isDigit || isUpper || isLower || ch === '_' || ch === '-') {
        cleaned += ch;
      } else {
        cleaned += '_';
      }
    }
    if (cleaned.length === 0) {
      cleaned = 'circuit';
    }
    return cleaned + '_chronogram.csv';
  }

  private static waveDromFileName(circuitName: string): string {
    let cleaned: string = '';
    for (let i: number = 0; i < circuitName.length; i++) {
      const ch: string = circuitName.charAt(i);
      const code: number = circuitName.charCodeAt(i);
      const isDigit: boolean = code >= 48 && code <= 57;
      const isUpper: boolean = code >= 65 && code <= 90;
      const isLower: boolean = code >= 97 && code <= 122;
      if (isDigit || isUpper || isLower || ch === '_' || ch === '-') {
        cleaned += ch;
      } else {
        cleaned += '_';
      }
    }
    if (cleaned.length === 0) {
      cleaned = 'circuit';
    }
    return cleaned + '_chronogram_wavedrom.json';
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }

  @Builder
  controlButton(label: string, actionId: number) {
    Text(label)
      .fontSize(12)
      .fontColor(actionId === 0 && this.running ? '#04121f' : '#cbd5e1')
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .padding({ top: 8, bottom: 8 })
      .backgroundColor(actionId === 0 && this.running ? '#38bdf8' : '#111c2e')
      .borderRadius(9)
      .onClick(() => {
        this.onControl(actionId);
      })
  }

  private onControl(actionId: number): void {
    if (actionId === 0) {
      this.toggleRun();
    } else if (actionId === 1) {
      this.singleStep();
    } else if (actionId === 2) {
      this.clearTrace();
    } else if (actionId === 3) {
      this.zoomOut();
    } else if (actionId === 4) {
      this.zoomIn();
    } else if (actionId === 5) {
      this.jumpToLatest();
    } else if (actionId === 6) {
      this.exportCsv();
    } else if (actionId === 7) {
      this.exportWaveDrom();
    }
  }

  @Builder
  optionChip(label: string, active: boolean, actionId: number) {
    Text(label)
      .fontSize(11)
      .fontColor(active ? '#04121f' : '#cbd5e1')
      .backgroundColor(active ? '#38bdf8' : '#16233a')
      .borderRadius(7)
      .padding({ left: 9, right: 9, top: 6, bottom: 6 })
      .onClick(() => {
        this.onOptionAction(actionId);
      })
  }

  build() {
    Column() {
      Row() {
        Text('← 返回')
          .fontSize(13)
          .fontColor('#cbd5e1')
          .backgroundColor('#111c2e')
          .borderRadius(9)
          .padding({ left: 10, right: 10, top: 7, bottom: 7 })
          .onClick(() => {
            this.stopTimer();
            this.running = false;
            this.onBack();
          })
        Column() {
          Text('时序图 Chronogram')
            .fontSize(17)
            .fontWeight(700)
            .fontColor('#e2e8f0')
          Text('tick ' + this.latestTick + ' · 样本 ' + this.sampleCount +
            ' · 历史 ' + this.historyLimitSummary + ' · Pin ' + this.pinCount)
            .fontSize(11)
            .fontColor('#8fa2ba')
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 10 })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 6 })

      Text(this.status)
        .fontSize(11)
        .fontColor(this.status.indexOf('失败') >= 0 || this.status.indexOf('上限') >= 0 ?
          '#f87171' : '#7dd3fc')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .padding({ left: 14, right: 14, bottom: 6 })

      Row({ space: 8 }) {
        Text('采集选项 · ' + modeLabel(parseMode(this.optionMode)) + ' / ' +
          granularityLabel(parseGranularity(this.optionGranularity)) + ' / 历史 ' +
          this.historyLimitSummary + (this.optionsExpanded ? ' ▴' : ' ▾'))
          .fontSize(12)
          .fontColor('#cbd5e1')
          .backgroundColor('#111c2e')
          .borderRadius(9)
          .padding({ left: 10, right: 10, top: 7, bottom: 7 })
          .onClick(() => {
            this.toggleOptionsPanel();
          })
        Text('时钟源 ' + this.optionClockLabel)
          .fontSize(10)
          .fontColor('#8fa2ba')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 })

      if (this.optionsExpanded) {
        Column() {
          Scroll() {
            Column() {
              Text('采集模式')
                .fontSize(11)
                .fontColor(MUTED_COLOR)
                .width('100%')
              Row({ space: 6 }) {
                this.optionChip('单步 Step', this.optionMode === 'step', 0)
                this.optionChip('实时 Real-time', this.optionMode === 'real-time', 1)
                this.optionChip('时钟 Clock', this.optionMode === 'clock', 2)
              }
              .width('100%')
              .margin({ top: 4 })

              Text('粒度')
                .fontSize(11)
                .fontColor(MUTED_COLOR)
                .width('100%')
                .margin({ top: 8 })
              Row({ space: 6 }) {
                this.optionChip('粗略 Coarse', this.optionGranularity === 'coarse', 3)
                this.optionChip('精细 Fine', this.optionGranularity === 'fine', 4)
              }
              .width('100%')
              .margin({ top: 4 })

              Text('时钟源 · ' + this.optionClockLabel)
                .fontSize(11)
                .fontColor(MUTED_COLOR)
                .width('100%')
                .margin({ top: 8 })
              if (this.clockItems.length === 0) {
                Text('当前电路没有 Clock 组件')
                  .fontSize(11)
                  .fontColor('#64748b')
                  .width('100%')
                  .margin({ top: 4 })
              } else {
                Scroll() {
                  Row({ space: 6 }) {
                    ForEach(this.clockItems, (item: ClockOptionItem) => {
                      Text(item.label)
                        .fontSize(11)
                        .fontColor(item.id === this.optionClockId ? '#04121f' : '#cbd5e1')
                        .backgroundColor(item.id === this.optionClockId ? '#38bdf8' : '#16233a')
                        .borderRadius(7)
                        .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                        .onClick(() => {
                          this.chooseClockSource(item.id);
                        })
                    }, (item: ClockOptionItem) => item.id)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
                .margin({ top: 4 })
              }

              if (this.optionMode === 'clock') {
                Text('时钟判据')
                  .fontSize(11)
                  .fontColor(MUTED_COLOR)
                  .width('100%')
                  .margin({ top: 8 })
                Scroll() {
                  Row({ space: 6 }) {
                    this.optionChip('双沿', this.optionDiscipline === 'dual', 5)
                    this.optionChip('上升沿', this.optionDiscipline === 'rising', 6)
                    this.optionChip('下降沿', this.optionDiscipline === 'falling', 7)
                    this.optionChip('高电平', this.optionDiscipline === 'high', 8)
                    this.optionChip('低电平', this.optionDiscipline === 'low', 9)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
                .margin({ top: 4 })
              }

              Row({ space: 6 }) {
                Text('步长')
                  .fontSize(11)
                  .fontColor(MUTED_COLOR)
                TextInput({ text: this.optionTimeScaleText })
                  .fontSize(11)
                  .fontColor('#e2e8f0')
                  .backgroundColor('#0b1422')
                  .borderRadius(7)
                  .width(52)
                  .height(30)
                  .padding({ left: 6, right: 6 })
                  .onChange((value: string) => {
                    this.onTimeScaleChange(value);
                  })
                Text('tick · 门延迟')
                  .fontSize(11)
                  .fontColor(MUTED_COLOR)
                TextInput({ text: this.optionGateDelayText })
                  .fontSize(11)
                  .fontColor('#e2e8f0')
                  .backgroundColor('#0b1422')
                  .borderRadius(7)
                  .width(52)
                  .height(30)
                  .padding({ left: 6, right: 6 })
                  .onChange((value: string) => {
                    this.onGateDelayChange(value);
                  })
                Text('应用')
                  .fontSize(11)
                  .fontColor('#7dd3fc')
                  .backgroundColor('#16233a')
                  .borderRadius(7)
                  .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.onOptionAction(10);
                  })
              }
              .width('100%')
              .margin({ top: 8 })

              Row({ space: 6 }) {
                Text('历史上限')
                  .fontSize(11)
                  .fontColor(MUTED_COLOR)
                TextInput({ text: this.optionHistoryText })
                  .fontSize(11)
                  .fontColor('#e2e8f0')
                  .backgroundColor('#0b1422')
                  .borderRadius(7)
                  .width(72)
                  .height(30)
                  .padding({ left: 6, right: 6 })
                  .onChange((value: string) => {
                    this.onHistoryTextChange(value);
                  })
                Text('应用')
                  .fontSize(11)
                  .fontColor('#7dd3fc')
                  .backgroundColor('#16233a')
                  .borderRadius(7)
                  .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.onOptionAction(11);
                  })
                Text('0 = 不限，' + MIN_HISTORY_LIMIT + '..' + MAX_HISTORY_LIMIT)
                  .fontSize(10)
                  .fontColor('#64748b')
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .margin({ top: 8 })

              if (this.optionError.length > 0) {
                Text(this.optionError)
                  .fontSize(11)
                  .fontColor('#f87171')
                  .width('100%')
                  .margin({ top: 6 })
              }
              Text('更改采集选项会保留已有轨迹、信号选择、过滤与时间游标')
                .fontSize(10)
                .fontColor('#64748b')
                .width('100%')
                .margin({ top: 6 })
            }
            .width('100%')
          }
          .scrollBar(BarState.Auto)
          .height(230)
          .width('100%')
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .backgroundColor(ROW_ODD_COLOR)
        .borderRadius(10)
        .margin({ left: 12, right: 12, bottom: 6 })
      }

      Row({ space: 8 }) {
        Text('信号选择 · 可见 ' + this.visibleCount + ' / 选中 ' + this.selectedCount +
          ' / 共 ' + this.pinCount + (this.signalsExpanded ? ' ▴' : ' ▾'))
          .fontSize(12)
          .fontColor('#cbd5e1')
          .backgroundColor('#111c2e')
          .borderRadius(9)
          .padding({ left: 10, right: 10, top: 7, bottom: 7 })
          .onClick(() => {
            this.toggleSignalPanel();
          })
        if (this.filterText.trim().length > 0) {
          Text('过滤：' + ChronogramPanel.trimLabel(this.filterText.trim(), 14))
            .fontSize(11)
            .fontColor('#7dd3fc')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 })

      if (this.signalsExpanded) {
        Column() {
          Column() {
            Row({ space: 6 }) {
              Text('全选')
                .fontSize(11)
                .fontColor('#cbd5e1')
                .backgroundColor('#16233a')
                .borderRadius(7)
                .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                .onClick(() => {
                  this.selectAllSignals();
                })
              Text('全不选')
                .fontSize(11)
                .fontColor('#cbd5e1')
                .backgroundColor('#16233a')
                .borderRadius(7)
                .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                .onClick(() => {
                  this.selectNoSignals();
                })
              TextInput({ text: this.filterText, placeholder: '按标签过滤' })
                .fontSize(12)
                .fontColor('#e2e8f0')
                .placeholderColor('#64748b')
                .backgroundColor('#0b1422')
                .borderRadius(8)
                .height(34)
                .layoutWeight(1)
                .padding({ left: 8, right: 8 })
                .onChange((value: string) => {
                  this.setFilter(value);
                })
              Text('清空过滤')
                .fontSize(11)
                .fontColor(this.filterText.length > 0 ? '#7dd3fc' : '#475569')
                .backgroundColor('#16233a')
                .borderRadius(7)
                .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                .onClick(() => {
                  this.setFilter('');
                })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 8, bottom: 6 })

            if (this.rows.length === 0) {
              Text('电路中没有 Pin')
                .fontSize(11)
                .fontColor(MUTED_COLOR)
                .width('100%')
                .padding({ left: 10, right: 10, top: 8, bottom: 12 })
            } else if (this.signalItems.length === 0) {
              Text('没有匹配「' + this.filterText.trim() + '」的信号，清空过滤可恢复')
                .fontSize(11)
                .fontColor(MUTED_COLOR)
                .width('100%')
                .padding({ left: 10, right: 10, top: 8, bottom: 12 })
            } else {
              Scroll() {
                Column() {
                  ForEach(this.signalItems, (item: SignalPanelItem) => {
                    Row() {
                      Text(item.selected ? '☑' : '☐')
                        .fontSize(15)
                        .fontColor(item.selected ? '#38bdf8' : '#64748b')
                        .width(22)
                      Text((item.output ? '▸ ' : '◂ ') + item.label)
                        .fontSize(12)
                        .fontColor(item.selected ? '#e2e8f0' : '#94a3b8')
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(item.width + ' bit')
                        .fontSize(10)
                        .fontColor('#64748b')
                    }
                    .width('100%')
                    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                    .backgroundColor(item.selected ? '#111c2e' : '#0b1220')
                    .onClick(() => {
                      this.toggleSignal(item.index);
                    })
                  }, (item: SignalPanelItem) => item.index.toString() + (item.selected ? 's' : 'n'))
                }
                .width('100%')
              }
              .scrollBar(BarState.Auto)
              .width('100%')
              .height(112)
            }
          }
          .width('100%')
          .backgroundColor(ROW_ODD_COLOR)
          .borderRadius(10)
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 6 })
      }

      Canvas(this.canvasCtx)
        .width('100%')
        .layoutWeight(1)
        .backgroundColor(BACKGROUND_COLOR)
        .onReady(() => {
          this.ready = true;
          this.redraw();
        })
        .onTouch((event: TouchEvent) => {
          this.handleTouch(event);
        })

      if (this.cursorTick >= 0) {
        Column() {
          Text('时间游标 tick ' + this.cursorTick + ' · ' + this.cursorTick + ' ms')
            .fontSize(11)
            .fontColor(CURSOR_COLOR)
            .width('100%')
          if (this.cursorItems.length === 0) {
            Text('当前没有可见信号')
              .fontSize(11)
              .fontColor(MUTED_COLOR)
              .width('100%')
              .margin({ top: 3 })
          } else {
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.cursorItems, (item: CursorValueItem) => {
                  Text(item.label + ' = ' + item.value)
                    .fontSize(11)
                    .fontColor(ChronogramPanel.valueColor(item.width, item.value))
                    .backgroundColor('#111c2e')
                    .borderRadius(6)
                    .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                }, (item: CursorValueItem) => item.index.toString() + ':' + item.value)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
            .margin({ top: 4 })
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 4, bottom: 2 })
      } else {
        Text('点击或拖动波形区域可设置时间游标')
          .fontSize(10)
          .fontColor('#64748b')
          .width('100%')
          .padding({ left: 14, right: 14, top: 2, bottom: 2 })
      }

      Row({ space: 6 }) {
        this.controlButton(this.running ? '暂停' : '开始', 0)
        this.controlButton('单步', 1)
        this.controlButton('清空', 2)
        this.controlButton('最新', 5)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8 })

      Row({ space: 6 }) {
        this.controlButton('−', 3)
        Text(this.zoomText)
          .fontSize(11)
          .fontColor(MUTED_COLOR)
          .textAlign(TextAlign.Center)
          .width(76)
          .padding({ top: 8, bottom: 8 })
        this.controlButton('+', 4)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 6 })

      Row({ space: 6 }) {
        this.controlButton('导出 CSV', 6)
        this.controlButton('导出 WaveDrom', 7)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 6, bottom: 10 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0b1220')
  }
}
