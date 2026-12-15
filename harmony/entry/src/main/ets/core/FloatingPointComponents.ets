/**
 * Logisim Mobile - Floating Point Arithmetic library factories.
 *
 * Covers the eighteen upstream com.cburch.logisim.std.arith.floating
 * components listed in shared/component-catalog.json.  All four upstream
 * formats are supported: 8-bit mini-float (E4M3, bias 7), 16-bit binary16
 * (E5M10, bias 15), 32-bit binary32 and 64-bit binary64.  All widths share
 * FloatingPoint.ets bit, encoding, decoding and classification helpers, so
 * sign/exponent/fraction positions follow the standard IEEE layout for every
 * width and 8/16-bit rounding matches upstream Value.createKnown.
 *
 * Port order, widths, offsets and propagation delays follow the upstream
 * factory sources.  As in upstream Value.createKnown / toDoubleValueFromAnyFloat,
 * a non-fully-defined (X or E) operand for these arithmetic components is
 * treated as NaN: outputs are known NaN patterns rather than all-X/all-E,
 * and the err output is asserted where the upstream component checks NaN.
 * The classificator preserves its upstream quirk where a non-defined input
 * has its raw value read as -1 (negative = 1 and nan = 1).
 *
 * Arithmetic is performed on host numbers (8/16-bit operands decode exactly)
 * and converted back to the operand width through FloatingPoint.  For 8/16-bit
 * results conversion first narrows to binary32 as upstream does, then applies
 * MiniFloat.floatToMiniFloat143 / Float.floatToFloat16.  FMA evaluates a * b + c;
 * for 8/16/32-bit operands the product is exact in binary64, matching the
 * upstream fused result, while 64-bit operands can differ in final rounding.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { FloatClass, FloatingPoint } from './FloatingPoint';
import { Value } from './Value';

/** One port description in an FPDefinition, in upstream port-index order. */
export class FPPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;
  readonly isOutput: boolean;
  readonly isInput: boolean;
  readonly delay: number;

  constructor(name: string, direction: string, width: number, dx: number, dy: number,
    upstreamIndex: number, nodeIndex: number, isOutput: boolean, delay: number) {
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.upstreamIndex = upstreamIndex;
    this.nodeIndex = nodeIndex;
    this.isOutput = isOutput;
    this.isInput = !isOutput;
    this.delay = delay;
  }
}

/** A built floating point component: name, node and upstream port geometry. */
export class FPDefinition {
  readonly componentName: string;
  readonly id: string;
  readonly node: ComponentNode;
  readonly ports: FPPortDefinition[];

  constructor(componentName: string, id: string, node: ComponentNode,
    ports: FPPortDefinition[]) {
    this.componentName = componentName;
    this.id = id;
    this.node = node;
    this.ports = ports.slice();
  }

  inputPorts(): FPPortDefinition[] {
    const out: FPPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (!this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  outputPorts(): FPPortDefinition[] {
    const out: FPPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  port(name: string): FPPortDefinition | null {
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name) {
        return this.ports[i];
      }
    }
    return null;
  }
}

export type FloatingPointAttributes = Record<string, string | number>;

class FPNodeBuilder {
  private readonly inputs: Port[] = [];
  private readonly outputs: Port[] = [];
  private readonly defs: FPPortDefinition[] = [];

  addInput(name: string, upstreamIndex: number, width: number, dx: number,
    dy: number): number {
    const nodeIndex: number = this.inputs.length;
    this.inputs.push(new Port(width));
    this.defs.push(new FPPortDefinition(name, 'input', width, dx, dy,
      upstreamIndex, nodeIndex, false, MIN_DELAY));
    return nodeIndex;
  }

  addOutput(name: string, upstreamIndex: number, width: number, dx: number,
    dy: number, delay: number): number {
    const nodeIndex: number = this.outputs.length;
    this.outputs.push(new Port(width, delay));
    this.defs.push(new FPPortDefinition(name, 'output', width, dx, dy,
      upstreamIndex, nodeIndex, true, delay));
    return nodeIndex;
  }

  inputArray(): Port[] {
    return this.inputs;
  }

  outputArray(): Port[] {
    return this.outputs;
  }

  orderPorts(): FPPortDefinition[] {
    const sorted: FPPortDefinition[] = this.defs.slice();
    sorted.sort((a: FPPortDefinition, b: FPPortDefinition): number =>
      a.upstreamIndex - b.upstreamIndex);
    return sorted;
  }
}

// ----- attribute parsing ---------------------------------------------------

function readAttribute(attributes: FloatingPointAttributes, key: string): string | undefined {
  const raw: string | number | undefined = attributes[key];
  if (raw === undefined) {
    return undefined;
  }
  if (typeof raw === 'number') {
    return String(raw);
  }
  return raw;
}

function parseIntegerText(raw: string, what: string): number {
  const text: string = raw.trim();
  if (text.length === 0) {
    throw new Error(what + ' must be an integer');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value)) {
    throw new Error(what + ' must be an integer, got "' + raw + '"');
  }
  return value;
}

