/**
 * Logisim Mobile - reusable factories and port definitions for the remaining
 * Arithmetic library components (everything except Adder and Subtractor).
 *
 * Port order, widths and fixed offsets follow upstream
 * com.cburch.logisim.std.arith.  The ports array is in upstream port-index
 * order; each entry carries the name, direction, node pin index, width and
 * loc-relative dx/dy so CircuitSimulationMapper can build a mapping directly.
 *
 * Node pin ordering:
 *   inputs are numbered in the order the upstream input ports appear, and
 *   outputs follow the order the upstream output ports appear.  The
 *   nodeIndex field on each port definition states the mapping explicitly.
 *
 * Four-state semantics follow the upstream propagate() methods, including
 * their differing treatment of partially defined operands:
 *   Multiplier      bit-granular known/X/E boundary around the product
 *   Divider         any E operand -> all E; otherwise any X -> all X
 *   Negator         carry propagation through unknown/error bits
 *   Exponentiator   E operand -> all E; otherwise X -> all X
 *   Square Root     upper all-X acts as 0; E -> all E, else X -> all X
 *   Absolute        special partial scan; overflow is E when input is not known
 *   Comparator      E dominates X at the highest scanned bit
 *   MinMax          either operand not fully known -> both outputs all E
 *   Shifter         bit movement preserves X/E (arithmetic fill uses sign bit)
 *   Bit Adder       min/max population count gives per-output E, else known
 *   Bit Finder      skips only the opposite known bit; first X/E is an error
 */

import { Arithmetic } from './Arithmetic';
import { ComponentNode, Evaluator, Port } from './ComponentNode';
import { MAX_WIDTH, Sig, Value } from './Value';

export interface ArithmeticPortDefinition {
  name: string;
  upstreamIndex: number;
  isOutput: boolean;
  nodeIndex: number;
  width: number;
  dx: number;
  dy: number;
}

export interface ArithmeticDefinition {
  componentName: string;
  width: number;
  node: ComponentNode;
  ports: ArithmeticPortDefinition[];
}

/**
 * Optional upstream attribute values.  Omitting an option uses the upstream
 * factory default noted on each field.
 */
export interface ArithmeticOptions {
  /** Multiplier: unsigned|twosComplement|signedUnsigned; others: unsigned|twosComplement */
  mode?: string;
  /** Bit Adder number of inputs, default 1 (range 1..64). */
  inputs?: number;
  /** Shifter shift kind ll|lr|ar|rl|rr, default ll. */
  shift?: string;
  /** Bit Finder type low1|high1|low0|high0, default low1. */
  type?: string;
}

function makePort(name: string, upstreamIndex: number, isOutput: boolean,
  nodeIndex: number, width: number, dx: number, dy: number): ArithmeticPortDefinition {
  const port: ArithmeticPortDefinition = {
    name: name,
    upstreamIndex: upstreamIndex,
    isOutput: isOutput,
    nodeIndex: nodeIndex,
    width: width,
    dx: dx,
    dy: dy
  };
  return port;
}

function checkWidth(width: number, name: string): void {
  if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
    throw new Error(name + ' width must be an integer in 1..' + MAX_WIDTH);
  }
}

function sigOfBit(value: Value, index: number): Sig {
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

function sigsOfValue(value: Value): Sig[] {
  const width: number = value.width();
  const out: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    out[i] = sigOfBit(value, i);
  }
  return out;
}

function singleValue(sig: Sig): Value {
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

function lowBits(value: Value, width: number): Value {
  const out: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    out[i] = sigOfBit(value, i);
  }
  return Value.create(out);
}

function isAllUnknown(value: Value): boolean {
  const width: number = value.width();
  if (width === 0) {
    return false;
  }
  for (let i: number = 0; i < width; i++) {
    if (sigOfBit(value, i) !== Sig.UNKNOWN) {
      return false;
    }
  }
  return true;
}

function zeroBool(width: number): boolean[] {
  const out: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    out[i] = false;
  }
  return out;
}

function oneBool(width: number): boolean[] {
  const out: boolean[] = zeroBool(width);
  if (width > 0) {
    out[0] = true;
  }
  return out;
}

function copyBool(bits: boolean[]): boolean[] {
  const out: boolean[] = new Array<boolean>(bits.length);
  for (let i: number = 0; i < bits.length; i++) {
    out[i] = bits[i];
  }
  return out;
}

function boolBitsOf(value: Value): boolean[] {
  const width: number = value.width();
  const out: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    out[i] = sigOfBit(value, i) === Sig.ONE;
  }
  return out;
}

function boolSliceValue(bits: boolean[], offset: number, width: number): Value {
  const out: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    const at: number = offset + i;
    out[i] = at >= 0 && at < bits.length ? bits[at] : false;
  }
  return Value.known(width, out);
}

function boolAt(bits: boolean[], index: number): boolean {
  return index >= 0 && index < bits.length && bits[index];
}

function isZeroBits(bits: boolean[]): boolean {
  for (let i: number = 0; i < bits.length; i++) {
    if (bits[i]) {
      return false;
    }
  }
  return true;
}

/** Fixed-width two's-complement negation (invert and add one). */
function negateBool(bits: boolean[]): boolean[] {
  const out: boolean[] = new Array<boolean>(bits.length);
  let carry: boolean = true;
  for (let i: number = 0; i < bits.length; i++) {
    const bit: boolean = bits[i];
    out[i] = carry ? bit : !bit;
    carry = carry && !bit;
  }
  return out;
}

