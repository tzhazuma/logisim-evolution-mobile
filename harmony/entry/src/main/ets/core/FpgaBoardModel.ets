/**
 * Logisim Mobile - Logisim-evolution FPGA board model.
 *
 * Reads the upstream board XML schema (BoardReaderClass.java /
 * FpgaIoInformationContainer.java / FpgaClass.java):
 *   <BOARD_NAME>
 *     <BoardInformation>
 *       <ClockInformation FPGApin Frequency IOStandard PullBehavior/>
 *       <FPGAInformation Vendor Part Family Package Speedgrade USBTMC
 *                        JTAGPos FlashName FlashPos/>
 *       <UnusedPins PullBehavior/>
 *     </BoardInformation>
 *     <IOComponents>
 *       <Button InputPinSet .../> <Led OutputPinSet .../> ...
 *     </IOComponents>
 *     <BoardPicture>...</BoardPicture>
 *   </BOARD_NAME>
 *
 * The legacy component schema (FPGAPinName / FPGAPin_N / NrOfPins) and the
 * compatibility sections PinsInformation, ButtonsInformation and
 * LEDsInformation are parsed as well. Elements unknown to upstream
 * IoComponentTypes.KNOWN_COMPONENT_SET are skipped with a warning; malformed
 * required fields raise FpgaBoardError with the source path and XML line.
 */

import { parseXml, XmlAttribute, XmlElement } from './CircXmlReader';

export type FpgaPinDirection = 'input' | 'output' | 'bidir';

export type FpgaComponentDirection =
  'input' | 'output' | 'bidir' | 'mixed' | 'unknown';

export class FpgaBoardError extends Error {
  readonly sourcePath: string;
  readonly line: number;

  constructor(message: string, sourcePath: string = '', line: number = 0) {
    super(message);
    this.name = 'FpgaBoardError';
    this.sourcePath = sourcePath;
    this.line = line;
  }
}

export const FPGA_IO_STANDARDS: string[] = [
  'Default', 'LVCMOS12', 'LVCMOS15', 'LVCMOS18', 'LVCMOS25', 'LVCMOS33', 'LVTTL'
];

export const FPGA_PULL_BEHAVIORS: string[] = ['Float', 'Pull Up', 'Pull Down'];

export const FPGA_ACTIVITY_LEVELS: string[] = ['Active low', 'Active high'];

export const FPGA_DRIVE_STRENGTHS: string[] = [
  'Default', '2 mA', '4 mA', '8 mA', '16 mA', '24 mA'
];

export const FPGA_IO_COMPONENT_TYPES: string[] = [
  'Led', 'Button', 'Pin', 'SevenSegment', 'SevenSegmentNoDp',
  'SevenSegmentScanning', 'DIPSwitch', 'RgbLed', 'LedArray', 'PortIo',
  'LocalBus'
];

export class FpgaDeviceInfo {
  readonly vendor: string;
  readonly part: string;
  readonly family: string;
  readonly packageName: string;
  readonly speedGrade: string;
  readonly usbTmc: boolean;
  readonly jtagPosition: number;
  readonly flashName: string;
  readonly flashPosition: number;
  readonly rawAttributes: Record<string, string>;

  constructor(vendor: string, part: string, family: string, packageName: string,
    speedGrade: string, usbTmc: boolean, jtagPosition: number, flashName: string,
    flashPosition: number, rawAttributes: Record<string, string>) {
    this.vendor = vendor;
    this.part = part;
    this.family = family;
    this.packageName = packageName;
    this.speedGrade = speedGrade;
    this.usbTmc = usbTmc;
    this.jtagPosition = jtagPosition;
    this.flashName = flashName;
    this.flashPosition = flashPosition;
    this.rawAttributes = rawAttributes;
  }
}

export class FpgaClockInfo {
  readonly pin: string;
  readonly frequencyHz: number;
  readonly frequencyMHz: number;
  readonly ioStandard: string;
  readonly pullBehavior: string;
  readonly rawAttributes: Record<string, string>;

  constructor(pin: string, frequencyHz: number, ioStandard: string,
    pullBehavior: string, rawAttributes: Record<string, string>) {
    this.pin = pin;
    this.frequencyHz = frequencyHz;
    this.frequencyMHz = frequencyHz / 1000000;
    this.ioStandard = ioStandard;
    this.pullBehavior = pullBehavior;
    this.rawAttributes = rawAttributes;
  }
}

export class FpgaBoardPin {
  readonly index: number;
  readonly name: string;
  readonly direction: FpgaPinDirection;
  readonly componentIndex: number;
  readonly componentType: string;
  readonly componentLabel: string;
  readonly explicitIoStandard: string | null;
  readonly ioStandard: string;
  readonly pullBehavior: string;
  readonly activityLevel: string;
  readonly driveStrength: string;

