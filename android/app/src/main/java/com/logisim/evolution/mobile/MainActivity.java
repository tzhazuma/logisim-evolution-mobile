package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.view.KeyEvent;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.AutoSaveController;
import com.logisim.evolution.mobile.core.LegacyCircMigrator;
import com.logisim.evolution.mobile.core.RecentProjectStore;

import java.io.FileNotFoundException;
import java.io.InputStream;
import java.text.DateFormat;
import java.util.Date;
import java.util.List;

public class MainActivity extends Activity implements CircuitView.Listener {

    private static final long AUTO_SAVE_DEBOUNCE_MS = 1200L;
    private static final String LEGACY_RECENT_ID = "legacy:default";
    private static final int REQUEST_OPEN_CIRC = 40;

    private static final int RECENT_OK = 0;
    private static final int RECENT_PERMISSION_LOST = 1;
    private static final int RECENT_MISSING = 2;
    private static final int RECENT_INVALID = 3;

    private CircuitStore store;
    private RecoveryRepository recoveryRepository;
    private RecentProjectRepository recentRepository;
    private RecentProjectStore recentProjects;
    private AutoSaveController autoSaveController;
    private CircuitView circuitView;
    private TextView statusText;
    private TextView saveStatusText;
    private TextView hintText;
    private TextView selectedText;

    private Button selectButton;
    private Button wireButton;
    private Button deleteButton;
    private Button undoButton;
    private Button redoButton;
    private Button editLabelButton;
    private Button copyButton;
    private Button pasteButton;
    private Button duplicateButton;
    private Button[] addButtons;
    private boolean recoveryPromptActive;
    private PreferencesStore preferences;
    private CircuitView.Mode currentMode = CircuitView.Mode.SELECT;
    private ComponentType currentAddType;
    private Circuit lastRenderedCircuit;
    private CircuitSimulator.Result lastRenderedResult;
    private final ComponentType[] addTypes = {
            ComponentType.INPUT,
            ComponentType.OUTPUT,
            ComponentType.AND,
            ComponentType.OR,
            ComponentType.XOR,
            ComponentType.NOT,
            ComponentType.NAND,
            ComponentType.NOR
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);
        SystemInsetsHelper.apply(findViewById(R.id.main_root));

        preferences = new PreferencesStore(this);
        store = new CircuitStore(this);
        recoveryRepository = new RecoveryRepository(this);
        recentRepository = new RecentProjectRepository(this);
        recentProjects = recentRepository.load();
        circuitView = findViewById(R.id.circuit_view);
        circuitView.setContentDescription(getString(R.string.a11y_circuit_canvas));
        circuitView.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
        statusText = findViewById(R.id.status_text);
        saveStatusText = findViewById(R.id.save_status_text);
        hintText = findViewById(R.id.hint_text);
        selectedText = findViewById(R.id.selected_text);

        setupAutoSave();
        setupButtons();
        circuitView.setListener(this);

