/**
 * Logisim Mobile - truth table columns to readable sum-of-products (SOP).
 *
 * Each output column of a TruthTable is converted independently. An output
 * column yields an expression only when every row has a definite single-bit
 * 0 or 1; X and E values are reported as unavailable and are never treated
 * as don't-care terms.
 *
 * Minimisation uses Quine-McCluskey prime implicants, essential prime
 * implicants, and an exact branch-and-bound cover of the remaining minterms.
 * Complexity caps guard the 10-input case: exceeding a cap falls back to a
 * valid but unminimised expression and marks the result minimized = false.
 */

import { Row as TruthTableRow, TruthTable, MAX_TRUTH_TABLE_INPUTS } from './TruthTable';
import { Value } from './Value';

/** Maximum implicants kept during one Quine-McCluskey round. */
export const MAX_QM_IMPLICANTS: number = 4096;
/** Maximum pair compatibility checks during Quine-McCluskey. */
export const MAX_QM_OPERATIONS: number = 400000;
/** Maximum remainder cover candidates considered by the exact solver. */
export const MAX_COVER_CANDIDATES: number = 256;
/** Maximum search nodes for the exact remainder cover. */
export const MAX_COVER_NODES: number = 100000;

const CONST_ZERO: string = '0';
const CONST_ONE: string = '1';
const NOT_SYMBOL: string = '¬';
const AND_SYMBOL: string = '·';
const OR_SEPARATOR: string = ' + ';
const MSG_COMPLEXITY: string = '复杂度超过上限，已降级为未最小化表达式';

/** One output column's derived expression. */
export class ColumnExpression {
  readonly label: string;
  readonly expression: string;
  readonly available: boolean;
  readonly minimized: boolean;
  readonly message: string;
  readonly termCount: number;
  readonly literalCount: number;

  constructor(label: string, expression: string, available: boolean,
              minimized: boolean, message: string, termCount: number,
              literalCount: number) {
    this.label = label;
    this.expression = expression;
    this.available = available;
    this.minimized = minimized;
    this.message = message;
    this.termCount = termCount;
    this.literalCount = literalCount;
  }
}

/** Result of minimising one boolean function. */
export class SopResult {
  readonly expression: string;
  readonly minimized: boolean;
  readonly message: string;
  readonly termCount: number;
  readonly literalCount: number;

  constructor(expression: string, minimized: boolean, message: string,
              termCount: number, literalCount: number) {
    this.expression = expression;
    this.minimized = minimized;
    this.message = message;
    this.termCount = termCount;
    this.literalCount = literalCount;
  }
}

class Implicant {
  readonly value: number;
  readonly mask: number;

  constructor(value: number, mask: number) {
    this.mask = mask;
    this.value = value & mask;
  }

  key(): string {
    return this.mask + ':' + this.value;
  }

  literalCount(): number {
    return BooleanExpressionMath.popcount(this.mask);
  }

  covers(minterm: number): boolean {
    return (minterm & this.mask) === this.value;
  }
}

class ImpGroup {
  readonly mask: number;
  readonly ones: number;
  readonly items: Implicant[];

  constructor(mask: number, ones: number, items: Implicant[]) {
    this.mask = mask;
    this.ones = ones;
    this.items = items;
  }
}

class QmOutcome {
  readonly primes: Implicant[];
  readonly degraded: boolean;

  constructor(primes: Implicant[], degraded: boolean) {
    this.primes = primes;
    this.degraded = degraded;
  }
}

class CoverOutcome {
  readonly selected: number[];
  readonly optimal: boolean;

  constructor(selected: number[], optimal: boolean) {
    this.selected = selected;
    this.optimal = optimal;
  }
}

class BooleanExpressionMath {
  static popcount(x: number): number {
    let count: number = 0;
    let value: number = x;
    while (value !== 0) {
      count += value & 1;
      value = value >>> 1;
    }
    return count;
  }

  static bitAt(words: number[], index: number): boolean {
    const word: number = words[index >>> 5];
    return ((word >>> (index & 31)) & 1) === 1;
  }

  static setBit(words: number[], index: number): void {
    const w: number = index >>> 5;
    words[w] = words[w] | (1 << (index & 31));
  }

  static countNewBits(oldWords: number[], newWords: number[]): number {
    let gained: number = 0;
    for (let w: number = 0; w < newWords.length; w++) {
      const added: number = newWords[w] & (~oldWords[w]);
      if (added !== 0) {
        gained += BooleanExpressionMath.popcount(added);
      }
    }
    return gained;
  }

