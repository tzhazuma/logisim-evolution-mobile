/**
 * Logisim Mobile - editable FPGA board draft model, validation, deterministic
 * upstream board XML serialization and in-memory catalog saving.
 *
 * Mirrors FpgaBoardEditor.java on Android. Nothing here touches the
 * filesystem; callers receive catalog JSON text plus a map of boards/<id>.xml
 * strings and can persist them later.
 */

import {
  FpgaBoard,
  FpgaBoardPin,
  FpgaIoComponent,
  FpgaPinDirection,
  parseFpgaBoardXml
} from './FpgaBoardModel';

export const FPGA_EDITOR_IO_STANDARDS: string[] = [
  'Default', 'LVCMOS12', 'LVCMOS15', 'LVCMOS18', 'LVCMOS25', 'LVCMOS33', 'LVTTL'
];

export const FPGA_EDITOR_PULL_BEHAVIORS: string[] = [
  'Float', 'Pull Up', 'Pull Down'
];

export const FPGA_EDITOR_ACTIVITY_LEVELS: string[] = [
  'Active low', 'Active high'
];

export const FPGA_EDITOR_DRIVE_STRENGTHS: string[] = [
  'Default', '2 mA', '4 mA', '8 mA', '16 mA', '24 mA'
];

export const FPGA_EDITOR_COMPONENT_TYPES: string[] = [
  'Led', 'Button', 'Pin', 'SevenSegment', 'SevenSegmentNoDp',
  'SevenSegmentScanning', 'DIPSwitch', 'RgbLed', 'LedArray', 'PortIo',
  'LocalBus'
];

export class FpgaBoardDiagnostic {
  readonly code: string;
  readonly path: string;
  readonly message: string;

  constructor(code: string, path: string, message: string) {
    this.code = code;
    this.path = path;
    this.message = message;
  }

  toString(): string {
    return this.code + (this.path.length > 0 ? ' at ' + this.path : '') +
      ': ' + this.message;
  }
}

export class FpgaBoardValidation {
  readonly diagnostics: FpgaBoardDiagnostic[];

  constructor(diagnostics: FpgaBoardDiagnostic[]) {
    this.diagnostics = diagnostics;
  }

  isValid(): boolean {
    return this.diagnostics.length === 0;
  }
}

export class FpgaBoardEditorError extends Error {
  readonly diagnostics: FpgaBoardDiagnostic[];

  constructor(diagnostics: FpgaBoardDiagnostic[]) {
    super(FpgaBoardEditorError.format(diagnostics));
    this.name = 'FpgaBoardEditorError';
    this.diagnostics = diagnostics;
  }

  private static format(diagnostics: FpgaBoardDiagnostic[]): string {
    let text: string = 'FPGA board draft is invalid:';
    for (let i: number = 0; i < diagnostics.length; i++) {
      text += '\n  ' + diagnostics[i].toString();
    }
    return text;
  }
}

function blankToDefault(value: string | null, fallback: string): string {
  if (value === null || value.trim().length === 0) {
    return fallback;
  }
  return value.trim();
}

function normalizePin(name: string): string {
  return name.trim().toUpperCase();
}

function normalizeDirection(value: string | null): FpgaPinDirection | null {
  if (value === null) {
    return null;
  }
  const lowered: string = value.trim().toLowerCase();
  if (lowered === 'input') {
    return 'input';
  }
  if (lowered === 'output') {
    return 'output';
  }
  if (lowered === 'bidir' || lowered === 'bidirectional' || lowered === 'inout') {
    return 'bidir';
  }
  return null;
}

function canonicalType(tag: string): string | null {
  const trimmed: string = tag.trim();
  for (let i: number = 0; i < FPGA_EDITOR_COMPONENT_TYPES.length; i++) {
    if (FPGA_EDITOR_COMPONENT_TYPES[i].toLowerCase() === trimmed.toLowerCase()) {
      return FPGA_EDITOR_COMPONENT_TYPES[i];
    }
  }
  return null;
}

function copyRecord(source: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const keys: string[] = Object.keys(source);
  for (let i: number = 0; i < keys.length; i++) {
    out[keys[i]] = source[keys[i]];
  }
  return out;
}

function inList(values: string[], value: string | null): boolean {
  if (value === null) {
    return false;
  }
  return values.indexOf(value) >= 0;
}

export class FpgaDraftPin {
  name: string;
  direction: FpgaPinDirection | null;
  ioStandard: string;
  pullBehavior: string;
  activityLevel: string;
  driveStrength: string;
  label: string;
  componentLabel: string;
  busName: string;

  constructor(name: string, direction: FpgaPinDirection | null,
    ioStandard: string = 'Default', pullBehavior: string = 'Default',
    activityLevel: string = '', driveStrength: string = 'Default') {
    this.name = name.trim();
    this.direction = direction;
    this.ioStandard = blankToDefault(ioStandard, 'Default');
    this.pullBehavior = blankToDefault(pullBehavior, 'Default');
    this.activityLevel = activityLevel.trim();
    this.driveStrength = blankToDefault(driveStrength, 'Default');
    this.label = '';
    this.componentLabel = '';
    this.busName = '';
  }

  copy(): FpgaDraftPin {
    const copy: FpgaDraftPin = new FpgaDraftPin(this.name, this.direction,
      this.ioStandard, this.pullBehavior, this.activityLevel,
      this.driveStrength);
    copy.label = this.label;
    copy.componentLabel = this.componentLabel;
    copy.busName = this.busName;
    return copy;
  }
}

export class FpgaDraftComponent {
  tag: string;
  label: string;
  x: number;
  y: number;
  width: number;
  height: number;
  attributes: Record<string, string>;
  pins: FpgaDraftPin[];

  constructor(tag: string, label: string, x: number = 0, y: number = 0,
    width: number = 8, height: number = 8) {
    this.tag = tag.trim();
    this.label = label.trim();
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
    this.attributes = {};
    this.pins = [];
  }

  /** Component direction derived from its pins. */
  direction(): string {
    let hasInput: boolean = false;
    let hasOutput: boolean = false;
    let hasBidir: boolean = false;
    for (let i: number = 0; i < this.pins.length; i++) {
      const direction: FpgaPinDirection | null = this.pins[i].direction;
      if (direction === 'input') {
        hasInput = true;
      } else if (direction === 'output') {
        hasOutput = true;
      } else if (direction === 'bidir') {
        hasBidir = true;
      }
    }
    if (this.pins.length === 0) {
      return 'unknown';
    }
    if (hasBidir) {
      return 'bidir';
    }
    if (hasInput && !hasOutput) {
      return 'input';
    }
    if (hasOutput && !hasInput) {
      return 'output';
    }
    return 'mixed';
  }
}