        Circuit saved = store.load();
        Circuit circuit = saved != null ? saved : CircuitStore.loadDefault(this);
        circuitView.setCircuit(circuit);
        autoSaveController.resetClean();
        updateModeButtons(CircuitView.Mode.SELECT, null);
        updateHistoryButtons(false, false);
        hintText.setText(R.string.hint_select);
        rememberLegacy(circuit);
        maybeOfferRecovery();
        applyPreferencesUi();
    }

    private void setupAutoSave() {
        Handler handler = new Handler(Looper.getMainLooper());
        autoSaveController = new AutoSaveController(
                new AutoSaveController.Scheduler() {
                    @Override
                    public void schedule(Runnable task, long delayMillis) {
                        handler.postDelayed(task, delayMillis);
                    }

                    @Override
                    public void cancel(Runnable task) {
                        handler.removeCallbacks(task);
                    }
                },
                this::saveCurrentCircuit,
                AUTO_SAVE_DEBOUNCE_MS);
        autoSaveController.setListener(new AutoSaveController.Listener() {
            @Override
            public void onDirtyChanged(boolean dirty) {
                if (saveStatusText != null) {
                    saveStatusText.setText(dirty
                            ? R.string.save_status_dirty : R.string.save_status_saved);
                }
            }

            @Override
            public void onSaveResult(boolean success) {
                if (saveStatusText != null) {
                    saveStatusText.setText(success
                            ? R.string.save_status_saved : R.string.save_status_failed);
                }
            }
        });
    }

    private boolean saveCurrentCircuit() {
        Circuit circuit = circuitView == null ? null : circuitView.getCircuit();
        if (circuit == null) {
            return false;
        }
        String json = CircuitJson.toJson(circuit);
        if (json == null) {
            return false;
        }
        boolean saved = store.save(circuit);
        if (saved) {
            recoveryRepository.markCompleted(System.currentTimeMillis());
            rememberLegacy(circuit);
        }
        return saved;
    }

    private void rememberLegacy(Circuit circuit) {
        if (circuit == null) {
            return;
        }
        String title = circuit.name == null || circuit.name.isEmpty()
                ? getString(R.string.recent_untitled) : circuit.name;
        recentProjects = recentRepository.load();
        recentProjects.record(LEGACY_RECENT_ID, RecentProjectStore.KIND_LEGACY,
                title, "", System.currentTimeMillis());
        recentRepository.save(recentProjects);
    }

    private void maybeOfferRecovery() {
        String draftJson = recoveryRepository.pendingDraftJson();
        if (draftJson == null) {
            return;
        }
        Circuit pending = CircuitJson.fromJson(draftJson);
        if (pending == null) {
            return;
        }
        showRecoveryDialog(pending, recoveryRepository.pendingTimestamp());
    }

    private void showRecoveryDialog(Circuit pending, long timestamp) {
        recoveryPromptActive = true;
        String when = timestamp > 0
                ? DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT)
                        .format(new Date(timestamp))
                : getString(R.string.recovery_unknown_time);
        String name = pending.name == null || pending.name.isEmpty()
                ? getString(R.string.recent_untitled) : pending.name;
        new AlertDialog.Builder(this)
                .setTitle(R.string.recovery_title)
                .setMessage(getString(R.string.recovery_message, name, when))
                .setCancelable(false)
                .setPositiveButton(R.string.recovery_restore,
                        (dialog, which) -> restorePendingDraft(pending))
                .setNegativeButton(R.string.recovery_discard,
                        (dialog, which) -> discardPendingDraft())
                .show();
    }

    private void restorePendingDraft(Circuit pending) {
        recoveryPromptActive = false;
        circuitView.setCircuit(pending);
        circuitView.setMode(CircuitView.Mode.SELECT);
        autoSaveController.resetClean();
        String json = CircuitJson.toJson(pending);
        if (json != null) {
            recoveryRepository.recordDraft(json, System.currentTimeMillis());
        }
        autoSaveController.markEdited();
        Toast.makeText(this, R.string.recovery_restored, Toast.LENGTH_SHORT).show();
    }

    private void discardPendingDraft() {
        recoveryPromptActive = false;
        recoveryRepository.discardPending(System.currentTimeMillis());
        autoSaveController.resetClean();
        if (saveStatusText != null) {
            saveStatusText.setText(R.string.save_status_saved);
        }
        Toast.makeText(this, R.string.recovery_discarded, Toast.LENGTH_SHORT).show();
    }

    private void setupButtons() {
        selectButton = findViewById(R.id.btn_select);
        wireButton = findViewById(R.id.btn_wire);
        deleteButton = findViewById(R.id.btn_delete);

        selectButton.setOnClickListener(view -> circuitView.setMode(CircuitView.Mode.SELECT));
        wireButton.setOnClickListener(view -> circuitView.setMode(CircuitView.Mode.WIRE));
        deleteButton.setOnClickListener(view -> circuitView.setMode(CircuitView.Mode.DELETE));
        undoButton = findViewById(R.id.btn_undo);
        redoButton = findViewById(R.id.btn_redo);
        undoButton.setOnClickListener(view -> circuitView.undo());
        redoButton.setOnClickListener(view -> circuitView.redo());

        editLabelButton = findViewById(R.id.btn_edit_label);
        copyButton = findViewById(R.id.btn_copy);
        pasteButton = findViewById(R.id.btn_paste);
        duplicateButton = findViewById(R.id.btn_duplicate);
        editLabelButton.setOnClickListener(view -> editSelectedLabel());
        copyButton.setOnClickListener(view -> copySelected());
        pasteButton.setOnClickListener(view -> pasteClipboard());
        duplicateButton.setOnClickListener(view -> duplicateSelected());
        setActionEnabled(editLabelButton, false);
        setActionEnabled(copyButton, false);
        setActionEnabled(duplicateButton, false);
        setActionEnabled(pasteButton, false);

        findViewById(R.id.btn_fit).setOnClickListener(view -> circuitView.fitToContent());
        findViewById(R.id.btn_clear).setOnClickListener(view -> confirmClear());
        findViewById(R.id.btn_reset).setOnClickListener(view -> confirmReset());
        findViewById(R.id.btn_save).setOnClickListener(view -> saveCircuit(true));
        findViewById(R.id.btn_recent).setOnClickListener(view -> showRecentProjects());
        findViewById(R.id.btn_settings).setOnClickListener(view ->
                startActivity(new Intent(this, PreferencesActivity.class)));
        findViewById(R.id.btn_soc_workbench).setOnClickListener(view ->
                startActivity(new Intent(this, SocWorkbenchActivity.class)));
        findViewById(R.id.btn_vhdl_editor).setOnClickListener(view ->
                VhdlEditorActivity.open(this, ""));
        findViewById(R.id.btn_verilog_workbench).setOnClickListener(view ->
                VerilogWorkbenchActivity.open(this, ""));
        findViewById(R.id.btn_tcl_console).setOnClickListener(view ->
                TclConsoleActivity.open(this));
        findViewById(R.id.btn_external_tools).setOnClickListener(view ->
                startActivity(new Intent(this, ExternalToolsActivity.class)));
        findViewById(R.id.btn_circ_sample).setOnClickListener(view ->
                startActivity(new Intent(this, CircDocumentActivity.class)));
        findViewById(R.id.btn_circ_migrate).setOnClickListener(view ->
                CircDocumentActivity.open(this,
                        LegacyCircMigrator.toProject(circuitView.getCircuit())));
        findViewById(R.id.btn_open_circ).setOnClickListener(view -> {
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*");
            startActivityForResult(intent, REQUEST_OPEN_CIRC);
        });

        int[] ids = {
                R.id.btn_add_input,
                R.id.btn_add_output,
                R.id.btn_add_and,
                R.id.btn_add_or,
                R.id.btn_add_xor,
                R.id.btn_add_not,
                R.id.btn_add_nand,
                R.id.btn_add_nor
        };
        addButtons = new Button[ids.length];
        for (int i = 0; i < ids.length; i++) {
            final ComponentType type = addTypes[i];
            addButtons[i] = findViewById(ids[i]);
            addButtons[i].setOnClickListener(view -> circuitView.setAddType(type));
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_OPEN_CIRC && resultCode == RESULT_OK
                && data != null && data.getData() != null) {
            Uri uri = data.getData();
            int granted = data.getFlags()
                    & (Intent.FLAG_GRANT_READ_URI_PERMISSION
                    | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
            if ((granted & Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0) {
                try {
                    getContentResolver().takePersistableUriPermission(uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION);
                } catch (SecurityException | IllegalArgumentException ignored) {
                    // Provider may not support persistable grants; the transient grant still works.
                }
            }
            rememberUri(uri);
            Intent open = new Intent(this, CircDocumentActivity.class)
                    .setData(uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            try {
                startActivity(open);
            } catch (ActivityNotFoundException | SecurityException error) {
                Toast.makeText(this, R.string.recent_open_failed, Toast.LENGTH_SHORT).show();
            }
        }
    }

    private void rememberUri(Uri uri) {
        String title = displayName(uri);
        recentRepository.record("uri:" + uri, RecentProjectStore.KIND_URI,
                title, uri.toString(), System.currentTimeMillis());
    }

    private String displayName(Uri uri) {
        String name = null;
        try (Cursor cursor = getContentResolver().query(
                uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (index >= 0) {
                    name = cursor.getString(index);
                }
            }
        } catch (RuntimeException ignored) {
            // Fall back to the URI path below.
        }
        if (name == null || name.isEmpty()) {
            name = uri.getLastPathSegment();
        }
        return name == null || name.isEmpty() ? uri.toString() : name;
    }

    private void showRecentProjects() {
        recentProjects = recentRepository.load();
        final List<RecentProjectStore.Entry> entries = recentProjects.entries();
        if (entries.isEmpty()) {
            Toast.makeText(this, R.string.recent_empty, Toast.LENGTH_SHORT).show();
            return;
        }
        final RecentProjectStore.Entry[] items =
                entries.toArray(new RecentProjectStore.Entry[0]);
        String[] labels = new String[items.length];
        DateFormat timeFormat = DateFormat.getDateTimeInstance(
                DateFormat.SHORT, DateFormat.SHORT);
        for (int i = 0; i < items.length; i++) {
            RecentProjectStore.Entry entry = items[i];
            String kind = entry.isUriProject()
                    ? getString(R.string.recent_kind_uri)
                    : getString(R.string.recent_kind_legacy);
            String status;
            if (entry.isUriProject()) {
                status = recentStatusLabel(probeRecent(entry));
            } else {
                status = getString(R.string.recent_status_ok);
            }
            String time = entry.lastOpenedAt() > 0
                    ? timeFormat.format(new Date(entry.lastOpenedAt()))
                    : getString(R.string.recovery_unknown_time);
            labels[i] = getString(R.string.recent_item_format,
                    entry.title(), kind, status, time);
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.recent_title)
                .setItems(labels, (dialog, which) -> handleRecentClick(items[which]))
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private int probeRecent(RecentProjectStore.Entry entry) {
        if (!entry.isUriProject()) {
            return RECENT_OK;
        }
        if (entry.uri() == null || entry.uri().isEmpty()) {
            return RECENT_MISSING;
        }
        Uri uri;
        try {
            uri = Uri.parse(entry.uri());
        } catch (RuntimeException error) {
            return RECENT_INVALID;
        }
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            return input != null ? RECENT_OK : RECENT_MISSING;
        } catch (SecurityException error) {
            return RECENT_PERMISSION_LOST;
        } catch (FileNotFoundException error) {
            return RECENT_MISSING;
        } catch (Exception error) {
            return RECENT_INVALID;
        }
    }

    private String recentStatusLabel(int status) {
        switch (status) {
            case RECENT_OK:
                return getString(R.string.recent_status_ok);
            case RECENT_PERMISSION_LOST:
                return getString(R.string.recent_status_permission);
            case RECENT_MISSING:
                return getString(R.string.recent_status_missing);
            default:
                return getString(R.string.recent_status_invalid);
        }
    }

    private void handleRecentClick(RecentProjectStore.Entry entry) {
        if (entry.isUriProject()) {
            openUriRecent(entry);
            return;
        }
        if (autoSaveController.isDirty()) {
            new AlertDialog.Builder(this)
                    .setTitle(R.string.recent_open_legacy_title)
                    .setMessage(R.string.recent_open_legacy_message)
                    .setNegativeButton(R.string.dialog_cancel, null)
                    .setPositiveButton(R.string.dialog_confirm,
                            (dialog, which) -> openLegacyRecent(entry))
                    .show();
            return;
        }
        openLegacyRecent(entry);
    }

    private void openLegacyRecent(RecentProjectStore.Entry entry) {
        autoSaveController.cancel();
        Circuit saved = store.load();
        if (saved == null) {
            saved = CircuitStore.loadDefault(this);
        }
        circuitView.setCircuit(saved);
        circuitView.setMode(CircuitView.Mode.SELECT);
        autoSaveController.resetClean();
        long now = System.currentTimeMillis();
        recoveryRepository.markCompleted(now);
        recentRepository.touch(entry.id(), saved.name, now);
        if (saveStatusText != null) {
            saveStatusText.setText(R.string.save_status_saved);
        }
        Toast.makeText(this, R.string.recent_opened, Toast.LENGTH_SHORT).show();
    }

    private void openUriRecent(RecentProjectStore.Entry entry) {
        int status = probeRecent(entry);
        if (status != RECENT_OK) {
            showRecentUnavailable(entry, status);
            return;
        }
        Uri uri = Uri.parse(entry.uri());
        recentRepository.touch(entry.id(), entry.title(), System.currentTimeMillis());
        try {
            Intent open = new Intent(this, CircDocumentActivity.class)
                    .setData(uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(open);
        } catch (ActivityNotFoundException | SecurityException error) {
            showRecentUnavailable(entry, RECENT_INVALID);
        }
    }

    private void showRecentUnavailable(RecentProjectStore.Entry entry, int status) {
        int messageRes;
        if (status == RECENT_PERMISSION_LOST) {
            messageRes = R.string.recent_permission_message;
        } else if (status == RECENT_MISSING) {
            messageRes = R.string.recent_missing_message;
        } else {
            messageRes = R.string.recent_invalid_message;
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.recent_unavailable_title)
                .setMessage(getString(messageRes, entry.title()))
                .setPositiveButton(R.string.recent_retry,
                        (dialog, which) -> openUriRecent(entry))
                .setNeutralButton(R.string.recent_remove, (dialog, which) -> {
                    recentRepository.remove(entry.id());
                    Toast.makeText(this, R.string.recent_removed, Toast.LENGTH_SHORT).show();
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void confirmClear() {
        new AlertDialog.Builder(this)
                .setTitle(R.string.dialog_clear_title)
                .setMessage(R.string.dialog_clear_message)
                .setNegativeButton(R.string.dialog_cancel, null)
                .setPositiveButton(R.string.dialog_confirm, (dialog, which) -> {
                    Circuit circuit = circuitView.getCircuit();
                    if (circuit == null) {
                        return;
                    }
                    Circuit cleared = circuit.copy();
                    cleared.clear();
                    cleared.name = "未命名电路";
                    circuitView.applyEdit(cleared);
                    circuitView.setMode(CircuitView.Mode.SELECT);
                    Toast.makeText(this, R.string.toast_circuit_cleared, Toast.LENGTH_SHORT).show();
                })
                .show();
    }

    private void confirmReset() {
        new AlertDialog.Builder(this)
                .setTitle(R.string.dialog_reset_title)
                .setMessage(R.string.dialog_reset_message)
                .setNegativeButton(R.string.dialog_cancel, null)
                .setPositiveButton(R.string.dialog_confirm, (dialog, which) -> {
                    Circuit circuit = CircuitStore.loadDefault(this);
                    circuitView.applyEdit(circuit);
                    circuitView.setMode(CircuitView.Mode.SELECT);
                    autoSaveController.saveNow();
                    Toast.makeText(this, R.string.toast_loaded_default, Toast.LENGTH_SHORT).show();
                })
                .show();
    }

    private void saveCircuit(boolean showToast) {
        Circuit circuit = circuitView.getCircuit();
        if (circuit == null) {
            return;
        }
        boolean saved = autoSaveController != null
                ? autoSaveController.saveNow() : store.save(circuit);
        if (showToast) {
            Toast.makeText(this, saved ? R.string.toast_saved : R.string.toast_save_failed,
                    Toast.LENGTH_SHORT).show();
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        if (autoSaveController != null && !recoveryPromptActive) {
            autoSaveController.saveNow();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        applyPreferencesUi();
    }

    private void applyPreferencesUi() {
        if (preferences == null) {
            preferences = new PreferencesStore(this);
        }
        final PreferenceApplier.Palette palette =
                PreferenceApplier.resolvePalette(this, preferences);
        View root = findViewById(R.id.main_root);
        if (root != null) {
            root.setBackgroundColor(palette.background);
        }
        PreferenceApplier.tintPanel(statusText, palette, true);
        PreferenceApplier.tintPanel(saveStatusText, palette, false);
        PreferenceApplier.tintPanel(selectedText, palette, true);
        PreferenceApplier.tintPanel(hintText, palette, false);
        if (circuitView != null) {
            circuitView.setRenderPreferences(palette.light, preferences.getShowPinValues(),
                    preferences.getShowWireValues());
            circuitView.setCanvasPreferences(preferences.getShowGrid(),
                    preferences.getSnapToGrid(),
                    PreferenceApplier.resolveGridSize(preferences));
        }
        View externalToolsButton = findViewById(R.id.btn_external_tools);
        if (externalToolsButton != null) {
            externalToolsButton.setVisibility(
                    PreferenceApplier.showExperimentalEntries(preferences)
                            ? View.VISIBLE : View.GONE);
        }
        if (lastRenderedCircuit != null && lastRenderedResult != null) {
            showCircuitStatus(lastRenderedCircuit, lastRenderedResult);
        }
        if (hintText != null) {
            hintText.setText(hintFor(currentMode, currentAddType));
        }
        if (selectedText != null && circuitView != null) {
            selectedText.setText(selectionText(circuitView.getSelectedComponent()));
        }
    }

    private String hintFor(CircuitView.Mode mode, ComponentType addType) {
        if (!PreferenceApplier.isEnglish(preferences)) {
            if (addType != null) {
                return getString(R.string.hint_add, addType.displayName());
            }
            if (mode == CircuitView.Mode.WIRE) {
                return getString(R.string.hint_wire);
            }
            if (mode == CircuitView.Mode.DELETE) {
                return getString(R.string.hint_delete);
            }
            return getString(R.string.hint_select);
        }
        if (addType != null) {
            return "Tap the canvas to place " + addType.displayName();
        }
        if (mode == CircuitView.Mode.WIRE) {
            return "Wire mode: tap an output port then an input port";
        }
        if (mode == CircuitView.Mode.DELETE) {
            return "Delete mode: tap a component or wire to remove it";
        }
        return "Tap a component to select it, drag to move";
    }

    private String selectionText(CircuitComponent selected) {
        if (!PreferenceApplier.isEnglish(preferences)) {
            return selected == null
                    ? getString(R.string.selected_none)
                    : getString(R.string.selected_format,
                            selected.displayName(), selected.type.displayName());
        }
        return selected == null
                ? "No selection"
                : selected.displayName() + " (" + selected.type.displayName() + ")";
    }

    private void showCircuitStatus(Circuit circuit, CircuitSimulator.Result result) {
        String text;
        if (PreferenceApplier.isEnglish(preferences)) {
            text = circuit.name + " | " + circuit.components.size() + " components | "
                    + circuit.connections.size() + " wires | " + result.iterations
                    + " iterations";
            if (result.oscillating) {
                text += " | oscillating";
            }
            if (result.legacyFallback()) {
                text += " | legacy fallback";
            }
        } else {
            text = getString(R.string.status_format,
                    circuit.name,
                    circuit.components.size(),
                    circuit.connections.size(),
                    result.iterations);
            if (result.oscillating) {
                text += getString(R.string.status_oscillating);
            }
            if (result.legacyFallback()) {
                text += " | 旧模拟器回退";
            }
        }
        statusText.setText(text);
    }

    @Override
    public void onCircuitUpdated(Circuit circuit, CircuitSimulator.Result result) {
        lastRenderedCircuit = circuit;
        lastRenderedResult = result;
        showCircuitStatus(circuit, result);
    }

    @Override
    public void onCircuitEdited(Circuit circuit) {
        if (recoveryPromptActive || circuit == null) {
            return;
        }
        long now = System.currentTimeMillis();
        String json = CircuitJson.toJson(circuit);
        if (json != null) {
            recoveryRepository.recordDraft(json, now);
        }
        autoSaveController.markEdited();
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event.getAction() == KeyEvent.ACTION_DOWN && event.isCtrlPressed()
                && circuitView != null) {
            int keyCode = event.getKeyCode();
            if (keyCode == KeyEvent.KEYCODE_Z) {
                if (event.isShiftPressed()) {
                    circuitView.redo();
                } else {
                    circuitView.undo();
                }
                return true;
            }
            if (keyCode == KeyEvent.KEYCODE_Y) {
                circuitView.redo();
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }

    @Override
    public void onHistoryChanged(boolean canUndo, boolean canRedo) {
        updateHistoryButtons(canUndo, canRedo);
    }

    private void updateHistoryButtons(boolean canUndo, boolean canRedo) {
        setHistoryButtonEnabled(undoButton, canUndo);
        setHistoryButtonEnabled(redoButton, canRedo);
    }

    private void setHistoryButtonEnabled(Button button, boolean enabled) {
        if (button == null) {
            return;
        }
        button.setEnabled(enabled);
        button.setAlpha(enabled ? 1f : 0.4f);
    }

    private void editSelectedLabel() {
        CircuitComponent selected = circuitView.getSelectedComponent();
        if (selected == null) {
            Toast.makeText(this, R.string.toast_no_selection, Toast.LENGTH_SHORT).show();
            return;
        }
        EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setHint(selected.type.displayName());
        input.setText(selected.label == null ? "" : selected.label);
        input.setSelection(input.getText().length());
        new AlertDialog.Builder(this)
                .setTitle(getString(R.string.dialog_label_title, selected.type.displayName()))
                .setMessage(R.string.dialog_label_empty_policy)
                .setView(input)
                .setNegativeButton(R.string.dialog_cancel, null)
                .setPositiveButton(R.string.dialog_confirm, (dialog, which) ->
                        circuitView.updateSelectedLabel(input.getText().toString()))
                .show();
    }

    private void copySelected() {
        CircuitComponent selected = circuitView.getSelectedComponent();
        if (selected == null) {
            Toast.makeText(this, R.string.toast_no_selection, Toast.LENGTH_SHORT).show();
            return;
        }
        if (circuitView.copySelected()) {
            Toast.makeText(this, getString(R.string.toast_copied, selected.displayName()),
                    Toast.LENGTH_SHORT).show();
        }
    }

    private void pasteClipboard() {
        if (!circuitView.hasClipboard()) {
            Toast.makeText(this, R.string.toast_clipboard_empty, Toast.LENGTH_SHORT).show();
            return;
        }
        if (circuitView.pasteClipboard()) {
            CircuitComponent pasted = circuitView.getSelectedComponent();
            Toast.makeText(this,
                    getString(R.string.toast_pasted,
                            pasted == null ? "" : pasted.displayName()),
                    Toast.LENGTH_SHORT).show();
        }
    }

    private void duplicateSelected() {
        if (circuitView.getSelectedComponent() == null) {
            Toast.makeText(this, R.string.toast_no_selection, Toast.LENGTH_SHORT).show();
            return;
        }
        if (circuitView.duplicateSelected()) {
            CircuitComponent copy = circuitView.getSelectedComponent();
            Toast.makeText(this,
                    getString(R.string.toast_duplicated,
                            copy == null ? "" : copy.displayName()),
                    Toast.LENGTH_SHORT).show();
        }
    }

    @Override
    public void onSelectionChanged(CircuitComponent selected) {
        if (selectedText == null) {
            return;
        }
        selectedText.setText(selectionText(selected));
        boolean hasSelection = selected != null;
        setActionEnabled(editLabelButton, hasSelection);
        setActionEnabled(copyButton, hasSelection);
        setActionEnabled(duplicateButton, hasSelection);
        if (pasteButton != null && circuitView != null) {
            setActionEnabled(pasteButton, circuitView.hasClipboard());
        }
    }

    @Override
    public void onClipboardChanged(boolean hasClipboard) {
        setActionEnabled(pasteButton, hasClipboard);
    }

    private void setActionEnabled(Button button, boolean enabled) {
        if (button == null) {
            return;
        }
        button.setEnabled(enabled);
        button.setAlpha(enabled ? 1f : 0.4f);
    }

    @Override
    public void onEditingStateChanged(CircuitView.Mode mode, ComponentType addType) {
        currentMode = mode;
        currentAddType = addType;
        updateModeButtons(mode, addType);
        hintText.setText(hintFor(mode, addType));
    }

    private void updateModeButtons(CircuitView.Mode mode, ComponentType addType) {
        setActive(selectButton, addType == null && mode == CircuitView.Mode.SELECT);
        setActive(wireButton, addType == null && mode == CircuitView.Mode.WIRE);
        setActive(deleteButton, addType == null && mode == CircuitView.Mode.DELETE);
        for (int i = 0; i < addButtons.length; i++) {
            setActive(addButtons[i], addType == addTypes[i]);
        }
    }

    private void setActive(Button button, boolean active) {
        if (button == null) {
            return;
        }
        button.setBackgroundResource(active
                ? R.drawable.bg_button_active : R.drawable.bg_button);
        button.setTextColor(active ? 0xFFFFFFFF : 0xFFE2E8F0);
    }
}
