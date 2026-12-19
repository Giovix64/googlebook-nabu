package com.gbos.cast;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;

/**
 * Foreground service of type mediaProjection: Android only hands out the screen capture to a service in the
 * foreground. It turns the consent into a MediaProjection, starts the connection and keeps the notification
 * ("Casting to …", Stop) in step with {@link Cast}.
 */
public class CastService extends Service implements Cast.Listener {
    static final String ACTION_STOP = "com.gbos.cast.STOP";
    private static final String CH = "cast";
    private static final int ID = 7236;
    private Cast cast;

    @Override public IBinder onBind(Intent i) { return null; }

    @Override public int onStartCommand(Intent i, int flags, int startId) {
        cast = Cast.get(this);
        if (i == null || ACTION_STOP.equals(i.getAction())) {
            if (cast.active()) cast.stop(getString(R.string.stopped), false);
            stopSelf();
            return START_NOT_STICKY;
        }
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel(CH, getString(R.string.notif_channel), NotificationManager.IMPORTANCE_LOW));
        startForeground(ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
        cast.listen(this);
        MediaProjection mp;
        try {
            mp = getSystemService(MediaProjectionManager.class)
                    .getMediaProjection(i.getIntExtra("code", 0), i.getParcelableExtra("data", Intent.class));
        } catch (Exception e) {
            mp = null;
        }
        if (mp == null) {
            cast.stop(getString(R.string.err_capture), true);
            stopSelf();
            return START_NOT_STICKY;
        }
        mp.registerCallback(new MediaProjection.Callback() {
            @Override public void onStop() {
                if (cast.active()) cast.stop(getString(R.string.stopped_sharing), false);
            }
        }, new Handler(Looper.getMainLooper()));
        cast.connect(i.getStringExtra("addr"), i.getStringExtra("name"), mp);
        return START_NOT_STICKY;
    }

    @Override public void changed() {
        if (!cast.active()) return;
        getSystemService(NotificationManager.class).notify(ID, notification());
    }

    private Notification notification() {
        Cast c = Cast.get(this);
        String title = c.state == Cast.CASTING ? getString(R.string.casting_to, c.target)
                : getString(R.string.connecting_to, c.target);
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, CastActivity.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        PendingIntent stop = PendingIntent.getService(this, 1, new Intent(this, CastService.class).setAction(ACTION_STOP),
                PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this, CH)
                .setSmallIcon(R.drawable.ic_cast)
                .setContentTitle(title)
                .setContentText(c.detail.isEmpty() ? getString(R.string.app_name) : c.detail)
                .setContentIntent(open)
                .setOngoing(true)
                .setCategory(Notification.CATEGORY_SERVICE)
                .addAction(new Notification.Action.Builder(null, getString(R.string.stop), stop).build())
                .build();
    }

    @Override public void onDestroy() {
        if (cast != null) {
            cast.unlisten(this);
            if (cast.active()) cast.stop(getString(R.string.stopped), false);
        }
        super.onDestroy();
    }
}
