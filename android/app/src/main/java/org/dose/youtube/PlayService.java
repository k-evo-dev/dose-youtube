package org.dose.youtube;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;

/** Garde Dose éveillée quand une vidéo continue hors de l'appli. */
public class PlayService extends Service {
    private static final String CHANNEL = "lecture";

    @Override
    public int onStartCommand(Intent intent, int flags, int id) {
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL, "Lecture en arrière-plan", NotificationManager.IMPORTANCE_LOW));
        Notification note = new Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_play)
            .setContentTitle("Ta vidéo continue")
            .setContentText("Touche pour revenir dans Dose")
            .setContentIntent(PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE))
            .setOngoing(true)
            .build();
        if (Build.VERSION.SDK_INT >= 29) startForeground(1, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
        else startForeground(1, note);
        return START_NOT_STICKY;
    }

    @Override
    public void onTaskRemoved(Intent intent) { stopSelf(); }

    @Override
    public IBinder onBind(Intent intent) { return null; }
}
