package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.annotation.SuppressLint;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Intent;
import android.content.pm.ResolveInfo;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Bundle;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.AutoSaveController;
import com.logisim.evolution.mobile.core.CircDraftStore;
import com.logisim.evolution.mobile.core.CircEditHistory;
import com.logisim.evolution.mobile.core.CircFileStore;
import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircProjectEditor;
import com.logisim.evolution.mobile.core.CircProjectMerger;
import com.logisim.evolution.mobile.core.CircSimulationOptionsStore;
import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.CircXmlReader;
import com.logisim.evolution.mobile.core.CircXmlWriter;
import com.logisim.evolution.mobile.core.RecentProjectStore;
import com.logisim.evolution.mobile.core.SimulationOptions;
import com.logisim.evolution.mobile.core.Simulator;
import com.logisim.evolution.mobile.core.SubcircuitExpander;
import com.logisim.evolution.mobile.core.TimedSimulation;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.text.DateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Opens, edits, simulates and exports an original Logisim-evolution project. */
public final class CircDocumentActivity extends Activity implements CircDocumentView.Listener {

    private static final int REQUEST_OPEN = 41;
    private static final int REQUEST_EXPORT = 42;
    private static final int REQUEST_EXPORT_IMAGE = 43;
    private static final int REQUEST_MERGE = 44;
    private static final int REQUEST_EXPORT_SUBCIRCUIT = 45;
    private static final int REQUEST_EXPORT_PDF = 46;
    private static final int REQUEST_EXPORT_SVG = 47;
    private static final int REQUEST_EXPORT_TIKZ = 48;
    private static final int GRID = 10;
    private static final long AUTO_SAVE_DEBOUNCE_MS = 1200L;
    private static final int RECENT_OK = 0;
    private static final int RECENT_PERMISSION_LOST = 1;
    private static final int RECENT_MISSING = 2;
    private static final int RECENT_INVALID = 3;
    private static CircProject pendingProject;

    private static final class DraftSnapshot {
        final int epoch;
        final long revision;
        final CircProject project;
        final String circuitName;
        final String sourceUri;
        final String sourceLabel;
        final long timestamp;

        DraftSnapshot(int epoch, long revision, CircProject project, String circuitName,
                String sourceUri, String sourceLabel, long timestamp) {
            this.epoch = epoch;
            this.revision = revision;
            this.project = project;
            this.circuitName = circuitName == null ? "" : circuitName;
            this.sourceUri = sourceUri == null ? "" : sourceUri;
            this.sourceLabel = sourceLabel == null ? "" : sourceLabel;
            this.timestamp = timestamp;
        }
    }

    /** One searchable catalog entry from shared/component-catalog.json. */
    private record CatalogItem(String library, String name) {
    }

