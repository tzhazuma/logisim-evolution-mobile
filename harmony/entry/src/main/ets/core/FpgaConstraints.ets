/**
 * Logisim Mobile - FPGA pin constraints and design-rule check.
 *
 * Port descriptions are plain FpgaPortSpec values (or a simple text format,
 * see parseFpgaPortDescriptions) and/or top-level Pin components extracted
 * from a CircProject. Constraints bind a port to board IO component pins and
 * are checked against the parsed board XML model:
 *
 *   - duplicate port names and duplicate pins inside a port
 *   - port width vs assigned pin count
 *   - unknown board pin names
 *   - the same physical board pin assigned to two ports
 *   - port direction vs the board component pin direction
 *   - IO standard validity and conflicts with explicit board standards
 *   - pull behavior validity and conflicts with explicit board pull behavior
 *   - ports without any pin constraint
 *
 * Upstream logisim-evolution (fpga package, board XML schema) has no
 * differential-pair model or differential DRC rule. This module therefore
 * declares that rule unsupported instead of inventing naming heuristics.
 */

import { CircComponent, CircCircuit, CircProject } from './CircProject';
import {
  FPGA_IO_STANDARDS, FPGA_PULL_BEHAVIORS, FpgaBoard, FpgaBoardPin,
  FpgaPinDirection
} from './FpgaBoardModel';

export class FpgaConstraintError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'FpgaConstraintError';
  }
}

export class FpgaPortSpec {
  readonly name: string;
  readonly direction: FpgaPinDirection;
  readonly width: number;
  readonly pins: string[];
  readonly ioStandard: string;
  readonly pullBehavior: string;
  readonly source: string;

  constructor(name: string, direction: FpgaPinDirection, width: number,
    pins: string[] = [], ioStandard: string = '', pullBehavior: string = '',
    source: string = 'port-description') {
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.pins = pins.slice();
    this.ioStandard = ioStandard;
    this.pullBehavior = pullBehavior;
    this.source = source;
  }
}

export function createFpgaPortSpec(name: string, direction: FpgaPinDirection,
  width: number, pins: string[] = [], ioStandard: string = '',
  pullBehavior: string = '', source: string = 'port-description'): FpgaPortSpec {
  return new FpgaPortSpec(name, direction, width, pins, ioStandard,
    pullBehavior, source);
}

function normalizeDirection(token: string): FpgaPinDirection | null {
  const lower: string = token.toLowerCase();
  if (lower === 'input' || lower === 'in') {
    return 'input';
  }
  if (lower === 'output' || lower === 'out') {
    return 'output';
  }
  if (lower === 'bidir' || lower === 'inout' || lower === 'io' ||
    lower === 'inout') {
    return 'bidir';
  }
  return null;
}

/**
 * Parses a simple port-description text format, one port per line:
 *
 *   name direction width pins [ioStandard=NAME] [pull=PULL]
 *
 * '#' starts a line comment. direction is input/in, output/out or
 * bidir/inout/io. pins is a comma-separated list or '-' for none. width is a
 * positive integer. Malformed lines throw FpgaConstraintError with the line
 * number.
 */
