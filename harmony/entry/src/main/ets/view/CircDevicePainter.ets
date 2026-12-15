import type { CircPoint } from '../core/CircProject';
import { DeviceGeometry, DevicePort, DeviceGeometryBox, rotatePoint } from './CircDeviceGeometry';

export interface DevicePaintOptions {
  fillColor: string;
  baseStrokeColor: string;
  mutedColor: string;
  accentColor: string;
  bgColor: string;
  labelText: string;
  valueText: string;
  showValue: boolean;
  pinOutput: boolean;
  selected: boolean;
  evolution: boolean;
  lightMode: boolean;
}

function rotationFor(facing: string): number {
  if (facing === 'west') {
    return Math.PI;
  }
  if (facing === 'north') {
    return -Math.PI / 2;
  }
  if (facing === 'south') {
    return Math.PI / 2;
  }
  return 0;
}

/** Draws device body, port stubs/labels, clock markers, value/label and selection. */
export function paintDevice(ctx: CanvasRenderer, geo: DeviceGeometry, loc: CircPoint,
  options: DevicePaintOptions): void {
  const bounds: DeviceGeometryBox = {
    x: loc.x + geo.left,
    y: loc.y + geo.top,
    w: geo.right - geo.left,
    h: geo.bottom - geo.top
  };
  if (geo.family === 'pin' || geo.family === 'probe') {
    paintPinOrProbe(ctx, geo, loc, bounds, options);
    return;
  }
  const stroke: string = options.selected ? options.accentColor : options.baseStrokeColor;

  ctx.save();
  ctx.translate(loc.x, loc.y);
  ctx.rotate(rotationFor(geo.facing));
  ctx.lineWidth = options.selected ? 3 : 2;
  ctx.strokeStyle = stroke;
  ctx.fillStyle = options.fillColor;
  const family: string = geo.family;
  if (family.indexOf('gate:') === 0) {
    paintGateBody(ctx, geo, options);
  } else if (family.indexOf('plexer:') === 0) {
    paintPlexerBody(ctx, geo, options);
  } else if (family === 'arith' || family === 'ff' || family === 'register' ||
    family === 'counter' || family === 'shiftreg' || family === 'memory' ||
    family === 'constant' || family === 'box' || family === 'wiring' ||
    family === 'pull' || family === 'io') {
    paintBox(ctx, geo.bodyMinX, geo.bodyMaxX === 0 && family !== 'constant' ? 0 : geo.bodyMaxX,
      geo.bodyMinY, geo.bodyMaxY, options.evolution ? 6 : 2, options.fillColor);
    if (family === 'arith' && geo.valueText.length > 0) {
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.font = '16px sans-serif';
      ctx.fillStyle = options.baseStrokeColor;
      ctx.fillText(geo.valueText, (geo.bodyMinX + geo.bodyMaxX) / 2,
        (geo.bodyMinY + geo.bodyMaxY) / 2 - 4);
    } else if (family === 'ff' || family === 'register' || family === 'counter' ||
      family === 'shiftreg' || family === 'memory') {
      paintMemoryGlyph(ctx, geo, options);
    }
  } else if (family === 'splitter') {
    paintSplitterBody(ctx, geo, options.fillColor);
  } else if (family === 'power') {
    ctx.beginPath();
    ctx.moveTo(0, -12);
    ctx.lineTo(8, 4);
    ctx.lineTo(-8, 4);
    ctx.closePath();
    ctx.fillStyle = options.fillColor;
    ctx.fill();
    ctx.stroke();
  } else if (family === 'ground') {
    ctx.lineWidth = 2;
    ctx.strokeStyle = options.baseStrokeColor;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(0, 8);
    ctx.moveTo(-11, 8);
    ctx.lineTo(11, 8);
    ctx.moveTo(-7, 12);
    ctx.lineTo(7, 12);
    ctx.moveTo(-3, 16);
    ctx.lineTo(3, 16);
    ctx.stroke();
  } else if (family === 'tunnel') {
    const w: number = Math.max(16, geo.shapeText.length * 7 + 10);
    ctx.beginPath();
    ctx.moveTo(-w / 2, -10);
    ctx.lineTo(w / 2, -10);
    ctx.arcTo(w / 2, 0, w / 2 - 10, 10, 10);
    ctx.lineTo(-w / 2 + 10, 10);
    ctx.arcTo(-w / 2, 0, -w / 2, -10, 10);
    ctx.closePath();
    ctx.fillStyle = options.fillColor;
    ctx.fill();
    ctx.stroke();
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = '10px sans-serif';
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fillText(geo.shapeText, 0, 0);
  } else if (family === 'clock') {
    paintBox(ctx, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
      options.evolution ? 6 : 2, options.fillColor);
    const y: number = (geo.bodyMinY + geo.bodyMaxY) / 2;
    const x0: number = geo.bodyMinX + 6;
    const x1: number = geo.bodyMaxX - 6;
    const mid: number = (x0 + x1) / 2;
    ctx.beginPath();
    ctx.moveTo(x0, y + 5);
    ctx.lineTo(mid - 3, y + 5);
    ctx.lineTo(mid - 3, y - 5);
    ctx.lineTo(mid + 3, y - 5);
    ctx.lineTo(mid + 3, y + 5);
    ctx.lineTo(x1, y + 5);
    ctx.stroke();
  } else if (family === 'led' || family === 'sevenseg' || family === 'hexdigit' ||
    family === 'switch' || family === 'buzzer' || family === 'slider') {
    paintIoBody(ctx, geo, options);
  } else if (family === 'ttl') {
    paintTtlBody(ctx, geo, options);
  } else if (family === 'fp') {
    paintFpBody(ctx, geo, options);
  } else if (family === 'soc' || family === 'hdl' || family === 'tcl' ||
    family === 'advio' || family === 'bfh') {
    paintBlockBody(ctx, geo, options);
  } else if (family === 'transistor') {
    ctx.beginPath();
    ctx.arc(0, 0, 12, 0, Math.PI * 2);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(-8, 0);
    ctx.lineTo(8, 0);
    ctx.stroke();
  } else {
    paintBox(ctx, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
      options.evolution ? 6 : 2, options.fillColor);
  }
  ctx.restore();

  // Port stubs, clock markers and small port labels.
  ctx.lineWidth = 2;
  const bodyCenter: number[] = rotatePoint((geo.bodyMinX + geo.bodyMaxX) / 2,
    (geo.bodyMinY + geo.bodyMaxY) / 2, geo.facing);
  const extended: boolean = isExtendedFamily(geo.family);
  const targetX: number = extended ? loc.x + bodyCenter[0] : loc.x;
  const targetY: number = extended ? loc.y + bodyCenter[1] : loc.y;
  for (let i: number = 0; i < geo.ports.length; i++) {
    const port: DevicePort = geo.ports[i];
    const px: number = loc.x + port.dx;
    const py: number = loc.y + port.dy;
    const vx: number = targetX - px;
    const vy: number = targetY - py;
    const len: number = Math.sqrt(vx * vx + vy * vy);
    if (len > 2) {
      const stub: number = Math.min(10, len * 0.45);
      ctx.strokeStyle = port.output ? options.accentColor : options.baseStrokeColor;
      ctx.beginPath();
      ctx.moveTo(px, py);
      ctx.lineTo(px + vx / len * stub, py + vy / len * stub);
      ctx.stroke();
    }
    if (port.clock && len > 6) {
      paintClockTriangle(ctx, px + vx / len * 8, py + vy / len * 8, vx / len, vy / len,
        options.baseStrokeColor);
    }
    if (shouldLabelPort(geo.family, port)) {
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.font = '8.5px sans-serif';
      ctx.fillStyle = options.mutedColor;
      ctx.fillText(port.label, px + vx * 0.22, py + vy * 0.22 - 2);
    }
  }

  const center: number[] = rotatePoint((geo.bodyMinX + geo.bodyMaxX) / 2,
    (geo.bodyMinY + geo.bodyMaxY) / 2, geo.facing);
  const cx: number = loc.x + center[0];
  const cy: number = loc.y + center[1];
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  if (geo.valueText.length > 0 &&
    (geo.family === 'plexer:ext' || geo.family === 'box' || geo.family === 'io')) {
    ctx.font = '9px sans-serif';
    ctx.fillStyle = options.mutedColor;
    ctx.fillText(geo.valueText, cx, cy);
  } else if (geo.valueText.length > 0 && isBlockFamily(geo.family)) {
    ctx.font = 'bold 10px sans-serif';
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fillText(geo.valueText, cx, cy + 3);
  }
  if (geo.family === 'splitter') {
    ctx.font = '8.5px sans-serif';
    ctx.fillStyle = options.mutedColor;
    for (let i: number = 0; i < geo.ports.length; i++) {
      const p: DevicePort = geo.ports[i];
      if (p.label.length > 1 && p.label.charAt(0) === 'e') {
        ctx.fillText(p.label.substring(1), loc.x + p.dx + 4, loc.y + p.dy - 3);
      }
    }
  }
  if (options.showValue && options.valueText.length > 0 && !extended) {
    ctx.font = 'bold 12px sans-serif';
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fillText(options.valueText, cx, geo.family === 'arith' ? cy + 12 : cy + 4);
  }
  if (options.labelText.length > 0) {
    ctx.font = '10px sans-serif';
    ctx.fillStyle = options.mutedColor;
    ctx.fillText(options.labelText, loc.x, bounds.y + bounds.h + 12);
  }
  if (geo.family === 'power' || geo.family === 'ground') {
    ctx.font = '9px sans-serif';
    ctx.fillStyle = options.mutedColor;
    ctx.fillText(geo.valueText, loc.x, bounds.y + bounds.h + 10);
  }
  if (options.selected) {
    ctx.strokeStyle = options.accentColor;
    ctx.lineWidth = 2;
    ctx.strokeRect(bounds.x, bounds.y, bounds.w, bounds.h);
  }
  ctx.fillStyle = options.accentColor;
  ctx.beginPath();
  ctx.arc(loc.x, loc.y, 2.5, 0, Math.PI * 2);
  ctx.fill();
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';
}