  constructor(index: number, name: string, direction: FpgaPinDirection,
    componentIndex: number, componentType: string, componentLabel: string,
    explicitIoStandard: string | null, ioStandard: string, pullBehavior: string,
    activityLevel: string, driveStrength: string) {
    this.index = index;
    this.name = name;
    this.direction = direction;
    this.componentIndex = componentIndex;
    this.componentType = componentType;
    this.componentLabel = componentLabel;
    this.explicitIoStandard = explicitIoStandard;
    this.ioStandard = ioStandard;
    this.pullBehavior = pullBehavior;
    this.activityLevel = activityLevel;
    this.driveStrength = driveStrength;
  }
}

export class FpgaIoComponent {
  readonly index: number;
  /** Raw XML element tag, e.g. LED, Led, PortIo, PortIO. */
  readonly xmlTag: string;
  /** Canonical upstream IoComponentTypes name, e.g. Led, PortIo. */
  readonly type: string;
  readonly direction: FpgaComponentDirection;
  readonly label: string;
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
  readonly rows: number;
  readonly columns: number;
  readonly arrayMode: string;
  readonly rotation: number;
  readonly explicitIoStandard: string | null;
  readonly ioStandard: string;
  readonly pullBehavior: string;
  readonly activityLevel: string;
  readonly driveStrength: string;
  readonly attributes: Record<string, string>;
  readonly pins: FpgaBoardPin[];
  readonly inputPinNames: string[];
  readonly outputPinNames: string[];
  readonly bidirPinNames: string[];

  constructor(index: number, xmlTag: string, type: string,
    direction: FpgaComponentDirection, label: string, x: number, y: number,
    width: number, height: number, rows: number, columns: number,
    arrayMode: string, rotation: number, explicitIoStandard: string | null,
    ioStandard: string, pullBehavior: string, activityLevel: string,
    driveStrength: string, attributes: Record<string, string>,
    pins: FpgaBoardPin[], inputPinNames: string[], outputPinNames: string[],
    bidirPinNames: string[]) {
    this.index = index;
    this.xmlTag = xmlTag;
    this.type = type;
    this.direction = direction;
    this.label = label;
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
    this.rows = rows;
    this.columns = columns;
    this.arrayMode = arrayMode;
    this.rotation = rotation;
    this.explicitIoStandard = explicitIoStandard;
    this.ioStandard = ioStandard;
    this.pullBehavior = pullBehavior;
    this.activityLevel = activityLevel;
    this.driveStrength = driveStrength;
    this.attributes = attributes;
    this.pins = pins;
    this.inputPinNames = inputPinNames;
    this.outputPinNames = outputPinNames;
    this.bidirPinNames = bidirPinNames;
  }

  pinCount(): number {
    return this.pins.length;
  }
}

/**
 * A logical connector group derived strictly from explicit board component
 * labels (PMODn, VGA_*, Arduino_*, GPIO*). It is not an electrical capability
 * claim; boards without such labels have no derived connectors.
 */
export class FpgaBoardConnector {
  readonly name: string;
  readonly derivedFrom: string;
  readonly labels: string[];
  readonly componentIndices: number[];
  readonly pinNames: string[];

  constructor(name: string, derivedFrom: string, labels: string[],
    componentIndices: number[], pinNames: string[]) {
    this.name = name;
    this.derivedFrom = derivedFrom;
    this.labels = labels;
    this.componentIndices = componentIndices;
    this.pinNames = pinNames;
  }
}

export class FpgaBoardWarning {
  readonly sourcePath: string;
  readonly line: number;
  readonly message: string;

  constructor(sourcePath: string, line: number, message: string) {
    this.sourcePath = sourcePath;
    this.line = line;
    this.message = message;
  }
}

export class FpgaBoard {
  readonly id: string;
  readonly name: string;
  readonly sourcePath: string;
  readonly fpga: FpgaDeviceInfo;
  readonly clock: FpgaClockInfo;
  readonly unusedPinsPullBehavior: string;
  readonly components: FpgaIoComponent[];
  readonly pins: FpgaBoardPin[];
  readonly connectors: FpgaBoardConnector[];
  readonly ioStandards: string[];
  readonly warnings: FpgaBoardWarning[];
  readonly duplicatePinNames: string[];
  readonly rawRootAttributes: Record<string, string>;

