/**
 * Logisim Mobile - safe lightweight XML parser and Logisim Evolution .circ
 * reader.
 *
 * ArkTS ships no XML library, so this file contains a small parser that only
 * understands what a .circ project needs: the XML declaration, processing
 * instructions, comments, CDATA, paired and self-closing elements, quoted
 * attributes and the five predefined/character entities. DTDs, ENTITY
 * declarations and external entities are rejected outright, so malformed or
 * hostile input fails with an explicit Error instead of touching the network
 * or expanding entities.
 *
 * The reader keeps every circuit, every component (unknown library component
 * names included), every attribute in a name -> value record, component center
 * coordinates and every wire segment.
 */

import { CircProject, isOrthogonalWire, pointKey } from './CircProject';
import type {
  CircCircuit,
  CircComponent,
  CircExtraAttribute,
  CircLibrary,
  CircPoint,
  CircPreservedElement,
  CircWire
} from './CircProject';

const MAX_ELEMENT_DEPTH: number = 256;
const MAX_ELEMENT_COUNT: number = 500000;
const POINT_PATTERN: RegExp = /^\(\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*\)$/;

interface TextPosition {
  line: number;
  column: number;
}

/** One parsed XML attribute in source order. */
export interface XmlAttribute {
  name: string;
  value: string;
}

/** A parsed XML element; text holds the decoded direct text content. */
export class XmlElement {
  readonly name: string;
  readonly attributes: Record<string, string>;
  readonly attributeList: XmlAttribute[];
  readonly children: XmlElement[];
  readonly line: number;
  readonly column: number;
  text: string;
  raw: string;

  constructor(name: string, attributes: Record<string, string>, line: number, column: number,
    attributeList: XmlAttribute[] = []) {
    this.name = name;
    this.attributes = attributes;
    this.attributeList = attributeList;
    this.children = [];
    this.line = line;
    this.column = column;
    this.text = '';
    this.raw = '';
  }

  attribute(name: string): string | undefined {
    const value: string | undefined = this.attributes[name];
    return value;
  }

  hasAttribute(name: string): boolean {
    return this.attributes[name] !== undefined;
  }

  child(name: string): XmlElement | undefined {
    for (let i: number = 0; i < this.children.length; i++) {
      if (this.children[i].name === name) {
        return this.children[i];
      }
    }
    return undefined;
  }

  childrenNamed(name: string): XmlElement[] {
    const out: XmlElement[] = [];
    for (let i: number = 0; i < this.children.length; i++) {
      if (this.children[i].name === name) {
        out.push(this.children[i]);
      }
    }
    return out;
  }
}

/** Parses one complete XML document and returns its root element. */
export function parseXml(text: string): XmlElement {
  return new XmlParser(text).parse();
}

class XmlParser {
  private readonly src: string;
  private readonly lineStarts: number[];
  private pos: number = 0;
  private elementCount: number = 0;

  constructor(src: string) {
    this.src = src;
    this.lineStarts = [];
    this.lineStarts.push(0);
    for (let i: number = 0; i < src.length; i++) {
      if (src.charCodeAt(i) === 10) {
        this.lineStarts.push(i + 1);
      }
    }
  }

  parse(): XmlElement {
    if (this.src.length > 0 && this.src.charCodeAt(0) === 0xFEFF) {
      this.pos = 1;
    }
    let root: XmlElement | null = null;
    while (this.pos < this.src.length) {
      this.skipWhitespace();
      if (this.pos >= this.src.length) {
        break;
      }
      if (this.startsWith('<?')) {
        this.skipProcessingInstruction();
        continue;
      }
      if (this.startsWith('<!--')) {
        this.skipComment();
        continue;
      }
      if (this.startsWith('<!')) {
        throw this.error('DTD, entity and markup declarations are not supported', this.pos);
      }
      if (this.startsWith('</')) {
        throw this.error('unexpected closing tag outside the root element', this.pos);
      }
      if (this.src.charAt(this.pos) !== '<') {
        throw this.error('unexpected text outside the root element', this.pos);
      }
      if (root !== null) {
        throw this.error('multiple root elements', this.pos);
      }
      root = this.parseElement(0);
    }
    if (root === null) {
      throw this.error('missing root element', this.pos);
    }
    return root;
  }

