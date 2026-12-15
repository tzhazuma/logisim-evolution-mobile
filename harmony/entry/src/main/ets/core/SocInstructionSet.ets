/**
 * RV32IM instruction-set metadata for the SoC RISC-V simulator
 * ({@link Rv32imState} in SocComponents.ets).
 *
 * Encoding matches the standard RV32IM base ISA decoded by Rv32imState:
 * 32-bit little-endian instruction words, 32 general registers (x0..x31,
 * x0 hard-wired to zero), R/I/S/B/U/J formats plus SYSTEM/CSR and the M
 * extension. Opcodes/funct fields mirror SocComponents.ets exactly.
 */

export enum SocFormat {
  R = 'R',
  I = 'I',
  SHIFT = 'SHIFT',
  S = 'S',
  B = 'B',
  U = 'U',
  J = 'J',
  SYSTEM = 'SYSTEM',
  CSR = 'CSR',
  CSR_I = 'CSR_I'
}

export const SOC_OPCODE_LOAD: number = 0x03;
export const SOC_OPCODE_MISC_MEM: number = 0x0F;
export const SOC_OPCODE_OP_IMM: number = 0x13;
export const SOC_OPCODE_AUIPC: number = 0x17;
export const SOC_OPCODE_STORE: number = 0x23;
export const SOC_OPCODE_OP: number = 0x33;
export const SOC_OPCODE_LUI: number = 0x37;
export const SOC_OPCODE_BRANCH: number = 0x63;
export const SOC_OPCODE_JALR: number = 0x67;
export const SOC_OPCODE_JAL: number = 0x6F;
export const SOC_OPCODE_SYSTEM: number = 0x73;

export class SocInstructionInfo {
  readonly mnemonic: string;
  readonly format: SocFormat;
  readonly opcode: number;
  readonly funct3: number;
  readonly funct7: number;

  constructor(mnemonic: string, format: SocFormat, opcode: number,
    funct3: number, funct7: number) {
    this.mnemonic = mnemonic;
    this.format = format;
    this.opcode = opcode;
    this.funct3 = funct3;
    this.funct7 = funct7;
  }

  isMulDiv(): boolean {
    return this.opcode === SOC_OPCODE_OP && this.funct7 === 0x01;
  }

  toString(): string {
    return this.mnemonic + ': opcode=0x' + this.opcode.toString(16) +
      ' funct3=' + this.funct3 + ' funct7=0x' + this.funct7.toString(16);
  }
}

const ABI_NAMES: string[] = [
  'zero', 'ra', 'sp', 'gp', 'tp', 't0', 't1', 't2',
  's0', 's1', 'a0', 'a1', 'a2', 'a3', 'a4', 'a5',
  'a6', 'a7', 's2', 's3', 's4', 's5', 's6', 's7',
  's8', 's9', 's10', 's11', 't3', 't4', 't5', 't6'
];

function encodingKey(opcode: number, funct3: number, funct7: number): string {
  return opcode + ':' + funct3 + ':' + funct7;
}

