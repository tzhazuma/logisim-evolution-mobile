package com.logisim.evolution.mobile;

import android.content.ContentResolver;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorMatrix;
import android.graphics.ColorMatrixColorFilter;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.pdf.PdfDocument;
import android.net.Uri;
import android.provider.DocumentsContract;

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.helpers.BatchCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.GifCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.JpegCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.SvgCircuitExporter;
import com.logisim.evolution.mobile.core.helpers.TikzCircuitExporter;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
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
    static final int EXPORT_IMAGE_MAX_SIDE = 4096;
    static final long EXPORT_IMAGE_MAX_PIXELS = 16_000_000L;

    /** Formats supported by per-file directory batch export. */
    enum BatchOutputFormat {
        JPEG("jpg", "image/jpeg"),
        GIF("gif", "image/gif"),
        PNG("png", "image/png"),
        SVG("svg", "image/svg+xml");

        final String extension;
        final String mimeType;

        BatchOutputFormat(String extension, String mimeType) {
            this.extension = extension;
            this.mimeType = mimeType;
        }
    }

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

    /**
     * Scales a rendered circuit bitmap by a relative export factor (0.5x, 1x,
     * 2x, 4x) while capping the output at the export image limits. Returns the
     * source bitmap unchanged for a factor of 1.
     */
    static Bitmap scaleForExport(Bitmap source, float factor) {
        if (source == null) {
            return null;
        }
        float resolved = factor;
        if (!(resolved > 0f) || Float.isInfinite(resolved)) {
            resolved = 1f;
        }
        if (resolved == 1f) {
            return source;
        }
        int width = Math.max(1, Math.round(source.getWidth() * resolved));
        int height = Math.max(1, Math.round(source.getHeight() * resolved));
        final float sideFactor = Math.min(1f,
                (float) EXPORT_IMAGE_MAX_SIDE / Math.max(width, height));
        width = Math.max(1, Math.round(width * sideFactor));
        height = Math.max(1, Math.round(height * sideFactor));
        long pixels = (long) width * height;
        if (pixels > EXPORT_IMAGE_MAX_PIXELS) {
            final double scale = Math.sqrt((double) EXPORT_IMAGE_MAX_PIXELS / pixels);
            width = Math.max(1, (int) Math.round(width * scale));
            height = Math.max(1, (int) Math.round(height * scale));
        }
        if (width == source.getWidth() && height == source.getHeight()) {
            return source;
        }
        final Bitmap target = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        try {
            final Canvas canvas = new Canvas(target);
            canvas.drawColor(0xff0f172a);
            final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
            canvas.drawBitmap(source, null, new RectF(0f, 0f, width, height), paint);
            return target;
        } catch (RuntimeException | OutOfMemoryError error) {
            target.recycle();
            throw error;
        }
    }

    /**
     * Builds per-file batch exports for every non-empty project circuit in the
     * requested format. Keys are unique sanitized file names.
     */
    static Map<String, byte[]> buildBatchFiles(CircProject project,
            BatchOutputFormat format, float scaleMultiplier, int jpegQuality,
            int gifDelayCentis) throws IOException {
        if (project == null) {
            throw new IllegalArgumentException("project is null");
        }
        if (format == null) {
            throw new IllegalArgumentException("format is null");
        }
        final float multiplier = scaleMultiplier > 0f && !Float.isInfinite(scaleMultiplier)
                ? scaleMultiplier : 1f;
        if (format == BatchOutputFormat.JPEG || format == BatchOutputFormat.GIF) {
            return BatchCircuitExporter.exportProject(project, null,
                    format == BatchOutputFormat.JPEG
                            ? BatchCircuitExporter.Format.JPEG
                            : BatchCircuitExporter.Format.GIF,
                    JpegCircuitExporter.DEFAULT_SCALE * multiplier,
                    jpegQuality, gifDelayCentis);
        }
        final Map<String, byte[]> files = new LinkedHashMap<>();
        final Map<String, Integer> used = new LinkedHashMap<>();
        for (CircProject.Circuit circuit : project.circuits()) {
            if (circuit.components().isEmpty() && circuit.wires().isEmpty()) {
                continue;
            }
            final byte[] bytes;
            if (format == BatchOutputFormat.SVG) {
                bytes = SvgCircuitExporter.export(circuit, null)
                        .getBytes(StandardCharsets.UTF_8);
            } else {
                final Bitmap bitmap = JpegCircuitExporter.renderCircuit(circuit, null,
                        JpegCircuitExporter.DEFAULT_SCALE * multiplier,
                        JpegCircuitExporter.MAX_SIDE, JpegCircuitExporter.MAX_PIXELS);
                if (bitmap == null) {
                    continue;
                }
                try {
                    final ByteArrayOutputStream buffer = new ByteArrayOutputStream();
                    if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, buffer)) {
                        throw new IOException("PNG encoding failed");
                    }
                    bytes = buffer.toByteArray();
                } finally {
                    bitmap.recycle();
                }
            }
            if (bytes.length == 0) {
                continue;
            }
            final String key = uniqueFileName(
                    BatchCircuitExporter.sanitizeName(circuit.name()), "." + format.extension,
                    used);
            files.put(key, bytes);
        }
        return files;
    }

    /** Outcome of writing per-file batch exports into a SAF document tree. */
    static final class DirectoryWriteResult {
        final int count;
        final List<String> fileNames;
        final String directoryName;
        final String directoryUri;

        DirectoryWriteResult(int count, List<String> fileNames,
                String directoryName, String directoryUri) {
            this.count = count;
            this.fileNames = fileNames;
            this.directoryName = directoryName;
            this.directoryUri = directoryUri;
        }
    }

    /**
     * Writes each named file individually into a SAF document tree chosen with
     * ACTION_OPEN_DOCUMENT_TREE, avoiding collisions with existing child names.
     */
    static DirectoryWriteResult writeDirectoryToTree(Context context, Uri treeUri,
            Map<String, byte[]> files) throws IOException {
        if (context == null || treeUri == null) {
            throw new IOException("No export directory selected");
        }
        final ContentResolver resolver = context.getContentResolver();
        final Uri parent;
        final String treeDocumentId;
        try {
            treeDocumentId = DocumentsContract.getTreeDocumentId(treeUri);
            parent = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocumentId);
        } catch (RuntimeException error) {
            throw new IOException("Invalid export directory", error);
        }
        final String directoryName = queryDisplayName(resolver, parent, treeUri);
        final Map<String, Integer> used = new LinkedHashMap<>();
        for (String existing : listChildNames(resolver, treeUri, treeDocumentId)) {
            used.put(existing, 1);
        }
        final List<String> writtenNames = new java.util.ArrayList<>();
        for (Map.Entry<String, byte[]> entry : files.entrySet()) {
            final byte[] data = entry.getValue();
            if (data == null || data.length == 0) {
                continue;
            }
            final String name = uniqueFileName(entry.getKey(), "", used);
            final String mime = mimeTypeForName(name);
            Uri document = null;
            String attemptName = name;
            for (int attempt = 0; attempt < 100 && document == null; attempt++) {
                try {
                    document = DocumentsContract.createDocument(resolver, parent, mime,
                            attemptName);
                } catch (RuntimeException error) {
                    throw new IOException("Cannot create " + attemptName, error);
                }
                if (document == null) {
                    attemptName = uniqueFileName(entry.getKey(), "", used);
                }
            }
            if (document == null) {
                throw new IOException("Cannot create " + name);
            }
            final String createdName = queryDisplayName(resolver, document, null);
            try (OutputStream out = resolver.openOutputStream(document, "w")) {
                if (out == null) {
                    throw new IOException("Cannot open output stream for " + name);
                }
                out.write(data);
                out.flush();
            } catch (IOException | RuntimeException error) {
                throw error instanceof IOException ? (IOException) error
                        : new IOException("Cannot write " + name, error);
            }
            writtenNames.add(createdName == null || createdName.isEmpty()
                    ? attemptName : createdName);
        }
        return new DirectoryWriteResult(writtenNames.size(), writtenNames,
                directoryName, treeUri.toString());
    }

    /** Queries a SAF document's display name, falling back to a URI label. */
    static String queryDisplayName(ContentResolver resolver, Uri documentUri, Uri fallbackUri) {
        if (resolver != null && documentUri != null) {
            try (android.database.Cursor cursor = resolver.query(documentUri,
                    new String[] {DocumentsContract.Document.COLUMN_DISPLAY_NAME},
                    null, null, null)) {
                if (cursor != null && cursor.moveToFirst()) {
                    final String name = cursor.getString(0);
                    if (name != null && !name.isEmpty()) {
                        return name;
                    }
                }
            } catch (RuntimeException error) {
                // Fall through to the URI-derived label.
            }
        }
        final Uri source = fallbackUri == null ? documentUri : fallbackUri;
        if (source == null) {
            return "";
        }
        final String last = source.getLastPathSegment();
        if (last == null || last.isEmpty()) {
            return source.toString();
        }
        final int colon = last.lastIndexOf(':');
        return colon >= 0 && colon + 1 < last.length() ? last.substring(colon + 1) : last;
    }

    /** Lists existing child document display names in a picked SAF tree. */
    private static List<String> listChildNames(ContentResolver resolver, Uri treeUri,
            String treeDocumentId) {
        final List<String> names = new java.util.ArrayList<>();
        try {
            final Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri,
                    treeDocumentId);
            try (android.database.Cursor cursor = resolver.query(children,
                    new String[] {DocumentsContract.Document.COLUMN_DISPLAY_NAME},
                    null, null, null)) {
                if (cursor != null) {
                    while (cursor.moveToNext()) {
                        final String name = cursor.getString(0);
                        if (name != null && !name.isEmpty()) {
                            names.add(name);
                        }
                    }
                }
            }
        } catch (RuntimeException error) {
            // Providers without child queries fall back to create-time deduplication.
        }
        return names;
    }

    /** Renders a white-background page preview of a print-ready PDF page. */
    static Bitmap renderPrintPreview(Bitmap source, PdfOptions options, int targetWidth) {
        if (source == null) {
            return null;
        }
        final PdfOptions resolved = options == null ? PdfOptions.defaults() : options;
        final boolean landscape = resolved.isLandscape(source.getWidth(), source.getHeight());
        final int pageWidth = landscape ? resolved.paper.longSide : resolved.paper.shortSide;
        final int pageHeight = landscape ? resolved.paper.shortSide : resolved.paper.longSide;
        final int width = Math.max(64, targetWidth);
        final int height = Math.max(64, Math.round(width * (float) pageHeight / pageWidth));
        final Bitmap preview = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        try {
            final Canvas canvas = new Canvas(preview);
            canvas.drawColor(Color.WHITE);
            final float scaleX = width / (float) pageWidth;
            final float scaleY = height / (float) pageHeight;
            final RectF pageRect;
            if (resolved.scaleMode == PdfScaleMode.ACTUAL_SIZE) {
                final float drawW = source.getWidth() * ACTUAL_SIZE_PT_PER_PX;
                final float drawH = source.getHeight() * ACTUAL_SIZE_PT_PER_PX;
                final float left = (pageWidth - drawW) / 2f;
                final float top = (pageHeight - drawH) / 2f;
                pageRect = new RectF(left * scaleX, top * scaleY,
                        (left + drawW) * scaleX, (top + drawH) * scaleY);
            } else {
                final RectF fitted = fitRect(source.getWidth(), source.getHeight(),
                        pageWidth, pageHeight, PDF_PAGE_MARGIN);
                pageRect = new RectF(fitted.left * scaleX, fitted.top * scaleY,
                        fitted.right * scaleX, fitted.bottom * scaleY);
            }
            final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
            if (resolved.grayscale) {
                final ColorMatrix matrix = new ColorMatrix();
                matrix.setSaturation(0f);
                paint.setColorFilter(new ColorMatrixColorFilter(matrix));
            }
            canvas.drawBitmap(source, null, pageRect, paint);
            return preview;
        } catch (RuntimeException | OutOfMemoryError error) {
            preview.recycle();
            throw error;
        }
    }

    private static String mimeTypeForName(String name) {
        final String lower = name == null ? "" : name.toLowerCase(java.util.Locale.ROOT);
        if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) {
            return "image/jpeg";
        }
        if (lower.endsWith(".gif")) {
            return "image/gif";
        }
        if (lower.endsWith(".png")) {
            return "image/png";
        }
        if (lower.endsWith(".svg")) {
            return MIME_SVG;
        }
        return "application/octet-stream";
    }

    private static String uniqueFileName(String requested, String defaultSuffix,
            Map<String, Integer> used) {
        final String source = requested == null ? "" : requested.trim();
        String base;
        String suffix;
        final int dot = source.lastIndexOf('.');
        if (dot > 0) {
            base = sanitizeFileName(source.substring(0, dot));
            suffix = source.substring(dot);
        } else {
            base = sanitizeFileName(source);
            suffix = defaultSuffix == null ? "" : defaultSuffix;
        }
        int count = 1;
        String candidate = base + suffix;
        while (used.containsKey(candidate)) {
            count++;
            candidate = base + "-" + count + suffix;
        }
        used.put(candidate, 1);
        return candidate;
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
