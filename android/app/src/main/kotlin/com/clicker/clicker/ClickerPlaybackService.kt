package com.clicker.clicker

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat

class ClickerPlaybackService : Service() {
    companion object {
        const val ACTION_UPDATE = "com.clicker.clicker.UPDATE_PLAYBACK"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BPM = "bpm"
        private const val ACTION_STOP = "com.clicker.clicker.STOP_PLAYBACK"
        private const val CHANNEL_ID = "clicker_playback"
        private const val NOTIFICATION_ID = 1

        var onStopAction: (() -> Unit)? = null
    }

    private lateinit var wakeLock: PowerManager.WakeLock

    override fun onCreate() {
        super.onCreate()
        val power = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Clicker:Playback")
        wakeLock.setReferenceCounted(false)

        val channel = NotificationChannel(
            CHANNEL_ID, "클리커 재생", NotificationManager.IMPORTANCE_LOW
        ).apply {
            setSound(null, null)
            enableVibration(false)
        }
        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
            .createNotificationChannel(channel)
    }

    @SuppressLint("WakelockTimeout")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                try {
                    onStopAction?.invoke()
                } finally {
                    stopPlayback()
                    stopSelf(startId)
                }
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                // 정지 직후 도착한 갱신 요청으로 재생을 다시 시작하지 않는다.
                if (!wakeLock.isHeld) {
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
            }
        }

        val title = intent?.getStringExtra(EXTRA_TITLE).orEmpty().ifBlank { "클리커" }
        val bpm = intent?.getDoubleExtra(EXTRA_BPM, 0.0) ?: 0.0
        startForeground(
            NOTIFICATION_ID,
            playbackNotification(title, bpm),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        )
        // 재생 길이에 제한이 없으므로 정지 또는 서비스 종료 시 직접 해제한다.
        if (!wakeLock.isHeld) wakeLock.acquire()
        return START_NOT_STICKY
    }

    private fun playbackNotification(title: String, bpm: Double): Notification {
        val pendingFlags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val stop = PendingIntent.getService(
            this, 0, Intent(this, ClickerPlaybackService::class.java).setAction(ACTION_STOP),
            pendingFlags
        )
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            pendingFlags
        )
        val tempo = bpm.toString().removeSuffix(".0")
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText("$tempo BPM")
            .setContentIntent(open)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .addAction(0, "정지", stop)
            .build()
    }

    private fun stopPlayback() {
        if (wakeLock.isHeld) wakeLock.release()
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    override fun onDestroy() {
        stopPlayback()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
