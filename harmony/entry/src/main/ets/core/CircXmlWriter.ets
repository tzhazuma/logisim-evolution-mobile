/**
 * Logisim Mobile - Logisim Evolution .circ writer.
 *
 * Emits the upstream XML project format:
 *
 *   <?xml version="1.0" encoding="UTF-8" standalone="no"?>
 *   <project source="3.8.0" version="1.0">
 *     <lib desc="#Wiring" name="0"/>
 *     <main name="main"/>
 *     <circuit name="main">
 *       <a name="circuit" val="main"/>
 *       <comp lib="0" name="Pin" loc="(170,130)">
 *         <a name="label" val="a"/>
 *       </comp>
 *       <wire from="(170,130)" to="(250,130)"/>
 *     </circuit>
 *   </project>
 *
 * Components are written back verbatim from their lib/name/loc/attributes, so
 * components this port does not recognise still round-trip. Attribute values
 * are normally written as val="...", but a value containing a line break is
 * written as an element text node instead, because XML attribute
 * normalization would turn it into a plain space.
 */

import { CircProject, pointKey } from './CircProject';
import type {
  CircCircuit,
  CircCircuitPart,
  CircComponent,
  CircComponentPart,
  CircExtraAttribute,
  CircLibrary,
  CircPreservedElement,
  CircProjectPart,
  CircWire
} from './CircProject';

const XML_DECLARATION: string = '<?xml version="1.0" encoding="UTF-8" standalone="no"?>';
const INDENT_WIDTH: number = 2;

interface TagAttribute {
  name: string;
  value: string;
}

/** Writes a complete .circ document and returns it as text. */
export function writeCircProject(project: CircProject): string {
  return CircXmlWriter.write(project);
}

export class CircXmlWriter {
  /** Serializes the project as a .circ XML document ending in a newline. */
  static write(project: CircProject): string {
    const lines: string[] = [];
    lines.push(XML_DECLARATION);
    const prologue: CircPreservedElement[] = project.prologue ?? [];
    for (let i: number = 0; i < prologue.length; i++) {
      if (prologue[i].raw.length > 0) {
        lines.push(prologue[i].raw);
      }
    }
    const rootAttributes: TagAttribute[] = CircXmlWriter.projectAttributes(project);
    CircXmlWriter.appendExtraAttributes(rootAttributes, project.extraAttributes);
    lines.push(CircXmlWriter.indent(0) + '<project' +
      CircXmlWriter.attributes(rootAttributes) + '>');

    const parts: CircProjectPart[] = project.parts ?? [];
    if (parts.length > 0) {
      const writtenLibraries: Set<number> = new Set<number>();
      const writtenCircuits: Set<number> = new Set<number>();
      let wroteMain: boolean = false;
      for (let i: number = 0; i < parts.length; i++) {
        const part: CircProjectPart = parts[i];
        if (part.kind === 'library') {
          const index: number = part.index;
          if (index >= 0 && index < project.libraries.length && !writtenLibraries.has(index)) {
            CircXmlWriter.appendLibrary(lines, project.libraries[index]);
            writtenLibraries.add(index);
          }
        } else if (part.kind === 'main') {
          if (!wroteMain) {
            CircXmlWriter.appendMain(lines, project);
            wroteMain = true;
          }
        } else if (part.kind === 'circuit') {
          const index: number = part.index;
          if (index >= 0 && index < project.circuits.length && !writtenCircuits.has(index)) {
            CircXmlWriter.appendCircuit(lines, project.circuits[index]);
            writtenCircuits.add(index);
          }
        } else if (part.kind === 'preserved') {
          const preserved: CircPreservedElement | undefined = part.preserved;
          if (preserved !== undefined) {
            CircXmlWriter.appendPreservedElement(lines, preserved, 1);
          }
        }
      }
      for (let i: number = 0; i < project.libraries.length; i++) {
        if (!writtenLibraries.has(i)) {
          CircXmlWriter.appendLibrary(lines, project.libraries[i]);
        }
      }
      if (!wroteMain) {
        CircXmlWriter.appendMain(lines, project);
      }
      for (let i: number = 0; i < project.circuits.length; i++) {
        if (!writtenCircuits.has(i)) {
          CircXmlWriter.appendCircuit(lines, project.circuits[i]);
        }
      }
    } else {
      for (let i: number = 0; i < project.libraries.length; i++) {
        CircXmlWriter.appendLibrary(lines, project.libraries[i]);
      }
      CircXmlWriter.appendMain(lines, project);
      CircXmlWriter.appendPreservedElements(lines, project.preservedElements, 1);
      for (let i: number = 0; i < project.circuits.length; i++) {
        CircXmlWriter.appendCircuit(lines, project.circuits[i]);
      }
    }

    lines.push('</project>');
    const epilogue: CircPreservedElement[] = project.epilogue ?? [];
    for (let i: number = 0; i < epilogue.length; i++) {
      if (epilogue[i].raw.length > 0) {
        lines.push(epilogue[i].raw);
      }
    }
    return lines.join('\n') + '\n';
  }

