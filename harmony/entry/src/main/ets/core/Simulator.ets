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
  private readonly netsById: Map<number, Net> = new Map<number, Net>();
  private readonly nodesById: Map<string, ComponentNode> = new Map<string, ComponentNode>();
  private readonly inputNet: Map<string, number> = new Map<string, number>();
  private readonly outputNet: Map<string, number> = new Map<string, number>();
  private readonly options: SimulationOptionsConfig;

  private queue: EventQueue = new EventQueue();
  private queued: Set<number> = new Set<number>();
  private values: Map<number, Value> = new Map<number, Value>();
  private driven: Map<string, Value> = new Map<string, Value>();
  private oscillating: Set<number> = new Set<number>();
  private seed: boolean = true;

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
    this.queue = new EventQueue();
    this.queued = new Set<number>();
    this.values = new Map<number, Value>();
    this.driven = new Map<string, Value>();
    this.oscillating = new Set<number>();
    this.seed = true;

    for (let i: number = 0; i < this.nets.length; i++) {
      const net: Net = this.nets[i];
      this.values.set(net.id, Value.unknown(net.width));
      this.schedule(net.id, 1);
    }

    // Sources have no input net; evaluate them before the first batch so
    // stateful sinks (flip-flops, registers) see driven clock/source values
    // instead of the initial unknown nets on their first evaluation.
    const sourceIds: string[] = [];
    for (let i: number = 0; i < this.components.length; i++) {
      if (this.components[i].inputCount() === 0) {
        sourceIds.push(this.components[i].id);
      }
    }
    sourceIds.sort((left: string, right: string): number => Simulator.compareStrings(left, right));
    for (let i: number = 0; i < sourceIds.length; i++) {
      this.evaluateComponent(sourceIds[i]);
    }

    const limit: number = this.options.simulationLimit;
    let iterations: number = 0;
    while (!this.queue.isEmpty()) {
      if (iterations >= limit) {
        this.queued.forEach((netId: number): void => {
          this.oscillating.add(netId);
        });
        break;
      }
      const batch: CircuitEvent[] = this.queue.drainBatch();
      iterations += 1;
      this.processBatch(batch);
    }
    const limitExceeded: boolean = !this.queue.isEmpty();

    return new SimulationResult(this.values, this.sortedNumbers(this.oscillating),
      iterations, limitExceeded);
  }

  /* ---------------------------------------------------------------- */
  /* Construction-time index                                           */
  /* ---------------------------------------------------------------- */

  private index(): void {
    for (let i: number = 0; i < this.nets.length; i++) {
      const net: Net = this.nets[i];
      if (net === null || net === undefined) {
        throw new Error('Simulator net at index ' + i + ' is missing');
      }
      if (this.netsById.has(net.id)) {
        throw new Error('Simulator has duplicate net ' + net.id);
      }
      this.netsById.set(net.id, net);
    }
    for (let i: number = 0; i < this.components.length; i++) {
      const node: ComponentNode = this.components[i];
      if (node === null || node === undefined) {
        throw new Error('Simulator component at index ' + i + ' is missing');
      }
      if (this.nodesById.has(node.id)) {
        throw new Error('Simulator has duplicate component "' + node.id + '"');
      }
      this.nodesById.set(node.id, node);
    }
    for (let i: number = 0; i < this.nets.length; i++) {
      const net: Net = this.nets[i];
      const drivers: Endpoint[] = net.getDrivers();
      for (let j: number = 0; j < drivers.length; j++) {
        const endpoint: Endpoint = drivers[j];
        const node: ComponentNode = this.requireNode(endpoint.componentId);
        if (endpoint.portId >= node.outputCount()) {
          throw new Error('Simulator net ' + net.id + ' driver ' + endpoint.key() +
            ' is not an output port');
        }
        if (node.outputWidth(endpoint.portId) !== net.width) {
          throw new Error('Simulator net ' + net.id + ' width ' + net.width +
            ' does not match driver ' + endpoint.key() + ' width ' +
            node.outputWidth(endpoint.portId));
        }
        this.bindEndpoint(this.outputNet, endpoint, net.id);
      }
      const sinks: Endpoint[] = net.getSinks();
      for (let j: number = 0; j < sinks.length; j++) {
        const endpoint: Endpoint = sinks[j];
        const node: ComponentNode = this.requireNode(endpoint.componentId);
        if (endpoint.portId >= node.inputCount()) {
          throw new Error('Simulator net ' + net.id + ' sink ' + endpoint.key() +
            ' is not an input port');
        }
        if (node.inputWidth(endpoint.portId) !== net.width) {
          throw new Error('Simulator net ' + net.id + ' width ' + net.width +
            ' does not match sink ' + endpoint.key() + ' width ' +
            node.inputWidth(endpoint.portId));
        }
        this.bindEndpoint(this.inputNet, endpoint, net.id);
      }
    }
  }

  private requireNode(componentId: string): ComponentNode {
    const node: ComponentNode | undefined = this.nodesById.get(componentId);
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
    const changed: number[] = [];
    for (let i: number = 0; i < batch.length; i++) {
      const netId: number = batch[i].netId;
      this.queued.delete(netId);
      const net: Net | undefined = this.netsById.get(netId);
      if (net === undefined) {
        continue;
      }
      const current: Value | undefined = this.values.get(netId);
      const before: Value = current === undefined ? Value.unknown(net.width) : current;
      const next: Value = net.resolve(this.driven);
      if (next.equals(before)) {
        continue;
      }
      this.values.set(netId, next);
      changed.push(netId);
    }

    const affected: Set<string> = new Set<string>();
    if (this.seed) {
      this.seed = false;
      const all: string[] = this.sortedComponentIds();
      for (let i: number = 0; i < all.length; i++) {
        affected.add(all[i]);
      }
    }
    for (let i: number = 0; i < changed.length; i++) {
      const net: Net | undefined = this.netsById.get(changed[i]);
      if (net === undefined) {
        continue;
      }
      const sinks: Endpoint[] = net.getSinks();
      for (let j: number = 0; j < sinks.length; j++) {
        affected.add(sinks[j].componentId);
      }
    }
    if (affected.size === 0) {
      return;
    }
    const ids: string[] = this.sortedStrings(affected);
    for (let i: number = 0; i < ids.length; i++) {
      this.evaluateComponent(ids[i]);
    }
  }

  private evaluateComponent(componentId: string): void {
    const node: ComponentNode = this.requireNode(componentId);
    const inCount: number = node.inputCount();
    const inputs: Value[] = new Array<Value>(inCount);
    for (let i: number = 0; i < inCount; i++) {
      const width: number = node.inputWidth(i);
      const netId: number | undefined = this.inputNet.get(componentId + ':' + i);
      const value: Value | undefined = netId === undefined ? undefined :
        this.values.get(netId);
      const raw: Value = value === undefined ? Value.unknown(width) : value;
      const policy: UndefinedInputPolicy = this.options.undefinedPolicy;
      inputs[i] = applyUndefinedPolicy(raw, policy);
    }

    const outputs: Value[] = node.evaluate(inputs);
    const outCount: number = node.outputCount();
    for (let j: number = 0; j < outCount; j++) {
      const key: string = componentId + ':' + j;
      const netId: number | undefined = this.outputNet.get(key);
      if (netId === undefined) {
        continue;
      }
      const value: Value = outputs[j];
      const previous: Value | undefined = this.driven.get(key);
      if (previous !== undefined && previous.equals(value)) {
        continue;
      }
      this.driven.set(key, value);
      this.schedule(netId, node.outputDelay(j));
    }
  }

  /* ---------------------------------------------------------------- */
  /* Scheduling                                                        */
  /* ---------------------------------------------------------------- */

  /**
   * Offers netId with the given delay unless an event is already pending.
   * The pending event resolves the net from the current driven values, so a
   * skipped offer is not lost.
   */
  private schedule(netId: number, delay: number): void {
    if (this.queued.has(netId)) {
      return;
    }
    const net: Net | undefined = this.netsById.get(netId);
    if (net === undefined) {
      return;
    }
    this.queue.offer(netId, net.resolve(this.driven), delay);
    this.queued.add(netId);
  }

  /* ---------------------------------------------------------------- */
  /* Deterministic ordering                                            */
  /* ---------------------------------------------------------------- */

  private sortedComponentIds(): string[] {
    const ids: string[] = [];
    this.nodesById.forEach((node: ComponentNode, id: string): void => {
      ids.push(id);
    });
    ids.sort((left: string, right: string): number => Simulator.compareStrings(left, right));
    return ids;
  }

  private sortedStrings(set: Set<string>): string[] {
    const list: string[] = [];
    set.forEach((item: string): void => {
      list.push(item);
    });
    list.sort((left: string, right: string): number => Simulator.compareStrings(left, right));
    return list;
  }

  private sortedNumbers(set: Set<number>): number[] {
    const list: number[] = [];
    set.forEach((item: number): void => {
      list.push(item);
    });
    list.sort((left: number, right: number): number => left - right);
    return list;
  }

  private static compareStrings(left: string, right: string): number {
    if (left === right) {
      return 0;
    }
    return left < right ? -1 : 1;
  }
}
