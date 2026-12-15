/**
 * Logisim Mobile - IEEE 754 floating point over Value for 8/16/32/64 bits.
 *
 * Supported formats follow upstream logisim-evolution:
 *   width  1 sign + exponent + fraction, bias
 *   8      1 + 4 + 3,  bias 7   (MiniFloat miniFloat143, as FpHdl Format.of)
 *   16     1 + 5 + 10, bias 15  (binary16, Float.floatToFloat16)
 *   32     1 + 8 + 23, bias 127 (binary32)
 *   64     1 + 11 + 52, bias 1023 (binary64)
 *
 * Bit order follows Value: boolean[0] / Value bit 0 is the least significant
 * bit, so the sign bit is bit width-1.  A floating-point value is carried in
 * a Value of the format width exactly as the component pins carry it; no
 * encoding of Value itself changes here.  All byte packing into DataView is
 * little-endian so it matches that significance order.
 *
 * Encoding of 8- and 16-bit results matches upstream Value.createKnown(width,
 * double): the double is first narrowed to binary32 (Java's (float) cast) and
 * then MiniFloat.floatToMiniFloat143 / Float.floatToFloat16 is applied.  The
 * 8-bit format reserves exponent all ones with a zero fraction for infinity
 * and with a non-zero fraction for NaN, exactly like MiniFloat and FpHdl.
 *
 * Arithmetic converts the operands to a host number (decoding 8/16 exactly),
 * performs the operation, and converts back to the operand width.  Values
 * that are not fully defined (any X or E bit) yield an all-E result at the
 * operand width for the direct Value APIs here, while component evaluators
 * turn them into known NaN patterns with the error flag set, as upstream.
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

/** Widths, fields and bias of the four supported formats. */
const FLOAT8_WIDTH: number = 8;
const FLOAT16_WIDTH: number = 16;
const SINGLE_WIDTH: number = 32;
const DOUBLE_WIDTH: number = 64;
const BYTE_BITS: number = 8;
const FLOAT32_BYTES: number = 4;
const FLOAT64_BYTES: number = 8;
const FLOAT32_SIGN_INDEX: number = 31;
const FLOAT32_FRACTION_BITS: number = 23;
const FLOAT32_EXPONENT_ALL_ONE: number = 0xff;
const FLOAT32_FRACTION_MASK: number = 0x7fffff;
const FLOAT32_IMPLICIT_BIT: number = 0x800000;

function exponentBitsOf(width: number): number {
  if (width === FLOAT8_WIDTH) {
    return 4;
  }
  if (width === FLOAT16_WIDTH) {
    return 5;
  }
  if (width === SINGLE_WIDTH) {
    return 8;
  }
  if (width === DOUBLE_WIDTH) {
    return 11;
  }
  throw new Error('Unsupported floating point width ' + width);
}

function fractionBitsOf(width: number): number {
  if (width === FLOAT8_WIDTH) {
    return 3;
  }
  if (width === FLOAT16_WIDTH) {
    return 10;
  }
  if (width === SINGLE_WIDTH) {
    return 23;
  }
  if (width === DOUBLE_WIDTH) {
    return 52;
  }
  throw new Error('Unsupported floating point width ' + width);
}

function biasOf(width: number): number {
  if (width === FLOAT8_WIDTH) {
    return 7;
  }
  if (width === FLOAT16_WIDTH) {
    return 15;
  }
  if (width === SINGLE_WIDTH) {
    return 127;
  }
  if (width === DOUBLE_WIDTH) {
    return 1023;
  }
  throw new Error('Unsupported floating point width ' + width);
}

export class FloatingPoint {
  static readonly FLOAT8_WIDTH: number = FLOAT8_WIDTH;
  static readonly FLOAT16_WIDTH: number = FLOAT16_WIDTH;
  static readonly MINI_WIDTH: number = FLOAT8_WIDTH;
  static readonly HALF_WIDTH: number = FLOAT16_WIDTH;
  static readonly SINGLE_WIDTH: number = SINGLE_WIDTH;
  static readonly DOUBLE_WIDTH: number = DOUBLE_WIDTH;
  static readonly EIGHT_WIDTH: number = FLOAT8_WIDTH;
  static readonly SIXTEEN_WIDTH: number = FLOAT16_WIDTH;

