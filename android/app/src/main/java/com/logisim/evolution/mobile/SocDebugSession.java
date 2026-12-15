package com.logisim.evolution.mobile;

import com.logisim.evolution.mobile.core.SocDisassembler;
import com.logisim.evolution.mobile.core.SocInstructionSet;
import com.logisim.evolution.mobile.core.SocReferenceCpu;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.TreeSet;

/**
 * Debugger overlay for {@link SocReferenceCpu}: breakpoints, a bounded execution trace
 * (PC / machine code / disassembly) and a data-bus trace (loads, stores, CSRs, injected
 * memory writes and image downloads). Memory accesses are decoded from the instruction word
 * before {@link SocReferenceCpu#step()} runs, so the reference CPU stays untouched.
 */
public final class SocDebugSession {

    public static final int MAX_EXEC_ENTRIES = 200;
    public static final int MAX_BUS_ENTRIES = 500;

    public static final class ExecEntry {
        public final long step;
        public final int pc;
        public final int word;
        public final String disasm;
        public final boolean faulted;

        ExecEntry(long step, int pc, int word, String disasm, boolean faulted) {
            this.step = step;
            this.pc = pc;
            this.word = word;
            this.disasm = disasm;
            this.faulted = faulted;
        }
    }

    public static final class BusEntry {
        public final long step;
        public final String type;
        public final int pc;
        public final int address;
        public final int value;
        public final int size;
        public final String note;

        BusEntry(long step, String type, int pc, int address, int value, int size, String note) {
            this.step = step;
            this.type = type;
            this.pc = pc;
            this.address = address;
            this.value = value;
            this.size = size;
            this.note = note;
        }
    }

    public static final class RunResult {
        public final int executed;
        public final boolean hitBreakpoint;
        public final int breakpointAddress;
        public final boolean halted;
        public final boolean reachedStepLimit;

        RunResult(int executed, boolean hitBreakpoint, int breakpointAddress,
                boolean halted, boolean reachedStepLimit) {
            this.executed = executed;
            this.hitBreakpoint = hitBreakpoint;
            this.breakpointAddress = breakpointAddress;
            this.halted = halted;
            this.reachedStepLimit = reachedStepLimit;
        }
    }

    private final SocReferenceCpu cpu;
    private final List<ExecEntry> execTrace = new ArrayList<>();
    private final List<BusEntry> busTrace = new ArrayList<>();
    private final TreeSet<Integer> breakpoints = new TreeSet<>();
    private boolean breakpointHit;
    private int hitAddress = -1;
    private long hitStep = -1;

    public SocDebugSession(SocReferenceCpu cpu) {
        this.cpu = cpu;
    }

    public SocReferenceCpu cpu() {
        return cpu;
    }

    public void addBreakpoint(int address) {
        breakpoints.add(address);
    }

    public void removeBreakpoint(int address) {
        breakpoints.remove(address);
    }

    public boolean toggleBreakpoint(int address) {
        if (breakpoints.remove(address)) {
            return false;
        }
        breakpoints.add(address);
        return true;
    }

    public boolean hasBreakpoint(int address) {
        return breakpoints.contains(address);
    }

    public List<Integer> breakpoints() {
        return Collections.unmodifiableList(new ArrayList<>(breakpoints));
    }

    public void clearBreakpoints() {
        breakpoints.clear();
        breakpointHit = false;
        hitAddress = -1;
    }

    public boolean breakpointHit() {
        return breakpointHit;
    }

    public int hitAddress() {
        return hitAddress;
    }

    public int breakpointCount() {
        return breakpoints.size();
    }

    private void addExec(ExecEntry entry) {
        execTrace.add(entry);
        while (execTrace.size() > MAX_EXEC_ENTRIES) {
            execTrace.remove(0);
        }
    }

    private void addBus(BusEntry entry) {
        busTrace.add(entry);
        while (busTrace.size() > MAX_BUS_ENTRIES) {
            busTrace.remove(0);
        }
    }

    private static int signExtendI(int word) {
        return word >> 20;
    }

    private static int signExtendS(int word) {
        final int value = ((word >>> 25) << 5) | ((word >>> 7) & 0x1F);
        return (value << 20) >> 20;
    }

    private void traceBusAccess(int pc, int word, int[] regs) {
        final int opcode = word & 0x7F;
        final int funct3 = (word >>> 12) & 7;
        final int rs1 = (word >>> 15) & 0x1F;
        final int rs2 = (word >>> 20) & 0x1F;
        if (opcode == SocInstructionSet.OPCODE_LOAD) {
            final int address = reg(regs, rs1) + signExtendI(word);
            final int size;
            final int value;
            switch (funct3) {
                case 0: size = 1; value = (byte) cpu.readByte(address); break;
                case 1: size = 2; value = (short) cpu.readHalf(address); break;
                case 2: size = 4; value = cpu.readWord(address); break;
                case 4: size = 1; value = cpu.readByte(address) & 0xFF; break;
                case 5: size = 2; value = cpu.readHalf(address) & 0xFFFF; break;
                default: return;
            }
            addBus(new BusEntry(cpu.stepCount(), "读", pc, address, value, size, "LOAD"));
        } else if (opcode == SocInstructionSet.OPCODE_STORE) {
            final int address = reg(regs, rs1) + signExtendS(word);
            final int data = reg(regs, rs2);
            final int size;
            final int value;
            switch (funct3) {
                case 0: size = 1; value = data & 0xFF; break;
                case 1: size = 2; value = data & 0xFFFF; break;
                case 2: size = 4; value = data; break;
                default: return;
            }
            addBus(new BusEntry(cpu.stepCount(), "写", pc, address, value, size, "STORE"));
        } else if (opcode == SocInstructionSet.OPCODE_SYSTEM && funct3 != 0) {
            final int csrAddress = (word >>> 20) & 0xFFF;
            final int old = cpu.csr(csrAddress);
            final boolean immediate = (funct3 & 4) != 0;
            final int source = immediate ? rs1 : reg(regs, rs1);
            addBus(new BusEntry(cpu.stepCount(), "CSR", pc, csrAddress, old, 4,
                    String.format(Locale.ROOT, "旧值 0x%08X · 源 0x%08X", old, source)));
        }
    }