function readInteger(attributes: FloatingPointAttributes, key: string, fallback: number,
  what: string): number {
  const raw: string | undefined = readAttribute(attributes, key);
  if (raw === undefined) {
    return fallback;
  }
  return parseIntegerText(raw, what);
}

function checkFpWidth(width: number, what: string): number {
  if (width !== 8 && width !== 16 && width !== 32 && width !== 64) {
    throw new Error(what + ' must be 8, 16, 32 or 64 bits wide, got ' + width);
  }
  return width;
}

function readFpWidth(attributes: FloatingPointAttributes, key: string, fallback: number,
  what: string, allowWidthAlias: boolean): number {
  let raw: string | undefined = readAttribute(attributes, key);
  if (raw === undefined && allowWidthAlias) {
    raw = readAttribute(attributes, 'width');
  }
  if (raw === undefined) {
    return fallback;
  }
  return checkFpWidth(parseIntegerText(raw, what), what);
}

function readIntWidth(attributes: FloatingPointAttributes, key: string, fallback: number,
  what: string): number {
  const width: number = readInteger(attributes, key, fallback, what);
  if (width < 1 || width > 64) {
    throw new Error(what + ' must be an integer in 1..64, got ' + width);
  }
  return width;
}

function readOption(attributes: FloatingPointAttributes, key: string, fallback: string,
  allowed: string[], what: string): string {
  const raw: string | undefined = readAttribute(attributes, key);
  if (raw === undefined) {
    return fallback;
  }
  const value: string = raw.trim();
  for (let i: number = 0; i < allowed.length; i++) {
    if (allowed[i] === value) {
      return value;
    }
  }
  throw new Error(what + ' has unsupported value "' + raw + '"');
}

function readDouble(attributes: FloatingPointAttributes, key: string, fallback: number,
  what: string): number {
  const raw: string | undefined = readAttribute(attributes, key);
  if (raw === undefined) {
    return fallback;
  }
  const text: string = raw.trim();
  if (text.length === 0) {
    throw new Error(what + ' must be a number');
  }
  const lower: string = text.toLowerCase();
  if (lower === 'nan' || lower === '+nan' || lower === '-nan') {
    return NaN;
  }
  if (lower === 'infinity' || lower === '+infinity' || lower === 'inf' ||
    lower === '+inf') {
    return Infinity;
  }
  if (lower === '-infinity' || lower === '-inf') {
    return -Infinity;
  }
  const value: number = Number(text);
  if (Number.isNaN(value)) {
    throw new Error(what + ' must be a number, got "' + raw + '"');
  }
  return value;
}

// ----- numeric helpers -----------------------------------------------------

function knownFromDouble(width: number, value: number): Value {
  return FloatingPoint.fromNumber(value, width);
}

function definedToDouble(value: Value, width: number): number {
  if (!value.isFullyDefined() || value.width() !== width) {
    return NaN;
  }
  return FloatingPoint.toNumber(value);
}

function knownFromBits(width: number, bits: boolean[]): Value {
  return FloatingPoint.fromBits(width, bits);
}

function bitValue(flag: boolean): Value {
  return flag ? Value.TRUE : Value.FALSE;
}

function isNegativeNumber(value: number): boolean {
  return value < 0 || (value === 0 && 1 / value < 0);
}

function copySignOf(magnitude: number, signSource: number): number {
  const absolute: number = Math.abs(magnitude);
  return isNegativeNumber(signSource) ? -absolute : absolute;
}

function roundHalfUp(value: number): number {
  const floor: number = Math.floor(value);
  return value - floor >= 0.5 ? floor + 1 : floor;
}

function roundHalfEven(value: number): number {
  if (!Number.isFinite(value)) {
    return value;
  }
  if (Math.abs(value) >= 4503599627370496) {
    return value;
  }
  const base: number = Math.trunc(value);
  const fraction: number = value - base;
  if (fraction > 0.5) {
    return base + 1;
  }
  if (fraction < -0.5) {
    return base - 1;
  }
  if (fraction === 0.5 || fraction === -0.5) {
    const parity: number = Math.abs(base) % 2;
    if (parity === 1) {
      return fraction > 0 ? base + 1 : base - 1;
    }
    return base;
  }
  return base;
}