export function parseFpgaPortDescriptions(text: string): FpgaPortSpec[] {
  const specs: FpgaPortSpec[] = [];
  const lines: string[] = text.split(/\r?\n/);
  for (let i: number = 0; i < lines.length; i++) {
    const lineNumber: number = i + 1;
    let line: string = lines[i];
    const hash: number = line.indexOf('#');
    if (hash >= 0) {
      line = line.substring(0, hash);
    }
    const trimmed: string = line.trim();
    if (trimmed.length === 0) {
      continue;
    }
    const tokens: string[] = trimmed.split(/\s+/);
    if (tokens.length < 3) {
      throw new FpgaConstraintError('port description line ' + lineNumber +
        ' needs at least: name direction width');
    }
    const name: string = tokens[0];
    const direction: FpgaPinDirection | null = normalizeDirection(tokens[1]);
    if (direction === null) {
      throw new FpgaConstraintError('port description line ' + lineNumber +
        ' has invalid direction "' + tokens[1] +
        '" (expected input, output or bidir)');
    }
    if (!/^[0-9]+$/.test(tokens[2])) {
      throw new FpgaConstraintError('port description line ' + lineNumber +
        ' has invalid width "' + tokens[2] + '"');
    }
    const width: number = Number.parseInt(tokens[2], 10);
    if (!Number.isSafeInteger(width) || width < 1) {
      throw new FpgaConstraintError('port description line ' + lineNumber +
        ' width must be a positive integer');
    }
    const pins: string[] = [];
    if (tokens.length >= 4 && tokens[3] !== '-') {
      const parts: string[] = tokens[3].split(',');
      for (let p: number = 0; p < parts.length; p++) {
        const pin: string = parts[p].trim();
        if (pin.length === 0) {
          throw new FpgaConstraintError('port description line ' + lineNumber +
            ' contains an empty pin name');
        }
        pins.push(pin);
      }
    }
    let ioStandard: string = '';
    let pullBehavior: string = '';
    for (let t: number = 4; t < tokens.length; t++) {
      const token: string = tokens[t];
      const eq: number = token.indexOf('=');
      if (eq <= 0 || eq === token.length - 1) {
        throw new FpgaConstraintError('port description line ' + lineNumber +
          ' has invalid option "' + token + '" (expected key=value)');
      }
      const key: string = token.substring(0, eq).toLowerCase();
      const value: string = token.substring(eq + 1);
      if (key === 'iostandard' || key === 'io' || key === 'standard') {
        ioStandard = value;
      } else if (key === 'pull' || key === 'pullbehavior') {
        pullBehavior = value;
      } else {
        throw new FpgaConstraintError('port description line ' + lineNumber +
          ' has unknown option "' + key + '"');
      }
    }
    specs.push(new FpgaPortSpec(name, direction, width, pins, ioStandard,
      pullBehavior, 'port-description'));
  }
  return specs;
}

function parsePositiveWidth(text: string | undefined): number {
  if (text === undefined) {
    return 1;
  }
  if (!/^[0-9]+$/.test(text.trim())) {
    return 0;
  }
  const value: number = Number.parseInt(text.trim(), 10);
  if (!Number.isSafeInteger(value) || value < 1) {
    return 0;
  }
  return value;
}

/**
 * Extracts top-level Pin components from a circuit as port descriptions.
 * Mapping pins stay empty; the constraint DRC reports them as missing unless
 * merged with explicit descriptions.
 */
export function fpgaPortSpecsFromProject(project: CircProject,
  circuitName: string = ''): FpgaPortSpec[] {
  let circuit: CircCircuit | null = null;
  if (circuitName.length > 0) {
    circuit = project.circuit(circuitName);
    if (circuit === null) {
      throw new FpgaConstraintError('unknown circuit "' + circuitName + '"');
    }
  } else {
    circuit = project.mainCircuit();
    if (circuit === null) {
      throw new FpgaConstraintError('project has no main circuit');
    }
  }
  const specs: FpgaPortSpec[] = [];
  for (let i: number = 0; i < circuit.components.length; i++) {
    const component: CircComponent = circuit.components[i];
    if (component.name !== 'Pin') {
      continue;
    }
    const labelValue: string | undefined = component.attributes['label'];
    const label: string = labelValue === undefined ? '' : labelValue.trim();
    const outputValue: string | undefined = component.attributes['output'];
    const isOutput: boolean = outputValue === 'true';
    const tristateValue: string | undefined = component.attributes['tristate'];
    const behaviorValue: string | undefined = component.attributes['behavior'];
    const isTristate: boolean = tristateValue === 'true' ||
      behaviorValue === 'tristate';
    let direction: FpgaPinDirection = 'input';
    if (isOutput) {
      direction = isTristate ? 'bidir' : 'output';
    }
    const width: number = parsePositiveWidth(component.attributes['width']);
    specs.push(new FpgaPortSpec(label, direction, width, [],
      '', '', 'circuit-pin:' + circuit.name + '@' + component.loc.x + ',' +
      component.loc.y));
  }
  return specs;
}

