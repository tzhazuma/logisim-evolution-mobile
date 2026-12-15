/**
 * Structured entity/architecture state for the Harmony VHDL workbench.
 * Converts between raw VHDL source and editable port/signal/statement rows
 * using VhdlCore for parsing, validation and canonical serialization.
 */

import {
  Architecture,
  Direction,
  Diagnostic,
  Entity,
  Port,
  SignalDecl,
  VhdlCore,
  VhdlModel,
  VhdlParseResult
} from '../core/VhdlCore';
import { MAX_WIDTH } from '../core/Value';

export class VhdlPortRow {
  private static nextKey: number = 1;
  key: number;
  name: string;
  direction: Direction;
  width: number;

  constructor(name: string, direction: Direction, width: number) {
    this.key = VhdlPortRow.nextKey++;
    this.name = name;
    this.direction = direction;
    this.width = width;
  }
}

export class VhdlSignalRow {
  private static nextKey: number = 1;
  key: number;
  name: string;
  width: number;

  constructor(name: string, width: number) {
    this.key = VhdlSignalRow.nextKey++;
    this.name = name;
    this.width = width;
  }
}

export class VhdlStructuredState {
  entityName: string = 'circuit';
  archName: string = 'rtl';
  ports: VhdlPortRow[] = [];
  signals: VhdlSignalRow[] = [];
  statements: string[] = [];
}

export class VhdlStructuredResult {
  text: string;
  error: string;

  constructor(text: string, error: string) {
    this.text = text;
    this.error = error;
  }
}

export class VhdlStructuredSupport {
  static directionText(direction: Direction): string {
    if (direction === Direction.OUT) {
      return 'out';
    }
    if (direction === Direction.INOUT) {
      return 'inout';
    }
    return 'in';
  }

  static nextDirection(direction: Direction): Direction {
    if (direction === Direction.IN) {
      return Direction.OUT;
    }
    if (direction === Direction.OUT) {
      return Direction.INOUT;
    }
    return Direction.IN;
  }

  private static normalizeName(raw: string): string {
    return raw.trim().toLowerCase();
  }

