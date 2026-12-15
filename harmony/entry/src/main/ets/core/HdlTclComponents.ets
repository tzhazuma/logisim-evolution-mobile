/**
 * Logisim Mobile - HDL-IP and TCL library models.
 *
 * Covers the four upstream components in:
 *   HDL-IP  VHDL Entity       (com.cburch.logisim.std.hdl.VhdlEntityComponent)
 *           BLIF Component    (com.cburch.logisim.std.hdl.BlifCircuitComponent)
 *   TCL     TCL REDS console  (com.cburch.logisim.std.tcl.TclConsoleReds)
 *           TCL generic       (com.cburch.logisim.std.tcl.TclGeneric)
 *
 * Upstream references (commit 0fbe8f35fdbc5f5eed3912439974052b9d721d69):
 *   std/hdl/{HdlLibrary,HdlCircuitComponent,HdlContentAttribute,
 *            VhdlEntityComponent,VhdlEntityAttributes,VhdlContentComponent,
 *            VhdlParser,BlifCircuitComponent,BlifCircuitAttributes,
 *            BlifContentComponent,BlifParser,DenseLogicCircuit,
 *            DenseLogicCircuitBuilder,GenericInterfaceComponent}.java
 *   std/tcl/{TclLibrary,TclComponent,TclComponentAttributes,TclConsoleReds,
 *            TclGeneric,TclGenericAttributes,TclVhdlEntityContent,TclWrapper}.java
 *
 * Attribute names and serialization:
 *   VHDL Entity   content, label, labelFont, labelVisibility, vhdlSimName (hidden, not saved)
 *   BLIF Component content, label, labelFont, labelVisibility
 *   TCL REDS      filePath, label, labelFont
 *   TCL generic   filePath, content, label, labelFont
 * Content is serialized verbatim (upstream Attribute.toStandardString returns
 * HdlContent.getContent()). Upstream VHDL/BLIF compare() ignores line-ending
 * differences by replacing CR/LF runs with a space; normalizeHdlContent()
 * implements the same rule for equality checks.
 *
 * Ports follow GenericInterfaceComponent / TclComponent:
 *   inputs at dx=0, outputs at dx=140, dy = 10 * localIndex + 40,
 *   port order = inputs first, then outputs, tooltip = declared port name.
 *   VHDL Entity sets requiresGlobalClock=true upstream; it does not add a
 *   hidden port, software feeds the top-level clock through the FPGA flow.
 *   TCL components use the explicit input port named "sysclk_i" for ticks.
 *
 * Simulation contracts:
 *   BLIF          combinational .names truth-table subset via BlifModel
 *                 (.model/.inputs/.outputs/.names/.end, comments, line
 *                 continuation, 0/1/X outputs with default 0 and four-state
 *                 unknown/error propagation, multi-output
 *                 nodes, intermediate nets). Sequential .latch and
 *                 hierarchical .subckt are explicitly rejected.
 *   VHDL Entity   interface parser + combinational port model. Behavioural
 *                 evaluation is delegated to an explicit VhdlSimulationService
 *                 (Modelsim/Questa style). Without a running service outputs
 *                 stay UNKNOWN and lastError reports vhdlSimulationNotEnabled.
 *   TCL           never spawns tclsh or any OS process. The state owns a
 *                 RestrictedTclConsole (safe whitelist commands + upstream wire
 *                 protocol) and accepts an explicit TclProtocolService; the
 *                 TclExternalServiceAdapter bridges a host-provided socket /
 *                 remote process using the same message protocol. A bounded
 *                 TclExecutionService (backed by TclInterpreter) provides the
 *                 controlled script execution API with port-variable mapping,
 *                 command/recursion/output budgets and a bounded history ring;
 *                 inline scripts run through it on new clock ticks and callers
 *                 can execute script lines directly via executeScript().
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { MAX_WIDTH, Sig, Value } from './Value';
import { BlifModel, BlifPort } from './BlifModel';
import { TclInterpreter, TclOptions, TclResult } from './TclInterpreter';

/* -------------------------------------------------------------------------- */
/* Upstream templates                                                          */
/* -------------------------------------------------------------------------- */

export const VHDL_TEMPLATE: string =
  '--------------------------------------------------------------------------------\n' +
  '-- HEIG-VD, institute REDS, 1400 Yverdon-les-Bains\n' +
  '-- Project :\n' +
  '-- File    :\n' +
  '-- Autor   :\n' +
  '-- Date    :\n' +
  '--\n' +
  '--------------------------------------------------------------------------------\n' +
  '-- Description :\n' +
  '--\n' +
  '--------------------------------------------------------------------------------\n' +
  '\n' +
  'library ieee;\n' +
  '  use ieee.std_logic_1164.all;\n' +
  '  --use ieee.numeric_std.all;\n' +
  '\n' +
  'entity VHDL_Component is\n' +
  '  port(\n' +
  '  ------------------------------------------------------------------------------\n' +
  '  --Insert input ports below\n' +
  '    horloge_i  : in  std_logic;                    -- input bit example\n' +
  '    val_i      : in  std_logic_vector(3 downto 0); -- input vector example\n' +
  '  ------------------------------------------------------------------------------\n' +
  '  --Insert output ports below\n' +
  '    max_o      : out std_logic;                    -- output bit example\n' +
  '    cpt_o      : out std_logic_vector(3 downto 0)  -- output vector example\n' +
  '    );\n' +
  'end VHDL_Component;\n' +
  '\n' +
  '--------------------------------------------------------------------------------\n' +
  '--Complete your VHDL description below\n' +
  'architecture type_architecture of VHDL_Component is\n' +
  '\n' +
  '\n' +
  'begin\n' +
  '\n' +
  '\n' +
  'end type_architecture;\n';

export const TCL_ENTITY_TEMPLATE: string =
  'library ieee;\n' +
  'use ieee.std_logic_1164.all;\n' +
  '\n' +
  'entity TCL_Generic is\n' +
  '  port(\n' +
  '    --Insert input ports below\n' +
  '    horloge_i  : in  std_logic;                    -- input bit example\n' +
  '    val_i      : in  std_logic_vector(3 downto 0); -- input vector example\n' +
  '\n' +
  '\t  --Insert output ports below\n' +
  '    max_o      : out std_logic;                    -- output bit example\n' +
  '    cpt_o      : out std_logic_Vector(3 downto 0)  -- output vector example\n' +
  '  );\n' +
  'end TCL_Generic;\n';

export const BLIF_TEMPLATE: string =
  '# Combinational BLIF subset.\n' +
  '# Supported commands: .model, .inputs, .outputs, .names, .end.\n' +
  '# .names truth tables use "-" input don\'t-care, 0/1/X output bits\n' +
  '# and default to 0 when no row matches.\n' +
  '# Comments start with # and a trailing \\ continues the line.\n' +
  '# Sequential .latch and hierarchical .subckt are rejected.\n' +
  '\n' +
  '# The value of the .model statement is used as the model name.\n' +
  '.model lightswitch\n' +
  '.inputs button reset\n' +
  '.outputs light_out\n' +
  '\n' +
  '.names button light_inv\n' +
  '0 1\n' +
  '.names light_inv reset light_out\n' +
  '10 1\n' +
  '.end\n';

/* -------------------------------------------------------------------------- */
/* Common port / definition / state types                                      */
/* -------------------------------------------------------------------------- */

export const HDL_TCL_PORT_INPUT: string = 'input';
export const HDL_TCL_PORT_OUTPUT: string = 'output';

export const HDL_TCL_WIDTH: number = 140;
export const HDL_TCL_HEIGHT: number = 40;
export const HDL_TCL_PORT_GAP: number = 10;

export const DEFAULT_LABEL_FONT: string = 'SansSerif plain 12';

/** One port of a built HDL/TCL component, in upstream logical port order. */
export class HdlTclPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly isOutput: boolean;
  readonly isInput: boolean;
  readonly index: number;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;
  readonly delay: number;
  readonly toolTip: string;

  constructor(name: string, direction: string, width: number, dx: number, dy: number,
    index: number, nodeIndex: number, delay: number = MIN_DELAY) {
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.isOutput = direction === HDL_TCL_PORT_OUTPUT;
    this.isInput = !this.isOutput;
    this.index = index;
    this.upstreamIndex = index;
    this.nodeIndex = nodeIndex;
    this.delay = delay;
    this.toolTip = name;
  }
}

/** Base class for HDL/TCL evaluator states. */
export abstract class HdlTclState implements Evaluator {
  readonly kind: string;
  lastError: string | null = null;

  constructor(kind: string) {
    this.kind = kind;
  }

  abstract evaluate(node: ComponentNode, inputs: Value[]): Value[];
}

/** A built HDL/TCL component: node, port descriptions and live state. */
export class HdlTclDefinition {
  readonly componentName: string;
  readonly componentId: string;
  readonly library: string;
  readonly category: string;
  readonly requiresGlobalClock: boolean;
  readonly clockPortName: string;
  readonly node: ComponentNode;
  readonly ports: HdlTclPortDefinition[];
  readonly state: HdlTclState;
  readonly attributes: Record<string, string>;

  constructor(componentName: string, componentId: string, library: string, category: string,
    requiresGlobalClock: boolean, clockPortName: string, node: ComponentNode,
    ports: HdlTclPortDefinition[], state: HdlTclState, attributes: Record<string, string>) {
    this.componentName = componentName;
    this.componentId = componentId;
    this.library = library;
    this.category = category;
    this.requiresGlobalClock = requiresGlobalClock;
    this.clockPortName = clockPortName;
    this.node = node;
    this.ports = ports.slice();
    this.state = state;
    this.attributes = attributes;
  }

  inputPorts(): HdlTclPortDefinition[] {
    const out: HdlTclPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isInput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  outputPorts(): HdlTclPortDefinition[] {
    const out: HdlTclPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  port(name: string): HdlTclPortDefinition | null {
    const lower: string = name.toLowerCase();
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name || this.ports[i].name.toLowerCase() === lower) {
        return this.ports[i];
      }
    }
    return null;
  }

  evaluate(inputs: Value[]): Value[] {
    return this.node.evaluate(inputs);
  }

  /** TCL component state, or null for VHDL/BLIF definitions. */
  tclState(): TclComponentState | null {
    return this.state instanceof TclComponentState ? this.state : null;
  }

  /**
   * Executes a script through the bounded Tcl controlled execution service using the
   * component's current inputs (or explicit inputs), publishing outputs on success.
   * Returns null for non-TCL components.
   */
  executeTcl(script: string, inputs: Map<string, Value> | null = null): TclExecutionResult | null {
    const tcl: TclComponentState | null = this.tclState();
    if (tcl === null) {
      return null;
    }
    return tcl.executeScript(script, inputs);
  }

  setTclVariable(name: string, value: string): void {
    const tcl: TclComponentState | null = this.tclState();
    if (tcl !== null) {
      tcl.setTclVariable(name, value);
    }
  }

  getTclVariable(name: string): string {
    const tcl: TclComponentState | null = this.tclState();
    return tcl === null ? '' : tcl.getTclVariable(name);
  }

  content(): string {
    if (this.state instanceof VhdlEntityState) {
      return this.state.content.getContent();
    }
    if (this.state instanceof BlifComponentState) {
      return this.state.content.getContent();
    }
    if (this.state instanceof TclComponentState) {
      return this.state.content === null ? '' : this.state.content.getContent();
    }
    return '';
  }

  serializedAttributes(): Record<string, string> {
    return serializeHdlTclAttributes(this);
  }
}

/** Normalizes line endings the same way upstream HdlContent.compare() does. */
export function normalizeHdlContent(content: string): string {
  return content.replace(/\r\n|\r|\n/g, ' ');
}

export function hdlContentEquals(left: string, right: string): boolean {
  return normalizeHdlContent(left) === normalizeHdlContent(right);
}

/* -------------------------------------------------------------------------- */
/* VHDL interface parser                                                       */
/* -------------------------------------------------------------------------- */

export class ParsedHdlPort {
  readonly name: string;
  readonly direction: string;
  readonly width: number;

  constructor(name: string, direction: string, width: number) {
    this.name = name;
    this.direction = direction;
    this.width = width;
  }
}

export class VhdlContent {
  readonly content: string;
  readonly name: string;
  readonly libraries: string;
  readonly architecture: string;
  readonly inputs: ParsedHdlPort[];
  readonly outputs: ParsedHdlPort[];

  private constructor(content: string, name: string, libraries: string, architecture: string,
    inputs: ParsedHdlPort[], outputs: ParsedHdlPort[]) {
    this.content = content;
    this.name = name;
    this.libraries = libraries;
    this.architecture = architecture;
    this.inputs = inputs;
    this.outputs = outputs;
  }

  static parse(source: string): VhdlContent {
    if (typeof source !== 'string') {
      throw new Error('emptySourceException');
    }
    const cleaned: string = VhdlContent.removeComments(source).trim();
    const entityRe: RegExp =
      /\s*entity\s+(\w+)\s+is\s+([\s\S]*?end)\s+(\w+)\s*;/gi;
    let match: RegExpExecArray | null = entityRe.exec(cleaned);
    if (match === null) {
      throw new Error('CannotFindEntityException');
    }
    const firstMatch: RegExpExecArray = match;
    const firstIndex: number = match.index;
    const firstLength: number = match[0].length;
    const entityName: string = firstMatch[1];
    const endName: string = firstMatch[3];
    const entityBody: string = firstMatch[2];
    let count: number = 1;
    match = entityRe.exec(cleaned);
    while (match !== null) {
      count++;
      match = entityRe.exec(cleaned);
    }
    if (count > 1) {
      throw new Error('duplicatedEntityException');
    }
    if (entityName !== endName) {
      throw new Error('CannotFindEntityException');
    }

    const inputs: ParsedHdlPort[] = [];
    const outputs: ParsedHdlPort[] = [];
    VhdlContent.parsePorts(entityBody, inputs, outputs);

    const before: string = cleaned.substring(0, firstIndex);
    const after: string = cleaned.substring(firstIndex + firstLength);
    const libraries: string = VhdlContent.parseLibraries(before);
    let architecture: string = '';
    const archMatch: RegExpExecArray | null = /architecture[\s\S]*/i.exec(after);
    if (archMatch !== null) {
      architecture = archMatch[0].trim();
    }
    return new VhdlContent(source, entityName, libraries, architecture, inputs, outputs);
  }

  static createDefault(): VhdlContent {
    return VhdlContent.parse(VHDL_TEMPLATE);
  }

  static createTclGenericDefault(): VhdlContent {
    return VhdlContent.parse(TCL_ENTITY_TEMPLATE);
  }

  getContent(): string {
    return this.content;
  }

  getName(): string {
    return this.name;
  }

  getInputs(): ParsedHdlPort[] {
    return this.inputs.slice();
  }

  getOutputs(): ParsedHdlPort[] {
    return this.outputs.slice();
  }

  getLibraries(): string {
    return this.libraries;
  }