function javaRemainder(dividend: number, divisor: number): number {
  if (Number.isNaN(dividend) || Number.isNaN(divisor) ||
    !Number.isFinite(dividend) || divisor === 0) {
    return NaN;
  }
  if (!Number.isFinite(divisor)) {
    return dividend;
  }
  if (dividend === 0) {
    return dividend;
  }
  const partial: number = dividend % divisor;
  const magnitude: number = Math.abs(divisor);
  const half: number = magnitude / 2;
  const absPartial: number = Math.abs(partial);
  const sign: number = isNegativeNumber(dividend) ? -1 : 1;
  if (absPartial > half) {
    return partial - sign * magnitude;
  }
  if (absPartial < half) {
    return partial;
  }
  const quotient: number = Math.trunc(dividend / divisor);
  if (Math.abs(quotient) % 2 === 1) {
    return partial - sign * magnitude;
  }
  return partial;
}

interface LongBits {
  lo: number;
  hi: number;
}

function longBitsFromMagnitude(magnitude: number, negative: boolean): LongBits {
  const highPart: number = Math.floor(magnitude / 4294967296);
  const lowPart: number = magnitude - highPart * 4294967296;
  let lo: number = lowPart >>> 0;
  let hi: number = highPart >>> 0;
  if (negative) {
    const carry: number = lo === 0 ? 1 : 0;
    lo = (~lo + 1) >>> 0;
    hi = (~hi + carry) >>> 0;
  }
  const result: LongBits = { lo: lo, hi: hi };
  return result;
}

function javaLongBits(value: number): LongBits {
  if (Number.isNaN(value)) {
    const zero: LongBits = { lo: 0, hi: 0 };
    return zero;
  }
  if (value >= 9223372036854775808) {
    const max: LongBits = { lo: 4294967295, hi: 2147483647 };
    return max;
  }
  if (value <= -9223372036854775808) {
    const min: LongBits = { lo: 0, hi: 2147483648 };
    return min;
  }
  const negative: boolean = isNegativeNumber(value);
  const magnitude: number = Math.trunc(Math.abs(value));
  return longBitsFromMagnitude(magnitude, negative);
}

function valueFromLongBits(bits: LongBits, width: number): Value {
  const out: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    if (i < 32) {
      out[i] = ((bits.lo >>> i) & 1) === 1;
    } else {
      out[i] = ((bits.hi >>> (i - 32)) & 1) === 1;
    }
  }
  return Value.known(width, out);
}

function valueToBooleans(value: Value): boolean[] {
  const width: number = value.width();
  const bits: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = value.get(i).equals(Value.TRUE);
  }
  return bits;
}

function negateBooleanBits(bits: boolean[]): boolean[] {
  const out: boolean[] = new Array<boolean>(bits.length);
  let carry: boolean = true;
  for (let i: number = 0; i < bits.length; i++) {
    const bit: boolean = bits[i];
    out[i] = carry ? bit : !bit;
    carry = carry && !bit;
  }
  return out;
}

function integerBitsToFpBits(magnitude: boolean[], negative: boolean,
  fpWidth: number): boolean[] {
  const total: number = fpWidth;
  const out: boolean[] = new Array<boolean>(total);
  for (let i: number = 0; i < total; i++) {
    out[i] = false;
  }
  let top: number = magnitude.length - 1;
  while (top >= 0 && !magnitude[top]) {
    top--;
  }
  if (top < 0) {
    return out;
  }
  const precision: number = fpWidth === 32 ? 24 : 53;
  const expBits: number = fpWidth === 32 ? 8 : 11;
  const fracBits: number = precision - 1;
  const bias: number = fpWidth === 32 ? 127 : 1023;
  const bitLength: number = top + 1;
  const kept: boolean[] = new Array<boolean>(precision);
  for (let i: number = 0; i < precision; i++) {
    kept[i] = false;
  }
  let exponent: number = bias + bitLength - 1;
  if (bitLength <= precision) {
    const offset: number = precision - bitLength;
    for (let i: number = 0; i < bitLength; i++) {
      kept[offset + i] = magnitude[i];
    }
  } else {
    const shift: number = bitLength - precision;
    for (let i: number = 0; i < precision; i++) {
      kept[i] = magnitude[shift + i];
    }
    const roundBit: boolean = magnitude[shift - 1];
    let sticky: boolean = false;
    for (let i: number = 0; i < shift - 1; i++) {
      if (magnitude[i]) {
        sticky = true;
        break;
      }
    }
    if (roundBit && (sticky || kept[0])) {
      let carry: boolean = true;
      for (let i: number = 0; i < precision && carry; i++) {
        if (kept[i]) {
          kept[i] = false;
        } else {
          kept[i] = true;
          carry = false;
        }
      }
      if (carry) {
        exponent++;
        for (let i: number = 0; i < precision; i++) {
          kept[i] = false;
        }
      }
    }
  }
  const signIndex: number = fpWidth - 1;
  out[signIndex] = negative;
  for (let i: number = 0; i < fracBits; i++) {
    out[i] = kept[i];
  }
  for (let i: number = 0; i < expBits; i++) {
    out[fracBits + i] = ((exponent >> i) & 1) === 1;
  }
  return out;
}

