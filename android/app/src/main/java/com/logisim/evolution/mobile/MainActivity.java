package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.os.Bundle;
import android.view.KeyEvent;
import android.widget.Button;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.LegacyCircMigrator;

public class MainActivity extends Activity implements CircuitView.Listener {

    private CircuitStore store;
    private CircuitView circuitView;
    private TextView statusText;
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
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(
                    insets.getSystemWindowInsetLeft(),
                    insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),
                    insets.getSystemWindowInsetBottom());
            return insets;
        });

        store = new CircuitStore(this);
        circuitView = findViewById(R.id.circuit_view);
        statusText = findViewById(R.id.status_text);
        hintText = findViewById(R.id.hint_text);
        selectedText = findViewById(R.id.selected_text);

        setupButtons();
        circuitView.setListener(this);

        Circuit circuit = store.load();
        if (circuit == null) {
            circuit = CircuitStore.loadDefault(this);
        }
        circuitView.setCircuit(circuit);
        updateModeButtons(CircuitView.Mode.SELECT, null);
        updateHistoryButtons(false, false);
        hintText.setText(R.string.hint_select);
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
        findViewById(R.id.btn_circ_sample).setOnClickListener(view ->
                startActivity(new Intent(this, CircDocumentActivity.class)));
        findViewById(R.id.btn_circ_migrate).setOnClickListener(view ->
                CircDocumentActivity.open(this,
                        LegacyCircMigrator.toProject(circuitView.getCircuit())));
        findViewById(R.id.btn_open_circ).setOnClickListener(view -> {
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*");
            startActivityForResult(intent, 40);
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
        if (requestCode == 40 && resultCode == RESULT_OK && data != null && data.getData() != null) {
            Intent open = new Intent(this, CircDocumentActivity.class)
                    .setData(data.getData())
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(open);
        }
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
                    store.save(circuit);
                    Toast.makeText(this, R.string.toast_loaded_default, Toast.LENGTH_SHORT).show();
                })
                .show();
    }

    private void saveCircuit(boolean showToast) {
        Circuit circuit = circuitView.getCircuit();
        if (circuit == null) {
            return;
        }
        boolean saved = store.save(circuit);
        if (showToast) {
            Toast.makeText(this, saved ? R.string.toast_saved : R.string.toast_save_failed,
                    Toast.LENGTH_SHORT).show();
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        saveCircuit(false);
    }

    @Override
    public void onCircuitUpdated(Circuit circuit, CircuitSimulator.Result result) {
        String text = getString(R.string.status_format,
                circuit.name,
                circuit.components.size(),
                circuit.connections.size(),
                result.iterations);
        if (result.oscillating) {
            text += getString(R.string.status_oscillating);
        }
        statusText.setText(text);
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
        if (selected == null) {
            selectedText.setText(R.string.selected_none);
        } else {
            selectedText.setText(getString(R.string.selected_format,
                    selected.displayName(), selected.type.displayName()));
        }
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
        updateModeButtons(mode, addType);
        if (addType != null) {
            hintText.setText(getString(R.string.hint_add, addType.displayName()));
        } else if (mode == CircuitView.Mode.WIRE) {
            hintText.setText(R.string.hint_wire);
        } else if (mode == CircuitView.Mode.DELETE) {
            hintText.setText(R.string.hint_delete);
        } else {
            hintText.setText(R.string.hint_select);
        }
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
