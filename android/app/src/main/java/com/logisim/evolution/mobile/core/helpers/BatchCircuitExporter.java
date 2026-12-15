package com.logisim.evolution.mobile.core.helpers;

import android.graphics.Bitmap;

import com.logisim.evolution.mobile.core.CircProject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/**
 * Batch exporter for circuit projects.
 *
 * <p>Enumerates every circuit in a {@link CircProject}, renders each one with
 * {@link JpegCircuitExporter} and writes either JPEG or static GIF outputs,
 * keyed by unique sanitized file names. Results can be written to a directory
 * or packed into a deterministic ZIP archive.
 */
public final class BatchCircuitExporter {

    public enum Format {
        JPEG,
        GIF
    }

    private static final long ZIP_ENTRY_TIME = 315532800000L;

    private BatchCircuitExporter() {
    }

    /**
     * Exports every non-empty circuit of the project in the requested format.
     * Circuits without components or wires are skipped. Returned keys are
     * unique file names such as {@code main.jpg} or {@code adder-2.gif}.
     */
    public static Map<String, byte[]> exportProject(CircProject project,
            Map<String, Map<Integer, String>> valuesByCircuit, Format format,
            float scale, int jpegQuality, int gifDelayCentis) throws IOException {
        if (project == null) {
            throw new IllegalArgumentException("project is null");
        }
        if (format == null) {
            throw new IllegalArgumentException("format is null");
        }
        final Map<String, byte[]> results = new LinkedHashMap<>();
        final Map<String, Integer> usedNames = new LinkedHashMap<>();
        final String suffix = format == Format.JPEG ? ".jpg" : ".gif";
        for (CircProject.Circuit circuit : project.circuits()) {
            final Map<Integer, String> labels = valuesByCircuit == null
                    ? null : valuesByCircuit.get(circuit.name());
            final byte[] bytes;
            if (format == Format.JPEG) {
                bytes = JpegCircuitExporter.export(circuit, labels, scale, jpegQuality);
            } else {
                bytes = encodeCircuitGif(circuit, labels, scale, gifDelayCentis);
            }
            if (bytes == null || bytes.length == 0) {
                continue;
            }
            final String key = uniqueName(sanitizeName(circuit.name()), suffix, usedNames);
            results.put(key, bytes);
        }
        return results;
    }

    /** Convenience wrapper for JPEG batch export with the default quality. */
    public static Map<String, byte[]> exportProjectJpeg(CircProject project,
            Map<String, Map<Integer, String>> valuesByCircuit, float scale) throws IOException {
        return exportProject(project, valuesByCircuit, Format.JPEG, scale,
                JpegCircuitExporter.DEFAULT_QUALITY, GifCircuitExporter.DEFAULT_DELAY_CENTIS);
    }

    /** Convenience wrapper for static GIF batch export (one frame per circuit). */
    public static Map<String, byte[]> exportProjectGif(CircProject project,
            Map<String, Map<Integer, String>> valuesByCircuit, float scale,
            int delayCentis) throws IOException {
        return exportProject(project, valuesByCircuit, Format.GIF, scale,
                JpegCircuitExporter.DEFAULT_QUALITY, delayCentis);
    }

    /** Encodes one circuit as a single static GIF frame, or null when empty. */
    public static byte[] encodeCircuitGif(CircProject.Circuit circuit,
            Map<Integer, String> valueLabels, float scale, int delayCentis) throws IOException {
        final Bitmap bitmap = JpegCircuitExporter.renderCircuit(circuit, valueLabels, scale,
                JpegCircuitExporter.MAX_SIDE, JpegCircuitExporter.MAX_PIXELS);
        if (bitmap == null) {
            return null;
        }
        try {
            final int width = bitmap.getWidth();
            final int height = bitmap.getHeight();
            final int[] pixels = new int[width * height];
            bitmap.getPixels(pixels, 0, width, 0, 0, width, height);
            return GifCircuitExporter.encode(width, height, pixels,
                    delayCentis, GifCircuitExporter.DEFAULT_LOOP_COUNT);
        } finally {
            bitmap.recycle();
        }
    }

    /**
     * Encodes a sequence of equally sized bitmaps as an animated GIF. The
     * caller keeps ownership of the bitmaps (they are not recycled).
     */
    public static byte[] exportFramesGif(List<Bitmap> frames, int delayCentis,
            int loopCount) {
        if (frames == null || frames.isEmpty()) {
            throw new IllegalArgumentException("frames is empty");
        }
        final Bitmap first = frames.get(0);
        if (first == null) {
            throw new IllegalArgumentException("frame is null");
        }
        final int width = first.getWidth();
        final int height = first.getHeight();
        final int[][] pixels = new int[frames.size()][];
        for (int i = 0; i < frames.size(); i++) {
            final Bitmap frame = frames.get(i);
            if (frame == null) {
                throw new IllegalArgumentException("frame is null");
            }
            if (frame.getWidth() != width || frame.getHeight() != height) {
                throw new IllegalArgumentException("All frames must have the same dimensions");
            }
            pixels[i] = new int[width * height];
            frame.getPixels(pixels[i], 0, width, 0, 0, width, height);
        }
        return GifCircuitExporter.encodeAnimated(width, height, pixels, delayCentis, loopCount);
    }

