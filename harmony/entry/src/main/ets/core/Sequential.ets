/**
 * Logisim Mobile - single-bit edge-triggered sequential components.
 *
 * TFlipFlop, JKFlipFlop and SRFlipFlop store one Value for Q plus the clock
 * level seen on the previous update. update() is pure: it evaluates the
 * inputs, returns a new instance and never mutates the receiver, so callers
 * can keep old states for undo, history or fan-out.
 *
 * Precedence within one update, shared by all three:
 *   1. asynchronous reset   reset != 0: 1 -> Q=0, X/E -> Q=E
 *   2. asynchronous set     set   != 0: 1 -> Q=1, X/E -> Q=E
 *   3. synchronous sample   only a 0->1 clock edge evaluates the controls
 *   4. hold                 every other case keeps Q
 * Async set/reset override the edge, including an edge in the same update;
 * previousClock still records the new clock level so releasing the async
 * input does not replay a missed edge. On a rising edge an unknown or error
 * clock level or control input yields Q=E.
 *
 * Rising-edge control tables:
 *   T   0 hold, 1 toggle, X/E error
 *   JK  00 hold, 01 clear 0, 10 set 1, 11 toggle, X/E error
 *   SR  00 hold, 01 set 1, 10 clear 0, 11 error, X/E error
 */

import { Value } from './Value';

/** Normalizes any input to a one-bit Value; non-single-bit input becomes E. */
function single(value: Value): Value {
  if (value === null || value === undefined) {
    return Value.ERROR;
  }
  if (value.width() !== 1) {
    return Value.ERROR;
  }
  return value;
}

function isKnown(value: Value): boolean {
  return value.equals(Value.FALSE) || value.equals(Value.TRUE);
}

/**
 * Applies asynchronous reset then set. Returns null when neither input is
 * asserted, letting the caller continue with the synchronous path.
 */
function asyncOverride(set: Value, reset: Value): Value | null {
  if (!reset.equals(Value.FALSE)) {
    return reset.equals(Value.TRUE) ? Value.FALSE : Value.ERROR;
  }
  if (!set.equals(Value.FALSE)) {
    return set.equals(Value.TRUE) ? Value.TRUE : Value.ERROR;
  }
  return null;
}

export class TFlipFlop {
  private readonly q: Value;
  private readonly previousClock: Value;

  /** Both values are one-bit Values; an invalid width is normalized to E. */
  constructor(q: Value = Value.UNKNOWN, previousClock: Value = Value.FALSE) {
    this.q = single(q);
    this.previousClock = single(previousClock);
  }

  /** A power-on flip-flop: Q=X, previous clock 0. */
  static initial(): TFlipFlop {
    return new TFlipFlop(Value.UNKNOWN, Value.FALSE);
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

  /** Evaluates one simulation step; every argument is a one-bit Value. */
  update(clock: Value, t: Value, enable: Value, set: Value, reset: Value): TFlipFlop {
    const clk: Value = single(clock);
    const toggleIn: Value = single(t);
    const enableIn: Value = single(enable);
    const setIn: Value = single(set);
    const resetIn: Value = single(reset);

    let next: Value;
    const forced: Value | null = asyncOverride(setIn, resetIn);
    if (forced !== null) {
      next = forced;
    } else if (clk.equals(this.previousClock)) {
      next = this.q;
    } else if (!isKnown(clk) || !isKnown(this.previousClock)) {
      next = Value.ERROR;
    } else if (!clk.equals(Value.TRUE)) {
      next = this.q;
    } else if (!isKnown(enableIn)) {
      next = Value.ERROR;
    } else if (enableIn.equals(Value.FALSE)) {
      next = this.q;
    } else if (!isKnown(toggleIn)) {
      next = Value.ERROR;
    } else if (toggleIn.equals(Value.TRUE)) {
      next = this.q.not();
    } else {
      next = this.q;
    }

    return new TFlipFlop(next, clk);
  }
}

export class JKFlipFlop {
  private readonly q: Value;
  private readonly previousClock: Value;

