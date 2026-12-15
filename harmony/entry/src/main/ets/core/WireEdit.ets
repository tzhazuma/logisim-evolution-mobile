/**
 * Geometry, validation and diagnostics helpers for orthogonal wire segments.
 * Mirrors the Java WireEdit helper with identical validation and diagnostic
 * semantics.
 */

import type {
  CircCircuit,
  CircComponent,
  CircExtraAttribute,
  CircPoint,
  CircPreservedElement,
  CircWire
} from './CircProject';

export enum WireIssueKind {
  INVALID_WIRE = 'INVALID_WIRE',
  ZERO_LENGTH_WIRE = 'ZERO_LENGTH_WIRE',
  NON_ORTHOGONAL_WIRE = 'NON_ORTHOGONAL_WIRE',
  DUPLICATE_WIRE = 'DUPLICATE_WIRE',
  OVERLAPPING_WIRES = 'OVERLAPPING_WIRES',
  NET_CONFLICT = 'NET_CONFLICT'
}

export interface WireIssue {
  kind: WireIssueKind;
  firstWire: number;
  secondWire: number;
  message: string;
}

interface WireTerminal {
  kind: number;
  componentIndex: number;
  x: number;
  y: number;
  descriptor: string;
  label: string;
  tunnelLabel: string;
  width: number;
}

interface WireGroup {
  terminals: WireTerminal[];
  minWire: number;
}

const TERMINAL_CONSTANT: number = 0;
const TERMINAL_TUNNEL: number = 1;

class WireEditDsu {
  private readonly parent: number[];
  private readonly rank: number[];

  constructor(size: number) {
    this.parent = new Array<number>(size);
    this.rank = new Array<number>(size);
    for (let i: number = 0; i < size; i++) {
      this.parent[i] = i;
      this.rank[i] = 0;
    }
  }

  find(value: number): number {
    let root: number = value;
    while (this.parent[root] !== root) {
      root = this.parent[root];
    }
    let current: number = value;
    while (this.parent[current] !== current) {
      const next: number = this.parent[current];
      this.parent[current] = root;
      current = next;
    }
    return root;
  }

  union(a: number, b: number): void {
    const ra: number = this.find(a);
    const rb: number = this.find(b);
    if (ra === rb) {
      return;
    }
    if (this.rank[ra] < this.rank[rb]) {
      this.parent[ra] = rb;
    } else if (this.rank[ra] > this.rank[rb]) {
      this.parent[rb] = ra;
    } else {
      this.parent[rb] = ra;
      this.rank[ra] = this.rank[ra] + 1;
    }
  }
}

export class WireEdit {
  static requireValidPoint(point: CircPoint | null | undefined, label: string): void {
    if (point === null || point === undefined) {
      throw new Error(label + ' must not be null');
    }
    if (!Number.isSafeInteger(point.x) || !Number.isSafeInteger(point.y)) {
      throw new Error(label + ' coordinates must be finite integers: ' +
        WireEdit.formatPoint(point));
    }
  }

  /** Validates an orthogonal, non-zero length wire segment. */
  static validateSegment(from: CircPoint, to: CircPoint): void {
    WireEdit.requireValidPoint(from, 'from');
    WireEdit.requireValidPoint(to, 'to');
    if (!WireEdit.isOrthogonal(from, to)) {
      throw new Error('wire must be orthogonal: ' +
        WireEdit.formatPoint(from) + ' -> ' + WireEdit.formatPoint(to));
    }
    if (WireEdit.isZeroLength(from, to)) {
      throw new Error('wire must have non-zero length: ' + WireEdit.formatPoint(from));
    }
  }

  static pointEquals(a: CircPoint | null | undefined, b: CircPoint | null | undefined): boolean {
    return a !== null && a !== undefined && b !== null && b !== undefined &&
      a.x === b.x && a.y === b.y;
  }

