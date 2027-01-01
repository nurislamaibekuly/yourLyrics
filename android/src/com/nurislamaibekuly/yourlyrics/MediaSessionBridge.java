package com.nurislamaibekuly.yourlyrics;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.media.AudioManager;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.Log;
import android.view.KeyEvent;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.util.Arrays;
import java.util.List;

public final class MediaSessionBridge {
    private static final String TAG = "yourLyricsMedia";
    private static final String APPLE_MUSIC = "com.apple.android.music";

    private static final Object LOCK = new Object();
    private static final Handler MAIN_HANDLER = new Handler(Looper.getMainLooper());

    private static Context sAppContext;
    private static MediaSessionManager sSessionManager;
    private static AudioManager sAudioManager;
    private static MediaController sActiveController;
    private static boolean sListenerRegistered = false;

    private static volatile long sRevision = 1;
    private static volatile long sArtworkRevision = 0;
    private static volatile String sLatestJson = "{}";
    private static volatile byte[] sLatestArtworkBytes = null;
    private static int sLastBitmapHash = 0;

    private static final MediaSessionManager.OnActiveSessionsChangedListener SESSIONS_LISTENER =
        new MediaSessionManager.OnActiveSessionsChangedListener() {
            @Override
            public void onActiveSessionsChanged(List<MediaController> controllers) {
                MAIN_HANDLER.post(() -> updateActiveController(controllers));
            }
        };

    private static final MediaController.Callback CONTROLLER_CALLBACK = new MediaController.Callback() {
        @Override
        public void onMetadataChanged(MediaMetadata metadata) {
            MAIN_HANDLER.post(MediaSessionBridge::publishCurrentControllerState);
        }

        @Override
        public void onPlaybackStateChanged(PlaybackState state) {
            MAIN_HANDLER.post(MediaSessionBridge::publishCurrentControllerState);
        }

        @Override
        public void onSessionDestroyed() {
            MAIN_HANDLER.post(MediaSessionBridge::refreshSessions);
        }
    };

    private MediaSessionBridge() {}

    public static void init(Context context) {
        if (context == null) return;
        synchronized (LOCK) {
            sAppContext = context.getApplicationContext();
            if (sSessionManager == null) {
                sSessionManager = (MediaSessionManager) sAppContext.getSystemService(Context.MEDIA_SESSION_SERVICE);
            }
            if (sAudioManager == null) {
                sAudioManager = (AudioManager) sAppContext.getSystemService(Context.AUDIO_SERVICE);
            }
        }
        MAIN_HANDLER.post(MediaSessionBridge::refreshSessions);
    }

    public static void onListenerConnected(Context context) {
        init(context);
    }

    public static void onListenerDisconnected() {
        MAIN_HANDLER.post(() -> {
            synchronized (LOCK) {
                detachControllerLocked();
                sListenerRegistered = false;
            }
            publishEmptyState(false);
        });
    }

    public static boolean hasNotificationAccess(Context context) {
        Context ctx = context != null ? context.getApplicationContext() : sAppContext;
        if (ctx == null) return false;
        String enabled = Settings.Secure.getString(ctx.getContentResolver(), "enabled_notification_listeners");
        if (enabled == null || enabled.isEmpty()) return false;
        String pkg = ctx.getPackageName();
        return enabled.contains(pkg + "/") || enabled.contains(pkg + ".");
    }

    public static void openNotificationAccessSettings(Context context) {
        Context ctx = context != null ? context : sAppContext;
        if (ctx == null) return;
        try {
            Intent intent = new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            ctx.startActivity(intent);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to open notification listener settings", t);
        }
    }

