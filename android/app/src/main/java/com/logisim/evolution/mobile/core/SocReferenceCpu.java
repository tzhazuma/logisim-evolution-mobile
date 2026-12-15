package com.logisim.evolution.mobile.core;

import java.util.Arrays;
import java.util.TreeMap;

/**
 * Deterministic reference interpreter for the RV32IM ISA used by the SoC RISC-V simulator.
 *
 * <p>It mirrors the instruction semantics of {@code SocComponents.Rv32imState} (32-bit registers,
 * little-endian byte-addressed memory, M-extension divide-by-zero rules, CSR read/modify/write)
 * but is self-contained: memory is a sparse byte map and missing bytes read as zero. This makes
 * it suitable for validating assembled programs on both Android and HarmonyOS without wiring up
 * a SoC bus.
 *
 * <p>Reference-execution conventions (documented divergence): {@code ecall} and {@code ebreak}
 * halt execution with {@link #exitReason()} {@code "ecall"} / {@code "ebreak"} instead of
 * jumping to {@code mtvec}, and unaligned data accesses are performed as little-endian byte
 * accesses rather than raising a misalignment exception. RV32IM has no arithmetic flags; branch
 * decisions are computed directly from register values and CSR/trap state is available through
 * {@link #csr(int)} / {@link #writeCsr(int, int)}.
 */
public final class SocReferenceCpu {

    private final int[] regs = new int[32];
    private final TreeMap<Integer, Integer> memory = new TreeMap<>();
    private final TreeMap<Integer, Integer> csrs = new TreeMap<>();
    private int pc;
    private int lastInstruction;
    private boolean halted;
    private String lastError = "";
    private String exitReason = "";
    private long stepCount;

    public SocReferenceCpu() {
        reset(0);
    }

    public SocReferenceCpu(int baseAddress, int[] words) {
        this();
        loadWords(baseAddress, words);
    }

    /** Clears registers and CSRs, keeps memory, and sets PC to {@code resetPc}. */
    public void reset(int resetPc) {
        Arrays.fill(regs, 0);
        csrs.clear();
        csrs.put(0x301, 0x40001100); // misa: RV32IM
        pc = resetPc;
        lastInstruction = 0;
        halted = false;
        lastError = "";
        exitReason = "";
        stepCount = 0;
    }

    public void loadWords(int baseAddress, int[] words) {
        for (int i = 0; i < words.length; i++) {
            writeWord(baseAddress + i * 4, words[i]);
        }
    }

    public int readByte(int address) {
        final Integer value = memory.get(address);
        return value == null ? 0 : value & 0xFF;
    }

    public void writeByte(int address, int value) {
        memory.put(address, value & 0xFF);
    }

    public int readHalf(int address) {
        return readByte(address) | (readByte(address + 1) << 8);
    }

    public void writeHalf(int address, int value) {
        writeByte(address, value);
        writeByte(address + 1, value >>> 8);
    }

    public int readWord(int address) {
        return readByte(address) | (readByte(address + 1) << 8)
                | (readByte(address + 2) << 16) | (readByte(address + 3) << 24);
    }

    public void writeWord(int address, int value) {
        writeByte(address, value);
        writeByte(address + 1, value >>> 8);
        writeByte(address + 2, value >>> 16);
        writeByte(address + 3, value >>> 24);
    }

    public int reg(int index) {
        return index <= 0 || index >= 32 ? 0 : regs[index];
    }

    public void setReg(int index, int value) {
        if (index > 0 && index < 32) {
            regs[index] = value;
        }
    }

    public int[] registers() {
        return regs.clone();
    }

    public int pc() {
        return pc;
    }

    public void setPc(int value) {
        pc = value;
    }

    public int csr(int address) {
        final Integer value = csrs.get(address);
        return value == null ? 0 : value;
    }

    public void writeCsr(int address, int value) {
        csrs.put(address, value);
    }

    public boolean halted() {
        return halted;
    }

    public String lastError() {
        return lastError;
    }

    public String exitReason() {
        return exitReason;
    }

    public int lastInstruction() {
        return lastInstruction;
    }

    public long stepCount() {
        return stepCount;
    }

    /** Executes one instruction; returns false when already halted or a fault halts the CPU. */
    public boolean step() {
        if (halted) {
            return false;
        }
        final int instruction = readWord(pc);
        lastInstruction = instruction;
        final int oldPc = pc;
        try {
            final int nextPc = executeInstruction(instruction, oldPc);
            pc = nextPc;
            stepCount++;
            return true;
        } catch (ReferenceFault fault) {
            lastError = fault.getMessage();
            exitReason = "error";
            halted = true;
            return false;
        }
    }

