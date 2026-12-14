/**
 * Logisim Mobile - multi-bit four-state value, following Logisim's Value.
 *
 * A value is stored as at most 64 Sig entries; index 0 is the least
 * significant bit. Keeping bits in an array avoids BigInt and the 32-bit
 * limits of JavaScript bitwise operators.
 *
 * Per-bit semantics match the upstream implementation:
 *   AND  0 dominates; 1 only when both are 1; otherwise E
 *   OR   1 dominates; 0 only when both are 0; otherwise E
 *   XOR  any X or E bit yields E
 *   NOT  X and E yield E
 * For differing widths, the missing high bits of the narrower value are
 * treated as known 0 for and/or/xor, as upstream's mask arithmetic does.
 */

export enum Sig {
  ZERO = 0,
  ONE = 1,
  UNKNOWN = 2,
  ERROR = 3
}

/** A single four-state signal; alias kept for callers that prefer the noun. */
export type Signal = Sig;

export const MAX_WIDTH: number = 64;

const CHAR_ZERO: string = '0';
const CHAR_ONE: string = '1';
const CHAR_UNKNOWN: string = 'X';
const CHAR_ERROR: string = 'E';
const CHAR_DONTCARE: string = '-';

export class Value {
  static readonly NIL: Value = new Value(new Array<Sig>(0));
  static readonly FALSE: Value = new Value(Value.single(Sig.ZERO));
  static readonly TRUE: Value = new Value(Value.single(Sig.ONE));
  static readonly UNKNOWN: Value = new Value(Value.single(Sig.UNKNOWN));
  static readonly ERROR: Value = new Value(Value.single(Sig.ERROR));

  private readonly bits: Sig[];

  private constructor(bits: Sig[]) {
    this.bits = bits;
  }

  private static single(sig: Sig): Sig[] {
    const out: Sig[] = new Array<Sig>(1);
    out[0] = sig;
    return out;
  }

  private static checkWidth(width: number): void {
    if (!Number.isInteger(width) || width < 0 || width > MAX_WIDTH) {
      throw new Error('Value width must be an integer in 0..' + MAX_WIDTH);
    }
  }

  private static charOf(sig: Sig): string {
    if (sig === Sig.ZERO) {
      return CHAR_ZERO;
    }
    if (sig === Sig.ONE) {
      return CHAR_ONE;
    }
    if (sig === Sig.UNKNOWN) {
      return CHAR_UNKNOWN;
    }
    return CHAR_ERROR;
  }

  static create(signals: Sig[]): Value {
    Value.checkWidth(signals.length);
    if (signals.length === 0) {
      return Value.NIL;
    }
    if (signals.length === 1) {
      const sig: Sig = signals[0];
      if (sig === Sig.ZERO) {
        return Value.FALSE;
      }
      if (sig === Sig.ONE) {
        return Value.TRUE;
      }
      if (sig === Sig.UNKNOWN) {
        return Value.UNKNOWN;
      }
      return Value.ERROR;
    }
    return new Value(signals.slice());
  }