    /** Opens a project produced in memory, such as a migrated legacy circuit. */
    public static void open(android.content.Context context, CircProject project) {
        pendingProject = project;
        context.startActivity(new android.content.Intent(context, CircDocumentActivity.class));
    }

    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final CircSimulationController controller = new CircSimulationController(
            new CircSimulationController.Scheduler() {
                @Override
                public void schedule(Runnable task, long delayMillis) {
                    handler.removeCallbacks(task);
                    handler.postDelayed(task, delayMillis);
                }

                @Override
                public void cancel(Runnable task) {
                    handler.removeCallbacks(task);
                }
            });
    private CircFileStore store;
    private CircDocumentView canvas;
    private TextView status;
    private TextView simStatus;
    private TextView saveStatus;
    private TextView outputs;
    private TextView editStatus;
    private Button startButton;
    private Button speedButton;
    private Button editButton;
    private Button undoButton;
    private Button redoButton;
    private Button deleteButton;
    private Button rotateButton;
    private Button propertiesButton;
    private Button catalogButton;
    private Button mergeButton;
    private Button exportSubButton;
    private int loadGeneration;
    private CircProject project;
    private CircProject.Circuit circuit;
    private CircSimulationMapper.MappingResult mapping;
    private Simulator.Result simulation;
    private TimedSimulation timedSimulation;
    private CircEditHistory history;
    private boolean editMode;
    private int selectedIndex = -1;
    private CatalogItem pendingPlacement;
    private List<CatalogItem> catalog;
    private AutoSaveController autoSaveController;
    private RecentProjectRepository recentRepository;
    private CircDraftStore draftStore;
    private String sourceUri = "";
    private String sourceLabel = "";
    private boolean closingNormally;
    private boolean recoveryPromptActive;
    private boolean draftCheckPending = true;
    private boolean draftSaveFailed;
    private volatile boolean workspaceHasOpenDraft;
    private final Object draftLock = new Object();
    private int workspaceEpoch;
    private long draftRevision;
    private android.window.OnBackInvokedCallback backCallback;
    private long lastCommittedRevision;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_circ_document);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });
        if (Build.VERSION.SDK_INT >= 33) {
            backCallback = this::normalClose;
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, backCallback);
        }
        store = new CircFileStore(this);
        draftStore = new CircDraftStore(new File(getFilesDir(), "circ_drafts"));
        recentRepository = new RecentProjectRepository(this);
        canvas = findViewById(R.id.circ_canvas);
        status = findViewById(R.id.circ_status);
        simStatus = findViewById(R.id.circ_sim_status);
        saveStatus = findViewById(R.id.circ_save_status);
        outputs = findViewById(R.id.circ_outputs);
        editStatus = findViewById(R.id.circ_edit_status);
        startButton = findViewById(R.id.btn_circ_start);
        speedButton = findViewById(R.id.btn_circ_speed);
        editButton = findViewById(R.id.btn_circ_edit);
        undoButton = findViewById(R.id.btn_circ_undo);
        redoButton = findViewById(R.id.btn_circ_redo);
        deleteButton = findViewById(R.id.btn_circ_delete);
        rotateButton = findViewById(R.id.btn_circ_rotate);
        propertiesButton = findViewById(R.id.btn_circ_props);
        catalogButton = findViewById(R.id.btn_circ_catalog);
        mergeButton = findViewById(R.id.btn_circ_merge);
        exportSubButton = findViewById(R.id.btn_circ_export_sub);
        controller.setListener(new CircSimulationController.Listener() {
            @Override
            public void onAutoTick(TimedSimulation.Snapshot snapshot) {
                if (!isAlive()) {
                    controller.pause();
                    return;
                }
                try {
                    applyResult(snapshot.result());
                } catch (RuntimeException error) {
                    controller.pause();
                    showError(error);
                    return;
                }
                updateRunControls();
            }

            @Override
            public void onSimulationError(RuntimeException error) {
                if (isAlive()) {
                    updateRunControls();
                    showError(error);
                }
            }
        });
        canvas.setListener(this);
        setupAutoSave();
        findViewById(R.id.btn_circ_open).setOnClickListener(view -> openProject());
        findViewById(R.id.btn_circ_recent).setOnClickListener(view -> showRecentProjects());
        findViewById(R.id.btn_circ_export).setOnClickListener(view -> exportProject());
        findViewById(R.id.btn_circ_image).setOnClickListener(view -> exportImageDocument());
        findViewById(R.id.btn_circ_pdf).setOnClickListener(view -> exportPdfDocument());
        findViewById(R.id.btn_circ_svg).setOnClickListener(view -> exportSvgDocument());
        findViewById(R.id.btn_circ_tikz).setOnClickListener(view -> exportTikzDocument());
        findViewById(R.id.btn_circ_share).setOnClickListener(view -> shareImage());
        findViewById(R.id.btn_circ_select).setOnClickListener(view -> chooseCircuit());
        startButton.setOnClickListener(view -> toggleRun());
        findViewById(R.id.btn_circ_step).setOnClickListener(view -> stepSimulation(false));
        findViewById(R.id.btn_circ_half_cycle).setOnClickListener(view -> stepSimulation(true));
        findViewById(R.id.btn_circ_reset_time).setOnClickListener(view -> resetSimulationTime());
        findViewById(R.id.btn_circ_speed).setOnClickListener(view -> cycleSpeed());
        findViewById(R.id.btn_circ_back).setOnClickListener(view -> normalClose());
        findViewById(R.id.btn_circ_test_vector).setOnClickListener(view -> {
            if (project != null && circuit != null) {
                TestVectorActivity.open(this, project, circuit.name());
            }
        });
        findViewById(R.id.btn_circ_hex).setOnClickListener(view -> openHexEditor());
        findViewById(R.id.btn_circ_pla).setOnClickListener(view -> openPlaEditor());
        findViewById(R.id.btn_circ_fpga).setOnClickListener(view -> openFpgaCommander());
        findViewById(R.id.btn_circ_sim_options).setOnClickListener(view -> openSimulationOptions());
        findViewById(R.id.btn_circ_truth).setOnClickListener(view -> {
            if (project != null && circuit != null) {
                TruthTableActivity.open(this, project, circuit.name());
            }
        });
        findViewById(R.id.btn_circ_wave).setOnClickListener(view -> {
            if (project != null && circuit != null) {
                ChronogramActivity.open(this, project, circuit.name());
            }
        });
        editButton.setOnClickListener(view -> toggleEditMode());
        undoButton.setOnClickListener(view -> undoEdit());
        redoButton.setOnClickListener(view -> redoEdit());
        deleteButton.setOnClickListener(view -> deleteSelected());
        rotateButton.setOnClickListener(view -> rotateSelected());
        propertiesButton.setOnClickListener(view -> editSelectedProperties());
        catalogButton.setOnClickListener(view -> openCatalog());
        mergeButton.setOnClickListener(view -> mergeProject());
        exportSubButton.setOnClickListener(view -> exportSubcircuit());
        checkPendingDraft();
        final CircProject pending = pendingProject;
        pendingProject = null;
        if (pending != null) {
            sourceUri = "";
            sourceLabel = getString(R.string.circ_draft_source_memory);
            final int generation = beginLoad();
            io.execute(() -> showProject(pending, generation));
        } else if (getIntent().getData() == null) {
            loadSample();
        } else {
            loadUri(getIntent().getData());
        }
        updateRunControls();
        updateEditUi();
        updateSaveStatusUi();
    }

    private void setupAutoSave() {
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
                this::saveDraftDebounced,
                AUTO_SAVE_DEBOUNCE_MS);
        autoSaveController.setListener(new AutoSaveController.Listener() {
            @Override
            public void onDirtyChanged(boolean dirty) {
                updateSaveStatusUi();
                updateEditUi();
            }

            @Override
            public void onSaveResult(boolean success) {
                if (success) {
                    draftSaveFailed = false;
                } else {
                    draftSaveFailed = true;
                }
                updateSaveStatusUi();
                updateEditUi();
            }
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Draft autosave, recovery and recent projects

    private void checkPendingDraft() {
        draftCheckPending = true;
        io.execute(() -> {
            final CircDraftStore.LoadResult result = draftStore.load();
            runOnUiThread(() -> {
                if (!isAlive()) {
                    return;
                }
                draftCheckPending = false;
                if (result.status() == CircDraftStore.LoadResult.Status.VALID) {
                    showRecoveryDialog(result.draft());
                } else if (result.status() == CircDraftStore.LoadResult.Status.CORRUPT) {
                    showCorruptDraftDialog(result.message());
                } else if (autoSaveController != null && autoSaveController.isDirty()) {
                    autoSaveController.saveNow();
                }
            });
        });
    }

    private void showRecoveryDialog(CircDraftStore.Draft draft) {
        recoveryPromptActive = true;
        final String when = draft.timestamp() > 0
                ? DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT)
                        .format(new Date(draft.timestamp()))
                : getString(R.string.recovery_unknown_time);
        final String name = draft.circuitName().isEmpty()
                ? findDraftCircuitName(draft.project()) : draft.circuitName();
        new AlertDialog.Builder(this)
                .setTitle(R.string.recovery_title)
                .setMessage(getString(R.string.recovery_message, name, when))
                .setCancelable(false)
                .setPositiveButton(R.string.recovery_restore,
                        (dialog, which) -> restoreDraft(draft))
                .setNegativeButton(R.string.recovery_discard,
                        (dialog, which) -> discardDraft())
                .show();
    }

    private static String findDraftCircuitName(CircProject project) {
        final String main = project.mainCircuitName();
        if (main != null && !main.isEmpty()) {
            return main;
        }
        return project.circuits().isEmpty() ? "" : project.circuits().get(0).name();
    }

    private void showCorruptDraftDialog(String message) {
        recoveryPromptActive = true;
        new AlertDialog.Builder(this)
                .setTitle(R.string.recovery_corrupt_title)
                .setMessage(getString(R.string.recovery_corrupt_message, message))
                .setCancelable(false)
                .setPositiveButton(R.string.dialog_confirm, (dialog, which) -> {
                    clearDraftState(true);
                    recoveryPromptActive = false;
                    if (autoSaveController != null) {
                        autoSaveController.resetClean();
                    }
                    updateSaveStatusUi();
                    updateEditUi();
                })
                .show();
    }

    private void restoreDraft(CircDraftStore.Draft draft) {
        recoveryPromptActive = false;
        final CircProject loaded = draft.project();
        final CircProject.Circuit selected;
        final CircSimulationMapper.MappingResult mapped;
        try {
            CircProject.Circuit candidate = draft.circuitName().isEmpty()
                    ? null : loaded.circuit(draft.circuitName());
            if (candidate == null) {
                candidate = loaded.mainCircuitName() == null
                        ? loaded.circuits().get(0)
                        : loaded.circuit(loaded.mainCircuitName());
            }
            if (candidate == null) {
                throw new IOException("Project has no main circuit");
            }
            selected = candidate;
            mapped = SubcircuitExpander.expand(loaded, selected.name());
        } catch (IOException | RuntimeException error) {
            showError(error);
            return;
        }
        sourceUri = draft.sourceUri();
        sourceLabel = draft.sourceLabel();
        beginLoad();
        applyCircuit(loaded, selected, mapped, true);
        workspaceHasOpenDraft = true;
        draftSaveFailed = false;
        if (autoSaveController != null) {
            autoSaveController.resetClean();
        }
        if (!sourceUri.isEmpty()) {
            recordCurrentRecent();
        }
        updateSaveStatusUi();
        updateEditUi();
        Toast.makeText(this, R.string.recovery_restored, Toast.LENGTH_SHORT).show();
    }

    private void discardDraft() {
        recoveryPromptActive = false;
        clearDraftState(true);
        if (autoSaveController != null) {
            autoSaveController.resetClean();
        }
        updateSaveStatusUi();
        updateEditUi();
        Toast.makeText(this, R.string.recovery_discarded, Toast.LENGTH_SHORT).show();
    }

    private void clearDraftState(boolean deleteFile) {
        synchronized (draftLock) {
            workspaceEpoch++;
            lastCommittedRevision = ++draftRevision;
            if (deleteFile) {
                draftStore.clear();
            }
        }
        workspaceHasOpenDraft = false;
        draftSaveFailed = false;
    }

    private void completeDraftAfterExport() {
        if (autoSaveController != null) {
            autoSaveController.cancel();
            autoSaveController.resetClean();
        }
        clearDraftState(true);
        updateSaveStatusUi();
        updateEditUi();
    }

    private void normalClose() {
        if (recoveryPromptActive) {
            return;
        }
        closingNormally = true;
        if (autoSaveController != null) {
            autoSaveController.cancel();
            autoSaveController.resetClean();
        }
        clearDraftState(true);
        finish();
    }

    @SuppressLint("GestureBackNavigation")
    @Override
    public void onBackPressed() {
        normalClose();
    }

    private boolean saveDraftDebounced() {
        if (recoveryPromptActive || draftCheckPending) {
            return false;
        }
        final DraftSnapshot snapshot = captureDraftSnapshot();
        if (snapshot == null) {
            return false;
        }
        io.execute(() -> {
            final boolean success = writeDraftSnapshot(snapshot);
            runOnUiThread(() -> {
                if (!isAlive() || !isWorkspaceCurrent(snapshot.epoch)) {
                    return;
                }
                if (autoSaveController != null) {
                    autoSaveController.onBackgroundSaveResult(success);
                }
                updateSaveStatusUi();
                updateEditUi();
            });
        });
        return true;
    }

    private DraftSnapshot captureDraftSnapshot() {
        synchronized (draftLock) {
            if (project == null) {
                return null;
            }
            return new DraftSnapshot(workspaceEpoch, ++draftRevision, project,
                    circuit == null ? "" : circuit.name(), sourceUri, sourceLabel,
                    System.currentTimeMillis());
        }
    }

    private boolean writeDraftSnapshot(DraftSnapshot snapshot) {
        synchronized (draftLock) {
            if (snapshot.epoch != workspaceEpoch) {
                return true;
            }
            if (snapshot.revision <= lastCommittedRevision) {
                return true;
            }
            final boolean saved = draftStore.save(snapshot.project,
                    snapshot.circuitName, snapshot.sourceUri, snapshot.sourceLabel,
                    snapshot.timestamp);
            if (saved) {
                lastCommittedRevision = snapshot.revision;
                workspaceHasOpenDraft = true;
            }
            return saved;
        }
    }

    private boolean isWorkspaceCurrent(int epoch) {
        synchronized (draftLock) {
            return epoch == workspaceEpoch;
        }
    }

    private void markDraftEdited() {
        if (recoveryPromptActive || autoSaveController == null || project == null) {
            return;
        }
        draftSaveFailed = false;
        autoSaveController.markEdited();
        updateSaveStatusUi();
        updateEditUi();
    }

    private void updateSaveStatusUi() {
        if (saveStatus == null) {
            return;
        }
        final boolean dirty = autoSaveController != null && autoSaveController.isDirty();
        if (draftSaveFailed) {
            saveStatus.setText(R.string.circ_save_failed);
        } else if (dirty) {
            saveStatus.setText(R.string.circ_save_dirty);
        } else if (workspaceHasOpenDraft) {
            saveStatus.setText(R.string.circ_save_saved);
        } else {
            saveStatus.setText(R.string.circ_save_clean);
        }
    }

    private void recordCurrentRecent() {
        if (sourceUri == null || sourceUri.isEmpty()) {
            return;
        }
        final String title = sourceLabel == null || sourceLabel.isEmpty()
                ? getString(R.string.recent_untitled) : sourceLabel;
        recentRepository.record("uri:" + sourceUri, RecentProjectStore.KIND_URI,
                title, sourceUri, System.currentTimeMillis());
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
        return name == null || name.isEmpty() ? getString(R.string.recent_untitled) : name;
    }

    private void showRecentProjects() {
        final RecentProjectStore store = recentRepository.load();
        final List<RecentProjectStore.Entry> entries = new ArrayList<>();
        for (RecentProjectStore.Entry entry : store.entries()) {
            if (entry.isUriProject()) {
                entries.add(entry);
            }
        }
        if (entries.isEmpty()) {
            Toast.makeText(this, R.string.recent_empty, Toast.LENGTH_SHORT).show();
            return;
        }
        final DateFormat timeFormat = DateFormat.getDateTimeInstance(
                DateFormat.SHORT, DateFormat.SHORT);
        final String[] labels = new String[entries.size()];
        for (int i = 0; i < entries.size(); i++) {
            final RecentProjectStore.Entry entry = entries.get(i);
            final String status = recentStatusLabel(probeRecent(entry));
            final String time = entry.lastOpenedAt() > 0
                    ? timeFormat.format(new Date(entry.lastOpenedAt()))
                    : getString(R.string.recovery_unknown_time);
            labels[i] = getString(R.string.recent_item_format, entry.title(),
                    getString(R.string.recent_kind_uri), status, time);
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.recent_title)
                .setItems(labels, (dialog, which) -> handleRecentClick(entries.get(which)))
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private int probeRecent(RecentProjectStore.Entry entry) {
        if (entry.uri() == null || entry.uri().isEmpty()) {
            return RECENT_MISSING;
        }
        final Uri uri;
        try {
            uri = Uri.parse(entry.uri());
        } catch (RuntimeException error) {
            return RECENT_INVALID;
        }
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            return input != null ? RECENT_OK : RECENT_MISSING;
        } catch (SecurityException error) {
            return RECENT_PERMISSION_LOST;
        } catch (java.io.FileNotFoundException error) {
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
        final int status = probeRecent(entry);
        if (status != RECENT_OK) {
            showRecentUnavailable(entry, status);
            return;
        }
        final Uri uri;
        try {
            uri = Uri.parse(entry.uri());
        } catch (RuntimeException error) {
            showRecentUnavailable(entry, RECENT_INVALID);
            return;
        }
        recentRepository.record(entry.id(), RecentProjectStore.KIND_URI,
                entry.title(), entry.uri(), System.currentTimeMillis());
        loadUri(uri);
        Toast.makeText(this, R.string.recent_opened, Toast.LENGTH_SHORT).show();
    }

    private void showRecentUnavailable(RecentProjectStore.Entry entry, int status) {
        final int messageRes = status == RECENT_PERMISSION_LOST
                ? R.string.recent_permission_message
                : status == RECENT_MISSING
                        ? R.string.recent_missing_message
                        : R.string.recent_invalid_message;
        new AlertDialog.Builder(this)
                .setTitle(R.string.recent_unavailable_title)
                .setMessage(getString(messageRes, entry.title()))
                .setPositiveButton(R.string.recent_retry,
                        (dialog, which) -> handleRecentClick(entry))
                .setNeutralButton(R.string.recent_remove, (dialog, which) -> {
                    recentRepository.remove(entry.id());
                    Toast.makeText(this, R.string.recent_removed,
                            Toast.LENGTH_SHORT).show();
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void loadSample() {
        sourceUri = "";
        sourceLabel = getString(R.string.circ_draft_source_sample);
        final int generation = beginLoad();
        io.execute(() -> {
            try (InputStream input = getAssets().open("half-adder.circ")) {
                showProject(CircXmlReader.read(input), generation);
            } catch (IOException | RuntimeException error) {
                showErrorIfCurrent(error, generation);
            }
        });
    }

    private int beginLoad() {
        controller.pause();
        updateRunControls();
        return ++loadGeneration;
    }

    private void openProject() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*");
        startActivityForResult(intent, REQUEST_OPEN);
    }

    private void chooseCircuit() {
        if (project == null || project.circuits().isEmpty()) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        String[] names = new String[project.circuits().size()];
        for (int i = 0; i < names.length; i++) {
            names[i] = project.circuits().get(i).name();
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.circ_select)
                .setItems(names, (dialog, which) -> selectCircuit(names[which]))
                .show();
    }

    private void selectCircuit(String name) {
        final CircProject loaded = project;
        final int generation = beginLoad();
        io.execute(() -> {
            try {
                final CircProject.Circuit selected = loaded.circuit(name);
                final CircSimulationMapper.MappingResult mapped =
                        SubcircuitExpander.expand(loaded, name);
                runOnUiThread(() -> {
                    if (generation != loadGeneration || !isAlive()) {
                        return;
                    }
                    applyCircuit(loaded, selected, mapped, false);
                });
            } catch (RuntimeException error) {
                showErrorIfCurrent(error, generation);
            }
        });
    }

    private void applyCircuit(CircProject loaded, CircProject.Circuit selected,
            CircSimulationMapper.MappingResult mapped, boolean newWorkspace) {
        if (newWorkspace) {
            synchronized (draftLock) {
                workspaceEpoch++;
                lastCommittedRevision = draftRevision;
            }
            if (autoSaveController != null) {
                autoSaveController.cancel();
                autoSaveController.resetClean();
            }
            workspaceHasOpenDraft = false;
            draftSaveFailed = false;
            recordCurrentRecent();
        }
        project = loaded;
        circuit = selected;
        mapping = mapped;
        final SimulationOptions.Config simOptions =
                CircSimulationOptionsStore.optionsFor(loaded, selected.name());
        timedSimulation = new TimedSimulation(mapped, simOptions);
        controller.attach(mapped, timedSimulation);
        history = new CircEditHistory(loaded);
        selectedIndex = -1;
        pendingPlacement = null;
        canvas.setPlacementMode(false);
        canvas.setCircuit(selected);
        canvas.setEditMode(editMode);
        canvas.setSelectedIndex(-1);
        recompute();
        updateRunControls();
        updateEditUi();
        updateSaveStatusUi();
    }

    // ---------------------------------------------------------------------------------------------
    // Editing

    private void toggleEditMode() {
        editMode = !editMode;
        if (!editMode) {
            pendingPlacement = null;
            canvas.setPlacementMode(false);
        }
        canvas.setEditMode(editMode);
        updateEditUi();
    }

    @Override
    public void onComponentSelected(int index, CircProject.Component component) {
        if (!editMode || circuit == null || index < 0
                || index >= circuit.components().size()) {
            return;
        }
        selectedIndex = index;
        canvas.setSelectedIndex(index);
        updateEditUi();
    }

    @Override
    public void onComponentMoved(int index, int newX, int newY) {
        if (!editMode || project == null || circuit == null || history == null) {
            return;
        }
        if (index < 0 || index >= circuit.components().size()) {
            return;
        }
        final CircProject edited;
        try {
            edited = CircProjectEditor.moveComponent(project, circuit.name(), index, newX, newY);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (edited == project) {
            selectedIndex = index;
            canvas.setCircuitKeepViewport(circuit);
            canvas.setSelectedIndex(selectedIndex);
            updateEditUi();
            return;
        }
        if (applyEdit(edited)) {
            selectedIndex = index;
            canvas.setSelectedIndex(selectedIndex);
            updateEditUi();
        }
    }

    @Override
    public void onCanvasTapped(float worldX, float worldY) {
        if (!editMode || project == null || circuit == null || history == null) {
            return;
        }
        if (pendingPlacement == null) {
            selectedIndex = -1;
            canvas.setSelectedIndex(-1);
            updateEditUi();
            return;
        }
        final CatalogItem item = pendingPlacement;
        final int x = snapGrid(worldX);
        final int y = snapGrid(worldY);
        final CircProject edited;
        try {
            edited = CircProjectEditor.addComponent(project, circuit.name(),
                    item.library(), item.name(), x, y, Map.of());
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (applyEdit(edited)) {
            selectedIndex = circuit.components().size() - 1;
            canvas.setSelectedIndex(selectedIndex);
            pendingPlacement = null;
            canvas.setPlacementMode(false);
            updateEditUi();
            Toast.makeText(this, getString(R.string.circ_place_done, item.name()),
                    Toast.LENGTH_SHORT).show();
        }
    }

    private void deleteSelected() {
        if (!requireSelection()) {
            return;
        }
        final CircProject edited;
        try {
            edited = CircProjectEditor.deleteComponent(project, circuit.name(), selectedIndex);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (applyEdit(edited)) {
            selectedIndex = -1;
            canvas.setSelectedIndex(-1);
            updateEditUi();
        }
    }

    private void rotateSelected() {
        if (!requireSelection()) {
            return;
        }
        final CircProject edited;
        try {
            edited = CircProjectEditor.rotateComponent(project, circuit.name(), selectedIndex);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        applyEdit(edited);
    }

    private void editSelectedProperties() {
        if (!requireSelection()) {
            return;
        }
        final CircProject.Component component = circuit.components().get(selectedIndex);
        final LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        final int padding = dp(16);
        form.setPadding(padding, dp(8), padding, 0);
        final EditText labelInput = new EditText(this);
        final EditText facingInput = new EditText(this);
        final EditText widthInput = new EditText(this);
        final EditText inputsInput = new EditText(this);
        final String labelValue = component.attribute("label");
        labelInput.setText(labelValue == null ? "" : labelValue);
        facingInput.setText(CircProjectEditor.effectiveFacing(component));
        final String widthValue = component.attribute("width");
        widthInput.setText(widthValue == null ? "" : widthValue);
        final String inputsValue = component.attribute("inputs");
        inputsInput.setText(inputsValue == null ? "" : inputsValue);
        addLabeledField(form, getString(R.string.circ_prop_label), labelInput);
        addLabeledField(form, getString(R.string.circ_prop_facing), facingInput);
        addLabeledField(form, getString(R.string.circ_prop_width), widthInput);
        addLabeledField(form, getString(R.string.circ_prop_inputs), inputsInput);
        final AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle(getString(R.string.circ_props_title, component.name()))
                .setView(form)
                .setPositiveButton(R.string.dialog_confirm, null)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(view -> {
                    final String label = labelInput.getText().toString();
                    final String facing = facingInput.getText().toString()
                            .trim().toLowerCase(Locale.ROOT);
                    final String width = widthInput.getText().toString().trim();
                    final String inputs = inputsInput.getText().toString().trim();
                    if (!isValidFacing(facing)) {
                        Toast.makeText(this, R.string.circ_prop_invalid_facing,
                                Toast.LENGTH_SHORT).show();
                        return;
                    }
                    if (!isValidOptionalNumber(width) || !isValidOptionalNumber(inputs)) {
                        Toast.makeText(this, R.string.circ_prop_invalid_number,
                                Toast.LENGTH_SHORT).show();
                        return;
                    }
                    final Map<String, String> updates = new LinkedHashMap<>();
                    final String oldLabel = labelValue == null ? "" : labelValue;
                    if (!label.equals(oldLabel)) {
                        updates.put("label", label.isEmpty() ? null : label);
                    }
                    final String oldFacing = CircProjectEditor.effectiveFacing(component);
                    if (!facing.equals(oldFacing)) {
                        updates.put("facing", facing);
                    }
                    final String oldWidth = widthValue == null ? "" : widthValue.trim();
                    if (!width.equals(oldWidth)) {
                        updates.put("width", width.isEmpty() ? null : width);
                    }
                    final String oldInputs = inputsValue == null ? "" : inputsValue.trim();
                    if (!inputs.equals(oldInputs)) {
                        updates.put("inputs", inputs.isEmpty() ? null : inputs);
                    }
                    dialog.dismiss();
                    if (updates.isEmpty()) {
                        return;
                    }
                    final CircProject edited;
                    try {
                        edited = CircProjectEditor.updateAttributes(project, circuit.name(),
                                selectedIndex, updates);
                    } catch (RuntimeException error) {
                        showEditError(error);
                        return;
                    }
                    applyEdit(edited);
                }));
        dialog.show();
    }

    private void openCatalog() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        if (!editMode) {
            return;
        }
        if (catalog == null) {
            try {
                catalog = loadCatalog();
            } catch (IOException | RuntimeException error) {
                final String message = error.getMessage() == null
                        ? error.getClass().getSimpleName() : error.getMessage();
                status.setText(getString(R.string.circ_catalog_error, message));
                Toast.makeText(this, getString(R.string.circ_catalog_error, message),
                        Toast.LENGTH_LONG).show();
                return;
            }
        }
        showCatalogDialog();
    }

    private List<CatalogItem> loadCatalog() throws IOException {
        final StringBuilder text = new StringBuilder();
        try (InputStream input = getAssets().open("component-catalog.json");
                BufferedReader reader = new BufferedReader(
                        new InputStreamReader(input, StandardCharsets.UTF_8))) {
            final char[] buffer = new char[4096];
            int read;
            while ((read = reader.read(buffer)) >= 0) {
                text.append(buffer, 0, read);
            }
        }
        try {
            final JSONArray array = new JSONArray(text.toString());
            final var items = new ArrayList<CatalogItem>(array.length());
            for (int i = 0; i < array.length(); i++) {
                final JSONObject entry = array.getJSONObject(i);
                final String library = entry.optString("library");
                final String name = entry.optString("componentName");
                if (!library.isEmpty() && !name.isEmpty()) {
                    items.add(new CatalogItem(library, name));
                }
            }
            return items;
        } catch (JSONException error) {
            throw new IOException("Malformed component catalog: " + error.getMessage(), error);
        }
    }

    private void showCatalogDialog() {
        final LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        final int padding = dp(16);
        root.setPadding(padding, dp(8), padding, 0);
        final EditText search = new EditText(this);
        search.setHint(R.string.circ_catalog_search_hint);
        root.addView(search);
        final ListView list = new ListView(this);
        root.addView(list, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(360)));
        final ArrayAdapter<String> adapter = new ArrayAdapter<>(this,
                android.R.layout.simple_list_item_1, new ArrayList<>());
        list.setAdapter(adapter);
        final var filtered = new ArrayList<CatalogItem>();
        final Runnable refresh = () -> {
            final String query = search.getText().toString().trim().toLowerCase(Locale.ROOT);
            filtered.clear();
            adapter.clear();
            for (final CatalogItem item : catalog) {
                if (query.isEmpty()
                        || item.name().toLowerCase(Locale.ROOT).contains(query)
                        || item.library().toLowerCase(Locale.ROOT).contains(query)) {
                    filtered.add(item);
                    adapter.add(item.name() + " · " + item.library());
                }
            }
            if (filtered.isEmpty()) {
                adapter.add(getString(R.string.circ_catalog_empty));
            }
        };
        search.addTextChangedListener(new TextWatcher() {
            @Override
            public void beforeTextChanged(CharSequence s, int start, int count, int after) {
            }

            @Override
            public void onTextChanged(CharSequence s, int start, int before, int count) {
            }

            @Override
            public void afterTextChanged(Editable s) {
                refresh.run();
            }
        });
        refresh.run();
        final AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle(R.string.circ_catalog_title)
                .setView(root)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        list.setOnItemClickListener((parent, view, position, id) -> {
            if (position < 0 || position >= filtered.size()) {
                return;
            }
            final CatalogItem item = filtered.get(position);
            pendingPlacement = item;
            canvas.setPlacementMode(true);
            dialog.dismiss();
            updateEditUi();
            Toast.makeText(this,
                    getString(R.string.circ_placement_armed,
                            item.name() + " · " + item.library()),
                    Toast.LENGTH_SHORT).show();
        });
        dialog.show();
    }

    private boolean applyEdit(CircProject edited) {
        if (project == null || circuit == null || history == null) {
            return false;
        }
        final String circuitName = circuit.name();
        final List<CircProjectEditor.PinSnapshot> pins = mapping == null
                ? List.of() : CircProjectEditor.captureInputPins(circuit, mapping);
        final CircProject.Circuit newCircuit;
        final CircSimulationMapper.MappingResult newMapping;
        try {
            newCircuit = edited.circuit(circuitName);
            if (newCircuit == null) {
                throw new IllegalStateException("circuit not found: " + circuitName);
            }
            newMapping = SubcircuitExpander.expand(edited, circuitName);
        } catch (RuntimeException error) {
            showEditError(error);
            return false;
        }
        final CircProjectEditor.PinRestoreResult restore =
                CircProjectEditor.restoreInputPins(newCircuit, newMapping, pins);
        ++loadGeneration;
        history.record(edited);
        project = edited;
        circuit = newCircuit;
        mapping = newMapping;
        final SimulationOptions.Config simOptions =
                CircSimulationOptionsStore.optionsFor(edited, circuitName);
        timedSimulation = new TimedSimulation(newMapping, simOptions);
        controller.attach(newMapping, timedSimulation);
        if (selectedIndex >= circuit.components().size()) {
            selectedIndex = -1;
        }
        canvas.setCircuitKeepViewport(circuit);
        canvas.setSelectedIndex(selectedIndex);
        recompute();
        updateRunControls();
        updateEditUi();
        markDraftEdited();
        if (restore.hasFailures()) {
            Toast.makeText(this, getString(R.string.circ_pin_restore_failed, restore.failed()),
                    Toast.LENGTH_LONG).show();
        }
        return true;
    }

    private void undoEdit() {
        if (history == null || !history.canUndo()) {
            Toast.makeText(this, R.string.circ_empty_undo, Toast.LENGTH_SHORT).show();
            return;
        }
        applyHistoryState(history.peekUndo(), true);
    }

    private void redoEdit() {
        if (history == null || !history.canRedo()) {
            Toast.makeText(this, R.string.circ_empty_redo, Toast.LENGTH_SHORT).show();
            return;
        }
        applyHistoryState(history.peekRedo(), false);
    }

    private void applyHistoryState(CircProject target, boolean undoing) {
        if (project == null || circuit == null || history == null) {
            return;
        }
        final String circuitName = circuit.name();
        final List<CircProjectEditor.PinSnapshot> pins = mapping == null
                ? List.of() : CircProjectEditor.captureInputPins(circuit, mapping);
        final CircProject.Circuit newCircuit;
        final CircSimulationMapper.MappingResult newMapping;
        try {
            newCircuit = target.circuit(circuitName);
            if (newCircuit == null) {
                throw new IllegalStateException("circuit not found: " + circuitName);
            }
            newMapping = SubcircuitExpander.expand(target, circuitName);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        final CircProjectEditor.PinRestoreResult restore =
                CircProjectEditor.restoreInputPins(newCircuit, newMapping, pins);
        ++loadGeneration;
        if (undoing) {
            history.undo();
        } else {
            history.redo();
        }
        project = target;
        circuit = newCircuit;
        mapping = newMapping;
        final SimulationOptions.Config simOptions =
                CircSimulationOptionsStore.optionsFor(target, circuitName);
        timedSimulation = new TimedSimulation(newMapping, simOptions);
        controller.attach(newMapping, timedSimulation);
        if (selectedIndex >= circuit.components().size()) {
            selectedIndex = -1;
        }
        canvas.setCircuitKeepViewport(circuit);
        canvas.setSelectedIndex(selectedIndex);
        recompute();
        updateRunControls();
        updateEditUi();
        markDraftEdited();
        if (restore.hasFailures()) {
            Toast.makeText(this, getString(R.string.circ_pin_restore_failed, restore.failed()),
                    Toast.LENGTH_LONG).show();
        }
    }

    private void updateEditUi() {
        if (editButton == null) {
            return;
        }
        editButton.setText(editMode ? R.string.circ_edit_done : R.string.circ_edit_button);
        final boolean hasProject = project != null && circuit != null;
        final boolean hasSelection = hasProject && selectedIndex >= 0
                && selectedIndex < circuit.components().size();
        if (undoButton != null) {
            undoButton.setEnabled(history != null && history.canUndo());
        }
        if (redoButton != null) {
            redoButton.setEnabled(history != null && history.canRedo());
        }
        if (deleteButton != null) {
            deleteButton.setEnabled(editMode && hasSelection);
        }
        if (rotateButton != null) {
            rotateButton.setEnabled(editMode && hasSelection);
        }
        if (propertiesButton != null) {
            propertiesButton.setEnabled(editMode && hasSelection);
        }
        if (catalogButton != null) {
            catalogButton.setEnabled(editMode && hasProject);
        }
        if (mergeButton != null) {
            mergeButton.setEnabled(hasProject);
        }
        if (exportSubButton != null) {
            exportSubButton.setEnabled(hasProject);
        }
        if (editStatus != null) {
            editStatus.setVisibility(editMode && hasProject ? TextView.VISIBLE : TextView.GONE);
            if (editMode && hasProject) {
                final String line;
                if (pendingPlacement != null) {
                    line = getString(R.string.circ_placement_armed,
                            pendingPlacement.name() + " · " + pendingPlacement.library());
                } else if (hasSelection) {
                    final CircProject.Component component = circuit.components().get(selectedIndex);
                    final String label = component.attribute("label");
                    final String shown = label == null || label.isEmpty()
                            ? component.name() : label;
                    line = getString(R.string.circ_edit_selected,
                            shown, component.name());
                } else {
                    line = getString(R.string.circ_edit_none);
                }
                final boolean dirty = autoSaveController != null
                        && autoSaveController.isDirty();
                editStatus.setText(dirty
                        ? line + getString(R.string.circ_dirty_suffix) : line);
            }
        }
    }

    private boolean requireSelection() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return false;
        }
        if (selectedIndex < 0 || selectedIndex >= circuit.components().size()) {
            Toast.makeText(this, R.string.circ_no_selection, Toast.LENGTH_SHORT).show();
            return false;
        }
        return true;
    }

    private static boolean isValidFacing(String value) {
        return "east".equals(value) || "west".equals(value)
                || "north".equals(value) || "south".equals(value);
    }

    private static boolean isValidOptionalNumber(String value) {
        if (value == null || value.isEmpty()) {
            return true;
        }
        try {
            final int parsed = Integer.parseInt(value);
            return parsed >= 1 && parsed <= 64;
        } catch (NumberFormatException exception) {
            return false;
        }
    }

    private void addLabeledField(LinearLayout parent, String label, EditText field) {
        final TextView header = new TextView(this);
        header.setText(label);
        header.setTextColor(0xff94a3b8);
        header.setTextSize(12f);
        parent.addView(header);
        parent.addView(field);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private static int snapGrid(float value) {
        return Math.round(value / GRID) * GRID;
    }

    private void showEditError(Throwable error) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        runOnUiThread(() -> {
            if (!isAlive()) {
                return;
            }
            final String text = getString(R.string.circ_edit_failed, message);
            status.setText(text);
            Toast.makeText(this, text, Toast.LENGTH_LONG).show();
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Simulation, export and loading

    private void mergeProject() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*");
        startActivityForResult(intent, REQUEST_MERGE);
    }

    private void exportSubcircuit() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/octet-stream")
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".circ");
        startActivityForResult(intent, REQUEST_EXPORT_SUBCIRCUIT);
    }

    private void loadMergeSource(Uri uri) {
        io.execute(() -> {
            try {
                final CircProject source = store.readProject(uri);
                runOnUiThread(() -> {
                    if (isAlive()) {
                        chooseMergeCircuits(source);
                    }
                });
            } catch (IOException | RuntimeException error) {
                showMergeError(error);
            }
        });
    }

    private void chooseMergeCircuits(CircProject source) {
        if (source.circuits().isEmpty()) {
            showMergeError(new CircProjectMerger.MergeException("源工程不包含任何电路"));
            return;
        }
        final String[] names = new String[source.circuits().size()];
        final boolean[] checked = new boolean[names.length];
        for (int i = 0; i < names.length; i++) {
            names[i] = source.circuits().get(i).name();
            checked[i] = true;
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.circ_merge_title)
                .setMultiChoiceItems(names, checked,
                        (dialog, which, isChecked) -> checked[which] = isChecked)
                .setPositiveButton(R.string.circ_merge_confirm,
                        (dialog, which) -> startMerge(source, names, checked))
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void startMerge(CircProject source, String[] names, boolean[] checked) {
        final List<String> selected = new ArrayList<>();
        for (int i = 0; i < names.length; i++) {
            if (checked[i]) {
                selected.add(names[i]);
            }
        }
        if (selected.isEmpty()) {
            Toast.makeText(this, R.string.circ_merge_none, Toast.LENGTH_SHORT).show();
            return;
        }
        final CircProject target = project;
        if (target == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        io.execute(() -> {
            try {
                final CircProjectMerger.MergeResult result =
                        CircProjectMerger.merge(target, source, selected);
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    if (project != target) {
                        Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
                        return;
                    }
                    if (applyEdit(result.project())) {
                        final String suffix = result.renamedCircuits().isEmpty()
                                ? "" : getString(R.string.circ_merge_renamed,
                                        result.renamedCircuits().size());
                        Toast.makeText(this, getString(R.string.circ_merge_done,
                                result.mergedCircuits().size(), suffix),
                                Toast.LENGTH_LONG).show();
                    }
                });
            } catch (RuntimeException error) {
                showMergeError(error);
            }
        });
    }

    private void showMergeError(Throwable error) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        runOnUiThread(() -> {
            if (!isAlive()) {
                return;
            }
            status.setText(getString(R.string.circ_merge_failed, message));
            new AlertDialog.Builder(this)
                    .setTitle(R.string.circ_merge)
                    .setMessage(getString(R.string.circ_merge_failed, message))
                    .setPositiveButton(R.string.dialog_confirm, null)
                    .show();
        });
    }

    private void writeSubcircuitExport(Uri uri, CircProject snapshot, String circuitName) {
        io.execute(() -> {
            try {
                final CircProjectMerger.ExportResult result =
                        CircProjectMerger.exportSubcircuit(snapshot, circuitName);
                final String xml = CircXmlWriter.write(result.project());
                store.writeText(uri, xml);
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, getString(R.string.circ_export_sub_done,
                                result.exportedCircuits().size()), Toast.LENGTH_LONG).show();
                    }
                });
            } catch (IOException | RuntimeException error) {
                final String message = error.getMessage() == null
                        ? error.getClass().getSimpleName() : error.getMessage();
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    status.setText(getString(R.string.circ_export_sub_error, message));
                    new AlertDialog.Builder(this)
                            .setTitle(R.string.circ_export_sub)
                            .setMessage(getString(R.string.circ_export_sub_error, message))
                            .setPositiveButton(R.string.dialog_confirm, null)
                            .show();
                });
            }
        });
    }

    private void exportProject() {
        if (project == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/octet-stream")
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".circ");
        startActivityForResult(intent, REQUEST_EXPORT);
    }

    private boolean requireExportableCircuit() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return false;
        }
        if (circuit.components().isEmpty() && circuit.wires().isEmpty()) {
            Toast.makeText(this, R.string.circ_no_content, Toast.LENGTH_SHORT).show();
            return false;
        }
        return true;
    }

    private void exportImageDocument() {
        if (!requireExportableCircuit()) {
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("image/png")
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".png");
        startActivityForResult(intent, REQUEST_EXPORT_IMAGE);
    }

    private void exportPdfDocument() {
        if (!requireExportableCircuit()) {
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/pdf")
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".pdf");
        startActivityForResult(intent, REQUEST_EXPORT_PDF);
    }

    private void exportSvgDocument() {
        if (!requireExportableCircuit()) {
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(CircExportHelper.MIME_SVG)
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".svg");
        startActivityForResult(intent, REQUEST_EXPORT_SVG);
    }

    private void exportTikzDocument() {
        if (!requireExportableCircuit()) {
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(CircExportHelper.MIME_TEX)
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".tex");
        startActivityForResult(intent, REQUEST_EXPORT_TIKZ);
    }

    private Map<Integer, String> exportComponentValues() {
        final Map<Integer, String> values = new LinkedHashMap<>();
        if (mapping == null || circuit == null) {
            return values;
        }
        for (int i = 0; i < circuit.components().size(); i++) {
            final String id = "c" + i;
            final CircSimulationMapper.ComponentInfo info = mapping.info(id);
            if (info == null) {
                continue;
            }
            if (info.kind() == CircSimulationMapper.Kind.INPUT_PIN) {
                final var value = mapping.pinValue(id);
                if (value != null) {
                    values.put(i, value.toHexString());
                }
            } else if (info.kind() == CircSimulationMapper.Kind.OUTPUT_PIN
                    && simulation != null) {
                final var value = mapping.read(simulation, id);
                if (value != null) {
                    values.put(i, value.toHexString());
                }
            }
        }
        return values;
    }

    private void writeSvg(Uri uri) {
        final CircProject.Circuit exportCircuit = circuit;
        if (exportCircuit == null) {
            Toast.makeText(this, R.string.circ_no_content, Toast.LENGTH_SHORT).show();
            return;
        }
        final Map<Integer, String> values = exportComponentValues();
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                CircExportHelper.writeSvg(exportCircuit, values, out);
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, R.string.circ_svg_exported,
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException error) {
                showExportError(R.string.circ_svg_error, error, true);
            }
        });
    }

    private void writeTikz(Uri uri) {
        final CircProject.Circuit exportCircuit = circuit;
        if (exportCircuit == null) {
            Toast.makeText(this, R.string.circ_no_content, Toast.LENGTH_SHORT).show();
            return;
        }
        final Map<Integer, String> values = exportComponentValues();
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                CircExportHelper.writeTikz(exportCircuit, values, out);
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, R.string.circ_tikz_exported,
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException error) {
                showExportError(R.string.circ_tikz_error, error, true);
            }
        });
    }

    private void writePdf(Uri uri) {
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport(
                CircExportHelper.PDF_MAX_BITMAP_SIDE,
                CircExportHelper.PDF_MAX_BITMAP_PIXELS);
        if (snapshot == null) {
            Toast.makeText(this, R.string.circ_no_content, Toast.LENGTH_SHORT).show();
            return;
        }
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            try {
                Bitmap bitmap = snapshot.render();
                try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                    if (out == null) {
                        throw new IOException("Cannot open output stream");
                    }
                    CircExportHelper.writePdf(bitmap, out);
                } finally {
                    bitmap.recycle();
                }
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, R.string.circ_pdf_exported,
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_pdf_error, error, true);
            }
        });
    }

    private void shareImage() {
        if (!requireExportableCircuit()) {
            return;
        }
        final String circuitName = circuit.name();
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport();
        if (snapshot == null) {
            Toast.makeText(this, R.string.circ_no_content, Toast.LENGTH_SHORT).show();
            return;
        }
        final android.content.Context appContext = getApplicationContext();
        io.execute(() -> {
            try {
                Bitmap bitmap = snapshot.render();
                final File file;
                try {
                    file = CircExportHelper.createSharePng(appContext, circuitName, bitmap);
                } finally {
                    bitmap.recycle();
                }
                runOnUiThread(() -> {
                    if (isAlive()) {
                        launchShare(file);
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_share_error, error, false);
            }
        });
    }

    private void launchShare(File file) {
        final Uri uri;
        try {
            uri = CircFileProvider.getUriForFile(this, file);
        } catch (RuntimeException error) {
            showExportError(R.string.circ_share_error, error, false);
            return;
        }
        final Intent send = new Intent(Intent.ACTION_SEND)
                .setType("image/png")
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        send.setClipData(ClipData.newUri(getContentResolver(), file.getName(), uri));
        final List<ResolveInfo> targets = getPackageManager().queryIntentActivities(
                send, android.content.pm.PackageManager.MATCH_DEFAULT_ONLY);
        if (targets == null || targets.isEmpty()) {
            Toast.makeText(this, R.string.circ_share_no_target, Toast.LENGTH_LONG).show();
            return;
        }
        final Intent chooser = Intent.createChooser(send, getString(R.string.circ_share_chooser));
        chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try {
            startActivity(chooser);
        } catch (ActivityNotFoundException error) {
            Toast.makeText(this, R.string.circ_share_no_target, Toast.LENGTH_LONG).show();
        }
    }

    private void showExportError(int messageFormat, Throwable error, boolean updateStatus) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        runOnUiThread(() -> {
            if (!isAlive()) {
                return;
            }
            final String text = getString(messageFormat, message);
            if (updateStatus) {
                status.setText(text);
            }
            Toast.makeText(this, text, Toast.LENGTH_LONG).show();
        });
    }

    private void writeImage(Uri uri) {
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport();
        if (snapshot == null) {
            Toast.makeText(this, R.string.circ_no_content, Toast.LENGTH_SHORT).show();
            return;
        }
        io.execute(() -> {
            try {
                Bitmap bitmap = snapshot.render();
                try {
                    try (OutputStream out = getContentResolver().openOutputStream(uri, "w")) {
                        if (out == null) {
                            throw new IOException("Cannot open output stream");
                        }
                        if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                            throw new IOException("PNG encoding failed");
                        }
                    }
                } finally {
                    bitmap.recycle();
                }
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, R.string.circ_image_exported,
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showImageError(error);
            }
        });
    }

    private void showImageError(Throwable error) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        runOnUiThread(() -> {
            if (!isAlive()) {
                return;
            }
            status.setText(getString(R.string.circ_image_error, message));
            Toast.makeText(this, getString(R.string.circ_image_error, message),
                    Toast.LENGTH_LONG).show();
        });
    }

    private boolean isAlive() {
        return !isFinishing() && !isDestroyed();
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            return;
        }
        Uri uri = data.getData();
        if (requestCode == REQUEST_OPEN) {
            try {
                getContentResolver().takePersistableUriPermission(uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION);
            } catch (SecurityException | IllegalArgumentException ignored) {
                // Some providers grant only transient access; the read still works.
            }
            loadUri(uri);
        } else if (requestCode == REQUEST_EXPORT_IMAGE) {
            writeImage(uri);
        } else if (requestCode == REQUEST_EXPORT_PDF) {
            writePdf(uri);
        } else if (requestCode == REQUEST_EXPORT_SVG) {
            writeSvg(uri);
        } else if (requestCode == REQUEST_EXPORT_TIKZ) {
            writeTikz(uri);
        } else if (requestCode == REQUEST_EXPORT) {
            final CircProject exportSnapshot = project;
            final String exportUri = uri.toString();
            final String exportLabel = displayName(uri);
            io.execute(() -> {
                try {
                    store.writeProject(uri, exportSnapshot);
                    runOnUiThread(() -> {
                        if (!isAlive()) {
                            return;
                        }
                        if (project == exportSnapshot) {
                            completeDraftAfterExport();
                        }
                        recentRepository.record("uri:" + exportUri,
                                RecentProjectStore.KIND_URI, exportLabel, exportUri,
                                System.currentTimeMillis());
                        Toast.makeText(this, R.string.circ_exported,
                                Toast.LENGTH_SHORT).show();
                    });
                } catch (IOException | RuntimeException error) {
                    showError(error);
                }
            });
        } else if (requestCode == REQUEST_MERGE) {
            loadMergeSource(uri);
        } else if (requestCode == REQUEST_EXPORT_SUBCIRCUIT) {
            if (project != null && circuit != null) {
                writeSubcircuitExport(uri, project, circuit.name());
            }
        }
    }

    private void loadUri(Uri uri) {
        sourceUri = uri == null ? "" : uri.toString();
        sourceLabel = uri == null ? "" : displayName(uri);
        final int generation = beginLoad();
        status.setText(R.string.circ_loading);
        io.execute(() -> {
            try {
                showProject(store.readProject(uri), generation);
            } catch (IOException | RuntimeException error) {
                showErrorIfCurrent(error, generation);
            }
        });
    }

    private void showProject(CircProject loaded, int generation) {
        final CircProject.Circuit main;
        final CircSimulationMapper.MappingResult mapped;
        try {
            main = loaded.mainCircuitName() == null ? loaded.circuits().get(0)
                    : loaded.circuit(loaded.mainCircuitName());
            if (main == null) {
                throw new IOException("Project has no main circuit");
            }
            mapped = SubcircuitExpander.expand(loaded, main.name());
        } catch (IOException | RuntimeException error) {
            showErrorIfCurrent(error, generation);
            return;
        }
        runOnUiThread(() -> {
            if (generation != loadGeneration || !isAlive()) {
                return;
            }
            applyCircuit(loaded, main, mapped, true);
        });
    }

    private void openSimulationOptions() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        final String circuitName = circuit.name();
        final SimulationOptions.Config current =
                CircSimulationOptionsStore.optionsFor(project, circuitName);
        CircSimulationOptionsDialog.show(this, current, config -> {
            if (project == null || circuit == null) {
                return;
            }
            final CircProject edited;
            try {
                edited = CircSimulationOptionsStore.withOptions(project, circuitName, config);
            } catch (RuntimeException error) {
                showEditError(error);
                return;
            }
            if (edited == project) {
                return;
            }
            if (applyEdit(edited)) {
                Toast.makeText(this, R.string.sim_options_updated, Toast.LENGTH_SHORT).show();
            }
        });
    }

    private void openFpgaCommander() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        try {
            FpgaCommanderActivity.open(this, CircXmlWriter.write(project), circuit.name());
        } catch (RuntimeException error) {
            showError(error);
        }
    }

    private void openPlaEditor() {
        if (project == null || circuit == null || mapping == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        final var indices = new ArrayList<Integer>();
        final var labels = new ArrayList<String>();
        for (int i = 0; i < circuit.components().size(); i++) {
            final var info = mapping.info("c" + i);
            final var component = circuit.components().get(i);
            if (info == null || info.kind() != CircSimulationMapper.Kind.PLA
                    || !"PLA".equalsIgnoreCase(component.name())) {
                continue;
            }
            indices.add(i);
            final String label = component.attribute("label");
            labels.add((label == null || label.isBlank() ? "PLA" : label) + " · #" + i);
        }
        if (indices.isEmpty()) {
            Toast.makeText(this, R.string.circ_no_pla, Toast.LENGTH_SHORT).show();
            return;
        }
        final String circuitName = circuit.name();
        if (indices.size() == 1) {
            PlaEditorActivity.open(this, project, circuitName, indices.get(0), updated -> {
                runOnUiThread(() -> {
                    if (isAlive()) {
                        applyEdit(updated);
                    }
                });
            });
            return;
        }
        new android.app.AlertDialog.Builder(this)
                .setTitle(R.string.circ_select_pla)
                .setItems(labels.toArray(new String[0]), (dialog, which) ->
                        PlaEditorActivity.open(this, project, circuitName, indices.get(which),
                                updated -> runOnUiThread(() -> {
                                    if (isAlive()) {
                                        applyEdit(updated);
                                    }
                                })))
                .show();
    }

    private void openHexEditor() {
        if (mapping == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        final var ids = new ArrayList<String>();
        final var labels = new ArrayList<String>();
        for (final String id : mapping.memoryIds()) {
            final var definition = mapping.memoryDefinition(id);
            if (definition == null || !definition.isMemory()) {
                continue;
            }
            ids.add(id);
            final var info = mapping.info(id);
            final String label = info == null ? "" : info.label();
            labels.add((label == null || label.isBlank() ? definition.componentName() : label)
                    + " · " + id);
        }
        if (ids.isEmpty()) {
            Toast.makeText(this, R.string.circ_no_memory, Toast.LENGTH_SHORT).show();
            return;
        }
        if (ids.size() == 1) {
            HexEditorActivity.open(this, mapping.memoryDefinition(ids.get(0)), labels.get(0));
            return;
        }
        new android.app.AlertDialog.Builder(this)
                .setTitle(R.string.circ_select_memory)
                .setItems(labels.toArray(new String[0]), (dialog, which) ->
                        HexEditorActivity.open(this, mapping.memoryDefinition(ids.get(which)),
                                labels.get(which)))
                .show();
    }

    @Override
    public void onInputPinTapped(CircProject.Component component) {
        if (mapping == null || circuit == null) {
            return;
        }
        int index = circuit.components().indexOf(component);
        if (index < 0) {
            return;
        }
        String id = "c" + index;
        var info = mapping.info(id);
        if (info == null || info.kind() != CircSimulationMapper.Kind.INPUT_PIN) {
            return;
        }
        var value = mapping.pinValue(id);
        long next = 0;
        for (int bit = 0; bit < value.width(); bit++) {
            if (value.get(bit) == com.logisim.evolution.mobile.core.Value.Signal.TRUE) {
                next |= 1L << bit;
            }
        }
        mapping.setPin(id, next + 1);
        recompute();
    }

    private void toggleRun() {
        if (!controller.hasSimulation()) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        if (controller.isRunning()) {
            controller.pause();
        } else {
            controller.start();
        }
        updateRunControls();
    }

    private void stepSimulation(boolean halfCycle) {
        if (!controller.hasSimulation()) {
            return;
        }
        controller.pause();
        try {
            final TimedSimulation.Snapshot snapshot = halfCycle
                    ? controller.stepHalfCycle() : controller.stepTick();
            applyResult(snapshot.result());
        } catch (RuntimeException error) {
            showError(error);
        }
        updateRunControls();
    }

    private void resetSimulationTime() {
        if (!controller.hasSimulation()) {
            return;
        }
        try {
            final TimedSimulation.Snapshot snapshot = controller.resetTime();
            applyResult(snapshot.result());
        } catch (RuntimeException error) {
            showError(error);
        }
        updateRunControls();
    }

    private void cycleSpeed() {
        controller.cycleSpeed();
        updateRunControls();
    }

    private void updateRunControls() {
        if (startButton != null) {
            startButton.setText(controller.isRunning() ? R.string.circ_pause : R.string.circ_start);
        }
        if (speedButton != null) {
            speedButton.setText(getString(R.string.circ_speed, controller.speedLabel()));
        }
        updateSimStatus();
    }

    private void updateSimStatus() {
        if (simStatus == null) {
            return;
        }
        if (timedSimulation == null || circuit == null) {
            simStatus.setText(R.string.circ_sim_idle);
            return;
        }
        final String state = getString(controller.isRunning()
                ? R.string.circ_running : R.string.circ_paused);
        simStatus.setText(getString(R.string.circ_sim_status, state,
                timedSimulation.ticks(), timedSimulation.millis(), controller.speedLabel()));
    }

    private void applyResult(Simulator.Result result) {
        simulation = result;
        var text = new StringBuilder();
        for (int i = 0; i < circuit.components().size(); i++) {
            String id = "c" + i;
            var info = mapping.info(id);
            if (info == null) {
                continue;
            }
            if (info.kind() == CircSimulationMapper.Kind.INPUT_PIN) {
                canvas.setComponentValue(i, mapping.pinValue(id));
            } else if (info.kind() == CircSimulationMapper.Kind.OUTPUT_PIN) {
                var value = mapping.read(result, id);
                canvas.setComponentValue(i, value);
                if (text.length() > 0) {
                    text.append("   ");
                }
                text.append(info.label().isEmpty() ? id : info.label())
                        .append(" = ").append(value.toHexString());
            }
        }
        status.setText(getString(R.string.circ_status, circuit.name(),
                circuit.components().size(), circuit.wires().size(), result.iterations()));
        outputs.setText(text);
        updateSimStatus();
        canvas.invalidate();
    }

    private void recompute() {
        if (timedSimulation == null || circuit == null || mapping == null) {
            return;
        }
        try {
            applyResult(timedSimulation.simulate().result());
        } catch (RuntimeException error) {
            showError(error);
        }
    }

    private void showErrorIfCurrent(Exception error, int generation) {
        if (generation != loadGeneration) {
            return;
        }
        runOnUiThread(() -> {
            if (generation == loadGeneration && isAlive()) {
                showError(error);
            }
        });
    }

    private void showError(Exception error) {
        runOnUiThread(() -> {
            if (!isAlive()) {
                return;
            }
            status.setText(getString(R.string.circ_error, error.getMessage()));
            Toast.makeText(this, error.getMessage(), Toast.LENGTH_LONG).show();
        });
    }

    @Override
    protected void onPause() {
        controller.pause();
        if (autoSaveController != null) {
            autoSaveController.cancel();
        }
        handler.removeCallbacksAndMessages(null);
        if (!closingNormally && !recoveryPromptActive && !draftCheckPending
                && project != null && autoSaveController != null) {
            final boolean needsFlush;
            synchronized (draftLock) {
                needsFlush = autoSaveController.isDirty()
                        || workspaceHasOpenDraft
                        || draftRevision > lastCommittedRevision;
            }
            if (needsFlush) {
                final DraftSnapshot snapshot = captureDraftSnapshot();
                if (snapshot != null) {
                    final boolean saved = writeDraftSnapshot(snapshot);
                    if (saved) {
                        autoSaveController.resetClean();
                        draftSaveFailed = false;
                    } else {
                        autoSaveController.onBackgroundSaveResult(false);
                    }
                    updateSaveStatusUi();
                }
            }
        }
        updateRunControls();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        if (Build.VERSION.SDK_INT >= 33 && backCallback != null) {
            getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(backCallback);
            backCallback = null;
        }
        controller.detach();
        handler.removeCallbacksAndMessages(null);
        io.shutdownNow();
        super.onDestroy();
    }
}
