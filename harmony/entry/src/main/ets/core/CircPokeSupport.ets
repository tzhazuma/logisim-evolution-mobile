/**
 * Deterministic Poke support for mapped interactive components on Harmony.
 * Covers input Pins, Button, Dip switch, Switch, Slider, Joystick, Keyboard,
 * Two-Way Switch and Matrix Keypad. Unsupported components report a clear
 * status instead of silently doing nothing.
 */
import type { CircComponent, CircCircuit, CircProject } from './CircProject';
import type { MappedComponent } from './CircSimulationMapper';
import type {
  CircuitMappingResult,
  MappedAdvancedIo,
  MappedIo,
  PinBinding
} from './CircSimulationMapper';
import type { SimulationResult } from './Simulator';
import type { Value } from './Value';
import type { HierarchyNode } from './HierarchyModel';

export interface PokeResult {
  changed: boolean;
  message: string;
}

export class PokeTarget {
  readonly componentIndex: number;
  readonly mappedId: string;
  readonly label: string;
  readonly componentName: string;

  constructor(componentIndex: number, mappedId: string, label: string,
    componentName: string) {
    this.componentIndex = componentIndex;
    this.mappedId = mappedId;
    this.label = label;
    this.componentName = componentName;
  }
}

const JOYSTICK_CYCLE: string[] = ['0,0', '14,0', '0,14', '-14,0', '0,-14'];
const KEYPAD_LABELS: string[] = [
  '1', '2', '3', 'A', '4', '5', '6', 'B',
  '7', '8', '9', 'C', '*', '0', '#', 'D'
];

export function isPokeableComponentName(name: string): boolean {
  return name === 'Pin' || name === 'Button' || name === 'Dip switch' ||
    name === 'DipSwitch' || name === 'Switch' || name === 'Slider' ||
    name === 'Joystick' || name === 'Keyboard' || name === 'Two-Way Switch' ||
    name === 'TwoWaySwitch' || name === 'Matrix Keypad';
}

function normalizedName(name: string): string {
  if (name === 'DipSwitch') {
    return 'Dip switch';
  }
  if (name === 'TwoWaySwitch') {
    return 'Two-Way Switch';
  }
  return name;
}

function findPinById(mapping: CircuitMappingResult, mappedId: string): PinBinding | null {
  for (let i: number = 0; i < mapping.pins.length; i++) {
    if (mapping.pins[i].componentId === mappedId) {
      return mapping.pins[i];
    }
  }
  return null;
}

function result(changed: boolean, message: string): PokeResult {
  return { changed: changed, message: message };
}

function unsupported(name: string): PokeResult {
  return result(false, '该组件不支持 Poke: ' + name);
}

function targetLabel(component: CircComponent, mappedId: string): string {
  const raw: string | undefined = component.attributes['label'];
  return raw !== undefined && raw.length > 0 ? raw : component.name + '(' + mappedId + ')';
}

function componentAttrNumber(component: CircComponent, name: string, fallback: number): number {
  const raw: string | undefined = component.attributes[name];
  if (raw === undefined) {
    return fallback;
  }
  const value: number = Number(raw.trim());
  return Number.isFinite(value) ? Math.round(value) : fallback;
}