    public static void refreshSessions() {
        MAIN_HANDLER.post(() -> {
            Context ctx;
            MediaSessionManager mgr;
            synchronized (LOCK) {
                ctx = sAppContext;
                mgr = sSessionManager;
            }
            if (ctx == null || mgr == null) {
                publishEmptyState(false);
                return;
            }
            boolean allowed = hasNotificationAccess(ctx);
            if (!allowed) {
                synchronized (LOCK) {
                    detachControllerLocked();
                    sListenerRegistered = false;
                }
                publishEmptyState(false);
                return;
            }

            ComponentName component = new ComponentName(ctx, MediaNotificationListener.class);
            try {
                synchronized (LOCK) {
                    if (!sListenerRegistered) {
                        mgr.addOnActiveSessionsChangedListener(SESSIONS_LISTENER, component, MAIN_HANDLER);
                        sListenerRegistered = true;
                    }
                }
                List<MediaController> controllers = mgr.getActiveSessions(component);
                updateActiveController(controllers);
            } catch (SecurityException se) {
                Log.w(TAG, "Missing notification listener access", se);
                synchronized (LOCK) {
                    detachControllerLocked();
                    sListenerRegistered = false;
                }
                publishEmptyState(false);
            } catch (Throwable t) {
                Log.w(TAG, "Failed to query active media sessions", t);
            }
        });
    }

    private static void updateActiveController(List<MediaController> controllers) {
        MediaController chosen = pickBestController(controllers);
        synchronized (LOCK) {
            boolean same = (chosen == sActiveController)
                || (chosen != null && sActiveController != null
                    && chosen.getSessionToken().equals(sActiveController.getSessionToken()));
            if (!same) {
                detachControllerLocked();
                sActiveController = chosen;
                if (sActiveController != null) {
                    // Which commands a player says it takes, for bug reports.
                    PlaybackState ps = sActiveController.getPlaybackState();
                    Log.i(TAG, "Controlling " + sActiveController.getPackageName() + ", actions 0x"
                        + Long.toHexString(ps != null ? ps.getActions() : 0L));
                    try {
                        sActiveController.registerCallback(CONTROLLER_CALLBACK, MAIN_HANDLER);
                    } catch (Throwable t) {
                        Log.w(TAG, "Failed to register controller callback", t);
                    }
                }
            }
        }
        publishCurrentControllerState();
    }

    private static void detachControllerLocked() {
        if (sActiveController != null) {
            try {
                sActiveController.unregisterCallback(CONTROLLER_CALLBACK);
            } catch (Throwable ignored) {}
            sActiveController = null;
        }
    }

    private static MediaController pickBestController(List<MediaController> controllers) {
        if (controllers == null || controllers.isEmpty()) return null;

        MediaController playingWithTitle = null;
        MediaController anyWithTitle = null;
        MediaController anyPlaying = null;

        for (MediaController c : controllers) {
            if (c == null) continue;
            PlaybackState ps = c.getPlaybackState();
            int state = ps != null ? ps.getState() : PlaybackState.STATE_NONE;
            boolean isPlaying = (state == PlaybackState.STATE_PLAYING || state == PlaybackState.STATE_BUFFERING);
            String title = extractTitle(c.getMetadata());
            boolean hasTitle = title != null && !title.isEmpty();

            if (isPlaying && hasTitle && playingWithTitle == null) {
                playingWithTitle = c;
            }
            if (hasTitle && anyWithTitle == null) {
                anyWithTitle = c;
            }
            if (isPlaying && anyPlaying == null) {
                anyPlaying = c;
            }
        }

        if (playingWithTitle != null) return playingWithTitle;
        if (anyWithTitle != null) return anyWithTitle;
        if (anyPlaying != null) return anyPlaying;
        return controllers.get(0);
    }