  /** Builds a fully known value; values[0] is the least significant bit. */
  static known(width: number, values: boolean[]): Value {
    Value.checkWidth(width);
    if (width === 0) {
      return Value.NIL;
    }
    if (values.length !== width) {
      throw new Error('Expected ' + width + ' boolean bits, got ' + values.length);
    }
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      out[i] = values[i] ? Sig.ONE : Sig.ZERO;
    }
    return Value.create(out);
  }

  /** All bits unknown (X); width 0 yields NIL. */
  static unknown(width: number): Value {
    Value.checkWidth(width);
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      out[i] = Sig.UNKNOWN;
    }
    return Value.create(out);
  }

  /** All bits error (E); width 0 yields NIL. */
  static error(width: number): Value {
    Value.checkWidth(width);
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      out[i] = Sig.ERROR;
    }
    return Value.create(out);
  }

  width(): number {
    return this.bits.length;
  }

  getWidth(): number {
    return this.bits.length;
  }

  isFullyDefined(): boolean {
    if (this.bits.length === 0) {
      return false;
    }
    for (let i: number = 0; i < this.bits.length; i++) {
      const sig: Sig = this.bits[i];
      if (sig !== Sig.ZERO && sig !== Sig.ONE) {
        return false;
      }
    }
    return true;
  }

  isErrorValue(): boolean {
    for (let i: number = 0; i < this.bits.length; i++) {
      if (this.bits[i] === Sig.ERROR) {
        return true;
      }
    }
    return false;
  }

  equals(other: Value): boolean {
    if (this.bits.length !== other.bits.length) {
      return false;
    }
    for (let i: number = 0; i < this.bits.length; i++) {
      if (this.bits[i] !== other.bits[i]) {
        return false;
      }
    }
    return true;
  }

  /** Out-of-range reads return E, as upstream does. */
  get(which: number): Value {
    if (which < 0 || which >= this.bits.length) {
      return Value.ERROR;
    }
    const sig: Sig = this.bits[which];
    if (sig === Sig.ERROR) {
      return Value.ERROR;
    }
    if (sig === Sig.UNKNOWN) {
      return Value.UNKNOWN;
    }
    return sig === Sig.ONE ? Value.TRUE : Value.FALSE;
  }

  set(which: number, val: Value): Value {
    if (val.bits.length !== 1) {
      throw new Error('Cannot set multiple values');
    }
    if (which < 0 || which >= this.bits.length) {
      throw new Error('Attempt to set outside value width');
    }
    if (this.bits.length === 1) {
      return val;
    }
    const out: Sig[] = this.bits.slice();
    out[which] = val.bits[0];
    return Value.create(out);
  }

  and(other: Value): Value {
    const width: number = Math.max(this.bits.length, other.bits.length);
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      const a: Sig = this.bitAt(i, Sig.ZERO);
      const b: Sig = other.bitAt(i, Sig.ZERO);
      if (a === Sig.ZERO || b === Sig.ZERO) {
        out[i] = Sig.ZERO;
      } else if (a === Sig.ONE && b === Sig.ONE) {
        out[i] = Sig.ONE;
      } else {
        out[i] = Sig.ERROR;
      }
    }
    return Value.create(out);
  }

  or(other: Value): Value {
    const width: number = Math.max(this.bits.length, other.bits.length);
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      const a: Sig = this.bitAt(i, Sig.ZERO);
      const b: Sig = other.bitAt(i, Sig.ZERO);
      if (a === Sig.ONE || b === Sig.ONE) {
        out[i] = Sig.ONE;
      } else if (a === Sig.ZERO && b === Sig.ZERO) {
        out[i] = Sig.ZERO;
      } else {
        out[i] = Sig.ERROR;
      }
    }
    return Value.create(out);
  }

  xor(other: Value): Value {
    if (this.bits.length <= 1 && other.bits.length <= 1) {
      if (this.bits.length === 0 || other.bits.length === 0) {
        return Value.ERROR;
      }
      const a: Sig = this.bits[0];
      const b: Sig = other.bits[0];
      if (a === Sig.ERROR || b === Sig.ERROR) {
        return Value.ERROR;
      }
      if (a === Sig.UNKNOWN || b === Sig.UNKNOWN) {
        return Value.ERROR;
      }
      return a === b ? Value.FALSE : Value.TRUE;
    }
    const width: number = Math.max(this.bits.length, other.bits.length);
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      const a: Sig = this.bitAt(i, Sig.ZERO);
      const b: Sig = other.bitAt(i, Sig.ZERO);
      if (a === Sig.ERROR || b === Sig.ERROR || a === Sig.UNKNOWN || b === Sig.UNKNOWN) {
        out[i] = Sig.ERROR;
      } else {
        out[i] = a === b ? Sig.ZERO : Sig.ONE;
      }
    }
    return Value.create(out);
  }

  not(): Value {
    if (this.bits.length <= 1) {
      if (this.bits.length === 1) {
        const sig: Sig = this.bits[0];
        if (sig === Sig.ZERO) {
          return Value.TRUE;
        }
        if (sig === Sig.ONE) {
          return Value.FALSE;
        }
      }
      return Value.ERROR;
    }
    const out: Sig[] = new Array<Sig>(this.bits.length);
    for (let i: number = 0; i < this.bits.length; i++) {
      const sig: Sig = this.bits[i];
      if (sig === Sig.ZERO) {
        out[i] = Sig.ONE;
      } else if (sig === Sig.ONE) {
        out[i] = Sig.ZERO;
      } else {
        out[i] = Sig.ERROR;
      }
    }
    return Value.create(out);
  }

  /**
   * Driver merge: NIL is neutral, X yields to a known bit, two different
   * known bits conflict to E, two X bits stay X. Bits beyond the narrower
   * operand are X, so unequal widths still produce a value at the wider size.
   */
  combine(other: Value): Value {
    if (this.bits.length === 0) {
      return other;
    }
    if (other.bits.length === 0) {
      return this;
    }
    const width: number = Math.max(this.bits.length, other.bits.length);
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      const a: Sig = this.bitAt(i, Sig.UNKNOWN);
      const b: Sig = other.bitAt(i, Sig.UNKNOWN);
      if (a === Sig.ERROR || b === Sig.ERROR) {
        out[i] = Sig.ERROR;
      } else if (a === Sig.UNKNOWN && b === Sig.UNKNOWN) {
        out[i] = Sig.UNKNOWN;
      } else if (a === Sig.UNKNOWN) {
        out[i] = b;
      } else if (b === Sig.UNKNOWN) {
        out[i] = a;
      } else {
        out[i] = a === b ? a : Sig.ERROR;
      }
    }
    return Value.create(out);
  }

  /**
   * Widens to newWidth, filling the new high bits with the given one-bit
   * value. A non-single-bit fill (including NIL) fills with X, matching the
   * upstream fallback branch.
   */
  extendWidth(newWidth: number, fill: Value): Value {
    if (newWidth === this.bits.length) {
      return this;
    }
    Value.checkWidth(newWidth);
    if (newWidth < this.bits.length) {
      throw new Error('Cannot shrink a value with extendWidth');
    }
    const fillSig: Sig = fill.bits.length === 1 ? fill.bits[0] : Sig.UNKNOWN;
    const out: Sig[] = new Array<Sig>(newWidth);
    for (let i: number = 0; i < newWidth; i++) {
      out[i] = i < this.bits.length ? this.bits[i] : fillSig;
    }
    return Value.create(out);
  }

  toBinaryString(): string {
    if (this.bits.length === 0) {
      return CHAR_DONTCARE;
    }
    if (this.bits.length === 1) {
      return Value.charOf(this.bits[0]);
    }
    let ret: string = '';
    for (let i: number = this.bits.length - 1; i >= 0; i--) {
      ret += Value.charOf(this.bits[i]);
    }
    return ret;
  }

  /** One character per nibble, high nibble first; E wins over X in a nibble. */
  toHexString(): string {
    if (this.bits.length <= 1) {
      return this.toBinaryString();
    }
    const digits: number = Math.floor((this.bits.length + 3) / 4);
    const out: string[] = new Array<string>(digits);
    for (let i: number = 0; i < digits; i++) {
      const k: number = digits - 1 - i;
      const first: number = 4 * k;
      const last: number = Math.min(this.bits.length, 4 * (k + 1));
      let digit: number = 0;
      let special: string = '';
      for (let j: number = last - 1; j >= first; j--) {
        const sig: Sig = this.bits[j];
        if (sig === Sig.ERROR) {
          special = CHAR_ERROR;
          break;
        }
        if (sig === Sig.UNKNOWN) {
          special = CHAR_UNKNOWN;
          break;
        }
        digit = 2 * digit + (sig === Sig.ONE ? 1 : 0);
      }
      out[i] = special !== '' ? special : digit.toString(16);
    }
    return out.join('');
  }

  toString(): string {
    return this.toBinaryString();
  }

  private bitAt(index: number, absent: Sig): Sig {
    return index < this.bits.length ? this.bits[index] : absent;
  }
}
