package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.annotation.SuppressLint;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.os.Build;
import android.window.OnBackInvokedCallback;
import android.view.Gravity;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.HexDocument;
import com.logisim.evolution.mobile.core.MemoryComponents;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Interactive HEX editor for a live RAM/ROM/Dual Port RAM component. Edits are written directly
 * to the component's memory contents through {@link HexDocument}.
 */
public final class HexEditorActivity extends Activity {

    private PreferencesStore preferences;
    private PreferenceApplier.Palette palette;

    private boolean appliedEnglish;

    @Override
    protected void attachBaseContext(Context newBase) {
        super.attachBaseContext(PreferenceApplier.localizedBaseContext(newBase));
        appliedEnglish = PreferenceApplier.prefersEnglish(newBase);
    }

    private String tr(String zh, String en) {
        return PreferenceApplier.pick(preferences, zh, en);
    }

    @Override
    protected void onResume() {
        super.onResume();
        preferences = new PreferencesStore(this);
        if (PreferenceApplier.isEnglish(preferences) != appliedEnglish) {
            recreate();
            return;
        }
        palette = PreferenceApplier.apply(this, preferences);
        applyLocalization();
    }

    private void applyLocalization() {
        Button jump = findViewById(R.id.btn_hex_jump);
        if (jump != null) {
            jump.setText(PreferenceApplier.pick(preferences, "跳转", "Jump"));
        }
        Button open = findViewById(R.id.btn_hex_open);
        if (open != null) {
            open.setText(PreferenceApplier.pick(preferences, "打开镜像", "Open image"));
        }
        Button save = findViewById(R.id.btn_hex_save);
        if (save != null) {
            save.setText(PreferenceApplier.pick(preferences, "保存镜像", "Save image"));
        }
        Button write = findViewById(R.id.btn_hex_write);
        if (write != null) {
            write.setText(PreferenceApplier.pick(preferences, "写入", "Write"));
        }
        Button prev = findViewById(R.id.btn_hex_prev);
        if (prev != null) {
            prev.setText(PreferenceApplier.pick(preferences, "上一页", "Prev"));
        }
        Button next = findViewById(R.id.btn_hex_next);
        if (next != null) {
            next.setText(PreferenceApplier.pick(preferences, "下一页", "Next"));
        }
        Button clear = findViewById(R.id.btn_hex_clear);
        if (clear != null) {
            clear.setText(PreferenceApplier.pick(preferences, "清空", "Clear"));
        }
        Button back = findViewById(R.id.btn_hex_back);
        if (back != null) {
            back.setText(PreferenceApplier.pick(preferences, "返回", "Back"));
        }
    }

    private static final int REQUEST_OPEN = 51;
    private static final int REQUEST_SAVE = 52;
    private static final int ROWS_PER_PAGE = 16;

    private static final class Pending {
        final HexDocument.WordStore store;
        final String label;

        Pending(HexDocument.WordStore store, String label) {
            this.store = store;
            this.label = label;
        }
    }

    private static Pending pending;

    /** Opens the editor over an existing mapped RAM/ROM/Dual Port RAM definition. */
    public static void open(Context context, MemoryComponents.Definition definition) {
        open(context, HexDocument.forDefinition(definition).store(),
                definition.componentName());
    }

    /** Opens the editor over an existing definition with a caller-provided label. */
    public static void open(Context context, MemoryComponents.Definition definition, String label) {
        open(context, HexDocument.forDefinition(definition).store(), label);
    }

    /**
     * Opens the editor over a custom live store. The store's {@code read}/{@code write}/{@code clear}
     * are used directly, so callers can adapt any existing memory state without changing the
     * simulator mapper.
     */
    public static void open(Context context, HexDocument.WordStore store, String label) {
        if (context == null) {
            throw new IllegalArgumentException("context must not be null");
        }
        if (store == null) {
            throw new IllegalArgumentException("store must not be null");
        }
        pending = new Pending(store, label);
        try {
            context.startActivity(new Intent(context, HexEditorActivity.class));
        } catch (ActivityNotFoundException error) {
            pending = null;
            Toast.makeText(context,
                    "HexEditorActivity 未在 AndroidManifest.xml 中注册",
                    Toast.LENGTH_LONG).show();
        }
    }

