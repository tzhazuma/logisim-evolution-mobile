package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * RV32IM instruction-set metadata for the SoC RISC-V simulator ({@link SocComponents.Rv32imState}).
 *
 * <p>The encoding is the standard RV32IM base ISA: 32-bit little-endian instruction words,
 * 32 general registers ({@code x0}..{@code x31}, {@code x0} hard-wired to zero), and the
 * classic R/I/S/B/U/J formats. The table below mirrors exactly the opcodes/funct fields
 * decoded by {@code SocComponents.Rv32imState#executeInstruction}.
 */
public final class SocInstructionSet {

    private SocInstructionSet() {
    }

    public static final int XLEN = 32;
    public static final int REGISTER_COUNT = 32;
    public static final int INSTRUCTION_BYTES = 4;

    public static final int OPCODE_LOAD = 0x03;
    public static final int OPCODE_LOAD_FP = 0x07;
    public static final int OPCODE_MISC_MEM = 0x0F;
    public static final int OPCODE_OP_IMM = 0x13;
    public static final int OPCODE_AUIPC = 0x17;
    public static final int OPCODE_OP_IMM_32 = 0x1B;
    public static final int OPCODE_STORE = 0x23;
    public static final int OPCODE_OP = 0x33;
    public static final int OPCODE_LUI = 0x37;
    public static final int OPCODE_BRANCH = 0x63;
    public static final int OPCODE_JALR = 0x67;
    public static final int OPCODE_JAL = 0x6F;
    public static final int OPCODE_SYSTEM = 0x73;

    /** Encoding format used by a base (non-pseudo) RV32IM instruction. */
    public enum Format {
        R, I, SHIFT, S, B, U, J, SYSTEM, CSR, CSR_I
    }

    /** One base instruction's encoding information. */
    public static final class Instruction {
        public final String mnemonic;
        public final Format format;
        public final int opcode;
        public final int funct3;
        public final int funct7;

        Instruction(String mnemonic, Format format, int opcode, int funct3, int funct7) {
            this.mnemonic = mnemonic;
            this.format = format;
            this.opcode = opcode;
            this.funct3 = funct3;
            this.funct7 = funct7;
        }

        public boolean isMulDiv() {
            return opcode == OPCODE_OP && funct7 == 0x01;
        }

        @Override
        public String toString() {
            return String.format(Locale.ROOT, "%s: opcode=0x%02X funct3=%d funct7=0x%02X (%s)",
                    mnemonic, opcode, funct3, funct7, format);
        }
    }

    private static final Map<String, Instruction> TABLE = new LinkedHashMap<>();
    private static final Map<String, Instruction> BY_ENCODING = new LinkedHashMap<>();
    private static final Map<String, String> PSEUDOS = new LinkedHashMap<>();
    private static final Map<String, Integer> CSR_NAMES = new LinkedHashMap<>();
    private static final String[] ABI_NAMES = {
        "zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2",
        "s0", "s1", "a0", "a1", "a2", "a3", "a4", "a5",
        "a6", "a7", "s2", "s3", "s4", "s5", "s6", "s7",
        "s8", "s9", "s10", "s11", "t3", "t4", "t5", "t6"
    };

    private static void add(String mnemonic, Format format, int opcode, int funct3, int funct7) {
        final Instruction instruction = new Instruction(mnemonic, format, opcode, funct3, funct7);
        TABLE.put(mnemonic, instruction);
        if (format != Format.SYSTEM && format != Format.CSR && format != Format.CSR_I) {
            final String key = encodingKey(opcode, funct3, funct7);
            BY_ENCODING.putIfAbsent(key, instruction);
        }
    }

    private static String encodingKey(int opcode, int funct3, int funct7) {
        return opcode + ":" + funct3 + ":" + funct7;
    }

    static {
        // U-type
        add("lui", Format.U, OPCODE_LUI, 0, 0);
        add("auipc", Format.U, OPCODE_AUIPC, 0, 0);
        // J-type / I-type jump
        add("jal", Format.J, OPCODE_JAL, 0, 0);
        add("jalr", Format.I, OPCODE_JALR, 0, 0);
        // B-type
        add("beq", Format.B, OPCODE_BRANCH, 0, 0);
        add("bne", Format.B, OPCODE_BRANCH, 1, 0);
        add("blt", Format.B, OPCODE_BRANCH, 4, 0);
        add("bge", Format.B, OPCODE_BRANCH, 5, 0);
        add("bltu", Format.B, OPCODE_BRANCH, 6, 0);
        add("bgeu", Format.B, OPCODE_BRANCH, 7, 0);
        // Loads
        add("lb", Format.I, OPCODE_LOAD, 0, 0);
        add("lh", Format.I, OPCODE_LOAD, 1, 0);
        add("lw", Format.I, OPCODE_LOAD, 2, 0);
        add("lbu", Format.I, OPCODE_LOAD, 4, 0);
        add("lhu", Format.I, OPCODE_LOAD, 5, 0);
        // Stores
        add("sb", Format.S, OPCODE_STORE, 0, 0);
        add("sh", Format.S, OPCODE_STORE, 1, 0);
        add("sw", Format.S, OPCODE_STORE, 2, 0);
        // OP-IMM
        add("addi", Format.I, OPCODE_OP_IMM, 0, 0);
        add("slti", Format.I, OPCODE_OP_IMM, 2, 0);
        add("sltiu", Format.I, OPCODE_OP_IMM, 3, 0);
        add("xori", Format.I, OPCODE_OP_IMM, 4, 0);
        add("ori", Format.I, OPCODE_OP_IMM, 6, 0);
        add("andi", Format.I, OPCODE_OP_IMM, 7, 0);
        add("slli", Format.SHIFT, OPCODE_OP_IMM, 1, 0);
        add("srli", Format.SHIFT, OPCODE_OP_IMM, 5, 0);
        add("srai", Format.SHIFT, OPCODE_OP_IMM, 5, 0x20);
        // OP (base + M extension)
        add("add", Format.R, OPCODE_OP, 0, 0);
        add("sub", Format.R, OPCODE_OP, 0, 0x20);
        add("sll", Format.R, OPCODE_OP, 1, 0);
        add("slt", Format.R, OPCODE_OP, 2, 0);
        add("sltu", Format.R, OPCODE_OP, 3, 0);
        add("xor", Format.R, OPCODE_OP, 4, 0);
        add("srl", Format.R, OPCODE_OP, 5, 0);
        add("sra", Format.R, OPCODE_OP, 5, 0x20);
        add("or", Format.R, OPCODE_OP, 6, 0);
        add("and", Format.R, OPCODE_OP, 7, 0);
        add("mul", Format.R, OPCODE_OP, 0, 0x01);
        add("mulh", Format.R, OPCODE_OP, 1, 0x01);
        add("mulhsu", Format.R, OPCODE_OP, 2, 0x01);
        add("mulhu", Format.R, OPCODE_OP, 3, 0x01);
        add("div", Format.R, OPCODE_OP, 4, 0x01);
        add("divu", Format.R, OPCODE_OP, 5, 0x01);
        add("rem", Format.R, OPCODE_OP, 6, 0x01);
        add("remu", Format.R, OPCODE_OP, 7, 0x01);
        // MISC-MEM / SYSTEM
        add("fence", Format.SYSTEM, OPCODE_MISC_MEM, 0, 0);
        add("fence.i", Format.SYSTEM, OPCODE_MISC_MEM, 1, 0);
        add("ecall", Format.SYSTEM, OPCODE_SYSTEM, 0, 0);
        add("ebreak", Format.SYSTEM, OPCODE_SYSTEM, 0, 0);
        add("mret", Format.SYSTEM, OPCODE_SYSTEM, 0, 0);
        add("wfi", Format.SYSTEM, OPCODE_SYSTEM, 0, 0);
        add("csrrw", Format.CSR, OPCODE_SYSTEM, 1, 0);
        add("csrrs", Format.CSR, OPCODE_SYSTEM, 2, 0);
        add("csrrc", Format.CSR, OPCODE_SYSTEM, 3, 0);
        add("csrrwi", Format.CSR_I, OPCODE_SYSTEM, 5, 0);
        add("csrrsi", Format.CSR_I, OPCODE_SYSTEM, 6, 0);
        add("csrrci", Format.CSR_I, OPCODE_SYSTEM, 7, 0);

        // Pseudo-instructions and their canonical expansions.
        PSEUDOS.put("li", "load 32-bit immediate: addi rd, x0, imm (fits 12-bit) or lui+addi");
        PSEUDOS.put("la", "load address: auipc rd, %pcrel_hi(sym); addi rd, rd, %pcrel_lo");
        PSEUDOS.put("mv", "addi rd, rs, 0");
        PSEUDOS.put("nop", "addi x0, x0, 0");
        PSEUDOS.put("j", "jal x0, target");
        PSEUDOS.put("jr", "jalr x0, 0(rs)");
        PSEUDOS.put("ret", "jalr x0, 0(ra)");
        PSEUDOS.put("call", "auipc ra, %pcrel_hi(sym); jalr ra, ra, %pcrel_lo");
        PSEUDOS.put("tail", "auipc t1, %pcrel_hi(sym); jalr x0, t1, %pcrel_lo");
        PSEUDOS.put("not", "xori rd, rs, -1");
        PSEUDOS.put("neg", "sub rd, x0, rs");
        PSEUDOS.put("seqz", "sltiu rd, rs, 1");
        PSEUDOS.put("snez", "sltu rd, x0, rs");
        PSEUDOS.put("sltz", "slt rd, rs, x0");
        PSEUDOS.put("sgtz", "slt rd, x0, rs");
        PSEUDOS.put("beqz", "beq rs, x0, target");
        PSEUDOS.put("bnez", "bne rs, x0, target");
        PSEUDOS.put("blez", "bge x0, rs, target");
        PSEUDOS.put("bgez", "bge rs, x0, target");
        PSEUDOS.put("bltz", "blt rs, x0, target");
        PSEUDOS.put("bgtz", "blt x0, rs, target");
        PSEUDOS.put("bgt", "blt rs2, rs1, target");
        PSEUDOS.put("ble", "bge rs2, rs1, target");
        PSEUDOS.put("bgtu", "bltu rs2, rs1, target");
        PSEUDOS.put("bleu", "bgeu rs2, rs1, target");
        PSEUDOS.put("csrr", "csrrs rd, csr, x0");
        PSEUDOS.put("csrw", "csrrw x0, csr, rs");
        PSEUDOS.put("csrs", "csrrs x0, csr, rs");
        PSEUDOS.put("csrc", "csrrc x0, csr, rs");
        PSEUDOS.put("csrwi", "csrrwi x0, csr, uimm");
        PSEUDOS.put("csrsi", "csrrsi x0, csr, uimm");
        PSEUDOS.put("csrci", "csrrci x0, csr, uimm");

        CSR_NAMES.put("mstatus", 0x300);
        CSR_NAMES.put("misa", 0x301);
        CSR_NAMES.put("medeleg", 0x302);
        CSR_NAMES.put("mideleg", 0x303);
        CSR_NAMES.put("mie", 0x304);
        CSR_NAMES.put("mtvec", 0x305);
        CSR_NAMES.put("mcounteren", 0x306);
        CSR_NAMES.put("mscratch", 0x340);
        CSR_NAMES.put("mepc", 0x341);
        CSR_NAMES.put("mcause", 0x342);
        CSR_NAMES.put("mtval", 0x343);
        CSR_NAMES.put("mip", 0x344);
        CSR_NAMES.put("mcycle", 0xB00);
        CSR_NAMES.put("minstret", 0xB02);
        CSR_NAMES.put("mvendorid", 0xF11);
        CSR_NAMES.put("marchid", 0xF12);
        CSR_NAMES.put("mimpid", 0xF13);
        CSR_NAMES.put("mhartid", 0xF14);
    }

    public static Instruction lookup(String mnemonic) {
        return mnemonic == null ? null : TABLE.get(mnemonic.toLowerCase(Locale.ROOT));
    }

    public static Instruction lookupEncoding(int opcode, int funct3, int funct7) {
        return BY_ENCODING.get(encodingKey(opcode, funct3, funct7));
    }

    public static boolean isPseudo(String mnemonic) {
        return mnemonic != null && PSEUDOS.containsKey(mnemonic.toLowerCase(Locale.ROOT));
    }

    public static Map<String, Instruction> opcodeTable() {
        return Collections.unmodifiableMap(TABLE);
    }

    public static Map<String, String> pseudoTable() {
        return Collections.unmodifiableMap(PSEUDOS);
    }

    public static Map<String, Integer> csrTable() {
        return Collections.unmodifiableMap(CSR_NAMES);
    }

    public static List<String> instructionMnemonics() {
        return new ArrayList<>(TABLE.keySet());
    }

    public static String registerName(int index) {
        if (index < 0 || index >= 32) {
            throw new IllegalArgumentException("Register index out of range: " + index);
        }
        return ABI_NAMES[index];
    }

    /**
     * Parses {@code x0}..{@code x31} or an ABI alias ({@code zero}, {@code ra}, ...).
     * Returns -1 when the token is not a register name.
     */
    public static int tryParseRegister(String token) {
        if (token == null) {
            return -1;
        }
        final String text = token.trim().toLowerCase(Locale.ROOT);
        if (text.length() < 2) {
            return -1;
        }
        if (text.charAt(0) == 'x') {
            final String digits = text.substring(1);
            if (!digits.chars().allMatch(c -> c >= '0' && c <= '9')) {
                return -1;
            }
            final int value;
            try {
                value = Integer.parseInt(digits);
            } catch (NumberFormatException exception) {
                return -1;
            }
            return value >= 0 && value < 32 ? value : -1;
        }
        // fp is an alias for s0 (x8) and is accepted only in register positions.
        if ("fp".equals(text)) {
            return 8;
        }
        for (int i = 0; i < ABI_NAMES.length; i++) {
            if (ABI_NAMES[i].equals(text)) {
                return i;
            }
        }
        return -1;
    }

    public static int parseRegister(String token) {
        final int index = tryParseRegister(token);
        if (index < 0) {
            throw new IllegalArgumentException("Invalid register '" + token + "'");
        }
        return index;
    }

    public static int parseCsr(String token) {
        final String text = token.trim().toLowerCase(Locale.ROOT);
        final Integer named = CSR_NAMES.get(text);
        if (named != null) {
            return named;
        }
        final String digits;
        if (text.startsWith("0x")) {
            digits = text.substring(2);
        } else if (text.startsWith("0b")) {
            digits = text.substring(2);
        } else {
            digits = text;
        }
        final int radix = text.startsWith("0x") ? 16 : (text.startsWith("0b") ? 2 : 10);
        if (digits.isEmpty()) {
            throw new IllegalArgumentException("Invalid CSR '" + token + "'");
        }
        final int value;
        try {
            value = Integer.parseInt(digits, radix);
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid CSR '" + token + "'");
        }
        if (value < 0 || value > 0xFFF) {
            throw new IllegalArgumentException("CSR out of range 0..0xFFF: " + token);
        }
        return value;
    }
}