export class FpgaDraftBoard {
  id: string = '';
  name: string = '';
  vendor: string = '';
  family: string = '';
  part: string = '';
  packageName: string = '';
  speedGrade: string = '';
  temperature: string = '';
  flashName: string = '';
  jtagPosition: number = 1;
  flashPosition: number = 2;
  usbTmc: boolean = false;
  clockPin: string = '';
  clockFrequencyHz: number = 100000000;
  clockIoStandard: string = 'LVCMOS33';
  clockPullBehavior: string = 'Float';
  defaultIoStandard: string = 'LVCMOS33';
  unusedPinsPullBehavior: string = 'Float';
  components: FpgaDraftComponent[] = [];
}

export class FpgaCatalogSaveResult {
  readonly catalogJson: string;
  readonly xmlFiles: Record<string, string>;
  readonly boards: FpgaBoard[];

  constructor(catalogJson: string, xmlFiles: Record<string, string>,
    boards: FpgaBoard[]) {
    this.catalogJson = catalogJson;
    this.xmlFiles = xmlFiles;
    this.boards = boards;
  }
}

export class FpgaBoardEditor {
  private readonly boardDraft: FpgaDraftBoard;

  constructor(board: FpgaDraftBoard) {
    this.boardDraft = board;
  }

  get board(): FpgaDraftBoard {
    return this.boardDraft;
  }

  /** Converts an existing parsed board into an editable draft. */
  static draftFromBoard(source: FpgaBoard): FpgaDraftBoard {
    const draft: FpgaDraftBoard = new FpgaDraftBoard();
    draft.id = source.id;
    draft.name = source.name;
    draft.vendor = source.fpga.vendor;
    draft.family = source.fpga.family;
    draft.part = source.fpga.part;
    draft.packageName = source.fpga.packageName;
    draft.speedGrade = source.fpga.speedGrade;
    draft.flashName = source.fpga.flashName;
    draft.jtagPosition = source.fpga.jtagPosition;
    draft.flashPosition = source.fpga.flashPosition;
    draft.usbTmc = source.fpga.usbTmc;
    const temp: string | undefined = source.fpga.rawAttributes['Temperature'];
    draft.temperature = temp === undefined ? '' : temp.trim();
    draft.clockPin = source.clock.pin;
    draft.clockFrequencyHz = source.clock.frequencyHz;
    draft.clockIoStandard = source.clock.ioStandard;
    draft.clockPullBehavior = source.clock.pullBehavior;
    draft.unusedPinsPullBehavior = source.unusedPinsPullBehavior;
    draft.defaultIoStandard = source.clock.ioStandard;

    for (let c: number = 0; c < source.components.length; c++) {
      const component: FpgaIoComponent = source.components[c];
      const draftComponent: FpgaDraftComponent = new FpgaDraftComponent(
        component.xmlTag, component.label, component.x, component.y,
        component.width, component.height);
      draftComponent.attributes = copyRecord(component.attributes);
      for (let p: number = 0; p < component.pins.length; p++) {
        const pin: FpgaBoardPin = component.pins[p];
        const draftPin: FpgaDraftPin = new FpgaDraftPin(pin.name,
          pin.direction, pin.ioStandard, pin.pullBehavior,
          pin.activityLevel, pin.driveStrength);
        draftPin.label = component.label;
        draftPin.componentLabel = component.label;
        draftPin.busName = component.label;
        draftComponent.pins.push(draftPin);
      }
      draft.components.push(draftComponent);
    }
    return draft;
  }

  static forBoard(source: FpgaBoard): FpgaBoardEditor {
    return new FpgaBoardEditor(FpgaBoardEditor.draftFromBoard(source));
  }

  static create(draft: FpgaDraftBoard): FpgaBoardEditor {
    return new FpgaBoardEditor(draft);
  }

  /** Finds the first pin occurrence by name (case-insensitive). */
  findPin(pinName: string): FpgaDraftPin | null {
    const wanted: string = normalizePin(pinName);
    if (wanted.length === 0) {
      return null;
    }
    for (let c: number = 0; c < this.boardDraft.components.length; c++) {
      const component: FpgaDraftComponent = this.boardDraft.components[c];
      for (let p: number = 0; p < component.pins.length; p++) {
        if (normalizePin(component.pins[p].name) === wanted) {
          return component.pins[p];
        }
      }
    }
    return null;
  }

  /** Finds the component index carrying the pin, or -1. */
  componentIndexOfPin(pinName: string): number {
    const wanted: string = normalizePin(pinName);
    for (let c: number = 0; c < this.boardDraft.components.length; c++) {
      const component: FpgaDraftComponent = this.boardDraft.components[c];
      for (let p: number = 0; p < component.pins.length; p++) {
        if (normalizePin(component.pins[p].name) === wanted) {
          return c;
        }
      }
    }
    return -1;
  }

  findComponentIndex(label: string): number {
    for (let c: number = 0; c < this.boardDraft.components.length; c++) {
      if (this.boardDraft.components[c].label === label) {
        return c;
      }
    }
    return -1;
  }

  private static error(code: string, path: string,
    message: string): FpgaBoardDiagnostic {
    return new FpgaBoardDiagnostic(code, path, message);
  }

  private validatePinShape(pin: FpgaDraftPin,
    path: string): FpgaBoardDiagnostic | null {
    if (pin.name.trim().length === 0) {
      return FpgaBoardEditor.error('EMPTY_PIN_NAME', path,
        'pin name must not be empty');
    }
    if (pin.direction === null) {
      return FpgaBoardEditor.error('UNKNOWN_DIRECTION', path,
        'pin \'' + pin.name + '\' has no direction');
    }
    if (!inList(FPGA_EDITOR_IO_STANDARDS, pin.ioStandard)) {
      return FpgaBoardEditor.error('UNKNOWN_IO_STANDARD', path,
        'pin \'' + pin.name + '\' has unknown IO standard \'' +
        pin.ioStandard + '\'');
    }
    if (pin.pullBehavior !== 'Default' &&
      !inList(FPGA_EDITOR_PULL_BEHAVIORS, pin.pullBehavior)) {
      return FpgaBoardEditor.error('UNKNOWN_PULL_BEHAVIOR', path,
        'pin \'' + pin.name + '\' has unknown pull behavior \'' +
        pin.pullBehavior + '\'');
    }
    if (pin.activityLevel.length > 0 &&
      !inList(FPGA_EDITOR_ACTIVITY_LEVELS, pin.activityLevel)) {
      return FpgaBoardEditor.error('UNKNOWN_ACTIVITY_LEVEL', path,
        'pin \'' + pin.name + '\' has unknown activity level \'' +
        pin.activityLevel + '\'');
    }
    if (!inList(FPGA_EDITOR_DRIVE_STRENGTHS, pin.driveStrength)) {
      return FpgaBoardEditor.error('UNKNOWN_DRIVE_STRENGTH', path,
        'pin \'' + pin.name + '\' has unknown drive strength \'' +
        pin.driveStrength + '\'');
    }
    return null;
  }

