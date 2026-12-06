package com.nurislamaibekuly.yourlyrics;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.media.audiofx.Visualizer;
import android.os.SystemClock;
import android.util.Log;

public final class LoudnessBridge {
    private static final String TAG = "yourLyricsLoudness";

    private static final Object LOCK = new Object();
    private static Visualizer sVisualizer = null;
    private static boolean sRunning = false;

    private static final float[] sBands = new float[]{0f, 0f, 0f, 0f};
    private static volatile long sLastSampleMs = 0L;
    private static long sLastUpdateMs = 0L;

    // Smooth release constant (~0.43s, matching macOS loudness-tap)
    private static final double RELEASE_TAU_SEC = 0.43;

    private LoudnessBridge() {}

    public static boolean hasPermission(Context context) {
        if (context == null) return false;
        return context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
            == PackageManager.PERMISSION_GRANTED;
    }

    public static void start(Context context) {
        if (context == null) return;
        Context appCtx = context.getApplicationContext();
        if (!hasPermission(appCtx)) {
            Log.i(TAG, "RECORD_AUDIO permission not granted; Android loudness visualizer idle");
            return;
        }
        synchronized (LOCK) {
            if (sRunning && sVisualizer != null) return;
            stopLocked();
            try {
                Visualizer vis = new Visualizer(0);
                int[] range = Visualizer.getCaptureSizeRange();
                int captureSize = Math.min(1024, Math.max(range[0], Math.min(range[1], 512)));
                vis.setCaptureSize(captureSize);
                vis.setScalingMode(Visualizer.SCALING_MODE_NORMALIZED);
                vis.setDataCaptureListener(new Visualizer.OnDataCaptureListener() {
                    @Override
                    public void onWaveFormDataCapture(Visualizer v, byte[] waveform, int samplingRate) {}

                    @Override
                    public void onFftDataCapture(Visualizer v, byte[] fft, int samplingRate) {
                        processFft(fft, samplingRate);
                    }
                }, Math.min(Visualizer.getMaxCaptureRate(), 20000), false, true);
                vis.setEnabled(true);
                sVisualizer = vis;
                sRunning = true;
                Log.i(TAG, "Started Android Visualizer (captureSize=" + captureSize + ")");
            } catch (Throwable t) {
                Log.w(TAG, "Failed to start Visualizer: " + t.getMessage());
                stopLocked();
            }
        }
    }

    public static void stop() {
        synchronized (LOCK) {
            stopLocked();
        }
    }

    private static void stopLocked() {
        sRunning = false;
        if (sVisualizer != null) {
            try {
                sVisualizer.setEnabled(false);
            } catch (Throwable ignored) {}
            try {
                sVisualizer.release();
            } catch (Throwable ignored) {}
            sVisualizer = null;
        }
        sBands[0] = 0f;
        sBands[1] = 0f;
        sBands[2] = 0f;
        sBands[3] = 0f;
        sLastSampleMs = 0L;
    }

    private static void processFft(byte[] fft, int samplingRateMilliHz) {
        if (fft == null || fft.length < 4) return;
        final double sampleRateHz = samplingRateMilliHz > 0 ? (samplingRateMilliHz / 1000.0) : 44100.0;
        final int n = fft.length;
        final double binHz = sampleRateHz / (double) n;

        double lowSum = 0.0;
        int lowCount = 0;
        double midSum = 0.0;
        int midCount = 0;
        double highSum = 0.0;
        int highCount = 0;

        // Android FFT format: [DC, Nyquist, Re(1), Im(1), Re(2), Im(2), ...]
        for (int i = 2; i + 1 < n; i += 2) {
            double re = fft[i];
            double im = fft[i + 1];
            double mag = Math.hypot(re, im) / 128.0;
            double freq = (i / 2) * binHz;

            if (freq >= 20.0 && freq < 250.0) {
                lowSum += mag;
                lowCount++;
            } else if (freq >= 250.0 && freq < 2000.0) {
                midSum += mag;
                midCount++;
            } else if (freq >= 2000.0 && freq <= 8000.0) {
                highSum += mag;
                highCount++;
            }
        }

        double rawLow = lowCount > 0 ? clamp01((lowSum / lowCount) * 2.4) : 0.0;
        double rawMid = midCount > 0 ? clamp01((midSum / midCount) * 3.0) : 0.0;
        double rawHigh = highCount > 0 ? clamp01((highSum / highCount) * 3.8) : 0.0;
        double rawOverall = clamp01(0.50 * rawLow + 0.35 * rawMid + 0.15 * rawHigh);

        long now = SystemClock.elapsedRealtime();
        double dt = sLastUpdateMs > 0 ? Math.max(0.0, Math.min(0.25, (now - sLastUpdateMs) / 1000.0)) : 0.05;
        sLastUpdateMs = now;
        double decay = Math.exp(-dt / RELEASE_TAU_SEC);

        synchronized (LOCK) {
            sBands[0] = (float) Math.max(rawLow, sBands[0] * decay);
            sBands[1] = (float) Math.max(rawMid, sBands[1] * decay);
            sBands[2] = (float) Math.max(rawHigh, sBands[2] * decay);
            sBands[3] = (float) Math.max(rawOverall, sBands[3] * decay);
            sLastSampleMs = now;
        }
    }

    private static double clamp01(double v) {
        if (!Double.isFinite(v) || v <= 0.0) return 0.0;
        return Math.min(1.0, v);
    }

    // Returns [low, mid, high, overall, freshFlag]
    public static float[] getBands() {
        long now = SystemClock.elapsedRealtime();
        synchronized (LOCK) {
            boolean fresh = sRunning && sLastSampleMs > 0L && (now - sLastSampleMs) <= 250L;
            return new float[]{
                sBands[0],
                sBands[1],
                sBands[2],
                sBands[3],
                fresh ? 1.0f : 0.0f
            };
        }
    }
}
