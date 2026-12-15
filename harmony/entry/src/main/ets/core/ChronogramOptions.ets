/**
 * Logisim Mobile - Chronogram acquisition options and sampling policy.
 *
 * Mirrors the option model of Logisim-evolution's gui/log Model and
 * OptionsPanel: Step / Real-time / Clock acquisition modes, Coarse / Fine
 * granularity, clock discipline and a bounded per-signal history length.
 * Pure helpers keep validation and sampling decisions testable outside ArkUI.
 */

export enum AcquisitionMode {
  Step = 'step',
  RealTime = 'real-time',
  Clock = 'clock'
}

export enum Granularity {
  Coarse = 'coarse',
  Fine = 'fine'
}

export enum ClockDiscipline {
  Dual = 'dual',
  Rising = 'rising',
  Falling = 'falling',
  High = 'high',
  Low = 'low'
}

export interface ChronogramOptions {
  mode: AcquisitionMode;
  granularity: Granularity;
  /** Simulated ticks per step / per real second / per clock tick. */
  timeScale: number;
  /** Simulated ticks for a transient step in fine-grained capture. */
  gateDelay: number;
  /** Component id of the selected clock source; empty when none is available. */
  clockSourceId: string;
  clockDiscipline: ClockDiscipline;
  /** 0 means unlimited; otherwise the retained history per signal. */
  historyLimit: number;
}

export interface ClockSourceOption {
  id: string;
  label: string;
}

export interface HistoryLimitResult {
  valid: boolean;
  value: number;
  error: string;
}

export interface IntOptionResult {
  valid: boolean;
  value: number;
  error: string;
}

export interface RealTimeAdvance {
  ticks: number;
  remainder: number;
}

export const MIN_HISTORY_LIMIT: number = 10;
export const MAX_HISTORY_LIMIT: number = 1000000;
export const DEFAULT_HISTORY_LIMIT: number = 400;
export const UNLIMITED_HISTORY_LIMIT: number = 0;
export const MAX_UNLIMITED_SAMPLES: number = 100000;
export const MIN_TIME_SCALE: number = 1;
export const MAX_TIME_SCALE: number = 100000;
export const MIN_GATE_DELAY: number = 1;
export const MAX_GATE_DELAY: number = 100000;
export const DEFAULT_TIME_SCALE: number = 5;
export const DEFAULT_GATE_DELAY: number = 1;

export function createDefaultOptions(): ChronogramOptions {
  const options: ChronogramOptions = {
    mode: AcquisitionMode.Step,
    granularity: Granularity.Coarse,
    timeScale: DEFAULT_TIME_SCALE,
    gateDelay: DEFAULT_GATE_DELAY,
    clockSourceId: '',
    clockDiscipline: ClockDiscipline.Dual,
    historyLimit: DEFAULT_HISTORY_LIMIT
  };
  return options;
}

export function copyOptions(options: ChronogramOptions): ChronogramOptions {
  const copy: ChronogramOptions = {
    mode: options.mode,
    granularity: options.granularity,
    timeScale: options.timeScale,
    gateDelay: options.gateDelay,
    clockSourceId: options.clockSourceId,
    clockDiscipline: options.clockDiscipline,
    historyLimit: options.historyLimit
  };
  return copy;
}

export function parseMode(raw: string): AcquisitionMode {
  if (raw === AcquisitionMode.RealTime) {
    return AcquisitionMode.RealTime;
  }
  if (raw === AcquisitionMode.Clock) {
    return AcquisitionMode.Clock;
  }
  return AcquisitionMode.Step;
}

export function parseGranularity(raw: string): Granularity {
  return raw === Granularity.Fine ? Granularity.Fine : Granularity.Coarse;
}

export function parseDiscipline(raw: string): ClockDiscipline {
  if (raw === ClockDiscipline.Rising) {
    return ClockDiscipline.Rising;
  }
  if (raw === ClockDiscipline.Falling) {
    return ClockDiscipline.Falling;
  }
  if (raw === ClockDiscipline.High) {
    return ClockDiscipline.High;
  }
  if (raw === ClockDiscipline.Low) {
    return ClockDiscipline.Low;
  }
  return ClockDiscipline.Dual;
}