  private parseElement(depth: number): XmlElement {
    if (depth > MAX_ELEMENT_DEPTH) {
      throw this.error('element nesting is too deep', this.pos);
    }
    this.elementCount++;
    if (this.elementCount > MAX_ELEMENT_COUNT) {
      throw this.error('too many elements', this.pos);
    }
    const start: number = this.pos;
    this.expect('<');
    const name: string = this.readName('element name');
    const attributes: Record<string, string> = {};
    const attributeList: XmlAttribute[] = [];

    while (true) {
      this.skipWhitespace();
      if (this.pos >= this.src.length) {
        throw this.error('unterminated start tag <' + name + '>', start);
      }
      if (this.startsWith('/>')) {
        this.pos += 2;
        const empty: XmlElement = this.newElement(name, attributes, start, attributeList);
        empty.raw = this.src.substring(start, this.pos);
        return empty;
      }
      if (this.src.charAt(this.pos) === '>') {
        this.pos++;
        break;
      }
      if (this.src.charAt(this.pos) === '<') {
        throw this.error('unexpected < inside start tag <' + name + '>', this.pos);
      }
      const attrName: string = this.readName('attribute name');
      if (attributes[attrName] !== undefined) {
        throw this.error('duplicate attribute "' + attrName + '" in <' + name + '>', start);
      }
      this.skipWhitespace();
      this.expectCharacter('=', 'attribute "' + attrName + '"');
      this.skipWhitespace();
      const quote: string = this.src.charAt(this.pos);
      if (quote !== '"' && quote !== "'") {
        throw this.error('attribute "' + attrName + '" must have a quoted value', this.pos);
      }
      this.pos++;
      const valueStart: number = this.pos;
      while (this.pos < this.src.length && this.src.charAt(this.pos) !== quote) {
        if (this.src.charAt(this.pos) === '<') {
          throw this.error('unexpected < in value of attribute "' + attrName + '"', this.pos);
        }
        this.pos++;
      }
      if (this.pos >= this.src.length) {
        throw this.error('unterminated value of attribute "' + attrName + '"', valueStart);
      }
      const raw: string = this.src.substring(valueStart, this.pos);
      this.pos++;
      const decoded: string = this.decodeEntities(raw, 'attribute "' + attrName + '"');
      attributes[attrName] = decoded;
      attributeList.push({ name: attrName, value: decoded });
    }

    const element: XmlElement = this.newElement(name, attributes, start, attributeList);
    this.parseContent(element, depth);
    element.raw = this.src.substring(start, this.pos);
    return element;
  }

  private newElement(name: string, attributes: Record<string, string>, offset: number,
    attributeList: XmlAttribute[]): XmlElement {
    const position: TextPosition = this.lineColumnAt(offset);
    return new XmlElement(name, attributes, position.line, position.column, attributeList);
  }

  private parseContent(element: XmlElement, depth: number): void {
    while (true) {
      const lt: number = this.src.indexOf('<', this.pos);
      if (lt < 0) {
        this.appendText(element, this.src.substring(this.pos));
        this.pos = this.src.length;
        throw this.error('unclosed element <' + element.name + '>', this.pos);
      }
      if (lt > this.pos) {
        this.appendText(element, this.src.substring(this.pos, lt));
        this.pos = lt;
      }
      if (this.startsWith('<!--')) {
        this.skipComment();
        continue;
      }
      if (this.startsWith('<?')) {
        this.skipProcessingInstruction();
        continue;
      }
      if (this.startsWith('<![CDATA[')) {
        this.readCdata(element);
        continue;
      }
      if (this.startsWith('<!')) {
        throw this.error('DTD, entity and markup declarations are not supported', this.pos);
      }
      if (this.startsWith('</')) {
        this.closeElement(element);
        return;
      }
      const child: XmlElement = this.parseElement(depth + 1);
      element.children.push(child);
    }
  }