function buildInstructionTable(): Map<string, SocInstructionInfo> {
  const table: Map<string, SocInstructionInfo> = new Map<string, SocInstructionInfo>();
  const add = (mnemonic: string, format: SocFormat, opcode: number,
    funct3: number, funct7: number): void => {
    table.set(mnemonic, new SocInstructionInfo(mnemonic, format, opcode, funct3, funct7));
  };
  add('lui', SocFormat.U, SOC_OPCODE_LUI, 0, 0);
  add('auipc', SocFormat.U, SOC_OPCODE_AUIPC, 0, 0);
  add('jal', SocFormat.J, SOC_OPCODE_JAL, 0, 0);
  add('jalr', SocFormat.I, SOC_OPCODE_JALR, 0, 0);
  add('beq', SocFormat.B, SOC_OPCODE_BRANCH, 0, 0);
  add('bne', SocFormat.B, SOC_OPCODE_BRANCH, 1, 0);
  add('blt', SocFormat.B, SOC_OPCODE_BRANCH, 4, 0);
  add('bge', SocFormat.B, SOC_OPCODE_BRANCH, 5, 0);
  add('bltu', SocFormat.B, SOC_OPCODE_BRANCH, 6, 0);
  add('bgeu', SocFormat.B, SOC_OPCODE_BRANCH, 7, 0);
  add('lb', SocFormat.I, SOC_OPCODE_LOAD, 0, 0);
  add('lh', SocFormat.I, SOC_OPCODE_LOAD, 1, 0);
  add('lw', SocFormat.I, SOC_OPCODE_LOAD, 2, 0);
  add('lbu', SocFormat.I, SOC_OPCODE_LOAD, 4, 0);
  add('lhu', SocFormat.I, SOC_OPCODE_LOAD, 5, 0);
  add('sb', SocFormat.S, SOC_OPCODE_STORE, 0, 0);
  add('sh', SocFormat.S, SOC_OPCODE_STORE, 1, 0);
  add('sw', SocFormat.S, SOC_OPCODE_STORE, 2, 0);
  add('addi', SocFormat.I, SOC_OPCODE_OP_IMM, 0, 0);
  add('slti', SocFormat.I, SOC_OPCODE_OP_IMM, 2, 0);
  add('sltiu', SocFormat.I, SOC_OPCODE_OP_IMM, 3, 0);
  add('xori', SocFormat.I, SOC_OPCODE_OP_IMM, 4, 0);
  add('ori', SocFormat.I, SOC_OPCODE_OP_IMM, 6, 0);
  add('andi', SocFormat.I, SOC_OPCODE_OP_IMM, 7, 0);
  add('slli', SocFormat.SHIFT, SOC_OPCODE_OP_IMM, 1, 0);
  add('srli', SocFormat.SHIFT, SOC_OPCODE_OP_IMM, 5, 0);
  add('srai', SocFormat.SHIFT, SOC_OPCODE_OP_IMM, 5, 0x20);
  add('add', SocFormat.R, SOC_OPCODE_OP, 0, 0);
  add('sub', SocFormat.R, SOC_OPCODE_OP, 0, 0x20);
  add('sll', SocFormat.R, SOC_OPCODE_OP, 1, 0);
  add('slt', SocFormat.R, SOC_OPCODE_OP, 2, 0);
  add('sltu', SocFormat.R, SOC_OPCODE_OP, 3, 0);
  add('xor', SocFormat.R, SOC_OPCODE_OP, 4, 0);
  add('srl', SocFormat.R, SOC_OPCODE_OP, 5, 0);
  add('sra', SocFormat.R, SOC_OPCODE_OP, 5, 0x20);
  add('or', SocFormat.R, SOC_OPCODE_OP, 6, 0);
  add('and', SocFormat.R, SOC_OPCODE_OP, 7, 0);
  add('mul', SocFormat.R, SOC_OPCODE_OP, 0, 0x01);
  add('mulh', SocFormat.R, SOC_OPCODE_OP, 1, 0x01);
  add('mulhsu', SocFormat.R, SOC_OPCODE_OP, 2, 0x01);
  add('mulhu', SocFormat.R, SOC_OPCODE_OP, 3, 0x01);
  add('div', SocFormat.R, SOC_OPCODE_OP, 4, 0x01);
  add('divu', SocFormat.R, SOC_OPCODE_OP, 5, 0x01);
  add('rem', SocFormat.R, SOC_OPCODE_OP, 6, 0x01);
  add('remu', SocFormat.R, SOC_OPCODE_OP, 7, 0x01);
  add('fence', SocFormat.SYSTEM, SOC_OPCODE_MISC_MEM, 0, 0);
  add('fence.i', SocFormat.SYSTEM, SOC_OPCODE_MISC_MEM, 1, 0);
  add('ecall', SocFormat.SYSTEM, SOC_OPCODE_SYSTEM, 0, 0);
  add('ebreak', SocFormat.SYSTEM, SOC_OPCODE_SYSTEM, 0, 0);
  add('mret', SocFormat.SYSTEM, SOC_OPCODE_SYSTEM, 0, 0);
  add('wfi', SocFormat.SYSTEM, SOC_OPCODE_SYSTEM, 0, 0);
  add('csrrw', SocFormat.CSR, SOC_OPCODE_SYSTEM, 1, 0);
  add('csrrs', SocFormat.CSR, SOC_OPCODE_SYSTEM, 2, 0);
  add('csrrc', SocFormat.CSR, SOC_OPCODE_SYSTEM, 3, 0);
  add('csrrwi', SocFormat.CSR_I, SOC_OPCODE_SYSTEM, 5, 0);
  add('csrrsi', SocFormat.CSR_I, SOC_OPCODE_SYSTEM, 6, 0);
  add('csrrci', SocFormat.CSR_I, SOC_OPCODE_SYSTEM, 7, 0);
  return table;
}

