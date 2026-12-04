// E&P Team-Analyzer – blendet die Analyzer-Blase ein, sobald Empires & Puzzles geöffnet wird.
// Bedienungshilfe-Dienst: bekommt NUR mit, welche App gerade vorne ist (nur für Empires & Puzzles,
// siehe res/xml/spiel_waechter.xml) – liest keine Inhalte, tippt nichts an.
// Autor: FGSeRaser – https://github.com/FGSeRaser
package de.fgseraser.ep_team_analyzer

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import io.flutter.FlutterInjector
import flutter.overlay.window.flutter_overlay_window.OverlayService
import flutter.overlay.window.flutter_overlay_window.WindowSetup

class SpielWaechter : AccessibilityService() {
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
    }
}