  private closeElement(element: XmlElement): void {
    const start: number = this.pos;
    this.pos += 2;
    const closeName: string = this.readName('closing tag name');
    this.skipWhitespace();
    this.expectCharacter('>', 'closing tag');
    if (closeName !== element.name) {
      throw this.error('mismatched closing tag: expected </' + element.name + '>, found </' + closeName + '>', start);
    }
  }

  private appendText(element: XmlElement, raw: string): void {
    if (raw.length === 0) {
      return;
    }
    element.text += this.decodeEntities(raw, 'text inside <' + element.name + '>');
  }

  private readCdata(element: XmlElement): void {
    const start: number = this.pos;
    const end: number = this.src.indexOf(']]>', start + 9);
    if (end < 0) {
      throw this.error('unterminated CDATA section', start);
    }
    element.text += this.src.substring(start + 9, end);
    this.pos = end + 3;
  }

  private skipProcessingInstruction(): void {
    const start: number = this.pos;
    const end: number = this.src.indexOf('?>', start + 2);
    if (end < 0) {
      throw this.error('unterminated processing instruction', start);
    }
    this.pos = end + 2;
  }

  private skipComment(): void {
    const start: number = this.pos;
    const end: number = this.src.indexOf('-->', start + 4);
    if (end < 0) {
      throw this.error('unterminated comment', start);
    }
    const content: string = this.src.substring(start + 4, end);
    if (content.indexOf('--') >= 0 || content.endsWith('-')) {
      throw this.error('comment must not contain "--" or end with "-"', start);
    }
    this.pos = end + 3;
  }

  private readName(what: string): string {
    const start: number = this.pos;
    if (this.pos >= this.src.length || !XmlParser.isNameStart(this.src.charAt(this.pos))) {
      throw this.error('expected ' + what, this.pos);
    }
    this.pos++;
    while (this.pos < this.src.length && XmlParser.isNameChar(this.src.charAt(this.pos))) {
      this.pos++;
    }
    return this.src.substring(start, this.pos);
  }

  private decodeEntities(raw: string, context: string): string {
    if (raw.indexOf('&') < 0) {
      return raw;
    }
    let out: string = '';
    let index: number = 0;
    while (index < raw.length) {
      const amp: number = raw.indexOf('&', index);
      if (amp < 0) {
        out += raw.substring(index);
        break;
      }
      out += raw.substring(index, amp);
      const semi: number = raw.indexOf(';', amp + 1);
      if (semi < 0) {
        throw this.error('unterminated entity reference in ' + context, this.pos);
      }
      const body: string = raw.substring(amp + 1, semi);
      out += this.decodeEntityBody(body, context);
      index = semi + 1;
    }
    return out;
  }

  private decodeEntityBody(body: string, context: string): string {
    if (body === 'lt') {
      return '<';
    }
    if (body === 'gt') {
      return '>';
    }
    if (body === 'amp') {
      return '&';
    }
    if (body === 'quot') {
      return '"';
    }
    if (body === 'apos') {
      return "'";
    }
    if (body.length > 1 && body.charAt(0) === '#') {
      let code: number = 0;
      if (body.charAt(1) === 'x' || body.charAt(1) === 'X') {
        const hex: string = body.substring(2);
        if (hex.length === 0 || hex.length > 6 || !XmlParser.isHexDigits(hex)) {
          throw this.error('invalid character reference "&' + body + ';" in ' + context, this.pos);
        }
        code = parseInt(hex, 16);
      } else {
        const digits: string = body.substring(1);
        if (digits.length === 0 || digits.length > 7 || !XmlParser.isDecimalDigits(digits)) {
          throw this.error('invalid character reference "&' + body + ';" in ' + context, this.pos);
        }
        code = parseInt(digits, 10);
      }
      if (!XmlParser.isXmlChar(code)) {
        throw this.error('character reference "&' + body + ';" is not a valid XML character', this.pos);
      }
      return String.fromCodePoint(code);
    }
    throw this.error('unknown entity "&' + body + ';" in ' + context + ' (DTD entities are not supported)', this.pos);
  }