  static isValidWidth(width: number): boolean {
    return width === FLOAT8_WIDTH || width === FLOAT16_WIDTH ||
      width === SINGLE_WIDTH || width === DOUBLE_WIDTH;
  }

  private static checkWidth(width: number, what: string): void {
    if (!FloatingPoint.isValidWidth(width)) {
      throw new Error('FloatingPoint ' + what + ' must be 8, 16, 32 or 64 bits wide');
    }
  }

  private static checkValue(value: Value, what: string): void {
    if (value === null || value === undefined) {
      throw new Error('FloatingPoint ' + what + ' is missing');
    }
    FloatingPoint.checkWidth(value.width(), what);
  }

  private static checkSingle(value: Value, what: string): void {
    if (value === null || value === undefined || value.width() !== SINGLE_WIDTH) {
      throw new Error('FloatingPoint ' + what + ' must be 32 bits wide');
    }
  }

  private static checkFloat16(value: Value, what: string): void {
    if (value === null || value === undefined || value.width() !== FLOAT16_WIDTH) {
      throw new Error('FloatingPoint ' + what + ' must be 16 bits wide');
    }
  }

  private static checkFloat8(value: Value, what: string): void {
    if (value === null || value === undefined || value.width() !== FLOAT8_WIDTH) {
      throw new Error('FloatingPoint ' + what + ' must be 8 bits wide');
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
    return exponentBitsOf(width);
  }

  private static fractionBits(width: number): number {
    return fractionBitsOf(width);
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

  private static rawToBits(raw: number, width: number): boolean[] {
    const bits: boolean[] = new Array<boolean>(width);
    for (let i: number = 0; i < width; i++) {
      bits[i] = ((raw >>> i) & 1) === 1;
    }
    return bits;
  }

  private static readField(bits: boolean[], start: number, count: number): number {
    let field: number = 0;
    for (let i: number = 0; i < count; i++) {
      if (bits[start + i]) {
        field += 1 << i;
      }
    }
    return field;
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

  // ----- 8/16 bit encoding and decoding -----------------------------------

  private static miniFloatToNumber(bits: boolean[]): number {
    const negative: boolean = bits[FLOAT8_WIDTH - 1];
    const exponent: number = FloatingPoint.readField(bits, 3, 4);
    const fraction: number = FloatingPoint.readField(bits, 0, 3);
    if (exponent === 0) {
      const magnitude: number = fraction * Math.pow(2, -9);
      return negative ? -magnitude : magnitude;
    }
    if (exponent === 15) {
      if (fraction === 0) {
        return negative ? -Infinity : Infinity;
      }
      return NaN;
    }
    const magnitude: number = (1 + fraction / 8) * Math.pow(2, exponent - 7);
    return negative ? -magnitude : magnitude;
  }

  private static halfToNumber(bits: boolean[]): number {
    const negative: boolean = bits[FLOAT16_WIDTH - 1];
    const exponent: number = FloatingPoint.readField(bits, 10, 5);
    const fraction: number = FloatingPoint.readField(bits, 0, 10);
    if (exponent === 0) {
      const magnitude: number = fraction * Math.pow(2, -24);
      return negative ? -magnitude : magnitude;
    }
    if (exponent === 31) {
      if (fraction === 0) {
        return negative ? -Infinity : Infinity;
      }
      return NaN;
    }
    const magnitude: number = (1 + fraction / 1024) * Math.pow(2, exponent - 15);
    return negative ? -magnitude : magnitude;
  }

  /**
   * Encodes a binary32 bit pattern into 8 or 16 bits following upstream
   * MiniFloat.floatToMiniFloat143 and Float.floatToFloat16 (round to nearest
   * even, subnormals, signed zero, overflow to infinity, NaN payload bits).
   */
  private static encodeFromFloat32(raw: number, floatValue: number,
    width: number): boolean[] {
    const expBits: number = exponentBitsOf(width);
    const fracBits: number = fractionBitsOf(width);
    const bias: number = biasOf(width);
    const sign: number = (raw >>> FLOAT32_SIGN_INDEX) & 1;
    const fExp: number = (raw >>> FLOAT32_FRACTION_BITS) & FLOAT32_EXPONENT_ALL_ONE;
    const fFrac: number = raw & FLOAT32_FRACTION_MASK;
    const outExpAllOne: number = (1 << expBits) - 1;
    const signMask: number = width === FLOAT8_WIDTH ? 0x80 : 0x8000;

    if (fExp === FLOAT32_EXPONENT_ALL_ONE) {
      if (fFrac === 0) {
        const infBits: number = (sign === 1 ? signMask : 0) |
          (outExpAllOne << fracBits);
        return FloatingPoint.rawToBits(infBits, width);
      }
      const shift: number = FLOAT32_FRACTION_BITS - fracBits;
      const stickyMask: number = (1 << shift) - 1;
      let mantissa: number = fFrac >>> shift;
      if ((fFrac & stickyMask) !== 0) {
        mantissa = mantissa | 1;
      }
      const nanBits: number = (sign === 1 ? signMask : 0) |
        (outExpAllOne << fracBits) | mantissa;
      return FloatingPoint.rawToBits(nanBits, width);
    }

    const absValue: number = Math.abs(floatValue);
    const minThreshold: number = Math.pow(2, -bias - fracBits);
    if (absValue <= minThreshold) {
      return FloatingPoint.rawToBits(sign === 1 ? signMask : 0, width);
    }
    const maxThreshold: number = width === FLOAT8_WIDTH ? 256 : 65520;
    if (absValue >= maxThreshold) {
      const infBits: number = (sign === 1 ? signMask : 0) |
        (outExpAllOne << fracBits);
      return FloatingPoint.rawToBits(infBits, width);
    }

    let exponent: number = fExp - 127;
    let expDelta: number = 0;
    let significand: number = fFrac;
    const minNormalExponent: number = 1 - bias;
    if (exponent < minNormalExponent) {
      expDelta = minNormalExponent - exponent;
      exponent = -bias;
      significand = fFrac | FLOAT32_IMPLICIT_BIT;
    }
    const shift: number = FLOAT32_FRACTION_BITS - fracBits;
    const lsbIndex: number = shift + expDelta;
    const roundIndex: number = lsbIndex - 1;
    const lsbMask: number = 1 << lsbIndex;
    const roundMask: number = 1 << roundIndex;
    const stickyMask: number = roundMask - 1;
    let outSignificand: number = significand >>> lsbIndex;
    const lsbBit: number = significand & lsbMask;
    const roundBit: number = significand & roundMask;
    const stickyBits: number = significand & stickyMask;
    if (roundBit !== 0 && ((lsbBit | stickyBits) !== 0)) {
      outSignificand = outSignificand + 1;
    }
    let outBits: number = ((exponent + bias) << fracBits) + outSignificand;
    if (sign === 1) {
      outBits = outBits | signMask;
    }
    return FloatingPoint.rawToBits(outBits, width);
  }

  private static encodeNumber(value: number, width: number): boolean[] {
    if (width === FLOAT8_WIDTH || width === FLOAT16_WIDTH) {
      const buffer: ArrayBuffer = new ArrayBuffer(FLOAT32_BYTES);
      const view: DataView = new DataView(buffer);
      view.setFloat32(0, value, true);
      const raw: number = view.getUint32(0, true);
      const floatValue: number = view.getFloat32(0, true);
      return FloatingPoint.encodeFromFloat32(raw, floatValue, width);
    }
    const byteCount: number = width === SINGLE_WIDTH ? FLOAT32_BYTES : FLOAT64_BYTES;
    const buffer: ArrayBuffer = new ArrayBuffer(byteCount);
    const view: DataView = new DataView(buffer);
    if (width === SINGLE_WIDTH) {
      view.setFloat32(0, value, true);
    } else {
      view.setFloat64(0, value, true);
    }
    return FloatingPoint.readBits(view, byteCount);
  }

  // ----- bit-pattern conversion -------------------------------------------

  /** Any supported float Value -> boolean[width]; input must be fully defined. */
  static toBits(value: Value): boolean[] {
    FloatingPoint.checkValue(value, 'value');
    FloatingPoint.requireDefined(value, 'toBits');
    return FloatingPoint.bitsOf(value);
  }

  /** boolean[width] -> float Value; the pattern is kept verbatim. */
  static fromBits(width: number, bits: boolean[]): Value {
    FloatingPoint.checkWidth(width, 'width');
    FloatingPoint.checkBitArray(bits, width);
    return Value.known(width, bits);
  }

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

  /** 16-bit half Value -> boolean[16]; input must be fully defined. */
  static toFloat16Bits(value: Value): boolean[] {
    FloatingPoint.checkFloat16(value, 'value');
    FloatingPoint.requireDefined(value, 'toFloat16Bits');
    return FloatingPoint.bitsOf(value);
  }

  /** boolean[16] -> 16-bit half Value; the pattern is kept verbatim. */
  static fromFloat16Bits(bits: boolean[]): Value {
    FloatingPoint.checkBitArray(bits, FLOAT16_WIDTH);
    return Value.known(FLOAT16_WIDTH, bits);
  }

  /** 16-bit half Value -> boolean[16]; alias of toFloat16Bits. */
  static toHalfBits(value: Value): boolean[] {
    return FloatingPoint.toFloat16Bits(value);
  }

  /** boolean[16] -> 16-bit half Value; alias of fromFloat16Bits. */
  static fromHalfBits(bits: boolean[]): Value {
    return FloatingPoint.fromFloat16Bits(bits);
  }

  /** 8-bit mini-float Value -> boolean[8]; input must be fully defined. */
  static toFloat8Bits(value: Value): boolean[] {
    FloatingPoint.checkFloat8(value, 'value');
    FloatingPoint.requireDefined(value, 'toFloat8Bits');
    return FloatingPoint.bitsOf(value);
  }

  /** boolean[8] -> 8-bit mini-float Value; the pattern is kept verbatim. */
  static fromFloat8Bits(bits: boolean[]): Value {
    FloatingPoint.checkBitArray(bits, FLOAT8_WIDTH);
    return Value.known(FLOAT8_WIDTH, bits);
  }

  /** 8-bit mini-float Value -> boolean[8]; alias of toFloat8Bits. */
  static toMiniFloatBits(value: Value): boolean[] {
    return FloatingPoint.toFloat8Bits(value);
  }

  /** boolean[8] -> 8-bit mini-float Value; alias of fromFloat8Bits. */
  static fromMiniFloatBits(bits: boolean[]): Value {
    return FloatingPoint.fromFloat8Bits(bits);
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

  /** Any supported float Value -> host number (exact for 8/16/32). */
  static toNumber(value: Value): number {
    FloatingPoint.checkValue(value, 'value');
    FloatingPoint.requireDefined(value, 'toNumber');
    const width: number = value.width();
    const bits: boolean[] = FloatingPoint.bitsOf(value);
    if (width === FLOAT8_WIDTH) {
      return FloatingPoint.miniFloatToNumber(bits);
    }
    if (width === FLOAT16_WIDTH) {
      return FloatingPoint.halfToNumber(bits);
    }
    const byteCount: number = width === SINGLE_WIDTH ? FLOAT32_BYTES : FLOAT64_BYTES;
    const buffer: ArrayBuffer = new ArrayBuffer(byteCount);
    const view: DataView = new DataView(buffer);
    FloatingPoint.writeBytes(view, bits);
    return width === SINGLE_WIDTH ?
      view.getFloat32(0, true) : view.getFloat64(0, true);
  }

  /** Host number -> float Value of the given width, matching upstream encoding. */
  static fromNumber(value: number, width: number): Value {
    FloatingPoint.checkWidth(width, 'width');
    return Value.known(width, FloatingPoint.encodeNumber(value, width));
  }

  /** 32-bit float Value -> host number (exact; a float always fits a double). */
  static toFloat(value: Value): number {
    FloatingPoint.checkSingle(value, 'value');
    FloatingPoint.requireDefined(value, 'toFloat');
    return FloatingPoint.toNumber(value);
  }

  /** Host number -> 32-bit float Value, rounded once to binary32. */
  static fromFloat(value: number): Value {
    return FloatingPoint.fromNumber(value, SINGLE_WIDTH);
  }

  /** 16-bit half Value -> host number. */
  static toFloat16(value: Value): number {
    FloatingPoint.checkFloat16(value, 'value');
    FloatingPoint.requireDefined(value, 'toFloat16');
    return FloatingPoint.toNumber(value);
  }

  /** Host number -> 16-bit half Value via (float) then Float.floatToFloat16. */
  static fromFloat16(value: number): Value {
    return FloatingPoint.fromNumber(value, FLOAT16_WIDTH);
  }

  static toHalf(value: Value): number {
    return FloatingPoint.toFloat16(value);
  }

  static fromHalf(value: number): Value {
    return FloatingPoint.fromNumber(value, FLOAT16_WIDTH);
  }

  /** 8-bit mini-float Value -> host number. */
  static toFloat8(value: Value): number {
    FloatingPoint.checkFloat8(value, 'value');
    FloatingPoint.requireDefined(value, 'toFloat8');
    return FloatingPoint.toNumber(value);
  }

  /** Host number -> 8-bit mini-float Value via (float) then MiniFloat. */
  static fromFloat8(value: number): Value {
    return FloatingPoint.fromNumber(value, FLOAT8_WIDTH);
  }

  static toMiniFloat(value: Value): number {
    return FloatingPoint.toFloat8(value);
  }

  static fromMiniFloat(value: number): Value {
    return FloatingPoint.fromNumber(value, FLOAT8_WIDTH);
  }

  /** 64-bit double Value -> host number. */
  static toDouble(value: Value): number {
    if (value === null || value === undefined || value.width() !== DOUBLE_WIDTH) {
      throw new Error('FloatingPoint value must be 64 bits wide');
    }
    FloatingPoint.requireDefined(value, 'toDouble');
    return FloatingPoint.toNumber(value);
  }

  /** Host number -> 64-bit double Value. */
  static fromDouble(value: number): Value {
    return FloatingPoint.fromNumber(value, DOUBLE_WIDTH);
  }

  /**
   * Converts a float Value to another format width, like upstream FPToFP:
   * the value is decoded to a host number and re-encoded with the target
   * format's rounding.  A non-deterministic input yields all E.
   */
  static convert(value: Value, outputWidth: number): Value {
    FloatingPoint.checkValue(value, 'value');
    FloatingPoint.checkWidth(outputWidth, 'outputWidth');
    if (!value.isFullyDefined()) {
      return Value.error(outputWidth);
    }
    return FloatingPoint.fromNumber(FloatingPoint.toNumber(value), outputWidth);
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

  /** IEEE class of an 8-, 16-, 32- or 64-bit pattern; the sign is ignored. */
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

  /** a + b at the common 8-, 16-, 32- or 64-bit width. */
  static add(a: Value, b: Value): Value {
    return FloatingPoint.binary(a, b, FloatOp.ADD);
  }

  /** a - b at the common 8-, 16-, 32- or 64-bit width. */
  static subtract(a: Value, b: Value): Value {
    return FloatingPoint.binary(a, b, FloatOp.SUBTRACT);
  }

  /** a * b at the common 8-, 16-, 32- or 64-bit width. */
  static multiply(a: Value, b: Value): Value {
    return FloatingPoint.binary(a, b, FloatOp.MULTIPLY);
  }

  /** a / b at the common 8-, 16-, 32- or 64-bit width. */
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

  // ----- raw reinterpretation ---------------------------------------------

  /**
   * The bit pattern of a float Value as an unsigned integer Value of the same
   * width, like Float.floatToIntBits for 32 bits.  A non-deterministic input
   * yields all E.
   */
  static toIntBits(value: Value): Value {
    FloatingPoint.checkValue(value, 'value');
    if (!value.isFullyDefined()) {
      return Value.error(value.width());
    }
    return Value.known(value.width(), FloatingPoint.bitsOf(value));
  }

  /** Reinterprets an integer Value of the same width as a float bit pattern. */
  static fromIntBits(bits: Value): Value {
    FloatingPoint.checkValue(bits, 'bits');
    if (!bits.isFullyDefined()) {
      return Value.error(bits.width());
    }
    return Value.known(bits.width(), FloatingPoint.bitsOf(bits));
  }
}