function isBlockFamily(family: string): boolean {
  return family === 'soc' || family === 'hdl' || family === 'tcl' ||
    family === 'advio' || family === 'bfh';
}

function isExtendedFamily(family: string): boolean {
  return family === 'ttl' || family === 'fp' || isBlockFamily(family);
}

function shouldLabelPort(family: string, port: DevicePort): boolean {
  if (port.label.length === 0) {
    return false;
  }
  if (family.indexOf('gate:') === 0 || family === 'splitter' || family === 'pin' ||
    family === 'probe' || family === 'power' || family === 'ground' ||
    family === 'constant' || family === 'tunnel') {
    return false;
  }
  if (family === 'ttl') {
    return port.label.length <= 6;
  }
  if (isExtendedFamily(family)) {
    return port.label.length <= 12;
  }
  return port.label.length <= 5;
}

function paintTtlBody(ctx: CanvasRenderer, geo: DeviceGeometry,
  options: DevicePaintOptions): void {
  paintBox(ctx, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
    options.evolution ? 6 : 2, options.fillColor);
  const cyRow: number = (geo.bodyMinY + geo.bodyMaxY) / 2;
  ctx.fillStyle = options.mutedColor;
  ctx.beginPath();
  ctx.arc(geo.bodyMinX, cyRow, 5, 0, Math.PI * 2);
  ctx.fill();
  ctx.strokeStyle = options.baseStrokeColor;
  ctx.lineWidth = 1;
  ctx.strokeRect(geo.bodyMinX + 7, geo.bodyMinY + 6,
    geo.bodyMaxX - geo.bodyMinX - 13, geo.bodyMaxY - geo.bodyMinY - 12);
  if (geo.valueText.length > 0) {
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = 'bold 13px sans-serif';
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fillText(geo.valueText, (geo.bodyMinX + geo.bodyMaxX) / 2, cyRow - 2);
  }
}

