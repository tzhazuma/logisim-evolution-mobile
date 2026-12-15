/**
 * Logisim Mobile - deterministic structural VHDL and Verilog generator for
 * FpgaNetlist.
 *
 * Entity/module ports come from the circuit pins in the netlist, or from the
 * supplied FPGA constraints (FpgaConstraint[] from generateFpgaConstraints or
 * FpgaPortSpec[]) when present. Internal nets become signal/wire declarations,
 * gates and constants become concurrent assignments, splitters become bit-slice
 * assignments, and D flip-flops / registers become clocked processes / always
 * blocks. When constraints are supplied the file starts with a comment header
 * mapping every port bit to its assigned board pin.
 */

import { FpgaNetlist } from './FpgaNetlist';
import type {
  FpgaNetlistCell, FpgaNetlistPort, FpgaCellType, FpgaSplitterBit
} from './FpgaNetlist';
import { FpgaConstraint, FpgaPortSpec } from './FpgaConstraints';
import type { FpgaPinDirection } from './FpgaBoardModel';

export type FpgaHdlConstraints = FpgaConstraint[] | FpgaPortSpec[] | null;

class FpgaConstraintPortView {
  readonly name: string;
  readonly width: number;
  readonly direction: FpgaPinDirection;
  readonly pins: string[];

  constructor(name: string, width: number, direction: FpgaPinDirection,
    pins: string[]) {
    this.name = name;
    this.width = width;
    this.direction = direction;
    this.pins = pins.slice();
  }
}

class FpgaHdlEffectivePort {
  readonly name: string;
  readonly originalName: string;
  readonly width: number;
  readonly direction: FpgaPinDirection;
  readonly netId: number;

  constructor(name: string, originalName: string, width: number,
    direction: FpgaPinDirection, netId: number) {
    this.name = name;
    this.originalName = originalName;
    this.width = width;
    this.direction = direction;
    this.netId = netId;
  }
}

class FpgaHdlEmitter {
  private readonly netlist: FpgaNetlist;
  private readonly constraints: FpgaConstraintPortView[];
  private readonly hasConstraints: boolean;
  private readonly vhdl: boolean;
  private readonly ports: FpgaHdlEffectivePort[] = [];
  private readonly netNames: Map<number, string> = new Map<number, string>();
  private readonly canonicalPorts: Map<number, FpgaHdlEffectivePort> =
    new Map<number, FpgaHdlEffectivePort>();
  private readonly netWidths: Map<number, number> = new Map<number, number>();
  private readonly drivenBase: Set<number> = new Set<number>();
  private readonly drivenNets: Set<number> = new Set<number>();
  private readonly proceduralNets: Set<number> = new Set<number>();

  constructor(netlist: FpgaNetlist, constraints: FpgaConstraintPortView[],
    hasConstraints: boolean, vhdl: boolean) {
    this.netlist = netlist;
    this.constraints = constraints;
    this.hasConstraints = hasConstraints;
    this.vhdl = vhdl;
  }

  emit(): string {
    this.collectWidths();
    this.collectPorts();
    this.assignNetNames();
    this.computeDrivers();

    const lines: string[] = [];
    this.appendHeader(lines);
    if (this.vhdl) {
      this.appendVhdl(lines);
    } else {
      this.appendVerilog(lines);
    }
    return lines.join('\n') + '\n';
  }

  private collectWidths(): void {
    for (let i: number = 0; i < this.netlist.nets.length; i++) {
      const net = this.netlist.nets[i];
      this.netWidths.set(net.id, net.width);
    }
  }

  private collectPorts(): void {
    const byName: Map<string, FpgaNetlistPort> =
      new Map<string, FpgaNetlistPort>();
    const byLowerName: Map<string, FpgaNetlistPort> =
      new Map<string, FpgaNetlistPort>();
    for (let i: number = 0; i < this.netlist.ports.length; i++) {
      const port: FpgaNetlistPort = this.netlist.ports[i];
      if (!byName.has(port.name)) {
        byName.set(port.name, port);
      }
      const lower: string = port.name.toLowerCase();
      if (!byLowerName.has(lower)) {
        byLowerName.set(lower, port);
      }
    }
    const usedNames: Set<string> = new Set<string>();
    if (this.hasConstraints) {
      for (let i: number = 0; i < this.constraints.length; i++) {
        const constraint: FpgaConstraintPortView = this.constraints[i];
        const originalName: string = constraint.name.trim();
        const name: string = this.uniqueName(
          FpgaNetlist.sanitizeIdentifier(originalName), usedNames);
        let netId: number = -1;
        let matched: FpgaNetlistPort | undefined = byName.get(originalName);
        if (matched === undefined) {
          matched = byLowerName.get(originalName.toLowerCase());
        }
        if (matched !== undefined) {
          netId = matched.netId;
        }
        this.ports.push(new FpgaHdlEffectivePort(name, originalName,
          constraint.width, constraint.direction, netId));
      }
    } else {
      for (let i: number = 0; i < this.netlist.ports.length; i++) {
        const port: FpgaNetlistPort = this.netlist.ports[i];
        const originalName: string = port.name.trim();
        const name: string = this.uniqueName(
          FpgaNetlist.sanitizeIdentifier(originalName), usedNames);
        let netId: number = -1;
        for (let j: number = 0; j < this.netlist.ports.length; j++) {
          if (this.netlist.ports[j].name === originalName) {
            netId = this.netlist.ports[j].netId;
            break;
          }
        }
        this.ports.push(new FpgaHdlEffectivePort(name, originalName,
          port.width, port.direction, netId));
      }
    }
  }

