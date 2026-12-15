/**
 * Logisim Mobile - Logisim Evolution project model (.circ).
 *
 * The upstream .circ file is a small XML document:
 *
 *   <project source="3.8.0" version="1.0">
 *     <lib desc="#Wiring" name="0"/>
 *     <main name="main"/>
 *     <circuit name="main">
 *       <comp lib="0" name="Pin" loc="(170,130)">
 *         <a name="label" val="a"/>
 *       </comp>
 *       <wire from="(170,130)" to="(250,130)"/>
 *     </circuit>
 *   </project>
 *
 * Coordinates are component centers on Logisim's canvas grid, and every wire
 * is an axis-aligned segment. Component attributes are kept verbatim in a
 * name -> value record so components this port does not understand still
 * round-trip.
 */

/** A canvas coordinate; x grows right, y grows down. */
export interface CircPoint {
  x: number;
  y: number;
}

/** One XML attribute outside the fixed .circ model, in source order. */
export interface CircExtraAttribute {
  name: string;
  value: string;
}

/**
 * One unknown XML element or comment kept as validated source text. name is
 * "#comment" for an XML comment; element nodes carry their element name.
 */
export interface CircPreservedElement {
  name: string;
  raw: string;
}

/** Ordered child entry of <project>; preserved carries kind="preserved". */
export interface CircProjectPart {
  kind: string;
  index: number;
  preserved?: CircPreservedElement;
}

/** Ordered child entry of <circuit>; attribute parts use key. */
export interface CircCircuitPart {
  kind: string;
  index: number;
  key: string;
  preserved?: CircPreservedElement;
}

/** Ordered child entry of <comp>; attribute parts use key. */
export interface CircComponentPart {
  kind: string;
  index: number;
  key: string;
  preserved?: CircPreservedElement;
}

/** A project library reference such as <lib desc="#Wiring" name="0"/>. */
export interface CircLibrary {
  name: string;
  desc: string;
  extraAttributes?: CircExtraAttribute[];
  preservedElements?: CircPreservedElement[];
}

/** One placed component; loc is the component center. */
export interface CircComponent {
  lib: string;
  name: string;
  loc: CircPoint;
  attributes: Record<string, string>;
  extraAttributes?: CircExtraAttribute[];
  preservedElements?: CircPreservedElement[];
  parts?: CircComponentPart[];
}

/** One orthogonal wire segment. */
export interface CircWire {
  from: CircPoint;
  to: CircPoint;
  extraAttributes?: CircExtraAttribute[];
  preservedElements?: CircPreservedElement[];
}

/** One named circuit inside the project. */
export interface CircCircuit {
  name: string;
  attributes: Record<string, string>;
  components: CircComponent[];
  wires: CircWire[];
  extraAttributes?: CircExtraAttribute[];
  preservedElements?: CircPreservedElement[];
  parts?: CircCircuitPart[];
}

export class CircProject {
  source: string;
  version: string;
  mainName: string;
  libraries: CircLibrary[];
  circuits: CircCircuit[];
  extraAttributes: CircExtraAttribute[];
  preservedElements: CircPreservedElement[];
  mainExtraAttributes: CircExtraAttribute[];
  mainPreservedElements: CircPreservedElement[];
  parts: CircProjectPart[];
  prologue: CircPreservedElement[];
  epilogue: CircPreservedElement[];

  constructor() {
    this.source = '';
    this.version = '';
    this.mainName = '';
    this.libraries = [];
    this.circuits = [];
    this.extraAttributes = [];
    this.preservedElements = [];
    this.mainExtraAttributes = [];
    this.mainPreservedElements = [];
    this.parts = [];
    this.prologue = [];
    this.epilogue = [];
  }

  /** Returns the first circuit with the given name, or null. */
  circuit(name: string): CircCircuit | null {
    for (let i: number = 0; i < this.circuits.length; i++) {
      if (this.circuits[i].name === name) {
        return this.circuits[i];
      }
    }
    return null;
  }

  /** The circuit named by <main>, or null when it does not exist. */
  mainCircuit(): CircCircuit | null {
    return this.circuit(this.mainName);
  }

  circuitNames(): string[] {
    const names: string[] = [];
    for (let i: number = 0; i < this.circuits.length; i++) {
      names.push(this.circuits[i].name);
    }
    return names;
  }
}

/** Logisim wires only run horizontally or vertically. */
export function isOrthogonalWire(wire: CircWire): boolean {
  return wire.from.x === wire.to.x || wire.from.y === wire.to.y;
}

/** Canonical "(x,y)" text, matching the .circ loc/from/to notation. */
export function pointKey(point: CircPoint): string {
  return '(' + point.x + ',' + point.y + ')';
}
