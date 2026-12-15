import type { CircComponent, CircPoint } from '../core/CircProject';
import { createMemoryComponent } from '../core/MemoryComponents';
import type { MemoryDefinition, MemoryPortDefinition } from '../core/MemoryComponents';
import { createIoComponent } from '../core/IoComponents';
import type { IoDefinition, IoPortDefinition } from '../core/IoComponents';
import { createWiringStateComponent } from '../core/WiringStateComponents';
import type { WiringDefinition, WiringPortDefinition } from '../core/WiringStateComponents';
import { createArithmeticComponent } from '../core/ArithmeticComponents';
import type { ArithmeticDefinition, ArithmeticOptions, ArithmeticPortDefinition } from '../core/ArithmeticComponents';
import { createPlexerComponent } from '../core/PlexerComponents';
import type {
  Definition as PlexerDefinition,
  PlexerConfig,
  PlexerPort
} from '../core/PlexerComponents';
import {
  createTtlCombinational
} from '../core/TtlCombinationalComponents';
import type {
  TtlCombinationalDefinition,
  TtlPortDefinition
} from '../core/TtlCombinationalComponents';
import {
  createTtlSequential
} from '../core/TtlSequentialComponents';
import type {
  TtlSequentialDefinition,
  TtlSequentialPortDefinition
} from '../core/TtlSequentialComponents';
import {
  createFloatingPointComponent
} from '../core/FloatingPointComponents';
import type {
  FPDefinition,
  FPPortDefinition
} from '../core/FloatingPointComponents';
import {
  createSocComponent
} from '../core/SocComponents';
import type {
  SocComponentDefinition,
  SocPortDefinition
} from '../core/SocComponents';
import {
  createHdlTclComponent
} from '../core/HdlTclComponents';
import type {
  HdlTclDefinition,
  HdlTclPortDefinition
} from '../core/HdlTclComponents';
import {
  createAdvancedIoComponent
} from '../core/AdvancedIoComponents';
import type {
  AdvancedIoDefinition,
  AdvancedIoPortDefinition
} from '../core/AdvancedIoComponents';

/** One port anchor offset relative to the component origin. */
export class DevicePort {
  readonly dx: number;
  readonly dy: number;
  readonly width: number;
  readonly output: boolean;
  readonly clock: boolean;
  readonly label: string;

  constructor(dx: number, dy: number, width: number, output: boolean, clock: boolean,
    label: string) {
    this.dx = dx;
    this.dy = dy;
    this.width = width;
    this.output = output;
    this.clock = clock;
    this.label = label;
  }
}

/** Device body/port geometry in circuit coordinates relative to the component origin. */
export class DeviceGeometry {
  readonly family: string;
  readonly facing: string;
  readonly bodyMinX: number;
  readonly bodyMaxX: number;
  readonly bodyMinY: number;
  readonly bodyMaxY: number;
  readonly left: number;
  readonly top: number;
  readonly right: number;
  readonly bottom: number;
  readonly ports: DevicePort[];
  readonly shapeText: string;
  readonly valueText: string;
  readonly inputs: number;
  readonly size: number;
  readonly negateOutput: boolean;
  readonly outputPin: boolean;

  constructor(family: string, facing: string, bodyMinX: number, bodyMaxX: number,
    bodyMinY: number, bodyMaxY: number, ports: DevicePort[], shapeText: string,
    valueText: string, inputs: number, size: number, negateOutput: boolean,
    outputPin: boolean) {
    this.family = family;
    this.facing = facing;
    this.bodyMinX = bodyMinX;
    this.bodyMaxX = bodyMaxX;
    this.bodyMinY = bodyMinY;
    this.bodyMaxY = bodyMaxY;
    this.ports = ports.slice();
    this.shapeText = shapeText;
    this.valueText = valueText;
    this.inputs = inputs;
    this.size = size;
    this.negateOutput = negateOutput;
    this.outputPin = outputPin;
    let l: number = Number.MAX_VALUE;
    let t: number = Number.MAX_VALUE;
    let r: number = -Number.MAX_VALUE;
    let b: number = -Number.MAX_VALUE;
    const corners: number[][] = [
      [bodyMinX, bodyMinY], [bodyMaxX, bodyMinY],
      [bodyMaxX, bodyMaxY], [bodyMinX, bodyMaxY]
    ];
    for (let i: number = 0; i < corners.length; i++) {
      const p: number[] = rotatePoint(corners[i][0], corners[i][1], facing);
      l = Math.min(l, p[0]);
      r = Math.max(r, p[0]);
      t = Math.min(t, p[1]);
      b = Math.max(b, p[1]);
    }
    for (let i: number = 0; i < this.ports.length; i++) {
      const port: DevicePort = this.ports[i];
      l = Math.min(l, port.dx);
      r = Math.max(r, port.dx);
      t = Math.min(t, port.dy);
      b = Math.max(b, port.dy);
    }
    this.left = l;
    this.top = t;
    this.right = r;
    this.bottom = b;
  }
}

const CACHE_LIMIT: number = 512;
const GEOMETRY_CACHE: Map<string, DeviceGeometry> = new Map<string, DeviceGeometry>();

function rawAttr(attributes: Record<string, string>, name: string): string | undefined {
  const direct: string | undefined = attributes[name];
  if (direct !== undefined) {
    return direct;
  }
  const lower: string = name.toLowerCase();
  const keys: string[] = Object.keys(attributes);
  for (let i: number = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lower) {
      return attributes[keys[i]];
    }
  }
  return undefined;
}

function attr(attributes: Record<string, string>, name: string, fallback: string): string {
  const value: string | undefined = rawAttr(attributes, name);
  return value === undefined ? fallback : value;
}

function alnumLower(raw: string): string {
  let out: string = '';
  const lower: string = raw.toLowerCase();
  for (let i: number = 0; i < lower.length; i++) {
    const c: string = lower.charAt(i);
    if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
      out += c;
    }
  }
  return out;
}

function intAttr(attributes: Record<string, string>, name: string, fallback: number): number {
  const raw: string | undefined = rawAttr(attributes, name);
  if (raw === undefined) {
    return fallback;
  }
  const parsed: number = Number(raw.trim());
  return Number.isFinite(parsed) ? Math.trunc(parsed) : fallback;
}

function boolAttr(attributes: Record<string, string>, name: string, fallback: boolean): boolean {
  const raw: string | undefined = rawAttr(attributes, name);
  if (raw === undefined) {
    return fallback;
  }
  const v: string = raw.trim().toLowerCase();
  if (v === 'true' || v === '1' || v === 'yes') {
    return true;
  }
  if (v === 'false' || v === '0' || v === 'no') {
    return false;
  }
  return fallback;
}

function normalizeFacing(raw: string): string {
  const v: string = raw.trim().toLowerCase();
  if (v === 'west' || v === 'north' || v === 'south') {
    return v;
  }
  return 'east';
}

function parseSize(raw: string | undefined, fallback: number, narrow: number,
  wide: number): number {
  if (raw === undefined) {
    return fallback;
  }
  const v: string = raw.trim().toLowerCase();
  if (v === 'narrow') {
    return narrow;
  }
  if (v === 'wide') {
    return wide;
  }
  if (v === 'normal') {
    return fallback;
  }
  const n: number = Number(v);
  return Number.isFinite(n) && n > 0 ? Math.trunc(n) : fallback;
}

