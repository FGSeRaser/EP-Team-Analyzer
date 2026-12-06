// E&P Team-Analyzer – Automatische Erkennung aus der Blase heraus
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Die Blase setzt den Schalter „scan_aktiv“. Der Spiel-Wächter (Bedienungshilfe)
// macht dann etwa jede Sekunde ein Bildschirmfoto nach cache/scan/bild.jpg.
// Hier wird jedes neue Foto ausgewertet, bis die Gegner sicher erkannt sind.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/sprache.dart';
import '../erkennung/erkennung.dart';
import '../erkennung/kartentext.dart';
import '../erkennung/screenshot.dart';

class ScanFehler implements Exception {
  final String text;
  const ScanFehler(this.text);
  @override
  String toString() => text;
}

/// Ein stabil erkanntes Bild
class ScanBild {
  final Screenshot shot;
  final ErkennungsErgebnis erg;
  final List<Treffer> beste;
  final List<TextZeile> texte;
  const ScanBild(this.shot, this.erg, this.beste, this.texte);
}

class AutoScan {
  /// Text für die kleine Blase während des Scans
  static final status = ValueNotifier<String>('');

  /// Läuft gerade ein Scan?
  static final aktiv = ValueNotifier<bool>(false);

  static bool _abbrechen = false;
  static void abbrechen() => _abbrechen = true;

  static Future<void> _schalter(bool an) async {
    final p = await SharedPreferences.getInstance();
    if (an) await p.remove('scan_fehler');
    await p.setBool('scan_aktiv', an);
  }

  /// Wartet, bis ein Gegnerteam (5 Helden) ruhig auf dem Bildschirm zu sehen ist
  static Future<ScanBild?> gegner({Duration max = const Duration(seconds: 75)}) async {
    _abbrechen = false;
    aktiv.value = true;
    status.value = tx('Öffne die Verteidigung des Gegners …', 'Open the enemy defense …');
    final ordner = Directory('${(await getTemporaryDirectory()).path}/scan');
    final datei = File('${ordner.path}/bild.jpg');
    try {
      if (await datei.exists()) await datei.delete();
    } catch (_) {}
    await _schalter(true);
    final ref = await ReferenzDaten.laden();
    final trainer = ref.trainer.toSet();
    final start = DateTime.now();
    DateTime? letztesBild;
    var bilder = 0;
    String? vorher;
    try {
      while (!_abbrechen) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final verstrichen = DateTime.now().difference(start);
        if (verstrichen > max) return null;
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        final fehler = prefs.getString('scan_fehler');
        if (fehler == 'android_alt') {
          throw ScanFehler(tx('Automatisch erkennen geht erst ab Android 11.', 'Auto-detect needs Android 11 or newer.'));
        }
        if (!await datei.exists()) {
          if (verstrichen > const Duration(seconds: 6)) {
            throw ScanFehler(fehler != null
                ? tx('Der Spiel-Wächter darf noch keine Bildschirmfotos machen. Bitte unter Einstellungen → Bedienungshilfen → E&P Analyzer einmal aus- und wieder einschalten.',
                    'The game watcher may not take screenshots yet. Please turn E&P Analyzer off and on again under Settings → Accessibility.')
                : tx('Der Spiel-Wächter ist nicht aktiv. Bitte unter Einstellungen → Bedienungshilfen → E&P Analyzer einschalten (Reiter „Empires“).',
                    'The game watcher is not active. Please enable E&P Analyzer under Settings → Accessibility ("Empires" tab).'));
          }
          continue;
        }
        final geaendert = await datei.lastModified();
        if (letztesBild != null && !geaendert.isAfter(letztesBild)) continue;
        letztesBild = geaendert;
        bilder++;

        // Kopie für die Texterkennung (das Original wird gleich überschrieben)
        final kopie = File('${ordner.path}/analyse_${bilder % 2}.jpg');
        final bytes = await datei.readAsBytes();
        await kopie.writeAsBytes(bytes, flush: true);
        final shot = await screenshotLaden(bytes, pfad: kopie.path);
        final erg = await erkennen(shot);
        final treffer = erg.treffer.where((t) => !trainer.contains(t.kandidaten.first.id)).toList()
          ..sort((a, b) => b.kandidaten.first.wert.compareTo(a.kandidaten.first.wert));
        final beste = treffer.take(5).toList()
          ..sort((a, b) {
            final z = a.zelle.zeile.compareTo(b.zelle.zeile);
            return z != 0 ? z : a.zelle.spalte.compareTo(b.zelle.spalte);
          });
        if (beste.isEmpty) {
          status.value = tx('Warte auf das Gegnerteam …', 'Waiting for the enemy team …');
          vorher = null;
          continue;
        }
        status.value = tx('${beste.length}/5 erkannt …', '${beste.length}/5 recognized …');
        final schluessel = beste.map((t) => t.kandidaten.first.id).join('|');
        // Erst übernehmen, wenn zwei Fotos hintereinander dasselbe Team zeigen (Bild ist ruhig)
        if (beste.length == 5 && schluessel == vorher) {
          status.value = tx('Lese Stärke und Level …', 'Reading power and level …');
          final texte = await textLesen(shot);
          return ScanBild(shot, erg, beste, texte);
        }
        vorher = schluessel;
      }
      return null;
    } finally {
      await _schalter(false);
      aktiv.value = false;
    }
  }
}
