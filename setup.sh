#!/bin/bash
set -e

mkdir -p .
cat > settings.gradle.kts <<'FIN_ARCHIVO'
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "MCClicker"
include(":app")
FIN_ARCHIVO

mkdir -p .
cat > build.gradle.kts <<'FIN_ARCHIVO'
plugins {
    id("com.android.application") version "8.5.2" apply false
    id("org.jetbrains.kotlin.android") version "1.9.24" apply false
}
FIN_ARCHIVO

mkdir -p app
cat > app/build.gradle.kts <<'FIN_ARCHIVO'
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.mcclicker"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.mcclicker"
        minSdk = 24
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}
FIN_ARCHIVO

mkdir -p app/src/main
cat > app/src/main/AndroidManifest.xml <<'FIN_ARCHIVO'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <application
        android:label="MC AutoClicker"
        android:theme="@android:style/Theme.DeviceDefault.Light.NoActionBar">

        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

        <service
            android:name=".ClickerService"
            android:exported="true"
            android:label="MC AutoClicker"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data
                android:name="android.accessibilityservice"
                android:resource="@xml/accessibility_service_config" />
        </service>
    </application>
</manifest>
FIN_ARCHIVO

mkdir -p app/src/main/res/xml
cat > app/src/main/res/xml/accessibility_service_config.xml <<'FIN_ARCHIVO'
<?xml version="1.0" encoding="utf-8"?>
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:accessibilityEventTypes="typeWindowStateChanged"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:canPerformGestures="true"
    android:description="@string/service_desc"
    android:notificationTimeout="100" />
FIN_ARCHIVO

mkdir -p app/src/main/java/com/mcclicker
cat > app/src/main/java/com/mcclicker/ClickerService.kt <<'FIN_ARCHIVO'
package com.mcclicker

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Color
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Servicio de accesibilidad que dibuja dos cosas encima de cualquier app:
 *  - Un panel flotante (▶ / ⏸, velocidad, modo, cerrar) que se arrastra con ✥
 *  - Una mira roja que arrastras sobre el botón de "colocar" de Minecraft
 * Al encender, toca ese punto una y otra vez. Como son toques independientes,
 * puedes seguir moviéndote con el joystick con tu otro dedo.
 */