    private static int reg(int[] regs, int index) {
        return index > 0 && index < regs.length ? regs[index] : 0;
    }

    /** Executes one instruction while recording execution and bus trace entries. */
    public boolean stepTraced() {
        if (cpu.halted()) {
            return false;
        }
        final int pc = cpu.pc();
        final int word = cpu.readWord(pc);
        final int[] regs = cpu.registers();
        traceBusAccess(pc, word, regs);
        final boolean ok = cpu.step();
        addExec(new ExecEntry(cpu.stepCount(), pc, word,
                SocDisassembler.disassemble(word, pc, true), !ok));
        breakpointHit = false;
        hitAddress = -1;
        hitStep = -1;
        if (ok) {
            final int nextPc = cpu.pc();
            if (breakpoints.contains(nextPc)) {
                breakpointHit = true;
                hitAddress = nextPc;
                hitStep = cpu.stepCount();
            }
        }
        return ok;
    }

    public RunResult run(int maxSteps, boolean stopOnBreakpoint) {
        breakpointHit = false;
        hitAddress = -1;
        hitStep = -1;
        int executed = 0;
        boolean stoppedAtBreakpoint = false;
        while (!cpu.halted() && executed < maxSteps) {
            final boolean ok = stepTraced();
            if (!ok) {
                break;
            }
            executed++;
            if (breakpointHit && stopOnBreakpoint) {
                stoppedAtBreakpoint = true;
                break;
            }
            if (cpu.halted()) {
                break;
            }
        }
        final boolean limit = !cpu.halted() && !stoppedAtBreakpoint && executed >= maxSteps;
        return new RunResult(executed, stoppedAtBreakpoint, stoppedAtBreakpoint ? hitAddress : -1,
                cpu.halted(), limit);
    }

    public void injectByte(int address, int value) {
        cpu.writeByte(address, value);
        addBus(new BusEntry(cpu.stepCount(), "注入", cpu.pc(), address, value & 0xFF, 1,
                "手动写入内存（字节）"));
    }

    public void injectWord(int address, int value) {
        cpu.writeWord(address, value);
        addBus(new BusEntry(cpu.stepCount(), "注入", cpu.pc(), address, value, 4,
                "手动写入内存（字）"));
    }

    /** Loads an assembled image into the reference CPU memory and logs the download. */
    public void loadImage(int origin, int[] words) {
        cpu.loadWords(origin, words);
        addBus(new BusEntry(cpu.stepCount(), "下载", origin, origin, words.length, 4,
                String.format(Locale.ROOT, "载入 %d 字（%d 字节）至参考 CPU 内存",
                        words.length, words.length * 4)));
    }

    public void clearTrace() {
        execTrace.clear();
        busTrace.clear();
    }

    public List<ExecEntry> execEntries() {
        return Collections.unmodifiableList(new ArrayList<>(execTrace));
    }

    public List<BusEntry> busEntries() {
        return Collections.unmodifiableList(new ArrayList<>(busTrace));
    }

    public long lastHitStep() {
        return hitStep;
    }

    public String formatTrace() {
        final StringBuilder builder = new StringBuilder();
        builder.append("断点集合: ");
        if (breakpoints.isEmpty()) {
            builder.append("(无)\n");
        } else {
            boolean first = true;
            for (Integer address : breakpoints) {
                if (!first) {
                    builder.append(", ");
                }
                first = false;
                builder.append(String.format(Locale.ROOT, "0x%08X", address & 0xFFFFFFFF));
            }
            builder.append('\n');
        }
        if (breakpointHit) {
            builder.append(String.format(Locale.ROOT, "断点命中: 0x%08X (步 %d)\n",
                    hitAddress, hitStep));
        }
        builder.append("\n== 执行轨迹（最近 ").append(execTrace.size())
                .append(" / ").append(MAX_EXEC_ENTRIES).append(" 条）==\n");
        if (execTrace.isEmpty()) {
            builder.append("  (无)\n");
        } else {
            for (ExecEntry entry : execTrace) {
                builder.append(String.format(Locale.ROOT, "#%-4d PC=0x%08X  0x%08X  %s%s\n",
                        entry.step, entry.pc, entry.word, entry.disasm,
                        entry.faulted ? "  [异常]" : ""));
            }
        }
        builder.append("\n== 总线 / 内存轨迹（最近 ").append(busTrace.size())
                .append(" / ").append(MAX_BUS_ENTRIES).append(" 条）==\n");
        if (busTrace.isEmpty()) {
            builder.append("  (无)\n");
        } else {
            for (BusEntry entry : busTrace) {
                builder.append(String.format(Locale.ROOT,
                        "PC=0x%08X  %-3s  addr=0x%08X  size=%d  val=0x%08X  %s\n",
                        entry.pc, entry.type, entry.address, entry.size,
                        entry.value, entry.note));
            }
        }
        return builder.toString();
    }
}