function attrsKey(attributes: Record<string, string>): string {
  const keys: string[] = Object.keys(attributes);
  let out: string = '';
  for (let i: number = 0; i < keys.length; i++) {
    const k: string = keys[i];
    if (k === 'contents' || k === 'table') {
      continue;
    }
    out += k + '=' + attributes[k] + ';';
  }
  return out;
}

export function rotatePoint(x: number, y: number, facing: string): number[] {
  if (facing === 'west') {
    return [-x, -y];
  }
  if (facing === 'north') {
    return [y, -x];
  }
  if (facing === 'south') {
    return [-y, x];
  }
  return [x, y];
}

export function deviceFacing(component: CircComponent, fallback: string = 'east'): string {
  return normalizeFacing(attr(component.attributes, 'facing', fallback));
}

export function computeDeviceGeometry(component: CircComponent, facingOverride: string,
  outputPinOverride: boolean): DeviceGeometry {
  const override: string = facingOverride.length > 0 ? normalizeFacing(facingOverride) : '';
  const key: string = component.name + '\u0001' + override + '\u0001' + outputPinOverride +
    '\u0001' + attrsKey(component.attributes);
  const cached: DeviceGeometry | undefined = GEOMETRY_CACHE.get(key);
  if (cached !== undefined) {
    return cached;
  }
  const geo: DeviceGeometry = buildGeometry(component.name, component.attributes, override,
    outputPinOverride);
  if (GEOMETRY_CACHE.size >= CACHE_LIMIT) {
    GEOMETRY_CACHE.clear();
  }
  GEOMETRY_CACHE.set(key, geo);
  return geo;
}

/** Device bounds in world coordinates for hit-testing/selection boxes. */
export function computeDeviceEditBox(component: CircComponent, loc: CircPoint, facingOverride: string,
  outputPinOverride: boolean): DeviceGeometryBox {
  const geo: DeviceGeometry = computeDeviceGeometry(component, facingOverride, outputPinOverride);
  return {
    x: loc.x + geo.left,
    y: loc.y + geo.top,
    w: geo.right - geo.left,
    h: geo.bottom - geo.top
  };
}

export interface DeviceGeometryBox {
  x: number;
  y: number;
  w: number;
  h: number;
}

function simple(family: string, facing: string, minX: number, maxX: number, minY: number,
  maxY: number, ports: DevicePort[], shapeText: string, valueText: string,
  inputs: number = 0, size: number = 0, negateOutput: boolean = false): DeviceGeometry {
  return new DeviceGeometry(family, facing, minX, maxX, minY, maxY, ports, shapeText,
    valueText, inputs, size, negateOutput, false);
}

function translateOffset(facing: string, dist: number): number[] {
  if (facing === 'west') {
    return [-dist, 0];
  }
  if (facing === 'north') {
    return [0, -dist];
  }
  if (facing === 'south') {
    return [0, dist];
  }
  return [dist, 0];
}

function translateXY(facing: string, x: number, y: number, dist: number, right: number): number[] {
  if (facing === 'west') {
    return [x - dist, y - right];
  }
  if (facing === 'north') {
    return [x + right, y - dist];
  }
  if (facing === 'south') {
    return [x - right, y + dist];
  }
  return [x + dist, y + right];
}

function reverseFacing(facing: string): string {
  if (facing === 'west') {
    return 'east';
  }
  if (facing === 'north') {
    return 'south';
  }
  if (facing === 'south') {
    return 'north';
  }
  return 'west';
}

function buildGeometry(name: string, attrs: Record<string, string>, overrideFacing: string,
  outputPinOverride: boolean): DeviceGeometry {
  const key: string = alnumLower(name);
  const facing: string = overrideFacing.length > 0 ? overrideFacing
    : normalizeFacing(attr(attrs, 'facing', 'east'));
  if (key === 'pin') {
    return buildPin(facing, attrs, outputPinOverride);
  }
  if (key === 'probe') {
    return simple('probe', 'east', 10, 42, -16, 16,
      [new DevicePort(0, 0, intAttr(attrs, 'width', 1), false, false, '')],
      attr(attrs, 'label', ''), attr(attrs, 'label', ''));
  }
  if (key === 'notgate') {
    return buildNot(facing, attrs);
  }
  if (key === 'buffer') {
    return buildBuffer(facing, attrs, false);
  }
  if (key === 'controlledbuffer') {
    return buildBuffer(facing, attrs, true);
  }
  if (key === 'controlledinverter') {
    return buildControlledInverter(facing, attrs);
  }
  if (key === 'andgate') {
    return buildGate('gate:and', facing, attrs, 0, false);
  }
  if (key === 'nandgate') {
    return buildGate('gate:and', facing, attrs, 0, true);
  }
  if (key === 'orgate') {
    return buildGate('gate:or', facing, attrs, 0, false);
  }
  if (key === 'norgate') {
    return buildGate('gate:or', facing, attrs, 0, true);
  }
  if (key === 'xorgate') {
    return buildGate('gate:xor', facing, attrs, 10, false);
  }
  if (key === 'xnorgate') {
    return buildGate('gate:xor', facing, attrs, 20, true);
  }
  if (key === 'oddparity') {
    return buildGate('gate:xor', facing, attrs, 10, false);
  }
  if (key === 'evenparity') {
    return buildGate('gate:xor', facing, attrs, 20, true);
  }
  if (key === 'multiplexer') {
    return buildMux(facing, attrs, false);
  }
  if (key === 'demultiplexer') {
    return buildMux(facing, attrs, true);
  }
  if (key === 'decoder') {
    return buildDecoder(facing, attrs);
  }
  if (key === 'priorityencoder' || key === 'bitselector') {
    return buildExtendedPlexer(name, facing, attrs);
  }
  if (key === 'adder' || key === 'subtractor') {
    return buildAdder(facing, attrs, key === 'subtractor');
  }
  if (key === 'multiplier' || key === 'divider' || key === 'negator' ||
    key === 'exponentiator' || key === 'squareroot' || key === 'absolute' ||
    key === 'comparator' || key === 'minimumandmaximum' || key === 'shifter' ||
    key === 'bitadder' || key === 'bitfinder') {
    return buildArithmetic(name, attrs);
  }
  if (key === 'dflipflop' || key === 'tflipflop' || key === 'jkflipflop' ||
    key === 'srflipflop' || key === 'register' || key === 'counter' ||
    key === 'shiftregister' || key === 'randomgenerator' || key === 'ram' ||
    key === 'rom' || key === 'dualportram') {
    return buildMemory(name, attrs);
  }
  if (key === 'splitter') {
    return buildSplitter(facing, attrs);
  }
  if (key === 'power') {
    return simple('power', facing, -10, 10, -14, 10,
      [new DevicePort(0, 0, 1, true, false, '')], '', '1');
  }
  if (key === 'ground') {
    return simple('ground', facing, -12, 12, 0, 20,
      [new DevicePort(0, 0, 1, false, false, '')], '', '0');
  }
  if (key === 'constant') {
    const width: number = intAttr(attrs, 'width', 1);
    return simple('constant', facing, -30, 0, -15, 15,
      [new DevicePort(0, 0, width, true, false, '')], attr(attrs, 'label', ''),
      attr(attrs, 'value', '0x0'), 0, width);
  }
  if (key === 'tunnel') {
    const label: string = attr(attrs, 'label', 'T');
    return simple('tunnel', facing, -8, 8, -8, 8,
      [new DevicePort(0, 0, 1, false, false, '')], label, label);
  }
  if (key === 'clock' || key === 'por' || key === 'poweronreset' || key === 'transistor' ||
    key === 'transmissiongate' || key === 'donotconnect' || key === 'noconnect' ||
    key === 'donotconnectcomponent') {
    return buildWiringState(name, facing, attrs);
  }
  if (key === 'pullresistor') {
    return simple('pull', facing, -10, 10, -10, 10,
      [new DevicePort(0, 0, 1, false, false, '')], '', attr(attrs, 'label', ''));
  }
  if (key === 'bitextender') {
    return buildBitExtender(facing, attrs);
  }
  if (key === 'led' || key === 'ledbar' || key === 'rgbled' || key === 'twopinled' ||
    key === '2pinled' || key === 'button' || key === 'dipswitch' || key === 'joystick' ||
    key === 'keyboard' || key === '7segmentdisplay' || key === 'sevensegment' ||
    key === 'sevensegmentdisplay' || key === 'hexdigitdisplay' || key === 'hexdigit' ||
    key === 'switch' || key === 'buzzer' || key === 'slider' || key === 'twowayswitch') {
    return buildIo(name, attrs);
  }
  const extended: DeviceGeometry | null = buildExtended(name, key, facing, attrs);
  return extended !== null ? extended : buildFallback(facing, attrs);
}

