package com.logisim.evolution.mobile.core.helpers;

import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Pure-Java GIF89a encoder for circuit raster frames.
 *
 * <p>Pixels are supplied as ARGB integers (as produced by
 * {@code Bitmap.getPixels}). Each frame is flattened onto white, converted to a
 * deterministic palette (exact colors when at most 256 are present, otherwise
 * weighted median-cut over all frames) and encoded with the GIF LZW variant.
 * Single-frame and animated (Netscape loop extension) outputs are supported.
 */
public final class GifCircuitExporter {

    public static final int DEFAULT_DELAY_CENTIS = 50;
    public static final int DEFAULT_LOOP_COUNT = 0;
    public static final int MAX_DIMENSION = 65535;
    public static final long MAX_PIXELS = 16_000_000L;
    public static final int MAX_FRAMES = 240;
    private static final int MAX_PALETTE_COLORS = 256;
    private static final int MAX_LZW_CODES = 4096;
    private static final int WHITE = 0xFFFFFF;

    private GifCircuitExporter() {
    }

    /** Encodes one frame as a static GIF89a with the default delay. */
    public static byte[] encode(int width, int height, int[] argbPixels) {
        return encode(width, height, argbPixels, DEFAULT_DELAY_CENTIS, DEFAULT_LOOP_COUNT);
    }

    /** Encodes one frame as a static GIF89a. */
    public static byte[] encode(int width, int height, int[] argbPixels,
            int delayCentis, int loopCount) {
        if (argbPixels == null) {
            throw new IllegalArgumentException("argbPixels is null");
        }
        return encodeAnimated(width, height, List.of(argbPixels), delayCentis, loopCount);
    }

    /**
     * Encodes one or more equally sized ARGB frames as a GIF89a. One frame
     * produces a static image; multiple frames produce an animated GIF with
     * the Netscape 2.0 loop extension and a graphic control extension per
     * frame. {@code delayCentis} is the per-frame delay in 1/100 s.
     */
    public static byte[] encodeAnimated(int width, int height, int[][] frames,
            int delayCentis, int loopCount) {
        if (frames == null) {
            throw new IllegalArgumentException("frames is null");
        }
        final List<int[]> list = new ArrayList<>(frames.length);
        for (int[] frame : frames) {
            if (frame == null) {
                throw new IllegalArgumentException("frame is null");
            }
            list.add(frame);
        }
        return encodeAnimated(width, height, list, delayCentis, loopCount);
    }

    /** List-based variant of {@link #encodeAnimated(int, int, int[][], int, int)}. */
    public static byte[] encodeAnimated(int width, int height, List<int[]> frames,
            int delayCentis, int loopCount) {
        validateDimensions(width, height);
        if (frames == null || frames.isEmpty()) {
            throw new IllegalArgumentException("At least one frame is required");
        }
        if (frames.size() > MAX_FRAMES) {
            throw new IllegalArgumentException("Too many frames: " + frames.size());
        }
        final int pixelCount = width * height;
        for (int[] frame : frames) {
            if (frame == null) {
                throw new IllegalArgumentException("frame is null");
            }
            if (frame.length != pixelCount) {
                throw new IllegalArgumentException("Frame pixel count does not match dimensions");
            }
        }
        final int delay = clampUnsignedShort(delayCentis);
        final int loop = Math.max(0, Math.min(65535, loopCount));

        final int[][] rgbFrames = new int[frames.size()][];
        final Map<Integer, Integer> histogram = new HashMap<>();
        for (int f = 0; f < frames.size(); f++) {
            final int[] source = frames.get(f);
            final int[] rgb = new int[pixelCount];
            for (int i = 0; i < pixelCount; i++) {
                final int color = flattenArgb(source[i]);
                rgb[i] = color;
                histogram.merge(color, 1, Integer::sum);
            }
            rgbFrames[f] = rgb;
        }

        final Palette palette = buildPalette(histogram);
        final Map<Integer, Integer> indexByColor = new HashMap<>(histogram.size() * 2);
        for (Integer color : histogram.keySet()) {
            indexByColor.put(color, palette.nearestIndex(color));
        }

        final ByteArrayOutputStream out = new ByteArrayOutputStream(pixelCount / 2 + 1024);
        writeHeader(out);
        writeLogicalScreenDescriptor(out, width, height, palette);

        final boolean animated = frames.size() > 1;
        if (animated) {
            writeNetscapeLoopExtension(out, loop);
        }
        final int minCodeSize = Math.max(2, palette.bits);
        for (int f = 0; f < rgbFrames.length; f++) {
            if (animated) {
                writeGraphicControlExtension(out, delay);
            }
            writeImageDescriptor(out, width, height);
            final byte[] indices = new byte[pixelCount];
            final int[] rgb = rgbFrames[f];
            for (int i = 0; i < pixelCount; i++) {
                indices[i] = (byte) (int) indexByColor.get(rgb[i]);
            }
            writeLzwImageData(out, indices, minCodeSize);
        }
        out.write(0x3B);
        return out.toByteArray();
    }

