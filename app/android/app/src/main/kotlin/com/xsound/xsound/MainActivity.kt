package com.xsound.xsound

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import java.io.File
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * MainActivity de XSOUND.
 *
 * - audio_service necesita esta actividad para los controles del reproductor
 *   en la notificación y la pantalla de bloqueo.
 * - Canal de permisos: pide POST_NOTIFICATIONS en Android 13+.
 * - Canal de audio: fuerza la salida por el altavoz o vuelve a la normal.
 * - Canal de iconos: activa el alias de la variante elegida de la X.
 */
class MainActivity : AudioServiceActivity() {

    private val permissionsChannel = "xsound/permissions"
    private val audioChannel = "xsound/audio"
    private val iconChannel = "xsound/icon"
    private val updateChannel = "xsound/update"
    private val notificationRequestCode = 1201
    private val updateNotificationId = 1302
    private val updateChannelId = "com.xsound.updates"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, permissionsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestNotifications" -> result.success(requestNotifications())
                    "notificationsGranted" -> result.success(notificationsGranted())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSpeaker" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        result.success(setSpeaker(on))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, iconChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIcon" -> {
                        val id = call.argument<String>("id") ?: "classic"
                        result.success(setIcon(id))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updateChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "apkSize" -> result.success(apkSize())
                    "showUpdate" -> {
                        val title = call.argument<String>("title") ?: "XSOUND"
                        val body = call.argument<String>("body") ?: ""
                        result.success(showUpdateNotification(title, body))
                    }
                    "canInstall" -> result.success(canInstallPackages())
                    "installSettings" -> result.success(openInstallSettings())
                    "installApk" -> {
                        val path = call.argument<String>("path") ?: ""
                        result.success(installApk(path))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Tamaño del APK instalado; se compara con el publicado en la web. */
    private fun apkSize(): Long = try {
        File(applicationInfo.sourceDir).length()
    } catch (_: Exception) {
        0L
    }

    /** Android 8+ pide permiso por app para instalar APKs descargados. */
    private fun canInstallPackages(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    } catch (_: Exception) {
        false
    }

    /** Abre la pantalla del sistema para permitir instalar apps desde XSOUND. */
    private fun openInstallSettings(): Boolean = try {
        if (canInstallPackages()) {
            true
        } else {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        }
    } catch (_: Exception) {
        false
    }

    /**
     * Abre el instalador de Android con el APK descargado.
     *
     * Android no permite instalar en silencio a una app normal: el sistema
     * muestra su pantalla de confirmación. Tras instalar, UpdateReceiver
     * vuelve a abrir XSOUND sola (o deja un aviso si Android lo bloquea).
     */
    private fun installApk(path: String): String {
        return try {
            val file = File(path)
            if (!file.exists() || file.length() <= 0) return "missing"
            if (!canInstallPackages()) {
                openInstallSettings()
                return "permission"
            }
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            "started"
        } catch (_: Exception) {
            "error"
        }
    }

    /**
     * Aviso en la bandeja de Android cuando hay una versión nueva. No es push:
     * la app lo publica al detectar un `build` mayor en version.json.
     */
    private fun showUpdateNotification(title: String, body: String): Boolean {
        if (!notificationsGranted()) return false
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                updateChannelId,
                "Actualizaciones de XSOUND",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Avisos de nuevas versiones de XSOUND"
            }
            manager.createNotificationChannel(channel)
        }
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
        val pending = PendingIntent.getActivity(this, 1301, intent, flags)
        val notification = NotificationCompat.Builder(this, updateChannelId)
            .setSmallIcon(R.drawable.xsound_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pending)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .build()
        manager.notify(updateNotificationId, notification)
        return true
    }

    /**
     * La barra de estado queda visible y translúcida (no un velo verde sobre
     * el blur): se puede deslizar hacia abajo para abrir los ajustes rápidos
     * con un solo gesto. La barra de navegación sigue oculta porque la app
     * dibuja la suya propia.
     */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) return
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowInsetsControllerCompat(window, window.decorView).apply {
            show(WindowInsetsCompat.Type.statusBars())
            hide(WindowInsetsCompat.Type.navigationBars())
            systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
    }

    private fun notificationsGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    /** Devuelve true si ya estaba concedido; si no, abre el dialogo del sistema. */
    private fun requestNotifications(): Boolean {
        if (notificationsGranted()) return true
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notificationRequestCode,
        )
        return false
    }

    /**
     * El altavoz se fuerza con el modo de comunicación (es lo único que
     * respeta Android para elegir salida sin cambiar de reproductor).
     * Al desactivarlo volvemos al modo normal: auriculares, Bluetooth o el
     * altavoz que el sistema considere.
     */
    private fun setSpeaker(on: Boolean): Boolean {
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (on) {
                    am.mode = AudioManager.MODE_IN_COMMUNICATION
                    val speaker = am.availableCommunicationDevices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                    }
                    if (speaker != null) am.setCommunicationDevice(speaker)
                } else {
                    am.clearCommunicationDevice()
                    am.mode = AudioManager.MODE_NORMAL
                }
            } else {
                @Suppress("DEPRECATION")
                if (on) {
                    am.mode = AudioManager.MODE_IN_COMMUNICATION
                    @Suppress("DEPRECATION")
                    am.isSpeakerphoneOn = true
                } else {
                    @Suppress("DEPRECATION")
                    am.isSpeakerphoneOn = false
                    am.mode = AudioManager.MODE_NORMAL
                }
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Android cierra la tarea abierta por un alias en cuanto ese alias se
     * desactiva, así que el cambio se hace desde [IconSwapActivity]: una
     * actividad transparente que queda visible mientras se intercambian los
     * alias y vuelve a abrir la app con el icono nuevo.
     */
    private fun setIcon(id: String): Boolean {
        return try {
            // Al arrancar, la app vuelve a pedir su icono guardado. Si ya está
            // puesto no hacemos nada (si no, se reiniciaría en bucle).
            if (IconSwitcher.isChosen(this, id)) return true
            startActivity(
                Intent(this, IconSwapActivity::class.java).apply {
                    putExtra("id", id)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
            true
        } catch (e: Exception) {
            false
        }
    }
}
