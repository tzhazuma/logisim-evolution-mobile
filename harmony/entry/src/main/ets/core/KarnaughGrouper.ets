/**
 * Logisim Mobile - prime-implicant grouping for a 1-4 variable Karnaugh map.
 *
 * Cells holding 1 form the on-set, X cells act as don't-cares and may be merged
 * into groups, while 0 and E cells are never covered. Prime implicants come
 * from Quine-McCluskey; essential primes plus an exact minimum remaining cover
 * select the groups shown for the map, using the same term ordering and
 * ¬ / · / + formatting as BooleanExpression. Each selected group carries its
 * product term, its cube (mask/value) and the truth-table row indices of every
 * cell it covers so views can draw and toggle the group.
 *
 * Degenerate columns are safe: no 1 cells produce no groups and expression "0";
 * a column whose cells are all 1/X produces one full-map group with term "1".
 */

import { KarnaughMap, MAX_KARNAUGH_VARIABLES } from './KarnaughMap';

const CONST_ZERO: string = '0';
const CONST_ONE: string = '1';
const NOT_SYMBOL: string = '¬';
const AND_SYMBOL: string = '·';
const OR_SEPARATOR: string = ' + ';
const MAX_SEARCH_NODES: number = 200000;

/** One selected implicant group of the map. */
export class KarnaughGroup {
  readonly index: number;
  readonly mask: number;
  readonly value: number;
  readonly term: string;
  readonly cells: number[];
  readonly usesDontCare: boolean;

  constructor(index: number, mask: number, value: number, term: string,
              cells: number[], usesDontCare: boolean) {
    this.index = index;
    this.mask = mask;
    this.value = value;
    this.term = term;
    this.cells = cells.slice();
    this.usesDontCare = usesDontCare;
  }

  cellCount(): number {
    return this.cells.length;
  }

  /** True when truthTableIndex is one of the cells covered by this group. */
  coversCell(truthTableIndex: number): boolean {
    return (truthTableIndex & this.mask) === this.value;
  }
}

/** Complete grouping result for one output column. */
export class KarnaughGrouping {
  readonly groups: KarnaughGroup[];
  readonly expression: string;
  readonly hasDontCares: boolean;
  readonly primeImplicantCount: number;

  constructor(groups: KarnaughGroup[], expression: string,
              hasDontCares: boolean, primeImplicantCount: number) {
    this.groups = groups.slice();
    this.expression = expression;
    this.hasDontCares = hasDontCares;
    this.primeImplicantCount = primeImplicantCount;
  }

  groupCount(): number {
    return this.groups.length;
  }
}

class GroupTerm {
  readonly mask: number;
  readonly value: number;

  constructor(mask: number, value: number) {
    this.mask = mask;
    this.value = value & mask;
  }

  key(): number {
    return (this.mask << MAX_KARNAUGH_VARIABLES) | this.value;
  }

  covers(minterm: number): boolean {
    return (minterm & this.mask) === this.value;
  }

  literalCount(): number {
    let count: number = 0;
    let bits: number = this.mask;
    while (bits !== 0) {
      count += bits & 1;
      bits = bits >>> 1;
    }
    return count;
  }
}

class CoverSearch {
  private readonly coverage: number[];
  private readonly literals: number[];
  private readonly minCandidates: number[];
  private readonly mintermCount: number;
  private readonly startRemaining: number;
  private readonly picks: number[];

  bestTerms: number = 1000000000;
  bestLiterals: number = 1000000000;
  bestPicks: number[] = [];
  aborted: boolean = false;
  nodes: number = 0;

  constructor(coverage: number[], literals: number[], minCandidates: number[],
              remaining: number, mintermCount: number, candidateCount: number) {
    this.coverage = coverage;
    this.literals = literals;
    this.minCandidates = minCandidates;
    this.mintermCount = mintermCount;
    this.startRemaining = remaining;
    this.picks = new Array<number>(candidateCount);
    for (let i: number = 0; i < candidateCount; i++) {
      this.picks[i] = 0;
    }
  }

  run(order: number[]): void {
    this.search(this.startRemaining, this.picks, 0, 0, order);
  }

