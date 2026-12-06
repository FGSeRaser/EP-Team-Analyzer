// E&P Team-Analyzer – Overlay über Empires & Puzzles (Blase + verkleinerte App, wie ein Game-Booster)
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Ablauf: „Empires starten“ -> Blase einblenden -> Spiel starten.
// Blase antippen = unsere App klappt verkleinert über dem Spiel auf (unten),
// „Minimieren“ = wieder Blase.

import 'dart:ui' show PlatformDispatcher;

import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Paketname von Empires & Puzzles (Small Giant Games)
const empiresPaket = 'com.smallgiantgames.empires';

/// Größe der Blase (dp)
const blasenGroesse = 64;

/// Wird im Overlay-Prozess auf true gesetzt (andere Darstellung, keine Update-Dialoge)
bool imOverlay = false;

class OverlaySteuerung {
  /// Von der Blase gesetzt: klein in die Ecke (für den Scan) bzw. wieder aufklappen
  static Future<void> Function()? klein;
  static Future<void> Function()? aufklappen;
  static Future<bool> erlaubt() => FlutterOverlayWindow.isPermissionGranted();

  static Future<bool> erlauben() async => (await FlutterOverlayWindow.requestPermission()) ?? false;

  static Future<bool> aktiv() => FlutterOverlayWindow.isActive();

  /// Bildschirmgröße merken, damit das Overlay weiß, wie groß es aufklappen darf
  static Future<void> _groesseMerken() async {
    final v = PlatformDispatcher.instance.views.first;
    final p = await SharedPreferences.getInstance();
    await p.setDouble('overlay_bild_h', v.physicalSize.height / v.devicePixelRatio);
    await p.setDouble('overlay_bild_w', v.physicalSize.width / v.devicePixelRatio);
  }

  /// Blase einblenden (falls noch nicht da)
  static Future<void> blaseZeigen() async {
    if (await FlutterOverlayWindow.isActive()) return;
    await _groesseMerken();
    await FlutterOverlayWindow.showOverlay(
      height: blasenGroesse,
      width: blasenGroesse,
      alignment: OverlayAlignment.centerRight,
      flag: OverlayFlag.defaultFlag,
      enableDrag: true,
      positionGravity: PositionGravity.auto,
      overlayTitle: 'E&P Analyzer',
      overlayContent: 'Blase aktiv – antippen öffnet die App über dem Spiel',
      visibility: NotificationVisibility.visibilityPublic,
    );
  }

  static Future<void> schliessen() => FlutterOverlayWindow.closeOverlay();

  /// Empires & Puzzles starten (oder Play Store, falls nicht installiert)
  static Future<void> spielStarten() async {
    final intent = AndroidIntent(
      action: 'android.intent.action.MAIN',
      category: 'android.intent.category.LAUNCHER',
      package: empiresPaket,
      flags: [Flag.FLAG_ACTIVITY_NEW_TASK, Flag.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED],
    );
    try {
      if (await intent.canResolveActivity() ?? false) {
        await intent.launch();
        return;
      }
    } catch (_) {}
    await launchUrl(Uri.parse('https://play.google.com/store/apps/details?id=$empiresPaket'),
        mode: LaunchMode.externalApplication);
  }
}