    private HexDocument document;
    private long pageStart;
    private OnBackInvokedCallback backCallback;
    private final ExecutorService io = Executors.newSingleThreadExecutor();

    private TextView statusView;
    private EditText addressInput;
    private EditText valueInput;
    private LinearLayout rowsView;
    private Button prevButton;
    private Button nextButton;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_hex_editor);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(
                    insets.getSystemWindowInsetLeft(),
                    insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),
                    insets.getSystemWindowInsetBottom());
            return insets;
        });
        if (Build.VERSION.SDK_INT >= 33) {
            backCallback = this::confirmExit;
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, backCallback);
        }

        statusView = findViewById(R.id.hex_status);
        addressInput = findViewById(R.id.hex_address_input);
        valueInput = findViewById(R.id.hex_value_input);
        rowsView = findViewById(R.id.hex_rows);
        prevButton = findViewById(R.id.btn_hex_prev);
        nextButton = findViewById(R.id.btn_hex_next);

        findViewById(R.id.btn_hex_jump).setOnClickListener(view -> jumpToAddress());
        findViewById(R.id.btn_hex_write).setOnClickListener(view -> writeWord());
        findViewById(R.id.btn_hex_open).setOnClickListener(view -> openImage());
        findViewById(R.id.btn_hex_save).setOnClickListener(view -> saveImage());
        findViewById(R.id.btn_hex_clear).setOnClickListener(view -> confirmClear());
        prevButton.setOnClickListener(view -> turnPage(-1));
        nextButton.setOnClickListener(view -> turnPage(1));
        findViewById(R.id.btn_hex_back).setOnClickListener(view -> confirmExit());

        final Pending request = pending;
        pending = null;
        if (request == null) {
            statusView.setText(tr("没有可用的内存组件", "No memory component available"));
            renderRows();
            return;
        }
        try {
            document = new HexDocument(request.store, request.label);
        } catch (RuntimeException error) {
            statusView.setText(tr("无法打开 HEX 编辑器: ", "Unable to open HEX editor: ") + error.getMessage());
            renderRows();
            return;
        }
        pageStart = 0;
        renderAll();
    }

    @SuppressLint("GestureBackNavigation")
    @Override
    public void onBackPressed() {
        confirmExit();
    }

    private void renderAll() {
        updateStatus();
        renderRows();
    }

    private void updateStatus() {
        if (document == null) {
            return;
        }
        final String source = document.sourceName() == null ? tr("（无镜像）", "(no image)") : document.sourceName();
        final String dirty = document.isModified() ? tr("● 未保存修改", "● Unsaved changes") : tr("已保存", "Saved");
        statusView.setText(String.format(Locale.ROOT,
                tr("%s · %s · 地址 %d 位（%d 字）· 数据 %d 位 · 镜像 %s", "%s · %s · Address %d-bit (%d words) · Data %d-bit · Image %s"),
                document.label(), dirty, document.addressWidth(), document.depth(),
                document.dataWidth(), source));
    }

    private void renderRows() {
        rowsView.removeAllViews();
        if (document == null) {
            prevButton.setEnabled(false);
            nextButton.setEnabled(false);
            return;
        }
        final long maxPage = ((document.depth() - 1) / ROWS_PER_PAGE) * ROWS_PER_PAGE;
        prevButton.setEnabled(pageStart > 0);
        nextButton.setEnabled(pageStart + ROWS_PER_PAGE < document.depth());
        if (pageStart > maxPage) {
            pageStart = maxPage;
        }
        for (int i = 0; i < ROWS_PER_PAGE; i++) {
            final long address = pageStart + i;
            if (address >= document.depth()) {
                break;
            }
            final String addressText = document.formatAddress(address);
            final String wordText;
            try {
                wordText = document.wordText(address);
            } catch (RuntimeException error) {
                rowsView.addView(buildRow(addressText, tr("错误: ", "Error: ") + error.getMessage()));
                continue;
            }
            final LinearLayout row = buildRow(addressText, wordText);
            row.setOnClickListener(view -> {
                addressInput.setText(document.formatAddress(address));
                valueInput.setText(wordText);
                addressInput.setSelection(addressInput.getText().length());
            });
            rowsView.addView(row);
        }
    }

    private LinearLayout buildRow(String addressText, String valueText) {
        final LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(8, 10, 8, 10);
        row.setBackgroundColor(palette != null ? palette.panel : getColor(R.color.panel));

        final TextView addressView = new TextView(this);
        addressView.setText(addressText);
        addressView.setTextColor(palette != null ? palette.accent : getColor(R.color.accent));
        addressView.setTextSize(14);
        addressView.setTypeface(Typeface.MONOSPACE);
        addressView.setLayoutParams(new LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        row.addView(addressView);

        final TextView valueView = new TextView(this);
        valueView.setText(valueText);
        valueView.setTextColor(palette != null ? palette.textPrimary : getColor(R.color.text_primary));
        valueView.setTextSize(14);
        valueView.setTypeface(Typeface.MONOSPACE);
        valueView.setGravity(Gravity.END);
        valueView.setLayoutParams(new LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        row.addView(valueView);
        return row;
    }

    private void jumpToAddress() {
        if (document == null) {
            return;
        }
        try {
            final long address = document.parseAddress(addressInput.getText().toString());
            pageStart = (address / ROWS_PER_PAGE) * ROWS_PER_PAGE;
            addressInput.setText(document.formatAddress(address));
            valueInput.setText(document.wordText(address));
            renderRows();
        } catch (IllegalArgumentException error) {
            toast(error.getMessage());
        }
    }

    private void writeWord() {
        if (document == null) {
            return;
        }
        try {
            final long address = document.parseAddress(addressInput.getText().toString());
            final long value = document.parseWord(valueInput.getText().toString());
            document.setWord(address, value);
            pageStart = (address / ROWS_PER_PAGE) * ROWS_PER_PAGE;
            valueInput.setText(document.formatWord(value));
            renderAll();
            toast("已写入 " + document.formatAddress(address) + " = "
                    + document.formatWord(value),
                    "Wrote " + document.formatAddress(address) + " = "
                    + document.formatWord(value));
        } catch (IllegalArgumentException error) {
            toast(error.getMessage());
        }
    }

    private void turnPage(int direction) {
        if (document == null) {
            return;
        }
        final long target = pageStart + (long) direction * ROWS_PER_PAGE;
        if (target < 0 || target >= document.depth()) {
            return;
        }
        pageStart = target;
        renderRows();
    }

    private void confirmClear() {
        if (document == null) {
            return;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(tr("清空内存", "Clear memory"))
                .setMessage(tr("将把真实内存内容全部清零，确定继续吗？", "This will zero all live memory contents. Continue?"))
                .setPositiveButton(tr("清空", "Clear"), (dialog, which) -> {
                    try {
                        document.clear();
                    } catch (RuntimeException error) {
                        toast("清空失败: " + error.getMessage(), "Clear failed: " + error.getMessage());
                        return;
                    }
                    renderAll();
                    toast("内存已清空", "Memory cleared");
                })
                .setNegativeButton(tr("取消", "Cancel"), null)
                .show();
    }

    private void openImage() {
        if (document == null) {
            return;
        }
        final Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*");
        startActivityForResult(intent, REQUEST_OPEN);
    }

    private void saveImage() {
        if (document == null) {
            return;
        }
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("text/plain")
                .putExtra(Intent.EXTRA_TITLE, "memory.hex");
        startActivityForResult(intent, REQUEST_SAVE);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            return;
        }
        final Uri uri = data.getData();
        final String name = displayName(uri);
        if (requestCode == REQUEST_OPEN) {
            io.execute(() -> loadImage(uri, name));
        } else if (requestCode == REQUEST_SAVE) {
            io.execute(() -> saveImage(uri, name));
        }
    }

    private void loadImage(Uri uri, String name) {
        final String text;
        try (InputStream input = getContentResolver().openInputStream(uri);
                BufferedReader reader = input == null ? null
                        : new BufferedReader(new InputStreamReader(input, StandardCharsets.UTF_8))) {
            if (reader == null) {
                throw new IOException("无法打开输入流");
            }
            final StringBuilder builder = new StringBuilder();
            final char[] buffer = new char[8192];
            int read;
            while ((read = reader.read(buffer)) >= 0) {
                builder.append(buffer, 0, read);
            }
            text = builder.toString();
        } catch (IOException | RuntimeException error) {
            runOnUiThread(() -> toast("打开镜像失败: " + error.getMessage(), "Open image failed: " + error.getMessage()));
            return;
        }
        runOnUiThread(() -> {
            if (document == null) {
                return;
            }
            try {
                document.loadHex(text, name);
                pageStart = 0;
                renderAll();
                toast("已载入镜像 " + name + "（" + document.loadedWordCount() + " 条记录）",
                        "Loaded image " + name + " (" + document.loadedWordCount() + " records)");
            } catch (RuntimeException error) {
                toast("HEX 解析失败: " + error.getMessage(), "HEX parse failed: " + error.getMessage());
            }
        });
    }

    private void saveImage(Uri uri, String name) {
        if (document == null) {
            return;
        }
        final String text;
        try {
            text = document.exportHex();
        } catch (RuntimeException error) {
            runOnUiThread(() -> toast("生成 HEX 失败: " + error.getMessage(), "Generate HEX failed: " + error.getMessage()));
            return;
        }
        try (OutputStream output = getContentResolver().openOutputStream(uri)) {
            if (output == null) {
                throw new IOException("无法打开输出流");
            }
            output.write(text.getBytes(StandardCharsets.UTF_8));
            output.flush();
        } catch (IOException | RuntimeException error) {
            runOnUiThread(() -> toast("保存镜像失败: " + error.getMessage(), "Save image failed: " + error.getMessage()));
            return;
        }
        runOnUiThread(() -> {
            if (document == null) {
                return;
            }
            document.markSaved(name);
            updateStatus();
            toast("镜像已保存: " + name, "Image saved: " + name);
        });
    }

    private String displayName(Uri uri) {
        final String last = uri.getLastPathSegment();
        if (last == null || last.isEmpty()) {
            return "memory.hex";
        }
        final int slash = last.lastIndexOf('/');
        return slash >= 0 && slash + 1 < last.length() ? last.substring(slash + 1) : last;
    }

    private void confirmExit() {
        if (document == null || !document.isModified()) {
            finish();
            return;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(tr("未保存修改", "Unsaved changes"))
                .setMessage(tr("内存内容已修改但尚未保存镜像，确定离开吗？", "Memory contents were modified but not saved to an image. Leave anyway?"))
                .setPositiveButton(tr("离开", "Leave"), (dialog, which) -> finish())
                .setNegativeButton(tr("取消", "Cancel"), null)
                .show();
    }

    private void toast(String message) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
    }

    private void toast(String zh, String en) {
        Toast.makeText(this, PreferenceApplier.tr(this, preferences, zh, en),
                Toast.LENGTH_SHORT).show();
    }

    @Override
    protected void onDestroy() {
        if (Build.VERSION.SDK_INT >= 33 && backCallback != null) {
            getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(backCallback);
            backCallback = null;
        }
        super.onDestroy();
        io.shutdownNow();
    }
}
