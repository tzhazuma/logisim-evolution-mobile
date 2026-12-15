package com.logisim.evolution.mobile;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;

/** Draws device-family glyphs, port stubs/labels and selection from {@link CircDeviceGeometry}. */
public final class CircDevicePainter {

    private CircDevicePainter() {
    }

    public static void draw(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, float locX, float locY, RectF bounds,
            boolean selected, boolean evolution, boolean lightTheme, int fillColor,
            int baseStrokeColor, int mutedColor, int accentColor, int bgColor,
            String labelText, String valueText, boolean showValue, boolean pinOutput) {
        final String family = geo.family;
        if ("pin".equals(family) || "probe".equals(family)) {
            drawPinOrProbe(canvas, paint, text, geo, locX, locY, bounds, selected, lightTheme,
                    fillColor, baseStrokeColor, mutedColor, accentColor, labelText, valueText,
                    showValue, pinOutput);
            return;
        }
        final int stroke = selected ? accentColor : baseStrokeColor;
        final float corner = evolution ? 6f : 2f;

        // Body shapes are authored in east-facing local coordinates and rotated to face.
        canvas.save();
        canvas.translate(locX, locY);
        canvas.rotate(rotationFor(geo.facing));
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fillColor);
        paint.setStrokeWidth(selected ? 3f : 2f);
        if (family.startsWith("gate:")) {
            drawGateBody(canvas, paint, text, geo, bgColor, baseStrokeColor, fillColor);
        } else if (family.startsWith("plexer:")) {
            drawPlexerBody(canvas, paint, text, geo, corner, fillColor);
        } else if ("arith".equals(family)) {
            drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX == 0 ? 0 : geo.bodyMaxX,
                    geo.bodyMinY, geo.bodyMaxY, corner, fillColor);
        } else if ("ff".equals(family) || "register".equals(family)
                || "counter".equals(family) || "shiftreg".equals(family)
                || "memory".equals(family)) {
            drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX == 0 ? 0 : geo.bodyMaxX,
                    geo.bodyMinY, geo.bodyMaxY, corner, fillColor);
            drawMemoryGlyph(canvas, paint, text, geo, mutedColor);
        } else if ("splitter".equals(family)) {
            drawSplitterBody(canvas, paint, geo, fillColor);
        } else if ("power".equals(family)) {
            drawPowerBody(canvas, paint, locX, locY, geo, baseStrokeColor, fillColor);
        } else if ("ground".equals(family)) {
            drawGroundBody(canvas, paint, locX, locY, geo, baseStrokeColor);
        } else if ("constant".equals(family)) {
            drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
                    corner, fillColor);
        } else if ("tunnel".equals(family)) {
            drawTunnelBody(canvas, paint, text, geo, fillColor, baseStrokeColor);
        } else if ("clock".equals(family)) {
            drawClockBody(canvas, paint, geo, corner, fillColor);
        } else if ("led".equals(family) || "sevenseg".equals(family)
                || "hexdigit".equals(family) || "switch".equals(family)
                || "io".equals(family) || "buzzer".equals(family)
                || "slider".equals(family)) {
            drawIoBody(canvas, paint, text, geo, corner, fillColor, baseStrokeColor, bgColor,
                    valueText);
        } else if ("ttl".equals(family)) {
            drawTtlBody(canvas, paint, text, geo, corner, fillColor, baseStrokeColor,
                    mutedColor);
        } else if ("fp".equals(family)) {
            drawFpBody(canvas, paint, text, geo, corner, fillColor, baseStrokeColor,
                    mutedColor);
        } else if ("soc".equals(family) || "hdl".equals(family) || "tcl".equals(family)
                || "advio".equals(family) || "bfh".equals(family)) {
            drawBlockBody(canvas, paint, text, geo, family, corner, fillColor,
                    baseStrokeColor, mutedColor);
        } else if ("transistor".equals(family)) {
            drawTransistorBody(canvas, paint, geo, baseStrokeColor);
        } else {
            drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
                    corner, fillColor);
        }
        canvas.restore();
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(selected ? 3f : 2f);
        paint.setColor(stroke);

        // Port stubs connect wires to the drawn body; labels and clock markers follow ports.
        final double[] bodyCenter = CircDeviceGeometry.rotate(
                (geo.bodyMinX + geo.bodyMaxX) / 2.0,
                (geo.bodyMinY + geo.bodyMaxY) / 2.0, geo.facing);
        final boolean extended = isExtendedFamily(family);
        final float targetX = extended ? locX + (float) bodyCenter[0] : locX;
        final float targetY = extended ? locY + (float) bodyCenter[1] : locY;
        for (final CircDeviceGeometry.Port port : geo.ports) {
            final float px = locX + (float) port.dx;
            final float py = locY + (float) port.dy;
            final float vx = targetX - px;
            final float vy = targetY - py;
            final float len = (float) Math.hypot(vx, vy);
            if (len > 2f) {
                final float stub = Math.min(10f, len * 0.45f);
                paint.setStrokeWidth(2f);
                paint.setColor(port.output ? accentColor : baseStrokeColor);
                canvas.drawLine(px, py, px + vx / len * stub, py + vy / len * stub, paint);
            }
            if (port.clock && len > 6f) {
                drawClockTriangle(canvas, paint, px + vx / len * 8f, py + vy / len * 8f,
                        vx / len, vy / len, baseStrokeColor);
            }
            if (shouldLabelPort(family, port) && !port.label.isEmpty()) {
                text.setTextAlign(Paint.Align.CENTER);
                text.setTextSize(8.5f);
                text.setColor(mutedColor);
                final float lx = px + (targetX - px) * 0.22f;
                final float ly = py + (targetY - py) * 0.22f - 2f;
                canvas.drawText(port.label, lx, ly, text);
            }
        }

        // Main labels: values centered, component labels below for gates/arithmetic/memory.
        final double[] center = CircDeviceGeometry.rotate(
                (geo.bodyMinX + geo.bodyMaxX) / 2.0, (geo.bodyMinY + geo.bodyMaxY) / 2.0,
                geo.facing);
        final float cx = locX + (float) center[0];
        final float cy = locY + (float) center[1];
        text.setTextAlign(Paint.Align.CENTER);
        if ("arith".equals(family) && !geo.valueText.isEmpty()) {
            text.setTextSize(16f);
            text.setColor(baseStrokeColor);
            canvas.drawText(geo.valueText, cx, cy - 2f, text);
        } else if (geo.valueText.startsWith("??") || isGlyphFamily(family)) {
            text.setTextSize(isBlockFamily(family) ? 10f : 9f);
            text.setColor(isBlockFamily(family) ? baseStrokeColor : mutedColor);
            canvas.drawText(geo.valueText, cx, cy + 3f, text);
        }
        if ("splitter".equals(family)) {
            drawSplitterLabels(canvas, text, geo, locX, locY, mutedColor);
        }
        final String main = valueText != null && !valueText.isEmpty() && showValue
                ? valueText : "";
        if (!main.isEmpty() && !"gate:not".equals(family) && !"pin".equals(family)
                && !"probe".equals(family) && !extended) {
            text.setTextSize(family.startsWith("gate:") ? 12f : 10f);
            text.setColor(baseStrokeColor);
            final float ty = "arith".equals(family) ? cy + 12f : cy + 4f;
            canvas.drawText(main, cx, ty, text);
        }
        if (labelText != null && !labelText.isEmpty() && !"pin".equals(family)
                && !"probe".equals(family)) {
            text.setTextSize(10f);
            text.setColor(mutedColor);
            canvas.drawText(labelText, locX, bounds.bottom + 12f, text);
        }
        if ("power".equals(family)) {
            text.setTextAlign(Paint.Align.CENTER);
            text.setTextSize(9f);
            text.setColor(mutedColor);
            canvas.drawText("1", locX, bounds.bottom + 10f, text);
        } else if ("ground".equals(family)) {
            text.setTextAlign(Paint.Align.CENTER);
            text.setTextSize(9f);
            text.setColor(mutedColor);
            canvas.drawText("0", locX, bounds.bottom + 10f, text);
        }
        if (selected) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2f);
            paint.setColor(accentColor);
            canvas.drawRoundRect(bounds, 4f, 4f, paint);
        }
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(accentColor);
        canvas.drawCircle(locX, locY, 2.5f, paint);
    }

    private static boolean isGlyphFamily(String family) {
        return "ff".equals(family) || "register".equals(family) || "counter".equals(family)
                || "shiftreg".equals(family) || "memory".equals(family)
                || "plexer:ext".equals(family) || "box".equals(family)
                || isBlockFamily(family);
    }

    private static boolean isBlockFamily(String family) {
        return "soc".equals(family) || "hdl".equals(family) || "tcl".equals(family)
                || "advio".equals(family) || "bfh".equals(family);
    }

    private static boolean isExtendedFamily(String family) {
        return "ttl".equals(family) || "fp".equals(family) || isBlockFamily(family);
    }

    private static boolean shouldLabelPort(String family, CircDeviceGeometry.Port port) {
        if (port.label.isEmpty() || "gate".equals(family) || family.startsWith("gate:")
                || "splitter".equals(family) || "pin".equals(family) || "probe".equals(family)
                || "power".equals(family) || "ground".equals(family)
                || "constant".equals(family) || "tunnel".equals(family)) {
            return false;
        }
        // Avoid clutter for generic input/output numbering at high counts.
        final String l = port.label;
        if ("ttl".equals(family)) {
            return l.length() <= 6;
        }
        if (isExtendedFamily(family)) {
            return l.length() <= 12;
        }
        return l.length() <= 5;
    }

    private static float rotationFor(String facing) {
        return switch (facing) {
            case "west" -> 180f;
            case "north" -> -90f;
            case "south" -> 90f;
            default -> 0f;
        };
    }

    private static void drawTtlBody(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, float corner, int fillColor, int strokeColor,
            int mutedColor) {
        drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
                corner, fillColor);
        // DIP notch on the left edge and inner outline, like the upstream TTL package.
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(mutedColor);
        final float cyRow = (float) ((geo.bodyMinY + geo.bodyMaxY) / 2.0);
        canvas.drawCircle((float) geo.bodyMinX, cyRow, 5f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(strokeColor);
        paint.setStrokeWidth(1f);
        final RectF inner = new RectF((float) geo.bodyMinX + 7f,
                (float) geo.bodyMinY + 6f, (float) geo.bodyMaxX - 6f,
                (float) geo.bodyMaxY - 6f);
        canvas.drawRoundRect(inner, 3f, 3f, paint);
        if (!geo.valueText.isEmpty()) {
            text.setTextAlign(Paint.Align.CENTER);
            text.setTextSize(13f);
            text.setColor(strokeColor);
            text.setFakeBoldText(true);
            canvas.drawText(geo.valueText,
                    (float) ((geo.bodyMinX + geo.bodyMaxX) / 2.0), cyRow - 2f, text);
            text.setFakeBoldText(false);
        }
    }

    private static void drawFpBody(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, float corner, int fillColor, int strokeColor,
            int mutedColor) {
        drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
                corner, fillColor);
        final float cx = (float) ((geo.bodyMinX + geo.bodyMaxX) / 2.0);
        final float cy = (float) ((geo.bodyMinY + geo.bodyMaxY) / 2.0);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(mutedColor);
        canvas.drawLine((float) geo.bodyMinX + 4f, (float) geo.bodyMinY + 14f,
                (float) geo.bodyMaxX - 4f, (float) geo.bodyMinY + 14f, paint);
        if (!geo.valueText.isEmpty()) {
            text.setTextAlign(Paint.Align.CENTER);
            text.setTextSize(geo.valueText.length() > 5 ? 9f : 15f);
            text.setColor(strokeColor);
            text.setFakeBoldText(true);
            canvas.drawText(geo.valueText, cx, cy + 2f, text);
            text.setFakeBoldText(false);
        }
    }

    private static void drawBlockBody(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, String family, float corner, int fillColor,
            int strokeColor, int mutedColor) {
        drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX, geo.bodyMinY, geo.bodyMaxY,
                corner, fillColor);
        final float x0 = (float) geo.bodyMinX;
        final float x1 = (float) geo.bodyMaxX;
        final float y0 = (float) geo.bodyMinY;
        final float y1 = (float) geo.bodyMaxY;
        final float w = x1 - x0;
        final float h = y1 - y0;
        final String glyph = geo.valueText;
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1f);
        paint.setColor(mutedColor);
        if ("hdl".equals(family) || "tcl".equals(family)) {
            // Document/terminal header bars.
            canvas.drawLine(x0 + 4f, y0 + 12f, x1 - 4f, y0 + 12f, paint);
            if ("tcl".equals(family)) {
                for (int i = 0; i < 3 && y0 + 22f + i * 8f < y1 - 4f; i++) {
                    canvas.drawLine(x0 + 8f, y0 + 22f + i * 8f,
                            x0 + Math.min(w - 12f, 30f + i * 10f), y0 + 22f + i * 8f, paint);
                }
            } else {
                for (int i = 0; i < 3 && y0 + 22f + i * 8f < y1 - 4f; i++) {
                    canvas.drawLine(x0 + 8f, y0 + 22f + i * 8f, x1 - 12f - i * 8f,
                            y0 + 22f + i * 8f, paint);
                }
            }
        } else if ("pla".equalsIgnoreCase(glyph) || "PLA".equals(glyph)) {
            // Programmable logic array grid.
            for (int i = 1; i < 4; i++) {
                final float gx = x0 + w * i / 4f;
                canvas.drawLine(gx, y0 + 6f, gx, y1 - 6f, paint);
                final float gy = y0 + h * i / 4f;
                canvas.drawLine(x0 + 6f, gy, x1 - 6f, gy, paint);
            }
        } else if ("SCOPE".equals(glyph)) {
            // Oscilloscope waveform.
            final float mid = (y0 + y1) / 2f;
            final Path wave = new Path();
            wave.moveTo(x0 + 6f, mid);
            wave.lineTo(x0 + w * 0.22f, mid);
            wave.lineTo(x0 + w * 0.30f, y0 + 8f);
            wave.lineTo(x0 + w * 0.42f, y1 - 8f);
            wave.lineTo(x0 + w * 0.52f, mid);
            wave.lineTo(x0 + w * 0.66f, y0 + 10f);
            wave.lineTo(x0 + w * 0.78f, y1 - 10f);
            wave.lineTo(x0 + w * 0.86f, mid);
            wave.lineTo(x1 - 6f, mid);
            canvas.drawPath(wave, paint);
        } else if ("NE555".equals(glyph)) {
            // 8-pin DIP notch.
            paint.setStyle(Paint.Style.FILL);
            canvas.drawCircle(x0, (y0 + y1) / 2f, 4f, paint);
            paint.setStyle(Paint.Style.STROKE);
        } else if ("BCD>7SEG".equals(glyph)) {
            // Seven-segment outline.
            final float sx = x0 + w / 2f;
            final float sy = y0 + h / 2f;
            final float sw = Math.min(w * 0.35f, 16f);
            final float sh = Math.min(h * 0.35f, 20f);
            canvas.drawRect(sx - sw, sy - sh, sx + sw, sy + sh, paint);
        } else if ("BIN>BCD".equals(glyph) || "LED MATRIX".equals(glyph)
                || "KEYPAD".equals(glyph)) {
            // Small grid motif.
            for (int r = 0; r < 3; r++) {
                for (int c = 0; c < 3; c++) {
                    final float px = x0 + w * (c + 1) / 4f;
                    final float py = y0 + h * (r + 1) / 4f;
                    canvas.drawCircle(px, py, 2f, paint);
                }
            }
        }
        // Title strip drawn by main label pass; keep header separator for SoC.
        if ("soc".equals(family)) {
            canvas.drawLine(x0 + 4f, y0 + 14f, x1 - 4f, y0 + 14f, paint);
        }
    }

    private static void drawBox(Canvas canvas, Paint paint, double x0, double x1, double y0,
            double y1, float corner, int fillColor) {
        final RectF r = new RectF((float) x0, (float) y0, (float) x1, (float) y1);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fillColor);
        canvas.drawRoundRect(r, corner, corner, paint);
        paint.setStyle(Paint.Style.STROKE);
        canvas.drawRoundRect(r, corner, corner, paint);
    }

    private static void drawPinOrProbe(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, float locX, float locY, RectF bounds,
            boolean selected, boolean lightTheme, int fillColor, int strokeColor, int mutedColor,
            int accentColor, String labelText, String valueText, boolean showValue,
            boolean pinOutput) {
        final String family = geo.family;
        final int stroke = selected ? accentColor
                : ("pin".equals(family) ? (pinOutput ? strokeColor : accentColor) : strokeColor);
        paint.setStyle(Paint.Style.FILL);
        if ("probe".equals(family)) {
            paint.setColor(fillColor);
            canvas.drawCircle(locX + 26f, locY, 16f, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2f);
            paint.setColor(stroke);
            canvas.drawCircle(locX + 26f, locY, 16f, paint);
            text.setTextAlign(Paint.Align.CENTER);
            text.setTextSize(12f);
            text.setColor(stroke);
            final String val = valueText == null || valueText.isEmpty() ? "X" : valueText;
            canvas.drawText(val, locX + 26f, locY + 4f, text);
            if (labelText != null && !labelText.isEmpty()) {
                text.setTextSize(11f);
                text.setColor(mutedColor);
                canvas.drawText(labelText, locX + 26f, locY + 29f, text);
            }
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(stroke);
            canvas.drawCircle(locX, locY, 3f, paint);
            if (selected) {
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(2f);
                paint.setColor(accentColor);
                canvas.drawRoundRect(bounds, 4f, 4f, paint);
            }
            return;
        }
        final RectF box = new RectF((float) (locX + geo.bodyMinX), (float) (locY + geo.bodyMinY),
                (float) (locX + geo.bodyMaxX), (float) (locY + geo.bodyMaxY));
        final boolean evolutionCorner = false;
        paint.setColor(fillColor);
        canvas.drawRoundRect(box, evolutionCorner ? 7f : 3f, evolutionCorner ? 7f : 3f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(selected ? 3f : 2f);
        paint.setColor(stroke);
        canvas.drawRoundRect(box, 3f, 3f, paint);
        text.setTextAlign(Paint.Align.CENTER);
        if (showValue && valueText != null && !valueText.isEmpty()) {
            text.setTextSize(15f);
            text.setColor(stroke);
            canvas.drawText(valueText, box.centerX(), box.centerY() + 1f, text);
        }
        if (labelText != null && !labelText.isEmpty()) {
            text.setTextSize(11f);
            text.setColor(mutedColor);
            canvas.drawText(labelText, box.centerX(), box.bottom + 12f, text);
        }
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(stroke);
        canvas.drawCircle(locX, locY, 3.5f, paint);
        if (selected) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2f);
            paint.setColor(accentColor);
            canvas.drawRoundRect(bounds, 4f, 4f, paint);
        }
    }

    private static void drawGateBody(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, int bgColor, int strokeColor, int fillColor) {
        final String family = geo.family;
        final float left = (float) geo.bodyMinX;
        final float halfH = (float) Math.max(Math.abs(geo.bodyMinY), Math.abs(geo.bodyMaxY));
        float right = 0f;
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fillColor);
        final Path path = new Path();
        if ("gate:not".equals(family) || "gate:buffer".equals(family)
                || "gate:inverter".equals(family)) {
            final float tip = "gate:not".equals(family) || "gate:inverter".equals(family)
                    ? -5f : 0f;
            right = tip;
            path.moveTo(left, -Math.min(18f, halfH));
            path.lineTo(left, Math.min(18f, halfH));
            path.lineTo(tip, 0f);
            path.close();
        } else if (family.equals("gate:and")) {
            final float r = Math.min(halfH, -left * 0.55f);
            right = geo.negateOutput ? -5f : 0f;
            final float arcCenter = right - r;
            path.moveTo(left, -halfH);
            path.lineTo(arcCenter, -halfH);
            path.arcTo(new RectF(arcCenter - r, -r, arcCenter + r, r), -90f, 180f, false);
            path.lineTo(left, halfH);
            path.close();
        } else if (family.equals("gate:or") || family.equals("gate:xor")) {
            final float xEnd = geo.negateOutput ? -5f : 0f;
            right = xEnd;
            final float bodyLeft = "gate:xor".equals(family) ? left + 6f : left;
            path.moveTo(bodyLeft, -halfH);
            path.quadTo(bodyLeft + (-left) * 0.35f, -halfH * 0.85f, bodyLeft + (-left) * 0.45f,
                    -halfH * 0.35f);
            path.quadTo(xEnd - (-left) * 0.35f, -halfH * 0.2f, xEnd, 0f);
            path.quadTo(xEnd - (-left) * 0.35f, halfH * 0.2f, bodyLeft + (-left) * 0.45f,
                    halfH * 0.35f);
            path.quadTo(bodyLeft + (-left) * 0.35f, halfH * 0.85f, bodyLeft, halfH);
            path.quadTo(bodyLeft + (-left) * 0.18f, 0f, bodyLeft, -halfH);
            path.close();
        } else {
            path.addRect(left, -halfH, 0f, halfH, Path.Direction.CW);
        }
        canvas.drawPath(path, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2f);
        canvas.drawPath(path, paint);
        if ("gate:xor".equals(family)) {
            final Path extra = new Path();
            extra.moveTo(left, -halfH);
            extra.quadTo(left + (-left) * 0.2f, 0f, left, halfH);
            canvas.drawPath(extra, paint);
        }
        if (geo.negateOutput) {
            final float bx = right + 4.5f;
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(bgColor);
            canvas.drawCircle(bx, 0f, 4.5f, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setColor(strokeColor);
            canvas.drawCircle(bx, 0f, 4.5f, paint);
        }
        if ("gate:controlledbuffer".equals(family) || "gate:inverter".equals(family)) {
            // Control stub is drawn by the port pass; add a small control triangle hint.
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(fillColor);
        }
    }

    private static void drawPlexerBody(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, float corner, int fillColor) {
        final String family = geo.family;
        final float x0 = (float) geo.bodyMinX;
        final float x1 = geo.bodyMaxX == 0 ? 0f : (float) geo.bodyMaxX;
        final float top = (float) geo.bodyMinY;
        final float bottom = (float) geo.bodyMaxY;
        final float midY = (top + bottom) / 2f;
        final Path path = new Path();
        if ("plexer:decoder".equals(family)) {
            path.addRoundRect(new RectF(x0, top, x1, bottom), corner, corner, Path.Direction.CW);
        } else {
            final float inset = ("plexer:demux".equals(family) ? -0.2f : 0.2f) * (bottom - top);
            final float leftTop = "plexer:demux".equals(family) ? top - inset : top;
            final float leftBottom = "plexer:demux".equals(family) ? bottom + inset : bottom;
            final float rightTop = "plexer:demux".equals(family) ? top + inset * 0.5f
                    : top + inset;
            final float rightBottom = "plexer:demux".equals(family) ? bottom - inset * 0.5f
                    : bottom - inset;
            path.moveTo(x0, leftTop);
            path.lineTo(x1, rightTop);
            path.lineTo(x1, rightBottom);
            path.lineTo(x0, leftBottom);
            path.close();
        }
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fillColor);
        canvas.drawPath(path, paint);
        paint.setStyle(Paint.Style.STROKE);
        canvas.drawPath(path, paint);
        if (!geo.valueText.isEmpty()) {
            text.setTextAlign(Paint.Align.CENTER);
            text.setTextSize(10f);
            text.setColor(paint.getColor());
            canvas.drawText(geo.valueText, (x0 + x1) / 2f, midY + 4f, text);
        }
    }

    private static void drawMemoryGlyph(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, int mutedColor) {
        final String f = geo.family;
        String glyph;
        if ("ff".equals(f)) {
            final String n = geo.valueText;
            if (n.contains("J-K")) {
                glyph = "JK";
            } else if (n.contains("S-R")) {
                glyph = "SR";
            } else if (n.contains("T Flip")) {
                glyph = "T";
            } else {
                glyph = "D";
            }
        } else if ("register".equals(f)) {
            glyph = "REG";
        } else if ("counter".equals(f)) {
            glyph = "CTR";
        } else if ("shiftreg".equals(f)) {
            glyph = "SHIFT";
        } else if (geo.valueText.contains("ROM")) {
            glyph = "ROM";
        } else if (geo.valueText.contains("Dual")) {
            glyph = "DP-RAM";
        } else {
            glyph = "RAM";
        }
        text.setTextAlign(Paint.Align.CENTER);
        text.setTextSize(11f);
        text.setColor(mutedColor);
        canvas.drawText(glyph, 0f, (float) geo.bodyMinY + 16f, text);
        // Clock wedge on the left edge for synchronous parts.
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(mutedColor);
        canvas.drawText(">", (float) geo.bodyMinX + 7f,
                ("ff".equals(f) || "register".equals(f)) ? 4f : 4f, text);
    }

    private static void drawSplitterBody(Canvas canvas, Paint paint,
            CircDeviceGeometry.Geometry geo, int fillColor) {
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fillColor);
        final float r = 4f;
        canvas.drawCircle(0f, 0f, r + 1f, paint);
        paint.setStyle(Paint.Style.STROKE);
        for (final CircDeviceGeometry.Port p : geo.ports) {
            if (Math.hypot(p.dx, p.dy) > 1) {
                canvas.drawLine(0f, 0f, (float) p.dx, (float) p.dy, paint);
            }
        }
    }

    private static void drawSplitterLabels(Canvas canvas, Paint text,
            CircDeviceGeometry.Geometry geo, float locX, float locY, int mutedColor) {
        text.setTextAlign(Paint.Align.CENTER);
        text.setTextSize(8.5f);
        text.setColor(mutedColor);
        for (final CircDeviceGeometry.Port p : geo.ports) {
            if (p.label.startsWith("e") && p.label.length() > 1) {
                canvas.drawText(p.label.substring(1), locX + (float) p.dx + 4f,
                        locY + (float) p.dy - 3f, text);
            }
        }
    }

    private static void drawPowerBody(Canvas canvas, Paint paint, float locX, float locY,
            CircDeviceGeometry.Geometry geo, int strokeColor, int fillColor) {
        final Path p = new Path();
        p.moveTo(0f, -12f);
        p.lineTo(8f, 4f);
        p.lineTo(-8f, 4f);
        p.close();
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fillColor);
        canvas.drawPath(p, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(strokeColor);
        canvas.drawPath(p, paint);
    }

    private static void drawGroundBody(Canvas canvas, Paint paint, float locX, float locY,
            CircDeviceGeometry.Geometry geo, int strokeColor) {
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2f);
        paint.setColor(strokeColor);
        canvas.drawLine(0f, 0f, 0f, 8f, paint);
        canvas.drawLine(-11f, 8f, 11f, 8f, paint);
        canvas.drawLine(-7f, 12f, 7f, 12f, paint);
        canvas.drawLine(-3f, 16f, 3f, 16f, paint);
    }

    private static void drawTunnelBody(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, int fillColor, int strokeColor) {
        final float w = Math.max(16f, geo.shapeText.length() * 7f + 10f);
        final RectF r = new RectF(-w / 2f, -10f, w / 2f, 10f);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fillColor);
        canvas.drawRoundRect(r, 10f, 10f, paint);
        paint.setStyle(Paint.Style.STROKE);
        canvas.drawRoundRect(r, 10f, 10f, paint);
        text.setTextAlign(Paint.Align.CENTER);
        text.setTextSize(10f);
        text.setColor(strokeColor);
        canvas.drawText(geo.shapeText, 0f, 4f, text);
    }

    private static void drawClockBody(Canvas canvas, Paint paint,
            CircDeviceGeometry.Geometry geo, float corner, int fillColor) {
        drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX == 0 ? 0 : geo.bodyMaxX,
                geo.bodyMinY, geo.bodyMaxY, corner, fillColor);
        final float y = (float) (geo.bodyMinY + geo.bodyMaxY) / 2f;
        final float x0 = (float) geo.bodyMinX + 6f;
        final float x1 = (float) geo.bodyMaxX - 6f;
        final float mid = (x0 + x1) / 2f;
        paint.setStyle(Paint.Style.STROKE);
        canvas.drawLine(x0, y + 5f, mid - 3f, y + 5f, paint);
        canvas.drawLine(mid - 3f, y + 5f, mid - 3f, y - 5f, paint);
        canvas.drawLine(mid - 3f, y - 5f, mid + 3f, y - 5f, paint);
        canvas.drawLine(mid + 3f, y - 5f, mid + 3f, y + 5f, paint);
        canvas.drawLine(mid + 3f, y + 5f, x1, y + 5f, paint);
    }

    private static void drawIoBody(Canvas canvas, Paint paint, Paint text,
            CircDeviceGeometry.Geometry geo, float corner, int fillColor, int strokeColor,
            int bgColor, String valueText) {
        final String f = geo.family;
        if ("led".equals(f)) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(fillColor);
            canvas.drawCircle(0f, 0f, 12f, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setColor(strokeColor);
            canvas.drawCircle(0f, 0f, 12f, paint);
            // Diode triangle + bar.
            final Path p = new Path();
            p.moveTo(-5f, -6f);
            p.lineTo(5f, 0f);
            p.lineTo(-5f, 6f);
            p.close();
            canvas.drawPath(p, paint);
            canvas.drawLine(5f, -6f, 5f, 6f, paint);
            return;
        }
        if ("sevenseg".equals(f) || "hexdigit".equals(f)) {
            final float w = "hexdigit".equals(f) ? 30f : 24f;
            final float h = 44f;
            final RectF r = new RectF(-w, -h, w, h);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(fillColor);
            canvas.drawRoundRect(r, 4f, 4f, paint);
            paint.setStyle(Paint.Style.STROKE);
            canvas.drawRoundRect(r, 4f, 4f, paint);
            if ("sevenseg".equals(f)) {
                final Path seg = new Path();
                seg.moveTo(-w * 0.55f, -h * 0.72f);
                seg.lineTo(w * 0.55f, -h * 0.72f);
                seg.lineTo(w * 0.8f, 0f);
                seg.lineTo(w * 0.55f, h * 0.72f);
                seg.lineTo(-w * 0.55f, h * 0.72f);
                seg.lineTo(-w * 0.8f, 0f);
                seg.close();
                canvas.drawPath(seg, paint);
            } else {
                text.setTextAlign(Paint.Align.CENTER);
                text.setTextSize(22f);
                text.setColor(strokeColor);
                canvas.drawText(valueText == null || valueText.isEmpty() ? "8" : valueText,
                        0f, 8f, text);
            }
            return;
        }
        drawBox(canvas, paint, geo.bodyMinX, geo.bodyMaxX == 0 ? 0 : geo.bodyMaxX,
                geo.bodyMinY, geo.bodyMaxY, corner, fillColor);
        if ("switch".equals(f)) {
            paint.setStyle(Paint.Style.STROKE);
            canvas.drawLine((float) geo.bodyMinX + 8f, 6f,
                    (float) geo.bodyMaxX - 8f, -6f, paint);
            paint.setStyle(Paint.Style.FILL);
            canvas.drawCircle((float) geo.bodyMaxX - 8f, -6f, 3f, paint);
        } else if ("buzzer".equals(f)) {
            paint.setStyle(Paint.Style.STROKE);
            canvas.drawArc(new RectF(-9f, -9f, 9f, 9f), -70f, 140f, false, paint);
            canvas.drawLine(9f, -7f, 14f, -11f, paint);
            canvas.drawLine(11f, 0f, 17f, 0f, paint);
            canvas.drawLine(9f, 7f, 14f, 11f, paint);
        } else if ("slider".equals(f)) {
            final float cy = 0f;
            canvas.drawLine((float) geo.bodyMinX + 6f, cy,
                    (float) geo.bodyMaxX - 6f, cy, paint);
            paint.setStyle(Paint.Style.FILL);
            canvas.drawCircle(0f, cy, 5f, paint);
        } else {
            text.setTextAlign(Paint.Align.CENTER);
            text.setTextSize(9f);
            text.setColor(strokeColor);
            canvas.drawText(geo.valueText, 0f, 3f, text);
        }
    }

    private static void drawTransistorBody(Canvas canvas, Paint paint,
            CircDeviceGeometry.Geometry geo, int strokeColor) {
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2f);
        canvas.drawCircle(0f, 0f, 12f, paint);
        canvas.drawLine(-8f, 0f, 8f, 0f, paint);
    }

    private static void drawClockTriangle(Canvas canvas, Paint paint, float x, float y,
            float ux, float uy, int color) {
        final float px = -uy;
        final float py = ux;
        final Path p = new Path();
        p.moveTo(x + ux * 5f, y + uy * 5f);
        p.lineTo(x - ux * 3f + px * 4f, y - uy * 3f + py * 4f);
        p.lineTo(x - ux * 3f - px * 4f, y - uy * 3f - py * 4f);
        p.close();
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1.5f);
        paint.setColor(color);
        canvas.drawPath(p, paint);
    }
}
