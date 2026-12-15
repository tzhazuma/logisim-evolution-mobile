/**
 * Logisim Mobile - FPGA structural netlist for a CircProject circuit.
 *
 * Wire connectivity, component port geometry and net widths come from
 * CircuitSimulationMapper (same geometry rules as the simulator: wire endpoint,
 * collinear overlap and T-junction merging, component port offsets and tunnel
 * label merging).
 *
 * Supported synthesizable components:
 *   Wiring   Pin, Power, Ground, Constant, Splitter (Tunnel is transparent,
 *            Probe is ignored with a warning)
 *   Gates    NOT Gate, Buffer, AND Gate, OR Gate, XOR Gate, NAND Gate,
 *            NOR Gate, XNOR Gate
 *   Memory   D Flip-Flop, Register
 * Any other component (plexers, arithmetic, counters, RAM, TTL, SoC,
 * subcircuits, ...) is skipped and reported in analysis().unsupported()
 * instead of producing wrong HDL.
 */

import { CircProject } from './CircProject';
import type { CircCircuit, CircComponent, CircLibrary } from './CircProject';
import { CircuitSimulationMapper } from './CircSimulationMapper';
import type { CircuitMappingResult, MappedComponent, MappedPort } from './CircSimulationMapper';
import type { FpgaPinDirection } from './FpgaBoardModel';

export type FpgaCellType =
  'CONSTANT' | 'NOT' | 'BUFFER' | 'AND' | 'OR' | 'XOR' | 'XNOR' | 'NAND' | 'NOR' |
  'DFF' | 'REGISTER' | 'SPLITTER';

export type FpgaNetlistSeverity = 'warning' | 'error';

export class FpgaNetlistPort {
  readonly name: string;
  readonly width: number;
  readonly direction: FpgaPinDirection;
  readonly netId: number;

  constructor(name: string, width: number, direction: FpgaPinDirection,
    netId: number) {
    this.name = name;
    this.width = width;
    this.direction = direction;
    this.netId = netId;
  }
}

export class FpgaSplitterBit {
  readonly combinedBit: number;
  readonly endNumber: number;
  readonly endBit: number;

  constructor(combinedBit: number, endNumber: number, endBit: number) {
    this.combinedBit = combinedBit;
    this.endNumber = endNumber;
    this.endBit = endBit;
  }
}

export class FpgaNet {
  readonly id: number;
  readonly width: number;

  constructor(id: number, width: number) {
    this.id = id;
    this.width = width;
  }
}

export class FpgaNetlistDiagnostic {
  readonly severity: FpgaNetlistSeverity;
  readonly code: string;
  readonly componentName: string;
  readonly lib: string;
  readonly x: number;
  readonly y: number;
  readonly message: string;

  constructor(severity: FpgaNetlistSeverity, code: string, componentName: string,
    lib: string, x: number, y: number, message: string) {
    this.severity = severity;
    this.code = code;
    this.componentName = componentName;
    this.lib = lib;
    this.x = x;
    this.y = y;
    this.message = message;
  }

  toString(): string {
    return '[' + this.severity + '] ' + this.code +
      (this.componentName.length > 0 ? ' ' + this.componentName : '') +
      (this.message.length > 0 ? ': ' + this.message : '');
  }
}

export class FpgaNetlistCell {
  readonly id: string;
  readonly type: FpgaCellType;
  readonly componentName: string;
  readonly lib: string;
  readonly label: string;
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly inputs: Map<string, number>;
  readonly outputs: Map<string, number>;
  readonly inputCount: number;
  readonly negatedInputs: boolean[];
  readonly xorOdd: boolean;
  readonly constantBits: string;
  readonly trigger: string;
  readonly splitterBits: FpgaSplitterBit[];
  readonly splitterFanout: number;
  readonly splitterIncoming: number;

  constructor(id: string, type: FpgaCellType, componentName: string,
    lib: string, label: string, x: number, y: number, width: number,
    inputs: Map<string, number>, outputs: Map<string, number>,
    inputCount: number, negatedInputs: boolean[], xorOdd: boolean,
    constantBits: string, trigger: string, splitterBits: FpgaSplitterBit[],
    splitterFanout: number, splitterIncoming: number) {
    this.id = id;
    this.type = type;
    this.componentName = componentName;
    this.lib = lib;
    this.label = label;
    this.x = x;
    this.y = y;
    this.width = width;
    this.inputs = new Map<string, number>(inputs);
    this.outputs = new Map<string, number>(outputs);
    this.inputCount = inputCount;
    this.negatedInputs = negatedInputs.slice();
    this.xorOdd = xorOdd;
    this.constantBits = constantBits;
    this.trigger = trigger;
    this.splitterBits = splitterBits.slice();
    this.splitterFanout = splitterFanout;
    this.splitterIncoming = splitterIncoming;
  }

