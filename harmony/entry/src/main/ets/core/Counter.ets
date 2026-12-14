/**
 * Logisim Mobile - synchronous up/down counter.
 *
 * The counter stores one width-bit Value plus the clock level seen on the
 * previous update. width is an integer in 1..64. update() is pure: it
 * evaluates its inputs, returns a new Counter and never mutates the receiver,
 * so callers can keep old states for undo, history or fan-out.
 *
 * Precedence within one update:
 *   1. asynchronous reset   reset != 0: 1 -> count=0, X/E -> count=E
 *   2. clock edge           only a 0->1 clock edge applies the controls
 *   3. synchronous clear    clear=1 -> count=0
 *   4. synchronous load     load=1 -> count=data
 *   5. count                enable=1 -> count+1 (up) or count-1 (down)
 *   6. hold                 every other case keeps the count
 * An edge whose new or previous clock level is X/E makes the count E. A
 * control or data input that is X/E while it is sampled also makes the count
 * E, matching Value's four-state rules. The asynchronous reset overrides the
 * clock, including an edge in the same update; previousClock still records
 * the new clock level so releasing reset does not replay a missed edge.
 *
 * getOverflow() reports the carry/borrow level of the current state: 1 when
 * an enabled count sits at the wrap limit (all ones for up, all zeros for
 * down), so the next enabled rising edge wraps. It is 0 while disabled and E
 * when the count or the stored enable contains X/E.
 */

import { MAX_WIDTH, Sig, Value } from './Value';

export const MIN_COUNTER_WIDTH: number = 1;
export const MAX_COUNTER_WIDTH: number = MAX_WIDTH;

export enum CountDirection {
  UP = 0,
  DOWN = 1
}

/** Normalizes any input to a one-bit Value; non-single-bit input becomes E. */
function single(value: Value): Value {
  if (value === null) {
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

function zeroBits(width: number): boolean[] {
  const bits: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = false;
  }
  return bits;
}

function zeroValue(width: number): Value {
  return Value.known(width, zeroBits(width));
}

export class Counter {
  private readonly width: number;
  private readonly direction: CountDirection;
  private readonly value: Value;
  private readonly previousClock: Value;
  private readonly lastEnable: Value;

  /**
   * Creates a counter from its configuration and stored state. value must be
   * a width-bit Value; a missing value becomes X and a mismatched width
   * becomes E. previousClock and lastEnable are one-bit Values.
   */
  constructor(width: number, direction: CountDirection = CountDirection.UP,
    value: Value | null = null, previousClock: Value = Value.FALSE,
    lastEnable: Value = Value.FALSE) {
    if (!Number.isInteger(width) || width < MIN_COUNTER_WIDTH ||
      width > MAX_COUNTER_WIDTH) {
      throw new Error('Counter width must be an integer in ' +
        MIN_COUNTER_WIDTH + '..' + MAX_COUNTER_WIDTH);
    }
    if (direction !== CountDirection.UP && direction !== CountDirection.DOWN) {
      throw new Error('Counter direction must be CountDirection.UP or CountDirection.DOWN');
    }
    this.width = width;
    this.direction = direction;
    this.value = Counter.normalizeValue(value, width);
    this.previousClock = single(previousClock);
    this.lastEnable = single(lastEnable);
  }

  /** A power-on counter: count=X, previous clock 0, disabled. */
  static initial(width: number, direction: CountDirection = CountDirection.UP): Counter {
    return new Counter(width, direction, Value.unknown(width), Value.FALSE, Value.FALSE);
  }

  getWidth(): number {
    return this.width;
  }

  getDirection(): CountDirection {
    return this.direction;
  }

  /** Current parallel count, width bits. */
  getValue(): Value {
    return this.value;
  }

  getPreviousClock(): Value {
    return this.previousClock;
  }

  /** Carry/borrow level of the current state; see the class comment. */
  getOverflow(): Value {
    return Counter.computeOverflow(this.value, this.direction, this.lastEnable);
  }

  /**
   * Evaluates one simulation step. clock, reset, load, clear and enable are
   * one-bit Values; data is a width-bit Value. A null argument is treated as
   * E, and a data value of the wrong width makes the count E on load.
   */
  update(clock: Value, reset: Value, load: Value, clear: Value,
    enable: Value, data: Value): Counter {
    const clk: Value = single(clock);
    const resetIn: Value = single(reset);
    const loadIn: Value = single(load);
    const clearIn: Value = single(clear);
    const enableIn: Value = single(enable);

    let next: Value;
    if (!resetIn.equals(Value.FALSE)) {
      next = resetIn.equals(Value.TRUE) ? zeroValue(this.width) : Value.error(this.width);
    } else if (clk.equals(this.previousClock)) {
      next = this.value;
    } else if (!isKnown(clk) || !isKnown(this.previousClock)) {
      next = Value.error(this.width);
    } else if (clk.equals(Value.TRUE)) {
      if (!isKnown(clearIn)) {
        next = Value.error(this.width);
      } else if (clearIn.equals(Value.TRUE)) {
        next = zeroValue(this.width);
      } else if (!isKnown(loadIn)) {
        next = Value.error(this.width);
      } else if (loadIn.equals(Value.TRUE)) {
        next = Counter.normalizeValue(data, this.width);
      } else if (!isKnown(enableIn)) {
        next = Value.error(this.width);
      } else if (enableIn.equals(Value.TRUE)) {
        next = Counter.step(this.value, this.direction === CountDirection.UP);
      } else {
        next = this.value;
      }
    } else {
      next = this.value;
    }

    return new Counter(this.width, this.direction, next, clk, enableIn);
  }

  /** Steps a fully defined count by one, wrapping at the width. */
  private static step(value: Value, up: boolean): Value {
    const width: number = value.width();
    if (!value.isFullyDefined()) {
      return Value.error(width);
    }
    const out: Sig[] = new Array<Sig>(width);
    let carry: number = 1;
    for (let i: number = 0; i < width; i++) {
      const bit: number = Counter.bit(value, i);
      if (up) {
        const sum: number = bit + carry;
        out[i] = (sum & 1) === 1 ? Sig.ONE : Sig.ZERO;
        carry = sum >= 2 ? 1 : 0;
      } else {
        const diff: number = bit - carry;
        out[i] = diff === 0 ? Sig.ZERO : Sig.ONE;
        carry = diff === -1 ? 1 : 0;
      }
    }
    return Value.create(out);
  }

  private static computeOverflow(value: Value, direction: CountDirection,
    enable: Value): Value {
    if (!isKnown(enable)) {
      return Value.ERROR;
    }
    if (enable.equals(Value.FALSE)) {
      return Value.FALSE;
    }
    if (!value.isFullyDefined()) {
      return Value.ERROR;
    }
    const limitOne: boolean = direction === CountDirection.UP;
    for (let i: number = 0; i < value.width(); i++) {
      if ((Counter.bit(value, i) === 1) !== limitOne) {
        return Value.FALSE;
      }
    }
    return Value.TRUE;
  }

  private static bit(value: Value, index: number): number {
    return value.get(index).equals(Value.TRUE) ? 1 : 0;
  }

  /** Keeps a width-bit value; null becomes X and a mismatched width becomes E. */
  private static normalizeValue(value: Value | null, width: number): Value {
    if (value === null) {
      return Value.unknown(width);
    }
    if (value.width() !== width) {
      return Value.error(width);
    }
    return value;
  }
}
