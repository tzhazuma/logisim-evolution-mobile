/**
 * View-side helpers for canvas wire editing and marquee/multi-selection.
 * Pure geometry/formatting helpers keep CircDocumentPanel touch handling small.
 */

import type { CircCircuit, CircComponent, CircPoint, CircWire } from '../core/CircProject';
import type { WireIssue } from '../core/WireEdit';
import { WireEdit } from '../core/WireEdit';
import { EditBox, editComponentBox } from './CircEditSupport';

export interface WorldRect {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
}

export interface WireVertexHit {
  wireIndex: number;
  from: boolean;
  point: CircPoint;
}

/** Closest point on a wire segment, rounded to integer circuit coordinates. */
export function nearestPointOnWire(wire: CircWire, point: CircPoint): CircPoint {
  const vx: number = wire.to.x - wire.from.x;
  const vy: number = wire.to.y - wire.from.y;
  const lengthSq: number = vx * vx + vy * vy;
  if (lengthSq === 0) {
    const copy: CircPoint = { x: wire.from.x, y: wire.from.y };
    return copy;
  }
  let t: number = ((point.x - wire.from.x) * vx + (point.y - wire.from.y) * vy) / lengthSq;
  t = Math.max(0, Math.min(1, t));
  const result: CircPoint = {
    x: Math.round(wire.from.x + t * vx),
    y: Math.round(wire.from.y + t * vy)
  };
  return result;
}

/** Euclidean distance from a point to a wire segment. */
export function distancePointToWire(wire: CircWire, point: CircPoint): number {
  const vx: number = wire.to.x - wire.from.x;
  const vy: number = wire.to.y - wire.from.y;
  const lengthSq: number = vx * vx + vy * vy;
  if (lengthSq === 0) {
    const dx: number = point.x - wire.from.x;
    const dy: number = point.y - wire.from.y;
    return Math.sqrt(dx * dx + dy * dy);
  }
  let t: number = ((point.x - wire.from.x) * vx + (point.y - wire.from.y) * vy) / lengthSq;
  t = Math.max(0, Math.min(1, t));
  const px: number = wire.from.x + t * vx;
  const py: number = wire.from.y + t * vy;
  const dx: number = point.x - px;
  const dy: number = point.y - py;
  return Math.sqrt(dx * dx + dy * dy);
}

/** Index of the wire nearest to the point within tolerance, or -1. */
export function hitWireIndex(wires: CircWire[], point: CircPoint, tolerance: number): number {
  let bestIndex: number = -1;
  let bestDistance: number = tolerance + 1;
  for (let i: number = 0; i < wires.length; i++) {
    const wire: CircWire = wires[i];
    if (wire === null || wire === undefined || wire.from === null ||
      wire.from === undefined || wire.to === null || wire.to === undefined) {
      continue;
    }
    const distance: number = distancePointToWire(wire, point);
    if (distance <= tolerance && distance <= bestDistance) {
      bestDistance = distance;
      bestIndex = i;
    }
  }
  return bestIndex;
}

/** Finds the nearest wire endpoint within tolerance for vertex dragging. */
export function hitWireVertex(wires: CircWire[], point: CircPoint,
  tolerance: number): WireVertexHit | null {
  let best: WireVertexHit | null = null;
  let bestDistance: number = tolerance + 1;
  for (let i: number = wires.length - 1; i >= 0; i--) {
    const wire: CircWire = wires[i];
    if (wire === null || wire === undefined || wire.from === null ||
      wire.from === undefined || wire.to === null || wire.to === undefined) {
      continue;
    }
    const fromDx: number = point.x - wire.from.x;
    const fromDy: number = point.y - wire.from.y;
    const fromDist: number = Math.sqrt(fromDx * fromDx + fromDy * fromDy);
    if (fromDist <= tolerance && fromDist < bestDistance) {
      bestDistance = fromDist;
      const fromHit: WireVertexHit = {
        wireIndex: i,
        from: true,
        point: { x: wire.from.x, y: wire.from.y }
      };
      best = fromHit;
    }
    const toDx: number = point.x - wire.to.x;
    const toDy: number = point.y - wire.to.y;
    const toDist: number = Math.sqrt(toDx * toDx + toDy * toDy);
    if (toDist <= tolerance && toDist < bestDistance) {
      bestDistance = toDist;
      const toHit: WireVertexHit = {
        wireIndex: i,
        from: false,
        point: { x: wire.to.x, y: wire.to.y }
      };
      best = toHit;
    }
  }
  return best;
}