function buildPin(facing: string, attrs: Record<string, string>,
  outputPinOverride: boolean): DeviceGeometry {
  let minX: number = -44;
  let maxX: number = 0;
  let minY: number = -20;
  let maxY: number = 20;
  if (facing === 'west') {
    minX = 0;
    maxX = 44;
  } else if (facing === 'north') {
    minX = -20;
    maxX = 20;
    minY = 0;
    maxY = 44;
  } else if (facing === 'south') {
    minX = -20;
    maxX = 20;
    minY = -44;
    maxY = 0;
  }
  const output: boolean = outputPinOverride || boolAttr(attrs, 'output', false) ||
    attr(attrs, 'type', 'input').toLowerCase() === 'output';
  const label: string = attr(attrs, 'label', '');
  return new DeviceGeometry('pin', facing, minX, maxX, minY, maxY,
    [new DevicePort(0, 0, intAttr(attrs, 'width', 1), output, false, '')],
    label, label, 0, 0, false, output);
}

function gateInputOffset(facing: string, inputs: number, size: number, axisLength: number,
  index: number, negated: boolean): number[] {
  let skipStart: number;
  let skipDist: number;
  let skipLowerEven: number;
  if (inputs <= 3) {
    if (size < 40) {
      skipStart = -5;
      skipDist = 10;
      skipLowerEven = 10;
    } else if (size < 60 || inputs <= 2) {
      skipStart = -10;
      skipDist = 20;
      skipLowerEven = 20;
    } else {
      skipStart = -15;
      skipDist = 30;
      skipLowerEven = 30;
    }
  } else if (inputs === 4 && size >= 60) {
    skipStart = -5;
    skipDist = 20;
    skipLowerEven = 0;
  } else {
    skipStart = -5;
    skipDist = 10;
    skipLowerEven = 10;
  }
  let dy: number;
  if ((inputs & 1) === 1) {
    dy = skipStart * (inputs - 1) + skipDist * index;
  } else {
    dy = skipStart * inputs + skipDist * index;
    if (index >= inputs / 2) {
      dy += skipLowerEven;
    }
    if (inputs === 4 && size >= 60) {
      dy -= 10;
    }
  }
  const dx: number = axisLength + (negated ? 10 : 0);
  if (facing === 'north') {
    return [dy, dx];
  }
  if (facing === 'south') {
    return [dy, -dx];
  }
  if (facing === 'west') {
    return [dx, dy];
  }
  return [-dx, dy];
}

function buildNot(facing: string, attrs: Record<string, string>): DeviceGeometry {
  const size: number = parseSize(attrs['size'], 30, 20, 30);
  const dx: number = size === 20 ? 20 : 30;
  const inPos: number[] = translateOffset(facing, dx);
  const width: number = intAttr(attrs, 'width', 1);
  const halfH: number = Math.max(16, size * 0.55);
  return new DeviceGeometry('gate:not', facing, -size, 0, -halfH, halfH,
    [new DevicePort(0, 0, width, true, false, 'out'),
      new DevicePort(inPos[0], inPos[1], width, false, false, 'in')],
    attr(attrs, 'label', ''), '', 1, size, true, false);
}

function buildBuffer(facing: string, attrs: Record<string, string>,
  controlled: boolean): DeviceGeometry {
  const width: number = intAttr(attrs, 'width', 1);
  const inPos: number[] = translateOffset(facing, -20);
  const ports: DevicePort[] = [
    new DevicePort(0, 0, width, true, false, 'out'),
    new DevicePort(inPos[0], inPos[1], width, false, false, 'in')
  ];
  if (controlled) {
    const left: boolean = attr(attrs, 'control', 'right').trim().toLowerCase() === 'left';
    const ctrl: number[] = translateXY(reverseFacing(facing), 0, 0, 10, left ? 10 : -10);
    ports.push(new DevicePort(ctrl[0], ctrl[1], 1, false, false, 'ctrl'));
  }
  return new DeviceGeometry(controlled ? 'gate:controlledbuffer' : 'gate:buffer', facing,
    -20, 0, -18, 18, ports, attr(attrs, 'label', ''), '', 1, 20, false, false);
}

function buildControlledInverter(facing: string, attrs: Record<string, string>): DeviceGeometry {
  const size: number = parseSize(attrs['size'], 30, 20, 30);
  const d: number = size === 20 ? 0 : 10;
  const width: number = intAttr(attrs, 'width', 1);
  const left: boolean = attr(attrs, 'control', 'right').trim().toLowerCase() === 'left';
  const reverse: string = reverseFacing(facing);
  const inPos: number[] = translateXY(reverse, 0, 0, 20 + d, 0);
  const ctrl: number[] = translateXY(reverse, 0, 0, 10 + d, left ? 10 : -10);
  return new DeviceGeometry('gate:inverter', facing, -size, 0, -18, 18,
    [new DevicePort(0, 0, width, true, false, 'out'),
      new DevicePort(inPos[0], inPos[1], width, false, false, 'in'),
      new DevicePort(ctrl[0], ctrl[1], 1, false, false, 'ctrl')],
    attr(attrs, 'label', ''), '', 1, size, true, false);
}

function buildGate(family: string, facing: string, attrs: Record<string, string>,
  bonus: number, negateOutput: boolean): DeviceGeometry {
  const inputs: number = Math.max(2, Math.min(64, intAttr(attrs, 'inputs', 2)));
  const size: number = parseSize(attrs['size'], 50, 30, 70);
  const negateWidth: number = negateOutput ? 10 : 0;
  const axisLength: number = size + bonus + negateWidth;
  const width: number = intAttr(attrs, 'width', 1);
  const ports: DevicePort[] = [new DevicePort(0, 0, width, true, false, 'out')];
  let maxAbsY: number = size / 2;
  for (let i: number = 0; i < inputs; i++) {
    const neg: boolean = boolAttr(attrs, 'negate' + String(i), false);
    const off: number[] = gateInputOffset(facing, inputs, size, axisLength, i, neg);
    ports.push(new DevicePort(off[0], off[1], width, false, false, 'in' + String(i)));
    maxAbsY = Math.max(maxAbsY, Math.abs(off[1]));
  }
  const halfH: number = Math.max(size / 2, maxAbsY - 4);
  const symbol: string = negateOutput ? (family === 'gate:xor' ? 'XNOR' : family === 'gate:and' ?
    'NAND' : 'NOR') : (family === 'gate:xor' ? 'XOR' : family === 'gate:and' ? 'AND' : 'OR');
  return new DeviceGeometry(family, facing, -axisLength, 0, -halfH, halfH, ports,
    attr(attrs, 'label', ''), symbol, inputs, size, negateOutput, false);
}

