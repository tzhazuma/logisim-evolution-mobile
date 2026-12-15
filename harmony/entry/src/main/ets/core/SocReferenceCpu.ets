/**
 * Deterministic reference interpreter for the RV32IM ISA used by the SoC RISC-V
 * simulator ({@link Rv32imState} in SocComponents.ets).
 *
 * Mirrors Rv32imState instruction semantics (32-bit registers, little-endian
 * byte-addressed sparse memory, M-extension divide-by-zero rules, CSR
 * read/modify/write) without a SoC bus. Reference-execution conventions:
 * ecall/ebreak halt with exitReason 'ecall'/'ebreak' instead of trapping to
 * mtvec, and unaligned data accesses are allowed as little-endian byte accesses.
 * RV32IM has no arithmetic flags; branch decisions use register values directly
 * and trap/CSR state is exposed through csr()/writeCsr().
 */

import {
  SOC_OPCODE_AUIPC,
  SOC_OPCODE_BRANCH,
  SOC_OPCODE_JAL,
  SOC_OPCODE_JALR,
  SOC_OPCODE_LOAD,
  SOC_OPCODE_LUI,
  SOC_OPCODE_MISC_MEM,
  SOC_OPCODE_OP,
  SOC_OPCODE_OP_IMM,
  SOC_OPCODE_STORE,
  SOC_OPCODE_SYSTEM
} from './SocInstructionSet';

function signExtend(value: number, bits: number): number {
  const shift: number = 32 - bits;
  return (value << shift) >> shift;
}

export class SocReferenceCpu {
  private readonly regs: number[] = new Array<number>(32);
  private readonly memory: Map<number, number> = new Map<number, number>();
  private readonly csrs: Map<number, number> = new Map<number, number>();
  private pcValue: number = 0;
  private lastInstructionWord: number = 0;
  private haltedFlag: boolean = false;
  private lastErrorText: string = '';
  private exitReasonText: string = '';
  private executedSteps: number = 0;

  constructor(baseAddress: number = 0, words: number[] = []) {
    for (let i: number = 0; i < 32; i++) {
      this.regs[i] = 0;
    }
    this.reset();
    if (words.length > 0) {
      this.loadWords(baseAddress, words);
    }
  }

  reset(resetPc: number = 0): void {
    for (let i: number = 0; i < 32; i++) {
      this.regs[i] = 0;
    }
    this.csrs.clear();
    this.csrs.set(0x301, 0x40001100);
    this.pcValue = resetPc | 0;
    this.lastInstructionWord = 0;
    this.haltedFlag = false;
    this.lastErrorText = '';
    this.exitReasonText = '';
    this.executedSteps = 0;
  }

  loadWords(baseAddress: number, words: number[]): void {
    for (let i: number = 0; i < words.length; i++) {
      this.writeWord(baseAddress + i * 4, words[i]);
    }
  }

  readByte(address: number): number {
    const value: number | undefined = this.memory.get(address | 0);
    return value === undefined ? 0 : value & 0xFF;
  }

  writeByte(address: number, value: number): void {
    this.memory.set(address | 0, value & 0xFF);
  }

  readHalf(address: number): number {
    return this.readByte(address) | (this.readByte(address + 1) << 8);
  }

  writeHalf(address: number, value: number): void {
    this.writeByte(address, value);
    this.writeByte(address + 1, value >>> 8);
  }

  readWord(address: number): number {
    return (this.readByte(address) |
      (this.readByte(address + 1) << 8) |
      (this.readByte(address + 2) << 16) |
      (this.readByte(address + 3) << 24)) | 0;
  }

  writeWord(address: number, value: number): void {
    this.writeByte(address, value);
    this.writeByte(address + 1, value >>> 8);
    this.writeByte(address + 2, value >>> 16);
    this.writeByte(address + 3, value >>> 24);
  }

  reg(index: number): number {
    return index <= 0 || index >= 32 ? 0 : this.regs[index];
  }

  setReg(index: number, value: number): void {
    if (index > 0 && index < 32) {
      this.regs[index] = value | 0;
    }
  }

  registers(): number[] {
    return this.regs.slice();
  }

