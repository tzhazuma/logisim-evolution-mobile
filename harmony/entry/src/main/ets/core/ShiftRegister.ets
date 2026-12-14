/**
 * Logisim Mobile - synchronous shift register.
 *
 * The register stores one width-bit Value plus the clock level seen on the
 * previous update. width is an integer in 1..64. update() is pure: it
 * evaluates its inputs, returns a new ShiftRegister and never mutates the
 * receiver, so callers can keep old states for undo, history or fan-out.
 *
 * Precedence within one update:
 *   1. asynchronous reset   reset != 0: 1 -> value=0, X/E -> value=E
 *   2. clock edge           only a 0->1 clock edge applies the controls
 *   3. synchronous clear    clear=1 -> value=0
 *   4. synchronous load     load=1 -> value=parallelIn
 *   5. shift                enable=1 -> move by one and insert serialIn
 *   6. hold                 every other case keeps the value
 * An edge whose new or previous clock level is X/E makes the value E. A
 * control, serial or parallel input that is X/E while it is sampled also
 * makes the value E, matching Value's four-state rules. The asynchronous
 * reset overrides the clock, including an edge in the same update;
 * previousClock still records the new clock level so releasing reset does not
 * replay a missed edge.
 *
 * RIGHT shifts towards bit 0: each bit moves down one position, serialIn
 * enters at the top bit and the outgoing end is bit 0. LEFT shifts towards
 * the top bit: each bit moves up one position, serialIn enters at bit 0 and
 * the outgoing end is bit width-1. getSerialOut() returns the bit at the
 * outgoing end of the current value, which is the bit the next enabled shift
 * discards; X/E at that bit yields E.
 */

import { MAX_WIDTH, Sig, Value } from './Value';

export const MIN_SHIFT_WIDTH: number = 1;
export const MAX_SHIFT_WIDTH: number = MAX_WIDTH;

export enum ShiftDirection {
  LEFT = 0,
  RIGHT = 1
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

export class ShiftRegister {
  private readonly width: number;
  private readonly direction: ShiftDirection;
  private readonly value: Value;
  private readonly previousClock: Value;

  /**
   * Creates a register from its configuration and stored state. value must
   * be a width-bit Value; a missing value becomes X and a mismatched width
   * becomes E. previousClock is a one-bit Value.
   */
  constructor(width: number, direction: ShiftDirection = ShiftDirection.RIGHT,
    value: Value | null = null, previousClock: Value = Value.FALSE) {
    if (!Number.isInteger(width) || width < MIN_SHIFT_WIDTH ||
      width > MAX_SHIFT_WIDTH) {
      throw new Error('Shift register width must be an integer in ' +
        MIN_SHIFT_WIDTH + '..' + MAX_SHIFT_WIDTH);
    }
    if (direction !== ShiftDirection.LEFT && direction !== ShiftDirection.RIGHT) {
      throw new Error('Shift register direction must be ShiftDirection.LEFT or ShiftDirection.RIGHT');
    }
    this.width = width;
    this.direction = direction;
    this.value = ShiftRegister.normalizeValue(value, width);
    this.previousClock = single(previousClock);
  }

  /** A power-on register: value=X, previous clock 0. */
  static initial(width: number, direction: ShiftDirection = ShiftDirection.RIGHT): ShiftRegister {
    return new ShiftRegister(width, direction, Value.unknown(width), Value.FALSE);
  }

  getWidth(): number {
    return this.width;
  }

  getDirection(): ShiftDirection {
    return this.direction;
  }

  /** Current parallel value, width bits. */
  getValue(): Value {
    return this.value;
  }

  getPreviousClock(): Value {
    return this.previousClock;
  }

  /**
   * The bit at the outgoing end of the current value: bit 0 for RIGHT, bit
   * width-1 for LEFT. X/E at that bit yields E.
   */
  getSerialOut(): Value {
    const index: number = this.direction === ShiftDirection.RIGHT ? 0 : this.width - 1;
    const bit: Value = this.value.get(index);
    return isKnown(bit) ? bit : Value.ERROR;
  }

  /**
   * Evaluates one simulation step. clock, reset, load, clear, enable and
   * serialIn are one-bit Values; parallelIn is a width-bit Value. A null
   * argument is treated as E, and a parallelIn value of the wrong width
   * makes the value E on load.
   */
  update(clock: Value, reset: Value, load: Value, clear: Value,
    enable: Value, serialIn: Value, parallelIn: Value): ShiftRegister {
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
        next = ShiftRegister.normalizeValue(parallelIn, this.width);
      } else if (!isKnown(enableIn)) {
        next = Value.error(this.width);
      } else if (enableIn.equals(Value.TRUE)) {
        next = ShiftRegister.shift(this.value, this.direction, single(serialIn));
      } else {
        next = this.value;
      }
    } else {
      next = this.value;
    }

    return new ShiftRegister(this.width, this.direction, next, clk);
  }

  /**
   * Shifts a fully defined value one position, inserting the serial bit.
   * An X/E serial bit or a value containing X/E yields all E.
   */
  private static shift(value: Value, direction: ShiftDirection, serialIn: Value): Value {
    const width: number = value.width();
    if (!value.isFullyDefined() || !isKnown(serialIn)) {
      return Value.error(width);
    }
    const serialSig: Sig = serialIn.equals(Value.TRUE) ? Sig.ONE : Sig.ZERO;
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      if (direction === ShiftDirection.RIGHT) {
        out[i] = i < width - 1 ? ShiftRegister.sigAt(value, i + 1) : serialSig;
      } else {
        out[i] = i > 0 ? ShiftRegister.sigAt(value, i - 1) : serialSig;
      }
    }
    return Value.create(out);
  }

  private static sigAt(value: Value, index: number): Sig {
    return value.get(index).equals(Value.TRUE) ? Sig.ONE : Sig.ZERO;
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