function buildMux(facing: string, attrs: Record<string, string>, demux: boolean): DeviceGeometry {
  const dataWidth: number = intAttr(attrs, 'width', 1);
  const selectBits: number = Math.max(1, intAttr(attrs, 'select', 1));
  const count: number = 1 << selectBits;
  const selloc: string = attr(attrs, 'selloc', 'bl').trim().toLowerCase();
  const bottomLeft: boolean = selloc === 'bl' || selloc === 'bottomleft';
  const wide: boolean = parseSize(attrs['size'], 40, 20, 40) >= 40;
  const enable: boolean = boolAttr(attrs, 'enable', false);
  const selMult: number = bottomLeft ? 1 : -1;
  const ports: DevicePort[] = [];
  let bodyW: number = 30;
  let bodyH: number = 40;
  const sel: number[] = [0, 0];
  if (!demux) {
    const inputs: number = count;
    if (inputs === 2) {
      const w: number = wide ? 30 : 20;
      const s: number = wide ? 20 : 10;
      if (facing === 'west') {
        ports.push(new DevicePort(w, -10, dataWidth, false, false, 'in0'));
        ports.push(new DevicePort(w, 10, dataWidth, false, false, 'in1'));
        sel[0] = s;
        sel[1] = selMult * 20;
      } else if (facing === 'north') {
        ports.push(new DevicePort(-10, w, dataWidth, false, false, 'in0'));
        ports.push(new DevicePort(10, w, dataWidth, false, false, 'in1'));
        sel[0] = selMult * -20;
        sel[1] = s;
      } else if (facing === 'south') {
        ports.push(new DevicePort(-10, -w, dataWidth, false, false, 'in0'));
        ports.push(new DevicePort(10, -w, dataWidth, false, false, 'in1'));
        sel[0] = selMult * -20;
        sel[1] = -s;
      } else {
        ports.push(new DevicePort(-w, -10, dataWidth, false, false, 'in0'));
        ports.push(new DevicePort(-w, 10, dataWidth, false, false, 'in1'));
        sel[0] = -s;
        sel[1] = selMult * 20;
      }
    } else {
      const w: number = wide ? 40 : 20;
      const s: number = wide ? 20 : 10;
      let dx: number = -(inputs / 2) * 10;
      let ddx: number = 10;
      let dy: number = -(inputs / 2) * 10;
      let ddy: number = 10;
      if (facing === 'west') {
        dx = w;
        ddx = 0;
        sel[0] = s;
        sel[1] = selMult * (dy + 10 * inputs);
      } else if (facing === 'north') {
        dy = w;
        ddy = 0;
        sel[0] = selMult * dx;
        sel[1] = s;
      } else if (facing === 'south') {
        dy = -w;
        ddy = 0;
        sel[0] = selMult * dx;
        sel[1] = -s;
      } else {
        dx = -w;
        ddx = 0;
        sel[0] = -s;
        sel[1] = selMult * (dy + 10 * inputs);
      }
      for (let i: number = 0; i < inputs; i++) {
        ports.push(new DevicePort(dx, dy, dataWidth, false, false, 'in' + String(i)));
        dx += ddx;
        dy += ddy;
      }
    }
    if (!wide && facing !== 'north' && facing !== 'south' && bottomLeft && inputs > 2) {
      sel[0] -= 10;
    } else if (!wide && (facing === 'north' || facing === 'south') && !bottomLeft &&
      inputs > 2) {
      sel[1] -= 10;
    }
    ports.push(new DevicePort(sel[0], sel[1], selectBits, false, false, 'sel'));
    if (enable) {
      const en: number[] = translateXY(facing, sel[0], sel[1], 10, 0);
      ports.push(new DevicePort(en[0], en[1], 1, false, false, 'en'));
    }
    ports.push(new DevicePort(0, 0, dataWidth, true, false, 'out'));
    bodyW = Math.max(30, wide ? 30 : 20);
    bodyH = Math.max(40, inputs * 10 + 10);
  } else {
    const outputs: number = count;
    if (outputs === 2) {
      if (facing === 'west') {
        ports.push(new DevicePort(-30, -10, dataWidth, true, false, 'out0'));
        ports.push(new DevicePort(-30, 10, dataWidth, true, false, 'out1'));
        sel[0] = -20;
        sel[1] = selMult * 20;
      } else if (facing === 'north') {
        ports.push(new DevicePort(-10, -30, dataWidth, true, false, 'out0'));
        ports.push(new DevicePort(10, -30, dataWidth, true, false, 'out1'));
        sel[0] = selMult * -20;
        sel[1] = -20;
      } else if (facing === 'south') {
        ports.push(new DevicePort(-10, 30, dataWidth, true, false, 'out0'));
        ports.push(new DevicePort(10, 30, dataWidth, true, false, 'out1'));
        sel[0] = selMult * -20;
        sel[1] = 20;
      } else {
        ports.push(new DevicePort(30, -10, dataWidth, true, false, 'out0'));
        ports.push(new DevicePort(30, 10, dataWidth, true, false, 'out1'));
        sel[0] = 20;
        sel[1] = selMult * 20;
      }
    } else {
      let dx: number = -(outputs / 2) * 10;
      let ddx: number = 10;
      let dy: number = dx;
      let ddy: number = 10;
      if (facing === 'west') {
        dx = -40;
        ddx = 0;
        sel[0] = -20;
        sel[1] = selMult * (dy + 10 * outputs);
      } else if (facing === 'north') {
        dy = -40;
        ddy = 0;
        sel[0] = selMult * dx;
        sel[1] = -20;
      } else if (facing === 'south') {
        dy = 40;
        ddy = 0;
        sel[0] = selMult * dx;
        sel[1] = 20;
      } else {
        dx = 40;
        ddx = 0;
        sel[0] = 20;
        sel[1] = selMult * (dy + 10 * outputs);
      }
      for (let i: number = 0; i < outputs; i++) {
        ports.push(new DevicePort(dx, dy, dataWidth, true, false, 'out' + String(i)));
        dx += ddx;
        dy += ddy;
      }
    }
    ports.push(new DevicePort(sel[0], sel[1], selectBits, false, false, 'sel'));
    if (enable) {
      const en: number[] = translateXY(facing, sel[0], sel[1], -10, 0);
      ports.push(new DevicePort(en[0], en[1], 1, false, false, 'en'));
    }
    ports.push(new DevicePort(0, 0, dataWidth, false, false, 'in0'));
    bodyW = 30;
    bodyH = Math.max(40, outputs * 10 + 10);
  }
  return new DeviceGeometry(demux ? 'plexer:demux' : 'plexer:mux', facing, -bodyW, 0,
    -bodyH / 2, bodyH / 2, ports, attr(attrs, 'label', ''), demux ? 'DMX' : 'MUX',
    count, selectBits, false, false);
}

