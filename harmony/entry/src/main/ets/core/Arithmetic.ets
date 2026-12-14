/**
 * Logisim Mobile - four-state arithmetic over Value.
 *
 * Every operation works one bit at a time on Sig entries; no value is ever
 * converted to a JavaScript number, so widths up to 64 bits are exact.
 * Operands of different widths are zero-extended (sign-extended for the
 * signed compare) and the result uses the widest operand:
 *   add / subtract  max(width) + 1 bits, top bit is the carry / borrow
 *                   (a 64-bit operand keeps 64 result bits, since Value caps
 *                   at 64; the extra bit is still returned separately)
 *   compare         one bit
 *   shifts          same width as the shifted operand
 *
 * If any operand (including the incoming carry or borrow) contains X or E,
 * the result is all E at the output width and the carry/borrow bit is E.
 */

import { Value, Sig, MAX_WIDTH } from './Value';

/** Sum of two values plus the carry-out bit. */
export class AddResult {
  readonly value: Value;
  readonly carry: Value;

  constructor(value: Value, carry: Value) {
    if (value === null || value === undefined) {
      throw new Error('AddResult value is missing');
    }
    if (carry === null || carry === undefined || carry.width() !== 1) {
      throw new Error('AddResult carry must be a single-bit Value');
    }
    this.value = value;
    this.carry = carry;
  }
}

/** Difference of two values plus the borrow-out bit. */
export class SubResult {
  readonly value: Value;
  readonly borrow: Value;

  constructor(value: Value, borrow: Value) {
    if (value === null || value === undefined) {
      throw new Error('SubResult value is missing');
    }
    if (borrow === null || borrow === undefined || borrow.width() !== 1) {
      throw new Error('SubResult borrow must be a single-bit Value');
    }
    this.value = value;
    this.borrow = borrow;
  }
}

export class Arithmetic {
  private static sigOf(value: Value, index: number, absent: Sig): Sig {
    if (index < 0 || index >= value.width()) {
      return absent;
    }
    const bit: Value = value.get(index);
    if (bit.equals(Value.TRUE)) {
      return Sig.ONE;
    }
    if (bit.equals(Value.FALSE)) {
      return Sig.ZERO;
    }
    if (bit.equals(Value.UNKNOWN)) {
      return Sig.UNKNOWN;
    }
    return Sig.ERROR;
  }

  private static isOne(value: Value, index: number): boolean {
    return Arithmetic.sigOf(value, index, Sig.ZERO) === Sig.ONE;
  }

  private static hasSpecial(value: Value): boolean {
    for (let i: number = 0; i < value.width(); i++) {
      const sig: Sig = Arithmetic.sigOf(value, i, Sig.ZERO);
      if (sig !== Sig.ZERO && sig !== Sig.ONE) {
        return true;
      }
    }
    return false;
  }

  private static checkBit(value: Value, name: string): void {
    if (value === null || value === undefined || value.width() !== 1) {
      throw new Error('Arithmetic ' + name + ' must be a single-bit Value');
    }
  }

  private static checkAmount(amount: number): void {
    if (!Number.isSafeInteger(amount) || amount < 0) {
      throw new Error('Arithmetic shift amount must be a non-negative safe integer');
    }
  }

  private static bitValue(one: boolean): Value {
    return one ? Value.TRUE : Value.FALSE;
  }

  private static sigValue(one: boolean): Sig {
    return one ? Sig.ONE : Sig.ZERO;
  }

  /**
   * a + b + carryIn. The result has max(width) + 1 bits; its top bit and the
   * returned carry hold the same carry-out.
   */
  static add(a: Value, b: Value, carryIn: Value): AddResult {
    Arithmetic.checkBit(carryIn, 'carryIn');
    const width: number = Math.max(a.width(), b.width());
    const resultWidth: number = width < MAX_WIDTH ? width + 1 : MAX_WIDTH;
    if (Arithmetic.hasSpecial(a) || Arithmetic.hasSpecial(b) ||
      Arithmetic.hasSpecial(carryIn)) {
      return new AddResult(Value.error(resultWidth), Value.ERROR);
    }
    const out: Sig[] = new Array<Sig>(resultWidth);
    let carry: number = Arithmetic.isOne(carryIn, 0) ? 1 : 0;
    for (let i: number = 0; i < width; i++) {
      const aBit: number = Arithmetic.isOne(a, i) ? 1 : 0;
      const bBit: number = Arithmetic.isOne(b, i) ? 1 : 0;
      const total: number = aBit + bBit + carry;
      out[i] = Arithmetic.sigValue((total & 1) === 1);
      carry = total >= 2 ? 1 : 0;
    }
    if (width < MAX_WIDTH) {
      out[width] = Arithmetic.sigValue(carry === 1);
    }
    return new AddResult(Value.create(out), Arithmetic.bitValue(carry === 1));
  }