export function snapPointToGrid(point: CircPoint, grid: number): CircPoint {
  if (grid <= 0) {
    const copy: CircPoint = { x: Math.round(point.x), y: Math.round(point.y) };
    return copy;
  }
  return {
    x: Math.round(point.x / grid) * grid,
    y: Math.round(point.y / grid) * grid
  };
}

/** Grid-snapped interior split/bend point nearest to tap, or null when none. */
export function splitPointForWire(wire: CircWire, point: CircPoint, grid: number): CircPoint | null {
  const nearest: CircPoint = nearestPointOnWire(wire, point);
  const snapped: CircPoint = snapPointToGrid(nearest, grid);
  if (WireEdit.isStrictlyInside(wire, snapped)) {
    return snapped;
  }
  const plain: CircPoint = nearestPointOnWire(wire, point);
  if (WireEdit.isStrictlyInside(wire, plain)) {
    return plain;
  }
  return null;
}

/** Midpoint interior split point for a wire, rounded to integers, or null. */
export function midpointOfWire(wire: CircWire): CircPoint | null {
  if (WireEdit.isHorizontal(wire)) {
    const minX: number = Math.min(wire.from.x, wire.to.x);
    const maxX: number = Math.max(wire.from.x, wire.to.x);
    if (maxX - minX < 2) {
      return null;
    }
    const midX: number = Math.floor((minX + maxX) / 2);
    const mid: CircPoint = { x: midX, y: wire.from.y };
    return WireEdit.isStrictlyInside(wire, mid) ? mid : null;
  }
  if (WireEdit.isVertical(wire)) {
    const minY: number = Math.min(wire.from.y, wire.to.y);
    const maxY: number = Math.max(wire.from.y, wire.to.y);
    if (maxY - minY < 2) {
      return null;
    }
    const midY: number = Math.floor((minY + maxY) / 2);
    const mid: CircPoint = { x: wire.from.x, y: midY };
    return WireEdit.isStrictlyInside(wire, mid) ? mid : null;
  }
  return null;
}

export function rectFromPoints(a: CircPoint, b: CircPoint): WorldRect {
  return {
    minX: Math.min(a.x, b.x),
    minY: Math.min(a.y, b.y),
    maxX: Math.max(a.x, b.x),
    maxY: Math.max(a.y, b.y)
  };
}

/** Component indices whose edit boxes intersect the marquee rectangle. */
export function componentsInRect(circuit: CircCircuit, rect: WorldRect): number[] {
  const result: number[] = [];
  const components: CircComponent[] = circuit.components;
  for (let i: number = 0; i < components.length; i++) {
    const component: CircComponent = components[i];
    if (component === null || component === undefined || component.loc === null ||
      component.loc === undefined) {
      continue;
    }
    const box: EditBox = editComponentBox(component, component.loc);
    if (box.x <= rect.maxX && box.x + box.w >= rect.minX &&
      box.y <= rect.maxY && box.y + box.h >= rect.minY) {
      result.push(i);
    }
  }
  return result;
}

function truncateText(text: string, limit: number): string {
  if (text.length <= limit) {
    return text;
  }
  return text.substring(0, limit - 1) + '…';
}

/** Compact diagnostics status text for the edit panel. */
export function formatWireIssueSummary(issues: WireIssue[]): string {
  if (issues.length === 0) {
    return '导线诊断：无问题';
  }
  let detail: string = issues[0].message;
  if (issues.length > 1) {
    detail = detail + '；' + issues[1].message;
  }
  if (issues.length > 2) {
    detail = detail + ' …';
  }
  return '导线诊断：' + issues.length + ' 项问题 · ' + truncateText(detail, 110);
}

export function formatWireText(wire: CircWire): string {
  return WireEdit.formatPoint(wire.from) + ' → ' + WireEdit.formatPoint(wire.to);
}

/** Small dark compact action chip used in the edit action bars. */
@Component
export struct CircEditChip {
  label: string = '';
  highlighted: boolean = false;
  danger: boolean = false;
  onTap: () => void = () => {};

  build() {
    Text(this.label)
      .fontSize(11)
      .fontWeight(this.highlighted ? 700 : 400)
      .fontColor(this.highlighted ? '#0b1220' : (this.danger ? '#fca5a5' : '#cbd5e1'))
      .backgroundColor(this.highlighted ? '#38bdf8' : (this.danger ? '#2b1215' : '#16233a'))
      .borderRadius(8)
      .padding({ left: 9, right: 9, top: 6, bottom: 6 })
      .onClick(() => {
        this.onTap();
      })
  }
}