  private syncPinMetadata(component: FpgaDraftComponent,
    pin: FpgaDraftPin): void {
    if (pin.componentLabel.length === 0) {
      pin.componentLabel = component.label;
    }
    if (pin.busName.length === 0) {
      pin.busName = component.label;
    }
    if (pin.label.length === 0) {
      pin.label = component.label;
    }
  }

  /** Appends a new component. Its tag must be a known upstream component type. */
  addComponent(component: FpgaDraftComponent): FpgaBoardDiagnostic | null {
    const index: number = this.boardDraft.components.length;
    const path: string = 'components[' + index + ']';
    if (canonicalType(component.tag) === null) {
      return FpgaBoardEditor.error('UNKNOWN_COMPONENT_TYPE', path,
        'unknown IO component type \'' + component.tag + '\'');
    }
    if (component.x < 0 || component.y < 0 || component.width < 1 ||
      component.height < 1) {
      return FpgaBoardEditor.error('INVALID_COMPONENT_RECT', path,
        'component rectangle must satisfy x,y >= 0 and w,h >= 1');
    }
    this.boardDraft.components.push(component);
    for (let p: number = 0; p < component.pins.length; p++) {
      this.syncPinMetadata(component, component.pins[p]);
    }
    return null;
  }

  /** Removes a component; removing the last remaining component is rejected. */
  removeComponent(componentIndex: number): FpgaBoardDiagnostic | null {
    const path: string = 'components[' + componentIndex + ']';
    if (componentIndex < 0 ||
      componentIndex >= this.boardDraft.components.length) {
      return FpgaBoardEditor.error('INVALID_COMPONENT_INDEX', path,
        'component index out of range');
    }
    if (this.boardDraft.components.length <= 1) {
      return FpgaBoardEditor.error('NO_COMPONENTS', path,
        'board must keep at least one IO component');
    }
    this.boardDraft.components.splice(componentIndex, 1);
    return null;
  }

  /** Renames a component and updates pin component/bus/label metadata. */
  renameComponent(componentIndex: number,
    newLabel: string): FpgaBoardDiagnostic | null {
    const path: string = 'components[' + componentIndex + ']';
    if (componentIndex < 0 ||
      componentIndex >= this.boardDraft.components.length) {
      return FpgaBoardEditor.error('INVALID_COMPONENT_INDEX', path,
        'component index out of range');
    }
    const component: FpgaDraftComponent =
      this.boardDraft.components[componentIndex];
    const oldLabel: string = component.label;
    const next: string = newLabel.trim();
    component.label = next;
    for (let p: number = 0; p < component.pins.length; p++) {
      const pin: FpgaDraftPin = component.pins[p];
      if (pin.componentLabel.length === 0 ||
        pin.componentLabel === oldLabel) {
        pin.componentLabel = next;
      }
      if (pin.busName.length === 0 || pin.busName === oldLabel) {
        pin.busName = next;
      }
      if (pin.label.length === 0 || pin.label === oldLabel) {
        pin.label = next;
      }
    }
    return null;
  }

  /** Adds a pin after checking name/direction/settings/duplicates. */
  addPin(componentIndex: number,
    pin: FpgaDraftPin): FpgaBoardDiagnostic | null {
    const path: string = 'components[' + componentIndex + '].pins';
    if (componentIndex < 0 ||
      componentIndex >= this.boardDraft.components.length) {
      return FpgaBoardEditor.error('INVALID_COMPONENT_INDEX', path,
        'component index out of range');
    }
    pin.name = pin.name.trim();
    const shape: FpgaBoardDiagnostic | null =
      this.validatePinShape(pin, path);
    if (shape !== null) {
      return shape;
    }
    const key: string = normalizePin(pin.name);
    for (let c: number = 0; c < this.boardDraft.components.length; c++) {
      const component: FpgaDraftComponent = this.boardDraft.components[c];
      for (let p: number = 0; p < component.pins.length; p++) {
        if (normalizePin(component.pins[p].name) === key) {
          return FpgaBoardEditor.error('DUPLICATE_PIN_NAME', path,
            'pin \'' + pin.name + '\' already exists on the board');
        }
      }
    }
    const target: FpgaDraftComponent =
      this.boardDraft.components[componentIndex];
    this.syncPinMetadata(target, pin);
    target.pins.push(pin);
    return null;
  }

  addPinNamed(componentIndex: number, pinName: string,
    direction: FpgaPinDirection): FpgaBoardDiagnostic | null {
    const pin: FpgaDraftPin = new FpgaDraftPin(pinName, direction,
      this.boardDraft.defaultIoStandard,
      this.boardDraft.unusedPinsPullBehavior, '', 'Default');
    return this.addPin(componentIndex, pin);
  }

  /** Removes the first pin occurrence with the given name. */
  removePin(pinName: string): FpgaBoardDiagnostic | null {
    const index: number = this.componentIndexOfPin(pinName);
    if (index < 0) {
      return FpgaBoardEditor.error('PIN_NOT_FOUND', 'pins',
        'pin \'' + pinName + '\' was not found');
    }
    return this.removePinFrom(index, pinName);
  }

  removePinFrom(componentIndex: number,
    pinName: string): FpgaBoardDiagnostic | null {
    const path: string = 'components[' + componentIndex + '].pins';
    if (componentIndex < 0 ||
      componentIndex >= this.boardDraft.components.length) {
      return FpgaBoardEditor.error('INVALID_COMPONENT_INDEX', path,
        'component index out of range');
    }
    const component: FpgaDraftComponent =
      this.boardDraft.components[componentIndex];
    const wanted: string = normalizePin(pinName);
    for (let p: number = 0; p < component.pins.length; p++) {
      if (normalizePin(component.pins[p].name) === wanted) {
        component.pins.splice(p, 1);
        return null;
      }
    }
    return FpgaBoardEditor.error('PIN_NOT_FOUND', path,
      'pin \'' + pinName + '\' was not found');
  }