  netId(portName: string): number {
    const inputNet: number | undefined = this.inputs.get(portName);
    if (inputNet !== undefined) {
      return inputNet;
    }
    const outputNet: number | undefined = this.outputs.get(portName);
    return outputNet === undefined ? -1 : outputNet;
  }

  negatedInput(index: number): boolean {
    return index >= 0 && index < this.negatedInputs.length &&
      this.negatedInputs[index];
  }
}

export class FpgaNetlistAnalysis {
  readonly cellCount: number;
  readonly netCount: number;
  readonly portCount: number;
  readonly unsupported: FpgaNetlistDiagnostic[];
  readonly warnings: FpgaNetlistDiagnostic[];
  readonly errors: FpgaNetlistDiagnostic[];
  readonly diagnostics: FpgaNetlistDiagnostic[];

  constructor(cellCount: number, netCount: number, portCount: number,
    diagnostics: FpgaNetlistDiagnostic[]) {
    this.cellCount = cellCount;
    this.netCount = netCount;
    this.portCount = portCount;
    const unsupported: FpgaNetlistDiagnostic[] = [];
    const warnings: FpgaNetlistDiagnostic[] = [];
    const errors: FpgaNetlistDiagnostic[] = [];
    for (let i: number = 0; i < diagnostics.length; i++) {
      const diagnostic: FpgaNetlistDiagnostic = diagnostics[i];
      if (diagnostic.code === 'UNSUPPORTED_COMPONENT') {
        unsupported.push(diagnostic);
      } else if (diagnostic.severity === 'error') {
        errors.push(diagnostic);
      } else {
        warnings.push(diagnostic);
      }
    }
    this.unsupported = unsupported;
    this.warnings = warnings;
    this.errors = errors;
    this.diagnostics = diagnostics.slice();
  }

  isValid(): boolean {
    return this.unsupported.length === 0 && this.errors.length === 0;
  }

  toText(): string {
    const lines: string[] = [];
    lines.push('FPGA netlist analysis');
    lines.push('cells: ' + this.cellCount);
    lines.push('nets: ' + this.netCount);
    lines.push('ports: ' + this.portCount);
    lines.push('unsupported: ' + this.unsupported.length);
    lines.push('warnings: ' + this.warnings.length);
    lines.push('errors: ' + this.errors.length);
    if (this.unsupported.length === 0) {
      lines.push('unsupported list: none');
    } else {
      lines.push('unsupported list:');
      for (let i: number = 0; i < this.unsupported.length; i++) {
        lines.push('  ' + this.unsupported[i].toString());
      }
    }
    for (let i: number = 0; i < this.warnings.length; i++) {
      lines.push('  warning: ' + this.warnings[i].toString());
    }
    for (let i: number = 0; i < this.errors.length; i++) {
      lines.push('  error: ' + this.errors[i].toString());
    }
    return lines.join('\n');
  }
}

class FpgaPendingPort {
  readonly name: string;
  readonly width: number;
  readonly direction: FpgaPinDirection;
  readonly portName: string;
  readonly keptIndex: number;

  constructor(name: string, width: number, direction: FpgaPinDirection,
    portName: string, keptIndex: number) {
    this.name = name;
    this.width = width;
    this.direction = direction;
    this.portName = portName;
    this.keptIndex = keptIndex;
  }
}

class FpgaParsedSplitter {
  readonly incoming: number;
  readonly fanout: number;
  readonly bits: FpgaSplitterBit[];

  constructor(incoming: number, fanout: number, bits: FpgaSplitterBit[]) {
    this.incoming = incoming;
    this.fanout = fanout;
    this.bits = bits;
  }
}

const FPGA_NETLIST_RESERVED: string[] = [
  'abs', 'access', 'after', 'alias', 'all', 'always', 'and', 'architecture', 'array',
  'assert', 'assign', 'attribute', 'begin', 'block', 'body', 'buffer', 'bus', 'case',
  'cell', 'component', 'configuration', 'constant', 'disconnect', 'downto', 'else',
  'elsif', 'end', 'entity', 'exit', 'file', 'for', 'function', 'generate', 'generic',
  'group', 'guarded', 'if', 'impure', 'in', 'inertial', 'inout', 'input', 'is', 'label',
  'library', 'linkage', 'literal', 'loop', 'map', 'mod', 'module', 'nand', 'new', 'next',
  'nor', 'not', 'null', 'of', 'on', 'open', 'or', 'others', 'out', 'output', 'package',
  'port', 'postponed', 'procedure', 'process', 'pure', 'range', 'record', 'register',
  'reg', 'reject', 'rem', 'report', 'return', 'rol', 'ror', 'select', 'severity',
  'signal', 'shared', 'sla', 'sll', 'sra', 'srl', 'subtype', 'then', 'to', 'transport',
  'type', 'unaffected', 'units', 'until', 'use', 'variable', 'wait', 'when', 'while',
  'wire', 'with', 'xnor', 'xor'
];

