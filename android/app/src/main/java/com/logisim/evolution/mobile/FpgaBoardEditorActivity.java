package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.res.AssetManager;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.FpgaBoard;
import com.logisim.evolution.mobile.core.FpgaBoardCatalog;
import com.logisim.evolution.mobile.core.FpgaBoardEditor;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Custom FPGA board editor UI over {@link FpgaBoardEditor}: loads a bundled board from
 * assets, edits board metadata, IO components and pins, validates the draft, previews
 * diagnostics and saves the serialized board XML plus catalog JSON to a user-selected
 * SAF directory (falling back to the app cache).
 */
public final class FpgaBoardEditorActivity extends Activity {

    private PreferencesStore preferences;
    private PreferenceApplier.Palette palette;

    private boolean appliedEnglish;

    @Override
    protected void attachBaseContext(Context newBase) {
        super.attachBaseContext(PreferenceApplier.localizedBaseContext(newBase));
        appliedEnglish = PreferenceApplier.prefersEnglish(newBase);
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
        PreferenceApplier.localize(this, R.id.btn_fpga_editor_validate, preferences, R.string.fpga_editor_action_validate, "Validate");
        PreferenceApplier.localize(this, R.id.btn_fpga_editor_save, preferences, R.string.fpga_editor_action_save, "Save");
        PreferenceApplier.localize(this, R.id.btn_fpga_editor_reset, preferences, R.string.fpga_editor_action_reset, "Reset");
        PreferenceApplier.localize(this, R.id.btn_fpga_editor_add_pin, preferences, R.string.fpga_editor_action_add_pin, "Add pin");
        PreferenceApplier.localize(this, R.id.btn_fpga_editor_bulk_add, preferences, R.string.fpga_editor_action_bulk_add, "Bulk add pins");
        PreferenceApplier.localize(this, R.id.btn_fpga_editor_add_component, preferences, R.string.fpga_editor_action_add_component, "Add component");
        PreferenceApplier.localize(this, R.id.btn_fpga_editor_back, preferences, R.string.fpga_editor_action_back, "Back");
    }

    public static final String EXTRA_BOARD_ID =
            "com.logisim.evolution.mobile.extra.FPGA_BOARD_ID";

    private static final int REQUEST_SAVE_DIR = 61;
    private static final String BOARDS_DIR = "boards";
    private static final String CACHE_DIR_NAME = "fpga-board-editor";

    private static final int COLOR_TEXT = 0xFFE2E8F0;
    private static final int COLOR_TEXT_DIM = 0xFF94A3B8;
    private static final int COLOR_ERROR = 0xFFF87171;
    private static final int COLOR_ACCENT = 0xFF38BDF8;

    private static final String[] DIRECTION_VALUES = {"input", "output", "bidir"};

    /** Opens the board editor for the given bundled board id. */
    public static void open(Context context, String boardId) {
        if (context == null) {
            return;
        }
        final Intent intent = new Intent(context, FpgaBoardEditorActivity.class)
                .putExtra(EXTRA_BOARD_ID, boardId == null ? "" : boardId);
        context.startActivity(intent);
    }

    private final ExecutorService io = Executors.newSingleThreadExecutor();

    private TextView status;
    private TextView diagnostics;
    private LinearLayout componentsContainer;

    private EditText fieldId;
    private EditText fieldName;
    private EditText fieldVendor;
    private EditText fieldFamily;
    private EditText fieldPart;
    private EditText fieldPackage;
    private EditText fieldSpeed;
    private EditText fieldClockPin;
    private EditText fieldClockFreq;
    private EditText fieldTemperature;
    private EditText fieldFlash;
    private Spinner spinnerClockIo;
    private Spinner spinnerClockPull;
    private Spinner spinnerDefaultIo;
    private Spinner spinnerUnusedPull;

    private FpgaBoardCatalog catalog;
    private FpgaBoard originalBoard;
    private FpgaBoardEditor editor;

    private String pendingXml;
    private String pendingCatalogJson;
    private String pendingBoardFileName;

    private static final class AssetSource implements FpgaBoardCatalog.AssetSource {
        private final AssetManager assets;

        AssetSource(AssetManager assets) {
            this.assets = assets;
        }

        @Override
        public InputStream open(String path) throws IOException {
            return assets.open(path);
        }

