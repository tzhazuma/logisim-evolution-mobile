import { TimedSimulation, TimedSnapshot } from '../core/TimedSimulation';

export const SIM_SPEEDS: number[] = [0.5, 1, 2, 4];
export const BASE_TICK_INTERVAL_MS: number = 400;
export const MIN_TICK_INTERVAL_MS: number = 16;

/**
 * Owns the auto-advance interval for a TimedSimulation session. All timer
 * lifecycle (start, pause, re-bind, reset, speed change) goes through this
 * class so a stale interval can never keep advancing a replaced circuit.
 */
export class SimulationController {
  private timed: TimedSimulation | null = null;
  private timerId: number = -1;
  private runningState: boolean = false;
  private speedPos: number = 1;
  private halfStepTicks: number = 1;
  private tickListener: ((snapshot: TimedSnapshot) => void) | null = null;
  private errorListener: ((message: string) => void) | null = null;

  /** Binds a new session (or none) and stops any previous interval. */
  bind(timed: TimedSimulation | null, halfStepTicks: number): void {
    this.stopTimer();
    this.runningState = false;
    this.timed = timed;
    this.halfStepTicks = Number.isSafeInteger(halfStepTicks) && halfStepTicks > 0 ?
      halfStepTicks : 1;
  }

  isRunning(): boolean {
    return this.runningState;
  }

  speedIndex(): number {
    return this.speedPos;
  }

  speed(): number {
    return SIM_SPEEDS[this.speedPos];
  }

  intervalMs(): number {
    const interval: number = Math.round(BASE_TICK_INTERVAL_MS / this.speed());
    return Math.max(MIN_TICK_INTERVAL_MS, interval);
  }

  getHalfStepTicks(): number {
    return this.halfStepTicks;
  }

  /** Selects one of SIM_SPEEDS and reschedules the running interval if needed. */
  setSpeedIndex(index: number): void {
    let next: number = Math.floor(index);
    if (!Number.isFinite(next)) {
      next = this.speedPos;
    }
    next = Math.max(0, Math.min(SIM_SPEEDS.length - 1, next));
    this.speedPos = next;
    if (this.runningState) {
      this.schedule();
    }
  }

  /** Starts auto-advancing one tick (1 tick / 1 ms) per interval. */
  start(onTick: (snapshot: TimedSnapshot) => void,
    onError: (message: string) => void): boolean {
    if (this.timed === null) {
      return false;
    }
    this.stopTimer();
    this.tickListener = onTick;
    this.errorListener = onError;
    this.runningState = true;
    this.schedule();
    return true;
  }

  pause(): void {
    this.stopTimer();
    this.runningState = false;
  }

  /** Advances a single simulator tick and millisecond. */
  step(): TimedSnapshot | null {
    if (this.timed === null) {
      return null;
    }
    return this.timed.advanceTime(1, 1);
  }

  /** Advances one clock half-period (at least one tick). */
  stepHalfPeriod(): TimedSnapshot | null {
    if (this.timed === null) {
      return null;
    }
    const delta: number = this.halfStepTicks;
    return this.timed.advanceTime(delta, delta);
  }

  /** Stops auto-advance and resets Clock and POR time via resetTime(). */
  resetTime(): TimedSnapshot | null {
    this.pause();
    if (this.timed === null) {
      return null;
    }
    return this.timed.resetTime();
  }

  private schedule(): void {
    this.stopTimer();
    this.timerId = setInterval((): void => {
      this.onTimerTick();
    }, this.intervalMs());
  }

  private stopTimer(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private onTimerTick(): void {
    if (!this.runningState) {
      this.stopTimer();
      return;
    }
    const timed: TimedSimulation | null = this.timed;
    if (timed === null) {
      this.pause();
      return;
    }
    try {
      const snapshot: TimedSnapshot = timed.advanceTime(1, 1);
      const listener: ((snapshot: TimedSnapshot) => void) | null = this.tickListener;
      if (listener !== null) {
        listener(snapshot);
      }
    } catch (err) {
      this.pause();
      const errorListener: ((message: string) => void) | null = this.errorListener;
      if (errorListener !== null) {
        errorListener(SimulationController.describe(err));
      }
    }
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }
}
