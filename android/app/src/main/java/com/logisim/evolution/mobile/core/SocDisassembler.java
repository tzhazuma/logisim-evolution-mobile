package com.logisim.evolution.mobile.core;

import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;

/**
 * RV32IM disassembler and {@code .lss}-style listing generator for assembled SoC programs.
 * Decoding mirrors {@link SocInstructionSet} and {@link SocAssembler}.
 */
public final class SocDisassembler {

    private SocDisassembler() {
    }

    /** Disassembles one word using {@code pc = 0} for PC-relative targets. */
    public static String disassemble(int word) {
        return disassemble(word, 0);
    }

    /** Disassembles one word at {@code pc}; branch/jump targets are printed as absolute addresses. */
    public static String disassemble(int word, int pc) {
        return disassemble(word, pc, false);
    }

    /**
     * Disassembles one word at {@code pc}. When {@code abiNames} is true registers are printed
     * with their ABI alias ({@code ra}, {@code sp}, ...) instead of {@code xN}.
     */
    public static String disassemble(int word, int pc, boolean abiNames) {
        final int opcode = word & 0x7F;
        final int rd = (word >>> 7) & 0x1F;
        final int funct3 = (word >>> 12) & 7;
        final int rs1 = (word >>> 15) & 0x1F;
        final int rs2 = (word >>> 20) & 0x1F;
        final int funct7 = (word >>> 25) & 0x7F;

        switch (opcode) {
            case SocInstructionSet.OPCODE_LUI:
            case SocInstructionSet.OPCODE_AUIPC: {
                final String mnemonic = opcode == SocInstructionSet.OPCODE_LUI ? "lui" : "auipc";
                final int imm20 = (word >>> 12) & 0xFFFFF;
                return mnemonic + " " + reg(rd, abiNames) + ", 0x"
                        + Integer.toHexString(imm20).toUpperCase(Locale.ROOT);
            }
            case SocInstructionSet.OPCODE_JAL: {
                final int offset = decodeJ(word);
                return "jal " + reg(rd, abiNames) + ", 0x"
                        + hex32(pc + offset);
            }
            case SocInstructionSet.OPCODE_JALR: {
                if (funct3 != 0) {
                    break;
                }
                final int imm = signExtend(word >>> 20, 12);
                return "jalr " + reg(rd, abiNames) + ", " + imm + "(" + reg(rs1, abiNames) + ")";
            }
            case SocInstructionSet.OPCODE_BRANCH: {
                final String mnemonic;
                switch (funct3) {
                    case 0: mnemonic = "beq"; break;
                    case 1: mnemonic = "bne"; break;
                    case 4: mnemonic = "blt"; break;
                    case 5: mnemonic = "bge"; break;
                    case 6: mnemonic = "bltu"; break;
                    case 7: mnemonic = "bgeu"; break;
                    default: return unknown(word);
                }
                final int offset = decodeB(word);
                return mnemonic + " " + reg(rs1, abiNames) + ", " + reg(rs2, abiNames) + ", 0x"
                        + hex32(pc + offset);
            }
            case SocInstructionSet.OPCODE_LOAD: {
                final String mnemonic;
                switch (funct3) {
                    case 0: mnemonic = "lb"; break;
                    case 1: mnemonic = "lh"; break;
                    case 2: mnemonic = "lw"; break;
                    case 4: mnemonic = "lbu"; break;
                    case 5: mnemonic = "lhu"; break;
                    default: return unknown(word);
                }
                final int imm = signExtend(word >>> 20, 12);
                return mnemonic + " " + reg(rd, abiNames) + ", " + imm + "(" + reg(rs1, abiNames) + ")";
            }
            case SocInstructionSet.OPCODE_STORE: {
                final String mnemonic;
                switch (funct3) {
                    case 0: mnemonic = "sb"; break;
                    case 1: mnemonic = "sh"; break;
                    case 2: mnemonic = "sw"; break;
                    default: return unknown(word);
                }
                final int imm = decodeS(word);
                return mnemonic + " " + reg(rs2, abiNames) + ", " + imm + "(" + reg(rs1, abiNames) + ")";
            }
            case SocInstructionSet.OPCODE_OP_IMM: {
                if (funct3 == 1 || funct3 == 5) {
                    final SocInstructionSet.Instruction info =
                            SocInstructionSet.lookupEncoding(opcode, funct3, funct7);
                    if (info == null) {
                        return unknown(word);
                    }
                    final int shamt = (word >>> 20) & 0x1F;
                    return info.mnemonic + " " + reg(rd, abiNames) + ", " + reg(rs1, abiNames)
                            + ", " + shamt;
                }
                final SocInstructionSet.Instruction info =
                        SocInstructionSet.lookupEncoding(opcode, funct3, 0);
                if (info == null) {
                    return unknown(word);
                }
                final int imm = signExtend(word >>> 20, 12);
                return info.mnemonic + " " + reg(rd, abiNames) + ", " + reg(rs1, abiNames)
                        + ", " + imm;
            }
            case SocInstructionSet.OPCODE_OP: {
                final SocInstructionSet.Instruction info =
                        SocInstructionSet.lookupEncoding(opcode, funct3, funct7);
                if (info == null) {
                    return unknown(word);
                }
                return info.mnemonic + " " + reg(rd, abiNames) + ", " + reg(rs1, abiNames)
                        + ", " + reg(rs2, abiNames);
            }
            case SocInstructionSet.OPCODE_MISC_MEM: {
                if (funct3 == 0) {
                    return "fence";
                }
                if (funct3 == 1) {
                    return "fence.i";
                }
                return unknown(word);
            }
            case SocInstructionSet.OPCODE_SYSTEM: {
                if (funct3 == 0) {
                    switch (word) {
                        case 0x00000073: return "ecall";
                        case 0x00100073: return "ebreak";
                        case 0x30200073: return "mret";
                        case 0x10500073: return "wfi";
                        default: return unknown(word);
                    }
                }
                if (funct3 == 1 || funct3 == 2 || funct3 == 3) {
                    final String mnemonic = funct3 == 1 ? "csrrw" : (funct3 == 2 ? "csrrs" : "csrrc");
                    final int csr = (word >>> 20) & 0xFFF;
                    return mnemonic + " " + reg(rd, abiNames) + ", 0x" + hex3(csr)
                            + ", " + reg(rs1, abiNames);
                }
                if (funct3 == 5 || funct3 == 6 || funct3 == 7) {
                    final String mnemonic = funct3 == 5 ? "csrrwi"
                            : (funct3 == 6 ? "csrrsi" : "csrrci");
                    final int csr = (word >>> 20) & 0xFFF;
                    return mnemonic + " " + reg(rd, abiNames) + ", 0x" + hex3(csr)
                            + ", " + rs1;
                }
                break;
            }
            default:
                break;
        }
        return unknown(word);
    }

