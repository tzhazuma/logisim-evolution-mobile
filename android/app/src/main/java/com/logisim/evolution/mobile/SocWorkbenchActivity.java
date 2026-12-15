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

    private SocAssembler.SocAssemblyResult lastResult;
    private SocReferenceCpu cpu;
    private String pendingExportContent;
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

        assembleButton.setOnClickListener(view -> assembleAndReport());
        disassembleButton.setOnClickListener(view -> showDisassembly());
        listingButton.setOnClickListener(view -> showListing());
        runButton.setOnClickListener(view -> runProgram());
        stepButton.setOnClickListener(view -> stepProgram());
        resetButton.setOnClickListener(view -> resetCpu());
        exportHexButton.setOnClickListener(view -> exportHex());
        exportListingButton.setOnClickListener(view -> exportListing());

        outputView.setText("就绪。点击「汇编」生成机器码，点击「运行」参考执行。");
        setStatus("SoC 汇编工作台 · RV32IM");
    }

    private void setStatus(String text) {
        if (statusView != null) {
            statusView.setText(text);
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
        return cpu;
    }

    private void runProgram() {
        SocReferenceCpu target = ensureCpu();
        if (target == null) {
            return;
        }
        int executed = target.run(MAX_STEPS);
        renderCpuState(target, "运行结束：执行 " + executed + " 条指令");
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
        boolean executed = target.step();
        renderCpuState(target, executed ? "单步执行完成" : "单步执行失败");
    }

    private void resetCpu() {
        cpu = null;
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
        setStatus(header + " · PC=0x" + String.format(Locale.ROOT, "%08X", target.pc()));
    }

    private void exportHex() {
        if (!ensureAssembled()) {
            return;
        }
        StringBuilder builder = new StringBuilder();
        appendHex(builder);
        launchExport(builder.toString(), "text/plain", "program.hex");
    }

    private void exportListing() {
        if (!ensureAssembled()) {
            return;
        }
        launchExport(SocDisassembler.formatListingWithSource(lastResult),
                "text/plain", "program.lss");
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
        if (content == null) {
            return;
        }
        Uri uri = data.getData();
        try (OutputStream output = getContentResolver().openOutputStream(uri, "wt")) {
            if (output == null) {
                toast("无法打开目标文件");
                return;
            }
            output.write(content.getBytes(StandardCharsets.UTF_8));
            output.flush();
            toast("已导出 " + pendingExportName);
        } catch (Exception error) {
            toast("导出失败: " + error.getMessage());
        } finally {
            pendingExportContent = null;
        }
    }
}