function buildEncodingTable(): Map<string, SocInstructionInfo> {
  const source: Map<string, SocInstructionInfo> = buildInstructionTable();
  const result: Map<string, SocInstructionInfo> = new Map<string, SocInstructionInfo>();
  source.forEach((info: SocInstructionInfo): void => {
    if (info.format !== SocFormat.SYSTEM && info.format !== SocFormat.CSR &&
      info.format !== SocFormat.CSR_I) {
      let key: string;
      if (info.format === SocFormat.R || info.format === SocFormat.SHIFT) {
        key = encodingKey(info.opcode, info.funct3, info.funct7);
      } else {
        key = encodingKey(info.opcode, info.funct3, 0);
      }
      if (!result.has(key)) {
        result.set(key, info);
      }
      if (info.format === SocFormat.R && info.funct7 !== 0) {
        result.set(encodingKey(info.opcode, info.funct3, info.funct7), info);
      }
    }
  });
  // Ensure R-type with funct7=0 wins over M-extension only when funct7 matches.
  source.forEach((info: SocInstructionInfo): void => {
    if (info.format === SocFormat.R) {
      const key: string = encodingKey(info.opcode, info.funct3, info.funct7);
      result.set(key, info);
    }
    if (info.format === SocFormat.SHIFT) {
      const key: string = encodingKey(info.opcode, info.funct3, info.funct7);
      result.set(key, info);
    }
  });
  return result;
}

function buildPseudoTable(): Map<string, string> {
  const table: Map<string, string> = new Map<string, string>();
  table.set('li', 'load 32-bit immediate: addi rd, x0, imm (fits 12-bit) or lui+addi');
  table.set('la', 'load address: auipc rd, %pcrel_hi(sym); addi rd, rd, %pcrel_lo');
  table.set('mv', 'addi rd, rs, 0');
  table.set('nop', 'addi x0, x0, 0');
  table.set('j', 'jal x0, target');
  table.set('jr', 'jalr x0, 0(rs)');
  table.set('ret', 'jalr x0, 0(ra)');
  table.set('call', 'auipc ra, %pcrel_hi(sym); jalr ra, ra, %pcrel_lo');
  table.set('tail', 'auipc t1, %pcrel_hi(sym); jalr x0, t1, %pcrel_lo');
  table.set('not', 'xori rd, rs, -1');
  table.set('neg', 'sub rd, x0, rs');
  table.set('seqz', 'sltiu rd, rs, 1');
  table.set('snez', 'sltu rd, x0, rs');
  table.set('sltz', 'slt rd, rs, x0');
  table.set('sgtz', 'slt rd, x0, rs');
  table.set('beqz', 'beq rs, x0, target');
  table.set('bnez', 'bne rs, x0, target');
  table.set('blez', 'bge x0, rs, target');
  table.set('bgez', 'bge rs, x0, target');
  table.set('bltz', 'blt rs, x0, target');
  table.set('bgtz', 'blt x0, rs, target');
  table.set('bgt', 'blt rs2, rs1, target');
  table.set('ble', 'bge rs2, rs1, target');
  table.set('bgtu', 'bltu rs2, rs1, target');
  table.set('bleu', 'bgeu rs2, rs1, target');
  table.set('csrr', 'csrrs rd, csr, x0');
  table.set('csrw', 'csrrw x0, csr, rs');
  table.set('csrs', 'csrrs x0, csr, rs');
  table.set('csrc', 'csrrc x0, csr, rs');
  table.set('csrwi', 'csrrwi x0, csr, uimm');
  table.set('csrsi', 'csrrsi x0, csr, uimm');
  table.set('csrci', 'csrrci x0, csr, uimm');
  return table;
}

function buildCsrTable(): Map<string, number> {
  const table: Map<string, number> = new Map<string, number>();
  table.set('mstatus', 0x300);
  table.set('misa', 0x301);
  table.set('medeleg', 0x302);
  table.set('mideleg', 0x303);
  table.set('mie', 0x304);
  table.set('mtvec', 0x305);
  table.set('mcounteren', 0x306);
  table.set('mscratch', 0x340);
  table.set('mepc', 0x341);
  table.set('mcause', 0x342);
  table.set('mtval', 0x343);
  table.set('mip', 0x344);
  table.set('mcycle', 0xB00);
  table.set('minstret', 0xB02);
  table.set('mvendorid', 0xF11);
  table.set('marchid', 0xF12);
  table.set('mimpid', 0xF13);
  table.set('mhartid', 0xF14);
  return table;
}

const INSTRUCTION_TABLE: Map<string, SocInstructionInfo> = buildInstructionTable();
const ENCODING_TABLE: Map<string, SocInstructionInfo> = buildEncodingTable();
const PSEUDO_TABLE: Map<string, string> = buildPseudoTable();
const CSR_TABLE: Map<string, number> = buildCsrTable();

