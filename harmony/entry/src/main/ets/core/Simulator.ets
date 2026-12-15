/**
 * Logisim Mobile - batched four-state simulation over Net and ComponentNode.
 *
 * The run is driven by an EventQueue: every net starts unknown and is offered
 * once, and each drained batch re-resolves its nets through Net.resolve, which
 * merges all drivers of a net. The components whose input nets changed are
 * then evaluated in id order. An output value that differs from the value it
 * drove before offers its net again with the output port delay, so each update
 * costs at least one tick. At most one event per net is pending at a time, as
 * in ClockGenerator; a skipped offer is still picked up by the pending event,
 * because the drained net is resolved from the current driven values. The
 * value carried by an event is only the best-known value at offer time; the
 * drain always resolves the net again.
 *
 * The loop stops when the queue is empty (converged) or after MAX_BATCHES
 * batches; nets still queued then are reported as oscillating. In the first
 * batch every component is evaluated, because a source has no input net that
 * would make it a sink of a changed net.
 */

import { ComponentNode } from './ComponentNode';
import { CircuitEvent } from './CircuitEvent';
import { Endpoint, Net } from './Net';
import { EventQueue } from './EventQueue';
import {
  SimulationOptionsConfig,
  UndefinedInputPolicy,
  applyUndefinedPolicy,
  defaultSimulationOptions,
  validateSimulationOptions
} from './SimulationOptions';
import { Value } from './Value';

/** Upper bound on the number of batches one run may execute. */
export const MAX_BATCHES: number = 1000;

/** Final values plus the nets that did not settle during a run. */
export class SimulationResult {
  readonly values: Map<number, Value>;
  readonly oscillatingNetIds: number[];
  readonly iterations: number;
  readonly limitExceeded: boolean;

  constructor(values: Map<number, Value>, oscillatingNetIds: number[],
    iterations: number, limitExceeded: boolean = false) {
    if (values === null || values === undefined) {
      throw new Error('SimulationResult values are missing');
    }
    if (!Number.isSafeInteger(iterations) || iterations < 0) {
      throw new Error('SimulationResult iterations must be a non-negative safe integer');
    }
    const copy: Map<number, Value> = new Map<number, Value>();
    values.forEach((value: Value, netId: number): void => {
      copy.set(netId, value);
    });
    this.values = copy;
    this.oscillatingNetIds = oscillatingNetIds.slice();
    this.iterations = iterations;
    this.limitExceeded = limitExceeded;
  }
}

export class Simulator {
  private readonly nets: Net[];
  private readonly components: ComponentNode[];
  private readonly options: SimulationOptionsConfig;

  private netIds: number[] = [];
  private netWidths: number[] = [];
  private netIndexById: Map<number, number> = new Map<number, number>();
  private sortedNodes: ComponentNode[] = [];
  private sortedIds: string[] = [];
  private inputWidths: number[][] = [];
  private inputNetIdx: number[][] = [];
  private outputOffset: number[] = [];
  private outputKeyFlat: string[] = [];
  private outputNetIdFlat: number[] = [];
  private outputNetIdxFlat: number[] = [];
  private outputDelayFlat: number[] = [];
  private totalOutputs: number = 0;
  private netSinkCompIdx: number[][] = [];
  private sourceOrder: number[] = [];

  private queue: EventQueue = new EventQueue();
  private queuedFlags: boolean[] = [];
  private values: Value[] = [];
  private driven: Map<string, Value> = new Map<string, Value>();
  private drivenState: (Value | undefined)[] = [];
  private seed: boolean = true;
  private batchTouched: number[] = [];
  private batchStamp: number[] = [];
  private affectedBuf: number[] = [];
  private compStamp: number[] = [];
  private token: number = 0;

  constructor(nets: Net[], components: ComponentNode[],
    options: SimulationOptionsConfig = defaultSimulationOptions()) {
    if (!Array.isArray(nets)) {
      throw new Error('Simulator nets must be an array');
    }
    if (!Array.isArray(components)) {
      throw new Error('Simulator components must be an array');
    }
    if (options === null || options === undefined) {
      throw new Error('Simulator options are missing');
    }
    const optionsError: string = validateSimulationOptions(options);
    if (optionsError.length > 0) {
      throw new Error('Invalid simulation options: ' + optionsError);
    }
    this.options = options;
    this.nets = nets.slice();
    this.components = components.slice();
    this.index();
  }

  /** Effective simulation options used by this simulator. */
  getOptions(): SimulationOptionsConfig {
    return this.options;
  }

