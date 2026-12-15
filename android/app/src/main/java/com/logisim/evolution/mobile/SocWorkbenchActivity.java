package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.SocAssembler;
import com.logisim.evolution.mobile.core.SocDisassembler;
import com.logisim.evolution.mobile.core.SocReferenceCpu;

import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

/** Native RV32IM SoC assembly workbench: edit, assemble, list, run and step programs. */
public final class SocWorkbenchActivity extends Activity {

    private PreferencesStore preferences;
    private PreferenceApplier.Palette palette;

    @Override
    protected void onResume() {
        super.onResume();
        preferences = new PreferencesStore(this);
        palette = PreferenceApplier.apply(this, preferences);
        applyLocalization();
    }

    private void applyLocalization() {
        PreferenceApplier.localize(this, R.id.btn_soc_assemble, preferences, R.string.soc_btn_assemble, "Assemble");
        PreferenceApplier.localize(this, R.id.btn_soc_disassemble, preferences, R.string.soc_btn_disassemble, "Disassemble");
        PreferenceApplier.localize(this, R.id.btn_soc_run, preferences, R.string.soc_btn_run, "Run");
        PreferenceApplier.localize(this, R.id.btn_soc_step, preferences, R.string.soc_btn_step, "Step");
        PreferenceApplier.localize(this, R.id.btn_soc_reset, preferences, R.string.soc_btn_reset, "Reset");
    }

    private static final int REQUEST_EXPORT = 71;
    private static final int MAX_STEPS = 100000;

    private static final String[] ABI_NAMES = {
            "zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2",
            "s0", "s1", "a0", "a1", "a2", "a3", "a4", "a5",
            "a6", "a7", "s2", "s3", "s4", "s5", "s6", "s7",
            "s8", "s9", "s10", "s11", "t3", "t4", "t5", "t6"
    };

    private static final String SAMPLE_PROGRAM = ""
            + "# RV32IM 示例：计算 1+2+...+10，结果存入 a0\n"
            + "    .org 0x00000000\n"
            + "start:\n"
            + "    li    t0, 1        # i = 1\n"
            + "    li    t1, 11       # 上限\n"
            + "    li    a0, 0        # sum = 0\n"
            + "loop:\n"
            + "    add   a0, a0, t0   # sum += i\n"
            + "    addi  t0, t0, 1    # i++\n"
            + "    blt   t0, t1, loop\n"
            + "    ebreak             # 停机\n";

    private EditText sourceInput;
    private TextView outputView;
    private TextView statusView;
    private Button assembleButton;
    private Button disassembleButton;
    private Button listingButton;
    private Button runButton;
    private Button stepButton;
    private Button resetButton;
    private Button exportHexButton;
    private Button exportListingButton;
    private Button runToBreakpointButton;
    private Button downloadToMemoryButton;
    private Button exportBinButton;
    private Button clearTraceButton;
    private Button bpSetButton;
    private Button bpClearButton;
    private Button bpTogglePcButton;
    private Button injectButton;
    private EditText bpInput;
    private EditText memAddrInput;
    private EditText memValueInput;
    private android.widget.CheckBox memByteCheck;
    private TextView traceView;

