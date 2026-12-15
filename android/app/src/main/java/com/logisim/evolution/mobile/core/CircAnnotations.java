package com.logisim.evolution.mobile.core;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Helpers for upstream Logisim-evolution Base library canvas annotations
 * ({@code Text} and {@code Image} components).
 *
 * <p>Annotations are ordinary {@code <comp lib=".." name="Text">} /
 * {@code <comp lib=".." name="Image">} elements, so the existing XML round
 * trip, undo history, autosave and export paths keep them without model
 * changes. The simulation mapper ignores them.
 */
public final class CircAnnotations {

    public static final String LIBRARY = "Base";
    public static final String TEXT = "Text";
    public static final String IMAGE = "Image";
    public static final String DEFAULT_FONT_FAMILY = "SansSerif";
    public static final String DEFAULT_FONT_STYLE = "plain";
    public static final int DEFAULT_FONT_SIZE = 12;
    public static final String DEFAULT_COLOR = "#000000";
    public static final String DEFAULT_HALIGN = "center";
    public static final String DEFAULT_VALIGN = "base";
    public static final String DEFAULT_SCALE = "fit";

    private CircAnnotations() {
    }

    public static boolean isText(CircProject.Component component) {
        return component != null && TEXT.equals(component.name());
    }

    public static boolean isImage(CircProject.Component component) {
        return component != null && IMAGE.equals(component.name());
    }

    public static boolean isAnnotation(CircProject.Component component) {
        return isText(component) || isImage(component);
    }

    /** Parsed font description compatible with upstream {@code Family style size}. */
    public record FontSpec(String family, String style, int size) {
        public boolean bold() {
            return "bold".equals(style) || "bolditalic".equals(style);
        }

        public boolean italic() {
            return "italic".equals(style) || "bolditalic".equals(style);
        }
    }

    public static FontSpec parseFont(String raw) {
        String family = DEFAULT_FONT_FAMILY;
        String style = DEFAULT_FONT_STYLE;
        int size = DEFAULT_FONT_SIZE;
        if (raw != null) {
            final String[] parts = raw.trim().split("\\s+");
            if (parts.length >= 3) {
                try {
                    size = Math.max(4, Math.min(200, Integer.parseInt(parts[parts.length - 1])));
                    final String candidateStyle = parts[parts.length - 2].toLowerCase(Locale.ROOT);
                    if ("plain".equals(candidateStyle) || "italic".equals(candidateStyle)
                            || "bold".equals(candidateStyle)
                            || "bolditalic".equals(candidateStyle)) {
                        style = candidateStyle;
                        final StringBuilder familyBuilder = new StringBuilder();
                        for (int i = 0; i < parts.length - 2; i++) {
                            if (familyBuilder.length() > 0) {
                                familyBuilder.append(' ');
                            }
                            familyBuilder.append(parts[i]);
                        }
                        if (familyBuilder.length() > 0) {
                            family = familyBuilder.toString();
                        }
                    }
                } catch (NumberFormatException ignored) {
                    // Keep defaults on malformed font strings.
                }
            }
        }
        return new FontSpec(family, style, size);
    }

    public static String formatFont(String family, String style, int size) {
        String safeFamily = family == null ? "" : family.trim();
        if (safeFamily.isEmpty()) {
            safeFamily = DEFAULT_FONT_FAMILY;
        }
        String safeStyle = style == null ? "" : style.trim().toLowerCase(Locale.ROOT);
        if (!"plain".equals(safeStyle) && !"italic".equals(safeStyle)
                && !"bold".equals(safeStyle) && !"bolditalic".equals(safeStyle)) {
            safeStyle = DEFAULT_FONT_STYLE;
        }
        final int safeSize = Math.max(4, Math.min(200, size));
        return safeFamily + " " + safeStyle + " " + safeSize;
    }

    public static String normalizeFont(String raw) {
        final FontSpec spec = parseFont(raw);
        return formatFont(spec.family(), spec.style(), spec.size());
    }

