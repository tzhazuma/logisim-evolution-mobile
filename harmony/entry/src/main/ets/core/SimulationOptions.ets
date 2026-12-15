/**
 * Logisim Mobile - project/circuit simulation options.
 *
 * Mirrors upstream logisim-evolution circuit semantics: propagation step limit
 * (simlimit), undefined gate input policy, deterministic randomization seed and
 * unknown memory initial contents (MemStartUnknown). Defaults preserve the
 * existing simulator behaviour (1000 batches, propagate unknown inputs,
 * non-deterministic seedless random stream and zero-initialized memory).
 */

import { Value } from './Value';

export const DEFAULT_SIMULATION_LIMIT: number = 1000;
export const MIN_SIMULATION_LIMIT: number = 1;
export const MAX_SIMULATION_LIMIT: number = 1000000;

export const ATTR_SIM_LIMIT: string = 'simlimit';
export const ATTR_UNDEFINED_POLICY: string = 'undefinedPolicy';
export const ATTR_RANDOM_SEED: string = 'randomSeed';
export const ATTR_DETERMINISTIC_RANDOM: string = 'deterministicRandom';
export const ATTR_MEMORY_INITIAL_UNKNOWN: string = 'memStartUnknown';

/** How floating/unknown input bits are presented to component evaluators. */
export enum UndefinedInputPolicy {
  Propagate = 'propagate',
  TreatAsZero = 'zero',
  TreatAsOne = 'one',
  Error = 'error'
}

export class SimulationOptionsConfig {
  simulationLimit: number;
  undefinedPolicy: UndefinedInputPolicy;
  randomSeed: number;
  deterministicRandomization: boolean;
  memoryInitialUnknown: boolean;

  constructor(simulationLimit: number, undefinedPolicy: UndefinedInputPolicy,
    randomSeed: number, deterministicRandomization: boolean,
    memoryInitialUnknown: boolean) {
    if (!Number.isSafeInteger(simulationLimit) ||
      simulationLimit < MIN_SIMULATION_LIMIT ||
      simulationLimit > MAX_SIMULATION_LIMIT) {
      throw new Error('simulationLimit must be in ' + MIN_SIMULATION_LIMIT + '..' +
        MAX_SIMULATION_LIMIT + ': ' + simulationLimit);
    }
    if (undefinedPolicy === null || undefinedPolicy === undefined) {
      throw new Error('undefinedPolicy is missing');
    }
    if (!Number.isSafeInteger(randomSeed)) {
      throw new Error('randomSeed must be a safe integer: ' + randomSeed);
    }
    this.simulationLimit = simulationLimit;
    this.undefinedPolicy = undefinedPolicy;
    this.randomSeed = randomSeed;
    this.deterministicRandomization = deterministicRandomization;
    this.memoryInitialUnknown = memoryInitialUnknown;
  }
}

export function defaultSimulationOptions(): SimulationOptionsConfig {
  return new SimulationOptionsConfig(DEFAULT_SIMULATION_LIMIT,
    UndefinedInputPolicy.Propagate, 0, false, false);
}

export function copySimulationOptions(
  options: SimulationOptionsConfig): SimulationOptionsConfig {
  return new SimulationOptionsConfig(options.simulationLimit,
    options.undefinedPolicy, options.randomSeed,
    options.deterministicRandomization, options.memoryInitialUnknown);
}

export function parseUndefinedInputPolicy(raw: string): UndefinedInputPolicy {
  const text: string = raw.trim().toLowerCase();
  if (text === 'propagate' || text === 'unknown' || text === 'x') {
    return UndefinedInputPolicy.Propagate;
  }
  if (text === 'zero' || text === '0' || text === 'treat_as_zero') {
    return UndefinedInputPolicy.TreatAsZero;
  }
  if (text === 'one' || text === '1' || text === 'treat_as_one') {
    return UndefinedInputPolicy.TreatAsOne;
  }
  if (text === 'error' || text === 'e') {
    return UndefinedInputPolicy.Error;
  }
  throw new Error('Unknown undefined input policy: "' + raw + '"');
}

export function parseSimulationLimitText(raw: string): number {
  const text: string = raw.trim();
  if (text.length === 0) {
    throw new Error('simulationLimit must not be empty');
  }
  if (!/^[+-]?\d+$/.test(text)) {
    throw new Error('Invalid integer for simulationLimit: "' + raw + '"');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value) || value < MIN_SIMULATION_LIMIT ||
    value > MAX_SIMULATION_LIMIT) {
    throw new Error('simulationLimit must be in ' + MIN_SIMULATION_LIMIT + '..' +
      MAX_SIMULATION_LIMIT + ': ' + value);
  }
  return value;
}

function parseSeedText(raw: string): number {
  const text: string = raw.trim();
  if (!/^[+-]?\d+$/.test(text)) {
    throw new Error('Invalid integer for randomSeed: "' + raw + '"');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value)) {
    throw new Error('randomSeed must be a safe integer: "' + raw + '"');
  }
  return value;
}

function parseBooleanText(raw: string, name: string): boolean {
  const text: string = raw.trim().toLowerCase();
  if (text === 'true' || text === '1' || text === 'yes') {
    return true;
  }
  if (text === 'false' || text === '0' || text === 'no') {
    return false;
  }
  throw new Error('Invalid boolean for ' + name + ': "' + raw + '"');
}

function lookupAttribute(attributes: Record<string, string>,
  names: string[]): string | undefined {
  const keys: string[] = Object.keys(attributes);
  for (let n: number = 0; n < names.length; n++) {
    const wanted: string = names[n].toLowerCase();
    for (let i: number = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === wanted) {
        const value: string | undefined = attributes[keys[i]];
        if (value !== undefined) {
          return value;
        }
      }
    }
  }
  return undefined;
}

