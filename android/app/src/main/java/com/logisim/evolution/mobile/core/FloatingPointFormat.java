package com.logisim.evolution.mobile.core;

/**
 * Binary codecs for the two narrow floating-point formats supported upstream.
 *
 * <p>The 8-bit format is the upstream {@code MiniFloat} 1-4-3 format (sign, 4-bit exponent with
 * bias 7, 3-bit significand) and the 16-bit format is IEEE 754 binary16 (sign, 5-bit exponent with
 * bias 15, 10-bit significand). Both encode with round-to-nearest-even, preserve signed zero,
 * support subnormals, produce signed infinities on overflow, and return {@code float} NaNs for NaN
 * payloads. The bit operations mirror the upstream implementations so results match the desktop
 * simulator's {@code Value.createKnown} / {@code Value.toDoubleValueFromAnyFloat} behavior.
 */
public final class FloatingPointFormat {

    private FloatingPointFormat() {
    }

    /**
     * Decodes an 8-bit 1-4-3 mini-float pattern to the exact {@code float} value.
     * Matches upstream {@code MiniFloat.miniFloat143ToFloat}.
     */
    public static float miniFloat143ToFloat(byte miniFloat) {
        int bin8arg = (int) miniFloat;
        int bin8SignBit = 0x80 & bin8arg;
        int bin8ExpBits = 0x78 & bin8arg;
        int bin8SignifBits = 0x07 & bin8arg;

        final int signifShift = 24 - 4;
        float sign = (bin8SignBit != 0) ? -1.0f : 1.0f;

        int bin8Exp = (bin8ExpBits >> 3) - 7;
        if (bin8Exp == -7) {
            return sign * (0x1p-9f * bin8SignifBits);
        } else if (bin8Exp == 8) {
            return (bin8SignifBits == 0)
                    ? sign * Float.POSITIVE_INFINITY
                    : Float.intBitsToFloat((bin8SignBit << 24)
                            | 0x7f80_0000
                            | (bin8SignifBits << signifShift));
        }

        int floatExpBits = (bin8Exp + 127) << 23;
        return Float.intBitsToFloat((bin8SignBit << 24)
                | floatExpBits
                | (bin8SignifBits << signifShift));
    }

    /**
     * Encodes a {@code float} to the 8-bit 1-4-3 mini-float format with round-to-nearest-even.
     * Matches upstream {@code MiniFloat.floatToMiniFloat143}.
     */
    public static byte floatToMiniFloat143(float f) {
        int doppel = Float.floatToRawIntBits(f);
        byte signBit = (byte) ((doppel & 0x8000_0000) >> 24);

        if (Float.isNaN(f)) {
            return (byte) (signBit
                    | 0x78
                    | ((doppel & 0x0070_0000) >> 20)
                    | ((doppel & 0x000f_ffff) != 0 ? 1 : 0));
        }

        float absF = Math.abs(f);

        if (absF >= (0x1.0p8f)) {
            return (byte) (signBit | 0x78);
        }

        if (absF <= 0x1.0p-9f * 0.5f) {
            return signBit;
        }

        int exp = Math.getExponent(f);
        int expdelta = 0;
        int msb = 0;
        if (exp < -6) {
            expdelta = -6 - exp;
            exp = -7;
            msb = 0x0080_0000;
        }
        int fSignifBits = (doppel & 0x007f_ffff) | msb;

        byte signifBits = (byte) (fSignifBits >> (20 + expdelta));

        int lsb = fSignifBits & (1 << (20 + expdelta));
        int round = fSignifBits & (1 << (19 + expdelta));
        int sticky = fSignifBits & ((1 << (19 + expdelta)) - 1);

        if (round != 0 && ((lsb | sticky) != 0)) {
            signifBits++;
        }

        return (byte) (signBit | (((exp + 7) << 3) + signifBits));
    }

    /**
     * Decodes a 16-bit binary16 pattern to the exact {@code float} value.
     * Matches {@code Float.float16ToFloat} / IEEE 754 binary16.
     */
    public static float float16ToFloat(short h) {
        int hExp = (h & 0x7c00) >> 10;
        int hSign = (h & 0x8000) >> 15;
        int hSig = h & 0x03ff;

        if (hExp == 0) {
            if (hSig == 0) {
                return Float.intBitsToFloat(hSign << 31);
            }
            int exp = 1;
            do {
                hSig <<= 1;
                exp--;
            } while ((hSig & 0x0400) == 0);
            hSig &= 0x03ff;
            hExp = exp + 112;
        } else if (hExp == 0x1f) {
            hExp = 0xff;
            if (hSig != 0) {
                hSig |= 0x0200;
            }
        } else {
            hExp += 112;
        }
        return Float.intBitsToFloat((hSign << 31) | (hExp << 23) | (hSig << 13));
    }

    /**
     * Encodes a {@code float} to binary16 with round-to-nearest-even.
     * Matches {@code Float.floatToFloat16}.
     */
    public static short floatToFloat16(float f) {
        int doppel = Float.floatToRawIntBits(f);
        short signBit = (short) ((doppel & 0x8000_0000) >> 16);

        if (Float.isNaN(f)) {
            return (short) (signBit
                    | 0x7c00
                    | 0x0200
                    | ((doppel & 0x007f_e000) >> 13));
        }

        float absF = Math.abs(f);

        if (absF >= (0x1.ffcp15f + 0x1p4f)) {
            return (short) (signBit | 0x7c00);
        }

        if (absF <= 0x1.0p-25f) {
            return signBit;
        }

        int exp = Math.getExponent(f);
        int expdelta = 0;
        int msb = 0;
        if (exp < -14) {
            expdelta = -14 - exp;
            exp = -15;
            msb = 0x0080_0000;
        }
        int fSignifBits = (doppel & 0x007f_ffff) | msb;
        short signifBits = (short) (fSignifBits >> (13 + expdelta));

        int lsb = fSignifBits & (1 << (13 + expdelta));
        int round = fSignifBits & (1 << (12 + expdelta));
        int sticky = fSignifBits & ((1 << (12 + expdelta)) - 1);

        if (round != 0 && ((lsb | sticky) != 0)) {
            signifBits++;
        }

        return (short) (signBit | (((exp + 15) << 10) + signifBits));
    }
}
