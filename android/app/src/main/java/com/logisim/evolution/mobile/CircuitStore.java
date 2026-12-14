package com.logisim.evolution.mobile;

import android.content.Context;
import android.content.SharedPreferences;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/** Persists the edited circuit in app-private SharedPreferences. */
public final class CircuitStore {
    private static final String PREFS_NAME = "logisim_mobile";
    private static final String KEY_JSON = "circuit_json";
    private static final String ASSET_DEFAULT = "circuits/half-adder.json";

    private final SharedPreferences preferences;

    public CircuitStore(Context context) {
        preferences = context.getApplicationContext()
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    public Circuit load() {
        return CircuitJson.fromJson(preferences.getString(KEY_JSON, null));
    }

    public boolean save(Circuit circuit) {
        String json = CircuitJson.toJson(circuit);
        if (json == null) {
            return false;
        }
        return preferences.edit().putString(KEY_JSON, json).commit();
    }

    public void clearSaved() {
        preferences.edit().remove(KEY_JSON).apply();
    }

    /** Loads the bundled half-adder asset, falling back to the built-in copy. */
    public static Circuit loadDefault(Context context) {
        try (InputStream stream = context.getAssets().open(ASSET_DEFAULT)) {
            ByteArrayOutputStream buffer = new ByteArrayOutputStream();
            byte[] chunk = new byte[4096];
            int read;
            while ((read = stream.read(chunk)) != -1) {
                buffer.write(chunk, 0, read);
            }
            Circuit circuit = CircuitJson.fromJson(
                    buffer.toString(StandardCharsets.UTF_8.name()));
            if (circuit != null) {
                return circuit;
            }
        } catch (IOException ignored) {
            // Fall through to the embedded copy.
        }
        return Circuit.halfAdder();
    }
}
