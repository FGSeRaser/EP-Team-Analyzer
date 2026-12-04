// E&P Team-Analyzer – Startbildschirm-Widgets. Das Bild zeichnet die App (lib/widget/startbild_widget.dart),
// hier wird es nur angezeigt. Antippen öffnet die App.
// Autor: FGSeRaser – https://github.com/FGSeRaser
package de.fgseraser.ep_team_analyzer

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.io.File

abstract class EpWidgetBasis(private val schluessel: String) : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val v = RemoteViews(context.packageName, R.layout.ep_widget)
            val pfad = widgetData.getString(schluessel, null)
            val bild = try {
                if (pfad != null && File(pfad).exists()) BitmapFactory.decodeFile(pfad) else null
            } catch (_: Exception) {
                null
            }
            if (bild != null) {
                v.setImageViewBitmap(R.id.ep_widget_bild, bild)
                v.setViewVisibility(R.id.ep_widget_bild, View.VISIBLE)
                v.setViewVisibility(R.id.ep_widget_leer, View.GONE)
            } else {
                v.setViewVisibility(R.id.ep_widget_bild, View.GONE)
                v.setViewVisibility(R.id.ep_widget_leer, View.VISIBLE)
            }
            v.setOnClickPendingIntent(R.id.ep_widget_wurzel, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java))
            appWidgetManager.updateAppWidget(id, v)
        }
    }
}

class EpWidgetBreit : EpWidgetBasis("bild_breit")

class EpWidgetKlein : EpWidgetBasis("bild_klein")