/**
 * Merges explicit port descriptions with circuit-derived ports by name.
 * Descriptions supply pin mappings and optional fields; circuit-only ports
 * are kept (and will lack pin constraints); duplicate descriptions are kept
 * so the DRC reports them.
 */
export function mergeFpgaPortSpecs(circuitPorts: FpgaPortSpec[],
  descriptions: FpgaPortSpec[]): FpgaPortSpec[] {
  const circuitByName: Map<string, FpgaPortSpec> = new Map<string, FpgaPortSpec>();
  for (let i: number = 0; i < circuitPorts.length; i++) {
    if (!circuitByName.has(circuitPorts[i].name)) {
      circuitByName.set(circuitPorts[i].name, circuitPorts[i]);
    }
  }
  const covered: Set<string> = new Set<string>();
  const out: FpgaPortSpec[] = [];
  for (let i: number = 0; i < descriptions.length; i++) {
    const description: FpgaPortSpec = descriptions[i];
    covered.add(description.name);
    const circuit: FpgaPortSpec | undefined =
      circuitByName.get(description.name);
    if (circuit === undefined) {
      out.push(description);
    } else {
      const width: number = description.width > 0 ?
        description.width : circuit.width;
      const ioStandard: string = description.ioStandard.length > 0 ?
        description.ioStandard : '';
      const pullBehavior: string = description.pullBehavior.length > 0 ?
        description.pullBehavior : '';
      out.push(new FpgaPortSpec(description.name, description.direction, width,
        description.pins, ioStandard, pullBehavior,
        description.source + '+circuit-pin'));
    }
  }
  for (let i: number = 0; i < circuitPorts.length; i++) {
    if (!covered.has(circuitPorts[i].name)) {
      out.push(circuitPorts[i]);
    }
  }
  return out;
}

export class FpgaConstraint {
  readonly port: string;
  readonly direction: FpgaPinDirection;
  readonly width: number;
  readonly pins: string[];
  readonly resolvedPins: FpgaBoardPin[];
  readonly requestedIoStandard: string;
  readonly effectiveIoStandard: string;
  readonly requestedPullBehavior: string;
  readonly source: string;
  readonly assigned: boolean;

  constructor(port: string, direction: FpgaPinDirection, width: number,
    pins: string[], resolvedPins: FpgaBoardPin[],
    requestedIoStandard: string, effectiveIoStandard: string,
    requestedPullBehavior: string, source: string, assigned: boolean) {
    this.port = port;
    this.direction = direction;
    this.width = width;
    this.pins = pins;
    this.resolvedPins = resolvedPins;
    this.requestedIoStandard = requestedIoStandard;
    this.effectiveIoStandard = effectiveIoStandard;
    this.requestedPullBehavior = requestedPullBehavior;
    this.source = source;
    this.assigned = assigned;
  }
}

/**
 * Builds the constraint list for a board. It is total and tolerant of bad
 * specs: unknown pins stay in `pins` but are absent from `resolvedPins`, and
 * `assigned` is true only when every requested pin resolved.
 */