  /** Renames the first pin occurrence and keeps the clock pin in sync. */
  renamePin(oldName: string,
    newName: string): FpgaBoardDiagnostic | null {
    const pin: FpgaDraftPin | null = this.findPin(oldName);
    if (pin === null) {
      return FpgaBoardEditor.error('PIN_NOT_FOUND', 'pins',
        'pin \'' + oldName + '\' was not found');
    }
    const next: string = newName.trim();
    if (next.length === 0) {
      return FpgaBoardEditor.error('EMPTY_PIN_NAME', 'pins',
        'new pin name must not be empty');
    }
    const key: string = normalizePin(next);
    const oldKey: string = normalizePin(pin.name);
    for (let c: number = 0; c < this.boardDraft.components.length; c++) {
      const component: FpgaDraftComponent = this.boardDraft.components[c];
      for (let p: number = 0; p < component.pins.length; p++) {
        const existing: FpgaDraftPin = component.pins[p];
        if (existing !== pin && normalizePin(existing.name) === key) {
          return FpgaBoardEditor.error('DUPLICATE_PIN_NAME', 'pins',
            'pin \'' + next + '\' already exists on the board');
        }
      }
    }
    pin.name = next;
    if (normalizePin(this.boardDraft.clockPin) === oldKey) {
      this.boardDraft.clockPin = next;
    }
    return null;
  }

  private editPin(pinName: string,
    mutation: (pin: FpgaDraftPin) => void): FpgaBoardDiagnostic | null {
    const pin: FpgaDraftPin | null = this.findPin(pinName);
    if (pin === null) {
      return FpgaBoardEditor.error('PIN_NOT_FOUND', 'pins',
        'pin \'' + pinName + '\' was not found');
    }
    const candidate: FpgaDraftPin = pin.copy();
    mutation(candidate);
    const shape: FpgaBoardDiagnostic | null =
      this.validatePinShape(candidate, 'pins.' + pin.name);
    if (shape !== null) {
      return shape;
    }
    mutation(pin);
    return null;
  }

  setPinDirection(pinName: string,
    direction: FpgaPinDirection | null): FpgaBoardDiagnostic | null {
    if (direction === null) {
      return FpgaBoardEditor.error('UNKNOWN_DIRECTION', 'pins',
        'direction must not be null');
    }
    return this.editPin(pinName, (pin: FpgaDraftPin): void => {
      pin.direction = direction;
    });
  }

  setPinIoStandard(pinName: string,
    ioStandard: string): FpgaBoardDiagnostic | null {
    if (!inList(FPGA_EDITOR_IO_STANDARDS, ioStandard)) {
      return FpgaBoardEditor.error('UNKNOWN_IO_STANDARD', 'pins',
        'unknown IO standard \'' + ioStandard + '\'');
    }
    return this.editPin(pinName, (pin: FpgaDraftPin): void => {
      pin.ioStandard = ioStandard;
    });
  }

  setPinPullBehavior(pinName: string,
    pullBehavior: string): FpgaBoardDiagnostic | null {
    if (!inList(FPGA_EDITOR_PULL_BEHAVIORS, pullBehavior)) {
      return FpgaBoardEditor.error('UNKNOWN_PULL_BEHAVIOR', 'pins',
        'unknown pull behavior \'' + pullBehavior + '\'');
    }
    return this.editPin(pinName, (pin: FpgaDraftPin): void => {
      pin.pullBehavior = pullBehavior;
    });
  }

  setPinActivityLevel(pinName: string,
    activityLevel: string): FpgaBoardDiagnostic | null {
    const value: string = activityLevel.trim();
    if (value.length > 0 &&
      !inList(FPGA_EDITOR_ACTIVITY_LEVELS, value)) {
      return FpgaBoardEditor.error('UNKNOWN_ACTIVITY_LEVEL', 'pins',
        'unknown activity level \'' + activityLevel + '\'');
    }
    return this.editPin(pinName, (pin: FpgaDraftPin): void => {
      pin.activityLevel = value;
    });
  }

  setPinDriveStrength(pinName: string,
    driveStrength: string): FpgaBoardDiagnostic | null {
    if (!inList(FPGA_EDITOR_DRIVE_STRENGTHS, driveStrength)) {
      return FpgaBoardEditor.error('UNKNOWN_DRIVE_STRENGTH', 'pins',
        'unknown drive strength \'' + driveStrength + '\'');
    }
    return this.editPin(pinName, (pin: FpgaDraftPin): void => {
      pin.driveStrength = driveStrength;
    });
  }

  /**
   * Atomically adds a list of pins. Any invalid/duplicate name rejects the
   * whole batch and no pin is added.
   */
  bulkAddPins(componentIndex: number, pinNames: string[],
    direction: FpgaPinDirection,
    ioStandard: string = this.boardDraft.defaultIoStandard,
    pullBehavior: string = this.boardDraft.unusedPinsPullBehavior)
    : FpgaBoardDiagnostic | null {
    const path: string = 'components[' + componentIndex + '].pins';
    if (componentIndex < 0 ||
      componentIndex >= this.boardDraft.components.length) {
      return FpgaBoardEditor.error('INVALID_COMPONENT_INDEX', path,
        'component index out of range');
    }
    if (pinNames.length === 0) {
      return FpgaBoardEditor.error('EMPTY_PIN_LIST', path,
        'pin name list must not be empty');
    }
    if (direction !== 'input' && direction !== 'output' &&
      direction !== 'bidir') {
      return FpgaBoardEditor.error('UNKNOWN_DIRECTION', path,
        'invalid pin direction');
    }
    if (!inList(FPGA_EDITOR_IO_STANDARDS, ioStandard)) {
      return FpgaBoardEditor.error('UNKNOWN_IO_STANDARD', path,
        'unknown IO standard \'' + ioStandard + '\'');
    }
    if (!inList(FPGA_EDITOR_PULL_BEHAVIORS, pullBehavior)) {
      return FpgaBoardEditor.error('UNKNOWN_PULL_BEHAVIOR', path,
        'unknown pull behavior \'' + pullBehavior + '\'');
    }
    const seen: string[] = [];
    const accepted: string[] = [];
    for (let i: number = 0; i < pinNames.length; i++) {
      const name: string = pinNames[i].trim();
      if (name.length === 0) {
        return FpgaBoardEditor.error('EMPTY_PIN_NAME', path,
          'pin name list contains an empty name');
      }
      const key: string = normalizePin(name);
      if (seen.indexOf(key) >= 0) {
        return FpgaBoardEditor.error('DUPLICATE_PIN_NAME', path,
          'pin \'' + name + '\' is listed more than once');
      }
      seen.push(key);
      for (let c: number = 0; c < this.boardDraft.components.length; c++) {
        const component: FpgaDraftComponent = this.boardDraft.components[c];
        for (let p: number = 0; p < component.pins.length; p++) {
          if (normalizePin(component.pins[p].name) === key) {
            return FpgaBoardEditor.error('DUPLICATE_PIN_NAME', path,
              'pin \'' + name + '\' already exists on the board');
          }
        }
      }
      accepted.push(name);
    }
    const target: FpgaDraftComponent =
      this.boardDraft.components[componentIndex];
    for (let i: number = 0; i < accepted.length; i++) {
      const pin: FpgaDraftPin = new FpgaDraftPin(accepted[i], direction,
        ioStandard, pullBehavior, '', 'Default');
      this.syncPinMetadata(target, pin);
      target.pins.push(pin);
    }
    return null;
  }

