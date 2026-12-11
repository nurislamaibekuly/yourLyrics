package com.nurislamaibekuly.yourlyrics;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.media.audiofx.Visualizer;
import android.os.SystemClock;

/**
 * Android system-output audio loudness tap using android.media.audiofx.Visualizer(0).
 * Computes the same 48 log-spaced bands (40 Hz .. 16 kHz, -66 dB window, 0.43 s release,
 * 30% low / 33% mid / 37% high, 0.5 / 0.35 / 0.15 overall) as vendor/loudness-common/analyzer.h
 * and exposes zero-allocation packed 15-bit band readings for LoudnessTap::step().
 */
public final class AndroidLoudnessTap {
    private static final int REQ_RECORD_AUDIO = 4201;
    private static final int BAND_COUNT = 48;
    private static final float BAND_LOW_HZ = 40.0f;
    private static final float BAND_TOP_HZ = 16000.0f;
    private static final float BAND_FLOOR_DB = -66.0f;
    private static final float BAND_RANGE_DB = 66.0f;
    private static final float RELEASE_SECONDS = 0.43f;
    private static final int LOW_END = (BAND_COUNT * 30) / 100;   // 14
    private static final int MID_END = (BAND_COUNT * 63) / 100;   // 30
    private static final long MAX_SAMPLE_AGE_MS = 250L;

    private static final Object LOCK = new Object();
    private static Visualizer sVisualizer = null;
    private static boolean sPermissionRequested = false;

    // 48-band release state + log bin edges (updated on sampleRate / captureSize change)
    private static final float[] sSmoothed = new float[BAND_COUNT];
    private static final int[] sEdges = new int[BAND_COUNT + 1];
    private static int sEdgeSampleRateHz = 0;
    private static int sEdgeFftSize = 0;
    private static long sLastCaptureMs = 0L;

    // Latest packed sample: bit 60 = valid, bits 45..59 = low, 30..44 = mid, 15..29 = high, 0..14 = overall
    private static volatile long sPackedBands = 0L;
    private static volatile long sPackedTimeMs = 0L;

    private AndroidLoudnessTap() {}

    public static boolean hasPermission(Context context) {
        if (context == null) return false;
        try {
            return context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                    == PackageManager.PERMISSION_GRANTED;
        } catch (Throwable ignored) {
            return false;
        }
    }

    public static void requestPermissionIfNeeded(Context context, boolean force) {
        if (!(context instanceof Activity)) return;
        if (hasPermission(context)) return;
        synchronized (LOCK) {
            if (!force && sPermissionRequested) return;
            sPermissionRequested = true;
        }
        final Activity activity = (Activity) context;
        activity.runOnUiThread(() -> {
            try {
                activity.requestPermissions(
                        new String[] { Manifest.permission.RECORD_AUDIO },
                        REQ_RECORD_AUDIO);
            } catch (Throwable ignored) {}
        });
    }

    public static boolean start(Context context, boolean allowPermissionPrompt) {
        if (context == null) return false;
        if (!hasPermission(context)) {
            if (allowPermissionPrompt) {
                requestPermissionIfNeeded(context, false);
            }
            return false;
        }

        synchronized (LOCK) {
            if (sVisualizer != null) {
                return true;
            }
            try {
                Visualizer viz = new Visualizer(0);
                viz.setEnabled(false);

                int[] range = Visualizer.getCaptureSizeRange();
                int captureSize = 1024;
                if (range != null && range.length >= 2) {
                    captureSize = Math.max(range[0], Math.min(1024, range[1]));
                }
                viz.setCaptureSize(captureSize);
                try {
                    viz.setScalingMode(Visualizer.SCALING_MODE_AS_PLAYED);
                } catch (Throwable ignored) {}

                int rate = Visualizer.getMaxCaptureRate();
                if (rate <= 0) rate = 20000;

                viz.setDataCaptureListener(new Visualizer.OnDataCaptureListener() {
                    @Override
                    public void onWaveFormDataCapture(Visualizer visualizer, byte[] waveform, int samplingRate) {}

                    @Override
                    public void onFftDataCapture(Visualizer visualizer, byte[] fft, int samplingRate) {
                        if (fft != null && fft.length >= 4) {
                            processFft(fft, samplingRate);
                        }
                    }
                }, rate, false, true);

                viz.setEnabled(true);
                sVisualizer = viz;
                sLastCaptureMs = SystemClock.uptimeMillis();
                return true;
            } catch (Throwable ignored) {
                stopLocked();
                return false;
            }
        }
    }

    public static void stop() {
        synchronized (LOCK) {
            stopLocked();
        }
    }