  private search(uncovered: number, picks: number[], depth: number,
                 literalCount: number, order: number[]): void {
    if (this.aborted) {
      return;
    }
    if (uncovered === 0) {
      if (depth < this.bestTerms ||
        (depth === this.bestTerms && literalCount < this.bestLiterals)) {
        this.bestTerms = depth;
        this.bestLiterals = literalCount;
        this.bestPicks = picks.slice(0, depth);
      }
      return;
    }
    if (depth + 1 > this.bestTerms) {
      return;
    }
    if (depth + 1 === this.bestTerms) {
      let minLiteral: number = 1000000000;
      for (let oi: number = 0; oi < order.length; oi++) {
        const c: number = order[oi];
        if ((this.coverage[c] & uncovered) !== 0) {
          minLiteral = Math.min(minLiteral, this.literals[c]);
        }
      }
      if (minLiteral === 1000000000 ||
        literalCount + minLiteral > this.bestLiterals) {
        return;
      }
    }
    this.nodes += 1;
    if (this.nodes > MAX_SEARCH_NODES) {
      this.aborted = true;
      return;
    }
    let pivot: number = -1;
    let pivotCount: number = 1000000000;
    for (let i: number = 0; i < this.mintermCount; i++) {
      if ((uncovered & (1 << i)) === 0) {
        continue;
      }
      const count: number = this.minCandidates[i];
      if (count < pivotCount) {
        pivotCount = count;
        pivot = i;
        if (count <= 1) {
          break;
        }
      }
    }
    if (pivot < 0) {
      return;
    }
    for (let oi: number = 0; oi < order.length; oi++) {
      const pick: number = order[oi];
      if ((this.coverage[pick] & (1 << pivot)) === 0) {
        continue;
      }
      picks[depth] = pick;
      this.search(uncovered & ~this.coverage[pick], picks, depth + 1,
        literalCount + this.literals[pick], order);
      if (this.aborted) {
        return;
      }
    }
  }
}

class GroupCoverOutcome {
  readonly selected: GroupTerm[];
  readonly primeCount: number;

  constructor(selected: GroupTerm[], primeCount: number) {
    this.selected = selected;
    this.primeCount = primeCount;
  }
}

export class KarnaughGrouper {
  /**
   * Computes prime-implicant groups for one output column.
   *
   * inputNames is in truth-table column order (first input is MSB); columnValues
   * holds one symbol ("0", "1", "X", "E") per row.
   */
  static group(inputNames: string[], columnValues: string[]): KarnaughGrouping {
    if (!Array.isArray(inputNames)) {
      throw new Error('inputNames 不能为空');
    }
    const n: number = inputNames.length;
    if (n < 1 || n > MAX_KARNAUGH_VARIABLES) {
      throw new Error('Karnaugh 图仅支持 1–' + MAX_KARNAUGH_VARIABLES +
        ' 个变量，当前为 ' + n + ' 个');
    }
    for (let i: number = 0; i < n; i++) {
      if (inputNames[i] === null || inputNames[i] === undefined ||
        inputNames[i].length === 0) {
        throw new Error('输入变量名不能为空');
      }
    }
    const total: number = 1 << n;
    if (!Array.isArray(columnValues) || columnValues.length !== total) {
      throw new Error('输出列长度应为 ' + total + '，实际为 ' +
        (columnValues === null || columnValues === undefined ?
          'null' : columnValues.length));
    }

    const ones: number[] = [];
    const allowed: number[] = [];
    let hasDontCares: boolean = false;
    for (let i: number = 0; i < total; i++) {
      const symbol: string = columnValues[i];
      if (symbol !== '0' && symbol !== '1' && symbol !== 'X' && symbol !== 'E') {
        throw new Error('K 图单元格只支持 0/1/X/E，实际为: ' + symbol);
      }
      if (symbol === '1') {
        ones.push(i);
        allowed.push(i);
      } else if (symbol === 'X') {
        hasDontCares = true;
        allowed.push(i);
      }
    }
    if (ones.length === 0) {
      return new KarnaughGrouping([], CONST_ZERO, hasDontCares, 0);
    }
    if (allowed.length === total) {
      const whole: KarnaughGroup = KarnaughGrouper.buildGroup(0, 0, inputNames,
        columnValues, total);
      return new KarnaughGrouping([whole], whole.term, hasDontCares, 1);
    }

    const primes: GroupTerm[] = KarnaughGrouper.primeImplicants(n, allowed);
    const covering: GroupTerm[] = [];
    for (let p: number = 0; p < primes.length; p++) {
      const prime: GroupTerm = primes[p];
      for (let mi: number = 0; mi < ones.length; mi++) {
        if (prime.covers(ones[mi])) {
          covering.push(prime);
          break;
        }
      }
    }
    const outcome: GroupCoverOutcome =
      KarnaughGrouper.selectCover(n, ones, covering);
    const selected: GroupTerm[] = outcome.selected;
    selected.sort((a: GroupTerm, b: GroupTerm): number => {
      return KarnaughGrouper.compareTerms(n, a, b);
    });

    const groups: KarnaughGroup[] = new Array<KarnaughGroup>(selected.length);
    const terms: string[] = new Array<string>(selected.length);
    for (let g: number = 0; g < selected.length; g++) {
      const term: GroupTerm = selected[g];
      const label: string = KarnaughGrouper.formatTerm(inputNames, term);
      terms[g] = label;
      const cells: number[] = [];
      let dontCare: boolean = false;
      for (let i: number = 0; i < total; i++) {
        if (!term.covers(i)) {
          continue;
        }
        cells.push(i);
        if (columnValues[i] === 'X') {
          dontCare = true;
        }
      }
      groups[g] = new KarnaughGroup(g, term.mask, term.value, label, cells, dontCare);
    }
    const expression: string = groups.length === 0 ?
      CONST_ZERO : terms.join(OR_SEPARATOR);
    return new KarnaughGrouping(groups, expression, hasDontCares, outcome.primeCount);
  }