  constructor(id: string, name: string, sourcePath: string, fpga: FpgaDeviceInfo,
    clock: FpgaClockInfo, unusedPinsPullBehavior: string,
    components: FpgaIoComponent[], connectors: FpgaBoardConnector[],
    warnings: FpgaBoardWarning[], rawRootAttributes: Record<string, string>) {
    this.id = id;
    this.name = name;
    this.sourcePath = sourcePath;
    this.fpga = fpga;
    this.clock = clock;
    this.unusedPinsPullBehavior = unusedPinsPullBehavior;
    this.components = components;
    this.connectors = connectors;
    this.warnings = warnings;
    this.rawRootAttributes = rawRootAttributes;

    const pins: FpgaBoardPin[] = [];
    const standards: string[] = [];
    for (let i: number = 0; i < components.length; i++) {
      const component: FpgaIoComponent = components[i];
      for (let j: number = 0; j < component.pins.length; j++) {
        pins.push(component.pins[j]);
      }
      if (component.explicitIoStandard !== null &&
        standards.indexOf(component.explicitIoStandard) < 0) {
        standards.push(component.explicitIoStandard);
      }
    }
    standards.sort();
    this.pins = pins;
    this.ioStandards = standards;

    const counts: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < pins.length; i++) {
      const key: string = pins[i].name.toUpperCase();
      counts.set(key, (counts.get(key) ?? 0) + 1);
    }
    const duplicates: string[] = [];
    counts.forEach((count: number, key: string) => {
      if (count > 1) {
        duplicates.push(key);
      }
    });
    duplicates.sort();
    this.duplicatePinNames = duplicates;
  }

  /** Finds the first board IO pin with the given name (case-insensitive). */
  findPin(name: string): FpgaBoardPin | null {
    const wanted: string = name.trim().toUpperCase();
    if (wanted.length === 0) {
      return null;
    }
    for (let i: number = 0; i < this.pins.length; i++) {
      if (this.pins[i].name.toUpperCase() === wanted) {
        return this.pins[i];
      }
    }
    return null;
  }

  /** All board IO pins matching a name (case-insensitive), in XML order. */
  findPins(name: string): FpgaBoardPin[] {
    const wanted: string = name.trim().toUpperCase();
    const out: FpgaBoardPin[] = [];
    if (wanted.length === 0) {
      return out;
    }
    for (let i: number = 0; i < this.pins.length; i++) {
      if (this.pins[i].name.toUpperCase() === wanted) {
        out.push(this.pins[i]);
      }
    }
    return out;
  }

  hasClockPin(name: string): boolean {
    return this.clock.pin.toUpperCase() === name.trim().toUpperCase();
  }

  componentTypeCounts(): Record<string, number> {
    const out: Record<string, number> = {};
    for (let i: number = 0; i < this.components.length; i++) {
      const tag: string = this.components[i].xmlTag;
      out[tag] = (out[tag] ?? 0) + 1;
    }
    return out;
  }

  /**
   * Catalog-compatible direction totals: each component's pin count is
   * attributed to the component direction (a mixed LocalBus counts as bidir).
   */
  pinDirectionTotals(): Record<string, number> {
    const totals: Record<string, number> = {};
    totals['input'] = 0;
    totals['output'] = 0;
    totals['bidir'] = 0;
    totals['unknown'] = 0;
    for (let i: number = 0; i < this.components.length; i++) {
      const component: FpgaIoComponent = this.components[i];
      const direction: string = component.direction;
      totals[direction] = (totals[direction] ?? 0) + component.pins.length;
    }
    return totals;
  }

  /** Totals of individual pin sides (InputPinSet/OutputPinSet/BiDirPinSet). */
  pinSideDirectionTotals(): Record<string, number> {
    const totals: Record<string, number> = {};
    totals['input'] = 0;
    totals['output'] = 0;
    totals['bidir'] = 0;
    totals['unknown'] = 0;
    for (let i: number = 0; i < this.pins.length; i++) {
      const direction: string = this.pins[i].direction;
      totals[direction] = (totals[direction] ?? 0) + 1;
    }
    return totals;
  }

  uniquePinCount(): number {
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < this.pins.length; i++) {
      seen.add(this.pins[i].name.toUpperCase());
    }
    return seen.size;
  }
}

function copyAttributes(element: XmlElement): Record<string, string> {
  const out: Record<string, string> = {};
  for (let i: number = 0; i < element.attributeList.length; i++) {
    const attr: XmlAttribute = element.attributeList[i];
    out[attr.name] = attr.value;
  }
  return out;
}

function fail(message: string, sourcePath: string, element: XmlElement | null): never {
  const line: number = element === null ? 0 : element.line;
  const where: string = sourcePath.length > 0 ? sourcePath : '<board xml>';
  const at: string = line > 0 ? ' (line ' + line + ')' : '';
  throw new FpgaBoardError(message + ' in ' + where + at, sourcePath, line);
}

function requiredAttribute(element: XmlElement, name: string,
  context: string, sourcePath: string): string {
  const value: string | undefined = element.attribute(name);
  if (value === undefined) {
    fail(context + ' is missing required attribute "' + name + '"', sourcePath, element);
  }
  return value;
}