  private skipWhitespace(): void {
    while (this.pos < this.src.length) {
      const ch: string = this.src.charAt(this.pos);
      if (ch !== ' ' && ch !== '\t' && ch !== '\r' && ch !== '\n') {
        break;
      }
      this.pos++;
    }
  }

  private expect(ch: string): void {
    if (this.pos >= this.src.length || this.src.charAt(this.pos) !== ch) {
      throw this.error('expected "' + ch + '"', this.pos);
    }
    this.pos++;
  }

  private expectCharacter(ch: string, context: string): void {
    if (this.pos >= this.src.length || this.src.charAt(this.pos) !== ch) {
      throw this.error('expected "' + ch + '" in ' + context, this.pos);
    }
    this.pos++;
  }

  private startsWith(value: string): boolean {
    return this.src.startsWith(value, this.pos);
  }

  private lineColumnAt(offset: number): TextPosition {
    let clamped: number = offset;
    if (clamped < 0) {
      clamped = 0;
    } else if (clamped > this.src.length) {
      clamped = this.src.length;
    }
    let lo: number = 0;
    let hi: number = this.lineStarts.length - 1;
    while (lo < hi) {
      const mid: number = Math.floor((lo + hi + 1) / 2);
      if (this.lineStarts[mid] <= clamped) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    const position: TextPosition = { line: lo + 1, column: clamped - this.lineStarts[lo] + 1 };
    return position;
  }

  private error(message: string, offset: number): Error {
    const position: TextPosition = this.lineColumnAt(offset);
    return new Error('XML parse error at line ' + position.line + ', column ' + position.column + ': ' + message);
  }

  private static isNameStart(ch: string): boolean {
    return (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || ch === '_' || ch === ':';
  }

  private static isNameChar(ch: string): boolean {
    return XmlParser.isNameStart(ch) || (ch >= '0' && ch <= '9') || ch === '-' || ch === '.';
  }

  private static isHexDigits(text: string): boolean {
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      const hex: boolean = (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F');
      if (!hex) {
        return false;
      }
    }
    return true;
  }

  private static isDecimalDigits(text: string): boolean {
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      if (ch < '0' || ch > '9') {
        return false;
      }
    }
    return true;
  }

  private static isXmlChar(code: number): boolean {
    if (code === 0x9 || code === 0xA || code === 0xD) {
      return true;
    }
    if (code >= 0x20 && code <= 0xD7FF) {
      return true;
    }
    if (code >= 0xE000 && code <= 0xFFFD) {
      return true;
    }
    return code >= 0x10000 && code <= 0x10FFFF;
  }
}

/**
 * Reads a complete .circ document. Throws Error with a line/column on
 * malformed XML, missing required fields, bad coordinates or non-orthogonal
 * wires.
 */
export function parseCircProject(text: string): CircProject {
  return CircXmlReader.read(text);
}

export class CircXmlReader {
  static read(text: string): CircProject {
    return CircXmlReader.readRoot(parseXml(text));
  }

