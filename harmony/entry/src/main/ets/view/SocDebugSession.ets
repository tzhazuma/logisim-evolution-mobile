import { SocDisassembler } from '../core/SocDisassembler';
import { SocReferenceCpu } from '../core/SocReferenceCpu';

/**
 * Debugger overlay for SocReferenceCpu: breakpoints, bounded execution trace
 * (PC / machine code / disassembly) and bus trace (loads, stores, CSRs, injected
 * memory writes and image downloads). Accesses are decoded from the instruction
 * word before step() runs, so the reference CPU class stays untouched.
 */

const MAX_EXEC_ENTRIES: number = 200;
const MAX_BUS_ENTRIES: number = 500;

export class SocExecEntry {
  step: number;
  pc: number;
  word: number;
  disasm: string;
  faulted: boolean;

  constructor(step: number, pc: number, word: number, disasm: string, faulted: boolean) {
    this.step = step;
    this.pc = pc;
    this.word = word;
    this.disasm = disasm;
    this.faulted = faulted;
  }
}

export class SocBusEntry {
  step: number;
  type: string;
  pc: number;
  address: number;
  value: number;
  size: number;
  note: string;

  constructor(step: number, type: string, pc: number, address: number, value: number,
    size: number, note: string) {
    this.step = step;
    this.type = type;
    this.pc = pc;
    this.address = address;
    this.value = value;
    this.size = size;
    this.note = note;
  }
}

export class SocRunResult {
  executed: number;
  hitBreakpoint: boolean;
  breakpointAddress: number;
  halted: boolean;
  reachedStepLimit: boolean;

  constructor(executed: number, hitBreakpoint: boolean, breakpointAddress: number,
    halted: boolean, reachedStepLimit: boolean) {
    this.executed = executed;
    this.hitBreakpoint = hitBreakpoint;
    this.breakpointAddress = breakpointAddress;
    this.halted = halted;
    this.reachedStepLimit = reachedStepLimit;
  }
}

function signExtendI(word: number): number {
  return word >> 20;
}

function signExtendS(word: number): number {
  const value: number = ((word >>> 25) << 5) | ((word >>> 7) & 0x1F);
  return (value << 20) >> 20;
}

function pad8(value: number): string {
  let text: string = (value >>> 0).toString(16).toUpperCase();
  while (text.length < 8) {
    text = '0' + text;
  }
  return text;
}

function padStart(text: string, length: number): string {
  let result: string = text;
  while (result.length < length) {
    result = ' ' + result;
  }
  return result;
}

export class SocDebugSession {
  private readonly cpu: SocReferenceCpu;
  private readonly execTrace: SocExecEntry[] = [];
  private readonly busTrace: SocBusEntry[] = [];
  private readonly breakpoints: Set<number> = new Set<number>();
  private breakpointHit: boolean = false;
  private hitAddress: number = -1;
  private hitStep: number = -1;

  constructor(cpu: SocReferenceCpu) {
    this.cpu = cpu;
  }

  cpuRef(): SocReferenceCpu {
    return this.cpu;
  }

  addBreakpoint(address: number): void {
    this.breakpoints.add(address | 0);
  }

  removeBreakpoint(address: number): void {
    this.breakpoints.delete(address | 0);
  }

  toggleBreakpoint(address: number): boolean {
    const key: number = address | 0;
    if (this.breakpoints.has(key)) {
      this.breakpoints.delete(key);
      return false;
    }
    this.breakpoints.add(key);
    return true;
  }

  hasBreakpoint(address: number): boolean {
    return this.breakpoints.has(address | 0);
  }

  breakpointCount(): number {
    return this.breakpoints.size;
  }

  breakpointList(): number[] {
    const result: number[] = [];
    this.breakpoints.forEach((value: number) => {
      result.push(value);
    });
    result.sort((a: number, b: number) => (a >>> 0) - (b >>> 0));
    return result;
  }

