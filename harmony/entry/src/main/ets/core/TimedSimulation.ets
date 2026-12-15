import { CircuitMappingResult, MappedWiringState } from './CircSimulationMapper';
import { Simulator, SimulationResult } from './Simulator';
import { Value } from './Value';
import {
  defaultSimulationOptions,
  SimulationOptionsConfig,
  validateSimulationOptions
} from './SimulationOptions';

export class TimedSnapshot {
  readonly ticks: number;
  readonly millis: number;
  readonly result: SimulationResult;

  constructor(ticks: number, millis: number, result: SimulationResult) {
    this.ticks = ticks;
    this.millis = millis;
    this.result = result;
  }
}

/** Deterministic time-domain session for Clock, POR and circuit propagation. */
export class TimedSimulation {
  private readonly mapping: CircuitMappingResult;
  private readonly options: SimulationOptionsConfig;
  private currentTicks: number = 0;
  private currentMillis: number = 0;

  constructor(mapping: CircuitMappingResult,
    options: SimulationOptionsConfig = defaultSimulationOptions()) {
    if (options === null || options === undefined) {
      throw new Error('simulation options are missing');
    }
    const optionsError: string = validateSimulationOptions(options);
    if (optionsError.length > 0) {
      throw new Error('Invalid simulation options: ' + optionsError);
    }
    this.mapping = mapping;
    this.options = options;
  }

  getOptions(): SimulationOptionsConfig {
    return this.options;
  }

  simulate(): TimedSnapshot {
    const result: SimulationResult = new Simulator(this.mapping.nets, this.mapping.nodes(),
      this.options).run();
    return new TimedSnapshot(this.currentTicks, this.currentMillis, result);
  }

  advanceTime(deltaTicks: number, deltaMillis: number): TimedSnapshot {
    if (!Number.isSafeInteger(deltaTicks) || !Number.isSafeInteger(deltaMillis) ||
      deltaTicks < 0 || deltaMillis < 0) {
      throw new Error('time deltas must be non-negative safe integers');
    }
    return this.setTime(this.currentTicks + deltaTicks, this.currentMillis + deltaMillis);
  }

  setTime(absoluteTicks: number, absoluteMillis: number): TimedSnapshot {
    if (!Number.isSafeInteger(absoluteTicks) || !Number.isSafeInteger(absoluteMillis) ||
      absoluteTicks < 0 || absoluteMillis < 0) {
      throw new Error('simulation time must be non-negative safe integers');
    }
    this.currentTicks = absoluteTicks;
    this.currentMillis = absoluteMillis;
    for (let i: number = 0; i < this.mapping.wiringStates.length; i++) {
      const entry: MappedWiringState = this.mapping.wiringStates[i];
      const clock = this.mapping.clockStateById(entry.componentId);
      if (clock !== null) {
        clock.tick(absoluteTicks);
      }
      const por = this.mapping.porStateById(entry.componentId);
      if (por !== null) {
        por.tick(absoluteMillis);
      }
    }
    return this.simulate();
  }

  resetTime(): TimedSnapshot {
    return this.setTime(0, 0);
  }

  output(snapshot: TimedSnapshot, label: string): Value {
    return this.mapping.readSimulatedProbe(label, snapshot.result);
  }

  ticks(): number {
    return this.currentTicks;
  }

  millis(): number {
    return this.currentMillis;
  }
}