    private static void validateDimensions(int width, int height) {
        if (width <= 0 || height <= 0) {
            throw new IllegalArgumentException("GIF dimensions must be positive");
        }
        if (width > MAX_DIMENSION || height > MAX_DIMENSION) {
            throw new IllegalArgumentException("GIF dimensions exceed 65535 pixels");
        }
        if ((long) width * height > MAX_PIXELS) {
            throw new IllegalArgumentException("GIF frame exceeds pixel limit");
        }
    }

    private static int clampUnsignedShort(int value) {
        return Math.max(0, Math.min(65535, value));
    }

    /** Composites an ARGB pixel over an opaque white background. */
    private static int flattenArgb(int argb) {
        final int alpha = (argb >>> 24) & 0xFF;
        if (alpha == 255) {
            return argb & 0xFFFFFF;
        }
        if (alpha == 0) {
            return WHITE;
        }
        final int r = blend((argb >> 16) & 0xFF, alpha);
        final int g = blend((argb >> 8) & 0xFF, alpha);
        final int b = blend(argb & 0xFF, alpha);
        return (r << 16) | (g << 8) | b;
    }

    private static int blend(int channel, int alpha) {
        return (channel * alpha + 255 * (255 - alpha) + 127) / 255;
    }

    private static void writeHeader(ByteArrayOutputStream out) {
        out.write('G');
        out.write('I');
        out.write('F');
        out.write('8');
        out.write('9');
        out.write('a');
    }

    private static void writeLogicalScreenDescriptor(ByteArrayOutputStream out,
            int width, int height, Palette palette) {
        writeU16(out, width);
        writeU16(out, height);
        out.write(0x80 | 0x70 | (palette.bits - 1));
        out.write(0x00);
        out.write(0x00);
        for (int i = 0; i < palette.tableSize; i++) {
            final int color = i < palette.colors.length ? palette.colors[i] : 0;
            out.write((color >> 16) & 0xFF);
            out.write((color >> 8) & 0xFF);
            out.write(color & 0xFF);
        }
    }

    private static void writeNetscapeLoopExtension(ByteArrayOutputStream out, int loopCount) {
        out.write(0x21);
        out.write(0xFF);
        out.write(0x0B);
        final byte[] id = {'N', 'E', 'T', 'S', 'C', 'A', 'P', 'E', '2', '.', '0'};
        out.write(id, 0, id.length);
        out.write(0x03);
        out.write(0x01);
        writeU16(out, loopCount);
        out.write(0x00);
    }

    private static void writeGraphicControlExtension(ByteArrayOutputStream out, int delay) {
        out.write(0x21);
        out.write(0xF9);
        out.write(0x04);
        out.write(0x04);
        writeU16(out, delay);
        out.write(0x00);
        out.write(0x00);
    }

    private static void writeImageDescriptor(ByteArrayOutputStream out, int width, int height) {
        out.write(0x2C);
        writeU16(out, 0);
        writeU16(out, 0);
        writeU16(out, width);
        writeU16(out, height);
        out.write(0x00);
    }

    private static void writeU16(ByteArrayOutputStream out, int value) {
        out.write(value & 0xFF);
        out.write((value >> 8) & 0xFF);
    }