function parseIntegerText(text: string, what: string,
  element: XmlElement, sourcePath: string): number {
  const trimmed: string = text.trim();
  if (!/^-?[0-9]+$/.test(trimmed)) {
    fail(what + ' must be an integer, got "' + text + '"', sourcePath, element);
  }
  const value: number = Number.parseInt(trimmed, 10);
  if (!Number.isSafeInteger(value)) {
    fail(what + ' is outside the safe integer range: "' + text + '"',
      sourcePath, element);
  }
  return value;
}

function canonicalComponentType(tag: string): string | null {
  for (let i: number = 0; i < FPGA_IO_COMPONENT_TYPES.length; i++) {
    if (FPGA_IO_COMPONENT_TYPES[i].toLowerCase() === tag.toLowerCase()) {
      return FPGA_IO_COMPONENT_TYPES[i];
    }
  }
  return null;
}

function legacyInputRequirement(canonical: string): number {
  if (canonical === 'Button') {
    return 1;
  }
  if (canonical === 'DIPSwitch') {
    return 8;
  }
  if (canonical === 'LocalBus') {
    return 13;
  }
  return 0;
}

function legacyOutputRequirement(canonical: string): number {
  if (canonical === 'Led') {
    return 1;
  }
  if (canonical === 'SevenSegment') {
    return 8;
  }
  if (canonical === 'SevenSegmentNoDp') {
    return 7;
  }
  if (canonical === 'RgbLed') {
    return 3;
  }
  if (canonical === 'LocalBus') {
    return 2;
  }
  if (canonical === 'LedArray') {
    return 16;
  }
  if (canonical === 'SevenSegmentScanning') {
    return 9;
  }
  return 0;
}

function parsePinList(value: string, context: string, element: XmlElement,
  sourcePath: string): string[] {
  const out: string[] = [];
  const parts: string[] = value.split(',');
  for (let i: number = 0; i < parts.length; i++) {
    const pin: string = parts[i].trim();
    if (pin.length === 0) {
      fail(context + ' contains an empty pin name in "' + value + '"',
        sourcePath, element);
    }
    out.push(pin);
  }
  return out;
}

function parseRect(attributes: Record<string, string>, context: string,
  element: XmlElement, sourcePath: string): number[] {
  const rect: string | undefined = attributes['Rect_x_y_w_h'];
  if (rect !== undefined) {
    const parts: string[] = rect.split(',');
    if (parts.length !== 4) {
      fail(context + ' Rect_x_y_w_h must have four comma-separated integers',
        sourcePath, element);
    }
    const out: number[] = [];
    for (let i: number = 0; i < 4; i++) {
      out.push(parseIntegerText(parts[i].trim(), context + ' rect field ' + i,
        element, sourcePath));
    }
    return out;
  }
  const lx: string | undefined = attributes['LocationX'];
  const ly: string | undefined = attributes['LocationY'];
  const w: string | undefined = attributes['Width'];
  const h: string | undefined = attributes['Height'];
  if (lx === undefined || ly === undefined || w === undefined || h === undefined) {
    fail(context + ' is missing Rect_x_y_w_h (or LocationX/LocationY/Width/Height)',
      sourcePath, element);
  }
  return [
    parseIntegerText(lx, context + ' LocationX', element, sourcePath),
    parseIntegerText(ly, context + ' LocationY', element, sourcePath),
    parseIntegerText(w, context + ' Width', element, sourcePath),
    parseIntegerText(h, context + ' Height', element, sourcePath)
  ];
}