    /** Parses {@code #rgb}, {@code #rrggbb}, {@code #rrggbbaa} or {@code 0xrrggbb} colors. */
    public static int parseColor(String raw, int fallback) {
        if (raw == null) {
            return fallback;
        }
        String text = raw.trim();
        if (text.isEmpty()) {
            return fallback;
        }
        if (text.startsWith("0x") || text.startsWith("0X")) {
            text = text.substring(2);
        }
        if (text.startsWith("#")) {
            text = text.substring(1);
        }
        try {
            if (text.length() == 3) {
                final int r = Integer.parseInt(text.substring(0, 1), 16) * 17;
                final int g = Integer.parseInt(text.substring(1, 2), 16) * 17;
                final int b = Integer.parseInt(text.substring(2, 3), 16) * 17;
                return 0xff000000 | (r << 16) | (g << 8) | b;
            }
            if (text.length() == 6) {
                return 0xff000000 | Integer.parseInt(text, 16);
            }
            if (text.length() == 8) {
                final long value = Long.parseLong(text, 16);
                final int a = (int) ((value >>> 24) & 0xFF);
                final int r = (int) ((value >>> 16) & 0xFF);
                final int g = (int) ((value >>> 8) & 0xFF);
                final int b = (int) (value & 0xFF);
                return (a << 24) | (r << 16) | (g << 8) | b;
            }
        } catch (NumberFormatException ignored) {
            return fallback;
        }
        return fallback;
    }

    public static boolean isValidColor(String raw) {
        if (raw == null || raw.trim().isEmpty()) {
            return true;
        }
        return parseColor(raw, 0x7fffffff) != 0x7fffffff;
    }

    public static String normalizeHAlign(String raw) {
        final String value = raw == null ? "" : raw.trim().toLowerCase(Locale.ROOT);
        return "left".equals(value) || "right".equals(value) || "center".equals(value)
                ? value : DEFAULT_HALIGN;
    }

    public static String normalizeVAlign(String raw) {
        final String value = raw == null ? "" : raw.trim().toLowerCase(Locale.ROOT);
        if ("top".equals(value) || "base".equals(value) || "bottom".equals(value)
                || "center".equals(value)) {
            return value;
        }
        return DEFAULT_VALIGN;
    }

    public static String normalizeScale(String raw) {
        final String value = raw == null ? "" : raw.trim().toLowerCase(Locale.ROOT);
        return "fit".equals(value) || "stretch".equals(value) || "cover".equals(value)
                ? value : DEFAULT_SCALE;
    }

    public static Map<String, String> textAttributes(String text, String font, String color,
            String halign, String valign) {
        final Map<String, String> attributes = new LinkedHashMap<>();
        attributes.put("text", text == null ? "" : text);
        attributes.put("font", normalizeFont(font));
        attributes.put("color", normalizeColorString(color));
        attributes.put("halign", normalizeHAlign(halign));
        attributes.put("valign", normalizeVAlign(valign));
        return attributes;
    }

    public static Map<String, String> imageAttributes(String source, int width, int height,
            String scale) {
        final Map<String, String> attributes = new LinkedHashMap<>();
        attributes.put("image", source == null ? "" : source);
        attributes.put("width", String.valueOf(Math.max(1, Math.min(4096, width))));
        attributes.put("height", String.valueOf(Math.max(1, Math.min(4096, height))));
        attributes.put("scale", normalizeScale(scale));
        return attributes;
    }

    private static String normalizeColorString(String raw) {
        if (raw == null || raw.trim().isEmpty()) {
            return DEFAULT_COLOR;
        }
        final int argb = parseColor(raw, 0x7fffffff);
        if (argb == 0x7fffffff) {
            return DEFAULT_COLOR;
        }
        if ((argb >>> 24) == 0xFF) {
            return String.format(Locale.ROOT, "#%06x", argb & 0xFFFFFF);
        }
        return String.format(Locale.ROOT, "#%06x%02x", argb & 0xFFFFFF, (argb >>> 24) & 0xFF);
    }

    public static int textFontSize(CircProject.Component component) {
        if (component == null) {
            return DEFAULT_FONT_SIZE;
        }
        return Math.max(4, Math.min(160, parseFont(component.attribute("font")).size()));
    }

