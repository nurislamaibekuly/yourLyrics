package com.nurislamaibekuly.yourlyrics;

import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

public class MediaNotificationListener extends NotificationListenerService {
    @Override
    public void onListenerConnected() {
        super.onListenerConnected();
        MediaSessionBridge.onListenerConnected(getApplicationContext());
    }

    @Override
    public void onListenerDisconnected() {
        super.onListenerDisconnected();
        MediaSessionBridge.onListenerDisconnected();
    }

    @Override
    public void onNotificationPosted(StatusBarNotification sbn) {
        // Active media sessions are tracked via MediaSessionManager.
    }

    @Override
    public void onNotificationRemoved(StatusBarNotification sbn) {
        // Active media sessions are tracked via MediaSessionManager.
    }
}
