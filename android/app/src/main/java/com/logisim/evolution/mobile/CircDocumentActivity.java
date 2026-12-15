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
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.AutoSaveController;
import com.logisim.evolution.mobile.core.CircAnnotations;
import com.logisim.evolution.mobile.core.CircDraftStore;
import com.logisim.evolution.mobile.core.CircPokeSupport;
import com.logisim.evolution.mobile.core.CircEditHistory;
import com.logisim.evolution.mobile.core.CircHistoryLog;
import com.logisim.evolution.mobile.core.CircFileStore;
import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircProjectEditor;
import com.logisim.evolution.mobile.core.CircProjectMerger;
import com.logisim.evolution.mobile.core.CircSelectionOps;
import com.logisim.evolution.mobile.core.CircZOrder;
import com.logisim.evolution.mobile.core.CircSimulationOptionsStore;
import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.CircXmlReader;
import com.logisim.evolution.mobile.core.CircXmlWriter;
import com.logisim.evolution.mobile.core.CircuitAppearance;
import com.logisim.evolution.mobile.core.CircuitStatistics;
import com.logisim.evolution.mobile.core.CircuitTree;
import com.logisim.evolution.mobile.core.ComponentFavoritesStore;
import com.logisim.evolution.mobile.core.HierarchyModel;
import com.logisim.evolution.mobile.core.ProjectLibraryManager;
import com.logisim.evolution.mobile.core.RecentProjectStore;
import com.logisim.evolution.mobile.core.SimulationOptions;
import com.logisim.evolution.mobile.core.Simulator;
import com.logisim.evolution.mobile.core.SubcircuitExpander;
import com.logisim.evolution.mobile.core.TimedSimulation;
import com.logisim.evolution.mobile.core.Value;
import com.logisim.evolution.mobile.core.WireEdit;
import com.logisim.evolution.mobile.core.helpers.BatchCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.GifCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.JpegCircuitExporter;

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
import java.util.Set;
import java.util.TreeSet;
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
    private static final int REQUEST_EXPORT_JPEG = 49;
    private static final int REQUEST_EXPORT_GIF = 50;
    private static final int REQUEST_EXPORT_BATCH_ZIP = 53;
    private static final int REQUEST_EXPORT_PRINT_PDF = 54;
    private static final int REQUEST_EXPORT_BATCH_DIRECTORY = 55;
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
    private Button multiButton;
    private Button wireButton;
    private Button alignButton;
    private Button splitWireButton;
    private Button simplifyWireButton;
    private Button diagnoseWireButton;
    private Button historyButton;
    private Button statsButton;
    private Button frontButton;
    private Button backButton;
    private int loadGeneration;
    private CircProject project;
    private CircProject.Circuit circuit;
    private CircSimulationMapper.MappingResult mapping;
    private Simulator.Result simulation;
    private TimedSimulation timedSimulation;
    private View hierarchyPanel;
    private LinearLayout hierarchyRows;
    private TextView hierarchyBreadcrumb;
    private TextView hierarchyReadonly;
    private boolean hierarchyOpen;
    private String hierarchyRootCircuit = "";
    private HierarchyModel.Node hierarchyRoot;
    private HierarchyModel.Node hierarchyScope;
    private CircEditHistory history;
    private final CircHistoryLog historyLog = new CircHistoryLog();
    private boolean editMode;
    private int[] selectedIndices = new int[0];
    private int selectedWireIndex = -1;
    private CircDocumentView.EditTool editTool = CircDocumentView.EditTool.SELECT;
    private boolean hasWireDrawStart;
    private int wireDrawStartX;
    private int wireDrawStartY;
    private boolean hasWireTapPoint;
    private float lastWireTapWorldX;
    private float lastWireTapWorldY;
    private int[] diagnosticWireIndices = new int[0];
    private String wireDiagnosticNote = "";
    private CatalogItem pendingPlacement;
    private List<CatalogItem> catalog;
    private AutoSaveController autoSaveController;
    private RecentProjectRepository recentRepository;
    private CircDraftStore draftStore;
    private ComponentFavoritesStore favoritesStore;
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
    private boolean batchZipGif;
    private float exportScale = 1f;
    private int gifDelayCentis = GifCircuitExporter.DEFAULT_DELAY_CENTIS;
    private boolean gifAnimated;
    private int gifFrameCount = 12;
    private boolean gifUseHalfSteps = true;
    private int gifStepsPerFrame = 1;
    private boolean gifLoopForever = true;
    private CircExportHelper.BatchOutputFormat batchDirectoryFormat =
            CircExportHelper.BatchOutputFormat.JPEG;
    private File pendingPrintPdfFile;
    private PreferencesStore preferences;
    private boolean userChangedSpeed;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_circ_document);
        SystemInsetsHelper.apply(findViewById(R.id.circ_root));
        if (Build.VERSION.SDK_INT >= 33) {
            backCallback = this::handleBack;
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, backCallback);
        }
        preferences = new PreferencesStore(this);
        store = new CircFileStore(this);
        favoritesStore = new ComponentFavoritesStore(this);
        draftStore = new CircDraftStore(new File(getFilesDir(), "circ_drafts"));
        recentRepository = new RecentProjectRepository(this);
        canvas = findViewById(R.id.circ_canvas);
        canvas.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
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
        multiButton = findViewById(R.id.btn_circ_multi);
        wireButton = findViewById(R.id.btn_circ_wire);
        alignButton = findViewById(R.id.btn_circ_align);
        splitWireButton = findViewById(R.id.btn_circ_wire_split);
        simplifyWireButton = findViewById(R.id.btn_circ_wire_simplify);
        diagnoseWireButton = findViewById(R.id.btn_circ_wire_diag);
        hierarchyPanel = findViewById(R.id.hierarchy_panel);
        hierarchyRows = findViewById(R.id.hierarchy_rows);
        hierarchyBreadcrumb = findViewById(R.id.hierarchy_breadcrumb);
        hierarchyReadonly = findViewById(R.id.hierarchy_readonly);
        historyButton = findViewById(R.id.btn_circ_history);
        statsButton = findViewById(R.id.btn_circ_stats);
        frontButton = findViewById(R.id.btn_circ_front);
        backButton = findViewById(R.id.btn_circ_send_back);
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
        findViewById(R.id.btn_circ_print).setOnClickListener(view -> showPrintOptionsDialog());
        findViewById(R.id.btn_circ_svg).setOnClickListener(view -> exportSvgDocument());
        findViewById(R.id.btn_circ_tikz).setOnClickListener(view -> exportTikzDocument());
        findViewById(R.id.btn_circ_jpeg).setOnClickListener(view -> exportJpegDocument());
        findViewById(R.id.btn_circ_gif).setOnClickListener(view -> exportGifDocument());
        findViewById(R.id.btn_circ_batch).setOnClickListener(view -> chooseBatchExport());
        findViewById(R.id.btn_circ_export_options).setOnClickListener(view -> showExportOptionsDialog());
        findViewById(R.id.btn_circ_share).setOnClickListener(view -> shareImage());
        findViewById(R.id.btn_circ_select).setOnClickListener(view -> chooseCircuit());
        findViewById(R.id.btn_circ_tree).setOnClickListener(view -> showCircuitTree());
        findViewById(R.id.btn_circ_hierarchy).setOnClickListener(view -> toggleHierarchyPanel());
        findViewById(R.id.btn_hierarchy_close).setOnClickListener(view -> toggleHierarchyPanel());
        findViewById(R.id.btn_hierarchy_parent).setOnClickListener(view -> exitHierarchyScope(false));
        findViewById(R.id.btn_hierarchy_top).setOnClickListener(view -> exitHierarchyScope(true));
        findViewById(R.id.btn_circ_libs).setOnClickListener(view -> showLibraryManager());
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
        multiButton.setOnClickListener(view -> toggleMultiSelectTool());
        wireButton.setOnClickListener(view -> toggleWireTool());
        alignButton.setOnClickListener(view -> showAlignDialog());
        splitWireButton.setOnClickListener(view -> splitSelectedWire());
        simplifyWireButton.setOnClickListener(view -> simplifyWires());
        diagnoseWireButton.setOnClickListener(view -> runWireDiagnostics());
        findViewById(R.id.btn_circ_add_text).setOnClickListener(view -> addTextAnnotation());
        findViewById(R.id.btn_circ_add_image).setOnClickListener(view -> addImageAnnotation());
        historyButton.setOnClickListener(view -> showHistoryDialog());
        statsButton.setOnClickListener(view -> showStatisticsDialog());
        findViewById(R.id.btn_circ_appearance).setOnClickListener(view -> showAppearanceDialog());
        frontButton.setOnClickListener(view -> bringSelectionToFront());
        backButton.setOnClickListener(view -> sendSelectionToBack());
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
        applyPreferenceSpeed();
        updateRunControls();
        updateEditUi();
        updateSaveStatusUi();
        applyPreferencesUi();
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
                preferences != null
                        ? preferences.getAutoSaveDelayMs(AUTO_SAVE_DEBOUNCE_MS)
                        : AUTO_SAVE_DEBOUNCE_MS);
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
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.recovery_title, "Unsaved draft found"))
                .setMessage(PreferenceApplier.tr(this, preferences, getString(R.string.recovery_message, name, when),
                        "The app did not finish saving \"" + name + "\" last time (" + when
                                + "). Restore this draft?"))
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
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.recovery_corrupt_title, "Draft cannot be restored"))
                .setMessage(PreferenceApplier.tr(this, preferences, getString(R.string.recovery_corrupt_message, message),
                        "The unsaved draft is corrupted: " + message))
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
        handleBack();
    }

    private void handleBack() {
        if (hierarchyOpen) {
            if (hierarchyScope != null && hierarchyRoot != null
                    && hierarchyScope != hierarchyRoot && hierarchyScope.parent != null) {
                hierarchyScope = hierarchyScope.parent;
                refreshHierarchyPanel();
            } else {
                toggleHierarchyPanel();
            }
            return;
        }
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
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.recent_title, "Recent projects"))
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
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.recent_unavailable_title, "Project unavailable"))
                .setMessage(PreferenceApplier.tr(this, preferences, getString(messageRes, entry.title()),
                        "Unable to open \"" + entry.title() + "\"."))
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
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        String[] names = new String[project.circuits().size()];
        for (int i = 0; i < names.length; i++) {
            names[i] = project.circuits().get(i).name();
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_select, "Switch circuit"))
                .setItems(names, (dialog, which) -> selectCircuit(names[which]))
                .show();
    }

    private void showCircuitTree() {
        if (project == null || project.circuits().isEmpty()) {
            Toast.makeText(this, R.string.workflow_tree_empty, Toast.LENGTH_SHORT).show();
            return;
        }
        final List<CircuitTree.Node> nodes = CircuitTree.flatten(project,
                circuit == null ? "" : circuit.name());
        final List<String> labels = new ArrayList<>();
        final List<CircuitTree.Node> selectable = new ArrayList<>();
        for (final CircuitTree.Node node : nodes) {
            if (node.cycle()) {
                continue;
            }
            final StringBuilder line = new StringBuilder();
            for (int i = 0; i < node.depth(); i++) {
                line.append("    ");
            }
            if (node.depth() > 0) {
                line.append("└ ");
            }
            line.append(node.name());
            if (node.main()) {
                line.append(' ').append(getString(R.string.workflow_tree_mark_main));
            }
            if (node.current()) {
                line.append(' ').append(getString(R.string.workflow_tree_mark_current));
            }
            labels.add(line.toString());
            selectable.add(node);
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.workflow_tree_title, "Circuit and subcircuit hierarchy"))
                .setItems(labels.toArray(new String[0]), (dialog, which) -> {
                    final CircuitTree.Node node = selectable.get(which);
                    if (circuit == null || !node.name().equals(circuit.name())) {
                        selectCircuit(node.name());
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void showLibraryManager() {
        if (project == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final List<ProjectLibraryManager.LibraryInfo> libs =
                ProjectLibraryManager.list(project);
        final List<String> labels = new ArrayList<>();
        for (final ProjectLibraryManager.LibraryInfo info : libs) {
            labels.add(info.unused()
                    ? getString(R.string.workflow_libs_item_unused, info.desc(), info.name())
                    : getString(R.string.workflow_libs_item_format, info.desc(), info.name(),
                            info.references()));
        }
        if (labels.isEmpty()) {
            labels.add(getString(R.string.workflow_libs_empty));
        }
        final String mainName = project.mainCircuitName() == null
                ? "-" : project.mainCircuitName();
        status.setText(getString(R.string.workflow_libs_status_format, libs.size(), mainName));
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.workflow_libs_title, "Project library manager"))
                .setItems(labels.toArray(new String[0]), (dialog, which) -> {
                    if (which < libs.size()) {
                        showLibraryItemActions(libs.get(which));
                    }
                })
                .setNeutralButton(R.string.workflow_libs_add,
                        (dialog, which) -> showAddLibraryDialog())
                .setPositiveButton(R.string.workflow_libs_set_main,
                        (dialog, which) -> showSetMainCircuitDialog())
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void showLibraryItemActions(ProjectLibraryManager.LibraryInfo info) {
        if (!info.unused()) {
            final String blocked = getString(R.string.workflow_libs_remove_blocked,
                    info.references());
            Toast.makeText(this, blocked, Toast.LENGTH_LONG).show();
            status.setText(blocked);
            return;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(getString(R.string.workflow_libs_actions_title, info.desc(),
                        info.name()))
                .setMessage(getString(R.string.workflow_libs_remove_confirm, info.desc(),
                        info.name()))
                .setPositiveButton(R.string.workflow_libs_remove, (dialog, which) -> {
                    try {
                        final CircProject edited = ProjectLibraryManager.removeLibrary(
                                project, info.name());
                        if (applyEdit(edited, getString(R.string.editor_hist_library))) {
                            final String done = getString(R.string.workflow_libs_remove_done,
                                    info.desc());
                            status.setText(done);
                            Toast.makeText(this, done, Toast.LENGTH_SHORT).show();
                        }
                    } catch (RuntimeException error) {
                        showWorkflowError(error);
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void showAddLibraryDialog() {
        if (project == null) {
            return;
        }
        final List<String> canonical = ProjectLibraryManager.canonicalLibraries();
        final String[] labels = new String[canonical.size()];
        for (int i = 0; i < canonical.size(); i++) {
            final String name = canonical.get(i);
            boolean exists = false;
            for (final CircProject.Library library : project.libraries()) {
                if (name.equals(CircProjectEditor.canonicalLibrary(library.desc()))
                        || name.equals(CircProjectEditor.canonicalLibrary(library.name()))) {
                    exists = true;
                    break;
                }
            }
            labels[i] = exists ? getString(R.string.workflow_libs_add_exists, name) : name;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.workflow_libs_add_title, "Choose a standard library to add"))
                .setItems(labels, (dialog, which) -> {
                    try {
                        final String id = ProjectLibraryManager.nextLibraryId(project);
                        final CircProject edited = ProjectLibraryManager.addLibrary(project,
                                canonical.get(which));
                        if (applyEdit(edited, getString(R.string.editor_hist_library))) {
                            final String done = getString(R.string.workflow_libs_add_done,
                                    canonical.get(which), id);
                            status.setText(done);
                            Toast.makeText(this, done, Toast.LENGTH_SHORT).show();
                        }
                    } catch (RuntimeException error) {
                        showWorkflowError(error);
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void showSetMainCircuitDialog() {
        if (project == null || project.circuits().isEmpty()) {
            Toast.makeText(this, R.string.workflow_tree_empty, Toast.LENGTH_SHORT).show();
            return;
        }
        final String[] names = new String[project.circuits().size()];
        for (int i = 0; i < names.length; i++) {
            final String name = project.circuits().get(i).name();
            names[i] = name.equals(project.mainCircuitName())
                    ? name + " " + getString(R.string.workflow_tree_mark_main) : name;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.workflow_libs_set_main_title, "Set main circuit"))
                .setItems(names, (dialog, which) -> {
                    final String name = project.circuits().get(which).name();
                    try {
                        final CircProject edited = ProjectLibraryManager.setMainCircuit(
                                project, name);
                        if (applyEdit(edited, getString(R.string.editor_hist_library))) {
                            final String done = getString(R.string.workflow_libs_set_main_done,
                                    name);
                            status.setText(done);
                            Toast.makeText(this, done, Toast.LENGTH_SHORT).show();
                        }
                    } catch (RuntimeException error) {
                        showWorkflowError(error);
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void showWorkflowError(Throwable error) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        final String text = PreferenceApplier.tr(this, preferences,
                getString(R.string.workflow_libs_error, message),
                "Library operation failed: " + message);
        status.setText(text);
        Toast.makeText(this, text, Toast.LENGTH_LONG).show();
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
        if (!userChangedSpeed) {
            applyPreferenceSpeed();
        }
        history = new CircEditHistory(loaded);
        historyLog.clear();
        selectedIndices = new int[0];
        selectedWireIndex = -1;
        editTool = CircDocumentView.EditTool.SELECT;
        hasWireDrawStart = false;
        hasWireTapPoint = false;
        diagnosticWireIndices = new int[0];
        wireDiagnosticNote = "";
        pendingPlacement = null;
        canvas.setPlacementMode(false);
        canvas.setEditTool(editTool);
        canvas.setCircuit(selected);
        canvas.setEditMode(editMode);
        canvas.setSelection(selectedIndices);
        canvas.setSelectedWireIndex(-1);
        canvas.setDiagnosticWireIndices(diagnosticWireIndices);
        canvas.setPendingWireStart(null, null);
        hierarchyRoot = null;
        hierarchyScope = null;
        hierarchyRootCircuit = "";
        recompute();
        updateRunControls();
        updateEditUi();
        updateSaveStatusUi();
        if (hierarchyOpen) {
            refreshHierarchyPanel();
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Hierarchy / subcircuit scope navigation (read-only inspection)

    private void toggleHierarchyPanel() {
        hierarchyOpen = !hierarchyOpen;
        if (hierarchyPanel != null) {
            hierarchyPanel.setVisibility(hierarchyOpen ? View.VISIBLE : View.GONE);
        }
        if (hierarchyOpen) {
            hierarchyRoot = null;
            hierarchyScope = null;
            hierarchyRootCircuit = "";
            refreshHierarchyPanel();
        }
    }

    private void exitHierarchyScope(boolean toTop) {
        if (hierarchyRoot == null) {
            return;
        }
        if (toTop || hierarchyScope == null || hierarchyScope.parent == null) {
            hierarchyScope = hierarchyRoot;
        } else {
            hierarchyScope = hierarchyScope.parent;
        }
        refreshHierarchyPanel();
    }

    private void resetHierarchyForProject() {
        hierarchyRoot = null;
        hierarchyScope = null;
        hierarchyRootCircuit = "";
    }

    private void refreshHierarchyPanel() {
        if (!hierarchyOpen || hierarchyRows == null || hierarchyBreadcrumb == null) {
            return;
        }
        hierarchyRows.removeAllViews();
        if (project == null || circuit == null) {
            hierarchyBreadcrumb.setText(R.string.hierarchy_empty);
            if (hierarchyReadonly != null) {
                hierarchyReadonly.setVisibility(View.GONE);
            }
            addHierarchyRow(getString(R.string.hierarchy_empty),
                    getResources().getColor(R.color.text_secondary), 4, null);
            return;
        }
        final String rootName = circuit.name();
        if (hierarchyRoot == null || !rootName.equals(hierarchyRootCircuit)) {
            hierarchyRoot = HierarchyModel.buildTree(project, rootName);
            hierarchyRootCircuit = rootName;
            hierarchyScope = hierarchyRoot;
        }
        if (hierarchyRoot == null) {
            hierarchyBreadcrumb.setText(R.string.hierarchy_empty);
            if (hierarchyReadonly != null) {
                hierarchyReadonly.setVisibility(View.GONE);
            }
            addHierarchyRow(getString(R.string.hierarchy_empty),
                    getResources().getColor(R.color.text_secondary), 4, null);
            return;
        }
        if (hierarchyScope == null) {
            hierarchyScope = hierarchyRoot;
        }
        final HierarchyModel.Node resolved =
                HierarchyModel.findByKey(hierarchyRoot, hierarchyScope.key);
        hierarchyScope = resolved != null ? resolved : hierarchyRoot;
        hierarchyBreadcrumb.setText(getString(R.string.hierarchy_breadcrumb,
                hierarchyScope.path));
        if (hierarchyReadonly != null) {
            hierarchyReadonly.setVisibility(hierarchyScope.root ? View.GONE : View.VISIBLE);
        }
        final List<HierarchyModel.Node> nodes = HierarchyModel.flatten(hierarchyRoot);
        final int rowLimit = Math.min(nodes.size(), 140);
        for (int i = 0; i < rowLimit; i++) {
            final HierarchyModel.Node node = nodes.get(i);
            final boolean current = node == hierarchyScope;
            final String mark = (current ? getString(R.string.hierarchy_mark_current) : "")
                    + (node.cyclic ? getString(R.string.hierarchy_mark_cycle) : "")
                    + (node.missing ? getString(R.string.hierarchy_mark_missing) : "");
            final String summary = HierarchyModel.summary(project, node, mapping, simulation);
            final String text = node.root
                    ? getString(R.string.hierarchy_node_row_root, mark, node.label,
                            node.circuitName, summary)
                    : getString(R.string.hierarchy_node_row, mark, node.label,
                            node.circuitName, String.valueOf(node.instanceIndex), summary);
            final int color = current
                    ? getResources().getColor(R.color.accent)
                    : (node.cyclic || node.missing
                            ? getResources().getColor(R.color.signal_x)
                            : getResources().getColor(R.color.text_primary));
            addHierarchyRow(text, color, 4 + node.depth * 14, () -> {
                hierarchyScope = node;
                refreshHierarchyPanel();
            });
        }
        if (nodes.size() > rowLimit) {
            addHierarchyRow(getString(R.string.hierarchy_empty) + " (+"
                    + (nodes.size() - rowLimit) + ")", getResources().getColor(
                            R.color.text_secondary), 4, null);
        }
        addHierarchyRow(getString(R.string.hierarchy_detail_header),
                getResources().getColor(R.color.accent), 4, null);
        final List<String> detailLines = HierarchyModel.scopeLines(project, hierarchyScope,
                mapping, simulation);
        for (final String line : detailLines) {
            addHierarchyRow(line, getResources().getColor(R.color.text_secondary), 6, null);
        }
        addHierarchyRow(getString(R.string.annotation_poke_header),
                getResources().getColor(R.color.accent), 4, null);
        final List<CircPokeSupport.Target> pokeTargets =
                CircPokeSupport.collectScopeTargets(project, mapping, hierarchyScope);
        if (pokeTargets.isEmpty()) {
            addHierarchyRow(getString(R.string.annotation_poke_empty),
                    getResources().getColor(R.color.text_secondary), 6, null);
        } else {
            final CircProject.Circuit scopeCircuit = project.circuit(hierarchyScope.circuitName);
            for (final CircPokeSupport.Target target : pokeTargets) {
                final String value = CircPokeSupport.describe(mapping, target, simulation);
                final String rowText = getString(R.string.annotation_poke_row,
                        target.label(), value.isEmpty() ? "-" : value);
                addHierarchyRow(rowText, getResources().getColor(R.color.accent), 6, () -> {
                    if (scopeCircuit == null || target.componentIndex() < 0
                            || target.componentIndex() >= scopeCircuit.components().size()) {
                        return;
                    }
                    applyPoke(target.mappedId(),
                            scopeCircuit.components().get(target.componentIndex()));
                });
            }
        }
    }

    private void applyPoke(String mappedId, CircProject.Component component) {
        final CircPokeSupport.Result result =
                CircPokeSupport.poke(mapping, mappedId, component);
        if (result.changed() && timedSimulation != null) {
            recompute();
        }
        if (hierarchyOpen) {
            refreshHierarchyPanel();
        }
        Toast.makeText(this, result.message(), Toast.LENGTH_SHORT).show();
    }

    private void showSubcircuitPokeDialog(int instanceIndex, CircProject.Component instance) {
        if (project == null || circuit == null || mapping == null) {
            return;
        }
        final List<CircPokeSupport.Target> targets = CircPokeSupport.collectInstanceTargets(
                project, mapping, instance, instanceIndex);
        if (targets.isEmpty()) {
            Toast.makeText(this, R.string.annotation_instance_empty, Toast.LENGTH_LONG).show();
            return;
        }
        final CircProject.Circuit definition = project.circuit(instance.name());
        if (definition == null) {
            return;
        }
        final String[] labels = new String[targets.size()];
        for (int i = 0; i < targets.size(); i++) {
            final CircPokeSupport.Target target = targets.get(i);
            final String value = CircPokeSupport.describe(mapping, target, simulation);
            labels[i] = target.label() + (value.isEmpty() ? "" : " = " + value);
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(getString(R.string.annotation_instance_title, instance.name()))
                .setItems(labels, (dialog, which) -> {
                    final CircPokeSupport.Target target = targets.get(which);
                    if (target.componentIndex() >= 0
                            && target.componentIndex() < definition.components().size()) {
                        applyPoke(target.mappedId(),
                                definition.components().get(target.componentIndex()));
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    // ---- Canvas annotations (upstream Base Text/Image components) ----

    private void addTextAnnotation() {
        if (!editMode || project == null || circuit == null || history == null) {
            Toast.makeText(this, R.string.annotation_needs_edit_mode, Toast.LENGTH_SHORT).show();
            return;
        }
        final float[] center = canvas.viewportCenterWorld();
        final int x = snapGrid(center[0]);
        final int y = snapGrid(center[1]);
        final LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        final int padding = dp(16);
        form.setPadding(padding, dp(8), padding, 0);
        final EditText textInput = new EditText(this);
        final EditText fontInput = new EditText(this);
        final EditText colorInput = new EditText(this);
        final EditText halignInput = new EditText(this);
        final EditText valignInput = new EditText(this);
        textInput.setText("Text");
        fontInput.setText("SansSerif plain 12");
        colorInput.setText(CircAnnotations.DEFAULT_COLOR);
        halignInput.setText(CircAnnotations.DEFAULT_HALIGN);
        valignInput.setText(CircAnnotations.DEFAULT_VALIGN);
        addLabeledField(form, getString(R.string.annotation_field_text), textInput);
        addLabeledField(form, getString(R.string.annotation_field_font), fontInput);
        addLabeledField(form, getString(R.string.annotation_field_color), colorInput);
        addLabeledField(form, getString(R.string.annotation_field_halign), halignInput);
        addLabeledField(form, getString(R.string.annotation_field_valign), valignInput);
        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.annotation_dialog_text_title)
                .setView(new ScrollView(this) {{ addView(form); }})
                .setPositiveButton(R.string.dialog_confirm, null)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        dialog.setOnShowListener(shown -> {
            PreferenceApplier.themeDialog(dialog, preferences);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(view -> {
                    final String color = colorInput.getText().toString();
                    if (!CircAnnotations.isValidColor(color)) {
                        Toast.makeText(this, R.string.annotation_invalid_color,
                                Toast.LENGTH_SHORT).show();
                        return;
                    }
                    final Map<String, String> attributes = CircAnnotations.textAttributes(
                            textInput.getText().toString(), fontInput.getText().toString(),
                            color, halignInput.getText().toString(),
                            valignInput.getText().toString());
                    final CircProject edited;
                    try {
                        edited = CircProjectEditor.addComponent(project, circuit.name(),
                                CircAnnotations.LIBRARY, CircAnnotations.TEXT, x, y, attributes);
                    } catch (RuntimeException error) {
                        showEditError(error);
                        return;
                    }
                    dialog.dismiss();
                    if (applyEdit(edited, getString(R.string.annotation_hist_add_text))) {
                        selectedIndices = new int[] {circuit.components().size() - 1};
                        canvas.setSelection(selectedIndices);
                        updateEditUi();
                        Toast.makeText(this, getString(R.string.annotation_added,
                                CircAnnotations.TEXT), Toast.LENGTH_SHORT).show();
                    }
                });
        });
        dialog.show();
    }

    private void addImageAnnotation() {
        if (!editMode || project == null || circuit == null || history == null) {
            Toast.makeText(this, R.string.annotation_needs_edit_mode, Toast.LENGTH_SHORT).show();
            return;
        }
        final float[] center = canvas.viewportCenterWorld();
        final int x = snapGrid(center[0]);
        final int y = snapGrid(center[1]);
        final LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        final int padding = dp(16);
        form.setPadding(padding, dp(8), padding, 0);
        final EditText sourceInput = new EditText(this);
        final EditText widthInput = new EditText(this);
        final EditText heightInput = new EditText(this);
        final EditText scaleInput = new EditText(this);
        sourceInput.setHint(R.string.annotation_field_image_source);
        widthInput.setText("80");
        heightInput.setText("60");
        scaleInput.setText(CircAnnotations.DEFAULT_SCALE);
        addLabeledField(form, getString(R.string.annotation_field_image_source), sourceInput);
        addLabeledField(form, getString(R.string.annotation_field_image_width), widthInput);
        addLabeledField(form, getString(R.string.annotation_field_image_height), heightInput);
        addLabeledField(form, getString(R.string.annotation_field_image_scale), scaleInput);
        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.annotation_dialog_image_title)
                .setView(new ScrollView(this) {{ addView(form); }})
                .setPositiveButton(R.string.dialog_confirm, null)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        dialog.setOnShowListener(shown -> {
            PreferenceApplier.themeDialog(dialog, preferences);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(view -> {
                    final int width = parseAnnotationDimension(widthInput.getText().toString());
                    final int height = parseAnnotationDimension(heightInput.getText().toString());
                    if (width < 1 || height < 1) {
                        Toast.makeText(this, R.string.annotation_invalid_size,
                                Toast.LENGTH_SHORT).show();
                        return;
                    }
                    final Map<String, String> attributes = CircAnnotations.imageAttributes(
                            sourceInput.getText().toString(), width, height,
                            scaleInput.getText().toString());
                    final CircProject edited;
                    try {
                        edited = CircProjectEditor.addComponent(project, circuit.name(),
                                CircAnnotations.LIBRARY, CircAnnotations.IMAGE, x, y, attributes);
                    } catch (RuntimeException error) {
                        showEditError(error);
                        return;
                    }
                    dialog.dismiss();
                    if (applyEdit(edited, getString(R.string.annotation_hist_add_image))) {
                        selectedIndices = new int[] {circuit.components().size() - 1};
                        canvas.setSelection(selectedIndices);
                        updateEditUi();
                        Toast.makeText(this, getString(R.string.annotation_added,
                                CircAnnotations.IMAGE), Toast.LENGTH_SHORT).show();
                    }
                });
        });
        dialog.show();
    }

    private static int parseAnnotationDimension(String raw) {
        try {
            final int value = Integer.parseInt(raw == null ? "" : raw.trim());
            return value >= 1 && value <= 4096 ? value : -1;
        } catch (NumberFormatException ignored) {
            return -1;
        }
    }

    private void editAnnotationProperties(int index, CircProject.Component component) {
        if (project == null || circuit == null) {
            return;
        }
        final LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        final int padding = dp(16);
        form.setPadding(padding, dp(8), padding, 0);
        final boolean isText = CircAnnotations.isText(component);
        final EditText firstInput = new EditText(this);
        final EditText secondInput = new EditText(this);
        final EditText thirdInput = new EditText(this);
        final EditText fourthInput = new EditText(this);
        final EditText fifthInput = new EditText(this);
        if (isText) {
            final String text = component.attribute("text");
            final String font = component.attribute("font");
            final String color = component.attribute("color");
            final String halign = component.attribute("halign");
            final String valign = component.attribute("valign");
            firstInput.setText(text == null ? "" : text);
            secondInput.setText(font == null ? "SansSerif plain 12" : font);
            thirdInput.setText(color == null ? CircAnnotations.DEFAULT_COLOR : color);
            fourthInput.setText(halign == null ? CircAnnotations.DEFAULT_HALIGN : halign);
            fifthInput.setText(valign == null ? CircAnnotations.DEFAULT_VALIGN : valign);
            addLabeledField(form, getString(R.string.annotation_field_text), firstInput);
            addLabeledField(form, getString(R.string.annotation_field_font), secondInput);
            addLabeledField(form, getString(R.string.annotation_field_color), thirdInput);
            addLabeledField(form, getString(R.string.annotation_field_halign), fourthInput);
            addLabeledField(form, getString(R.string.annotation_field_valign), fifthInput);
        } else {
            final String source = component.attribute("image");
            firstInput.setText(source == null ? "" : source);
            secondInput.setText(String.valueOf(CircAnnotations.imageWidth(component)));
            thirdInput.setText(String.valueOf(CircAnnotations.imageHeight(component)));
            fourthInput.setText(CircAnnotations.normalizeScale(component.attribute("scale")));
            addLabeledField(form, getString(R.string.annotation_field_image_source), firstInput);
            addLabeledField(form, getString(R.string.annotation_field_image_width), secondInput);
            addLabeledField(form, getString(R.string.annotation_field_image_height), thirdInput);
            addLabeledField(form, getString(R.string.annotation_field_image_scale), fourthInput);
        }
        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(isText ? R.string.annotation_dialog_text_title
                        : R.string.annotation_dialog_image_title)
                .setView(new ScrollView(this) {{ addView(form); }})
                .setPositiveButton(R.string.dialog_confirm, null)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        dialog.setOnShowListener(shown -> {
            PreferenceApplier.themeDialog(dialog, preferences);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(view -> {
                    final Map<String, String> updates;
                    if (isText) {
                        final String color = thirdInput.getText().toString();
                        if (!CircAnnotations.isValidColor(color)) {
                            Toast.makeText(this, R.string.annotation_invalid_color,
                                    Toast.LENGTH_SHORT).show();
                            return;
                        }
                        updates = CircAnnotations.textAttributes(
                                firstInput.getText().toString(),
                                secondInput.getText().toString(), color,
                                fourthInput.getText().toString(),
                                fifthInput.getText().toString());
                    } else {
                        final int width = parseAnnotationDimension(
                                secondInput.getText().toString());
                        final int height = parseAnnotationDimension(
                                thirdInput.getText().toString());
                        if (width < 1 || height < 1) {
                            Toast.makeText(this, R.string.annotation_invalid_size,
                                    Toast.LENGTH_SHORT).show();
                            return;
                        }
                        updates = CircAnnotations.imageAttributes(
                                firstInput.getText().toString(), width, height,
                                fourthInput.getText().toString());
                    }
                    final CircProject edited;
                    try {
                        edited = CircProjectEditor.updateAttributes(project, circuit.name(),
                                index, updates);
                    } catch (RuntimeException error) {
                        showEditError(error);
                        return;
                    }
                    dialog.dismiss();
                    if (applyEdit(edited, getString(R.string.editor_hist_edit_properties))) {
                        Toast.makeText(this, R.string.annotation_updated,
                                Toast.LENGTH_SHORT).show();
                    }
                });
        });
        dialog.show();
    }

    private void addHierarchyRow(String text, int color, int paddingLeftDp, Runnable onClick) {
        final TextView row = new TextView(this);
        row.setText(text);
        row.setTextColor(color);
        row.setTextSize(12f);
        row.setPaddingRelative(dp(paddingLeftDp), dp(6), dp(4), dp(6));
        if (onClick != null) {
            row.setClickable(true);
            row.setBackgroundResource(android.R.drawable.list_selector_background);
            row.setOnClickListener(view -> onClick.run());
        }
        hierarchyRows.addView(row, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    // ---------------------------------------------------------------------------------------------
    // Editing

    private void toggleEditMode() {
        editMode = !editMode;
        if (!editMode) {
            pendingPlacement = null;
            canvas.setPlacementMode(false);
            editTool = CircDocumentView.EditTool.SELECT;
            selectedIndices = new int[0];
            selectedWireIndex = -1;
            clearWireDrawStart();
            hasWireTapPoint = false;
            diagnosticWireIndices = new int[0];
            wireDiagnosticNote = "";
        }
        canvas.setEditTool(editTool);
        canvas.setEditMode(editMode);
        canvas.setSelection(selectedIndices);
        canvas.setSelectedWireIndex(selectedWireIndex);
        canvas.setDiagnosticWireIndices(diagnosticWireIndices);
        updateEditUi();
    }

    private void toggleMultiSelectTool() {
        if (!editMode || project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        editTool = editTool == CircDocumentView.EditTool.MULTI
                ? CircDocumentView.EditTool.SELECT : CircDocumentView.EditTool.MULTI;
        applyEditTool();
    }

    private void toggleWireTool() {
        if (!editMode || project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        editTool = editTool == CircDocumentView.EditTool.WIRE
                ? CircDocumentView.EditTool.SELECT : CircDocumentView.EditTool.WIRE;
        applyEditTool();
    }

    private void applyEditTool() {
        pendingPlacement = null;
        canvas.setPlacementMode(false);
        clearWireDrawStart();
        hasWireTapPoint = false;
        if (editTool == CircDocumentView.EditTool.WIRE) {
            selectedIndices = new int[0];
            canvas.setSelection(selectedIndices);
        } else {
            selectedWireIndex = -1;
            canvas.setSelectedWireIndex(-1);
        }
        canvas.setEditTool(editTool);
        updateEditUi();
    }

    private void setSelection(int[] indices) {
        selectedIndices = circuit == null ? new int[0]
                : CircSelectionOps.sanitizeSelection(circuit.components().size(), indices);
        canvas.setSelection(selectedIndices);
        updateEditUi();
    }

    private void clearSelection() {
        selectedIndices = new int[0];
        canvas.setSelection(selectedIndices);
    }

    private int[] normalizedSelection() {
        if (circuit == null) {
            return new int[0];
        }
        return CircSelectionOps.sanitizeSelection(circuit.components().size(), selectedIndices);
    }

    private void clearWireDrawStart() {
        hasWireDrawStart = false;
        canvas.setPendingWireStart(null, null);
    }

    private void clearDiagnostics() {
        diagnosticWireIndices = new int[0];
        wireDiagnosticNote = "";
        canvas.setDiagnosticWireIndices(diagnosticWireIndices);
    }

    private void refreshCanvasState() {
        canvas.setCircuitKeepViewport(circuit);
        canvas.setSelection(selectedIndices);
        canvas.setSelectedWireIndex(selectedWireIndex);
        canvas.setDiagnosticWireIndices(diagnosticWireIndices);
        canvas.setPendingWireStart(hasWireDrawStart ? wireDrawStartX : null,
                hasWireDrawStart ? wireDrawStartY : null);
    }

    @Override
    public void onComponentSelected(int index, CircProject.Component component) {
        if (!editMode || circuit == null || index < 0
                || index >= circuit.components().size()) {
            return;
        }
        selectedWireIndex = -1;
        canvas.setSelectedWireIndex(-1);
        selectedIndices = new int[] {index};
        canvas.setSelection(selectedIndices);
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
            selectedIndices = new int[] {index};
            refreshCanvasState();
            updateEditUi();
            return;
        }
        if (applyEdit(edited, getString(R.string.editor_hist_move_component))) {
            selectedIndices = new int[] {index};
            canvas.setSelection(selectedIndices);
            updateEditUi();
        }
    }

    @Override
    public void onSelectionMoved(int[] indices, int dx, int dy) {
        if (!editMode || project == null || circuit == null || history == null) {
            return;
        }
        final int[] selection = CircSelectionOps.sanitizeSelection(
                circuit.components().size(), indices);
        if (selection.length == 0 || (dx == 0 && dy == 0)) {
            return;
        }
        final CircSelectionOps.TransformResult result;
        try {
            result = CircSelectionOps.moveSelection(project, circuit.name(), selection, dx, dy);
        } catch (RuntimeException error) {
            showEditError(error);
            refreshCanvasState();
            return;
        }
        if (result.movedComponents() == 0 || result.project() == project) {
            refreshCanvasState();
            return;
        }
        selectedIndices = selection;
        if (!applyEdit(result.project(), getString(R.string.editor_hist_move_component))) {
            refreshCanvasState();
        }
        updateEditUi();
    }

    @Override
    public void onMultiSelectTapped(int index) {
        if (!editMode || circuit == null) {
            return;
        }
        if (index < 0 || index >= circuit.components().size()) {
            clearSelection();
            updateEditUi();
            return;
        }
        final Set<Integer> next = new TreeSet<>();
        for (final int existing : normalizedSelection()) {
            next.add(existing);
        }
        if (!next.remove(index)) {
            next.add(index);
        }
        final int[] result = new int[next.size()];
        int cursor = 0;
        for (final int value : next) {
            result[cursor++] = value;
        }
        selectedWireIndex = -1;
        canvas.setSelectedWireIndex(-1);
        setSelection(result);
    }

    @Override
    public void onBoxSelection(int[] indices) {
        if (!editMode || circuit == null) {
            return;
        }
        selectedWireIndex = -1;
        canvas.setSelectedWireIndex(-1);
        setSelection(indices);
    }

    @Override
    public void onCanvasTapped(float worldX, float worldY) {
        if (!editMode || project == null || circuit == null || history == null) {
            return;
        }
        if (pendingPlacement == null) {
            selectedWireIndex = -1;
            canvas.setSelectedWireIndex(-1);
            clearSelection();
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
        if (applyEdit(edited, getString(R.string.editor_hist_add_component))) {
            selectedIndices = new int[] {circuit.components().size() - 1};
            canvas.setSelection(selectedIndices);
            pendingPlacement = null;
            canvas.setPlacementMode(false);
            updateEditUi();
            Toast.makeText(this, getString(R.string.circ_place_done, item.name()),
                    Toast.LENGTH_SHORT).show();
        }
    }

    @Override
    public void onWireTapped(int index, float worldX, float worldY) {
        if (!editMode || project == null || circuit == null || history == null) {
            return;
        }
        if (index < 0 || index >= circuit.wires().size()) {
            return;
        }
        selectedIndices = new int[0];
        canvas.setSelection(selectedIndices);
        selectedWireIndex = index;
        canvas.setSelectedWireIndex(index);
        lastWireTapWorldX = worldX;
        lastWireTapWorldY = worldY;
        hasWireTapPoint = true;
        clearWireDrawStart();
        updateEditUi();
        final var wire = circuit.wires().get(index);
        Toast.makeText(this, getString(R.string.circ_wire_selected_toast, index,
                WireEdit.formatPoint(wire.from()), WireEdit.formatPoint(wire.to())),
                Toast.LENGTH_SHORT).show();
    }

    @Override
    public void onWireCanvasTapped(float worldX, float worldY) {
        if (!editMode || project == null || circuit == null || history == null) {
            return;
        }
        if (editTool != CircDocumentView.EditTool.WIRE) {
            return;
        }
        final int x = snapGrid(worldX);
        final int y = snapGrid(worldY);
        if (hasWireDrawStart) {
            if (x == wireDrawStartX && y == wireDrawStartY) {
                clearWireDrawStart();
                updateEditUi();
                Toast.makeText(this, R.string.circ_wire_start_cancelled,
                        Toast.LENGTH_SHORT).show();
                return;
            }
            final CircProject.Point from = new CircProject.Point(wireDrawStartX, wireDrawStartY);
            final CircProject.Point to = new CircProject.Point(x, y);
            if (!WireEdit.isOrthogonal(from, to)) {
                Toast.makeText(this, R.string.circ_wire_must_be_orthogonal,
                        Toast.LENGTH_SHORT).show();
                return;
            }
            final CircProject edited;
            try {
                edited = CircProjectEditor.addWire(project, circuit.name(), from, to);
            } catch (RuntimeException error) {
                showEditError(error);
                return;
            }
            if (applyEdit(edited, getString(R.string.editor_hist_add_wire))) {
                clearWireDrawStart();
                selectedIndices = new int[0];
                canvas.setSelection(selectedIndices);
                selectedWireIndex = circuit.wires().size() - 1;
                canvas.setSelectedWireIndex(selectedWireIndex);
                updateEditUi();
                Toast.makeText(this, getString(R.string.circ_wire_added_toast),
                        Toast.LENGTH_SHORT).show();
            }
            return;
        }
        if (selectedWireIndex >= 0) {
            selectedWireIndex = -1;
            canvas.setSelectedWireIndex(-1);
            updateEditUi();
            return;
        }
        hasWireDrawStart = true;
        wireDrawStartX = x;
        wireDrawStartY = y;
        canvas.setPendingWireStart(x, y);
        updateEditUi();
        Toast.makeText(this, getString(R.string.circ_wire_start_set, x, y),
                Toast.LENGTH_SHORT).show();
    }

    @Override
    public void onWireEndpointMoved(int index, boolean moveFrom, int newX, int newY) {
        if (!editMode || project == null || circuit == null || history == null) {
            return;
        }
        if (index < 0 || index >= circuit.wires().size()) {
            refreshCanvasState();
            return;
        }
        final CircProject.Wire wire = circuit.wires().get(index);
        final CircProject.Point oldPoint = moveFrom ? wire.from() : wire.to();
        final CircProject.Point newPoint = new CircProject.Point(newX, newY);
        if (WireEdit.pointEquals(oldPoint, newPoint)) {
            refreshCanvasState();
            return;
        }
        int sharedEndpoints = 0;
        for (final var other : circuit.wires()) {
            if (WireEdit.pointEquals(other.from(), oldPoint)
                    || WireEdit.pointEquals(other.to(), oldPoint)) {
                sharedEndpoints++;
            }
        }
        final CircProject edited;
        try {
            if (sharedEndpoints > 1) {
                edited = CircProjectEditor.moveWireVertex(project, circuit.name(),
                        oldPoint, newPoint);
            } else {
                edited = CircProjectEditor.moveWireEndpoint(project, circuit.name(),
                        index, moveFrom, newPoint);
            }
        } catch (RuntimeException error) {
            showEditError(error);
            refreshCanvasState();
            return;
        }
        if (edited == project) {
            refreshCanvasState();
            return;
        }
        selectedIndices = new int[0];
        selectedWireIndex = index;
        if (!applyEdit(edited, getString(R.string.editor_hist_move_wire))) {
            refreshCanvasState();
        }
        updateEditUi();
    }

    private void deleteSelected() {
        if (!editMode || project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        if (editTool == CircDocumentView.EditTool.WIRE
                && selectedWireIndex >= 0 && selectedWireIndex < circuit.wires().size()) {
            final CircProject edited;
            try {
                edited = CircProjectEditor.deleteWire(project, circuit.name(),
                        selectedWireIndex);
            } catch (RuntimeException error) {
                showEditError(error);
                return;
            }
            selectedWireIndex = -1;
            selectedIndices = new int[0];
            canvas.setSelection(selectedIndices);
            canvas.setSelectedWireIndex(-1);
            if (applyEdit(edited, getString(R.string.editor_hist_delete_wire))) {
                Toast.makeText(this, R.string.circ_wire_deleted_toast,
                        Toast.LENGTH_SHORT).show();
                updateEditUi();
            }
            return;
        }
        if (!requireSelection()) {
            return;
        }
        final int[] selection = normalizedSelection();
        final CircProject edited;
        try {
            edited = CircSelectionOps.deleteSelection(project, circuit.name(), selection);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        selectedIndices = new int[0];
        if (applyEdit(edited, getString(R.string.editor_hist_delete_component))) {
            canvas.setSelection(selectedIndices);
            updateEditUi();
        }
    }

    private void rotateSelected() {
        if (!requireSelection()) {
            return;
        }
        final int[] selection = normalizedSelection();
        final CircProject edited;
        try {
            edited = CircSelectionOps.rotateSelection(project, circuit.name(), selection);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (applyEdit(edited, getString(R.string.editor_hist_rotate_component))) {
            updateEditUi();
        }
    }

    private void showAlignDialog() {
        if (!editMode || project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final int[] selection = normalizedSelection();
        if (selection.length < 2) {
            Toast.makeText(this, R.string.circ_align_need_two, Toast.LENGTH_SHORT).show();
            return;
        }
        final String[] items = new String[] {
                getString(R.string.circ_align_left),
                getString(R.string.circ_align_right),
                getString(R.string.circ_align_top),
                getString(R.string.circ_align_bottom),
                getString(R.string.circ_align_center_h),
                getString(R.string.circ_align_center_v),
                getString(R.string.circ_distribute_h),
                getString(R.string.circ_distribute_v)
        };
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_align_title, "Align and distribute"))
                .setItems(items, (dialog, which) -> {
                    switch (which) {
                        case 0 -> applyAlign(selection, CircSelectionOps.AlignMode.LEFT);
                        case 1 -> applyAlign(selection, CircSelectionOps.AlignMode.RIGHT);
                        case 2 -> applyAlign(selection, CircSelectionOps.AlignMode.TOP);
                        case 3 -> applyAlign(selection, CircSelectionOps.AlignMode.BOTTOM);
                        case 4 -> applyAlign(selection, CircSelectionOps.AlignMode.CENTER_H);
                        case 5 -> applyAlign(selection, CircSelectionOps.AlignMode.CENTER_V);
                        case 6 -> applyDistribute(selection,
                                CircSelectionOps.DistributeAxis.HORIZONTAL);
                        case 7 -> applyDistribute(selection,
                                CircSelectionOps.DistributeAxis.VERTICAL);
                        default -> {
                        }
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void applyAlign(int[] selection, CircSelectionOps.AlignMode mode) {
        if (project == null || circuit == null) {
            return;
        }
        final CircSelectionOps.TransformResult result;
        try {
            result = CircSelectionOps.alignSelection(project, circuit.name(), selection, mode);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (result.movedComponents() == 0 || result.project() == project) {
            Toast.makeText(this, R.string.circ_align_noop, Toast.LENGTH_SHORT).show();
            return;
        }
        selectedIndices = selection;
        if (applyEdit(result.project())) {
            Toast.makeText(this, getString(R.string.circ_align_done, result.movedComponents()),
                    Toast.LENGTH_SHORT).show();
            updateEditUi();
        }
    }

    private void applyDistribute(int[] selection, CircSelectionOps.DistributeAxis axis) {
        if (project == null || circuit == null) {
            return;
        }
        if (selection.length < 3) {
            Toast.makeText(this, R.string.circ_distribute_need_three, Toast.LENGTH_SHORT).show();
            return;
        }
        final CircSelectionOps.TransformResult result;
        try {
            result = CircSelectionOps.distributeSelection(project, circuit.name(),
                    selection, axis);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (result.movedComponents() == 0 || result.project() == project) {
            Toast.makeText(this, R.string.circ_align_noop, Toast.LENGTH_SHORT).show();
            return;
        }
        selectedIndices = selection;
        if (applyEdit(result.project())) {
            Toast.makeText(this, getString(R.string.circ_align_done, result.movedComponents()),
                    Toast.LENGTH_SHORT).show();
            updateEditUi();
        }
    }

    private void splitSelectedWire() {
        if (!editMode || project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        if (selectedWireIndex < 0 || selectedWireIndex >= circuit.wires().size()) {
            Toast.makeText(this, R.string.circ_wire_no_selection, Toast.LENGTH_SHORT).show();
            return;
        }
        final CircProject.Wire wire = circuit.wires().get(selectedWireIndex);
        CircProject.Point split = null;
        if (hasWireTapPoint) {
            final int tapX = snapGrid(lastWireTapWorldX);
            final int tapY = snapGrid(lastWireTapWorldY);
            final CircProject.Point candidate = wire.horizontal()
                    ? new CircProject.Point(tapX, wire.from().y())
                    : new CircProject.Point(wire.from().x(), tapY);
            if (WireEdit.isStrictlyInside(wire, candidate)) {
                split = candidate;
            }
        }
        if (split == null) {
            final CircProject.Point midpoint = wire.horizontal()
                    ? new CircProject.Point(
                            wire.from().x() + (wire.to().x() - wire.from().x()) / 2,
                            wire.from().y())
                    : new CircProject.Point(wire.from().x(),
                            wire.from().y() + (wire.to().y() - wire.from().y()) / 2);
            if (WireEdit.isStrictlyInside(wire, midpoint)) {
                split = midpoint;
            }
        }
        if (split == null) {
            Toast.makeText(this, R.string.circ_wire_too_short, Toast.LENGTH_SHORT).show();
            return;
        }
        final CircProject edited;
        try {
            edited = CircProjectEditor.addBendPoint(project, circuit.name(),
                    selectedWireIndex, split);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (edited == project) {
            return;
        }
        selectedIndices = new int[0];
        final int keptWire = selectedWireIndex;
        if (applyEdit(edited, getString(R.string.editor_hist_split_wire))) {
            selectedWireIndex = keptWire;
            canvas.setSelectedWireIndex(selectedWireIndex);
            updateEditUi();
            Toast.makeText(this, getString(R.string.circ_wire_split_done,
                    WireEdit.formatPoint(split)), Toast.LENGTH_SHORT).show();
        }
    }

    private void simplifyWires() {
        if (!editMode || project == null || circuit == null || history == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final int before = circuit.wires().size();
        final CircProject edited;
        try {
            edited = CircProjectEditor.simplifyCollinear(project, circuit.name());
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (edited == project) {
            Toast.makeText(this, R.string.circ_wire_simplify_none, Toast.LENGTH_SHORT).show();
            return;
        }
        selectedWireIndex = -1;
        hasWireTapPoint = false;
        if (applyEdit(edited, getString(R.string.editor_hist_simplify_wires))) {
            final int removed = Math.max(0, before - circuit.wires().size());
            Toast.makeText(this, getString(R.string.circ_wire_simplified, removed),
                    Toast.LENGTH_SHORT).show();
            updateEditUi();
        }
    }

    private void runWireDiagnostics() {
        if (project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final List<WireEdit.WireIssue> issues;
        try {
            issues = CircProjectEditor.diagnoseWires(project, circuit.name());
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (issues.isEmpty()) {
            clearDiagnostics();
            wireDiagnosticNote = getString(R.string.circ_wire_diag_clean);
            updateEditUi();
            Toast.makeText(this, R.string.circ_wire_diag_clean, Toast.LENGTH_SHORT).show();
            return;
        }
        final Set<Integer> wires = new TreeSet<>();
        for (final WireEdit.WireIssue issue : issues) {
            if (issue.firstWire() >= 0 && issue.firstWire() < circuit.wires().size()) {
                wires.add(issue.firstWire());
            }
            if (issue.secondWire() >= 0 && issue.secondWire() < circuit.wires().size()) {
                wires.add(issue.secondWire());
            }
        }
        diagnosticWireIndices = new int[wires.size()];
        int cursor = 0;
        for (final int wire : wires) {
            diagnosticWireIndices[cursor++] = wire;
        }
        canvas.setDiagnosticWireIndices(diagnosticWireIndices);
        wireDiagnosticNote = getString(R.string.circ_wire_diag_issues, issues.size(),
                diagnosticWireIndices.length);
        updateEditUi();
        Toast.makeText(this, getString(R.string.circ_wire_diag_toast, issues.size()),
                Toast.LENGTH_LONG).show();
        final StringBuilder details = new StringBuilder();
        final int limit = Math.min(issues.size(), 40);
        for (int i = 0; i < limit; i++) {
            if (i > 0) {
                details.append('\n');
            }
            details.append(issues.get(i).message());
        }
        if (issues.size() > limit) {
            details.append('\n').append(getString(R.string.circ_wire_diag_more,
                    issues.size() - limit));
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, getString(R.string.circ_wire_diag_title, issues.size()),
                        "Wire diagnostics (" + issues.size() + ")"))
                .setMessage(details.toString())
                .setPositiveButton(R.string.dialog_confirm, null)
                .show();
    }

    private void editSelectedProperties() {
        if (!requireSelection()) {
            return;
        }
        final int[] selection = normalizedSelection();
        if (selection.length > 1) {
            showBatchPropertiesDialog(selection);
            return;
        }
        final int index = selection[0];
        final CircProject.Component component = circuit.components().get(index);
        if (CircAnnotations.isAnnotation(component)) {
            editAnnotationProperties(index, component);
            return;
        }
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
        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, getString(R.string.circ_props_title, component.name()),
                        "Edit properties (" + component.name() + ")"))
                .setView(form)
                .setPositiveButton(R.string.dialog_confirm, null)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        dialog.setOnShowListener(shown -> {
            PreferenceApplier.themeDialog(dialog, preferences);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE)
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
                                index, updates);
                    } catch (RuntimeException error) {
                        showEditError(error);
                        return;
                    }
                    applyEdit(edited, getString(R.string.editor_hist_edit_properties));
                });
        });
        dialog.show();
    }

    private void showBatchPropertiesDialog(int[] selection) {
        final LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        final int padding = dp(16);
        form.setPadding(padding, dp(8), padding, 0);
        final EditText facingInput = new EditText(this);
        final EditText labelPrefixInput = new EditText(this);
        final EditText widthInput = new EditText(this);
        final EditText inputsInput = new EditText(this);
        facingInput.setHint(R.string.circ_prop_facing_optional);
        labelPrefixInput.setHint(R.string.circ_prop_label_prefix);
        widthInput.setHint(R.string.circ_prop_width_optional);
        inputsInput.setHint(R.string.circ_prop_inputs_optional);
        addLabeledField(form, getString(R.string.circ_prop_facing), facingInput);
        addLabeledField(form, getString(R.string.circ_prop_label_prefix_label),
                labelPrefixInput);
        addLabeledField(form, getString(R.string.circ_prop_width), widthInput);
        addLabeledField(form, getString(R.string.circ_prop_inputs), inputsInput);
        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences,
                        getString(R.string.circ_batch_props_title, selection.length),
                        "Batch edit properties (" + selection.length + " components)"))
                .setView(form)
                .setPositiveButton(R.string.dialog_confirm, null)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        dialog.setOnShowListener(shown -> {
            PreferenceApplier.themeDialog(dialog, preferences);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(view -> {
                    final String facing = facingInput.getText().toString()
                            .trim().toLowerCase(Locale.ROOT);
                    final String labelPrefix = labelPrefixInput.getText().toString();
                    final String width = widthInput.getText().toString().trim();
                    final String inputs = inputsInput.getText().toString().trim();
                    if (!facing.isEmpty() && !isValidFacing(facing)) {
                        Toast.makeText(this, R.string.circ_prop_invalid_facing,
                                Toast.LENGTH_SHORT).show();
                        return;
                    }
                    if (!isValidOptionalNumber(width) || !isValidOptionalNumber(inputs)) {
                        Toast.makeText(this, R.string.circ_prop_invalid_number,
                                Toast.LENGTH_SHORT).show();
                        return;
                    }
                    final CircSelectionOps.BatchEditOptions options =
                            new CircSelectionOps.BatchEditOptions(
                                    facing.isEmpty() ? null : facing,
                                    labelPrefix.isEmpty() ? null : labelPrefix,
                                    width.isEmpty() ? null : width,
                                    inputs.isEmpty() ? null : inputs);
                    dialog.dismiss();
                    if (options.equals(CircSelectionOps.BatchEditOptions.none())) {
                        return;
                    }
                    final CircSelectionOps.EditResult result;
                    try {
                        result = CircSelectionOps.batchEditSelection(project, circuit.name(),
                                selection, options);
                    } catch (RuntimeException error) {
                        showEditError(error);
                        return;
                    }
                    if (result.report().hasChanges()) {
                        if (applyEdit(result.project())) {
                            Toast.makeText(this,
                                    getString(R.string.circ_batch_props_done,
                                            result.report().changedComponents()),
                                    Toast.LENGTH_SHORT).show();
                        }
                    } else {
                        Toast.makeText(this, R.string.circ_batch_props_none,
                                Toast.LENGTH_SHORT).show();
                    }
                });
        });
        dialog.show();
    }

    private void openCatalog() {
        if (project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
        final CheckBox favoritesOnly = new CheckBox(this);
        favoritesOnly.setText(R.string.workflow_fav_filter);
        root.addView(favoritesOnly);
        final TextView favHint = new TextView(this);
        favHint.setText(R.string.workflow_fav_hint);
        favHint.setTextSize(11f);
        favHint.setTextColor(0xff94a3b8);
        root.addView(favHint);
        final ListView list = new ListView(this);
        root.addView(list, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(320)));
        final ArrayAdapter<String> adapter = new ArrayAdapter<>(this,
                android.R.layout.simple_list_item_1, new ArrayList<>());
        list.setAdapter(adapter);
        final var filtered = new ArrayList<CatalogItem>();
        final Runnable refresh = () -> {
            final String query = search.getText().toString().trim().toLowerCase(Locale.ROOT);
            final boolean onlyFav = favoritesOnly.isChecked();
            filtered.clear();
            adapter.clear();
            for (int pass = 0; pass < 2; pass++) {
                for (final CatalogItem item : catalog) {
                    final boolean favorite = favoritesStore.isFavorite(item.library(),
                            item.name());
                    if ((pass == 0) != favorite) {
                        continue;
                    }
                    if (onlyFav && !favorite) {
                        continue;
                    }
                    if (query.isEmpty()
                            || item.name().toLowerCase(Locale.ROOT).contains(query)
                            || item.library().toLowerCase(Locale.ROOT).contains(query)) {
                        filtered.add(item);
                        adapter.add((favorite ? getString(R.string.workflow_fav_star) : "")
                                + item.name() + " · " + item.library());
                    }
                }
            }
            if (filtered.isEmpty()) {
                adapter.add(getString(onlyFav && query.isEmpty()
                        ? R.string.workflow_fav_empty : R.string.circ_catalog_empty));
            }
        };
        favoritesOnly.setOnCheckedChangeListener((button, checked) -> refresh.run());
        list.setOnItemLongClickListener((parent, view, position, id) -> {
            if (position < 0 || position >= filtered.size()) {
                return false;
            }
            final CatalogItem item = filtered.get(position);
            final boolean added = favoritesStore.toggle(item.library(), item.name());
            final String message = getString(added
                    ? R.string.workflow_fav_added : R.string.workflow_fav_removed, item.name());
            Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
            refresh.run();
            return true;
        });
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
        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_catalog_title, "Choose component"))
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
        return applyEdit(edited, getString(R.string.editor_hist_edit));
    }

    private boolean applyEdit(CircProject edited, String historyLabel) {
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
        historyLog.record(historyLabel);
        project = edited;
        circuit = newCircuit;
        mapping = newMapping;
        final SimulationOptions.Config simOptions =
                CircSimulationOptionsStore.optionsFor(edited, circuitName);
        timedSimulation = new TimedSimulation(newMapping, simOptions);
        controller.attach(newMapping, timedSimulation);
        selectedIndices = CircSelectionOps.sanitizeSelection(
                circuit.components().size(), selectedIndices);
        if (selectedWireIndex >= circuit.wires().size()) {
            selectedWireIndex = -1;
        }
        diagnosticWireIndices = new int[0];
        wireDiagnosticNote = "";
        resetHierarchyForProject();
        canvas.setCircuitKeepViewport(circuit);
        canvas.setSelection(selectedIndices);
        canvas.setSelectedWireIndex(selectedWireIndex);
        canvas.setDiagnosticWireIndices(diagnosticWireIndices);
        recompute();
        updateRunControls();
        updateEditUi();
        markDraftEdited();
        if (hierarchyOpen) {
            refreshHierarchyPanel();
        }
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
            historyLog.undo();
        } else {
            history.redo();
            historyLog.redo();
        }
        project = target;
        circuit = newCircuit;
        mapping = newMapping;
        final SimulationOptions.Config simOptions =
                CircSimulationOptionsStore.optionsFor(target, circuitName);
        timedSimulation = new TimedSimulation(newMapping, simOptions);
        controller.attach(newMapping, timedSimulation);
        selectedIndices = CircSelectionOps.sanitizeSelection(
                circuit.components().size(), selectedIndices);
        if (selectedWireIndex >= circuit.wires().size()) {
            selectedWireIndex = -1;
        }
        diagnosticWireIndices = new int[0];
        wireDiagnosticNote = "";
        hasWireDrawStart = false;
        hasWireTapPoint = false;
        resetHierarchyForProject();
        canvas.setPendingWireStart(null, null);
        canvas.setCircuitKeepViewport(circuit);
        canvas.setSelection(selectedIndices);
        canvas.setSelectedWireIndex(selectedWireIndex);
        canvas.setDiagnosticWireIndices(diagnosticWireIndices);
        recompute();
        updateRunControls();
        updateEditUi();
        markDraftEdited();
        if (hierarchyOpen) {
            refreshHierarchyPanel();
        }
        if (restore.hasFailures()) {
            Toast.makeText(this, getString(R.string.circ_pin_restore_failed, restore.failed()),
                    Toast.LENGTH_LONG).show();
        }
    }

    private void bringSelectionToFront() {
        reorderSelection(true);
    }

    private void sendSelectionToBack() {
        reorderSelection(false);
    }

    private void reorderSelection(boolean front) {
        if (!editMode || project == null || circuit == null || history == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final int[] selection = normalizedSelection();
        if (selection.length == 0) {
            Toast.makeText(this, R.string.circ_no_selection, Toast.LENGTH_SHORT).show();
            return;
        }
        final CircZOrder.Result result;
        try {
            result = front
                    ? CircZOrder.bringToFront(project, circuit.name(), selection)
                    : CircZOrder.sendToBack(project, circuit.name(), selection);
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        if (!result.changed()) {
            return;
        }
        final String label = getString(front
                ? R.string.editor_hist_bring_front : R.string.editor_hist_send_back);
        if (applyEdit(result.project(), label)) {
            selectedIndices = result.selectedIndices();
            canvas.setSelection(selectedIndices);
            updateEditUi();
        }
    }

    private void showHistoryDialog() {
        if (project == null || circuit == null || history == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final List<String> undoLabels = historyLog.undoLabels();
        final List<String> redoLabels = historyLog.redoLabels();
        final ScrollView scroll = new ScrollView(this);
        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.editor_history_title, "Undo/redo history"))
                .setView(scroll)
                .setNeutralButton(R.string.editor_history_clear,
                        (d, which) -> confirmClearHistory())
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        final LinearLayout list = new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        final int pad = dp(12);
        list.setPadding(pad, dp(4), pad, dp(4));
        if (undoLabels.isEmpty() && redoLabels.isEmpty()) {
            final TextView empty = new TextView(this);
            empty.setText(R.string.editor_history_empty);
            empty.setTextColor(0xff94a3b8);
            empty.setTextSize(13);
            empty.setPadding(pad, pad, pad, pad);
            list.addView(empty);
        }
        if (!undoLabels.isEmpty()) {
            list.addView(historySectionHeader(getString(R.string.editor_history_undo_header)));
            for (int i = 0; i < undoLabels.size(); i++) {
                final int steps = i + 1;
                list.addView(historyRow(getString(R.string.editor_history_undo_row,
                        steps, undoLabels.get(i)), dialog,
                        () -> jumpHistory(steps, true)));
            }
        }
        if (!redoLabels.isEmpty()) {
            list.addView(historySectionHeader(getString(R.string.editor_history_redo_header)));
            for (int i = 0; i < redoLabels.size(); i++) {
                final int steps = i + 1;
                list.addView(historyRow(getString(R.string.editor_history_redo_row,
                        steps, redoLabels.get(i)), dialog,
                        () -> jumpHistory(steps, false)));
            }
        }
        scroll.addView(list, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        dialog.show();
        if (dialog.getWindow() != null) {
            final int maxHeight = (int) (getResources().getDisplayMetrics().heightPixels * 0.6f);
            dialog.getWindow().setLayout(
                    (int) (getResources().getDisplayMetrics().widthPixels * 0.9f), maxHeight);
        }
    }

    private TextView historySectionHeader(String text) {
        final TextView header = new TextView(this);
        header.setText(text);
        header.setTextColor(0xff7dd3fc);
        header.setTextSize(12);
        header.setPadding(dp(8), dp(10), dp(8), dp(4));
        return header;
    }

    private TextView historyRow(String text, AlertDialog dialog, Runnable action) {
        final TextView row = new TextView(this);
        row.setText(text);
        row.setTextColor(0xffe2e8f0);
        row.setTextSize(13);
        row.setPadding(dp(8), dp(10), dp(8), dp(10));
        row.setOnClickListener(view -> {
            dialog.dismiss();
            action.run();
        });
        return row;
    }

    private void jumpHistory(int steps, boolean undoing) {
        if (history == null) {
            return;
        }
        int done = 0;
        for (int i = 0; i < steps; i++) {
            if (undoing) {
                if (!history.canUndo()) {
                    break;
                }
                applyHistoryState(history.peekUndo(), true);
            } else {
                if (!history.canRedo()) {
                    break;
                }
                applyHistoryState(history.peekRedo(), false);
            }
            done++;
        }
        if (done > 0) {
            Toast.makeText(this, getString(R.string.editor_history_done, done),
                    Toast.LENGTH_SHORT).show();
        }
    }

    private void confirmClearHistory() {
        if (history == null) {
            return;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.editor_history_clear_title, "Clear edit history"))
                .setMessage(PreferenceApplier.tr(this, preferences, R.string.editor_history_clear_message,
                        "Undo/redo history will be cleared. The current circuit and auto-save state stay unchanged."))
                .setPositiveButton(R.string.editor_history_clear, (dialog, which) -> {
                    if (history != null && project != null) {
                        history.reset(project);
                        historyLog.clear();
                        updateEditUi();
                        Toast.makeText(this, R.string.editor_history_cleared,
                                Toast.LENGTH_SHORT).show();
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private List<CircuitAppearance.Shape> appearanceShapeDraft;

    private void showAppearanceDialog() {
        showAppearanceDialog(false);
    }

    private void showAppearanceDialog(boolean keepDraft) {
        if (project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final CircuitAppearance.State state = CircuitAppearance.read(circuit);
        final CircuitAppearance.ShapesState shapesState =
                CircuitAppearance.readShapes(circuit);
        if (!keepDraft || appearanceShapeDraft == null) {
            appearanceShapeDraft = new ArrayList<>();
            for (final CircuitAppearance.Shape shape : shapesState.shapes) {
                appearanceShapeDraft.add(shape.copy());
            }
        }
        final List<CircuitAppearance.Shape> draft = appearanceShapeDraft;
        final int panelColor = getResources().getColor(R.color.panel_dark);
        final int textColor = getResources().getColor(R.color.text_primary);
        final int secondaryColor = getResources().getColor(R.color.text_secondary);
        final int accentColor = getResources().getColor(R.color.accent);
        final LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(panelColor);
        final int pad = dp(16);
        root.setPadding(pad, dp(12), pad, dp(12));

        final TextView summary = new TextView(this);
        summary.setTextColor(textColor);
        summary.setTextSize(14f);
        summary.setText(getString(R.string.appearance_mode_summary, state.mode,
                state.modeExplicit ? getString(R.string.appearance_mode_explicit)
                        : getString(R.string.appearance_mode_default)));
        root.addView(summary);

        final AlertDialog[] dialogRef = new AlertDialog[1];
        final LinearLayout modeRow = new LinearLayout(this);
        modeRow.setOrientation(LinearLayout.HORIZONTAL);
        modeRow.setPadding(0, dp(8), 0, dp(8));
        final Button classicButton = new Button(this);
        classicButton.setText(R.string.appearance_mode_classic);
        classicButton.setEnabled(!"classic".equals(state.mode));
        classicButton.setOnClickListener(v -> {
            if (dialogRef[0] != null) {
                dialogRef[0].dismiss();
            }
            applyAppearanceMode(CircuitAppearance.MODE_CLASSIC);
        });
        modeRow.addView(classicButton);
        final Button evolutionButton = new Button(this);
        evolutionButton.setText(R.string.appearance_mode_evolution);
        evolutionButton.setEnabled(!"evolution".equals(state.mode));
        evolutionButton.setOnClickListener(v -> {
            if (dialogRef[0] != null) {
                dialogRef[0].dismiss();
            }
            applyAppearanceMode(CircuitAppearance.MODE_EVOLUTION);
        });
        modeRow.addView(evolutionButton);
        root.addView(modeRow);

        final TextView symbolsHeader = new TextView(this);
        symbolsHeader.setTextColor(accentColor);
        symbolsHeader.setText(R.string.appearance_symbol_label_hint);
        root.addView(symbolsHeader);
        final EditText symbolInput = new EditText(this);
        symbolInput.setHint(circuit.name());
        symbolInput.setText(state.symbolLabel);
        symbolInput.setTextColor(textColor);
        symbolInput.setHintTextColor(secondaryColor);
        root.addView(symbolInput);

        final TextView pinsHeader = new TextView(this);
        pinsHeader.setTextColor(accentColor);
        pinsHeader.setText(R.string.appearance_pins_header);
        pinsHeader.setPadding(0, dp(10), 0, dp(4));
        root.addView(pinsHeader);
        if (state.pins.isEmpty()) {
            final TextView empty = new TextView(this);
            empty.setText(R.string.appearance_no_pins);
            empty.setTextColor(secondaryColor);
            root.addView(empty);
        }
        final Map<Integer, EditText> pinInputs = new LinkedHashMap<>();
        final Map<Integer, String[]> pinPositions = new LinkedHashMap<>();
        for (final CircuitAppearance.PinEntry pin : state.pins) {
            final TextView pinTitle = new TextView(this);
            final boolean overridden = !pin.labelOverride.isEmpty() || !"auto".equals(pin.position);
            pinTitle.setText(getString(R.string.appearance_pin_row, pin.index, pin.name) + "  "
                    + getString(overridden ? R.string.appearance_override_present
                            : R.string.appearance_override_none, pin.effectiveLabel()));
            pinTitle.setTextColor(textColor);
            root.addView(pinTitle);
            final LinearLayout pinRow = new LinearLayout(this);
            pinRow.setOrientation(LinearLayout.HORIZONTAL);
            pinRow.setGravity(android.view.Gravity.CENTER_VERTICAL);
            final EditText labelInput = new EditText(this);
            labelInput.setHint(pin.defaultLabel);
            labelInput.setText(pin.labelOverride);
            labelInput.setTextColor(textColor);
            labelInput.setHintTextColor(secondaryColor);
            labelInput.setLayoutParams(new LinearLayout.LayoutParams(0,
                    ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            pinRow.addView(labelInput);
            pinInputs.put(pin.index, labelInput);
            final String[] pos = {pin.position};
            pinPositions.put(pin.index, pos);
            final Button posButton = new Button(this);
            posButton.setText(getString(R.string.appearance_pin_position, pos[0]));
            posButton.setOnClickListener(v -> {
                int next = 0;
                for (int i = 0; i < CircuitAppearance.POSITIONS.length; i++) {
                    if (CircuitAppearance.POSITIONS[i].equals(pos[0])) {
                        next = (i + 1) % CircuitAppearance.POSITIONS.length;
                        break;
                    }
                }
                pos[0] = CircuitAppearance.POSITIONS[next];
                posButton.setText(getString(R.string.appearance_pin_position, pos[0]));
            });
            pinRow.addView(posButton);
            root.addView(pinRow);
        }

        final TextView paddingNote = new TextView(this);
        paddingNote.setText(shapesState.hasAppear
                ? getString(R.string.appear_editor_detected, draft.size(),
                        shapesState.unsupportedCount)
                : getString(R.string.appearance_no_custom_appear));
        paddingNote.setTextColor(shapesState.hasAppear
                ? getResources().getColor(R.color.signal_x) : secondaryColor);
        paddingNote.setTextSize(11f);
        paddingNote.setPadding(0, dp(8), 0, dp(4));
        root.addView(paddingNote);

        final TextView shapesHeader = new TextView(this);
        shapesHeader.setText(R.string.appear_editor_header);
        shapesHeader.setTextColor(accentColor);
        shapesHeader.setTextSize(13f);
        shapesHeader.setPadding(0, dp(8), 0, dp(2));
        root.addView(shapesHeader);
        final TextView shapesHint = new TextView(this);
        shapesHint.setText(R.string.appear_editor_hint_extended);
        shapesHint.setTextColor(secondaryColor);
        shapesHint.setTextSize(11f);
        root.addView(shapesHint);

        final Button addShapeButton = new Button(this);
        addShapeButton.setText(R.string.appear_editor_add);
        addShapeButton.setOnClickListener(v -> {
            final String[] labels = new String[CircuitAppearance.SHAPE_KINDS.length];
            for (int i = 0; i < labels.length; i++) {
                labels[i] = CircuitAppearance.SHAPE_KINDS[i];
            }
            PreferenceApplier.dialogBuilder(this, preferences)
                    .setTitle(PreferenceApplier.tr(this, preferences, R.string.appear_editor_add_title, "Choose shape type"))
                    .setItems(labels, (choiceDialog, which) -> {
                        draft.add(CircuitAppearance.defaultShape(
                                CircuitAppearance.SHAPE_KINDS[which]));
                        if (dialogRef[0] != null) {
                            dialogRef[0].dismiss();
                        }
                        showAppearanceDialog(true);
                    })
                    .setNegativeButton(R.string.appearance_close, null)
                    .show();
        });
        root.addView(addShapeButton);
        if (draft.isEmpty()) {
            final TextView emptyShapes = new TextView(this);
            emptyShapes.setText(R.string.appear_editor_empty);
            emptyShapes.setTextColor(secondaryColor);
            emptyShapes.setTextSize(11f);
            root.addView(emptyShapes);
        }
        for (int shapeIndex = 0; shapeIndex < draft.size(); shapeIndex++) {
            final int index = shapeIndex;
            final CircuitAppearance.Shape shape = draft.get(shapeIndex);
            final LinearLayout shapeRow = new LinearLayout(this);
            shapeRow.setOrientation(LinearLayout.HORIZONTAL);
            shapeRow.setGravity(android.view.Gravity.CENTER_VERTICAL);
            final TextView shapeLabel = new TextView(this);
            shapeLabel.setText(getString(R.string.appear_editor_shape_row,
                    index + 1, shape.summary()));
            shapeLabel.setTextColor(textColor);
            shapeLabel.setTextSize(11f);
            shapeLabel.setLayoutParams(new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            shapeRow.addView(shapeLabel);
            final Button editShape = new Button(this);
            editShape.setText(R.string.appear_editor_edit);
            editShape.setOnClickListener(v -> {
                if (dialogRef[0] != null) {
                    dialogRef[0].dismiss();
                }
                showShapeEditorDialog(index, shape.copy(), draft);
            });
            shapeRow.addView(editShape);
            final Button upShape = new Button(this);
            upShape.setText(R.string.appear_editor_up);
            upShape.setEnabled(index > 0);
            upShape.setOnClickListener(v -> {
                if (index > 0) {
                    final CircuitAppearance.Shape moved = draft.remove(index);
                    draft.add(index - 1, moved);
                    if (dialogRef[0] != null) {
                        dialogRef[0].dismiss();
                    }
                    showAppearanceDialog(true);
                }
            });
            shapeRow.addView(upShape);
            final Button downShape = new Button(this);
            downShape.setText(R.string.appear_editor_down);
            downShape.setEnabled(index + 1 < draft.size());
            downShape.setOnClickListener(v -> {
                if (index + 1 < draft.size()) {
                    final CircuitAppearance.Shape moved = draft.remove(index);
                    draft.add(index + 1, moved);
                    if (dialogRef[0] != null) {
                        dialogRef[0].dismiss();
                    }
                    showAppearanceDialog(true);
                }
            });
            shapeRow.addView(downShape);
            final Button deleteShape = new Button(this);
            deleteShape.setText(R.string.appear_editor_delete);
            deleteShape.setOnClickListener(v -> {
                draft.remove(index);
                if (dialogRef[0] != null) {
                    dialogRef[0].dismiss();
                }
                showAppearanceDialog(true);
            });
            shapeRow.addView(deleteShape);
            root.addView(shapeRow);
        }
        final Button saveShapesButton = new Button(this);
        saveShapesButton.setText(R.string.appear_editor_save_shapes);
        saveShapesButton.setOnClickListener(v -> {
            for (int i = 0; i < draft.size(); i++) {
                final String error = draft.get(i).validate();
                if (error != null) {
                    Toast.makeText(CircDocumentActivity.this,
                            getString(R.string.appear_editor_invalid, error),
                            Toast.LENGTH_SHORT).show();
                    return;
                }
            }
            final CircProject updated;
            try {
                updated = CircuitAppearance.withShapes(project, circuit.name(), draft);
            } catch (RuntimeException error) {
                showEditError(error);
                return;
            }
            final boolean applied = applyEdit(updated,
                    getString(R.string.appear_editor_hist_shapes));
            if (applied) {
                Toast.makeText(CircDocumentActivity.this,
                        R.string.appear_editor_saved, Toast.LENGTH_SHORT).show();
            }
            appearanceShapeDraft = null;
            if (dialogRef[0] != null) {
                dialogRef[0].dismiss();
            }
            showAppearanceDialog(false);
        });
        root.addView(saveShapesButton);

        final TextView previewHeader = new TextView(this);
        previewHeader.setText(R.string.appear_editor_preview);
        previewHeader.setTextColor(accentColor);
        previewHeader.setTextSize(12f);
        previewHeader.setPadding(0, dp(8), 0, dp(2));
        root.addView(previewHeader);
        final SymbolPreviewView symbolPreview = new SymbolPreviewView(this);
        symbolPreview.setData(draft,
                state.symbolLabel.isEmpty() ? circuit.name() : state.symbolLabel);
        root.addView(symbolPreview, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(160)));

        final TextView preview = new TextView(this);
        final StringBuilder previewText = new StringBuilder();
        for (final String line : CircuitAppearance.previewLines(circuit)) {
            if (previewText.length() > 0) {
                previewText.append('\n');
            }
            previewText.append(line);
        }
        preview.setText(previewText.toString());
        preview.setTextColor(secondaryColor);
        preview.setTypeface(android.graphics.Typeface.MONOSPACE);
        preview.setTextSize(12f);
        preview.setPadding(0, dp(6), 0, dp(8));
        root.addView(preview);

        final LinearLayout actionRow = new LinearLayout(this);
        actionRow.setOrientation(LinearLayout.HORIZONTAL);
        final Button saveButton = new Button(this);
        saveButton.setText(R.string.appearance_apply_overrides);
        actionRow.addView(saveButton);
        final Button resetButton = new Button(this);
        resetButton.setText(R.string.appearance_reset);
        actionRow.addView(resetButton);
        root.addView(actionRow);

        final ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(panelColor);
        scroll.addView(root);

        final AlertDialog dialog = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.appearance_title, "Appearance and layout"))
                .setView(scroll)
                .setNegativeButton(R.string.appearance_close, null)
                .create();
        saveButton.setOnClickListener(v -> {
            final Map<Integer, String> labels = new LinkedHashMap<>();
            final Map<Integer, String> positions = new LinkedHashMap<>();
            for (final var entry : pinInputs.entrySet()) {
                final String value = entry.getValue().getText().toString().trim();
                if (!value.isEmpty()) {
                    labels.put(entry.getKey(), value);
                }
                final String pos = pinPositions.get(entry.getKey())[0];
                if (!"auto".equals(pos)) {
                    positions.put(entry.getKey(), pos);
                }
            }
            final CircProject updated;
            try {
                updated = CircuitAppearance.withOverrides(project, circuit.name(),
                        symbolInput.getText().toString(), labels, positions);
            } catch (RuntimeException error) {
                showEditError(error);
                return;
            }
            dialog.dismiss();
            if (applyEdit(updated, getString(R.string.appearance_hist_overrides))) {
                Toast.makeText(this, R.string.appearance_saved_overrides, Toast.LENGTH_SHORT).show();
            }
            showAppearanceDialog();
        });
        resetButton.setOnClickListener(v -> {
            final CircProject updated;
            try {
                updated = CircuitAppearance.reset(project, circuit.name());
            } catch (RuntimeException error) {
                showEditError(error);
                return;
            }
            dialog.dismiss();
            if (applyEdit(updated, getString(R.string.appearance_hist_reset))) {
                Toast.makeText(this, R.string.appearance_reset_done, Toast.LENGTH_SHORT).show();
            }
            showAppearanceDialog();
        });
        dialogRef[0] = dialog;
        dialog.show();
    }

    private void applyAppearanceMode(String mode) {
        if (project == null || circuit == null) {
            return;
        }
        try {
            final CircProject updated = CircuitAppearance.withMode(project, circuit.name(), mode);
            if (applyEdit(updated, getString(R.string.appearance_hist_mode))) {
                Toast.makeText(this, getString(R.string.appearance_saved_mode, mode),
                        Toast.LENGTH_SHORT).show();
            }
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        // Rebuild the dialog so the mode indicator reflects the edit.
        if (!isFinishing()) {
            showAppearanceDialog();
        }
    }

    private EditText addShapeField(LinearLayout root, Map<String, EditText> fields,
            String key, int labelRes, String value, int textColor, int secondaryColor) {
        final TextView label = new TextView(this);
        label.setText(labelRes);
        label.setTextColor(secondaryColor);
        label.setTextSize(11f);
        root.addView(label);
        final EditText input = new EditText(this);
        input.setText(value);
        input.setTextColor(textColor);
        input.setHintTextColor(secondaryColor);
        input.setSingleLine(true);
        root.addView(input);
        fields.put(key, input);
        return input;
    }

    private static int parseShapeInt(Map<String, EditText> fields, String key, String label) {
        final EditText input = fields.get(key);
        if (input == null) {
            return 0;
        }
        final String raw = input.getText().toString().trim();
        try {
            return Integer.parseInt(raw);
        } catch (NumberFormatException error) {
            throw new IllegalArgumentException(label + " 必须为整数：" + raw);
        }
    }

    private static String shapeField(Map<String, EditText> fields, String key) {
        final EditText input = fields.get(key);
        return input == null ? "" : input.getText().toString();
    }

    private void showShapeEditorDialog(int index, CircuitAppearance.Shape shape,
            List<CircuitAppearance.Shape> draft) {
        final int panelColor = getResources().getColor(R.color.panel_dark);
        final int textColor = getResources().getColor(R.color.text_primary);
        final int secondaryColor = getResources().getColor(R.color.text_secondary);
        final LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(panelColor);
        root.setPadding(dp(16), dp(12), dp(16), dp(12));
        final Map<String, EditText> fields = new LinkedHashMap<>();
        if (shape.unknown) {
            final TextView note = new TextView(this);
            note.setText(R.string.appear_editor_unknown_readonly);
            note.setTextColor(secondaryColor);
            root.addView(note);
        } else {
            switch (shape.kind) {
                case "rect":
                    addShapeField(root, fields, "x", R.string.appear_field_x,
                            String.valueOf(shape.x), textColor, secondaryColor);
                    addShapeField(root, fields, "y", R.string.appear_field_y,
                            String.valueOf(shape.y), textColor, secondaryColor);
                    addShapeField(root, fields, "width", R.string.appear_field_width,
                            String.valueOf(shape.width), textColor, secondaryColor);
                    addShapeField(root, fields, "height", R.string.appear_field_height,
                            String.valueOf(shape.height), textColor, secondaryColor);
                    addShapeField(root, fields, "cornerRadius", R.string.appear_field_radius,
                            String.valueOf(shape.cornerRadius), textColor, secondaryColor);
                    addShapeField(root, fields, "stroke", R.string.appear_field_stroke,
                            shape.stroke, textColor, secondaryColor);
                    addShapeField(root, fields, "fill", R.string.appear_field_fill,
                            shape.fill, textColor, secondaryColor);
                    addShapeField(root, fields, "strokeWidth", R.string.appear_field_stroke_width,
                            String.valueOf(shape.strokeWidth), textColor, secondaryColor);
                    break;
                case "ellipse":
                    addShapeField(root, fields, "cx", R.string.appear_field_cx,
                            String.valueOf(shape.cx), textColor, secondaryColor);
                    addShapeField(root, fields, "cy", R.string.appear_field_cy,
                            String.valueOf(shape.cy), textColor, secondaryColor);
                    addShapeField(root, fields, "rx", R.string.appear_field_rx,
                            String.valueOf(shape.rx), textColor, secondaryColor);
                    addShapeField(root, fields, "ry", R.string.appear_field_ry,
                            String.valueOf(shape.ry), textColor, secondaryColor);
                    addShapeField(root, fields, "stroke", R.string.appear_field_stroke,
                            shape.stroke, textColor, secondaryColor);
                    addShapeField(root, fields, "fill", R.string.appear_field_fill,
                            shape.fill, textColor, secondaryColor);
                    addShapeField(root, fields, "strokeWidth", R.string.appear_field_stroke_width,
                            String.valueOf(shape.strokeWidth), textColor, secondaryColor);
                    break;
                case "line":
                    addShapeField(root, fields, "x1", R.string.appear_field_x1,
                            String.valueOf(shape.x1), textColor, secondaryColor);
                    addShapeField(root, fields, "y1", R.string.appear_field_y1,
                            String.valueOf(shape.y1), textColor, secondaryColor);
                    addShapeField(root, fields, "x2", R.string.appear_field_x2,
                            String.valueOf(shape.x2), textColor, secondaryColor);
                    addShapeField(root, fields, "y2", R.string.appear_field_y2,
                            String.valueOf(shape.y2), textColor, secondaryColor);
                    addShapeField(root, fields, "stroke", R.string.appear_field_stroke,
                            shape.stroke, textColor, secondaryColor);
                    addShapeField(root, fields, "fill", R.string.appear_field_fill,
                            shape.fill, textColor, secondaryColor);
                    addShapeField(root, fields, "strokeWidth", R.string.appear_field_stroke_width,
                            String.valueOf(shape.strokeWidth), textColor, secondaryColor);
                    break;
                case "polyline":
                case "polygon":
                    addShapeField(root, fields, "points", R.string.appear_field_points,
                            shape.points, textColor, secondaryColor);
                    addShapeField(root, fields, "stroke", R.string.appear_field_stroke,
                            shape.stroke, textColor, secondaryColor);
                    addShapeField(root, fields, "fill", R.string.appear_field_fill,
                            shape.fill, textColor, secondaryColor);
                    addShapeField(root, fields, "strokeWidth", R.string.appear_field_stroke_width,
                            String.valueOf(shape.strokeWidth), textColor, secondaryColor);
                    break;
                case "text":
                    addShapeField(root, fields, "x", R.string.appear_field_x,
                            String.valueOf(shape.x), textColor, secondaryColor);
                    addShapeField(root, fields, "y", R.string.appear_field_y,
                            String.valueOf(shape.y), textColor, secondaryColor);
                    addShapeField(root, fields, "text", R.string.appear_field_text,
                            shape.text, textColor, secondaryColor);
                    addShapeField(root, fields, "fill", R.string.appear_field_fill,
                            shape.fill, textColor, secondaryColor);
                    addShapeField(root, fields, "fontFamily", R.string.appear_field_font_family,
                            shape.fontFamily, textColor, secondaryColor);
                    addShapeField(root, fields, "fontSize", R.string.appear_field_font_size,
                            String.valueOf(shape.fontSize), textColor, secondaryColor);
                    addShapeField(root, fields, "fontStyle", R.string.appear_field_font_style,
                            shape.fontStyle, textColor, secondaryColor);
                    addShapeField(root, fields, "fontWeight", R.string.appear_field_font_weight,
                            shape.fontWeight, textColor, secondaryColor);
                    addShapeField(root, fields, "textAnchor", R.string.appear_field_text_anchor,
                            shape.textAnchor, textColor, secondaryColor);
                    break;
                case "circ-anchor":
                    addShapeField(root, fields, "x", R.string.appear_field_x,
                            String.valueOf(shape.x), textColor, secondaryColor);
                    addShapeField(root, fields, "y", R.string.appear_field_y,
                            String.valueOf(shape.y), textColor, secondaryColor);
                    addShapeField(root, fields, "facing", R.string.appear_field_facing,
                            shape.facing, textColor, secondaryColor);
                    break;
                case "circ-port":
                    addShapeField(root, fields, "x", R.string.appear_field_x,
                            String.valueOf(shape.x), textColor, secondaryColor);
                    addShapeField(root, fields, "y", R.string.appear_field_y,
                            String.valueOf(shape.y), textColor, secondaryColor);
                    addShapeField(root, fields, "dir", R.string.appear_field_dir,
                            shape.dir, textColor, secondaryColor);
                    addShapeField(root, fields, "pin", R.string.appear_field_pin,
                            shape.pin, textColor, secondaryColor);
                    break;
                case "path":
                    addShapeField(root, fields, "pathD", R.string.appear_field_path_d,
                            shape.path, textColor, secondaryColor);
                    addShapeField(root, fields, "stroke", R.string.appear_field_stroke,
                            shape.stroke, textColor, secondaryColor);
                    addShapeField(root, fields, "fill", R.string.appear_field_fill,
                            shape.fill, textColor, secondaryColor);
                    addShapeField(root, fields, "strokeWidth", R.string.appear_field_stroke_width,
                            String.valueOf(shape.strokeWidth), textColor, secondaryColor);
                    break;
                case "curve":
                    addShapeField(root, fields, "x1", R.string.appear_field_x1,
                            String.valueOf(shape.x1), textColor, secondaryColor);
                    addShapeField(root, fields, "y1", R.string.appear_field_y1,
                            String.valueOf(shape.y1), textColor, secondaryColor);
                    addShapeField(root, fields, "controlX",
                            R.string.appear_field_curve_control_x,
                            String.valueOf(shape.controlX), textColor, secondaryColor);
                    addShapeField(root, fields, "controlY",
                            R.string.appear_field_curve_control_y,
                            String.valueOf(shape.controlY), textColor, secondaryColor);
                    addShapeField(root, fields, "x2", R.string.appear_field_x2,
                            String.valueOf(shape.x2), textColor, secondaryColor);
                    addShapeField(root, fields, "y2", R.string.appear_field_y2,
                            String.valueOf(shape.y2), textColor, secondaryColor);
                    addShapeField(root, fields, "stroke", R.string.appear_field_stroke,
                            shape.stroke, textColor, secondaryColor);
                    addShapeField(root, fields, "fill", R.string.appear_field_fill,
                            shape.fill, textColor, secondaryColor);
                    addShapeField(root, fields, "strokeWidth", R.string.appear_field_stroke_width,
                            String.valueOf(shape.strokeWidth), textColor, secondaryColor);
                    break;
                case "image":
                    addShapeField(root, fields, "x", R.string.appear_field_x,
                            String.valueOf(shape.x), textColor, secondaryColor);
                    addShapeField(root, fields, "y", R.string.appear_field_y,
                            String.valueOf(shape.y), textColor, secondaryColor);
                    addShapeField(root, fields, "width", R.string.appear_field_width,
                            String.valueOf(shape.width), textColor, secondaryColor);
                    addShapeField(root, fields, "height", R.string.appear_field_height,
                            String.valueOf(shape.height), textColor, secondaryColor);
                    addShapeField(root, fields, "href", R.string.appear_field_image_href,
                            shape.href, textColor, secondaryColor);
                    addShapeField(root, fields, "scale", R.string.appear_field_image_scale,
                            shape.scale, textColor, secondaryColor);
                    break;
                default:
                    break;
            }
        }
        final ScrollView scroll = new ScrollView(this);
        scroll.addView(root);
        final AlertDialog editor = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(getString(R.string.appear_editor_edit_title, index + 1, shape.kind))
                .setView(scroll)
                .setPositiveButton(R.string.appear_editor_save, null)
                .setNegativeButton(R.string.appear_editor_cancel, null)
                .create();
        editor.setOnShowListener(shown -> {
            PreferenceApplier.themeDialog(editor, preferences);
        editor.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(v -> {
                    final CircuitAppearance.Shape edited = shape.copy();
                    try {
                        if (!edited.unknown) {
                            switch (edited.kind) {
                                case "rect":
                                    edited.x = parseShapeInt(fields, "x", "X");
                                    edited.y = parseShapeInt(fields, "y", "Y");
                                    edited.width = parseShapeInt(fields, "width", "宽");
                                    edited.height = parseShapeInt(fields, "height", "高");
                                    edited.cornerRadius = parseShapeInt(fields,
                                            "cornerRadius", "圆角");
                                    edited.stroke = shapeField(fields, "stroke").trim();
                                    edited.fill = shapeField(fields, "fill").trim();
                                    edited.strokeWidth = parseShapeInt(fields,
                                            "strokeWidth", "线宽");
                                    break;
                                case "ellipse":
                                    edited.cx = parseShapeInt(fields, "cx", "中心 X");
                                    edited.cy = parseShapeInt(fields, "cy", "中心 Y");
                                    edited.rx = parseShapeInt(fields, "rx", "半径 X");
                                    edited.ry = parseShapeInt(fields, "ry", "半径 Y");
                                    edited.stroke = shapeField(fields, "stroke").trim();
                                    edited.fill = shapeField(fields, "fill").trim();
                                    edited.strokeWidth = parseShapeInt(fields,
                                            "strokeWidth", "线宽");
                                    break;
                                case "line":
                                    edited.x1 = parseShapeInt(fields, "x1", "X1");
                                    edited.y1 = parseShapeInt(fields, "y1", "Y1");
                                    edited.x2 = parseShapeInt(fields, "x2", "X2");
                                    edited.y2 = parseShapeInt(fields, "y2", "Y2");
                                    edited.stroke = shapeField(fields, "stroke").trim();
                                    edited.fill = shapeField(fields, "fill").trim();
                                    edited.strokeWidth = parseShapeInt(fields,
                                            "strokeWidth", "线宽");
                                    break;
                                case "polyline":
                                case "polygon":
                                    edited.points = shapeField(fields, "points").trim();
                                    edited.stroke = shapeField(fields, "stroke").trim();
                                    edited.fill = shapeField(fields, "fill").trim();
                                    edited.strokeWidth = parseShapeInt(fields,
                                            "strokeWidth", "线宽");
                                    break;
                                case "text":
                                    edited.x = parseShapeInt(fields, "x", "X");
                                    edited.y = parseShapeInt(fields, "y", "Y");
                                    edited.text = shapeField(fields, "text");
                                    edited.fill = shapeField(fields, "fill").trim();
                                    edited.fontFamily = shapeField(fields,
                                            "fontFamily").trim();
                                    edited.fontSize = parseShapeInt(fields,
                                            "fontSize", "字号");
                                    edited.fontStyle = shapeField(fields,
                                            "fontStyle").trim();
                                    edited.fontWeight = shapeField(fields,
                                            "fontWeight").trim();
                                    edited.textAnchor = shapeField(fields,
                                            "textAnchor").trim();
                                    break;
                                case "circ-anchor":
                                    edited.x = parseShapeInt(fields, "x", "X");
                                    edited.y = parseShapeInt(fields, "y", "Y");
                                    edited.facing = shapeField(fields, "facing").trim();
                                    break;
                                case "circ-port":
                                    edited.x = parseShapeInt(fields, "x", "X");
                                    edited.y = parseShapeInt(fields, "y", "Y");
                                    edited.dir = shapeField(fields, "dir").trim();
                                    edited.pin = shapeField(fields, "pin").trim();
                                    break;
                                case "path":
                                    edited.path = shapeField(fields, "pathD").trim();
                                    edited.stroke = shapeField(fields, "stroke").trim();
                                    edited.fill = shapeField(fields, "fill").trim();
                                    edited.strokeWidth = parseShapeInt(fields,
                                            "strokeWidth", "线宽");
                                    break;
                                case "curve":
                                    edited.x1 = parseShapeInt(fields, "x1", "X1");
                                    edited.y1 = parseShapeInt(fields, "y1", "Y1");
                                    edited.controlX = parseShapeInt(fields,
                                            "controlX", "控制点 X");
                                    edited.controlY = parseShapeInt(fields,
                                            "controlY", "控制点 Y");
                                    edited.x2 = parseShapeInt(fields, "x2", "X2");
                                    edited.y2 = parseShapeInt(fields, "y2", "Y2");
                                    edited.stroke = shapeField(fields, "stroke").trim();
                                    edited.fill = shapeField(fields, "fill").trim();
                                    edited.strokeWidth = parseShapeInt(fields,
                                            "strokeWidth", "线宽");
                                    break;
                                case "image":
                                    edited.x = parseShapeInt(fields, "x", "X");
                                    edited.y = parseShapeInt(fields, "y", "Y");
                                    edited.width = parseShapeInt(fields, "width", "宽");
                                    edited.height = parseShapeInt(fields, "height", "高");
                                    edited.href = shapeField(fields, "href").trim();
                                    edited.scale = shapeField(fields, "scale").trim();
                                    break;
                                default:
                                    break;
                            }
                        }
                        final String error = edited.validate();
                        if (error != null) {
                            Toast.makeText(CircDocumentActivity.this,
                                    getString(R.string.appear_editor_invalid, error),
                                    Toast.LENGTH_SHORT).show();
                            return;
                        }
                        if (index >= 0 && index < draft.size()) {
                            draft.set(index, edited);
                        }
                        editor.dismiss();
                        showAppearanceDialog(true);
                    } catch (RuntimeException error) {
                        Toast.makeText(CircDocumentActivity.this,
                                getString(R.string.appear_editor_invalid,
                                        error.getMessage() == null ? "" : error.getMessage()),
                                Toast.LENGTH_SHORT).show();
                    }
                });
        });
        editor.show();
    }

    private void showStatisticsDialog() {
        if (project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final CircuitStatistics.Stats stats;
        try {
            stats = CircuitStatistics.compute(project, circuit.name());
        } catch (RuntimeException error) {
            showEditError(error);
            return;
        }
        final String none = getString(R.string.editor_stats_none);
        final StringBuilder text = new StringBuilder();
        text.append(getString(R.string.editor_stats_circuit, stats.circuitName())).append('\n');
        text.append(getString(R.string.editor_stats_components, stats.componentCount())).append('\n');
        text.append(getString(R.string.editor_stats_wires, stats.wireCount())).append('\n');
        text.append(getString(R.string.editor_stats_pins, stats.pinCount(),
                stats.inputPinCount(), stats.outputPinCount())).append('\n');
        text.append(getString(R.string.editor_stats_memory, stats.memoryCount())).append('\n');
        text.append(getString(R.string.editor_stats_clocks, stats.clockCount())).append('\n');
        text.append(getString(R.string.editor_stats_subcircuits, stats.subcircuitCount(),
                stats.projectCircuitCount())).append('\n');
        text.append(getString(R.string.editor_stats_nets, stats.approximateNets())).append('\n');
        text.append(getString(R.string.editor_stats_libraries,
                stats.libraryRows().isEmpty() ? none : joinRows(stats.libraryRows())))
                .append('\n');
        text.append(getString(R.string.editor_stats_types,
                stats.typeRows().isEmpty() ? none : joinRows(stats.typeRows()))).append('\n');
        text.append(getString(R.string.editor_stats_project, stats.projectCircuitCount(),
                stats.projectComponentCount(), stats.projectWireCount()));
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.editor_stats_title, "Circuit statistics"))
                .setMessage(text.toString())
                .setPositiveButton(R.string.dialog_confirm, null)
                .show();
    }

    private static String joinRows(List<String> rows) {
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < rows.size(); i++) {
            if (i > 0) {
                builder.append("，");
            }
            builder.append(rows.get(i));
        }
        return builder.toString();
    }

    private void updateEditUi() {
        if (editButton == null) {
            return;
        }
        editButton.setText(editMode ? R.string.circ_edit_done : R.string.circ_edit_button);
        final boolean hasProject = project != null && circuit != null;
        final int[] selection = normalizedSelection();
        final boolean hasSelection = hasProject && selection.length > 0;
        final boolean hasWireSelection = hasProject && selectedWireIndex >= 0
                && selectedWireIndex < circuit.wires().size();
        if (multiButton != null) {
            multiButton.setText(editMode && editTool == CircDocumentView.EditTool.MULTI
                    ? R.string.circ_multi_on : R.string.circ_multi);
            multiButton.setEnabled(editMode && hasProject);
        }
        if (wireButton != null) {
            wireButton.setText(editMode && editTool == CircDocumentView.EditTool.WIRE
                    ? R.string.circ_wire_on : R.string.circ_wire);
            wireButton.setEnabled(editMode && hasProject);
        }
        if (undoButton != null) {
            undoButton.setEnabled(history != null && history.canUndo());
        }
        if (redoButton != null) {
            redoButton.setEnabled(history != null && history.canRedo());
        }
        if (historyButton != null) {
            historyButton.setEnabled(hasProject);
        }
        if (statsButton != null) {
            statsButton.setEnabled(hasProject);
        }
        if (frontButton != null) {
            frontButton.setEnabled(editMode && hasSelection
                    && editTool != CircDocumentView.EditTool.WIRE);
        }
        if (backButton != null) {
            backButton.setEnabled(editMode && hasSelection
                    && editTool != CircDocumentView.EditTool.WIRE);
        }
        if (deleteButton != null) {
            deleteButton.setEnabled(editMode && hasProject
                    && (hasWireSelection || hasSelection));
        }
        if (rotateButton != null) {
            rotateButton.setEnabled(editMode && hasSelection
                    && editTool != CircDocumentView.EditTool.WIRE);
        }
        if (propertiesButton != null) {
            propertiesButton.setEnabled(editMode && hasSelection
                    && editTool != CircDocumentView.EditTool.WIRE);
        }
        if (catalogButton != null) {
            catalogButton.setEnabled(editMode && hasProject);
        }
        if (alignButton != null) {
            alignButton.setEnabled(editMode && hasProject && selection.length >= 2
                    && editTool != CircDocumentView.EditTool.WIRE);
        }
        if (splitWireButton != null) {
            splitWireButton.setEnabled(editMode && hasWireSelection
                    && editTool == CircDocumentView.EditTool.WIRE);
        }
        if (simplifyWireButton != null) {
            simplifyWireButton.setEnabled(editMode && hasProject);
        }
        if (diagnoseWireButton != null) {
            diagnoseWireButton.setEnabled(editMode && hasProject);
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
                String line;
                if (pendingPlacement != null) {
                    line = getString(R.string.circ_placement_armed,
                            pendingPlacement.name() + " · " + pendingPlacement.library());
                } else if (editTool == CircDocumentView.EditTool.WIRE) {
                    if (hasWireSelection) {
                        final CircProject.Wire wire = circuit.wires().get(selectedWireIndex);
                        line = getString(R.string.circ_wire_selected_status, selectedWireIndex,
                                WireEdit.formatPoint(wire.from()),
                                WireEdit.formatPoint(wire.to()));
                    } else if (hasWireDrawStart) {
                        line = getString(R.string.circ_wire_start_status,
                                wireDrawStartX, wireDrawStartY);
                    } else {
                        line = getString(R.string.circ_wire_none_status);
                    }
                } else if (hasSelection) {
                    if (selection.length == 1) {
                        final CircProject.Component component = circuit.components().get(
                                selection[0]);
                        final String label = component.attribute("label");
                        final String shown = label == null || label.isEmpty()
                                ? component.name() : label;
                        line = getString(R.string.circ_edit_selected,
                                shown, component.name());
                    } else {
                        final CircSelectionOps.SelectionSummary summary =
                                CircSelectionOps.selectionSummary(circuit, selection);
                        final CircSelectionOps.SelectionBounds bounds = summary.bounds();
                        line = bounds == null
                                ? getString(R.string.circ_edit_multi_selected, selection.length,
                                        0, 0, 0, 0)
                                : getString(R.string.circ_edit_multi_selected, selection.length,
                                        bounds.minX(), bounds.minY(),
                                        bounds.maxX(), bounds.maxY());
                    }
                } else if (editTool == CircDocumentView.EditTool.MULTI) {
                    line = getString(R.string.circ_multi_none);
                } else {
                    line = getString(R.string.circ_edit_none);
                }
                if (!wireDiagnosticNote.isEmpty()) {
                    line = line + " · " + wireDiagnosticNote;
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
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return false;
        }
        if (normalizedSelection().length == 0) {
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

    private int snapGrid(float value) {
        if (preferences == null || !preferences.getSnapToGrid()) {
            return Math.round(value);
        }
        final int grid = PreferenceApplier.resolveGridSize(preferences);
        return Math.round(value / grid) * grid;
    }

    private void showEditError(Throwable error) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        runOnUiThread(() -> {
            if (!isAlive()) {
                return;
            }
            final String text = PreferenceApplier.tr(this, preferences,
                    getString(R.string.circ_edit_failed, message),
                    "Edit failed: " + message);
            status.setText(text);
            Toast.makeText(this, text, Toast.LENGTH_LONG).show();
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Simulation, export and loading

    private void mergeProject() {
        if (project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*");
        startActivityForResult(intent, REQUEST_MERGE);
    }

    private void exportSubcircuit() {
        if (project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_merge_title, "Choose circuit to merge"))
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
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
                        PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
                        return;
                    }
                    if (applyEdit(result.project(), getString(R.string.editor_hist_merge_project))) {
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
            PreferenceApplier.dialogBuilder(this, preferences)
                    .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_merge, "Merge"))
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
                    PreferenceApplier.dialogBuilder(this, preferences)
                            .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_export_sub, "Export subcircuit"))
                            .setMessage(getString(R.string.circ_export_sub_error, message))
                            .setPositiveButton(R.string.dialog_confirm, null)
                            .show();
                });
            }
        });
    }

    private void exportProject() {
        if (project == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return false;
        }
        if (circuit.components().isEmpty() && circuit.wires().isEmpty()) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return false;
        }
        return true;
    }

    private void showExportOptionsDialog() {
        CircExportUi.showExportOptionsDialog(this, exportScale, gifDelayCentis,
                gifAnimated, gifFrameCount, gifUseHalfSteps, gifStepsPerFrame,
                gifLoopForever, (scale, delay, animated, frames, halfSteps, steps, loop) -> {
                    exportScale = scale;
                    gifDelayCentis = delay;
                    gifAnimated = animated;
                    gifFrameCount = frames;
                    gifUseHalfSteps = halfSteps;
                    gifStepsPerFrame = steps;
                    gifLoopForever = loop;
                    final String scaleText = scale == Math.round(scale)
                            ? String.valueOf((int) scale) : String.valueOf(scale);
                    final int message = animated
                            ? R.string.circ_anim_options_saved
                            : R.string.circ_export_options_saved;
                    Toast.makeText(this, animated
                            ? getString(message, scaleText + "x", delay, frames)
                            : getString(message, scaleText + "x", delay),
                            Toast.LENGTH_SHORT).show();
                });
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

    private void showPrintOptionsDialog() {
        if (!requireExportableCircuit()) {
            return;
        }
        final LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        final int padding = Math.round(20 * getResources().getDisplayMetrics().density);
        content.setPadding(padding, padding / 2, padding, padding / 2);
        final RadioGroup paperGroup = addPrintOptionGroup(content, R.string.circ_print_paper,
                new int[] {R.string.circ_print_paper_a4, R.string.circ_print_paper_letter});
        final RadioGroup orientationGroup = addPrintOptionGroup(content,
                R.string.circ_print_orientation, new int[] {
                        R.string.circ_print_orientation_auto,
                        R.string.circ_print_orientation_portrait,
                        R.string.circ_print_orientation_landscape
                });
        final RadioGroup scaleGroup = addPrintOptionGroup(content, R.string.circ_print_scale,
                new int[] {R.string.circ_print_scale_fit, R.string.circ_print_scale_actual});
        final CheckBox grayscale = new CheckBox(this);
        grayscale.setText(R.string.circ_print_grayscale);
        content.addView(grayscale);
        final ScrollView scroll = new ScrollView(this);
        scroll.addView(content);
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_print_title, "Print circuit"))
                .setView(scroll)
                .setPositiveButton(R.string.circ_print_action, (dialog, which) -> {
                    final int paperIndex = paperGroup.indexOfChild(
                            paperGroup.findViewById(paperGroup.getCheckedRadioButtonId()));
                    final int orientationIndex = orientationGroup.indexOfChild(
                            orientationGroup.findViewById(
                                    orientationGroup.getCheckedRadioButtonId()));
                    final int scaleIndex = scaleGroup.indexOfChild(
                            scaleGroup.findViewById(scaleGroup.getCheckedRadioButtonId()));
                    final CircExportHelper.PaperSize paper =
                            paperIndex == 1 ? CircExportHelper.PaperSize.LETTER
                                    : CircExportHelper.PaperSize.A4;
                    final CircExportHelper.PdfOrientation orientation;
                    if (orientationIndex == 1) {
                        orientation = CircExportHelper.PdfOrientation.PORTRAIT;
                    } else if (orientationIndex == 2) {
                        orientation = CircExportHelper.PdfOrientation.LANDSCAPE;
                    } else {
                        orientation = CircExportHelper.PdfOrientation.AUTO;
                    }
                    final CircExportHelper.PdfScaleMode scaleMode = scaleIndex == 1
                            ? CircExportHelper.PdfScaleMode.ACTUAL_SIZE
                            : CircExportHelper.PdfScaleMode.FIT_PAGE;
                    startPrint(new CircExportHelper.PdfOptions(paper, orientation, scaleMode,
                            grayscale.isChecked()));
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private RadioGroup addPrintOptionGroup(LinearLayout parent, int titleRes, int[] labelRes) {
        final TextView title = new TextView(this);
        title.setText(titleRes);
        title.setTextSize(13);
        parent.addView(title);
        final RadioGroup group = new RadioGroup(this);
        group.setOrientation(LinearLayout.VERTICAL);
        for (int i = 0; i < labelRes.length; i++) {
            final RadioButton button = new RadioButton(this);
            button.setId(View.generateViewId());
            button.setText(labelRes[i]);
            group.addView(button);
            if (i == 0) {
                group.check(button.getId());
            }
        }
        parent.addView(group);
        return group;
    }

    private void startPrint(CircExportHelper.PdfOptions options) {
        if (!requireExportableCircuit()) {
            return;
        }
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport(
                CircExportHelper.PDF_MAX_BITMAP_SIDE, CircExportHelper.PDF_MAX_BITMAP_PIXELS);
        if (snapshot == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return;
        }
        final String circuitName = circuit.name();
        final String jobName = (circuitName == null || circuitName.trim().isEmpty()
                ? getString(R.string.circ_print_job_default) : circuitName.trim())
                + CircExportHelper.PDF_FILE_SUFFIX;
        final CircExportHelper.PdfOptions printOptions = options;
        status.setText(R.string.circ_print_preparing);
        io.execute(() -> {
            try {
                final Bitmap bitmap = snapshot.render();
                final File file;
                final PrintAttributes attributes;
                final Bitmap preview;
                final int imageWidth;
                final int imageHeight;
                try {
                    file = CircPrintHelper.createPrintPdf(getApplicationContext(), circuitName,
                            bitmap, printOptions);
                    attributes = CircPrintHelper.createPrintAttributes(bitmap, printOptions);
                    preview = CircExportHelper.renderPrintPreview(bitmap, printOptions, 640);
                    imageWidth = bitmap.getWidth();
                    imageHeight = bitmap.getHeight();
                } finally {
                    bitmap.recycle();
                }
                runOnUiThread(() -> {
                    if (isAlive()) {
                        showPrinterPreviewDialog(jobName, file, attributes, printOptions,
                                preview, imageWidth, imageHeight);
                    } else if (preview != null && !preview.isRecycled()) {
                        preview.recycle();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_print_error, error, true);
            }
        });
    }

    private void showPrinterPreviewDialog(String jobName, File file,
            PrintAttributes attributes, CircExportHelper.PdfOptions options,
            Bitmap preview, int imageWidth, int imageHeight) {
        final boolean landscape = options.isLandscape(imageWidth, imageHeight);
        final int pageWidth = landscape ? options.paper.longSide : options.paper.shortSide;
        final int pageHeight = landscape ? options.paper.shortSide : options.paper.longSide;
        final String paperText = options.paper == CircExportHelper.PaperSize.LETTER
                ? getString(R.string.circ_print_paper_letter)
                : getString(R.string.circ_print_paper_a4);
        final String orientationText = landscape
                ? getString(R.string.circ_print_orientation_landscape)
                : getString(R.string.circ_print_orientation_portrait);
        final String scaleText = options.scaleMode == CircExportHelper.PdfScaleMode.ACTUAL_SIZE
                ? getString(R.string.circ_print_scale_actual)
                : getString(R.string.circ_print_scale_fit);
        final String grayscaleSuffix = options.grayscale
                ? " · " + getString(R.string.circ_print_grayscale) : "";
        final String infoText = getString(R.string.circ_print_preview_info, paperText,
                orientationText, pageWidth, pageHeight,
                CircExportHelper.PDF_PAGE_MARGIN, scaleText, grayscaleSuffix, jobName);
        status.setText(R.string.circ_print_preview_ready);
        CircExportUi.showPrinterPreviewDialog(this, preview, infoText,
                new CircExportUi.PrinterPreviewListener() {
                    @Override
                    public void onPrint() {
                        launchPrint(jobName, file, attributes);
                    }

                    @Override
                    public void onSharePdf() {
                        launchSharePdf(file);
                    }

                    @Override
                    public void onSavePdf() {
                        pendingPrintPdfFile = file;
                        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("application/pdf")
                                .putExtra(Intent.EXTRA_TITLE, jobName);
                        try {
                            startActivityForResult(intent, REQUEST_EXPORT_PRINT_PDF);
                        } catch (ActivityNotFoundException error) {
                            showExportError(R.string.circ_print_save_error, error, true);
                        }
                    }
                });
    }

    private void launchSharePdf(File file) {
        final Uri uri;
        try {
            uri = CircFileProvider.getUriForFile(this, file);
        } catch (RuntimeException error) {
            showExportError(R.string.circ_print_save_error, error, true);
            return;
        }
        final Intent send = new Intent(Intent.ACTION_SEND)
                .setType("application/pdf")
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        send.setClipData(ClipData.newUri(getContentResolver(), file.getName(), uri));
        final List<ResolveInfo> targets = getPackageManager().queryIntentActivities(
                send, android.content.pm.PackageManager.MATCH_DEFAULT_ONLY);
        if (targets == null || targets.isEmpty()) {
            Toast.makeText(this, R.string.circ_print_share_no_target,
                    Toast.LENGTH_LONG).show();
            return;
        }
        final Intent chooser = Intent.createChooser(send,
                getString(R.string.circ_print_share_chooser));
        chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try {
            startActivity(chooser);
        } catch (ActivityNotFoundException error) {
            Toast.makeText(this, R.string.circ_print_share_no_target,
                    Toast.LENGTH_LONG).show();
        }
    }

    private void copyPendingPrintPdf(Uri uri) {
        final File source = pendingPrintPdfFile;
        if (source == null || !source.exists()) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return;
        }
        io.execute(() -> {
            try {
                try (InputStream in = new java.io.FileInputStream(source);
                        OutputStream out = getContentResolver().openOutputStream(uri, "w")) {
                    if (out == null) {
                        throw new IOException("Cannot open output stream");
                    }
                    final byte[] buffer = new byte[16 * 1024];
                    int read;
                    while ((read = in.read(buffer)) > 0) {
                        out.write(buffer, 0, read);
                    }
                    out.flush();
                }
                runOnUiThread(() -> {
                    if (isAlive()) {
                        status.setText(R.string.circ_print_saved);
                        Toast.makeText(this, R.string.circ_print_saved,
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException error) {
                showExportError(R.string.circ_print_save_error, error, true);
            }
        });
    }

    private void launchPrint(String jobName, File file, PrintAttributes attributes) {
        if (!isAlive()) {
            return;
        }
        final Object service = getSystemService(PRINT_SERVICE);
        final PrintManager manager = service instanceof PrintManager ? (PrintManager) service : null;
        if (manager == null) {
            showExportError(R.string.circ_print_error,
                    new IllegalStateException("Print service unavailable"), true);
            return;
        }
        try {
            manager.print(jobName,
                    new CircPrintHelper.PdfPrintDocumentAdapter(file, jobName, message ->
                            runOnUiThread(() -> {
                                if (!isAlive()) {
                                    return;
                                }
                                final String text = getString(R.string.circ_print_failed,
                                        message);
                                status.setText(text);
                                Toast.makeText(this, text, Toast.LENGTH_LONG).show();
                            })),
                    attributes);
            status.setText(R.string.circ_print_started);
            Toast.makeText(this, R.string.circ_print_started, Toast.LENGTH_SHORT).show();
        } catch (RuntimeException error) {
            showExportError(R.string.circ_print_error, error, true);
        }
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

    private void exportJpegDocument() {
        if (!requireExportableCircuit()) {
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(CircExportHelper.MIME_JPEG)
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".jpg");
        startActivityForResult(intent, REQUEST_EXPORT_JPEG);
    }

    private void exportGifDocument() {
        if (!requireExportableCircuit()) {
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(CircExportHelper.MIME_GIF)
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".gif");
        startActivityForResult(intent, REQUEST_EXPORT_GIF);
    }

    private void chooseBatchExport() {
        if (project == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        if (!hasExportableCircuit(project)) {
            Toast.makeText(this, R.string.circ_batch_empty_project,
                    Toast.LENGTH_SHORT).show();
            return;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_batch_title, "Batch export project circuits"))
                .setItems(new CharSequence[] {
                        getString(R.string.circ_batch_jpeg),
                        getString(R.string.circ_batch_gif),
                        getString(R.string.circ_batch_jpeg_dir),
                        getString(R.string.circ_batch_gif_dir),
                        getString(R.string.circ_batch_svg_dir),
                        getString(R.string.circ_batch_png_dir)
                }, (dialog, which) -> {
                    if (which <= 1) {
                        startBatchExport(which == 1);
                    } else if (which == 2) {
                        startBatchDirectoryExport(CircExportHelper.BatchOutputFormat.JPEG);
                    } else if (which == 3) {
                        startBatchDirectoryExport(CircExportHelper.BatchOutputFormat.GIF);
                    } else if (which == 4) {
                        startBatchDirectoryExport(CircExportHelper.BatchOutputFormat.SVG);
                    } else {
                        startBatchDirectoryExport(CircExportHelper.BatchOutputFormat.PNG);
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void startBatchExport(boolean gif) {
        if (project == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        if (!hasExportableCircuit(project)) {
            Toast.makeText(this, R.string.circ_batch_empty_project,
                    Toast.LENGTH_SHORT).show();
            return;
        }
        batchZipGif = gif;
        final String mainName = project.mainCircuitName();
        final String base = mainName == null || mainName.isEmpty()
                ? "circuits" : CircExportHelper.sanitizeFileName(mainName);
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/zip")
                .putExtra(Intent.EXTRA_TITLE, base + (gif ? "_gif.zip" : "_jpeg.zip"));
        startActivityForResult(intent, REQUEST_EXPORT_BATCH_ZIP);
    }

    private void startBatchDirectoryExport(CircExportHelper.BatchOutputFormat format) {
        if (project == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        if (!hasExportableCircuit(project)) {
            Toast.makeText(this, R.string.circ_batch_empty_project,
                    Toast.LENGTH_SHORT).show();
            return;
        }
        batchDirectoryFormat = format;
        final Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION
                        | Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                        | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        try {
            startActivityForResult(intent, REQUEST_EXPORT_BATCH_DIRECTORY);
        } catch (ActivityNotFoundException error) {
            showExportError(R.string.circ_batch_directory_error, error, true);
        }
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
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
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
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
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

    private void writeJpeg(Uri uri) {
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport();
        if (snapshot == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return;
        }
        final float scale = exportScale;
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            try {
                Bitmap bitmap = snapshot.render();
                try {
                    final Bitmap scaled = CircExportHelper.scaleForExport(bitmap, scale);
                    try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                        if (out == null) {
                            throw new IOException("Cannot open output stream");
                        }
                        CircExportHelper.writeJpeg(scaled, JpegCircuitExporter.DEFAULT_QUALITY,
                                out);
                    } finally {
                        if (scaled != bitmap) {
                            scaled.recycle();
                        }
                    }
                } finally {
                    bitmap.recycle();
                }
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, R.string.circ_jpeg_exported,
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_jpeg_error, error, true);
            }
        });
    }

    private void writeGif(Uri uri) {
        if (gifAnimated) {
            writeAnimatedGif(uri);
            return;
        }
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport();
        if (snapshot == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return;
        }
        final float scale = exportScale;
        final int delayCentis = gifDelayCentis;
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            try {
                Bitmap bitmap = snapshot.render();
                try {
                    final Bitmap scaled = CircExportHelper.scaleForExport(bitmap, scale);
                    try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                        if (out == null) {
                            throw new IOException("Cannot open output stream");
                        }
                        CircExportHelper.writeGif(scaled, delayCentis, out);
                    } finally {
                        if (scaled != bitmap) {
                            scaled.recycle();
                        }
                    }
                } finally {
                    bitmap.recycle();
                }
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, R.string.circ_gif_exported,
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_gif_error, error, true);
            }
        });
    }

    private void writeAnimatedGif(Uri uri) {
        final CircProject exportProject = project;
        final CircProject.Circuit exportCircuit = circuit;
        if (exportProject == null || exportCircuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        if (exportCircuit.components().isEmpty() && exportCircuit.wires().isEmpty()) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return;
        }
        final List<CircProjectEditor.PinSnapshot> pins = mapping == null
                ? List.of() : CircProjectEditor.captureInputPins(exportCircuit, mapping);
        final SimulationOptions.Config simOptions =
                CircSimulationOptionsStore.optionsFor(exportProject, exportCircuit.name());
        final boolean lightTheme = canvas.exportLightTheme();
        final boolean showPinValues = canvas.exportShowPinValues();
        final boolean showWireValues = canvas.exportShowWireValues();
        final int frames = Math.max(4, Math.min(30, gifFrameCount));
        final int steps = Math.max(1, Math.min(20, gifStepsPerFrame));
        final boolean halfSteps = gifUseHalfSteps;
        final int loopCount = gifLoopForever
                ? GifCircuitExporter.DEFAULT_LOOP_COUNT : 1;
        final float scale = exportScale;
        final int delayCentis = gifDelayCentis;
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            final List<Bitmap> rendered = new ArrayList<>();
            try {
                final CircSimulationMapper.MappingResult frameMapping =
                        SubcircuitExpander.expand(exportProject, exportCircuit.name());
                CircProjectEditor.restoreInputPins(exportCircuit, frameMapping, pins);
                final TimedSimulation timed = new TimedSimulation(frameMapping, simOptions);
                final long halfStepTicks = clockHalfStepTicks(frameMapping);
                for (int i = 0; i < frames; i++) {
                    final int frameIndex = i;
                    runOnUiThread(() -> {
                        if (isAlive()) {
                            status.setText(getString(R.string.circ_gif_anim_progress,
                                    frameIndex + 1, frames));
                        }
                    });
                    final TimedSimulation.Snapshot snapshot;
                    if (i == 0) {
                        snapshot = timed.resetTime();
                    } else {
                        final long delta = halfSteps ? halfStepTicks * steps : steps;
                        snapshot = timed.advanceTime(delta, delta);
                    }
                    final Map<Integer, Value> values = frameValues(exportCircuit,
                            frameMapping, snapshot.result());
                    final Bitmap bitmap = CircDocumentView.renderCircuitFrame(exportCircuit,
                            values, lightTheme, showPinValues, showWireValues);
                    if (bitmap == null) {
                        throw new IOException("Circuit has no drawable content");
                    }
                    final Bitmap scaled = CircExportHelper.scaleForExport(bitmap, scale);
                    if (scaled != bitmap) {
                        bitmap.recycle();
                    }
                    rendered.add(scaled);
                }
                if (rendered.isEmpty()) {
                    runOnUiThread(() -> {
                        if (isAlive()) {
                            Toast.makeText(this, R.string.circ_gif_anim_no_frames,
                                    Toast.LENGTH_SHORT).show();
                        }
                    });
                    return;
                }
                try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                    if (out == null) {
                        throw new IOException("Cannot open output stream");
                    }
                    CircExportHelper.writeAnimatedGif(rendered, delayCentis, loopCount, out);
                }
                final int frameCount = rendered.size();
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this,
                                getString(R.string.circ_gif_anim_exported, frameCount),
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_gif_error, error, true);
            } finally {
                for (Bitmap frame : rendered) {
                    if (frame != null && !frame.isRecycled()) {
                        frame.recycle();
                    }
                }
            }
        });
    }

    private static Map<Integer, Value> frameValues(CircProject.Circuit frameCircuit,
            CircSimulationMapper.MappingResult frameMapping, Simulator.Result result) {
        final Map<Integer, Value> values = new LinkedHashMap<>();
        for (int i = 0; i < frameCircuit.components().size(); i++) {
            final String id = "c" + i;
            final CircSimulationMapper.ComponentInfo info = frameMapping.info(id);
            if (info == null) {
                continue;
            }
            if (info.kind() == CircSimulationMapper.Kind.INPUT_PIN) {
                values.put(i, frameMapping.pinValue(id));
            } else if (info.kind() == CircSimulationMapper.Kind.OUTPUT_PIN) {
                values.put(i, frameMapping.read(result, id));
            }
        }
        return values;
    }

    private static long clockHalfStepTicks(CircSimulationMapper.MappingResult frameMapping) {
        long best = 0;
        for (String id : frameMapping.clockIds()) {
            final var clock = frameMapping.clockState(id);
            if (clock == null) {
                continue;
            }
            final long half = Math.max(1, clock.cycle() / 2);
            if (best == 0 || half < best) {
                best = half;
            }
        }
        return best > 0 ? best : 1;
    }

    private static boolean hasExportableCircuit(CircProject source) {
        if (source == null) {
            return false;
        }
        for (CircProject.Circuit item : source.circuits()) {
            if (!item.components().isEmpty() || !item.wires().isEmpty()) {
                return true;
            }
        }
        return false;
    }

    private static String summarizeFileNames(List<String> names) {
        final StringBuilder builder = new StringBuilder();
        final int limit = Math.min(names.size(), 8);
        for (int i = 0; i < limit; i++) {
            if (builder.length() > 0) {
                builder.append("、");
            }
            builder.append(names.get(i));
        }
        if (names.size() > limit) {
            builder.append("…");
        }
        return builder.toString();
    }

    private void writeBatchZip(Uri uri) {
        final CircProject exportProject = project;
        if (exportProject == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final boolean gif = batchZipGif;
        final float scale = exportScale;
        final int delayCentis = gifDelayCentis;
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            try {
                final Map<String, byte[]> files = BatchCircuitExporter.exportProject(
                        exportProject, null,
                        gif ? BatchCircuitExporter.Format.GIF : BatchCircuitExporter.Format.JPEG,
                        JpegCircuitExporter.DEFAULT_SCALE * scale,
                        JpegCircuitExporter.DEFAULT_QUALITY, delayCentis);
                if (files.isEmpty()) {
                    runOnUiThread(() -> {
                        if (isAlive()) {
                            Toast.makeText(this, R.string.circ_no_content,
                                    Toast.LENGTH_SHORT).show();
                        }
                    });
                    return;
                }
                try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                    if (out == null) {
                        throw new IOException("Cannot open output stream");
                    }
                    BatchCircuitExporter.writeZip(files, out);
                }
                final int count = files.size();
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this, getString(R.string.circ_batch_exported, count),
                                Toast.LENGTH_LONG).show();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_batch_error, error, true);
            }
        });
    }

    private void writeBatchDirectory(Uri treeUri) {
        final CircProject exportProject = project;
        if (exportProject == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
            return;
        }
        final CircExportHelper.BatchOutputFormat format = batchDirectoryFormat;
        final float scale = exportScale;
        final int delayCentis = gifDelayCentis;
        final android.content.Context appContext = getApplicationContext();
        io.execute(() -> {
            try {
                final Map<String, byte[]> files = CircExportHelper.buildBatchFiles(
                        exportProject, format, scale, JpegCircuitExporter.DEFAULT_QUALITY,
                        delayCentis);
                if (files.isEmpty()) {
                    runOnUiThread(() -> {
                        if (isAlive()) {
                            Toast.makeText(this, R.string.circ_batch_empty_project,
                                    Toast.LENGTH_SHORT).show();
                        }
                    });
                    return;
                }
                final CircExportHelper.DirectoryWriteResult result =
                        CircExportHelper.writeDirectoryToTree(appContext, treeUri, files);
                final String folderLabel = result.directoryName == null
                        || result.directoryName.isEmpty()
                        ? result.directoryUri : result.directoryName;
                final String summary = summarizeFileNames(result.fileNames);
                runOnUiThread(() -> {
                    if (isAlive()) {
                        Toast.makeText(this,
                                getString(R.string.circ_batch_directory_exported_named,
                                        result.count, folderLabel, result.directoryUri,
                                        summary),
                                Toast.LENGTH_LONG).show();
                    }
                });
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                showExportError(R.string.circ_batch_directory_error, error, true);
            }
        });
    }

    private void writePdf(Uri uri) {
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport(
                CircExportHelper.PDF_MAX_BITMAP_SIDE,
                CircExportHelper.PDF_MAX_BITMAP_PIXELS);
        if (snapshot == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return;
        }
        final float scale = exportScale;
        final android.content.ContentResolver resolver = getContentResolver();
        io.execute(() -> {
            try {
                Bitmap bitmap = snapshot.render();
                try {
                    final Bitmap scaled = CircExportHelper.scaleForExport(bitmap, scale);
                    try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                        if (out == null) {
                            throw new IOException("Cannot open output stream");
                        }
                        CircExportHelper.writePdf(scaled, out);
                    } finally {
                        if (scaled != bitmap) {
                            scaled.recycle();
                        }
                    }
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
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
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

    private String exportErrorPrefix(int messageFormat) {
        if (messageFormat == R.string.circ_print_error) {
            return "Unable to print: ";
        }
        if (messageFormat == R.string.circ_print_save_error) {
            return "Unable to save print PDF: ";
        }
        if (messageFormat == R.string.circ_print_failed) {
            return "Print failed: ";
        }
        if (messageFormat == R.string.circ_image_error) {
            return "Unable to export image: ";
        }
        if (messageFormat == R.string.circ_gif_error) {
            return "Unable to export GIF: ";
        }
        if (messageFormat == R.string.circ_export_sub_error) {
            return "Unable to export subcircuit: ";
        }
        if (messageFormat == R.string.circ_share_error) {
            return "Unable to share image: ";
        }
        if (messageFormat == R.string.circ_batch_directory_error) {
            return "Unable to export to folder: ";
        }
        if (messageFormat == R.string.circ_catalog_error) {
            return "Unable to read component catalog: ";
        }
        if (messageFormat == R.string.circ_merge_failed) {
            return "Merge failed: ";
        }
        if (messageFormat == R.string.circ_error) {
            return "Unable to read project: ";
        }
        return null;
    }

    private void showExportError(int messageFormat, Throwable error, boolean updateStatus) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        runOnUiThread(() -> {
            if (!isAlive()) {
                return;
            }
            final String englishPrefix = exportErrorPrefix(messageFormat);
            final String text = englishPrefix != null
                    ? PreferenceApplier.tr(this, preferences, getString(messageFormat, message),
                            englishPrefix + message)
                    : getString(messageFormat, message);
            if (updateStatus) {
                status.setText(text);
            }
            Toast.makeText(this, text, Toast.LENGTH_LONG).show();
        });
    }

    private void writeImage(Uri uri) {
        final CircDocumentView.ExportSnapshot snapshot = canvas.snapshotForExport();
        if (snapshot == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_no_content, "Nothing to export in the current circuit");
            return;
        }
        final float scale = exportScale;
        io.execute(() -> {
            try {
                Bitmap bitmap = snapshot.render();
                try {
                    final Bitmap scaled = CircExportHelper.scaleForExport(bitmap, scale);
                    try {
                        try (OutputStream out = getContentResolver().openOutputStream(uri, "w")) {
                            if (out == null) {
                                throw new IOException("Cannot open output stream");
                            }
                            if (!scaled.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                                throw new IOException("PNG encoding failed");
                            }
                        }
                    } finally {
                        if (scaled != bitmap) {
                            scaled.recycle();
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
        if (requestCode == REQUEST_EXPORT_BATCH_DIRECTORY) {
            try {
                getContentResolver().takePersistableUriPermission(uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                                | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
            } catch (SecurityException | IllegalArgumentException ignored) {
                // Tree access is still valid for the lifetime of this grant.
            }
            writeBatchDirectory(uri);
        } else if (requestCode == REQUEST_EXPORT_PRINT_PDF) {
            copyPendingPrintPdf(uri);
        } else if (requestCode == REQUEST_OPEN) {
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
        } else if (requestCode == REQUEST_EXPORT_JPEG) {
            writeJpeg(uri);
        } else if (requestCode == REQUEST_EXPORT_GIF) {
            writeGif(uri);
        } else if (requestCode == REQUEST_EXPORT_BATCH_ZIP) {
            writeBatchZip(uri);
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
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
            if (applyEdit(edited, getString(R.string.editor_hist_sim_options))) {
                Toast.makeText(this, R.string.sim_options_updated, Toast.LENGTH_SHORT).show();
            }
        });
    }

    private void openFpgaCommander() {
        if (project == null || circuit == null) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
                        applyEdit(updated, getString(R.string.editor_hist_pla_edit));
                    }
                });
            });
            return;
        }
        new android.app.AlertDialog.Builder(this)
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_select_pla, "Choose PLA component"))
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
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
                .setTitle(PreferenceApplier.tr(this, preferences, R.string.circ_select_memory, "Choose memory"))
                .setItems(labels.toArray(new String[0]), (dialog, which) ->
                        HexEditorActivity.open(this, mapping.memoryDefinition(ids.get(which)),
                                labels.get(which)))
                .show();
    }

    @Override
    public void onInputPinTapped(CircProject.Component component) {
        if (circuit == null) {
            return;
        }
        onPokeTargetTapped(circuit.components().indexOf(component), component);
    }

    @Override
    public void onPokeTargetTapped(int index, CircProject.Component component) {
        if (mapping == null || circuit == null || component == null) {
            return;
        }
        if (index < 0 || index >= circuit.components().size()) {
            return;
        }
        if (CircAnnotations.isAnnotation(component)) {
            return;
        }
        if (CircPokeSupport.isPokeableName(component.name())) {
            applyPoke("c" + index, component);
            return;
        }
        if (project != null && project.circuit(component.name()) != null) {
            showSubcircuitPokeDialog(index, component);
            return;
        }
        Toast.makeText(this, getString(R.string.annotation_unsupported_component,
                component.name()), Toast.LENGTH_SHORT).show();
    }

    private void toggleRun() {
        if (!controller.hasSimulation()) {
            PreferenceApplier.toast(this, preferences, R.string.circ_none, "Open a project first");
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
        userChangedSpeed = false;
        applyPreferenceSpeed();
        updateRunControls();
    }

    private void cycleSpeed() {
        userChangedSpeed = true;
        controller.cycleSpeed();
        updateRunControls();
    }

    /** Applies the stored default simulation speed unless the user changed it this session. */
    private void applyPreferenceSpeed() {
        if (preferences == null) {
            return;
        }
        final int index = PreferencesStore.clampSpeedIndex(preferences.getSimSpeedIndex());
        final double target = PreferencesStore.SPEED_VALUES[index];
        int guard = 0;
        while (Math.abs(controller.speed() - target) > 1e-6 && guard < 8) {
            controller.cycleSpeed();
            guard++;
        }
    }

    private void applyPreferencesUi() {
        if (preferences == null) {
            preferences = new PreferencesStore(this);
        }
        final PreferenceApplier.Palette palette =
                PreferenceApplier.resolvePalette(this, preferences);
        View root = findViewById(R.id.circ_root);
        if (root != null) {
            root.setBackgroundColor(palette.background);
        }
        PreferenceApplier.tintPanel(status, palette, true);
        PreferenceApplier.tintPanel(simStatus, palette, false);
        PreferenceApplier.tintPanel(saveStatus, palette, false);
        PreferenceApplier.tintPanel(outputs, palette, false);
        PreferenceApplier.tintPanel(editStatus, palette, false);
        if (hierarchyPanel != null) {
            hierarchyPanel.setBackgroundColor(palette.panel);
        }
        TextView hierarchyTitle = findViewById(R.id.hierarchy_title);
        if (hierarchyTitle != null) {
            hierarchyTitle.setTextColor(palette.textPrimary);
        }
        if (hierarchyBreadcrumb != null) {
            hierarchyBreadcrumb.setTextColor(palette.light
                    ? 0xFF0284C7 : getColor(R.color.accent));
        }
        if (canvas != null) {
            canvas.setRenderPreferences(palette.light, preferences.getShowPinValues(),
                    preferences.getShowWireValues());
            canvas.setCanvasPreferences(preferences.getShowGrid(),
                    preferences.getSnapToGrid(),
                    PreferenceApplier.resolveGridSize(preferences));
        }
        updateRunControls();
    }

    @Override
    protected void onResume() {
        super.onResume();
        applyPreferencesUi();
    }

    private void updateRunControls() {
        final boolean english = PreferenceApplier.isEnglish(preferences);
        if (startButton != null) {
            startButton.setText(controller.isRunning()
                    ? PreferenceApplier.pick(preferences, getString(R.string.circ_pause), "Pause")
                    : PreferenceApplier.pick(preferences, getString(R.string.circ_start), "Start"));
        }
        if (speedButton != null) {
            speedButton.setText(english
                    ? "Speed " + controller.speedLabel()
                    : getString(R.string.circ_speed, controller.speedLabel()));
        }
        updateSimStatus();
    }

    private void updateSimStatus() {
        if (simStatus == null) {
            return;
        }
        final boolean english = PreferenceApplier.isEnglish(preferences);
        if (timedSimulation == null || circuit == null) {
            simStatus.setText(PreferenceApplier.pick(preferences,
                    getString(R.string.circ_sim_idle), "Idle"));
            return;
        }
        final String state = controller.isRunning()
                ? PreferenceApplier.pick(preferences, getString(R.string.circ_running), "Running")
                : PreferenceApplier.pick(preferences, getString(R.string.circ_paused), "Paused");
        if (english) {
            simStatus.setText(state + " | " + timedSimulation.ticks() + " ticks, "
                    + timedSimulation.millis() + " ms | " + controller.speedLabel());
        } else {
            simStatus.setText(getString(R.string.circ_sim_status, state,
                    timedSimulation.ticks(), timedSimulation.millis(), controller.speedLabel()));
        }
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
        if (hierarchyOpen) {
            refreshHierarchyPanel();
        }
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

    /** Read-only Canvas preview of the draft custom appearance shapes. */
    private static final class SymbolPreviewView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private List<CircuitAppearance.Shape> shapes = new ArrayList<>();
        private String label = "";

        SymbolPreviewView(android.content.Context context) {
            super(context);
            setBackgroundColor(Color.parseColor("#0F172A"));
        }

        void setData(List<CircuitAppearance.Shape> data, String symbolLabel) {
            shapes = new ArrayList<>(data);
            label = symbolLabel == null ? "" : symbolLabel;
            invalidate();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            final float width = getWidth();
            final float height = getHeight();
            if (width <= 0 || height <= 0) {
                return;
            }
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1f);
            paint.setColor(Color.parseColor("#334155"));
            canvas.drawRect(1f, 1f, width - 1f, height - 1f, paint);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.parseColor("#7DD3FC"));
            paint.setTextSize(13f);
            canvas.drawText(label, 10f, 18f, paint);
            if (shapes.isEmpty()) {
                paint.setStyle(Paint.Style.STROKE);
                paint.setColor(Color.parseColor("#94A3B8"));
                paint.setStrokeWidth(2f);
                canvas.drawRoundRect(new RectF(width / 2f - 70f, height / 2f - 30f,
                        width / 2f + 70f, height / 2f + 30f), 8f, 8f, paint);
                paint.setStyle(Paint.Style.FILL);
                paint.setTextAlign(Paint.Align.CENTER);
                canvas.drawText(label, width / 2f, height / 2f + 5f, paint);
                paint.setTextAlign(Paint.Align.LEFT);
                return;
            }
            float minX = Float.MAX_VALUE;
            float minY = Float.MAX_VALUE;
            float maxX = -Float.MAX_VALUE;
            float maxY = -Float.MAX_VALUE;
            for (final CircuitAppearance.Shape shape : shapes) {
                final float[] bounds = shapeBounds(shape);
                if (bounds == null) {
                    continue;
                }
                minX = Math.min(minX, bounds[0]);
                minY = Math.min(minY, bounds[1]);
                maxX = Math.max(maxX, bounds[2]);
                maxY = Math.max(maxY, bounds[3]);
            }
            if (minX > maxX || minY > maxY) {
                minX = 0;
                minY = 0;
                maxX = 80;
                maxY = 60;
            }
            final float padX = 24f;
            final float padTop = 30f;
            final float padBottom = 16f;
            final float worldW = Math.max(1f, maxX - minX);
            final float worldH = Math.max(1f, maxY - minY);
            final float scale = Math.min((width - 2f * padX) / worldW,
                    (height - padTop - padBottom) / worldH);
            final float originX = padX - minX * scale
                    + ((width - 2f * padX) - worldW * scale) / 2f;
            final float originY = padTop - minY * scale
                    + ((height - padTop - padBottom) - worldH * scale) / 2f;
            for (final CircuitAppearance.Shape shape : shapes) {
                drawShape(canvas, shape, originX, originY, scale);
            }
        }

        private static float[] shapeBounds(CircuitAppearance.Shape shape) {
            if (shape.unknown) {
                return null;
            }
            switch (shape.kind) {
                case "rect":
                    return new float[] {shape.x, shape.y, shape.x + shape.width,
                            shape.y + shape.height};
                case "ellipse":
                    return new float[] {shape.cx - shape.rx, shape.cy - shape.ry,
                            shape.cx + shape.rx, shape.cy + shape.ry};
                case "line":
                    return new float[] {Math.min(shape.x1, shape.x2),
                            Math.min(shape.y1, shape.y2),
                            Math.max(shape.x1, shape.x2), Math.max(shape.y1, shape.y2)};
                case "polyline":
                case "polygon": {
                    final String[] tokens = shape.points.trim().split("[ ,\n\r\t]+");
                    if (tokens.length < 2) {
                        return null;
                    }
                    float lx = Float.MAX_VALUE;
                    float ly = Float.MAX_VALUE;
                    float hx = -Float.MAX_VALUE;
                    float hy = -Float.MAX_VALUE;
                    try {
                        for (int i = 0; i + 1 < tokens.length; i += 2) {
                            final float px = Integer.parseInt(tokens[i]);
                            final float py = Integer.parseInt(tokens[i + 1]);
                            lx = Math.min(lx, px);
                            ly = Math.min(ly, py);
                            hx = Math.max(hx, px);
                            hy = Math.max(hy, py);
                        }
                    } catch (NumberFormatException error) {
                        return null;
                    }
                    return new float[] {lx, ly, hx, hy};
                }
                case "text":
                    return new float[] {shape.x, shape.y - shape.fontSize,
                            shape.x + Math.max(20, shape.text.length() * shape.fontSize * 0.6f),
                            shape.y};
                case "circ-anchor":
                case "circ-port":
                    return new float[] {shape.x - 4, shape.y - 4, shape.x + 4, shape.y + 4};
                case "path": {
                    final PathSample sample = sampleSvgPath(shape.path);
                    if (sample == null || sample.points.isEmpty()) {
                        return null;
                    }
                    float lx = Float.MAX_VALUE;
                    float ly = Float.MAX_VALUE;
                    float hx = -Float.MAX_VALUE;
                    float hy = -Float.MAX_VALUE;
                    for (final float[] point : sample.points) {
                        lx = Math.min(lx, point[0]);
                        ly = Math.min(ly, point[1]);
                        hx = Math.max(hx, point[0]);
                        hy = Math.max(hy, point[1]);
                    }
                    return new float[] {lx, ly, hx, hy};
                }
                case "curve":
                    return new float[] {
                            Math.min(shape.x1, Math.min(shape.controlX, shape.x2)),
                            Math.min(shape.y1, Math.min(shape.controlY, shape.y2)),
                            Math.max(shape.x1, Math.max(shape.controlX, shape.x2)),
                            Math.max(shape.y1, Math.max(shape.controlY, shape.y2))};
                case "image":
                    return new float[] {shape.x, shape.y, shape.x + shape.width,
                            shape.y + shape.height};
                default:
                    return null;
            }
        }

        private void drawShape(Canvas canvas, CircuitAppearance.Shape shape,
                float originX, float originY, float scale) {
            if (shape.unknown) {
                return;
            }
            switch (shape.kind) {
                case "rect": {
                    final RectF rect = new RectF(
                            originX + shape.x * scale, originY + shape.y * scale,
                            originX + (shape.x + shape.width) * scale,
                            originY + (shape.y + shape.height) * scale);
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor(parseColor(shape.fill));
                    if (shape.cornerRadius > 0) {
                        canvas.drawRoundRect(rect, shape.cornerRadius * scale,
                                shape.cornerRadius * scale, paint);
                    } else {
                        canvas.drawRect(rect, paint);
                    }
                    paint.setStyle(Paint.Style.STROKE);
                    paint.setStrokeWidth(Math.max(1f, shape.strokeWidth * scale));
                    paint.setColor(parseColor(shape.stroke));
                    if (shape.cornerRadius > 0) {
                        canvas.drawRoundRect(rect, shape.cornerRadius * scale,
                                shape.cornerRadius * scale, paint);
                    } else {
                        canvas.drawRect(rect, paint);
                    }
                    break;
                }
                case "ellipse": {
                    final RectF rect = new RectF(
                            originX + (shape.cx - shape.rx) * scale,
                            originY + (shape.cy - shape.ry) * scale,
                            originX + (shape.cx + shape.rx) * scale,
                            originY + (shape.cy + shape.ry) * scale);
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor(parseColor(shape.fill));
                    canvas.drawOval(rect, paint);
                    paint.setStyle(Paint.Style.STROKE);
                    paint.setStrokeWidth(Math.max(1f, shape.strokeWidth * scale));
                    paint.setColor(parseColor(shape.stroke));
                    canvas.drawOval(rect, paint);
                    break;
                }
                case "line":
                    paint.setStyle(Paint.Style.STROKE);
                    paint.setStrokeWidth(Math.max(1f, shape.strokeWidth * scale));
                    paint.setColor(parseColor(shape.stroke));
                    canvas.drawLine(originX + shape.x1 * scale, originY + shape.y1 * scale,
                            originX + shape.x2 * scale, originY + shape.y2 * scale, paint);
                    break;
                case "polyline":
                case "polygon": {
                    final String[] tokens = shape.points.trim().split("[ ,\n\r\t]+");
                    final Path path = new Path();
                    boolean started = false;
                    try {
                        for (int i = 0; i + 1 < tokens.length; i += 2) {
                            final float px = originX + Integer.parseInt(tokens[i]) * scale;
                            final float py = originY + Integer.parseInt(tokens[i + 1]) * scale;
                            if (!started) {
                                path.moveTo(px, py);
                                started = true;
                            } else {
                                path.lineTo(px, py);
                            }
                        }
                    } catch (NumberFormatException error) {
                        break;
                    }
                    if (!started) {
                        break;
                    }
                    if ("polygon".equals(shape.kind)) {
                        path.close();
                        paint.setStyle(Paint.Style.FILL);
                        paint.setColor(parseColor(shape.fill));
                        canvas.drawPath(path, paint);
                    }
                    paint.setStyle(Paint.Style.STROKE);
                    paint.setStrokeWidth(Math.max(1f, shape.strokeWidth * scale));
                    paint.setColor(parseColor(shape.stroke));
                    canvas.drawPath(path, paint);
                    break;
                }
                case "text":
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor(parseColor(shape.fill));
                    paint.setTextSize(Math.max(8f, shape.fontSize * scale));
                    int style = Typeface.NORMAL;
                    if ("italic".equals(shape.fontStyle)) {
                        style |= Typeface.ITALIC;
                    }
                    if ("bold".equals(shape.fontWeight)) {
                        style |= Typeface.BOLD;
                    }
                    paint.setTypeface(Typeface.create(shape.fontFamily, style));
                    if ("middle".equals(shape.textAnchor)) {
                        paint.setTextAlign(Paint.Align.CENTER);
                    } else if ("end".equals(shape.textAnchor)) {
                        paint.setTextAlign(Paint.Align.RIGHT);
                    } else {
                        paint.setTextAlign(Paint.Align.LEFT);
                    }
                    canvas.drawText(shape.text, originX + shape.x * scale,
                            originY + shape.y * scale, paint);
                    paint.setTextAlign(Paint.Align.LEFT);
                    paint.setTypeface(Typeface.DEFAULT);
                    break;
                case "circ-anchor": {
                    final float px = originX + shape.x * scale;
                    final float py = originY + shape.y * scale;
                    paint.setStyle(Paint.Style.STROKE);
                    paint.setStrokeWidth(1.5f);
                    paint.setColor(Color.parseColor("#38BDF8"));
                    canvas.drawCircle(px, py, 5f, paint);
                    canvas.drawLine(px - 8f, py, px + 8f, py, paint);
                    canvas.drawLine(px, py - 8f, px, py + 8f, paint);
                    break;
                }
                case "circ-port": {
                    final float px = originX + shape.x * scale;
                    final float py = originY + shape.y * scale;
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor("out".equals(shape.dir)
                            ? Color.parseColor("#F59E0B") : Color.parseColor("#22C55E"));
                    canvas.drawCircle(px, py, 5f, paint);
                    paint.setColor(Color.parseColor("#E2E8F0"));
                    paint.setTextSize(10f);
                    canvas.drawText("out".equals(shape.dir) ? "O" : "I", px - 3f, py + 3f, paint);
                    break;
                }
                case "path": {
                    final PathSample sample = sampleSvgPath(shape.path);
                    if (sample == null || sample.points.isEmpty()) {
                        paint.setStyle(Paint.Style.FILL);
                        paint.setColor(Color.parseColor("#64748B"));
                        paint.setTextSize(10f);
                        canvas.drawText("path", originX + 4f, originY + 14f, paint);
                        break;
                    }
                    final Path path = new Path();
                    boolean first = true;
                    for (final float[] point : sample.points) {
                        final float px = originX + point[0] * scale;
                        final float py = originY + point[1] * scale;
                        if (first) {
                            path.moveTo(px, py);
                            first = false;
                        } else {
                            path.lineTo(px, py);
                        }
                    }
                    if (sample.closed) {
                        path.close();
                    }
                    if (!"none".equalsIgnoreCase(shape.fill)) {
                        paint.setStyle(Paint.Style.FILL);
                        paint.setColor(parseColor(shape.fill));
                        canvas.drawPath(path, paint);
                    }
                    if (!"none".equalsIgnoreCase(shape.stroke)) {
                        paint.setStyle(Paint.Style.STROKE);
                        paint.setStrokeWidth(Math.max(1f, shape.strokeWidth * scale));
                        paint.setColor(parseColor(shape.stroke));
                        canvas.drawPath(path, paint);
                    }
                    break;
                }
                case "curve": {
                    final Path path = new Path();
                    path.moveTo(originX + shape.x1 * scale, originY + shape.y1 * scale);
                    path.quadTo(originX + shape.controlX * scale,
                            originY + shape.controlY * scale,
                            originX + shape.x2 * scale, originY + shape.y2 * scale);
                    if (!"none".equalsIgnoreCase(shape.fill)) {
                        paint.setStyle(Paint.Style.FILL);
                        paint.setColor(parseColor(shape.fill));
                        canvas.drawPath(path, paint);
                    }
                    if (!"none".equalsIgnoreCase(shape.stroke)) {
                        paint.setStyle(Paint.Style.STROKE);
                        paint.setStrokeWidth(Math.max(1f, shape.strokeWidth * scale));
                        paint.setColor(parseColor(shape.stroke));
                        canvas.drawPath(path, paint);
                    }
                    break;
                }
                case "image": {
                    final RectF rect = new RectF(
                            originX + shape.x * scale, originY + shape.y * scale,
                            originX + (shape.x + shape.width) * scale,
                            originY + (shape.y + shape.height) * scale);
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor(Color.parseColor("#1E293B"));
                    canvas.drawRect(rect, paint);
                    paint.setStyle(Paint.Style.STROKE);
                    paint.setStrokeWidth(1.5f);
                    paint.setColor(Color.parseColor("#94A3B8"));
                    canvas.drawRect(rect, paint);
                    canvas.drawLine(rect.left, rect.top, rect.right, rect.bottom, paint);
                    canvas.drawLine(rect.left, rect.bottom, rect.right, rect.top, paint);
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor(Color.parseColor("#CBD5E1"));
                    paint.setTextAlign(Paint.Align.CENTER);
                    paint.setTextSize(Math.max(7f, Math.min(11f, rect.width() / 6f)));
                    canvas.drawText("Image", rect.centerX(), rect.centerY() - 2f, paint);
                    paint.setTextSize(Math.max(6f, Math.min(9f, rect.width() / 8f)));
                    canvas.drawText(shape.href.isEmpty() ? "(no href)" : sourceLabel(shape.href),
                            rect.centerX(), rect.centerY() + 12f, paint);
                    paint.setTextAlign(Paint.Align.LEFT);
                    break;
                }
                default:
                    break;
            }
        }

        private static final class PathSample {
            final java.util.List<float[]> points = new ArrayList<>();
            boolean closed;
        }

        private static String sourceLabel(String source) {
            final String trimmed = source.trim();
            if (trimmed.startsWith("data:")) {
                return "data:";
            }
            final int slash = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'));
            final String name = slash >= 0 ? trimmed.substring(slash + 1) : trimmed;
            return name.length() > 24 ? name.substring(0, 24) + "\u2026" : name;
        }

        /** Samples the supported SVG path subset into polyline points for preview. */
        private static PathSample sampleSvgPath(String d) {
            if (d == null) {
                return null;
            }
            final PathSample out = new PathSample();
            float cx = 0f;
            float cy = 0f;
            float startX = 0f;
            float startY = 0f;
            float lastCtrlX = 0f;
            float lastCtrlY = 0f;
            char lastCmd = 0;
            char cmd = 0;
            int i = 0;
            final int n = d.length();
            int guard = 0;
            while (i < n && guard++ < 8192) {
                final char ch = d.charAt(i);
                if (Character.isWhitespace(ch) || ch == ',') {
                    i++;
                    continue;
                }
                if (Character.isLetter(ch)) {
                    cmd = ch;
                    i++;
                    if (cmd == 'Z' || cmd == 'z') {
                        out.closed = true;
                        cx = startX;
                        cy = startY;
                        lastCmd = cmd;
                        continue;
                    }
                    continue;
                }
                final float[] first = readNumber(d, i);
                if (first == null) {
                    return out.points.isEmpty() ? null : out;
                }
                i = (int) first[1];
                final float x = first[0];
                if (cmd == 0) {
                    return null;
                }
                final boolean rel = Character.isLowerCase(cmd);
                final char up = Character.toUpperCase(cmd);
                if (up == 'M') {
                    final float[] second = readNumber(d, i);
                    if (second == null) {
                        return out.points.isEmpty() ? null : out;
                    }
                    i = (int) second[1];
                    final float y = second[0];
                    cx = rel ? cx + x : x;
                    cy = rel ? cy + y : y;
                    startX = cx;
                    startY = cy;
                    out.points.add(new float[] {cx, cy});
                    cmd = rel ? 'l' : 'L';
                    lastCmd = up;
                    continue;
                }
                if (up == 'H') {
                    cx = rel ? cx + x : x;
                    out.points.add(new float[] {cx, cy});
                    lastCmd = up;
                    continue;
                }
                if (up == 'V') {
                    cy = rel ? cy + x : x;
                    out.points.add(new float[] {cx, cy});
                    lastCmd = up;
                    continue;
                }
                final float[] second = readNumber(d, i);
                if (second == null) {
                    return out.points.isEmpty() ? null : out;
                }
                i = (int) second[1];
                final float y = second[0];
                if (up == 'L') {
                    cx = rel ? cx + x : x;
                    cy = rel ? cy + y : y;
                    out.points.add(new float[] {cx, cy});
                    lastCmd = up;
                    continue;
                }
                if (up == 'Q' || up == 'T') {
                    float qx;
                    float qy;
                    float ex;
                    float ey;
                    if (up == 'Q') {
                        final float[] third = readNumber(d, i);
                        if (third == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) third[1];
                        final float[] fourth = readNumber(d, i);
                        if (fourth == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) fourth[1];
                        qx = rel ? cx + x : x;
                        qy = rel ? cy + y : y;
                        ex = rel ? cx + third[0] : third[0];
                        ey = rel ? cy + fourth[0] : fourth[0];
                        lastCtrlX = qx;
                        lastCtrlY = qy;
                    } else {
                        qx = (lastCmd == 'Q' || lastCmd == 'T') ? 2 * cx - lastCtrlX : cx;
                        qy = (lastCmd == 'Q' || lastCmd == 'T') ? 2 * cy - lastCtrlY : cy;
                        ex = rel ? cx + x : x;
                        ey = rel ? cy + y : y;
                        lastCtrlX = qx;
                        lastCtrlY = qy;
                    }
                    sampleQuadratic(out.points, cx, cy, qx, qy, ex, ey);
                    cx = ex;
                    cy = ey;
                    lastCmd = up;
                    continue;
                }
                if (up == 'C' || up == 'S') {
                    float c1x;
                    float c1y;
                    float c2x;
                    float c2y;
                    float ex;
                    float ey;
                    if (up == 'C') {
                        final float[] third = readNumber(d, i);
                        if (third == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) third[1];
                        final float[] fourth = readNumber(d, i);
                        if (fourth == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) fourth[1];
                        final float[] fifth = readNumber(d, i);
                        if (fifth == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) fifth[1];
                        final float[] sixth = readNumber(d, i);
                        if (sixth == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) sixth[1];
                        c1x = rel ? cx + x : x;
                        c1y = rel ? cy + y : y;
                        c2x = rel ? cx + third[0] : third[0];
                        c2y = rel ? cy + fourth[0] : fourth[0];
                        ex = rel ? cx + fifth[0] : fifth[0];
                        ey = rel ? cy + sixth[0] : sixth[0];
                    } else {
                        c1x = (lastCmd == 'C' || lastCmd == 'S') ? 2 * cx - lastCtrlX : cx;
                        c1y = (lastCmd == 'C' || lastCmd == 'S') ? 2 * cy - lastCtrlY : cy;
                        c2x = rel ? cx + x : x;
                        c2y = rel ? cy + y : y;
                        final float[] third = readNumber(d, i);
                        if (third == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) third[1];
                        final float[] fourth = readNumber(d, i);
                        if (fourth == null) {
                            return out.points.isEmpty() ? null : out;
                        }
                        i = (int) fourth[1];
                        ex = rel ? cx + third[0] : third[0];
                        ey = rel ? cy + fourth[0] : fourth[0];
                    }
                    sampleCubic(out.points, cx, cy, c1x, c1y, c2x, c2y, ex, ey);
                    lastCtrlX = c2x;
                    lastCtrlY = c2y;
                    cx = ex;
                    cy = ey;
                    lastCmd = up;
                    continue;
                }
                return out.points.isEmpty() ? null : out;
            }
            return out;
        }

        private static float[] readNumber(String text, int start) {
            int i = start;
            final int n = text.length();
            while (i < n && (Character.isWhitespace(text.charAt(i)) || text.charAt(i) == ',')) {
                i++;
            }
            final int begin = i;
            if (i < n && (text.charAt(i) == '+' || text.charAt(i) == '-')) {
                i++;
            }
            boolean dot = false;
            while (i < n) {
                final char c = text.charAt(i);
                if (Character.isDigit(c)) {
                    i++;
                } else if (c == '.' && !dot) {
                    dot = true;
                    i++;
                } else {
                    break;
                }
            }
            if (i < n && (text.charAt(i) == 'e' || text.charAt(i) == 'E')) {
                final int save = i;
                i++;
                if (i < n && (text.charAt(i) == '+' || text.charAt(i) == '-')) {
                    i++;
                }
                final int digitsStart = i;
                while (i < n && Character.isDigit(text.charAt(i))) {
                    i++;
                }
                if (i == digitsStart) {
                    i = save;
                }
            }
            if (i == begin) {
                return null;
            }
            try {
                final float value = Float.parseFloat(text.substring(begin, i));
                return new float[] {value, i};
            } catch (NumberFormatException error) {
                return null;
            }
        }

        private static void sampleQuadratic(java.util.List<float[]> points,
                float x0, float y0, float cx, float cy, float x1, float y1) {
            for (int step = 1; step <= 12; step++) {
                final float t = step / 12f;
                final float u = 1f - t;
                final float px = u * u * x0 + 2f * u * t * cx + t * t * x1;
                final float py = u * u * y0 + 2f * u * t * cy + t * t * y1;
                points.add(new float[] {px, py});
            }
        }

        private static void sampleCubic(java.util.List<float[]> points,
                float x0, float y0, float c1x, float c1y, float c2x, float c2y,
                float x1, float y1) {
            for (int step = 1; step <= 16; step++) {
                final float t = step / 16f;
                final float u = 1f - t;
                final float px = u * u * u * x0 + 3f * u * u * t * c1x
                        + 3f * u * t * t * c2x + t * t * t * x1;
                final float py = u * u * u * y0 + 3f * u * u * t * c1y
                        + 3f * u * t * t * c2y + t * t * t * y1;
                points.add(new float[] {px, py});
            }
        }

        private static int parseColor(String value) {
            if (value == null || "none".equalsIgnoreCase(value)) {
                return Color.TRANSPARENT;
            }
            try {
                return Color.parseColor(value);
            } catch (IllegalArgumentException error) {
                return Color.BLACK;
            }
        }
    }
}