function integerValueToFpBits(bits: boolean[], signed: boolean,
  outputWidth: number): boolean[] {
  let negative: boolean = false;
  let magnitude: boolean[] = bits;
  if (signed && bits.length > 0 && bits[bits.length - 1]) {
    negative = true;
    magnitude = negateBooleanBits(bits);
  }
  return integerBitsToFpBits(magnitude, negative, outputWidth);
}

function javaRoundValue(value: number): number {
  if (Number.isNaN(value)) {
    return 0;
  }
  if (value >= 9223372036854775808) {
    return 9223372036854775808;
  }
  if (value < -9223372036854775808) {
    return -9223372036854775808;
  }
  return roundHalfUp(value);
}

function copySignDouble(magnitude: number, signSource: number): number {
  return copySignOf(magnitude, signSource);
}

// ----- evaluators ----------------------------------------------------------

class ConstantEvaluator implements Evaluator {
  private readonly value: Value;

  constructor(value: Value) {
    this.value = value;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = this.value;
    return out;
  }
}

class AdderEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    const b: number = definedToDouble(inputs[1], this.width);
    const result: number = a + b;
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.width, result);
    out[1] = bitValue(Number.isNaN(result));
    return out;
  }
}

class SubtractorEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    const b: number = definedToDouble(inputs[1], this.width);
    const result: number = a - b;
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.width, result);
    out[1] = bitValue(Number.isNaN(result));
    return out;
  }
}

class MultiplierEvaluator implements Evaluator {
  private readonly width: number;
  private readonly fused: boolean;

  constructor(width: number, fused: boolean) {
    this.width = width;
    this.fused = fused;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    const b: number = definedToDouble(inputs[1], this.width);
    let result: number;
    if (this.fused) {
      const c: number = inputs.length > 2 ?
        definedToDouble(inputs[2], this.width) : NaN;
      result = a * b + c;
    } else {
      result = a * b;
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.width, result);
    out[1] = bitValue(Number.isNaN(result));
    return out;
  }
}

class DividerEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    const b: number = definedToDouble(inputs[1], this.width);
    const quotient: number = a / b;
    const remainder: number = javaRemainder(a, b);
    const out: Value[] = new Array<Value>(3);
    out[0] = knownFromDouble(this.width, quotient);
    out[1] = knownFromDouble(this.width, remainder);
    out[2] = bitValue(Number.isNaN(quotient) || Number.isNaN(remainder));
    return out;
  }
}

class NegatorEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const value: Value = inputs[0];
    let result: Value;
    if (!value.isFullyDefined() || value.width() !== this.width) {
      result = knownFromDouble(this.width, NaN);
    } else {
      result = FloatingPoint.negate(value);
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = result;
    out[1] = bitValue(FloatingPoint.isNaN(result));
    return out;
  }
}

class ExponentiatorEvaluator implements Evaluator {
  private readonly width: number;
  private readonly mode: string;

  constructor(width: number, mode: string) {
    this.width = width;
    this.mode = mode;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    let result: number;
    if (this.mode === 'arb') {
      const expo: number = definedToDouble(inputs[0], this.width);
      const base: number = definedToDouble(inputs[1], this.width);
      result = Math.pow(base, expo);
    } else {
      const expo: number = definedToDouble(inputs[0], this.width);
      result = this.mode === 'exp' ? Math.exp(expo) : Math.expm1(expo);
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.width, result);
    out[1] = bitValue(Number.isNaN(result));
    return out;
  }
}

class LogarithmEvaluator implements Evaluator {
  private readonly width: number;
  private readonly mode: string;

  constructor(width: number, mode: string) {
    this.width = width;
    this.mode = mode;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    let result: number;
    if (this.mode === 'logxy') {
      const base: number = definedToDouble(inputs[1], this.width);
      result = Math.log(a) / Math.log(base);
    } else if (this.mode === 'log') {
      result = Math.log(a);
    } else if (this.mode === 'log10') {
      result = Math.log10(a);
    } else {
      result = Math.log1p(a);
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.width, result);
    out[1] = bitValue(Number.isNaN(result));
    return out;
  }
}

class SquareRootEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    const result: number = Math.sqrt(a);
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.width, result);
    out[1] = bitValue(Number.isNaN(result));
    return out;
  }
}

class AbsoluteEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const value: Value = inputs[0];
    let result: Value;
    if (!value.isFullyDefined() || value.width() !== this.width) {
      result = knownFromDouble(this.width, NaN);
    } else {
      result = FloatingPoint.abs(value);
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = result;
    out[1] = bitValue(FloatingPoint.isNaN(result));
    return out;
  }
}

class ComparatorEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    const b: number = definedToDouble(inputs[1], this.width);
    const out: Value[] = new Array<Value>(4);
    out[0] = bitValue(a > b);
    out[1] = bitValue(a === b);
    out[2] = bitValue(a < b);
    out[3] = bitValue(Number.isNaN(a) || Number.isNaN(b));
    return out;
  }
}

class MinMaxEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    const b: number = definedToDouble(inputs[1], this.width);
    const min: number = Math.min(a, b);
    const max: number = Math.max(a, b);
    const out: Value[] = new Array<Value>(3);
    out[0] = knownFromDouble(this.width, min);
    out[1] = knownFromDouble(this.width, max);
    out[2] = bitValue(Number.isNaN(a) || Number.isNaN(b));
    return out;
  }
}

class RoundEvaluator implements Evaluator {
  private readonly width: number;
  private readonly mode: string;

  constructor(width: number, mode: string) {
    this.width = width;
    this.mode = mode;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    let rounded: number;
    if (this.mode === 'ceil') {
      rounded = Math.ceil(a);
    } else if (this.mode === 'floor') {
      rounded = Math.floor(a);
    } else if (this.mode === 'round') {
      rounded = Math.abs(a) < 4503599627370496 ?
        copySignDouble(roundHalfUp(a), a) : a;
    } else if (this.mode === 'rint') {
      rounded = roundHalfEven(a);
    } else {
      rounded = a < 0 ? Math.ceil(a) : Math.floor(a);
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.width, rounded);
    out[1] = bitValue(Number.isNaN(a));
    return out;
  }
}

class TrigonometryEvaluator implements Evaluator {
  private readonly width: number;
  private readonly mode: string;

  constructor(width: number, mode: string) {
    this.width = width;
    this.mode = mode;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.width);
    let sinValue: number;
    let tanValue: number;
    let cosValue: number;
    if (this.mode === 'trig') {
      sinValue = Math.sin(a);
      tanValue = Math.tan(a);
      cosValue = Math.cos(a);
    } else if (this.mode === 'arc') {
      sinValue = Math.asin(a);
      tanValue = Math.atan(a);
      cosValue = Math.acos(a);
    } else {
      sinValue = Math.sinh(a);
      tanValue = Math.tanh(a);
      cosValue = Math.cosh(a);
    }
    const hasError: boolean = Number.isNaN(a) || Number.isNaN(sinValue) ||
      Number.isNaN(tanValue) || Number.isNaN(cosValue);
    const out: Value[] = new Array<Value>(4);
    out[0] = knownFromDouble(this.width, sinValue);
    out[1] = knownFromDouble(this.width, tanValue);
    out[2] = knownFromDouble(this.width, cosValue);
    out[3] = bitValue(hasError);
    return out;
  }
}

class ClassificatorEvaluator implements Evaluator {
  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: Value = inputs[0];
    const out: Value[] = new Array<Value>(6);
    if (!a.isFullyDefined()) {
      out[0] = Value.TRUE;
      out[1] = Value.FALSE;
      out[2] = Value.FALSE;
      out[3] = Value.FALSE;
      out[4] = Value.FALSE;
      out[5] = Value.TRUE;
      return out;
    }
    const negative: boolean = FloatingPoint.isNegative(a);
    const cls: FloatClass = FloatingPoint.classify(a);
    out[0] = bitValue(negative);
    out[1] = bitValue(cls === FloatClass.ZERO);
    out[2] = bitValue(cls === FloatClass.SUB_NORMAL);
    out[3] = bitValue(cls === FloatClass.NORMAL);
    out[4] = bitValue(cls === FloatClass.INFINITE);
    out[5] = bitValue(cls === FloatClass.NAN);
    return out;
  }
}

class FpToFpEvaluator implements Evaluator {
  private readonly inputWidth: number;
  private readonly outputWidth: number;

  constructor(inputWidth: number, outputWidth: number) {
    this.inputWidth = inputWidth;
    this.outputWidth = outputWidth;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.inputWidth);
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromDouble(this.outputWidth, a);
    out[1] = bitValue(Number.isNaN(a));
    return out;
  }
}

class FpToIntEvaluator implements Evaluator {
  private readonly inputWidth: number;
  private readonly outputWidth: number;
  private readonly mode: string;

  constructor(inputWidth: number, outputWidth: number, mode: string) {
    this.inputWidth = inputWidth;
    this.outputWidth = outputWidth;
    this.mode = mode;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: number = definedToDouble(inputs[0], this.inputWidth);
    let bits: LongBits;
    if (this.mode === 'ceil') {
      bits = javaLongBits(Math.ceil(a));
    } else if (this.mode === 'floor') {
      bits = javaLongBits(Math.floor(a));
    } else if (this.mode === 'round') {
      bits = javaLongBits(javaRoundValue(a));
    } else if (this.mode === 'rint') {
      bits = javaLongBits(roundHalfEven(a));
    } else {
      bits = javaLongBits(a);
    }
    const out: Value[] = new Array<Value>(2);
    out[0] = valueFromLongBits(bits, this.outputWidth);
    out[1] = bitValue(Number.isNaN(a));
    return out;
  }
}