/** Truncated unsigned multiplication modulo 2^outLength. */
function multiplyTrunc(a: boolean[], b: boolean[], outLength: number): boolean[] {
  const out: boolean[] = zeroBool(outLength);
  for (let i: number = 0; i < a.length; i++) {
    if (!a[i]) {
      continue;
    }
    let carry: boolean = false;
    for (let j: number = 0; j < b.length; j++) {
      const k: number = i + j;
      if (k >= outLength) {
        break;
      }
      if (!b[j] && !carry) {
        continue;
      }
      const sum: number = (out[k] ? 1 : 0) + (b[j] ? 1 : 0) + (carry ? 1 : 0);
      out[k] = (sum & 1) === 1;
      carry = sum >= 2;
    }
    let k: number = i + b.length;
    while (carry && k < outLength) {
      const sum: number = (out[k] ? 1 : 0) + 1;
      out[k] = (sum & 1) === 1;
      carry = sum >= 2;
      k++;
    }
  }
  return out;
}

function addBitsMod(a: boolean[], b: boolean[], length: number): boolean[] {
  const out: boolean[] = new Array<boolean>(length);
  let carry: boolean = false;
  for (let i: number = 0; i < length; i++) {
    const av: number = boolAt(a, i) ? 1 : 0;
    const bv: number = boolAt(b, i) ? 1 : 0;
    const sum: number = av + bv + (carry ? 1 : 0);
    out[i] = (sum & 1) === 1;
    carry = sum >= 2;
  }
  return out;
}

function extendBool(bits: boolean[], signExtend: boolean, length: number): boolean[] {
  const fill: boolean = signExtend && bits.length > 0 && bits[bits.length - 1];
  const out: boolean[] = new Array<boolean>(length);
  for (let i: number = 0; i < length; i++) {
    out[i] = i < bits.length ? bits[i] : fill;
  }
  return out;
}

/** Returns -1, 0 or 1 comparing unsigned bit arrays over length bits. */
function compareBool(a: boolean[], b: boolean[], length: number): number {
  for (let i: number = length - 1; i >= 0; i--) {
    const av: boolean = boolAt(a, i);
    const bv: boolean = boolAt(b, i);
    if (av !== bv) {
      return av ? 1 : -1;
    }
  }
  return 0;
}

/** a = a - b modulo 2^length; caller guarantees a >= b. */
function subtractBoolInPlace(a: boolean[], b: boolean[], length: number): void {
  let borrow: boolean = false;
  for (let i: number = 0; i < length; i++) {
    const diff: number = (boolAt(a, i) ? 1 : 0) - (boolAt(b, i) ? 1 : 0) -
      (borrow ? 1 : 0);
    if (diff < 0) {
      a[i] = (diff + 2) === 1;
      borrow = true;
    } else {
      a[i] = (diff & 1) === 1;
      borrow = false;
    }
  }
}

function shiftLeftInPlace(bits: boolean[], amount: number, length: number): void {
  for (let i: number = length - 1; i >= 0; i--) {
    const src: number = i - amount;
    bits[i] = src >= 0 && src < length && bits[src];
  }
}

interface DivisionBits {
  quotient: boolean[];
  remainder: boolean[];
}

/** Unsigned long division of a 2w-bit dividend by a w-bit non-zero divisor. */
function divideUnsignedBits(dividend: boolean[], divisor: boolean[],
  width: number): DivisionBits {
  const total: number = width * 2;
  const quotient: boolean[] = zeroBool(total);
  const remainder: boolean[] = zeroBool(width + 1);
  const padded: boolean[] = zeroBool(width + 1);
  for (let i: number = 0; i < width; i++) {
    padded[i] = divisor[i];
  }
  for (let i: number = total - 1; i >= 0; i--) {
    for (let k: number = width; k >= 1; k--) {
      remainder[k] = remainder[k - 1];
    }
    remainder[0] = i < dividend.length ? dividend[i] : false;
    if (compareBool(remainder, padded, width + 1) >= 0) {
      subtractBoolInPlace(remainder, padded, width + 1);
      quotient[i] = true;
    }
  }
  const rem: boolean[] = zeroBool(width);
  for (let i: number = 0; i < width; i++) {
    rem[i] = remainder[i];
  }
  const result: DivisionBits = { quotient: quotient, remainder: rem };
  return result;
}

interface SqrtBits {
  root: boolean[];
  remainder: boolean[];
}

/** Exact floor square root and remainder of a 2w-bit unsigned bit array. */
function integerSqrtBits(number: boolean[], width: number): SqrtBits {
  const len: number = 2 * width + 4;
  const rem: boolean[] = zeroBool(len);
  const root: boolean[] = zeroBool(len);
  for (let k: number = width - 1; k >= 0; k--) {
    shiftLeftInPlace(rem, 2, len);
    rem[0] = boolAt(number, 2 * k);
    rem[1] = boolAt(number, 2 * k + 1);
    shiftLeftInPlace(root, 1, len);
    const trial: boolean[] = zeroBool(len);
    trial[0] = true;
    for (let i: number = 1; i < len; i++) {
      trial[i] = root[i - 1];
    }
    if (compareBool(rem, trial, len) >= 0) {
      subtractBoolInPlace(rem, trial, len);
      root[0] = true;
    }
  }
  const rootOut: boolean[] = zeroBool(width);
  const remOut: boolean[] = zeroBool(width);
  for (let i: number = 0; i < width; i++) {
    rootOut[i] = root[i];
    remOut[i] = rem[i];
  }
  const result: SqrtBits = { root: rootOut, remainder: remOut };
  return result;
}

function firstNonDefined(value: Value): number {
  for (let i: number = 0; i < value.width(); i++) {
    const sig: Sig = sigOfBit(value, i);
    if (sig !== Sig.ZERO && sig !== Sig.ONE) {
      return i;
    }
  }
  return value.width();
}

function firstErrorBit(value: Value): number {
  for (let i: number = 0; i < value.width(); i++) {
    if (sigOfBit(value, i) === Sig.ERROR) {
      return i;
    }
  }
  return value.width();
}

function numberToBools(width: number, value: number): boolean[] {
  const out: boolean[] = zeroBool(width);
  let rest: number = value;
  for (let i: number = 0; i < width; i++) {
    out[i] = rest % 2 === 1;
    rest = Math.floor(rest / 2);
  }
  return out;
}