  clearBreakpoints(): void {
    this.breakpoints.clear();
    this.breakpointHit = false;
    this.hitAddress = -1;
    this.hitStep = -1;
  }

  isBreakpointHit(): boolean {
    return this.breakpointHit;
  }

  hitAddressValue(): number {
    return this.hitAddress;
  }

  lastHitStep(): number {
    return this.hitStep;
  }

  private addExec(entry: SocExecEntry): void {
    this.execTrace.push(entry);
    while (this.execTrace.length > MAX_EXEC_ENTRIES) {
      this.execTrace.shift();
    }
  }

  private addBus(entry: SocBusEntry): void {
    this.busTrace.push(entry);
    while (this.busTrace.length > MAX_BUS_ENTRIES) {
      this.busTrace.shift();
    }
  }

  private reg(regs: number[], index: number): number {
    return index > 0 && index < regs.length ? regs[index] : 0;
  }

  private traceBusAccess(pc: number, word: number, regs: number[]): void {
    const opcode: number = word & 0x7F;
    const funct3: number = (word >>> 12) & 7;
    const rs1: number = (word >>> 15) & 0x1F;
    const rs2: number = (word >>> 20) & 0x1F;
    if (opcode === 0x03) {
      const address: number = (this.reg(regs, rs1) + signExtendI(word)) | 0;
      let size: number = 0;
      let value: number = 0;
      if (funct3 === 0) {
        size = 1;
        value = (this.cpu.readByte(address) << 24) >> 24;
      } else if (funct3 === 1) {
        size = 2;
        value = (this.cpu.readHalf(address) << 16) >> 16;
      } else if (funct3 === 2) {
        size = 4;
        value = this.cpu.readWord(address) | 0;
      } else if (funct3 === 4) {
        size = 1;
        value = this.cpu.readByte(address) & 0xFF;
      } else if (funct3 === 5) {
        size = 2;
        value = this.cpu.readHalf(address) & 0xFFFF;
      } else {
        return;
      }
      this.addBus(new SocBusEntry(this.cpu.stepCount(), '读', pc, address, value, size, 'LOAD'));
    } else if (opcode === 0x23) {
      const address: number = (this.reg(regs, rs1) + signExtendS(word)) | 0;
      const data: number = this.reg(regs, rs2);
      let size: number = 0;
      let value: number = 0;
      if (funct3 === 0) {
        size = 1;
        value = data & 0xFF;
      } else if (funct3 === 1) {
        size = 2;
        value = data & 0xFFFF;
      } else if (funct3 === 2) {
        size = 4;
        value = data | 0;
      } else {
        return;
      }
      this.addBus(new SocBusEntry(this.cpu.stepCount(), '写', pc, address, value, size, 'STORE'));
    } else if (opcode === 0x73 && funct3 !== 0) {
      const csrAddress: number = (word >>> 20) & 0xFFF;
      const old: number = this.cpu.csr(csrAddress);
      const immediate: boolean = (funct3 & 4) !== 0;
      const source: number = immediate ? rs1 : this.reg(regs, rs1);
      this.addBus(new SocBusEntry(this.cpu.stepCount(), 'CSR', pc, csrAddress, old, 4,
        '旧值 0x' + pad8(old) + ' · 源 0x' + pad8(source)));
    }
  }

  stepTraced(): boolean {
    if (this.cpu.halted()) {
      return false;
    }
    const pc: number = this.cpu.pc();
    const word: number = this.cpu.readWord(pc);
    const regs: number[] = this.cpu.registers();
    this.traceBusAccess(pc, word, regs);
    const ok: boolean = this.cpu.step();
    this.addExec(new SocExecEntry(this.cpu.stepCount(), pc, word,
      SocDisassembler.disassembleAt(word, pc, true), !ok));
    this.breakpointHit = false;
    this.hitAddress = -1;
    this.hitStep = -1;
    if (ok) {
      const nextPc: number = this.cpu.pc();
      if (this.breakpoints.has(nextPc)) {
        this.breakpointHit = true;
        this.hitAddress = nextPc;
        this.hitStep = this.cpu.stepCount();
      }
    }
    return ok;
  }

