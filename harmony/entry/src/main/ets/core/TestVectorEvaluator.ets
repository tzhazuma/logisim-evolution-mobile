/**
 * Logisim Mobile - test vector execution over ExpandedProjectMapper,
 * Simulator and TimedSimulation.
 *
 * Mirrors upstream circuit/TestVectorEvaluator.java:
 *   - columns bind to circuit Pins (by label) or Clocks (by label, or <clk>
 *     when the Clock has no label)
 *   - input Pins are driven from the row; output Pins and Clocks are compared
 *   - combinational rows (seq == 0) and the first row of a <set>/<seq> run
 *     reset the circuit; later sequential rows advance the clock and keep state
 *   - <DC> columns skip comparison; <FLOAT>/Z require an all-unknown value;
 *     X bits are compatible with any non-error bit; E requires E
 *   - oscillation on a compared net reports E and fails the row
 *
 * Every row yields a report with per-cell expected/actual text and mismatch
 * details. runNext() executes one row so a UI can interleave stopping.
 */

import { CircProject } from './CircProject';
import {
  CircuitMappingResult,
  MappedComponent,
  MappedPort,
  MappedWiringState,
  PinBinding
} from './CircSimulationMapper';
import { mapExpandedProject } from './ExpandedProjectMapper';
import { SimulationResult } from './Simulator';
import {
  isAllUnknown,
  TestVector,
  TestVectorCell,
  TestVectorColumn,
  TestVectorError,
  TestVectorRow,
  valuesCompatible
} from './TestVectorModel';
import { TimedSimulation, TimedSnapshot } from './TimedSimulation';
import { Value } from './Value';
import { ClockState } from './WiringStateComponents';

export enum TestVectorRowStatus {
  Pending = 'pending',
  Pass = 'pass',
  Fail = 'fail',
  Error = 'error'
}

export enum TestVectorBindingKind {
  InputPin = 'input',
  OutputPin = 'output',
  Clock = 'clock'
}

export class TestVectorBinding {
  readonly columnIndex: number;
  readonly columnName: string;
  readonly width: number;
  readonly kind: TestVectorBindingKind;
  readonly componentId: string;

  constructor(columnIndex: number, columnName: string, width: number,
    kind: TestVectorBindingKind, componentId: string) {
    this.columnIndex = columnIndex;
    this.columnName = columnName;
    this.width = width;
    this.kind = kind;
    this.componentId = componentId;
  }

  isInput(): boolean {
    return this.kind === TestVectorBindingKind.InputPin;
  }

  isOutput(): boolean {
    return this.kind === TestVectorBindingKind.OutputPin;
  }

  isClock(): boolean {
    return this.kind === TestVectorBindingKind.Clock;
  }
}

export class TestVectorMismatch {
  readonly columnIndex: number;
  readonly columnName: string;
  readonly expected: string;
  readonly actual: string;
  readonly reason: string;
  readonly oscillating: boolean;

  constructor(columnIndex: number, columnName: string, expected: string,
    actual: string, reason: string, oscillating: boolean) {
    this.columnIndex = columnIndex;
    this.columnName = columnName;
    this.expected = expected;
    this.actual = actual;
    this.reason = reason;
    this.oscillating = oscillating;
  }
}

export class TestVectorCellReport {
  readonly columnName: string;
  readonly expected: string;
  readonly actual: string;
  readonly compared: boolean;
  readonly pass: boolean;

  constructor(columnName: string, expected: string, actual: string,
    compared: boolean, pass: boolean) {
    this.columnName = columnName;
    this.expected = expected;
    this.actual = actual;
    this.compared = compared;
    this.pass = pass;
  }
}

export class TestVectorRowReport {
  readonly rowIndex: number;
  readonly lineNumber: number;
  readonly set: number;
  readonly seq: number;
  readonly status: TestVectorRowStatus;
  readonly cells: TestVectorCellReport[];
  readonly mismatches: TestVectorMismatch[];
  readonly errorMessage: string;

  constructor(rowIndex: number, lineNumber: number, set: number, seq: number,
    status: TestVectorRowStatus, cells: TestVectorCellReport[],
    mismatches: TestVectorMismatch[], errorMessage: string) {
    this.rowIndex = rowIndex;
    this.lineNumber = lineNumber;
    this.set = set;
    this.seq = seq;
    this.status = status;
    this.cells = cells.slice();
    this.mismatches = mismatches.slice();
    this.errorMessage = errorMessage;
  }
}

export class TestVectorSummary {
  readonly total: number;
  readonly pass: number;
  readonly fail: number;
  readonly error: number;
  readonly pending: number;
  readonly stopped: boolean;