  /** Moves a pin to another component after duplicate checks. */
  movePin(fromComponent: number, pinName: string,
    toComponent: number): FpgaBoardDiagnostic | null {
    const path: string = 'components[' + fromComponent + '].pins';
    if (fromComponent < 0 || fromComponent >= this.boardDraft.components.length
      || toComponent < 0 ||
      toComponent >= this.boardDraft.components.length) {
      return FpgaBoardEditor.error('INVALID_COMPONENT_INDEX', path,
        'component index out of range');
    }
    const source: FpgaDraftComponent =
      this.boardDraft.components[fromComponent];
    const target: FpgaDraftComponent =
      this.boardDraft.components[toComponent];
    if (fromComponent === toComponent) {
      return null;
    }
    const wanted: string = normalizePin(pinName);
    let pin: FpgaDraftPin | null = null;
    for (let p: number = 0; p < source.pins.length; p++) {
      if (normalizePin(source.pins[p].name) === wanted) {
        pin = source.pins[p];
        break;
      }
    }
    if (pin === null) {
      return FpgaBoardEditor.error('PIN_NOT_FOUND', path,
        'pin \'' + pinName + '\' was not found');
    }
    const key: string = normalizePin(pin.name);
    for (let p: number = 0; p < target.pins.length; p++) {
      if (normalizePin(target.pins[p].name) === key) {
        return FpgaBoardEditor.error('DUPLICATE_PIN_NAME',
          'components[' + toComponent + '].pins',
          'target component already has pin \'' + pin.name + '\'');
      }
    }
    const oldSourceLabel: string = source.label;
    for (let p: number = 0; p < source.pins.length; p++) {
      if (source.pins[p] === pin) {
        source.pins.splice(p, 1);
        break;
      }
    }
    if (pin.componentLabel.length === 0 ||
      pin.componentLabel === oldSourceLabel) {
      pin.componentLabel = target.label;
    }
    if (pin.busName.length === 0 || pin.busName === oldSourceLabel) {
      pin.busName = target.label;
    }
    if (pin.label.length === 0 || pin.label === oldSourceLabel) {
      pin.label = target.label;
    }
    target.pins.push(pin);
    return null;
  }

  /** Sets the FPGA clock pin; the pin must exist and be an input. */
  setClockPin(pinName: string): FpgaBoardDiagnostic | null {
    const pin: FpgaDraftPin | null = this.findPin(pinName);
    if (pin === null) {
      return FpgaBoardEditor.error('UNKNOWN_CLOCK_PIN', 'clock.pin',
        'clock pin \'' + pinName + '\' does not exist on the board');
    }
    if (pin.direction !== 'input') {
      return FpgaBoardEditor.error('CLOCK_PIN_NOT_INPUT', 'clock.pin',
        'clock pin \'' + pin.name + '\' must have direction input, found ' +
        (pin.direction === null ? 'none' : pin.direction));
    }
    this.boardDraft.clockPin = pin.name;
    return null;
  }

  /** Validates the complete draft and returns every diagnostic found. */
  validate(): FpgaBoardValidation {
    const diagnostics: FpgaBoardDiagnostic[] = [];
    const board: FpgaDraftBoard = this.boardDraft;
    const id: string = board.id.trim();
    if (id.length === 0 || !/^[A-Za-z0-9._-]+$/.test(id)) {
      diagnostics.push(FpgaBoardEditor.error('INVALID_BOARD_ID', 'id',
        'board id \'' + board.id +
        '\' must be non-empty and match [A-Za-z0-9._-]+'));
    }
    const name: string = board.name.trim();
    if (name.length === 0 || !/^[A-Za-z_][A-Za-z0-9._-]*$/.test(name)) {
      diagnostics.push(FpgaBoardEditor.error('INVALID_BOARD_NAME', 'name',
        'board name \'' + board.name +
        '\' must be a valid XML element name'));
    }
    FpgaBoardEditor.requireField(diagnostics, board.vendor, 'fpga.vendor',
      'Vendor');
    FpgaBoardEditor.requireField(diagnostics, board.family, 'fpga.family',
      'Family');
    FpgaBoardEditor.requireField(diagnostics, board.part, 'fpga.part', 'Part');
    FpgaBoardEditor.requireField(diagnostics, board.packageName,
      'fpga.package', 'Package');
    FpgaBoardEditor.requireField(diagnostics, board.speedGrade,
      'fpga.speed', 'Speedgrade');
    if (!Number.isSafeInteger(board.clockFrequencyHz) ||
      board.clockFrequencyHz < 0) {
      diagnostics.push(FpgaBoardEditor.error('INVALID_CLOCK_FREQUENCY',
        'clock.frequencyHz', 'clock frequency must be a non-negative integer'));
    }
    if (!inList(FPGA_EDITOR_IO_STANDARDS, board.clockIoStandard)) {
      diagnostics.push(FpgaBoardEditor.error('UNKNOWN_IO_STANDARD',
        'clock.ioStandard', 'unknown clock IO standard \'' +
        board.clockIoStandard + '\''));
    }
    if (!inList(FPGA_EDITOR_PULL_BEHAVIORS, board.clockPullBehavior)) {
      diagnostics.push(FpgaBoardEditor.error('UNKNOWN_PULL_BEHAVIOR',
        'clock.pullBehavior', 'unknown clock pull behavior \'' +
        board.clockPullBehavior + '\''));
    }
    if (!inList(FPGA_EDITOR_PULL_BEHAVIORS,
      board.unusedPinsPullBehavior)) {
      diagnostics.push(FpgaBoardEditor.error('UNKNOWN_PULL_BEHAVIOR',
        'unusedPins.pullBehavior', 'unknown board pull behavior \'' +
        board.unusedPinsPullBehavior + '\''));
    }
    if (!inList(FPGA_EDITOR_IO_STANDARDS, board.defaultIoStandard)) {
      diagnostics.push(FpgaBoardEditor.error('UNKNOWN_IO_STANDARD',
        'defaultIoStandard', 'unknown board default IO standard \'' +
        board.defaultIoStandard + '\''));
    }

    const clockKey: string = normalizePin(board.clockPin);
    let clockOwner: FpgaDraftPin | null = null;
    if (clockKey.length === 0) {
      diagnostics.push(FpgaBoardEditor.error('UNKNOWN_CLOCK_PIN',
        'clock.pin', 'clock pin must not be empty'));
    }
    if (board.components.length === 0) {
      diagnostics.push(FpgaBoardEditor.error('NO_COMPONENTS', 'components',
        'board must contain at least one IO component'));
    }
    const seenPins: Map<string, string> = new Map<string, string>();
    for (let c: number = 0; c < board.components.length; c++) {
      const component: FpgaDraftComponent = board.components[c];
      const componentPath: string = 'components[' + c + ']';
      const canonical: string | null = canonicalType(component.tag);
      if (canonical === null) {
        diagnostics.push(FpgaBoardEditor.error('UNKNOWN_COMPONENT_TYPE',
          componentPath + '.tag', 'unknown IO component type \'' +
          component.tag + '\''));
      }
      if (component.x < 0 || component.y < 0 || component.width < 1 ||
        component.height < 1) {
        diagnostics.push(FpgaBoardEditor.error('INVALID_COMPONENT_RECT',
          componentPath + '.rect',
          'component rectangle must satisfy x,y >= 0 and w,h >= 1'));
      }
      if (component.pins.length === 0 && canonical === 'Pin') {
        diagnostics.push(FpgaBoardEditor.error('COMPONENT_HAS_NO_PINS',
          componentPath + '.pins', '<' + component.tag +
          '> component must declare at least one pin'));
      }
      let first: boolean = true;
      let refStd: string = '';
      let refPull: string = '';
      let refActivity: string = '';
      let refDrive: string = '';
      for (let p: number = 0; p < component.pins.length; p++) {
        const pin: FpgaDraftPin = component.pins[p];
        const pinPath: string = componentPath + '.pins[' + p + ']';
        const shape: FpgaBoardDiagnostic | null =
          this.validatePinShape(pin, pinPath);
        if (shape !== null) {
          diagnostics.push(shape);
          continue;
        }
        const key: string = normalizePin(pin.name);
        if (clockKey === key) {
          clockOwner = pin;
        }
        const previous: string | undefined = seenPins.get(key);
        if (previous !== undefined) {
          diagnostics.push(FpgaBoardEditor.error('DUPLICATE_PIN_NAME',
            pinPath, 'pin \'' + pin.name + '\' duplicates pin at ' + previous));
        } else {
          seenPins.set(key, pinPath);
        }
        if (first) {
          refStd = pin.ioStandard;
          refPull = pin.pullBehavior;
          refActivity = pin.activityLevel;
          refDrive = pin.driveStrength;
          first = false;
        } else if (refStd !== pin.ioStandard ||
          refPull !== pin.pullBehavior ||
          refActivity !== pin.activityLevel ||
          refDrive !== pin.driveStrength) {
          diagnostics.push(FpgaBoardEditor.error('INCOMPATIBLE_PIN_SETTINGS',
            pinPath, 'component <' + component.tag +
            '> has pins with differing IO standard/pull/activity/drive ' +
            'settings; upstream board XML stores these per component'));
        }
      }
    }
    if (clockKey.length > 0 && clockOwner === null) {
      diagnostics.push(FpgaBoardEditor.error('UNKNOWN_CLOCK_PIN',
        'clock.pin', 'clock pin \'' + board.clockPin +
        '\' does not exist on the board'));
    } else if (clockOwner !== null && clockOwner.direction !== 'input') {
      diagnostics.push(FpgaBoardEditor.error('CLOCK_PIN_NOT_INPUT',
        'clock.pin', 'clock pin \'' + clockOwner.name +
        '\' must have direction input, found ' +
        (clockOwner.direction === null ? 'none' : clockOwner.direction)));
    }
    return new FpgaBoardValidation(diagnostics);
  }