  private assignNetNames(): void {
    const used: Set<string> = new Set<string>();
    for (let i: number = 0; i < this.ports.length; i++) {
      used.add(this.ports[i].name);
    }
    for (let i: number = 0; i < this.ports.length; i++) {
      const port: FpgaHdlEffectivePort = this.ports[i];
      if (port.netId < 0) {
        continue;
      }
      const current: FpgaHdlEffectivePort | undefined =
        this.canonicalPorts.get(port.netId);
      if (current === undefined ||
        FpgaHdlEmitter.score(port.direction) <
        FpgaHdlEmitter.score(current.direction)) {
        this.canonicalPorts.set(port.netId, port);
      }
    }
    this.canonicalPorts.forEach((port: FpgaHdlEffectivePort,
      netId: number) => {
      this.netNames.set(netId, port.name);
    });
    const ids: Set<number> = new Set<number>();
    for (let i: number = 0; i < this.netlist.nets.length; i++) {
      ids.add(this.netlist.nets[i].id);
    }
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].netId >= 0) {
        ids.add(this.ports[i].netId);
      }
    }
    for (let i: number = 0; i < this.netlist.cells.length; i++) {
      const cell: FpgaNetlistCell = this.netlist.cells[i];
      cell.inputs.forEach((netId: number) => {
        ids.add(netId);
      });
      cell.outputs.forEach((netId: number) => {
        ids.add(netId);
      });
    }
    const sorted: number[] = [];
    ids.forEach((id: number) => {
      sorted.push(id);
    });
    sorted.sort((a: number, b: number) => a - b);
    for (let i: number = 0; i < sorted.length; i++) {
      const id: number = sorted[i];
      if (!this.netNames.has(id)) {
        this.netNames.set(id, this.uniqueName('net_' + id, used));
      }
    }
  }

  private static score(direction: FpgaPinDirection): number {
    if (direction === 'input') {
      return 0;
    }
    if (direction === 'bidir') {
      return 1;
    }
    if (direction === 'output') {
      return 2;
    }
    return 3;
  }

  private uniqueName(base: string, used: Set<string>): string {
    let candidate: string = base;
    let suffix: number = 2;
    while (used.has(candidate)) {
      candidate = base + '_' + suffix;
      suffix++;
    }
    used.add(candidate);
    return candidate;
  }

  private computeDrivers(): void {
    for (let i: number = 0; i < this.ports.length; i++) {
      const port: FpgaHdlEffectivePort = this.ports[i];
      if (port.netId >= 0 &&
        (port.direction === 'input' || port.direction === 'bidir')) {
        this.drivenBase.add(port.netId);
      }
    }
    for (let i: number = 0; i < this.netlist.cells.length; i++) {
      const cell: FpgaNetlistCell = this.netlist.cells[i];
      if (cell.type === 'SPLITTER') {
        continue;
      }
      cell.outputs.forEach((netId: number) => {
        this.drivenBase.add(netId);
      });
      if (cell.type === 'DFF' || cell.type === 'REGISTER') {
        const q: number | undefined = cell.outputs.get('q');
        if (q !== undefined) {
          this.proceduralNets.add(q);
        }
      }
    }
    this.drivenBase.forEach((netId: number) => {
      this.drivenNets.add(netId);
    });
    let changed: boolean = true;
    while (changed) {
      changed = false;
      for (let i: number = 0; i < this.netlist.cells.length; i++) {
        const cell: FpgaNetlistCell = this.netlist.cells[i];
        if (cell.type !== 'SPLITTER') {
          continue;
        }
        const combined: number | undefined = cell.outputs.get('combined');
        if (combined === undefined) {
          continue;
        }
        for (let b: number = 0; b < cell.splitterBits.length; b++) {
          const bit: FpgaSplitterBit = cell.splitterBits[b];
          const end: number | undefined =
            cell.outputs.get('end' + bit.endNumber);
          if (end === undefined) {
            continue;
          }
          if (this.drivenNets.has(combined) || this.drivenNets.has(end)) {
            if (!this.drivenNets.has(combined)) {
              this.drivenNets.add(combined);
              changed = true;
            }
            if (!this.drivenNets.has(end)) {
              this.drivenNets.add(end);
              changed = true;
            }
          }
        }
      }
    }
  }

  private netName(netId: number): string {
    const name: string | undefined = this.netNames.get(netId);
    return name === undefined ? 'net_' + netId : name;
  }

  private netWidth(netId: number): number {
    const width: number | undefined = this.netWidths.get(netId);
    return width === undefined ? 1 : width;
  }

  private portType(width: number): string {
    if (width <= 1) {
      return 'STD_LOGIC';
    }
    return 'STD_LOGIC_VECTOR(' + (width - 1) + ' downto 0)';
  }

  private bitRef(netId: number, bit: number): string {
    const name: string = this.netName(netId);
    const width: number = this.netWidth(netId);
    if (width <= 1) {
      return name;
    }
    return this.vhdl ? name + '(' + bit + ')' : name + '[' + bit + ']';
  }

  private constLiteral(bits: string, width: number): string {
    if (this.vhdl) {
      if (width <= 1) {
        const bit: string = bits.length === 0 ? '0' :
          bits.charAt(bits.length - 1);
        return '\'' + bit + '\'';
      }
      return '"' + bits + '"';
    }
    return width + '\'b' + bits;
  }

  private zeroLiteral(width: number): string {
    if (this.vhdl) {
      return width <= 1 ? '\'0\'' : '(others => \'0\')';
    }
    return width <= 1 ? '1\'b0' : '{' + width + '{1\'b0}}';
  }

  private lit1(): string {
    return this.vhdl ? '\'1\'' : '1\'b1';
  }

  private lit0(): string {
    return this.vhdl ? '\'0\'' : '1\'b0';
  }

  // ----------------------------------------------------------------------------
  // Expressions

  private notExpr(a: string): string {
    return this.vhdl ? '(not ' + a + ')' : '(~' + a + ')';
  }

  private andExpr(a: string, b: string): string {
    return this.vhdl ? '(' + a + ' and ' + b + ')' :
      '(' + a + ' & ' + b + ')';
  }

  private orExpr(a: string, b: string): string {
    return this.vhdl ? '(' + a + ' or ' + b + ')' :
      '(' + a + ' | ' + b + ')';
  }

  private xorExpr(a: string, b: string): string {
    return this.vhdl ? '(' + a + ' xor ' + b + ')' :
      '(' + a + ' ^ ' + b + ')';
  }

  private fold(values: string[], op: string): string {
    if (values.length === 0) {
      return this.lit0();
    }
    let result: string = values[0];
    for (let i: number = 1; i < values.length; i++) {
      if (op === 'and') {
        result = this.andExpr(result, values[i]);
      } else if (op === 'or') {
        result = this.orExpr(result, values[i]);
      } else {
        result = this.xorExpr(result, values[i]);
      }
    }
    return result;
  }

  private exactlyOne(values: string[]): string {
    const n: number = values.length;
    if (n === 0) {
      return this.lit0();
    }
    if (n === 1) {
      return values[0];
    }
    if (n === 2) {
      return this.xorExpr(values[0], values[1]);
    }
    const prefixOne: string = this.exactlyOne(values.slice(0, n - 1));
    const prefixAny: string = this.fold(values.slice(0, n - 1), 'or');
    const last: string = values[n - 1];
    return this.orExpr(this.andExpr(prefixOne, this.notExpr(last)),
      this.andExpr(this.notExpr(prefixAny), last));
  }

  private inputRefs(cell: FpgaNetlistCell): string[] {
    const refs: string[] = [];
    for (let i: number = 0; i < cell.inputCount; i++) {
      const net: number | undefined = cell.inputs.get('in' + i);
      let ref: string = net === undefined ? this.lit0() : this.netName(net);
      if (cell.negatedInput(i)) {
        ref = this.notExpr(ref);
      }
      refs.push(ref);
    }
    return refs;
  }

  private gateExpression(cell: FpgaNetlistCell): string {
    if (cell.type === 'NOT') {
      const net: number | undefined = cell.inputs.get('in');
      return this.notExpr(net === undefined ? this.lit0() : this.netName(net));
    }
    if (cell.type === 'BUFFER') {
      const net: number | undefined = cell.inputs.get('in');
      return net === undefined ? this.lit0() : this.netName(net);
    }
    const refs: string[] = this.inputRefs(cell);
    switch (cell.type) {
      case 'AND':
        return this.fold(refs, 'and');
      case 'OR':
        return this.fold(refs, 'or');
      case 'NAND':
        return this.notExpr(this.fold(refs, 'and'));
      case 'NOR':
        return this.notExpr(this.fold(refs, 'or'));
      case 'XOR':
        return cell.xorOdd || refs.length === 2 ? this.fold(refs, 'xor') :
          this.exactlyOne(refs);
      case 'XNOR':
        return cell.xorOdd || refs.length === 2 ?
          this.notExpr(this.fold(refs, 'xor')) :
          this.notExpr(this.exactlyOne(refs));
      default:
        return this.lit0();
    }
  }

  // ----------------------------------------------------------------------------
  // Header

  private appendHeader(lines: string[]): void {
    const comment: string = this.vhdl ? '-- ' : '// ';
    lines.push(comment + 'Generated by Logisim Mobile FpgaHdlGenerator');
    lines.push(comment + 'Circuit: ' + this.netlist.circuitName);
    if (this.hasConstraints) {
      lines.push(comment + 'FPGA pin constraints');
      lines.push(comment + 'format: PORT[BIT] -> BOARD_PIN');
      for (let i: number = 0; i < this.constraints.length; i++) {
        const port: FpgaConstraintPortView = this.constraints[i];
        for (let bit: number = 0; bit < port.width; bit++) {
          const pin: string = bit < port.pins.length ? port.pins[bit] : '-';
          lines.push(comment + port.name + '[' + bit + '] -> ' + pin);
        }
      }
    }
    lines.push('');
  }

  // ----------------------------------------------------------------------------
  // VHDL

  private appendVhdl(lines: string[]): void {
    lines.push('library IEEE;');
    lines.push('use IEEE.STD_LOGIC_1164.ALL;');
    lines.push('');
    lines.push('entity ' + this.netlist.topName + ' is');
    if (this.ports.length > 0) {
      lines.push('  port (');
      for (let i: number = 0; i < this.ports.length; i++) {
        const port: FpgaHdlEffectivePort = this.ports[i];
        const mode: string = port.direction === 'input' ? 'in' :
          port.direction === 'output' ? 'out' : 'inout';
        let line: string = '    ' + port.name + ' : ' + mode + ' ' +
          this.portType(port.width);
        if (i + 1 < this.ports.length) {
          line += ';';
        }
        lines.push(line);
      }
      lines.push('  );');
    }
    lines.push('end entity ' + this.netlist.topName + ';');
    lines.push('');
    lines.push('architecture structural of ' + this.netlist.topName + ' is');
    const entityNames: Set<string> = new Set<string>();
    for (let i: number = 0; i < this.ports.length; i++) {
      entityNames.add(this.ports[i].name);
    }
    const ids: Set<number> = new Set<number>();
    for (let i: number = 0; i < this.netlist.nets.length; i++) {
      ids.add(this.netlist.nets[i].id);
    }
    this.netNames.forEach((name: string, id: number) => {
      ids.add(id);
    });
    const sorted: number[] = [];
    ids.forEach((id: number) => {
      sorted.push(id);
    });
    sorted.sort((a: number, b: number) => a - b);
    for (let i: number = 0; i < sorted.length; i++) {
      const id: number = sorted[i];
      const name: string | undefined = this.netNames.get(id);
      if (name === undefined || entityNames.has(name)) {
        continue;
      }
      lines.push('  signal ' + name + ' : ' + this.portType(this.netWidth(id)) +
        ';');
    }
    lines.push('begin');
    this.appendAliases(lines);
    this.appendSplitterAssignments(lines);
    for (let i: number = 0; i < this.netlist.cells.length; i++) {
      this.appendCellVhdl(lines, this.netlist.cells[i]);
    }
    lines.push('end architecture structural;');
  }

  private appendCellVhdl(lines: string[], cell: FpgaNetlistCell): void {
    switch (cell.type) {
      case 'SPLITTER':
        return;
      case 'CONSTANT': {
        const net: number | undefined = cell.outputs.get('out');
        if (net === undefined) {
          return;
        }
        lines.push('  -- ' + cell.id + ' (' + cell.componentName + ')');
        lines.push('  ' + this.netName(net) + ' <= ' +
          this.constLiteral(cell.constantBits, cell.width) + ';');
        return;
      }
      case 'NOT':
      case 'BUFFER':
      case 'AND':
      case 'OR':
      case 'XOR':
      case 'XNOR':
      case 'NAND':
      case 'NOR': {
        const net: number | undefined = cell.outputs.get('out');
        if (net === undefined) {
          return;
        }
        lines.push('  -- ' + cell.id + ' (' + cell.componentName + ')');
        lines.push('  ' + this.netName(net) + ' <= ' +
          this.gateExpression(cell) + ';');
        return;
      }
      case 'DFF':
        this.appendDffVhdl(lines, cell);
        return;
      case 'REGISTER':
        this.appendRegisterVhdl(lines, cell);
        return;
      default:
        return;
    }
  }

  private appendDffVhdl(lines: string[], cell: FpgaNetlistCell): void {
    const qNet: number | undefined = cell.outputs.get('q');
    if (qNet === undefined) {
      return;
    }
    const q: string = this.netName(qNet);
    const dNet: number | undefined = cell.inputs.get('d');
    const d: string = dNet === undefined ? this.lit0() : this.netName(dNet);
    const clkNet: number | undefined = cell.inputs.get('clock');
    const clk: string = clkNet === undefined ? this.lit0() : this.netName(clkNet);
    const rstNet: number | undefined = cell.inputs.get('reset');
    const setNet: number | undefined = cell.inputs.get('set');
    const useReset: boolean = rstNet !== undefined &&
      this.drivenNets.has(rstNet);
    const useSet: boolean = setNet !== undefined && this.drivenNets.has(setNet);
    const edge: string = cell.trigger === 'falling' ? 'falling_edge' :
      'rising_edge';
    const sensitivity: string[] = [clk];
    if (useReset && rstNet !== undefined) {
      sensitivity.push(this.netName(rstNet));
    }
    if (useSet && setNet !== undefined) {
      sensitivity.push(this.netName(setNet));
    }
    lines.push('  -- ' + cell.id + ' (D Flip-Flop)');
    lines.push('  process (' + sensitivity.join(', ') + ')');
    lines.push('  begin');
    if (useReset && rstNet !== undefined) {
      lines.push('    if ' + this.netName(rstNet) + ' = \'1\' then');
      lines.push('      ' + q + ' <= \'0\';');
      if (useSet && setNet !== undefined) {
        lines.push('    elsif ' + this.netName(setNet) + ' = \'1\' then');
        lines.push('      ' + q + ' <= \'1\';');
      }
      lines.push('    elsif ' + edge + '(' + clk + ') then');
      lines.push('      ' + q + ' <= ' + d + ';');
      lines.push('    end if;');
    } else if (useSet && setNet !== undefined) {
      lines.push('    if ' + this.netName(setNet) + ' = \'1\' then');
      lines.push('      ' + q + ' <= \'1\';');
      lines.push('    elsif ' + edge + '(' + clk + ') then');
      lines.push('      ' + q + ' <= ' + d + ';');
      lines.push('    end if;');
    } else {
      lines.push('    if ' + edge + '(' + clk + ') then');
      lines.push('      ' + q + ' <= ' + d + ';');
      lines.push('    end if;');
    }
    lines.push('  end process;');
    const qbarNet: number | undefined = cell.outputs.get('qbar');
    if (qbarNet !== undefined && qbarNet !== qNet) {
      lines.push('  ' + this.netName(qbarNet) + ' <= not ' + q + ';');
    }
  }

  private appendRegisterVhdl(lines: string[], cell: FpgaNetlistCell): void {
    const qNet: number | undefined = cell.outputs.get('q');
    if (qNet === undefined) {
      return;
    }
    const q: string = this.netName(qNet);
    const dNet: number | undefined = cell.inputs.get('d');
    const d: string = dNet === undefined ? this.zeroLiteral(cell.width) :
      this.netName(dNet);
    const clkNet: number | undefined = cell.inputs.get('clock');
    const clk: string = clkNet === undefined ? this.lit0() : this.netName(clkNet);
    const clearNet: number | undefined = cell.inputs.get('clear');
    const enableNet: number | undefined = cell.inputs.get('enable');
    const useClear: boolean = clearNet !== undefined &&
      this.drivenNets.has(clearNet);
    const useEnable: boolean = enableNet !== undefined &&
      this.drivenNets.has(enableNet);
    const edge: string = cell.trigger === 'falling' ? 'falling_edge' :
      'rising_edge';
    const sensitivity: string[] = [clk];
    if (useClear && clearNet !== undefined) {
      sensitivity.push(this.netName(clearNet));
    }
    lines.push('  -- ' + cell.id + ' (Register)');
    lines.push('  process (' + sensitivity.join(', ') + ')');
    lines.push('  begin');
    if (useClear && clearNet !== undefined) {
      lines.push('    if ' + this.netName(clearNet) + ' = \'1\' then');
      lines.push('      ' + q + ' <= ' + this.zeroLiteral(cell.width) + ';');
      lines.push('    elsif ' + edge + '(' + clk + ') then');
      if (useEnable && enableNet !== undefined) {
        lines.push('      if ' + this.netName(enableNet) + ' = \'1\' then');
        lines.push('        ' + q + ' <= ' + d + ';');
        lines.push('      end if;');
      } else {
        lines.push('      ' + q + ' <= ' + d + ';');
      }
      lines.push('    end if;');
    } else {
      lines.push('    if ' + edge + '(' + clk + ') then');
      if (useEnable && enableNet !== undefined) {
        lines.push('      if ' + this.netName(enableNet) + ' = \'1\' then');
        lines.push('        ' + q + ' <= ' + d + ';');
        lines.push('      end if;');
      } else {
        lines.push('      ' + q + ' <= ' + d + ';');
      }
      lines.push('    end if;');
    }
    lines.push('  end process;');
  }

  // ----------------------------------------------------------------------------
  // Verilog

  private appendVerilog(lines: string[]): void {
    if (this.ports.length === 0) {
      lines.push('module ' + this.netlist.topName + ';');
    } else {
      lines.push('module ' + this.netlist.topName + ' (');
      for (let i: number = 0; i < this.ports.length; i++) {
        const port: FpgaHdlEffectivePort = this.ports[i];
        const keyword: string = port.direction === 'input' ? 'input' :
          port.direction === 'output' ? 'output' : 'inout';
        const reg: boolean = port.direction === 'output' &&
          this.proceduralNets.has(port.netId);
        let line: string = '  ' + keyword + (reg ? ' reg' : '');
        if (port.width > 1) {
          line += ' [' + (port.width - 1) + ':0]';
        }
        line += ' ' + port.name;
        if (i + 1 < this.ports.length) {
          line += ',';
        }
        lines.push(line);
      }
      lines.push(');');
    }
    const entityNames: Set<string> = new Set<string>();
    for (let i: number = 0; i < this.ports.length; i++) {
      entityNames.add(this.ports[i].name);
    }
    const ids: Set<number> = new Set<number>();
    for (let i: number = 0; i < this.netlist.nets.length; i++) {
      ids.add(this.netlist.nets[i].id);
    }
    this.netNames.forEach((name: string, id: number) => {
      ids.add(id);
    });
    const sorted: number[] = [];
    ids.forEach((id: number) => {
      sorted.push(id);
    });
    sorted.sort((a: number, b: number) => a - b);
    for (let i: number = 0; i < sorted.length; i++) {
      const id: number = sorted[i];
      const name: string | undefined = this.netNames.get(id);
      if (name === undefined || entityNames.has(name)) {
        continue;
      }
      const width: number = this.netWidth(id);
      let line: string = '  ' + (this.proceduralNets.has(id) ? 'reg ' : 'wire ');
      if (width > 1) {
        line += '[' + (width - 1) + ':0] ';
      }
      line += name + ';';
      lines.push(line);
    }
    lines.push('');
    this.appendAliases(lines);
    this.appendSplitterAssignments(lines);
    for (let i: number = 0; i < this.netlist.cells.length; i++) {
      this.appendCellVerilog(lines, this.netlist.cells[i]);
    }
    lines.push('endmodule');
  }

  private appendCellVerilog(lines: string[], cell: FpgaNetlistCell): void {
    switch (cell.type) {
      case 'SPLITTER':
        return;
      case 'CONSTANT': {
        const net: number | undefined = cell.outputs.get('out');
        if (net === undefined) {
          return;
        }
        lines.push('  // ' + cell.id + ' (' + cell.componentName + ')');
        lines.push('  assign ' + this.netName(net) + ' = ' +
          this.constLiteral(cell.constantBits, cell.width) + ';');
        return;
      }
      case 'NOT':
      case 'BUFFER':
      case 'AND':
      case 'OR':
      case 'XOR':
      case 'XNOR':
      case 'NAND':
      case 'NOR': {
        const net: number | undefined = cell.outputs.get('out');
        if (net === undefined) {
          return;
        }
        lines.push('  // ' + cell.id + ' (' + cell.componentName + ')');
        lines.push('  assign ' + this.netName(net) + ' = ' +
          this.gateExpression(cell) + ';');
        return;
      }
      case 'DFF':
        this.appendDffVerilog(lines, cell);
        return;
      case 'REGISTER':
        this.appendRegisterVerilog(lines, cell);
        return;
      default:
        return;
    }
  }

  private appendDffVerilog(lines: string[], cell: FpgaNetlistCell): void {
    const qNet: number | undefined = cell.outputs.get('q');
    if (qNet === undefined) {
      return;
    }
    const q: string = this.netName(qNet);
    const dNet: number | undefined = cell.inputs.get('d');
    const d: string = dNet === undefined ? this.lit0() : this.netName(dNet);
    const clkNet: number | undefined = cell.inputs.get('clock');
    const clk: string = clkNet === undefined ? this.lit0() : this.netName(clkNet);
    const rstNet: number | undefined = cell.inputs.get('reset');
    const setNet: number | undefined = cell.inputs.get('set');
    const useReset: boolean = rstNet !== undefined &&
      this.drivenNets.has(rstNet);
    const useSet: boolean = setNet !== undefined && this.drivenNets.has(setNet);
    const edge: string = cell.trigger === 'falling' ? 'negedge' : 'posedge';
    const sensitivity: string[] = [edge + ' ' + clk];
    if (useReset && rstNet !== undefined) {
      sensitivity.push('posedge ' + this.netName(rstNet));
    }
    if (useSet && setNet !== undefined) {
      sensitivity.push('posedge ' + this.netName(setNet));
    }
    lines.push('  // ' + cell.id + ' (D Flip-Flop)');
    lines.push('  always @(' + sensitivity.join(' or ') + ') begin');
    if (useReset && rstNet !== undefined) {
      lines.push('    if (' + this.netName(rstNet) + ') begin');
      lines.push('      ' + q + ' <= ' + this.lit0() + ';');
      if (useSet && setNet !== undefined) {
        lines.push('    end else if (' + this.netName(setNet) + ') begin');
        lines.push('      ' + q + ' <= ' + this.lit1() + ';');
      }
      lines.push('    end else begin');
      lines.push('      ' + q + ' <= ' + d + ';');
      lines.push('    end');
    } else if (useSet && setNet !== undefined) {
      lines.push('    if (' + this.netName(setNet) + ') begin');
      lines.push('      ' + q + ' <= ' + this.lit1() + ';');
      lines.push('    end else begin');
      lines.push('      ' + q + ' <= ' + d + ';');
      lines.push('    end');
    } else {
      lines.push('    ' + q + ' <= ' + d + ';');
    }
    lines.push('  end');
    const qbarNet: number | undefined = cell.outputs.get('qbar');
    if (qbarNet !== undefined && qbarNet !== qNet) {
      lines.push('  assign ' + this.netName(qbarNet) + ' = ~' + q + ';');
    }
  }

  private appendRegisterVerilog(lines: string[], cell: FpgaNetlistCell): void {
    const qNet: number | undefined = cell.outputs.get('q');
    if (qNet === undefined) {
      return;
    }
    const q: string = this.netName(qNet);
    const dNet: number | undefined = cell.inputs.get('d');
    const d: string = dNet === undefined ? this.zeroLiteral(cell.width) :
      this.netName(dNet);
    const clkNet: number | undefined = cell.inputs.get('clock');
    const clk: string = clkNet === undefined ? this.lit0() : this.netName(clkNet);
    const clearNet: number | undefined = cell.inputs.get('clear');
    const enableNet: number | undefined = cell.inputs.get('enable');
    const useClear: boolean = clearNet !== undefined &&
      this.drivenNets.has(clearNet);
    const useEnable: boolean = enableNet !== undefined &&
      this.drivenNets.has(enableNet);
    const edge: string = cell.trigger === 'falling' ? 'negedge' : 'posedge';
    const sensitivity: string[] = [edge + ' ' + clk];
    if (useClear && clearNet !== undefined) {
      sensitivity.push('posedge ' + this.netName(clearNet));
    }
    lines.push('  // ' + cell.id + ' (Register)');
    lines.push('  always @(' + sensitivity.join(' or ') + ') begin');
    let hasIf: boolean = false;
    if (useClear && clearNet !== undefined) {
      lines.push('    if (' + this.netName(clearNet) + ') begin');
      lines.push('      ' + q + ' <= ' + this.zeroLiteral(cell.width) + ';');
      lines.push('    end');
      hasIf = true;
    }
    if (useEnable && enableNet !== undefined) {
      const prefix: string = hasIf ? '    end else if (' : '    if (';
      if (hasIf) {
        // Replace the just-emitted "    end" with "    end else if (...".
        lines[lines.length - 1] = prefix + this.netName(enableNet) + ') begin';
      } else {
        lines.push(prefix + this.netName(enableNet) + ') begin');
      }
      lines.push('      ' + q + ' <= ' + d + ';');
      lines.push('    end');
    } else {
      if (hasIf) {
        lines[lines.length - 1] = '    end else begin';
        lines.push('      ' + q + ' <= ' + d + ';');
        lines.push('    end');
      } else {
        lines.push('    ' + q + ' <= ' + d + ';');
      }
    }
    lines.push('  end');
  }

  // ----------------------------------------------------------------------------
  // Aliases and splitters

  private appendAliases(lines: string[]): void {
    for (let i: number = 0; i < this.ports.length; i++) {
      const port: FpgaHdlEffectivePort = this.ports[i];
      if (port.netId < 0) {
        continue;
      }
      const canonical: FpgaHdlEffectivePort | undefined =
        this.canonicalPorts.get(port.netId);
      if (canonical === undefined || canonical === port) {
        continue;
      }
      if (port.direction !== 'output' && port.direction !== 'bidir') {
        continue;
      }
      if (this.vhdl) {
        lines.push('  ' + port.name + ' <= ' + canonical.name + ';');
      } else {
        lines.push('  assign ' + port.name + ' = ' + canonical.name + ';');
      }
    }
  }

  private appendSplitterAssignments(lines: string[]): void {
    for (let i: number = 0; i < this.netlist.cells.length; i++) {
      const cell: FpgaNetlistCell = this.netlist.cells[i];
      if (cell.type !== 'SPLITTER') {
        continue;
      }
      const combined: number | undefined = cell.outputs.get('combined');
      if (combined === undefined) {
        continue;
      }
      const out: string[] = [];
      for (let b: number = 0; b < cell.splitterBits.length; b++) {
        const bit: FpgaSplitterBit = cell.splitterBits[b];
        const end: number | undefined =
          cell.outputs.get('end' + bit.endNumber);
        if (end === undefined) {
          continue;
        }
        const combine: boolean = this.drivenBase.has(end) &&
          !this.drivenBase.has(combined);
        let targetNet: number;
        let targetBit: number;
        let sourceNet: number;
        let sourceBit: number;
        if (combine) {
          targetNet = combined;
          targetBit = bit.combinedBit;
          sourceNet = end;
          sourceBit = bit.endBit;
        } else {
          targetNet = end;
          targetBit = bit.endBit;
          sourceNet = combined;
          sourceBit = bit.combinedBit;
        }
        if (this.vhdl) {
          out.push('  ' + this.bitRef(targetNet, targetBit) + ' <= ' +
            this.bitRef(sourceNet, sourceBit) + ';');
        } else {
          out.push('  assign ' + this.bitRef(targetNet, targetBit) + ' = ' +
            this.bitRef(sourceNet, sourceBit) + ';');
        }
      }
      if (out.length > 0) {
        lines.push((this.vhdl ? '  -- ' : '  // ') + cell.id +
          ' (Splitter)');
        for (let l: number = 0; l < out.length; l++) {
          lines.push(out[l]);
        }
      }
    }
  }
}