class IntToFpEvaluator implements Evaluator {
  private readonly outputWidth: number;
  private readonly signed: boolean;

  constructor(outputWidth: number, signed: boolean) {
    this.outputWidth = outputWidth;
    this.signed = signed;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: Value = inputs[0];
    const out: Value[] = new Array<Value>(2);
    if (!a.isFullyDefined()) {
      out[0] = knownFromDouble(this.outputWidth, NaN);
      out[1] = Value.TRUE;
      return out;
    }
    const bits: boolean[] = valueToBooleans(a);
    if (this.outputWidth === 32 || this.outputWidth === 64) {
      // Upstream converts straight from the integer to the target format for
      // 32/64 bit results (single rounding); 8/16-bit results go through a
      // double and Java's (float) cast first.
      const fpBits: boolean[] = integerValueToFpBits(bits, this.signed, this.outputWidth);
      out[0] = knownFromBits(this.outputWidth, fpBits);
    } else {
      const doubleBits: boolean[] = integerValueToFpBits(bits, this.signed, 64);
      const doubleValue: number = FloatingPoint.toNumber(
        FloatingPoint.fromBits(64, doubleBits));
      out[0] = FloatingPoint.fromNumber(doubleValue, this.outputWidth);
    }
    out[1] = Value.FALSE;
    return out;
  }
}

// ----- builders ------------------------------------------------------------

function buildConstant(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Constant width', true);
  const value: number = readDouble(attributes, 'value', 0.0,
    'Floating Point Constant value');
  const constant: Value = knownFromDouble(width, value);
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addOutput('out', 0, width, 0, 0, MIN_DELAY);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new ConstantEvaluator(constant));
  return new FPDefinition('Floating Point Constant', id, node, builder.orderPorts());
}

function binaryPorts(builder: FPNodeBuilder, width: number, delay: number): void {
  builder.addInput('in0', 0, width, -40, -10);
  builder.addInput('in1', 1, width, -40, 10);
  builder.addOutput('out', 2, width, 0, 0, delay);
  builder.addOutput('err', 3, 1, -20, 20, delay);
}

function buildAdder(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Adder width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  binaryPorts(builder, width, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new AdderEvaluator(width));
  return new FPDefinition('Floating Point Adder', id, node, builder.orderPorts());
}

function buildSubtractor(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Subtractor width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  binaryPorts(builder, width, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new SubtractorEvaluator(width));
  return new FPDefinition('Floating Point Subtractor', id, node,
    builder.orderPorts());
}

function buildMultiplier(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Multiplier width', true);
  const mode: string = readOption(attributes, 'multiplyMode', 'multiply',
    ['multiply', 'fusedMultiplyAdd'], 'Floating Point Multiplier multiplyMode');
  const fused: boolean = mode === 'fusedMultiplyAdd';
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in0', 0, width, -40, -10);
  builder.addInput('in1', 1, width, -40, 10);
  builder.addOutput('out', 2, width, 0, 0, delay);
  builder.addOutput('err', 3, 1, -20, 20, delay);
  if (fused) {
    builder.addInput('in2', 4, width, -20, -20);
  }
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new MultiplierEvaluator(width, fused));
  return new FPDefinition('Floating Point Multiplier', id, node,
    builder.orderPorts());
}

function buildDivider(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Divider width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in0', 0, width, -40, -10);
  builder.addInput('in1', 1, width, -40, 10);
  builder.addOutput('out', 2, width, 0, 0, delay);
  builder.addOutput('rem', 3, width, -10, 20, delay);
  builder.addOutput('err', 4, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new DividerEvaluator(width));
  return new FPDefinition('Floating Point Divider', id, node,
    builder.orderPorts());
}

function singleInputPorts(builder: FPNodeBuilder, width: number, delay: number): void {
  builder.addInput('in', 0, width, -40, 0);
  builder.addOutput('out', 1, width, 0, 0, delay);
  builder.addOutput('err', 2, 1, -20, 20, delay);
}

function buildNegator(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Negator width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  singleInputPorts(builder, width, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new NegatorEvaluator(width));
  return new FPDefinition('Floating Point Negator', id, node,
    builder.orderPorts());
}

