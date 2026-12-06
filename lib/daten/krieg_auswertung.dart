// E&P Team-Analyzer – Kriegsauswertung aus Tabelle (Screenshot oder eingefügter Text)
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Erwartete Spalten (wie die übliche Allianz-Tabelle):
//   Name | Defs | Defeats | (Defs/Defeat) | Point loss | (Points/Def) | Points | (Points/Att) | (+/-)
// Die Spalten in Klammern sind berechnet (Kommazahlen) – wir lesen nur die ganzen Zahlen
// und rechnen den Rest selbst nach. So stören Lesefehler in den Kommaspalten nicht.

import 'krieg_verlauf.dart';
import 'sprache.dart';

class KriegSpieler {
  String name;
  int defs; // so oft wurde die Verteidigung angegriffen
  int defeats; // so oft hat die Verteidigung verloren
  int punkteVerloren; // Punkte, die der Gegner an der Verteidigung geholt hat
  int punkte; // eigene Angriffspunkte
  KriegSpieler(this.name, this.defs, this.defeats, this.punkteVerloren, this.punkte);

  double get defsProNiederlage => defeats == 0 ? defs.toDouble() : defs / defeats;
  double get verlustProDef => defs == 0 ? 0 : punkteVerloren / defs;
  double punkteProAngriff(int angriffe) => angriffe <= 0 ? 0 : punkte / angriffe;
  double plusMinus(int angriffe) => punkteProAngriff(angriffe) - verlustProDef;

  Map<String, dynamic> toJson() => {'n': name, 'd': defs, 'v': defeats, 'pv': punkteVerloren, 'p': punkte};
  factory KriegSpieler.ausJson(Map<String, dynamic> j) => KriegSpieler((j['n'] ?? '') as String, (j['d'] as num?)?.toInt() ?? 0,
      (j['v'] as num?)?.toInt() ?? 0, (j['pv'] as num?)?.toInt() ?? 0, (j['p'] as num?)?.toInt() ?? 0);
}

class KriegInfo {
  String? datum;
  String? modus;
  int? staerkeGegner, staerkeWir;
}

class KriegAuswertung {
  final List<KriegSpieler> spieler;
  final KriegInfo info;
  int angriffe;

  /// Aus den Spiel-Screenshots (Angriffsverlauf/Top-Angreifer) – sonst null
  KriegBericht? bericht;
  KriegAuswertung(this.spieler, this.info, {this.angriffe = 6, this.bericht});

  Map<String, dynamic> toJson() => {
        if (info.datum != null) 'datum': info.datum,
        if (info.modus != null) 'modus': info.modus,
        'angriffe': angriffe,
        if (info.staerkeGegner != null) 'staerke_gegner': info.staerkeGegner,
        if (info.staerkeWir != null) 'staerke_wir': info.staerkeWir,
        'spieler': [for (final s in spieler) s.toJson()],
        if (bericht != null) 'bericht': bericht!.toJson(),
      };

  factory KriegAuswertung.ausJson(Map<String, dynamic> j) => KriegAuswertung(
        [for (final x in (j['spieler'] as List? ?? const [])) KriegSpieler.ausJson(Map<String, dynamic>.from(x as Map))],
        KriegInfo()
          ..datum = j['datum'] as String?
          ..modus = j['modus'] as String?
          ..staerkeGegner = (j['staerke_gegner'] as num?)?.toInt()
          ..staerkeWir = (j['staerke_wir'] as num?)?.toInt(),
        angriffe: (j['angriffe'] as num?)?.toInt() ?? 6,
        bericht: j['bericht'] == null ? null : KriegBericht.ausJson(Map<String, dynamic>.from(j['bericht'] as Map)),
      );

  int get punkteWir => spieler.fold(0, (a, s) => a + s.punkte);
  int get punkteGegner => spieler.fold(0, (a, s) => a + s.punkteVerloren);
  int get defs => spieler.fold(0, (a, s) => a + s.defs);
  int get defeats => spieler.fold(0, (a, s) => a + s.defeats);
  double get verlustProDef => defs == 0 ? 0 : punkteGegner / defs;
  double get punkteProAngriff => spieler.isEmpty ? 0 : punkteWir / (spieler.length * angriffe);

