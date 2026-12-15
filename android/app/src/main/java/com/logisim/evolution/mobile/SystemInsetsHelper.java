package com.logisim.evolution.mobile;

import android.graphics.Insets;
import android.os.Build;
import android.view.DisplayCutout;
import android.view.View;
import android.view.WindowInsets;

/** Applies system bar and display cutout insets as padding on an activity root view. */
final class SystemInsetsHelper {

    private SystemInsetsHelper() {
    }

    static void apply(final View root) {
        if (root == null) {
            return;
        }
        final int baseLeft = root.getPaddingLeft();
        final int baseTop = root.getPaddingTop();
        final int baseRight = root.getPaddingRight();
        final int baseBottom = root.getPaddingBottom();
        root.setOnApplyWindowInsetsListener((view, insets) -> {
            final int left;
            final int top;
            final int right;
            final int bottom;
            if (Build.VERSION.SDK_INT >= 30) {
                final Insets bars = insets.getInsets(
                        WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                left = bars.left;
                top = bars.top;
                right = bars.right;
                bottom = bars.bottom;
            } else {
                left = insets.getSystemWindowInsetLeft();
                top = insets.getSystemWindowInsetTop();
                right = insets.getSystemWindowInsetRight();
                bottom = insets.getSystemWindowInsetBottom();
                if (Build.VERSION.SDK_INT >= 28) {
                    final DisplayCutout cutout = insets.getDisplayCutout();
                    if (cutout != null) {
                        return applyCutout(view, insets, baseLeft, baseTop, baseRight, baseBottom,
                                Math.max(left, cutout.getSafeInsetLeft()),
                                Math.max(top, cutout.getSafeInsetTop()),
                                Math.max(right, cutout.getSafeInsetRight()),
                                Math.max(bottom, cutout.getSafeInsetBottom()));
                    }
                }
            }
            view.setPadding(baseLeft + left, baseTop + top, baseRight + right, baseBottom + bottom);
            return insets;
        });
        root.requestApplyInsets();
    }

    private static WindowInsets applyCutout(View view, WindowInsets insets,
            int baseLeft, int baseTop, int baseRight, int baseBottom,
            int left, int top, int right, int bottom) {
        view.setPadding(baseLeft + left, baseTop + top, baseRight + right, baseBottom + bottom);
        return insets;
    }
}
