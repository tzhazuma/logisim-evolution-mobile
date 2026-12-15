package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorMatrix;
import android.graphics.ColorMatrixColorFilter;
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
    static final String PDF_FILE_SUFFIX = ".pdf";
    /** At 96 dpi one bitmap pixel maps to 0.75 PDF points for actual-size printing. */
    static final float ACTUAL_SIZE_PT_PER_PX = 0.75f;

    /** Paper sizes supported by PDF export and printing. */
    enum PaperSize {
        A4(PDF_PAGE_SHORT_SIDE, PDF_PAGE_LONG_SIDE),
        LETTER(612, 792);

        final int shortSide;
        final int longSide;

        PaperSize(int shortSide, int longSide) {
            this.shortSide = shortSide;
            this.longSide = longSide;
        }
    }

    /** Page orientation for PDF export and printing. */
    enum PdfOrientation {
        AUTO,
        PORTRAIT,
        LANDSCAPE
    }

    /** How the circuit image is sized on the PDF page. */
    enum PdfScaleMode {
        FIT_PAGE,
        ACTUAL_SIZE
    }

    /** Print/export formatting options. */
    static final class PdfOptions {
        final PaperSize paper;
        final PdfOrientation orientation;
        final PdfScaleMode scaleMode;
        final boolean grayscale;

        PdfOptions(PaperSize paper, PdfOrientation orientation, PdfScaleMode scaleMode,
                boolean grayscale) {
            this.paper = paper == null ? PaperSize.A4 : paper;
            this.orientation = orientation == null ? PdfOrientation.AUTO : orientation;
            this.scaleMode = scaleMode == null ? PdfScaleMode.FIT_PAGE : scaleMode;
            this.grayscale = grayscale;
        }

        static PdfOptions defaults() {
            return new PdfOptions(PaperSize.A4, PdfOrientation.AUTO, PdfScaleMode.FIT_PAGE,
                    false);
        }

        boolean isLandscape(int imageWidth, int imageHeight) {
            if (orientation == PdfOrientation.LANDSCAPE) {
                return true;
            }
            if (orientation == PdfOrientation.PORTRAIT) {
                return false;
            }
            return imageWidth >= imageHeight;
        }
    }

    private CircExportHelper() {
    }

    /** Writes the rendered circuit bitmap onto one A4 landscape or portrait PDF page. */
    static void writePdf(Bitmap bitmap, OutputStream output) throws IOException {
        writePdf(bitmap, output, PdfOptions.defaults());
    }

    /** Writes the rendered circuit bitmap onto one PDF page using the given options. */
    static void writePdf(Bitmap bitmap, OutputStream output, PdfOptions options)
            throws IOException {
        if (bitmap == null) {
            throw new IllegalArgumentException("bitmap is null");
        }
        if (output == null) {
            throw new IOException("Cannot open output stream");
        }
        final PdfOptions resolved = options == null ? PdfOptions.defaults() : options;
        final boolean landscape = resolved.isLandscape(bitmap.getWidth(), bitmap.getHeight());
        final int pageWidth = landscape ? resolved.paper.longSide : resolved.paper.shortSide;
        final int pageHeight = landscape ? resolved.paper.shortSide : resolved.paper.longSide;
        final PdfDocument document = new PdfDocument();
        try {
            final PdfDocument.PageInfo info =
                    new PdfDocument.PageInfo.Builder(pageWidth, pageHeight, 1).create();
            final PdfDocument.Page page = document.startPage(info);
            final Canvas canvas = page.getCanvas();
            canvas.drawColor(Color.WHITE);
            final RectF destination;
            if (resolved.scaleMode == PdfScaleMode.ACTUAL_SIZE) {
                final float width = bitmap.getWidth() * ACTUAL_SIZE_PT_PER_PX;
                final float height = bitmap.getHeight() * ACTUAL_SIZE_PT_PER_PX;
                final float left = (pageWidth - width) / 2f;
                final float top = (pageHeight - height) / 2f;
                destination = new RectF(left, top, left + width, top + height);
            } else {
                destination = fitRect(bitmap.getWidth(), bitmap.getHeight(),
                        pageWidth, pageHeight, PDF_PAGE_MARGIN);
            }
            final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
            if (resolved.grayscale) {
                final ColorMatrix matrix = new ColorMatrix();
                matrix.setSaturation(0f);
                paint.setColorFilter(new ColorMatrixColorFilter(matrix));
            }
            canvas.save();
            canvas.clipRect(0, 0, pageWidth, pageHeight);
            canvas.drawBitmap(bitmap, null, destination, paint);
            canvas.restore();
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