  getArchitecture(): string {
    return this.architecture;
  }

  compare(value: string): boolean {
    return hdlContentEquals(this.content, value);
  }

  private static removeComments(source: string): string {
    let text: string = source;
    let from: number = text.indexOf('--');
    while (from !== -1) {
      let to: number = text.length;
      const lf: number = text.indexOf('\n', from);
      const cr: number = text.indexOf('\r', from);
      if (lf !== -1 && lf < to) {
        to = lf;
      }
      if (cr !== -1 && cr < to) {
        to = cr;
      }
      text = text.substring(0, from) + text.substring(to);
      from = text.indexOf('--', from);
    }
    return text;
  }

  private static parseLibraries(source: string): string {
    let result: string = '';
    const libRe: RegExp = /\s*library\s+\w+\s*;/gi;
    const useRe: RegExp = /\s*use\s+\S+\s*;/gi;
    let m: RegExpExecArray | null = libRe.exec(source);
    while (m !== null) {
      result += m[0].trim().replace(/\s+/g, ' ') + '\n';
      m = libRe.exec(source);
    }
    m = useRe.exec(source);
    while (m !== null) {
      result += m[0].trim().replace(/\s+/g, ' ') + '\n';
      m = useRe.exec(source);
    }
    return result;
  }

  private static parsePorts(body: string, inputs: ParsedHdlPort[],
    outputs: ParsedHdlPort[]): void {
    const portsRe: RegExp = /\s*port\s*[(]([\s\S]*)[)]\s*;\s*end/i;
    const m: RegExpExecArray | null = portsRe.exec(body);
    if (m === null) {
      return;
    }
    const portsText: string = m[1];
    const statements: string[] = portsText.split(';');
    for (let i: number = 0; i < statements.length; i++) {
      const statement: string = statements[i].trim();
      if (statement.length === 0) {
        continue;
      }
      const colon: number = statement.indexOf(':');
      if (colon === -1) {
        throw new Error('portDeclarationException');
      }
      const namesText: string = statement.substring(0, colon);
      const typeText: string = statement.substring(colon + 1);
      const names: string[] = [];
      const rawNames: string[] = namesText.split(',');
      for (let j: number = 0; j < rawNames.length; j++) {
        const rawName: string = rawNames[j].trim();
        const nameMatch: RegExpExecArray | null = /^(\w+)$/.exec(rawName);
        if (nameMatch === null) {
          if (rawNames.length > 1) {
            throw new Error('multiplePortsDeclarationException');
          }
          throw new Error('portDeclarationException');
        }
        names.push(nameMatch[1]);
      }
      if (names.length === 0) {
        throw new Error('portDeclarationException');
      }

      let width: number = 1;
      let direction: string = '';
      const vectorMatch: RegExpExecArray | null =
        /^\s*(\w+)\s+std_logic_vector\s*\(\s*(\d+)\s+downto\s+(\d+)\s*\)/i.exec(typeText);
      if (vectorMatch !== null) {
        direction = VhdlContent.normalizeDirection(vectorMatch[1]);
        const msb: number = Number.parseInt(vectorMatch[2], 10);
        const lsb: number = Number.parseInt(vectorMatch[3], 10);
        width = msb - lsb + 1;
        if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
          throw new Error('vectorDeclarationException');
        }
      } else {
        const lineMatch: RegExpExecArray | null =
          /^\s*(\w+)\s+std_logic\b/i.exec(typeText);
        if (lineMatch === null) {
          if (typeText.toLowerCase().indexOf('std_logic_vector') !== -1) {
            throw new Error('vectorDeclarationException');
          }
          throw new Error('lineDeclarationException');
        }
        direction = VhdlContent.normalizeDirection(lineMatch[1]);
        width = 1;
      }

      for (let j: number = 0; j < names.length; j++) {
        const port: ParsedHdlPort = new ParsedHdlPort(names[j], direction, width);
        if (direction === HDL_TCL_PORT_INPUT) {
          inputs.push(port);
        } else {
          outputs.push(port);
        }
      }
    }
  }

  private static normalizeDirection(raw: string): string {
    const dir: string = raw.toLowerCase();
    if (dir === 'in') {
      return HDL_TCL_PORT_INPUT;
    }
    if (dir === 'out' || dir === 'inout') {
      // Upstream VhdlParser maps inout to Port.OUTPUT (only in maps to inputs).
      return HDL_TCL_PORT_OUTPUT;
    }
    throw new Error('invalidTypeException');
  }
}

/* -------------------------------------------------------------------------- */
/* BLIF model wrapper, dense circuit compatibility types and evaluator state   */
/* BLIF Component uses BlifModel (.names combinational subset); legacy dense   */
/* circuit types remain for API compatibility, not as a BLIF feature promise.  */
/* -------------------------------------------------------------------------- */

export class DenseLogicCircuit {
  static readonly LEV_NONE: number = 0;
  static readonly LEV_LOW: number = 1;
  static readonly LEV_HIGH: number = 2;
  static readonly LEV_ERR: number = 3;
  static readonly LEV_COUNT: number = 4;

  static readonly GATE_BUS: number = 0;
  static readonly GATE_TRIS: number = 1;
  static readonly GATE_TRISI: number = 2;
  static readonly GATE_AND: number = 3;
  static readonly GATE_OR: number = 4;
  static readonly GATE_XOR: number = 5;
  static readonly GATE_NAND: number = 6;
  static readonly GATE_NOR: number = 7;
  static readonly GATE_NXOR: number = 8;
  static readonly GATE_ANDNOT: number = 9;
  static readonly GATE_ORNOT: number = 10;

  static readonly SQOP_DFF: number = 0;
  static readonly SQOP_LATCH: number = 1;

  readonly cellCount: number;
  readonly gateCount: number;
  readonly symbolTable: Map<string, number>;

  private readonly cellPull: number[];
  private readonly cellUpdateNotifiesGate: number[][];
  private readonly updateQueueSize: number;
  private readonly auxDataSize: number;
  private readonly gateTypes: number[];
  private readonly gateCellA: number[];
  private readonly gateCellB: number[];
  private readonly gateCellO: number[];
  private readonly sequentialScript: number[];

  constructor(cellPull: number[], cellUpdateNotifiesGate: number[][], gateTypes: number[],
    gateCellA: number[], gateCellB: number[], gateCellO: number[], sequentialScript: number[],
    seqDataSize: number, symbolTable: Map<string, number>) {
    this.cellCount = cellPull.length;
    this.cellPull = cellPull.slice();
    this.cellUpdateNotifiesGate = cellUpdateNotifiesGate;
    this.gateCount = gateTypes.length;
    this.gateTypes = gateTypes.slice();
    this.gateCellA = gateCellA.slice();
    this.gateCellB = gateCellB.slice();
    this.gateCellO = gateCellO.slice();
    this.sequentialScript = sequentialScript.slice();
    this.updateQueueSize = this.gateCount + 1;
    this.auxDataSize = this.updateQueueSize + seqDataSize;
    this.symbolTable = symbolTable;
  }

  newCells(): number[] {
    return this.cellPull.slice();
  }

  newAuxData(): number[] {
    const data: number[] = new Array<number>(this.auxDataSize);
    for (let i: number = 0; i < data.length; i++) {
      data[i] = 0;
    }
    if (this.gateCount !== 0) {
      for (let i: number = 0; i < this.gateCount - 1; i++) {
        data[i] = i + 1;
      }
      data[this.gateCount - 1] = -1;
      data[this.gateCount] = 0;
    } else {
      data[this.gateCount] = -1;
    }
    return data;
  }

  simulate(cells: number[], auxData: number[]): void {
    this.simulateCombinatorial(cells, auxData);
    this.simulateSequential(cells, auxData);
    this.simulateCombinatorial(cells, auxData);
  }

  setCell(cell: number, level: number, cells: number[], auxData: number[]): void {
    if (cell < 0 || cell >= cells.length) {
      return;
    }
    if (cells[cell] === level) {
      return;
    }
    cells[cell] = level;
    const list: number[] = this.cellUpdateNotifiesGate[cell];
    for (let i: number = 0; i < list.length; i++) {
      const gate: number = list[i];
      if (auxData[gate] === -1) {
        auxData[gate] = auxData[this.gateCount];
        auxData[this.gateCount] = gate;
      }
    }
  }

  private simulateCombinatorial(cells: number[], auxData: number[]): void {
    let maxIterationCount: number = this.gateCount * this.gateCount;
    while (maxIterationCount > 0) {
      maxIterationCount--;
      const gate: number = auxData[this.gateCount];
      if (gate === -1) {
        break;
      }
      auxData[this.gateCount] = auxData[gate];
      auxData[gate] = -1;
      const va: number = cells[this.gateCellA[gate]];
      const vb: number = cells[this.gateCellB[gate]];
      let vo: number = DenseLogicCircuit.LEV_NONE;
      const type: number = this.gateTypes[gate];
      if (type === DenseLogicCircuit.GATE_BUS) {
        vo = va | vb;
      } else if (type === DenseLogicCircuit.GATE_TRIS) {
        if (vb === DenseLogicCircuit.LEV_HIGH) {
          vo = va;
        }
      } else if (type === DenseLogicCircuit.GATE_TRISI) {
        if (vb !== DenseLogicCircuit.LEV_HIGH) {
          vo = va;
        }
      } else if (type === DenseLogicCircuit.GATE_AND) {
        vo = (va === DenseLogicCircuit.LEV_HIGH && vb === DenseLogicCircuit.LEV_HIGH) ?
          DenseLogicCircuit.LEV_HIGH : DenseLogicCircuit.LEV_LOW;
      } else if (type === DenseLogicCircuit.GATE_OR) {
        vo = (va === DenseLogicCircuit.LEV_HIGH || vb === DenseLogicCircuit.LEV_HIGH) ?
          DenseLogicCircuit.LEV_HIGH : DenseLogicCircuit.LEV_LOW;
      } else if (type === DenseLogicCircuit.GATE_XOR) {
        vo = ((va === DenseLogicCircuit.LEV_HIGH) !== (vb === DenseLogicCircuit.LEV_HIGH)) ?
          DenseLogicCircuit.LEV_HIGH : DenseLogicCircuit.LEV_LOW;
      } else if (type === DenseLogicCircuit.GATE_NAND) {
        vo = (va === DenseLogicCircuit.LEV_HIGH && vb === DenseLogicCircuit.LEV_HIGH) ?
          DenseLogicCircuit.LEV_LOW : DenseLogicCircuit.LEV_HIGH;
      } else if (type === DenseLogicCircuit.GATE_NOR) {
        vo = (va === DenseLogicCircuit.LEV_HIGH || vb === DenseLogicCircuit.LEV_HIGH) ?
          DenseLogicCircuit.LEV_LOW : DenseLogicCircuit.LEV_HIGH;
      } else if (type === DenseLogicCircuit.GATE_NXOR) {
        vo = ((va === DenseLogicCircuit.LEV_HIGH) !== (vb === DenseLogicCircuit.LEV_HIGH)) ?
          DenseLogicCircuit.LEV_LOW : DenseLogicCircuit.LEV_HIGH;
      } else if (type === DenseLogicCircuit.GATE_ANDNOT) {
        vo = (va === DenseLogicCircuit.LEV_HIGH && vb !== DenseLogicCircuit.LEV_HIGH) ?
          DenseLogicCircuit.LEV_HIGH : DenseLogicCircuit.LEV_LOW;
      } else if (type === DenseLogicCircuit.GATE_ORNOT) {
        vo = (va === DenseLogicCircuit.LEV_HIGH || vb !== DenseLogicCircuit.LEV_HIGH) ?
          DenseLogicCircuit.LEV_HIGH : DenseLogicCircuit.LEV_LOW;
      } else {
        throw new Error('invalid gate opcode ' + type);
      }
      const outCell: number = this.gateCellO[gate];
      if (vo === DenseLogicCircuit.LEV_NONE) {
        vo = this.cellPull[outCell];
      }
      if (vo !== cells[outCell]) {
        cells[outCell] = vo;
        const list: number[] = this.cellUpdateNotifiesGate[outCell];
        for (let i: number = 0; i < list.length; i++) {
          const nextGate: number = list[i];
          if (auxData[nextGate] === -1) {
            auxData[nextGate] = auxData[this.gateCount];
            auxData[this.gateCount] = nextGate;
          }
        }
      }
    }
  }

  private simulateSequential(cells: number[], auxData: number[]): void {
    let ptr: number = 0;
    while (ptr < this.sequentialScript.length) {
      const seqType: number = this.sequentialScript[ptr];
      ptr++;
      if (seqType === DenseLogicCircuit.SQOP_DFF) {
        const d: number = this.sequentialScript[ptr];
        ptr++;
        const c: number = this.sequentialScript[ptr];
        ptr++;
        const q: number = this.sequentialScript[ptr];
        ptr++;
        const x: number = this.updateQueueSize + this.sequentialScript[ptr];
        ptr++;
        const xvOld: number = auxData[x];
        const xvNew: number = cells[c];
        auxData[x] = xvNew;
        let newValueSrc: number = q;
        if (xvNew === DenseLogicCircuit.LEV_HIGH && xvNew !== xvOld) {
          newValueSrc = d;
        }
        const newValue: number = cells[newValueSrc] === DenseLogicCircuit.LEV_HIGH ?
          DenseLogicCircuit.LEV_HIGH : DenseLogicCircuit.LEV_LOW;
        if (cells[q] !== newValue) {
          cells[q] = newValue;
          const list: number[] = this.cellUpdateNotifiesGate[q];
          for (let i: number = 0; i < list.length; i++) {
            const gate: number = list[i];
            if (auxData[gate] === -1) {
              auxData[gate] = auxData[this.gateCount];
              auxData[this.gateCount] = gate;
            }
          }
        }
      } else if (seqType === DenseLogicCircuit.SQOP_LATCH) {
        const d: number = this.sequentialScript[ptr];
        ptr++;
        const e: number = this.sequentialScript[ptr];
        ptr++;
        const q: number = this.sequentialScript[ptr];
        ptr++;
        if (cells[e] === DenseLogicCircuit.LEV_HIGH) {
          const newValue: number = cells[d] === DenseLogicCircuit.LEV_HIGH ?
            DenseLogicCircuit.LEV_HIGH : DenseLogicCircuit.LEV_LOW;
          if (cells[q] !== newValue) {
            cells[q] = newValue;
            const list: number[] = this.cellUpdateNotifiesGate[q];
            for (let i: number = 0; i < list.length; i++) {
              const gate: number = list[i];
              if (auxData[gate] === -1) {
                auxData[gate] = auxData[this.gateCount];
                auxData[this.gateCount] = gate;
              }
            }
          }
        }
      } else {
        throw new Error('invalid seq. opcode ' + seqType);
      }
    }
  }
}

class DenseGateInfo {
  readonly type: number;
  readonly index: number;
  pinA: DenseCellInfo;
  pinB: DenseCellInfo;
  pinOutput: DenseCellInfo | null = null;