  static isOrthogonal(from: CircPoint | null | undefined,
    to: CircPoint | null | undefined): boolean {
    return from !== null && from !== undefined && to !== null && to !== undefined &&
      (from.x === to.x || from.y === to.y);
  }

  static isZeroLength(from: CircPoint | null | undefined,
    to: CircPoint | null | undefined): boolean {
    return from !== null && from !== undefined && to !== null && to !== undefined &&
      from.x === to.x && from.y === to.y;
  }

  static isHorizontal(wire: CircWire): boolean {
    return wire.from.y === wire.to.y;
  }

  static isVertical(wire: CircWire): boolean {
    return wire.from.x === wire.to.x;
  }

  static containsPoint(wire: CircWire | null | undefined,
    point: CircPoint | null | undefined): boolean {
    if (wire === null || wire === undefined || point === null || point === undefined) {
      return false;
    }
    if (wire.from === null || wire.from === undefined || wire.to === null ||
      wire.to === undefined) {
      return false;
    }
    if (WireEdit.isHorizontal(wire)) {
      if (point.y !== wire.from.y) {
        return false;
      }
      const min: number = Math.min(wire.from.x, wire.to.x);
      const max: number = Math.max(wire.from.x, wire.to.x);
      return point.x >= min && point.x <= max;
    }
    if (WireEdit.isVertical(wire)) {
      if (point.x !== wire.from.x) {
        return false;
      }
      const min: number = Math.min(wire.from.y, wire.to.y);
      const max: number = Math.max(wire.from.y, wire.to.y);
      return point.y >= min && point.y <= max;
    }
    return false;
  }

  /** True when point lies on the wire and differs from both endpoints. */
  static isStrictlyInside(wire: CircWire | null | undefined,
    point: CircPoint | null | undefined): boolean {
    if (wire === null || wire === undefined || point === null || point === undefined) {
      return false;
    }
    if (!WireEdit.isOrthogonal(wire.from, wire.to) ||
      WireEdit.isZeroLength(wire.from, wire.to)) {
      return false;
    }
    return WireEdit.containsPoint(wire, point) &&
      !WireEdit.pointEquals(point, wire.from) &&
      !WireEdit.pointEquals(point, wire.to);
  }

  /** Length of the positive collinear overlap between two segments, or 0. */
  static collinearOverlapLength(a: CircWire | null | undefined,
    b: CircWire | null | undefined): number {
    if (a === null || a === undefined || b === null || b === undefined) {
      return 0;
    }
    if (WireEdit.isHorizontal(a) && WireEdit.isHorizontal(b)) {
      if (a.from.y !== b.from.y) {
        return 0;
      }
      const a0: number = Math.min(a.from.x, a.to.x);
      const a1: number = Math.max(a.from.x, a.to.x);
      const b0: number = Math.min(b.from.x, b.to.x);
      const b1: number = Math.max(b.from.x, b.to.x);
      return Math.max(0, Math.min(a1, b1) - Math.max(a0, b0));
    }
    if (WireEdit.isVertical(a) && WireEdit.isVertical(b)) {
      if (a.from.x !== b.from.x) {
        return 0;
      }
      const a0: number = Math.min(a.from.y, a.to.y);
      const a1: number = Math.max(a.from.y, a.to.y);
      const b0: number = Math.min(b.from.y, b.to.y);
      const b1: number = Math.max(b.from.y, b.to.y);
      return Math.max(0, Math.min(a1, b1) - Math.max(a0, b0));
    }
    return 0;
  }

  static isDuplicate(a: CircWire | null | undefined,
    b: CircWire | null | undefined): boolean {
    if (a === null || a === undefined || b === null || b === undefined) {
      return false;
    }
    return (WireEdit.pointEquals(a.from, b.from) && WireEdit.pointEquals(a.to, b.to)) ||
      (WireEdit.pointEquals(a.from, b.to) && WireEdit.pointEquals(a.to, b.from));
  }

  static isOverlap(a: CircWire | null | undefined, b: CircWire | null | undefined): boolean {
    return WireEdit.collinearOverlapLength(a, b) > 0 && !WireEdit.isDuplicate(a, b);
  }

