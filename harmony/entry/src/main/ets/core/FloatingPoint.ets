/**
 * Logisim Mobile - IEEE 754 binary32 / binary64 floating point over Value.
 *
 * Bit order follows Value: boolean[0] / Value bit 0 is the least significant
 * bit, so the sign bit of a 32-bit float is bit 31 and of a double is bit 63.
 * A floating-point value is carried in a 32- or 64-bit Value exactly as the
 * component pins carry it; no encoding of Value itself changes here.
 *
 * The 64-bit conversions go through an 8-byte ArrayBuffer with a DataView, and
 * the 32-bit ones through a 4-byte buffer, so host JavaScript numbers never
 * stand in for the bit pattern of a NaN or a signed zero.
 *
 * Arithmetic converts the operands to a host number, performs the operation,
 * and rounds once back to the operand width via DataView.setFloat32 /
 * setFloat64. For binary32 operands this is correctly rounded: a binary64
 * result carries 53 significand bits, more than the 2 * 24 + 2 required for
 * the double rounding to be innocuous for +, -, * and /. Values that are not
 * fully defined (any X or E bit) yield an all-E result at the operand width,
 * as does every other Value-producing operation here.
 *
 * IEEE behavior comes from the host: infinities are produced on overflow,
 * inf - inf and 0 / 0 yield NaN, division by zero yields a signed infinity,
 * +0 and -0 compare equal while keeping their signs through negate/abs, and
 * NaN is unordered in comparisons.
 */

import { Value } from './Value';

/** IEEE 754 class of a floating-point bit pattern. */
export enum FloatClass {
  ZERO = 0,
  SUB_NORMAL = 1,
  NORMAL = 2,
  INFINITE = 3,
  NAN = 4
}

/** Greater / equal / less outputs plus the error output of the comparator. */
export class FloatComparison {
  readonly greater: Value;
  readonly equal: Value;
  readonly less: Value;
  readonly error: Value;

  constructor(greater: Value, equal: Value, less: Value, error: Value) {
    if (greater.width() !== 1 || equal.width() !== 1 || less.width() !== 1 ||
      error.width() !== 1) {
      throw new Error('FloatComparison outputs must be single-bit values');
    }
    this.greater = greater;
    this.equal = equal;
    this.less = less;
    this.error = error;
  }
}

enum FloatOp {
  ADD,
  SUBTRACT,
  MULTIPLY,
  DIVIDE
}

/** Widths, fields and bias of the two supported formats. */
const SINGLE_WIDTH: number = 32;
const DOUBLE_WIDTH: number = 64;
const SINGLE_EXPONENT_BITS: number = 8;
const DOUBLE_EXPONENT_BITS: number = 11;
const SINGLE_FRACTION_BITS: number = 23;
const DOUBLE_FRACTION_BITS: number = 52;
const SINGLE_BYTES: number = 4;
const DOUBLE_BYTES: number = 8;
const BYTE_BITS: number = 8;

export class FloatingPoint {
  static readonly SINGLE_WIDTH: number = SINGLE_WIDTH;
  static readonly DOUBLE_WIDTH: number = DOUBLE_WIDTH;

  private static checkValue(value: Value, what: string): void {
    if (value === null || value === undefined) {
      throw new Error('FloatingPoint ' + what + ' is missing');
    }
    const width: number = value.width();
    if (width !== SINGLE_WIDTH && width !== DOUBLE_WIDTH) {
      throw new Error('FloatingPoint ' + what + ' must be 32 or 64 bits wide');
    }
  }

  private static checkSingle(value: Value, what: string): void {
    if (value === null || value === undefined || value.width() !== SINGLE_WIDTH) {
      throw new Error('FloatingPoint ' + what + ' must be 32 bits wide');
    }
  }

  private static requireDefined(value: Value, what: string): void {
    if (!value.isFullyDefined()) {
      throw new Error('FloatingPoint ' + what + ' requires a fully defined value');
    }
  }

  private static requireSameWidth(a: Value, b: Value): void {
    FloatingPoint.checkValue(a, 'a');
    FloatingPoint.checkValue(b, 'b');
    if (a.width() !== b.width()) {
      throw new Error('FloatingPoint operands must have the same width');
    }
  }