    /** Runs until halt or {@code maxSteps}; returns the number of instructions executed. */
    public int run(int maxSteps) {
        int executed = 0;
        while (!halted && executed < maxSteps) {
            if (!step()) {
                break;
            }
            executed++;
        }
        if (!halted) {
            exitReason = "step_limit";
        }
        return executed;
    }

    private static final class ReferenceFault extends RuntimeException {
        private static final long serialVersionUID = 1L;

        ReferenceFault(String message) {
            super(message);
        }
    }

    private void writeReg(int index, int value) {
        if (index > 0 && index < 32) {
            regs[index] = value;
        }
    }

    private static int signExtend(int value, int bits) {
        final int shift = 32 - bits;
        return (value << shift) >> shift;
    }

    private static int decodeI(int instruction) {
        return signExtend(instruction >>> 20, 12);
    }

    private static int decodeS(int instruction) {
        final int value = ((instruction >>> 25) << 5) | ((instruction >>> 7) & 0x1F);
        return signExtend(value, 12);
    }

    private static int decodeB(int instruction) {
        final int value = (((instruction >>> 31) & 1) << 12)
                | (((instruction >>> 7) & 1) << 11)
                | (((instruction >>> 25) & 0x3F) << 5)
                | (((instruction >>> 8) & 0xF) << 1);
        return signExtend(value, 13);
    }

    private static int decodeJ(int instruction) {
        final int value = (((instruction >>> 31) & 1) << 20)
                | (((instruction >>> 12) & 0xFF) << 12)
                | (((instruction >>> 20) & 1) << 11)
                | (((instruction >>> 21) & 0x3FF) << 1);
        return signExtend(value, 21);
    }

