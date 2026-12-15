import { CircProject } from './CircProject';
import type { CircCircuit, CircComponent, CircLibrary, CircPoint, CircWire } from './CircProject';
import { inputPortPos, outputPortPos } from '../model/CircuitEngine';
import type { Circuit, Component } from '../model/CircuitEngine';

/** Converts the original single-bit mobile JSON model into a .circ project. */
export class LegacyCircMigrator {
  static toProject(legacy: Circuit): CircProject {
    const components: CircComponent[] = [];
    const mapped: Map<string, CircComponent> = new Map<string, CircComponent>();
    const outputs: Map<string, CircPoint> = new Map<string, CircPoint>();
    const lanes: Map<string, number> = new Map<string, number>();
    let minimumOutputX: number = Number.MAX_VALUE;
    let maximumOutputX: number = -Number.MAX_VALUE;

    for (let i: number = 0; i < legacy.components.length; i++) {
      const legacyComponent: Component = legacy.components[i];
      const component: CircComponent = LegacyCircMigrator.convertComponent(legacyComponent);
      components.push(component);
      mapped.set(legacyComponent.id, component);
      outputs.set(legacyComponent.id, component.loc);
      minimumOutputX = Math.min(minimumOutputX, component.loc.x);
      maximumOutputX = Math.max(maximumOutputX, component.loc.x);
    }
    let inputLaneCount: number = 0;
    let driverLaneCount: number = 0;
    for (let i: number = 0; i < legacy.components.length; i++) {
      const legacyComponent: Component = legacy.components[i];
      if (legacyComponent.type === 'input') {
        inputLaneCount++;
        lanes.set(legacyComponent.id, minimumOutputX - 20 * inputLaneCount);
      } else {
        driverLaneCount++;
        lanes.set(legacyComponent.id, maximumOutputX + 20 * driverLaneCount);
      }
    }

    const wires: CircWire[] = [];
    for (let i: number = 0; i < legacy.connections.length; i++) {
      const connection = legacy.connections[i];
      const source: CircComponent | undefined = mapped.get(connection.from);
      const target: CircComponent | undefined = mapped.get(connection.to);
      const from: CircPoint | undefined = outputs.get(connection.from);
      const lane: number | undefined = lanes.get(connection.from);
      if (source === undefined || target === undefined || from === undefined || lane === undefined) {
        throw new Error('Legacy connection references a missing component');
      }
      const to: CircPoint = LegacyCircMigrator.inputPoint(target, connection.input);
      LegacyCircMigrator.addOrthogonalWire(wires, from, to, lane);
    }

    const circuitAttributes: Record<string, string> = {};
    circuitAttributes.circuit = legacy.name;
    const circuit: CircCircuit = {
      name: 'main',
      attributes: circuitAttributes,
      components: components,
      wires: wires
    };
    const project: CircProject = new CircProject();
    project.source = '4.1.0';
    project.version = '1.0';
    project.mainName = 'main';
    const libraries: CircLibrary[] = [
      { name: '0', desc: '#Wiring' },
      { name: '1', desc: '#Gates' }
    ];
    project.libraries = libraries;
    project.circuits = [circuit];
    return project;
  }

  private static convertComponent(component: Component): CircComponent {
    const attributes: Record<string, string> = {};
    if (component.label.length > 0) {
      attributes.label = component.label;
    }
    let library: string = '1';
    let name: string = '';
    let location: CircPoint;
    if (component.type === 'input' || component.type === 'output') {
      library = '0';
      name = 'Pin';
      if (component.type === 'input') {
        const port = outputPortPos(component);
        location = { x: port.x, y: port.y };
      } else {
        const port = inputPortPos(component, 0);
        location = { x: port.x, y: port.y };
      }
      attributes.facing = component.type === 'input' ? 'east' : 'west';
      attributes.width = '1';
      if (component.type === 'output') {
        attributes.type = 'output';
      } else if (component.value) {
        attributes.initial = '0x1';
      }
    } else {
      const port = outputPortPos(component);
      location = { x: port.x, y: port.y };
      attributes.facing = 'east';
      attributes.width = '1';
      attributes.size = component.type === 'not' ? '30' : '50';
      if (component.type !== 'not') {
        attributes.inputs = '2';
      }
      switch (component.type) {
        case 'and': name = 'AND Gate'; break;
        case 'or': name = 'OR Gate'; break;
        case 'xor': name = 'XOR Gate'; break;
        case 'not': name = 'NOT Gate'; break;
        case 'nand': name = 'NAND Gate'; break;
        case 'nor': name = 'NOR Gate'; break;
        default: throw new Error('Unsupported legacy component ' + component.type);
      }
    }
    return { lib: library, name: name, loc: location, attributes: attributes };
  }

  private static inputPoint(component: CircComponent, input: number): CircPoint {
    if (component.name === 'Pin') {
      if (input !== 0) {
        throw new Error('Pin only has input 0');
      }
      return component.loc;
    }
    if (input < 0 || input > 1) {
      throw new Error('Legacy gate only has inputs 0 and 1');
    }
    const dx: number = component.name === 'NOT Gate' ? -30 :
      component.name === 'XOR Gate' ? -60 : -50;
    const dy: number = component.name === 'NOT Gate' ? 0 : input === 0 ? -20 : 20;
    return { x: component.loc.x + dx, y: component.loc.y + dy };
  }

  private static addOrthogonalWire(wires: CircWire[], from: CircPoint,
    to: CircPoint, laneX: number): void {
    const middleFrom: CircPoint = { x: laneX, y: from.y };
    const middleTo: CircPoint = { x: laneX, y: to.y };
    LegacyCircMigrator.addSegment(wires, from, middleFrom);
    LegacyCircMigrator.addSegment(wires, middleFrom, middleTo);
    LegacyCircMigrator.addSegment(wires, middleTo, to);
  }

  private static addSegment(wires: CircWire[], from: CircPoint, to: CircPoint): void {
    if (from.x !== to.x || from.y !== to.y) {
      wires.push({ from: from, to: to });
    }
  }
}