function paintFpBody(ctx: CanvasRenderer, geo: DeviceGeometry,
  options: DevicePaintOptions): void {
  paintBox(ctx, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
    options.evolution ? 6 : 2, options.fillColor);
  ctx.strokeStyle = options.mutedColor;
  ctx.lineWidth = 1;
  ctx.beginPath();
  ctx.moveTo(geo.bodyMinX + 4, geo.bodyMinY + 14);
  ctx.lineTo(geo.bodyMaxX - 4, geo.bodyMinY + 14);
  ctx.stroke();
  if (geo.valueText.length > 0) {
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = geo.valueText.length > 5 ? '9px sans-serif' : 'bold 15px sans-serif';
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fillText(geo.valueText, (geo.bodyMinX + geo.bodyMaxX) / 2,
      (geo.bodyMinY + geo.bodyMaxY) / 2 + 2);
  }
}

function paintBlockBody(ctx: CanvasRenderer, geo: DeviceGeometry,
  options: DevicePaintOptions): void {
  paintBox(ctx, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
    options.evolution ? 6 : 2, options.fillColor);
  const x0: number = geo.bodyMinX;
  const x1: number = geo.bodyMaxX;
  const y0: number = geo.bodyMinY;
  const y1: number = geo.bodyMaxY;
  const w: number = x1 - x0;
  const h: number = y1 - y0;
  const glyph: string = geo.valueText;
  ctx.strokeStyle = options.mutedColor;
  ctx.lineWidth = 1;
  if (geo.family === 'hdl' || geo.family === 'tcl') {
    ctx.beginPath();
    ctx.moveTo(x0 + 4, y0 + 11);
    ctx.lineTo(x1 - 4, y0 + 11);
    ctx.stroke();
    for (let i: number = 0; i < 3; i++) {
      const ly: number = y0 + 20 + i * 7;
      if (ly < y1 - 4) {
        ctx.beginPath();
        ctx.moveTo(x0 + 8, ly);
        ctx.lineTo(geo.family === 'tcl' ? Math.min(x1 - 8, x0 + 24 + i * 10) : x1 - 12 - i * 8,
          ly);
        ctx.stroke();
      }
    }
  } else if (glyph === 'PLA') {
    for (let i: number = 1; i < 4; i++) {
      ctx.beginPath();
      ctx.moveTo(x0 + w * i / 4, y0 + 6);
      ctx.lineTo(x0 + w * i / 4, y1 - 6);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(x0 + 6, y0 + h * i / 4);
      ctx.lineTo(x1 - 6, y0 + h * i / 4);
      ctx.stroke();
    }
  } else if (glyph === 'SCOPE') {
    const mid: number = (y0 + y1) / 2;
    ctx.beginPath();
    ctx.moveTo(x0 + 6, mid);
    ctx.lineTo(x0 + w * 0.22, mid);
    ctx.lineTo(x0 + w * 0.30, y0 + 8);
    ctx.lineTo(x0 + w * 0.42, y1 - 8);
    ctx.lineTo(x0 + w * 0.52, mid);
    ctx.lineTo(x0 + w * 0.66, y0 + 10);
    ctx.lineTo(x0 + w * 0.78, y1 - 10);
    ctx.lineTo(x0 + w * 0.86, mid);
    ctx.lineTo(x1 - 6, mid);
    ctx.stroke();
  } else if (glyph === 'NE555') {
    ctx.fillStyle = options.mutedColor;
    ctx.beginPath();
    ctx.arc(x0, (y0 + y1) / 2, 4, 0, Math.PI * 2);
    ctx.fill();
  } else if (glyph === 'BCD>7SEG') {
    const sx: number = x0 + w / 2;
    const sy: number = y0 + h / 2;
    const sw: number = Math.min(w * 0.35, 16);
    const sh: number = Math.min(h * 0.35, 20);
    ctx.strokeRect(sx - sw, sy - sh, sw * 2, sh * 2);
  } else if (glyph === 'BIN>BCD' || glyph === 'LED MATRIX' || glyph === 'KEYPAD') {
    ctx.fillStyle = options.mutedColor;
    for (let r: number = 0; r < 3; r++) {
      for (let c: number = 0; c < 3; c++) {
        const px: number = x0 + w * (c + 1) / 4;
        const py: number = y0 + h * (r + 1) / 4;
        ctx.beginPath();
        ctx.arc(px, py, 2, 0, Math.PI * 2);
        ctx.fill();
      }
    }
  }
  if (geo.family === 'soc') {
    ctx.beginPath();
    ctx.moveTo(x0 + 4, y0 + 13);
    ctx.lineTo(x1 - 4, y0 + 13);
    ctx.stroke();
  }
}

