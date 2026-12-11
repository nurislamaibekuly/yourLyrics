package com.nurislamaibekuly.yourlyrics;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.media.MediaScannerConnection;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;

import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

public final class ShareImageHelper {
    private ShareImageHelper() {}

    private static String sanitizeName(String filename) {
        String name = (filename != null) ? filename.trim() : "";
        name = name.replaceAll("[/\\\\:*?\"<>|\\x00-\\x1F]+", "_");
        if (name.isEmpty() || name.equals(".") || name.equals("..")) {
            name = "lyrics.png";
        }
        if (!name.toLowerCase().endsWith(".png")) {
            name = name + ".png";
        }
        return name;
    }

    public static boolean saveImageToGallery(Context context, byte[] pngBytes, String filename) {
        if (context == null || pngBytes == null || pngBytes.length == 0) {
            return false;
        }
        String safeName = sanitizeName(filename);

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ContentResolver resolver = context.getContentResolver();
            if (resolver == null) return false;
            ContentValues values = new ContentValues();
            values.put(MediaStore.Images.Media.DISPLAY_NAME, safeName);
            values.put(MediaStore.Images.Media.MIME_TYPE, "image/png");
            values.put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/yourLyrics");
            values.put(MediaStore.Images.Media.IS_PENDING, 1);

            Uri uri = null;
            try {
                uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values);
                if (uri == null) return false;
                try (OutputStream out = resolver.openOutputStream(uri)) {
                    if (out == null) {
                        resolver.delete(uri, null, null);
                        return false;
                    }
                    out.write(pngBytes);
                    out.flush();
                }
                ContentValues done = new ContentValues();
                done.put(MediaStore.Images.Media.IS_PENDING, 0);
                resolver.update(uri, done, null, null);
                return true;
            } catch (Throwable t) {
                if (uri != null) {
                    try {
                        resolver.delete(uri, null, null);
                    } catch (Throwable ignored) {}
                }
                return false;
            }
        }

        // Legacy Android 9 (API 28) fallback
        try {
            File baseDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES);
            File dir = new File(baseDir, "yourLyrics");
            if (!dir.exists() && !dir.mkdirs()) {
                File fallback = context.getExternalFilesDir(Environment.DIRECTORY_PICTURES);
                if (fallback == null) return false;
                dir = new File(fallback, "yourLyrics");
                if (!dir.exists() && !dir.mkdirs()) return false;
            }
            File target = new File(dir, safeName);
            try (FileOutputStream fos = new FileOutputStream(target)) {
                fos.write(pngBytes);
                fos.flush();
            }
            MediaScannerConnection.scanFile(
                    context.getApplicationContext(),
                    new String[] { target.getAbsolutePath() },
                    new String[] { "image/png" },
                    null);
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    public static boolean copyImageToClipboard(Context context, byte[] pngBytes, String filename) {
        if (context == null || pngBytes == null || pngBytes.length == 0) {
            return false;
        }
        try {
            File dir = new File(context.getCacheDir(), ShareImageProvider.SUBDIR);
            if (!dir.exists() && !dir.mkdirs()) {
                return false;
            }
            // Keep cache tidy by removing older shared cards before writing the new one
            File[] existing = dir.listFiles();
            if (existing != null) {
                for (File f : existing) {
                    if (f.isFile()) {
                        //noinspection ResultOfMethodCallIgnored
                        f.delete();
                    }
                }
            }

            String safeName = sanitizeName(filename);
            File outFile = new File(dir, safeName);
            try (FileOutputStream fos = new FileOutputStream(outFile)) {
                fos.write(pngBytes);
                fos.flush();
            }

            final Uri contentUri = new Uri.Builder()
                    .scheme("content")
                    .authority(context.getPackageName() + ".shareprovider")
                    .appendPath(safeName)
                    .build();

            final Context appCtx = context.getApplicationContext();
            final AtomicBoolean ok = new AtomicBoolean(false);
            final Runnable applyClip = () -> {
                try {
                    ClipboardManager cm =
                            (ClipboardManager) appCtx.getSystemService(Context.CLIPBOARD_SERVICE);
                    if (cm == null) return;
                    ClipData clip = ClipData.newUri(appCtx.getContentResolver(), "Lyrics Card", contentUri);
                    cm.setPrimaryClip(clip);
                    ok.set(true);
                } catch (Throwable ignored) {}
            };

            if (Looper.myLooper() == Looper.getMainLooper()) {
                applyClip.run();
            } else {
                final CountDownLatch latch = new CountDownLatch(1);
                new Handler(Looper.getMainLooper()).post(() -> {
                    try {
                        applyClip.run();
                    } finally {
                        latch.countDown();
                    }
                });
                latch.await(3, TimeUnit.SECONDS);
            }
            return ok.get();
        } catch (Throwable t) {
            return false;
        }
    }
}
