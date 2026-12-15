package com.logisim.evolution.mobile.core.helpers;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;

import com.logisim.evolution.mobile.core.CircProject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.Map;

/**
 * Self-contained raster renderer and JPEG encoder for {@link CircProject.Circuit}.
 *
 * <p>Rendering mirrors the document view (dark background, wire strokes,
 * rounded component boxes with labels and pin dots) but lives in a standalone
 * module so exports can run off the UI thread and outside the view. The output
 * is produced by {@link Bitmap#compress} with the JPEG format and is verified to
 * carry the SOI ({@code FF D8}) and EOI ({@code FF D9}) markers.
 */
public final class JpegCircuitExporter {

    public static final float DEFAULT_SCALE = 2f;
    public static final int DEFAULT_QUALITY = 90;
    public static final int MIN_QUALITY = 1;
    public static final int MAX_QUALITY = 100;
    public static final int MAX_SIDE = 2048;
    public static final long MAX_PIXELS = 4_000_000L;
    public static final float EXPORT_PADDING = 32f;

    static final int BACKGROUND_COLOR = 0xff0f172a;
    private static final int WIRE_COLOR = 0xff64748b;
    private static final int COMPONENT_FILL = 0xff1e293b;
    private static final int INPUT_PIN_FILL = 0xff14532d;
    private static final int OUTPUT_PIN_FILL = 0xff172554;
    private static final int COMPONENT_STROKE = 0xff94a3b8;
    private static final int LABEL_COLOR = 0xffe2e8f0;
    private static final int DOT_COLOR = 0xff38bdf8;

    private JpegCircuitExporter() {
    }

    /**
     * Renders a circuit into an ARGB bitmap using the default pixel/unit scale
     * and export limits. Returns {@code null} when the circuit has no content.
     */
    public static Bitmap renderCircuit(CircProject.Circuit circuit,
            Map<Integer, String> valueLabels) {
        return renderCircuit(circuit, valueLabels, DEFAULT_SCALE, MAX_SIDE, MAX_PIXELS);
    }

    /**
     * Renders a circuit into an ARGB bitmap. {@code scale} is pixels per
     * Logisim canvas unit and is reduced uniformly when the result would exceed
     * {@code maxSide} or {@code maxPixels}. Returns {@code null} for a null or
     * empty circuit (no components and no wires).
     */
    public static Bitmap renderCircuit(CircProject.Circuit circuit,
            Map<Integer, String> valueLabels, float scale, int maxSide, long maxPixels) {
        if (circuit == null) {
            return null;
        }
        if (!(scale > 0f) || Float.isInfinite(scale)) {
            throw new IllegalArgumentException("scale must be positive and finite");
        }
        if (maxSide <= 0 || maxPixels <= 0) {
            throw new IllegalArgumentException("Export limits must be positive");
        }
        final RectF bounds = contentBounds(circuit, EXPORT_PADDING);
        if (bounds == null) {
            return null;
        }
        final float worldWidth = Math.max(1f, bounds.width());
        final float worldHeight = Math.max(1f, bounds.height());
        float effectiveScale = scale;
        final float sideLimit = maxSide / Math.max(worldWidth, worldHeight);
        if (effectiveScale > sideLimit) {
            effectiveScale = sideLimit;
        }
        final long pixelsAtScale = Math.max(1L, (long) Math.ceil(worldWidth * effectiveScale))
                * Math.max(1L, (long) Math.ceil(worldHeight * effectiveScale));
        if (pixelsAtScale > maxPixels) {
            effectiveScale *= (float) Math.sqrt((double) maxPixels / (double) pixelsAtScale);
        }
        final int pixelWidth = Math.max(1, Math.round(worldWidth * effectiveScale));
        final int pixelHeight = Math.max(1, Math.round(worldHeight * effectiveScale));

        Bitmap bitmap = Bitmap.createBitmap(pixelWidth, pixelHeight, Bitmap.Config.ARGB_8888);
        try {
            final Canvas target = new Canvas(bitmap);
            target.drawColor(BACKGROUND_COLOR);
            final float renderScale = Math.min(pixelWidth / bounds.width(),
                    pixelHeight / bounds.height());
            final float offsetX = (pixelWidth - bounds.width() * renderScale) / 2f
                    - bounds.left * renderScale;
            final float offsetY = (pixelHeight - bounds.height() * renderScale) / 2f
                    - bounds.top * renderScale;
            final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
            final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
            text.setColor(LABEL_COLOR);
            text.setTextAlign(Paint.Align.CENTER);
            drawScene(target, circuit, valueLabels, renderScale, offsetX, offsetY, paint, text);
            return bitmap;
        } catch (RuntimeException | OutOfMemoryError error) {
            bitmap.recycle();
            throw error;
        }
    }