function paintBox(ctx: CanvasRenderer, x0: number, x1: number, y0: number, y1: number,
  radius: number, fillColor: string): void {
  const w: number = x1 - x0;
  const h: number = y1 - y0;
  ctx.beginPath();
  if (radius > 0) {
    const r: number = Math.min(radius, Math.min(w, h) / 2);
    ctx.moveTo(x0 + r, y0);
    ctx.lineTo(x1 - r, y0);
    ctx.arcTo(x1, y0, x1, y0 + r, r);
    ctx.lineTo(x1, y1 - r);
    ctx.arcTo(x1, y1, x1 - r, y1, r);
    ctx.lineTo(x0 + r, y1);
    ctx.arcTo(x0, y1, x0, y1 - r, r);
    ctx.lineTo(x0, y0 + r);
    ctx.arcTo(x0, y0, x0 + r, y0, r);
    ctx.closePath();
  } else {
    ctx.moveTo(x0, y0);
    ctx.lineTo(x1, y0);
    ctx.lineTo(x1, y1);
    ctx.lineTo(x0, y1);
    ctx.closePath();
  }
  ctx.fillStyle = fillColor;
  ctx.fill();
  ctx.stroke();
}

function paintPinOrProbe(ctx: CanvasRenderer, geo: DeviceGeometry, loc: CircPoint,
  bounds: DeviceGeometryBox, options: DevicePaintOptions): void {
  const stroke: string = options.selected ? options.accentColor
    : (geo.family === 'pin' && !options.pinOutput ? options.accentColor : options.baseStrokeColor);
  if (geo.family === 'probe') {
    ctx.fillStyle = options.fillColor;
    ctx.beginPath();
    ctx.arc(loc.x + 26, loc.y, 16, 0, Math.PI * 2);
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = stroke;
    ctx.stroke();
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = 'bold 12px sans-serif';
    ctx.fillStyle = stroke;
    ctx.fillText(options.valueText.length > 0 ? options.valueText : 'X', loc.x + 26, loc.y);
    if (options.labelText.length > 0) {
      ctx.font = '11px sans-serif';
      ctx.fillStyle = options.mutedColor;
      ctx.fillText(options.labelText, loc.x + 26, loc.y + 28);
    }
    ctx.fillStyle = stroke;
    ctx.beginPath();
    ctx.arc(loc.x, loc.y, 3, 0, Math.PI * 2);
    ctx.fill();
  } else {
    ctx.beginPath();
    ctx.moveTo(bounds.x, bounds.y);
    ctx.lineTo(bounds.x + bounds.w, bounds.y);
    ctx.lineTo(bounds.x + bounds.w, bounds.y + bounds.h);
    ctx.lineTo(bounds.x, bounds.y + bounds.h);
    ctx.closePath();
    ctx.fillStyle = options.fillColor;
    ctx.fill();
    ctx.lineWidth = options.selected ? 3 : 2;
    ctx.strokeStyle = stroke;
    ctx.stroke();
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    if (options.showValue && options.valueText.length > 0) {
      ctx.font = 'bold 15px sans-serif';
      ctx.fillStyle = stroke;
      ctx.fillText(options.valueText, bounds.x + bounds.w / 2, bounds.y + bounds.h / 2);
    }
    if (options.labelText.length > 0) {
      ctx.font = '11px sans-serif';
      ctx.fillStyle = options.mutedColor;
      ctx.fillText(options.labelText, bounds.x + bounds.w / 2, bounds.y + bounds.h + 12);
    }
    ctx.fillStyle = stroke;
    ctx.beginPath();
    ctx.arc(loc.x, loc.y, 3.5, 0, Math.PI * 2);
    ctx.fill();
  }
  if (options.selected) {
    ctx.strokeStyle = options.accentColor;
    ctx.lineWidth = 2;
    ctx.strokeRect(bounds.x, bounds.y, bounds.w, bounds.h);
  }
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';
}