function buildDecoder(facing: string, attrs: Record<string, string>): DeviceGeometry {
  const selectBits: number = Math.max(1, intAttr(attrs, 'select', 1));
  const outputs: number = 1 << selectBits;
  const bottomLeft: boolean = attr(attrs, 'selloc', 'bl').trim().toLowerCase() === 'bl';
  const enable: boolean = boolAttr(attrs, 'enable', true);
  const ports: DevicePort[] = [];
  if (outputs === 2) {
    if (facing === 'north' || facing === 'south') {
      const y: number = facing === 'north' ? -10 : 10;
      const x0: number = bottomLeft ? 10 : -30;
      ports.push(new DevicePort(x0, y, 1, true, false, 'out0'));
      ports.push(new DevicePort(x0 + 20, y, 1, true, false, 'out1'));
    } else {
      const x: number = facing === 'west' ? -10 : 10;
      const y0: number = bottomLeft ? -30 : 10;
      ports.push(new DevicePort(x, y0, 1, true, false, 'out0'));
      ports.push(new DevicePort(x, y0 + 20, 1, true, false, 'out1'));
    }
  } else if (facing === 'north' || facing === 'south') {
    const dy: number = facing === 'north' ? -20 : 20;
    let dx: number = bottomLeft ? 0 : -10 * outputs;
    for (let i: number = 0; i < outputs; i++) {
      ports.push(new DevicePort(dx, dy, 1, true, false, 'out' + String(i)));
      dx += 10;
    }
  } else {
    const dx: number = facing === 'west' ? -20 : 20;
    let dy: number = bottomLeft ? -10 * outputs : 0;
    for (let i: number = 0; i < outputs; i++) {
      ports.push(new DevicePort(dx, dy, 1, true, false, 'out' + String(i)));
      dy += 10;
    }
  }
  ports.push(new DevicePort(0, 0, selectBits, false, false, 'sel'));
  if (enable) {
    const en: number[] = translateOffset(facing, -10);
    ports.push(new DevicePort(en[0], en[1], 1, false, false, 'en'));
  }
  const vertical: boolean = facing === 'north' || facing === 'south';
  const bodyW: number = vertical ? Math.max(40, outputs * 10 + 10) : 30;
  const bodyH: number = vertical ? 40 : Math.max(40, outputs * 10 + 10);
  return new DeviceGeometry('plexer:decoder', facing, -bodyW, 0, -bodyH / 2, bodyH / 2, ports,
    attr(attrs, 'label', ''), 'DEC ' + String(selectBits), outputs, selectBits, false, false);
}

function rotatePlexerOffset(facing: string, dx: number, dy: number): number[] {
  if (facing === 'west') {
    return [-dx, -dy];
  }
  if (facing === 'north') {
    return [dy, -dx];
  }
  if (facing === 'south') {
    return [dy, dx];
  }
  return [dx, dy];
}

function buildExtendedPlexer(name: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry {
  try {
    let def: PlexerDefinition;
    if (name.toLowerCase().indexOf('priority') >= 0) {
      const select: number = Math.max(1, Math.min(5, intAttr(attrs, 'select', 3)));
      const disabledZero: boolean = attr(attrs, 'disabled', '0').toLowerCase() !== 'z';
      const cfg: PlexerConfig = {
        id: 'g', kind: 'Priority Encoder', select: select,
        disabled: disabledZero ? '0' : 'Z'
      };
      def = createPlexerComponent(cfg);
    } else {
      const width: number = Math.max(1, intAttr(attrs, 'width', 8));
      const group: number = Math.max(1, intAttr(attrs, 'group', 1));
      const cfg: PlexerConfig = {
        id: 'g', kind: 'BitSelector', width: width, group: group
      };
      def = createPlexerComponent(cfg);
    }
    const ports: DevicePort[] = [];
    let maxX: number = 20;
    let maxY: number = 20;
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: PlexerPort = def.ports[i];
      const r: number[] = rotatePlexerOffset(facing, p.dx, p.dy);
      ports.push(new DevicePort(r[0], r[1], p.width, p.isOutput, false, p.name));
      maxX = Math.max(maxX, Math.abs(r[0]) + 10);
      maxY = Math.max(maxY, Math.abs(r[1]) + 10);
    }
    return new DeviceGeometry('plexer:ext', facing, -maxX, 0, -maxY / 2, maxY / 2, ports,
      attr(attrs, 'label', ''), name.replace(' Gate', ''), 0, 0, false, false);
  } catch (err) {
    return buildFallback(facing, attrs);
  }
}

function buildAdder(facing: string, attrs: Record<string, string>, sub: boolean): DeviceGeometry {
  const width: number = intAttr(attrs, 'width', 8);
  const ports: DevicePort[] = [
    new DevicePort(-40, -10, width, false, false, 'in0'),
    new DevicePort(-40, 10, width, false, false, 'in1'),
    new DevicePort(-20, -20, 1, false, false, sub ? 'bin' : 'cin'),
    new DevicePort(0, 0, width, true, false, 'out'),
    new DevicePort(-20, 20, 1, true, false, sub ? 'bout' : 'cout')
  ];
  return new DeviceGeometry('arith', facing, -40, 0, -20, 20, ports,
    attr(attrs, 'label', ''), sub ? '−' : '+', 2, width, false, false);
}

function arithmeticSymbol(name: string): string {
  const key: string = alnumLower(name);
  if (key === 'multiplier') {
    return '×';
  }
  if (key === 'divider') {
    return '÷';
  }
  if (key === 'negator') {
    return '−';
  }
  if (key === 'exponentiator') {
    return 'x^y';
  }
  if (key === 'squareroot') {
    return '√';
  }
  if (key === 'absolute') {
    return '|x|';
  }
  if (key === 'comparator') {
    return '<?>';
  }
  if (key === 'minimumandmaximum') {
    return 'min/max';
  }
  if (key === 'shifter') {
    return 'shift';
  }
  if (key === 'bitadder') {
    return 'bits+';
  }
  if (key === 'bitfinder') {
    return 'find';
  }
  return '';
}

function buildArithmetic(name: string, attrs: Record<string, string>): DeviceGeometry {
  const width: number = Math.max(1, intAttr(attrs, 'width', 8));
  try {
    const options: ArithmeticOptions = {};
    const mode: string | undefined = attrs['mode'];
    if (mode !== undefined && mode.trim().length > 0) {
      options.mode = mode.trim();
    }
    if (attrs['inputs'] !== undefined) {
      options.inputs = intAttr(attrs, 'inputs', 1);
    }
    const shift: string | undefined = attrs['shift'];
    if (shift !== undefined && shift.trim().length > 0) {
      options.shift = shift.trim();
    }
    const type: string | undefined = attrs['type'];
    if (type !== undefined && type.trim().length > 0) {
      options.type = type.trim();
    }
    const def: ArithmeticDefinition = createArithmeticComponent(name, 'g', width, options);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: ArithmeticPortDefinition = def.ports[i];
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.isOutput, false, p.name));
    }
    const body: number[] = bodyFromPorts(ports, 40, 30);
    return new DeviceGeometry('arith', 'east', -body[0], 0, -body[1] / 2, body[1] / 2, ports,
      attr(attrs, 'label', ''), arithmeticSymbol(name), 0, width, false, false);
  } catch (err) {
    return buildFallback('east', attrs);
  }
}

function bodyFromPorts(ports: DevicePort[], minW: number, minH: number): number[] {
  if (ports.length === 0) {
    return [minW, minH];
  }
  let minX: number = Number.MAX_VALUE;
  let maxX: number = -Number.MAX_VALUE;
  let minY: number = Number.MAX_VALUE;
  let maxY: number = -Number.MAX_VALUE;
  for (let i: number = 0; i < ports.length; i++) {
    const p: DevicePort = ports[i];
    minX = Math.min(minX, p.dx);
    maxX = Math.max(maxX, p.dx);
    minY = Math.min(minY, p.dy);
    maxY = Math.max(maxY, p.dy);
  }
  return [Math.max(minW, maxX - minX + 20), Math.max(minH, maxY - minY + 20)];
}