        @Override
        public List<String> list(String directory) throws IOException {
            final String[] names = assets.list(directory);
            return names == null ? new ArrayList<>() : Arrays.asList(names);
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_fpga_board_editor);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });

        status = findViewById(R.id.fpga_editor_status);
        diagnostics = findViewById(R.id.fpga_editor_diagnostics);
        componentsContainer = findViewById(R.id.fpga_editor_components);

        fieldId = findViewById(R.id.fpga_editor_id);
        fieldName = findViewById(R.id.fpga_editor_name);
        fieldVendor = findViewById(R.id.fpga_editor_vendor);
        fieldFamily = findViewById(R.id.fpga_editor_family);
        fieldPart = findViewById(R.id.fpga_editor_part);
        fieldPackage = findViewById(R.id.fpga_editor_package);
        fieldSpeed = findViewById(R.id.fpga_editor_speed);
        fieldClockPin = findViewById(R.id.fpga_editor_clock_pin);
        fieldClockFreq = findViewById(R.id.fpga_editor_clock_freq);
        fieldTemperature = findViewById(R.id.fpga_editor_temperature);
        fieldFlash = findViewById(R.id.fpga_editor_flash);
        spinnerClockIo = findViewById(R.id.fpga_editor_clock_io);
        spinnerClockPull = findViewById(R.id.fpga_editor_clock_pull);
        spinnerDefaultIo = findViewById(R.id.fpga_editor_default_io);
        spinnerUnusedPull = findViewById(R.id.fpga_editor_unused_pull);

        setupSpinner(spinnerClockIo, FpgaBoardEditor.IO_STANDARDS);
        setupSpinner(spinnerClockPull, FpgaBoardEditor.PULL_BEHAVIORS);
        setupSpinner(spinnerDefaultIo, FpgaBoardEditor.IO_STANDARDS);
        setupSpinner(spinnerUnusedPull, FpgaBoardEditor.PULL_BEHAVIORS);

        findViewById(R.id.btn_fpga_editor_validate).setOnClickListener(view -> validateDraft());
        findViewById(R.id.btn_fpga_editor_save).setOnClickListener(view -> saveDraft());
        findViewById(R.id.btn_fpga_editor_reset).setOnClickListener(view -> resetDraft());
        findViewById(R.id.btn_fpga_editor_add_pin).setOnClickListener(view -> beginAddPin());
        findViewById(R.id.btn_fpga_editor_bulk_add).setOnClickListener(view -> beginBulkAddPins());
        findViewById(R.id.btn_fpga_editor_add_component)
                .setOnClickListener(view -> beginAddComponent());
        findViewById(R.id.btn_fpga_editor_back).setOnClickListener(view -> finish());

        final String boardId = getIntent() == null ? ""
                : getIntent().getStringExtra(EXTRA_BOARD_ID);
        setStatus(getString(R.string.fpga_editor_status_loading), false);
        loadBoard(boardId == null ? "" : boardId);
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        io.shutdownNow();
    }

    private boolean isAlive() {
        return !isFinishing() && !isDestroyed();
    }

    private void setupSpinner(Spinner spinner, List<String> values) {
        final ArrayAdapter<String> adapter = new ArrayAdapter<>(this,
                android.R.layout.simple_spinner_item, values);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        spinner.setAdapter(adapter);
    }

    private static void selectSpinner(Spinner spinner, List<String> values, String current) {
        final int index = values.indexOf(current);
        if (index >= 0) {
            spinner.setSelection(index);
        }
    }

    private static String spinnerValue(Spinner spinner, List<String> values, String fallback) {
        final int position = spinner.getSelectedItemPosition();
        if (position >= 0 && position < values.size()) {
            return values.get(position);
        }
        return fallback;
    }

    private void setStatus(String message, boolean error) {
        status.setText(message);
        status.setTextColor(error ? COLOR_ERROR : primaryText());
    }

    private void showToast(String message) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
    }

    private static String describe(Throwable error) {
        if (error == null) {
            return "unknown";
        }
        final String message = error.getMessage();
        return message == null || message.isEmpty()
                ? error.getClass().getSimpleName() : message;
    }

    // ---------------------------------------------------------------------------------------------
    // Loading and binding

    private void loadBoard(String boardId) {
        io.execute(() -> {
            FpgaBoardCatalog loadedCatalog = null;
            FpgaBoard loadedBoard = null;
            String error = null;
            try {
                loadedCatalog = FpgaBoardCatalog.loadFromAssets(new AssetSource(getAssets()),
                        BOARDS_DIR);
                loadedBoard = loadedCatalog.board(boardId);
                if (loadedBoard == null) {
                    error = getString(R.string.fpga_editor_board_missing, boardId);
                }
            } catch (Throwable failure) {
                error = describe(failure);
            }
            final FpgaBoardCatalog finalCatalog = loadedCatalog;
            final FpgaBoard finalBoard = loadedBoard;
            final String finalError = error;
            runOnUiThread(() -> {
                if (!isAlive()) {
                    return;
                }
                if (finalError != null || finalBoard == null) {
                    final String message = finalError == null
                            ? getString(R.string.fpga_editor_board_missing, boardId)
                            : getString(R.string.fpga_editor_load_failed, finalError);
                    setStatus(message, true);
                    return;
                }
                catalog = finalCatalog;
                originalBoard = finalBoard;
                editor = FpgaBoardEditor.forBoard(finalBoard);
                bindFields();
                renderComponents();
                diagnostics.setText("");
                setStatus(getString(R.string.fpga_editor_loaded, finalBoard.id()), false);
            });
        });
    }

    private void bindFields() {
        if (editor == null) {
            return;
        }
        final FpgaBoardEditor.DraftBoard board = editor.board();
        fieldId.setText(board.id);
        fieldName.setText(board.name);
        fieldVendor.setText(board.vendor);
        fieldFamily.setText(board.family);
        fieldPart.setText(board.part);
        fieldPackage.setText(board.packageName);
        fieldSpeed.setText(board.speedGrade);
        fieldClockPin.setText(board.clockPin);
        fieldClockFreq.setText(Long.toString(board.clockFrequencyHz));
        fieldTemperature.setText(board.temperature);
        fieldFlash.setText(board.flashName);
        selectSpinner(spinnerClockIo, FpgaBoardEditor.IO_STANDARDS, board.clockIoStandard);
        selectSpinner(spinnerClockPull, FpgaBoardEditor.PULL_BEHAVIORS, board.clockPullBehavior);
        selectSpinner(spinnerDefaultIo, FpgaBoardEditor.IO_STANDARDS, board.defaultIoStandard);
        selectSpinner(spinnerUnusedPull, FpgaBoardEditor.PULL_BEHAVIORS,
                board.unusedPinsPullBehavior);
    }

    /** Copies the editable metadata fields into the draft before validate/save. */
    private void applyFields() {
        if (editor == null) {
            return;
        }
        final FpgaBoardEditor.DraftBoard board = editor.board();
        board.id = fieldId.getText().toString().trim();
        board.name = fieldName.getText().toString().trim();
        board.vendor = fieldVendor.getText().toString().trim();
        board.family = fieldFamily.getText().toString().trim();
        board.part = fieldPart.getText().toString().trim();
        board.packageName = fieldPackage.getText().toString().trim();
        board.speedGrade = fieldSpeed.getText().toString().trim();
        board.clockPin = fieldClockPin.getText().toString().trim();
        board.temperature = fieldTemperature.getText().toString().trim();
        board.flashName = fieldFlash.getText().toString().trim();
        final String freqText = fieldClockFreq.getText().toString().trim();
        try {
            board.clockFrequencyHz = Long.parseLong(freqText);
        } catch (NumberFormatException error) {
            board.clockFrequencyHz = -1L;
        }
        board.clockIoStandard = spinnerValue(spinnerClockIo,
                FpgaBoardEditor.IO_STANDARDS, board.clockIoStandard);
        board.clockPullBehavior = spinnerValue(spinnerClockPull,
                FpgaBoardEditor.PULL_BEHAVIORS, board.clockPullBehavior);
        board.defaultIoStandard = spinnerValue(spinnerDefaultIo,
                FpgaBoardEditor.IO_STANDARDS, board.defaultIoStandard);
        board.unusedPinsPullBehavior = spinnerValue(spinnerUnusedPull,
                FpgaBoardEditor.PULL_BEHAVIORS, board.unusedPinsPullBehavior);
    }

    // ---------------------------------------------------------------------------------------------
    // Components and pins rendering

    private void renderComponents() {
        componentsContainer.removeAllViews();
        if (editor == null) {
            return;
        }
        final List<FpgaBoardEditor.DraftComponent> components = editor.board().components;
        if (components.isEmpty()) {
            final TextView empty = new TextView(this);
            empty.setText(R.string.fpga_editor_pin_empty);
            empty.setTextColor(palette != null ? palette.textSecondary : COLOR_TEXT_DIM);
            empty.setTextSize(12f);
            empty.setPadding(dp(8), dp(8), dp(8), dp(8));
            componentsContainer.addView(empty);
            return;
        }
        for (int c = 0; c < components.size(); c++) {
            componentsContainer.addView(buildComponentCard(c, components.get(c)));
        }
    }

    private LinearLayout buildComponentCard(int componentIndex,
            FpgaBoardEditor.DraftComponent component) {
        final LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setBackgroundResource(R.drawable.bg_panel);
        card.setPadding(dp(10), dp(8), dp(10), dp(8));
        final LinearLayout.LayoutParams cardParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cardParams.bottomMargin = dp(8);
        card.setLayoutParams(cardParams);

        final String label = component.label == null || component.label.isEmpty()
                ? getString(R.string.fpga_editor_component_unlabeled) : component.label;
        final TextView title = new TextView(this);
        title.setText(getString(R.string.fpga_editor_component_title,
                component.tag, label, component.direction()));
        title.setTextColor(COLOR_ACCENT);
        title.setTextSize(13f);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(title);

        final LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        actions.setPadding(0, dp(4), 0, dp(4));
        final Button rename = makeRowButton(R.string.fpga_editor_btn_rename);
        rename.setOnClickListener(view -> promptRenameComponent(componentIndex,
                component.label == null ? "" : component.label));
        actions.addView(rename);
        final Button remove = makeRowButton(R.string.fpga_editor_btn_delete);
        remove.setOnClickListener(view -> removeComponent(componentIndex));
        actions.addView(remove);
        card.addView(actions);

        if (component.pins.isEmpty()) {
            final TextView empty = new TextView(this);
            empty.setText(R.string.fpga_editor_pin_empty);
            empty.setTextColor(palette != null ? palette.textSecondary : COLOR_TEXT_DIM);
            empty.setTextSize(12f);
            card.addView(empty);
        } else {
            for (int p = 0; p < component.pins.size(); p++) {
                card.addView(buildPinRow(componentIndex, component.pins.get(p)));
            }
        }
        return card;
    }

    private LinearLayout buildPinRow(int componentIndex, FpgaBoardEditor.DraftPin pin) {
        final LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.VERTICAL);
        row.setPadding(0, dp(4), 0, dp(4));

        final String direction = pin.direction == null ? "none" : pin.direction.xmlName();
        final String activity = pin.activityLevel == null || pin.activityLevel.isEmpty()
                ? "—" : pin.activityLevel;
        final TextView summary = new TextView(this);
        summary.setText(getString(R.string.fpga_editor_pin_title,
                pin.name, direction, pin.ioStandard, pin.pullBehavior, activity,
                pin.driveStrength));
        summary.setTextColor(primaryText());
        summary.setTextSize(12f);
        row.addView(summary);

        final LinearLayout buttons = new LinearLayout(this);
        buttons.setOrientation(LinearLayout.HORIZONTAL);
        final Button edit = makeRowButton(R.string.fpga_editor_btn_edit);
        edit.setOnClickListener(view -> showPinMenu(componentIndex, pin.name));
        buttons.addView(edit);
        final Button clock = makeRowButton(R.string.fpga_editor_btn_clock);
        clock.setOnClickListener(view -> setClockPin(pin.name));
        buttons.addView(clock);
        final Button remove = makeRowButton(R.string.fpga_editor_btn_remove);
        remove.setOnClickListener(view -> removePin(componentIndex, pin.name));
        buttons.addView(remove);
        row.addView(buttons);
        return row;
    }

    private Button makeRowButton(int labelRes) {
        final Button button = new Button(this);
        button.setText(labelRes);
        button.setTextColor(primaryText());
        button.setTextSize(12f);
        button.setAllCaps(false);
        button.setMinimumWidth(0);
        button.setMinWidth(0);
        button.setMinimumHeight(0);
        button.setMinHeight(0);
        button.setPadding(dp(12), dp(4), dp(12), dp(4));
        button.setBackgroundResource(R.drawable.bg_button);
        final LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(34));
        params.rightMargin = dp(6);
        button.setLayoutParams(params);
        return button;
    }

    // ---------------------------------------------------------------------------------------------
    // Validation and saving

    private void validateDraft() {
        if (editor == null) {
            return;
        }
        applyFields();
        final List<FpgaBoardEditor.Diagnostic> problems = editor.validateAll();
        if (problems.isEmpty()) {
            diagnostics.setText(R.string.fpga_editor_diagnostics_ok);
            setStatus(getString(R.string.fpga_editor_status_valid), false);
        } else {
            final StringBuilder text = new StringBuilder();
            for (final FpgaBoardEditor.Diagnostic problem : problems) {
                if (text.length() > 0) {
                    text.append('\n');
                }
                text.append(problem.toString());
            }
            diagnostics.setText(text.toString());
            setStatus(getString(R.string.fpga_editor_status_invalid, problems.size()), true);
        }
    }

    private void saveDraft() {
        if (editor == null) {
            return;
        }
        applyFields();
        final String xml;
        final FpgaBoardEditor.CatalogSaveResult result;
        try {
            xml = editor.serializeXml();
            result = FpgaBoardEditor.saveCatalog(catalog.boards(),
                    List.of(editor.board()));
        } catch (FpgaBoardEditor.EditorException error) {
            diagnostics.setText(error.getMessage());
            setStatus(getString(R.string.fpga_editor_save_invalid), true);
            showToast(getString(R.string.fpga_editor_save_invalid));
            return;
        }
        pendingXml = xml;
        pendingCatalogJson = result.catalogJson();
        pendingBoardFileName = editor.board().id + ".xml";
        setStatus(getString(R.string.fpga_editor_save_in_progress), false);
        final Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        try {
            startActivityForResult(intent, REQUEST_SAVE_DIR);
        } catch (ActivityNotFoundException error) {
            pendingXml = null;
            pendingCatalogJson = null;
            saveToCache();
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_SAVE_DIR) {
            return;
        }
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            saveToCache();
            return;
        }
        final Uri treeUri = data.getData();
        final String xml = pendingXml;
        final String json = pendingCatalogJson;
        final String fileName = pendingBoardFileName;
        pendingXml = null;
        pendingCatalogJson = null;
        pendingBoardFileName = null;
        if (xml == null || json == null) {
            return;
        }
        io.execute(() -> {
            try {
                final ContentResolver resolver = getContentResolver();
                final Uri parent = DocumentsContract.buildDocumentUriUsingTree(treeUri,
                        DocumentsContract.getTreeDocumentId(treeUri));
                final String xmlName = fileName == null ? "board.xml" : fileName;
                writeDocument(resolver, parent, "text/xml", xmlName, xml);
                writeDocument(resolver, parent, "application/json", "board-catalog.json", json);
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    final String message = getString(R.string.fpga_editor_save_done_dir,
                            treeUri.toString());
                    setStatus(message, false);
                    showToast(message);
                });
            } catch (Throwable failure) {
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    final String message = getString(R.string.fpga_editor_save_failed,
                            describe(failure));
                    setStatus(message, true);
                    showToast(message);
                });
            }
        });
    }

    private static void writeDocument(ContentResolver resolver, Uri parent, String mime,
            String name, String content) throws IOException {
        final Uri target = DocumentsContract.createDocument(resolver, parent, mime, name);
        if (target == null) {
            throw new IOException("cannot create document: " + name);
        }
        try (OutputStream output = resolver.openOutputStream(target, "wt")) {
            if (output == null) {
                throw new IOException("cannot open output stream for " + name);
            }
            output.write(content.getBytes(StandardCharsets.UTF_8));
            output.flush();
        }
    }

    private void saveToCache() {
        final String xml = pendingXml;
        final String json = pendingCatalogJson;
        final String fileName = pendingBoardFileName;
        pendingXml = null;
        pendingCatalogJson = null;
        pendingBoardFileName = null;
        if (xml == null || json == null) {
            return;
        }
        io.execute(() -> {
            try {
                final File dir = new File(getCacheDir(), CACHE_DIR_NAME);
                if (!dir.exists() && !dir.mkdirs()) {
                    throw new IOException("cannot create cache directory");
                }
                final File xmlFile = new File(dir, fileName == null ? "board.xml" : fileName);
                final File jsonFile = new File(dir, "board-catalog.json");
                writeFile(xmlFile, xml);
                writeFile(jsonFile, json);
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    final String message = getString(R.string.fpga_editor_save_done_cache,
                            dir.getAbsolutePath());
                    setStatus(message, false);
                    showToast(message);
                });
            } catch (Throwable failure) {
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    final String message = getString(R.string.fpga_editor_save_failed,
                            describe(failure));
                    setStatus(message, true);
                    showToast(message);
                });
            }
        });
    }

    private static void writeFile(File file, String content) throws IOException {
        try (FileOutputStream output = new FileOutputStream(file)) {
            output.write(content.getBytes(StandardCharsets.UTF_8));
            output.flush();
        }
    }

    private void resetDraft() {
        if (originalBoard == null) {
            return;
        }
        editor = FpgaBoardEditor.forBoard(originalBoard);
        bindFields();
        renderComponents();
        diagnostics.setText("");
        setStatus(getString(R.string.fpga_editor_status_reset), false);
    }

    // ---------------------------------------------------------------------------------------------
    // Component / pin mutations

    private void reportDiagnostic(FpgaBoardEditor.Diagnostic diagnostic) {
        if (diagnostic != null) {
            setStatus(diagnostic.toString(), true);
            showToast(diagnostic.toString());
            return;
        }
        renderComponents();
        setStatus(getString(R.string.fpga_editor_status_done), false);
    }

    private void removeComponent(int componentIndex) {
        applyFields();
        reportDiagnostic(editor.removeComponent(componentIndex));
    }

    private void promptRenameComponent(int componentIndex, String currentLabel) {
        final EditText input = makeInput(currentLabel,
                getString(R.string.fpga_editor_rename_component_hint));
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_rename_component_title)
                .setView(inputContainer(input))
                .setPositiveButton(R.string.fpga_editor_btn_apply, (dialog, which) -> {
                    applyFields();
                    reportDiagnostic(editor.renameComponent(componentIndex,
                            input.getText().toString()));
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void beginAddComponent() {
        if (editor == null) {
            return;
        }
        final LinearLayout container = new LinearLayout(this);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setPadding(dp(20), dp(8), dp(20), 0);
        final Spinner typeSpinner = new Spinner(this);
        setupSpinner(typeSpinner, FpgaBoardEditor.COMPONENT_TYPES);
        container.addView(typeSpinner);
        final EditText labelInput = makeInput("",
                getString(R.string.fpga_editor_add_component_label));
        container.addView(labelInput);
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_add_component_title)
                .setView(container)
                .setPositiveButton(R.string.fpga_editor_btn_add, (dialog, which) -> {
                    applyFields();
                    final String type = spinnerValue(typeSpinner,
                            FpgaBoardEditor.COMPONENT_TYPES,
                            FpgaBoardEditor.COMPONENT_TYPES.get(0));
                    final FpgaBoardEditor.DraftComponent component =
                            new FpgaBoardEditor.DraftComponent(type,
                                    labelInput.getText().toString());
                    reportDiagnostic(editor.addComponent(component));
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void beginAddPin() {
        if (editor == null) {
            return;
        }
        chooseComponent(componentIndex -> {
            final LinearLayout container = new LinearLayout(this);
            container.setOrientation(LinearLayout.VERTICAL);
            container.setPadding(dp(20), dp(8), dp(20), 0);
            final EditText nameInput = makeInput("",
                    getString(R.string.fpga_editor_add_pin_hint));
            container.addView(nameInput);
            final Spinner directionSpinner = new Spinner(this);
            setupSpinner(directionSpinner, Arrays.asList(DIRECTION_VALUES));
            container.addView(directionSpinner);
            PreferenceApplier.dialogBuilder(this, preferences)
                    .setTitle(R.string.fpga_editor_add_pin_title)
                    .setView(container)
                    .setPositiveButton(R.string.fpga_editor_btn_add, (dialog, which) -> {
                        applyFields();
                        final FpgaBoardEditor.Direction direction = parseDirection(
                                spinnerValue(directionSpinner,
                                        Arrays.asList(DIRECTION_VALUES), "bidir"));
                        reportDiagnostic(editor.addPin(componentIndex,
                                nameInput.getText().toString(), direction));
                    })
                    .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                    .show();
        });
    }

    private void beginBulkAddPins() {
        if (editor == null) {
            return;
        }
        chooseComponent(componentIndex -> {
            final LinearLayout container = new LinearLayout(this);
            container.setOrientation(LinearLayout.VERTICAL);
            container.setPadding(dp(20), dp(8), dp(20), 0);
            final EditText namesInput = makeInput("",
                    getString(R.string.fpga_editor_bulk_hint));
            container.addView(namesInput);
            final Spinner directionSpinner = new Spinner(this);
            setupSpinner(directionSpinner, Arrays.asList(DIRECTION_VALUES));
            container.addView(directionSpinner);
            PreferenceApplier.dialogBuilder(this, preferences)
                    .setTitle(R.string.fpga_editor_bulk_title)
                    .setView(container)
                    .setPositiveButton(R.string.fpga_editor_btn_add, (dialog, which) -> {
                        applyFields();
                        final List<String> names = new ArrayList<>();
                        for (final String token : namesInput.getText().toString().split(",")) {
                            final String name = token.trim();
                            if (!name.isEmpty()) {
                                names.add(name);
                            }
                        }
                        final FpgaBoardEditor.Direction direction = parseDirection(
                                spinnerValue(directionSpinner,
                                        Arrays.asList(DIRECTION_VALUES), "bidir"));
                        reportDiagnostic(editor.bulkAddPins(componentIndex, names, direction));
                    })
                    .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                    .show();
        });
    }

    private interface ComponentChoice {
        void onChosen(int componentIndex);
    }

    private void chooseComponent(ComponentChoice choice) {
        if (editor == null) {
            return;
        }
        final List<FpgaBoardEditor.DraftComponent> components = editor.board().components;
        if (components.isEmpty()) {
            return;
        }
        if (components.size() == 1) {
            choice.onChosen(0);
            return;
        }
        final String[] labels = new String[components.size()];
        for (int i = 0; i < components.size(); i++) {
            final FpgaBoardEditor.DraftComponent component = components.get(i);
            final String label = component.label == null || component.label.isEmpty()
                    ? getString(R.string.fpga_editor_component_unlabeled) : component.label;
            labels[i] = (i + 1) + ". " + component.tag + " · " + label;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_choose_component)
                .setItems(labels, (dialog, which) -> choice.onChosen(which))
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void showPinMenu(int componentIndex, String pinName) {
        final String[] items = {
            getString(R.string.fpga_editor_btn_rename),
            getString(R.string.fpga_editor_pin_direction_title),
            getString(R.string.fpga_editor_pin_io_title),
            getString(R.string.fpga_editor_pin_pull_title),
            getString(R.string.fpga_editor_pin_activity_title),
            getString(R.string.fpga_editor_pin_drive_title),
            getString(R.string.fpga_editor_btn_clock),
            getString(R.string.fpga_editor_btn_remove)
        };
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(getString(R.string.fpga_editor_pin_actions_title, pinName))
                .setItems(items, (dialog, which) -> {
                    switch (which) {
                        case 0 -> promptRenamePin(pinName);
                        case 1 -> choosePinDirection(pinName);
                        case 2 -> choosePinIoStandard(pinName);
                        case 3 -> choosePinPullBehavior(pinName);
                        case 4 -> choosePinActivityLevel(pinName);
                        case 5 -> choosePinDriveStrength(pinName);
                        case 6 -> setClockPin(pinName);
                        case 7 -> removePin(componentIndex, pinName);
                        default -> {
                        }
                    }
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void promptRenamePin(String pinName) {
        final EditText input = makeInput(pinName,
                getString(R.string.fpga_editor_pin_rename_hint));
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(getString(R.string.fpga_editor_pin_rename_title))
                .setView(inputContainer(input))
                .setPositiveButton(R.string.fpga_editor_btn_apply, (dialog, which) -> {
                    applyFields();
                    final FpgaBoardEditor.DraftPin pin = editor.findPin(pinName);
                    final String oldName = pin == null ? pinName : pin.name;
                    final FpgaBoardEditor.Diagnostic diagnostic = editor.renamePin(oldName,
                            input.getText().toString());
                    if (diagnostic == null &&
                            oldName.equalsIgnoreCase(editor.board().clockPin)) {
                        fieldClockPin.setText(editor.board().clockPin);
                    }
                    reportDiagnostic(diagnostic);
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void choosePinDirection(String pinName) {
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_pin_direction_title)
                .setItems(DIRECTION_VALUES, (dialog, which) -> {
                    applyFields();
                    reportDiagnostic(editor.setPinDirection(pinName,
                            parseDirection(DIRECTION_VALUES[which])));
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private static <T> String[] toArray(List<T> values) {
        final String[] out = new String[values.size()];
        for (int i = 0; i < values.size(); i++) {
            out[i] = String.valueOf(values.get(i));
        }
        return out;
    }

    private void choosePinIoStandard(String pinName) {
        final String[] options = toArray(FpgaBoardEditor.IO_STANDARDS);
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_pin_io_title)
                .setItems(options, (dialog, which) -> {
                    applyFields();
                    reportDiagnostic(editor.setPinIoStandard(pinName, options[which]));
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void choosePinPullBehavior(String pinName) {
        final String[] options = toArray(FpgaBoardEditor.PULL_BEHAVIORS);
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_pin_pull_title)
                .setItems(options, (dialog, which) -> {
                    applyFields();
                    reportDiagnostic(editor.setPinPullBehavior(pinName, options[which]));
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void choosePinActivityLevel(String pinName) {
        final String[] options = new String[FpgaBoardEditor.ACTIVITY_LEVELS.size() + 1];
        options[0] = getString(R.string.fpga_editor_activity_none);
        for (int i = 0; i < FpgaBoardEditor.ACTIVITY_LEVELS.size(); i++) {
            options[i + 1] = FpgaBoardEditor.ACTIVITY_LEVELS.get(i);
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_pin_activity_title)
                .setItems(options, (dialog, which) -> {
                    applyFields();
                    final String value = which == 0 ? "" : options[which];
                    reportDiagnostic(editor.setPinActivityLevel(pinName, value));
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void choosePinDriveStrength(String pinName) {
        final String[] options = toArray(FpgaBoardEditor.DRIVE_STRENGTHS);
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_editor_pin_drive_title)
                .setItems(options, (dialog, which) -> {
                    applyFields();
                    reportDiagnostic(editor.setPinDriveStrength(pinName, options[which]));
                })
                .setNegativeButton(R.string.fpga_editor_btn_cancel, null)
                .show();
    }

    private void setClockPin(String pinName) {
        if (editor == null) {
            return;
        }
        applyFields();
        final FpgaBoardEditor.Diagnostic diagnostic = editor.setClockPin(pinName);
        if (diagnostic == null) {
            fieldClockPin.setText(editor.board().clockPin);
            renderComponents();
            setStatus(getString(R.string.fpga_editor_status_clock_set,
                    editor.board().clockPin), false);
        } else {
            setStatus(diagnostic.toString(), true);
            showToast(diagnostic.toString());
        }
    }

    private void removePin(int componentIndex, String pinName) {
        applyFields();
        reportDiagnostic(editor.removePin(componentIndex, pinName));
    }

    private static FpgaBoardEditor.Direction parseDirection(String value) {
        final FpgaBoardEditor.Direction direction =
                FpgaBoardEditor.Direction.fromString(value);
        return direction == null ? FpgaBoardEditor.Direction.BIDIRECTIONAL : direction;
    }

    private EditText makeInput(String text, String hint) {
        final EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setTextColor(primaryText());
        input.setHintTextColor(COLOR_TEXT_DIM);
        input.setHint(hint);
        input.setText(text == null ? "" : text);
        return input;
    }

    private LinearLayout inputContainer(EditText input) {
        final LinearLayout container = new LinearLayout(this);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setPadding(dp(20), dp(8), dp(20), 0);
        container.addView(input);
        return container;
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private int primaryText() {
        return palette != null ? palette.textPrimary : COLOR_TEXT;
    }
}
