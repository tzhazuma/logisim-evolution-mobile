/**
 * Print-friendly SVG 1.1 export for a mapped .circ circuit.
 *
 * Walks the same CircProject/CircuitMappingResult structure that the document
 * panel renders: wires, component bodies, labels, values and pin labels.
 * Output uses a white background and dark strokes so it prints cleanly and
 * stays editable in vector tools.
 */

import type { CircCircuit, CircComponent, CircPoint, CircWire } from '../core/CircProject';
import type { CircuitMappingResult, PinBinding } from '../core/CircSimulationMapper';

const PADDING: number = 24;
const BACKGROUND: string = '#ffffff';
const WIRE_COLOR: string = '#334155';
const BODY_FILL: string = '#f1f5f9';
const BODY_STROKE: string = '#334155';
const PIN_INPUT_FILL: string = '#dcfce7';
const PIN_OUTPUT_FILL: string = '#dbeafe';
const PIN_INPUT_STROKE: string = '#15803d';
const PIN_OUTPUT_STROKE: string = '#1d4ed8';
const TEXT_COLOR: string = '#0f172a';

interface Box {
  x0: number;
  y0: number;
  x1: number;
  y1: number;
}

export class SvgCircuitExporter {
  /** Returns a complete SVG 1.1 document for the circuit. */
  static export(circuit: CircCircuit, mapping: CircuitMappingResult | null = null): string {
    if (circuit === null || circuit === undefined) {
      throw new Error('circuit is null');
    }
    const bounds: Box = SvgCircuitExporter.contentBounds(circuit);
    const offsetX: number = bounds.x0 - PADDING;
    const offsetY: number = bounds.y0 - PADDING;
    const width: number = Math.max(1, Math.ceil(bounds.x1 - bounds.x0 + PADDING * 2));
    const height: number = Math.max(1, Math.ceil(bounds.y1 - bounds.y0 + PADDING * 2));

    const svg: string[] = [];
    svg.push('<?xml version="1.0" encoding="UTF-8"?>');
    svg.push('<svg xmlns="http://www.w3.org/2000/svg" version="1.1" width="' + width +
      '" height="' + height + '" viewBox="0 0 ' + width + ' ' + height + '">');
    svg.push('  <title>' + SvgCircuitExporter.escapeXml(circuit.name) + '</title>');
    svg.push('  <desc>Logisim circuit diagram exported as SVG</desc>');
    svg.push('  <rect x="0" y="0" width="' + width + '" height="' + height +
      '" fill="' + BACKGROUND + '"/>');

    svg.push('  <g id="wires" fill="none" stroke="' + WIRE_COLOR +
      '" stroke-width="2" stroke-linecap="round">');
    const wires: CircWire[] = circuit.wires;
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      svg.push('    <line x1="' + SvgCircuitExporter.num(wire.from.x - offsetX) +
        '" y1="' + SvgCircuitExporter.num(wire.from.y - offsetY) +
        '" x2="' + SvgCircuitExporter.num(wire.to.x - offsetX) +
        '" y2="' + SvgCircuitExporter.num(wire.to.y - offsetY) + '"/>');
    }
    svg.push('  </g>');