function boolsToNumber(bits: boolean[]): number {
  let result: number = 0;
  for (let i: number = bits.length - 1; i >= 0; i--) {
    result = result * 2 + (bits[i] ? 1 : 0);
  }
  return result;
}

enum MultiplierMode {
  UNSIGNED = 0,
  SIGNED_UNSIGNED = 1,
  SIGNED = 2
}

enum ShiftKind {
  LOGICAL_LEFT = 0,
  LOGICAL_RIGHT = 1,
  ARITHMETIC_RIGHT = 2,
  ROLL_LEFT = 3,
  ROLL_RIGHT = 4
}

enum FinderKind {
  LOW_ONE = 0,
  HIGH_ONE = 1,
  LOW_ZERO = 2,
  HIGH_ZERO = 3
}

function computeProduct(width: number, a: Value, b: Value, rawC: Value,
  mode: MultiplierMode): Value[] {
  const c: Value = isAllUnknown(rawC) ? Value.known(width, zeroBool(width)) : rawC;
  const unsignedA: boolean = mode === MultiplierMode.UNSIGNED;
  const unsignedB: boolean = mode !== MultiplierMode.SIGNED;
  const cUnsigned: boolean = unsignedA && unsignedB;
  const total: number = width * 2;

  if (a.isFullyDefined() && b.isFullyDefined() && c.isFullyDefined()) {
    const aBits: boolean[] = boolBitsOf(a);
    const bBits: boolean[] = boolBitsOf(b);
    const cBits: boolean[] = boolBitsOf(c);
    const negA: boolean = !unsignedA && boolAt(aBits, width - 1);
    const negB: boolean = !unsignedB && boolAt(bBits, width - 1);
    const aMag: boolean[] = negA ? negateBool(aBits) : aBits;
    const bMag: boolean[] = negB ? negateBool(bBits) : bBits;
    const productMag: boolean[] = multiplyTrunc(aMag, bMag, total);
    const productTwos: boolean[] = (negA !== negB) ?
      negateBool(productMag) : productMag;
    const cExt: boolean[] = extendBool(cBits, !cUnsigned, total);
    const rr: boolean[] = addBitsMod(productTwos, cExt, total);
    const out: Value[] = new Array<Value>(2);
    out[0] = boolSliceValue(rr, 0, width);
    out[1] = boolSliceValue(rr, width, width);
    return out;
  }

  const known: number = Math.min(Math.min(firstNonDefined(a), firstNonDefined(b)),
    firstNonDefined(c));
  const error: number = Math.min(Math.min(firstErrorBit(a), firstErrorBit(b)),
    firstErrorBit(c));
  const aBits: boolean[] = boolBitsOf(a);
  const bBits: boolean[] = boolBitsOf(b);
  const cBits: boolean[] = boolBitsOf(c);
  const negA: boolean = !unsignedA && boolAt(aBits, width - 1);
  const negB: boolean = !unsignedB && boolAt(bBits, width - 1);
  const aMag: boolean[] = negA ? negateBool(aBits) : aBits;
  const bMag: boolean[] = negB ? negateBool(bBits) : bBits;
  const productMag: boolean[] = multiplyTrunc(aMag, bMag, total);
  const productTwos: boolean[] = (negA !== negB) ?
    negateBool(productMag) : productMag;
  const cExt: boolean[] = extendBool(cBits, !cUnsigned, total);
  const rr: boolean[] = addBitsMod(productTwos, cExt, total);

  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    if (i < known) {
      bits[i] = rr[i] ? Sig.ONE : Sig.ZERO;
    } else if (i < error) {
      bits[i] = Sig.UNKNOWN;
    } else {
      bits[i] = Sig.ERROR;
    }
  }
  const out: Value[] = new Array<Value>(2);
  out[0] = Value.create(bits);
  out[1] = error < width ? Value.error(width) : Value.unknown(width);
  return out;
}

class MultiplierEvaluator implements Evaluator {
  private readonly width: number;
  private readonly mode: MultiplierMode;

  constructor(width: number, mode: MultiplierMode) {
    this.width = width;
    this.mode = mode;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const bad: Value = Value.error(this.width);
    const a: Value = inputs.length > 0 ? inputs[0] : bad;
    const b: Value = inputs.length > 1 ? inputs[1] : bad;
    const cIn: Value = inputs.length > 2 ? inputs[2] : bad;
    return computeProduct(this.width, a, b, cIn, this.mode);
  }
}