  private static requireField(diagnostics: FpgaBoardDiagnostic[],
    value: string, path: string, field: string): void {
    if (value.trim().length === 0) {
      diagnostics.push(FpgaBoardEditor.error('MISSING_FPGA_FIELD', path,
        'FPGAInformation ' + field + ' must not be empty'));
    }
  }

  isValid(): boolean {
    return this.validate().isValid();
  }

  /** Serializes the draft to deterministic upstream board XML. */
  serializeXml(): string {
    const validation: FpgaBoardValidation = this.validate();
    if (!validation.isValid()) {
      throw new FpgaBoardEditorError(validation.diagnostics);
    }
    const board: FpgaDraftBoard = this.boardDraft;
    let xml: string = '<?xml version="1.0" encoding="UTF-8" standalone="no"?>\n';
    xml += '<' + board.name + '>\n';
    xml += '   <BoardInformation>\n';
    xml += '      <ClockInformation FPGApin="' + escapeXml(board.clockPin) +
      '" Frequency="' + this.frequencyText(board.clockFrequencyHz) +
      '" IOStandard="' + escapeXml(board.clockIoStandard) +
      '" PullBehavior="' + escapeXml(board.clockPullBehavior) + '"/>\n';
    let fpgaLine: string = '      <FPGAInformation';
    fpgaLine += attributeText('Family', board.family);
    fpgaLine += attributeText('FlashName', board.flashName);
    fpgaLine += attributeText('FlashPos', String(board.flashPosition));
    fpgaLine += attributeText('JTAGPos', String(board.jtagPosition));
    fpgaLine += attributeText('Package', board.packageName);
    fpgaLine += attributeText('Part', board.part);
    fpgaLine += attributeText('Speedgrade', board.speedGrade);
    if (board.temperature.trim().length > 0) {
      fpgaLine += attributeText('Temperature', board.temperature.trim());
    }
    fpgaLine += attributeText('USBTMC', board.usbTmc ? 'true' : 'false');
    fpgaLine += attributeText('Vendor', board.vendor);
    xml += fpgaLine + '/>\n';
    xml += '      <UnusedPins PullBehavior="' +
      escapeXml(board.unusedPinsPullBehavior) + '"/>\n';
    xml += '   </BoardInformation>\n';
    xml += '   <IOComponents>\n';
    for (let i: number = 0; i < board.components.length; i++) {
      xml += FpgaBoardEditor.componentXml(board.components[i]);
    }
    xml += '   </IOComponents>\n';
    xml += '</' + board.name + '>\n';
    return xml;
  }

  private frequencyText(frequencyHz: number): string {
    return String(frequencyHz);
  }

  private static readonly KNOWN_COMPONENT_ATTRIBUTES: string[] = [
    'Rect_x_y_w_h', 'InputPinSet', 'OutputPinSet', 'BiDirPinSet',
    'FPGAPinName', 'NrOfPins', 'Label', 'FPGAPinIOStandard',
    'FPGAPinPullBehavior', 'ActivityLevel', 'FPGAPinDriveStrength'
  ];

  private static isKnownComponentAttribute(name: string): boolean {
    if (name.startsWith('FPGAPin_')) {
      return true;
    }
    return FpgaBoardEditor.KNOWN_COMPONENT_ATTRIBUTES.indexOf(name) >= 0;
  }