export class FpgaNetlist {
  readonly circuitName: string;
  readonly topName: string;
  readonly ports: FpgaNetlistPort[];
  readonly nets: FpgaNet[];
  readonly cells: FpgaNetlistCell[];
  readonly diagnostics: FpgaNetlistDiagnostic[];
  readonly analysis: FpgaNetlistAnalysis;

  constructor(circuitName: string, ports: FpgaNetlistPort[], nets: FpgaNet[],
    cells: FpgaNetlistCell[], diagnostics: FpgaNetlistDiagnostic[]) {
    this.circuitName = circuitName;
    this.topName = FpgaNetlist.sanitizeIdentifier(circuitName);
    this.ports = ports.slice();
    this.nets = nets.slice();
    this.cells = cells.slice();
    this.diagnostics = diagnostics.slice();
    this.analysis = new FpgaNetlistAnalysis(cells.length, nets.length,
      ports.length, diagnostics);
  }

  /** Builds the netlist of the project's main circuit or a named circuit. */
  static build(project: CircProject, circuitName: string = ''): FpgaNetlist {
    if (project === null || project === undefined) {
      throw new Error('project must not be null');
    }
    let circuit: CircCircuit | null = null;
    if (circuitName.length > 0) {
      circuit = project.circuit(circuitName);
      if (circuit === null) {
        throw new Error('unknown circuit: ' + circuitName);
      }
    } else {
      circuit = project.mainCircuit();
      if (circuit === null && project.mainName.length === 0 &&
        project.circuits.length > 0) {
        circuit = project.circuits[0];
      }
      if (circuit === null) {
        throw new Error('unknown circuit: ' + circuitName);
      }
    }
    return FpgaNetlist.buildCircuit(project, circuit);
  }

  private static buildCircuit(project: CircProject,
    circuit: CircCircuit): FpgaNetlist {
    const diagnostics: FpgaNetlistDiagnostic[] = [];
    const libraries: Map<string, string> = FpgaNetlist.libraryTable(project);
    const kept: CircComponent[] = [];
    const keptIndex: Map<CircComponent, number> = new Map<CircComponent, number>();
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      const lib: string | null = FpgaNetlist.resolveLibrary(component, libraries);
      if (lib !== null && FpgaNetlist.isSupported(lib, component.name)) {
        keptIndex.set(component, kept.length);
        kept.push(component);
      } else {
        const displayLib: string = lib !== null ? lib :
          (component.lib.trim().length > 0 ? component.lib : '');
        diagnostics.push(new FpgaNetlistDiagnostic('error', 'UNSUPPORTED_COMPONENT',
          component.name, displayLib, component.loc.x, component.loc.y,
          'Unsupported component \'' + component.name + '\'' +
          (displayLib.length > 0 ? ' in library \'' + displayLib + '\'' : '') +
          ' at (' + component.loc.x + ',' + component.loc.y + ') in circuit \'' +
          circuit.name + '\'; skipped by FPGA netlist mapping'));
      }
    }