export function generateFpgaConstraints(board: FpgaBoard,
  ports: FpgaPortSpec[]): FpgaConstraint[] {
  const out: FpgaConstraint[] = [];
  for (let i: number = 0; i < ports.length; i++) {
    const spec: FpgaPortSpec = ports[i];
    const pins: string[] = spec.pins.slice();
    const resolved: FpgaBoardPin[] = [];
    const standards: string[] = [];
    let boardStandard: string = '';
    let unresolvedCount: number = 0;
    for (let p: number = 0; p < pins.length; p++) {
      const pin: FpgaBoardPin | null = board.findPin(pins[p]);
      if (pin === null) {
        unresolvedCount++;
        continue;
      }
      resolved.push(pin);
      const standard: string = pin.explicitIoStandard === null ?
        'Default' : pin.explicitIoStandard;
      if (standards.indexOf(standard) < 0) {
        standards.push(standard);
      }
    }
    if (standards.length === 1) {
      boardStandard = standards[0];
    }
    const requested: string = spec.ioStandard.trim();
    const effective: string = requested.length > 0 ? requested : boardStandard;
    const assigned: boolean = pins.length > 0 &&
      unresolvedCount === 0 && resolved.length === pins.length;
    out.push(new FpgaConstraint(spec.name, spec.direction, spec.width, pins,
      resolved, requested, effective, spec.pullBehavior.trim(), spec.source,
      assigned));
  }
  return out;
}

export type FpgaDrcSeverity = 'error' | 'warning';

export type FpgaDrcIssueCode =
  'FPGA_INVALID_PORT' |
  'FPGA_DUPLICATE_PORT' |
  'FPGA_INVALID_WIDTH' |
  'FPGA_INVALID_DIRECTION' |
  'FPGA_MISSING_CONSTRAINT' |
  'FPGA_WIDTH_MISMATCH' |
  'FPGA_INVALID_PIN' |
  'FPGA_DUPLICATE_PIN' |
  'FPGA_PIN_CONFLICT' |
  'FPGA_DIRECTION_CONFLICT' |
  'FPGA_INVALID_IO_STANDARD' |
  'FPGA_IO_STANDARD_CONFLICT' |
  'FPGA_INVALID_PULL_BEHAVIOR' |
  'FPGA_PULL_CONFLICT' |
  'FPGA_BOARD_PIN_CONFLICT';

export class FpgaDrcIssue {
  readonly code: FpgaDrcIssueCode;
  readonly severity: FpgaDrcSeverity;
  readonly message: string;
  readonly port: string;
  readonly pin: string;
  readonly constraintIndex: number;

  constructor(code: FpgaDrcIssueCode, severity: FpgaDrcSeverity,
    message: string, port: string = '', pin: string = '',
    constraintIndex: number = -1) {
    this.code = code;
    this.severity = severity;
    this.message = message;
    this.port = port;
    this.pin = pin;
    this.constraintIndex = constraintIndex;
  }
}

export const FPGA_DRC_RULES: string[] = [
  'port-name', 'duplicate-port', 'width-valid', 'width-match',
  'missing-constraint', 'invalid-pin', 'duplicate-pin', 'pin-conflict',
  'direction-conflict', 'io-standard', 'io-standard-conflict',
  'pull-behavior', 'pull-conflict'
];

export const FPGA_DRC_UNSUPPORTED_RULES: string[] = [
  'differential-pairs: upstream fpga package and board XML schema have no differential pair model or rule'
];

export class FpgaDrcOptions {
  checkBoardPinDuplicates: boolean = true;
}

export class FpgaDrcReport {
  readonly boardId: string;
  readonly boardName: string;
  readonly ok: boolean;
  readonly issues: FpgaDrcIssue[];
  readonly constraints: FpgaConstraint[];
  readonly errorCount: number;
  readonly warningCount: number;
  readonly unconstrainedPorts: string[];
  readonly duplicateBoardPins: string[];
  readonly checkedRules: string[];
  readonly unsupportedRules: string[];
  readonly differentialRulesSupported: boolean;

  constructor(boardId: string, boardName: string,
    issues: FpgaDrcIssue[], constraints: FpgaConstraint[],
    unconstrainedPorts: string[], duplicateBoardPins: string[]) {
    this.boardId = boardId;
    this.boardName = boardName;
    this.issues = issues;
    this.constraints = constraints;
    this.unconstrainedPorts = unconstrainedPorts;
    this.duplicateBoardPins = duplicateBoardPins;
    this.checkedRules = FPGA_DRC_RULES.slice();
    this.unsupportedRules = FPGA_DRC_UNSUPPORTED_RULES.slice();
    this.differentialRulesSupported = false;
    let errors: number = 0;
    let warnings: number = 0;
    for (let i: number = 0; i < issues.length; i++) {
      if (issues[i].severity === 'error') {
        errors++;
      } else {
        warnings++;
      }
    }
    this.errorCount = errors;
    this.warningCount = warnings;
    this.ok = errors === 0;
  }

