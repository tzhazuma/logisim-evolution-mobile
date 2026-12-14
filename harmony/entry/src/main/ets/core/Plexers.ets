/**
 * Logisim Mobile - multiplexer, demultiplexer and decoder over Value.
 *
 * The selector is a plain non-negative integer supplied by the caller; no bit
 * pattern is ever converted to a JavaScript number, so values up to MAX_WIDTH
 * bits stay exact.
 *
 * A selector that cannot name an output at all (negative, not an integer, or
 * beyond the safe-integer range) is unknown, and every affected output is all
 * E. A selector that is a valid index but lies past the supplied inputs or
 * outputs selects nothing, which follows upstream Logisim:
 *   multiplex      all E
 *   demultiplex    every output all 0
 *   decode         every output 0
 *
 * With a selector that names an existing input or output:
 *   multiplex      returns inputs[selector] unchanged
 *   demultiplex    outputs[selector] is input, the others are all 0
 *   decode         outputs[selector] is 1, the others are 0
 * Zero fill and the demultiplexer input share the input's width, so every
 * output of one demultiplex call has the same width.
 */

import { Value, Sig, MAX_WIDTH } from './Value';

/** Smallest number of outputs a demultiplexer or decoder may drive. */
export const MIN_OUTPUT_COUNT: number = 1;

/** Largest number of outputs a demultiplexer or decoder may drive. */
export const MAX_OUTPUT_COUNT: number = MAX_WIDTH;

/** A selector is usable only when it is a non-negative safe integer. */
function isSelector(selector: number): boolean {
  return Number.isSafeInteger(selector) && selector >= 0;
}

function checkOutputCount(outputCount: number): void {
  if (!Number.isSafeInteger(outputCount) || outputCount < MIN_OUTPUT_COUNT ||
    outputCount > MAX_OUTPUT_COUNT) {
    throw new Error('Plexer output count must be an integer in ' +
      MIN_OUTPUT_COUNT + '..' + MAX_OUTPUT_COUNT);
  }
}

/** All-zero value of the given width. */
function zeros(width: number): Value {
  if (width === 0) {
    return Value.NIL;
  }
  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = Sig.ZERO;
  }
  return Value.create(bits);
}

/**
 * Selects one of the inputs. The result has the width of the first input;
 * inputs of a different width, and a selector that matches no input, produce
 * an all-error value at that width. An empty input list yields a single E.
 */
export function multiplex(inputs: Value[], selector: number): Value {
  if (inputs === null || inputs === undefined || inputs.length === 0) {
    return Value.ERROR;
  }
  const first: Value = inputs[0];
  const width: number = first !== null && first !== undefined ? first.width() : 1;
  if (!isSelector(selector) || selector >= inputs.length) {
    return Value.error(width);
  }
  const selected: Value = inputs[selector];
  if (selected === null || selected === undefined || selected.width() !== width) {
    return Value.error(width);
  }
  return selected;
}

/**
 * Routes input to the output named by selector. Outputs are indexed from zero,
 * so result[i] is the output for selector value i. Unselected outputs are all
 * 0; with an unknown selector every output is all E, and a selector past the
 * last output leaves every output at 0.
 */
export function demultiplex(input: Value, selector: number, outputCount: number): Value[] {
  checkOutputCount(outputCount);
  const width: number = input !== null && input !== undefined ? input.width() : 1;
  const out: Value[] = new Array<Value>(outputCount);
  const invalid: boolean = !isSelector(selector);
  if (invalid) {
    const error: Value = Value.error(width);
    for (let i: number = 0; i < outputCount; i++) {
      out[i] = error;
    }
    return out;
  }
  const zero: Value = zeros(width);
  for (let i: number = 0; i < outputCount; i++) {
    if (i !== selector) {
      out[i] = zero;
    } else {
      out[i] = input !== null && input !== undefined ? input : Value.error(width);
    }
  }
  return out;
}

/**
 * One-hot decoder: result[i] is the single-bit output for selector value i.
 * The selected output is 1 and the rest are 0; with an unknown selector every
 * output is an E bit, and a selector past the last output leaves every output
 * at 0.
 */
export function decode(selector: number, outputCount: number): Value[] {
  checkOutputCount(outputCount);
  const out: Value[] = new Array<Value>(outputCount);
  if (!isSelector(selector)) {
    for (let i: number = 0; i < outputCount; i++) {
      out[i] = Value.ERROR;
    }
    return out;
  }
  for (let i: number = 0; i < outputCount; i++) {
    out[i] = i === selector ? Value.TRUE : Value.FALSE;
  }
  return out;
}

/** Static facade with the same three operations, mirroring Arithmetic's shape. */
export class Plexers {
  static multiplex(inputs: Value[], selector: number): Value {
    return multiplex(inputs, selector);
  }

  static demultiplex(input: Value, selector: number, outputCount: number): Value[] {
    return demultiplex(input, selector, outputCount);
  }

  static decode(selector: number, outputCount: number): Value[] {
    return decode(selector, outputCount);
  }
}