  private static componentXml(component: FpgaDraftComponent): string {
    const attrs: Map<string, string> = new Map<string, string>();
    const extraKeys: string[] = Object.keys(component.attributes);
    extraKeys.sort();
    for (let i: number = 0; i < extraKeys.length; i++) {
      const key: string = extraKeys[i];
      if (!FpgaBoardEditor.isKnownComponentAttribute(key)) {
        attrs.set(key, component.attributes[key]);
      }
    }
    if (component.label.length > 0) {
      attrs.set('Label', component.label);
    }
    if (component.pins.length > 0) {
      const first: FpgaDraftPin = component.pins[0];
      if (first.ioStandard.length > 0 && first.ioStandard !== 'Default') {
        attrs.set('FPGAPinIOStandard', first.ioStandard);
      }
      if (first.pullBehavior.length > 0 && first.pullBehavior !== 'Default') {
        attrs.set('FPGAPinPullBehavior', first.pullBehavior);
      }
      if (first.activityLevel.length > 0) {
        attrs.set('ActivityLevel', first.activityLevel);
      }
      if (first.driveStrength.length > 0 &&
        first.driveStrength !== 'Default') {
        attrs.set('FPGAPinDriveStrength', first.driveStrength);
      }
    } else {
      const keys: string[] = [
        'FPGAPinIOStandard', 'FPGAPinPullBehavior', 'ActivityLevel',
        'FPGAPinDriveStrength'
      ];
      for (let i: number = 0; i < keys.length; i++) {
        const value: string | undefined =
          component.attributes[keys[i]];
        if (value !== undefined && value.length > 0) {
          attrs.set(keys[i], value);
        }
      }
    }
    FpgaBoardEditor.appendPinSet(attrs, 'InputPinSet', component, 'input');
    FpgaBoardEditor.appendPinSet(attrs, 'OutputPinSet', component, 'output');
    FpgaBoardEditor.appendPinSet(attrs, 'BiDirPinSet', component, 'bidir');
    attrs.set('Rect_x_y_w_h', component.x + ',' + component.y + ',' +
      component.width + ',' + component.height);
    let xml: string = '      <' + canonicalType(component.tag);
    attrs.forEach((value: string, key: string): void => {
      xml += attributeText(key, value);
    });
    xml += '/>\n';
    return xml;
  }

  private static appendPinSet(attrs: Map<string, string>, attribute: string,
    component: FpgaDraftComponent, direction: FpgaPinDirection): void {
    const names: string[] = [];
    for (let p: number = 0; p < component.pins.length; p++) {
      if (component.pins[p].direction === direction) {
        names.push(component.pins[p].name);
      }
    }
    if (names.length > 0) {
      attrs.set(attribute, names.join(','));
    }
  }

  /** Parses serialized XML back through the existing upstream parser. */
  toBoard(sourcePath: string = ''): FpgaBoard {
    const xml: string = this.serializeXml();
    const source: string = sourcePath.length > 0 ? sourcePath :
      this.boardDraft.id + '.xml';
    try {
      return parseFpgaBoardXml(xml, source, this.boardDraft.id);
    } catch (err) {
      const message: string = err instanceof Error ? err.message : String(err);
      throw new FpgaBoardEditorError([
        new FpgaBoardDiagnostic('SERIALIZATION_REJECTED', source, message)
      ]);
    }
  }

  /** Saves drafts to catalog JSON and per-board XML strings in memory. */
  static saveDrafts(drafts: FpgaDraftBoard[]): FpgaCatalogSaveResult {
    if (drafts.length === 0) {
      throw new FpgaBoardEditorError([
        new FpgaBoardDiagnostic('NO_BOARDS', 'boards',
          'at least one board draft is required')
      ]);
    }
    const ordered: FpgaDraftBoard[] = drafts.slice();
    ordered.sort((a: FpgaDraftBoard, b: FpgaDraftBoard): number =>
      a.id < b.id ? -1 : (a.id > b.id ? 1 : 0));
    const errors: FpgaBoardDiagnostic[] = [];
    const seen: string[] = [];
    for (let i: number = 0; i < ordered.length; i++) {
      if (seen.indexOf(ordered[i].id) >= 0) {
        errors.push(new FpgaBoardDiagnostic('DUPLICATE_BOARD_ID',
          'boards.' + ordered[i].id,
          'duplicate board id \'' + ordered[i].id + '\''));
      } else {
        seen.push(ordered[i].id);
      }
    }
    if (errors.length > 0) {
      throw new FpgaBoardEditorError(errors);
    }
    const boards: FpgaBoard[] = [];
    const xmlFiles: Record<string, string> = {};
    for (let i: number = 0; i < ordered.length; i++) {
      const editor: FpgaBoardEditor =
        new FpgaBoardEditor(ordered[i]);
      const xml: string = editor.serializeXml();
      const path: string = 'boards/' + ordered[i].id + '.xml';
      let parsed: FpgaBoard;
      try {
        parsed = parseFpgaBoardXml(xml, path, ordered[i].id);
      } catch (err) {
        const message: string =
          err instanceof Error ? err.message : String(err);
        errors.push(new FpgaBoardDiagnostic('SERIALIZATION_REJECTED',
          path, message));
        continue;
      }
      boards.push(parsed);
      xmlFiles[path] = xml;
    }
    if (errors.length > 0) {
      throw new FpgaBoardEditorError(errors);
    }
    return new FpgaCatalogSaveResult(
      FpgaBoardEditor.buildCatalogJson(boards), xmlFiles, boards);
  }

  /** Merges modified drafts into existing boards and saves in memory. */
  static saveCatalog(existingBoards: FpgaBoard[],
    modifiedBoards: FpgaDraftBoard[]): FpgaCatalogSaveResult {
    const merged: Map<string, FpgaDraftBoard> =
      new Map<string, FpgaDraftBoard>();
    for (let i: number = 0; i < existingBoards.length; i++) {
      merged.set(existingBoards[i].id,
        FpgaBoardEditor.draftFromBoard(existingBoards[i]));
    }
    for (let i: number = 0; i < modifiedBoards.length; i++) {
      merged.set(modifiedBoards[i].id, modifiedBoards[i]);
    }
    const drafts: FpgaDraftBoard[] = [];
    merged.forEach((draft: FpgaDraftBoard): void => {
      drafts.push(draft);
    });
    return FpgaBoardEditor.saveDrafts(drafts);
  }