/** Parses option attributes; missing entries keep defaults, unknown keys are ignored. */
export function parseSimulationOptions(
  attributes: Record<string, string>): SimulationOptionsConfig {
  let config: SimulationOptionsConfig = defaultSimulationOptions();
  const limitRaw: string | undefined = lookupAttribute(attributes,
    [ATTR_SIM_LIMIT, 'simulationLimit', 'simulation_limit']);
  if (limitRaw !== undefined && limitRaw.trim().length > 0) {
    config.simulationLimit = parseSimulationLimitText(limitRaw);
  }
  const policyRaw: string | undefined = lookupAttribute(attributes,
    [ATTR_UNDEFINED_POLICY, 'undefinedInputPolicy', 'undefinedGatePolicy']);
  if (policyRaw !== undefined && policyRaw.trim().length > 0) {
    config.undefinedPolicy = parseUndefinedInputPolicy(policyRaw);
  }
  const seedRaw: string | undefined = lookupAttribute(attributes,
    [ATTR_RANDOM_SEED, 'randseed', 'simulationSeed']);
  if (seedRaw !== undefined && seedRaw.trim().length > 0) {
    config.randomSeed = parseSeedText(seedRaw);
  }
  const deterministicRaw: string | undefined = lookupAttribute(attributes,
    [ATTR_DETERMINISTIC_RANDOM, 'deterministicRandomization', 'deterministic']);
  if (deterministicRaw !== undefined && deterministicRaw.trim().length > 0) {
    config.deterministicRandomization =
      parseBooleanText(deterministicRaw, ATTR_DETERMINISTIC_RANDOM);
  }
  const memoryRaw: string | undefined = lookupAttribute(attributes,
    [ATTR_MEMORY_INITIAL_UNKNOWN, 'memoryInitialUnknown', 'MemStartUnknown']);
  if (memoryRaw !== undefined && memoryRaw.trim().length > 0) {
    config.memoryInitialUnknown =
      parseBooleanText(memoryRaw, 'memoryInitialUnknown');
  }
  const error: string = validateSimulationOptions(config);
  if (error.length > 0) {
    throw new Error('invalid simulation options: ' + error);
  }
  return config;
}

/** Serializes every option using its canonical attribute key. */
export function serializeSimulationOptions(
  options: SimulationOptionsConfig): Record<string, string> {
  const attrs: Record<string, string> = {};
  attrs[ATTR_SIM_LIMIT] = String(options.simulationLimit);
  attrs[ATTR_UNDEFINED_POLICY] = options.undefinedPolicy;
  attrs[ATTR_RANDOM_SEED] = String(options.randomSeed);
  attrs[ATTR_DETERMINISTIC_RANDOM] = options.deterministicRandomization ? 'true' : 'false';
  attrs[ATTR_MEMORY_INITIAL_UNKNOWN] =
    options.memoryInitialUnknown ? 'true' : 'false';
  return attrs;
}

/** Returns an empty string when valid, otherwise a human-readable reason. */
export function validateSimulationOptions(
  options: SimulationOptionsConfig): string {
  if (!Number.isSafeInteger(options.simulationLimit) ||
    options.simulationLimit < MIN_SIMULATION_LIMIT ||
    options.simulationLimit > MAX_SIMULATION_LIMIT) {
    return 'simulationLimit must be in ' + MIN_SIMULATION_LIMIT + '..' +
      MAX_SIMULATION_LIMIT;
  }
  if (!Number.isSafeInteger(options.randomSeed)) {
    return 'randomSeed must be a safe integer';
  }
  return '';
}

/**
 * Applies the undefined input policy to every UNKNOWN bit of value. ERROR bits
 * are left unchanged; known bits are never modified.
 */
export function applyUndefinedPolicy(value: Value,
  policy: UndefinedInputPolicy): Value {
  if (policy === UndefinedInputPolicy.Propagate) {
    return value;
  }
  let replacement: Value = Value.FALSE;
  if (policy === UndefinedInputPolicy.TreatAsOne) {
    replacement = Value.TRUE;
  } else if (policy === UndefinedInputPolicy.Error) {
    replacement = Value.ERROR;
  }
  let result: Value = value;
  for (let i: number = 0; i < value.width(); i++) {
    if (value.get(i).equals(Value.UNKNOWN)) {
      result = result.set(i, replacement);
    }
  }
  return result;
}

/**
 * Deterministic 32-bit LCG matching the Android RandomStream bit for bit.
 * Same seed yields identical sequences; different seeds differ.
 */
export class SimulationRandomStream {
  private state: number;

  constructor(seed: number) {
    if (!Number.isSafeInteger(seed)) {
      throw new Error('random seed must be a safe integer');
    }
    const low: number = seed >>> 0;
    const high: number = Math.floor(seed / 4294967296) >>> 0;
    const mixed: number = (low ^ high) | 0;
    this.state = mixed;
  }

  nextInt(): number {
    this.state = (Math.imul(this.state, 1664525) + 1013904223) | 0;
    return this.state;
  }

  nextIntBounded(bound: number): number {
    if (!Number.isSafeInteger(bound) || bound <= 0) {
      throw new Error('bound must be a positive safe integer: ' + bound);
    }
    const unsigned: number = this.nextInt() >>> 0;
    return unsigned % bound;
  }

  nextBoolean(): boolean {
    return (this.nextInt() & 1) !== 0;
  }
}
