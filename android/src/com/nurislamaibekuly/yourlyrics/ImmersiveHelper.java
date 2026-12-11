package com.nurislamaibekuly.yourlyrics;

import android.app.Activity;
import android.app.UiModeManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.content.res.Resources;
import android.os.Build;
import android.view.Display;
import android.view.RoundedCorner;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;

public final class ImmersiveHelper {
    private ImmersiveHelper() {}

    public static boolean isAndroidTv(Context context) {
        if (context == null) return false;
        try {
            UiModeManager uiModeManager =
                (UiModeManager) context.getSystemService(Context.UI_MODE_SERVICE);
            if (uiModeManager != null
                && uiModeManager.getCurrentModeType() == Configuration.UI_MODE_TYPE_TELEVISION) {
                return true;
            }
            PackageManager pm = context.getPackageManager();
            if (pm != null
                && (pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                    || pm.hasSystemFeature(PackageManager.FEATURE_TELEVISION))) {
                return true;
            }
        } catch (Throwable ignored) {}
        return false;
    }

    public static float getDisplayCornerRadiusDp(Context context) {
        if (context == null) return 0.0f;
        try {
            Resources res = context.getResources();
            if (res == null) return 0.0f;
            float density = res.getDisplayMetrics().density;
            if (density <= 0.0f) density = 1.0f;

            int radiusPx = 0;

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (context instanceof Activity) {
                    Window window = ((Activity) context).getWindow();
                    if (window != null) {
                        View decor = window.getDecorView();
                        WindowInsets insets = decor != null ? decor.getRootWindowInsets() : null;
                        if (insets != null) {
                            RoundedCorner tl = insets.getRoundedCorner(RoundedCorner.POSITION_TOP_LEFT);
                            RoundedCorner tr = insets.getRoundedCorner(RoundedCorner.POSITION_TOP_RIGHT);
                            if (tl != null) radiusPx = Math.max(radiusPx, tl.getRadius());
                            if (tr != null) radiusPx = Math.max(radiusPx, tr.getRadius());
                        }
                    }
                }
                if (radiusPx <= 0) {
                    Display display = null;
                    try {
                        display = context.getDisplay();
                    } catch (Throwable ignored) {}
                    if (display == null) {
                        WindowManager wm = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
                        if (wm != null) display = wm.getDefaultDisplay();
                    }
                    if (display != null) {
                        RoundedCorner tl = display.getRoundedCorner(RoundedCorner.POSITION_TOP_LEFT);
                        RoundedCorner tr = display.getRoundedCorner(RoundedCorner.POSITION_TOP_RIGHT);
                        if (tl != null) radiusPx = Math.max(radiusPx, tl.getRadius());
                        if (tr != null) radiusPx = Math.max(radiusPx, tr.getRadius());
                    }
                }
            }

            if (radiusPx <= 0) {
                int resId = res.getIdentifier("rounded_corner_radius", "dimen", "android");
                if (resId > 0) {
                    radiusPx = res.getDimensionPixelSize(resId);
                }
            }

            return radiusPx > 0 ? (radiusPx / density) : 0.0f;
        } catch (Throwable ignored) {
            return 0.0f;
        }
    }

    public static void hideStatusBar(Context context) {
        if (!(context instanceof Activity)) return;
        final Activity activity = (Activity) context;
        activity.runOnUiThread(() -> {
            try {
                Window window = activity.getWindow();
                if (window == null) return;

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    WindowManager.LayoutParams lp = window.getAttributes();
                    lp.layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
                    window.setAttributes(lp);
                }

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    window.setDecorFitsSystemWindows(false);
                    WindowInsetsController controller = window.getInsetsController();
                    if (controller != null) {
                        controller.hide(WindowInsets.Type.statusBars());
                        controller.setSystemBarsBehavior(
                            WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                    }
                } else {
                    View decor = window.getDecorView();
                    decor.setSystemUiVisibility(
                        View.SYSTEM_UI_FLAG_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                        | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
                }
            } catch (Throwable ignored) {}
        });
    }
}