  /** Builds deterministic catalog JSON compatible with shared/board-catalog.json. */
  static buildCatalogJson(boards: FpgaBoard[]): string {
    const sorted: FpgaBoard[] = boards.slice();
    sorted.sort((a: FpgaBoard, b: FpgaBoard): number =>
      a.id < b.id ? -1 : (a.id > b.id ? 1 : 0));
    let totalComponents: number = 0;
    let totalPins: number = 0;
    for (let i: number = 0; i < sorted.length; i++) {
      totalComponents += sorted[i].components.length;
      totalPins += sorted[i].pins.length;
    }
    let json: string = '{\n';
    json += '  "format": "logisim-board-catalog",\n';
    json += '  "version": 1,\n';
    json += '  "stats": {\n';
    json += '    "boardCount": ' + sorted.length + ',\n';
    json += '    "totalIoComponents": ' + totalComponents + ',\n';
    json += '    "totalIoPins": ' + totalPins + '\n';
    json += '  },\n';
    json += '  "boards": [\n';
    for (let i: number = 0; i < sorted.length; i++) {
      const board: FpgaBoard = sorted[i];
      json += '    {\n';
      json += '      "id": ' + jsonString(board.id) + ',\n';
      json += '      "name": ' + jsonString(board.name) + ',\n';
      json += '      "description": ' +
        jsonString(FpgaBoardEditor.describe(board)) + ',\n';
      json += '      "descriptionSource": "derived-from-fpga-and-clock",\n';
      json += '      "sourcePath": ' + jsonString(
        'src/main/resources/resources/logisim/boards/' + board.id +
        '.xml') + ',\n';
      json += '      "sourceRoot": "logisim-evolution",\n';
      json += '      "rawfilePath": ' +
        jsonString('boards/' + board.id + '.xml') + ',\n';
      json += '      "fpga": {\n';
      json += '        "family": ' + jsonString(board.fpga.family) + ',\n';
      json += '        "part": ' + jsonString(board.fpga.part) + ',\n';
      json += '        "package": ' + jsonString(board.fpga.packageName) +
        ',\n';
      json += '        "speedGrade": ' + jsonString(board.fpga.speedGrade) +
        ',\n';
      json += '        "vendor": ' + jsonString(board.fpga.vendor) + ',\n';
      json += '        "flashName": ' + jsonString(board.fpga.flashName) +
        ',\n';
      json += '        "flashPosition": ' + board.fpga.flashPosition + ',\n';
      json += '        "jtagPosition": ' + board.fpga.jtagPosition + ',\n';
      json += '        "usbTmc": ' +
        (board.fpga.usbTmc ? 'true' : 'false') + '\n';
      json += '      },\n';
      json += '      "clock": {\n';
      json += '        "pin": ' + jsonString(board.clock.pin) + ',\n';
      json += '        "frequencyHz": ' + board.clock.frequencyHz + ',\n';
      json += '        "frequencyMHz": ' +
        FpgaBoardEditor.formatMHz(board.clock.frequencyHz) + ',\n';
      json += '        "ioStandard": ' +
        jsonString(board.clock.ioStandard) + ',\n';
      json += '        "pullBehavior": ' +
        jsonString(board.clock.pullBehavior) + '\n';
      json += '      },\n';
      json += '      "ioResources": {\n';
      json += '        "totalPins": ' + board.pins.length + ',\n';
      json += '        "uniquePins": ' + board.uniquePinCount() + ',\n';
      json += '        "componentCount": ' + board.components.length +
        ',\n';
      const counts: Map<string, number> = new Map<string, number>();
      for (let c: number = 0; c < board.components.length; c++) {
        const tag: string = board.components[c].xmlTag;
        counts.set(tag, (counts.get(tag) ?? 0) + 1);
      }
      const countKeys: string[] = [];
      counts.forEach((_value: number, key: string): void => {
        countKeys.push(key);
      });
      countKeys.sort();
      let countsJson: string = '';
      for (let k: number = 0; k < countKeys.length; k++) {
        if (k > 0) {
          countsJson += ', ';
        }
        countsJson += jsonString(countKeys[k]) + ': ' +
          (counts.get(countKeys[k]) ?? 0);
      }
      json += '        "componentTypeCounts": {' + countsJson + '},\n';
      let inputs: number = 0;
      let outputs: number = 0;
      let bidirs: number = 0;
      for (let p: number = 0; p < board.pins.length; p++) {
        if (board.pins[p].direction === 'input') {
          inputs++;
        } else if (board.pins[p].direction === 'output') {
          outputs++;
        } else if (board.pins[p].direction === 'bidir') {
          bidirs++;
        }
      }
      json += '        "pinDirectionTotals": {"bidir": ' + bidirs +
        ', "input": ' + inputs + ', "output": ' + outputs +
        ', "unknown": 0},\n';
      let standardsJson: string = '';
      for (let s: number = 0; s < board.ioStandards.length; s++) {
        if (s > 0) {
          standardsJson += ', ';
        }
        standardsJson += jsonString(board.ioStandards[s]);
      }
      json += '        "ioStandards": [' + standardsJson + '],\n';
      json += '        "unusedPinsPullBehavior": ' +
        jsonString(board.unusedPinsPullBehavior) + '\n';
      json += '      }\n';
      json += i + 1 < sorted.length ? '    },\n' : '    }\n';
    }
    json += '  ]\n';
    json += '}\n';
    return json;
  }

  private static describe(board: FpgaBoard): string {
    return board.name + ' - ' + board.fpga.family + ' ' + board.fpga.part +
      ', ' + board.fpga.packageName + ' package, speed grade ' +
      board.fpga.speedGrade + ', ' +
      FpgaBoardEditor.formatMHz(board.clock.frequencyHz) + ' MHz clock';
  }

  private static formatMHz(frequencyHz: number): string {
    if (frequencyHz % 1000000 === 0) {
      return String(frequencyHz / 1000000) + '.0';
    }
    return String(frequencyHz / 1000000);
  }
}

function escapeXml(value: string): string {
  let out: string = '';
  for (let i: number = 0; i < value.length; i++) {
    const ch: string = value.charAt(i);
    if (ch === '&') {
      out += '&amp;';
    } else if (ch === '<') {
      out += '&lt;';
    } else if (ch === '>') {
      out += '&gt;';
    } else if (ch === '"') {
      out += '&quot;';
    } else if (ch === '\'') {
      out += '&apos;';
    } else {
      out += ch;
    }
  }
  return out;
}

function attributeText(name: string, value: string): string {
  return ' ' + name + '="' + escapeXml(value) + '"';
}

function jsonString(value: string): string {
  let out: string = '"';
  for (let i: number = 0; i < value.length; i++) {
    const ch: string = value.charAt(i);
    const code: number = value.charCodeAt(i);
    if (ch === '"') {
      out += '\\"';
    } else if (ch === '\\') {
      out += '\\\\';
    } else if (ch === '\n') {
      out += '\\n';
    } else if (ch === '\r') {
      out += '\\r';
    } else if (ch === '\t') {
      out += '\\t';
    } else if (code < 0x20) {
      const hex: string = code.toString(16);
      out += '\\u' + '0000'.substring(hex.length) + hex;
    } else {
      out += ch;
    }
  }
  return out + '"';
}