function buildExponentiator(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Exponentiator width', true);
  const mode: string = readOption(attributes, 'mode', 'arb',
    ['arb', 'exp', 'expm1'], 'Floating Point Exponentiator mode');
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  if (mode === 'arb') {
    builder.addInput('expo', 0, width, -40, 10);
    builder.addOutput('out', 1, width, 0, 0, delay);
    builder.addOutput('err', 2, 1, -20, 20, delay);
    builder.addInput('base', 3, width, -40, -10);
  } else {
    builder.addInput('expo', 0, width, -40, 0);
    builder.addOutput('out', 1, width, 0, 0, delay);
    builder.addOutput('err', 2, 1, -20, 20, delay);
  }
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new ExponentiatorEvaluator(width, mode));
  return new FPDefinition('Floating Point Exponentiator', id, node,
    builder.orderPorts());
}

function buildLogarithm(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Logarithm width', true);
  const mode: string = readOption(attributes, 'mode', 'logxy',
    ['logxy', 'log', 'log10', 'log1p'], 'Floating Point Logarithm mode');
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  if (mode === 'logxy') {
    builder.addInput('alog', 0, width, -40, -10);
    builder.addOutput('out', 1, width, 0, 0, delay);
    builder.addOutput('err', 2, 1, -20, 20, delay);
    builder.addInput('base', 3, width, -40, 10);
  } else {
    builder.addInput('alog', 0, width, -40, 0);
    builder.addOutput('out', 1, width, 0, 0, delay);
    builder.addOutput('err', 2, 1, -20, 20, delay);
  }
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new LogarithmEvaluator(width, mode));
  return new FPDefinition('Floating Point Logarithm', id, node,
    builder.orderPorts());
}

function buildSquareRoot(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Square Root width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in0', 0, width, -40, 0);
  builder.addOutput('out', 1, width, 0, 0, delay);
  builder.addOutput('err', 2, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new SquareRootEvaluator(width));
  return new FPDefinition('Floating Point Square Root', id, node,
    builder.orderPorts());
}

function buildAbsolute(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Absolute width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in0', 0, width, -40, 0);
  builder.addOutput('out', 1, width, 0, 0, delay);
  builder.addOutput('err', 2, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new AbsoluteEvaluator(width));
  return new FPDefinition('Floating Point Absolute', id, node,
    builder.orderPorts());
}

function buildComparator(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Comparator width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in0', 0, width, -40, -10);
  builder.addInput('in1', 1, width, -40, 10);
  builder.addOutput('gt', 2, 1, 0, -10, delay);
  builder.addOutput('eq', 3, 1, 0, 0, delay);
  builder.addOutput('lt', 4, 1, 0, 10, delay);
  builder.addOutput('err', 5, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new ComparatorEvaluator(width));
  return new FPDefinition('Floating Point Comparator', id, node,
    builder.orderPorts());
}

function buildMinMax(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Minimum and Maximum width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in0', 0, width, -40, -10);
  builder.addInput('in1', 1, width, -40, 10);
  builder.addOutput('min', 2, width, 0, -10, delay);
  builder.addOutput('max', 3, width, 0, 10, delay);
  builder.addOutput('err', 4, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new MinMaxEvaluator(width));
  return new FPDefinition('Floating Point Minimum and Maximum', id, node,
    builder.orderPorts());
}

function buildRound(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Round width', true);
  const mode: string = readOption(attributes, 'mode', 'round',
    ['ceil', 'floor', 'round', 'rint', 'truncate'], 'Floating Point Round mode');
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  singleInputPorts(builder, width, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new RoundEvaluator(width, mode));
  return new FPDefinition('Floating Point Round', id, node,
    builder.orderPorts());
}

function buildTrigonometry(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Trigonometry width', true);
  const mode: string = readOption(attributes, 'type', 'trig',
    ['trig', 'arc', 'hyp'], 'Floating Point Trigonometry type');
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in', 0, width, -40, 0);
  builder.addOutput('sin', 1, width, 0, -10, delay);
  builder.addOutput('tan', 2, width, 0, 0, delay);
  builder.addOutput('cos', 3, width, 0, 10, delay);
  builder.addOutput('err', 4, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new TrigonometryEvaluator(width, mode));
  return new FPDefinition('Floating Point Trigonometry', id, node,
    builder.orderPorts());
}

function buildClassificator(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const width: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point Classificator width', true);
  const delay: number = width + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in', 0, width, -40, 0);
  builder.addOutput('negative', 1, 1, 0, -30, delay);
  builder.addOutput('zero', 2, 1, 0, -20, delay);
  builder.addOutput('subnormal', 3, 1, 0, -10, delay);
  builder.addOutput('normal', 4, 1, 0, 0, delay);
  builder.addOutput('infinite', 5, 1, 0, 10, delay);
  builder.addOutput('nan', 6, 1, 0, 30, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new ClassificatorEvaluator());
  return new FPDefinition('Floating Point Classificator', id, node,
    builder.orderPorts());
}