function computeQuotient(width: number, a: Value, b: Value, rawUpper: Value,
  unsigned: boolean): Value[] {
  const hasUpper: boolean = !isAllUnknown(rawUpper);
  const upper: Value = hasUpper ? rawUpper : Value.known(width, zeroBool(width));
  if (a.isFullyDefined() && b.isFullyDefined() && upper.isFullyDefined()) {
    const total: number = width * 2;
    const aBits: boolean[] = boolBitsOf(a);
    const bBits: boolean[] = boolBitsOf(b);
    const upperBits: boolean[] = boolBitsOf(upper);
    const numBits: boolean[] = zeroBool(total);
    for (let i: number = 0; i < width; i++) {
      numBits[i] = aBits[i];
      if (hasUpper) {
        numBits[width + i] = upperBits[i];
      } else if (!unsigned) {
        numBits[width + i] = boolAt(aBits, width - 1);
      }
    }
    const numNeg: boolean = !unsigned && boolAt(numBits, total - 1);
    const divNeg: boolean = !unsigned && boolAt(bBits, width - 1);
    const numMag: boolean[] = numNeg ? negateBool(numBits) : numBits;
    let denMag: boolean[];
    if (isZeroBits(bBits)) {
      denMag = oneBool(width);
    } else {
      denMag = divNeg ? negateBool(bBits) : bBits;
    }
    const divided: DivisionBits = divideUnsignedBits(numMag, denMag, width);
    let quotient: boolean[] = divided.quotient;
    let remainder: boolean[] = divided.remainder;
    if (!unsigned && (numNeg !== divNeg)) {
      quotient = negateBool(quotient);
    }
    if (!unsigned && numNeg) {
      remainder = negateBool(remainder);
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = boolSliceValue(quotient, 0, width);
    out[1] = boolSliceValue(remainder, 0, width);
    return out;
  }
  const out: Value[] = new Array<Value>(2);
  if (a.isErrorValue() || b.isErrorValue() || upper.isErrorValue()) {
    out[0] = Value.error(width);
    out[1] = Value.error(width);
  } else {
    out[0] = Value.unknown(width);
    out[1] = Value.unknown(width);
  }
  return out;
}

class DividerEvaluator implements Evaluator {
  private readonly width: number;
  private readonly unsigned: boolean;

  constructor(width: number, unsigned: boolean) {
    this.width = width;
    this.unsigned = unsigned;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const bad: Value = Value.error(this.width);
    const a: Value = inputs.length > 0 ? inputs[0] : bad;
    const b: Value = inputs.length > 1 ? inputs[1] : bad;
    const upper: Value = inputs.length > 2 ? inputs[2] : bad;
    return computeQuotient(this.width, a, b, upper, this.unsigned);
  }
}

class NegatorEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const input: Value = inputs.length > 0 ? inputs[0] : Value.error(this.width);
    const out: Value[] = new Array<Value>(1);
    if (input.isFullyDefined()) {
      const zero: Value = Value.known(this.width, zeroBool(this.width));
      out[0] = lowBits(Arithmetic.subtract(zero, input, Value.FALSE).value,
        this.width);
      return out;
    }
    const bits: Sig[] = sigsOfValue(input);
    let fill: Sig = Sig.ZERO;
    let pos: number = 0;
    while (pos < this.width) {
      if (bits[pos] === Sig.ZERO) {
        bits[pos] = fill;
      } else if (bits[pos] === Sig.ONE) {
        if (fill !== Sig.ZERO) {
          bits[pos] = fill;
        }
        pos++;
        break;
      } else if (bits[pos] === Sig.ERROR) {
        fill = Sig.ERROR;
      } else {
        if (fill === Sig.ZERO) {
          fill = bits[pos];
        } else {
          bits[pos] = fill;
        }
      }
      pos++;
    }
    while (pos < this.width) {
      if (bits[pos] === Sig.ONE) {
        bits[pos] = Sig.ZERO;
      } else if (bits[pos] === Sig.ZERO) {
        bits[pos] = Sig.ONE;
      }
      pos++;
    }
    out[0] = Value.create(bits);
    return out;
  }
}

function computePower(width: number, a: Value, b: Value, unsigned: boolean): Value[] {
  const out: Value[] = new Array<Value>(2);
  if (!a.isFullyDefined() || !b.isFullyDefined()) {
    if (a.isErrorValue() || b.isErrorValue()) {
      out[0] = Value.error(width);
      out[1] = Value.error(width);
    } else {
      out[0] = Value.unknown(width);
      out[1] = Value.unknown(width);
    }
    return out;
  }
  const aBits: boolean[] = boolBitsOf(a);
  const bBits: boolean[] = boolBitsOf(b);
  const total: number = width * 2;
  let isOne: boolean = aBits[0];
  for (let i: number = 1; i < width; i++) {
    if (aBits[i]) {
      isOne = false;
    }
  }
  isOne = isOne && aBits[0];
  if (isOne) {
    out[0] = boolSliceValue(oneBool(width), 0, width);
    out[1] = boolSliceValue(zeroBool(width), 0, width);
    return out;
  }
  if (!unsigned && boolAt(bBits, width - 1)) {
    out[0] = boolSliceValue(zeroBool(width), 0, width);
    out[1] = boolSliceValue(zeroBool(width), 0, width);
    return out;
  }
  let base: boolean[];
  if (unsigned) {
    base = extendBool(aBits, false, total);
  } else {
    base = extendBool(aBits, true, total);
  }
  let result: boolean[] = oneBool(total);
  for (let i: number = 0; i < width; i++) {
    if (bBits[i]) {
      result = multiplyTrunc(result, base, total);
    }
    if (i + 1 < width) {
      base = multiplyTrunc(base, base, total);
    }
  }
  out[0] = boolSliceValue(result, 0, width);
  out[1] = boolSliceValue(result, width, width);
  return out;
}

class ExponentiatorEvaluator implements Evaluator {
  private readonly width: number;
  private readonly unsigned: boolean;

  constructor(width: number, unsigned: boolean) {
    this.width = width;
    this.unsigned = unsigned;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const bad: Value = Value.error(this.width);
    const base: Value = inputs.length > 0 ? inputs[0] : bad;
    const exp: Value = inputs.length > 1 ? inputs[1] : bad;
    return computePower(this.width, base, exp, this.unsigned);
  }
}

function computeSquareRoot(width: number, a: Value, rawUpper: Value): Value[] {
  const upper: Value = isAllUnknown(rawUpper) ?
    Value.known(width, zeroBool(width)) : rawUpper;
  const out: Value[] = new Array<Value>(2);
  if (a.isFullyDefined() && upper.isFullyDefined()) {
    const aBits: boolean[] = boolBitsOf(a);
    const upperBits: boolean[] = boolBitsOf(upper);
    const number: boolean[] = zeroBool(width * 2);
    for (let i: number = 0; i < width; i++) {
      number[i] = aBits[i];
      number[width + i] = upperBits[i];
    }
    const result: SqrtBits = integerSqrtBits(number, width);
    out[0] = boolSliceValue(result.root, 0, width);
    out[1] = boolSliceValue(result.remainder, 0, width);
    return out;
  }
  if (a.isErrorValue() || upper.isErrorValue()) {
    out[0] = Value.error(width);
    out[1] = Value.error(width);
  } else {
    out[0] = Value.unknown(width);
    out[1] = Value.unknown(width);
  }
  return out;
}

class SquareRootEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const bad: Value = Value.error(this.width);
    const input: Value = inputs.length > 0 ? inputs[0] : bad;
    const upper: Value = inputs.length > 1 ? inputs[1] : bad;
    return computeSquareRoot(this.width, input, upper);
  }
}

class AbsoluteEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const input: Value = inputs.length > 0 ? inputs[0] : Value.error(this.width);
    const out: Value[] = new Array<Value>(2);
    if (input.isFullyDefined()) {
      const bits: boolean[] = boolBitsOf(input);
      if (!bits[this.width - 1]) {
        out[0] = Value.known(this.width, bits);
        out[1] = Value.FALSE;
      } else {
        const negated: boolean[] = negateBool(bits);
        out[0] = Value.known(this.width, negated);
        out[1] = negated[this.width - 1] ? Value.TRUE : Value.FALSE;
      }
      return out;
    }
    const bits: Sig[] = sigsOfValue(input);
    let fill: Sig = Sig.ZERO;
    let pos: number = 0;
    while (pos < this.width) {
      if (bits[pos] === Sig.ZERO) {
        bits[pos] = fill;
      } else if (bits[pos] === Sig.ONE) {
        if (fill !== Sig.ZERO) {
          bits[pos] = fill;
        }
        pos++;
        break;
      } else if (bits[pos] === Sig.ERROR) {
        fill = Sig.ERROR;
      } else {
        if (fill === Sig.ZERO) {
          fill = bits[pos];
        } else {
          bits[pos] = fill;
        }
      }
      pos++;
    }
    out[0] = Value.create(bits);
    out[1] = Value.ERROR;
    return out;
  }
}

class ComparatorEvaluator implements Evaluator {
  private readonly width: number;
  private readonly unsigned: boolean;

  constructor(width: number, unsigned: boolean) {
    this.width = width;
    this.unsigned = unsigned;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const bad: Value = Value.error(this.width);
    const a: Value = inputs.length > 0 ? inputs[0] : bad;
    const b: Value = inputs.length > 1 ? inputs[1] : bad;
    const aSigs: Sig[] = sigsOfValue(a);
    const bSigs: Sig[] = sigsOfValue(b);
    let gt: Sig = Sig.ZERO;
    let eq: Sig = Sig.ONE;
    let lt: Sig = Sig.ZERO;
    for (let pos: number = this.width - 1; pos >= 0; pos--) {
      let ab: Sig = aSigs[pos];
      let bb: Sig = bSigs[pos];
      if (pos === this.width - 1 && ab !== bb && !this.unsigned) {
        const temp: Sig = ab;
        ab = bb;
        bb = temp;
      }
      if (ab === Sig.ERROR || bb === Sig.ERROR) {
        gt = Sig.ERROR;
        eq = Sig.ERROR;
        lt = Sig.ERROR;
        break;
      } else if (ab === Sig.UNKNOWN || bb === Sig.UNKNOWN) {
        gt = Sig.UNKNOWN;
        eq = Sig.UNKNOWN;
        lt = Sig.UNKNOWN;
        break;
      } else if (ab !== bb) {
        eq = Sig.ZERO;
        if (ab === Sig.ONE) {
          gt = Sig.ONE;
        } else {
          lt = Sig.ONE;
        }
        break;
      }
    }
    const out: Value[] = new Array<Value>(3);
    out[0] = singleValue(gt);
    out[1] = singleValue(eq);
    out[2] = singleValue(lt);
    return out;
  }
}

class MinMaxEvaluator implements Evaluator {
  private readonly width: number;
  private readonly unsigned: boolean;

  constructor(width: number, unsigned: boolean) {
    this.width = width;
    this.unsigned = unsigned;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const bad: Value = Value.error(this.width);
    const a: Value = inputs.length > 0 ? inputs[0] : bad;
    const b: Value = inputs.length > 1 ? inputs[1] : bad;
    const out: Value[] = new Array<Value>(2);
    if (!a.isFullyDefined() || !b.isFullyDefined()) {
      out[0] = Value.error(this.width);
      out[1] = Value.error(this.width);
      return out;
    }
    const aBits: boolean[] = boolBitsOf(a);
    const bBits: boolean[] = boolBitsOf(b);
    let cmp: number = 0;
    if (!this.unsigned) {
      const aNeg: boolean = aBits[this.width - 1];
      const bNeg: boolean = bBits[this.width - 1];
      if (aNeg !== bNeg) {
        cmp = aNeg ? -1 : 1;
      } else {
        cmp = compareBool(aBits, bBits, this.width);
      }
    } else {
      cmp = compareBool(aBits, bBits, this.width);
    }
    const max: Value = cmp >= 0 ? a : b;
    const min: Value = cmp < 0 ? a : b;
    out[0] = max;
    out[1] = min;
    return out;
  }
}

function shiftSigBits(bits: Sig[], amount: number, kind: ShiftKind,
  width: number): Sig[] {
  const out: Sig[] = new Array<Sig>(width);
  if (kind === ShiftKind.ROLL_LEFT || kind === ShiftKind.ROLL_RIGHT) {
    let d: number = amount;
    if (d >= width) {
      d -= width;
    }
    if (kind === ShiftKind.ROLL_RIGHT) {
      for (let i: number = 0; i < width; i++) {
        out[i] = bits[(i + d) % width];
      }
    } else {
      for (let i: number = 0; i < width; i++) {
        out[i] = bits[(i - d + width) % width];
      }
    }
    return out;
  }
  let d: number = amount;
  if (d >= width) {
    d = width;
  }
  if (kind === ShiftKind.LOGICAL_LEFT) {
    for (let i: number = 0; i < width; i++) {
      out[i] = i < d ? Sig.ZERO : bits[i - d];
    }
  } else if (kind === ShiftKind.LOGICAL_RIGHT) {
    for (let i: number = 0; i < width; i++) {
      out[i] = i + d < width ? bits[i + d] : Sig.ZERO;
    }
  } else {
    const sign: Sig = bits[width - 1];
    for (let i: number = 0; i < width; i++) {
      out[i] = i + d < width ? bits[i + d] : sign;
    }
  }
  return out;
}