export class FpgaHdlGenerator {
  static generateVhdl(netlist: FpgaNetlist,
    constraints: FpgaHdlConstraints = null): string {
    return FpgaHdlGenerator.emit(netlist, constraints, true);
  }

  static generateVerilog(netlist: FpgaNetlist,
    constraints: FpgaHdlConstraints = null): string {
    return FpgaHdlGenerator.emit(netlist, constraints, false);
  }

  private static emit(netlist: FpgaNetlist,
    constraints: FpgaHdlConstraints, vhdl: boolean): string {
    if (netlist === null || netlist === undefined) {
      throw new Error('netlist must not be null');
    }
    const views: FpgaConstraintPortView[] = [];
    const hasConstraints: boolean = constraints !== null &&
      constraints !== undefined;
    if (constraints !== null && constraints !== undefined) {
      for (let i: number = 0; i < constraints.length; i++) {
        const item: FpgaConstraint | FpgaPortSpec = constraints[i];
        if (item instanceof FpgaConstraint) {
          views.push(new FpgaConstraintPortView(item.port, item.width,
            item.direction, item.pins));
        } else {
          views.push(new FpgaConstraintPortView(item.name, item.width,
            item.direction, item.pins));
        }
      }
    }
    return new FpgaHdlEmitter(netlist, views, hasConstraints, vhdl).emit();
  }
}

export function generateFpgaVhdl(netlist: FpgaNetlist,
  constraints: FpgaHdlConstraints = null): string {
  return FpgaHdlGenerator.generateVhdl(netlist, constraints);
}

export function generateFpgaVerilog(netlist: FpgaNetlist,
  constraints: FpgaHdlConstraints = null): string {
  return FpgaHdlGenerator.generateVerilog(netlist, constraints);
}