  constructor(index: number, type: number, a: DenseCellInfo, b: DenseCellInfo) {
    this.index = index;
    this.type = type;
    this.pinA = a;
    this.pinB = b;
    a.notifiesTheseGates.add(index);
    b.notifiesTheseGates.add(index);
  }

  setPinB(b: DenseCellInfo): void {
    if (this.pinA !== this.pinB) {
      this.pinB.notifiesTheseGates.delete(this.index);
    }
    this.pinB = b;
    this.pinB.notifiesTheseGates.add(this.index);
  }

  setOutput(cell: DenseCellInfo | null): DenseGateInfo {
    if (this.pinOutput !== null) {
      this.pinOutput.currentDrivingGate = null;
      this.pinOutput = null;
    }
    if (cell !== null) {
      if (cell.externallyDriven) {
        throw new Error('Cannot set driving gate for an externally driven cell!');
      }
      if (cell.currentDrivingGate !== null) {
        throw new Error('setOutput does not insert bus gates automatically!');
      }
      cell.currentDrivingGate = this;
    }
    this.pinOutput = cell;
    return this;
  }
}

class DenseCellInfo {
  readonly index: number;
  currentDrivingGate: DenseGateInfo | null = null;
  externallyDriven: boolean;
  pull: number = DenseLogicCircuit.LEV_NONE;
  readonly notifiesTheseGates: Set<number> = new Set<number>();

  constructor(index: number, ext: boolean) {
    this.index = index;
    this.externallyDriven = ext;
  }
}

export class DenseLogicCircuitBuilder {
  private readonly gates: DenseGateInfo[] = [];
  private readonly cells: DenseCellInfo[] = [];
  private readonly seqScript: number[] = [];
  readonly symbolTable: Map<string, number> = new Map<string, number>();
  private seqDataSize: number = 0;

  constructor() {
    for (let i: number = 0; i < DenseLogicCircuit.LEV_COUNT; i++) {
      const ci: DenseCellInfo = new DenseCellInfo(i, true);
      ci.pull = i;
      this.cells.push(ci);
    }
  }

  attachGate(gateType: number, a: number, b: number, o: number): void {
    const outCellInfo: DenseCellInfo = this.cells[o];
    const oldGate: DenseGateInfo | null = outCellInfo.currentDrivingGate;
    if (oldGate !== null) {
      if (oldGate.pinA === oldGate.pinB && oldGate.type === DenseLogicCircuit.GATE_BUS) {
        if (a === b && gateType === DenseLogicCircuit.GATE_BUS) {
          oldGate.setPinB(this.cells[b]);
        } else {
          const newGateOut: DenseCellInfo = this.addCellInternal(false);
          this.addGate(gateType, this.cells[a], this.cells[b]).setOutput(newGateOut);
          oldGate.setPinB(newGateOut);
        }
      } else {
        const oldGateOut: DenseCellInfo = this.addCellInternal(false);
        oldGate.setOutput(oldGateOut);
        if (a === b && gateType === DenseLogicCircuit.GATE_BUS) {
          this.addGate(DenseLogicCircuit.GATE_BUS, oldGateOut, this.cells[a])
            .setOutput(outCellInfo);
        } else {
          const newGateOut: DenseCellInfo = this.addCellInternal(false);
          this.addGate(gateType, this.cells[a], this.cells[b]).setOutput(newGateOut);
          this.addGate(DenseLogicCircuit.GATE_BUS, oldGateOut, newGateOut)
            .setOutput(outCellInfo);
        }
      }
    } else {
      this.addGate(gateType, this.cells[a], this.cells[b]).setOutput(outCellInfo);
    }
  }

  attachBuffer(from: number, to: number): void {
    this.attachGate(DenseLogicCircuit.GATE_BUS, from, from, to);
  }

  addCell(ext: boolean): number {
    return this.addCellInternal(ext).index;
  }

  setCellPull(cell: number, pull: number): void {
    this.cells[cell].pull = pull;
  }

  addDff(c: number, d: number): number {
    const q: number = this.addCellInternal(true).index;
    const x: number = this.seqDataSize;
    this.seqDataSize++;
    this.seqScript.push(DenseLogicCircuit.SQOP_DFF);
    this.seqScript.push(d);
    this.seqScript.push(c);
    this.seqScript.push(q);
    this.seqScript.push(x);
    this.setCellPull(q, DenseLogicCircuit.LEV_LOW);
    return q;
  }

  addDffsr(c: number, d: number, s: number, r: number): number {
    const q: number = this.addCellInternal(true).index;
    const xc: number = this.seqDataSize;
    this.seqDataSize++;
    this.seqScript.push(DenseLogicCircuit.SQOP_DFF);
    this.seqScript.push(d);
    this.seqScript.push(c);
    this.seqScript.push(q);
    this.seqScript.push(xc);
    this.seqScript.push(DenseLogicCircuit.SQOP_LATCH);
    this.seqScript.push(DenseLogicCircuit.LEV_HIGH);
    this.seqScript.push(s);
    this.seqScript.push(q);
    this.seqScript.push(DenseLogicCircuit.SQOP_LATCH);
    this.seqScript.push(DenseLogicCircuit.LEV_LOW);
    this.seqScript.push(r);
    this.seqScript.push(q);
    this.setCellPull(q, DenseLogicCircuit.LEV_LOW);
    return q;
  }

  addLatch(d: number, e: number): number {
    const q: number = this.addCellInternal(true).index;
    this.seqScript.push(DenseLogicCircuit.SQOP_LATCH);
    this.seqScript.push(d);
    this.seqScript.push(e);
    this.seqScript.push(q);
    this.setCellPull(q, DenseLogicCircuit.LEV_LOW);
    return q;
  }

  build(): DenseLogicCircuit {
    const cellPull: number[] = new Array<number>(this.cells.length);
    const notifies: number[][] = new Array<number[]>(this.cells.length);
    for (let i: number = 0; i < this.cells.length; i++) {
      const cell: DenseCellInfo = this.cells[i];
      cellPull[i] = cell.pull;
      const arr: number[] = [];
      const values: number[] = Array.from(cell.notifiesTheseGates);
      values.sort((left: number, right: number): number => left - right);
      for (let j: number = 0; j < values.length; j++) {
        arr.push(values[j]);
      }
      notifies[i] = arr;
    }
    const gateTypes: number[] = new Array<number>(this.gates.length);
    const gateCellA: number[] = new Array<number>(this.gates.length);
    const gateCellB: number[] = new Array<number>(this.gates.length);
    const gateCellO: number[] = new Array<number>(this.gates.length);
    for (let i: number = 0; i < this.gates.length; i++) {
      const gi: DenseGateInfo = this.gates[i];
      gateTypes[i] = gi.type;
      gateCellA[i] = gi.pinA.index;
      gateCellB[i] = gi.pinB.index;
      if (gi.pinOutput === null) {
        throw new Error('Gate ' + i + ' has no output cell');
      }
      gateCellO[i] = gi.pinOutput.index;
    }
    return new DenseLogicCircuit(cellPull, notifies, gateTypes, gateCellA, gateCellB, gateCellO,
      this.seqScript, this.seqDataSize, new Map<string, number>(this.symbolTable));
  }

  private addCellInternal(ext: boolean): DenseCellInfo {
    const idx: number = this.cells.length;
    const ci: DenseCellInfo = new DenseCellInfo(idx, ext);
    this.cells.push(ci);
    return ci;
  }

  private addGate(type: number, a: DenseCellInfo, b: DenseCellInfo): DenseGateInfo {
    const gateIndex: number = this.gates.length;
    const gi: DenseGateInfo = new DenseGateInfo(gateIndex, type, a, b);
    this.gates.push(gi);
    return gi;
  }
}

class BlifGateSpec {
  readonly type: number;
  readonly a: string;
  readonly b: string;
  readonly y: string;

  constructor(type: number, a: string, b: string, y: string) {
    this.type = type;
    this.a = a;
    this.b = b;
    this.y = y;
  }
}

class BlifMuxSpec {
  readonly a: string;
  readonly b: string;
  readonly s: string;
  readonly y: string;

  constructor(a: string, b: string, s: string, y: string) {
    this.a = a;
    this.b = b;
    this.s = s;
    this.y = y;
  }
}

class BlifDffSpec {
  readonly c: string;
  readonly d: string;
  readonly q: string;

  constructor(c: string, d: string, q: string) {
    this.c = c;
    this.d = d;
    this.q = q;
  }
}

class BlifDffsrSpec {
  readonly c: string;
  readonly d: string;
  readonly q: string;
  readonly s: string;
  readonly r: string;

  constructor(c: string, d: string, q: string, s: string, r: string) {
    this.c = c;
    this.d = d;
    this.q = q;
    this.s = s;
    this.r = r;
  }
}

class BlifLatchSpec {
  readonly d: string;
  readonly e: string;
  readonly q: string;

  constructor(d: string, e: string, q: string) {
    this.d = d;
    this.e = e;
    this.q = q;
  }
}

export class BlifContent {
  readonly content: string;
  readonly name: string;
  readonly inputs: ParsedHdlPort[];
  readonly outputs: ParsedHdlPort[];
  readonly model: BlifModel;
  readonly compiled: DenseLogicCircuit;
  readonly compiledInputPinsX: number[][];
  readonly compiledInputPinsO: number[][];
  readonly compiledOutputPinsX: number[][];
  readonly compiledOutputPinsO: number[][];

  private readonly gates: BlifGateSpec[];
  private readonly muxes: BlifMuxSpec[];
  private readonly dffs: BlifDffSpec[];
  private readonly dffsrs: BlifDffsrSpec[];
  private readonly latches: BlifLatchSpec[];
  private readonly pullups: string[];
  private readonly pulldowns: string[];

  private constructor(content: string, name: string, inputs: ParsedHdlPort[],
    outputs: ParsedHdlPort[], gates: BlifGateSpec[], muxes: BlifMuxSpec[],
    dffs: BlifDffSpec[], dffsrs: BlifDffsrSpec[], latches: BlifLatchSpec[],
    pullups: string[], pulldowns: string[], model: BlifModel) {
    this.content = content;
    this.name = name;
    this.inputs = inputs;
    this.outputs = outputs;
    this.model = model;
    this.gates = gates;
    this.muxes = muxes;
    this.dffs = dffs;
    this.dffsrs = dffsrs;
    this.latches = latches;
    this.pullups = pullups;
    this.pulldowns = pulldowns;
    this.compiled = this.compile();
    this.compiledInputPinsX = this.derivePins(this.inputs, false);
    this.compiledInputPinsO = this.derivePins(this.inputs, true);
    this.compiledOutputPinsX = this.derivePins(this.outputs, false);
    this.compiledOutputPinsO = this.derivePins(this.outputs, true);
  }

  static parse(source: string): BlifContent {
    const model: BlifModel = BlifModel.parse(source);
    const inputs: ParsedHdlPort[] = [];
    const outputs: ParsedHdlPort[] = [];
    for (let i: number = 0; i < model.inputs.length; i++) {
      const port: BlifPort = model.inputs[i];
      inputs.push(new ParsedHdlPort(port.name, port.direction, port.width));
    }
    for (let i: number = 0; i < model.outputs.length; i++) {
      const port: BlifPort = model.outputs[i];
      outputs.push(new ParsedHdlPort(port.name, port.direction, port.width));
    }
    return new BlifContent(source, model.name, inputs, outputs, [], [], [], [], [], [],
      [], model);
  }

  generate(): string {
    return this.model.generate();
  }

  static createDefault(): BlifContent {
    return BlifContent.parse(BLIF_TEMPLATE);
  }

  getContent(): string {
    return this.content;
  }

  getName(): string {
    return this.name;
  }

  compare(value: string): boolean {
    return hdlContentEquals(this.content, value);
  }

  private static tokenize(line: string): string[] {
    const parts: string[] = line.split(/\s+/);
    const out: string[] = [];
    for (let i: number = 0; i < parts.length; i++) {
      if (parts[i].length > 0) {
        out.push(parts[i]);
      }
    }
    return out;
  }

  private static gateTypeNames(): string[] {
    return [
      'BUS', 'TRIS', 'TRISI', 'AND',
      'OR', 'XOR', 'NAND', 'NOR',
      'NXOR', 'ANDNOT', 'ORNOT'
    ];
  }

  private static sorted(set: Set<string>): string[] {
    const arr: string[] = Array.from(set);
    arr.sort((a: string, b: string): number => {
      if (a < b) {
        return -1;
      }
      if (a > b) {
        return 1;
      }
      return 0;
    });
    return arr;
  }

  private static parseNameSet(ports: ParsedHdlPort[], src: string[],
    direction: string): void {
    const maxBitNumbers: Map<string, number> = new Map<string, number>();
    const queue: string[] = src.slice();
    for (let i: number = 0; i < queue.length; i++) {
      const token: string = queue[i];
      if (token.endsWith(']')) {
        const leftIdx: number = token.lastIndexOf('[');
        if (leftIdx !== -1) {
          const bitIndex: string = token.substring(leftIdx + 1, token.length - 1);
          if (/^\d+$/.test(bitIndex)) {
            let num: number = Number.parseInt(bitIndex, 10);
            if (Number.isSafeInteger(num)) {
              const prefix: string = token.substring(0, leftIdx);
              const existing: number | undefined = maxBitNumbers.get(prefix);
              if (existing !== undefined && existing > num) {
                num = existing;
              }
              maxBitNumbers.set(prefix, num);
              continue;
            }
          }
        }
      }
      ports.push(new ParsedHdlPort(token, direction, 1));
    }
    const prefixes: string[] = BlifContent.sorted(new Set<string>(maxBitNumbers.keys()));
    for (let i: number = 0; i < prefixes.length; i++) {
      const prefix: string = prefixes[i];
      const maxNum: number | undefined = maxBitNumbers.get(prefix);
      const width: number = (maxNum === undefined ? 0 : maxNum) + 1;
      if (width === 1) {
        ports.push(new ParsedHdlPort(prefix + '[0]', direction, 1));
      } else {
        ports.push(new ParsedHdlPort(prefix, direction, width));
      }
    }
  }

  private static pinBlifSymbol(port: ParsedHdlPort, index: number): string {
    if (port.width === 1) {
      return port.name;
    }
    return port.name + '[' + index + ']';
  }

  private static pinDlcSymbol(port: ParsedHdlPort, index: number, output: boolean): string {
    return (output ? 'o.' : 'x.') + BlifContent.pinBlifSymbol(port, index);
  }

  private derivePins(ports: ParsedHdlPort[], output: boolean): number[][] {
    const results: number[][] = new Array<number[]>(ports.length);
    for (let i: number = 0; i < ports.length; i++) {
      const desc: ParsedHdlPort = ports[i];
      const result: number[] = new Array<number>(desc.width);
      for (let j: number = 0; j < desc.width; j++) {
        const symbol: string = BlifContent.pinDlcSymbol(desc, j, output);
        const symRes: number | undefined = this.compiled.symbolTable.get(symbol);
        result[j] = symRes === undefined ? -1 : symRes;
      }
      results[i] = result;
    }
    return results;
  }