function buildMemory(name: string, attrs: Record<string, string>): DeviceGeometry {
  try {
    const def: MemoryDefinition = createMemoryComponent(name, 'g', attrs);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: MemoryPortDefinition = def.ports[i];
      const lower: string = p.name.toLowerCase();
      const clock: boolean = lower.indexOf('clk') >= 0 || lower.indexOf('clock') >= 0;
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.direction !== 'input', clock, p.name));
    }
    const body: number[] = bodyFromPorts(ports, 40, 40);
    let family: string = 'memory';
    if (name.indexOf('Flip-Flop') >= 0) {
      family = 'ff';
    } else if (name === 'Register') {
      family = 'register';
    } else if (name === 'Counter') {
      family = 'counter';
    } else if (name === 'Shift Register') {
      family = 'shiftreg';
    }
    return new DeviceGeometry(family, attr(attrs, 'facing', 'east'), -body[0], 0,
      -body[1] / 2, body[1] / 2, ports, attr(attrs, 'label', ''), name, 0, 0, false, false);
  } catch (err) {
    return buildFallback(attr(attrs, 'facing', 'east'), attrs);
  }
}

function buildSplitter(facing: string, attrs: Record<string, string>): DeviceGeometry {
  const fanout: number = Math.max(1, intAttr(attrs, 'fanout', 2));
  const incoming: number = Math.max(1, intAttr(attrs, 'incoming', 2));
  const spacing: number = Math.max(1, intAttr(attrs, 'spacing', 1));
  const appearRaw: string = attr(attrs, 'appear', 'left').trim().toLowerCase();
  let justify: number = 0;
  if (appearRaw === 'left') {
    justify = -1;
  } else if (appearRaw === 'right') {
    justify = 1;
  }
  const gap: number = spacing * 10;
  const width: number = 20;
  let dxEnd0: number;
  let dyEnd0: number;
  let ddxEnd: number;
  let ddyEnd: number;
  if (facing === 'north' || facing === 'south') {
    const m: number = facing === 'north' ? 1 : -1;
    if (justify === 0) {
      dxEnd0 = gap * (Math.trunc((fanout + 1) / 2) - 1);
    } else {
      dxEnd0 = m * justify < 0 ? -10 : (10 + gap * (fanout - 1));
    }
    dyEnd0 = -m * width;
    ddxEnd = -gap;
    ddyEnd = 0;
  } else {
    const m: number = facing === 'west' ? -1 : 1;
    dxEnd0 = m * width;
    if (justify === 0) {
      dyEnd0 = -gap * Math.trunc(fanout / 2);
    } else {
      dyEnd0 = m * justify > 0 ? 10 : -(10 + gap * (fanout - 1));
    }
    ddxEnd = 0;
    ddyEnd = gap;
  }
  const ports: DevicePort[] = [
    new DevicePort(0, 0, incoming, false, false, 'combined')
  ];
  for (let end: number = 1; end <= fanout; end++) {
    const ex: number = dxEnd0 + (end - 1) * ddxEnd;
    const ey: number = dyEnd0 + (end - 1) * ddyEnd;
    ports.push(new DevicePort(ex, ey, Math.max(1, Math.trunc(incoming / fanout)), true, false,
      'e' + String(end)));
  }
  const body: number[] = bodyFromPorts(ports, 30, 30);
  return new DeviceGeometry('splitter', facing, -body[0] / 2, body[0] / 2, -body[1] / 2,
    body[1] / 2, ports, attr(attrs, 'label', ''), String(incoming) + '>' + String(fanout),
    fanout, incoming, false, false);
}

function buildWiringState(name: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry {
  try {
    const def: WiringDefinition = createWiringStateComponent(name, 'g', attrs);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: WiringPortDefinition = def.ports[i];
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.direction === 'output',
        name.toLowerCase().indexOf('clock') >= 0, p.name));
    }
    const body: number[] = bodyFromPorts(ports, 30, 30);
    let family: string = 'wiring';
    if (alnumLower(name).indexOf('clock') >= 0) {
      family = 'clock';
    } else if (alnumLower(name).indexOf('trans') >= 0) {
      family = 'transistor';
    }
    return new DeviceGeometry(family, facing, -body[0], body[0], -body[1] / 2, body[1] / 2,
      ports, attr(attrs, 'label', ''), name, 0, 0, false, false);
  } catch (err) {
    return buildFallback(facing, attrs);
  }
}

function buildBitExtender(facing: string, attrs: Record<string, string>): DeviceGeometry {
  const inWidth: number = intAttr(attrs, 'in_width', 8);
  const outWidth: number = intAttr(attrs, 'out_width', 16);
  const ports: DevicePort[] = [
    new DevicePort(0, 0, outWidth, true, false, 'out'),
    new DevicePort(-40, 0, inWidth, false, false, 'in')
  ];
  if (attr(attrs, 'type', 'sign').toLowerCase() === 'input') {
    ports.push(new DevicePort(-20, -20, 1, false, false, 'ext'));
  }
  return new DeviceGeometry('box', facing, -40, 0, -20, 20, ports,
    attr(attrs, 'label', ''), 'sext', 0, 0, false, false);
}

function buildIo(name: string, attrs: Record<string, string>): DeviceGeometry {
  try {
    const def: IoDefinition = createIoComponent(name, 'g', attrs);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: IoPortDefinition = def.ports[i];
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.isOutput, false, p.name));
    }
    const key: string = alnumLower(name);
    let family: string = 'io';
    if (key.indexOf('7segment') >= 0 || key.indexOf('sevensegment') >= 0) {
      family = 'sevenseg';
    } else if (key.indexOf('hexdigit') >= 0 || key.indexOf('hexdisplay') >= 0) {
      family = 'hexdigit';
    } else if (key.indexOf('led') >= 0) {
      family = 'led';
    } else if (key.indexOf('buzzer') >= 0) {
      family = 'buzzer';
    } else if (key.indexOf('slider') >= 0) {
      family = 'slider';
    } else if (key.indexOf('button') >= 0 || key.indexOf('switch') >= 0) {
      family = 'switch';
    }
    let body: number[];
    if (family === 'sevenseg') {
      body = [60, 90];
    } else if (family === 'hexdigit') {
      body = [70, 90];
    } else if (family === 'led') {
      body = [24, 30];
    } else if (family === 'switch') {
      body = [40, 50];
    } else if (family === 'buzzer') {
      body = [36, 36];
    } else if (family === 'slider') {
      body = [60, 24];
    } else {
      body = bodyFromPorts(ports, 40, 40);
    }
    return new DeviceGeometry(family, attr(attrs, 'facing', 'east'), -body[0] / 2, body[0] / 2,
      -body[1] / 2, body[1] / 2, ports, attr(attrs, 'label', ''),
      name.replace(' Gate', '').replace('Display', ''), 0, 0, false, false);
  } catch (err) {
    return buildFallback(attr(attrs, 'facing', 'east'), attrs);
  }
}

function isTtlKey(key: string): boolean {
  return key.indexOf('74') === 0 || key.indexOf('ttl') === 0;
}

function isFloatingPointKey(key: string): boolean {
  return key.indexOf('floatingpoint') === 0 || key === 'integertofloatingpoint' ||
    key === 'floatingpointtointeger';
}