export function pokeMappedComponent(mapping: CircuitMappingResult | null,
  mappedId: string, component: CircComponent | null): PokeResult {
  if (mapping === null || component === null) {
    return result(false, '未映射，无法 Poke');
  }
  try {
    const name: string = normalizedName(component.name);
    if (name === 'Pin') {
      const pin: PinBinding | null = findPinById(mapping, mappedId);
      if (pin === null || pin.output) {
        return result(false, '输出或边界 Pin 不可 Poke');
      }
      const next: boolean = !pin.bit(0);
      pin.setBit(0, next);
      return result(true, targetLabel(component, mappedId) + ' = ' +
        pin.value().toHexString());
    }
    const ioEntry: MappedIo | null = mapping.ioById(mappedId);
    if (name === 'Button') {
      if (ioEntry === null) {
        return unsupported(component.name);
      }
      const pressed: boolean = ioEntry.definition.isPressed();
      ioEntry.definition.setPressed(!pressed);
      return result(true, targetLabel(component, mappedId) +
        (ioEntry.definition.isPressed() ? ' 按下' : ' 释放'));
    }
    if (name === 'Dip switch') {
      if (ioEntry === null) {
        return unsupported(component.name);
      }
      ioEntry.definition.toggleBit(0);
      return result(true, targetLabel(component, mappedId) + ' = 0x' +
        ioEntry.definition.getNumber().toString(16));
    }
    if (name === 'Switch') {
      if (ioEntry === null) {
        return unsupported(component.name);
      }
      const active: boolean = ioEntry.definition.isActive();
      ioEntry.definition.setActive(!active);
      return result(true, targetLabel(component, mappedId) +
        (ioEntry.definition.isActive() ? ' 闭合' : ' 断开'));
    }
    if (name === 'Two-Way Switch') {
      if (ioEntry === null) {
        return unsupported(component.name);
      }
      const active: boolean = ioEntry.definition.isActive();
      ioEntry.definition.setActive(!active);
      return result(true, targetLabel(component, mappedId) +
        (ioEntry.definition.isActive() ? ' 选中 B' : ' 选中 A'));
    }
    if (name === 'Slider') {
      if (ioEntry === null) {
        return unsupported(component.name);
      }
      const bits: number = Math.max(1, Math.min(8,
        componentAttrNumber(component, 'width', 8)));
      const modulus: number = Math.pow(2, bits);
      const next: number = (ioEntry.definition.getValue() + 1) % modulus;
      ioEntry.definition.setValue(next);
      return result(true, targetLabel(component, mappedId) + ' = ' +
        String(ioEntry.definition.getValue()));
    }
    if (name === 'Joystick') {
      if (ioEntry === null) {
        return unsupported(component.name);
      }
      let index: number = 0;
      for (let i: number = 0; i < JOYSTICK_CYCLE.length; i++) {
        const parts: string[] = JOYSTICK_CYCLE[i].split(',');
        if (Number(parts[0]) === ioEntry.definition.getX() &&
          Number(parts[1]) === ioEntry.definition.getY()) {
          index = i;
          break;
        }
      }
      const nextParts: string[] = JOYSTICK_CYCLE[(index + 1) % JOYSTICK_CYCLE.length].split(',');
      ioEntry.definition.setJoystickPosition(Number(nextParts[0]), Number(nextParts[1]));
      return result(true, targetLabel(component, mappedId) + ' = (' +
        String(ioEntry.definition.getX()) + ',' + String(ioEntry.definition.getY()) + ')');
    }
    if (name === 'Keyboard') {
      if (ioEntry === null) {
        return unsupported(component.name);
      }
      const buffer: string = ioEntry.definition.getKeyboardBuffer();
      const nextChar: string = String.fromCharCode(48 + (buffer.length % 10));
      if (buffer.length >= componentAttrNumber(component, 'buflen', 32)) {
        ioEntry.definition.clearBuffer();
      }
      ioEntry.definition.insertChar(nextChar);
      return result(true, targetLabel(component, mappedId) + " 输入 '" + nextChar +
        "' 缓冲=\"" + ioEntry.definition.getKeyboardBuffer() + '"');
    }
    if (name === 'Matrix Keypad') {
      const adv: MappedAdvancedIo | null = mapping.advancedIoById(mappedId);
      if (adv === null || adv.definition.componentName !== 'Matrix Keypad') {
        return unsupported(component.name);
      }
      const matrix: boolean[][] = adv.definition.getPressedMatrix();
      let pressed: number = -1;
      for (let r: number = 0; r < matrix.length && pressed < 0; r++) {
        for (let c: number = 0; c < matrix[r].length; c++) {
          if (matrix[r][c]) {
            pressed = r * 4 + c;
            break;
          }
        }
      }
      const next: number = (pressed + 1) % 16;
      adv.definition.clearPressed();
      adv.definition.pressKey(Math.floor(next / 4), next % 4);
      return result(true, targetLabel(component, mappedId) + ' 按下 ' + KEYPAD_LABELS[next]);
    }
    return unsupported(component.name);
  } catch (err) {
    const message: string = err instanceof Error ? err.message : String(err);
    return result(false, component.name + ' Poke 失败: ' + message);
  }
}

function mappedIdFor(prefix: string, componentIndex: number): string {
  return prefix.length === 0 ? 'c' + componentIndex : prefix + '/c' + componentIndex;
}