    private static String extractTitle(MediaMetadata meta) {
        if (meta == null) return "";
        String t = meta.getString(MediaMetadata.METADATA_KEY_TITLE);
        if (t == null || t.isEmpty()) t = meta.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE);
        return t != null ? t : "";
    }

    private static String extractArtist(MediaMetadata meta) {
        if (meta == null) return "";
        String a = meta.getString(MediaMetadata.METADATA_KEY_ARTIST);
        if (a == null || a.isEmpty()) a = meta.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST);
        if (a == null || a.isEmpty()) a = meta.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE);
        return a != null ? a : "";
    }

    private static String extractAlbum(MediaMetadata meta) {
        if (meta == null) return "";
        String a = meta.getString(MediaMetadata.METADATA_KEY_ALBUM);
        if (a == null || a.isEmpty()) a = meta.getString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION);
        return a != null ? a : "";
    }

    private static String extractArtworkUri(MediaMetadata meta) {
        if (meta == null) return "";
        String uri = meta.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI);
        if (uri == null || uri.isEmpty()) uri = meta.getString(MediaMetadata.METADATA_KEY_ART_URI);
        if (uri == null || uri.isEmpty()) uri = meta.getString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI);
        return uri != null ? uri : "";
    }

    private static Bitmap extractArtworkBitmap(MediaMetadata meta) {
        if (meta == null) return null;
        Bitmap bmp = meta.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART);
        if (bmp == null) bmp = meta.getBitmap(MediaMetadata.METADATA_KEY_ART);
        if (bmp == null) bmp = meta.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON);
        return bmp;
    }

    private static void publishEmptyState(boolean hasPermission) {
        try {
            JSONObject obj = new JSONObject();
            obj.put("hasPermission", hasPermission);
            obj.put("hasMedia", false);
            obj.put("title", "");
            obj.put("artist", "");
            obj.put("album", "");
            obj.put("source", "");
            obj.put("artworkUri", "");
            obj.put("hasArtworkBytes", false);
            obj.put("durationMs", 0L);
            obj.put("positionMs", 0L);
            obj.put("playing", false);
            obj.put("speed", 0.0);
            obj.put("controlsAvailable", false);
            sLatestArtworkBytes = null;
            sLastBitmapHash = 0;
            sLatestJson = obj.toString();
            sRevision++;
        } catch (Throwable t) {
            Log.w(TAG, "Failed to serialize empty state", t);
        }
    }

    private static void publishCurrentControllerState() {
        MediaController controller;
        Context ctx;
        synchronized (LOCK) {
            controller = sActiveController;
            ctx = sAppContext;
        }
        boolean allowed = hasNotificationAccess(ctx);
        if (!allowed || controller == null) {
            publishEmptyState(allowed);
            return;
        }

        try {
            MediaMetadata meta = controller.getMetadata();
            PlaybackState ps = controller.getPlaybackState();

            String title = extractTitle(meta);
            String artist = extractArtist(meta);
            String album = extractAlbum(meta);
            String source = controller.getPackageName() != null ? controller.getPackageName() : "";
            String artworkUri = extractArtworkUri(meta);
            long durationMs = meta != null ? Math.max(0L, meta.getLong(MediaMetadata.METADATA_KEY_DURATION)) : 0L;

            boolean playing = false;
            double speed = 0.0;
            long positionMs = 0L;
            if (ps != null) {
                int state = ps.getState();
                playing = (state == PlaybackState.STATE_PLAYING);
                float rawSpeed = ps.getPlaybackSpeed();
                speed = playing ? (rawSpeed > 0f ? rawSpeed : 1.0) : 0.0;
                positionMs = Math.max(0L, ps.getPosition());
                if (playing && ps.getLastPositionUpdateTime() > 0L) {
                    long delta = Math.max(0L, SystemClock.elapsedRealtime() - ps.getLastPositionUpdateTime());
                    positionMs += (long) (delta * speed);
                }
                if (durationMs > 0L && positionMs > durationMs) {
                    positionMs = durationMs;
                }
            }

            Bitmap bmp = extractArtworkBitmap(meta);
            boolean hasArtworkBytes = false;
            if (bmp != null && !bmp.isRecycled()) {
                int hash = 31 * bmp.getWidth() + bmp.getHeight();
                hash = 31 * hash + bmp.getGenerationId();
                hash = 31 * hash + title.hashCode();
                if (hash != sLastBitmapHash || sLatestArtworkBytes == null) {
                    ByteArrayOutputStream baos = new ByteArrayOutputStream();
                    if (bmp.compress(Bitmap.CompressFormat.JPEG, 92, baos)) {
                        byte[] encoded = baos.toByteArray();
                        if (!Arrays.equals(encoded, sLatestArtworkBytes)) {
                            sLatestArtworkBytes = encoded;
                            sArtworkRevision++;
                        }
                        sLastBitmapHash = hash;
                    }
                }
                hasArtworkBytes = (sLatestArtworkBytes != null && sLatestArtworkBytes.length > 0);
            } else {
                if (sLatestArtworkBytes != null) {
                    sLatestArtworkBytes = null;
                    sLastBitmapHash = 0;
                    sArtworkRevision++;
                }
            }

            JSONObject obj = new JSONObject();
            obj.put("hasPermission", true);
            obj.put("hasMedia", !title.isEmpty());
            obj.put("title", title);
            obj.put("artist", artist);
            obj.put("album", album);
            obj.put("source", source);
            obj.put("artworkUri", artworkUri);
            String songLink = meta != null ? meta.getString(MediaMetadata.METADATA_KEY_MEDIA_ID) : null;
            obj.put("songLink", songLink != null ? songLink : "");
            obj.put("hasArtworkBytes", hasArtworkBytes);
            obj.put("artworkRevision", sArtworkRevision);
            obj.put("durationMs", durationMs);
            obj.put("positionMs", positionMs);
            obj.put("playing", playing);
            obj.put("speed", speed);
            obj.put("controlsAvailable", true);

            sLatestJson = obj.toString();
            sRevision++;
        } catch (Throwable t) {
            Log.w(TAG, "Failed to read media controller state", t);
        }
    }

    public static long getRevision() {
        return sRevision;
    }

    public static String getStateJson() {
        return sLatestJson;
    }

    public static byte[] getArtworkBytes() {
        return sLatestArtworkBytes;
    }

    public static void play() {
        MAIN_HANDLER.post(() -> {
            synchronized (LOCK) {
                if (sActiveController != null) {
                    sActiveController.getTransportControls().play();
                }
            }
        });
    }

    public static void pause() {
        MAIN_HANDLER.post(() -> {
            synchronized (LOCK) {
                if (sActiveController != null) {
                    sActiveController.getTransportControls().pause();
                }
            }
        });
    }

    public static void next() {
        skip(KeyEvent.KEYCODE_MEDIA_NEXT);
    }

    public static void previous() {
        skip(KeyEvent.KEYCODE_MEDIA_PREVIOUS);
    }

    // Apple Music is asked the way a headset button asks, which every player has to
    // answer; its transport controls have been reported to do nothing.
    private static void skip(int key) {
        MAIN_HANDLER.post(() -> {
            synchronized (LOCK) {
                if (sActiveController == null) return;
                if (APPLE_MUSIC.equals(sActiveController.getPackageName())
                        && sActiveController.dispatchMediaButtonEvent(new KeyEvent(KeyEvent.ACTION_DOWN, key))) {
                    sActiveController.dispatchMediaButtonEvent(new KeyEvent(KeyEvent.ACTION_UP, key));
                    return;
                }
                MediaController.TransportControls controls = sActiveController.getTransportControls();
                if (key == KeyEvent.KEYCODE_MEDIA_NEXT) controls.skipToNext();
                else controls.skipToPrevious();
            }
        });
    }

    public static void seekTo(long positionMs) {
        MAIN_HANDLER.post(() -> {
            synchronized (LOCK) {
                if (sActiveController != null) {
                    sActiveController.getTransportControls().seekTo(Math.max(0L, positionMs));
                }
            }
        });
    }

    public static double getVolume() {
        AudioManager am;
        synchronized (LOCK) {
            am = sAudioManager;
        }
        if (am == null) return 0.85;
        if (am.isVolumeFixed()) return -1.0;
        int max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        if (max <= 0) return 0.85;
        int cur = am.getStreamVolume(AudioManager.STREAM_MUSIC);
        return Math.max(0.0, Math.min(1.0, (double) cur / (double) max));
    }

    public static void setVolume(double fraction) {
        AudioManager am;
        synchronized (LOCK) {
            am = sAudioManager;
        }
        if (am == null) return;
        int max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        if (max <= 0) return;
        double clamped = Math.max(0.0, Math.min(1.0, fraction));
        int target = (int) Math.round(clamped * max);
        try {
            am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to set media volume", t);
        }
    }
}