    const pendingPorts: FpgaPendingPort[] = [];
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      const index: number | undefined = keptIndex.get(component);
      if (index === undefined) {
        continue;
      }
      const lib: string | null = FpgaNetlist.resolveLibrary(component, libraries);
      if (lib !== 'Wiring' || component.name !== 'Pin') {
        continue;
      }
      const labelRaw: string | undefined = FpgaNetlist.attr(component, 'label');
      const label: string = labelRaw === undefined ? '' : labelRaw.trim();
      if (label.length === 0) {
        diagnostics.push(new FpgaNetlistDiagnostic('error', 'PIN_WITHOUT_LABEL',
          'Pin', 'Wiring', component.loc.x, component.loc.y,
          'Pin component at (' + component.loc.x + ',' + component.loc.y +
          ') has no label; skipped as top-level port'));
        continue;
      }
      const widthRaw: string | undefined = FpgaNetlist.attr(component, 'width');
      const width: number = FpgaNetlist.parsePositiveInt(widthRaw, 1);
      const tristateRaw: string | undefined = FpgaNetlist.attr(component, 'tristate');
      const outputRaw: string | undefined = FpgaNetlist.attr(component, 'output');
      const typeRaw: string | undefined = FpgaNetlist.attr(component, 'type');
      let direction: FpgaPinDirection = 'input';
      let outputFlag: boolean = false;
      if (FpgaNetlist.isTrue(tristateRaw)) {
        direction = 'bidir';
      } else if (FpgaNetlist.isTrue(outputRaw) ||
        (typeRaw !== undefined && typeRaw.trim().toLowerCase() === 'output')) {
        direction = 'output';
        outputFlag = true;
      }
      pendingPorts.push(new FpgaPendingPort(label, width, direction,
        outputFlag ? 'in' : 'out', index));
    }

    const ports: FpgaNetlistPort[] = [];
    const nets: FpgaNet[] = [];
    const cells: FpgaNetlistCell[] = [];
    let mapping: CircuitMappingResult | null = null;

    if (kept.length > 0 || circuit.wires.length > 0) {
      const filtered: CircCircuit = {
        name: circuit.name,
        attributes: circuit.attributes,
        components: kept,
        wires: circuit.wires.slice(),
        extraAttributes: circuit.extraAttributes,
        preservedElements: circuit.preservedElements
      };
      try {
        mapping = CircuitSimulationMapper.mapCircuit(filtered);
      } catch (error) {
        const message: string = error instanceof Error ? error.message : String(error);
        const x: number = circuit.components.length > 0 ? circuit.components[0].loc.x : 0;
        const y: number = circuit.components.length > 0 ? circuit.components[0].loc.y : 0;
        diagnostics.push(new FpgaNetlistDiagnostic('error', 'MAPPING_ERROR', '', '',
          x, y, 'Failed to map circuit \'' + circuit.name + '\': ' + message));
      }
    }

    if (mapping !== null) {
      for (let i: number = 0; i < mapping.nets.length; i++) {
        const net = mapping.nets[i];
        nets.push(new FpgaNet(net.id, net.width));
      }
      for (let i: number = 0; i < pendingPorts.length; i++) {
        const pending: FpgaPendingPort = pendingPorts[i];
        const mapped: MappedComponent | null =
          mapping.component('c' + pending.keptIndex);
        let netId: number = -1;
        if (mapped !== null && mapped.ports.length > 0) {
          netId = mapped.ports[0].netId;
        }
        ports.push(new FpgaNetlistPort(pending.name, pending.width,
          pending.direction, netId));
      }
      for (let i: number = 0; i < mapping.components.length; i++) {
        const mapped: MappedComponent = mapping.components[i];
        if (mapped.index < 0 || mapped.index >= kept.length) {
          continue;
        }
        const original: CircComponent = kept[mapped.index];
        const componentName: string = original.name;
        if (componentName === 'Pin') {
          continue;
        }
        if (componentName === 'Probe') {
          diagnostics.push(new FpgaNetlistDiagnostic('warning', 'IGNORED_PROBE',
            'Probe', 'Wiring', original.loc.x, original.loc.y,
            'Probe at (' + original.loc.x + ',' + original.loc.y +
            ') is ignored by FPGA netlist mapping'));
          continue;
        }
        if (componentName === 'Tunnel') {
          continue;
        }
        if (componentName === 'Power' || componentName === 'Ground' ||
          componentName === 'Constant') {
          const outputs: Map<string, number> = new Map<string, number>();
          let width: number = 1;
          for (let p: number = 0; p < mapped.ports.length; p++) {
            const placement: MappedPort = mapped.ports[p];
            if (placement.isOutput) {
              outputs.set('out', placement.netId);
              width = placement.width;
            }
          }
          const bits: string = FpgaNetlist.constantBits(original, width,
            componentName);
          cells.push(new FpgaNetlistCell('u' + cells.length, 'CONSTANT',
            componentName, mapped.lib, mapped.label, original.loc.x,
            original.loc.y, width, new Map<string, number>(), outputs, 0, [],
            false, bits, 'rising', [], 0, 0));
          continue;
        }
        if (componentName === 'Splitter') {
          const outputs: Map<string, number> = new Map<string, number>();
          for (let p: number = 0; p < mapped.ports.length; p++) {
            const placement: MappedPort = mapped.ports[p];
            if (placement.width <= 0 || placement.netId < 0) {
              continue;
            }
            outputs.set(placement.upstreamIndex === 0 ? 'combined' :
              'end' + placement.upstreamIndex, placement.netId);
          }
          const splitter: FpgaParsedSplitter =
            FpgaNetlist.parseSplitter(original);
          cells.push(new FpgaNetlistCell('u' + cells.length, 'SPLITTER',
            componentName, mapped.lib, mapped.label, original.loc.x,
            original.loc.y, splitter.incoming, new Map<string, number>(),
            outputs, 0, [], false, '', 'rising', splitter.bits,
            splitter.fanout, splitter.incoming));
          continue;
        }
        if (componentName === 'D Flip-Flop' || componentName === 'Register') {
          const inputs: Map<string, number> = new Map<string, number>();
          const outputs: Map<string, number> = new Map<string, number>();
          let width: number = 1;
          for (let p: number = 0; p < mapped.ports.length; p++) {
            const placement: MappedPort = mapped.ports[p];
            if (placement.width <= 0 || placement.netId < 0) {
              continue;
            }
            const portName: string = FpgaNetlist.cellPortName(componentName,
              placement.isOutput, placement.nodeIndex, placement.upstreamIndex);
            if (placement.isOutput) {
              outputs.set(portName, placement.netId);
              if (componentName === 'Register' && portName === 'q') {
                width = placement.width;
              }
            } else {
              inputs.set(portName, placement.netId);
            }
          }
          const trigger: string = FpgaNetlist.parseTrigger(original,
            diagnostics);
          const type: FpgaCellType = componentName === 'D Flip-Flop' ? 'DFF' :
            'REGISTER';
          cells.push(new FpgaNetlistCell('u' + cells.length, type,
            componentName, mapped.lib, mapped.label, original.loc.x,
            original.loc.y, componentName === 'D Flip-Flop' ? 1 : width,
            inputs, outputs, 4, [], false, '', trigger, [], 0, 0));
          continue;
        }
        const gateType: FpgaCellType | null =
          FpgaNetlist.gateType(componentName);
        if (gateType === null) {
          diagnostics.push(new FpgaNetlistDiagnostic('error',
            'UNSUPPORTED_COMPONENT', componentName, mapped.lib,
            original.loc.x, original.loc.y,
            'Unsupported mapped component \'' + componentName + '\' at (' +
            original.loc.x + ',' + original.loc.y + '); skipped'));
          continue;
        }
        const inputs: Map<string, number> = new Map<string, number>();
        const outputs: Map<string, number> = new Map<string, number>();
        let width: number = 1;
        let inputCount: number = 0;
        for (let p: number = 0; p < mapped.ports.length; p++) {
          const placement: MappedPort = mapped.ports[p];
          if (placement.width <= 0 || placement.netId < 0) {
            continue;
          }
          const portName: string = FpgaNetlist.cellPortName(componentName,
            placement.isOutput, placement.nodeIndex, placement.upstreamIndex);
          if (placement.isOutput) {
            outputs.set(portName, placement.netId);
            if (portName === 'out') {
              width = placement.width;
            }
          } else {
            inputs.set(portName, placement.netId);
            inputCount++;
          }
        }
        if (gateType === 'NOT' || gateType === 'BUFFER') {
          inputCount = 1;
        }
        const negated: boolean[] = new Array<boolean>(inputCount);
        for (let n: number = 0; n < inputCount; n++) {
          negated[n] = false;
        }
        const keyList: string[] = Object.keys(original.attributes);
        for (let k: number = 0; k < keyList.length; k++) {
          const key: string = keyList[k];
          const lower: string = key.toLowerCase();
          const match: RegExpExecArray | null = /^negate(\d+)$/.exec(lower);
          if (match === null) {
            continue;
          }
          const value: string | undefined = original.attributes[key];
          if (!FpgaNetlist.isTrue(value)) {
            continue;
          }
          const negIndex: number = parseInt(match[1], 10);
          if (negIndex >= 0 && negIndex < inputCount) {
            negated[negIndex] = true;
          }
        }
        let xorOdd: boolean = false;
        if (gateType === 'XOR' || gateType === 'XNOR') {
          const xorRaw: string | undefined = FpgaNetlist.attr(original, 'xor');
          xorOdd = xorRaw !== undefined &&
            xorRaw.trim().toLowerCase() === 'odd';
        }
        cells.push(new FpgaNetlistCell('u' + cells.length, gateType,
          componentName, mapped.lib, mapped.label, original.loc.x,
          original.loc.y, width, inputs, outputs, inputCount, negated, xorOdd,
          '', 'rising', [], 0, 0));
      }
    } else {
      for (let i: number = 0; i < pendingPorts.length; i++) {
        const pending: FpgaPendingPort = pendingPorts[i];
        ports.push(new FpgaNetlistPort(pending.name, pending.width,
          pending.direction, -1));
      }
    }

    return new FpgaNetlist(circuit.name, ports, nets, cells, diagnostics);
  }

  private static cellPortName(componentName: string, isOutput: boolean,
    nodeIndex: number, upstreamIndex: number): string {
    if (componentName === 'NOT Gate' || componentName === 'Buffer') {
      return isOutput ? 'out' : 'in';
    }
    if (componentName.endsWith('Gate')) {
      return isOutput ? 'out' : 'in' + nodeIndex;
    }
    if (componentName === 'D Flip-Flop') {
      if (isOutput) {
        return nodeIndex === 0 ? 'q' : nodeIndex === 1 ? 'qbar' : 'out';
      }
      if (nodeIndex === 0) {
        return 'd';
      }
      if (nodeIndex === 1) {
        return 'clock';
      }
      if (nodeIndex === 2) {
        return 'reset';
      }
      if (nodeIndex === 3) {
        return 'set';
      }
      return 'in' + nodeIndex;
    }
    if (componentName === 'Register') {
      if (isOutput) {
        return nodeIndex === 0 ? 'q' : 'out';
      }
      if (nodeIndex === 0) {
        return 'd';
      }
      if (nodeIndex === 1) {
        return 'clock';
      }
      if (nodeIndex === 2) {
        return 'clear';
      }
      if (nodeIndex === 3) {
        return 'enable';
      }
      return 'in' + nodeIndex;
    }
    if (componentName === 'Splitter') {
      return upstreamIndex === 0 ? 'combined' : 'end' + upstreamIndex;
    }
    if (componentName === 'Constant' || componentName === 'Power' ||
      componentName === 'Ground') {
      return 'out';
    }
    return isOutput ? 'out' : 'in' + nodeIndex;
  }

  private static parseSplitter(component: CircComponent): FpgaParsedSplitter {
    const fanoutRaw: string | undefined = FpgaNetlist.attr(component, 'fanout');
    let fanout: number = FpgaNetlist.parsePositiveInt(fanoutRaw, 2);
    if (fanout < 1) {
      fanout = 1;
    }
    if (fanout > 64) {
      fanout = 64;
    }
    const incomingRaw: string | undefined = FpgaNetlist.attr(component, 'incoming');
    const incoming: number = FpgaNetlist.parsePositiveInt(incomingRaw, 2);
    const bitEnd: number[] = FpgaNetlist.computeSplitterDistribution(fanout, incoming);
    const keys: string[] = Object.keys(component.attributes);
    for (let k: number = 0; k < keys.length; k++) {
      const key: string = keys[k].toLowerCase();
      const match: RegExpExecArray | null = /^bit(\d+)$/.exec(key);
      if (match === null) {
        continue;
      }
      const index: number = parseInt(match[1], 10);
      if (index < 0 || index >= incoming) {
        continue;
      }
      const rawValue: string | undefined = component.attributes[keys[k]];
      const raw: string = rawValue === undefined ? '' : rawValue.trim();
      if (raw.toLowerCase() === 'none') {
        bitEnd[index] = 0;
      } else {
        const parsed: number = parseInt(raw, 10);
        if (Number.isSafeInteger(parsed) && parsed >= 0 && parsed < fanout) {
          bitEnd[index] = parsed + 1;
        }
      }
    }
    const counters: number[] = new Array<number>(fanout + 1);
    for (let i: number = 0; i < counters.length; i++) {
      counters[i] = 0;
    }
    const bits: FpgaSplitterBit[] = [];
    for (let i: number = 0; i < incoming; i++) {
      const end: number = bitEnd[i];
      if (end <= 0) {
        continue;
      }
      const thread: number = counters[end];
      counters[end] = thread + 1;
      bits.push(new FpgaSplitterBit(i, end, thread));
    }
    return new FpgaParsedSplitter(incoming, fanout, bits);
  }

  private static computeSplitterDistribution(fanout: number,
    bits: number): number[] {
    const result: number[] = new Array<number>(bits);
    if (fanout >= bits) {
      for (let i: number = 0; i < bits; i++) {
        result[i] = i + 1;
      }
      return result;
    }
    const threadsPerEnd: number = Math.floor(bits / fanout);
    let endsWithExtra: number = bits % fanout;
    let curEnd: number = -1;
    let leftInEnd: number = 0;
    for (let i: number = 0; i < bits; i++) {
      if (leftInEnd === 0) {
        curEnd++;
        leftInEnd = threadsPerEnd + (endsWithExtra > 0 ? 1 : 0);
        if (endsWithExtra > 0) {
          endsWithExtra--;
        }
      }
      result[i] = curEnd + 1;
      leftInEnd--;
    }
    return result;
  }

  private static parseTrigger(component: CircComponent,
    diagnostics: FpgaNetlistDiagnostic[]): string {
    const rawValue: string | undefined = FpgaNetlist.attr(component, 'trigger');
    const raw: string = rawValue === undefined ? '' :
      rawValue.trim().toLowerCase();
    if (raw.length === 0) {
      return 'rising';
    }
    if (raw === 'falling' || raw === 'negedge' || raw === 'negative') {
      return 'falling';
    }
    if (raw === 'high' || raw === 'low' || raw === 'level') {
      diagnostics.push(new FpgaNetlistDiagnostic('warning', 'LEVEL_TRIGGER',
        component.name, 'Memory', component.loc.x, component.loc.y,
        'Level trigger \'' + raw + '\' on ' + component.name + ' at (' +
        component.loc.x + ',' + component.loc.y +
        ') is approximated as a rising edge in HDL'));
      return 'rising';
    }
    return 'rising';
  }

  private static gateType(name: string): FpgaCellType | null {
    switch (name) {
      case 'NOT Gate':
        return 'NOT';
      case 'Buffer':
        return 'BUFFER';
      case 'AND Gate':
        return 'AND';
      case 'OR Gate':
        return 'OR';
      case 'XOR Gate':
        return 'XOR';
      case 'XNOR Gate':
        return 'XNOR';
      case 'NAND Gate':
        return 'NAND';
      case 'NOR Gate':
        return 'NOR';
      default:
        return null;
    }
  }

  private static constantBits(component: CircComponent, width: number,
    componentName: string): string {
    if (componentName === 'Ground') {
      return '0'.repeat(width);
    }
    if (componentName === 'Power') {
      return '1'.repeat(width);
    }
    const raw: string | undefined = FpgaNetlist.attr(component, 'value');
    if (raw === undefined || raw.trim().length === 0) {
      return '1'.repeat(width);
    }
    let text: string = raw.trim().toLowerCase();
    let negative: boolean = false;
    if (text.startsWith('-') || text.startsWith('+')) {
      negative = text.startsWith('-');
      text = text.substring(1);
    }
    let radix: number = 10;
    if (text.startsWith('0x')) {
      radix = 16;
      text = text.substring(2);
    } else if (text.startsWith('0b')) {
      radix = 2;
      text = text.substring(2);
    } else if (text.startsWith('0') && text.length > 1) {
      radix = 8;
      text = text.substring(1);
    }
    if (text.length === 0) {
      return '1'.repeat(width);
    }
    const bits: boolean[] = new Array<boolean>(width);
    for (let i: number = 0; i < width; i++) {
      bits[i] = false;
    }
    for (let c: number = 0; c < text.length; c++) {
      const digit: number = FpgaNetlist.digitValue(text.charAt(c));
      if (digit < 0 || digit >= radix) {
        return '1'.repeat(width);
      }
      let carry: number = digit;
      for (let i: number = 0; i < width; i++) {
        const total: number = (bits[i] ? 1 : 0) * radix + carry;
        bits[i] = (total & 1) === 1;
        carry = Math.floor(total / 2);
      }
    }
    if (negative) {
      let carry: number = 1;
      for (let i: number = 0; i < width; i++) {
        const total: number = (bits[i] ? 0 : 1) + carry;
        bits[i] = (total & 1) === 1;
        carry = Math.floor(total / 2);
      }
    }
    let result: string = '';
    for (let i: number = width - 1; i >= 0; i--) {
      result += bits[i] ? '1' : '0';
    }
    return result;
  }

  private static digitValue(ch: string): number {
    if (ch >= '0' && ch <= '9') {
      return ch.charCodeAt(0) - 48;
    }
    if (ch >= 'a' && ch <= 'f') {
      return ch.charCodeAt(0) - 87;
    }
    return -1;
  }

  private static isSupported(lib: string, name: string): boolean {
    if (lib === 'Wiring') {
      return name === 'Pin' || name === 'Power' || name === 'Ground' ||
        name === 'Constant' || name === 'Splitter' || name === 'Tunnel' ||
        name === 'Probe';
    }
    if (lib === 'Gates') {
      return name === 'NOT Gate' || name === 'Buffer' ||
        name === 'AND Gate' || name === 'OR Gate' || name === 'XOR Gate' ||
        name === 'NAND Gate' || name === 'NOR Gate' || name === 'XNOR Gate';
    }
    if (lib === 'Memory') {
      return name === 'D Flip-Flop' || name === 'Register';
    }
    return false;
  }

  private static libraryTable(project: CircProject): Map<string, string> {
    const table: Map<string, string> = new Map<string, string>();
    for (let i: number = 0; i < project.libraries.length; i++) {
      const library: CircLibrary = project.libraries[i];
      const canonical: string | null = FpgaNetlist.canonicalLibrary(library.desc);
      if (canonical !== null) {
        table.set(library.name, canonical);
      } else {
        const fromName: string | null =
          FpgaNetlist.canonicalLibrary(library.name);
        if (fromName !== null) {
          table.set(library.name, fromName);
        }
      }
    }
    return table;
  }

  private static canonicalLibrary(raw: string): string | null {
    if (raw === null || raw === undefined) {
      return null;
    }
    let name: string = raw.trim();
    if (name.startsWith('#')) {
      name = name.substring(1);
    }
    name = name.toLowerCase();
    switch (name) {
      case 'wiring':
        return 'Wiring';
      case 'gates':
        return 'Gates';
      case 'memory':
        return 'Memory';
      case 'plexers':
        return 'Plexers';
      case 'arithmetic':
        return 'Arithmetic';
      case 'fparithmetic':
      case 'floatingpoint':
        return 'FPArithmetic';
      case 'i/o':
        return 'I/O';
      case 'input/output-extra':
        return 'Input/Output-Extra';
      case 'ttl':
        return 'TTL';
      case 'bfh-praktika':
      case 'bfhpraktika':
      case 'bfh':
        return 'BFH-Praktika';
      case 'soc':
      case 'systemonachip':
      case 'system-on-a-chip':
        return 'Soc';
      case 'hdl-ip':
      case 'hdlip':
      case 'hdl':
        return 'HDL-IP';
      case 'tcl':
        return 'TCL';
      default:
        return null;
    }
  }

  private static resolveLibrary(component: CircComponent,
    libraries: Map<string, string>): string | null {
    const raw: string = component.lib;
    if (raw.length > 0) {
      const fromTable: string | undefined = libraries.get(raw);
      if (fromTable !== undefined) {
        return fromTable;
      }
      const canonical: string | null = FpgaNetlist.canonicalLibrary(raw);
      if (canonical !== null) {
        return canonical;
      }
      return null;
    }
    const name: string = component.name;
    if (name === 'Pin' || name === 'Probe' || name === 'Power' ||
      name === 'Ground' || name === 'Constant' || name === 'Splitter' ||
      name === 'Tunnel') {
      return 'Wiring';
    }
    if (name.endsWith('Gate') || name === 'Buffer') {
      return 'Gates';
    }
    if (name === 'D Flip-Flop' || name === 'Register') {
      return 'Memory';
    }
    return null;
  }

  private static attr(component: CircComponent, name: string): string | undefined {
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === name.toLowerCase()) {
        return component.attributes[keys[i]];
      }
    }
    return undefined;
  }

  private static isTrue(value: string | undefined): boolean {
    return value !== undefined && value.trim().toLowerCase() === 'true';
  }

  private static parsePositiveInt(value: string | undefined,
    defaultValue: number): number {
    if (value === undefined || value.trim().length === 0) {
      return defaultValue;
    }
    if (!/^[0-9]+$/.test(value.trim())) {
      return defaultValue;
    }
    const parsed: number = parseInt(value.trim(), 10);
    if (!Number.isSafeInteger(parsed) || parsed < 1) {
      return defaultValue;
    }
    return parsed;
  }

  /** Sanitizes a circuit/port label into a legal VHDL/Verilog identifier stem. */
  static sanitizeIdentifier(raw: string): string {
    const text: string = raw === null || raw === undefined ? '' : raw.trim();
    let result: string = '';
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      const code: number = ch.charCodeAt(0);
      if ((code >= 48 && code <= 57) || (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122) || ch === '_') {
        result += ch;
      } else {
        result += '_';
      }
    }
    while (result.indexOf('__') >= 0) {
      result = result.replace('__', '_');
    }
    if (result.length === 0) {
      result = 'unnamed';
    }
    if (result.charCodeAt(0) >= 48 && result.charCodeAt(0) <= 57) {
      result = '_' + result;
    }
    if (FPGA_NETLIST_RESERVED.indexOf(result.toLowerCase()) >= 0) {
      result = result + '_sig';
    }
    return result;
  }

  toString(): string {
    return 'FpgaNetlist{top=' + this.topName + ', ports=' + this.ports.length +
      ', nets=' + this.nets.length + ', cells=' + this.cells.length +
      ', unsupported=' + this.analysis.unsupported.length + '}';
  }
}

export function buildFpgaNetlist(project: CircProject,
  circuitName: string = ''): FpgaNetlist {
  return FpgaNetlist.build(project, circuitName);
}