    /**
     * Scales an already-rendered circuit bitmap (for example the bitmap from
     * {@code CircDocumentView.ExportSnapshot.render()}) to a new pixel/unit
     * scale while respecting the same side and pixel limits.
     */
    public static Bitmap scaleBitmap(Bitmap source, float scale, int maxSide, long maxPixels) {
        if (source == null) {
            return null;
        }
        if (!(scale > 0f) || Float.isInfinite(scale)) {
            throw new IllegalArgumentException("scale must be positive and finite");
        }
        if (maxSide <= 0 || maxPixels <= 0) {
            throw new IllegalArgumentException("Export limits must be positive");
        }
        int width = Math.max(1, Math.round(source.getWidth() * scale));
        int height = Math.max(1, Math.round(source.getHeight() * scale));
        final float sideFactor = Math.min(1f, (float) maxSide / Math.max(width, height));
        width = Math.max(1, Math.round(width * sideFactor));
        height = Math.max(1, Math.round(height * sideFactor));
        final long pixels = (long) width * height;
        if (pixels > maxPixels) {
            final double factor = Math.sqrt((double) maxPixels / (double) pixels);
            width = Math.max(1, (int) Math.round(width * factor));
            height = Math.max(1, (int) Math.round(height * factor));
        }
        Bitmap target = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        try {
            final Canvas canvas = new Canvas(target);
            canvas.drawColor(BACKGROUND_COLOR);
            final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
            canvas.drawBitmap(source, null,
                    new RectF(0f, 0f, width, height), paint);
            return target;
        } catch (RuntimeException | OutOfMemoryError error) {
            target.recycle();
            throw error;
        }
    }

    /**
     * Renders and encodes the circuit as JPEG bytes. Returns {@code null} when
     * the circuit is null or empty.
     */
    public static byte[] export(CircProject.Circuit circuit,
            Map<Integer, String> valueLabels, float scale, int quality) throws IOException {
        final Bitmap bitmap = renderCircuit(circuit, valueLabels, scale, MAX_SIDE, MAX_PIXELS);
        if (bitmap == null) {
            return null;
        }
        try {
            return encode(bitmap, quality);
        } finally {
            bitmap.recycle();
        }
    }

    /** Scales an existing circuit bitmap, encodes it as JPEG and recycles the intermediate. */
    public static byte[] exportScaled(Bitmap source, float scale, int quality) throws IOException {
        final Bitmap scaled = scaleBitmap(source, scale, MAX_SIDE, MAX_PIXELS);
        if (scaled == null) {
            return null;
        }
        try {
            return encode(scaled, quality);
        } finally {
            scaled.recycle();
        }
    }