    /** Encodes indexed pixels with GIF LZW and writes data sub-blocks plus terminator. */
    private static void writeLzwImageData(ByteArrayOutputStream out, byte[] indices,
            int minCodeSize) {
        out.write(minCodeSize);
        final int clearCode = 1 << minCodeSize;
        final int eoiCode = clearCode + 1;
        int nextCode = eoiCode + 1;
        int codeSize = minCodeSize + 1;
        final Map<Integer, Integer> dictionary = new HashMap<>();

        final BitPacker bits = new BitPacker();
        bits.write(clearCode, codeSize);
        int prefix = indices[0] & 0xFF;
        for (int i = 1; i < indices.length; i++) {
            final int k = indices[i] & 0xFF;
            final int key = (prefix << 8) | k;
            final Integer found = dictionary.get(key);
            if (found != null) {
                prefix = found;
                continue;
            }
            bits.write(prefix, codeSize);
            if (nextCode < MAX_LZW_CODES) {
                dictionary.put(key, nextCode++);
                if (nextCode > (1 << codeSize) && codeSize < 12) {
                    codeSize++;
                }
            } else {
                bits.write(clearCode, codeSize);
                dictionary.clear();
                nextCode = eoiCode + 1;
                codeSize = minCodeSize + 1;
            }
            prefix = k;
        }
        bits.write(prefix, codeSize);
        bits.write(eoiCode, codeSize);
        final byte[] packed = bits.finish();
        for (int offset = 0; offset < packed.length; offset += 255) {
            final int length = Math.min(255, packed.length - offset);
            out.write(length);
            out.write(packed, offset, length);
        }
        out.write(0x00);
    }

    private static final class BitPacker {
        private final ByteArrayOutputStream out = new ByteArrayOutputStream();
        private int buffer;
        private int bitCount;

        void write(int code, int size) {
            buffer |= (code & ((1 << size) - 1)) << bitCount;
            bitCount += size;
            while (bitCount >= 8) {
                out.write(buffer & 0xFF);
                buffer >>>= 8;
                bitCount -= 8;
            }
        }

        byte[] finish() {
            if (bitCount > 0) {
                out.write(buffer & 0xFF);
                buffer = 0;
                bitCount = 0;
            }
            return out.toByteArray();
        }
    }

    private static final class Palette {
        final int[] colors;
        final int tableSize;
        final int bits;

        Palette(int[] colors) {
            this.colors = colors;
            int size = 2;
            while (size < colors.length) {
                size <<= 1;
            }
            this.tableSize = Math.min(256, size);
            int b = 1;
            while ((1 << b) < this.tableSize) {
                b++;
            }
            this.bits = Math.max(1, b);
        }

        int nearestIndex(int rgb) {
            final int r = (rgb >> 16) & 0xFF;
            final int g = (rgb >> 8) & 0xFF;
            final int b = rgb & 0xFF;
            int best = 0;
            int bestDistance = Integer.MAX_VALUE;
            for (int i = 0; i < colors.length; i++) {
                final int c = colors[i];
                final int dr = r - ((c >> 16) & 0xFF);
                final int dg = g - ((c >> 8) & 0xFF);
                final int db = b - (c & 0xFF);
                final int distance = dr * dr + dg * dg + db * db;
                if (distance < bestDistance) {
                    bestDistance = distance;
                    best = i;
                }
            }
            return best;
        }
    }

