package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.content.res.AssetManager;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircXmlReader;
import com.logisim.evolution.mobile.core.FpgaBoard;
import com.logisim.evolution.mobile.core.FpgaBoardCatalog;
import com.logisim.evolution.mobile.core.FpgaCircuitPorts;
import com.logisim.evolution.mobile.core.FpgaConstraints;
import com.logisim.evolution.mobile.core.FpgaDirection;
import com.logisim.evolution.mobile.core.FpgaDrc;
import com.logisim.evolution.mobile.core.FpgaHdlGenerator;
import com.logisim.evolution.mobile.core.FpgaNetlist;
import com.logisim.evolution.mobile.core.FpgaPinAssignment;
import com.logisim.evolution.mobile.core.FpgaPort;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

/**
 * FPGA Commander UI over the FPGA core: board selection from assets, circuit port extraction,
 * automatic pin assignment, assignment editing, DRC report and constraints export via SAF.
 */
public final class FpgaCommanderActivity extends Activity {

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
        PreferenceApplier.localize(this, R.id.btn_fpga_board, preferences, R.string.fpga_choose_board, "Choose board");
        PreferenceApplier.localize(this, R.id.btn_fpga_edit_board, preferences, R.string.fpga_edit_board, "Edit board");
        PreferenceApplier.localize(this, R.id.btn_fpga_extract, preferences, R.string.fpga_extract_ports, "Extract ports");
        PreferenceApplier.localize(this, R.id.btn_fpga_auto, preferences, R.string.fpga_auto_assign, "Auto assign");
        PreferenceApplier.localize(this, R.id.btn_fpga_drc, preferences, R.string.fpga_run_drc, "Run DRC");
        PreferenceApplier.localize(this, R.id.btn_fpga_report, preferences, R.string.fpga_report_action, "Flow report");
        PreferenceApplier.localize(this, R.id.btn_fpga_export_text, preferences, R.string.fpga_export_text, "Export text");
        PreferenceApplier.localize(this, R.id.btn_fpga_export_csv, preferences, R.string.fpga_export_csv, "Export CSV");
        PreferenceApplier.localize(this, R.id.btn_fpga_vhdl, preferences, R.string.fpga_export_vhdl, "Export VHDL");
        PreferenceApplier.localize(this, R.id.btn_fpga_verilog, preferences, R.string.fpga_export_verilog, "Export Verilog");
        PreferenceApplier.localize(this, R.id.btn_fpga_clear, preferences, R.string.fpga_clear_assignments, "Clear");
        PreferenceApplier.localize(this, R.id.btn_fpga_back, preferences, R.string.fpga_back, "Back");
    }

    public static final String EXTRA_PROJECT_XML = "com.logisim.evolution.mobile.extra.FPGA_PROJECT_XML";
    public static final String EXTRA_CIRCUIT_NAME =
            "com.logisim.evolution.mobile.extra.FPGA_CIRCUIT_NAME";

    private static final int REQUEST_EXPORT_TEXT = 51;
    private static final int REQUEST_EXPORT_CSV = 52;
    private static final int REQUEST_EXPORT_REPORT = 53;
    private static final int REQUEST_EXPORT_VHDL = 54;
    private static final int REQUEST_EXPORT_VERILOG = 55;
    private static final String BOARDS_DIR = "boards";

    private static final int COLOR_TEXT = 0xFFE2E8F0;
    private static final int COLOR_TEXT_DIM = 0xFF94A3B8;
    private static final int COLOR_ERROR = 0xFFF87171;
    private static final int COLOR_ACCENT = 0xFF38BDF8;

    /** Opens the FPGA Commander for an existing project XML document. */
    public static void open(Context context, String projectXml, String circuitName) {
        if (context == null) {
            return;
        }
        final Intent intent = new Intent(context, FpgaCommanderActivity.class)
                .putExtra(EXTRA_PROJECT_XML, projectXml == null ? "" : projectXml)
                .putExtra(EXTRA_CIRCUIT_NAME, circuitName == null ? "" : circuitName);
        context.startActivity(intent);
    }

    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final ExecutorService reportIo = Executors.newSingleThreadExecutor();
    private TextView status;
    private TextView boardInfo;
    private TextView drcReport;
    private LinearLayout assignmentsContainer;

    private FpgaBoardCatalog catalog;
    private FpgaBoard selectedBoard;
    private List<FpgaPort> ports = new ArrayList<>();
    private List<FpgaPinAssignment> assignments = new ArrayList<>();

    private String projectXml = "";
    private String circuitName = "";
    private CircProject project;
    private String pendingExportText;
    private String pendingExportName;
    private String pendingExportNote = "";

    private AlertDialog reportProgressDialog;
    private Future<?> reportTask;
    private volatile int activeReportGeneration = 0;
    private String lastReportText = "";

    private FpgaDrc.Report lastDrcReport;
    private String lastDrcError = "";
    private int autoAssignRuns = 0;
    private int lastAutoAssignedPorts = -1;
    private int lastAutoAssignedPins = 0;
    private String lastConstraintExportName = "";
    private String lastHdlExportName = "";
    private String lastReportExportName = "";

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
        setContentView(R.layout.activity_fpga_commander);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });

        status = findViewById(R.id.fpga_status);
        boardInfo = findViewById(R.id.fpga_board_info);
        drcReport = findViewById(R.id.fpga_drc_report);
        assignmentsContainer = findViewById(R.id.fpga_assignments);

        final Intent intent = getIntent();
        if (intent != null) {
            final String xml = intent.getStringExtra(EXTRA_PROJECT_XML);
            final String circuit = intent.getStringExtra(EXTRA_CIRCUIT_NAME);
            projectXml = xml == null ? "" : xml;
            circuitName = circuit == null ? "" : circuit;
        }

        findViewById(R.id.btn_fpga_board).setOnClickListener(view -> showBoardChooser());
        findViewById(R.id.btn_fpga_edit_board).setOnClickListener(view -> {
            if (selectedBoard == null) {
                setStatus(getString(R.string.fpga_need_board), true);
                showToast(getString(R.string.fpga_need_board));
                return;
            }
            FpgaBoardEditorActivity.open(this, selectedBoard.id());
        });
        findViewById(R.id.btn_fpga_extract).setOnClickListener(view -> extractPortsAsync(true));
        findViewById(R.id.btn_fpga_auto).setOnClickListener(view -> autoAssignPins());
        findViewById(R.id.btn_fpga_drc).setOnClickListener(view -> runDrc(true));
        findViewById(R.id.btn_fpga_report).setOnClickListener(view -> generateReport());
        findViewById(R.id.btn_fpga_export_text)
                .setOnClickListener(view -> requestExport(false));
        findViewById(R.id.btn_fpga_export_csv)
                .setOnClickListener(view -> requestExport(true));
        findViewById(R.id.btn_fpga_vhdl)
                .setOnClickListener(view -> requestHdlExport(true));
        findViewById(R.id.btn_fpga_verilog)
                .setOnClickListener(view -> requestHdlExport(false));
        findViewById(R.id.btn_fpga_clear).setOnClickListener(view -> clearAllAssignments());
        findViewById(R.id.btn_fpga_back).setOnClickListener(view -> finish());

        setStatus(getString(R.string.fpga_catalog_loading), false);
        loadInitial();
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        activeReportGeneration++;
        if (reportTask != null) {
            reportTask.cancel(true);
        }
        dismissReportProgress();
        io.shutdownNow();
        reportIo.shutdownNow();
    }

    private boolean isAlive() {
        return !isFinishing() && !isDestroyed();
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
    // Loading board catalog and project ports

    private void loadInitial() {
        io.execute(() -> {
            FpgaBoardCatalog loadedCatalog = null;
            String catalogError = null;
            int loadedCount = 0;
            try {
                loadedCatalog = loadCatalog();
                loadedCount = loadedCatalog.size();
            } catch (Throwable error) {
                catalogError = describe(error);
            }

            CircProject parsedProject = null;
            List<FpgaPort> extractedPorts = new ArrayList<>();
            String projectError = null;
            String extractionError = null;
            final boolean hasProjectXml = !projectXml.trim().isEmpty();
            if (hasProjectXml) {
                try {
                    parsedProject = CircXmlReader.read(projectXml);
                    extractedPorts = extractPorts(parsedProject, circuitName);
                } catch (Throwable error) {
                    if (parsedProject == null) {
                        projectError = describe(error);
                    } else {
                        extractionError = describe(error);
                    }
                }
            }

            final FpgaBoardCatalog finalCatalog = loadedCatalog;
            final String finalCatalogError = catalogError;
            final int finalLoadedCount = loadedCount;
            final CircProject finalProject = parsedProject;
            final List<FpgaPort> finalPorts = extractedPorts;
            final String finalProjectError = projectError;
            final String finalExtractionError = extractionError;

            runOnUiThread(() -> {
                if (!isAlive()) {
                    return;
                }
                catalog = finalCatalog;
                project = finalProject;
                ports = new ArrayList<>(finalPorts);
                assignments = new ArrayList<>();
                if (boardInfo != null) {
                    boardInfo.setText(R.string.fpga_board_none);
                    boardInfo.setTextColor(palette != null ? palette.textSecondary : COLOR_TEXT_DIM);
                }
                if (finalCatalogError != null) {
                    setStatus(getString(R.string.fpga_catalog_failed, finalCatalogError), true);
                } else if (finalCatalog == null || finalLoadedCount == 0) {
                    setStatus(getString(R.string.fpga_catalog_empty), true);
                } else if (!hasProjectXml) {
                    setStatus(getString(R.string.fpga_catalog_loaded, finalLoadedCount)
                            + " · " + getString(R.string.fpga_project_none), false);
                } else if (finalProjectError != null) {
                    setStatus(getString(R.string.fpga_project_failed, finalProjectError), true);
                } else if (finalExtractionError != null) {
                    setStatus(getString(R.string.fpga_ports_failed, finalExtractionError), true);
                } else if (finalPorts.isEmpty()) {
                    setStatus(getString(R.string.fpga_catalog_loaded, finalLoadedCount)
                            + " · " + getString(R.string.fpga_ports_none), false);
                } else {
                    setStatus(getString(R.string.fpga_catalog_loaded, finalLoadedCount)
                            + " · " + getString(R.string.fpga_project_loaded, finalPorts.size()),
                            false);
                }
                lastDrcReport = null;
                lastDrcError = "";
                renderAssignments();
                drcReport.setText("");
            });
        });
    }

    private FpgaBoardCatalog loadCatalog() throws IOException, FpgaBoard.FpgaParseException {
        final AssetSource source = new AssetSource(getAssets());
        try {
            return FpgaBoardCatalog.loadFromAssets(source, BOARDS_DIR);
        } catch (FpgaBoard.FpgaParseException primary) {
            final List<FpgaBoard> parsed = new ArrayList<>();
            final List<String> names = source.list(BOARDS_DIR);
            if (names != null) {
                final List<String> xmlNames = new ArrayList<>();
                for (final String name : names) {
                    if (name != null && name.toLowerCase(Locale.ROOT).endsWith(".xml")) {
                        xmlNames.add(name);
                    }
                }
                xmlNames.sort(String::compareTo);
                for (final String fileName : xmlNames) {
                    final String path = BOARDS_DIR + "/" + fileName;
                    try (InputStream input = source.open(path)) {
                        final String boardId = fileName.substring(0, fileName.length() - 4);
                        parsed.add(FpgaBoard.parse(input, path, boardId));
                    } catch (IOException | FpgaBoard.FpgaParseException skipped) {
                        // Skip malformed board files; the rest of the catalog stays usable.
                    }
                }
            }
            if (parsed.isEmpty()) {
                throw primary;
            }
            try {
                return FpgaBoardCatalog.of(parsed);
            } catch (IllegalArgumentException duplicate) {
                throw primary;
            }
        }
    }

    private static List<FpgaPort> extractPorts(CircProject loaded, String circuit)
            throws RuntimeException {
        if (loaded == null) {
            throw new IllegalArgumentException("project must not be null");
        }
        if (circuit != null && !circuit.isEmpty() && loaded.circuit(circuit) != null) {
            return FpgaCircuitPorts.fromProject(loaded, circuit);
        }
        return FpgaCircuitPorts.fromProject(loaded);
    }

    private void extractPortsAsync(boolean clearAssignments) {
        final String xml = projectXml;
        if (xml.trim().isEmpty()) {
            setStatus(getString(R.string.fpga_project_none), true);
            return;
        }
        setStatus(getString(R.string.fpga_catalog_loading), false);
        io.execute(() -> {
            CircProject parsed = null;
            List<FpgaPort> extracted = new ArrayList<>();
            String error = null;
            try {
                parsed = CircXmlReader.read(xml);
                extracted = extractPorts(parsed, circuitName);
            } catch (Throwable failure) {
                error = describe(failure);
            }
            final CircProject finalProject = parsed;
            final List<FpgaPort> finalPorts = extracted;
            final String finalError = error;
            runOnUiThread(() -> {
                if (!isAlive()) {
                    return;
                }
                if (finalError != null) {
                    lastDrcError = finalError;
                    setStatus(getString(R.string.fpga_ports_failed, finalError), true);
                    return;
                }
                project = finalProject;
                ports = new ArrayList<>(finalPorts);
                if (clearAssignments) {
                    assignments = new ArrayList<>();
                } else {
                    pruneAssignments();
                }
                if (ports.isEmpty()) {
                    setStatus(getString(R.string.fpga_ports_none), false);
                } else {
                    setStatus(getString(R.string.fpga_project_loaded, ports.size()), false);
                }
                renderAssignments();
            });
        });
    }

    private void pruneAssignments() {
        final List<FpgaPinAssignment> kept = new ArrayList<>();
        for (final FpgaPinAssignment assignment : assignments) {
            if (portByName(assignment.portName()) != null) {
                kept.add(assignment);
            }
        }
        assignments = kept;
    }

    // ---------------------------------------------------------------------------------------------
    // Board selection and assignment actions

    private void showBoardChooser() {
        if (catalog == null || catalog.boards().isEmpty()) {
            setStatus(getString(R.string.fpga_catalog_empty), true);
            return;
        }
        final List<FpgaBoard> boards = catalog.boards();
        final String[] labels = new String[boards.size()];
        for (int i = 0; i < boards.size(); i++) {
            final FpgaBoard board = boards.get(i);
            labels[i] = getString(R.string.fpga_board_item_format, board.id(), board.name(),
                    board.uniquePinCount());
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_board_select_title)
                .setItems(labels, (dialog, which) -> {
                    if (which >= 0 && which < boards.size()) {
                        selectBoard(boards.get(which));
                    }
                })
                .setNegativeButton(R.string.fpga_edit_cancel, null)
                .show();
    }

    private void selectBoard(FpgaBoard board) {
        selectedBoard = board;
        assignments = new ArrayList<>();
        lastDrcReport = null;
        lastDrcError = "";
        boardInfo.setText(boardSummary(board));
        boardInfo.setTextColor(primaryText());
        if (ports.isEmpty()) {
            setStatus(getString(R.string.fpga_board_selected, board.id()), false);
            renderAssignments();
            return;
        }
        final int assignedPorts = autoAssignPins();
        if (assignedPorts >= 0) {
            setStatus(getString(R.string.fpga_board_selected, board.id())
                    + " · " + getString(R.string.fpga_auto_done, ports.size(), countPins()),
                    false);
        }
    }

    private String boardSummary(FpgaBoard board) {
        final String standards = board.ioStandards().isEmpty()
                ? "—" : String.join(", ", board.ioStandards());
        String text = getString(R.string.fpga_board_info,
                board.name(), board.id(),
                board.vendor(), board.family(), board.part(),
                board.packageName(), board.speedGrade(),
                board.clock().pin(),
                String.format(Locale.ROOT, "%.2f", board.clock().frequencyMHz()),
                board.clock().ioStandard(), board.clock().pullBehavior(),
                board.componentCount(), board.totalPins(), board.uniquePinCount(),
                standards);
        if (!board.warnings().isEmpty()) {
            text += "\n" + getString(R.string.fpga_board_warnings,
                    String.join("; ", board.warnings()));
        }
        return text;
    }

    private int countPins() {
        int total = 0;
        for (final FpgaPinAssignment assignment : assignments) {
            total += assignment.size();
        }
        return total;
    }

    /** Returns the number of assigned port entries, or -1 on failure. */
    private int autoAssignPins() {
        if (selectedBoard == null) {
            setStatus(getString(R.string.fpga_need_board), true);
            return -1;
        }
        if (ports.isEmpty()) {
            setStatus(getString(R.string.fpga_no_ports), true);
            return -1;
        }
        try {
            final FpgaConstraints constraints = FpgaConstraints.autoAssign(selectedBoard, ports);
            assignments = new ArrayList<>(constraints.assignments());
            autoAssignRuns++;
            lastAutoAssignedPorts = assignments.size();
            lastAutoAssignedPins = countPins();
            renderAssignments();
            runDrcInternal(false);
            return assignments.size();
        } catch (RuntimeException error) {
            setStatus(getString(R.string.fpga_auto_failed, describe(error)), true);
            return -1;
        }
    }

    private void clearAllAssignments() {
        assignments = new ArrayList<>();
        renderAssignments();
        drcReport.setText("");
        lastDrcReport = null;
        lastDrcError = "";
        setStatus(getString(R.string.fpga_cleared_all), false);
    }

    private void clearPort(FpgaPort port) {
        if (port == null) {
            return;
        }
        final List<FpgaPinAssignment> kept = new ArrayList<>();
        for (final FpgaPinAssignment assignment : assignments) {
            if (!assignment.portName().equals(port.name())) {
                kept.add(assignment);
            }
        }
        assignments = kept;
        renderAssignments();
        runDrcInternal(false);
        setStatus(getString(R.string.fpga_cleared_one, port.name()), false);
    }

    // ---------------------------------------------------------------------------------------------
    // Assignments rendering and editing

    private FpgaPort portByName(String name) {
        if (name == null) {
            return null;
        }
        for (final FpgaPort port : ports) {
            if (port.name().equals(name)) {
                return port;
            }
        }
        return null;
    }

    private FpgaPinAssignment assignmentFor(String portName) {
        for (final FpgaPinAssignment assignment : assignments) {
            if (assignment.portName().equals(portName)) {
                return assignment;
            }
        }
        return null;
    }

    private static String directionText(FpgaDirection direction) {
        if (direction == null) {
            return "unknown";
        }
        return switch (direction) {
            case INPUT -> "input";
            case OUTPUT -> "output";
            case BIDIRECTIONAL -> "bidir";
            default -> "unknown";
        };
    }

    private String ioStandardText(FpgaPinAssignment assignment) {
        if (selectedBoard == null || assignment == null || assignment.pins().isEmpty()) {
            return "—";
        }
        final List<String> standards = new ArrayList<>();
        for (final String pinName : assignment.pins()) {
            final FpgaBoard.Pin pin = selectedBoard.pin(pinName);
            if (pin == null) {
                continue;
            }
            final String standard = pin.ioStandard() == null || pin.ioStandard().isEmpty()
                    ? "Default" : pin.ioStandard();
            if (!standards.contains(standard)) {
                standards.add(standard);
            }
        }
        return standards.isEmpty() ? "—" : String.join(", ", standards);
    }

    private String componentText(FpgaPinAssignment assignment) {
        if (selectedBoard == null || assignment == null || assignment.pins().isEmpty()) {
            return "—";
        }
        final List<String> components = new ArrayList<>();
        for (final String pinName : assignment.pins()) {
            final FpgaBoard.Pin pin = selectedBoard.pin(pinName);
            if (pin == null) {
                continue;
            }
            final String label = pin.label() == null || pin.label().isEmpty()
                    ? "" : " · " + pin.label();
            final String text = pin.componentType() + label;
            if (!components.contains(text)) {
                components.add(text);
            }
        }
        return components.isEmpty() ? "—" : String.join(", ", components);
    }

    private void renderAssignments() {
        if (assignmentsContainer == null) {
            return;
        }
        assignmentsContainer.removeAllViews();
        if (ports.isEmpty()) {
            final TextView empty = new TextView(this);
            empty.setText(R.string.fpga_ports_none);
            empty.setTextColor(palette != null ? palette.textSecondary : COLOR_TEXT_DIM);
            empty.setTextSize(13f);
            empty.setPadding(dp(4), dp(8), dp(4), dp(8));
            assignmentsContainer.addView(empty);
            return;
        }
        for (final FpgaPort port : ports) {
            final FpgaPinAssignment assignment = assignmentFor(port.name());
            assignmentsContainer.addView(buildAssignmentRow(port, assignment));
        }
    }

    private LinearLayout buildAssignmentRow(FpgaPort port, FpgaPinAssignment assignment) {
        final LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.VERTICAL);
        row.setBackgroundResource(R.drawable.bg_panel);
        row.setPadding(dp(10), dp(8), dp(10), dp(8));
        final LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        rowParams.bottomMargin = dp(8);
        row.setLayoutParams(rowParams);

        final TextView title = new TextView(this);
        title.setText(port.name() + " · " + directionText(port.direction())
                + " · " + port.width() + " bit");
        title.setTextColor(COLOR_ACCENT);
        title.setTextSize(13f);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        row.addView(title);

        final String pins = assignment == null || assignment.pins().isEmpty()
                ? getString(R.string.fpga_unassigned) : String.join(", ", assignment.pins());
        final TextView pinsView = new TextView(this);
        pinsView.setText(getString(R.string.fpga_row_pins, pins));
        pinsView.setTextColor(primaryText());
        pinsView.setTextSize(12f);
        row.addView(pinsView);

        final TextView ioView = new TextView(this);
        ioView.setText(getString(R.string.fpga_row_io, ioStandardText(assignment)));
        ioView.setTextColor(palette != null ? palette.textSecondary : COLOR_TEXT_DIM);
        ioView.setTextSize(12f);
        row.addView(ioView);

        final TextView componentView = new TextView(this);
        componentView.setText(getString(R.string.fpga_row_components, componentText(assignment)));
        componentView.setTextColor(palette != null ? palette.textSecondary : COLOR_TEXT_DIM);
        componentView.setTextSize(12f);
        row.addView(componentView);

        final LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        actions.setPadding(0, dp(6), 0, 0);

        final Button editButton = makeRowButton(R.string.fpga_edit_button);
        editButton.setOnClickListener(view -> showEditDialog(port));
        actions.addView(editButton);

        final Button clearButton = makeRowButton(R.string.fpga_clear_button);
        clearButton.setOnClickListener(view -> clearPort(port));
        actions.addView(clearButton);

        row.addView(actions);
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
        params.rightMargin = dp(8);
        button.setLayoutParams(params);
        return button;
    }

    private void showEditDialog(FpgaPort port) {
        final FpgaPinAssignment current = assignmentFor(port.name());
        final EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setTextColor(primaryText());
        input.setHintTextColor(COLOR_TEXT_DIM);
        input.setHint(R.string.fpga_edit_hint);
        input.setText(current == null ? "" : String.join(", ", current.pins()));

        final LinearLayout container = new LinearLayout(this);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setPadding(dp(20), dp(8), dp(20), 0);
        container.addView(input);

        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(getString(R.string.fpga_edit_title, port.name()))
                .setMessage(getString(R.string.fpga_edit_message, port.name(),
                        directionText(port.direction()), port.width()))
                .setView(container)
                .setPositiveButton(R.string.fpga_edit_save,
                        (dialog, which) -> applyEditedPins(port, input.getText().toString()))
                .setNeutralButton(R.string.fpga_clear_button,
                        (dialog, which) -> clearPort(port))
                .setNegativeButton(R.string.fpga_edit_cancel, null)
                .show();
    }

    private void applyEditedPins(FpgaPort port, String text) {
        final List<String> pins = new ArrayList<>();
        for (final String token : (text == null ? "" : text).split(",", -1)) {
            final String pin = token.trim();
            if (!pin.isEmpty()) {
                pins.add(pin);
            }
        }
        final FpgaPinAssignment updated;
        try {
            updated = pins.isEmpty() ? null : new FpgaPinAssignment(port.name(), pins);
        } catch (RuntimeException error) {
            setStatus(getString(R.string.fpga_edit_invalid, describe(error)), true);
            return;
        }
        final List<FpgaPinAssignment> next = new ArrayList<>();
        for (final FpgaPinAssignment assignment : assignments) {
            if (!assignment.portName().equals(port.name())) {
                next.add(assignment);
            }
        }
        if (updated != null) {
            next.add(updated);
        }
        assignments = next;
        renderAssignments();
        runDrcInternal(false);
        setStatus(getString(R.string.fpga_assign_updated, port.name()), false);
    }

    // ---------------------------------------------------------------------------------------------
    // DRC and export

    private void runDrc(boolean updateStatus) {
        if (selectedBoard == null) {
            setStatus(getString(R.string.fpga_need_board), true);
            return;
        }
        if (ports.isEmpty()) {
            drcReport.setText("");
            setStatus(getString(R.string.fpga_drc_no_ports), true);
            return;
        }
        runDrcInternal(updateStatus);
    }

    private void runDrcInternal(boolean updateStatus) {
        if (selectedBoard == null) {
            return;
        }
        try {
            final FpgaConstraints constraints = FpgaConstraints.fromAssignments(
                    selectedBoard, ports, assignments);
            final FpgaDrc.Report report = constraints.drc();
            lastDrcReport = report;
            lastDrcError = "";
            drcReport.setText(report.toText());
            if (updateStatus) {
                if (report.violations().isEmpty()) {
                    setStatus(getString(R.string.fpga_drc_clean), false);
                } else {
                    setStatus(getString(R.string.fpga_drc_summary,
                            report.errors().size(), report.warnings().size()),
                            report.hasErrors());
                }
            }
        } catch (RuntimeException error) {
            lastDrcError = describe(error);
            if (updateStatus) {
                setStatus(getString(R.string.fpga_drc_failed, lastDrcError), true);
            }
        }
    }

    private void requestExport(boolean csv) {
        if (selectedBoard == null) {
            setStatus(getString(R.string.fpga_need_board_export), true);
            showToast(getString(R.string.fpga_need_board_export));
            return;
        }
        if (ports.isEmpty()) {
            setStatus(getString(R.string.fpga_no_ports_export), true);
            showToast(getString(R.string.fpga_no_ports_export));
            return;
        }
        final String content;
        try {
            final FpgaConstraints constraints = FpgaConstraints.fromAssignments(
                    selectedBoard, ports, assignments);
            content = csv ? constraints.exportCsv() : constraints.exportText();
        } catch (RuntimeException error) {
            setStatus(getString(R.string.fpga_export_failed, describe(error)), true);
            return;
        }
        pendingExportText = content;
        pendingExportName = selectedBoard.id() + (csv ? "_constraints.csv" : "_constraints.txt");
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(csv ? "text/csv" : "text/plain")
                .putExtra(Intent.EXTRA_TITLE, pendingExportName);
        startActivityForResult(intent, csv ? REQUEST_EXPORT_CSV : REQUEST_EXPORT_TEXT);
    }

    private void requestHdlExport(boolean vhdl) {
        if (project == null) {
            setStatus(getString(R.string.fpga_hdl_project_none), true);
            showToast(getString(R.string.fpga_hdl_project_none));
            return;
        }
        final FpgaNetlist netlist;
        try {
            netlist = FpgaNetlist.build(project,
                    circuitName == null || circuitName.isEmpty() ? null : circuitName);
        } catch (RuntimeException error) {
            setStatus(getString(R.string.fpga_hdl_failed, describe(error)), true);
            showToast(getString(R.string.fpga_hdl_failed, describe(error)));
            return;
        }
        final FpgaNetlist.Analysis analysis = netlist.analysis();
        if (drcReport != null) {
            drcReport.setText(analysis.toText());
        }
        if (!analysis.isValid()) {
            final String message = getString(R.string.fpga_hdl_invalid,
                    analysis.unsupported().size(), analysis.errors().size());
            setStatus(message, true);
            showToast(message);
            return;
        }
        FpgaConstraints constraints = null;
        if (selectedBoard != null && !ports.isEmpty()) {
            try {
                constraints = FpgaConstraints.fromAssignments(selectedBoard, ports, assignments);
            } catch (RuntimeException ignored) {
                constraints = null;
            }
        }
        final String content;
        try {
            content = vhdl
                    ? FpgaHdlGenerator.generateVhdl(netlist, constraints)
                    : FpgaHdlGenerator.generateVerilog(netlist, constraints);
        } catch (RuntimeException error) {
            setStatus(getString(R.string.fpga_hdl_failed, describe(error)), true);
            showToast(getString(R.string.fpga_hdl_failed, describe(error)));
            return;
        }
        pendingExportText = content;
        pendingExportNote = analysis.warnings().isEmpty() ? ""
                : " · " + getString(R.string.fpga_hdl_warnings, analysis.warnings().size());
        pendingExportName = netlist.topName() + (vhdl ? "_vhdl.vhd" : "_verilog.v");
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("text/plain")
                .putExtra(Intent.EXTRA_TITLE, pendingExportName);
        startActivityForResult(intent, vhdl ? REQUEST_EXPORT_VHDL : REQUEST_EXPORT_VERILOG);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_EXPORT_TEXT && requestCode != REQUEST_EXPORT_CSV
                && requestCode != REQUEST_EXPORT_VHDL && requestCode != REQUEST_EXPORT_VERILOG
                && requestCode != REQUEST_EXPORT_REPORT) {
            return;
        }
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            pendingExportText = null;
            pendingExportName = null;
            pendingExportNote = "";
            if (requestCode == REQUEST_EXPORT_REPORT) {
                setStatus(getString(R.string.fpga_report_cancelled_export), false);
            }
            return;
        }
        final Uri uri = data.getData();
        final int completedRequest = requestCode;
        final String content = pendingExportText;
        final String name = pendingExportName;
        final String note = pendingExportNote == null ? "" : pendingExportNote;
        pendingExportText = null;
        pendingExportName = null;
        pendingExportNote = "";
        if (content == null) {
            return;
        }
        io.execute(() -> {
            try (OutputStream output = getContentResolver().openOutputStream(uri, "wt")) {
                if (output == null) {
                    throw new IOException("cannot open output stream");
                }
                output.write(content.getBytes(StandardCharsets.UTF_8));
                output.flush();
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    if (completedRequest == REQUEST_EXPORT_REPORT) {
                        lastReportExportName = name;
                    } else if (completedRequest == REQUEST_EXPORT_TEXT
                            || completedRequest == REQUEST_EXPORT_CSV) {
                        lastConstraintExportName = name;
                    } else if (completedRequest == REQUEST_EXPORT_VHDL
                            || completedRequest == REQUEST_EXPORT_VERILOG) {
                        lastHdlExportName = name;
                    }
                    final String message = getString(R.string.fpga_export_done, name) + note;
                    setStatus(message, false);
                    showToast(message);
                });
            } catch (IOException | RuntimeException error) {
                runOnUiThread(() -> {
                    if (!isAlive()) {
                        return;
                    }
                    setStatus(getString(R.string.fpga_export_failed, describe(error)), true);
                    showToast(getString(R.string.fpga_export_failed, describe(error)));
                });
            }
        });
    }


    // ---------------------------------------------------------------------------------------------
    // Flow report

    private static String safeFileBase(String raw) {
        final String trimmed = raw == null ? "" : raw.trim();
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < trimmed.length(); i++) {
            final char ch = trimmed.charAt(i);
            if (ch == '/' || ch == '\\' || ch == ':' || ch == '*' || ch == '?'
                    || ch == '"' || ch == '<' || ch == '>' || ch == '|') {
                builder.append('_');
            } else {
                builder.append(ch);
            }
        }
        final String safe = builder.toString().trim();
        return safe.isEmpty() ? "fpga" : safe;
    }

    private void dismissReportProgress() {
        final AlertDialog dialog = reportProgressDialog;
        reportProgressDialog = null;
        if (dialog != null && dialog.isShowing() && !isFinishing() && !isDestroyed()) {
            try {
                dialog.dismiss();
            } catch (RuntimeException ignored) {
                // Dialog already detached.
            }
        }
    }

    private void cancelReportGeneration() {
        activeReportGeneration++;
        if (reportTask != null) {
            reportTask.cancel(true);
            reportTask = null;
        }
        dismissReportProgress();
        setStatus(getString(R.string.fpga_report_cancelled), false);
        showToast(getString(R.string.fpga_report_cancelled));
    }

    private void generateReport() {
        final int generation = ++activeReportGeneration;
        if (reportTask != null) {
            reportTask.cancel(true);
        }
        dismissReportProgress();

        final FpgaBoard board = selectedBoard;
        final List<FpgaPort> portsSnapshot = new ArrayList<>(ports);
        final List<FpgaPinAssignment> assignmentsSnapshot = new ArrayList<>(assignments);
        final CircProject projectSnapshot = project;
        final String circuitSnapshot = circuitName;
        final FpgaDrc.Report drcSnapshot = lastDrcReport;
        final String drcErrorSnapshot = lastDrcError;
        final int autoRunsSnapshot = autoAssignRuns;
        final int autoPortsSnapshot = lastAutoAssignedPorts;
        final int autoPinsSnapshot = lastAutoAssignedPins;
        final String lastHdlSnapshot = lastHdlExportName;
        final String lastConstraintsSnapshot = lastConstraintExportName;
        final String lastReportSnapshot = lastReportExportName;

        final AlertDialog progress = PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_report_title)
                .setMessage(R.string.fpga_report_generating)
                .setNegativeButton(R.string.fpga_report_cancel,
                        (dialog, which) -> cancelReportGeneration())
                .setOnCancelListener(dialog -> cancelReportGeneration())
                .create();
        reportProgressDialog = progress;
        progress.show();

        reportTask = reportIo.submit(() -> {
            if (Thread.currentThread().isInterrupted() || generation != activeReportGeneration) {
                return;
            }
            String report = null;
            String failure = null;
            try {
                report = buildFlowReport(board, portsSnapshot, assignmentsSnapshot,
                        projectSnapshot, circuitSnapshot, drcSnapshot, drcErrorSnapshot,
                        autoRunsSnapshot, autoPortsSnapshot, autoPinsSnapshot,
                        lastHdlSnapshot, lastConstraintsSnapshot, lastReportSnapshot,
                        generation);
            } catch (RuntimeException error) {
                failure = describe(error);
            }
            if (failure == null && report == null) {
                return;
            }
            final String finalReport = report;
            final String finalFailure = failure;
            runOnUiThread(() -> {
                if (!isAlive() || generation != activeReportGeneration) {
                    return;
                }
                reportTask = null;
                dismissReportProgress();
                if (finalFailure != null || finalReport == null) {
                    final String message = getString(R.string.fpga_report_generate_failed,
                            finalFailure == null ? "unknown" : finalFailure);
                    setStatus(message, true);
                    showToast(message);
                    return;
                }
                lastReportText = finalReport;
                showReportDialog(finalReport);
            });
        });
    }

    private boolean isReportCancelled(int generation) {
        return Thread.currentThread().isInterrupted() || generation != activeReportGeneration;
    }

    private String buildFlowReport(FpgaBoard board, List<FpgaPort> portsSnapshot,
            List<FpgaPinAssignment> assignmentsSnapshot, CircProject projectSnapshot,
            String circuitSnapshot, FpgaDrc.Report drcSnapshot, String drcErrorSnapshot,
            int autoRunsSnapshot, int autoPortsSnapshot, int autoPinsSnapshot,
            String lastHdlSnapshot, String lastConstraintsSnapshot, String lastReportSnapshot,
            int generation) {
        final StringBuilder out = new StringBuilder();
        final String timestamp =
                new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.ROOT).format(new Date());
        out.append(getString(R.string.fpga_report_header)).append('\n');
        out.append(getString(R.string.fpga_report_time, timestamp)).append('\n');
        if (board != null) {
            out.append(getString(R.string.fpga_report_board_line, board.name(), board.id()))
                    .append('\n');
        } else {
            out.append(getString(R.string.fpga_report_board_none)).append('\n');
        }
        if (circuitSnapshot != null && !circuitSnapshot.trim().isEmpty()) {
            out.append(getString(R.string.fpga_report_circuit_line, circuitSnapshot)).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_circuit_none)).append('\n');
        }
        out.append('\n');

        out.append('[').append(getString(R.string.fpga_report_sec_board)).append("]\n");
        if (board == null) {
            out.append(getString(R.string.fpga_report_board_none)).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_board_id, board.id())).append('\n');
            out.append(getString(R.string.fpga_report_board_name, board.name())).append('\n');
            out.append(getString(R.string.fpga_report_vendor, board.vendor())).append('\n');
            out.append(getString(R.string.fpga_report_family, board.family())).append('\n');
            out.append(getString(R.string.fpga_report_part, board.part())).append('\n');
            out.append(getString(R.string.fpga_report_package, board.packageName())).append('\n');
            out.append(getString(R.string.fpga_report_speed, board.speedGrade())).append('\n');
            out.append(getString(R.string.fpga_report_clock, board.clock().pin(),
                    String.format(Locale.ROOT, "%.2f", board.clock().frequencyMHz()),
                    board.clock().ioStandard(), board.clock().pullBehavior())).append('\n');
            out.append(getString(R.string.fpga_report_resources, board.componentCount(),
                    board.totalPins(), board.uniquePinCount())).append('\n');
            final String standards = board.ioStandards().isEmpty()
                    ? getString(R.string.fpga_report_dash)
                    : String.join(", ", board.ioStandards());
            out.append(getString(R.string.fpga_report_io_standards, standards)).append('\n');
            if (!board.warnings().isEmpty()) {
                out.append(getString(R.string.fpga_report_board_warnings,
                        String.join("; ", board.warnings()))).append('\n');
            }
        }
        out.append('\n');
        if (isReportCancelled(generation)) {
            return null;
        }

        out.append('[').append(getString(R.string.fpga_report_sec_ports)).append("]\n");
        int assignedPorts = 0;
        int assignedPins = 0;
        for (final FpgaPinAssignment assignment : assignmentsSnapshot) {
            assignedPorts++;
            assignedPins += assignment.size();
        }
        if (portsSnapshot.isEmpty()) {
            out.append(getString(R.string.fpga_report_ports_none)).append('\n');
        } else {
            for (final FpgaPort port : portsSnapshot) {
                FpgaPinAssignment found = null;
                for (final FpgaPinAssignment candidate : assignmentsSnapshot) {
                    if (candidate.portName().equals(port.name())) {
                        found = candidate;
                        break;
                    }
                }
                final String pins = found == null || found.pins().isEmpty()
                        ? getString(R.string.fpga_report_port_unassigned)
                        : String.join(", ", found.pins());
                out.append(getString(R.string.fpga_report_port_line, port.name(),
                        directionText(port.direction()), port.width(), pins)).append('\n');
            }
            final int unassignedPorts = Math.max(0, portsSnapshot.size() - assignedPorts);
            out.append(getString(R.string.fpga_report_assignment_count, assignedPorts,
                    portsSnapshot.size(), unassignedPorts, assignedPins)).append('\n');
        }
        String constraintsText = null;
        String constraintsCsv = null;
        String constraintsError = null;
        if (board != null && !portsSnapshot.isEmpty()) {
            try {
                final FpgaConstraints constraints = FpgaConstraints.fromAssignments(
                        board, portsSnapshot, assignmentsSnapshot);
                constraintsText = constraints.exportText();
                constraintsCsv = constraints.exportCsv();
            } catch (RuntimeException error) {
                constraintsError = describe(error);
            }
        }
        if (constraintsError != null) {
            out.append(getString(R.string.fpga_report_constraints_error, constraintsError))
                    .append('\n');
        } else if (constraintsText == null || constraintsCsv == null) {
            out.append(getString(R.string.fpga_report_constraints_none)).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_constraints_text)).append('\n');
            out.append(constraintsText);
            if (!constraintsText.endsWith("\n")) {
                out.append('\n');
            }
            out.append(getString(R.string.fpga_report_constraints_csv)).append('\n');
            out.append(constraintsCsv);
            if (!constraintsCsv.endsWith("\n")) {
                out.append('\n');
            }
        }
        out.append('\n');
        if (isReportCancelled(generation)) {
            return null;
        }

        out.append('[').append(getString(R.string.fpga_report_sec_auto)).append("]\n");
        out.append(getString(R.string.fpga_report_auto_runs, autoRunsSnapshot)).append('\n');
        if (autoPortsSnapshot >= 0) {
            out.append(getString(R.string.fpga_report_auto_last, autoPortsSnapshot,
                    autoPinsSnapshot)).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_auto_never)).append('\n');
        }
        final int currentUnassigned = Math.max(0, portsSnapshot.size() - assignedPorts);
        out.append(getString(R.string.fpga_report_auto_unassigned, currentUnassigned)).append('\n');
        out.append('\n');

        out.append('[').append(getString(R.string.fpga_report_sec_drc)).append("]\n");
        final FpgaDrc.Report drc = drcSnapshot;
        if (drcErrorSnapshot != null && !drcErrorSnapshot.isEmpty()) {
            out.append(getString(R.string.fpga_report_drc_failed, drcErrorSnapshot)).append('\n');
        }
        if (drc == null) {
            out.append(getString(R.string.fpga_report_drc_status,
                    getString(R.string.fpga_report_drc_none))).append('\n');
        } else {
            final String status;
            if (drc.hasErrors()) {
                status = getString(R.string.fpga_report_drc_errors,
                        drc.errors().size(), drc.warnings().size());
            } else if (drc.hasWarnings()) {
                status = getString(R.string.fpga_report_drc_warnings,
                        drc.warnings().size());
            } else {
                status = getString(R.string.fpga_report_drc_clean);
            }
            out.append(getString(R.string.fpga_report_drc_status, status)).append('\n');
            out.append(getString(R.string.fpga_report_drc_list)).append('\n');
            if (drc.violations().isEmpty()) {
                out.append(getString(R.string.fpga_report_drc_no_violations)).append('\n');
            } else {
                for (final FpgaDrc.Violation violation : drc.violations()) {
                    out.append("  ").append(violation).append('\n');
                }
            }
        }
        out.append('\n');
        if (isReportCancelled(generation)) {
            return null;
        }

        out.append('[').append(getString(R.string.fpga_report_sec_netlist)).append("]\n");
        boolean hdlPossible = false;
        boolean netlistKnown = false;
        boolean netlistValid = false;
        String netlistError = null;
        if (projectSnapshot == null) {
            out.append(getString(R.string.fpga_report_netlist_none)).append('\n');
        } else {
            try {
                final FpgaNetlist netlist = FpgaNetlist.build(projectSnapshot,
                        circuitSnapshot == null || circuitSnapshot.trim().isEmpty()
                                ? null : circuitSnapshot);
                final FpgaNetlist.Analysis analysis = netlist.analysis();
                netlistKnown = true;
                netlistValid = analysis.isValid();
                hdlPossible = netlistValid;
                out.append(getString(R.string.fpga_report_netlist_counts,
                        analysis.cellCount(), analysis.netCount(),
                        analysis.portCount())).append('\n');
                out.append(getString(R.string.fpga_report_netlist_diag,
                        analysis.unsupported().size(), analysis.warnings().size(),
                        analysis.errors().size())).append('\n');
                out.append(getString(netlistValid
                        ? R.string.fpga_report_netlist_valid
                        : R.string.fpga_report_netlist_invalid)).append('\n');
                out.append(getString(R.string.fpga_report_netlist_detail)).append('\n');
                final String analysisText = analysis.toText();
                out.append(analysisText);
                if (!analysisText.endsWith("\n")) {
                    out.append('\n');
                }
            } catch (RuntimeException error) {
                netlistError = describe(error);
                out.append(getString(R.string.fpga_report_netlist_failed, netlistError))
                        .append('\n');
            }
        }
        out.append('\n');
        if (isReportCancelled(generation)) {
            return null;
        }

        out.append('[').append(getString(R.string.fpga_report_sec_hdl)).append("]\n");
        final String hdlStatus;
        if (!netlistKnown) {
            hdlStatus = getString(R.string.fpga_report_hdl_unknown);
        } else if (hdlPossible) {
            hdlStatus = getString(R.string.fpga_report_hdl_yes);
        } else {
            hdlStatus = getString(R.string.fpga_report_hdl_no);
        }
        out.append(getString(R.string.fpga_report_hdl_available, hdlStatus)).append('\n');
        out.append(getString(R.string.fpga_report_last_hdl,
                lastHdlSnapshot == null || lastHdlSnapshot.isEmpty()
                        ? getString(R.string.fpga_report_none_exported)
                        : lastHdlSnapshot)).append('\n');
        out.append(getString(R.string.fpga_report_last_constraints,
                lastConstraintsSnapshot == null || lastConstraintsSnapshot.isEmpty()
                        ? getString(R.string.fpga_report_none_exported)
                        : lastConstraintsSnapshot)).append('\n');
        out.append(getString(R.string.fpga_report_last_report,
                lastReportSnapshot == null || lastReportSnapshot.isEmpty()
                        ? getString(R.string.fpga_report_none_exported)
                        : lastReportSnapshot)).append('\n');
        out.append('\n');

        out.append('[').append(getString(R.string.fpga_report_sec_steps)).append("]\n");
        final String markDone = getString(R.string.fpga_report_mark_done);
        final String markPending = getString(R.string.fpga_report_mark_pending);
        final String markError = getString(R.string.fpga_report_mark_error);

        if (board != null) {
            out.append(getString(R.string.fpga_report_step_line, markDone,
                    getString(R.string.fpga_report_step_board),
                    getString(R.string.fpga_report_step_ok))).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_board),
                    getString(R.string.fpga_report_step_board_todo))).append('\n');
        }
        if (!portsSnapshot.isEmpty()) {
            out.append(getString(R.string.fpga_report_step_line, markDone,
                    getString(R.string.fpga_report_step_ports),
                    getString(R.string.fpga_report_step_ports_ok,
                            portsSnapshot.size()))).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_ports),
                    getString(R.string.fpga_report_step_ports_todo))).append('\n');
        }
        if (!portsSnapshot.isEmpty()) {
            if (currentUnassigned == 0) {
                out.append(getString(R.string.fpga_report_step_line, markDone,
                        getString(R.string.fpga_report_step_assign),
                        getString(R.string.fpga_report_step_assign_ok,
                                portsSnapshot.size()))).append('\n');
            } else {
                out.append(getString(R.string.fpga_report_step_line, markPending,
                        getString(R.string.fpga_report_step_assign),
                        getString(R.string.fpga_report_step_assign_todo,
                                currentUnassigned))).append('\n');
            }
        } else {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_assign),
                    getString(R.string.fpga_report_step_todo))).append('\n');
        }
        if (drc == null) {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_drc),
                    getString(R.string.fpga_report_drc_none))).append('\n');
        } else if (drc.hasErrors()) {
            out.append(getString(R.string.fpga_report_step_line, markError,
                    getString(R.string.fpga_report_step_drc),
                    getString(R.string.fpga_report_step_drc_errors,
                            drc.errors().size(), drc.warnings().size()))).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_step_line, markDone,
                    getString(R.string.fpga_report_step_drc),
                    drc.hasWarnings()
                            ? getString(R.string.fpga_report_drc_warnings,
                                    drc.warnings().size())
                            : getString(R.string.fpga_report_drc_clean))).append('\n');
        }
        if (projectSnapshot == null) {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_netlist),
                    getString(R.string.fpga_report_netlist_none))).append('\n');
        } else if (netlistError != null) {
            out.append(getString(R.string.fpga_report_step_line, markError,
                    getString(R.string.fpga_report_step_netlist),
                    getString(R.string.fpga_report_netlist_failed, netlistError))).append('\n');
        } else if (netlistValid) {
            out.append(getString(R.string.fpga_report_step_line, markDone,
                    getString(R.string.fpga_report_step_netlist),
                    getString(R.string.fpga_report_step_netlist_ok))).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_step_line, markError,
                    getString(R.string.fpga_report_step_netlist),
                    getString(R.string.fpga_report_step_netlist_invalid))).append('\n');
        }
        if (lastHdlSnapshot != null && !lastHdlSnapshot.isEmpty()) {
            out.append(getString(R.string.fpga_report_step_line, markDone,
                    getString(R.string.fpga_report_step_hdl),
                    getString(R.string.fpga_report_step_hdl_ok,
                            lastHdlSnapshot))).append('\n');
        } else if (hdlPossible) {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_hdl),
                    getString(R.string.fpga_report_step_hdl_todo))).append('\n');
        } else if (netlistKnown) {
            out.append(getString(R.string.fpga_report_step_line, markError,
                    getString(R.string.fpga_report_step_hdl),
                    getString(R.string.fpga_report_step_hdl_todo))).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_hdl),
                    getString(R.string.fpga_report_hdl_unknown))).append('\n');
        }
        final String exported = lastConstraintsSnapshot != null
                && !lastConstraintsSnapshot.isEmpty() ? lastConstraintsSnapshot
                : (lastReportSnapshot != null && !lastReportSnapshot.isEmpty()
                        ? lastReportSnapshot : "");
        if (!exported.isEmpty()) {
            out.append(getString(R.string.fpga_report_step_line, markDone,
                    getString(R.string.fpga_report_step_exports),
                    getString(R.string.fpga_report_step_exports_ok, exported))).append('\n');
        } else {
            out.append(getString(R.string.fpga_report_step_line, markPending,
                    getString(R.string.fpga_report_step_exports),
                    getString(R.string.fpga_report_step_exports_todo))).append('\n');
        }
        return out.toString();
    }

    private void showReportDialog(String report) {
        final ScrollView scroll = new ScrollView(this);
        final TextView view = new TextView(this);
        view.setText(report);
        view.setTextColor(primaryText());
        view.setTextSize(12f);
        view.setTypeface(Typeface.MONOSPACE);
        view.setTextIsSelectable(true);
        view.setPadding(dp(12), dp(8), dp(12), dp(8));
        scroll.addView(view);
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.fpga_report_title)
                .setView(scroll)
                .setPositiveButton(R.string.fpga_report_close, null)
                .setNeutralButton(R.string.fpga_report_export,
                        (dialog, which) -> requestReportExport())
                .setNegativeButton(R.string.fpga_report_refresh,
                        (dialog, which) -> generateReport())
                .show();
    }

    private void requestReportExport() {
        if (lastReportText == null || lastReportText.isEmpty()) {
            setStatus(getString(R.string.fpga_report_none_available), true);
            showToast(getString(R.string.fpga_report_none_available));
            return;
        }
        final String base = selectedBoard != null
                ? selectedBoard.id()
                : (circuitName != null && !circuitName.trim().isEmpty()
                        ? circuitName : "fpga");
        pendingExportText = lastReportText;
        pendingExportName = safeFileBase(base) + "_fpga_flow_report.txt";
        pendingExportNote = "";
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("text/plain")
                .putExtra(Intent.EXTRA_TITLE, pendingExportName);
        startActivityForResult(intent, REQUEST_EXPORT_REPORT);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private int primaryText() {
        return palette != null ? palette.textPrimary : COLOR_TEXT;
    }
}
