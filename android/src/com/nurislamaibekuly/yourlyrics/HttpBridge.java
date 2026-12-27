package com.nurislamaibekuly.yourlyrics;

import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;

public final class HttpBridge {
    private static final String TAG = "yourLyricsHttp";
    private static final int MAX_REDIRECTS = 5;

    private HttpBridge() {}

    // Performs a synchronous HTTP(S) GET using Android's native TLS stack.
    // Returns a byte array prefixed with a 4-byte big-endian HTTP status code
    // followed by the response body bytes, or null on network/overflow error.
    public static byte[] get(String urlStr, String userAgent, String accept, int timeoutMs, int maxBytes) {
        if (urlStr == null || urlStr.isEmpty()) return null;

        String currentUrl = urlStr;
        for (int hop = 0; hop <= MAX_REDIRECTS; hop++) {
            HttpURLConnection conn = null;
            try {
                URL url = new URL(currentUrl);
                conn = (HttpURLConnection) url.openConnection();
                conn.setRequestMethod("GET");
                conn.setInstanceFollowRedirects(false);
                conn.setConnectTimeout(timeoutMs);
                conn.setReadTimeout(timeoutMs);
                if (userAgent != null && !userAgent.isEmpty()) {
                    conn.setRequestProperty("User-Agent", userAgent);
                }
                if (accept != null && !accept.isEmpty()) {
                    conn.setRequestProperty("Accept", accept);
                }

                int status = conn.getResponseCode();
                if (status == HttpURLConnection.HTTP_MOVED_PERM
                        || status == HttpURLConnection.HTTP_MOVED_TEMP
                        || status == HttpURLConnection.HTTP_SEE_OTHER
                        || status == 307
                        || status == 308) {
                    String loc = conn.getHeaderField("Location");
                    conn.disconnect();
                    if (loc == null || loc.isEmpty()) return packStatus(status, null, 0);
                    currentUrl = new URL(url, loc).toString();
                    continue;
                }

                if (status < 200 || status >= 300) {
                    return packStatus(status, null, 0);
                }

                ByteArrayOutputStream out = new ByteArrayOutputStream(4096);
                out.write((status >>> 24) & 0xFF);
                out.write((status >>> 16) & 0xFF);
                out.write((status >>> 8) & 0xFF);
                out.write(status & 0xFF);

                InputStream in = conn.getInputStream();
                if (in != null) {
                    byte[] buf = new byte[8192];
                    int total = 0;
                    int n;
                    while ((n = in.read(buf)) >= 0) {
                        if (n == 0) continue;
                        total += n;
                        if (maxBytes > 0 && total > maxBytes) {
                            in.close();
                            return null;
                        }
                        out.write(buf, 0, n);
                    }
                    in.close();
                }
                return out.toByteArray();
            } catch (Throwable t) {
                Log.w(TAG, "GET failed for " + currentUrl + ": " + t.getMessage());
                return null;
            } finally {
                if (conn != null) {
                    try {
                        conn.disconnect();
                    } catch (Throwable ignored) {}
                }
            }
        }
        return null;
    }

    // One GET or POST without redirects, for device sync. The answer has the same form as get()'s.
    public static byte[] send(String method, String urlStr, byte[] body, int timeoutMs, int maxBytes) {
        HttpURLConnection conn = null;
        try {
            conn = (HttpURLConnection) new URL(urlStr).openConnection();
            conn.setRequestMethod(method);
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(Math.min(timeoutMs, 10000));
            conn.setReadTimeout(timeoutMs);
            conn.setUseCaches(false);
            conn.setRequestProperty("User-Agent", "yourLyrics");
            if ("POST".equals(method)) {
                conn.setDoOutput(true);
                conn.setFixedLengthStreamingMode(body.length);
                conn.setRequestProperty("Content-Type", "application/octet-stream");
                try (OutputStream out = conn.getOutputStream()) {
                    out.write(body);
                }
            }
            int status = conn.getResponseCode();
            if (status != 200) return packStatus(status, null, 0);
            ByteArrayOutputStream out = new ByteArrayOutputStream(4096);
            try (InputStream in = conn.getInputStream()) {
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) >= 0) {
                    out.write(buf, 0, n);
                    if (out.size() > maxBytes) return null;
                }
            }
            return packStatus(status, out.toByteArray(), out.size());
        } catch (Throwable t) {
            return null;
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    private static byte[] packStatus(int status, byte[] body, int len) {
        byte[] out = new byte[4 + (body != null ? len : 0)];
        out[0] = (byte) ((status >>> 24) & 0xFF);
        out[1] = (byte) ((status >>> 16) & 0xFF);
        out[2] = (byte) ((status >>> 8) & 0xFF);
        out[3] = (byte) (status & 0xFF);
        if (body != null && len > 0) {
            System.arraycopy(body, 0, out, 4, len);
        }
        return out;
    }
}
