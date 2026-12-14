/**
 * Logisim Mobile - single-bit D flip-flop.
 *
 * The flip-flop stores one Value for Q and the clock level seen on the
 * previous update. update() is pure: it evaluates the inputs, returns a new
 * instance and never mutates the receiver, so callers can keep old states
 * for undo, history or fan-out.
 *
 * Precedence within one update:
 *   1. asynchronous reset   reset != 0: 1 -> Q=0, X/E -> Q=E
 *   2. asynchronous set     set   != 0: 1 -> Q=1, X/E -> Q=E
 *   3. synchronous sample   0->1 clock edge with enable=1: Q=D
 *   4. hold                 every other case keeps Q
 * An edge whose new or previous clock level is X/E makes Q error. Async
 * set/reset override the clock, including any edge in the same update;
 * previousClock still records the new clock level so releasing the async
 * input does not replay a missed edge.
 */

import { Value } from './Value';

export class DFlipFlop {
  private readonly q: Value;
  private readonly previousClock: Value;

  /**
   * Creates a flip-flop from its stored state. Both values are one-bit
   * Values; an invalid width is normalized to E.
   */
  constructor(q: Value = Value.UNKNOWN, previousClock: Value = Value.FALSE) {
    this.q = DFlipFlop.single(q);
    this.previousClock = DFlipFlop.single(previousClock);
  }

  /** A power-on flip-flop: Q=X, previous clock 0. */
  static initial(): DFlipFlop {
    return new DFlipFlop(Value.UNKNOWN, Value.FALSE);
  }

  getQ(): Value {
    return this.q;
  }

  /** Inverted output; an error or unknown Q yields E, as Value.not does. */
  getQBar(): Value {
    return this.q.not();
  }

  getPreviousClock(): Value {
    return this.previousClock;
  }

  /**
   * Evaluates one simulation step. All arguments are one-bit Values; an
   * argument of another width is treated as E.
   */
  update(clock: Value, d: Value, enable: Value, set: Value, reset: Value): DFlipFlop {
    const clk: Value = DFlipFlop.single(clock);
    const data: Value = DFlipFlop.single(d);
    const en: Value = DFlipFlop.single(enable);
    const setIn: Value = DFlipFlop.single(set);
    const resetIn: Value = DFlipFlop.single(reset);

    let next: Value;
    if (!resetIn.equals(Value.FALSE)) {
      next = resetIn.equals(Value.TRUE) ? Value.FALSE : Value.ERROR;
    } else if (!setIn.equals(Value.FALSE)) {
      next = setIn.equals(Value.TRUE) ? Value.TRUE : Value.ERROR;
    } else if (clk.equals(this.previousClock)) {
      next = this.q;
    } else if (!DFlipFlop.isKnown(clk) || !DFlipFlop.isKnown(this.previousClock)) {
      next = Value.ERROR;
    } else if (clk.equals(Value.TRUE)) {
      if (en.equals(Value.TRUE)) {
        next = DFlipFlop.isKnown(data) ? data : Value.ERROR;
      } else {
        next = DFlipFlop.isKnown(en) ? this.q : Value.ERROR;
      }
    } else {
      next = this.q;
    }

    return new DFlipFlop(next, clk);
  }

  /** Normalizes any input to a one-bit Value; non-single-bit input becomes E. */
  private static single(value: Value): Value {
    if (value === null || value === undefined) {
      return Value.ERROR;
    }
    if (value.width() !== 1) {
      return Value.ERROR;
    }
    return value;
  }

  private static isKnown(value: Value): boolean {
    return value.equals(Value.FALSE) || value.equals(Value.TRUE);
  }
}