  static orWords(a: number[], b: number[]): number[] {
    const out: number[] = new Array<number>(a.length);
    for (let i: number = 0; i < a.length; i++) {
      out[i] = a[i] | b[i];
    }
    return out;
  }
}

class ExactCoverSolver {
  private readonly uncoveredCount: number;
  private readonly wordCount: number;
  private readonly covWords: number[][];
  private readonly coverers: number[][];
  private readonly candidateLiterals: number[];
  private readonly candidatePrime: number[];
  private readonly maxCover: number;
  private readonly maxNodes: number;
  private best: number[] = [];
  private bestCount: number = 1000000000;
  private bestLiterals: number = 1000000000;
  private nodes: number = 0;
  aborted: boolean = false;

  constructor(uncoveredCount: number, wordCount: number, covWords: number[][],
              coverers: number[][], candidateLiterals: number[],
              candidatePrime: number[], maxCover: number, maxNodes: number) {
    this.uncoveredCount = uncoveredCount;
    this.wordCount = wordCount;
    this.covWords = covWords;
    this.coverers = coverers;
    this.candidateLiterals = candidateLiterals;
    this.candidatePrime = candidatePrime;
    this.maxCover = Math.max(1, maxCover);
    this.maxNodes = maxNodes;
  }

  solve(): void {
    const covered: number[] = new Array<number>(this.wordCount);
    for (let i: number = 0; i < this.wordCount; i++) {
      covered[i] = 0;
    }
    const chosen: number[] = [];
    this.search(chosen, covered, 0, 0);
  }

  private search(chosen: number[], covered: number[], coveredCount: number,
                 literalSum: number): void {
    if (this.aborted) {
      return;
    }
    this.nodes += 1;
    if (this.nodes > this.maxNodes) {
      this.aborted = true;
      return;
    }
    if (coveredCount === this.uncoveredCount) {
      if (chosen.length < this.bestCount ||
        (chosen.length === this.bestCount && literalSum < this.bestLiterals)) {
        this.bestCount = chosen.length;
        this.bestLiterals = literalSum;
        this.best = chosen.slice();
      }
      return;
    }
    if (chosen.length + 1 > this.bestCount) {
      return;
    }
    const remaining: number = this.uncoveredCount - coveredCount;
    const lowerBound: number = Math.ceil(remaining / this.maxCover);
    if (chosen.length + lowerBound > this.bestCount) {
      return;
    }

    let pick: number = -1;
    let pickOptions: number = 1000000000;
    for (let u: number = 0; u < this.uncoveredCount; u++) {
      if (BooleanExpressionMath.bitAt(covered, u)) {
        continue;
      }
      const count: number = this.coverers[u].length;
      if (count < pickOptions) {
        pickOptions = count;
        pick = u;
        if (count <= 1) {
          break;
        }
      }
    }
    if (pick < 0) {
      return;
    }

    const options: number[] = this.coverers[pick];
    for (let oi: number = 0; oi < options.length; oi++) {
      if (this.aborted) {
        return;
      }
      const candidate: number = options[oi];
      const nextCount: number = chosen.length + 1;
      if (nextCount > this.bestCount) {
        continue;
      }
      const nextCovered: number[] =
        BooleanExpressionMath.orWords(covered, this.covWords[candidate]);
      const gained: number =
        BooleanExpressionMath.countNewBits(covered, nextCovered);
      chosen.push(candidate);
      this.search(chosen, nextCovered, coveredCount + gained,
        literalSum + this.candidateLiterals[candidate]);
      chosen.pop();
    }
  }

  hasBest(): boolean {
    return this.bestCount < 1000000000;
  }

  bestCandidates(): number[] {
    return this.best.slice();
  }

  bestLiteralSum(): number {
    return this.bestLiterals;
  }
}

/** Formats one literal list for a cube; mask marks constrained input bits. */
function formatCube(inputNames: string[], inputCount: number,
                    value: number, mask: number): string {
  if (mask === 0) {
    return CONST_ONE;
  }
  const literals: string[] = [];
  for (let i: number = 0; i < inputCount; i++) {
    const pos: number = inputCount - 1 - i;
    if (((mask >> pos) & 1) === 0) {
      continue;
    }
    const name: string = formatVariable(inputNames[i]);
    if (((value >> pos) & 1) === 1) {
      literals.push(name);
    } else {
      literals.push(NOT_SYMBOL + name);
    }
  }
  return literals.join(AND_SYMBOL);
}