  /**
   * Simulates until quiescence or the configured simulation limit and returns
   * a snapshot. Unknown input bits are transformed per undefinedPolicy before
   * each component evaluation.
   */
  run(): SimulationResult {
    const netCount: number = this.nets.length;
    const compCount: number = this.sortedNodes.length;

    this.queue = new EventQueue();
    this.queuedFlags = new Array<boolean>(netCount);
    this.values = new Array<Value>(netCount);
    this.driven = new Map<string, Value>();
    this.drivenState = new Array<Value | undefined>(this.totalOutputs);
    this.seed = true;
    this.batchTouched = new Array<number>(netCount);
    this.batchStamp = new Array<number>(netCount);
    this.affectedBuf = new Array<number>(compCount);
    this.compStamp = new Array<number>(compCount);
    this.token = 0;
    for (let i: number = 0; i < netCount; i++) {
      this.queuedFlags[i] = false;
      this.batchStamp[i] = 0;
      this.values[i] = Value.unknown(this.netWidths[i]);
    }
    for (let i: number = 0; i < compCount; i++) {
      this.compStamp[i] = 0;
    }

    for (let i: number = 0; i < netCount; i++) {
      this.scheduleNet(i, 1);
    }

    // Sources have no input net; evaluate them before the first batch so
    // stateful sinks (flip-flops, registers) see driven clock/source values
    // instead of the initial unknown nets on their first evaluation.
    for (let i: number = 0; i < this.sourceOrder.length; i++) {
      this.evaluateComponent(this.sourceOrder[i]);
    }

    const limit: number = this.options.simulationLimit;
    let iterations: number = 0;
    let oscillatingNetIds: number[] = [];
    while (!this.queue.isEmpty()) {
      if (iterations >= limit) {
        for (let i: number = 0; i < netCount; i++) {
          if (this.queuedFlags[i]) {
            oscillatingNetIds.push(this.netIds[i]);
          }
        }
        oscillatingNetIds.sort((left: number, right: number): number => left - right);
        break;
      }
      const batch: CircuitEvent[] = this.queue.drainBatch();
      iterations += 1;
      this.processBatch(batch);
    }
    const limitExceeded: boolean = !this.queue.isEmpty();

    const valueMap: Map<number, Value> = new Map<number, Value>();
    for (let i: number = 0; i < netCount; i++) {
      valueMap.set(this.netIds[i], this.values[i]);
    }
    return new SimulationResult(valueMap, oscillatingNetIds, iterations, limitExceeded);
  }

  /* ---------------------------------------------------------------- */
  /* Construction-time index                                           */
  /* ---------------------------------------------------------------- */

  private index(): void {
    const nodesById: Map<string, ComponentNode> = new Map<string, ComponentNode>();
    for (let i: number = 0; i < this.nets.length; i++) {
      const net: Net = this.nets[i];
      if (net === null || net === undefined) {
        throw new Error('Simulator net at index ' + i + ' is missing');
      }
      if (this.netIndexById.has(net.id)) {
        throw new Error('Simulator has duplicate net ' + net.id);
      }
      this.netIds.push(net.id);
      this.netWidths.push(net.width);
      this.netIndexById.set(net.id, i);
    }
    for (let i: number = 0; i < this.components.length; i++) {
      const node: ComponentNode = this.components[i];
      if (node === null || node === undefined) {
        throw new Error('Simulator component at index ' + i + ' is missing');
      }
      if (nodesById.has(node.id)) {
        throw new Error('Simulator has duplicate component "' + node.id + '"');
      }
      nodesById.set(node.id, node);
    }

    const sorted: ComponentNode[] = this.components.slice();
    sorted.sort((left: ComponentNode, right: ComponentNode): number =>
      Simulator.compareStrings(left.id, right.id));
    this.sortedNodes = sorted;
    const compIndexById: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < sorted.length; i++) {
      this.sortedIds.push(sorted[i].id);
      compIndexById.set(sorted[i].id, i);
    }