function paintGateBody(ctx: CanvasRenderer, geo: DeviceGeometry, options: DevicePaintOptions): void {
  const family: string = geo.family;
  const left: number = geo.bodyMinX;
  const halfH: number = Math.max(Math.abs(geo.bodyMinY), Math.abs(geo.bodyMaxY));
  let right: number = 0;
  ctx.beginPath();
  if (family === 'gate:not' || family === 'gate:buffer' || family === 'gate:inverter') {
    const tip: number = family === 'gate:not' || family === 'gate:inverter' ? -5 : 0;
    right = tip;
    ctx.moveTo(left, -Math.min(18, halfH));
    ctx.lineTo(left, Math.min(18, halfH));
    ctx.lineTo(tip, 0);
    ctx.closePath();
  } else if (family === 'gate:and') {
    const r: number = Math.min(halfH, -left * 0.55);
    right = geo.negateOutput ? -5 : 0;
    const arcCenter: number = right - r;
    ctx.moveTo(left, -halfH);
    ctx.lineTo(arcCenter, -halfH);
    ctx.quadraticCurveTo(right, -halfH, right, 0);
    ctx.quadraticCurveTo(right, halfH, arcCenter, halfH);
    ctx.lineTo(left, halfH);
    ctx.closePath();
  } else {
    const xEnd: number = geo.negateOutput ? -5 : 0;
    right = xEnd;
    const bodyLeft: number = family === 'gate:xor' ? left + 6 : left;
    ctx.moveTo(bodyLeft, -halfH);
    ctx.quadraticCurveTo(bodyLeft + (-left) * 0.35, -halfH * 0.85,
      bodyLeft + (-left) * 0.45, -halfH * 0.35);
    ctx.quadraticCurveTo(xEnd - (-left) * 0.35, -halfH * 0.2, xEnd, 0);
    ctx.quadraticCurveTo(xEnd - (-left) * 0.35, halfH * 0.2,
      bodyLeft + (-left) * 0.45, halfH * 0.35);
    ctx.quadraticCurveTo(bodyLeft + (-left) * 0.35, halfH * 0.85, bodyLeft, halfH);
    ctx.quadraticCurveTo(bodyLeft + (-left) * 0.18, 0, bodyLeft, -halfH);
    ctx.closePath();
  }
  ctx.fillStyle = options.fillColor;
  ctx.fill();
  ctx.lineWidth = 2;
  ctx.strokeStyle = options.baseStrokeColor;
  ctx.stroke();
  if (family === 'gate:xor') {
    ctx.beginPath();
    ctx.moveTo(left, -halfH);
    ctx.quadraticCurveTo(left + (-left) * 0.2, 0, left, halfH);
    ctx.stroke();
  }
  if (geo.negateOutput) {
    ctx.beginPath();
    ctx.arc(right + 4.5, 0, 4.5, 0, Math.PI * 2);
    ctx.fillStyle = options.bgColor;
    ctx.fill();
    ctx.stroke();
  }
}