  /// Kurze Einordnung je Spieler (Verteidigung, Angriff, Auffälligkeiten)
  List<String> bewertung(KriegSpieler s) {
    final out = <String>[];
    final ppd = s.verlustProDef, avgD = verlustProDef;
    if (s.defs > 0) {
      if (ppd <= avgD * 0.8) {
        out.add(tx('starke Verteidigung', 'strong defense'));
      } else if (ppd >= avgD * 1.2) {
        out.add(tx('Verteidigung leicht zu knacken', 'defense easy to beat'));
      }
    }
    final ppa = s.punkteProAngriff(angriffe), avgA = punkteProAngriff;
    if (ppa < avgA * 0.4) {
      out.add(tx('Angriffe vermutlich verpasst', 'probably missed attacks'));
    } else if (ppa >= avgA * 1.2) {
      out.add(tx('starker Angriff', 'strong attack'));
    } else if (ppa <= avgA * 0.75) {
      out.add(tx('schwacher Angriff', 'weak attack'));
    }
    return out;
  }

  /// Zusammenfassung zum Teilen (Discord/WhatsApp)
  String zusammenfassung({String? ich}) {
    final b = StringBuffer();
    final diff = punkteWir - punkteGegner;
    b.writeln(tx('⚔️ Kriegsauswertung', '⚔️ War summary') +
        [if (info.datum != null) info.datum!, if (info.modus != null) info.modus!].map((x) => ' · $x').join());
    b.writeln(tx('Punkte: wir $punkteWir – Gegner $punkteGegner (${diff >= 0 ? '+' : ''}$diff)',
        'Points: us $punkteWir – enemy $punkteGegner (${diff >= 0 ? '+' : ''}$diff)'));
    b.writeln(tx('Ø Punkte pro Angriff: ${punkteProAngriff.toStringAsFixed(1)} · Gegner pro Angriff auf uns: ${verlustProDef.toStringAsFixed(1)}',
        'Avg points per attack: ${punkteProAngriff.toStringAsFixed(1)} · enemy per attack on us: ${verlustProDef.toStringAsFixed(1)}'));
    final def = [...spieler.where((s) => s.defs > 0)]..sort((x, y) => x.verlustProDef.compareTo(y.verlustProDef));
    final ang = [...spieler]..sort((x, y) => y.punkte.compareTo(x.punkte));
    b.writeln(tx('🛡️ Beste Verteidigung: ', '🛡️ Best defense: ') +
        def.take(3).map((s) => '${s.name} (${s.verlustProDef.toStringAsFixed(1)})').join(', '));
    b.writeln(tx('🗡️ Bester Angriff: ', '🗡️ Best attack: ') + ang.take(3).map((s) => '${s.name} (${s.punkte})').join(', '));
    final verpasst = spieler.where((s) => s.punkteProAngriff(angriffe) < punkteProAngriff * 0.4).map((s) => s.name).toList();
    if (verpasst.isNotEmpty) b.writeln(tx('⏰ Angriffe vermutlich verpasst: ', '⏰ Probably missed attacks: ') + verpasst.join(', '));
    if (ich != null) {
      final s = spieler.where((x) => x.name.toLowerCase() == ich.toLowerCase()).firstOrNull;
      if (s != null) {
        final pd = [...spieler]..sort((x, y) => x.verlustProDef.compareTo(y.verlustProDef));
        final pa = [...spieler]..sort((x, y) => y.punkte.compareTo(x.punkte));
        b.writeln(tx('⭐ ${s.name}: Verteidigung Platz ${pd.indexOf(s) + 1}, Angriff Platz ${pa.indexOf(s) + 1}, +/- ${s.plusMinus(angriffe).toStringAsFixed(1)}',
            '⭐ ${s.name}: defense #${pd.indexOf(s) + 1}, attack #${pa.indexOf(s) + 1}, +/- ${s.plusMinus(angriffe).toStringAsFixed(1)}'));
      }
    }
    b.write('– E&P Team-Analyzer by FGSeRaser');
    return b.toString();
  }

  // -------------------------------------------------------------------------
  // Einlesen
  // -------------------------------------------------------------------------

  static final _kopfWoerter = RegExp(
      r'^(name|defs?|defeats?|point|points|loss|att|opponent|home|team|war|mode|mi/do|summe|total|gesamt|ø.*)$',
      caseSensitive: false);

