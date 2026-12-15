package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Bundle;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.CircFileStore;
import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.CircXmlReader;
import com.logisim.evolution.mobile.core.Simulator;
import com.logisim.evolution.mobile.core.SubcircuitExpander;
import com.logisim.evolution.mobile.core.TimedSimulation;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Opens, simulates and exports an original Logisim-evolution project. */
public final class CircDocumentActivity extends Activity implements CircDocumentView.Listener {

    private static final int REQUEST_OPEN = 41;
    private static final int REQUEST_EXPORT = 42;
    private static final int REQUEST_EXPORT_IMAGE = 43;
    private static CircProject pendingProject;

    /** Opens a project produced in memory, such as a migrated legacy circuit. */
    public static void open(android.content.Context context, CircProject project) {
        pendingProject = project;
        context.startActivity(new android.content.Intent(context, CircDocumentActivity.class));
    }

    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private CircFileStore store;
    private CircDocumentView canvas;
    private TextView status;
    private TextView outputs;
    private CircProject project;
    private CircProject.Circuit circuit;
    private CircSimulationMapper.MappingResult mapping;
    private Simulator.Result simulation;
    private TimedSimulation timedSimulation;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_circ_document);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });
        store = new CircFileStore(this);
        canvas = findViewById(R.id.circ_canvas);
        status = findViewById(R.id.circ_status);
        outputs = findViewById(R.id.circ_outputs);
        canvas.setListener(this);
        findViewById(R.id.btn_circ_open).setOnClickListener(view -> openProject());
        findViewById(R.id.btn_circ_export).setOnClickListener(view -> exportProject());
        findViewById(R.id.btn_circ_image).setOnClickListener(view -> exportImageDocument());
        findViewById(R.id.btn_circ_select).setOnClickListener(view -> chooseCircuit());
        findViewById(R.id.btn_circ_step).setOnClickListener(view -> {
            if (timedSimulation != null) {
                timedSimulation.advanceTime(1, 1);
                recompute();
            }
        });
        findViewById(R.id.btn_circ_back).setOnClickListener(view -> finish());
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
        final CircProject pending = pendingProject;
        pendingProject = null;
        if (pending != null) {
            io.execute(() -> showProject(pending));
        } else if (getIntent().getData() == null) {
            loadSample();
        } else {
            loadUri(getIntent().getData());
        }
    }

    private void loadSample() {
        io.execute(() -> {
            try (InputStream input = getAssets().open("half-adder.circ")) {
                showProject(CircXmlReader.read(input));
            } catch (IOException | RuntimeException error) {
                showError(error);
            }
        });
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
        new android.app.AlertDialog.Builder(this)
                .setTitle(R.string.circ_select)
                .setItems(names, (dialog, which) -> selectCircuit(names[which]))
                .show();
    }

    private void selectCircuit(String name) {
        final CircProject loaded = project;
        io.execute(() -> {
            try {
                final CircProject.Circuit selected = loaded.circuit(name);
                final CircSimulationMapper.MappingResult mapped =
                        SubcircuitExpander.expand(loaded, name);
                runOnUiThread(() -> {
                    circuit = selected;
                    mapping = mapped;
                    timedSimulation = new TimedSimulation(mapped);
                    canvas.setCircuit(selected);
                    recompute();
                });
            } catch (RuntimeException error) {
                showError(error);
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

    private void exportImageDocument() {
        if (project == null || circuit == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        if (circuit.components().isEmpty() && circuit.wires().isEmpty()) {
            Toast.makeText(this, R.string.circ_no_content, Toast.LENGTH_SHORT).show();
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("image/png")
                .putExtra(Intent.EXTRA_TITLE, circuit.name() + ".png");
        startActivityForResult(intent, REQUEST_EXPORT_IMAGE);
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
            getContentResolver().takePersistableUriPermission(uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION);
            loadUri(uri);
        } else if (requestCode == REQUEST_EXPORT_IMAGE) {
            writeImage(uri);
        } else if (requestCode == REQUEST_EXPORT) {
            io.execute(() -> {
                try {
                    store.writeProject(uri, project);
                    runOnUiThread(() -> Toast.makeText(this, R.string.circ_exported,
                            Toast.LENGTH_SHORT).show());
                } catch (IOException | RuntimeException error) {
                    showError(error);
                }
            });
        }
    }

    private void loadUri(Uri uri) {
        status.setText(R.string.circ_loading);
        io.execute(() -> {
            try {
                showProject(store.readProject(uri));
            } catch (IOException | RuntimeException error) {
                showError(error);
            }
        });
    }

    private void showProject(CircProject loaded) {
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
            showError(error);
            return;
        }
        runOnUiThread(() -> {
            project = loaded;
            circuit = main;
            mapping = mapped;
            timedSimulation = new TimedSimulation(mapped);
            canvas.setCircuit(main);
            recompute();
        });
    }

    @Override
    public void onInputPinTapped(CircProject.Component component) {
        if (mapping == null) {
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

    private void recompute() {
        try {
            simulation = timedSimulation.simulate().result();
        } catch (RuntimeException error) {
            showError(error);
            return;
        }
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
                var value = mapping.read(simulation, id);
                canvas.setComponentValue(i, value);
                if (text.length() > 0) {
                    text.append("   ");
                }
                text.append(info.label().isEmpty() ? id : info.label())
                        .append(" = ").append(value.toHexString());
            }
        }
        status.setText(getString(R.string.circ_status, circuit.name(),
                circuit.components().size(), circuit.wires().size(), simulation.iterations()));
        outputs.setText(text);
        canvas.invalidate();
    }

    private void showError(Exception error) {
        runOnUiThread(() -> {
            status.setText(getString(R.string.circ_error, error.getMessage()));
            Toast.makeText(this, error.getMessage(), Toast.LENGTH_LONG).show();
        });
    }

    @Override
    protected void onDestroy() {
        io.shutdownNow();
        super.onDestroy();
    }
}