export function modeLabel(mode: AcquisitionMode): string {
  if (mode === AcquisitionMode.RealTime) {
    return '实时';
  }
  if (mode === AcquisitionMode.Clock) {
    return '时钟';
  }
  return '单步';
}

export function granularityLabel(granularity: Granularity): string {
  return granularity === Granularity.Fine ? '精细' : '粗略';
}

export function disciplineLabel(discipline: ClockDiscipline): string {
  if (discipline === ClockDiscipline.Rising) {
    return '上升沿';
  }
  if (discipline === ClockDiscipline.Falling) {
    return '下降沿';
  }
  if (discipline === ClockDiscipline.High) {
    return '高电平';
  }
  if (discipline === ClockDiscipline.Low) {
    return '低电平';
  }
  return '双沿';
}

function isAllDigits(text: string): boolean {
  if (text.length === 0) {
    return false;
  }
  for (let i: number = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  return true;
}

/** Validates and parses the history-limit text field used by the panel. */
export function parseHistoryLimit(raw: string): HistoryLimitResult {
  const text: string = raw.trim();
  if (text.length === 0) {
    const empty: HistoryLimitResult = {
      valid: false,
      value: DEFAULT_HISTORY_LIMIT,
      error: '历史上限不能为空'
    };
    return empty;
  }
  if (text === '0' || text === '无限' || text === 'unlimited') {
    const unlimited: HistoryLimitResult = {
      valid: true,
      value: UNLIMITED_HISTORY_LIMIT,
      error: ''
    };
    return unlimited;
  }
  if (!isAllDigits(text)) {
    const bad: HistoryLimitResult = {
      valid: false,
      value: DEFAULT_HISTORY_LIMIT,
      error: '历史上限必须是非负整数'
    };
    return bad;
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value)) {
    const huge: HistoryLimitResult = {
      valid: false,
      value: DEFAULT_HISTORY_LIMIT,
      error: '历史上限超出整数范围'
    };
    return huge;
  }
  if (value < MIN_HISTORY_LIMIT) {
    const low: HistoryLimitResult = {
      valid: false,
      value: DEFAULT_HISTORY_LIMIT,
      error: '历史上限至少为 ' + MIN_HISTORY_LIMIT + '（0 表示不限）'
    };
    return low;
  }
  if (value > MAX_HISTORY_LIMIT) {
    const high: HistoryLimitResult = {
      valid: false,
      value: DEFAULT_HISTORY_LIMIT,
      error: '历史上限不能超过 ' + MAX_HISTORY_LIMIT
    };
    return high;
  }
  const ok: HistoryLimitResult = { valid: true, value: value, error: '' };
  return ok;
}

/** Validates a positive integer option (time scale or gate delay). */
export function parsePositiveInt(raw: string, minimum: number, maximum: number,
  name: string): IntOptionResult {
  const text: string = raw.trim();
  if (text.length === 0) {
    const empty: IntOptionResult = {
      valid: false,
      value: minimum,
      error: name + '不能为空'
    };
    return empty;
  }
  if (!isAllDigits(text)) {
    const bad: IntOptionResult = {
      valid: false,
      value: minimum,
      error: name + '必须是非负整数'
    };
    return bad;
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value) || value < minimum || value > maximum) {
    const range: IntOptionResult = {
      valid: false,
      value: minimum,
      error: name + '必须在 ' + minimum + '..' + maximum + ' 之间'
    };
    return range;
  }
  const ok: IntOptionResult = { valid: true, value: value, error: '' };
  return ok;
}