  constructor(total: number, pass: number, fail: number, error: number,
    pending: number, stopped: boolean) {
    this.total = total;
    this.pass = pass;
    this.fail = fail;
    this.error = error;
    this.pending = pending;
    this.stopped = stopped;
  }
}

function describeError(err: Object): string {
  const error: Error = err as Error;
  if (error !== null && error !== undefined && error.message !== undefined &&
    error.message.length > 0) {
    return error.message;
  }
  return String(err);
}

function findPinByComponentId(mapping: CircuitMappingResult,
  componentId: string): PinBinding | null {
  for (let i: number = 0; i < mapping.pins.length; i++) {
    if (mapping.pins[i].componentId === componentId) {
      return mapping.pins[i];
    }
  }
  return null;
}

function pendingCells(vector: TestVector, row: TestVectorRow): TestVectorCellReport[] {
  const cells: TestVectorCellReport[] = new Array<TestVectorCellReport>(vector.columns.length);
  for (let i: number = 0; i < vector.columns.length; i++) {
    const column: TestVectorColumn = vector.columns[i];
    cells[i] = new TestVectorCellReport(column.name, row.cells[i].token, '', false, true);
  }
  return cells;
}

export class TestVectorRunner {
  private readonly project: CircProject;
  private readonly targetName: string;
  private readonly vector: TestVector;
  private readonly bindings: TestVectorBinding[];
  private readonly rowReports: TestVectorRowReport[];

  private mapping: CircuitMappingResult | null = null;
  private timed: TimedSimulation | null = null;
  private snapshot: TimedSnapshot | null = null;
  private currentSet: number = -1;
  private currentSeq: number = 0;
  private nextRow: number = 0;
  private stopRequested: boolean = false;

  constructor(project: CircProject, circuitName: string, vector: TestVector) {
    if (project === null || project === undefined) {
      throw new TestVectorError('未提供电路项目');
    }
    if (vector === null || vector === undefined) {
      throw new TestVectorError('未提供测试向量');
    }
    let target: string = circuitName;
    if (target.length === 0) {
      target = project.mainName;
    }
    if (target.length === 0 || project.circuit(target) === null) {
      throw new TestVectorError('找不到电路 "' + target + '"');
    }
    this.project = project;
    this.targetName = target;
    this.vector = vector;

    let prepared: CircuitMappingResult;
    try {
      prepared = mapExpandedProject(project, target);
    } catch (err) {
      throw new TestVectorError('映射电路失败：' + describeError(err));
    }
    this.bindings = TestVectorRunner.resolveBindings(prepared, vector);
    TestVectorRunner.validateInputCells(vector, this.bindings);
    this.rowReports = new Array<TestVectorRowReport>(vector.rows.length);
    for (let i: number = 0; i < vector.rows.length; i++) {
      this.rowReports[i] = TestVectorRunner.pendingReport(vector, vector.rows[i]);
    }
  }

  circuitName(): string {
    return this.targetName;
  }

  getVector(): TestVector {
    return this.vector;
  }

  getBindings(): TestVectorBinding[] {
    return this.bindings.slice();
  }

  getReports(): TestVectorRowReport[] {
    return this.rowReports.slice();
  }

  getReport(index: number): TestVectorRowReport {
    if (!Number.isInteger(index) || index < 0 || index >= this.rowReports.length) {
      throw new TestVectorError('行索引越界: ' + index);
    }
    return this.rowReports[index];
  }

  getNextRow(): number {
    return this.nextRow;
  }

  isDone(): boolean {
    return this.nextRow >= this.vector.rows.length;
  }

  isStopped(): boolean {
    return this.stopRequested;
  }

  requestStop(): void {
    this.stopRequested = true;
  }

  /** Clears all results and discards the live simulation state. */
  reset(): void {
    this.stopRequested = false;
    this.nextRow = 0;
    this.mapping = null;
    this.timed = null;
    this.snapshot = null;
    this.currentSet = -1;
    this.currentSeq = 0;
    for (let i: number = 0; i < this.vector.rows.length; i++) {
      this.rowReports[i] = TestVectorRunner.pendingReport(this.vector, this.vector.rows[i]);
    }
  }

  /** Executes at most one pending row. Returns true when no pending rows remain. */
  runNext(): boolean {
    if (this.stopRequested || this.nextRow >= this.vector.rows.length) {
      return this.isDone();
    }
    const rowIndex: number = this.nextRow;
    const row: TestVectorRow = this.vector.rows[rowIndex];
    this.nextRow += 1;
    this.rowReports[rowIndex] = this.executeRow(row);
    return this.isDone();
  }