  private compile(): DenseLogicCircuit {
    const builder: DenseLogicCircuitBuilder = new DenseLogicCircuitBuilder();
    builder.symbolTable.set('i.$false', DenseLogicCircuit.LEV_LOW);
    builder.symbolTable.set('o.$false', DenseLogicCircuit.LEV_LOW);
    builder.symbolTable.set('i.$true', DenseLogicCircuit.LEV_HIGH);
    builder.symbolTable.set('o.$true', DenseLogicCircuit.LEV_HIGH);
    builder.symbolTable.set('i.$undef', DenseLogicCircuit.LEV_NONE);
    builder.symbolTable.set('o.$undef', DenseLogicCircuit.LEV_NONE);
    for (let i: number = 0; i < this.inputs.length; i++) {
      this.compilePort(builder, this.inputs[i]);
    }
    for (let i: number = 0; i < this.outputs.length; i++) {
      this.compilePort(builder, this.outputs[i]);
    }
    for (let i: number = 0; i < this.gates.length; i++) {
      const g: BlifGateSpec = this.gates[i];
      const a: number = this.compileGetInput(builder, g.a);
      const b: number = this.compileGetInput(builder, g.b);
      const y: number = this.compileGetOutput(builder, g.y);
      builder.attachGate(g.type, a, b, y);
    }
    for (let i: number = 0; i < this.muxes.length; i++) {
      const m: BlifMuxSpec = this.muxes[i];
      const a: number = this.compileGetInput(builder, m.a);
      const b: number = this.compileGetInput(builder, m.b);
      const s: number = this.compileGetInput(builder, m.s);
      const y: number = this.compileGetOutput(builder, m.y);
      builder.attachGate(DenseLogicCircuit.GATE_TRISI, a, s, y);
      builder.attachGate(DenseLogicCircuit.GATE_TRIS, b, s, y);
    }
    for (let i: number = 0; i < this.dffs.length; i++) {
      const ff: BlifDffSpec = this.dffs[i];
      const c: number = this.compileGetInput(builder, ff.c);
      const d: number = this.compileGetInput(builder, ff.d);
      const q: number = this.compileGetOutput(builder, ff.q);
      builder.attachBuffer(builder.addDff(c, d), q);
    }
    for (let i: number = 0; i < this.latches.length; i++) {
      const l: BlifLatchSpec = this.latches[i];
      const d: number = this.compileGetInput(builder, l.d);
      const e: number = this.compileGetInput(builder, l.e);
      const q: number = this.compileGetOutput(builder, l.q);
      builder.attachBuffer(builder.addLatch(d, e), q);
    }
    for (let i: number = 0; i < this.dffsrs.length; i++) {
      const ff: BlifDffsrSpec = this.dffsrs[i];
      const c: number = this.compileGetInput(builder, ff.c);
      const d: number = this.compileGetInput(builder, ff.d);
      const q: number = this.compileGetOutput(builder, ff.q);
      const s: number = this.compileGetInput(builder, ff.s);
      const r: number = this.compileGetInput(builder, ff.r);
      builder.attachBuffer(builder.addDffsr(c, d, s, r), q);
    }
    for (let i: number = 0; i < this.pullups.length; i++) {
      builder.setCellPull(this.compileGetOutput(builder, this.pullups[i]),
        DenseLogicCircuit.LEV_HIGH);
    }
    for (let i: number = 0; i < this.pulldowns.length; i++) {
      builder.setCellPull(this.compileGetOutput(builder, this.pulldowns[i]),
        DenseLogicCircuit.LEV_LOW);
    }
    return builder.build();
  }

  private compileBidiPin(builder: DenseLogicCircuitBuilder, pin: string): void {
    const externalInput: number = builder.addCell(true);
    const internalInput: number = builder.addCell(false);
    const externalOutput: number = builder.addCell(false);
    builder.symbolTable.set('x.' + pin, externalInput);
    builder.symbolTable.set('i.' + pin, internalInput);
    builder.symbolTable.set('o.' + pin, externalOutput);
    builder.attachGate(DenseLogicCircuit.GATE_BUS, externalInput, externalOutput, internalInput);
  }

  private compilePort(builder: DenseLogicCircuitBuilder, port: ParsedHdlPort): void {
    for (let i: number = 0; i < port.width; i++) {
      this.compileBidiPin(builder, BlifContent.pinBlifSymbol(port, i));
    }
  }

  private compileGetInput(builder: DenseLogicCircuitBuilder, pin: string): number {
    let existing: number | undefined = builder.symbolTable.get('i.' + pin);
    if (existing === undefined) {
      existing = this.compileNewWire(builder, pin);
    }
    return existing;
  }

  private compileGetOutput(builder: DenseLogicCircuitBuilder, pin: string): number {
    let existing: number | undefined = builder.symbolTable.get('o.' + pin);
    if (existing === undefined) {
      existing = this.compileNewWire(builder, pin);
    }
    return existing;
  }

  private compileNewWire(builder: DenseLogicCircuitBuilder, pin: string): number {
    const res: number = builder.addCell(false);
    builder.symbolTable.set('i.' + pin, res);
    builder.symbolTable.set('o.' + pin, res);
    return res;
  }
}

function levelFromValueBit(bit: Value): number {
  if (bit.equals(Value.FALSE)) {
    return DenseLogicCircuit.LEV_LOW;
  }
  if (bit.equals(Value.TRUE)) {
    return DenseLogicCircuit.LEV_HIGH;
  }
  if (bit.equals(Value.ERROR)) {
    return DenseLogicCircuit.LEV_ERR;
  }
  return DenseLogicCircuit.LEV_NONE;
}

function sigFromLevel(level: number): Sig {
  if (level === DenseLogicCircuit.LEV_LOW) {
    return Sig.ZERO;
  }
  if (level === DenseLogicCircuit.LEV_HIGH) {
    return Sig.ONE;
  }
  if (level === DenseLogicCircuit.LEV_ERR) {
    return Sig.ERROR;
  }
  return Sig.UNKNOWN;
}

/** BLIF Component state; mirrors upstream BlifCircuitState. */
export class BlifComponentState extends HdlTclState {
  readonly content: BlifContent;
  readonly circuit: DenseLogicCircuit;
  cells: number[];
  auxData: number[];

  constructor(content: BlifContent) {
    super('BLIF Component');
    this.content = content;
    this.circuit = content.compiled;
    this.cells = this.circuit.newCells();
    this.auxData = this.circuit.newAuxData();
  }

  reset(): void {
    this.cells = this.circuit.newCells();
    this.auxData = this.circuit.newAuxData();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const content: BlifContent = this.content;
    const inputsLen: number = content.inputs.length;
    const expectedPorts: number = inputsLen + content.outputs.length;
    if (node.inputCount() + node.outputCount() !== expectedPorts) {
      this.lastError = 'BLIF component port layout is out of sync with content';
      return this.unknownOutputs(node);
    }
    if (inputs.length < inputsLen) {
      this.lastError = 'BLIF component input count mismatch';
      return this.unknownOutputs(node);
    }
    for (let i: number = 0; i < inputsLen; i++) {
      if (inputs[i].width() !== content.inputs[i].width) {
        this.lastError = 'BLIF component input width mismatch';
        return this.unknownOutputs(node);
      }
    }
    const modelInputs: Value[] = new Array<Value>(inputsLen);
    for (let i: number = 0; i < inputsLen; i++) {
      modelInputs[i] = inputs[i];
    }
    const out: Value[] = content.model.evaluate(modelInputs);
    for (let i: number = 0; i < content.outputs.length; i++) {
      if (i >= out.length || out[i].width() !== content.outputs[i].width) {
        this.lastError = 'BLIF component output width mismatch';
        return this.unknownOutputs(node);
      }
    }
    this.lastError = null;
    return out;
  }

  private unknownOutputs(node: ComponentNode): Value[] {
    const out: Value[] = new Array<Value>(node.outputCount());
    for (let i: number = 0; i < out.length; i++) {
      out[i] = Value.unknown(node.outputWidth(i));
    }
    return out;
  }
}

/* -------------------------------------------------------------------------- */
/* VHDL Entity state and external simulation service                           */
/* -------------------------------------------------------------------------- */

/**
 * Explicit bridge for an external VHDL simulator (Modelsim/Questa or a
 * remote service). The core only speaks the upstream line protocol:
 *   send "<type>:<entityName>_<portName>:<binaryValue>:<portIndex>"
 *   send "sync"
 *   receive "<name>:<binaryValue>:<portIndex>" lines terminated by "sync"
 */
export interface VhdlSimulationService {
  isRunning(): boolean;
  send(message: string): void;
  receive(): string | null;
}

/** VHDL Entity state; mirrors upstream VhdlEntityComponent/VhdlEntityAttributes. */
export class VhdlEntityState extends HdlTclState {
  readonly content: VhdlContent;
  readonly inputCount: number;
  readonly outputWidths: number[];
  readonly label: string;
  simName: string;
  service: VhdlSimulationService | null = null;
  private outputValues: Value[];

  constructor(content: VhdlContent, label: string, simName: string) {
    super('VHDL Entity');
    this.content = content;
    this.inputCount = content.inputs.length;
    this.outputWidths = [];
    for (let i: number = 0; i < content.outputs.length; i++) {
      this.outputWidths.push(content.outputs[i].width);
    }
    this.label = label;
    this.simName = simName;
    this.outputValues = this.unknownOutputs();
  }

  getHdlName(): string {
    return this.content.name.toLowerCase();
  }

  getHdlTopName(): string {
    let suffix: string = '';
    if (this.label !== '') {
      suffix = '_' + this.label.toLowerCase();
    }
    return this.getHdlName() + suffix;
  }

  /**
   * Mirrors VhdlEntityComponent.setSimName: a visible label overrides the
   * requested simulation name with the HDL top name.
   */
  setSimName(simName: string): string {
    const result: string = this.label !== '' ? this.getHdlTopName() : simName;
    this.simName = result;
    return result;
  }

  getSimName(): string {
    return this.simName;
  }

  /**
   * Renders the source the way upstream saveFile does: entity name
   * occurrences (case-insensitive) are replaced by the simulation name.
   */
  renderSourceForSimulation(simName: string): string {
    return this.content.getContent().replace(new RegExp(this.getHdlName(), 'gi'), simName);
  }

  setService(service: VhdlSimulationService | null): void {
    this.service = service;
  }

  reset(): void {
    this.outputValues = this.unknownOutputs();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const service: VhdlSimulationService | null = this.service;
    if (service === null || !service.isRunning()) {
      this.outputValues = this.unknownOutputs();
      this.lastError = 'vhdlSimulationNotEnabled';
      return this.outputValues.slice();
    }
    try {
      const inputCount: number = this.content.inputs.length;
      const outputCount: number = this.content.outputs.length;
      const total: number = inputCount + outputCount;
      for (let index: number = 0; index < total; index++) {
        const isOutput: boolean = index >= inputCount;
        const localIndex: number = isOutput ? index - inputCount : index;
        const name: string = isOutput ?
          this.content.outputs[localIndex].name : this.content.inputs[localIndex].name;
        const value: Value = isOutput ?
          this.outputValues[localIndex] : inputs[localIndex];
        const typeCode: number = isOutput ? 2 : 1;
        service.send(String(typeCode) + ':' + this.simName + '_' + name + ':' +
          value.toBinaryString() + ':' + String(index));
      }
      service.send('sync');
      let guard: number = 0;
      let response: string | null = service.receive();
      while (response !== null && response.length > 0 && response !== 'sync' && guard < 10000) {
        guard++;
        this.applyResponse(response);
        response = service.receive();
      }
      if (response === null || response.length === 0 || response !== 'sync') {
        this.lastError = 'vhdlSimulationSyncMissing';
      } else {
        this.lastError = null;
      }
      return this.outputValues.slice();
    } catch (err) {
      this.lastError = 'vhdlSimulationServiceError: ' + String(err);
      this.outputValues = this.unknownOutputs();
      return this.outputValues.slice();
    }
  }

  private applyResponse(response: string): void {
    const parameters: string[] = response.split(':');
    if (parameters.length < 3) {
      return;
    }
    const busValue: string = parameters[1];
    const portId: number = Number.parseInt(parameters[2], 10);
    if (!Number.isInteger(portId) || portId < this.inputCount) {
      return;
    }
    const outIndex: number = portId - this.inputCount;
    if (outIndex < 0 || outIndex >= this.outputWidths.length) {
      return;
    }
    this.outputValues[outIndex] = decodeBusResponse(busValue, this.outputWidths[outIndex]);
  }

  private unknownOutputs(): Value[] {
    const out: Value[] = new Array<Value>(this.outputWidths.length);
    for (let i: number = 0; i < out.length; i++) {
      out[i] = Value.unknown(this.outputWidths[i]);
    }
    return out;
  }
}

/* -------------------------------------------------------------------------- */
/* TCL restricted command console and explicit external service               */
/* -------------------------------------------------------------------------- */

/** Decodes a Logisim TCL/VHDL socket bus string (MSB first) to a Value. */
export function decodeBusResponse(busValue: string, width: number): Value {
  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = Sig.UNKNOWN;
  }
  let source: string = busValue;
  if (source.length > width) {
    source = source.substring(source.length - width);
  }
  for (let i: number = 0; i < source.length; i++) {
    const ch: string = source.charAt(source.length - 1 - i);
    if (ch === '0') {
      bits[i] = Sig.ZERO;
    } else if (ch === '1') {
      bits[i] = Sig.ONE;
    } else {
      bits[i] = Sig.UNKNOWN;
    }
  }
  return Value.create(bits);
}

export class TclCommandResult {
  readonly ok: boolean;
  readonly output: string;
  readonly value: string;
  readonly error: string;

  constructor(ok: boolean, output: string, value: string, error: string) {
    this.ok = ok;
    this.output = output;
    this.value = value;
    this.error = error;
  }
}

/* -------------------------------------------------------------------------- */
/* Bounded controlled Tcl execution service (TclInterpreter integration)      */
/* -------------------------------------------------------------------------- */

export const TCL_CONTROLLED_MAX_COMMANDS: number = 1000;
export const TCL_CONTROLLED_MAX_RECURSION_DEPTH: number = 32;
export const TCL_CONTROLLED_MAX_OUTPUT_CHARS: number = 16384;
export const TCL_CONTROLLED_MAX_SCRIPT_CHARS: number = 65536;
export const TCL_CONTROLLED_HISTORY_LIMIT: number = 32;

function clipTclText(text: string, max: number): string {
  if (typeof text !== 'string') {
    return '';
  }
  if (max < 1 || text.length <= max) {
    return text;
  }
  return text.substring(0, max) + '...[truncated]';
}