  /// Liest Zeilen (aus Excel/Discord kopiert oder per Texterkennung zusammengesetzt)
  static KriegAuswertung? ausText(String text) {
    final info = KriegInfo();
    final spieler = <KriegSpieler>[];
    final datum = RegExp(r'\b\d{1,2}\.\d{1,2}\.\d{2,4}\b').allMatches(text).map((m) => m.group(0)!).toList();
    if (datum.isNotEmpty) info.datum = datum.length > 1 ? '${datum.first} – ${datum.last}' : datum.first;
    final modus = RegExp(r'war\s*mode\s*:?\s*([A-Za-zäöü]+)', caseSensitive: false).firstMatch(text);
    if (modus != null) info.modus = modus.group(1);

    final zeilen = text.split(RegExp(r'[\r\n]+'));
    for (var i = 0; i < zeilen.length; i++) {
      final z = zeilen[i];
      if (RegExp(r'ø\s*opp|opponent', caseSensitive: false).hasMatch(z)) {
        info.staerkeGegner = _ersteGrosseZahl(z) ?? (i + 1 < zeilen.length ? _ersteGrosseZahl(zeilen[i + 1]) : null);
      }
      if (RegExp(r'home\s*team', caseSensitive: false).hasMatch(z)) {
        info.staerkeWir = _letzteGrosseZahl(z) ?? (i + 1 < zeilen.length ? _letzteGrosseZahl(zeilen[i + 1]) : null);
      }
      final s = _zeile(z);
      if (s != null) spieler.add(s);
    }
    if (spieler.isEmpty) return null;
    return KriegAuswertung(spieler, info);
  }

  static int? _ersteGrosseZahl(String z) {
    for (final m in RegExp(r'\b\d{4,6}\b').allMatches(z)) {
      return int.parse(m.group(0)!);
    }
    return null;
  }

  static int? _letzteGrosseZahl(String z) {
    final l = RegExp(r'\b\d{4,6}\b').allMatches(z).toList();
    return l.isEmpty ? null : int.parse(l.last.group(0)!);
  }

  static KriegSpieler? _zeile(String z) {
    final teile = z.trim().split(RegExp(r'[\s\t|;]+')).where((x) => x.isNotEmpty).toList();
    // Name = erstes Wort mit Buchstaben (davor steht evtl. die Platznummer)
    final iName = teile.indexWhere((t) => RegExp(r'[A-Za-zÄÖÜäöüß]').hasMatch(t) && !RegExp(r'^-?\d+[.,]\d+$').hasMatch(t));
    if (iName < 0) return null;
    // Namen aus mehreren Wörtern zusammenfügen
    var ende = iName + 1;
    while (ende < teile.length && RegExp(r'[A-Za-zÄÖÜäöüß]').hasMatch(teile[ende])) {
      ende++;
    }
    final name = teile.sublist(iName, ende).join(' ');
    if (_kopfWoerter.hasMatch(name) || name.length > 30) return null;
    // Nur ganze Zahlen (Kommazahlen sind berechnete Spalten)
    final ganz = [
      for (final t in teile.skip(ende))
        if (RegExp(r'^\d+$').hasMatch(t)) int.parse(t),
    ];
    if (ganz.length < 4) return null;
    final s = KriegSpieler(name, ganz[0], ganz[1], ganz[2], ganz[3]);
    if (s.defeats > s.defs || s.defs > 60) return null; // keine Spielerzeile
    return s;
  }

  /// Texterkennung liefert Textstücke mit Position: zu Tabellenzeilen zusammensetzen
  static String zeilenAusStuecken(List<({String text, double x, double y, double h})> stuecke) {
    if (stuecke.isEmpty) return '';
    final hoehen = stuecke.map((s) => s.h).toList()..sort();
    final tol = hoehen[hoehen.length ~/ 2] * 0.55;
    final sortiert = [...stuecke]..sort((a, b) => a.y.compareTo(b.y));
    final zeilen = <List<({String text, double x, double y, double h})>>[];
    for (final s in sortiert) {
      if (zeilen.isNotEmpty && (s.y - zeilen.last.first.y).abs() <= tol) {
        zeilen.last.add(s);
      } else {
        zeilen.add([s]);
      }
    }
    return zeilen.map((z) => (z..sort((a, b) => a.x.compareTo(b.x))).map((s) => s.text).join('  ')).join('\n');
  }
}
