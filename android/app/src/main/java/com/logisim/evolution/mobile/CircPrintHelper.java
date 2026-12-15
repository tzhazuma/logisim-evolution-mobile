package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Bitmap;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.print.PageRange;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintDocumentInfo;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.function.Consumer;

/** Builds a print-ready circuit PDF in cache and serves it to Android's print framework. */
final class CircPrintHelper {

    private static final int PRINT_RESOLUTION_DPI = 300;
    private static final String PRINT_SUFFIX = "-print.pdf";

    private CircPrintHelper() {
    }

    /**
     * Renders the bitmap into a single-page PDF honoring the print options and
     * stores it in the cache directory exposed by CircFileProvider.
     */
    static File createPrintPdf(Context context, String circuitName, Bitmap bitmap,
            CircExportHelper.PdfOptions options) throws IOException {
        if (bitmap == null) {
            throw new IllegalArgumentException("bitmap is null");
        }
        final File directory = new File(context.getCacheDir(), CircExportHelper.SHARE_DIR);
        if (!directory.exists() && !directory.mkdirs() && !directory.isDirectory()) {
            throw new IOException("Cannot create print cache directory");
        }
        final File file = new File(directory,
                CircExportHelper.sanitizeFileName(circuitName) + PRINT_SUFFIX);
        if (file.exists() && !file.delete()) {
            throw new IOException("Cannot replace cached print file");
        }
        boolean succeeded = false;
        try (FileOutputStream out = new FileOutputStream(file)) {
            CircExportHelper.writePdf(bitmap, out, options);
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

    /** Builds print attributes that match the generated PDF page and orientation. */
    static PrintAttributes createPrintAttributes(Bitmap bitmap,
            CircExportHelper.PdfOptions options) {
        final CircExportHelper.PdfOptions resolved = options == null
                ? CircExportHelper.PdfOptions.defaults() : options;
        final boolean landscape = resolved.isLandscape(bitmap.getWidth(), bitmap.getHeight());
        final PrintAttributes.MediaSize media;
        if (resolved.paper == CircExportHelper.PaperSize.LETTER) {
            media = landscape ? PrintAttributes.MediaSize.NA_LETTER.asLandscape()
                    : PrintAttributes.MediaSize.NA_LETTER.asPortrait();
        } else {
            media = landscape ? PrintAttributes.MediaSize.ISO_A4.asLandscape()
                    : PrintAttributes.MediaSize.ISO_A4.asPortrait();
        }
        final PrintAttributes.Builder builder = new PrintAttributes.Builder();
        builder.setMediaSize(media);
        builder.setResolution(new PrintAttributes.Resolution("logisim",
                "Logisim Mobile", PRINT_RESOLUTION_DPI, PRINT_RESOLUTION_DPI));
        builder.setColorMode(resolved.grayscale
                ? PrintAttributes.COLOR_MODE_MONOCHROME : PrintAttributes.COLOR_MODE_COLOR);
        return builder.build();
    }

    /** Streams the cached print PDF to the print framework's destination file. */
    static final class PdfPrintDocumentAdapter extends PrintDocumentAdapter {
        private final File pdfFile;
        private final String jobName;
        private final Consumer<String> errorCallback;

        PdfPrintDocumentAdapter(File pdfFile, String jobName, Consumer<String> errorCallback) {
            this.pdfFile = pdfFile;
            this.jobName = jobName;
            this.errorCallback = errorCallback;
        }

        @Override
        public void onLayout(PrintAttributes oldAttributes, PrintAttributes newAttributes,
                CancellationSignal cancellationSignal, LayoutResultCallback callback,
                Bundle extras) {
            if (cancellationSignal != null && cancellationSignal.isCanceled()) {
                callback.onLayoutCancelled();
                return;
            }
            final PrintDocumentInfo info = new PrintDocumentInfo.Builder(jobName)
                    .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                    .setPageCount(1)
                    .build();
            callback.onLayoutFinished(info, true);
        }

        @Override
        public void onWrite(PageRange[] pages, ParcelFileDescriptor destination,
                CancellationSignal cancellationSignal, WriteResultCallback callback) {
            if (cancellationSignal != null && cancellationSignal.isCanceled()) {
                callback.onWriteCancelled();
                return;
            }
            try (InputStream in = new FileInputStream(pdfFile);
                    OutputStream out = new FileOutputStream(destination.getFileDescriptor())) {
                final byte[] buffer = new byte[16 * 1024];
                int read;
                while ((read = in.read(buffer)) > 0) {
                    if (cancellationSignal != null && cancellationSignal.isCanceled()) {
                        callback.onWriteCancelled();
                        return;
                    }
                    out.write(buffer, 0, read);
                }
                out.flush();
                callback.onWriteFinished(new PageRange[] {PageRange.ALL_PAGES});
            } catch (IOException | RuntimeException error) {
                final String message = error.getMessage() == null
                        ? error.getClass().getSimpleName() : error.getMessage();
                if (errorCallback != null) {
                    errorCallback.accept(message);
                }
                callback.onWriteFailed(message);
            }
        }
    }
}