/**
 * Immutable result of one controlled Tcl script execution. Successful results
 * carry the last value, captured puts output, executed commands and the
 * published output port values. Failures carry a deterministic error and the
 * retained output values (same shape as Java HdlTclComponents.TclExecutionResult).
 */
export class TclExecutionResult {
  readonly ok: boolean;
  readonly value: string;
  readonly output: string;
  readonly error: string;
  readonly commandsExecuted: number;
  readonly outputs: Map<string, Value>;
  readonly scriptPreview: string;
  readonly truncated: boolean;

  constructor(ok: boolean, value: string, output: string, error: string,
    commandsExecuted: number, outputs: Map<string, Value>, scriptPreview: string,
    truncated: boolean) {
    this.ok = ok;
    this.value = value;
    this.output = output;
    this.error = error;
    this.commandsExecuted = commandsExecuted;
    const copy: Map<string, Value> = new Map<string, Value>();
    outputs.forEach((entry: Value, key: string): void => {
      copy.set(key, entry);
    });
    this.outputs = copy;
    this.scriptPreview = scriptPreview;
    this.truncated = truncated;
  }

  success(): boolean {
    return this.ok;
  }

  result(): string {
    return this.value;
  }

  withOutputs(published: Map<string, Value>): TclExecutionResult {
    return new TclExecutionResult(this.ok, this.value, this.output, this.error,
      this.commandsExecuted, published, this.scriptPreview, this.truncated);
  }
}

/**
 * Bounded, side-effect-free controlled execution service wrapping
 * TclInterpreter with safe command/recursion/output budgets, a script length
 * limit, a bounded history ring and deterministic error reporting. Variables
 * and procedures persist across execute() calls on the same service.
 */
export class TclExecutionService {
  private readonly interpreter: TclInterpreter;
  private readonly maxCommands: number;
  private readonly maxOutputChars: number;
  private readonly maxScriptChars: number;
  private readonly historyLimit: number;
  private readonly history: TclExecutionResult[] = [];

  constructor(maxCommands: number = TCL_CONTROLLED_MAX_COMMANDS,
    maxRecursionDepth: number = TCL_CONTROLLED_MAX_RECURSION_DEPTH,
    maxOutputChars: number = TCL_CONTROLLED_MAX_OUTPUT_CHARS,
    historyLimit: number = TCL_CONTROLLED_HISTORY_LIMIT) {
    if (!Number.isInteger(maxCommands) || maxCommands < 1) {
      throw new Error('maxCommands must be >= 1');
    }
    if (!Number.isInteger(maxRecursionDepth) || maxRecursionDepth < 1) {
      throw new Error('maxRecursionDepth must be >= 1');
    }
    if (!Number.isInteger(maxOutputChars) || maxOutputChars < 1) {
      throw new Error('maxOutputChars must be >= 1');
    }
    if (!Number.isInteger(historyLimit) || historyLimit < 1) {
      throw new Error('historyLimit must be >= 1');
    }
    const options: TclOptions = new TclOptions()
      .setMaxCommands(maxCommands)
      .setMaxRecursionDepth(maxRecursionDepth)
      .setMaxOutputChars(maxOutputChars);
    this.interpreter = new TclInterpreter(options);
    this.maxCommands = maxCommands;
    this.maxOutputChars = maxOutputChars;
    this.maxScriptChars = TCL_CONTROLLED_MAX_SCRIPT_CHARS;
    this.historyLimit = historyLimit;
  }

  maxCommandsLimit(): number {
    return this.maxCommands;
  }

  maxOutputCharsLimit(): number {
    return this.maxOutputChars;
  }

  maxScriptCharsLimit(): number {
    return this.maxScriptChars;
  }

  historyLimitCount(): number {
    return this.historyLimit;
  }

  setVariable(name: string, value: string): void {
    if (typeof name === 'string' && name.length > 0) {
      this.interpreter.setVariable(name, typeof value === 'string' ? value : '');
    }
  }

  getVariable(name: string): string {
    return typeof name === 'string' ? this.interpreter.getVariable(name) : '';
  }

  hasVariable(name: string): boolean {
    return typeof name === 'string' && this.interpreter.hasVariable(name);
  }

  execute(script: string): TclExecutionResult {
    const text: string = typeof script === 'string' ? script : '';
    const preview: string = clipTclText(text, 160);
    if (text.length > this.maxScriptChars) {
      const tooLong: TclExecutionResult = new TclExecutionResult(false, '', '',
        'script length exceeds ' + String(this.maxScriptChars) + ' characters', 0,
        new Map<string, Value>(), preview, true);
      this.record(tooLong);
      return tooLong;
    }
    let raw: TclResult;
    try {
      raw = this.interpreter.eval(text);
    } catch (err) {
      const detail: string = String(err);
      const failed: TclExecutionResult = new TclExecutionResult(false, '', '',
        clipTclText('tcl execution failed: ' + detail, this.maxOutputChars), 0,
        new Map<string, Value>(), preview, false);
      this.record(failed);
      return failed;
    }
    const valueClipped: boolean = raw.result.length > this.maxOutputChars;
    const outputClipped: boolean = raw.output.length > this.maxOutputChars;
    const errorClipped: boolean = raw.error.length > this.maxOutputChars;
    const result: TclExecutionResult = new TclExecutionResult(raw.success,
      clipTclText(raw.result, this.maxOutputChars),
      clipTclText(raw.output, this.maxOutputChars),
      clipTclText(raw.error, this.maxOutputChars),
      raw.commandsExecuted, new Map<string, Value>(), preview,
      valueClipped || outputClipped || errorClipped);
    this.record(result);
    return result;
  }

  getHistory(): TclExecutionResult[] {
    return this.history.slice();
  }

  lastResult(): TclExecutionResult | null {
    return this.history.length === 0 ? null : this.history[this.history.length - 1];
  }

  clearHistory(): void {
    this.history.length = 0;
  }

  private record(result: TclExecutionResult): void {
    while (this.history.length >= this.historyLimit) {
      this.history.shift();
    }
    this.history.push(result);
  }
}

/** Parses a four-state Tcl port string ("01X3"/true/false) into a Value. */
export function parseTclLogicValue(raw: string, width: number): Value {
  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = Sig.UNKNOWN;
  }
  if (typeof raw !== 'string') {
    return Value.create(bits);
  }
  const text: string = raw.trim();
  if (text.length === 0) {
    return Value.create(bits);
  }
  const lower: string = text.toLowerCase();
  if (lower === 'true') {
    bits[0] = Sig.ONE;
    return Value.create(bits);
  }
  if (lower === 'false') {
    bits[0] = Sig.ZERO;
    return Value.create(bits);
  }
  let source: string = text;
  if (source.length > width) {
    source = source.substring(source.length - width);
  }
  for (let i: number = 0; i < source.length; i++) {
    const ch: string = source.charAt(source.length - 1 - i).toUpperCase();
    if (ch === '0' || ch === 'L') {
      bits[i] = Sig.ZERO;
    } else if (ch === '1' || ch === 'H') {
      bits[i] = Sig.ONE;
    } else if (ch === 'E') {
      bits[i] = Sig.ERROR;
    } else {
      bits[i] = Sig.UNKNOWN;
    }
  }
  return Value.create(bits);
}

function fitTclValue(value: Value | null, width: number): Value {
  if (value === null) {
    return Value.unknown(width);
  }
  if (value.width() === width) {
    return value;
  }
  return parseTclLogicValue(value.toBinaryString(), width);
}

/** Hook invoked when the TCL protocol reaches a synchronisation point. */
export interface TclSyncHook {
  onForce(console: RestrictedTclConsole): void;
  onExamine(console: RestrictedTclConsole): void;
}

class NoopTclSyncHook implements TclSyncHook {
  onForce(console: RestrictedTclConsole): void {
    // No script-driven combinational behaviour by default.
  }

  onExamine(console: RestrictedTclConsole): void {
    // No script-driven combinational behaviour by default.
  }
}

/** Generic protocol service consumed by TclComponentState. */
export interface TclProtocolService {
  isReady(): boolean;
  sendMessage(line: string): string[];
}

class TclProtocolMessage {
  readonly type: number;
  readonly name: string;
  readonly value: string;
  readonly index: number;

  constructor(type: number, name: string, value: string, index: number) {
    this.type = type;
    this.name = name;
    this.value = value;
    this.index = index;
  }
}

class TclWord {
  readonly text: string;
  readonly braced: boolean;

  constructor(text: string, braced: boolean) {
    this.text = text;
    this.braced = braced;
  }
}

/**
 * In-process, whitelist-only TCL subset. It implements the same wire protocol
 * as upstream tcl_wrapper.tcl but never spawns, sources, evaluates arbitrary
 * Tcl, or touches the filesystem / network / process APIs.
 *
 * Supported commands: set, puts, echo, append, incr, unset, info exists/vars,
 * list, lindex, llength, join, string length/equal/compare/tolower/toupper/trim,
 * expr (integer arithmetic/comparison), examine, force.
 * Command substitution ([...]) and all exec/open/socket/source/load/eval/proc
 * style commands are rejected.
 */
export class RestrictedTclConsole implements TclProtocolService {
  private readonly variables: Map<string, string> = new Map<string, string>();
  private readonly messages: TclProtocolMessage[] = [];
  private syncHook: TclSyncHook = new NoopTclSyncHook();
  private logs: string[] = [];
  private ready: boolean = true;
  lastError: string = '';

  private static readonly DENIED_COMMANDS: string[] = [
    'exec', 'open', 'socket', 'source', 'load', 'package', 'interp', 'eval',
    'uplevel', 'upvar', 'global', 'namespace', 'trace', 'rename', 'proc',
    'apply', 'file', 'glob', 'cd', 'pwd', 'exit', 'kill', 'pid', 'after',
    'vwait', 'update', 'bind', 'send', 'auto_execok', 'environment', 'unknown',
    'fconfigure', 'flush', 'close', 'read', 'gets', 'seek', 'tell'
  ];

  constructor(initialScript: string = '') {
    if (initialScript.length > 0) {
      this.executeScript(initialScript);
    }
  }

  setSyncHook(hook: TclSyncHook): void {
    this.syncHook = hook;
  }

  isReady(): boolean {
    return this.ready;
  }

  stop(): void {
    this.ready = false;
  }

  getVariable(name: string): string {
    const value: string | undefined = this.variables.get(name);
    return value === undefined ? '' : value;
  }

  hasVariable(name: string): boolean {
    return this.variables.has(name);
  }

  setVariable(name: string, value: string): void {
    this.variables.set(name, value);
  }

  getLog(): string[] {
    return this.logs.slice();
  }

  clearLog(): void {
    this.logs = [];
  }

  /** Protocol entry point matching upstream tcl_wrapper.tcl MessageReceived. */
  sendMessage(line: string): string[] {
    if (!this.ready) {
      return [];
    }
    if (line === 'end') {
      this.ready = false;
      return [];
    }
    if (line === 'sync_force' || line === 'sync_examine') {
      this.applyProtocolMessages();
      if (line === 'sync_force') {
        this.syncHook.onForce(this);
      } else {
        this.syncHook.onExamine(this);
      }
      const out: string[] = [];
      if (line === 'sync_force') {
        for (let i: number = 0; i < this.messages.length; i++) {
          const msg: TclProtocolMessage = this.messages[i];
          if (msg.type === 2 || msg.type === 3) {
            out.push(msg.name + ':' + this.getVariable(msg.name) + ':' + String(msg.index));
          }
        }
      }
      this.messages.length = 0;
      out.push('sync');
      return out;
    }
    const msg: TclProtocolMessage | null = RestrictedTclConsole.parseProtocolLine(line);
    if (msg !== null) {
      this.messages.push(msg);
    } else if (line.length > 0) {
      this.lastError = 'Unrecognized TCL protocol line: ' + line;
    }
    return [];
  }

  /** Executes all commands in a line/script and returns the last result. */
  execute(line: string): TclCommandResult {
    const results: TclCommandResult[] = this.executeScript(line);
    if (results.length === 0) {
      return new TclCommandResult(true, '', '', '');
    }
    let output: string = '';
    for (let i: number = 0; i < results.length; i++) {
      output += results[i].output;
      if (!results[i].ok) {
        return new TclCommandResult(false, output, results[i].value, results[i].error);
      }
    }
    const last: TclCommandResult = results[results.length - 1];
    return new TclCommandResult(true, output, last.value, '');
  }

  executeScript(script: string): TclCommandResult[] {
    const results: TclCommandResult[] = [];
    let commands: string[];
    try {
      commands = RestrictedTclConsole.splitCommands(script);
    } catch (err) {
      this.lastError = String(err);
      results.push(new TclCommandResult(false, '', '', this.lastError));
      return results;
    }
    for (let i: number = 0; i < commands.length; i++) {
      const result: TclCommandResult = this.executeSingle(commands[i]);
      results.push(result);
      if (result.output.length > 0) {
        this.logs.push(result.output);
      }
      if (!result.ok) {
        this.lastError = result.error;
        break;
      }
    }
    return results;
  }

  private executeSingle(command: string): TclCommandResult {
    if (command.indexOf('[') !== -1 || command.indexOf(']') !== -1) {
      return new TclCommandResult(false, '', '',
        'TCL command substitution is not supported in the restricted console');
    }
    let words: TclWord[];
    try {
      words = this.tokenize(command);
    } catch (err) {
      return new TclCommandResult(false, '', '', String(err));
    }
    if (words.length === 0) {
      return new TclCommandResult(true, '', '', '');
    }
    const cmd: string = words[0].text;
    for (let i: number = 0; i < RestrictedTclConsole.DENIED_COMMANDS.length; i++) {
      if (cmd === RestrictedTclConsole.DENIED_COMMANDS[i]) {
        return new TclCommandResult(false, '', '',
          'TCL command is not permitted in the restricted console: ' + cmd);
      }
    }
    const args: string[] = [];
    for (let i: number = 1; i < words.length; i++) {
      args.push(words[i].text);
    }
    try {
      return this.runCommand(cmd, args);
    } catch (err) {
      return new TclCommandResult(false, '', '', String(err));
    }
  }