    private static Palette buildPalette(Map<Integer, Integer> histogram) {
        final Integer[] unique = histogram.keySet().toArray(new Integer[0]);
        Arrays.sort(unique);
        if (unique.length <= MAX_PALETTE_COLORS) {
            final int[] colors = new int[unique.length];
            for (int i = 0; i < unique.length; i++) {
                colors[i] = unique[i];
            }
            return new Palette(colors);
        }

        final ColorEntry[] entries = new ColorEntry[unique.length];
        for (int i = 0; i < unique.length; i++) {
            entries[i] = new ColorEntry(unique[i], histogram.get(unique[i]));
        }
        final List<ColorBox> boxes = new ArrayList<>();
        boxes.add(new ColorBox(entries, 0, entries.length - 1));
        while (boxes.size() < MAX_PALETTE_COLORS) {
            ColorBox target = null;
            int bestScore = 0;
            int bestRange = 0;
            for (ColorBox box : boxes) {
                if (box.size() <= 1) {
                    continue;
                }
                final int range = box.maxRange();
                if (range > bestRange || (range == bestRange && range > 0
                        && box.size() > bestScore)) {
                    target = box;
                    bestRange = range;
                    bestScore = box.size();
                }
            }
            if (target == null || bestRange == 0) {
                break;
            }
            final int channel = target.dominantChannel();
            sortRange(entries, target.lo, target.hi, channel);
            final int split = target.weightedSplit(entries);
            boxes.remove(target);
            boxes.add(new ColorBox(entries, target.lo, split));
            boxes.add(new ColorBox(entries, split + 1, target.hi));
        }
        final int[] colors = new int[boxes.size()];
        for (int i = 0; i < boxes.size(); i++) {
            colors[i] = boxes.get(i).averageColor(entries);
        }
        return new Palette(colors);
    }

    private static void sortRange(ColorEntry[] entries, int lo, int hi, int channel) {
        Arrays.sort(entries, lo, hi + 1, (a, b) -> {
            final int av = a.channel(channel);
            final int bv = b.channel(channel);
            if (av != bv) {
                return Integer.compare(av, bv);
            }
            return Integer.compare(a.color, b.color);
        });
    }

    private static final class ColorEntry {
        final int color;
        final int count;

        ColorEntry(int color, int count) {
            this.color = color;
            this.count = count;
        }

        int channel(int channel) {
            switch (channel) {
                case 0:
                    return (color >> 16) & 0xFF;
                case 1:
                    return (color >> 8) & 0xFF;
                default:
                    return color & 0xFF;
            }
        }
    }

    private static final class ColorBox {
        final ColorEntry[] entries;
        final int lo;
        final int hi;

        ColorBox(ColorEntry[] entries, int lo, int hi) {
            this.entries = entries;
            this.lo = lo;
            this.hi = hi;
        }

        int size() {
            return hi - lo + 1;
        }

        int channelRange(int channel) {
            int min = 255;
            int max = 0;
            for (int i = lo; i <= hi; i++) {
                final int value = entries[i].channel(channel);
                if (value < min) {
                    min = value;
                }
                if (value > max) {
                    max = value;
                }
            }
            return max - min;
        }

        int maxRange() {
            return Math.max(channelRange(0), Math.max(channelRange(1), channelRange(2)));
        }

        int dominantChannel() {
            final int r = channelRange(0);
            final int g = channelRange(1);
            final int b = channelRange(2);
            if (r >= g && r >= b) {
                return 0;
            }
            if (g >= b) {
                return 1;
            }
            return 2;
        }

        int weightedSplit(ColorEntry[] sorted) {
            long total = 0;
            for (int i = lo; i <= hi; i++) {
                total += sorted[i].count;
            }
            final long half = total / 2;
            long cumulative = 0;
            int split = lo;
            for (int i = lo; i < hi; i++) {
                cumulative += sorted[i].count;
                split = i;
                if (cumulative >= half) {
                    break;
                }
            }
            if (split < lo) {
                split = lo;
            }
            if (split >= hi) {
                split = hi - 1;
            }
            return split;
        }

        int averageColor(ColorEntry[] sorted) {
            long total = 0;
            long r = 0;
            long g = 0;
            long b = 0;
            for (int i = lo; i <= hi; i++) {
                final ColorEntry entry = sorted[i];
                total += entry.count;
                r += (long) ((entry.color >> 16) & 0xFF) * entry.count;
                g += (long) ((entry.color >> 8) & 0xFF) * entry.count;
                b += (long) (entry.color & 0xFF) * entry.count;
            }
            if (total == 0) {
                return 0;
            }
            final int avgR = (int) ((r + total / 2) / total);
            final int avgG = (int) ((g + total / 2) / total);
            final int avgB = (int) ((b + total / 2) / total);
            return (Math.min(255, avgR) << 16) | (Math.min(255, avgG) << 8)
                    | Math.min(255, avgB);
        }
    }
}
