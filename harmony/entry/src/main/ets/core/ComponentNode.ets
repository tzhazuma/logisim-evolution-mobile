/**
 * Logisim Mobile - one component instance in the batched net simulator.
 *
 * A node names its pins by position: input port i is fed by the net that lists
 * (id, i) as a sink, and output port j drives the net that lists (id, j) as a
 * driver. Each port fixes a width; an output port also fixes the propagation
 * delay in simulator batches (>= 1, default 1) that the Simulator waits before
 * resolving the driven net again.
 *
 * evaluate() is total: a missing input and an evaluator result of the wrong
 * shape become unknown/error values at the port width, so the Simulator can
 * trust the array it gets back. Evaluators should be pure functions of the node
 * and its inputs; any state that must survive between batches (flip-flop
 * contents, counters) belongs to the evaluator instance.
 */

import { Value, MAX_WIDTH } from './Value';

/** Smallest propagation delay, in simulator batches, of an output port. */
export const MIN_DELAY: number = 1;

/**
 * One pin of a component. delay applies to output ports and is ignored on
 * inputs, which are read from the net without any extra latency.
 */
export class Port {
  readonly width: number;
  readonly delay: number;

  constructor(width: number, delay: number = MIN_DELAY) {
    if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
      throw new Error('Port width must be an integer in 1..' + MAX_WIDTH);
    }
    if (!Number.isSafeInteger(delay) || delay < MIN_DELAY) {
      throw new Error('Port delay must be a safe integer of at least ' + MIN_DELAY);
    }
    this.width = width;
    this.delay = delay;
  }
}

/** Computes every output of a component from its input values. */
export interface Evaluator {
  evaluate(node: ComponentNode, inputs: Value[]): Value[];
}

export class ComponentNode {
  readonly id: string;
  private readonly inputPorts: Port[];
  private readonly outputPorts: Port[];
  private readonly evaluator: Evaluator;

  constructor(id: string, inputs: Port[], outputs: Port[], evaluator: Evaluator) {
    if (typeof id !== 'string' || id.length === 0) {
      throw new Error('ComponentNode id must be a non-empty string');
    }
    ComponentNode.checkPorts(inputs, 'input');
    ComponentNode.checkPorts(outputs, 'output');
    if (evaluator === null || evaluator === undefined) {
      throw new Error('ComponentNode evaluator is missing');
    }
    this.id = id;
    this.inputPorts = inputs.slice();
    this.outputPorts = outputs.slice();
    this.evaluator = evaluator;
  }

  inputCount(): number {
    return this.inputPorts.length;
  }

  outputCount(): number {
    return this.outputPorts.length;
  }

  inputWidth(index: number): number {
    return this.portAt(this.inputPorts, index, 'input').width;
  }

  outputWidth(index: number): number {
    return this.portAt(this.outputPorts, index, 'output').width;
  }

  /** Propagation delay of one output port, in simulator batches (>= 1). */
  outputDelay(index: number): number {
    return this.portAt(this.outputPorts, index, 'output').delay;
  }

  /**
   * Runs the evaluator and normalizes its result to one value per output port.
   * Missing or wrong-width inputs are replaced by unknown values; missing or
   * wrong-width outputs are replaced by error values.
   */
  evaluate(inputs: Value[]): Value[] {
    const inCount: number = this.inputPorts.length;
    const args: Value[] = new Array<Value>(inCount);
    for (let i: number = 0; i < inCount; i++) {
      const port: Port = this.inputPorts[i];
      const raw: Value | undefined = i < inputs.length ? inputs[i] : undefined;
      args[i] = raw === null || raw === undefined || raw.width() !== port.width ?
        Value.unknown(port.width) : raw;
    }

    const produced: Value[] = this.evaluator.evaluate(this, args);
    const outCount: number = this.outputPorts.length;
    const out: Value[] = new Array<Value>(outCount);
    for (let j: number = 0; j < outCount; j++) {
      const port: Port = this.outputPorts[j];
      const missing: boolean = produced === null || produced === undefined ||
        j >= produced.length;
      const raw: Value = missing ? Value.error(port.width) : produced[j];
      out[j] = raw === null || raw === undefined || raw.width() !== port.width ?
        Value.error(port.width) : raw;
    }
    return out;
  }

  private portAt(ports: Port[], index: number, role: string): Port {
    if (!Number.isSafeInteger(index) || index < 0 || index >= ports.length) {
      throw new Error('ComponentNode "' + this.id + '" has no ' + role +
        ' port ' + index);
    }
    return ports[index];
  }

  private static checkPorts(ports: Port[], role: string): void {
    if (!Array.isArray(ports)) {
      throw new Error('ComponentNode ' + role + ' ports must be an array');
    }
    for (let i: number = 0; i < ports.length; i++) {
      const port: Port = ports[i];
      if (port === null || port === undefined) {
        throw new Error('ComponentNode ' + role + ' port at index ' + i +
          ' is missing');
      }
    }
  }
}
