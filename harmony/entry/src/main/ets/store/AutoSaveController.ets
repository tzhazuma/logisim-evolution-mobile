export interface TimerScheduler {
  schedule(callback: () => void, delayMs: number): number;
  cancel(handle: number): void;
}

/** Default scheduler backed by the ArkTS global timer functions. */
export class SystemTimerScheduler implements TimerScheduler {
  schedule(callback: () => void, delayMs: number): number {
    return setTimeout(callback, delayMs);
  }

  cancel(handle: number): void {
    clearTimeout(handle);
  }
}

/** Trailing-edge debounce controller; scheduling again restarts the timer. */
export class AutoSaveController {
  private readonly delayMs: number;
  private readonly timer: TimerScheduler;
  private handle: number = -1;

  constructor(delayMs: number, timer: TimerScheduler) {
    this.delayMs = delayMs >= 0 ? delayMs : 0;
    this.timer = timer;
  }

  getDelayMs(): number {
    return this.delayMs;
  }

  isScheduled(): boolean {
    return this.handle >= 0;
  }

  schedule(callback: () => void): void {
    this.cancel();
    this.handle = this.timer.schedule((): void => {
      this.handle = -1;
      callback();
    }, this.delayMs);
  }

  cancel(): void {
    if (this.handle >= 0) {
      const current: number = this.handle;
      this.handle = -1;
      this.timer.cancel(current);
    }
  }
}