  private static appendMain(lines: string[], project: CircProject): void {
    const mainName: string = CircXmlWriter.mainName(project);
    if (mainName.length === 0) {
      return;
    }
    const mainAttributes: TagAttribute[] = [{ name: 'name', value: mainName }];
    CircXmlWriter.appendExtraAttributes(mainAttributes, project.mainExtraAttributes);
    CircXmlWriter.appendElementOrSelfClose(lines, 'main', mainAttributes,
      project.mainPreservedElements, 1);
  }

  private static projectAttributes(project: CircProject): TagAttribute[] {
    const attributes: TagAttribute[] = [];
    if (project.source.length > 0) {
      attributes.push({ name: 'source', value: project.source });
    }
    if (project.version.length > 0) {
      attributes.push({ name: 'version', value: project.version });
    }
    return attributes;
  }

  private static mainName(project: CircProject): string {
    if (project.mainName.length > 0) {
      return project.mainName;
    }
    if (project.circuits.length > 0) {
      return project.circuits[0].name;
    }
    return '';
  }

  private static appendLibrary(lines: string[], library: CircLibrary): void {
    const attributes: TagAttribute[] = [
      { name: 'desc', value: library.desc },
      { name: 'name', value: library.name }
    ];
    CircXmlWriter.appendExtraAttributes(attributes, library.extraAttributes);
    CircXmlWriter.appendElementOrSelfClose(lines, 'lib', attributes,
      library.preservedElements, 1);
  }

  private static appendCircuit(lines: string[], circuit: CircCircuit): void {
    const pad: string = CircXmlWriter.indent(1);
    const circuitAttributes: TagAttribute[] = [{ name: 'name', value: circuit.name }];
    CircXmlWriter.appendExtraAttributes(circuitAttributes, circuit.extraAttributes);
    lines.push(pad + '<circuit' + CircXmlWriter.attributes(circuitAttributes) + '>');

    const attributeNames: string[] = Object.keys(circuit.attributes);
    const parts: CircCircuitPart[] = circuit.parts ?? [];
    if (parts.length > 0) {
      const writtenAttributes: Set<string> = new Set<string>();
      const writtenComponents: Set<number> = new Set<number>();
      const writtenWires: Set<number> = new Set<number>();
      for (let i: number = 0; i < parts.length; i++) {
        const part: CircCircuitPart = parts[i];
        if (part.kind === 'attribute') {
          const key: string = part.key;
          if (circuit.attributes[key] !== undefined && !writtenAttributes.has(key)) {
            CircXmlWriter.appendAttribute(lines, key, circuit.attributes[key], 2);
            writtenAttributes.add(key);
          }
        } else if (part.kind === 'component') {
          const index: number = part.index;
          if (index >= 0 && index < circuit.components.length && !writtenComponents.has(index)) {
            CircXmlWriter.appendComponent(lines, circuit.components[index]);
            writtenComponents.add(index);
          }
        } else if (part.kind === 'wire') {
          const index: number = part.index;
          if (index >= 0 && index < circuit.wires.length && !writtenWires.has(index)) {
            CircXmlWriter.appendWire(lines, circuit.wires[index]);
            writtenWires.add(index);
          }
        } else if (part.kind === 'preserved') {
          const preserved: CircPreservedElement | undefined = part.preserved;
          if (preserved !== undefined) {
            CircXmlWriter.appendPreservedElement(lines, preserved, 2);
          }
        }
      }
      for (let i: number = 0; i < attributeNames.length; i++) {
        const key: string = attributeNames[i];
        if (!writtenAttributes.has(key)) {
          CircXmlWriter.appendAttribute(lines, key, circuit.attributes[key], 2);
        }
      }
      for (let i: number = 0; i < circuit.components.length; i++) {
        if (!writtenComponents.has(i)) {
          CircXmlWriter.appendComponent(lines, circuit.components[i]);
        }
      }
      for (let i: number = 0; i < circuit.wires.length; i++) {
        if (!writtenWires.has(i)) {
          CircXmlWriter.appendWire(lines, circuit.wires[i]);
        }
      }
    } else {
      for (let i: number = 0; i < attributeNames.length; i++) {
        const key: string = attributeNames[i];
        CircXmlWriter.appendAttribute(lines, key, circuit.attributes[key], 2);
      }
      CircXmlWriter.appendPreservedElements(lines, circuit.preservedElements, 2);
      for (let i: number = 0; i < circuit.components.length; i++) {
        CircXmlWriter.appendComponent(lines, circuit.components[i]);
      }
      for (let i: number = 0; i < circuit.wires.length; i++) {
        CircXmlWriter.appendWire(lines, circuit.wires[i]);
      }
    }

    lines.push(pad + '</circuit>');
  }