function isSafeVariableName(name: string): boolean {
  if (name.length === 0) {
    return false;
  }
  for (let i: number = 0; i < name.length; i++) {
    const ch: string = name.charAt(i);
    const code: number = name.charCodeAt(i);
    const isLetter: boolean =
      (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
    const isDigit: boolean = code >= 48 && code <= 57;
    const isSymbol: boolean = ch === '_' || ch === '[' || ch === ']' ||
      ch === '.' || ch === '#' || ch === '$' || ch === '\'';
    if (!isLetter && !isDigit && !isSymbol) {
      return false;
    }
  }
  return true;
}

function formatVariable(name: string): string {
  if (isSafeVariableName(name)) {
    return name;
  }
  return '(' + name + ')';
}

function canonicalSop(inputNames: string[], inputCount: number,
                      minterms: number[]): SopResult {
  const allMask: number = (1 << inputCount) - 1;
  const terms: string[] = new Array<string>(minterms.length);
  let literals: number = 0;
  for (let i: number = 0; i < minterms.length; i++) {
    terms[i] = formatCube(inputNames, inputCount, minterms[i], allMask);
    literals += inputCount;
  }
  return new SopResult(terms.join(OR_SEPARATOR), false, MSG_COMPLEXITY,
    minterms.length, literals);
}

function findPrimes(inputCount: number, minterms: number[]): QmOutcome {
  const allMask: number = (1 << inputCount) - 1;
  let current: Implicant[] = new Array<Implicant>(minterms.length);
  for (let i: number = 0; i < minterms.length; i++) {
    current[i] = new Implicant(minterms[i], allMask);
  }

  const primeMap: Map<string, Implicant> = new Map<string, Implicant>();
  const primeKeys: string[] = [];
  let operations: number = 0;

  while (current.length > 0) {
    const groupMap: Map<string, number> = new Map<string, number>();
    const groups: ImpGroup[] = [];
    for (let i: number = 0; i < current.length; i++) {
      const imp: Implicant = current[i];
      const ones: number = BooleanExpressionMath.popcount(imp.value);
      const key: string = imp.mask + ':' + ones;
      const existing: number | undefined = groupMap.get(key);
      if (existing === undefined) {
        const items: Implicant[] = [];
        items.push(imp);
        groupMap.set(key, groups.length);
        groups.push(new ImpGroup(imp.mask, ones, items));
      } else {
        groups[existing].items.push(imp);
      }
    }

    const nextMap: Map<string, Implicant> = new Map<string, Implicant>();
    const nextKeys: string[] = [];
    const combinedKeys: Set<string> = new Set<string>();
    let degraded: boolean = false;

    for (let gi: number = 0; gi < groups.length && !degraded; gi++) {
      const group: ImpGroup = groups[gi];
      const partnerKey: string = group.mask + ':' + (group.ones + 1);
      const partnerIndex: number | undefined = groupMap.get(partnerKey);
      if (partnerIndex === undefined) {
        continue;
      }
      const partner: ImpGroup = groups[partnerIndex];
      for (let ai: number = 0; ai < group.items.length && !degraded; ai++) {
        const a: Implicant = group.items[ai];
        for (let bi: number = 0; bi < partner.items.length; bi++) {
          operations += 1;
          if (operations > MAX_QM_OPERATIONS) {
            degraded = true;
            break;
          }
          const b: Implicant = partner.items[bi];
          const diff: number = (a.value ^ b.value) & a.mask;
          if (BooleanExpressionMath.popcount(diff) !== 1) {
            continue;
          }
          const newMask: number = a.mask & (~diff);
          const merged: Implicant = new Implicant(a.value & newMask, newMask);
          const key: string = merged.key();
          combinedKeys.add(a.key());
          combinedKeys.add(b.key());
          if (!nextMap.has(key)) {
            if (nextKeys.length >= MAX_QM_IMPLICANTS) {
              degraded = true;
              break;
            }
            nextMap.set(key, merged);
            nextKeys.push(key);
          }
        }
      }
    }

    if (degraded) {
      return new QmOutcome([], true);
    }

    for (let i: number = 0; i < current.length; i++) {
      const imp: Implicant = current[i];
      const key: string = imp.key();
      if (!combinedKeys.has(key) && !primeMap.has(key)) {
        if (primeKeys.length >= MAX_QM_IMPLICANTS) {
          return new QmOutcome([], true);
        }
        primeMap.set(key, imp);
        primeKeys.push(key);
      }
    }

    if (nextKeys.length === 0) {
      break;
    }
    const next: Implicant[] = new Array<Implicant>(nextKeys.length);
    for (let i: number = 0; i < nextKeys.length; i++) {
      const merged: Implicant | undefined = nextMap.get(nextKeys[i]);
      if (merged !== undefined) {
        next[i] = merged;
      }
    }
    current = next;
  }

  const primes: Implicant[] = new Array<Implicant>(primeKeys.length);
  for (let i: number = 0; i < primeKeys.length; i++) {
    const imp: Implicant | undefined = primeMap.get(primeKeys[i]);
    if (imp !== undefined) {
      primes[i] = imp;
    }
  }
  return new QmOutcome(primes, false);
}

function coverMinterms(primes: Implicant[], minterms: number[]): CoverOutcome {
  const total: number = 1 << 10;
  const selectedFlag: boolean[] = new Array<boolean>(primes.length);
  for (let i: number = 0; i < primes.length; i++) {
    selectedFlag[i] = false;
  }
  const coverersByM: number[][] = new Array<number[]>(total);
  for (let i: number = 0; i < total; i++) {
    coverersByM[i] = [];
  }
  for (let p: number = 0; p < primes.length; p++) {
    const prime: Implicant = primes[p];
    for (let mi: number = 0; mi < minterms.length; mi++) {
      const m: number = minterms[mi];
      if (prime.covers(m)) {
        coverersByM[m].push(p);
      }
    }
  }

  const essential: number[] = [];
  for (let mi: number = 0; mi < minterms.length; mi++) {
    const m: number = minterms[mi];
    const list: number[] = coverersByM[m];
    if (list.length === 1) {
      const p: number = list[0];
      if (!selectedFlag[p]) {
        selectedFlag[p] = true;
        essential.push(p);
      }
    }
  }

  const uncovered: number[] = [];
  for (let mi: number = 0; mi < minterms.length; mi++) {
    const m: number = minterms[mi];
    let covered: boolean = false;
    const list: number[] = coverersByM[m];
    for (let i: number = 0; i < list.length; i++) {
      if (selectedFlag[list[i]]) {
        covered = true;
        break;
      }
    }
    if (!covered) {
      uncovered.push(m);
    }
  }
  if (uncovered.length === 0) {
    return new CoverOutcome(essential, true);
  }

  const candidatePrime: number[] = [];
  const candidateLiterals: number[] = [];
  for (let p: number = 0; p < primes.length; p++) {
    if (selectedFlag[p]) {
      continue;
    }
    const prime: Implicant = primes[p];
    let hits: boolean = false;
    for (let u: number = 0; u < uncovered.length; u++) {
      if (prime.covers(uncovered[u])) {
        hits = true;
        break;
      }
    }
    if (hits) {
      candidatePrime.push(p);
      candidateLiterals.push(prime.literalCount());
    }
  }
  if (candidatePrime.length === 0) {
    return new CoverOutcome(essential, false);
  }

  if (candidatePrime.length > MAX_COVER_CANDIDATES) {
    const greedy: number[] = greedyCover(primes, candidatePrime, uncovered);
    return new CoverOutcome(essential.concat(greedy), false);
  }

  const uncoveredCount: number = uncovered.length;
  const wordCount: number = Math.floor((uncoveredCount + 31) / 32);
  const covWords: number[][] = new Array<number[]>(candidatePrime.length);
  const coverers: number[][] = new Array<number[]>(uncoveredCount);
  for (let u: number = 0; u < uncoveredCount; u++) {
    coverers[u] = [];
  }
  let maxCover: number = 0;
  for (let c: number = 0; c < candidatePrime.length; c++) {
    const prime: Implicant = primes[candidatePrime[c]];
    const words: number[] = new Array<number>(wordCount);
    for (let w: number = 0; w < wordCount; w++) {
      words[w] = 0;
    }
    let count: number = 0;
    for (let u: number = 0; u < uncoveredCount; u++) {
      if (prime.covers(uncovered[u])) {
        BooleanExpressionMath.setBit(words, u);
        coverers[u].push(c);
        count += 1;
      }
    }
    covWords[c] = words;
    if (count > maxCover) {
      maxCover = count;
    }
  }
  for (let u: number = 0; u < uncoveredCount; u++) {
    if (coverers[u].length === 0) {
      return new CoverOutcome(essential, false);
    }
  }

  const solver: ExactCoverSolver = new ExactCoverSolver(uncoveredCount,
    wordCount, covWords, coverers, candidateLiterals, candidatePrime,
    maxCover, MAX_COVER_NODES);
  solver.solve();

  if (solver.hasBest()) {
    const bestCandidates: number[] = solver.bestCandidates();
    const chosenPrimes: number[] = new Array<number>(bestCandidates.length);
    for (let i: number = 0; i < bestCandidates.length; i++) {
      chosenPrimes[i] = candidatePrime[bestCandidates[i]];
    }
    return new CoverOutcome(essential.concat(chosenPrimes), !solver.aborted);
  }

  const greedy: number[] = greedyCover(primes, candidatePrime, uncovered);
  return new CoverOutcome(essential.concat(greedy), false);
}

function greedyCover(primes: Implicant[], candidatePrime: number[],
                     uncovered: number[]): number[] {
  const covered: boolean[] = new Array<boolean>(uncovered.length);
  for (let i: number = 0; i < uncovered.length; i++) {
    covered[i] = false;
  }
  const selected: number[] = [];
  let remaining: number = uncovered.length;
  while (remaining > 0) {
    let bestC: number = -1;
    let bestGain: number = -1;
    let bestLiterals: number = 1000000000;
    for (let c: number = 0; c < candidatePrime.length; c++) {
      const prime: Implicant = primes[candidatePrime[c]];
      let gain: number = 0;
      for (let u: number = 0; u < uncovered.length; u++) {
        if (!covered[u] && prime.covers(uncovered[u])) {
          gain += 1;
        }
      }
      if (gain <= 0) {
        continue;
      }
      const literals: number = prime.literalCount();
      if (gain > bestGain ||
        (gain === bestGain && literals < bestLiterals)) {
        bestGain = gain;
        bestLiterals = literals;
        bestC = c;
      }
    }
    if (bestC < 0) {
      break;
    }
    const chosenPrime: Implicant = primes[candidatePrime[bestC]];
    selected.push(candidatePrime[bestC]);
    for (let u: number = 0; u < uncovered.length; u++) {
      if (!covered[u] && chosenPrime.covers(uncovered[u])) {
        covered[u] = true;
        remaining -= 1;
      }
    }
  }
  return selected;
}

/**
 * Minimises a single-output boolean function given its minterms.
 *
 * Minterm bit 0 is the last input name, matching TruthTable row order.
 * Returns an SOP string using ¬, · and +. When complexity caps are exceeded,
 * returns a valid canonical SOP with minimized = false.
 */
export function sopFromMinterms(inputNames: string[], inputCount: number,
                                minterms: number[]): SopResult {
  if (!Array.isArray(inputNames) || inputNames.length !== inputCount) {
    throw new Error('Input names count does not match input count');
  }
  if (!Number.isInteger(inputCount) || inputCount < 1 ||
    inputCount > MAX_TRUTH_TABLE_INPUTS) {
    throw new Error('BooleanExpression supports 1..' + MAX_TRUTH_TABLE_INPUTS +
      ' inputs, got ' + inputCount);
  }
  const total: number = 1 << inputCount;
  const present: boolean[] = new Array<boolean>(total);
  for (let i: number = 0; i < total; i++) {
    present[i] = false;
  }
  const clean: number[] = [];
  for (let i: number = 0; i < minterms.length; i++) {
    const m: number = minterms[i];
    if (!Number.isInteger(m) || m < 0 || m >= total) {
      throw new Error('Minterm out of range: ' + m);
    }
    if (!present[m]) {
      present[m] = true;
      clean.push(m);
    }
  }
  clean.sort((a: number, b: number): number => a - b);

  if (clean.length === 0) {
    return new SopResult(CONST_ZERO, true, '', 0, 0);
  }
  if (clean.length === total) {
    return new SopResult(CONST_ONE, true, '', 1, 0);
  }

  const qm: QmOutcome = findPrimes(inputCount, clean);
  if (qm.degraded || qm.primes.length === 0) {
    return canonicalSop(inputNames, inputCount, clean);
  }

  const cover: CoverOutcome = coverMinterms(qm.primes, clean);
  if (cover.selected.length === 0) {
    return canonicalSop(inputNames, inputCount, clean);
  }

  const chosenPrimes: Implicant[] = new Array<Implicant>(cover.selected.length);
  for (let i: number = 0; i < cover.selected.length; i++) {
    chosenPrimes[i] = qm.primes[cover.selected[i]];
  }
  chosenPrimes.sort((a: Implicant, b: Implicant): number => {
    const la: number = a.literalCount();
    const lb: number = b.literalCount();
    if (la !== lb) {
      return la - lb;
    }
    if (a.mask !== b.mask) {
      return b.mask - a.mask;
    }
    return a.value - b.value;
  });

  const terms: string[] = new Array<string>(chosenPrimes.length);
  let literalCount: number = 0;
  for (let i: number = 0; i < chosenPrimes.length; i++) {
    const prime: Implicant = chosenPrimes[i];
    terms[i] = formatCube(inputNames, inputCount, prime.value, prime.mask);
    literalCount += prime.literalCount();
  }
  const minimized: boolean = cover.optimal;
  return new SopResult(terms.join(OR_SEPARATOR), minimized,
    minimized ? '' : MSG_COMPLEXITY, chosenPrimes.length, literalCount);
}

/** Derives one expression for every output column of a truth table. */
export function deriveBooleanExpressions(table: TruthTable): ColumnExpression[] {
  if (table === null || table === undefined) {
    throw new Error('TruthTable is missing');
  }
  const inputNames: string[] = table.inputNames;
  const inputCount: number = inputNames.length;
  const outputCount: number = Math.max(0, table.columns.length - inputCount);
  const results: ColumnExpression[] = new Array<ColumnExpression>(outputCount);
  if (outputCount === 0) {
    return results;
  }
  const expectedRows: number = 1 << inputCount;

  for (let col: number = 0; col < outputCount; col++) {
    const label: string = table.columns[inputCount + col];
    results[col] = deriveColumn(table, inputNames, inputCount, expectedRows,
      col, label);
  }
  return results;
}

function deriveColumn(table: TruthTable, inputNames: string[],
                      inputCount: number, expectedRows: number,
                      columnIndex: number, label: string): ColumnExpression {
  const rows: TruthTableRow[] = table.rows;
  if (rows.length !== expectedRows) {
    return new ColumnExpression(label, '', false, false,
      '输出 "' + label + '" 的行数不完整，无法生成布尔表达式', 0, 0);
  }
  const minterms: number[] = [];
  for (let r: number = 0; r < rows.length; r++) {
    const row: TruthTableRow = rows[r];
    if (columnIndex >= row.outputs.length) {
      return new ColumnExpression(label, '', false, false,
        '输出 "' + label + '" 缺少第 ' + r + ' 行的值，无法生成布尔表达式', 0, 0);
    }
    const value: Value = row.outputs[columnIndex];
    if (value === null || value === undefined) {
      return new ColumnExpression(label, '', false, false,
        '输出 "' + label + '" 第 ' + r + ' 行无值，无法生成布尔表达式', 0, 0);
    }
    if (value.width() !== 1) {
      return new ColumnExpression(label, '', false, false,
        '输出 "' + label + '" 不是单比特确定 0/1 值，无法生成布尔表达式', 0, 0);
    }
    if (value.equals(Value.TRUE)) {
      minterms.push(r);
    } else if (value.equals(Value.FALSE)) {
      continue;
    } else {
      const token: string = value.toBinaryString();
      return new ColumnExpression(label, '', false, false,
        '输出 "' + label + '" 第 ' + r + ' 行含 X/E 非确定值 (' + token +
        ')，无法生成布尔表达式', 0, 0);
    }
  }

  try {
    const result: SopResult = sopFromMinterms(inputNames, inputCount, minterms);
    return new ColumnExpression(label, result.expression, true,
      result.minimized, result.message, result.termCount, result.literalCount);
  } catch (err) {
    const error: Error = err as Error;
    const message: string = error !== null && error !== undefined &&
      error.message !== undefined && error.message.length > 0 ?
      error.message : String(err);
    return new ColumnExpression(label, '', false, false,
      '输出 "' + label + '" 生成表达式失败：' + message, 0, 0);
  }
}