    /**
     * Encodes an ARGB bitmap as baseline JPEG bytes with the given quality
     * (clamped to 1..100). The caller keeps ownership of the bitmap.
     */
    public static byte[] encode(Bitmap bitmap, int quality) throws IOException {
        if (bitmap == null) {
            throw new IllegalArgumentException("bitmap is null");
        }
        if (bitmap.getWidth() <= 0 || bitmap.getHeight() <= 0) {
            throw new IOException("Bitmap has no pixels");
        }
        final int clampedQuality = Math.max(MIN_QUALITY, Math.min(MAX_QUALITY, quality));
        final ByteArrayOutputStream out = new ByteArrayOutputStream(
                Math.min(8 * 1024 * 1024, bitmap.getWidth() * bitmap.getHeight() / 4 + 4096));
        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, clampedQuality, out)) {
            throw new IOException("JPEG encoding failed");
        }
        final byte[] bytes = out.toByteArray();
        if (bytes.length < 4 || (bytes[0] & 0xFF) != 0xFF || (bytes[1] & 0xFF) != 0xD8) {
            throw new IOException("JPEG encode produced no SOI marker");
        }
        final int end = bytes.length;
        if ((bytes[end - 2] & 0xFF) != 0xFF || (bytes[end - 1] & 0xFF) != 0xD9) {
            throw new IOException("JPEG encode produced no EOI marker");
        }
        return bytes;
    }

    private static RectF contentBounds(CircProject.Circuit circuit, float padding) {
        if (circuit.components().isEmpty() && circuit.wires().isEmpty()) {
            return null;
        }
        final RectF bounds = new RectF(Float.MAX_VALUE, Float.MAX_VALUE,
                -Float.MAX_VALUE, -Float.MAX_VALUE);
        for (CircProject.Component component : circuit.components()) {
            bounds.union(componentBounds(component));
        }
        for (CircProject.Wire wire : circuit.wires()) {
            bounds.union(Math.min(wire.from().x(), wire.to().x()),
                    Math.min(wire.from().y(), wire.to().y()),
                    Math.max(wire.from().x(), wire.to().x()),
                    Math.max(wire.from().y(), wire.to().y()));
        }
        bounds.inset(-padding, -padding);
        return bounds;
    }

    private static RectF componentBounds(CircProject.Component component) {
        final boolean pin = "Pin".equals(component.name());
        final float halfWidth = pin ? 30f : 40f;
        final float halfHeight = pin ? 15f : 25f;
        float centerX = component.x();
        float centerY = component.y();
        final String facing = component.attribute("facing");
        if ("east".equals(facing) || facing == null) {
            centerX -= halfWidth;
        } else if ("west".equals(facing)) {
            centerX += halfWidth;
        } else if ("south".equals(facing)) {
            centerY -= halfHeight;
        } else if ("north".equals(facing)) {
            centerY += halfHeight;
        }
        return new RectF(centerX - halfWidth, centerY - halfHeight,
                centerX + halfWidth, centerY + halfHeight);
    }

    private static void drawScene(Canvas canvas, CircProject.Circuit circuit,
            Map<Integer, String> valueLabels, float scale, float offsetX, float offsetY,
            Paint paint, Paint text) {
        canvas.save();
        canvas.translate(offsetX, offsetY);
        canvas.scale(scale, scale);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2f);
        paint.setColor(WIRE_COLOR);
        for (CircProject.Wire wire : circuit.wires()) {
            canvas.drawLine(wire.from().x(), wire.from().y(),
                    wire.to().x(), wire.to().y(), paint);
        }
        final String[] labels = new String[circuit.components().size()];
        for (int i = 0; i < circuit.components().size(); i++) {
            final String value = valueLabels == null ? null : valueLabels.get(i);
            labels[i] = value;
        }
        for (int i = 0; i < circuit.components().size(); i++) {
            drawComponent(canvas, circuit.components().get(i), labels[i], paint, text);
        }
        canvas.restore();
    }

    private static void drawComponent(Canvas canvas, CircProject.Component component,
            String valueLabel, Paint paint, Paint text) {
        final boolean pin = "Pin".equals(component.name());
        final boolean outputPin = pin && Boolean.parseBoolean(component.attribute("output"));
        final RectF bounds = componentBounds(component);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(outputPin ? OUTPUT_PIN_FILL : pin ? INPUT_PIN_FILL : COMPONENT_FILL);
        canvas.drawRoundRect(bounds, 5f, 5f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2f);
        paint.setColor(COMPONENT_STROKE);
        canvas.drawRoundRect(bounds, 5f, 5f, paint);
        String label = component.attribute("label");
        if (label == null || label.isEmpty()) {
            label = component.name().replace(" Gate", "");
        }
        if (valueLabel != null) {
            label += "=" + valueLabel;
        }
        text.setTextSize(pin ? 12f : 10f);
        canvas.drawText(label, bounds.centerX(), bounds.centerY() + 4f, text);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(DOT_COLOR);
        canvas.drawCircle(component.x(), component.y(), 3f, paint);
    }
}