function isSocKey(key: string): boolean {
  switch (key) {
    case 'riscvims':
    case 'riscvimsimulator':
    case 'rv32im':
    case 'rv32imsimulator':
    case 'rv32imriscv':
    case 'riscvim':
    case 'nios2s':
    case 'nios2ssimulator':
    case 'nios2':
    case 'nios2simulator':
    case 'socbussimulator':
    case 'socbus':
    case 'memorysimulator':
    case 'socmemory':
    case 'socmem':
    case 'parallelinputoutputexpander':
    case 'parallelinputoutput':
    case 'parallelioexpander':
    case 'socpio':
    case 'pio':
    case 'vgascreen':
    case 'socvga':
    case 'vga':
    case 'dmaengine':
    case 'socdma':
    case 'dma':
    case 'jtag':
    case 'jtaguart':
    case 'socjtag':
    case 'socjtaguart':
      return true;
    default:
      return false;
  }
}

function isHdlKey(key: string): boolean {
  switch (key) {
    case 'vhdlentity':
    case 'vhdlentitycomponent':
    case 'vhdentity':
    case 'vhdl':
    case 'blif':
    case 'blifcomponent':
    case 'blifcircuit':
    case 'blifcircuitcomponent':
    case 'tclconsolereds':
    case 'tclredsconsole':
    case 'tclreds':
    case 'redsconsole':
    case 'tclgeneric':
    case 'tclgenericcomponent':
      return true;
    default:
      return false;
  }
}

function canonicalAdvancedIoKey(key: string): string {
  switch (key) {
    case 'binarytobcd':
    case 'bintobcd':
    case 'binarytobcdconverter':
    case 'binarytobcdconversion':
      return 'binarytobcd';
    case 'bcdtosevensegment':
    case 'bcdtosevensegmentdisplay':
    case 'bcdto7segmentdecoder':
    case 'bcdto7segment':
    case 'bcdtosevenseg':
      return 'bcdtosevensegment';
    case 'ledmatrix':
    case 'dotmatrix':
      return 'ledmatrix';
    case 'tty':
    case 'terminal':
      return 'tty';
    case 'portio':
    case 'porti/o':
      return 'portio';
    case 'reptarlocalbus':
    case 'reptarlb':
    case 'localbus':
      return 'reptarlocalbus';
    case 'telnet':
      return 'telnet';
    case 'realtimeclock':
    case 'rtc':
      return 'realtimeclock';
    case 'matrixkeypad':
    case 'keypad':
      return 'matrixkeypad';
    case 'rgbvideo':
    case 'video':
      return 'rgbvideo';
    case 'pla':
    case 'plarom':
    case 'plaroman':
      return 'pla';
    case 'digitaloscilloscope':
    case 'oscilloscope':
    case 'digitalscope':
      return 'digitaloscilloscope';
    case 'ne555':
    case '555':
      return 'ne555';
    default:
      return key;
  }
}

function isAdvancedIoKey(key: string): boolean {
  const canon: string = canonicalAdvancedIoKey(key);
  return canon === 'binarytobcd' || canon === 'bcdtosevensegment' ||
    canon === 'ledmatrix' || canon === 'tty' || canon === 'portio' ||
    canon === 'reptarlocalbus' || canon === 'telnet' || canon === 'realtimeclock' ||
    canon === 'matrixkeypad' || canon === 'rgbvideo' || canon === 'pla' ||
    canon === 'digitaloscilloscope' || canon === 'ne555';
}

function isBfhKey(key: string): boolean {
  const canon: string = canonicalAdvancedIoKey(key);
  return canon === 'binarytobcd' || canon === 'bcdtosevensegment';
}

function buildExtended(name: string, key: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry | null {
  if (isTtlKey(key)) {
    return buildTtl(name, facing, attrs);
  }
  if (isFloatingPointKey(key)) {
    return buildFloatingPoint(name, facing, attrs);
  }
  if (isSocKey(key)) {
    return buildSoc(name, facing, attrs);
  }
  if (isHdlKey(key)) {
    return buildHdlTcl(name, key, facing, attrs);
  }
  if (isAdvancedIoKey(key)) {
    return buildAdvancedIo(name, key, facing, attrs);
  }
  return null;
}

function ttlDisplayName(name: string): string {
  let text: string = name.trim();
  if (text.length > 3 && text.substring(0, 3).toLowerCase() === 'ttl') {
    text = text.substring(3).trim();
  }
  if (text.substring(0, 4).toLowerCase() === '74ls') {
    text = '74' + text.substring(4);
  }
  return text;
}

function buildTtl(name: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry {
  try {
    const ports: DevicePort[] = [];
    let comb: TtlCombinationalDefinition | null = null;
    try {
      comb = createTtlCombinational(name, 'g', attrs);
    } catch (err) {
      comb = null;
    }
    if (comb !== null) {
      for (let i: number = 0; i < comb.ports.length; i++) {
        const p: TtlPortDefinition = comb.ports[i];
        ports.push(new DevicePort(p.dx, p.dy, p.width, p.isOutput || p.isInout, false,
          p.name));
      }
    } else {
      const seq: TtlSequentialDefinition = createTtlSequential(name, 'g', attrs);
      for (let i: number = 0; i < seq.ports.length; i++) {
        const p: TtlSequentialPortDefinition = seq.ports[i];
        ports.push(new DevicePort(p.dx, p.dy, p.width,
          p.direction === 'output' || p.direction === 'inout', false, p.name));
      }
    }
    let maxX: number = 0;
    let minY: number = -30;
    let maxY: number = 30;
    for (let i: number = 0; i < ports.length; i++) {
      maxX = Math.max(maxX, ports[i].dx);
      minY = Math.min(minY, ports[i].dy);
      maxY = Math.max(maxY, ports[i].dy);
    }
    const width: number = Math.max(60, maxX + 10);
    return new DeviceGeometry('ttl', facing, 0, width, minY, maxY, ports,
      attr(attrs, 'label', ''), ttlDisplayName(name), 0, 0, false, false);
  } catch (err) {
    return buildFallback(facing, attrs);
  }
}

function fpSymbol(name: string): string {
  const key: string = alnumLower(name);
  if (key === 'floatingpointconstant') {
    return 'FC';
  }
  if (key === 'floatingpointadder') {
    return 'FADD';
  }
  if (key === 'floatingpointsubtractor') {
    return 'FSUB';
  }
  if (key === 'floatingpointmultiplier') {
    return 'FMUL';
  }
  if (key === 'floatingpointdivider') {
    return 'FDIV';
  }
  if (key === 'floatingpointnegator') {
    return 'FNEG';
  }
  if (key === 'floatingpointexponentiator') {
    return 'FEXP';
  }
  if (key === 'floatingpointlogarithm') {
    return 'FLOG';
  }
  if (key === 'floatingpointsquareroot') {
    return 'FSQRT';
  }
  if (key === 'floatingpointabsolute') {
    return 'FABS';
  }
  if (key === 'floatingpointcomparator') {
    return 'FCMP';
  }
  if (key === 'floatingpointminimumandmaximum') {
    return 'FMNMX';
  }
  if (key === 'floatingpointround') {
    return 'FROUND';
  }
  if (key === 'floatingpointtrigonometry') {
    return 'FTRIG';
  }
  if (key === 'floatingpointclassificator') {
    return 'FCLASS';
  }
  if (key === 'floatingpointconverter') {
    return 'FCONV';
  }
  if (key === 'floatingpointtointeger') {
    return 'FP>INT';
  }
  if (key === 'integertofloatingpoint') {
    return 'INT>FP';
  }
  return 'FP';
}

function buildFloatingPoint(name: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry {
  try {
    const def: FPDefinition = createFloatingPointComponent(name, 'g', attrs);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: FPPortDefinition = def.ports[i];
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.isOutput, false, p.name));
    }
    const b: number[] = bodyBounds(ports, 50, 50);
    return new DeviceGeometry('fp', facing, b[0], b[1], b[2], b[3], ports,
      attr(attrs, 'label', ''), fpSymbol(name), 0, 0, false, false);
  } catch (err) {
    return buildFallback(facing, attrs);
  }
}

