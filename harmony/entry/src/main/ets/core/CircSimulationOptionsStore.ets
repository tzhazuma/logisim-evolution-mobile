/**
 * Persists simulation options in the current circuit's <a name="...">
 * attributes. Only non-default values are written, so untouched circuits keep
 * their original XML structure and default simulator behavior.
 */

import type { CircProject, CircCircuit } from './CircProject';
import {
  ATTR_DETERMINISTIC_RANDOM,
  ATTR_MEMORY_INITIAL_UNKNOWN,
  ATTR_RANDOM_SEED,
  ATTR_SIM_LIMIT,
  ATTR_UNDEFINED_POLICY,
  SimulationOptionsConfig,
  defaultSimulationOptions,
  parseSimulationOptions,
  serializeSimulationOptions,
  validateSimulationOptions
} from './SimulationOptions';

const OPTION_ALIASES: string[] = [
  'simlimit', 'simulationLimit', 'simulation_limit',
  'undefinedPolicy', 'undefinedInputPolicy', 'undefinedGatePolicy',
  'randomSeed', 'randseed', 'simulationSeed',
  'deterministicRandom', 'deterministicRandomization', 'deterministic',
  'memStartUnknown', 'memoryInitialUnknown', 'MemStartUnknown'
];

export function readCircuitSimulationOptions(project: CircProject | null,
  circuitName: string): SimulationOptionsConfig {
  if (project === null) {
    return defaultSimulationOptions();
  }
  const circuit: CircCircuit | null = project.circuit(circuitName);
  if (circuit === null) {
    return defaultSimulationOptions();
  }
  try {
    return parseSimulationOptions(circuit.attributes);
  } catch (err) {
    return defaultSimulationOptions();
  }
}

function isDefaultOptions(options: SimulationOptionsConfig): boolean {
  const defaults: SimulationOptionsConfig = defaultSimulationOptions();
  return options.simulationLimit === defaults.simulationLimit &&
    options.undefinedPolicy === defaults.undefinedPolicy &&
    options.randomSeed === defaults.randomSeed &&
    options.deterministicRandomization === defaults.deterministicRandomization &&
    options.memoryInitialUnknown === defaults.memoryInitialUnknown;
}

function isOptionKey(key: string): boolean {
  const lower: string = key.toLowerCase();
  for (let i: number = 0; i < OPTION_ALIASES.length; i++) {
    if (OPTION_ALIASES[i].toLowerCase() === lower) {
      return true;
    }
  }
  return false;
}

/**
 * Stores options on the named circuit in place and returns true when the
 * circuit attributes changed. Default options remove option attributes.
 */
export function writeCircuitSimulationOptions(project: CircProject | null,
  circuitName: string, options: SimulationOptionsConfig): boolean {
  if (project === null) {
    return false;
  }
  const circuit: CircCircuit | null = project.circuit(circuitName);
  if (circuit === null) {
    return false;
  }
  const error: string = validateSimulationOptions(options);
  if (error.length > 0) {
    throw new Error('Invalid simulation options: ' + error);
  }
  const desired: Record<string, string> = isDefaultOptions(options) ?
    {} : serializeSimulationOptions(options);
  const desiredKeys: string[] = Object.keys(desired);
  const existingKeys: string[] = Object.keys(circuit.attributes);
  let existingOptionCount: number = 0;
  let same: boolean = true;
  for (let i: number = 0; i < existingKeys.length; i++) {
    const key: string = existingKeys[i];
    if (!isOptionKey(key)) {
      continue;
    }
    existingOptionCount++;
    if (desired[key] === undefined || desired[key] !== circuit.attributes[key]) {
      same = false;
    }
  }
  if (same && existingOptionCount === desiredKeys.length) {
    return false;
  }
  const nextAttributes: Record<string, string> = {};
  for (let i: number = 0; i < existingKeys.length; i++) {
    const key: string = existingKeys[i];
    if (!isOptionKey(key)) {
      nextAttributes[key] = circuit.attributes[key];
    }
  }
  for (let i: number = 0; i < desiredKeys.length; i++) {
    nextAttributes[desiredKeys[i]] = desired[desiredKeys[i]];
  }
  circuit.attributes = nextAttributes;
  return true;
}

export function hasStoredCircuitSimulationOptions(project: CircProject | null,
  circuitName: string): boolean {
  if (project === null) {
    return false;
  }
  const circuit: CircCircuit | null = project.circuit(circuitName);
  if (circuit === null) {
    return false;
  }
  const keys: string[] = Object.keys(circuit.attributes);
  for (let i: number = 0; i < keys.length; i++) {
    const lower: string = keys[i].toLowerCase();
    if (lower === ATTR_SIM_LIMIT || lower === ATTR_UNDEFINED_POLICY ||
      lower === ATTR_RANDOM_SEED || lower === ATTR_DETERMINISTIC_RANDOM ||
      lower === ATTR_MEMORY_INITIAL_UNKNOWN) {
      return true;
    }
  }
  return false;
}
