package com.logisim.evolution.mobile.core;

import android.content.ContentResolver;
import android.content.Context;
import android.net.Uri;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Objects;

/**
 * Reads and writes files through a {@link ContentResolver}, for URIs returned by
 * {@code ACTION_OPEN_DOCUMENT} / {@code ACTION_CREATE_DOCUMENT}.
 *
 * <p>Text is always encoded as UTF-8. Project files are parsed and serialised with
 * {@link CircXmlReader} and {@link CircXmlWriter}, so a project read here can be
 * written back unchanged. Every storage failure, including a provider that returns
 * no stream, is reported as {@link IOException}; this class never uses
 * {@code READ_EXTERNAL_STORAGE} or any other platform permission.
 */
public final class CircFileStore {

    private static final String WRITE_TRUNCATE = "wt";

    private final ContentResolver resolver;

    /** Creates a store backed by the application's content resolver. */
    public CircFileStore(Context context) {
        this(Objects.requireNonNull(context, "context").getContentResolver());
    }

    public CircFileStore(ContentResolver resolver) {
        this.resolver = Objects.requireNonNull(resolver, "resolver");
    }

    /** Reads {@code uri} as UTF-8 text, dropping a leading byte order mark. */
    public String readText(Uri uri) throws IOException {
        try (InputStream input = openInput(uri)) {
            final var buffer = new ByteArrayOutputStream();
            final var chunk = new byte[8192];
            int read;
            while ((read = input.read(chunk)) != -1) {
                buffer.write(chunk, 0, read);
            }
            var text = new String(buffer.toByteArray(), StandardCharsets.UTF_8);
            if (!text.isEmpty() && text.charAt(0) == '\uFEFF') {
                text = text.substring(1);
            }
            return text;
        }
    }

    /** Writes {@code text} to {@code uri} as UTF-8, truncating existing content. */
    public void writeText(Uri uri, String text) throws IOException {
        Objects.requireNonNull(text, "text");
        try (OutputStream output = openOutput(uri)) {
            output.write(text.getBytes(StandardCharsets.UTF_8));
            output.flush();
        }
    }

    /** Parses the {@code .circ} document stored at {@code uri}. */
    public CircProject readProject(Uri uri) throws IOException {
        try (InputStream input = openInput(uri)) {
            return CircXmlReader.read(input);
        }
    }

    /** Serialises {@code project} to {@code uri} in the {@code .circ} XML format. */
    public void writeProject(Uri uri, CircProject project) throws IOException {
        Objects.requireNonNull(project, "project");
        try (OutputStream output = openOutput(uri)) {
            CircXmlWriter.write(project, output);
            output.flush();
        }
    }

    private InputStream openInput(Uri uri) throws IOException {
        final var input = resolver.openInputStream(requireUri(uri));
        if (input == null) {
            throw new IOException("No content available at " + uri);
        }
        return input;
    }

    private OutputStream openOutput(Uri uri) throws IOException {
        final var output = resolver.openOutputStream(requireUri(uri), WRITE_TRUNCATE);
        if (output == null) {
            throw new IOException("Cannot open " + uri + " for writing");
        }
        return output;
    }

    private static Uri requireUri(Uri uri) {
        return Objects.requireNonNull(uri, "uri");
    }
}
