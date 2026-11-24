package com.xsound.xsound

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper

/**
 * Actividad invisible que cambia el icono de la app sin dejar al usuario en
 * el escritorio.
 *
 * Android cierra la tarea abierta por un `activity-alias` en cuanto ese alias
 * se desactiva. Por eso el cambio no se hace desde la pantalla principal:
 * esta actividad se abre en su propia tarea, desactiva el alias anterior
 * (la tarea vieja se cierra detrás) y abre la app otra vez por el alias nuevo.
 * Como aquí hay una ventana visible, el sistema permite abrir la actividad.
 */
class IconSwapActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getStringExtra("id") ?: "classic"
        IconSwitcher.swap(this, id)
    }
}

internal object IconSwitcher {

    private val aliases = mapOf(
        "classic" to "IconClassic",
        "neon" to "IconNeon",
        "aurora" to "IconAurora",
        "gold" to "IconGold",
        "ice" to "IconIce",
        "ruby" to "IconRuby",
    )

    fun aliasFor(id: String): String = aliases[id] ?: aliases.getValue("classic")

    /** Alias que está activo ahora mismo (el que dibuja el lanzador). */
    fun activeAlias(context: Context): String? {
        val pkg = context.packageName
        for (alias in aliases.values) {
            val state = context.packageManager.getComponentEnabledSetting(
                ComponentName(pkg, "$pkg.$alias"),
            )
            val enabled = state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && alias == "IconClassic")
            if (enabled) return alias
        }
        return null
    }

    /** `true` si ese alias ya es el que está puesto: no hay que reiniciar nada. */
    fun isChosen(context: Context, id: String): Boolean =
        activeAlias(context) == aliasFor(id)

    fun swap(activity: Activity, id: String) {
        val chosen = aliasFor(id)
        val pm = activity.packageManager
        val pkg = activity.packageName
        val chosenComponent = ComponentName(pkg, "$pkg.$chosen")

        try {
            // 1. Activamos el alias nuevo.
            pm.setComponentEnabledSetting(
                chosenComponent,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )

            // 2. Abrimos la app en una tarea NUEVA que apunta a MainActivity
            //    (esa clase nunca se desactiva, así que no la van a cerrar).
            //    Con MULTIPLE_TASK Android no reutiliza la tarea del alias
            //    anterior, que es justo la que se va a cerrar.
            activity.startActivity(
                Intent(activity, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
                },
            )

            // 3. Desactivamos los demás alias. La tarea anterior se cierra
            //    detrás de la nueva, sin que el usuario vea el escritorio.
            for (alias in aliases.values) {
                if (alias == chosen) continue
                pm.setComponentEnabledSetting(
                    ComponentName(pkg, "$pkg.$alias"),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }

            activity.getSharedPreferences("xsound", Context.MODE_PRIVATE)
                .edit()
                .putString("icon_variant", chosen)
                .apply()

            Handler(Looper.getMainLooper()).postDelayed({
                activity.finish()
            }, 250)
        } catch (_: Exception) {
            activity.finish()
        }
    }
}