function paintPlexerBody(ctx: CanvasRenderer, geo: DeviceGeometry,
  options: DevicePaintOptions): void {
  const x0: number = geo.bodyMinX;
  const x1: number = geo.bodyMaxX === 0 ? 0 : geo.bodyMaxX;
  const top: number = geo.bodyMinY;
  const bottom: number = geo.bodyMaxY;
  ctx.beginPath();
  if (geo.family === 'plexer:decoder') {
    ctx.moveTo(x0, top);
    ctx.lineTo(x1, top);
    ctx.lineTo(x1, bottom);
    ctx.lineTo(x0, bottom);
    ctx.closePath();
  } else {
    const demux: boolean = geo.family === 'plexer:demux';
    const inset: number = (demux ? -0.2 : 0.2) * (bottom - top);
    const leftTop: number = demux ? top - inset : top;
    const leftBottom: number = demux ? bottom + inset : bottom;
    const rightTop: number = demux ? top + inset * 0.5 : top + inset;
    const rightBottom: number = demux ? bottom - inset * 0.5 : bottom - inset;
    ctx.moveTo(x0, leftTop);
    ctx.lineTo(x1, rightTop);
    ctx.lineTo(x1, rightBottom);
    ctx.lineTo(x0, leftBottom);
    ctx.closePath();
  }
  ctx.fillStyle = options.fillColor;
  ctx.fill();
  ctx.stroke();
  if (geo.valueText.length > 0) {
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = 'bold 10px sans-serif';
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fillText(geo.valueText, (x0 + x1) / 2, (top + bottom) / 2);
  }
}

function paintMemoryGlyph(ctx: CanvasRenderer, geo: DeviceGeometry,
  options: DevicePaintOptions): void {
  let glyph: string = 'RAM';
  if (geo.family === 'ff') {
    if (geo.valueText.indexOf('J-K') >= 0) {
      glyph = 'JK';
    } else if (geo.valueText.indexOf('S-R') >= 0) {
      glyph = 'SR';
    } else if (geo.valueText.indexOf('T Flip') >= 0) {
      glyph = 'T';
    } else {
      glyph = 'D';
    }
  } else if (geo.family === 'register') {
    glyph = 'REG';
  } else if (geo.family === 'counter') {
    glyph = 'CTR';
  } else if (geo.family === 'shiftreg') {
    glyph = 'SHIFT';
  } else if (geo.valueText.indexOf('ROM') >= 0) {
    glyph = 'ROM';
  } else if (geo.valueText.indexOf('Dual') >= 0) {
    glyph = 'DP-RAM';
  }
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.font = 'bold 10px sans-serif';
  ctx.fillStyle = options.mutedColor;
  ctx.fillText(glyph, 0, geo.bodyMinY + 14);
}