  errors(): FpgaDrcIssue[] {
    const out: FpgaDrcIssue[] = [];
    for (let i: number = 0; i < this.issues.length; i++) {
      if (this.issues[i].severity === 'error') {
        out.push(this.issues[i]);
      }
    }
    return out;
  }

  issuesWithCode(code: FpgaDrcIssueCode): FpgaDrcIssue[] {
    const out: FpgaDrcIssue[] = [];
    for (let i: number = 0; i < this.issues.length; i++) {
      if (this.issues[i].code === code) {
        out.push(this.issues[i]);
      }
    }
    return out;
  }
}

function directionCompatible(portDirection: FpgaPinDirection,
  pinDirection: FpgaPinDirection): boolean {
  if (portDirection === 'input') {
    return pinDirection === 'input' || pinDirection === 'bidir';
  }
  if (portDirection === 'output') {
    return pinDirection === 'output' || pinDirection === 'bidir';
  }
  return pinDirection === 'bidir';
}

function isValidDirection(value: string): boolean {
  return value === 'input' || value === 'output' || value === 'bidir';
}

function findBoardPinAmbiguity(board: FpgaBoard, pinName: string):
  FpgaBoardPin[] {
  return board.findPins(pinName);
}

function hasIncompatibleBoardDuplicates(pins: FpgaBoardPin[]): boolean {
  if (pins.length < 2) {
    return false;
  }
  const first: FpgaBoardPin = pins[0];
  for (let i: number = 1; i < pins.length; i++) {
    if (pins[i].direction !== first.direction) {
      return true;
    }
    const firstStandard: string | null = first.explicitIoStandard;
    const otherStandard: string | null = pins[i].explicitIoStandard;
    const a: string = firstStandard === null ? 'Default' : firstStandard;
    const b: string = otherStandard === null ? 'Default' : otherStandard;
    if (a !== b) {
      return true;
    }
  }
  return false;
}

/**
 * Runs the complete constraint generation and DRC pass. Issues never throw
 * for bad port data; XML/catalog loading errors are reported by
 * FpgaBoardModel/FpgaBoardCatalog instead.
 */