export class SocInstructionSet {
  static readonly XLEN: number = 32;
  static readonly REGISTER_COUNT: number = 32;
  static readonly INSTRUCTION_BYTES: number = 4;
  static readonly OPCODE_LOAD: number = SOC_OPCODE_LOAD;
  static readonly OPCODE_MISC_MEM: number = SOC_OPCODE_MISC_MEM;
  static readonly OPCODE_OP_IMM: number = SOC_OPCODE_OP_IMM;
  static readonly OPCODE_AUIPC: number = SOC_OPCODE_AUIPC;
  static readonly OPCODE_STORE: number = SOC_OPCODE_STORE;
  static readonly OPCODE_OP: number = SOC_OPCODE_OP;
  static readonly OPCODE_LUI: number = SOC_OPCODE_LUI;
  static readonly OPCODE_BRANCH: number = SOC_OPCODE_BRANCH;
  static readonly OPCODE_JALR: number = SOC_OPCODE_JALR;
  static readonly OPCODE_JAL: number = SOC_OPCODE_JAL;
  static readonly OPCODE_SYSTEM: number = SOC_OPCODE_SYSTEM;

  static lookup(mnemonic: string): SocInstructionInfo | undefined {
    if (mnemonic === null || mnemonic === undefined) {
      return undefined;
    }
    return INSTRUCTION_TABLE.get(mnemonic.toLowerCase());
  }

  static lookupEncoding(opcode: number, funct3: number, funct7: number): SocInstructionInfo | undefined {
    return ENCODING_TABLE.get(encodingKey(opcode, funct3, funct7));
  }

  static isPseudo(mnemonic: string): boolean {
    return mnemonic !== null && mnemonic !== undefined &&
      PSEUDO_TABLE.has(mnemonic.toLowerCase());
  }

  static opcodeTable(): Map<string, SocInstructionInfo> {
    return new Map<string, SocInstructionInfo>(INSTRUCTION_TABLE);
  }

  static pseudoTable(): Map<string, string> {
    return new Map<string, string>(PSEUDO_TABLE);
  }

  static csrTable(): Map<string, number> {
    return new Map<string, number>(CSR_TABLE);
  }

  static instructionMnemonics(): string[] {
    return Array.from(INSTRUCTION_TABLE.keys());
  }

  static registerName(index: number): string {
    if (index < 0 || index >= 32) {
      throw new Error('Register index out of range: ' + index);
    }
    return ABI_NAMES[index];
  }

  /** Parses x0..x31 or an ABI alias; returns -1 when not a register name. */
  static tryParseRegister(token: string): number {
    if (token === null || token === undefined) {
      return -1;
    }
    const text: string = token.trim().toLowerCase();
    if (text.length < 2) {
      return -1;
    }
    if (text.charAt(0) === 'x') {
      const digits: string = text.substring(1);
      for (let i: number = 0; i < digits.length; i++) {
        const code: number = digits.charCodeAt(i);
        if (code < 48 || code > 57) {
          return -1;
        }
      }
      const value: number = Number.parseInt(digits, 10);
      if (!Number.isFinite(value) || value < 0 || value >= 32) {
        return -1;
      }
      return value;
    }
    if (text === 'fp') {
      return 8;
    }
    for (let i: number = 0; i < ABI_NAMES.length; i++) {
      if (ABI_NAMES[i] === text) {
        return i;
      }
    }
    return -1;
  }

  static parseRegister(token: string): number {
    const index: number = SocInstructionSet.tryParseRegister(token);
    if (index < 0) {
      throw new Error('Invalid register \'' + token + '\'');
    }
    return index;
  }

  static parseCsr(token: string): number {
    const text: string = token.trim().toLowerCase();
    const named: number | undefined = CSR_TABLE.get(text);
    if (named !== undefined) {
      return named;
    }
    let radix: number = 10;
    let digits: string = text;
    if (text.startsWith('0x')) {
      radix = 16;
      digits = text.substring(2);
    } else if (text.startsWith('0b')) {
      radix = 2;
      digits = text.substring(2);
    }
    if (digits.length === 0) {
      throw new Error('Invalid CSR \'' + token + '\'');
    }
    for (let i: number = 0; i < digits.length; i++) {
      if (radix === 10 ? (digits.charCodeAt(i) < 48 || digits.charCodeAt(i) > 57) :
        radix === 2 ? (digits.charCodeAt(i) < 48 || digits.charCodeAt(i) > 49) :
          !/^[0-9a-f]$/.test(digits.charAt(i))) {
        throw new Error('Invalid CSR \'' + token + '\'');
      }
    }
    const value: number = Number.parseInt(digits, radix);
    if (!Number.isFinite(value) || value < 0 || value > 0xFFF) {
      throw new Error('CSR out of range 0..0xFFF: ' + token);
    }
    return value;
  }
}
