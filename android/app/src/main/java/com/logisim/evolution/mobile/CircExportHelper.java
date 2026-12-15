package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.pdf.PdfDocument;

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.helpers.BatchCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.GifCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.JpegCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.SvgCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.TikzCircuitExporter;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;

/** Builds single-page PDFs, SVG/TikZ text and cache files for circuit exports. */
final class CircExportHelper {

    static final String MIME_SVG = "image/svg+xml";
    static final String MIME_TEX = "application/x-tex";
    static final String MIME_JPEG = "image/jpeg";
    static final String MIME_GIF = "image/gif";

    static final int PDF_PAGE_LONG_SIDE = 842;
    static final int PDF_PAGE_SHORT_SIDE = 595;
    static final int PDF_PAGE_MARGIN = 18;
    static final int PDF_MAX_BITMAP_SIDE = 1600;
    static final int PDF_MAX_BITMAP_PIXELS = 2_500_000;

    static final String SHARE_DIR = "circ-exports";

    private CircExportHelper() {
    }

    /** Writes the rendered circuit bitmap onto one A4 landscape or portrait PDF page. */
    static void writePdf(Bitmap bitmap, OutputStream output) throws IOException {
        if (bitmap == null) {
            throw new IllegalArgumentException("bitmap is null");
        }
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        final boolean landscape = bitmap.getWidth() >= bitmap.getHeight();
        final int pageWidth = landscape ? PDF_PAGE_LONG_SIDE : PDF_PAGE_SHORT_SIDE;
        final int pageHeight = landscape ? PDF_PAGE_SHORT_SIDE : PDF_PAGE_LONG_SIDE;
        final PdfDocument document = new PdfDocument();
        try {
            final PdfDocument.PageInfo info =
                    new PdfDocument.PageInfo.Builder(pageWidth, pageHeight, 1).create();
            final PdfDocument.Page page = document.startPage(info);
            final Canvas canvas = page.getCanvas();
            canvas.drawColor(Color.WHITE);
            final RectF destination = fitRect(bitmap.getWidth(), bitmap.getHeight(),
                    pageWidth, pageHeight, PDF_PAGE_MARGIN);
            final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
            canvas.drawBitmap(bitmap, null, destination, paint);
            document.finishPage(page);
            document.writeTo(output);
            output.flush();
        } finally {
            document.close();
        }
    }

    /** Writes the circuit as an SVG 1.1 document to a SAF output stream. */
    static void writeSvg(CircProject.Circuit circuit, Map<Integer, String> values,
            OutputStream output) throws IOException {
        writeText(SvgCircuitExporter.export(circuit, values), output);
    }

    /** Writes the circuit as a standalone LaTeX/TikZ document to a SAF output stream. */
    static void writeTikz(CircProject.Circuit circuit, Map<Integer, String> values,
            OutputStream output) throws IOException {
        writeText(TikzCircuitExporter.export(circuit, values), output);
    }


    /** Writes raw export bytes to a SAF output stream and flushes it. */
    static void writeBytes(byte[] data, OutputStream output) throws IOException {
        if (data == null) {
            throw new IllegalArgumentException("data is null");
        }
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        output.write(data);
        output.flush();
    }

    /** Encodes a rendered circuit bitmap as JPEG and writes it to a SAF stream. */
    static void writeJpeg(Bitmap bitmap, int quality, OutputStream output) throws IOException {
        final byte[] bytes = JpegCircuitExporter.encode(bitmap, quality);
        writeBytes(bytes, output);
    }

    /**
     * Renders the circuit at the given pixel/unit scale and writes JPEG bytes to
     * a SAF stream. Throws when the circuit has no drawable content.
     */
    static void writeJpeg(CircProject.Circuit circuit, Map<Integer, String> valueLabels,
            float scale, int quality, OutputStream output) throws IOException {
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        final byte[] bytes = JpegCircuitExporter.export(circuit, valueLabels, scale, quality);
        if (bytes == null) {
            throw new IOException("Circuit has no drawable content");
        }
        writeBytes(bytes, output);
    }

    /** Encodes a rendered circuit bitmap as a single-frame GIF89a. */
    static void writeGif(Bitmap bitmap, int delayCentis, OutputStream output)
            throws IOException {
        if (bitmap == null) {
            throw new IllegalArgumentException("bitmap is null");
        }
        final int width = bitmap.getWidth();
        final int height = bitmap.getHeight();
        final int[] pixels = new int[width * height];
        bitmap.getPixels(pixels, 0, width, 0, 0, width, height);
        final byte[] bytes = GifCircuitExporter.encode(width, height, pixels,
                delayCentis, GifCircuitExporter.DEFAULT_LOOP_COUNT);
        writeBytes(bytes, output);
    }

    /**
     * Renders the circuit and writes a single-frame GIF89a to a SAF stream.
     * Throws when the circuit has no drawable content.
     */
    static void writeGif(CircProject.Circuit circuit, Map<Integer, String> valueLabels,
            float scale, int delayCentis, OutputStream output) throws IOException {
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        final byte[] bytes = BatchCircuitExporter.encodeCircuitGif(circuit, valueLabels,
                scale, delayCentis);
        if (bytes == null) {
            throw new IOException("Circuit has no drawable content");
        }
        writeBytes(bytes, output);
    }

    /** Encodes equally sized bitmaps as an animated GIF89a and writes it to a SAF stream. */
    static void writeAnimatedGif(List<Bitmap> frames, int delayCentis, int loopCount,
            OutputStream output) throws IOException {
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        final byte[] bytes = BatchCircuitExporter.exportFramesGif(frames, delayCentis,
                loopCount);
        writeBytes(bytes, output);
    }

    /** Writes UTF-8 text to an output stream and flushes it. */
    static void writeText(String text, OutputStream output) throws IOException {
        if (text == null) {
            throw new IllegalArgumentException("text is null");
        }
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        output.write(text.getBytes(StandardCharsets.UTF_8));
        output.flush();
    }

    /** Fits content into the page preserving aspect ratio and centering it. */
    static RectF fitRect(int contentWidth, int contentHeight, int pageWidth,
            int pageHeight, int margin) {
        final float availableWidth = Math.max(1f, pageWidth - margin * 2f);
        final float availableHeight = Math.max(1f, pageHeight - margin * 2f);
        final float scale = Math.min(availableWidth / contentWidth,
                availableHeight / contentHeight);
        final float width = contentWidth * scale;
        final float height = contentHeight * scale;
        final float left = (pageWidth - width) / 2f;
        final float top = (pageHeight - height) / 2f;
        return new RectF(left, top, left + width, top + height);
    }

    /** Saves the bitmap as a PNG in the app cache directory exposed by CircFileProvider. */
    static File createSharePng(Context context, String circuitName, Bitmap bitmap)
            throws IOException {
        final File directory = new File(context.getCacheDir(), SHARE_DIR);
        if (!directory.exists() && !directory.mkdirs() && !directory.isDirectory()) {
            throw new IOException("Cannot create share cache directory");
        }
        final File file = new File(directory, sanitizeFileName(circuitName) + ".png");
        if (file.exists() && !file.delete()) {
            throw new IOException("Cannot replace cached share file");
        }
        boolean succeeded = false;
        try (FileOutputStream out = new FileOutputStream(file)) {
            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                throw new IOException("PNG encoding failed");
            }
            out.flush();
            succeeded = true;
            return file;
        } finally {
            if (!succeeded) {
                //noinspection ResultOfMethodCallIgnored
                file.delete();
            }
        }
    }

    static String sanitizeFileName(String name) {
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