  private static exponentBits(width: number): number {
    return width === SINGLE_WIDTH ? SINGLE_EXPONENT_BITS : DOUBLE_EXPONENT_BITS;
  }

  private static fractionBits(width: number): number {
    return width === SINGLE_WIDTH ? SINGLE_FRACTION_BITS : DOUBLE_FRACTION_BITS;
  }

  /** Copies a fully defined value into a boolean[] with bit 0 least significant. */
  private static bitsOf(value: Value): boolean[] {
    const width: number = value.width();
    const bits: boolean[] = new Array<boolean>(width);
    for (let i: number = 0; i < width; i++) {
      bits[i] = value.get(i).equals(Value.TRUE);
    }
    return bits;
  }

  private static writeBytes(view: DataView, bits: boolean[]): void {
    const byteCount: number = bits.length / BYTE_BITS;
    for (let b: number = 0; b < byteCount; b++) {
      let byte: number = 0;
      for (let i: number = 0; i < BYTE_BITS; i++) {
        if (bits[b * BYTE_BITS + i]) {
          byte += 1 << i;
        }
      }
      view.setUint8(b, byte);
    }
  }

  private static readBits(view: DataView, byteCount: number): boolean[] {
    const bits: boolean[] = new Array<boolean>(byteCount * BYTE_BITS);
    for (let b: number = 0; b < byteCount; b++) {
      const byte: number = view.getUint8(b);
      for (let i: number = 0; i < BYTE_BITS; i++) {
        bits[b * BYTE_BITS + i] = ((byte >> i) & 1) === 1;
      }
    }
    return bits;
  }

  private static checkBitArray(bits: boolean[], expectedWidth: number): void {
    if (bits === null || bits === undefined || bits.length !== expectedWidth) {
      throw new Error('FloatingPoint requires exactly ' + expectedWidth + ' bits');
    }
  }

  // ----- bit-pattern conversion -------------------------------------------

  /** 32-bit float Value -> boolean[32]; input must be fully defined. */
  static toFloatBits(value: Value): boolean[] {
    FloatingPoint.checkSingle(value, 'value');
    FloatingPoint.requireDefined(value, 'toFloatBits');
    return FloatingPoint.bitsOf(value);
  }

  /** boolean[32] -> 32-bit float Value; the pattern is kept verbatim. */
  static fromFloatBits(bits: boolean[]): Value {
    FloatingPoint.checkBitArray(bits, SINGLE_WIDTH);
    return Value.known(SINGLE_WIDTH, bits);
  }

  /** 64-bit double Value -> boolean[64]; input must be fully defined. */
  static toDoubleBits(value: Value): boolean[] {
    if (value === null || value === undefined || value.width() !== DOUBLE_WIDTH) {
      throw new Error('FloatingPoint value must be 64 bits wide');
    }
    FloatingPoint.requireDefined(value, 'toDoubleBits');
    return FloatingPoint.bitsOf(value);
  }

  /** boolean[64] -> 64-bit double Value; the pattern is kept verbatim. */
  static fromDoubleBits(bits: boolean[]): Value {
    FloatingPoint.checkBitArray(bits, DOUBLE_WIDTH);
    return Value.known(DOUBLE_WIDTH, bits);
  }

  /** 32-bit float Value -> host number (exact; a float always fits a double). */
  static toFloat(value: Value): number {
    FloatingPoint.checkSingle(value, 'value');
    FloatingPoint.requireDefined(value, 'toFloat');
    const bits: boolean[] = FloatingPoint.bitsOf(value);
    const buffer: ArrayBuffer = new ArrayBuffer(SINGLE_BYTES);
    const view: DataView = new DataView(buffer);
    FloatingPoint.writeBytes(view, bits);
    return view.getFloat32(0, false);
  }

  /** Host number -> 32-bit float Value, rounded once to binary32. */
  static fromFloat(value: number): Value {
    const buffer: ArrayBuffer = new ArrayBuffer(SINGLE_BYTES);
    const view: DataView = new DataView(buffer);
    view.setFloat32(0, value, false);
    return Value.known(SINGLE_WIDTH, FloatingPoint.readBits(view, SINGLE_BYTES));
  }