  private static appendComponent(lines: string[], component: CircComponent): void {
    const attributes: TagAttribute[] = [
      { name: 'name', value: component.name },
      { name: 'loc', value: pointKey(component.loc) }
    ];
    if (component.lib.length > 0) {
      attributes.unshift({ name: 'lib', value: component.lib });
    }
    CircXmlWriter.appendExtraAttributes(attributes, component.extraAttributes);
    const pad: string = CircXmlWriter.indent(2);
    const attributeNames: string[] = Object.keys(component.attributes);
    const preserved: CircPreservedElement[] = component.preservedElements ?? [];
    if (attributeNames.length === 0 && preserved.length === 0) {
      lines.push(pad + '<comp' + CircXmlWriter.attributes(attributes) + '/>');
      return;
    }
    lines.push(pad + '<comp' + CircXmlWriter.attributes(attributes) + '>');
    const parts: CircComponentPart[] = component.parts ?? [];
    if (parts.length > 0) {
      const writtenAttributes: Set<string> = new Set<string>();
      for (let i: number = 0; i < parts.length; i++) {
        const part: CircComponentPart = parts[i];
        if (part.kind === 'attribute') {
          const key: string = part.key;
          if (component.attributes[key] !== undefined && !writtenAttributes.has(key)) {
            CircXmlWriter.appendAttribute(lines, key, component.attributes[key], 3);
            writtenAttributes.add(key);
          }
        } else if (part.kind === 'preserved') {
          const saved: CircPreservedElement | undefined = part.preserved;
          if (saved !== undefined) {
            CircXmlWriter.appendPreservedElement(lines, saved, 3);
          }
        }
      }
      for (let i: number = 0; i < attributeNames.length; i++) {
        const key: string = attributeNames[i];
        if (!writtenAttributes.has(key)) {
          CircXmlWriter.appendAttribute(lines, key, component.attributes[key], 3);
        }
      }
    } else {
      for (let i: number = 0; i < attributeNames.length; i++) {
        const key: string = attributeNames[i];
        CircXmlWriter.appendAttribute(lines, key, component.attributes[key], 3);
      }
      CircXmlWriter.appendPreservedElements(lines, preserved, 3);
    }
    lines.push(pad + '</comp>');
  }

  private static appendWire(lines: string[], wire: CircWire): void {
    const attributes: TagAttribute[] = [
      { name: 'from', value: pointKey(wire.from) },
      { name: 'to', value: pointKey(wire.to) }
    ];
    CircXmlWriter.appendExtraAttributes(attributes, wire.extraAttributes);
    CircXmlWriter.appendElementOrSelfClose(lines, 'wire', attributes,
      wire.preservedElements, 2);
  }

