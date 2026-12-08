// E&P Team-Analyzer – eigene Truppen
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'sprache.dart';
import 'truppen.dart';

/// Eine Truppe aus der Kaserne des Spielers
/// Fähigkeiten der neuen legendären Truppen (ohne Klassenbindung, je eine eigene Fähigkeit)
/// Schlüssel → (Deutsch, Englisch, Standardwert in %)
const truppenFaehigkeiten = <String, (String, String, double)>{
  'wiederbeleben': ('Wiederbeleben', 'Revive', 10),
  'widerstehen': ('Widerstehen (Leiden)', 'Resist (ailments)', 10),
  'doppelt': ('Fähigkeit doppelt zünden', 'Cast special twice', 3),
  'gegner_wiederbeleben': ('Gegner-Wiederbelebung senken', 'Lower enemy revive chance', 10),
  'sonstiges': ('Andere Fähigkeit', 'Other ability', 0),
};

String truppenFaehigkeitName(String? k) {
  final f = truppenFaehigkeiten[k];
  return f == null ? '' : tx(f.$1, f.$2);
}

class EigeneTruppe {
  final String id; // eindeutig (Zeitstempel)
  String farbe; // rot, blau, gruen, gelb, lila
  String typ; // mana, krit, magie, styx, ninja, leg, normal
  String? legName; // bei legendären Truppen
  int sterne; // bei normalen Truppen 1–3, sonst 4/5
  int level;
  int anzahl;

  /// Neue legendäre Truppe (typ 'leg2'): Fähigkeit und Wert in %
  String? faehigkeit;
  double wert;

  EigeneTruppe({
    required this.id,
    required this.farbe,
    required this.typ,
    this.legName,
    this.sterne = 4,
    this.level = 1,
    this.anzahl = 1,
    this.faehigkeit,
    this.wert = 0,
  });

  static int maxLevel(String typ, int sterne) => switch (typ) {
        'leg' || 'leg2' => 40,
        'normal' => sterne <= 1 ? 10 : (sterne == 2 ? 15 : 22),
        _ => 30,
      };

  String typName(TruppenWissen w) => switch (typ) {
        'leg' => legName ?? tx('Legendär', 'Legendary'),
        'leg2' => '${legName ?? tx('Legendär (neu)', 'Legendary (new)')} · ${truppenFaehigkeitName(faehigkeit)}'
            '${wert > 0 ? ' ${wert.toStringAsFixed(wert == wert.roundToDouble() ? 0 : 1)} %' : ''}',
        'normal' => tx('$sterne★-Truppe', '$sterne★ troop'),
        _ => w.epischNach(typ)?.label ?? typ,
      };

  /// Kurz für Anzeigen: "Magie 25"
  String kurz(TruppenWissen w) {
    final name = switch (typ) {
      'leg' => legName ?? 'Leg.',
      'leg2' => truppenFaehigkeitName(faehigkeit).split(' ').first,
      'normal' => '$sterne★',
      'mana' => 'Mana',
      'krit' => tx('Krit', 'Crit'),
      'magie' => tx('Magie', 'Magic'),
      'styx' => 'Styx',
      'ninja' => 'Ninja',
      _ => typ,
    };
    return '$name $level';
  }

  /// Mana-Bonus in % bei diesem Level (aus den Stufen-Tabellen)
  int manaProzent(TruppenWissen w) => _stufe(w.epischNach(typ)?.mana ?? const [], level);
  int kritProzent(TruppenWissen w) => _stufe(w.epischNach(typ)?.krit ?? const [], level);
  int umgehenProzent(TruppenWissen w) => _stufe(w.epischNach(typ)?.umgehen ?? const [], level);

  static int _stufe(List<List<int>> tabelle, int level) {
    var wert = 0;
    for (final e in tabelle) {
      if (level >= e[0]) wert = e[1];
    }
    return wert;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'f': farbe,
        't': typ,
        if (legName != null) 'n': legName,
        's': sterne,
        'l': level,
        if (anzahl != 1) 'a': anzahl,
        if (faehigkeit != null) 'fa': faehigkeit,
        if (wert != 0) 'fw': wert,
      };

  factory EigeneTruppe.ausJson(Map<String, dynamic> j) => EigeneTruppe(
        id: j['id'] as String,
        farbe: j['f'] as String,
        typ: j['t'] as String,
        legName: j['n'] as String?,
        sterne: (j['s'] as num?)?.toInt() ?? 4,
        level: (j['l'] as num?)?.toInt() ?? 1,
        anzahl: (j['a'] as num?)?.toInt() ?? 1,
        faehigkeit: j['fa'] as String?,
        wert: (j['fw'] as num?)?.toDouble() ?? 0,
      );
}