function socSymbol(name: string): string {
  const key: string = alnumLower(name);
  if (key.indexOf('rv32') >= 0 || key.indexOf('riscv') >= 0 || key.indexOf('risc') >= 0) {
    return 'RV32IM';
  }
  if (key.indexOf('nios') >= 0) {
    return 'NIOS2';
  }
  if (key.indexOf('bus') >= 0) {
    return 'SOC BUS';
  }
  if (key.indexOf('memory') >= 0 || key.indexOf('mem') >= 0) {
    return 'SOC MEM';
  }
  if (key.indexOf('pio') >= 0 || key.indexOf('parallel') >= 0) {
    return 'SOC PIO';
  }
  if (key.indexOf('vga') >= 0) {
    return 'SOC VGA';
  }
  if (key.indexOf('dma') >= 0) {
    return 'SOC DMA';
  }
  if (key.indexOf('jtag') >= 0) {
    return 'JTAG UART';
  }
  return 'SOC';
}

function buildSoc(name: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry {
  try {
    const def: SocComponentDefinition = createSocComponent(name, 'g', attrs);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: SocPortDefinition = def.ports[i];
      const lower: string = p.name.toLowerCase();
      const clock: boolean = lower.indexOf('clock') >= 0 || lower.indexOf('clk') >= 0;
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.isOutput, clock, p.name));
    }
    const b: number[] = bodyBounds(ports, 80, 60);
    return new DeviceGeometry('soc', facing, b[0], b[1], b[2], b[3], ports,
      attr(attrs, 'label', ''), socSymbol(name), 0, 0, false, false);
  } catch (err) {
    return buildFallback(facing, attrs);
  }
}

function buildHdlTcl(name: string, key: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry {
  try {
    const def: HdlTclDefinition = createHdlTclComponent(name, 'g', attrs);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: HdlTclPortDefinition = def.ports[i];
      const lower: string = p.name.toLowerCase();
      const clock: boolean = lower.indexOf('clock') >= 0 || lower.indexOf('clk') >= 0 ||
        lower.indexOf('horloge') >= 0;
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.isOutput, clock, p.name));
    }
    let maxX: number = 140;
    let maxY: number = 40;
    for (let i: number = 0; i < ports.length; i++) {
      maxX = Math.max(maxX, ports[i].dx);
      maxY = Math.max(maxY, ports[i].dy);
    }
    const tcl: boolean = key.indexOf('tcl') >= 0;
    let glyph: string = 'VHDL';
    if (tcl) {
      glyph = key.indexOf('generic') >= 0 ? 'TCL GEN' : 'TCL REDS';
    } else if (key.indexOf('blif') >= 0) {
      glyph = 'BLIF';
    }
    return new DeviceGeometry(tcl ? 'tcl' : 'hdl', facing, 0, maxX, 0, maxY, ports,
      attr(attrs, 'label', ''), glyph, 0, 0, false, false);
  } catch (err) {
    return buildFallback(facing, attrs);
  }
}

function advancedIoLabel(canon: string): string {
  if (canon === 'binarytobcd') {
    return 'BIN>BCD';
  }
  if (canon === 'bcdtosevensegment') {
    return 'BCD>7SEG';
  }
  if (canon === 'ledmatrix') {
    return 'LED MATRIX';
  }
  if (canon === 'tty') {
    return 'TTY';
  }
  if (canon === 'portio') {
    return 'PORT I/O';
  }
  if (canon === 'reptarlocalbus') {
    return 'LOCAL BUS';
  }
  if (canon === 'telnet') {
    return 'TELNET';
  }
  if (canon === 'realtimeclock') {
    return 'RTC';
  }
  if (canon === 'matrixkeypad') {
    return 'KEYPAD';
  }
  if (canon === 'rgbvideo') {
    return 'RGB VIDEO';
  }
  if (canon === 'pla') {
    return 'PLA';
  }
  if (canon === 'digitaloscilloscope') {
    return 'SCOPE';
  }
  if (canon === 'ne555') {
    return 'NE555';
  }
  return 'I/O';
}

function buildAdvancedIo(name: string, key: string, facing: string,
  attrs: Record<string, string>): DeviceGeometry {
  try {
    const def: AdvancedIoDefinition = createAdvancedIoComponent(name, 'g', attrs);
    const ports: DevicePort[] = [];
    for (let i: number = 0; i < def.ports.length; i++) {
      const p: AdvancedIoPortDefinition = def.ports[i];
      const lower: string = p.name.toLowerCase();
      const clock: boolean = lower.indexOf('clock') >= 0 || lower.indexOf('clk') >= 0;
      ports.push(new DevicePort(p.dx, p.dy, p.width, p.isOutput, clock, p.name));
    }
    const canon: string = canonicalAdvancedIoKey(key);
    const bfh: boolean = isBfhKey(key);
    const b: number[] = bodyBounds(ports, bfh ? 80 : 50, bfh ? 80 : 40);
    return new DeviceGeometry(bfh ? 'bfh' : 'advio', facing, b[0], b[1], b[2], b[3], ports,
      attr(attrs, 'label', ''), advancedIoLabel(canon), 0, 0, false, false);
  } catch (err) {
    return buildFallback(facing, attrs);
  }
}

function bodyBounds(ports: DevicePort[], minW: number, minH: number): number[] {
  if (ports.length === 0) {
    return [-minW / 2, minW / 2, -minH / 2, minH / 2];
  }
  let minX: number = Number.MAX_VALUE;
  let maxX: number = -Number.MAX_VALUE;
  let minY: number = Number.MAX_VALUE;
  let maxY: number = -Number.MAX_VALUE;
  for (let i: number = 0; i < ports.length; i++) {
    const p: DevicePort = ports[i];
    minX = Math.min(minX, p.dx);
    maxX = Math.max(maxX, p.dx);
    minY = Math.min(minY, p.dy);
    maxY = Math.max(maxY, p.dy);
  }
  minX -= 10;
  maxX += 10;
  minY -= 10;
  maxY += 10;
  if (maxX - minX < minW) {
    const mid: number = (minX + maxX) / 2;
    minX = mid - minW / 2;
    maxX = mid + minW / 2;
  }
  if (maxY - minY < minH) {
    const mid: number = (minY + maxY) / 2;
    minY = mid - minH / 2;
    maxY = mid + minH / 2;
  }
  return [minX, maxX, minY, maxY];
}

function buildFallback(facing: string, attrs: Record<string, string>): DeviceGeometry {
  const size: number = parseSize(attrs['size'], 50, 30, 70);
  const halfH: number = Math.max(20, size * 0.5);
  return new DeviceGeometry('box', facing, -size, 0, -halfH, halfH,
    [new DevicePort(0, 0, intAttr(attrs, 'width', 1), true, false, '')],
    attr(attrs, 'label', ''), '', 0, size, false, false);
}