  /** Reads a project from an already parsed document root. */
  static readRoot(root: XmlElement): CircProject {
    if (root.name !== 'project') {
      throw CircXmlReader.fail('root element must be <project>, found <' + root.name + '>', root);
    }
    const project: CircProject = new CircProject();
    const source: string | undefined = root.attribute('source');
    if (source !== undefined) {
      project.source = source;
    }
    const version: string | undefined = root.attribute('version');
    if (version !== undefined) {
      project.version = version;
    }
    project.extraAttributes = CircXmlReader.readExtraAttributes(root, ['source', 'version']);

    for (let i: number = 0; i < root.children.length; i++) {
      const child: XmlElement = root.children[i];
      if (child.name === 'lib') {
        project.libraries.push(CircXmlReader.readLibrary(child));
      } else if (child.name === 'main') {
        const name: string | undefined = child.attribute('name');
        if (name !== undefined && name.length > 0) {
          project.mainName = name;
        }
        project.mainExtraAttributes = CircXmlReader.readExtraAttributes(child, ['name']);
        project.mainPreservedElements = CircXmlReader.readPreservedChildren(child, []);
      } else if (child.name === 'circuit') {
        project.circuits.push(CircXmlReader.readCircuit(child));
      } else {
        project.preservedElements.push(CircXmlReader.preserveElement(child));
      }
    }

    if (project.circuits.length === 0) {
      throw CircXmlReader.fail('project has no <circuit> elements', root);
    }
    if (project.mainName.length === 0) {
      project.mainName = project.circuits[0].name;
    }
    if (project.circuit(project.mainName) === null) {
      throw CircXmlReader.fail('<main> names unknown circuit "' + project.mainName + '"', root);
    }
    return project;
  }

  private static readLibrary(element: XmlElement): CircLibrary {
    const name: string | undefined = element.attribute('name');
    if (name === undefined || name.length === 0) {
      throw CircXmlReader.fail('<lib> is missing its name attribute', element);
    }
    const desc: string | undefined = element.attribute('desc');
    const library: CircLibrary = {
      name: name,
      desc: desc === undefined ? '' : desc,
      extraAttributes: CircXmlReader.readExtraAttributes(element, ['desc', 'name']),
      preservedElements: CircXmlReader.readPreservedChildren(element, [])
    };
    return library;
  }

  private static readCircuit(element: XmlElement): CircCircuit {
    const name: string | undefined = element.attribute('name');
    if (name === undefined || name.length === 0) {
      throw CircXmlReader.fail('<circuit> is missing its name attribute', element);
    }
    const preserved: CircPreservedElement[] = [];
    const circuit: CircCircuit = {
      name: name,
      attributes: {},
      components: [],
      wires: [],
      extraAttributes: CircXmlReader.readExtraAttributes(element, ['name']),
      preservedElements: preserved
    };
    const context: string = 'circuit "' + name + '"';
    for (let i: number = 0; i < element.children.length; i++) {
      const child: XmlElement = element.children[i];
      if (child.name === 'comp') {
        circuit.components.push(CircXmlReader.readComponent(child, context));
      } else if (child.name === 'wire') {
        circuit.wires.push(CircXmlReader.readWire(child, context));
      } else if (child.name === 'a') {
        CircXmlReader.readAttribute(child, circuit.attributes, context);
      } else {
        preserved.push(CircXmlReader.preserveElement(child));
      }
    }
    return circuit;
  }

  private static readComponent(element: XmlElement, context: string): CircComponent {
    const libValue: string | undefined = element.attribute('lib');
    const lib: string = libValue === undefined ? '' : libValue;
    const name: string | undefined = element.attribute('name');
    if (name === undefined || name.length === 0) {
      throw CircXmlReader.fail('<comp> in ' + context + ' is missing its name attribute', element);
    }
    const loc: string | undefined = element.attribute('loc');
    if (loc === undefined) {
      throw CircXmlReader.fail('<comp ' + name + '> in ' + context + ' is missing its loc attribute', element);
    }
    const attributes: Record<string, string> = {};
    const preserved: CircPreservedElement[] = [];
    const compContext: string = '<comp ' + name + '> in ' + context;
    for (let i: number = 0; i < element.children.length; i++) {
      const child: XmlElement = element.children[i];
      if (child.name === 'a') {
        CircXmlReader.readAttribute(child, attributes, compContext);
      } else {
        preserved.push(CircXmlReader.preserveElement(child));
      }
    }
    const component: CircComponent = {
      lib: lib,
      name: name,
      loc: CircXmlReader.parsePoint(loc, '<comp ' + name + '> in ' + context, element),
      attributes: attributes,
      extraAttributes: CircXmlReader.readExtraAttributes(element, ['lib', 'name', 'loc']),
      preservedElements: preserved
    };
    return component;
  }

