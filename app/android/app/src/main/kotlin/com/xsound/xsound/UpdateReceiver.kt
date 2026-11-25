package com.xsound.xsound

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat

/**
 * Se ejecuta cuando Android termina de reemplazar XSOUND por la versión nueva.
 *
 * Intenta volver a abrir la app para que la actualización se sienta como un
 * reinicio. Android 10+ puede bloquear el arranque en segundo plano, así que
 * si falla deja una notificación para abrirla con un toque.
 */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != Intent.ACTION_MY_PACKAGE_REPLACED) return

        val launch = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        try {
            context.startActivity(launch)
            return
        } catch (_: Exception) {
            // El sistema puede impedir abrir actividades desde segundo plano.
        }

        try {
            val manager = context.getSystemService(
                Context.NOTIFICATION_SERVICE,
            ) as NotificationManager
            val channelId = "com.xsound.updates"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        channelId,
                        "Actualizaciones de XSOUND",
                        NotificationManager.IMPORTANCE_HIGH,
                    ),
                )
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_IMMUTABLE
                } else {
                    0
                }
            val pending = PendingIntent.getActivity(
                context,
                1303,
                launch,
                flags,
            )
            val notification = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(R.drawable.xsound_notification)
                .setContentTitle("XSOUND actualizado")
                .setContentText("Toca para abrir la versión nueva.")
                .setAutoCancel(true)
                .setContentIntent(pending)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .build()
            manager.notify(1303, notification)
        } catch (_: Exception) {
        }
    }
}