  private static buildGroup(mask: number, value: number, inputNames: string[],
                            columnValues: string[], total: number): KarnaughGroup {
    const term: GroupTerm = new GroupTerm(mask, value);
    const cells: number[] = [];
    let dontCare: boolean = false;
    for (let i: number = 0; i < total; i++) {
      if (!term.covers(i)) {
        continue;
      }
      cells.push(i);
      if (columnValues[i] === 'X') {
        dontCare = true;
      }
    }
    return new KarnaughGroup(0, mask, value,
      KarnaughGrouper.formatTerm(inputNames, term), cells, dontCare);
  }

  private static primeImplicants(n: number, allowed: number[]): GroupTerm[] {
    const fullMask: number = (1 << n) - 1;
    const initialKeys: Set<number> = new Set<number>();
    let current: GroupTerm[] = [];
    for (let i: number = 0; i < allowed.length; i++) {
      const term: GroupTerm = new GroupTerm(fullMask, allowed[i]);
      if (!initialKeys.has(term.key())) {
        initialKeys.add(term.key());
        current.push(term);
      }
    }
    const primes: GroupTerm[] = [];
    while (current.length > 0) {
      const next: GroupTerm[] = [];
      const nextKeys: Set<number> = new Set<number>();
      const used: boolean[] = new Array<boolean>(current.length);
      for (let i: number = 0; i < current.length; i++) {
        used[i] = false;
      }
      for (let i: number = 0; i < current.length; i++) {
        const a: GroupTerm = current[i];
        for (let j: number = i + 1; j < current.length; j++) {
          const b: GroupTerm = current[j];
          if (a.mask !== b.mask) {
            continue;
          }
          const diff: number = a.value ^ b.value;
          if (diff !== 0 && (diff & (diff - 1)) === 0) {
            used[i] = true;
            used[j] = true;
            const combined: GroupTerm =
              new GroupTerm(a.mask & ~diff, a.value & ~diff);
            if (!nextKeys.has(combined.key())) {
              nextKeys.add(combined.key());
              next.push(combined);
            }
          }
        }
      }
      for (let i: number = 0; i < current.length; i++) {
        if (!used[i]) {
          primes.push(current[i]);
        }
      }
      current = next;
    }
    return primes;
  }