  private static readWire(element: XmlElement, context: string): CircWire {
    const fromText: string | undefined = element.attribute('from');
    if (fromText === undefined) {
      throw CircXmlReader.fail('<wire> in ' + context + ' is missing its from attribute', element);
    }
    const toText: string | undefined = element.attribute('to');
    if (toText === undefined) {
      throw CircXmlReader.fail('<wire> in ' + context + ' is missing its to attribute', element);
    }
    const wire: CircWire = {
      from: CircXmlReader.parsePoint(fromText, '<wire from> in ' + context, element),
      to: CircXmlReader.parsePoint(toText, '<wire to> in ' + context, element),
      extraAttributes: CircXmlReader.readExtraAttributes(element, ['from', 'to']),
      preservedElements: CircXmlReader.readPreservedChildren(element, [])
    };
    if (!isOrthogonalWire(wire)) {
      throw CircXmlReader.fail('wire from ' + pointKey(wire.from) + ' to ' + pointKey(wire.to) +
        ' in ' + context + ' is not orthogonal', element);
    }
    return wire;
  }

  private static readExtraAttributes(element: XmlElement, knownNames: string[]): CircExtraAttribute[] {
    const extra: CircExtraAttribute[] = [];
    for (let i: number = 0; i < element.attributeList.length; i++) {
      const attribute: XmlAttribute = element.attributeList[i];
      if (!CircXmlReader.nameInList(attribute.name, knownNames)) {
        extra.push({ name: attribute.name, value: attribute.value });
      }
    }
    return extra;
  }

  private static readPreservedChildren(element: XmlElement, knownNames: string[]): CircPreservedElement[] {
    const preserved: CircPreservedElement[] = [];
    for (let i: number = 0; i < element.children.length; i++) {
      const child: XmlElement = element.children[i];
      if (!CircXmlReader.nameInList(child.name, knownNames)) {
        preserved.push(CircXmlReader.preserveElement(child));
      }
    }
    return preserved;
  }

  private static preserveElement(element: XmlElement): CircPreservedElement {
    return { name: element.name, raw: element.raw };
  }

  private static nameInList(name: string, names: string[]): boolean {
    for (let i: number = 0; i < names.length; i++) {
      if (names[i] === name) {
        return true;
      }
    }
    return false;
  }

  private static readAttribute(element: XmlElement, target: Record<string, string>, context: string): void {
    const name: string | undefined = element.attribute('name');
    if (name === undefined || name.length === 0) {
      throw CircXmlReader.fail('<a> in ' + context + ' is missing its name attribute', element);
    }
    const value: string = element.attribute('val') ?? element.text;
    if (target[name] !== undefined) {
      throw CircXmlReader.fail('duplicate attribute "' + name + '" in ' + context, element);
    }
    target[name] = value;
  }

  private static parsePoint(raw: string, context: string, element: XmlElement): CircPoint {
    const match: RegExpExecArray | null = POINT_PATTERN.exec(raw.trim());
    if (match === null) {
      throw CircXmlReader.fail('invalid point for ' + context + ': expected "(x,y)", found "' + raw + '"', element);
    }
    const x: number = Number(match[1]);
    const y: number = Number(match[2]);
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      throw CircXmlReader.fail('invalid point for ' + context + ': coordinates are not finite numbers', element);
    }
    const point: CircPoint = { x: x, y: y };
    return point;
  }

  private static fail(message: string, element: XmlElement): Error {
    return new Error('Invalid .circ XML at line ' + element.line + ', column ' + element.column + ': ' + message);
  }
}