class ClickerService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: ClickerService? = null
    }

    private lateinit var wm: WindowManager
    private val handler = Handler(Looper.getMainLooper())

    private var panel: View? = null
    private var marker: View? = null
    private lateinit var panelLp: WindowManager.LayoutParams
    private lateinit var markerLp: WindowManager.LayoutParams

    private lateinit var playBtn: TextView
    private lateinit var cpsLabel: TextView
    private lateinit var modeBtn: TextView

    private var running = false
    private var holdMode = false
    private var intervalMs = 100L
    private val steps = longArrayOf(1, 10, 100, 1000)
    private var stepIdx = 1
    private lateinit var stepBtn: TextView

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        showUi()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        hideUi()
        instance = null
        return super.onUnbind(intent)
    }

    // ---------- UI ----------

    fun showUi() {
        if (panel != null) return
        buildMarker()
        buildPanel()
    }

    fun hideUi() {
        stopClicking()
        try { marker?.let { wm.removeView(it) } } catch (_: Exception) {}
        try { panel?.let { wm.removeView(it) } } catch (_: Exception) {}
        marker = null
        panel = null
    }

    private fun overlayParams(w: Int, h: Int) = WindowManager.LayoutParams(
        w, h,
        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
        PixelFormat.TRANSLUCENT
    ).apply { gravity = Gravity.TOP or Gravity.START }

    private fun buildMarker() {
        val size = dp(64)
        val tv = TextView(this).apply {
            text = "✛"
            textSize = 22f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#55FF3B30"))
                setStroke(dp(3), Color.parseColor("#FFFF3B30"))
            }
        }
        val dm = resources.displayMetrics
        markerLp = overlayParams(size, size).apply {
            x = dm.widthPixels * 3 / 4
            y = dm.heightPixels / 2
        }
        makeDraggable(tv, tv, markerLp)
        wm.addView(tv, markerLp)
        marker = tv
    }

    private fun buildPanel() {
        fun btn(label: String, size: Float = 18f, onClick: () -> Unit) = TextView(this).apply {
            text = label
            textSize = size
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(6), dp(12), dp(6))
            setOnClickListener { onClick() }
        }

        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(4), dp(6), dp(4))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#E6202028"))
                cornerRadius = dp(14).toFloat()
            }
        }

        val handle = btn("✥") {}
        playBtn = btn("▶") { toggle() }
        val minus = btn("−") { setIntervalMs(intervalMs - steps[stepIdx]) }
        cpsLabel = TextView(this).apply {
            text = fmt(intervalMs)
            textSize = 13f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            minWidth = dp(52)
        }
        val plus = btn("+") { setIntervalMs(intervalMs + steps[stepIdx]) }
        stepBtn = btn("±10ms", 12f) {
            stepIdx = (stepIdx + 1) % steps.size
            stepBtn.text = "±" + fmt(steps[stepIdx])
        }
        modeBtn = btn("Tap", 13f) { toggleMode() }
        val close = btn("✕") { hideUi() }.apply { setTextColor(Color.parseColor("#FF6B6B")) }

        listOf(handle, playBtn, minus, cpsLabel, plus, stepBtn, modeBtn, close).forEach { row.addView(it) }

        panelLp = overlayParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT
        ).apply { x = dp(16); y = dp(16) }

        makeDraggable(handle, row, panelLp)
        wm.addView(row, panelLp)
        panel = row
    }

    private fun makeDraggable(handle: View, target: View, lp: WindowManager.LayoutParams) {
        var startX = 0
        var startY = 0
        var touchX = 0f
        var touchY = 0f
        handle.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    startX = lp.x; startY = lp.y
                    touchX = e.rawX; touchY = e.rawY
                }
                MotionEvent.ACTION_MOVE -> {
                    lp.x = startX + (e.rawX - touchX).toInt()
                    lp.y = startY + (e.rawY - touchY).toInt()
                    try { wm.updateViewLayout(target, lp) } catch (_: Exception) {}
                }
            }
            true
        }
    }

    // ---------- Control ----------

    private fun fmt(ms: Long) =
        if (ms >= 1000) "%.2fs".format(ms / 1000.0).replace(".00s", "s") else "${ms}ms"

    /** Intervalo entre toques, de 1 ms a 60 s. */
    fun setIntervalMs(v: Long) {
        intervalMs = v.coerceIn(1L, 60000L)
        if (panel != null) cpsLabel.text = fmt(intervalMs)
    }

    fun getIntervalMs() = intervalMs

    private fun toggle() {
        if (running) stopClicking() else startClicking()
    }

    private fun toggleMode() {
        val wasRunning = running
        stopClicking()
        holdMode = !holdMode
        modeBtn.text = if (holdMode) "Hold" else "Tap"
        if (wasRunning) startClicking()
    }

    private fun startClicking() {
        if (marker == null) return
        running = true
        playBtn.text = "⏸"
        setMarkerTouchable(false) // para que los toques pasen al juego
        if (holdMode) holdLoop() else handler.post(tick)
    }

    private fun stopClicking() {
        running = false
        handler.removeCallbacks(tick)
        if (panel != null) {
            playBtn.text = "▶"
            setMarkerTouchable(true) // se puede volver a mover la mira
        }
    }

    private fun setMarkerTouchable(touchable: Boolean) {
        val m = marker ?: return
        markerLp.flags = if (touchable)
            markerLp.flags and WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE.inv()
        else
            markerLp.flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        try { wm.updateViewLayout(m, markerLp) } catch (_: Exception) {}
    }

    // ---------- Toques ----------

    private val tick = object : Runnable {
        override fun run() {
            if (!running || holdMode) return
            dispatchGesture(gesture((intervalMs / 2).coerceIn(1L, 20L)), null, null)
            handler.postDelayed(this, intervalMs)
        }
    }

    private fun holdLoop() {
        if (!running || !holdMode) return
        dispatchGesture(gesture(800), object : GestureResultCallback() {
            override fun onCompleted(gestureDescription: GestureDescription?) {
                handler.post { holdLoop() }
            }

            override fun onCancelled(gestureDescription: GestureDescription?) {
                handler.postDelayed({ holdLoop() }, 50)
            }
        }, null)
    }

    private fun gesture(durationMs: Long): GestureDescription {
        val m = marker
        val loc = IntArray(2)
        m?.getLocationOnScreen(loc)
        val x = loc[0] + (m?.width ?: 0) / 2f
        val y = loc[1] + (m?.height ?: 0) / 2f
        val path = Path().apply { moveTo(x, y) }
        return GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, durationMs))
            .build()
    }
}
FIN_ARCHIVO