  private static selectCover(n: number, ones: number[],
                             primes: GroupTerm[]): GroupCoverOutcome {
    const primeCount: number = primes.length;
    const mintermCount: number = ones.length;
    const coverage: number[] = new Array<number>(primeCount);
    for (let p: number = 0; p < primeCount; p++) {
      const term: GroupTerm = primes[p];
      let bits: number = 0;
      for (let i: number = 0; i < mintermCount; i++) {
        if (term.covers(ones[i])) {
          bits |= 1 << i;
        }
      }
      coverage[p] = bits;
    }

    const essential: boolean[] = new Array<boolean>(primeCount);
    for (let p: number = 0; p < primeCount; p++) {
      essential[p] = false;
    }
    let coveredByEssential: number = 0;
    for (let i: number = 0; i < mintermCount; i++) {
      let found: number = -1;
      let count: number = 0;
      for (let p: number = 0; p < primeCount; p++) {
        if ((coverage[p] & (1 << i)) !== 0) {
          found = p;
          count += 1;
        }
      }
      if (count === 1) {
        essential[found] = true;
        coveredByEssential |= coverage[found];
      }
    }
    const selected: GroupTerm[] = [];
    for (let p: number = 0; p < primeCount; p++) {
      if (essential[p]) {
        selected.push(primes[p]);
      }
    }
    const remaining: number = ((1 << mintermCount) - 1) & ~coveredByEssential;
    if (remaining === 0) {
      return new GroupCoverOutcome(selected, primeCount);
    }

    const candidateList: number[] = [];
    for (let p: number = 0; p < primeCount; p++) {
      if (!essential[p] && (coverage[p] & remaining) !== 0) {
        candidateList.push(p);
      }
    }
    candidateList.sort((a: number, b: number): number => {
      const cmp: number =
        KarnaughGrouper.compareTerms(n, primes[a], primes[b]);
      return cmp !== 0 ? cmp : a - b;
    });
    const candidateCount: number = candidateList.length;
    const candidateTerms: GroupTerm[] = new Array<GroupTerm>(candidateCount);
    const candidateCoverage: number[] = new Array<number>(candidateCount);
    const candidateLiterals: number[] = new Array<number>(candidateCount);
    for (let i: number = 0; i < candidateCount; i++) {
      const p: number = candidateList[i];
      candidateTerms[i] = primes[p];
      candidateCoverage[i] = coverage[p];
      candidateLiterals[i] = candidateTerms[i].literalCount();
    }
    const minCandidates: number[] = new Array<number>(mintermCount);
    for (let i: number = 0; i < mintermCount; i++) {
      minCandidates[i] = 0;
      if ((remaining & (1 << i)) === 0) {
        continue;
      }
      let count: number = 0;
      for (let c: number = 0; c < candidateCount; c++) {
        if ((candidateCoverage[c] & (1 << i)) !== 0) {
          count += 1;
        }
      }
      minCandidates[i] = count;
    }
    const order: number[] = new Array<number>(candidateCount);
    for (let i: number = 0; i < candidateCount; i++) {
      order[i] = i;
    }
    for (let i: number = 1; i < candidateCount; i++) {
      const value: number = order[i];
      let j: number = i - 1;
      while (j >= 0 && candidateLiterals[order[j]] > candidateLiterals[value]) {
        order[j + 1] = order[j];
        j -= 1;
      }
      order[j + 1] = value;
    }

    const search: CoverSearch = new CoverSearch(candidateCoverage,
      candidateLiterals, minCandidates, remaining, mintermCount, candidateCount);
    search.run(order);
    let picks: number[] = search.bestPicks;
    if (search.aborted || picks.length === 0) {
      picks = KarnaughGrouper.greedyCover(candidateCoverage,
        candidateLiterals, remaining, order);
    }
    for (let i: number = 0; i < picks.length; i++) {
      selected.push(candidateTerms[picks[i]]);
    }
    return new GroupCoverOutcome(selected, primeCount);
  }

  private static greedyCover(coverage: number[], literals: number[],
                             remaining: number, order: number[]): number[] {
    const picks: number[] = [];
    let uncovered: number = remaining;
    while (uncovered !== 0) {
      let best: number = -1;
      let bestGain: number = 0;
      let bestLiterals: number = 1000000000;
      for (let oi: number = 0; oi < order.length; oi++) {
        const pick: number = order[oi];
        let intersection: number = coverage[pick] & uncovered;
        let gain: number = 0;
        while (intersection !== 0) {
          gain += intersection & 1;
          intersection = intersection >>> 1;
        }
        if (gain === 0) {
          continue;
        }
        if (gain > bestGain ||
          (gain === bestGain && literals[pick] < bestLiterals)) {
          best = pick;
          bestGain = gain;
          bestLiterals = literals[pick];
        }
      }
      if (best < 0) {
        break;
      }
      picks.push(best);
      uncovered &= ~coverage[best];
    }
    return picks;
  }

  /**
   * Canonical SOP term order: compare literals in input-column order,
   * preferring that a term has a literal at the earliest differing input and,
   * for the same input, a negated literal before a positive one.
   */
  private static compareTerms(n: number, a: GroupTerm, b: GroupTerm): number {
    for (let i: number = 0; i < n; i++) {
      const bit: number = 1 << (n - 1 - i);
      const inA: boolean = (a.mask & bit) !== 0;
      const inB: boolean = (b.mask & bit) !== 0;
      if (inA !== inB) {
        return inA ? -1 : 1;
      }
      if (inA) {
        const negA: boolean = (a.value & bit) === 0;
        const negB: boolean = (b.value & bit) === 0;
        if (negA !== negB) {
          return negA ? -1 : 1;
        }
      }
    }
    return 0;
  }

  private static formatTerm(inputNames: string[], term: GroupTerm): string {
    if (term.mask === 0) {
      return CONST_ONE;
    }
    const n: number = inputNames.length;
    const literals: string[] = [];
    for (let i: number = 0; i < n; i++) {
      const bit: number = 1 << (n - 1 - i);
      if ((term.mask & bit) === 0) {
        continue;
      }
      const name: string = KarnaughGrouper.formatVariable(inputNames[i]);
      if ((term.value & bit) !== 0) {
        literals.push(name);
      } else {
        literals.push(NOT_SYMBOL + name);
      }
    }
    return literals.length === 0 ? CONST_ONE : literals.join(AND_SYMBOL);
  }

  private static isSafeVariableName(name: string): boolean {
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

  private static formatVariable(name: string): string {
    if (KarnaughGrouper.isSafeVariableName(name)) {
      return name;
    }
    return '(' + name + ')';
  }
}
