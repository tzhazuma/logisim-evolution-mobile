/**
 * RV32IM disassembler and .lss-style listing generator for the HarmonyOS SoC core.
 * Decoding mirrors SocInstructionSet.ets and SocAssembler.ets.
 */

import {
  SocInstructionInfo,
  SocInstructionSet,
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
import { SocAssemblyResult, SocLineMapEntry } from './SocAssembler';

function hex32(value: number): string {
  const text: string = (value >>> 0).toString(16).toUpperCase();
  return '00000000'.substring(0, 8 - text.length) + text;
}

function hex3(value: number): string {
  const text: string = (value & 0xFFF).toString(16).toUpperCase();
  return '000'.substring(0, 3 - text.length) + text;
}

function reg(index: number, abiNames: boolean): string {
  return abiNames ? SocInstructionSet.registerName(index) : 'x' + index;
}

function signExtend(value: number, bits: number): number {
  const shift: number = 32 - bits;
  return (value << shift) >> shift;
}

function decodeS(word: number): number {
  const value: number = ((word >>> 25) << 5) | ((word >>> 7) & 0x1F);
  return signExtend(value, 12);
}

function decodeB(word: number): number {
  const value: number = (((word >>> 31) & 1) << 12) |
    (((word >>> 7) & 1) << 11) |
    (((word >>> 25) & 0x3F) << 5) |
    (((word >>> 8) & 0xF) << 1);
  return signExtend(value, 13);
}

function decodeJ(word: number): number {
  const value: number = (((word >>> 31) & 1) << 20) |
    (((word >>> 12) & 0xFF) << 12) |
    (((word >>> 20) & 1) << 11) |
    (((word >>> 21) & 0x3FF) << 1);
  return signExtend(value, 21);
}

function unknownWord(word: number): string {
  return '.word 0x' + hex32(word);
}

export class SocDisassembler {
  static disassemble(word: number): string {
    return SocDisassembler.disassembleAt(word, 0, false);
  }

  static disassembleAt(word: number, pc: number, abiNames: boolean = false): string {
    const opcode: number = word & 0x7F;
    const rd: number = (word >>> 7) & 0x1F;
    const funct3: number = (word >>> 12) & 7;
    const rs1: number = (word >>> 15) & 0x1F;
    const rs2: number = (word >>> 20) & 0x1F;
    const funct7: number = (word >>> 25) & 0x7F;

    switch (opcode) {
      case SOC_OPCODE_LUI:
      case SOC_OPCODE_AUIPC: {
        const mnemonic: string = opcode === SOC_OPCODE_LUI ? 'lui' : 'auipc';
        const imm20: number = (word >>> 12) & 0xFFFFF;
        return mnemonic + ' ' + reg(rd, abiNames) + ', 0x' + imm20.toString(16).toUpperCase();
      }
      case SOC_OPCODE_JAL: {
        const offset: number = decodeJ(word);
        return 'jal ' + reg(rd, abiNames) + ', 0x' + hex32(pc + offset);
      }
      case SOC_OPCODE_JALR: {
        if (funct3 !== 0) {
          break;
        }
        const imm: number = signExtend(word >>> 20, 12);
        return 'jalr ' + reg(rd, abiNames) + ', ' + imm + '(' + reg(rs1, abiNames) + ')';
      }
      case SOC_OPCODE_BRANCH: {
        let mnemonic: string;
        if (funct3 === 0) {
          mnemonic = 'beq';
        } else if (funct3 === 1) {
          mnemonic = 'bne';
        } else if (funct3 === 4) {
          mnemonic = 'blt';
        } else if (funct3 === 5) {
          mnemonic = 'bge';
        } else if (funct3 === 6) {
          mnemonic = 'bltu';
        } else if (funct3 === 7) {
          mnemonic = 'bgeu';
        } else {
          return unknownWord(word);
        }
        const offset: number = decodeB(word);
        return mnemonic + ' ' + reg(rs1, abiNames) + ', ' + reg(rs2, abiNames) +
          ', 0x' + hex32(pc + offset);
      }
      case SOC_OPCODE_LOAD: {
        let mnemonic: string;
        if (funct3 === 0) {
          mnemonic = 'lb';
        } else if (funct3 === 1) {
          mnemonic = 'lh';
        } else if (funct3 === 2) {
          mnemonic = 'lw';
        } else if (funct3 === 4) {
          mnemonic = 'lbu';
        } else if (funct3 === 5) {
          mnemonic = 'lhu';
        } else {
          return unknownWord(word);
        }
        const imm: number = signExtend(word >>> 20, 12);
        return mnemonic + ' ' + reg(rd, abiNames) + ', ' + imm + '(' + reg(rs1, abiNames) + ')';
      }
      case SOC_OPCODE_STORE: {
        let mnemonic: string;
        if (funct3 === 0) {
          mnemonic = 'sb';
        } else if (funct3 === 1) {
          mnemonic = 'sh';
        } else if (funct3 === 2) {
          mnemonic = 'sw';
        } else {
          return unknownWord(word);
        }
        const imm: number = decodeS(word);
        return mnemonic + ' ' + reg(rs2, abiNames) + ', ' + imm + '(' + reg(rs1, abiNames) + ')';
      }
      case SOC_OPCODE_OP_IMM: {
        if (funct3 === 1 || funct3 === 5) {
          const info: SocInstructionInfo | undefined =
            SocInstructionSet.lookupEncoding(opcode, funct3, funct7);
          if (info === undefined) {
            return unknownWord(word);
          }
          const shamt: number = (word >>> 20) & 0x1F;
          return info.mnemonic + ' ' + reg(rd, abiNames) + ', ' + reg(rs1, abiNames) +
            ', ' + shamt;
        }
        const info: SocInstructionInfo | undefined =
          SocInstructionSet.lookupEncoding(opcode, funct3, 0);
        if (info === undefined) {
          return unknownWord(word);
        }
        const imm: number = signExtend(word >>> 20, 12);
        return info.mnemonic + ' ' + reg(rd, abiNames) + ', ' + reg(rs1, abiNames) +
          ', ' + imm;
      }
      case SOC_OPCODE_OP: {
        const info: SocInstructionInfo | undefined =
          SocInstructionSet.lookupEncoding(opcode, funct3, funct7);
        if (info === undefined) {
          return unknownWord(word);
        }
        return info.mnemonic + ' ' + reg(rd, abiNames) + ', ' + reg(rs1, abiNames) +
          ', ' + reg(rs2, abiNames);
      }
      case SOC_OPCODE_MISC_MEM: {
        if (funct3 === 0) {
          return 'fence';
        }
        if (funct3 === 1) {
          return 'fence.i';
        }
        return unknownWord(word);
      }
      case SOC_OPCODE_SYSTEM: {
        if (funct3 === 0) {
          if (word === 0x00000073) {
            return 'ecall';
          }
          if (word === 0x00100073) {
            return 'ebreak';
          }
          if (word === 0x30200073) {
            return 'mret';
          }
          if (word === 0x10500073) {
            return 'wfi';
          }
          return unknownWord(word);
        }
        if (funct3 === 1 || funct3 === 2 || funct3 === 3) {
          const mnemonic: string = funct3 === 1 ? 'csrrw' :
            (funct3 === 2 ? 'csrrs' : 'csrrc');
          const csrAddress: number = (word >>> 20) & 0xFFF;
          return mnemonic + ' ' + reg(rd, abiNames) + ', 0x' + hex3(csrAddress) +
            ', ' + reg(rs1, abiNames);
        }
        if (funct3 === 5 || funct3 === 6 || funct3 === 7) {
          const mnemonic: string = funct3 === 5 ? 'csrrwi' :
            (funct3 === 6 ? 'csrrsi' : 'csrrci');
          const csrAddress: number = (word >>> 20) & 0xFFF;
          return mnemonic + ' ' + reg(rd, abiNames) + ', 0x' + hex3(csrAddress) +
            ', ' + rs1;
        }
        break;
      }
      default:
        break;
    }
    return unknownWord(word);
  }

  static formatListing(origin: number, words: number[]): string {
    let builder: string = '';
    for (let i: number = 0; i < words.length; i++) {
      const address: number = origin + i * 4;
      const wordText: string = hex32(words[i]);
      const mnemonic: string = SocDisassembler.disassembleAt(words[i], address, false);
      builder += hex32(address) + ': ' + wordText + '  ' + mnemonic + '\n';
    }
    return builder;
  }

  static formatResultListing(result: SocAssemblyResult): string {
    if (result === null || result === undefined) {
      return '';
    }
    return SocDisassembler.formatResultInternal(result, false);
  }

  static formatListingWithSource(result: SocAssemblyResult): string {
    if (result === null || result === undefined) {
      return '';
    }
    return SocDisassembler.formatResultInternal(result, true);
  }

  private static formatResultInternal(result: SocAssemblyResult, withSource: boolean): string {
    const labels: Map<string, number> = result.labels();
    const labelsByAddress: Map<number, string> = new Map<number, string>();
    labels.forEach((value: number, key: string): void => {
      const existing: string | undefined = labelsByAddress.get(value);
      labelsByAddress.set(value, existing === undefined ? key + ':' : existing + ' ' + key + ':');
    });
    const lineMap: SocLineMapEntry[] = result.lineMap();
    const origin: number = result.origin();
    const words: number[] = result.words();
    let builder: string = '';
    for (let i: number = 0; i < words.length; i++) {
      const address: number = origin + i * 4;
      const labelText: string | undefined = labelsByAddress.get(address);
      if (labelText !== undefined) {
        builder += labelText + '\n';
      }
      let textLine: string = hex32(address) + ': ' + hex32(words[i]) + '  ' +
        SocDisassembler.disassembleAt(words[i], address, false);
      if (withSource) {
        for (let m: number = 0; m < lineMap.length; m++) {
          const entry: SocLineMapEntry = lineMap[m];
          if (address >= entry.address && address < entry.address + entry.length) {
            textLine += '  ; line ' + entry.line;
            break;
          }
        }
      }
      builder += textLine + '\n';
    }
    return builder;
  }

  static disassembleProgram(origin: number, words: number[]): string {
    let builder: string = '';
    for (let i: number = 0; i < words.length; i++) {
      const address: number = origin + i * 4;
      builder += SocDisassembler.disassembleAt(words[i], address, false) + '\n';
    }
    return builder;
  }
}