class ShifterEvaluator implements Evaluator {
  private readonly width: number;
  private readonly kind: ShiftKind;

  constructor(width: number, kind: ShiftKind) {
    this.width = width;
    this.kind = kind;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const bad: Value = Value.error(this.width);
    const data: Value = inputs.length > 0 ? inputs[0] : bad;
    const distance: Value = inputs.length > 1 ? inputs[1] : bad;
    const out: Value[] = new Array<Value>(1);
    if (!distance.isFullyDefined() || data.width() !== this.width) {
      out[0] = Value.error(this.width);
      return out;
    }
    const amount: number = boolsToNumber(boolBitsOf(distance));
    if (amount === 0) {
      out[0] = data;
      return out;
    }
    const bits: Sig[] = sigsOfValue(data);
    out[0] = Value.create(shiftSigBits(bits, amount, this.kind, this.width));
    return out;
  }
}

class BitAdderEvaluator implements Evaluator {
  private readonly width: number;
  private readonly inputs: number;
  private readonly outWidth: number;

  constructor(width: number, inputs: number, outWidth: number) {
    this.width = width;
    this.inputs = inputs;
    this.outWidth = outWidth;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    let minCount: number = 0;
    let maxCount: number = 0;
    for (let i: number = 0; i < this.inputs; i++) {
      const value: Value = i < inputs.length ? inputs[i] : Value.error(this.width);
      for (let j: number = 0; j < this.width; j++) {
        const sig: Sig = sigOfBit(value, j);
        if (sig === Sig.ONE) {
          minCount++;
        }
        if (sig !== Sig.ZERO) {
          maxCount++;
        }
      }
    }
    let unknownMask: number = 0;
    for (let i: number = minCount + 1; i <= maxCount; i++) {
      unknownMask = unknownMask | (minCount ^ i);
    }
    const bits: Sig[] = new Array<Sig>(this.outWidth);
    for (let i: number = 0; i < this.outWidth; i++) {
      if (((unknownMask >> i) & 1) !== 0) {
        bits[i] = Sig.ERROR;
      } else if (((minCount >> i) & 1) !== 0) {
        bits[i] = Sig.ONE;
      } else {
        bits[i] = Sig.ZERO;
      }
    }
    const out: Value[] = new Array<Value>(1);
    out[0] = Value.create(bits);
    return out;
  }
}

class BitFinderEvaluator implements Evaluator {
  private readonly width: number;
  private readonly outWidth: number;
  private readonly kind: FinderKind;

  constructor(width: number, outWidth: number, kind: FinderKind) {
    this.width = width;
    this.outWidth = outWidth;
    this.kind = kind;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const input: Value = inputs.length > 0 ? inputs[0] : Value.error(this.width);
    const bits: Sig[] = sigsOfValue(input);
    const wantOne: boolean = this.kind === FinderKind.LOW_ONE ||
      this.kind === FinderKind.HIGH_ONE;
    const want: Sig = wantOne ? Sig.ONE : Sig.ZERO;
    const skip: Sig = wantOne ? Sig.ZERO : Sig.ONE;
    const high: boolean = this.kind === FinderKind.HIGH_ONE ||
      this.kind === FinderKind.HIGH_ZERO;
    let index: number;
    if (high) {
      index = this.width - 1;
      while (index >= 0 && bits[index] === skip) {
        index--;
      }
    } else {
      index = 0;
      while (index < this.width && bits[index] === skip) {
        index++;
      }
    }
    const out: Value[] = new Array<Value>(2);
    if (index < 0 || index >= this.width) {
      out[0] = Value.FALSE;
      out[1] = Value.known(this.outWidth, zeroBool(this.outWidth));
    } else if (bits[index] === want) {
      out[0] = Value.TRUE;
      out[1] = Value.known(this.outWidth, numberToBools(this.outWidth, index));
    } else {
      out[0] = Value.ERROR;
      out[1] = Value.error(this.outWidth);
    }
    return out;
  }
}

function parseMultiplierMode(raw: string | undefined): MultiplierMode {
  if (raw === undefined) {
    return MultiplierMode.UNSIGNED;
  }
  if (raw === 'unsigned') {
    return MultiplierMode.UNSIGNED;
  }
  if (raw === 'twosComplement' || raw === 'signed') {
    return MultiplierMode.SIGNED;
  }
  if (raw === 'signedUnsigned') {
    return MultiplierMode.SIGNED_UNSIGNED;
  }
  throw new Error('Multiplier mode must be unsigned, twosComplement or ' +
    'signedUnsigned; got "' + raw + '"');
}

function parseUnsignedMode(raw: string | undefined, componentName: string,
  signedDefault: boolean): boolean {
  if (raw === undefined) {
    return !signedDefault;
  }
  if (raw === 'unsigned') {
    return true;
  }
  if (raw === 'twosComplement' || raw === 'signed') {
    return false;
  }
  throw new Error(componentName + ' mode must be unsigned or twosComplement; got "' +
    raw + '"');
}