  pc(): number {
    return this.pcValue;
  }

  setPc(value: number): void {
    this.pcValue = value | 0;
  }

  csr(address: number): number {
    const value: number | undefined = this.csrs.get(address);
    return value === undefined ? 0 : value;
  }

  writeCsr(address: number, value: number): void {
    this.csrs.set(address, value | 0);
  }

  halted(): boolean {
    return this.haltedFlag;
  }

  lastError(): string {
    return this.lastErrorText;
  }

  exitReason(): string {
    return this.exitReasonText;
  }

  lastInstruction(): number {
    return this.lastInstructionWord;
  }

  stepCount(): number {
    return this.executedSteps;
  }

  step(): boolean {
    if (this.haltedFlag) {
      return false;
    }
    const instruction: number = this.readWord(this.pcValue);
    this.lastInstructionWord = instruction;
    const oldPc: number = this.pcValue;
    try {
      const nextPc: number = this.executeInstruction(instruction, oldPc);
      this.pcValue = nextPc | 0;
      this.executedSteps++;
      return true;
    } catch (err) {
      const error: Error = err as Error;
      this.lastErrorText = error !== null && error !== undefined &&
        error.message !== undefined ? error.message : String(err);
      this.exitReasonText = 'error';
      this.haltedFlag = true;
      return false;
    }
  }

  run(maxSteps: number): number {
    let executed: number = 0;
    while (!this.haltedFlag && executed < maxSteps) {
      if (!this.step()) {
        break;
      }
      executed++;
    }
    if (!this.haltedFlag) {
      this.exitReasonText = 'step_limit';
    }
    return executed;
  }

  private writeReg(index: number, value: number): void {
    if (index > 0 && index < 32) {
      this.regs[index] = value | 0;
    }
  }

  private static decodeI(instruction: number): number {
    return signExtend(instruction >>> 20, 12);
  }

  private static decodeS(instruction: number): number {
    const value: number = ((instruction >>> 25) << 5) | ((instruction >>> 7) & 0x1F);
    return signExtend(value, 12);
  }

  private static decodeB(instruction: number): number {
    const value: number = (((instruction >>> 31) & 1) << 12) |
      (((instruction >>> 7) & 1) << 11) |
      (((instruction >>> 25) & 0x3F) << 5) |
      (((instruction >>> 8) & 0xF) << 1);
    return signExtend(value, 13);
  }

  private static decodeJ(instruction: number): number {
    const value: number = (((instruction >>> 31) & 1) << 20) |
      (((instruction >>> 12) & 0xFF) << 12) |
      (((instruction >>> 20) & 1) << 11) |
      (((instruction >>> 21) & 0x3FF) << 1);
    return signExtend(value, 21);
  }

  private static mulhu(a: number, b: number): number {
    const a0: number = a & 0xFFFF;
    const a1: number = (a >>> 16) & 0xFFFF;
    const b0: number = b & 0xFFFF;
    const b1: number = (b >>> 16) & 0xFFFF;
    const p0: number = a0 * b0;
    const p1: number = a0 * b1;
    const p2: number = a1 * b0;
    const p3: number = a1 * b1;
    const mid: number = Math.floor(p0 / 65536) + (p1 % 65536) + (p2 % 65536);
    const high: number = p3 + Math.floor(p1 / 65536) + Math.floor(p2 / 65536) +
      Math.floor(mid / 65536);
    return high >>> 0;
  }

  private static executeMultiplyDivide(funct3: number, a: number, b: number): number {
    switch (funct3) {
      case 0:
        return Math.imul(a, b) | 0;
      case 1: {
        let high: number = SocReferenceCpu.mulhu(a, b);
        if (a < 0) {
          high = high - (b >>> 0);
        }
        if (b < 0) {
          high = high - (a >>> 0);
        }
        return high | 0;
      }
      case 2: {
        let high: number = SocReferenceCpu.mulhu(a, b);
        if (a < 0) {
          high = high - (b >>> 0);
        }
        return high | 0;
      }
      case 3:
        return SocReferenceCpu.mulhu(a, b) | 0;
      case 4:
        if (b === 0) {
          return -1;
        }
        if (a === -2147483648 && b === -1) {
          return a;
        }
        return Math.trunc(a / b) | 0;
      case 5:
        if (b === 0) {
          return -1;
        }
        return Math.floor((a >>> 0) / (b >>> 0)) | 0;
      case 6:
        if (b === 0) {
          return a;
        }
        if (a === -2147483648 && b === -1) {
          return 0;
        }
        return (a % b) | 0;
      case 7:
        if (b === 0) {
          return a;
        }
        return ((a >>> 0) % (b >>> 0)) | 0;
      default:
        throw new Error('Illegal M-extension function');
    }
  }