  /** 64-bit double Value -> host number. */
  static toDouble(value: Value): number {
    if (value === null || value === undefined || value.width() !== DOUBLE_WIDTH) {
      throw new Error('FloatingPoint value must be 64 bits wide');
    }
    FloatingPoint.requireDefined(value, 'toDouble');
    const bits: boolean[] = FloatingPoint.bitsOf(value);
    const buffer: ArrayBuffer = new ArrayBuffer(DOUBLE_BYTES);
    const view: DataView = new DataView(buffer);
    FloatingPoint.writeBytes(view, bits);
    return view.getFloat64(0, false);
  }

  /** Host number -> 64-bit double Value. */
  static fromDouble(value: number): Value {
    const buffer: ArrayBuffer = new ArrayBuffer(DOUBLE_BYTES);
    const view: DataView = new DataView(buffer);
    view.setFloat64(0, value, false);
    return Value.known(DOUBLE_WIDTH, FloatingPoint.readBits(view, DOUBLE_BYTES));
  }

  // ----- classification ---------------------------------------------------

  private static exponentAllOne(bits: boolean[], width: number): boolean {
    const start: number = FloatingPoint.fractionBits(width);
    const count: number = FloatingPoint.exponentBits(width);
    for (let i: number = 0; i < count; i++) {
      if (!bits[start + i]) {
        return false;
      }
    }
    return true;
  }

  private static exponentAllZero(bits: boolean[], width: number): boolean {
    const start: number = FloatingPoint.fractionBits(width);
    const count: number = FloatingPoint.exponentBits(width);
    for (let i: number = 0; i < count; i++) {
      if (bits[start + i]) {
        return false;
      }
    }
    return true;
  }

  private static fractionAllZero(bits: boolean[], width: number): boolean {
    const count: number = FloatingPoint.fractionBits(width);
    for (let i: number = 0; i < count; i++) {
      if (bits[i]) {
        return false;
      }
    }
    return true;
  }

  /** IEEE class of a 32- or 64-bit pattern; the sign is ignored. */
  static classify(value: Value): FloatClass {
    FloatingPoint.checkValue(value, 'value');
    FloatingPoint.requireDefined(value, 'classify');
    const width: number = value.width();
    const bits: boolean[] = FloatingPoint.bitsOf(value);
    if (FloatingPoint.exponentAllOne(bits, width)) {
      return FloatingPoint.fractionAllZero(bits, width) ?
        FloatClass.INFINITE : FloatClass.NAN;
    }
    if (FloatingPoint.exponentAllZero(bits, width)) {
      return FloatingPoint.fractionAllZero(bits, width) ?
        FloatClass.ZERO : FloatClass.SUB_NORMAL;
    }
    return FloatClass.NORMAL;
  }

  /** True when the sign bit is set, including -0 and negative NaN. */
  static isNegative(value: Value): boolean {
    FloatingPoint.checkValue(value, 'value');
    FloatingPoint.requireDefined(value, 'isNegative');
    const sign: Value = value.get(value.width() - 1);
    return sign.equals(Value.TRUE);
  }

  static isNaN(value: Value): boolean {
    return FloatingPoint.classify(value) === FloatClass.NAN;
  }

  static isInfinite(value: Value): boolean {
    return FloatingPoint.classify(value) === FloatClass.INFINITE;
  }

  static isZero(value: Value): boolean {
    return FloatingPoint.classify(value) === FloatClass.ZERO;
  }

  static isSubNormal(value: Value): boolean {
    return FloatingPoint.classify(value) === FloatClass.SUB_NORMAL;
  }

  // ----- arithmetic -------------------------------------------------------

  private static toNumber(value: Value): number {
    return value.width() === SINGLE_WIDTH ?
      FloatingPoint.toFloat(value) : FloatingPoint.toDouble(value);
  }

  private static fromNumber(value: number, width: number): Value {
    return width === SINGLE_WIDTH ?
      FloatingPoint.fromFloat(value) : FloatingPoint.fromDouble(value);
  }

  private static operandWidth(a: Value, b: Value): number {
    FloatingPoint.requireSameWidth(a, b);
    if (!a.isFullyDefined() || !b.isFullyDefined()) {
      return -1;
    }
    return a.width();
  }