function resolveComponentDirection(hasInput: boolean, hasOutput: boolean,
  hasBidir: boolean, pinCount: number): FpgaComponentDirection {
  if (pinCount === 0) {
    return 'unknown';
  }
  // Matches the catalog: any BiDirPinSet makes the component bidir, including
  // LocalBus which also has InputPinSet/OutputPinSet pins.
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

function connectorNameForLabel(label: string): string | null {
  const trimmed: string = label.trim();
  if (trimmed.length === 0) {
    return null;
  }
  if (/^PMOD[0-9]+/i.test(trimmed)) {
    const match: RegExpMatchArray | null = trimmed.match(/^PMOD[0-9]+/i);
    return match === null ? null : match[0].toUpperCase();
  }
  if (/^Arduino(_|\b)/i.test(trimmed)) {
    return 'Arduino';
  }
  if (/^VGA(_|\b)/i.test(trimmed)) {
    return 'VGA';
  }
  if (/^GPIO[0-9]*/i.test(trimmed)) {
    return 'GPIO';
  }
  return null;
}

function deriveConnectors(components: FpgaIoComponent[]): FpgaBoardConnector[] {
  const order: string[] = [];
  const labelsByName: Map<string, string[]> = new Map<string, string[]>();
  const indicesByName: Map<string, number[]> = new Map<string, number[]>();
  const pinsByName: Map<string, string[]> = new Map<string, string[]>();
  for (let i: number = 0; i < components.length; i++) {
    const component: FpgaIoComponent = components[i];
    const name: string | null = connectorNameForLabel(component.label);
    if (name === null) {
      continue;
    }
    if (!labelsByName.has(name)) {
      order.push(name);
      labelsByName.set(name, []);
      indicesByName.set(name, []);
      pinsByName.set(name, []);
    }
    const labels: string[] = labelsByName.get(name) as string[];
    if (labels.indexOf(component.label) < 0) {
      labels.push(component.label);
    }
    const indices: number[] = indicesByName.get(name) as number[];
    indices.push(component.index);
    const pins: string[] = pinsByName.get(name) as string[];
    for (let p: number = 0; p < component.pins.length; p++) {
      pins.push(component.pins[p].name);
    }
  }
  const out: FpgaBoardConnector[] = [];
  for (let i: number = 0; i < order.length; i++) {
    const name: string = order[i];
    out.push(new FpgaBoardConnector(
      name,
      'component-label-prefix',
      labelsByName.get(name) as string[],
      indicesByName.get(name) as number[],
      pinsByName.get(name) as string[]
    ));
  }
  return out;
}

/**
 * Parses one upstream board XML document.
 *
 * @param xmlText board XML text
 * @param sourcePath optional path used in errors and stored on the board
 * @param id optional board identifier (defaults to the file stem of sourcePath)
 */
export function parseFpgaBoardXml(xmlText: string, sourcePath: string = '',
  id: string = ''): FpgaBoard {
  let root: XmlElement;
  try {
    root = parseXml(xmlText);
  } catch (err) {
    const message: string = err instanceof Error ? err.message : String(err);
    throw new FpgaBoardError('malformed board XML: ' + message, sourcePath, 0);
  }
  if (root.name === 'project') {
    fail('board XML root cannot be <project>', sourcePath, root);
  }

  const warnings: FpgaBoardWarning[] = [];
  const boardElements: XmlElement[] = root.childrenNamed('BoardInformation');
  if (boardElements.length !== 1) {
    fail('board XML must contain exactly one <BoardInformation>, found ' +
      boardElements.length, sourcePath, root);
  }
  const boardInfo: XmlElement = boardElements[0];

  const clockElements: XmlElement[] = boardInfo.childrenNamed('ClockInformation');
  if (clockElements.length !== 1) {
    fail('board XML must contain exactly one <ClockInformation>, found ' +
      clockElements.length, sourcePath, boardInfo);
  }
  const clockEl: XmlElement = clockElements[0];
  const clockPin: string = requiredAttribute(clockEl, 'FPGApin',
    '<ClockInformation>', sourcePath);
  const frequencyText: string = requiredAttribute(clockEl, 'Frequency',
    '<ClockInformation>', sourcePath);
  const frequencyHz: number = parseIntegerText(frequencyText,
    '<ClockInformation> Frequency', clockEl, sourcePath);
  if (frequencyHz < 0) {
    fail('<ClockInformation> Frequency must be non-negative', sourcePath, clockEl);
  }
  const clockStandard: string = requiredAttribute(clockEl, 'IOStandard',
    '<ClockInformation>', sourcePath);
  const clockPull: string = requiredAttribute(clockEl, 'PullBehavior',
    '<ClockInformation>', sourcePath);
  if (clockPin.trim().length === 0) {
    fail('<ClockInformation> FPGApin must not be empty', sourcePath, clockEl);
  }
  if (FPGA_IO_STANDARDS.indexOf(clockStandard) < 0) {
    fail('<ClockInformation> IOStandard "' + clockStandard +
      '" is not an upstream IoStandards value', sourcePath, clockEl);
  }
  if (FPGA_PULL_BEHAVIORS.indexOf(clockPull) < 0) {
    fail('<ClockInformation> PullBehavior "' + clockPull +
      '" is not an upstream PullBehaviors value', sourcePath, clockEl);
  }
  const clock: FpgaClockInfo = new FpgaClockInfo(clockPin, frequencyHz,
    clockStandard, clockPull, copyAttributes(clockEl));

  const fpgaElements: XmlElement[] = boardInfo.childrenNamed('FPGAInformation');
  if (fpgaElements.length !== 1) {
    fail('board XML must contain exactly one <FPGAInformation>, found ' +
      fpgaElements.length, sourcePath, boardInfo);
  }
  const fpgaEl: XmlElement = fpgaElements[0];
  const vendor: string = requiredAttribute(fpgaEl, 'Vendor',
    '<FPGAInformation>', sourcePath);
  const part: string = requiredAttribute(fpgaEl, 'Part',
    '<FPGAInformation>', sourcePath);
  const family: string = requiredAttribute(fpgaEl, 'Family',
    '<FPGAInformation>', sourcePath);
  const packageName: string = requiredAttribute(fpgaEl, 'Package',
    '<FPGAInformation>', sourcePath);
  const speedGrade: string = requiredAttribute(fpgaEl, 'Speedgrade',
    '<FPGAInformation>', sourcePath);
  const usbTmcText: string | undefined = fpgaEl.attribute('USBTMC');
  const usbTmc: boolean = usbTmcText === undefined ? false : usbTmcText === 'true';
  if (usbTmcText !== undefined && usbTmcText !== 'true' && usbTmcText !== 'false') {
    fail('<FPGAInformation> USBTMC must be "true" or "false"', sourcePath, fpgaEl);
  }
  const jtagText: string | undefined = fpgaEl.attribute('JTAGPos');
  const jtagPosition: number = jtagText === undefined ? 1 :
    parseIntegerText(jtagText, '<FPGAInformation> JTAGPos', fpgaEl, sourcePath);
  const flashName: string | undefined = fpgaEl.attribute('FlashName');
  const flashPosText: string | undefined = fpgaEl.attribute('FlashPos');
  const flashPosition: number = flashPosText === undefined ? 2 :
    parseIntegerText(flashPosText, '<FPGAInformation> FlashPos', fpgaEl, sourcePath);
  if (vendor.trim().length === 0 || part.trim().length === 0 ||
    family.trim().length === 0 || packageName.trim().length === 0 ||
    speedGrade.trim().length === 0) {
    fail('<FPGAInformation> Vendor/Part/Family/Package/Speedgrade must not be empty',
      sourcePath, fpgaEl);
  }
  const fpga: FpgaDeviceInfo = new FpgaDeviceInfo(vendor, part, family,
    packageName, speedGrade, usbTmc, jtagPosition,
    flashName === undefined ? '' : flashName, flashPosition, copyAttributes(fpgaEl));

  const unusedElements: XmlElement[] = boardInfo.childrenNamed('UnusedPins');
  if (unusedElements.length !== 1) {
    fail('board XML must contain exactly one <UnusedPins>, found ' +
      unusedElements.length, sourcePath, boardInfo);
  }
  const unusedEl: XmlElement = unusedElements[0];
  const unusedPull: string = requiredAttribute(unusedEl, 'PullBehavior',
    '<UnusedPins>', sourcePath);
  if (FPGA_PULL_BEHAVIORS.indexOf(unusedPull) < 0) {
    fail('<UnusedPins> PullBehavior "' + unusedPull +
      '" is not an upstream PullBehaviors value', sourcePath, unusedEl);
  }

  const rawComponents: XmlElement[] = [];
  const sections: string[] = [
    'PinsInformation', 'ButtonsInformation', 'LEDsInformation', 'IOComponents'
  ];
  for (let s: number = 0; s < sections.length; s++) {
    const sectionElements: XmlElement[] = root.childrenNamed(sections[s]);
    for (let i: number = 0; i < sectionElements.length; i++) {
      const section: XmlElement = sectionElements[i];
      for (let c: number = 0; c < section.children.length; c++) {
        rawComponents.push(section.children[c]);
      }
    }
  }

  const components: FpgaIoComponent[] = [];
  for (let i: number = 0; i < rawComponents.length; i++) {
    const el: XmlElement = rawComponents[i];
    const canonical: string | null = canonicalComponentType(el.name);
    if (canonical === null) {
      warnings.push(new FpgaBoardWarning(sourcePath, el.line,
        'skipped unknown component element <' + el.name + '>'));
      continue;
    }
    const context: string = '<' + el.name + '> component #' + i;
    const attributes: Record<string, string> = copyAttributes(el);
    const rect: number[] = parseRect(attributes, context, el, sourcePath);
    const x: number = rect[0];
    const y: number = rect[1];
    const width: number = rect[2];
    const height: number = rect[3];
    if (x < 0 || y < 0 || width < 1 || height < 1) {
      fail(context + ' has an invalid rectangle (x,y must be >= 0 and w,h >= 1)',
        sourcePath, el);
    }

    const inputNames: string[] = [];
    const outputNames: string[] = [];
    const bidirNames: string[] = [];
    const inputAttr: string | undefined = attributes['InputPinSet'];
    const outputAttr: string | undefined = attributes['OutputPinSet'];
    const bidirAttr: string | undefined = attributes['BiDirPinSet'];
    if (inputAttr !== undefined) {
      const parsed: string[] = parsePinList(inputAttr, context + ' InputPinSet',
        el, sourcePath);
      for (let p: number = 0; p < parsed.length; p++) {
        inputNames.push(parsed[p]);
      }
    }
    if (outputAttr !== undefined) {
      const parsed: string[] = parsePinList(outputAttr, context + ' OutputPinSet',
        el, sourcePath);
      for (let p: number = 0; p < parsed.length; p++) {
        outputNames.push(parsed[p]);
      }
    }
    if (bidirAttr !== undefined) {
      const parsed: string[] = parsePinList(bidirAttr, context + ' BiDirPinSet',
        el, sourcePath);
      for (let p: number = 0; p < parsed.length; p++) {
        bidirNames.push(parsed[p]);
      }
    }

    const legacyPins: Map<number, string> = new Map<number, string>();
    const singlePin: string | undefined = attributes['FPGAPinName'];
    if (singlePin !== undefined) {
      legacyPins.set(0, singlePin.trim());
    }
    let legacyNrOfPins: number | null = null;
    const nrAttr: string | undefined = attributes['NrOfPins'];
    if (nrAttr !== undefined) {
      legacyNrOfPins = parseIntegerText(nrAttr, context + ' NrOfPins', el, sourcePath);
      if (legacyNrOfPins < 0) {
        fail(context + ' NrOfPins must be non-negative', sourcePath, el);
      }
    }
    const prefix: string = 'FPGAPin_';
    for (let a: number = 0; a < el.attributeList.length; a++) {
      const attr: XmlAttribute = el.attributeList[a];
      if (!attr.name.startsWith(prefix)) {
        continue;
      }
      const suffix: string = attr.name.substring(prefix.length);
      const index: number = parseIntegerText(suffix, context + ' ' + attr.name,
        el, sourcePath);
      if (index < 0) {
        fail(context + ' ' + attr.name + ' has a negative pin index',
          sourcePath, el);
      }
      legacyPins.set(index, attr.value.trim());
    }

    const declaredCount: number = inputNames.length + outputNames.length +
      bidirNames.length;
    const usesPinSets: boolean = declaredCount > 0;
    const usesLegacy: boolean = legacyPins.size > 0 || legacyNrOfPins !== null;
    if (!usesPinSets && !usesLegacy) {
      // Valid upstream case (e.g. MAX_V_CONSOLE RGBLED without pin set):
      // kept as a zero-pin component.
    } else if (usesPinSets && usesLegacy) {
      fail(context + ' mixes pin-set attributes with legacy pin attributes',
        sourcePath, el);
    } else if (usesLegacy) {
      const total: number = legacyNrOfPins === null ? legacyPins.size : legacyNrOfPins;
      if (total <= 0) {
        fail(context + ' legacy pin schema declares ' + total + ' pins',
          sourcePath, el);
      }
      for (let p: number = 0; p < total; p++) {
        const pin: string | undefined = legacyPins.get(p);
        if (pin === undefined || pin.length === 0) {
          fail(context + ' is missing legacy pin index ' + p + ' (of ' +
            total + ')', sourcePath, el);
        }
      }
      const inputRequirement: number = legacyInputRequirement(canonical);
      const outputRequirement: number = legacyOutputRequirement(canonical);
      for (let p: number = 0; p < total; p++) {
        const pin: string = legacyPins.get(p) as string;
        if (p < inputRequirement) {
          inputNames.push(pin);
        } else if (p < inputRequirement + outputRequirement) {
          outputNames.push(pin);
        } else {
          bidirNames.push(pin);
        }
      }
    }

    const explicitStandard: string | undefined =
      attributes['FPGAPinIOStandard'];
    if (explicitStandard !== undefined &&
      FPGA_IO_STANDARDS.indexOf(explicitStandard) < 0) {
      fail(context + ' FPGAPinIOStandard "' + explicitStandard +
        '" is not an upstream IoStandards value', sourcePath, el);
    }
    const pull: string | undefined = attributes['FPGAPinPullBehavior'];
    if (pull !== undefined && FPGA_PULL_BEHAVIORS.indexOf(pull) < 0) {
      fail(context + ' FPGAPinPullBehavior "' + pull +
        '" is not an upstream PullBehaviors value', sourcePath, el);
    }
    const activity: string | undefined = attributes['ActivityLevel'];
    if (activity !== undefined && FPGA_ACTIVITY_LEVELS.indexOf(activity) < 0) {
      fail(context + ' ActivityLevel "' + activity +
        '" is not an upstream PinActivity value', sourcePath, el);
    }
    const drive: string | undefined = attributes['FPGAPinDriveStrength'];
    if (drive !== undefined && FPGA_DRIVE_STRENGTHS.indexOf(drive) < 0) {
      fail(context + ' FPGAPinDriveStrength "' + drive +
        '" is not an upstream DriveStrength value', sourcePath, el);
    }

    let rows: number = 4;
    let columns: number = 4;
    let arrayMode: string = '';
    const ledArrayInfo: string | undefined = attributes['LedArrayInfo'];
    const scanInfo: string | undefined = attributes['ScanningSevenSegInfo'];
    if (ledArrayInfo !== undefined) {
      const parts: string[] = ledArrayInfo.split(',');
      if (parts.length !== 3) {
        fail(context + ' LedArrayInfo must be rows,columns,driving',
          sourcePath, el);
      }
      rows = parseIntegerText(parts[0].trim(), context + ' LedArrayInfo rows',
        el, sourcePath);
      columns = parseIntegerText(parts[1].trim(),
        context + ' LedArrayInfo columns', el, sourcePath);
      arrayMode = parts[2].trim();
    }
    if (scanInfo !== undefined) {
      const parts: string[] = scanInfo.split(',');
      if (parts.length !== 3) {
        fail(context + ' ScanningSevenSegInfo must be rows,columns,driving',
          sourcePath, el);
      }
      rows = parseIntegerText(parts[0].trim(),
        context + ' ScanningSevenSegInfo rows', el, sourcePath);
      columns = parseIntegerText(parts[1].trim(),
        context + ' ScanningSevenSegInfo columns', el, sourcePath);
      arrayMode = parts[2].trim();
    }

    const rotationText: string | undefined = attributes['rotation'];
    let rotation: number = 0;
    if (rotationText !== undefined) {
      rotation = parseIntegerText(rotationText, context + ' rotation',
        el, sourcePath);
      if (rotation !== 0 && rotation !== 90 && rotation !== -90 &&
        rotation !== 180) {
        fail(context + ' rotation ' + rotation +
          ' is not one of 0, 90, -90, 180', sourcePath, el);
      }
    }

    const label: string = attributes['Label'] === undefined ? '' : attributes['Label'];
    const effectiveStandard: string = explicitStandard === undefined ?
      'Default' : explicitStandard;
    const effectivePull: string = pull === undefined ? 'Default' : pull;
    let effectiveActivity: string = activity === undefined ? '' : activity;
    if (activity === undefined && canonical === 'Pin') {
      effectiveActivity = 'Active high';
    }
    const effectiveDrive: string = drive === undefined ? 'Default' : drive;

    const componentIndex: number = components.length;
    const pins: FpgaBoardPin[] = [];
    let pinIndex: number = 0;
    for (let p: number = 0; p < inputNames.length; p++) {
      pins.push(new FpgaBoardPin(pinIndex++, inputNames[p], 'input',
        componentIndex, canonical, label,
        explicitStandard === undefined ? null : explicitStandard,
        effectiveStandard, effectivePull, effectiveActivity, effectiveDrive));
    }
    for (let p: number = 0; p < outputNames.length; p++) {
      pins.push(new FpgaBoardPin(pinIndex++, outputNames[p], 'output',
        componentIndex, canonical, label,
        explicitStandard === undefined ? null : explicitStandard,
        effectiveStandard, effectivePull, effectiveActivity, effectiveDrive));
    }
    for (let p: number = 0; p < bidirNames.length; p++) {
      pins.push(new FpgaBoardPin(pinIndex++, bidirNames[p], 'bidir',
        componentIndex, canonical, label,
        explicitStandard === undefined ? null : explicitStandard,
        effectiveStandard, effectivePull, effectiveActivity, effectiveDrive));
    }
    const direction: FpgaComponentDirection = resolveComponentDirection(
      inputNames.length > 0, outputNames.length > 0, bidirNames.length > 0,
      pins.length);
    if (pins.length === 0) {
      if (canonical === 'Pin') {
        // TERASIC_DE10_LITE has two pinless <Pin> elements (VGA_HS/VGA_VS).
        // They carry no FPGA pin resource and are excluded by the upstream
        // catalog counts, so skip them with a warning.
        warnings.push(new FpgaBoardWarning(sourcePath, el.line,
          context + ' skipped: pinless Pin declares no pins'));
        continue;
      }
      warnings.push(new FpgaBoardWarning(sourcePath, el.line,
        context + ' declares no pins'));
    }
    components.push(new FpgaIoComponent(
      componentIndex, el.name, canonical, direction, label, x, y, width, height,
      rows, columns, arrayMode, rotation,
      explicitStandard === undefined ? null : explicitStandard,
      effectiveStandard, effectivePull, effectiveActivity, effectiveDrive,
      attributes, pins, inputNames, outputNames, bidirNames
    ));
  }

  let resolvedId: string = id;
  if (resolvedId.length === 0 && sourcePath.length > 0) {
    const normalized: string = sourcePath.replace(/\\/g, '/');
    const slash: number = normalized.lastIndexOf('/');
    const file: string = slash >= 0 ? normalized.substring(slash + 1) : normalized;
    resolvedId = file.endsWith('.xml') ? file.substring(0, file.length - 4) : file;
  }
  if (resolvedId.length === 0) {
    resolvedId = root.name;
  }

  const connectors: FpgaBoardConnector[] = deriveConnectors(components);
  return new FpgaBoard(resolvedId, root.name, sourcePath, fpga, clock,
    unusedPull, components, connectors, warnings, copyAttributes(root));
}