export function runFpgaDrc(board: FpgaBoard, ports: FpgaPortSpec[],
  options: FpgaDrcOptions = new FpgaDrcOptions()): FpgaDrcReport {
  const constraints: FpgaConstraint[] = generateFpgaConstraints(board, ports);
  const issues: FpgaDrcIssue[] = [];
  const seenPorts: Map<string, number> = new Map<string, number>();
  const assignedPins: Map<string, string> = new Map<string, string>();
  const unconstrained: string[] = [];

  for (let i: number = 0; i < constraints.length; i++) {
    const constraint: FpgaConstraint = constraints[i];
    const spec: FpgaPortSpec = ports[i];
    const port: string = constraint.port;
    const portKey: string = port.trim();
    if (portKey.length === 0) {
      issues.push(new FpgaDrcIssue('FPGA_INVALID_PORT', 'error',
        'port #' + i + ' has an empty name', port, '', i));
    } else if (seenPorts.has(portKey)) {
      issues.push(new FpgaDrcIssue('FPGA_DUPLICATE_PORT', 'error',
        'port "' + port + '" is declared more than once', port, '', i));
    } else {
      seenPorts.set(portKey, i);
    }

    if (!Number.isSafeInteger(constraint.width) || constraint.width < 1) {
      issues.push(new FpgaDrcIssue('FPGA_INVALID_WIDTH', 'error',
        'port "' + port + '" has invalid width ' + constraint.width +
        ' (must be a positive integer)', port, '', i));
    }
    if (!isValidDirection(constraint.direction)) {
      issues.push(new FpgaDrcIssue('FPGA_INVALID_DIRECTION', 'error',
        'port "' + port + '" has invalid direction ' + constraint.direction,
        port, '', i));
    }

    if (constraint.pins.length === 0) {
      unconstrained.push(port);
      issues.push(new FpgaDrcIssue('FPGA_MISSING_CONSTRAINT', 'error',
        'port "' + port + '" has no board pin constraint', port, '', i));
    } else if (Number.isSafeInteger(constraint.width) &&
      constraint.width >= 1 && constraint.width !== constraint.pins.length) {
      issues.push(new FpgaDrcIssue('FPGA_WIDTH_MISMATCH', 'error',
        'port "' + port + '" width is ' + constraint.width +
        ' but ' + constraint.pins.length + ' pin(s) are assigned', port, '', i));
    }

    const withinPort: Set<string> = new Set<string>();
    for (let p: number = 0; p < constraint.pins.length; p++) {
      const pinName: string = constraint.pins[p];
      const key: string = pinName.trim().toUpperCase();
      if (key.length === 0) {
        issues.push(new FpgaDrcIssue('FPGA_INVALID_PIN', 'error',
          'port "' + port + '" contains an empty pin name', port, pinName, i));
        continue;
      }
      if (withinPort.has(key)) {
        issues.push(new FpgaDrcIssue('FPGA_DUPLICATE_PIN', 'error',
          'port "' + port + '" lists pin "' + pinName + '" more than once',
          port, pinName, i));
        continue;
      }
      withinPort.add(key);

      const matches: FpgaBoardPin[] = findBoardPinAmbiguity(board, pinName);
      if (matches.length === 0) {
        const clockNote: string = board.hasClockPin(pinName) ?
          ' (it is the board clock pin and is not an IO component pin)' : '';
        issues.push(new FpgaDrcIssue('FPGA_INVALID_PIN', 'error',
          'port "' + port + '" references unknown board pin "' + pinName +
          '" on ' + board.name + clockNote, port, pinName, i));
        continue;
      }
      const pin: FpgaBoardPin = matches[0];
      if (matches.length > 1) {
        if (hasIncompatibleBoardDuplicates(matches)) {
          issues.push(new FpgaDrcIssue('FPGA_BOARD_PIN_CONFLICT', 'error',
            'board pin "' + pinName + '" is defined on multiple board ' +
            'components with conflicting direction/IO standard', port, pinName, i));
        } else {
          issues.push(new FpgaDrcIssue('FPGA_BOARD_PIN_CONFLICT', 'warning',
            'board pin "' + pinName + '" is defined on ' + matches.length +
            ' board components (same direction/IO standard)', port, pinName, i));
        }
      }

      const previous: string | undefined = assignedPins.get(key);
      if (previous !== undefined && previous !== port) {
        issues.push(new FpgaDrcIssue('FPGA_PIN_CONFLICT', 'error',
          'board pin "' + pinName + '" is assigned to both port "' +
          previous + '" and port "' + port + '"', port, pinName, i));
      } else if (previous === undefined) {
        assignedPins.set(key, port);
      }

      if (isValidDirection(constraint.direction) &&
        !directionCompatible(constraint.direction, pin.direction)) {
        issues.push(new FpgaDrcIssue('FPGA_DIRECTION_CONFLICT', 'error',
          'port "' + port + '" is ' + constraint.direction +
          ' but board pin "' + pinName + '" is on a ' + pin.direction +
          ' component (' + pin.componentType + ')', port, pinName, i));
      }

      const requestedStandard: string = constraint.requestedIoStandard;
      if (requestedStandard.length > 0) {
        if (FPGA_IO_STANDARDS.indexOf(requestedStandard) < 0) {
          issues.push(new FpgaDrcIssue('FPGA_INVALID_IO_STANDARD', 'error',
            'port "' + port + '" requests unknown IO standard "' +
            requestedStandard + '"', port, pinName, i));
        } else if (pin.explicitIoStandard !== null &&
          pin.explicitIoStandard !== 'Default' &&
          pin.explicitIoStandard !== requestedStandard) {
          issues.push(new FpgaDrcIssue('FPGA_IO_STANDARD_CONFLICT', 'error',
            'port "' + port + '" requests IO standard "' + requestedStandard +
            '" but board pin "' + pinName + '" is "' +
            pin.explicitIoStandard + '"', port, pinName, i));
        }
      }

      const requestedPull: string = constraint.requestedPullBehavior;
      if (requestedPull.length > 0) {
        if (FPGA_PULL_BEHAVIORS.indexOf(requestedPull) < 0) {
          issues.push(new FpgaDrcIssue('FPGA_INVALID_PULL_BEHAVIOR', 'error',
            'port "' + port + '" requests unknown pull behavior "' +
            requestedPull + '"', port, pinName, i));
        } else if (pin.pullBehavior !== 'Default' &&
          pin.pullBehavior !== requestedPull) {
          issues.push(new FpgaDrcIssue('FPGA_PULL_CONFLICT', 'error',
            'port "' + port + '" requests pull behavior "' + requestedPull +
            '" but board pin "' + pinName + '" is "' +
            pin.pullBehavior + '"', port, pinName, i));
        }
      }
    }
  }

  const duplicateBoardPins: string[] = options.checkBoardPinDuplicates ?
    board.duplicatePinNames.slice() : [];
  return new FpgaDrcReport(board.id, board.name, issues, constraints,
    unconstrained, duplicateBoardPins);
}