mkdir -p app/src/main/java/com/mcclicker
cat > app/src/main/java/com/mcclicker/MainActivity.kt <<'FIN_ARCHIVO'
package com.mcclicker

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.text.InputType
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

class MainActivity : Activity() {

    private lateinit var status: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val d = resources.displayMetrics.density
        fun px(v: Int) = (v * d).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(20), px(32), px(20), px(24))
        }

        root.addView(TextView(this).apply {
            text = "MC AutoClicker"
            textSize = 26f
            setTextColor(Color.BLACK)
        })

        status = TextView(this).apply {
            textSize = 15f
            setPadding(0, px(8), 0, px(16))
        }
        root.addView(status)

        root.addView(TextView(this).apply {
            text = "Cómo usarlo:\n\n" +
                "1. Toca el botón de abajo y activa \"MC AutoClicker\" en Accesibilidad.\n\n" +
                "2. Aparece un panel flotante y una mira roja ✛. Arrastra la mira encima del botón de COLOCAR de Minecraft.\n\n" +
                "3. Pulsa ▶ para empezar. Con ⏸ paras.\n\n" +
                "• ✥ mueve el panel · − / + cambian el intervalo; el botón ±ms cambia el paso (1 ms, 10 ms, 100 ms, 1 s)\n" +
                "• Tap = toques rápidos · Hold = deja el dedo \"presionado\"\n" +
                "• Con el autoclicker encendido la mira no se puede mover; páusalo para recolocarla.\n" +
                "• Puedes caminar con el joystick mientras pone bloques.\n\n" +
                "Si el interruptor de Accesibilidad sale gris (Android 13+): Ajustes → Apps → MC AutoClicker → ⋮ (arriba a la derecha) → \"Permitir ajustes restringidos\"."
            textSize = 15f
            setTextColor(Color.DKGRAY)
        })

        root.addView(TextView(this).apply {
            text = "Intervalo entre toques (milisegundos). 1000 = 1 segundo. Mínimo 1."
            textSize = 15f
            setTextColor(Color.BLACK)
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(20) })
        val input = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_NUMBER
            setText((ClickerService.instance?.getIntervalMs() ?: 100L).toString())
            hint = "ms"
        }
        root.addView(input)
        root.addView(Button(this).apply {
            text = "Aplicar intervalo"
            setOnClickListener {
                val v = input.text.toString().toLongOrNull()
                val s = ClickerService.instance
                if (v == null) {
                    Toast.makeText(this@MainActivity, "Escribe un número", Toast.LENGTH_SHORT).show()
                } else if (s == null) {
                    Toast.makeText(this@MainActivity, "Primero activa el servicio", Toast.LENGTH_LONG).show()
                } else {
                    s.setIntervalMs(v)
                    Toast.makeText(this@MainActivity, "Intervalo: ${s.getIntervalMs()} ms", Toast.LENGTH_SHORT).show()
                }
            }
        })

        root.addView(Button(this).apply {
            text = "1. Abrir ajustes de Accesibilidad"
            setOnClickListener { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(20) })

        root.addView(Button(this).apply {
            text = "2. Mostrar panel flotante"
            setOnClickListener {
                val s = ClickerService.instance
                if (s == null) {
                    Toast.makeText(
                        this@MainActivity,
                        "Primero activa el servicio en Accesibilidad",
                        Toast.LENGTH_LONG
                    ).show()
                } else {
                    s.showUi()
                }
            }
        })

        setContentView(ScrollView(this).apply { addView(root) })
    }

    override fun onResume() {
        super.onResume()
        val on = ClickerService.instance != null
        status.text = if (on) "● Servicio ACTIVO" else "● Servicio apagado"
        status.setTextColor(if (on) Color.parseColor("#2E8B4A") else Color.parseColor("#B03030"))
    }
}
FIN_ARCHIVO

mkdir -p app/src/main/res/values
cat > app/src/main/res/values/strings.xml <<'FIN_ARCHIVO'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="service_desc">Toca la pantalla automaticamente en el punto que elijas para colocar bloques rapido. Solo hace toques; no lee tu pantalla.</string>
</resources>
FIN_ARCHIVO

test -f app/src/main/java/com/mcclicker/MainActivity.kt && echo "Archivos creados OK"