  /** Executes all remaining rows synchronously unless stopped. */
  runAll(): TestVectorSummary {
    while (!this.stopRequested && this.nextRow < this.vector.rows.length) {
      this.runNext();
    }
    return this.summary();
  }

  summary(): TestVectorSummary {
    let pass: number = 0;
    let fail: number = 0;
    let error: number = 0;
    let pending: number = 0;
    for (let i: number = 0; i < this.rowReports.length; i++) {
      const status: TestVectorRowStatus = this.rowReports[i].status;
      if (status === TestVectorRowStatus.Pass) {
        pass += 1;
      } else if (status === TestVectorRowStatus.Fail) {
        fail += 1;
      } else if (status === TestVectorRowStatus.Error) {
        error += 1;
      } else {
        pending += 1;
      }
    }
    return new TestVectorSummary(this.rowReports.length, pass, fail, error,
      pending, this.stopRequested && pending > 0);
  }

  private static pendingReport(vector: TestVector,
    row: TestVectorRow): TestVectorRowReport {
    return new TestVectorRowReport(row.index, row.lineNumber, row.set, row.seq,
      TestVectorRowStatus.Pending, pendingCells(vector, row), [], '');
  }

  private static resolveBindings(mapping: CircuitMappingResult,
    vector: TestVector): TestVectorBinding[] {
    const bindings: TestVectorBinding[] = new Array<TestVectorBinding>(vector.columns.length);
    for (let i: number = 0; i < vector.columns.length; i++) {
      const column: TestVectorColumn = vector.columns[i];
      let foundPin: PinBinding | null = null;
      for (let p: number = 0; p < mapping.pins.length; p++) {
        if (mapping.pins[p].label === column.name) {
          foundPin = mapping.pins[p];
          break;
        }
      }
      if (foundPin !== null) {
        if (foundPin.width !== column.width) {
          throw new TestVectorError('测试向量列 "' + column.name + '" 宽度为 ' +
            column.width + '，但电路 Pin 宽度为 ' + foundPin.width);
        }
        bindings[i] = new TestVectorBinding(i, column.name, column.width,
          foundPin.output ? TestVectorBindingKind.OutputPin :
            TestVectorBindingKind.InputPin, foundPin.componentId);
        continue;
      }

      let clockId: string = '';
      for (let w: number = 0; w < mapping.wiringStates.length; w++) {
        const entry: MappedWiringState = mapping.wiringStates[w];
        if (mapping.clockStateById(entry.componentId) === null) {
          continue;
        }
        const label: string = entry.label;
        const matches: boolean = column.name === label ||
          (label.length === 0 && column.name.toLowerCase() === '<clk>');
        if (matches) {
          clockId = entry.componentId;
          break;
        }
      }
      if (clockId.length === 0) {
        throw new TestVectorError('测试向量列 "' + column.name +
          '" 找不到同名的 Pin 或 Clock');
      }
      if (column.width !== 1) {
        throw new TestVectorError('测试向量列 "' + column.name +
          '" 绑定了 Clock，但声明宽度为 ' + column.width + '（Clock 宽度必须为 1）');
      }
      bindings[i] = new TestVectorBinding(i, column.name, 1,
        TestVectorBindingKind.Clock, clockId);
    }
    return bindings;
  }

  private static validateInputCells(vector: TestVector,
    bindings: TestVectorBinding[]): void {
    for (let r: number = 0; r < vector.rows.length; r++) {
      const row: TestVectorRow = vector.rows[r];
      for (let c: number = 0; c < bindings.length; c++) {
        if (!bindings[c].isInput()) {
          continue;
        }
        const cell: TestVectorCell = row.cells[c];
        if (!cell.value.isFullyDefined()) {
          throw new TestVectorError('第 ' + row.lineNumber + ' 行，输入列 "' +
            bindings[c].columnName + '" 的值 "' + cell.token +
            '" 无法驱动（输入引脚仅支持确定的 0/1）');
        }
      }
    }
  }

  private resetSimulation(): void {
    const mapping: CircuitMappingResult =
      mapExpandedProject(this.project, this.targetName);
    const timed: TimedSimulation = new TimedSimulation(mapping);
    const snapshot: TimedSnapshot = timed.resetTime();
    this.mapping = mapping;
    this.timed = timed;
    this.snapshot = snapshot;
  }

  private static clockHalfStepTicks(mapping: CircuitMappingResult): number {
    let best: number = 0;
    for (let i: number = 0; i < mapping.wiringStates.length; i++) {
      const entry: MappedWiringState = mapping.wiringStates[i];
      const clock: ClockState | null = mapping.clockStateById(entry.componentId);
      if (clock !== null) {
        const half: number = Math.max(1, Math.floor(clock.getPeriodTicks() / 2));
        if (best === 0 || half < best) {
          best = half;
        }
      }
    }
    return best;
  }