  private runCommand(cmd: string, args: string[]): TclCommandResult {
    if (cmd === 'set') {
      if (args.length === 1) {
        return new TclCommandResult(true, '', this.getVariable(args[0]), '');
      }
      if (args.length === 2) {
        this.validateVarName(args[0]);
        this.variables.set(args[0], args[1]);
        return new TclCommandResult(true, '', args[1], '');
      }
      return new TclCommandResult(false, '', '', 'wrong # args: should be "set varName ?newValue?"');
    }
    if (cmd === 'puts' || cmd === 'echo') {
      if (args.length === 0) {
        return new TclCommandResult(true, '\n', '', '');
      }
      let newline: boolean = true;
      let start: number = 0;
      if (cmd === 'puts' && args[0] === '-nonewline') {
        newline = false;
        start = 1;
      }
      if (cmd === 'puts' && args.length - start === 2) {
        if (args[start] !== 'stdout' && args[start] !== 'stderr') {
          throw new Error('only stdout/stderr channels are allowed');
        }
        start++;
      }
      if (args.length - start < 1) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "puts ?-nonewline? ?channelId? string"');
      }
      const text: string = args.slice(start).join(' ');
      return new TclCommandResult(true, text + (newline ? '\n' : ''), '', '');
    }
    if (cmd === 'append') {
      if (args.length < 1) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "append varName ?value ...?"');
      }
      this.validateVarName(args[0]);
      let value: string = this.getVariable(args[0]);
      for (let i: number = 1; i < args.length; i++) {
        value += args[i];
      }
      this.variables.set(args[0], value);
      return new TclCommandResult(true, '', value, '');
    }
    if (cmd === 'incr') {
      if (args.length < 1 || args.length > 2) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "incr varName ?increment?"');
      }
      this.validateVarName(args[0]);
      const currentText: string = this.getVariable(args[0]);
      const current: number = currentText.length === 0 ? 0 : RestrictedTclConsole.parseStrictInt(currentText);
      const increment: number = args.length === 2 ?
        RestrictedTclConsole.parseStrictInt(args[1]) : 1;
      const next: number = current + increment;
      const result: string = String(next);
      this.variables.set(args[0], result);
      return new TclCommandResult(true, '', result, '');
    }
    if (cmd === 'unset') {
      let start: number = 0;
      let nocomplain: boolean = false;
      if (args.length > 0 && args[0] === '-nocomplain') {
        nocomplain = true;
        start = 1;
      }
      if (start >= args.length) {
        return new TclCommandResult(false, '', '',
          'wrong # args: should be "unset ?-nocomplain? varName ?varName ...?"');
      }
      for (let i: number = start; i < args.length; i++) {
        if (!this.variables.has(args[i]) && !nocomplain) {
          return new TclCommandResult(false, '', '', 'can\'t unset "' + args[i] + '": no such variable');
        }
        this.variables.delete(args[i]);
      }
      return new TclCommandResult(true, '', '', '');
    }
    if (cmd === 'info') {
      if (args.length === 2 && args[0] === 'exists') {
        return new TclCommandResult(true, '', this.variables.has(args[1]) ? '1' : '0', '');
      }
      if (args.length === 1 && args[0] === 'vars') {
        return new TclCommandResult(true, '', RestrictedTclConsole.joinList(Array.from(this.variables.keys())), '');
      }
      return new TclCommandResult(false, '', '', 'unsupported info subcommand');
    }
    if (cmd === 'list') {
      return new TclCommandResult(true, '', RestrictedTclConsole.joinList(args), '');
    }
    if (cmd === 'llength') {
      if (args.length !== 1) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "llength list"');
      }
      return new TclCommandResult(true, '', String(RestrictedTclConsole.splitList(args[0]).length), '');
    }
    if (cmd === 'lindex') {
      if (args.length !== 2) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "lindex list index"');
      }
      const list: string[] = RestrictedTclConsole.splitList(args[0]);
      let idx: number = RestrictedTclConsole.parseStrictInt(args[1]);
      if (idx === -1) {
        idx = list.length - 1;
      } else if (idx < 0) {
        idx = list.length + idx;
      }
      if (idx < 0 || idx >= list.length) {
        return new TclCommandResult(true, '', '', '');
      }
      return new TclCommandResult(true, '', list[idx], '');
    }
    if (cmd === 'join') {
      if (args.length < 1 || args.length > 2) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "join list ?joinString?"');
      }
      const sep: string = args.length === 2 ? args[1] : ' ';
      return new TclCommandResult(true, '', RestrictedTclConsole.splitList(args[0]).join(sep), '');
    }
    if (cmd === 'string') {
      return this.runStringCommand(args);
    }
    if (cmd === 'expr') {
      if (args.length === 0) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "expr arg ?arg ...?"');
      }
      const parser: TclExprParser =
        new TclExprParser(this.substituteVariables(args.join(' ')), this.variables);
      const value: number = parser.evaluate();
      return new TclCommandResult(true, '', String(value), '');
    }
    if (cmd === 'examine') {
      if (args.length !== 1) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "examine signal"');
      }
      return new TclCommandResult(true, '', this.getVariable(args[0]), '');
    }
    if (cmd === 'force') {
      if (args.length !== 2) {
        return new TclCommandResult(false, '', '', 'wrong # args: should be "force signal value"');
      }
      this.validateVarName(args[0]);
      this.variables.set(args[0], args[1]);
      return new TclCommandResult(true, '', args[1], '');
    }
    return new TclCommandResult(false, '', '',
      'TCL command is not permitted in the restricted console: ' + cmd);
  }

  private runStringCommand(args: string[]): TclCommandResult {
    if (args.length < 1) {
      return new TclCommandResult(false, '', '', 'wrong # args: should be "string subcommand ..."');
    }
    const sub: string = args[0];
    if (sub === 'length' && args.length === 2) {
      return new TclCommandResult(true, '', String(args[1].length), '');
    }
    if (sub === 'equal' && args.length === 3) {
      return new TclCommandResult(true, '', args[1] === args[2] ? '1' : '0', '');
    }
    if (sub === 'compare' && args.length === 3) {
      const result: number = args[1] < args[2] ? -1 : (args[1] > args[2] ? 1 : 0);
      return new TclCommandResult(true, '', String(result), '');
    }
    if (sub === 'tolower' && args.length === 2) {
      return new TclCommandResult(true, '', args[1].toLowerCase(), '');
    }
    if (sub === 'toupper' && args.length === 2) {
      return new TclCommandResult(true, '', args[1].toUpperCase(), '');
    }
    if (sub === 'trim' && args.length === 2) {
      return new TclCommandResult(true, '', args[1].trim(), '');
    }
    return new TclCommandResult(false, '', '', 'unsupported string subcommand');
  }

  private validateVarName(name: string): void {
    if (name.length === 0 || name === '__proto__' || name === 'constructor' ||
      name === 'prototype') {
      throw new Error('invalid Tcl variable name');
    }
  }

  private applyProtocolMessages(): void {
    for (let i: number = 0; i < this.messages.length; i++) {
      const msg: TclProtocolMessage = this.messages[i];
      if (msg.type === 1 || msg.type === 3) {
        this.variables.set(msg.name, msg.value);
      } else {
        this.variables.set(msg.name, 'X');
      }
    }
  }

  private static parseProtocolLine(line: string): TclProtocolMessage | null {
    const parts: string[] = line.split(':');
    if (parts.length < 4) {
      return null;
    }
    const type: number = Number.parseInt(parts[0], 10);
    const index: number = Number.parseInt(parts[3], 10);
    if ((type !== 1 && type !== 2 && type !== 3) || !Number.isInteger(index)) {
      return null;
    }
    return new TclProtocolMessage(type, parts[1], parts[2], index);
  }

  static parseStrictInt(text: string): number {
    if (!/^[+-]?\d+$/.test(text.trim())) {
      throw new Error('expected integer but got "' + text + '"');
    }
    const value: number = Number.parseInt(text.trim(), 10);
    if (!Number.isSafeInteger(value)) {
      throw new Error('integer out of range');
    }
    return value;
  }

  private static splitCommands(script: string): string[] {
    const out: string[] = [];
    let current: string = '';
    let braceDepth: number = 0;
    let inQuote: boolean = false;
    let escape: boolean = false;
    for (let i: number = 0; i < script.length; i++) {
      const ch: string = script.charAt(i);
      if (escape) {
        current += ch;
        escape = false;
        continue;
      }
      if (ch === '\\') {
        current += ch;
        escape = true;
        continue;
      }
      if (braceDepth > 0) {
        if (ch === '{') {
          braceDepth++;
        } else if (ch === '}') {
          braceDepth--;
        }
        current += ch;
        continue;
      }
      if (inQuote) {
        if (ch === '"') {
          inQuote = false;
        }
        current += ch;
        continue;
      }
      if (ch === '{') {
        braceDepth = 1;
        current += ch;
      } else if (ch === '"') {
        inQuote = true;
        current += ch;
      } else if (ch === ';' || ch === '\n' || ch === '\r') {
        const trimmed: string = current.trim();
        if (trimmed.length > 0) {
          out.push(trimmed);
        }
        current = '';
      } else {
        current += ch;
      }
    }
    if (braceDepth !== 0) {
      throw new Error('missing close-brace in TCL script');
    }
    if (inQuote) {
      throw new Error('missing quote in TCL script');
    }
    const trimmed: string = current.trim();
    if (trimmed.length > 0) {
      out.push(trimmed);
    }
    return out;
  }

  private tokenize(command: string): TclWord[] {
    const words: TclWord[] = [];
    let i: number = 0;
    while (i < command.length) {
      while (i < command.length && /\s/.test(command.charAt(i))) {
        i++;
      }
      if (i >= command.length) {
        break;
      }
      const ch: string = command.charAt(i);
      if (ch === '{') {
        let depth: number = 1;
        let j: number = i + 1;
        let text: string = '';
        while (j < command.length && depth > 0) {
          const c: string = command.charAt(j);
          if (c === '\\' && j + 1 < command.length) {
            text += c;
            j++;
            text += command.charAt(j);
            j++;
            continue;
          }
          if (c === '{') {
            depth++;
            if (depth > 1) {
              text += c;
            }
          } else if (c === '}') {
            depth--;
            if (depth > 0) {
              text += c;
            }
          } else {
            text += c;
          }
          j++;
        }
        if (depth !== 0) {
          throw new Error('missing close-brace');
        }
        words.push(new TclWord(text, true));
        i = j;
      } else if (ch === '"') {
        let j: number = i + 1;
        let raw: string = '';
        let closed: boolean = false;
        while (j < command.length) {
          const c: string = command.charAt(j);
          if (c === '"') {
            closed = true;
            j++;
            break;
          }
          if (c === '\\' && j + 1 < command.length) {
            raw += RestrictedTclConsole.unescapeChar(command.charAt(j + 1));
            j += 2;
            continue;
          }
          raw += c;
          j++;
        }
        if (!closed) {
          throw new Error('missing quote');
        }
        words.push(new TclWord(this.substituteVariables(raw), false));
        i = j;
      } else {
        let j: number = i;
        let raw: string = '';
        while (j < command.length && !/\s/.test(command.charAt(j))) {
          const c: string = command.charAt(j);
          if (c === '\\' && j + 1 < command.length) {
            raw += RestrictedTclConsole.unescapeChar(command.charAt(j + 1));
            j += 2;
            continue;
          }
          raw += c;
          j++;
        }
        words.push(new TclWord(this.substituteVariables(raw), false));
        i = j;
      }
    }
    return words;
  }

  private substituteVariables(text: string): string {
    let out: string = '';
    let i: number = 0;
    while (i < text.length) {
      const ch: string = text.charAt(i);
      if (ch !== '$') {
        out += ch;
        i++;
        continue;
      }
      if (i + 1 >= text.length) {
        out += '$';
        i++;
        continue;
      }
      if (text.charAt(i + 1) === '{') {
        const close: number = text.indexOf('}', i + 2);
        if (close === -1) {
          throw new Error('missing close-brace for variable name');
        }
        const name: string = text.substring(i + 2, close);
        out += this.getVariable(name);
        i = close + 1;
        continue;
      }
      let j: number = i + 1;
      while (j < text.length && /[A-Za-z0-9_]/.test(text.charAt(j))) {
        j++;
      }
      if (j === i + 1) {
        out += '$';
        i++;
        continue;
      }
      const name: string = text.substring(i + 1, j);
      out += this.getVariable(name);
      i = j;
    }
    return out;
  }

  private static unescapeChar(ch: string): string {
    if (ch === 'n') {
      return '\n';
    }
    if (ch === 't') {
      return '\t';
    }
    if (ch === 'r') {
      return '\r';
    }
    return ch;
  }

  private static splitList(text: string): string[] {
    const parts: string[] = text.trim().split(/\s+/);
    const out: string[] = [];
    for (let i: number = 0; i < parts.length; i++) {
      if (parts[i].length > 0) {
        out.push(parts[i]);
      }
    }
    return out;
  }

  private static joinList(items: string[]): string {
    const parts: string[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const item: string = items[i];
      if (item.length === 0) {
        parts.push('{}');
      } else if (/\s/.test(item)) {
        parts.push('{' + item + '}');
      } else {
        parts.push(item);
      }
    }
    return parts.join(' ');
  }
}

/** Safe integer expression evaluator for the restricted `expr` command. */
class TclExprParser {
  private readonly text: string;
  private readonly variables: Map<string, string>;
  private pos: number = 0;

  constructor(text: string, variables: Map<string, string>) {
    this.text = text;
    this.variables = variables;
  }

  evaluate(): number {
    const value: number = this.parseOr();
    this.skipSpace();
    if (this.pos !== this.text.length) {
      throw new Error('syntax error in expression near "' + this.text.substring(this.pos) + '"');
    }
    return value;
  }

  private skipSpace(): void {
    while (this.pos < this.text.length && /\s/.test(this.text.charAt(this.pos))) {
      this.pos++;
    }
  }

  private peek(prefix: string): boolean {
    this.skipSpace();
    return this.text.startsWith(prefix, this.pos);
  }

  private consume(prefix: string): boolean {
    if (this.peek(prefix)) {
      this.pos += prefix.length;
      return true;
    }
    return false;
  }

  private parseOr(): number {
    let left: number = this.parseAnd();
    while (this.consume('||')) {
      const right: number = this.parseAnd();
      left = (left !== 0 || right !== 0) ? 1 : 0;
    }
    return left;
  }

  private parseAnd(): number {
    let left: number = this.parseComparison();
    while (this.consume('&&')) {
      const right: number = this.parseComparison();
      left = (left !== 0 && right !== 0) ? 1 : 0;
    }
    return left;
  }

  private parseComparison(): number {
    let left: number = this.parseAdditive();
    if (this.consume('==')) {
      const right: number = this.parseAdditive();
      left = left === right ? 1 : 0;
    } else if (this.consume('!=')) {
      const right: number = this.parseAdditive();
      left = left !== right ? 1 : 0;
    } else if (this.consume('<=')) {
      const right: number = this.parseAdditive();
      left = left <= right ? 1 : 0;
    } else if (this.consume('>=')) {
      const right: number = this.parseAdditive();
      left = left >= right ? 1 : 0;
    } else if (this.consume('<')) {
      const right: number = this.parseAdditive();
      left = left < right ? 1 : 0;
    } else if (this.consume('>')) {
      const right: number = this.parseAdditive();
      left = left > right ? 1 : 0;
    }
    return left;
  }

  private parseAdditive(): number {
    let left: number = this.parseMultiplicative();
    while (true) {
      if (this.consume('+')) {
        left = left + this.parseMultiplicative();
      } else if (this.consume('-')) {
        left = left - this.parseMultiplicative();
      } else {
        break;
      }
    }
    return left;
  }