  /**
   * a - b - borrowIn. The result has max(width) + 1 bits; its top bit and the
   * returned borrow hold the same borrow-out.
   */
  static subtract(a: Value, b: Value, borrowIn: Value): SubResult {
    Arithmetic.checkBit(borrowIn, 'borrowIn');
    const width: number = Math.max(a.width(), b.width());
    const resultWidth: number = width < MAX_WIDTH ? width + 1 : MAX_WIDTH;
    if (Arithmetic.hasSpecial(a) || Arithmetic.hasSpecial(b) ||
      Arithmetic.hasSpecial(borrowIn)) {
      return new SubResult(Value.error(resultWidth), Value.ERROR);
    }
    const out: Sig[] = new Array<Sig>(resultWidth);
    let borrow: number = Arithmetic.isOne(borrowIn, 0) ? 1 : 0;
    for (let i: number = 0; i < width; i++) {
      const aBit: number = Arithmetic.isOne(a, i) ? 1 : 0;
      const bBit: number = Arithmetic.isOne(b, i) ? 1 : 0;
      const diff: number = aBit - bBit - borrow;
      if (diff < 0) {
        out[i] = Arithmetic.sigValue(diff === -1);
        borrow = 1;
      } else {
        out[i] = Arithmetic.sigValue(diff === 1);
        borrow = 0;
      }
    }
    if (width < MAX_WIDTH) {
      out[width] = Arithmetic.sigValue(borrow === 1);
    }
    return new SubResult(Value.create(out), Arithmetic.bitValue(borrow === 1));
  }

  /** One bit: 1 when a < b as unsigned integers, otherwise 0. */
  static compareUnsigned(a: Value, b: Value): Value {
    if (Arithmetic.hasSpecial(a) || Arithmetic.hasSpecial(b)) {
      return Value.ERROR;
    }
    const width: number = Math.max(a.width(), b.width());
    for (let i: number = width - 1; i >= 0; i--) {
      const aBit: boolean = Arithmetic.isOne(a, i);
      const bBit: boolean = Arithmetic.isOne(b, i);
      if (aBit !== bBit) {
        return Arithmetic.bitValue(!aBit);
      }
    }
    return Value.FALSE;
  }

  /** One bit: 1 when a < b in two's complement, otherwise 0. */
  static compareSigned(a: Value, b: Value): Value {
    if (Arithmetic.hasSpecial(a) || Arithmetic.hasSpecial(b)) {
      return Value.ERROR;
    }
    const width: number = Math.max(a.width(), b.width());
    const aSign: boolean = a.width() > 0 && Arithmetic.isOne(a, a.width() - 1);
    const bSign: boolean = b.width() > 0 && Arithmetic.isOne(b, b.width() - 1);
    if (aSign !== bSign) {
      return Arithmetic.bitValue(aSign);
    }
    for (let i: number = width - 1; i >= 0; i--) {
      const aBit: boolean = i < a.width() ? Arithmetic.isOne(a, i) : aSign;
      const bBit: boolean = i < b.width() ? Arithmetic.isOne(b, i) : bSign;
      if (aBit !== bBit) {
        return Arithmetic.bitValue(!aBit);
      }
    }
    return Value.FALSE;
  }

  /** Shifts left by amount, filling with zeros; result keeps a's width. */
  static shiftLeft(a: Value, amount: number): Value {
    Arithmetic.checkAmount(amount);
    const width: number = a.width();
    if (Arithmetic.hasSpecial(a)) {
      return Value.error(width);
    }
    if (width === 0) {
      return Value.NIL;
    }
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      const src: number = i - amount;
      out[i] = Arithmetic.sigValue(src >= 0 && src < width && Arithmetic.isOne(a, src));
    }
    return Value.create(out);
  }

  /** Shifts right by amount, filling with zeros; result keeps a's width. */
  static shiftRightLogical(a: Value, amount: number): Value {
    Arithmetic.checkAmount(amount);
    const width: number = a.width();
    if (Arithmetic.hasSpecial(a)) {
      return Value.error(width);
    }
    if (width === 0) {
      return Value.NIL;
    }
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      const src: number = i + amount;
      out[i] = Arithmetic.sigValue(src < width && Arithmetic.isOne(a, src));
    }
    return Value.create(out);
  }

  /** Shifts right by amount, filling with the original sign bit. */
  static shiftRightArithmetic(a: Value, amount: number): Value {
    Arithmetic.checkAmount(amount);
    const width: number = a.width();
    if (Arithmetic.hasSpecial(a)) {
      return Value.error(width);
    }
    if (width === 0) {
      return Value.NIL;
    }
    const sign: boolean = Arithmetic.isOne(a, width - 1);
    const out: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      const src: number = i + amount;
      out[i] = Arithmetic.sigValue(src < width ? Arithmetic.isOne(a, src) : sign);
    }
    return Value.create(out);
  }
}