  static areConnected(a: CircWire | null | undefined,
    b: CircWire | null | undefined): boolean {
    if (a === null || a === undefined || b === null || b === undefined) {
      return false;
    }
    if (WireEdit.collinearOverlapLength(a, b) > 0) {
      return true;
    }
    return WireEdit.containsPoint(a, b.from) || WireEdit.containsPoint(a, b.to) ||
      WireEdit.containsPoint(b, a.from) || WireEdit.containsPoint(b, a.to);
  }

  static hasExtraMetadata(wire: CircWire | null | undefined): boolean {
    if (wire === null || wire === undefined) {
      return false;
    }
    const attrs: CircExtraAttribute[] | undefined = wire.extraAttributes;
    const preserved: CircPreservedElement[] | undefined = wire.preservedElements;
    return (attrs !== undefined && attrs.length > 0) ||
      (preserved !== undefined && preserved.length > 0);
  }

  static createWire(from: CircPoint, to: CircPoint): CircWire {
    WireEdit.validateSegment(from, to);
    const wire: CircWire = {
      from: WireEdit.clonePoint(from),
      to: WireEdit.clonePoint(to)
    };
    return wire;
  }

  static copyWireWithEndpoints(wire: CircWire, from: CircPoint, to: CircPoint): CircWire {
    if (wire === null || wire === undefined) {
      throw new Error('wire must not be null');
    }
    WireEdit.validateSegment(from, to);
    const out: CircWire = {
      from: WireEdit.clonePoint(from),
      to: WireEdit.clonePoint(to)
    };
    if (wire.extraAttributes !== undefined) {
      const attrs: CircExtraAttribute[] = [];
      for (let i: number = 0; i < wire.extraAttributes.length; i++) {
        const source: CircExtraAttribute = wire.extraAttributes[i];
        const copy: CircExtraAttribute = { name: source.name, value: source.value };
        attrs.push(copy);
      }
      out.extraAttributes = attrs;
    }
    if (wire.preservedElements !== undefined) {
      const preserved: CircPreservedElement[] = [];
      for (let i: number = 0; i < wire.preservedElements.length; i++) {
        const source: CircPreservedElement = wire.preservedElements[i];
        const copy: CircPreservedElement = { name: source.name, raw: source.raw };
        preserved.push(copy);
      }
      out.preservedElements = preserved;
    }
    return out;
  }

  /**
   * Merges two untouched collinear segments touching at exactly one endpoint.
   * Returns null for overlapping, metadata-bearing or non-collinear segments.
   * The merged segment is canonical: smaller coordinate to larger coordinate.
   */
  static mergeCollinear(first: CircWire | null | undefined,
    second: CircWire | null | undefined): CircWire | null {
    if (first === null || first === undefined || second === null || second === undefined ||
      WireEdit.hasExtraMetadata(first) || WireEdit.hasExtraMetadata(second)) {
      return null;
    }
    if (WireEdit.isZeroLength(first.from, first.to) ||
      WireEdit.isZeroLength(second.from, second.to) ||
      !WireEdit.isOrthogonal(first.from, first.to) ||
      !WireEdit.isOrthogonal(second.from, second.to)) {
      return null;
    }
    if (WireEdit.isHorizontal(first) && WireEdit.isHorizontal(second)) {
      if (first.from.y !== second.from.y) {
        return null;
      }
      const y: number = first.from.y;
      const a0: number = Math.min(first.from.x, first.to.x);
      const a1: number = Math.max(first.from.x, first.to.x);
      const b0: number = Math.min(second.from.x, second.to.x);
      const b1: number = Math.max(second.from.x, second.to.x);
      if (a1 !== b0 && b1 !== a0) {
        return null;
      }
      const merged: CircWire = {
        from: { x: Math.min(a0, b0), y: y },
        to: { x: Math.max(a1, b1), y: y }
      };
      return merged;
    }
    if (WireEdit.isVertical(first) && WireEdit.isVertical(second)) {
      if (first.from.x !== second.from.x) {
        return null;
      }
      const x: number = first.from.x;
      const a0: number = Math.min(first.from.y, first.to.y);
      const a1: number = Math.max(first.from.y, first.to.y);
      const b0: number = Math.min(second.from.y, second.to.y);
      const b1: number = Math.max(second.from.y, second.to.y);
      if (a1 !== b0 && b1 !== a0) {
        return null;
      }
      const merged: CircWire = {
        from: { x: x, y: Math.min(a0, b0) },
        to: { x: x, y: Math.max(a1, b1) }
      };
      return merged;
    }
    return null;
  }

