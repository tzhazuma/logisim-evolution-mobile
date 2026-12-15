/**
 * Captures and restores input Pin drive states across an edit rebuild.
 *
 * Matching order for each new input Pin:
 *   1. original component id with the same label (normal case, append edit);
 *   2. a unique saved Pin with the same label and width (ids shifted after a
 *      deletion);
 *   3. original component id alone (the Pin was renamed in place).
 * Pins that cannot be restored (new Pin, width change, ambiguous label) are
 * reported in failures so the UI can tell the user explicitly.
 */

import { CircuitMappingResult, PinBinding } from './CircSimulationMapper';

export interface SavedPinState {
  componentId: string;
  label: string;
  width: number;
  state: boolean[];
}

export interface PinRestoreResult {
  restoredById: string[];
  restoredByLabel: string[];
  failures: string[];
}

export function captureInputPinStates(mapping: CircuitMappingResult): SavedPinState[] {
  const out: SavedPinState[] = [];
  for (let i: number = 0; i < mapping.pins.length; i++) {
    const pin: PinBinding = mapping.pins[i];
    if (pin.output) {
      continue;
    }
    out.push({
      componentId: pin.componentId,
      label: pin.label,
      width: pin.width,
      state: pin.getState()
    });
  }
  return out;
}

function findSavedById(saved: SavedPinState[], componentId: string): SavedPinState | null {
  for (let i: number = 0; i < saved.length; i++) {
    if (saved[i].componentId === componentId) {
      return saved[i];
    }
  }
  return null;
}

function savedLabelMatches(saved: SavedPinState[], label: string): SavedPinState[] {
  const matches: SavedPinState[] = [];
  if (label.length === 0) {
    return matches;
  }
  for (let i: number = 0; i < saved.length; i++) {
    if (saved[i].label === label) {
      matches.push(saved[i]);
    }
  }
  return matches;
}

function applySaved(pin: PinBinding, entry: SavedPinState): boolean {
  if (entry.width !== pin.width || entry.state.length !== pin.width) {
    return false;
  }
  try {
    pin.setState(entry.state.slice());
    return true;
  } catch (err) {
    return false;
  }
}

export function restoreInputPinStates(mapping: CircuitMappingResult,
  saved: SavedPinState[]): PinRestoreResult {
  const result: PinRestoreResult = {
    restoredById: [],
    restoredByLabel: [],
    failures: []
  };
  for (let i: number = 0; i < mapping.pins.length; i++) {
    const pin: PinBinding = mapping.pins[i];
    if (pin.output) {
      continue;
    }
    const name: string = pin.label.length > 0 ? pin.label : pin.componentId;
    const byId: SavedPinState | null = findSavedById(saved, pin.componentId);

    if (byId !== null && byId.label === pin.label) {
      if (applySaved(pin, byId)) {
        result.restoredById.push(name);
      } else {
        result.failures.push(name + '(宽度变化)');
      }
      continue;
    }

    const matches: SavedPinState[] = savedLabelMatches(saved, pin.label);
    if (matches.length === 1) {
      if (applySaved(pin, matches[0])) {
        result.restoredByLabel.push(name);
      } else {
        result.failures.push(name + '(宽度变化)');
      }
      continue;
    }

    if (byId !== null) {
      if (applySaved(pin, byId)) {
        result.restoredById.push(name);
      } else {
        result.failures.push(name + '(宽度变化)');
      }
      continue;
    }

    result.failures.push(name);
  }
  return result;
}
