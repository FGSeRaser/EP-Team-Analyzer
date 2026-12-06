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

  /// Nur diese Reihen übernehmen (die anderen waren schon auf dem vorigen Bild)
  final Set<int>? nurZeilen;
  const ScanBild(this.shot, this.erg, this.beste, this.texte, {this.nurZeilen});
}

/// Reihen eines Bildes als Liste von Helden-IDs (von oben nach unten, links nach rechts)
List<List<String>> _reihen(List<Treffer> t) {
  final m = <int, List<Treffer>>{};
  for (final x in t) {
    m.putIfAbsent(x.zelle.zeile, () => []).add(x);
  }
  final keys = m.keys.toList()..sort();
  return [
    for (final k in keys) (m[k]!..sort((a, b) => a.zelle.spalte.compareTo(b.zelle.spalte))).map((x) => x.kandidaten.first.id).toList(),
  ];
}

/// Wie viele Reihen am Anfang von [neu] waren schon am Ende von [alt] zu sehen?
int ueberlappung(List<List<String>> alt, List<List<String>> neu) {
  bool gleich(List<String> a, List<String> b) => a.length == b.length && List.generate(a.length, (i) => a[i] == b[i]).every((x) => x);
  for (var k = alt.length < neu.length ? alt.length : neu.length; k >= 1; k--) {
    var passt = true;
    for (var i = 0; i < k; i++) {
      if (!gleich(alt[alt.length - k + i], neu[i])) {
        passt = false;
        break;
      }
    }
    if (passt) return k;
  }
  return 0;
}

class AutoScan {
  /// Text für die kleine Blase während des Scans
  static final status = ValueNotifier<String>('');

  /// Läuft gerade ein Scan?
  static final aktiv = ValueNotifier<bool>(false);

  /// Zähler im Punkt (Sammlungs-Scan), null = keiner
  static final zahl = ValueNotifier<int?>(null);

  /// Was beim letzten Scan passiert ist (für Fehlersuche) und das letzte Foto
  static String diagnose = '';
  static String? letztesFoto;
  static int _maxHelden = 0;
  static bool _schwarz = false;

  static bool _abbrechen = false;

  static String _codeText(String c) => switch (c) {
        'foto_1' => tx(' (Android-interner Fehler)', ' (internal Android error)'),
        'foto_2' => tx(' (Dienst hat kein Foto-Recht – in den Bedienungshilfen aus- und einschalten)', ' (service lacks screenshot right – toggle it in accessibility)'),
        'foto_3' => tx(' (zu schnell hintereinander)', ' (too fast)'),
        'foto_6' => tx(' (geschütztes Fenster – System/App blockiert Fotos)', ' (secure window – screenshots blocked)'),
        'android_alt' => tx(' (Android zu alt)', ' (Android too old)'),
        _ => '',
      };

  /// Foto merken und prüfen, ob es (fast) schwarz ist – dann blockiert System oder Spiel die Fotos
  static Future<void> _merken(Directory ordner, List<int> bytes, Screenshot shot) async {
    final f = File('${ordner.path}/letztes.jpg');
    await f.writeAsBytes(bytes, flush: true);
    letztesFoto = f.path;
    final px = shot.bild.rgba;
    var summe = 0, n = 0;
    for (var i = 0; i < px.length; i += 4 * 97) {
      summe += px[i] + px[i + 1] + px[i + 2];
      n++;
    }
    _schwarz = n > 0 && summe / (n * 3) < 8;
  }