  private static binary(a: Value, b: Value, op: FloatOp): Value {
    const width: number = FloatingPoint.operandWidth(a, b);
    if (width < 0) {
      // A non-deterministic operand poisons the whole result, as upstream.
      return Value.error(a.width());
    }
    const x: number = FloatingPoint.toNumber(a);
    const y: number = FloatingPoint.toNumber(b);
    let result: number;
    switch (op) {
      case FloatOp.ADD:
        result = x + y;
        break;
      case FloatOp.SUBTRACT:
        result = x - y;
        break;
      case FloatOp.MULTIPLY:
        result = x * y;
        break;
      case FloatOp.DIVIDE:
        result = x / y;
        break;
      default:
        throw new Error('Unsupported floating point operation');
    }
    return FloatingPoint.fromNumber(result, width);
  }

  /** a + b at the common 32- or 64-bit width. */
  static add(a: Value, b: Value): Value {
    return FloatingPoint.binary(a, b, FloatOp.ADD);
  }

  /** a - b at the common 32- or 64-bit width. */
  static subtract(a: Value, b: Value): Value {
    return FloatingPoint.binary(a, b, FloatOp.SUBTRACT);
  }

  /** a * b at the common 32- or 64-bit width. */
  static multiply(a: Value, b: Value): Value {
    return FloatingPoint.binary(a, b, FloatOp.MULTIPLY);
  }

  /** a / b at the common 32- or 64-bit width. */
  static divide(a: Value, b: Value): Value {
    return FloatingPoint.binary(a, b, FloatOp.DIVIDE);
  }

  /**
   * Flips the sign bit, so -0, infinities and NaN payloads survive and a
   * non-deterministic input becomes all E.
   */
  static negate(value: Value): Value {
    FloatingPoint.checkValue(value, 'value');
    if (!value.isFullyDefined()) {
      return Value.error(value.width());
    }
    const bits: boolean[] = FloatingPoint.bitsOf(value);
    bits[bits.length - 1] = !bits[bits.length - 1];
    return Value.known(value.width(), bits);
  }

  /** Clears the sign bit; everything else about the pattern is kept. */
  static abs(value: Value): Value {
    FloatingPoint.checkValue(value, 'value');
    if (!value.isFullyDefined()) {
      return Value.error(value.width());
    }
    const bits: boolean[] = FloatingPoint.bitsOf(value);
    bits[bits.length - 1] = false;
    return Value.known(value.width(), bits);
  }

  /**
   * Floating-point comparison. greater/equal/less are one bit each and only
   * one is 1 for ordered operands; +0 equals -0. A NaN operand sets error to
   * 1 with all three relation outputs 0, matching the upstream FP comparator.
   * A non-deterministic operand makes every output E.
   */
  static compare(a: Value, b: Value): FloatComparison {
    const width: number = FloatingPoint.operandWidth(a, b);
    if (width < 0) {
      return new FloatComparison(Value.ERROR, Value.ERROR, Value.ERROR, Value.ERROR);
    }
    const x: number = FloatingPoint.toNumber(a);
    const y: number = FloatingPoint.toNumber(b);
    if (Number.isNaN(x) || Number.isNaN(y)) {
      return new FloatComparison(Value.FALSE, Value.FALSE, Value.FALSE, Value.TRUE);
    }
    if (x > y) {
      return new FloatComparison(Value.TRUE, Value.FALSE, Value.FALSE, Value.FALSE);
    }
    if (x < y) {
      return new FloatComparison(Value.FALSE, Value.FALSE, Value.TRUE, Value.FALSE);
    }
    return new FloatComparison(Value.FALSE, Value.TRUE, Value.FALSE, Value.FALSE);
  }

  // ----- raw 32-bit reinterpretation --------------------------------------

  /**
   * The 32 bit pattern of a float as an unsigned integer Value, like
   * Float.floatToIntBits. A non-deterministic input yields all E.
   */
  static toIntBits(value: Value): Value {
    FloatingPoint.checkSingle(value, 'value');
    if (!value.isFullyDefined()) {
      return Value.error(SINGLE_WIDTH);
    }
    return Value.known(SINGLE_WIDTH, FloatingPoint.bitsOf(value));
  }

  /** Reinterprets a 32-bit integer Value as a float bit pattern. */
  static fromIntBits(bits: Value): Value {
    FloatingPoint.checkSingle(bits, 'bits');
    if (!bits.isFullyDefined()) {
      return Value.error(SINGLE_WIDTH);
    }
    return Value.known(SINGLE_WIDTH, FloatingPoint.bitsOf(bits));
  }
}