function parseShiftKind(raw: string | undefined): ShiftKind {
  if (raw === undefined || raw === 'll') {
    return ShiftKind.LOGICAL_LEFT;
  }
  if (raw === 'lr') {
    return ShiftKind.LOGICAL_RIGHT;
  }
  if (raw === 'ar') {
    return ShiftKind.ARITHMETIC_RIGHT;
  }
  if (raw === 'rl') {
    return ShiftKind.ROLL_LEFT;
  }
  if (raw === 'rr') {
    return ShiftKind.ROLL_RIGHT;
  }
  throw new Error('Shifter shift must be ll, lr, ar, rl or rr; got "' + raw + '"');
}

function parseFinderKind(raw: string | undefined): FinderKind {
  if (raw === undefined || raw === 'low1') {
    return FinderKind.LOW_ONE;
  }
  if (raw === 'high1') {
    return FinderKind.HIGH_ONE;
  }
  if (raw === 'low0') {
    return FinderKind.LOW_ZERO;
  }
  if (raw === 'high0') {
    return FinderKind.HIGH_ZERO;
  }
  throw new Error('Bit Finder type must be low1, high1, low0 or high0; got "' +
    raw + '"');
}

function buildMultiplier(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const mode: MultiplierMode = parseMultiplierMode(options.mode);
  const inputs: Port[] = new Array<Port>(3);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  inputs[2] = new Port(width);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width);
  outputs[1] = new Port(width);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new MultiplierEvaluator(width, mode));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(5);
  ports[0] = makePort('in0', 0, false, 0, width, -40, -10);
  ports[1] = makePort('in1', 1, false, 1, width, -40, 10);
  ports[2] = makePort('out', 2, true, 0, width, 0, 0);
  ports[3] = makePort('cIn', 3, false, 2, width, -20, -20);
  ports[4] = makePort('cOut', 4, true, 1, width, -20, 20);
  const def: ArithmeticDefinition = {
    componentName: 'Multiplier',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function buildDivider(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const unsigned: boolean = parseUnsignedMode(options.mode, 'Divider', false);
  const inputs: Port[] = new Array<Port>(3);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  inputs[2] = new Port(width);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width);
  outputs[1] = new Port(width);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new DividerEvaluator(width, unsigned));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(5);
  ports[0] = makePort('in0', 0, false, 0, width, -40, -10);
  ports[1] = makePort('in1', 1, false, 1, width, -40, 10);
  ports[2] = makePort('out', 2, true, 0, width, 0, 0);
  ports[3] = makePort('upper', 3, false, 2, width, -20, -20);
  ports[4] = makePort('rem', 4, true, 1, width, -20, 20);
  const def: ArithmeticDefinition = {
    componentName: 'Divider',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function buildNegator(id: string, width: number): ArithmeticDefinition {
  const inputs: Port[] = new Array<Port>(1);
  inputs[0] = new Port(width);
  const outputs: Port[] = new Array<Port>(1);
  outputs[0] = new Port(width);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new NegatorEvaluator(width));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(2);
  ports[0] = makePort('in', 0, false, 0, width, -40, 0);
  ports[1] = makePort('out', 1, true, 0, width, 0, 0);
  const def: ArithmeticDefinition = {
    componentName: 'Negator',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function buildExponentiator(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const unsigned: boolean = parseUnsignedMode(options.mode, 'Exponentiator', false);
  const inputs: Port[] = new Array<Port>(2);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width);
  outputs[1] = new Port(width);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new ExponentiatorEvaluator(width, unsigned));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(4);
  ports[0] = makePort('base', 0, false, 0, width, -40, -10);
  ports[1] = makePort('exp', 1, false, 1, width, -40, 10);
  ports[2] = makePort('lowOut', 2, true, 0, width, 0, 0);
  ports[3] = makePort('upperOut', 3, true, 1, width, -20, 20);
  const def: ArithmeticDefinition = {
    componentName: 'Exponentiator',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function buildSquareRoot(id: string, width: number): ArithmeticDefinition {
  const inputs: Port[] = new Array<Port>(2);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width);
  outputs[1] = new Port(width);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new SquareRootEvaluator(width));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(4);
  ports[0] = makePort('in', 0, false, 0, width, -40, 0);
  ports[1] = makePort('out', 1, true, 0, width, 0, 0);
  ports[2] = makePort('upper', 2, false, 1, width, -20, -20);
  ports[3] = makePort('rem', 3, true, 1, width, -20, 20);
  const def: ArithmeticDefinition = {
    componentName: 'Square Root',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function buildAbsolute(id: string, width: number): ArithmeticDefinition {
  const inputs: Port[] = new Array<Port>(1);
  inputs[0] = new Port(width);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width);
  outputs[1] = new Port(1);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new AbsoluteEvaluator(width));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(3);
  ports[0] = makePort('in', 0, false, 0, width, -40, 0);
  ports[1] = makePort('out', 1, true, 0, width, 0, 0);
  ports[2] = makePort('overflow', 2, true, 1, 1, -20, 20);
  const def: ArithmeticDefinition = {
    componentName: 'Absolute',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function buildComparator(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const unsigned: boolean = parseUnsignedMode(options.mode, 'Comparator', true);
  const inputs: Port[] = new Array<Port>(2);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  const outputs: Port[] = new Array<Port>(3);
  outputs[0] = new Port(1);
  outputs[1] = new Port(1);
  outputs[2] = new Port(1);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new ComparatorEvaluator(width, unsigned));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(5);
  ports[0] = makePort('in0', 0, false, 0, width, -40, -10);
  ports[1] = makePort('in1', 1, false, 1, width, -40, 10);
  ports[2] = makePort('gt', 2, true, 0, 1, 0, -10);
  ports[3] = makePort('eq', 3, true, 1, 1, 0, 0);
  ports[4] = makePort('lt', 4, true, 2, 1, 0, 10);
  const def: ArithmeticDefinition = {
    componentName: 'Comparator',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function buildMinMax(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const unsigned: boolean = parseUnsignedMode(options.mode, 'Minimum and Maximum',
    false);
  const inputs: Port[] = new Array<Port>(2);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width);
  outputs[1] = new Port(width);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new MinMaxEvaluator(width, unsigned));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(4);
  ports[0] = makePort('in0', 0, false, 0, width, -40, -10);
  ports[1] = makePort('in1', 1, false, 1, width, -40, 10);
  ports[2] = makePort('max', 2, true, 0, width, 0, 10);
  ports[3] = makePort('min', 3, true, 1, width, 0, -10);
  const def: ArithmeticDefinition = {
    componentName: 'Minimum and Maximum',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function shiftWidthFor(width: number): number {
  let shift: number = 1;
  while ((1 << shift) < width) {
    shift++;
  }
  return shift;
}

function buildShifter(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const kind: ShiftKind = parseShiftKind(options.shift);
  const shiftWidth: number = shiftWidthFor(width);
  const inputs: Port[] = new Array<Port>(2);
  inputs[0] = new Port(width);
  inputs[1] = new Port(shiftWidth);
  const outputs: Port[] = new Array<Port>(1);
  outputs[0] = new Port(width);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new ShifterEvaluator(width, kind));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(3);
  ports[0] = makePort('in0', 0, false, 0, width, -40, -10);
  ports[1] = makePort('in1', 1, false, 1, shiftWidth, -40, 10);
  ports[2] = makePort('out', 2, true, 0, width, 0, 0);
  const def: ArithmeticDefinition = {
    componentName: 'Shifter',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function bitAdderOutWidth(width: number, inputs: number): number {
  let outWidth: number = 1;
  while ((1 << outWidth) <= width * inputs) {
    outWidth++;
  }
  return outWidth;
}

function buildBitAdder(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const count: number = options.inputs === undefined ? 1 : options.inputs;
  if (!Number.isSafeInteger(count) || count < 1 || count > 64) {
    throw new Error('Bit Adder inputs must be an integer in 1..64');
  }
  const outWidth: number = bitAdderOutWidth(width, count);
  const inputs: Port[] = new Array<Port>(count);
  for (let i: number = 0; i < count; i++) {
    inputs[i] = new Port(width);
  }
  const outputs: Port[] = new Array<Port>(1);
  outputs[0] = new Port(outWidth);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new BitAdderEvaluator(width, count, outWidth));

  let y: number;
  let dy: number = 10;
  if (count === 1) {
    y = 0;
  } else if (count === 2) {
    y = -10;
    dy = 20;
  } else if (count === 3) {
    y = -10;
  } else {
    y = Math.floor((count - 1) / 2) * -10;
  }
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(count + 1);
  ports[0] = makePort('out', 0, true, 0, outWidth, 0, 0);
  for (let i: number = 0; i < count; i++) {
    ports[i + 1] = makePort('in' + i, i + 1, false, i, width, -40, y + i * dy);
  }
  const def: ArithmeticDefinition = {
    componentName: 'Bit Adder',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

function bitFinderOutWidth(width: number): number {
  let outWidth: number = 1;
  while ((1 << outWidth) < width) {
    outWidth++;
  }
  return outWidth;
}

function buildBitFinder(id: string, width: number,
  options: ArithmeticOptions): ArithmeticDefinition {
  const kind: FinderKind = parseFinderKind(options.type);
  const outWidth: number = bitFinderOutWidth(width);
  const inputs: Port[] = new Array<Port>(1);
  inputs[0] = new Port(width);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(1);
  outputs[1] = new Port(outWidth);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs,
    new BitFinderEvaluator(width, outWidth, kind));
  const ports: ArithmeticPortDefinition[] = new Array<ArithmeticPortDefinition>(3);
  ports[0] = makePort('present', 0, true, 0, 1, -20, 20);
  ports[1] = makePort('index', 1, true, 1, outWidth, 0, 0);
  ports[2] = makePort('input', 2, false, 0, width, -40, 0);
  const def: ArithmeticDefinition = {
    componentName: 'Bit Finder',
    width: width,
    node: node,
    ports: ports
  };
  return def;
}

/**
 * Builds one of the eleven Arithmetic components by catalog componentName.
 * width is the StdAttr.WIDTH value. options carries the few extra upstream
 * attributes (Multiplier/Divider/Comparator/MinMax/Exponentiator mode,
 * Shifter shift, Bit Adder inputs, Bit Finder type); omitted fields use the
 * upstream factory defaults.
 *
 * Unknown component names (including Adder and Subtractor, which remain in
 * StandardComponents) throw an Error.
 */
export function createArithmeticComponent(componentName: string, id: string,
  width: number, options?: ArithmeticOptions): ArithmeticDefinition {
  checkWidth(width, componentName);
  const opts: ArithmeticOptions = options === undefined ? {} : options;
  if (componentName === 'Multiplier') {
    return buildMultiplier(id, width, opts);
  }
  if (componentName === 'Divider') {
    return buildDivider(id, width, opts);
  }
  if (componentName === 'Negator') {
    return buildNegator(id, width);
  }
  if (componentName === 'Exponentiator') {
    return buildExponentiator(id, width, opts);
  }
  if (componentName === 'Square Root') {
    return buildSquareRoot(id, width);
  }
  if (componentName === 'Absolute') {
    return buildAbsolute(id, width);
  }
  if (componentName === 'Comparator') {
    return buildComparator(id, width, opts);
  }
  if (componentName === 'Minimum and Maximum') {
    return buildMinMax(id, width, opts);
  }
  if (componentName === 'Shifter') {
    return buildShifter(id, width, opts);
  }
  if (componentName === 'Bit Adder') {
    return buildBitAdder(id, width, opts);
  }
  if (componentName === 'Bit Finder') {
    return buildBitFinder(id, width, opts);
  }
  if (componentName === 'Adder' || componentName === 'Subtractor') {
    throw new Error('Arithmetic component "' + componentName +
      '" is already provided by StandardComponents');
  }
  throw new Error('Unknown arithmetic component "' + componentName + '"');
}