export function formatFpgaDrcReport(report: FpgaDrcReport): string {
  const lines: string[] = [];
  lines.push('FPGA DRC report: ' + report.boardName + ' (' + report.boardId + ')');
  lines.push('status: ' + (report.ok ? 'PASS' : 'FAIL') +
    ', errors: ' + report.errorCount + ', warnings: ' + report.warningCount);
  lines.push('ports: ' + report.constraints.length +
    ', unconstrained: ' + report.unconstrainedPorts.length);
  if (report.duplicateBoardPins.length > 0) {
    lines.push('duplicate board pin definitions: ' +
      report.duplicateBoardPins.join(', '));
  }
  lines.push('checked rules: ' + report.checkedRules.join(', '));
  lines.push('unsupported rules: ' + report.unsupportedRules.join('; '));
  if (report.issues.length === 0) {
    lines.push('issues: none');
  } else {
    lines.push('issues (' + report.issues.length + '):');
    for (let i: number = 0; i < report.issues.length; i++) {
      const issue: FpgaDrcIssue = report.issues[i];
      let location: string = '';
      if (issue.port.length > 0) {
        location += ' port="' + issue.port + '"';
      }
      if (issue.pin.length > 0) {
        location += ' pin="' + issue.pin + '"';
      }
      lines.push('  [' + issue.severity + '] ' + issue.code + location + ': ' +
        issue.message);
    }
  }
  return lines.join('\n');
}

export function formatFpgaConstraintList(constraints: FpgaConstraint[]): string {
  const lines: string[] = [];
  lines.push('# port\tdirection\twidth\tassigned\tioStandard\tpullBehavior\tpins\tsource');
  for (let i: number = 0; i < constraints.length; i++) {
    const c: FpgaConstraint = constraints[i];
    const pins: string = c.pins.length === 0 ? '-' : c.pins.join(',');
    lines.push(c.port + '\t' + c.direction + '\t' + c.width + '\t' +
      (c.assigned ? 'yes' : 'no') + '\t' +
      (c.effectiveIoStandard.length > 0 ? c.effectiveIoStandard : '-') +
      '\t' + (c.requestedPullBehavior.length > 0 ?
        c.requestedPullBehavior : '-') + '\t' + pins + '\t' + c.source);
  }
  return lines.join('\n');
}

export function fpgaDrcReportToJson(report: FpgaDrcReport): string {
  return JSON.stringify(report, null, 2);
}