  run(maxSteps: number, stopOnBreakpoint: boolean): SocRunResult {
    this.breakpointHit = false;
    this.hitAddress = -1;
    this.hitStep = -1;
    let executed: number = 0;
    let stoppedAtBreakpoint: boolean = false;
    while (!this.cpu.halted() && executed < maxSteps) {
      const ok: boolean = this.stepTraced();
      if (!ok) {
        break;
      }
      executed++;
      if (this.breakpointHit && stopOnBreakpoint) {
        stoppedAtBreakpoint = true;
        break;
      }
      if (this.cpu.halted()) {
        break;
      }
    }
    const limit: boolean = !this.cpu.halted() && !stoppedAtBreakpoint && executed >= maxSteps;
    return new SocRunResult(executed, stoppedAtBreakpoint,
      stoppedAtBreakpoint ? this.hitAddress : -1, this.cpu.halted(), limit);
  }

  injectByte(address: number, value: number): void {
    this.cpu.writeByte(address, value);
    this.addBus(new SocBusEntry(this.cpu.stepCount(), '注入', this.cpu.pc(), address,
      value & 0xFF, 1, '手动写入内存（字节）'));
  }

  injectWord(address: number, value: number): void {
    this.cpu.writeWord(address, value);
    this.addBus(new SocBusEntry(this.cpu.stepCount(), '注入', this.cpu.pc(), address,
      value | 0, 4, '手动写入内存（字）'));
  }

  loadImage(origin: number, words: number[]): void {
    this.cpu.loadWords(origin, words);
    this.addBus(new SocBusEntry(this.cpu.stepCount(), '下载', origin, origin,
      words.length, 4,
      '载入 ' + words.length + ' 字（' + (words.length * 4) + ' 字节）至参考 CPU 内存'));
  }

  clearTrace(): void {
    this.execTrace.splice(0, this.execTrace.length);
    this.busTrace.splice(0, this.busTrace.length);
  }

  formatTrace(): string {
    let text: string = '断点集合: ';
    const bps: number[] = this.breakpointList();
    if (bps.length === 0) {
      text += '(无)\n';
    } else {
      for (let i: number = 0; i < bps.length; i++) {
        if (i > 0) {
          text += ', ';
        }
        text += '0x' + pad8(bps[i]);
      }
      text += '\n';
    }
    if (this.breakpointHit) {
      text += '断点命中: 0x' + pad8(this.hitAddress) + ' (步 ' + this.hitStep + ')\n';
    }
    text += '\n== 执行轨迹（最近 ' + this.execTrace.length + ' / ' + MAX_EXEC_ENTRIES +
      ' 条）==\n';
    if (this.execTrace.length === 0) {
      text += '  (无)\n';
    } else {
      for (let i: number = 0; i < this.execTrace.length; i++) {
        const entry: SocExecEntry = this.execTrace[i];
        text += '#' + padStart('' + entry.step, 4) + ' PC=0x' + pad8(entry.pc) +
          '  0x' + pad8(entry.word) + '  ' + entry.disasm +
          (entry.faulted ? '  [异常]' : '') + '\n';
      }
    }
    text += '\n== 总线 / 内存轨迹（最近 ' + this.busTrace.length + ' / ' + MAX_BUS_ENTRIES +
      ' 条）==\n';
    if (this.busTrace.length === 0) {
      text += '  (无)\n';
    } else {
      for (let i: number = 0; i < this.busTrace.length; i++) {
        const entry: SocBusEntry = this.busTrace[i];
        text += 'PC=0x' + pad8(entry.pc) + '  ' + padStart(entry.type, 3) +
          '  addr=0x' + pad8(entry.address) + '  size=' + entry.size +
          '  val=0x' + pad8(entry.value) + '  ' + entry.note + '\n';
      }
    }
    return text;
  }
}