  static Future<void> _diagnose(int fotos, String? zusatz) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final code = p.getString('scan_fehler');
    diagnose = [
      tx('Fotos: $fotos', 'Photos: $fotos'),
      tx('meiste Helden auf einem Foto: $_maxHelden', 'most heroes on one photo: $_maxHelden'),
      if (_schwarz) tx('Foto ist schwarz – Bildschirmfotos werden blockiert', 'photo is black – screenshots are blocked'),
      if (code != null) tx('Fehlercode: $code${_codeText(code)}', 'error code: $code${_codeText(code)}'),
      if (zusatz != null) zusatz,
    ].join(' · ');
  }
  static void abbrechen() => _abbrechen = true;

  static Future<void> _schalter(bool an) async {
    final p = await SharedPreferences.getInstance();
    if (an) await p.remove('scan_fehler');
    await p.setBool('scan_aktiv', an);
  }

  /// Wartet, bis ein Gegnerteam (5 Helden) ruhig auf dem Bildschirm zu sehen ist
  static Future<ScanBild?> gegner({Duration max = const Duration(seconds: 75)}) async {
    _abbrechen = false;
    _maxHelden = 0;
    _schwarz = false;
    letztesFoto = null;
    diagnose = '';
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
        await _merken(ordner, bytes, shot);
        final erg = await erkennen(shot);
        final treffer = erg.treffer.where((t) => !trainer.contains(t.kandidaten.first.id)).toList()
          ..sort((a, b) => b.kandidaten.first.wert.compareTo(a.kandidaten.first.wert));
        if (treffer.length > _maxHelden) _maxHelden = treffer.length;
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
      await _diagnose(bilder, null);
      aktiv.value = false;
    }
  }

  /// Sammlung einlesen: Der Spieler scrollt durch seine Helden und hält zwischendurch kurz an.
  /// Jedes ruhige Bild wird übernommen – Reihen, die schon auf dem vorigen Bild waren, nur einmal.
  /// Ende: Punkt antippen oder 15 Sekunden keine Bewegung/nichts Neues.
  static Future<List<ScanBild>> sammlung({Duration max = const Duration(minutes: 4)}) async {
    _abbrechen = false;
    _maxHelden = 0;
    _schwarz = false;
    letztesFoto = null;
    diagnose = '';
    aktiv.value = true;
    status.value = tx('Öffne deine Helden und scrolle langsam …', 'Open your heroes and scroll slowly …');
    zahl.value = 0;
    final ordner = Directory('${(await getTemporaryDirectory()).path}/scan');
    final datei = File('${ordner.path}/bild.jpg');
    try {
      if (await datei.exists()) await datei.delete();
    } catch (_) {}
    await _schalter(true);
    final ref = await ReferenzDaten.laden();
    final trainer = ref.trainer.toSet();
    final start = DateTime.now();
    var letzteNeuheit = DateTime.now();
    DateTime? letztesBild;
    var bilder = 0;
    String? vorher;
    String? zuletztUebernommen;
    List<List<String>> letzteReihen = const [];
    final out = <ScanBild>[];
    var anzahl = 0;
    try {
      while (!_abbrechen) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        final jetzt = DateTime.now();
        if (jetzt.difference(start) > max) break;
        if (out.isNotEmpty && jetzt.difference(letzteNeuheit) > const Duration(seconds: 15)) break;
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        if (prefs.getString('scan_fehler') == 'android_alt') {
          throw ScanFehler(tx('Automatisch erkennen geht erst ab Android 11.', 'Auto-detect needs Android 11 or newer.'));
        }
        if (!await datei.exists()) {
          if (jetzt.difference(start) > const Duration(seconds: 6)) {
            throw ScanFehler(tx('Der Spiel-Wächter macht keine Bildschirmfotos. Bitte unter Einstellungen → Bedienungshilfen → E&P Analyzer aus- und wieder einschalten.',
                'The game watcher takes no screenshots. Please turn E&P Analyzer off and on again under Settings → Accessibility.'));
          }
          continue;
        }
        // Der Spiel-Wächter läuft höchstens 90 s am Stück – rechtzeitig verlängern
        if (bilder % 20 == 0) {
          await (await SharedPreferences.getInstance()).setInt('scan_puls', DateTime.now().millisecondsSinceEpoch);
        }
        final geaendert = await datei.lastModified();
        if (letztesBild != null && !geaendert.isAfter(letztesBild)) continue;
        letztesBild = geaendert;
        bilder++;
        final kopie = File('${ordner.path}/sammlung_${out.length}.jpg');
        final bytes = await datei.readAsBytes();
        final shot = await screenshotLaden(bytes, pfad: kopie.path);
        await _merken(ordner, bytes, shot);
        final erg = await erkennen(shot);
        final treffer = erg.treffer.where((t) => !trainer.contains(t.kandidaten.first.id)).toList();
        if (treffer.length > _maxHelden) _maxHelden = treffer.length;
        final reihen = _reihen(treffer);
        final schluessel = reihen.map((r) => r.join(',')).join('|');
        if (treffer.isEmpty) {
          vorher = null;
          continue;
        }
        // Nur ruhige Bilder: zwei Fotos hintereinander gleich
        if (schluessel != vorher) {
          // Es tut sich etwas (es wird gescrollt) – Wartezeit neu starten
          if (vorher != null) letzteNeuheit = DateTime.now();
          vorher = schluessel;
          status.value = tx('$anzahl Helden – kurz anhalten …', '$anzahl heroes – pause briefly …');
          continue;
        }
        if (schluessel == zuletztUebernommen) continue;
        zuletztUebernommen = schluessel;
        final ueber = ueberlappung(letzteReihen, reihen);
        if (ueber >= reihen.length) continue;
        final zeilen = treffer.map((t) => t.zelle.zeile).toSet().toList()..sort();
        final neueZeilen = zeilen.skip(ueber).toSet();
        await kopie.writeAsBytes(bytes, flush: true);
        final texte = await textLesen(shot);
        out.add(ScanBild(shot, erg, treffer, texte, nurZeilen: neueZeilen));
        anzahl += treffer.where((t) => neueZeilen.contains(t.zelle.zeile)).length;
        letzteReihen = reihen;
        letzteNeuheit = DateTime.now();
        zahl.value = anzahl;
        status.value = tx('$anzahl Helden', '$anzahl heroes');
      }
      return out;
    } finally {
      await _schalter(false);
      await _diagnose(bilder, tx('übernommene Bilder: ${out.length}', 'images taken: ${out.length}'));
      aktiv.value = false;
      zahl.value = null;
    }
  }
}