    /** Approximate text box relative to the component anchor point. */
    public static float[] textBounds(CircProject.Component component, int locX, int locY) {
        final FontSpec font = parseFont(component == null ? null : component.attribute("font"));
        final String raw = component == null ? "" : component.attribute("text");
        final String text = raw == null ? "" : raw;
        final String[] lines = text.split("\n", -1);
        int maxChars = 0;
        for (final String line : lines) {
            maxChars = Math.max(maxChars, line.length());
        }
        if (maxChars == 0 && lines.length <= 1) {
            maxChars = 1;
        }
        // Bold glyphs are slightly wider; CJK-ish text is much wider per code point.
        float charWidth = font.size() * (font.bold() ? 0.68f : 0.62f);
        float width = 0f;
        for (final String line : lines) {
            float lineWidth = 0f;
            for (int i = 0; i < line.length(); i++) {
                lineWidth += line.charAt(i) > 0x2E80 ? font.size() * 1.05f : charWidth;
            }
            width = Math.max(width, lineWidth);
        }
        width = Math.max(font.size() * 0.6f, width);
        final float height = Math.max(font.size(), lines.length * font.size() * 1.25f);
        final String halign = normalizeHAlign(component == null ? null : component.attribute("halign"));
        final String valign = normalizeVAlign(component == null ? null : component.attribute("valign"));
        float left = locX;
        if ("center".equals(halign)) {
            left = locX - width / 2f;
        } else if ("right".equals(halign)) {
            left = locX - width;
        }
        float top = locY;
        if ("center".equals(valign)) {
            top = locY - height / 2f;
        } else if ("bottom".equals(valign)) {
            top = locY - height;
        } else if ("base".equals(valign)) {
            top = locY - height + font.size() * 0.25f;
        }
        return new float[] {left, top, left + width, top + height};
    }

    public static int imageWidth(CircProject.Component component) {
        return parseDimension(component == null ? null : component.attribute("width"), 80);
    }

    public static int imageHeight(CircProject.Component component) {
        return parseDimension(component == null ? null : component.attribute("height"), 60);
    }

    public static int[] imageBounds(CircProject.Component component, int locX, int locY) {
        return new int[] {locX, locY, locX + imageWidth(component),
                locY + imageHeight(component)};
    }

    private static int parseDimension(String raw, int fallback) {
        if (raw == null || raw.trim().isEmpty()) {
            return fallback;
        }
        try {
            return Math.max(1, Math.min(4096, Integer.parseInt(raw.trim())));
        } catch (NumberFormatException ignored) {
            return fallback;
        }
    }

    public static int[] componentBounds(CircProject.Component component, int locX, int locY) {
        if (isText(component)) {
            final float[] bounds = textBounds(component, locX, locY);
            return new int[] {Math.round(bounds[0]), Math.round(bounds[1]),
                    Math.round(bounds[2]), Math.round(bounds[3])};
        }
        if (isImage(component)) {
            return imageBounds(component, locX, locY);
        }
        return null;
    }

    /** Decodes a {@code data:image/...;base64,...} annotation source, or returns null. */
    public static byte[] decodeBase64DataUrl(String source) {
        if (source == null) {
            return null;
        }
        final String text = source.trim();
        if (!text.startsWith("data:image/")) {
            return null;
        }
        final int comma = text.indexOf(',');
        if (comma < 0) {
            return null;
        }
        final String header = text.substring(0, comma).toLowerCase(Locale.ROOT);
        if (!header.contains(";base64")) {
            return null;
        }
        try {
            return Base64.getMimeDecoder().decode(
                    text.substring(comma + 1).getBytes(StandardCharsets.US_ASCII));
        } catch (IllegalArgumentException ignored) {
            return null;
        }
    }

    public static String imageSourceName(String source) {
        if (source == null || source.trim().isEmpty()) {
            return "image";
        }
        final String text = source.trim();
        if (text.startsWith("data:image/")) {
            final int comma = text.indexOf(',');
            final int length = comma >= 0 ? Math.max(0, text.length() - comma - 1) : text.length();
            return "data:image (" + length + " chars)";
        }
        final int slash = Math.max(text.lastIndexOf('/'), text.lastIndexOf('\\'));
        return slash >= 0 && slash + 1 < text.length() ? text.substring(slash + 1) : text;
    }

    /** Mutable-friendly copy of all annotation components in a circuit. */
    public static List<CircProject.Component> annotations(CircProject.Circuit circuit) {
        final List<CircProject.Component> result = new ArrayList<>();
        if (circuit == null) {
            return result;
        }
        for (final CircProject.Component component : circuit.components()) {
            if (isAnnotation(component)) {
                result.add(component);
            }
        }
        return result;
    }
}