function paintSplitterBody(ctx: CanvasRenderer, geo: DeviceGeometry, fillColor: string): void {
  ctx.fillStyle = fillColor;
  ctx.beginPath();
  ctx.arc(0, 0, 5, 0, Math.PI * 2);
  ctx.fill();
  ctx.beginPath();
  for (let i: number = 0; i < geo.ports.length; i++) {
    const p: DevicePort = geo.ports[i];
    if (Math.sqrt(p.dx * p.dx + p.dy * p.dy) > 1) {
      ctx.moveTo(0, 0);
      ctx.lineTo(p.dx, p.dy);
    }
  }
  ctx.stroke();
}

function paintIoBody(ctx: CanvasRenderer, geo: DeviceGeometry, options: DevicePaintOptions): void {
  if (geo.family === 'led') {
    ctx.beginPath();
    ctx.arc(0, 0, 12, 0, Math.PI * 2);
    ctx.fillStyle = options.fillColor;
    ctx.fill();
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(-5, -6);
    ctx.lineTo(5, 0);
    ctx.lineTo(-5, 6);
    ctx.closePath();
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(5, -6);
    ctx.lineTo(5, 6);
    ctx.stroke();
    return;
  }
  if (geo.family === 'sevenseg' || geo.family === 'hexdigit') {
    const w: number = geo.family === 'hexdigit' ? 30 : 24;
    const h: number = 44;
    ctx.beginPath();
    ctx.moveTo(-w, -h);
    ctx.lineTo(w, -h);
    ctx.lineTo(w, h);
    ctx.lineTo(-w, h);
    ctx.closePath();
    ctx.fillStyle = options.fillColor;
    ctx.fill();
    ctx.stroke();
    if (geo.family === 'sevenseg') {
      ctx.beginPath();
      ctx.moveTo(-w * 0.55, -h * 0.72);
      ctx.lineTo(w * 0.55, -h * 0.72);
      ctx.lineTo(w * 0.8, 0);
      ctx.lineTo(w * 0.55, h * 0.72);
      ctx.lineTo(-w * 0.55, h * 0.72);
      ctx.lineTo(-w * 0.8, 0);
      ctx.closePath();
      ctx.stroke();
    } else if (options.valueText.length > 0) {
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.font = 'bold 22px sans-serif';
      ctx.fillStyle = options.baseStrokeColor;
      ctx.fillText(options.valueText, 0, 0);
    }
    return;
  }
  paintBox(ctx, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
    options.evolution ? 6 : 2, options.fillColor);
  if (geo.family === 'switch') {
    ctx.beginPath();
    ctx.moveTo(geo.bodyMinX + 8, 6);
    ctx.lineTo(geo.bodyMaxX - 8, -6);
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(geo.bodyMaxX - 8, -6, 3, 0, Math.PI * 2);
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fill();
  } else if (geo.family === 'buzzer') {
    ctx.beginPath();
    ctx.arc(0, 0, 9, -Math.PI * 0.4, Math.PI * 0.4);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(9, -7);
    ctx.lineTo(14, -11);
    ctx.moveTo(11, 0);
    ctx.lineTo(17, 0);
    ctx.moveTo(9, 7);
    ctx.lineTo(14, 11);
    ctx.stroke();
  } else if (geo.family === 'slider') {
    ctx.beginPath();
    ctx.moveTo(geo.bodyMinX + 6, 0);
    ctx.lineTo(geo.bodyMaxX - 6, 0);
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(0, 0, 5, 0, Math.PI * 2);
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fill();
  } else if (geo.valueText.length > 0) {
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = '9px sans-serif';
    ctx.fillStyle = options.baseStrokeColor;
    ctx.fillText(geo.valueText, 0, 0);
  }
}

function paintClockTriangle(ctx: CanvasRenderer, x: number, y: number, ux: number, uy: number,
  color: string): void {
  const px: number = -uy;
  const py: number = ux;
  ctx.beginPath();
  ctx.moveTo(x + ux * 5, y + uy * 5);
  ctx.lineTo(x - ux * 3 + px * 4, y - uy * 3 + py * 4);
  ctx.lineTo(x - ux * 3 - px * 4, y - uy * 3 - py * 4);
  ctx.closePath();
  ctx.lineWidth = 1.5;
  ctx.strokeStyle = color;
  ctx.stroke();
}