export function validateHistoryLimit(limit: number): string {
  if (!Number.isSafeInteger(limit) || limit < 0) {
    return '历史上限必须是非负整数';
  }
  if (limit === UNLIMITED_HISTORY_LIMIT) {
    return '';
  }
  if (limit < MIN_HISTORY_LIMIT) {
    return '历史上限至少为 ' + MIN_HISTORY_LIMIT;
  }
  if (limit > MAX_HISTORY_LIMIT) {
    return '历史上限不能超过 ' + MAX_HISTORY_LIMIT;
  }
  return '';
}

/** Capacity for SignalTrace; bounded mode reserves limit samples per signal. */
export function traceCapacityFor(signalCount: number, historyLimit: number): number {
  if (historyLimit === UNLIMITED_HISTORY_LIMIT) {
    return MAX_UNLIMITED_SAMPLES;
  }
  const perSignal: number = historyLimit > 0 ? historyLimit : DEFAULT_HISTORY_LIMIT;
  return Math.max(1, Math.max(1, signalCount) * perSignal);
}

export function historyLimitLabel(limit: number): string {
  return limit === UNLIMITED_HISTORY_LIMIT ? '不限' : String(limit);
}

/** Splits a step into equal gate-delay captures in fine mode. */
export function stepSubSteps(options: ChronogramOptions): number[] {
  const total: number = Math.max(MIN_TIME_SCALE, options.timeScale);
  if (options.granularity !== Granularity.Fine) {
    return [total];
  }
  const gate: number = Math.max(MIN_GATE_DELAY, options.gateDelay);
  const out: number[] = [];
  let remaining: number = total;
  while (remaining > 0) {
    const chunk: number = remaining > gate ? gate : remaining;
    out.push(chunk);
    remaining -= chunk;
  }
  return out;
}

/**
 * Converts elapsed wall-clock milliseconds into simulated ticks at
 * `timeScale` ticks per second, carrying the fractional remainder forward.
 */
export class RealTimeAccumulator {
  private remainderTicks: number = 0;

  reset(): void {
    this.remainderTicks = 0;
  }

  add(elapsedMs: number, timeScale: number): RealTimeAdvance {
    const elapsed: number = elapsedMs > 0 ? elapsedMs : 0;
    const scale: number = timeScale > 0 ? timeScale : 1;
    const total: number = this.remainderTicks + elapsed * scale / 1000;
    const ticks: number = Math.floor(total);
    this.remainderTicks = total - ticks;
    const advance: RealTimeAdvance = { ticks: ticks, remainder: this.remainderTicks };
    return advance;
  }
}

/** Normalizes a four-state value to '0', '1', 'X' or 'E'. */
export function clockLevelText(valueText: string): string {
  const text: string = valueText.trim().toUpperCase();
  if (text === '1') {
    return '1';
  }
  if (text === '0') {
    return '0';
  }
  if (text === 'E') {
    return 'E';
  }
  return 'X';
}

/** True when a clock transition/level matches the selected discipline. */
export function clockTriggered(discipline: ClockDiscipline, beforeText: string,
  afterText: string): boolean {
  const before: string = clockLevelText(beforeText);
  const after: string = clockLevelText(afterText);
  if (before === 'X' || before === 'E' || after === 'X' || after === 'E') {
    return false;
  }
  if (discipline === ClockDiscipline.Rising) {
    return before === '0' && after === '1';
  }
  if (discipline === ClockDiscipline.Falling) {
    return before === '1' && after === '0';
  }
  if (discipline === ClockDiscipline.High) {
    return before !== '1' && after === '1';
  }
  if (discipline === ClockDiscipline.Low) {
    return before !== '0' && after === '0';
  }
  return before !== after;
}

/**
 * Whether a tick of the clock acquisition should record the snapshot.
 * Coarse mode records only at the selected clock event; fine mode records
 * every simulator tick so transient values inside a cycle are retained.
 */
export function shouldCaptureClock(options: ChronogramOptions, beforeText: string,
  afterText: string): boolean {
  if (options.granularity === Granularity.Fine) {
    return true;
  }
  return clockTriggered(options.clockDiscipline, beforeText, afterText);
}