  private executeInstruction(instruction: number, oldPc: number): number {
    const opcode: number = instruction & 0x7F;
    const rd: number = (instruction >>> 7) & 0x1F;
    const funct3: number = (instruction >>> 12) & 7;
    const rs1: number = (instruction >>> 15) & 0x1F;
    const rs2: number = (instruction >>> 20) & 0x1F;
    const funct7: number = (instruction >>> 25) & 0x7F;
    const nextPc: number = (oldPc + 4) | 0;
    switch (opcode) {
      case SOC_OPCODE_LUI:
        this.writeReg(rd, instruction & 0xFFFFF000);
        return nextPc;
      case SOC_OPCODE_AUIPC:
        this.writeReg(rd, oldPc + (instruction & 0xFFFFF000));
        return nextPc;
      case SOC_OPCODE_JAL: {
        const immediate: number = SocReferenceCpu.decodeJ(instruction);
        this.writeReg(rd, nextPc);
        return (oldPc + immediate) | 0;
      }
      case SOC_OPCODE_JALR: {
        if (funct3 !== 0) {
          throw new Error('Illegal JALR function');
        }
        const target: number = (this.reg(rs1) + SocReferenceCpu.decodeI(instruction)) & ~1;
        this.writeReg(rd, nextPc);
        return target | 0;
      }
      case SOC_OPCODE_BRANCH: {
        const a: number = this.reg(rs1);
        const b: number = this.reg(rs2);
        let take: boolean;
        if (funct3 === 0) {
          take = a === b;
        } else if (funct3 === 1) {
          take = a !== b;
        } else if (funct3 === 4) {
          take = a < b;
        } else if (funct3 === 5) {
          take = a >= b;
        } else if (funct3 === 6) {
          take = (a >>> 0) < (b >>> 0);
        } else if (funct3 === 7) {
          take = (a >>> 0) >= (b >>> 0);
        } else {
          throw new Error('Illegal branch function');
        }
        return take ? (oldPc + SocReferenceCpu.decodeB(instruction)) | 0 : nextPc;
      }
      case SOC_OPCODE_LOAD: {
        const address: number = (this.reg(rs1) + SocReferenceCpu.decodeI(instruction)) | 0;
        let value: number;
        if (funct3 === 0) {
          value = (this.readByte(address) << 24) >> 24;
        } else if (funct3 === 1) {
          value = (this.readHalf(address) << 16) >> 16;
        } else if (funct3 === 2) {
          value = this.readWord(address);
        } else if (funct3 === 4) {
          value = this.readByte(address) & 0xFF;
        } else if (funct3 === 5) {
          value = this.readHalf(address) & 0xFFFF;
        } else {
          throw new Error('Illegal load function');
        }
        this.writeReg(rd, value);
        return nextPc;
      }
      case SOC_OPCODE_STORE: {
        const address: number = (this.reg(rs1) + SocReferenceCpu.decodeS(instruction)) | 0;
        const data: number = this.reg(rs2);
        if (funct3 === 0) {
          this.writeByte(address, data);
        } else if (funct3 === 1) {
          this.writeHalf(address, data);
        } else if (funct3 === 2) {
          this.writeWord(address, data);
        } else {
          throw new Error('Illegal store function');
        }
        return nextPc;
      }
      case SOC_OPCODE_OP_IMM: {
        const a: number = this.reg(rs1);
        const immediate: number = SocReferenceCpu.decodeI(instruction);
        let result: number;
        if (funct3 === 0) {
          result = (a + immediate) | 0;
        } else if (funct3 === 1) {
          if (funct7 !== 0) {
            throw new Error('Illegal SLLI encoding');
          }
          result = (a << rs2) | 0;
        } else if (funct3 === 2) {
          result = a < immediate ? 1 : 0;
        } else if (funct3 === 3) {
          result = (a >>> 0) < (immediate >>> 0) ? 1 : 0;
        } else if (funct3 === 4) {
          result = (a ^ immediate) | 0;
        } else if (funct3 === 5) {
          if (funct7 === 0) {
            result = (a >>> rs2) | 0;
          } else if (funct7 === 0x20) {
            result = a >> rs2;
          } else {
            throw new Error('Illegal shift encoding');
          }
        } else if (funct3 === 6) {
          result = (a | immediate) | 0;
        } else if (funct3 === 7) {
          result = (a & immediate) | 0;
        } else {
          throw new Error('Illegal OP-IMM function');
        }
        this.writeReg(rd, result);
        return nextPc;
      }
      case SOC_OPCODE_OP: {
        const a: number = this.reg(rs1);
        const b: number = this.reg(rs2);
        if (funct7 === 1) {
          this.writeReg(rd, SocReferenceCpu.executeMultiplyDivide(funct3, a, b));
          return nextPc;
        }
        if (funct7 !== 0 && !(funct7 === 0x20 && (funct3 === 0 || funct3 === 5))) {
          throw new Error('Illegal OP encoding');
        }
        let result: number;
        if (funct3 === 0) {
          result = funct7 === 0x20 ? (a - b) | 0 : (a + b) | 0;
        } else if (funct3 === 1) {
          result = (a << (b & 0x1F)) | 0;
        } else if (funct3 === 2) {
          result = a < b ? 1 : 0;
        } else if (funct3 === 3) {
          result = (a >>> 0) < (b >>> 0) ? 1 : 0;
        } else if (funct3 === 4) {
          result = (a ^ b) | 0;
        } else if (funct3 === 5) {
          result = funct7 === 0x20 ? (a >> (b & 0x1F)) : ((a >>> (b & 0x1F)) | 0);
        } else if (funct3 === 6) {
          result = (a | b) | 0;
        } else if (funct3 === 7) {
          result = (a & b) | 0;
        } else {
          throw new Error('Illegal OP function');
        }
        this.writeReg(rd, result);
        return nextPc;
      }
      case SOC_OPCODE_MISC_MEM:
        return nextPc;
      case SOC_OPCODE_SYSTEM: {
        if (funct3 === 0) {
          if (instruction === 0x00000073) {
            this.exitReasonText = 'ecall';
            this.haltedFlag = true;
            return oldPc;
          }
          if (instruction === 0x00100073) {
            this.exitReasonText = 'ebreak';
            this.haltedFlag = true;
            return oldPc;
          }
          if (instruction === 0x30200073) {
            const mstatus: number = this.csr(0x300);
            const mpie: number = (mstatus >>> 7) & 1;
            this.writeCsr(0x300, (mstatus & ~0x88) | (mpie << 3) | 0x80);
            return this.csr(0x341);
          }
          if (instruction === 0x10500073) {
            return nextPc;
          }
          throw new Error('Illegal SYSTEM instruction');
        }
        const address: number = (instruction >>> 20) & 0xFFF;
        const immediate: boolean = (funct3 & 4) !== 0;
        const source: number = immediate ? rs1 : this.reg(rs1);
        const old: number = this.csr(address);
        let result: number;
        if ((funct3 & 3) === 1) {
          result = source;
        } else if ((funct3 & 3) === 2) {
          result = old | source;
        } else if ((funct3 & 3) === 3) {
          result = old & ~source;
        } else {
          throw new Error('Illegal CSR function');
        }
        if ((funct3 & 3) === 1 || source !== 0) {
          if (address !== 0xF14 && address !== 0x301) {
            this.writeCsr(address, result);
          }
        }
        this.writeReg(rd, old);
        return nextPc;
      }
      default: {
        const hex: string = (instruction >>> 0).toString(16).toUpperCase();
        throw new Error('Illegal instruction 0x' +
          '00000000'.substring(0, 8 - hex.length) + hex);
      }
    }
  }
}