  /** Both values are one-bit Values; an invalid width is normalized to E. */
  constructor(q: Value = Value.UNKNOWN, previousClock: Value = Value.FALSE) {
    this.q = single(q);
    this.previousClock = single(previousClock);
  }

  /** A power-on flip-flop: Q=X, previous clock 0. */
  static initial(): JKFlipFlop {
    return new JKFlipFlop(Value.UNKNOWN, Value.FALSE);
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

  /** Evaluates one simulation step; every argument is a one-bit Value. */
  update(clock: Value, j: Value, k: Value, enable: Value, set: Value, reset: Value): JKFlipFlop {
    const clk: Value = single(clock);
    const jIn: Value = single(j);
    const kIn: Value = single(k);
    const enableIn: Value = single(enable);
    const setIn: Value = single(set);
    const resetIn: Value = single(reset);

    let next: Value;
    const forced: Value | null = asyncOverride(setIn, resetIn);
    if (forced !== null) {
      next = forced;
    } else if (clk.equals(this.previousClock)) {
      next = this.q;
    } else if (!isKnown(clk) || !isKnown(this.previousClock)) {
      next = Value.ERROR;
    } else if (!clk.equals(Value.TRUE)) {
      next = this.q;
    } else if (!isKnown(enableIn)) {
      next = Value.ERROR;
    } else if (enableIn.equals(Value.FALSE)) {
      next = this.q;
    } else if (!isKnown(jIn) || !isKnown(kIn)) {
      next = Value.ERROR;
    } else if (jIn.equals(Value.TRUE) && kIn.equals(Value.TRUE)) {
      next = this.q.not();
    } else if (jIn.equals(Value.TRUE)) {
      next = Value.TRUE;
    } else if (kIn.equals(Value.TRUE)) {
      next = Value.FALSE;
    } else {
      next = this.q;
    }

    return new JKFlipFlop(next, clk);
  }
}

export class SRFlipFlop {
  private readonly q: Value;
  private readonly previousClock: Value;

  /** Both values are one-bit Values; an invalid width is normalized to E. */
  constructor(q: Value = Value.UNKNOWN, previousClock: Value = Value.FALSE) {
    this.q = single(q);
    this.previousClock = single(previousClock);
  }

  /** A power-on flip-flop: Q=X, previous clock 0. */
  static initial(): SRFlipFlop {
    return new SRFlipFlop(Value.UNKNOWN, Value.FALSE);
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

  /** Evaluates one simulation step; every argument is a one-bit Value. */
  update(clock: Value, s: Value, r: Value, enable: Value, set: Value, reset: Value): SRFlipFlop {
    const clk: Value = single(clock);
    const sIn: Value = single(s);
    const rIn: Value = single(r);
    const enableIn: Value = single(enable);
    const setIn: Value = single(set);
    const resetIn: Value = single(reset);

    let next: Value;
    const forced: Value | null = asyncOverride(setIn, resetIn);
    if (forced !== null) {
      next = forced;
    } else if (clk.equals(this.previousClock)) {
      next = this.q;
    } else if (!isKnown(clk) || !isKnown(this.previousClock)) {
      next = Value.ERROR;
    } else if (!clk.equals(Value.TRUE)) {
      next = this.q;
    } else if (!isKnown(enableIn)) {
      next = Value.ERROR;
    } else if (enableIn.equals(Value.FALSE)) {
      next = this.q;
    } else if (!isKnown(sIn) || !isKnown(rIn)) {
      next = Value.ERROR;
    } else if (sIn.equals(Value.TRUE) && rIn.equals(Value.TRUE)) {
      next = Value.ERROR;
    } else if (sIn.equals(Value.TRUE)) {
      next = Value.TRUE;
    } else if (rIn.equals(Value.TRUE)) {
      next = Value.FALSE;
    } else {
      next = this.q;
    }

    return new SRFlipFlop(next, clk);
  }
}