export function collectPokeTargets(project: CircProject | null,
  mapping: CircuitMappingResult | null, circuitName: string,
  mappingPrefix: string): PokeTarget[] {
  const targets: PokeTarget[] = [];
  if (project === null || mapping === null || circuitName.length === 0) {
    return targets;
  }
  const circuit: CircCircuit | null = project.circuit(circuitName);
  if (circuit === null) {
    return targets;
  }
  for (let i: number = 0; i < circuit.components.length; i++) {
    const component: CircComponent = circuit.components[i];
    if (!isPokeableComponentName(component.name)) {
      continue;
    }
    const mappedId: string = mappedIdFor(mappingPrefix, i);
    const normalized: string = normalizedName(component.name);
    if (normalized === 'Pin') {
      const pin: PinBinding | null = findPinById(mapping, mappedId);
      if (pin === null || pin.output) {
        continue;
      }
    } else if (normalized === 'Matrix Keypad') {
      if (mapping.advancedIoById(mappedId) === null) {
        continue;
      }
    } else if (mapping.ioById(mappedId) === null) {
      continue;
    }
    const rawLabel: string | undefined = component.attributes['label'];
    const label: string = rawLabel !== undefined && rawLabel.length > 0 ?
      rawLabel : component.name;
    targets.push(new PokeTarget(i, mappedId, label + ' #' + String(i), component.name));
  }
  return targets;
}

export function collectScopePokeTargets(project: CircProject | null,
  mapping: CircuitMappingResult | null, node: HierarchyNode | null): PokeTarget[] {
  if (project === null || mapping === null || node === null || node.missing || node.cyclic) {
    return [];
  }
  return collectPokeTargets(project, mapping, node.circuitName, node.mappingPrefix);
}

export function collectInstancePokeTargets(project: CircProject | null,
  mapping: CircuitMappingResult | null, instance: CircComponent | null,
  instanceIndex: number): PokeTarget[] {
  if (project === null || mapping === null || instance === null) {
    return [];
  }
  return collectPokeTargets(project, mapping, instance.name,
    instance.name + '#' + String(instanceIndex));
}

export function describePokeTarget(mapping: CircuitMappingResult | null,
  target: PokeTarget, simulation: SimulationResult | null): string {
  if (mapping === null) {
    return '';
  }
  try {
    const name: string = normalizedName(target.componentName);
    if (name === 'Pin') {
      const pin: PinBinding | null = findPinById(mapping, target.mappedId);
      return pin === null ? '' : pin.value().toHexString();
    }
    const io: MappedIo | null = mapping.ioById(target.mappedId);
    if (io !== null) {
      if (name === 'Button') {
        return io.definition.isPressed() ? '按下' : '释放';
      }
      if (name === 'Dip switch') {
        return '0x' + io.definition.getNumber().toString(16);
      }
      if (name === 'Switch') {
        return io.definition.isActive() ? '闭合' : '断开';
      }
      if (name === 'Two-Way Switch') {
        return io.definition.isActive() ? 'B' : 'A';
      }
      if (name === 'Slider') {
        return String(io.definition.getValue());
      }
      if (name === 'Joystick') {
        return '(' + String(io.definition.getX()) + ',' +
          String(io.definition.getY()) + ')';
      }
      if (name === 'Keyboard') {
        return '[' + io.definition.getKeyboardBuffer() + ']';
      }
    }
    const adv: MappedAdvancedIo | null = mapping.advancedIoById(target.mappedId);
    if (adv !== null && adv.definition.componentName === 'Matrix Keypad') {
      const matrix: boolean[][] = adv.definition.getPressedMatrix();
      for (let r: number = 0; r < matrix.length; r++) {
        for (let c: number = 0; c < matrix[r].length; c++) {
          if (matrix[r][c]) {
            return '键 ' + KEYPAD_LABELS[r * 4 + c];
          }
        }
      }
      return '无按键';
    }
    const mapped: MappedComponent | null = mapping.component(target.mappedId);
    if (mapped !== null && mapped.ports.length > 0 && simulation !== null) {
      const value: Value | undefined = simulation.values.get(mapped.ports[0].netId);
      if (value !== undefined) {
        return value.toHexString();
      }
    }
  } catch (err) {
    return '';
  }
  return '';
}