  private static appendElementOrSelfClose(lines: string[], name: string,
    attributes: TagAttribute[], preserved: CircPreservedElement[] | undefined, depth: number): void {
    const pad: string = CircXmlWriter.indent(depth);
    if (preserved === undefined || preserved.length === 0) {
      lines.push(pad + '<' + name + CircXmlWriter.attributes(attributes) + '/>');
      return;
    }
    lines.push(pad + '<' + name + CircXmlWriter.attributes(attributes) + '>');
    CircXmlWriter.appendPreservedElements(lines, preserved, depth + 1);
    lines.push(pad + '</' + name + '>');
  }

  private static appendExtraAttributes(attributes: TagAttribute[],
    extra: CircExtraAttribute[] | undefined): void {
    if (extra === undefined) {
      return;
    }
    for (let i: number = 0; i < extra.length; i++) {
      attributes.push({ name: extra[i].name, value: extra[i].value });
    }
  }

  private static appendPreservedElements(lines: string[],
    preserved: CircPreservedElement[] | undefined, depth: number): void {
    if (preserved === undefined) {
      return;
    }
    for (let i: number = 0; i < preserved.length; i++) {
      CircXmlWriter.appendPreservedElement(lines, preserved[i], depth);
    }
  }

  private static appendPreservedElement(lines: string[], preserved: CircPreservedElement,
    depth: number): void {
    if (preserved.raw.length === 0) {
      return;
    }
    lines.push(CircXmlWriter.indent(depth) + preserved.raw);
  }

  private static appendAttribute(lines: string[], name: string, value: string, depth: number): void {
    const pad: string = CircXmlWriter.indent(depth);
    const attributes: TagAttribute[] = [{ name: 'name', value: name }];
    if (CircXmlWriter.needsTextNode(value)) {
      lines.push(pad + '<a' + CircXmlWriter.attributes(attributes) + '>' +
        CircXmlWriter.escapeText(value) + '</a>');
      return;
    }
    attributes.push({ name: 'val', value: value });
    lines.push(pad + '<a' + CircXmlWriter.attributes(attributes) + '/>');
  }

  /** Line breaks survive XML only as element text, not attributes. */
  private static needsTextNode(value: string): boolean {
    return value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0;
  }

  private static attributes(attributes: TagAttribute[]): string {
    let text: string = '';
    for (let i: number = 0; i < attributes.length; i++) {
      text += ' ' + attributes[i].name + '="' +
        CircXmlWriter.escapeAttribute(attributes[i].value) + '"';
    }
    return text;
  }

  private static escapeAttribute(value: string): string {
    return CircXmlWriter.escape(value, true);
  }

  private static escapeText(value: string): string {
    return CircXmlWriter.escape(value, false);
  }

  /** Escapes &, <, >, both quotes and line-break characters; drops non-XML chars. */
  private static escape(value: string, attribute: boolean): string {
    let out: string = '';
    for (let i: number = 0; i < value.length; i++) {
      const ch: string = value.charAt(i);
      const code: number = value.charCodeAt(i);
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
      } else if (ch === '\r') {
        out += '&#13;';
      } else if (ch === '\n') {
        out += attribute ? '&#10;' : '\n';
      } else if (ch === '\t') {
        out += attribute ? '&#9;' : '\t';
      } else if (CircXmlWriter.isHighSurrogate(code) && i + 1 < value.length &&
        CircXmlWriter.isLowSurrogate(value.charCodeAt(i + 1))) {
        out += ch + value.charAt(i + 1);
        i++;
      } else if (CircXmlWriter.isXmlChar(code)) {
        out += ch;
      }
    }
    return out;
  }

  private static isHighSurrogate(code: number): boolean {
    return code >= 0xD800 && code <= 0xDBFF;
  }

  private static isLowSurrogate(code: number): boolean {
    return code >= 0xDC00 && code <= 0xDFFF;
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
    return false;
  }

  private static indent(depth: number): string {
    let pad: string = '';
    for (let i: number = 0; i < depth * INDENT_WIDTH; i++) {
      pad += ' ';
    }
    return pad;
  }
}