    private static void stopLocked() {
        if (sVisualizer != null) {
            try {
                sVisualizer.setDataCaptureListener(null, 0, false, false);
            } catch (Throwable ignored) {}
            try {
                sVisualizer.setEnabled(false);
            } catch (Throwable ignored) {}
            try {
                sVisualizer.release();
            } catch (Throwable ignored) {}
            sVisualizer = null;
        }
        for (int i = 0; i < BAND_COUNT; ++i) {
            sSmoothed[i] = 0.0f;
        }
        sPackedBands = 0L;
        sPackedTimeMs = 0L;
        sLastCaptureMs = 0L;
    }

    public static long pollBands() {
        long packed = sPackedBands;
        if (packed == 0L) return 0L;
        long age = SystemClock.uptimeMillis() - sPackedTimeMs;
        return (age >= 0L && age <= MAX_SAMPLE_AGE_MS) ? packed : 0L;
    }

    private static void rebuildEdges(int sampleRateHz, int fftSize) {
        int bins = fftSize / 2;
        float nyquist = sampleRateHz * 0.5f;
        float topHz = Math.min(BAND_TOP_HZ, nyquist * 0.98f);
        float lowHz = Math.min(BAND_LOW_HZ, topHz * 0.5f);
        double ratio = (topHz > lowHz) ? (topHz / lowHz) : 1.0;

        for (int b = 0; b <= BAND_COUNT; ++b) {
            double hz = lowHz * Math.pow(ratio, (double) b / (double) BAND_COUNT);
            int bin = (int) Math.round((hz * fftSize) / sampleRateHz);
            if (bin < 1) bin = 1;
            if (bin > bins) bin = bins;
            sEdges[b] = bin;
        }
        sEdgeSampleRateHz = sampleRateHz;
        sEdgeFftSize = fftSize;
    }

    private static float clamp01(float v) {
        if (Float.isNaN(v) || v <= 0.0f) return 0.0f;
        return v >= 1.0f ? 1.0f : v;
    }

    private static void processFft(byte[] fft, int samplingRateMilliHz) {
        int n = fft.length;
        int bins = n / 2;
        if (bins < 2) return;

        int sampleRateHz = samplingRateMilliHz > 100000
                ? (samplingRateMilliHz / 1000)
                : (samplingRateMilliHz > 0 ? samplingRateMilliHz : 48000);

        if (sampleRateHz != sEdgeSampleRateHz || n != sEdgeFftSize) {
            rebuildEdges(sampleRateHz, n);
        }

        long now = SystemClock.uptimeMillis();
        float dt = (sLastCaptureMs > 0L) ? Math.max(0.001f, Math.min(0.25f, (now - sLastCaptureMs) / 1000.0f)) : 0.05f;
        sLastCaptureMs = now;
        float decay = (float) Math.exp(-dt / RELEASE_SECONDS);

        float lowSum = 0.0f;
        float midSum = 0.0f;
        float highSum = 0.0f;

        for (int b = 0; b < BAND_COUNT; ++b) {
            int start = sEdges[b];
            int end = Math.max(start + 1, sEdges[b + 1]);
            if (end > bins) end = bins;

            float sumMag = 0.0f;
            int count = 0;
            for (int k = start; k < end; ++k) {
                float mag;
                if (k == 0) {
                    mag = Math.abs((float) fft[0]);
                } else if (k >= bins) {
                    mag = Math.abs((float) fft[1]);
                } else {
                    float re = fft[2 * k];
                    float im = fft[2 * k + 1];
                    mag = (float) Math.hypot(re, im);
                }
                sumMag += mag;
                count++;
            }

            float avgNorm = count > 0 ? (sumMag / (count * 128.0f)) : 0.0f;
            float db = 20.0f * (float) Math.log10(Math.max(avgNorm, 1e-5f));
            float level = clamp01((db - BAND_FLOOR_DB) / BAND_RANGE_DB);

            float prev = sSmoothed[b] * decay;
            float smoothed = Math.max(prev, level);
            sSmoothed[b] = smoothed;

            if (b < LOW_END) {
                lowSum += smoothed;
            } else if (b < MID_END) {
                midSum += smoothed;
            } else {
                highSum += smoothed;
            }
        }

        float low = clamp01(lowSum / Math.max(1, LOW_END));
        float mid = clamp01(midSum / Math.max(1, MID_END - LOW_END));
        float high = clamp01(highSum / Math.max(1, BAND_COUNT - MID_END));
        float overall = clamp01(0.50f * low + 0.35f * mid + 0.15f * high);

        long l15 = Math.round(low * 32767.0f) & 0x7FFFL;
        long m15 = Math.round(mid * 32767.0f) & 0x7FFFL;
        long h15 = Math.round(high * 32767.0f) & 0x7FFFL;
        long o15 = Math.round(overall * 32767.0f) & 0x7FFFL;

        sPackedBands = (1L << 60) | (l15 << 45) | (m15 << 30) | (h15 << 15) | o15;
        sPackedTimeMs = now;
    }
}