    svg.push('  <g id="components" font-family="sans-serif" text-anchor="middle">');
    const components: CircComponent[] = circuit.components;
    for (let i: number = 0; i < components.length; i++) {
      const value: string = SvgCircuitExporter.componentValue(mapping, i);
      SvgCircuitExporter.appendComponent(svg, i, components[i], value, offsetX, offsetY);
    }
    svg.push('  </g>');
    svg.push('</svg>');
    return svg.join('\n') + '\n';
  }

  private static componentValue(mapping: CircuitMappingResult | null, index: number): string {
    if (mapping === null) {
      return '';
    }
    const pin: PinBinding | null = mapping.pinAt(index);
    if (pin === null) {
      return '';
    }
    return pin.value().toBinaryString();
  }

  private static appendComponent(svg: string[], index: number, component: CircComponent,
    value: string, offsetX: number, offsetY: number): void {
    const name: string = component.name;
    const loc: CircPoint = component.loc;
    const x: number = loc.x - offsetX;
    const y: number = loc.y - offsetY;
    svg.push('    <g id="component-' + index + '">');
    svg.push('      <title>' + SvgCircuitExporter.escapeXml(name) + '</title>');

    if (name === 'Probe') {
      const cx: number = x + 26;
      const label: string = SvgCircuitExporter.attr(component, 'label', name);
      const shown: string = value.length > 0 ? value : label;
      svg.push('      <circle cx="' + SvgCircuitExporter.num(cx) + '" cy="' +
        SvgCircuitExporter.num(y) + '" r="16" fill="' + BODY_FILL + '" stroke="' +
        BODY_STROKE + '" stroke-width="2"/>');
      SvgCircuitExporter.appendText(svg, shown, cx, y + 4, 12, true, TEXT_COLOR);
      if (label.length > 0 && label !== shown) {
        SvgCircuitExporter.appendText(svg, label, cx, y + 30, 11, false, TEXT_COLOR);
      }
      svg.push('    </g>');
      return;
    }

    if (name === 'Pin') {
      const box: Box = SvgCircuitExporter.pinBoxAt(component, loc);
      const boxX: number = box.x0 - offsetX;
      const boxY: number = box.y0 - offsetY;
      const boxW: number = box.x1 - box.x0;
      const boxH: number = box.y1 - box.y0;
      const output: boolean = SvgCircuitExporter.attr(component, 'output', 'false') === 'true' ||
        SvgCircuitExporter.attr(component, 'type', 'input') === 'output';
      const fill: string = output ? PIN_OUTPUT_FILL : PIN_INPUT_FILL;
      const stroke: string = output ? PIN_OUTPUT_STROKE : PIN_INPUT_STROKE;
      svg.push('      <rect x="' + SvgCircuitExporter.num(boxX) + '" y="' +
        SvgCircuitExporter.num(boxY) + '" width="' + SvgCircuitExporter.num(boxW) +
        '" height="' + SvgCircuitExporter.num(boxH) +
        '" rx="5" ry="5" fill="' + fill + '" stroke="' + stroke + '" stroke-width="2"/>');
      const label: string = SvgCircuitExporter.attr(component, 'label', 'Pin');
      const shown: string = value.length > 0 ? label + '=' + value : label;
      const centerX: number = boxX + boxW / 2;
      const centerY: number = boxY + boxH / 2;
      SvgCircuitExporter.appendText(svg, shown, centerX, centerY + 4, 12, true, TEXT_COLOR);
      SvgCircuitExporter.appendText(svg, output ? 'out' : 'in', centerX,
        boxY + boxH + 11, 9, false, stroke);
      svg.push('      <circle cx="' + SvgCircuitExporter.num(x) + '" cy="' +
        SvgCircuitExporter.num(y) + '" r="3" fill="' + TEXT_COLOR + '"/>');
      svg.push('    </g>');
      return;
    }

    const size: number = SvgCircuitExporter.componentSize(component);
    const halfH: number = Math.max(20, size * 0.6);
    const boxX: number = x - size;
    const boxY: number = y - halfH;
    svg.push('      <rect x="' + SvgCircuitExporter.num(boxX) + '" y="' +
      SvgCircuitExporter.num(boxY) + '" width="' + SvgCircuitExporter.num(size) +
      '" height="' + SvgCircuitExporter.num(halfH * 2) +
      '" rx="5" ry="5" fill="' + BODY_FILL + '" stroke="' + BODY_STROKE +
      '" stroke-width="2"/>');
    const label: string = SvgCircuitExporter.attr(component, 'label',
      name.replace(' Gate', ''));
    const shown: string = value.length > 0 ? label + '=' + value : label;
    SvgCircuitExporter.appendText(svg, shown, x - size / 2, y + 4, 10, true, TEXT_COLOR);
    SvgCircuitExporter.appendText(svg, name, x - size, y + halfH + 13, 10, false, TEXT_COLOR);
    svg.push('      <circle cx="' + SvgCircuitExporter.num(x) + '" cy="' +
      SvgCircuitExporter.num(y) + '" r="3" fill="' + TEXT_COLOR + '"/>');
    svg.push('    </g>');
  }

  private static appendText(svg: string[], text: string, x: number, y: number,
    fontSize: number, bold: boolean, color: string): void {
    if (text.length === 0) {
      return;
    }
    let entry: string = '      <text x="' + SvgCircuitExporter.num(x) + '" y="' +
      SvgCircuitExporter.num(y) + '" font-size="' + SvgCircuitExporter.num(fontSize) +
      '" fill="' + color + '"';
    if (bold) {
      entry += ' font-weight="bold"';
    }
    entry += '>' + SvgCircuitExporter.escapeXml(text) + '</text>';
    svg.push(entry);
  }

  private static contentBounds(circuit: CircCircuit): Box {
    let minX: number = Number.MAX_VALUE;
    let minY: number = Number.MAX_VALUE;
    let maxX: number = -Number.MAX_VALUE;
    let maxY: number = -Number.MAX_VALUE;
    const components: CircComponent[] = circuit.components;
    for (let i: number = 0; i < components.length; i++) {
      const box: Box = SvgCircuitExporter.componentBox(components[i]);
      minX = Math.min(minX, box.x0);
      minY = Math.min(minY, box.y0);
      maxX = Math.max(maxX, box.x1);
      maxY = Math.max(maxY, box.y1);
    }
    const wires: CircWire[] = circuit.wires;
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      minX = Math.min(minX, wire.from.x, wire.to.x);
      maxX = Math.max(maxX, wire.from.x, wire.to.x);
      minY = Math.min(minY, wire.from.y, wire.to.y);
      maxY = Math.max(maxY, wire.from.y, wire.to.y);
    }
    if (minX > maxX || minY > maxY) {
      return { x0: 0, y0: 0, x1: 100, y1: 60 };
    }
    return { x0: minX, y0: minY, x1: maxX, y1: maxY };
  }

  private static componentBox(component: CircComponent): Box {
    const loc: CircPoint = component.loc;
    if (component.name === 'Pin') {
      return SvgCircuitExporter.pinBoxAt(component, loc);
    }
    if (component.name === 'Probe') {
      return { x0: loc.x + 6, y0: loc.y - 20, x1: loc.x + 50, y1: loc.y + 34 };
    }
    const size: number = SvgCircuitExporter.componentSize(component);
    const halfH: number = Math.max(20, size * 0.6);
    return {
      x0: loc.x - size - 8,
      y0: loc.y - halfH - 8,
      x1: loc.x + size,
      y1: loc.y + halfH + 30
    };
  }

  private static pinBoxAt(component: CircComponent, loc: CircPoint): Box {
    const facing: string = SvgCircuitExporter.attr(component, 'facing', 'east');
    if (facing === 'west') {
      return { x0: loc.x, y0: loc.y - 20, x1: loc.x + 44, y1: loc.y + 20 };
    }
    if (facing === 'north') {
      return { x0: loc.x - 20, y0: loc.y, x1: loc.x + 20, y1: loc.y + 44 };
    }
    if (facing === 'south') {
      return { x0: loc.x - 20, y0: loc.y - 44, x1: loc.x + 20, y1: loc.y };
    }
    return { x0: loc.x - 44, y0: loc.y - 20, x1: loc.x, y1: loc.y + 20 };
  }

  private static componentSize(component: CircComponent): number {
    const parsed: number = Number(SvgCircuitExporter.attr(component, 'size', '50'));
    return Number.isFinite(parsed) && parsed > 0 ? parsed : 50;
  }

  private static attr(component: CircComponent, name: string, fallback: string): string {
    const value: string | undefined = component.attributes[name];
    return value === undefined ? fallback : value;
  }

  private static num(value: number): string {
    if (Math.abs(value) < 0.005) {
      return '0';
    }
    let text: string = value.toFixed(2);
    if (text.indexOf('.') >= 0) {
      let end: number = text.length;
      while (end > 0 && text.charAt(end - 1) === '0') {
        end--;
      }
      if (end > 0 && text.charAt(end - 1) === '.') {
        end--;
      }
      text = text.substring(0, end);
    }
    return text === '-0' ? '0' : text;
  }

  private static escapeXml(text: string): string {
    let out: string = '';
    for (let i: number = 0; i < text.length; i++) {
      const c: string = text.charAt(i);
      if (c === '&') {
        out += '&amp;';
      } else if (c === '<') {
        out += '&lt;';
      } else if (c === '>') {
        out += '&gt;';
      } else if (c === '"') {
        out += '&quot;';
      } else if (c === '\'') {
        out += '&apos;';
      } else {
        out += c;
      }
    }
    return out;
  }
}
