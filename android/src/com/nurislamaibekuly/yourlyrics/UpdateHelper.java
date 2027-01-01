package com.nurislamaibekuly.yourlyrics;

import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.util.Log;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;

// Downloads a new version and hands it to Android's installer. The app reads state() and done()
// while it runs. Android itself refuses an APK that isn't signed with the same key as this one.
public final class UpdateHelper {
    static final String FOLDER = "updates";
    static final String APK_TYPE = "application/vnd.android.package-archive";
    private static final String TAG = "yourLyricsUpdate";
    private static final int MAX_REDIRECTS = 5;
    private static final int TIMEOUT_MS = 30000;

    public static final int IDLE = 0;
    public static final int DOWNLOADING = 1;
    public static final int READY = 2;
    public static final int FAILED = 3;

    private static volatile int state = IDLE;
    private static volatile long done = 0;
    private static volatile String error = "";

    private UpdateHelper() {}

    public static int state() { return state; }
    public static long done() { return done; }
    public static String error() { return error; }

    private static File fileFor(Context context, String version) {
        return new File(new File(context.getCacheDir(), FOLDER),
                "yourLyrics-" + version.replaceAll("[^0-9A-Za-z.-]", "_") + ".apk");
    }

    public static synchronized void start(Context context, String url, String version, String sha256, long size) {
        if (state == DOWNLOADING) return;
        final File target = fileFor(context, version);
        done = 0;
        error = "";
        state = DOWNLOADING;
        new Thread(() -> {
            try {
                // Allowing installs can close the app, so a finished download is used again.
                if (!(target.length() == size && sha256.equals(hash(target)))) {
                    download(url, target, sha256, size);
                }
                done = size;
                state = READY;
            } catch (Throwable t) {
                Log.w(TAG, "Update failed", t);
                error = t instanceof UpdateException ? t.getMessage()
                        : "The download stopped. Check your connection and free space, then try again.";
                state = FAILED;
            }
        }, "yourLyrics-update").start();
    }

    private static final class UpdateException extends IOException {
        UpdateException(String message) { super(message); }
    }

    private static void download(String address, File target, String sha256, long size) throws Exception {
        File folder = target.getParentFile();
        clear(folder);
        if (!folder.isDirectory() && !folder.mkdirs()) {
            throw new UpdateException("Couldn't save the update.");
        }
        File part = new File(folder, target.getName() + ".part");
        HttpURLConnection conn = open(address);
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            long total = 0;
            try (InputStream in = conn.getInputStream(); FileOutputStream out = new FileOutputStream(part)) {
                byte[] buffer = new byte[64 * 1024];
                int n;
                while ((n = in.read(buffer)) >= 0) {
                    total += n;
                    if (total > size) break;
                    digest.update(buffer, 0, n);
                    out.write(buffer, 0, n);
                    done = total;
                }
                out.getFD().sync();
            }
            if (total != size || !sha256.equals(hex(digest.digest()))) {
                throw new UpdateException("The download was damaged. Try again.");
            }
            if (!part.renameTo(target)) {
                throw new UpdateException("Couldn't save the update.");
            }
        } finally {
            conn.disconnect();
            //noinspection ResultOfMethodCallIgnored
            part.delete();
        }
    }

    private static HttpURLConnection open(String address) throws Exception {
        URL url = new URL(address);
        for (int hop = 0; hop <= MAX_REDIRECTS; hop++) {
            if (!"https".equals(url.getProtocol())) break;
            HttpURLConnection conn = (HttpURLConnection) url.openConnection();
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(TIMEOUT_MS);
            conn.setReadTimeout(TIMEOUT_MS);
            conn.setRequestProperty("User-Agent", "yourLyrics");
            // The size on the way has to be the size of the file.
            conn.setRequestProperty("Accept-Encoding", "identity");
            int status = conn.getResponseCode();
            if (status == 200) return conn;
            String next = status >= 300 && status < 400 ? conn.getHeaderField("Location") : null;
            conn.disconnect();
            if (next == null) throw new UpdateException("The download failed (error " + status + ").");
            url = new URL(url, next);
        }
        throw new UpdateException("The download address isn't valid.");
    }

    // Opens Android's own install screen. It asks for permission first when that is still needed.
    public static boolean install(Context context, String version) {
        try {
            File file = fileFor(context, version);
            if (!file.isFile()) return false;
            Uri uri = new Uri.Builder()
                    .scheme("content")
                    .authority(context.getPackageName() + ".updateprovider")
                    .appendPath(file.getName())
                    .build();
            Intent intent = new Intent(Intent.ACTION_VIEW);
            intent.setDataAndType(uri, APK_TYPE);
            intent.setClipData(ClipData.newRawUri("", uri));
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            context.startActivity(intent);
            return true;
        } catch (Throwable t) {
            Log.w(TAG, "Couldn't open the installer", t);
            return false;
        }
    }

    // Once the app is up to date, nothing it downloaded is needed any more.
    public static synchronized void cleanup(Context context) {
        if (state != DOWNLOADING) clear(new File(context.getCacheDir(), FOLDER));
    }

    private static void clear(File folder) {
        File[] files = folder.listFiles();
        if (files == null) return;
        for (File file : files) {
            //noinspection ResultOfMethodCallIgnored
            file.delete();
        }
    }

    private static String hash(File file) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        try (InputStream in = new FileInputStream(file)) {
            byte[] buffer = new byte[64 * 1024];
            int n;
            while ((n = in.read(buffer)) >= 0) digest.update(buffer, 0, n);
        }
        return hex(digest.digest());
    }

    private static String hex(byte[] bytes) {
        StringBuilder out = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) {
            out.append(Character.forDigit((b >> 4) & 0xF, 16)).append(Character.forDigit(b & 0xF, 16));
        }
        return out.toString();
    }
}