  private parseMultiplicative(): number {
    let left: number = this.parseUnary();
    while (true) {
      if (this.consume('*')) {
        left = left * this.parseUnary();
      } else if (this.consume('/')) {
        const right: number = this.parseUnary();
        if (right === 0) {
          throw new Error('divide by zero');
        }
        left = Math.trunc(left / right);
      } else if (this.consume('%')) {
        const right: number = this.parseUnary();
        if (right === 0) {
          throw new Error('divide by zero');
        }
        left = left - Math.trunc(left / right) * right;
      } else {
        break;
      }
    }
    return left;
  }

  private parseUnary(): number {
    if (this.consume('-')) {
      return -this.parseUnary();
    }
    if (this.consume('+')) {
      return this.parseUnary();
    }
    if (this.consume('!')) {
      return this.parseUnary() === 0 ? 1 : 0;
    }
    return this.parsePrimary();
  }

  private parsePrimary(): number {
    this.skipSpace();
    if (this.consume('(')) {
      const value: number = this.parseOr();
      if (!this.consume(')')) {
        throw new Error('missing close parenthesis in expression');
      }
      return value;
    }
    const start: number = this.pos;
    while (this.pos < this.text.length && /[0-9]/.test(this.text.charAt(this.pos))) {
      this.pos++;
    }
    if (this.pos > start) {
      const raw: string = this.text.substring(start, this.pos);
      const value: number = Number.parseInt(raw, 10);
      if (!Number.isSafeInteger(value)) {
        throw new Error('integer out of range');
      }
      return value;
    }
    if (this.pos < this.text.length && /[A-Za-z_]/.test(this.text.charAt(this.pos))) {
      const nameStart: number = this.pos;
      while (this.pos < this.text.length &&
        /[A-Za-z0-9_]/.test(this.text.charAt(this.pos))) {
        this.pos++;
      }
      const name: string = this.text.substring(nameStart, this.pos);
      const raw: string | undefined = this.variables.get(name);
      if (raw === undefined) {
        throw new Error('can\'t read "' + name + '": no such variable');
      }
      if (raw === 'true') {
        return 1;
      }
      if (raw === 'false') {
        return 0;
      }
      return RestrictedTclConsole.parseStrictInt(raw);
    }
    throw new Error('invalid expression');
  }
}

/**
 * Explicit external-service bridge. The host is responsible for starting the
 * script in a real Tcl process/socket/remote environment; this adapter only
 * implements the Logisim wire protocol and never invokes OS commands itself.
 */
export interface TclExternalHost {
  start(filePath: string): boolean;
  isRunning(): boolean;
  send(line: string): void;
  receive(): string | null;
  stop(): void;
}

export class TclExternalServiceAdapter implements TclProtocolService {
  private readonly host: TclExternalHost;
  private readonly scriptPath: string;
  private started: boolean = false;

  constructor(host: TclExternalHost, scriptPath: string = '') {
    this.host = host;
    this.scriptPath = scriptPath;
  }

  start(): boolean {
    if (!this.started) {
      this.started = this.host.start(this.scriptPath);
    }
    return this.started;
  }

  stop(): void {
    if (this.started) {
      this.host.stop();
      this.started = false;
    }
  }

  isReady(): boolean {
    return this.started && this.host.isRunning();
  }

  sendMessage(line: string): string[] {
    const out: string[] = [];
    if (!this.isReady()) {
      return out;
    }
    this.host.send(line);
    let guard: number = 0;
    let response: string | null = this.host.receive();
    while (response !== null && guard < 10000) {
      guard++;
      if (response.length > 0) {
        out.push(response);
      }
      if (response === 'sync') {
        break;
      }
      response = this.host.receive();
    }
    return out;
  }
}

/** TCL component state (both TCL REDS console and TCL generic). */
export class TclComponentState extends HdlTclState {
  readonly content: VhdlContent | null;
  readonly filePath: string;
  readonly portNames: string[];
  readonly portWidths: number[];
  readonly portIsOutput: boolean[];
  readonly inputCount: number;
  readonly outputCount: number;
  readonly console: RestrictedTclConsole;
  service: TclProtocolService;
  outputValues: Value[];
  prevClockValue: Value = Value.UNKNOWN;
  clockPortMissing: boolean = false;
  private readonly controlled: TclExecutionService;
  private readonly script: string;
  private readonly lastInputs: Map<string, Value> = new Map<string, Value>();
  private controlledScript: string;

  constructor(kind: string, content: VhdlContent | null, filePath: string, script: string,
    portNames: string[], portWidths: number[], portIsOutput: boolean[]) {
    super(kind);
    this.content = content;
    this.filePath = filePath;
    this.portNames = portNames.slice();
    this.portWidths = portWidths.slice();
    this.portIsOutput = portIsOutput.slice();
    let inputs: number = 0;
    let outputs: number = 0;
    for (let i: number = 0; i < portIsOutput.length; i++) {
      if (portIsOutput[i]) {
        outputs++;
      } else {
        inputs++;
      }
    }
    this.inputCount = inputs;
    this.outputCount = outputs;
    this.console = new RestrictedTclConsole(script);
    this.service = this.console;
    this.script = typeof script === 'string' ? script : '';
    this.controlledScript = this.script;
    this.controlled = new TclExecutionService();
    this.outputValues = new Array<Value>(outputs);
    for (let i: number = 0; i < outputs; i++) {
      this.outputValues[i] = Value.unknown(this.outputWidthAt(i));
    }
  }

  setService(service: TclProtocolService | null): void {
    this.service = service === null ? this.console : service;
  }

  useLocalConsole(): void {
    this.service = this.console;
  }

  reset(): void {
    this.outputValues = new Array<Value>(this.outputCount);
    for (let i: number = 0; i < this.outputCount; i++) {
      this.outputValues[i] = Value.unknown(this.outputWidthAt(i));
    }
    this.prevClockValue = Value.UNKNOWN;
  }

  getOutputValue(name: string): Value | null {
    for (let i: number = 0; i < this.portNames.length; i++) {
      if (this.portNames[i] === name && this.portIsOutput[i]) {
        const outIndex: number = this.outputIndexOfPort(i);
        return this.outputValues[outIndex];
      }
    }
    return null;
  }

  /**
   * Bounded controlled execution service backed by TclInterpreter. Exposed so
   * callers can set/get persistent variables, inspect the bounded history ring
   * or invoke TclExecutionService.execute() directly.
   */
  executionService(): TclExecutionService {
    return this.controlled;
  }

  executionHistory(): TclExecutionResult[] {
    return this.controlled.getHistory();
  }

  lastExecution(): TclExecutionResult | null {
    return this.controlled.lastResult();
  }

  setTclVariable(name: string, value: string): void {
    this.controlled.setVariable(name, value);
  }

  getTclVariable(name: string): string {
    return this.controlled.getVariable(name);
  }

  hasTclVariable(name: string): boolean {
    return this.controlled.hasVariable(name);
  }

  /** Script executed automatically on each new clock tick when using the local service. */
  getControlledScript(): string {
    return this.controlledScript;
  }

  /**
   * Replaces the script executed on new clock ticks by the bounded controlled
   * service. An empty script disables tick-driven controlled execution.
   */
  setControlledScript(script: string): void {
    this.controlledScript = typeof script === 'string' ? script : '';
  }

  /** Executes one console line/script through the controlled Tcl service. */
  executeLine(line: string): TclExecutionResult {
    return this.executeScript(line, null);
  }

  /**
   * Executes a script through the bounded TclInterpreter. Input port values are
   * injected as Tcl variables (binary four-state port strings); when inputs is
   * null the last evaluated component inputs are used (missing ports become
   * UNKNOWN). Output port variables are preloaded from current outputs and, on
   * success, published back to outputValues. Errors are reported in the result
   * and lastError without throwing.
   */
  executeScript(script: string, inputs: Map<string, Value> | null = null): TclExecutionResult {
    const currentOutputs: Map<string, Value> = new Map<string, Value>();
    let outCursor: number = 0;
    for (let i: number = 0; i < this.portNames.length; i++) {
      if (this.portIsOutput[i]) {
        currentOutputs.set(this.portNames[i], this.outputValues[outCursor]);
        outCursor++;
      }
    }
    for (let i: number = 0; i < this.portNames.length; i++) {
      if (this.portIsOutput[i]) {
        continue;
      }
      let raw: Value | null = null;
      if (inputs !== null) {
        const supplied: Value | undefined = inputs.get(this.portNames[i]);
        if (supplied !== undefined) {
          raw = supplied;
        }
      } else {
        const previous: Value | undefined = this.lastInputs.get(this.portNames[i]);
        if (previous !== undefined) {
          raw = previous;
        }
      }
      const fitted: Value = fitTclValue(raw, this.portWidths[i]);
      this.controlled.setVariable(this.portNames[i], fitted.toBinaryString());
    }
    const outputKeys: string[] = Array.from(currentOutputs.keys());
    for (let i: number = 0; i < outputKeys.length; i++) {
      const key: string = outputKeys[i];
      const previous: Value | undefined = currentOutputs.get(key);
      if (previous !== undefined) {
        this.controlled.setVariable(key, previous.toBinaryString());
      }
    }
    const result: TclExecutionResult = this.controlled.execute(script);
    if (!result.ok) {
      this.lastError = result.error;
      return result.withOutputs(currentOutputs);
    }
    this.lastError = null;
    const published: Map<string, Value> = new Map<string, Value>();
    let publishCursor: number = 0;
    for (let i: number = 0; i < this.portNames.length; i++) {
      if (!this.portIsOutput[i]) {
        continue;
      }
      const value: Value = parseTclLogicValue(this.controlled.getVariable(this.portNames[i]),
        this.portWidths[i]);
      this.outputValues[publishCursor] = value;
      published.set(this.portNames[i], value);
      publishCursor++;
    }
    return result.withOutputs(published);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    if (!this.service.isReady()) {
      this.lastError = 'tclServiceNotReady';
      return this.outputValues.slice();
    }
    try {
      const total: number = this.portNames.length;
      const allValues: Value[] = new Array<Value>(total);
      let inputCursor: number = 0;
      let outputCursor: number = 0;
      for (let i: number = 0; i < total; i++) {
        if (this.portIsOutput[i]) {
          allValues[i] = this.outputValues[outputCursor];
          outputCursor++;
        } else {
          allValues[i] = inputCursor < inputs.length ? inputs[inputCursor] :
            Value.unknown(this.portWidths[i]);
          inputCursor++;
        }
      }

      let newTick: boolean = false;
      let clockFound: boolean = false;
      for (let i: number = 0; i < total; i++) {
        if (this.portNames[i] === 'sysclk_i') {
          const clockValue: Value = allValues[i];
          newTick = !clockValue.equals(this.prevClockValue);
          if (newTick) {
            this.prevClockValue = clockValue;
          }
          clockFound = true;
          break;
        }
      }
      this.clockPortMissing = !clockFound;
      if (!clockFound) {
        newTick = true;
      }
      for (let i: number = 0; i < total; i++) {
        if (!this.portIsOutput[i]) {
          this.lastInputs.set(this.portNames[i], allValues[i]);
        }
      }

      const responseLines: string[] = [];
      for (let i: number = 0; i < total; i++) {
        const typeCode: number = this.portIsOutput[i] ? 2 : 1;
        const message: string = String(typeCode) + ':' + this.portNames[i] + ':' +
          allValues[i].toBinaryString() + ':' + String(i);
        const lines: string[] = this.service.sendMessage(message);
        for (let j: number = 0; j < lines.length; j++) {
          responseLines.push(lines[j]);
        }
      }
      const syncLines: string[] = this.service.sendMessage(newTick ? 'sync_force' : 'sync_examine');
      for (let j: number = 0; j < syncLines.length; j++) {
        responseLines.push(syncLines[j]);
      }

      if (newTick) {
        for (let i: number = 0; i < responseLines.length; i++) {
          const line: string = responseLines[i];
          if (line === 'sync') {
            break;
          }
          this.applyResponse(line);
        }
      }
      if (newTick && this.service === this.console && this.controlledScript.length > 0) {
        this.executeScript(this.controlledScript, null);
      }
      if (!clockFound) {
        if (this.lastError === null) {
          this.lastError = 'Could not find the \'sysclock\' in the TCL component';
        }
      } else if (this.lastError === 'Could not find the \'sysclock\' in the TCL component') {
        this.lastError = null;
      }
      return this.outputValues.slice();
    } catch (err) {
      this.lastError = 'tclServiceError: ' + String(err);
      return this.outputValues.slice();
    }
  }

  private applyResponse(line: string): void {
    const parameters: string[] = line.split(':');
    if (parameters.length < 3) {
      return;
    }
    const busValue: string = parameters[1];
    const portId: number = Number.parseInt(parameters[2], 10);
    if (!Number.isInteger(portId) || portId < 0 || portId >= this.portNames.length) {
      return;
    }
    if (!this.portIsOutput[portId]) {
      return;
    }
    const outIndex: number = this.outputIndexOfPort(portId);
    this.outputValues[outIndex] = decodeBusResponse(busValue, this.portWidths[portId]);
  }

  private outputIndexOfPort(portIndex: number): number {
    let outIndex: number = 0;
    for (let i: number = 0; i < portIndex; i++) {
      if (this.portIsOutput[i]) {
        outIndex++;
      }
    }
    return outIndex;
  }

  private outputWidthAt(outIndex: number): number {
    let cursor: number = 0;
    for (let i: number = 0; i < this.portIsOutput.length; i++) {
      if (this.portIsOutput[i]) {
        if (cursor === outIndex) {
          return this.portWidths[i];
        }
        cursor++;
      }
    }
    return 1;
  }
}

/* -------------------------------------------------------------------------- */
/* Port/component builders                                                     */
/* -------------------------------------------------------------------------- */

interface PortSpec {
  name: string;
  direction: string;
  width: number;
}

function buildPorts(specs: PortSpec[]): HdlTclPortDefinition[] {
  const inputSpecs: PortSpec[] = [];
  const outputSpecs: PortSpec[] = [];
  for (let i: number = 0; i < specs.length; i++) {
    if (specs[i].direction === HDL_TCL_PORT_INPUT) {
      inputSpecs.push(specs[i]);
    } else {
      outputSpecs.push(specs[i]);
    }
  }
  const ports: HdlTclPortDefinition[] = [];
  for (let i: number = 0; i < inputSpecs.length; i++) {
    ports.push(new HdlTclPortDefinition(inputSpecs[i].name, HDL_TCL_PORT_INPUT,
      inputSpecs[i].width, 0, i * HDL_TCL_PORT_GAP + HDL_TCL_HEIGHT,
      i, i));
  }
  for (let i: number = 0; i < outputSpecs.length; i++) {
    ports.push(new HdlTclPortDefinition(outputSpecs[i].name, HDL_TCL_PORT_OUTPUT,
      outputSpecs[i].width, HDL_TCL_WIDTH, i * HDL_TCL_PORT_GAP + HDL_TCL_HEIGHT,
      inputSpecs.length + i, inputSpecs.length + i));
  }
  return ports;
}