    private SocAssembler.SocAssemblyResult lastResult;
    private SocReferenceCpu cpu;
    private SocDebugSession debugSession;
    private String pendingExportContent;
    private byte[] pendingExportBytes;
    private String pendingExportMime;
    private String pendingExportName;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_soc_workbench);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(
                    insets.getSystemWindowInsetLeft(),
                    insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),
                    insets.getSystemWindowInsetBottom());
            return insets;
        });

        sourceInput = findViewById(R.id.soc_source);
        outputView = findViewById(R.id.soc_output);
        statusView = findViewById(R.id.soc_status);
        sourceInput.setTypeface(Typeface.MONOSPACE);
        outputView.setTypeface(Typeface.MONOSPACE);
        sourceInput.setText(SAMPLE_PROGRAM);

        assembleButton = findViewById(R.id.btn_soc_assemble);
        disassembleButton = findViewById(R.id.btn_soc_disassemble);
        listingButton = findViewById(R.id.btn_soc_listing);
        runButton = findViewById(R.id.btn_soc_run);
        stepButton = findViewById(R.id.btn_soc_step);
        resetButton = findViewById(R.id.btn_soc_reset);
        exportHexButton = findViewById(R.id.btn_soc_export_hex);
        exportListingButton = findViewById(R.id.btn_soc_export_listing);
        runToBreakpointButton = findViewById(R.id.btn_soc_run_bp);
        downloadToMemoryButton = findViewById(R.id.btn_soc_download);
        exportBinButton = findViewById(R.id.btn_soc_export_bin);
        clearTraceButton = findViewById(R.id.btn_soc_clear_trace);
        bpSetButton = findViewById(R.id.btn_soc_bp_set);
        bpClearButton = findViewById(R.id.btn_soc_bp_clear);
        bpTogglePcButton = findViewById(R.id.btn_soc_bp_toggle_pc);
        injectButton = findViewById(R.id.btn_soc_inject);
        bpInput = findViewById(R.id.soc_bp_input);
        memAddrInput = findViewById(R.id.soc_mem_addr);
        memValueInput = findViewById(R.id.soc_mem_value);
        memByteCheck = findViewById(R.id.soc_mem_byte);
        traceView = findViewById(R.id.soc_trace);
        bpInput.setTypeface(Typeface.MONOSPACE);
        memAddrInput.setTypeface(Typeface.MONOSPACE);
        memValueInput.setTypeface(Typeface.MONOSPACE);
        traceView.setTypeface(Typeface.MONOSPACE);
        traceView.setText("调试轨迹为空。设置断点、运行/单步或注入内存后在此显示。");

        assembleButton.setOnClickListener(view -> assembleAndReport());
        disassembleButton.setOnClickListener(view -> showDisassembly());
        listingButton.setOnClickListener(view -> showListing());
        runButton.setOnClickListener(view -> runProgram());
        stepButton.setOnClickListener(view -> stepProgram());
        resetButton.setOnClickListener(view -> resetCpu());
        exportHexButton.setOnClickListener(view -> exportHex());
        exportListingButton.setOnClickListener(view -> exportListing());
        runToBreakpointButton.setOnClickListener(view -> runToBreakpoint());
        downloadToMemoryButton.setOnClickListener(view -> downloadToMemory());
        exportBinButton.setOnClickListener(view -> exportBinary());
        clearTraceButton.setOnClickListener(view -> clearTrace());
        bpSetButton.setOnClickListener(view -> addBreakpointFromInput());
        bpClearButton.setOnClickListener(view -> clearBreakpoints());
        bpTogglePcButton.setOnClickListener(view -> togglePcBreakpoint());
        injectButton.setOnClickListener(view -> injectMemory());

        outputView.setText("就绪。点击「汇编」生成机器码，点击「运行」参考执行。");
        setStatus("SoC 汇编工作台 · RV32IM");
    }

    private void setStatus(String text) {
        if (statusView != null) {
            statusView.setText(text);
            statusView.setTextColor(palette != null ? palette.textPrimary : 0xFFE2E8F0);
        }
    }

    private void toast(String text) {
        Toast.makeText(this, text, Toast.LENGTH_SHORT).show();
    }

    private boolean ensureAssembled() {
        if (lastResult != null) {
            return true;
        }
        return assembleInternal();
    }

    private boolean assembleInternal() {
        String source = sourceInput.getText() == null ? "" : sourceInput.getText().toString();
        lastResult = SocAssembler.assemble(source);
        cpu = null;
        debugSession = null;
        if (lastResult == null) {
            lastResult = SocAssembler.assemble("");
        }
        if (!lastResult.ok()) {
            StringBuilder builder = new StringBuilder();
            builder.append("汇编失败（").append(lastResult.errors().size())
                    .append(" 个错误）：\n");
            for (SocAssembler.SocDiagnostic diagnostic : lastResult.errors()) {
                builder.append(String.format(Locale.ROOT, "  第 %d 行，第 %d 列: %s\n",
                        diagnostic.line, diagnostic.column, diagnostic.message));
            }
            outputView.setText(builder.toString());
            setStatus("汇编失败：" + lastResult.errors().size() + " 个错误");
            return false;
        }
        return true;
    }

    private void assembleAndReport() {
        if (!assembleInternal()) {
            return;
        }
        int words = lastResult.wordCount();
        String summary = String.format(Locale.ROOT,
                "汇编成功\n起始地址: 0x%08X\n指令数: %d\n字节数: %d\nCRC32: 0x%08X\n符号数: %d\n\n",
                lastResult.origin(), words, words * 4, lastResult.crc32(),
                lastResult.labels().size());
        StringBuilder builder = new StringBuilder(summary);
        builder.append("符号表:\n");
        if (lastResult.labels().isEmpty()) {
            builder.append("  (无)\n");
        } else {
            for (java.util.Map.Entry<String, Integer> entry : lastResult.labels().entrySet()) {
                builder.append(String.format(Locale.ROOT, "  %-16s 0x%08X\n",
                        entry.getKey(), entry.getValue()));
            }
        }
        builder.append("\nHEX:\n");
        appendHex(builder);
        outputView.setText(builder.toString());
        setStatus("汇编成功：" + words + " 条指令，起始地址 0x"
                + String.format(Locale.ROOT, "%08X", lastResult.origin()));
    }

    private void appendHex(StringBuilder builder) {
        if (lastResult == null) {
            return;
        }
        int[] words = lastResult.words();
        int origin = lastResult.origin();
        if (words.length == 0) {
            builder.append("  (空镜像)\n");
            return;
        }
        builder.append(String.format(Locale.ROOT, "@%08X\n", origin));
        for (int i = 0; i < words.length; i++) {
            builder.append(String.format(Locale.ROOT, "%08X", words[i]));
            builder.append(((i & 7) == 7 || i == words.length - 1) ? "\n" : " ");
        }
    }

    private void showDisassembly() {
        if (!ensureAssembled()) {
            return;
        }
        outputView.setText(SocDisassembler.formatListing(lastResult));
        setStatus("反汇编 Listing（" + lastResult.wordCount() + " 条指令）");
    }

    private void showListing() {
        if (!ensureAssembled()) {
            return;
        }
        outputView.setText(SocDisassembler.formatListingWithSource(lastResult));
        setStatus("带源码行号的 Listing");
    }

    private SocReferenceCpu ensureCpu() {
        if (cpu != null) {
            return cpu;
        }
        if (!ensureAssembled()) {
            return null;
        }
        cpu = new SocReferenceCpu();
        cpu.loadWords(lastResult.origin(), lastResult.words());
        cpu.reset(lastResult.origin());
        debugSession = new SocDebugSession(cpu);
        return cpu;
    }

    private SocDebugSession ensureSession() {
        if (debugSession != null) {
            return debugSession;
        }
        ensureCpu();
        return debugSession;
    }

    private void refreshTrace() {
        if (traceView == null) {
            return;
        }
        if (debugSession == null) {
            traceView.setText("调试轨迹为空。设置断点、运行/单步或注入内存后在此显示。");
            return;
        }
        traceView.setText(debugSession.formatTrace());
    }

    private static Long parseNumber(String raw) {
        if (raw == null) {
            return null;
        }
        String text = raw.trim();
        if (text.isEmpty()) {
            return null;
        }
        try {
            boolean negative = text.startsWith("-");
            if (negative) {
                text = text.substring(1);
            }
            long value;
            if (text.startsWith("0x") || text.startsWith("0X")) {
                value = Long.parseLong(text.substring(2), 16);
            } else if (text.matches("[0-9a-fA-F]+") && text.matches(".*[a-fA-F].*")) {
                value = Long.parseLong(text, 16);
            } else {
                value = Long.parseLong(text, 10);
            }
            return negative ? -value : value;
        } catch (NumberFormatException error) {
            return null;
        }
    }

    private void addBreakpointFromInput() {
        String raw = bpInput.getText() == null ? "" : bpInput.getText().toString().trim();
        if (raw.isEmpty()) {
            toast("请输入断点：源码行号、标签或 0x 地址");
            return;
        }
        if (!ensureAssembled()) {
            return;
        }
        int address = -1;
        String lower = raw.toLowerCase(Locale.ROOT);
        if (lower.startsWith("0x") || raw.matches("[0-9]+")) {
            Long parsed = parseNumber(raw);
            if (parsed == null) {
                toast("无法解析断点：" + raw);
                return;
            }
            if (raw.matches("[0-9]+")) {
                int line = parsed.intValue();
                boolean found = false;
                for (SocAssembler.SocLineMapEntry entry : lastResult.lineMap()) {
                    if (entry.line == line) {
                        address = entry.address;
                        found = true;
                        break;
                    }
                }
                if (!found) {
                    toast("第 " + line + " 行未生成任何指令");
                    return;
                }
            } else {
                address = (int) parsed.longValue();
            }
        } else if (lastResult.labels().containsKey(raw)) {
            address = lastResult.labels().get(raw);
        } else {
            Long parsed = parseNumber(raw);
            if (parsed == null) {
                toast("无法解析断点：" + raw);
                return;
            }
            address = (int) parsed.longValue();
        }
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        session.addBreakpoint(address);
        refreshTrace();
        setStatus(String.format(Locale.ROOT, "已设置断点 @ 0x%08X", address));
    }

    private void clearBreakpoints() {
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        session.clearBreakpoints();
        refreshTrace();
        setStatus("已清除全部断点");
    }

    private void togglePcBreakpoint() {
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        int pc = session.cpu().pc();
        boolean added = session.toggleBreakpoint(pc);
        refreshTrace();
        setStatus(String.format(Locale.ROOT, "%s断点 @ PC=0x%08X",
                added ? "已设置" : "已移除", pc));
    }

    private void runToBreakpoint() {
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        if (session.breakpointCount() == 0) {
            toast("请先设置断点");
            setStatus("运行到断点：尚未设置断点");
            return;
        }
        SocDebugSession.RunResult result = session.run(MAX_STEPS, true);
        String header;
        if (result.hitBreakpoint) {
            header = String.format(Locale.ROOT, "断点命中 @ 0x%08X（步 %d）",
                    result.breakpointAddress, session.lastHitStep());
        } else if (result.halted) {
            header = "运行结束（未命中后续断点）：执行 " + result.executed + " 条指令";
        } else if (result.reachedStepLimit) {
            header = "到达步数上限 " + MAX_STEPS + "，执行 " + result.executed + " 条指令";
        } else {
            header = "运行结束：执行 " + result.executed + " 条指令";
        }
        renderCpuState(session.cpu(), header);
    }

    private void injectMemory() {
        Long address = parseNumber(memAddrInput.getText() == null
                ? "" : memAddrInput.getText().toString());
        Long value = parseNumber(memValueInput.getText() == null
                ? "" : memValueInput.getText().toString());
        if (address == null || value == null) {
            toast("请输入有效的地址和值（如 0x00001000 / 0x1234）");
            return;
        }
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        int addr = (int) address.longValue();
        boolean asByte = memByteCheck != null && memByteCheck.isChecked();
        if (asByte) {
            session.injectByte(addr, (int) value.longValue());
            setStatus(String.format(Locale.ROOT, "已注入字节 0x%02X -> 0x%08X",
                    value.intValue() & 0xFF, addr));
        } else {
            session.injectWord(addr, value.intValue());
            setStatus(String.format(Locale.ROOT, "已注入字 0x%08X -> 0x%08X",
                    value.intValue(), addr));
        }
        refreshTrace();
    }

    private void downloadToMemory() {
        if (!ensureAssembled()) {
            return;
        }
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        int[] words = lastResult.words();
        int origin = lastResult.origin();
        session.loadImage(origin, words);
        cpu.reset(origin);
        refreshTrace();
        String report = String.format(Locale.ROOT,
                "已下载映像到参考 CPU 内存\n加载地址: 0x%08X\n指令数: %d\n字节数: %d\n"
                        + "复位后 PC: 0x%08X\n\n"
                        + "说明：仅加载到内置 RV32IM 参考模拟器内存（供运行/单步/断点调试使用），"
                        + "并非硬件烧录。当前未接入实体 SoC 硬件适配器，无法将映像写入真实硬件；"
                        + "可导出 HEX/BIN 供外部工具加载。\n",
                origin, words.length, words.length * 4, cpu.pc());
        outputView.setText(report);
        setStatus(String.format(Locale.ROOT, "已下载 %d 字到参考 CPU 内存 @ 0x%08X（非硬件烧录）",
                words.length, origin));
    }

    private void clearTrace() {
        if (debugSession != null) {
            debugSession.clearTrace();
        }
        refreshTrace();
        setStatus("已清空调试轨迹");
    }

    private void runProgram() {
        SocReferenceCpu target = ensureCpu();
        if (target == null) {
            return;
        }
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        SocDebugSession.RunResult result = session.run(MAX_STEPS, false);
        String header = result.reachedStepLimit
                ? "到达步数上限 " + MAX_STEPS + "，执行 " + result.executed + " 条指令"
                : "运行结束：执行 " + result.executed + " 条指令";
        renderCpuState(target, header);
    }

    private void stepProgram() {
        SocReferenceCpu target = ensureCpu();
        if (target == null) {
            return;
        }
        if (target.halted()) {
            renderCpuState(target, "CPU 已停机，请先重置");
            return;
        }
        SocDebugSession session = ensureSession();
        if (session == null) {
            return;
        }
        boolean executed = session.stepTraced();
        String header = !executed ? "单步执行失败"
                : (session.breakpointHit()
                        ? String.format(Locale.ROOT, "单步命中断点 @ 0x%08X",
                                session.hitAddress())
                        : "单步执行完成");
        renderCpuState(target, header);
    }

    private void resetCpu() {
        cpu = null;
        debugSession = null;
        refreshTrace();
        outputView.setText("已重置 CPU 状态。");
        setStatus("已重置");
    }

    private void renderCpuState(SocReferenceCpu target, String header) {
        StringBuilder builder = new StringBuilder();
        builder.append(header).append('\n');
        builder.append(String.format(Locale.ROOT, "PC: 0x%08X\n", target.pc()));
        builder.append("步数: ").append(target.stepCount()).append('\n');
        builder.append("停机: ").append(target.halted() ? "是" : "否").append('\n');
        String reason = target.exitReason();
        builder.append("结束原因: ").append(reason == null || reason.isEmpty() ? "-" : reason)
                .append('\n');
        String error = target.lastError();
        if (error != null && !error.isEmpty()) {
            builder.append("错误: ").append(error).append('\n');
        }
        builder.append('\n');
        int[] regs = target.registers();
        for (int i = 0; i < 32; i++) {
            int value = i < regs.length ? regs[i] : 0;
            builder.append(String.format(Locale.ROOT, "x%-2d %-4s = 0x%08X", i, ABI_NAMES[i], value));
            builder.append((i % 2 == 1) ? '\n' : "    ");
        }
        outputView.setText(builder.toString());
        refreshTrace();
        setStatus(header + " · PC=0x" + String.format(Locale.ROOT, "%08X", target.pc()));
    }

    private void exportHex() {
        if (!ensureAssembled()) {
            return;
        }
        StringBuilder builder = new StringBuilder();
        appendHex(builder);
        pendingExportBytes = null;
        launchExport(builder.toString(), "text/plain", "program.hex");
    }

    private void exportListing() {
        if (!ensureAssembled()) {
            return;
        }
        pendingExportBytes = null;
        launchExport(SocDisassembler.formatListingWithSource(lastResult),
                "text/plain", "program.lss");
    }

    private void exportBinary() {
        if (!ensureAssembled()) {
            return;
        }
        int[] words = lastResult.words();
        byte[] bytes = new byte[words.length * 4];
        for (int i = 0; i < words.length; i++) {
            int word = words[i];
            bytes[i * 4] = (byte) (word & 0xFF);
            bytes[i * 4 + 1] = (byte) ((word >>> 8) & 0xFF);
            bytes[i * 4 + 2] = (byte) ((word >>> 16) & 0xFF);
            bytes[i * 4 + 3] = (byte) ((word >>> 24) & 0xFF);
        }
        pendingExportContent = null;
        pendingExportBytes = bytes;
        pendingExportMime = "application/octet-stream";
        pendingExportName = "program.bin";
        try {
            Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(pendingExportMime)
                    .putExtra(Intent.EXTRA_TITLE, pendingExportName);
            startActivityForResult(intent, REQUEST_EXPORT);
        } catch (ActivityNotFoundException error) {
            pendingExportBytes = null;
            toast("当前设备不支持文件保存对话框");
        }
    }

    private void launchExport(String content, String mime, String name) {
        pendingExportContent = content;
        pendingExportMime = mime;
        pendingExportName = name;
        try {
            Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(mime)
                    .putExtra(Intent.EXTRA_TITLE, name);
            startActivityForResult(intent, REQUEST_EXPORT);
        } catch (ActivityNotFoundException error) {
            pendingExportContent = null;
            toast("当前设备不支持文件保存对话框");
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_EXPORT || resultCode != RESULT_OK
                || data == null || data.getData() == null) {
            return;
        }
        String content = pendingExportContent;
        byte[] bytes = pendingExportBytes;
        if (content == null && bytes == null) {
            return;
        }
        Uri uri = data.getData();
        boolean binary = bytes != null;
        try (OutputStream output = getContentResolver().openOutputStream(uri, binary ? "wb" : "wt")) {
            if (output == null) {
                toast("无法打开目标文件");
                return;
            }
            if (binary) {
                output.write(bytes);
            } else {
                output.write(content.getBytes(StandardCharsets.UTF_8));
            }
            output.flush();
            toast("已导出 " + pendingExportName);
        } catch (Exception error) {
            toast("导出失败: " + error.getMessage());
        } finally {
            pendingExportContent = null;
            pendingExportBytes = null;
        }
    }
}