function buildFpToFp(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const inputWidth: number = readFpWidth(attributes, 'fpwidthin', 32,
    'Floating Point Converter input width', false);
  const outputWidth: number = readFpWidth(attributes, 'fpwidthout', 32,
    'Floating Point Converter output width', false);
  const delay: number = outputWidth + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in', 0, inputWidth, -40, 0);
  builder.addOutput('out', 1, outputWidth, 0, 0, delay);
  builder.addOutput('err', 2, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new FpToFpEvaluator(inputWidth, outputWidth));
  return new FPDefinition('Floating Point Converter', id, node,
    builder.orderPorts());
}

function buildFpToInt(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const inputWidth: number = readFpWidth(attributes, 'fpwidth', 32,
    'Floating Point to Integer input width', false);
  const outputWidth: number = readIntWidth(attributes, 'width', 8,
    'Floating Point to Integer output width');
  const mode: string = readOption(attributes, 'mode', 'round',
    ['ceil', 'floor', 'round', 'rint', 'truncate'], 'Floating Point to Integer mode');
  const delay: number = outputWidth + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in', 0, inputWidth, -40, 0);
  builder.addOutput('out', 1, outputWidth, 0, 0, delay);
  builder.addOutput('err', 2, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new FpToIntEvaluator(inputWidth, outputWidth, mode));
  return new FPDefinition('Floating Point to Integer', id, node,
    builder.orderPorts());
}

function buildIntToFp(id: string, attributes: FloatingPointAttributes): FPDefinition {
  const inputWidth: number = readIntWidth(attributes, 'width', 8,
    'Integer to Floating Point input width');
  const outputWidth: number = readFpWidth(attributes, 'fpwidth', 32,
    'Integer to Floating Point output width', false);
  const mode: string = readOption(attributes, 'mode', 'twosComplement',
    ['twosComplement', 'unsigned'], 'Integer to Floating Point mode');
  const signed: boolean = mode === 'twosComplement';
  const delay: number = inputWidth + 2;
  const builder: FPNodeBuilder = new FPNodeBuilder();
  builder.addInput('in', 0, inputWidth, -40, 0);
  builder.addOutput('out', 1, outputWidth, 0, 0, delay);
  builder.addOutput('err', 2, 1, -20, 20, delay);
  const node: ComponentNode = new ComponentNode(id, builder.inputArray(),
    builder.outputArray(), new IntToFpEvaluator(outputWidth, signed));
  return new FPDefinition('Integer to Floating Point', id, node,
    builder.orderPorts());
}

/**
 * Builds one of the eighteen upstream FPArithmetic components by catalog
 * componentName.  attributes uses the .circ attribute names (fpwidth, width,
 * value, multiplyMode, mode, type, fpwidthin, fpwidthout); omitted values use
 * the upstream factory defaults.
 */
export function createFloatingPointComponent(componentName: string, id: string,
  attributes: FloatingPointAttributes = {}): FPDefinition {
  if (typeof componentName !== 'string') {
    throw new Error('Floating point component name must be a string');
  }
  const attrs: FloatingPointAttributes = attributes === null || attributes === undefined ?
    {} : attributes;
  if (componentName === 'Floating Point Constant') {
    return buildConstant(id, attrs);
  }
  if (componentName === 'Floating Point Adder') {
    return buildAdder(id, attrs);
  }
  if (componentName === 'Floating Point Subtractor') {
    return buildSubtractor(id, attrs);
  }
  if (componentName === 'Floating Point Multiplier') {
    return buildMultiplier(id, attrs);
  }
  if (componentName === 'Floating Point Divider') {
    return buildDivider(id, attrs);
  }
  if (componentName === 'Floating Point Negator') {
    return buildNegator(id, attrs);
  }
  if (componentName === 'Floating Point Exponentiator') {
    return buildExponentiator(id, attrs);
  }
  if (componentName === 'Floating Point Logarithm') {
    return buildLogarithm(id, attrs);
  }
  if (componentName === 'Floating Point Square Root') {
    return buildSquareRoot(id, attrs);
  }
  if (componentName === 'Floating Point Absolute') {
    return buildAbsolute(id, attrs);
  }
  if (componentName === 'Floating Point Comparator') {
    return buildComparator(id, attrs);
  }
  if (componentName === 'Floating Point Minimum and Maximum') {
    return buildMinMax(id, attrs);
  }
  if (componentName === 'Floating Point Round') {
    return buildRound(id, attrs);
  }
  if (componentName === 'Floating Point Trigonometry') {
    return buildTrigonometry(id, attrs);
  }
  if (componentName === 'Floating Point Classificator') {
    return buildClassificator(id, attrs);
  }
  if (componentName === 'Floating Point Converter') {
    return buildFpToFp(id, attrs);
  }
  if (componentName === 'Floating Point to Integer') {
    return buildFpToInt(id, attrs);
  }
  if (componentName === 'Integer to Floating Point') {
    return buildIntToFp(id, attrs);
  }
  throw new Error('Unknown floating point component "' + componentName + '"');
}