function portsToSpecs(ports: ParsedHdlPort[]): PortSpec[] {
  const specs: PortSpec[] = [];
  for (let i: number = 0; i < ports.length; i++) {
    specs.push({ name: ports[i].name, direction: ports[i].direction, width: ports[i].width });
  }
  return specs;
}

function createDefinition(componentName: string, id: string, library: string, category: string,
  requiresGlobalClock: boolean, clockPortName: string, specs: PortSpec[], state: HdlTclState,
  attributes: Record<string, string>): HdlTclDefinition {
  const ports: HdlTclPortDefinition[] = buildPorts(specs);
  const inputPorts: Port[] = [];
  const outputPorts: Port[] = [];
  for (let i: number = 0; i < ports.length; i++) {
    const p: HdlTclPortDefinition = ports[i];
    if (p.isOutput) {
      outputPorts.push(new Port(p.width, p.delay));
    } else {
      inputPorts.push(new Port(p.width, p.delay));
    }
  }
  const node: ComponentNode = new ComponentNode(id, inputPorts, outputPorts, state);
  return new HdlTclDefinition(componentName, id, library, category, requiresGlobalClock,
    clockPortName, node, ports, state, attributes);
}

function attrString(attributes: Record<string, string>, name: string,
  defaultValue: string): string {
  const value: string | undefined = attributes[name];
  return value === undefined ? defaultValue : value;
}

function boolAttrString(value: boolean): string {
  return value ? 'true' : 'false';
}

function copyAttributes(attributes: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const keys: string[] = Object.keys(attributes);
  for (let i: number = 0; i < keys.length; i++) {
    out[keys[i]] = attributes[keys[i]];
  }
  return out;
}

/* -------------------------------------------------------------------------- */
/* Concrete component factories                                                */
/* -------------------------------------------------------------------------- */

function buildVhdlEntity(id: string, attributes: Record<string, string>): HdlTclDefinition {
  const attrs: Record<string, string> = copyAttributes(attributes);
  const hasContent: boolean = attrs['content'] !== undefined;
  const contentText: string = hasContent ? attrs['content'] : VHDL_TEMPLATE;
  const content: VhdlContent = VhdlContent.parse(contentText);
  const label: string = attrString(attrs, 'label', '');
  const labelFont: string = attrString(attrs, 'labelFont', DEFAULT_LABEL_FONT);
  const labelVisibility: boolean = attrString(attrs, 'labelVisibility', 'false') === 'true';
  const simName: string = attrString(attrs, 'vhdlSimName', '');
  attrs['content'] = contentText;
  attrs['label'] = label;
  attrs['labelFont'] = labelFont;
  attrs['labelVisibility'] = boolAttrString(labelVisibility);
  attrs['vhdlSimName'] = simName;

  let settledSimName: string = simName;
  if (label !== '') {
    settledSimName = content.name.toLowerCase() + '_' + label.toLowerCase();
  }
  const state: VhdlEntityState = new VhdlEntityState(content, label, settledSimName);
  const specs: PortSpec[] = portsToSpecs(content.inputs).concat(portsToSpecs(content.outputs));
  return createDefinition('VHDL Entity', id, 'HDL-IP', 'HDL-IP', true, '', specs, state, attrs);
}

function buildBlifComponent(id: string, attributes: Record<string, string>): HdlTclDefinition {
  const attrs: Record<string, string> = copyAttributes(attributes);
  const hasContent: boolean = attrs['content'] !== undefined;
  const contentText: string = hasContent ? attrs['content'] : BLIF_TEMPLATE;
  const content: BlifContent = BlifContent.parse(contentText);
  const label: string = attrString(attrs, 'label', '');
  const labelFont: string = attrString(attrs, 'labelFont', DEFAULT_LABEL_FONT);
  const labelVisibility: boolean = attrString(attrs, 'labelVisibility', 'false') === 'true';
  attrs['content'] = contentText;
  attrs['label'] = label;
  attrs['labelFont'] = labelFont;
  attrs['labelVisibility'] = boolAttrString(labelVisibility);

  const state: BlifComponentState = new BlifComponentState(content);
  const specs: PortSpec[] = portsToSpecs(content.inputs).concat(portsToSpecs(content.outputs));
  return createDefinition('BLIF Component', id, 'HDL-IP', 'HDL-IP', false, '', specs, state, attrs);
}

function tclConsoleRedsSpecs(): PortSpec[] {
  const inputs: PortSpec[] = [];
  const outputs: PortSpec[] = [];
  outputs.push({ name: 'S0_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S1_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S2_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S3_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S4_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S5_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S6_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S7_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S8_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S9_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S10_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S11_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S12_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S13_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S14_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'S15_sti', direction: HDL_TCL_PORT_OUTPUT, width: 1 });
  outputs.push({ name: 'Val_A_sti', direction: HDL_TCL_PORT_OUTPUT, width: 16 });
  outputs.push({ name: 'Val_B_sti', direction: HDL_TCL_PORT_OUTPUT, width: 16 });
  outputs.push({ name: 'rst_o', direction: HDL_TCL_PORT_OUTPUT, width: 1 });

  inputs.push({ name: 'Hex0_obs', direction: HDL_TCL_PORT_INPUT, width: 4 });
  inputs.push({ name: 'Hex1_obs', direction: HDL_TCL_PORT_INPUT, width: 4 });
  for (let i: number = 0; i < 16; i++) {
    inputs.push({ name: 'L' + String(i) + '_obs', direction: HDL_TCL_PORT_INPUT, width: 1 });
  }
  inputs.push({ name: 'Result_A_obs', direction: HDL_TCL_PORT_INPUT, width: 16 });
  inputs.push({ name: 'Result_B_obs', direction: HDL_TCL_PORT_INPUT, width: 16 });
  inputs.push({ name: 'seg7_obs', direction: HDL_TCL_PORT_INPUT, width: 8 });
  inputs.push({ name: 'sysclk_i', direction: HDL_TCL_PORT_INPUT, width: 1 });
  inputs.push({ name: 'rst_in', direction: HDL_TCL_PORT_INPUT, width: 1 });
  return inputs.concat(outputs);
}

function buildTclConsoleReds(id: string, attributes: Record<string, string>): HdlTclDefinition {
  const attrs: Record<string, string> = copyAttributes(attributes);
  const filePath: string = attrString(attrs, 'filePath', '');
  const label: string = attrString(attrs, 'label', '');
  const labelFont: string = attrString(attrs, 'labelFont', DEFAULT_LABEL_FONT);
  attrs['filePath'] = filePath;
  attrs['label'] = label;
  attrs['labelFont'] = labelFont;
  const script: string = attrString(attrs, 'script', '');
  const specs: PortSpec[] = tclConsoleRedsSpecs();
  const names: string[] = [];
  const widths: number[] = [];
  const isOutput: boolean[] = [];
  for (let i: number = 0; i < specs.length; i++) {
    names.push(specs[i].name);
    widths.push(specs[i].width);
    isOutput.push(specs[i].direction === HDL_TCL_PORT_OUTPUT);
  }
  const state: TclComponentState = new TclComponentState('TCL REDS console', null, filePath,
    script, names, widths, isOutput);
  return createDefinition('TCL REDS console', id, 'TCL', 'TCL', false, 'sysclk_i', specs,
    state, attrs);
}

function buildTclGeneric(id: string, attributes: Record<string, string>): HdlTclDefinition {
  const attrs: Record<string, string> = copyAttributes(attributes);
  const hasContent: boolean = attrs['content'] !== undefined;
  const contentText: string = hasContent ? attrs['content'] : TCL_ENTITY_TEMPLATE;
  const content: VhdlContent = VhdlContent.parse(contentText);
  const filePath: string = attrString(attrs, 'filePath', '');
  const label: string = attrString(attrs, 'label', '');
  const labelFont: string = attrString(attrs, 'labelFont', DEFAULT_LABEL_FONT);
  attrs['filePath'] = filePath;
  attrs['content'] = contentText;
  attrs['label'] = label;
  attrs['labelFont'] = labelFont;
  const script: string = attrString(attrs, 'script', '');
  const specs: PortSpec[] = portsToSpecs(content.inputs).concat(portsToSpecs(content.outputs));
  const names: string[] = [];
  const widths: number[] = [];
  const isOutput: boolean[] = [];
  for (let i: number = 0; i < specs.length; i++) {
    names.push(specs[i].name);
    widths.push(specs[i].width);
    isOutput.push(specs[i].direction === HDL_TCL_PORT_OUTPUT);
  }
  const state: TclComponentState = new TclComponentState('TCL generic', content, filePath,
    script, names, widths, isOutput);
  return createDefinition('TCL generic', id, 'TCL', 'TCL', false, 'sysclk_i', specs, state, attrs);
}

/* -------------------------------------------------------------------------- */
/* Serialization and factory                                                   */
/* -------------------------------------------------------------------------- */

export function serializeHdlTclAttributes(definition: HdlTclDefinition): Record<string, string> {
  const out: Record<string, string> = {};
  if (definition.state instanceof VhdlEntityState) {
    out['content'] = definition.state.content.getContent();
    out['label'] = attrString(definition.attributes, 'label', '');
    out['labelFont'] = attrString(definition.attributes, 'labelFont', DEFAULT_LABEL_FONT);
    out['labelVisibility'] = attrString(definition.attributes, 'labelVisibility', 'false');
    // vhdlSimName is hidden and isToSave() == false upstream.
  } else if (definition.state instanceof BlifComponentState) {
    out['content'] = definition.state.content.getContent();
    out['label'] = attrString(definition.attributes, 'label', '');
    out['labelFont'] = attrString(definition.attributes, 'labelFont', DEFAULT_LABEL_FONT);
    out['labelVisibility'] = attrString(definition.attributes, 'labelVisibility', 'false');
  } else if (definition.state instanceof TclComponentState) {
    const state: TclComponentState = definition.state;
    out['filePath'] = state.filePath;
    if (state.content !== null) {
      out['content'] = state.content.getContent();
    }
    out['label'] = attrString(definition.attributes, 'label', '');
    out['labelFont'] = attrString(definition.attributes, 'labelFont', DEFAULT_LABEL_FONT);
  }
  return out;
}

function normalizeComponentName(name: string): string {
  let normalized: string = name.trim().toLowerCase();
  const lastDot: number = normalized.lastIndexOf('.');
  if (lastDot !== -1) {
    normalized = normalized.substring(lastDot + 1);
  }
  normalized = normalized.replace(/_/g, ' ').replace(/[-]+/g, ' ');
  return normalized.replace(/\s+/g, ' ').trim();
}

export function createHdlTclComponent(componentName: string, id: string,
  attributes: Record<string, string> = {}): HdlTclDefinition {
  if (typeof componentName !== 'string') {
    throw new Error('HDL/TCL component name must be a string');
  }
  if (typeof id !== 'string' || id.length === 0) {
    throw new Error('HDL/TCL component id must be a non-empty string');
  }
  const attrs: Record<string, string> = attributes === null || attributes === undefined ?
    {} : attributes;
  const name: string = normalizeComponentName(componentName);
  if (name === 'vhdl entity' || name === 'vhdl entity component' || name === 'vhdl' ||
    name === 'vhdlentitycomponent' || name === 'vhdlcomponent') {
    return buildVhdlEntity(id, attrs);
  }
  if (name === 'blif component' || name === 'blif circuit' || name === 'blif' ||
    name === 'blifcircuit' || name === 'blifcircuitcomponent' || name === 'blifcomponent') {
    return buildBlifComponent(id, attrs);
  }
  if (name === 'tcl reds console' || name === 'tcl console reds' ||
    name === 'tclconsolereds' || name === 'tcl reds' || name === 'reds console') {
    return buildTclConsoleReds(id, attrs);
  }
  if (name === 'tcl generic' || name === 'tclgeneric' || name === 'tcl generic component') {
    return buildTclGeneric(id, attrs);
  }
  throw new Error('Unsupported HDL/TCL component "' + componentName + '"');
}

/* -------------------------------------------------------------------------- */
/* Self-check helpers (used by temporary tests; safe to call at runtime)       */
/* -------------------------------------------------------------------------- */

export interface HdlTclSelfCheckResult {
  passed: boolean;
  checks: string[];
  failures: string[];
}

/** Small built-in smoke self-check for parser and factory invariants. */
export function runHdlTclSelfCheck(): HdlTclSelfCheckResult {
  const checks: string[] = [];
  const failures: string[] = [];
  const record = (ok: boolean, name: string, detail: string): void => {
    if (ok) {
      checks.push(name);
    } else {
      failures.push(name + ': ' + detail);
    }
  };
  try {
    const vhdl: HdlTclDefinition = createHdlTclComponent('VHDL Entity', 'sc-vhdl', {});
    record(vhdl.ports.length === 4, 'vhdl default ports', 'count=' + vhdl.ports.length);
    const valPort: HdlTclPortDefinition | null = vhdl.port('val_i');
    record(valPort !== null && valPort.width === 4,
      'vhdl default vector width', 'expected val_i width 4');
    record(vhdl.requiresGlobalClock, 'vhdl global clock flag', 'expected true');
  } catch (err) {
    record(false, 'vhdl default', String(err));
  }
  try {
    const blif: HdlTclDefinition = createHdlTclComponent('BLIF Component', 'sc-blif', {});
    record(blif.ports.length === 3, 'blif default ports', 'count=' + blif.ports.length);
    const state: BlifComponentState = blif.state as BlifComponentState;
    record(state.content.name === 'lightswitch', 'blif model name', state.content.name);
  } catch (err) {
    record(false, 'blif default', String(err));
  }
  try {
    const reds: HdlTclDefinition = createHdlTclComponent('TCL REDS console', 'sc-reds', {});
    record(reds.ports.length === 42, 'tcl reds ports', 'count=' + reds.ports.length);
    record(reds.port('sysclk_i') !== null, 'tcl reds sysclk_i', 'missing');
  } catch (err) {
    record(false, 'tcl reds default', String(err));
  }
  try {
    const generic: HdlTclDefinition = createHdlTclComponent('TCL generic', 'sc-tcl', {});
    record(generic.ports.length === 4, 'tcl generic default ports',
      'count=' + generic.ports.length);
  } catch (err) {
    record(false, 'tcl generic default', String(err));
  }
  try {
    const console: RestrictedTclConsole = new RestrictedTclConsole();
    const denied: TclCommandResult = console.execute('exec whoami');
    record(!denied.ok, 'tcl deny exec', 'exec was accepted');
    const expr: TclCommandResult = console.execute('set x 4; expr {$x * 2 + 1}');
    record(expr.ok && expr.value === '9', 'tcl expr/set',
      'ok=' + expr.ok + ' value=' + expr.value + ' err=' + expr.error);
  } catch (err) {
    record(false, 'tcl console', String(err));
  }
  return { passed: failures.length === 0, checks: checks, failures: failures };
}