  static formatPoint(point: CircPoint): string {
    return '(' + point.x + ',' + point.y + ')';
  }

  static diagnoseWires(circuit: CircCircuit): WireIssue[] {
    if (circuit === null || circuit === undefined) {
      throw new Error('circuit must not be null');
    }
    const wires: CircWire[] = circuit.wires;
    const issues: WireIssue[] = [];
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      if (wire === null || wire === undefined || wire.from === null ||
        wire.from === undefined || wire.to === null || wire.to === undefined) {
        issues.push({
          kind: WireIssueKind.INVALID_WIRE,
          firstWire: i,
          secondWire: -1,
          message: 'wire ' + i + ' is missing'
        });
        continue;
      }
      if (!Number.isSafeInteger(wire.from.x) || !Number.isSafeInteger(wire.from.y) ||
        !Number.isSafeInteger(wire.to.x) || !Number.isSafeInteger(wire.to.y)) {
        issues.push({
          kind: WireIssueKind.INVALID_WIRE,
          firstWire: i,
          secondWire: -1,
          message: 'wire ' + i + ' has non-integer coordinates'
        });
        continue;
      }
      if (WireEdit.isZeroLength(wire.from, wire.to)) {
        issues.push({
          kind: WireIssueKind.ZERO_LENGTH_WIRE,
          firstWire: i,
          secondWire: -1,
          message: 'wire ' + i + ' has zero length at ' + WireEdit.formatPoint(wire.from)
        });
      } else if (!WireEdit.isOrthogonal(wire.from, wire.to)) {
        issues.push({
          kind: WireIssueKind.NON_ORTHOGONAL_WIRE,
          firstWire: i,
          secondWire: -1,
          message: 'wire ' + i + ' is not orthogonal: ' +
            WireEdit.formatPoint(wire.from) + ' -> ' + WireEdit.formatPoint(wire.to)
        });
      }
    }
    for (let i: number = 0; i < wires.length; i++) {
      const a: CircWire = wires[i];
      if (!WireEdit.isValidSegment(a)) {
        continue;
      }
      for (let j: number = i + 1; j < wires.length; j++) {
        const b: CircWire = wires[j];
        if (!WireEdit.isValidSegment(b)) {
          continue;
        }
        if (WireEdit.isDuplicate(a, b)) {
          issues.push({
            kind: WireIssueKind.DUPLICATE_WIRE,
            firstWire: i,
            secondWire: j,
            message: 'wires ' + i + ' and ' + j + ' are duplicates: ' +
              WireEdit.formatPoint(a.from) + ' -> ' + WireEdit.formatPoint(a.to)
          });
        } else if (WireEdit.collinearOverlapLength(a, b) > 0) {
          issues.push({
            kind: WireIssueKind.OVERLAPPING_WIRES,
            firstWire: i,
            secondWire: j,
            message: 'wires ' + i + ' and ' + j + ' overlap: ' +
              WireEdit.formatPoint(a.from) + ' -> ' + WireEdit.formatPoint(a.to) +
              ' and ' + WireEdit.formatPoint(b.from) + ' -> ' + WireEdit.formatPoint(b.to)
          });
        }
      }
    }
    const netIssues: WireIssue[] = WireEdit.diagnoseNetConflicts(circuit);
    for (let i: number = 0; i < netIssues.length; i++) {
      issues.push(netIssues[i]);
    }
    return issues;
  }

  private static isValidSegment(wire: CircWire | null | undefined): boolean {
    if (wire === null || wire === undefined || wire.from === null ||
      wire.from === undefined || wire.to === null || wire.to === undefined) {
      return false;
    }
    if (!Number.isSafeInteger(wire.from.x) || !Number.isSafeInteger(wire.from.y) ||
      !Number.isSafeInteger(wire.to.x) || !Number.isSafeInteger(wire.to.y)) {
      return false;
    }
    return !WireEdit.isZeroLength(wire.from, wire.to) &&
      WireEdit.isOrthogonal(wire.from, wire.to);
  }

  private static clonePoint(point: CircPoint): CircPoint {
    const copy: CircPoint = { x: point.x, y: point.y };
    return copy;
  }

  private static diagnoseNetConflicts(circuit: CircCircuit): WireIssue[] {
    const wires: CircWire[] = circuit.wires;
    const terminals: WireTerminal[] = WireEdit.collectTerminals(circuit);
    const issues: WireIssue[] = [];
    if (terminals.length === 0) {
      return issues;
    }
    const wireCount: number = wires.length;
    const dsu: WireEditDsu = new WireEditDsu(wireCount + terminals.length);
    for (let i: number = 0; i < wireCount; i++) {
      const a: CircWire = wires[i];
      if (a === null || a === undefined) {
        continue;
      }
      for (let j: number = i + 1; j < wireCount; j++) {
        const b: CircWire = wires[j];
        if (b !== null && b !== undefined && WireEdit.areConnected(a, b)) {
          dsu.union(i, j);
        }
      }
    }
    for (let t: number = 0; t < terminals.length; t++) {
      const terminal: WireTerminal = terminals[t];
      const point: CircPoint = { x: terminal.x, y: terminal.y };
      for (let w: number = 0; w < wireCount; w++) {
        const wire: CircWire = wires[w];
        if (wire !== null && wire !== undefined && WireEdit.containsPoint(wire, point)) {
          dsu.union(w, wireCount + t);
        }
      }
    }
    for (let a: number = 0; a < terminals.length; a++) {
      const first: WireTerminal = terminals[a];
      for (let b: number = a + 1; b < terminals.length; b++) {
        const second: WireTerminal = terminals[b];
        if (first.x === second.x && first.y === second.y) {
          dsu.union(wireCount + a, wireCount + b);
        }
        if (first.kind === TERMINAL_TUNNEL && second.kind === TERMINAL_TUNNEL &&
          first.tunnelLabel === second.tunnelLabel) {
          dsu.union(wireCount + a, wireCount + b);
        }
      }
    }

    const groups: Map<number, WireGroup> = new Map<number, WireGroup>();
    const rootOrder: number[] = [];
    for (let w: number = 0; w < wireCount; w++) {
      const root: number = dsu.find(w);
      let group: WireGroup | undefined = groups.get(root);
      if (group === undefined) {
        group = { terminals: [], minWire: w };
        groups.set(root, group);
        rootOrder.push(root);
      }
      if (w < group.minWire) {
        group.minWire = w;
      }
    }
    for (let t: number = 0; t < terminals.length; t++) {
      const root: number = dsu.find(wireCount + t);
      let group: WireGroup | undefined = groups.get(root);
      if (group === undefined) {
        group = { terminals: [], minWire: Number.MAX_SAFE_INTEGER };
        groups.set(root, group);
        rootOrder.push(root);
      }
      group.terminals.push(terminals[t]);
    }

    for (let gi: number = 0; gi < rootOrder.length; gi++) {
      const group: WireGroup | undefined = groups.get(rootOrder[gi]);
      if (group === undefined || group.terminals.length === 0) {
        continue;
      }
      const firstWire: number = group.minWire === Number.MAX_SAFE_INTEGER ?
        -1 : group.minWire;
      const constantLabels: Map<string, string> = new Map<string, string>();
      const tunnelWidths: Map<string, number> = new Map<string, number>();
      const tunnelLabels: string[] = [];
      for (let ti: number = 0; ti < group.terminals.length; ti++) {
        const terminal: WireTerminal = group.terminals[ti];
        if (terminal.kind === TERMINAL_CONSTANT) {
          if (!constantLabels.has(terminal.descriptor)) {
            constantLabels.set(terminal.descriptor, terminal.label);
          }
        } else if (terminal.kind === TERMINAL_TUNNEL) {
          const oldWidth: number | undefined = tunnelWidths.get(terminal.tunnelLabel);
          if (oldWidth === undefined) {
            tunnelWidths.set(terminal.tunnelLabel, terminal.width);
            tunnelLabels.push(terminal.tunnelLabel);
          } else if (oldWidth !== terminal.width) {
            const message: string = 'net conflict: tunnel label \'' +
              terminal.tunnelLabel + '\' has conflicting widths ' +
              Math.min(oldWidth, terminal.width) + ' and ' +
              Math.max(oldWidth, terminal.width);
            issues.push({
              kind: WireIssueKind.NET_CONFLICT,
              firstWire: firstWire,
              secondWire: -1,
              message: message
            });
            tunnelWidths.set(terminal.tunnelLabel, Math.max(oldWidth, terminal.width));
          }
        }
      }
      if (constantLabels.size > 1) {
        const labels: string[] = [];
        constantLabels.forEach((value: string) => {
          labels.push(value);
        });
        labels.sort();
        issues.push({
          kind: WireIssueKind.NET_CONFLICT,
          firstWire: firstWire,
          secondWire: -1,
          message: 'net conflict: conflicting constant drivers: ' + labels.join(', ')
        });
      }
      if (tunnelLabels.length > 1) {
        tunnelLabels.sort();
        const quoted: string[] = [];
        for (let i: number = 0; i < tunnelLabels.length; i++) {
          quoted.push('\'' + tunnelLabels[i] + '\'');
        }
        issues.push({
          kind: WireIssueKind.NET_CONFLICT,
          firstWire: firstWire,
          secondWire: -1,
          message: 'net conflict: electrical short between tunnel labels: ' +
            quoted.join(', ')
        });
      }
    }
    return issues;
  }

  private static collectTerminals(circuit: CircCircuit): WireTerminal[] {
    const result: WireTerminal[] = [];
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      if (component === null || component === undefined) {
        continue;
      }
      const name: string = component.name;
      if (name !== 'Power' && name !== 'Ground' && name !== 'Constant' &&
        name !== 'Tunnel') {
        continue;
      }
      if (component.loc === null || component.loc === undefined ||
        !Number.isSafeInteger(component.loc.x) ||
        !Number.isSafeInteger(component.loc.y)) {
        continue;
      }
      const x: number = component.loc.x;
      const y: number = component.loc.y;
      if (name === 'Power' || name === 'Ground' || name === 'Constant') {
        const width: number = WireEdit.parseWidth(component.attributes['width']);
        let descriptor: string = '';
        let label: string = '';
        if (name === 'Power') {
          descriptor = width + ':' + WireEdit.allOnes(width);
          label = 'Power(width=' + width + ')';
        } else if (name === 'Ground') {
          descriptor = width + ':' + WireEdit.allZeros(width);
          label = 'Ground(width=' + width + ')';
        } else {
          const raw: string | undefined = component.attributes['value'];
          const bits: string | null = WireEdit.constantBits(raw, width);
          if (bits === null) {
            const normalized: string = raw === undefined ? '' :
              raw.trim().toLowerCase();
            descriptor = width + ':raw:' + normalized;
            label = 'Constant(value=' + normalized + ',width=' + width + ')';
          } else {
            descriptor = width + ':' + bits;
            const text: string = raw === undefined ? 'all-ones' : raw.trim();
            label = 'Constant(value=' + text + ',width=' + width + ')';
          }
        }
        const terminal: WireTerminal = {
          kind: TERMINAL_CONSTANT,
          componentIndex: i,
          x: x,
          y: y,
          descriptor: descriptor,
          label: label,
          tunnelLabel: '',
          width: width
        };
        result.push(terminal);
      } else {
        const raw: string | undefined = component.attributes['label'];
        const label: string = raw === undefined ? '' : raw.trim();
        if (label.length === 0) {
          continue;
        }
        const width: number = WireEdit.parseWidth(component.attributes['width']);
        const terminal: WireTerminal = {
          kind: TERMINAL_TUNNEL,
          componentIndex: i,
          x: x,
          y: y,
          descriptor: '',
          label: '',
          tunnelLabel: label,
          width: width
        };
        result.push(terminal);
      }
    }
    return result;
  }

  private static parseWidth(raw: string | undefined): number {
    if (raw === undefined || raw === null) {
      return 1;
    }
    const text: string = raw.trim();
    if (!/^\d+$/.test(text)) {
      return 1;
    }
    const value: number = Number(text);
    return Number.isSafeInteger(value) && value >= 1 && value <= 64 ? value : 1;
  }

  private static allZeros(width: number): string {
    let text: string = '';
    for (let i: number = 0; i < width; i++) {
      text += '0';
    }
    return text;
  }

  private static allOnes(width: number): string {
    let text: string = '';
    for (let i: number = 0; i < width; i++) {
      text += '1';
    }
    return text;
  }

  /** Returns MSB-to-LSB bit text, or null when the value text is invalid. */
  private static constantBits(raw: string | undefined, width: number): string | null {
    if (raw === undefined || raw === null || raw.trim().length === 0) {
      return WireEdit.allOnes(width);
    }
    let text: string = raw.trim();
    let negative: boolean = false;
    if (text.startsWith('+') || text.startsWith('-')) {
      negative = text.startsWith('-');
      text = text.substring(1);
    }
    let radix: number = 10;
    const lower: string = text.toLowerCase();
    if (lower.startsWith('0x')) {
      radix = 16;
      text = text.substring(2);
    } else if (lower.startsWith('0b')) {
      radix = 2;
      text = text.substring(2);
    } else if (lower.startsWith('0o')) {
      radix = 8;
      text = text.substring(2);
    } else if (text.length > 1 && text.startsWith('0')) {
      radix = 8;
      text = text.substring(1);
    }
    if (text.length === 0) {
      return null;
    }
    const bits: boolean[] = new Array<boolean>(width);
    for (let i: number = 0; i < width; i++) {
      bits[i] = false;
    }
    for (let i: number = 0; i < text.length; i++) {
      const digit: number = WireEdit.digitValue(text.charAt(i));
      if (digit < 0 || digit >= radix) {
        return null;
      }
      let carry: number = digit;
      for (let b: number = 0; b < width; b++) {
        const value: number = (bits[b] ? 1 : 0) * radix + carry;
        bits[b] = value % 2 === 1;
        carry = Math.floor(value / 2);
      }
    }
    if (negative) {
      for (let b: number = 0; b < width; b++) {
        bits[b] = !bits[b];
      }
      let carry: number = 1;
      for (let b: number = 0; b < width && carry !== 0; b++) {
        const value: number = (bits[b] ? 1 : 0) + carry;
        bits[b] = value % 2 === 1;
        carry = Math.floor(value / 2);
      }
    }
    let result: string = '';
    for (let b: number = width - 1; b >= 0; b--) {
      result += bits[b] ? '1' : '0';
    }
    return result;
  }

  private static digitValue(char: string): number {
    const code: number = char.charCodeAt(0);
    if (code >= 48 && code <= 57) {
      return code - 48;
    }
    if (code >= 97 && code <= 102) {
      return code - 97 + 10;
    }
    if (code >= 65 && code <= 70) {
      return code - 65 + 10;
    }
    return -1;
  }
}
