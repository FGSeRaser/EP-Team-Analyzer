// E&P Team-Analyzer – Spiel-Wächter (Bedienungshilfe-Dienst)
// 1) blendet die Analyzer-Blase ein, sobald Empires & Puzzles geöffnet wird
// 2) macht NUR auf Wunsch (Schalter "scan_aktiv", gesetzt von der Blase) Bildschirmfotos,
//    damit die App Helden automatisch erkennt. Tippt nie etwas an, liest keine Fensterinhalte.
// Autor: FGSeRaser – https://github.com/FGSeRaser
package de.fgseraser.ep_team_analyzer

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Display
import android.view.accessibility.AccessibilityEvent
import io.flutter.FlutterInjector
import flutter.overlay.window.flutter_overlay_window.OverlayService
import flutter.overlay.window.flutter_overlay_window.WindowSetup
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class SpielWaechter : AccessibilityService(), SharedPreferences.OnSharedPreferenceChangeListener {
    private val handler = Handler(Looper.getMainLooper())
    private val arbeiter = Executors.newSingleThreadExecutor()
    private var prefs: SharedPreferences? = null
    private var scanBis = 0L
    private var laeuft = false

    override fun onServiceConnected() {
        super.onServiceConnected()
        prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).also {
            it.registerOnSharedPreferenceChangeListener(this)
            // Dienst-Version melden, damit die App weiß, dass Screenshots gehen
            it.edit().putLong("flutter.waechter_version", 2L).apply()
            if (it.getBoolean(SCAN_KEY, false)) scanStarten()
        }
    }

    override fun onDestroy() {
        prefs?.unregisterOnSharedPreferenceChangeListener(this)
        laeuft = false
        handler.removeCallbacksAndMessages(null)
        arbeiter.shutdownNow()
        super.onDestroy()
    }

    override fun onSharedPreferenceChanged(p: SharedPreferences?, key: String?) {
        if (p == null) return
        // Lebenszeichen der App: längere Scans (Sammlung) verlängern
        if (key == "flutter.scan_puls" && laeuft) {
            scanBis = System.currentTimeMillis() + MAX_DAUER_MS
            return
        }
        if (key != SCAN_KEY) return
        if (p.getBoolean(SCAN_KEY, false)) scanStarten() else laeuft = false
    }

    // ------------------------------------------------------------ Bildschirmfotos

    private fun scanStarten() {
        scanBis = System.currentTimeMillis() + MAX_DAUER_MS
        if (laeuft) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            prefs?.edit()?.putString("flutter.scan_fehler", "android_alt")?.apply()
            return
        }
        laeuft = true
        handler.post(::naechstesFoto)
    }

    private fun naechstesFoto() {
        if (!laeuft) return
        if (System.currentTimeMillis() > scanBis || prefs?.getBoolean(SCAN_KEY, false) != true) {
            laeuft = false
            prefs?.edit()?.putBoolean(SCAN_KEY, false)?.apply()
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        try {
            takeScreenshot(Display.DEFAULT_DISPLAY, arbeiter, object : TakeScreenshotCallback {
                override fun onSuccess(s: ScreenshotResult) {
                    try {
                        val hw = Bitmap.wrapHardwareBuffer(s.hardwareBuffer, s.colorSpace)
                        if (hw != null) speichern(hw)
                        s.hardwareBuffer.close()
                    } catch (_: Exception) {
                    }
                    handler.postDelayed(::naechstesFoto, ABSTAND_MS)
                }

                override fun onFailure(code: Int) {
                    prefs?.edit()?.putString("flutter.scan_fehler", "foto_$code")?.apply()
                    handler.postDelayed(::naechstesFoto, ABSTAND_MS)
                }
            })
        } catch (e: Exception) {
            prefs?.edit()?.putString("flutter.scan_fehler", "foto_${e.javaClass.simpleName}")?.apply()
            handler.postDelayed(::naechstesFoto, ABSTAND_MS)
        }
    }

    /// Als JPEG speichern (erst Temp-Datei, dann umbenennen – die App liest nie ein halbes Bild)
    private fun speichern(hw: Bitmap) {
        val bmp = hw.copy(Bitmap.Config.ARGB_8888, false)
        hw.recycle()
        val ordner = File(cacheDir, "scan").apply { mkdirs() }
        val tmp = File(ordner, "bild.tmp")
        FileOutputStream(tmp).use { bmp.compress(Bitmap.CompressFormat.JPEG, 92, it) }
        bmp.recycle()
        tmp.renameTo(File(ordner, "bild.jpg"))
    }

    // ------------------------------------------------------------ Blase mit dem Spiel starten

    override fun onAccessibilityEvent(e: AccessibilityEvent?) {
        if (e == null || e.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        if (e.packageName?.toString() != SPIEL) return
        // Schalter in der App (Reiter „Empires“)
        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        if (!prefs.getBoolean("flutter.blase_auto", true)) return
        if (!Settings.canDrawOverlays(this) || OverlayService.isRunning) return
        try {
            // Läuft die App noch gar nicht, muss Flutter erst geladen werden
            val loader = FlutterInjector.instance().flutterLoader()
            if (!loader.initialized()) {
                loader.startInitialization(applicationContext)
                loader.ensureInitializationComplete(applicationContext, null)
            }
            val w = WindowSetup.getInstance()
            w.setWidth(64)
            w.setHeight(64)
            w.setEnableDrag(true)
            w.setGravityFromAlignment("centerRight")
            w.setFlag("defaultFlag")
            w.setPositionGravity("auto")
            w.setOverlayTitle("E&P Analyzer")
            w.setOverlayContent("Blase aktiv – antippen öffnet die App über dem Spiel")
            w.setNotificationVisibility("visibilityPublic")
            startService(Intent(this, OverlayService::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {
        }
    }

    override fun onInterrupt() {}

    companion object {
        const val SPIEL = "com.smallgiantgames.empires"
        const val SCAN_KEY = "flutter.scan_aktiv"
        const val ABSTAND_MS = 700L
        const val MAX_DAUER_MS = 90_000L
    }
}