    private int executeInstruction(int instruction, int oldPc) {
        final int opcode = instruction & 0x7F;
        final int rd = (instruction >>> 7) & 0x1F;
        final int funct3 = (instruction >>> 12) & 7;
        final int rs1 = (instruction >>> 15) & 0x1F;
        final int rs2 = (instruction >>> 20) & 0x1F;
        final int funct7 = (instruction >>> 25) & 0x7F;
        final int nextPc = oldPc + 4;
        switch (opcode) {
            case SocInstructionSet.OPCODE_LUI:
                writeReg(rd, instruction & 0xFFFFF000);
                return nextPc;
            case SocInstructionSet.OPCODE_AUIPC:
                writeReg(rd, oldPc + (instruction & 0xFFFFF000));
                return nextPc;
            case SocInstructionSet.OPCODE_JAL: {
                final int immediate = decodeJ(instruction);
                writeReg(rd, nextPc);
                return oldPc + immediate;
            }
            case SocInstructionSet.OPCODE_JALR: {
                if (funct3 != 0) {
                    throw new ReferenceFault("Illegal JALR function");
                }
                final int target = (reg(rs1) + decodeI(instruction)) & ~1;
                writeReg(rd, nextPc);
                return target;
            }
            case SocInstructionSet.OPCODE_BRANCH: {
                final int a = reg(rs1);
                final int b = reg(rs2);
                final boolean take;
                switch (funct3) {
                    case 0: take = a == b; break;
                    case 1: take = a != b; break;
                    case 4: take = a < b; break;
                    case 5: take = a >= b; break;
                    case 6: take = Integer.compareUnsigned(a, b) < 0; break;
                    case 7: take = Integer.compareUnsigned(a, b) >= 0; break;
                    default: throw new ReferenceFault("Illegal branch function");
                }
                return take ? oldPc + decodeB(instruction) : nextPc;
            }
            case SocInstructionSet.OPCODE_LOAD: {
                final int address = reg(rs1) + decodeI(instruction);
                final int value;
                switch (funct3) {
                    case 0: value = (byte) readByte(address); break;
                    case 1: value = (short) readHalf(address); break;
                    case 2: value = readWord(address); break;
                    case 4: value = readByte(address) & 0xFF; break;
                    case 5: value = readHalf(address) & 0xFFFF; break;
                    default: throw new ReferenceFault("Illegal load function");
                }
                writeReg(rd, value);
                return nextPc;
            }
            case SocInstructionSet.OPCODE_STORE: {
                final int address = reg(rs1) + decodeS(instruction);
                final int data = reg(rs2);
                switch (funct3) {
                    case 0: writeByte(address, data); break;
                    case 1: writeHalf(address, data); break;
                    case 2: writeWord(address, data); break;
                    default: throw new ReferenceFault("Illegal store function");
                }
                return nextPc;
            }
            case SocInstructionSet.OPCODE_OP_IMM: {
                final int a = reg(rs1);
                final int immediate = decodeI(instruction);
                final int result;
                switch (funct3) {
                    case 0: result = a + immediate; break;
                    case 1:
                        if (funct7 != 0) {
                            throw new ReferenceFault("Illegal SLLI encoding");
                        }
                        result = a << rs2;
                        break;
                    case 2: result = a < immediate ? 1 : 0; break;
                    case 3: result = Integer.compareUnsigned(a, immediate) < 0 ? 1 : 0; break;
                    case 4: result = a ^ immediate; break;
                    case 5:
                        if (funct7 == 0) {
                            result = a >>> rs2;
                        } else if (funct7 == 0x20) {
                            result = a >> rs2;
                        } else {
                            throw new ReferenceFault("Illegal shift encoding");
                        }
                        break;
                    case 6: result = a | immediate; break;
                    case 7: result = a & immediate; break;
                    default: throw new ReferenceFault("Illegal OP-IMM function");
                }
                writeReg(rd, result);
                return nextPc;
            }
            case SocInstructionSet.OPCODE_OP: {
                final int a = reg(rs1);
                final int b = reg(rs2);
                if (funct7 == 1) {
                    writeReg(rd, executeMultiplyDivide(funct3, a, b));
                    return nextPc;
                }
                if (funct7 != 0 && !(funct7 == 0x20 && (funct3 == 0 || funct3 == 5))) {
                    throw new ReferenceFault("Illegal OP encoding");
                }
                final int result;
                switch (funct3) {
                    case 0: result = funct7 == 0x20 ? a - b : a + b; break;
                    case 1: result = a << (b & 0x1F); break;
                    case 2: result = a < b ? 1 : 0; break;
                    case 3: result = Integer.compareUnsigned(a, b) < 0 ? 1 : 0; break;
                    case 4: result = a ^ b; break;
                    case 5: result = funct7 == 0x20 ? a >> (b & 0x1F) : a >>> (b & 0x1F); break;
                    case 6: result = a | b; break;
                    case 7: result = a & b; break;
                    default: throw new ReferenceFault("Illegal OP function");
                }
                writeReg(rd, result);
                return nextPc;
            }
            case SocInstructionSet.OPCODE_MISC_MEM:
                return nextPc;
            case SocInstructionSet.OPCODE_SYSTEM: {
                if (funct3 == 0) {
                    if (instruction == 0x00000073) {
                        exitReason = "ecall";
                        halted = true;
                        return oldPc;
                    }
                    if (instruction == 0x00100073) {
                        exitReason = "ebreak";
                        halted = true;
                        return oldPc;
                    }
                    if (instruction == 0x30200073) {
                        final int mstatus = csr(0x300);
                        final int mpie = (mstatus >>> 7) & 1;
                        writeCsr(0x300, (mstatus & ~0x88) | (mpie << 3) | 0x80);
                        return csr(0x341);
                    }
                    if (instruction == 0x10500073) {
                        return nextPc;
                    }
                    throw new ReferenceFault("Illegal SYSTEM instruction");
                }
                final int address = (instruction >>> 20) & 0xFFF;
                final boolean immediate = (funct3 & 4) != 0;
                final int source = immediate ? rs1 : reg(rs1);
                final int old = csr(address);
                final int result;
                switch (funct3 & 3) {
                    case 1: result = source; break;
                    case 2: result = old | source; break;
                    case 3: result = old & ~source; break;
                    default: throw new ReferenceFault("Illegal CSR function");
                }
                if ((funct3 & 3) == 1 || source != 0) {
                    if (address != 0xF14 && address != 0x301) {
                        writeCsr(address, result);
                    }
                }
                writeReg(rd, old);
                return nextPc;
            }
            default:
                throw new ReferenceFault(String.format(java.util.Locale.ROOT,
                        "Illegal instruction 0x%08X", instruction));
        }
    }

    private static int executeMultiplyDivide(int funct3, int a, int b) {
        switch (funct3) {
            case 0:
                return a * b;
            case 1:
                return (int) (((long) a * (long) b) >> 32);
            case 2:
                return (int) (((long) a * (b & 0xFFFFFFFFL)) >> 32);
            case 3:
                return (int) (((a & 0xFFFFFFFFL) * (b & 0xFFFFFFFFL)) >>> 32);
            case 4:
                if (b == 0) {
                    return -1;
                }
                if (a == Integer.MIN_VALUE && b == -1) {
                    return Integer.MIN_VALUE;
                }
                return a / b;
            case 5:
                if (b == 0) {
                    return -1;
                }
                return Integer.divideUnsigned(a, b);
            case 6:
                if (b == 0) {
                    return a;
                }
                if (a == Integer.MIN_VALUE && b == -1) {
                    return 0;
                }
                return a % b;
            case 7:
                if (b == 0) {
                    return a;
                }
                return Integer.remainderUnsigned(a, b);
            default:
                throw new ReferenceFault("Illegal M-extension function");
        }
    }
}