    /** Writes every file in the map into {@code directory}, creating it if needed. */
    public static List<File> writeDirectory(Map<String, byte[]> files, File directory)
            throws IOException {
        if (files == null) {
            throw new IllegalArgumentException("files is null");
        }
        if (directory == null) {
            throw new IllegalArgumentException("directory is null");
        }
        if (!directory.exists() && !directory.mkdirs() && !directory.isDirectory()) {
            throw new IOException("Cannot create export directory");
        }
        final List<File> written = new ArrayList<>();
        final Map<String, Integer> used = new LinkedHashMap<>();
        for (Map.Entry<String, byte[]> entry : files.entrySet()) {
            final byte[] data = entry.getValue();
            if (data == null) {
                continue;
            }
            final String name = uniqueSanitized(entry.getKey(), used);
            final File target = new File(directory, name);
            try (FileOutputStream out = new FileOutputStream(target)) {
                writeBytes(data, out);
            }
            written.add(target);
        }
        return written;
    }

    /** Builds a STORE-style deterministic ZIP archive from the named file map. */
    public static byte[] buildZip(Map<String, byte[]> files) throws IOException {
        final ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        writeZip(files, buffer);
        return buffer.toByteArray();
    }

    /** Writes a deterministic ZIP archive (fixed entry timestamps, map order). */
    public static void writeZip(Map<String, byte[]> files, OutputStream output)
            throws IOException {
        if (files == null) {
            throw new IllegalArgumentException("files is null");
        }
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        final ZipOutputStream zip = new ZipOutputStream(output);
        final Map<String, Integer> used = new LinkedHashMap<>();
        for (Map.Entry<String, byte[]> entry : files.entrySet()) {
            final byte[] data = entry.getValue();
            if (data == null) {
                continue;
            }
            final ZipEntry zipEntry = new ZipEntry(uniqueSanitized(entry.getKey(), used));
            zipEntry.setTime(ZIP_ENTRY_TIME);
            zip.putNextEntry(zipEntry);
            zip.write(data);
            zip.closeEntry();
        }
        zip.finish();
        zip.flush();
    }

    /** Writes bytes and flushes the stream. */
    public static void writeBytes(byte[] data, OutputStream output) throws IOException {
        if (data == null) {
            throw new IllegalArgumentException("data is null");
        }
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        output.write(data);
        output.flush();
    }

    private static String uniqueSanitized(String requested, Map<String, Integer> used) {
        final String sanitized = sanitizeName(stripExtension(requested));
        final String suffix = extensionOf(requested);
        return uniqueName(sanitized, suffix, used);
    }

    private static String stripExtension(String name) {
        if (name == null) {
            return "";
        }
        final int slash = Math.max(name.lastIndexOf('/'), name.lastIndexOf('\\'));
        final int dot = name.lastIndexOf('.');
        if (dot > slash && dot > 0) {
            return name.substring(0, dot);
        }
        return name;
    }

    private static String extensionOf(String name) {
        if (name == null) {
            return "";
        }
        final int slash = Math.max(name.lastIndexOf('/'), name.lastIndexOf('\\'));
        final int dot = name.lastIndexOf('.');
        if (dot > slash && dot > 0) {
            final String ext = name.substring(dot);
            final StringBuilder safe = new StringBuilder();
            for (int i = 1; i < ext.length() && safe.length() < 8; i++) {
                final char c = ext.charAt(i);
                if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                        || (c >= '0' && c <= '9')) {
                    safe.append(Character.toLowerCase(c));
                }
            }
            return safe.length() == 0 ? "" : "." + safe;
        }
        return "";
    }

    private static String uniqueName(String base, String suffix, Map<String, Integer> used) {
        final String safeBase = base == null || base.isEmpty() ? "circuit" : base;
        final String safeSuffix = suffix == null ? "" : suffix;
        int count = 1;
        String candidate = safeBase + safeSuffix;
        while (used.containsKey(candidate)) {
            count++;
            candidate = safeBase + "-" + count + safeSuffix;
        }
        used.put(candidate, 1);
        return candidate;
    }

    /** Mirrors {@code CircExportHelper.sanitizeFileName} for export entries. */
    public static String sanitizeName(String name) {
        final String source = name == null ? "" : name.trim();
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < source.length() && builder.length() < 64; i++) {
            final char c = source.charAt(i);
            final boolean allowed = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                    || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.';
            builder.append(allowed ? c : '_');
        }
        final String result = builder.toString();
        if (result.isEmpty() || ".".equals(result) || "..".equals(result)) {
            return "circuit";
        }
        return result;
    }
}