    const outputNet: Map<string, number> = new Map<string, number>();
    const inputNet: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < this.nets.length; i++) {
      const net: Net = this.nets[i];
      const drivers: Endpoint[] = net.getDrivers();
      for (let j: number = 0; j < drivers.length; j++) {
        const endpoint: Endpoint = drivers[j];
        const node: ComponentNode = this.requireNode(nodesById, endpoint.componentId);
        if (endpoint.portId >= node.outputCount()) {
          throw new Error('Simulator net ' + net.id + ' driver ' + endpoint.key() +
            ' is not an output port');
        }
        if (node.outputWidth(endpoint.portId) !== net.width) {
          throw new Error('Simulator net ' + net.id + ' width ' + net.width +
            ' does not match driver ' + endpoint.key() + ' width ' +
            node.outputWidth(endpoint.portId));
        }
        this.bindEndpoint(outputNet, endpoint, net.id);
      }
      const sinks: Endpoint[] = net.getSinks();
      for (let j: number = 0; j < sinks.length; j++) {
        const endpoint: Endpoint = sinks[j];
        const node: ComponentNode = this.requireNode(nodesById, endpoint.componentId);
        if (endpoint.portId >= node.inputCount()) {
          throw new Error('Simulator net ' + net.id + ' sink ' + endpoint.key() +
            ' is not an input port');
        }
        if (node.inputWidth(endpoint.portId) !== net.width) {
          throw new Error('Simulator net ' + net.id + ' width ' + net.width +
            ' does not match sink ' + endpoint.key() + ' width ' +
            node.inputWidth(endpoint.portId));
        }
        this.bindEndpoint(inputNet, endpoint, net.id);
      }
    }

    let flat: number = 0;
    for (let i: number = 0; i < sorted.length; i++) {
      const node: ComponentNode = sorted[i];
      const id: string = this.sortedIds[i];
      const inCount: number = node.inputCount();
      const inWidths: number[] = new Array<number>(inCount);
      const inNets: number[] = new Array<number>(inCount);
      for (let p: number = 0; p < inCount; p++) {
        inWidths[p] = node.inputWidth(p);
        const netId: number | undefined = inputNet.get(id + ':' + p);
        if (netId === undefined) {
          inNets[p] = -1;
        } else {
          const netIdx: number | undefined = this.netIndexById.get(netId);
          inNets[p] = netIdx === undefined ? -1 : netIdx;
        }
      }
      this.inputWidths.push(inWidths);
      this.inputNetIdx.push(inNets);
      this.outputOffset.push(flat);
      const outCount: number = node.outputCount();
      for (let p: number = 0; p < outCount; p++) {
        const key: string = id + ':' + p;
        this.outputKeyFlat.push(key);
        this.outputDelayFlat.push(node.outputDelay(p));
        const netId: number | undefined = outputNet.get(key);
        if (netId === undefined) {
          this.outputNetIdFlat.push(-1);
          this.outputNetIdxFlat.push(-1);
        } else {
          this.outputNetIdFlat.push(netId);
          const netIdx: number | undefined = this.netIndexById.get(netId);
          this.outputNetIdxFlat.push(netIdx === undefined ? -1 : netIdx);
        }
        flat += 1;
      }
    }
    this.totalOutputs = flat;

    for (let i: number = 0; i < this.nets.length; i++) {
      const sinks: Endpoint[] = this.nets[i].getSinks();
      const unique: number[] = [];
      const seen: Set<number> = new Set<number>();
      for (let j: number = 0; j < sinks.length; j++) {
        const compIdx: number | undefined = compIndexById.get(sinks[j].componentId);
        if (compIdx !== undefined && !seen.has(compIdx)) {
          seen.add(compIdx);
          unique.push(compIdx);
        }
      }
      this.netSinkCompIdx.push(unique);
    }

    for (let i: number = 0; i < sorted.length; i++) {
      if (sorted[i].inputCount() === 0) {
        this.sourceOrder.push(i);
      }
    }
  }

  private requireNode(nodesById: Map<string, ComponentNode>,
    componentId: string): ComponentNode {
    const node: ComponentNode | undefined = nodesById.get(componentId);
    if (node === undefined) {
      throw new Error('Simulator has no component "' + componentId + '"');
    }
    return node;
  }

  private bindEndpoint(target: Map<string, number>, endpoint: Endpoint, netId: number): void {
    const key: string = endpoint.key();
    if (target.has(key)) {
      throw new Error('Simulator endpoint ' + key + ' appears in more than one net');
    }
    target.set(key, netId);
  }

  /* ---------------------------------------------------------------- */
  /* Batch loop                                                        */
  /* ---------------------------------------------------------------- */

  /** Sources have no input net, so the first batch evaluates every component. */
  private processBatch(batch: CircuitEvent[]): void {
    if (batch.length === 0) {
      return;
    }
    this.token += 1;
    const token: number = this.token;
    let changedCount: number = 0;
    for (let i: number = 0; i < batch.length; i++) {
      const netId: number = batch[i].netId;
      const netIdx: number | undefined = this.netIndexById.get(netId);
      if (netIdx === undefined) {
        continue;
      }
      this.queuedFlags[netIdx] = false;
      const net: Net = this.nets[netIdx];
      const before: Value = this.values[netIdx];
      const next: Value = net.resolve(this.driven);
      if (next.equals(before)) {
        continue;
      }
      this.values[netIdx] = next;
      if (this.batchStamp[netIdx] !== token) {
        this.batchStamp[netIdx] = token;
        this.batchTouched[changedCount] = netIdx;
        changedCount += 1;
      }
    }

    let affectedCount: number = 0;
    let seededNow: boolean = false;
    if (this.seed) {
      this.seed = false;
      seededNow = true;
      for (let c: number = 0; c < this.sortedNodes.length; c++) {
        this.compStamp[c] = token;
        this.affectedBuf[c] = c;
      }
      affectedCount = this.sortedNodes.length;
    }
    for (let i: number = 0; i < changedCount; i++) {
      const sinks: number[] = this.netSinkCompIdx[this.batchTouched[i]];
      for (let j: number = 0; j < sinks.length; j++) {
        const compIdx: number = sinks[j];
        if (this.compStamp[compIdx] !== token) {
          this.compStamp[compIdx] = token;
          this.affectedBuf[affectedCount] = compIdx;
          affectedCount += 1;
        }
      }
    }
    if (affectedCount === 0) {
      return;
    }
    if (!seededNow && affectedCount > 1) {
      // Indices follow sorted id order, so sorting indices sorts component ids.
      for (let i: number = 1; i < affectedCount; i++) {
        const value: number = this.affectedBuf[i];
        let j: number = i - 1;
        while (j >= 0 && this.affectedBuf[j] > value) {
          this.affectedBuf[j + 1] = this.affectedBuf[j];
          j -= 1;
        }
        this.affectedBuf[j + 1] = value;
      }
    }
    for (let i: number = 0; i < affectedCount; i++) {
      this.evaluateComponent(this.affectedBuf[i]);
    }
  }

  private evaluateComponent(compIdx: number): void {
    const node: ComponentNode = this.sortedNodes[compIdx];
    const inWidths: number[] = this.inputWidths[compIdx];
    const inNets: number[] = this.inputNetIdx[compIdx];
    const inCount: number = inWidths.length;
    const inputs: Value[] = new Array<Value>(inCount);
    const policy: UndefinedInputPolicy = this.options.undefinedPolicy;
    for (let i: number = 0; i < inCount; i++) {
      const netIdx: number = inNets[i];
      const raw: Value = netIdx < 0 ? Value.unknown(inWidths[i]) : this.values[netIdx];
      inputs[i] = applyUndefinedPolicy(raw, policy);
    }

    const outputs: Value[] = node.evaluate(inputs);
    const base: number = this.outputOffset[compIdx];
    const outCount: number = node.outputCount();
    for (let j: number = 0; j < outCount; j++) {
      const flat: number = base + j;
      const netId: number = this.outputNetIdFlat[flat];
      if (netId < 0) {
        continue;
      }
      const value: Value = outputs[j];
      const previous: Value | undefined = this.drivenState[flat];
      if (previous !== undefined && previous.equals(value)) {
        continue;
      }
      this.drivenState[flat] = value;
      this.driven.set(this.outputKeyFlat[flat], value);
      const netIdx: number = this.outputNetIdxFlat[flat];
      if (!this.queuedFlags[netIdx]) {
        const net: Net = this.nets[netIdx];
        const resolved: Value = net.resolve(this.driven);
        if (!resolved.equals(this.values[netIdx])) {
          this.queue.offer(netId, resolved, this.outputDelayFlat[flat]);
          this.queuedFlags[netIdx] = true;
        }
      }
    }
  }

  /* ---------------------------------------------------------------- */
  /* Scheduling                                                        */
  /* ---------------------------------------------------------------- */

  private scheduleNet(netIdx: number, delay: number): void {
    if (this.queuedFlags[netIdx]) {
      return;
    }
    const net: Net = this.nets[netIdx];
    this.queue.offer(this.netIds[netIdx], net.resolve(this.driven), delay);
    this.queuedFlags[netIdx] = true;
  }

  /* ---------------------------------------------------------------- */
  /* Deterministic ordering                                            */
  /* ---------------------------------------------------------------- */

  private static compareStrings(left: string, right: string): number {
    if (left === right) {
      return 0;
    }
    return left < right ? -1 : 1;
  }
}