  private static validIdentifier(name: string): boolean {
    if (name.length === 0) {
      return false;
    }
    const first: string = name.charAt(0);
    if (!((first >= 'a' && first <= 'z') || first === '_')) {
      return false;
    }
    for (let i: number = 1; i < name.length; i++) {
      const ch: string = name.charAt(i);
      if (!((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch === '_')) {
        return false;
      }
    }
    return true;
  }

  private static typeText(width: number): string {
    const w: number = Math.max(1, Math.min(MAX_WIDTH, width));
    if (w === 1) {
      return 'std_logic';
    }
    return 'std_logic_vector(' + (w - 1) + ' downto 0)';
  }

  private static extractStatementLines(model: VhdlModel): string[] {
    const lines: string[] = [];
    const normalized: string = VhdlCore.toVhdl(model);
    const archStart: number = normalized.indexOf('\narchitecture ');
    if (archStart < 0) {
      return lines;
    }
    const beginIdx: number = normalized.indexOf('\nbegin\n', archStart);
    if (beginIdx < 0) {
      return lines;
    }
    const bodyStart: number = beginIdx + '\nbegin\n'.length;
    const endIdx: number = normalized.indexOf('\nend architecture', bodyStart);
    if (endIdx < 0) {
      return lines;
    }
    const body: string = normalized.substring(bodyStart, endIdx);
    const rawLines: string[] = body.split('\n');
    for (let i: number = 0; i < rawLines.length; i++) {
      const trimmed: string = rawLines[i].trim();
      if (trimmed.length > 0) {
        lines.push(trimmed);
      }
    }
    return lines;
  }

  /** Parses source into structured rows. Returns '' on success or an error message. */
  static loadFromSource(source: string, out: VhdlStructuredState): string {
    const parsed: VhdlParseResult = VhdlCore.parse(source);
    if (!parsed.ok() || parsed.model === null || parsed.model === undefined) {
      const errors: Diagnostic[] = parsed.errors();
      if (errors.length > 0) {
        return errors[0].format();
      }
      return 'VHDL 源码无法解析';
    }
    const model: VhdlModel = parsed.model;
    const entity: Entity | null = model.entities.length > 0 ? model.entities[0] : null;
    const arch: Architecture | null = entity !== null ? model.architectureFor(entity.name) :
      (model.architectures.length > 0 ? model.architectures[0] : null);
    out.entityName = entity !== null ? entity.name : (arch !== null ? arch.entityName : 'circuit');
    out.archName = arch !== null ? arch.name : 'rtl';
    out.ports = [];
    if (entity !== null) {
      for (let i: number = 0; i < entity.ports.length; i++) {
        const p: Port = entity.ports[i];
        out.ports.push(new VhdlPortRow(p.name, p.direction, p.width()));
      }
    }
    out.signals = [];
    if (arch !== null) {
      for (let i: number = 0; i < arch.signals.length; i++) {
        const s: SignalDecl = arch.signals[i];
        out.signals.push(new VhdlSignalRow(s.name, s.width()));
      }
    }
    out.statements = VhdlStructuredSupport.extractStatementLines(model);
    return '';
  }

  /** Builds clean VHDL from structured rows and validates it via VhdlCore. */
  static apply(state: VhdlStructuredState): VhdlStructuredResult {
    const entityName: string = VhdlStructuredSupport.normalizeName(state.entityName);
    if (!VhdlStructuredSupport.validIdentifier(entityName)) {
      return new VhdlStructuredResult('', '实体名称无效：' + state.entityName +
        '（需为小写字母开头的标识符）');
    }
    let archName: string = VhdlStructuredSupport.normalizeName(state.archName);
    if (!VhdlStructuredSupport.validIdentifier(archName)) {
      archName = 'rtl';
    }
    let sb: string = '';
    sb += 'library ieee;\n';
    sb += 'use ieee.std_logic_1164.all;\n\n';
    sb += 'entity ' + entityName + ' is\n';
    if (state.ports.length > 0) {
      sb += '  port (\n';
      for (let i: number = 0; i < state.ports.length; i++) {
        const row: VhdlPortRow = state.ports[i];
        const name: string = VhdlStructuredSupport.normalizeName(row.name);
        if (!VhdlStructuredSupport.validIdentifier(name)) {
          return new VhdlStructuredResult('', '端口名称无效：' + row.name +
            '（第 ' + (i + 1) + ' 项）');
        }
        if (row.width < 1 || row.width > MAX_WIDTH) {
          return new VhdlStructuredResult('', '端口 ' + name + ' 的位宽无效（1–' + MAX_WIDTH + '）');
        }
        sb += '    ' + name + ' : ' + VhdlStructuredSupport.directionText(row.direction) + ' ' +
          VhdlStructuredSupport.typeText(row.width);
        sb += i + 1 < state.ports.length ? ';\n' : '\n';
      }
      sb += '  );\n';
    }
    sb += 'end entity ' + entityName + ';\n\n';
    sb += 'architecture ' + archName + ' of ' + entityName + ' is\n';
    for (let i: number = 0; i < state.signals.length; i++) {
      const row: VhdlSignalRow = state.signals[i];
      const name: string = VhdlStructuredSupport.normalizeName(row.name);
      if (!VhdlStructuredSupport.validIdentifier(name)) {
        return new VhdlStructuredResult('', '信号名称无效：' + row.name +
          '（第 ' + (i + 1) + ' 项）');
      }
      if (row.width < 1 || row.width > MAX_WIDTH) {
        return new VhdlStructuredResult('', '信号 ' + name + ' 的位宽无效（1–' + MAX_WIDTH + '）');
      }
      sb += '  signal ' + name + ' : ' + VhdlStructuredSupport.typeText(row.width) + ';\n';
    }
    sb += 'begin\n';
    for (let i: number = 0; i < state.statements.length; i++) {
      const line: string = state.statements[i].trim();
      if (line.length === 0) {
        continue;
      }
      sb += '  ' + line;
      if (!line.endsWith(';')) {
        sb += ';';
      }
      sb += '\n';
    }
    sb += 'end architecture ' + archName + ';\n';

    const parsed: VhdlParseResult = VhdlCore.parse(sb);
    const errorLines: string[] = [];
    if (parsed.model !== null && parsed.model !== undefined) {
      const semantic: Diagnostic[] = VhdlCore.validate(parsed.model);
      for (let i: number = 0; i < semantic.length; i++) {
        if (semantic[i].error) {
          errorLines.push(semantic[i].format());
        }
      }
    }
    if (!parsed.ok() || errorLines.length > 0) {
      const report: string[] = [];
      for (let i: number = 0; i < parsed.diagnostics.length; i++) {
        if (parsed.diagnostics[i].error) {
          report.push(parsed.diagnostics[i].format());
        }
      }
      for (let i: number = 0; i < errorLines.length; i++) {
        report.push(errorLines[i]);
      }
      return new VhdlStructuredResult('', report.length === 0 ? '生成的 VHDL 未通过校验' :
        report.join('\n'));
    }
    return new VhdlStructuredResult(VhdlCore.toVhdl(parsed.model), '');
  }
}