    private static String unknown(int word) {
        return ".word 0x" + hex32(word);
    }

    private static String reg(int index, boolean abiNames) {
        return abiNames ? SocInstructionSet.registerName(index) : "x" + index;
    }

    private static String hex32(int value) {
        return String.format(Locale.ROOT, "%08X", Integer.valueOf(value));
    }

    private static String hex3(int value) {
        return String.format(Locale.ROOT, "%03X", Integer.valueOf(value));
    }

    private static int signExtend(int value, int bits) {
        final int shift = 32 - bits;
        return (value << shift) >> shift;
    }

    private static int decodeS(int word) {
        final int value = ((word >>> 25) << 5) | ((word >>> 7) & 0x1F);
        return signExtend(value, 12);
    }

    private static int decodeB(int word) {
        final int value = (((word >>> 31) & 1) << 12)
                | (((word >>> 7) & 1) << 11)
                | (((word >>> 25) & 0x3F) << 5)
                | (((word >>> 8) & 0xF) << 1);
        return signExtend(value, 13);
    }

    private static int decodeJ(int word) {
        final int value = (((word >>> 31) & 1) << 20)
                | (((word >>> 12) & 0xFF) << 12)
                | (((word >>> 20) & 1) << 11)
                | (((word >>> 21) & 0x3FF) << 1);
        return signExtend(value, 21);
    }

    /** Formats a word image as an {@code .lss}-style listing (no source annotation). */
    public static String formatListing(int origin, int[] words) {
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < words.length; i++) {
            final int address = origin + i * 4;
            builder.append(String.format(Locale.ROOT, "%08X: %08X  %s%n",
                    address, words[i], disassemble(words[i], address)));
        }
        return builder.toString();
    }

    /** Formats the assembled image as an {@code .lss}-style listing with labels as comments. */
    public static String formatListing(SocAssembler.SocAssemblyResult result) {
        if (result == null) {
            return "";
        }
        return formatListing(result.origin(), result.words(), result.labels(), null);
    }

    /**
     * Formats the listing with {@code ; line N} source annotations derived from the assembler's
     * source line map (emitted bytes on the same source line share the annotation).
     */
    public static String formatListingWithSource(SocAssembler.SocAssemblyResult result) {
        if (result == null) {
            return "";
        }
        return formatListing(result.origin(), result.words(), result.labels(),
                result.lineMap().toArray(new SocAssembler.SocLineMapEntry[0]));
    }

    private static String formatListing(int origin, int[] words, Map<String, Integer> labels,
            SocAssembler.SocLineMapEntry[] lineMap) {
        final Map<Integer, StringBuilder> labelsByAddress = new TreeMap<>();
        if (labels != null) {
            for (final Map.Entry<String, Integer> entry : labels.entrySet()) {
                labelsByAddress.computeIfAbsent(entry.getValue(), key -> new StringBuilder())
                        .append(entry.getKey()).append(':');
            }
        }
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < words.length; i++) {
            final int address = origin + i * 4;
            final StringBuilder labelText = labelsByAddress.get(address);
            if (labelText != null) {
                builder.append(labelText).append('\n');
            }
            builder.append(String.format(Locale.ROOT, "%08X: %08X  %-28s",
                    address, words[i], disassemble(words[i], address)));
            if (lineMap != null) {
                for (final SocAssembler.SocLineMapEntry entry : lineMap) {
                    final int start = entry.address;
                    if (address >= start && address < start + entry.length) {
                        builder.append("  ; line ").append(entry.line);
                        break;
                    }
                }
            }
            builder.append('\n');
        }
        return builder.toString();
    }

    /** Disassembles a word image into one mnemonic line per word. */
    public static String disassembleProgram(int origin, int[] words) {
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < words.length; i++) {
            final int address = origin + i * 4;
            builder.append(disassemble(words[i], address)).append('\n');
        }
        return builder.toString();
    }
}