  private executeRow(row: TestVectorRow): TestVectorRowReport {
    const pending: TestVectorCellReport[] = pendingCells(this.vector, row);
    try {
      const shouldReset: boolean = row.seq === 0 || this.currentSeq === 0 ||
        row.set !== this.currentSet;
      this.currentSet = row.set;
      this.currentSeq = row.seq;

      if (shouldReset || this.mapping === null || this.timed === null) {
        this.resetSimulation();
      } else {
        const delta: number = TestVectorRunner.clockHalfStepTicks(this.mapping);
        if (delta > 0 && this.timed !== null) {
          this.snapshot = this.timed.advanceTime(delta, delta);
        }
      }

      const mapping: CircuitMappingResult | null = this.mapping;
      const timed: TimedSimulation | null = this.timed;
      if (mapping === null || timed === null) {
        throw new TestVectorError('仿真状态未初始化');
      }

      for (let c: number = 0; c < this.bindings.length; c++) {
        const binding: TestVectorBinding = this.bindings[c];
        if (!binding.isInput()) {
          continue;
        }
        const pin: PinBinding | null =
          findPinByComponentId(mapping, binding.componentId);
        if (pin === null) {
          throw new TestVectorError('找不到输入引脚组件 "' + binding.componentId + '"');
        }
        const cell: TestVectorCell = row.cells[c];
        const bits: boolean[] = new Array<boolean>(binding.width);
        for (let b: number = 0; b < binding.width; b++) {
          bits[b] = cell.value.get(b).equals(Value.TRUE);
        }
        pin.setState(bits);
      }

      const snapshot: TimedSnapshot = timed.simulate();
      this.snapshot = snapshot;
      const result: SimulationResult = snapshot.result;

      const cells: TestVectorCellReport[] = new Array<TestVectorCellReport>(this.bindings.length);
      const mismatches: TestVectorMismatch[] = [];
      for (let c: number = 0; c < this.bindings.length; c++) {
        const binding: TestVectorBinding = this.bindings[c];
        const column: TestVectorColumn = this.vector.columns[c];
        const cell: TestVectorCell = row.cells[c];
        if (binding.isInput()) {
          cells[c] = new TestVectorCellReport(column.name, cell.token, cell.token,
            false, true);
          continue;
        }

        let computed: Value = Value.unknown(binding.width);
        let oscillating: boolean = false;
        const component: MappedComponent | null = mapping.component(binding.componentId);
        if (component !== null) {
          const port: MappedPort | null = component.portByUpstream(0);
          if (port !== null && port.netId >= 0) {
            const value: Value | undefined = result.values.get(port.netId);
            if (result.oscillatingNetIds.indexOf(port.netId) >= 0) {
              oscillating = true;
              computed = Value.error(binding.width);
            } else if (value === undefined) {
              computed = Value.unknown(binding.width);
            } else if (value.width() !== binding.width) {
              computed = Value.error(binding.width);
            } else {
              computed = value;
            }
          }
        }
        const actualText: string = computed.toBinaryString();
        let compared: boolean = true;
        let passed: boolean = true;
        let reason: string = '';
        if (cell.isDontCare()) {
          compared = false;
        } else if (oscillating) {
          passed = false;
          reason = '发生振荡，期望 ' + cell.token + '，实际 ' + actualText;
        } else if (cell.isFloating()) {
          if (!isAllUnknown(computed)) {
            passed = false;
            reason = '期望高阻/未知 (X/Z)，实际 ' + actualText;
          }
        } else if (!valuesCompatible(cell.value, computed)) {
          passed = false;
          reason = '期望 ' + cell.token + '，实际 ' + actualText;
        }
        cells[c] = new TestVectorCellReport(column.name, cell.token, actualText,
          compared, passed);
        if (!passed) {
          mismatches.push(new TestVectorMismatch(c, column.name, cell.token,
            actualText, reason, oscillating));
        }
      }
      const status: TestVectorRowStatus = mismatches.length === 0 ?
        TestVectorRowStatus.Pass : TestVectorRowStatus.Fail;
      return new TestVectorRowReport(row.index, row.lineNumber, row.set, row.seq,
        status, cells, mismatches, '');
    } catch (err) {
      return new TestVectorRowReport(row.index, row.lineNumber, row.set, row.seq,
        TestVectorRowStatus.Error, pending, [],
        '执行失败：' + describeError(err));
    }
  }
}
