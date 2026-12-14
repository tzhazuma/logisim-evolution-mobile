/**
 * Logisim Mobile - reversible editing commands for CircuitDocument.
 *
 * Every command implements CircuitCommand, so CircuitHistory can execute,
 * undo and redo it directly. A command records one snapshot of the document
 * before its first successful execute(); undo restores that snapshot. Because
 * CircuitDocument.copy() is an independent snapshot and components and nets
 * are immutable, undo restores component positions, removed endpoints and
 * dropped nets exactly, keeping net endpoint ids consistent with the component
 * table. Undo and redo are safe to repeat.
 */

import { CircuitCommand } from './CircuitCommand';
import { CircuitComponent, CircuitDocument } from './CircuitDocument';
import { Net } from './Net';

/** Shared snapshot and undo plumbing for document edits. */
export abstract class DocumentEditCommand implements CircuitCommand {
  protected readonly document: CircuitDocument;
  readonly description: string;
  private before: CircuitDocument | null = null;

  protected constructor(document: CircuitDocument, description: string) {
    if (document === null || document === undefined) {
      throw new Error('DocumentEditCommand document is missing');
    }
    if (typeof description !== 'string' || description.length === 0) {
      throw new Error('DocumentEditCommand description must be non-empty');
    }
    this.document = document;
    this.description = description;
  }

  abstract execute(): boolean;

  /** Restores the snapshot captured by the first successful execute(). */
  undo(): boolean {
    const snapshot: CircuitDocument | null = this.before;
    if (snapshot === null) {
      return false;
    }
    return this.document.restore(snapshot);
  }

  /**
   * Takes a snapshot, runs the edit and keeps the snapshot only when the edit
   * succeeded. failed commands therefore stay out of the undo history.
   */
  protected apply(edit: () => boolean): boolean {
    const snapshot: CircuitDocument = this.document.copy();
    if (!edit()) {
      return false;
    }
    if (this.before === null) {
      this.before = snapshot;
    }
    return true;
  }
}

/** Places one component into the document. */
export class AddComponentCommand extends DocumentEditCommand {
  private readonly component: CircuitComponent;

  constructor(document: CircuitDocument, component: CircuitComponent) {
    super(document, AddComponentCommand.describe(component));
    this.component = component;
  }

  execute(): boolean {
    return this.apply((): boolean => this.document.addComponent(this.component));
  }

  private static describe(component: CircuitComponent): string {
    if (component === null || component === undefined) {
      throw new Error('AddComponentCommand component is missing');
    }
    return 'Add component ' + component.id;
  }
}

/** Removes one component together with its net endpoints. */
export class RemoveComponentCommand extends DocumentEditCommand {
  private readonly componentId: string;

  constructor(document: CircuitDocument, componentId: string) {
    super(document, RemoveComponentCommand.describe(componentId));
    this.componentId = componentId;
  }

  execute(): boolean {
    return this.apply((): boolean =>
      this.document.removeComponent(this.componentId));
  }

  private static describe(componentId: string): string {
    if (typeof componentId !== 'string' || componentId.length === 0) {
      throw new Error('RemoveComponentCommand componentId must be non-empty');
    }
    return 'Remove component ' + componentId;
  }
}

/** Moves one component to a new canvas position. */
export class MoveComponentCommand extends DocumentEditCommand {
  private readonly componentId: string;
  private readonly x: number;
  private readonly y: number;

  constructor(document: CircuitDocument, componentId: string, x: number,
    y: number) {
    super(document, MoveComponentCommand.describe(componentId, x, y));
    this.componentId = componentId;
    this.x = x;
    this.y = y;
  }

  execute(): boolean {
    return this.apply((): boolean =>
      this.document.moveComponent(this.componentId, this.x, this.y));
  }

  private static describe(componentId: string, x: number, y: number): string {
    if (typeof componentId !== 'string' || componentId.length === 0) {
      throw new Error('MoveComponentCommand componentId must be non-empty');
    }
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      throw new Error('MoveComponentCommand position must be finite');
    }
    return 'Move component ' + componentId + ' to (' + x + ',' + y + ')';
  }
}

/** Adds one net whose endpoints all name existing components. */
export class AddNetCommand extends DocumentEditCommand {
  private readonly net: Net;

  constructor(document: CircuitDocument, net: Net) {
    super(document, AddNetCommand.describe(net));
    this.net = net;
  }

  execute(): boolean {
    return this.apply((): boolean => this.document.addNet(this.net));
  }

  private static describe(net: Net): string {
    if (net === null || net === undefined) {
      throw new Error('AddNetCommand net is missing');
    }
    return 'Add net ' + net.id;
  }
}

/** Removes one net by id. */
export class RemoveNetCommand extends DocumentEditCommand {
  private readonly netId: number;

  constructor(document: CircuitDocument, netId: number) {
    super(document, RemoveNetCommand.describe(netId));
    this.netId = netId;
  }

  execute(): boolean {
    return this.apply((): boolean => this.document.removeNet(this.netId));
  }

  private static describe(netId: number): string {
    if (!Number.isSafeInteger(netId) || netId < 0) {
      throw new Error('RemoveNetCommand netId must be a non-negative integer');
    }
    return 'Remove net ' + netId;
  }
}
