// E&P Team-Analyzer – Prüfkämpfe: Teams im Kampfsimulator gegen starke Prüf-Teams antreten lassen
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Idee: Statt ein Team nur nach Regeln zu bewerten, kämpft jeder Kandidat viele Male gegen
// mehrere starke, unterschiedliche Prüf-Teams aus aktuellen Helden. Die Prüf-Teams werden auf
// die Stärke deiner eigenen Helden angepasst – so entscheiden Fähigkeiten und Zusammenspiel,
// nicht die rohen Werte. Alle Kandidaten bekommen dieselben Zufallszahlen (faire Vergleiche).

import 'dart:isolate';
import 'dart:math' as math;

import '../daten/analyse.dart';
import '../daten/datenbank.dart';
import '../daten/kriegsregel.dart';
import '../daten/talente.dart';
import '../daten/team_builder.dart';
import '../daten/werte.dart';
import 'duell.dart';
import 'kampf.dart';
import 'sim_aufbau.dart';

/// Stärkemaß für den Abgleich der Werte
double simStaerke(double a, double d, double hp) => a + d + 0.4 * hp;

class PruefTeam {
  final List<Held> helden;
  const PruefTeam(this.helden);
  String get namen => helden.map((h) => h.nameL).join(', ');
}

final Map<String, List<PruefTeam>> _cache = {};

/// Starke, unterschiedliche Prüf-Teams aus aktuellen 5★-Helden.
/// [modus]: verteidigung = Teams, gegen die man angreift; angriff = Teams, die angreifen.
List<PruefTeam> pruefTeams(Datenbank db, Modus modus, {int anzahl = 6, String? tankFarbe}) {
  final key = '${db.version}|${modus.name}|$anzahl|${tankFarbe ?? '-'}';
  final alt = _cache[key];
  if (alt != null) return alt;
  final aktuell = db.helden.where((h) => !h.kommend && h.kostuemVon == null && h.sterne == 5 && h.datum.length >= 7).toList();
  if (aktuell.length < 5) return const [];
  final neuestes = aktuell.map((h) => h.datum).reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
  final j = int.tryParse(neuestes.substring(0, 4)) ?? 2026, mo = int.tryParse(neuestes.substring(5, 7)) ?? 1;
  // Helden der letzten 18 Monate
  final grenzeMonat = j * 12 + mo - 1 - 18;
  final grenze = '${grenzeMonat ~/ 12}-${(grenzeMonat % 12 + 1).toString().padLeft(2, '0')}';
  final pool = aktuell.where((h) => h.datum.compareTo(grenze) >= 0).toList();
  final teams = <PruefTeam>[];
  // Verschiedene Farbmuster, damit die Prüf-Teams unterschiedlich sind
  const muster = <List<int>?>[null, [1, 1, 1, 1, 1], [3, 1, 1], [2, 2, 1], [3, 2], [4, 1], [5]];
  // Erster Durchgang: je Farbmuster ein Team. Zweiter Durchgang (falls noch zu wenige, z. B. nach neuen
  // Heldendaten): je Muster mehr Vorschläge ansehen und weitere unterschiedliche Teams nehmen.
  for (final durchgang in const [(vorschlaege: 3, jeMuster: 1), (vorschlaege: 8, jeMuster: 2)]) {
    for (final mu in muster) {
      if (teams.length >= anzahl) break;
      // Gegen eine bestimmte Tankfarbe: Prüf-Verteidigungen mit genau diesem Tank
      final b = TeamBuilder(Analyse(db),
          farbMuster: mu,
          farbWunsch: mu == null ? const [] : List<String?>.filled(mu.length, null),
          tankFarbe: modus == Modus.verteidigung ? tankFarbe : null);
      var neu = 0;
      for (final v in b.baue(pool, modus, anzahl: durchgang.vorschlaege)) {
        if (teams.length >= anzahl || neu >= durchgang.jeMuster) break;
        if (v.helden.length < 5) continue;
        final ids = v.helden.map((h) => h.basisId).toSet();
        // Nicht zu ähnlich zu einem schon gewählten Prüf-Team
        if (teams.any((t) => t.helden.where((h) => ids.contains(h.basisId)).length >= 3)) continue;
        teams.add(PruefTeam(v.helden));
        neu++;
      }
    }
    if (teams.length >= anzahl) break;
  }
  _cache[key] = teams;
  return teams;
}

/// Angriffsteams für den Allianzkrieg: so, wie Gegner im Krieg angreifen –
/// passend zur Kriegsregel und mit der Farbe, die den Tank der Verteidigung doppelt trifft.
List<PruefTeam> kriegsAngreifer(Datenbank db,
    {KriegsRegel regel = KriegsRegel.keine, String? regelFarbe, String? tankFarbe, int anzahl = 6}) {
  final key = 'krieg|${db.version}|${regel.name}|${regelFarbe ?? '-'}|${tankFarbe ?? '-'}|$anzahl';
  final alt = _cache[key];
  if (alt != null) return alt;
  final aktuell = db.helden.where((h) => !h.kommend && h.kostuemVon == null && h.sterne == 5 && h.datum.length >= 7).toList();
  if (aktuell.length < 5) return const [];
  final neuestes = aktuell.map((h) => h.datum).reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
  final j = int.tryParse(neuestes.substring(0, 4)) ?? 2026, mo = int.tryParse(neuestes.substring(5, 7)) ?? 1;
  // Helden der letzten 24 Monate – im Krieg braucht man mehr Helden als für einen Überfall
  final grenzeMonat = j * 12 + mo - 1 - 24;
  final grenze = '${grenzeMonat ~/ 12}-${(grenzeMonat % 12 + 1).toString().padLeft(2, '0')}';
  final pool = aktuell.where((h) => h.datum.compareTo(grenze) >= 0).toList();
  final b = TeamBuilder(Analyse(db), regel: regel, regelFarbe: regelFarbe, tankFarbe: tankFarbe);
  final teams = [
    for (final v in b.krieg(pool, teams: anzahl))
      if (v.helden.length == 5) PruefTeam(v.helden),
  ];
  _cache[key] = teams;
  return teams;
}

/// Prüf-Team als Kämpfer – Werte auf [zielStaerke] (Durchschnitt je Held) angepasst
List<SimEinheit> pruefEinheiten(List<Held> team, double zielStaerke, int talent) => [
      for (final h in team)
        () {
          final basis = mitTalentWerten(h, talent, Stand(h.angriff, h.verteidigung, h.leben, h.kraft));
          final st = simStaerke(basis.angriff.toDouble(), basis.verteidigung.toDouble(), basis.leben.toDouble());
          final f = st <= 0 ? 1.0 : zielStaerke / st;
          return SimEinheit(h, basis.angriff * f, basis.verteidigung * f, basis.leben * f,
              talent: talent, truppe: gegnerTruppe, aether: talent > 20);
        }(),
    ];

/// Durchschnittliche Stärke und Talente der besten eigenen Helden (Maßstab für die Prüf-Teams)
({double staerke, int talent}) eigenerMassstab(List<SimEinheit> eigene) {
  if (eigene.isEmpty) return (staerke: 3500.0, talent: 20);
  final s = eigene.map((e) => simStaerke(e.angriff, e.verteidigung, e.leben)).toList()..sort((a, b) => b.compareTo(a));
  final top = s.take(10).toList();
  final t = eigene.map((e) => e.talent).toList()..sort();
  return (staerke: top.reduce((a, b) => a + b) / top.length, talent: t[t.length ~/ 2]);
}

/// Eine Prüfung: Ergebnis je Prüf-Team (Anteil gewonnener Kämpfe aus Sicht des geprüften Teams)
class PruefErgebnis {
  final List<double> jeTeam;
  final List<List<double>> ueberleben; // je Prüf-Team: Überlebensquote je eigenem Held
  const PruefErgebnis(this.jeTeam, this.ueberleben);
  double get gesamt => jeTeam.isEmpty ? 0 : jeTeam.reduce((a, b) => a + b) / jeTeam.length;
  int get prozent => (gesamt * 100).round();

  /// Überleben je eigenem Held über alle Prüf-Teams
  List<double> get ueberlebenGesamt {
    if (ueberleben.isEmpty) return const [];
    final n = ueberleben.first.length;
    return [for (var i = 0; i < n; i++) ueberleben.map((u) => u[i]).reduce((a, b) => a + b) / ueberleben.length];
  }
}

class _Auftrag {
  final List<SimEinheit> team;
  final Map<String, double> fam;
  final List<List<SimEinheit>> gegner;
  final List<Map<String, double>> famGegner;
  final bool verteidigt;
  final int kaempfe;
  final KriegsRegel regel;
  final String? regelFarbe;
  const _Auftrag(this.team, this.fam, this.gegner, this.famGegner, this.verteidigt, this.kaempfe,
      {this.regel = KriegsRegel.keine, this.regelFarbe});
}

PruefErgebnis _pruefen(_Auftrag a) {
  final jeTeam = <double>[];
  final ueber = <List<double>>[];
  for (var g = 0; g < a.gegner.length; g++) {
    // Gleicher Startwert für alle Kandidaten → faire Vergleiche
    final r = math.Random(7919 * (g + 1));
    var siege = 0;
    final lebt = List<double>.filled(a.team.length, 0);
    for (var i = 0; i < a.kaempfe; i++) {
      final eigen = [for (var p = 0; p < a.team.length; p++) Kaempfer(a.team[p], a.verteidigt ? 1 : 0, p, familie: a.fam)];
      final fremd = [
        for (var p = 0; p < a.gegner[g].length; p++) Kaempfer(a.gegner[g][p], a.verteidigt ? 0 : 1, p, familie: a.famGegner[g])
      ];
      final k = a.verteidigt
          ? Kampf(fremd, eigen, r, regel: a.regel, regelFarbe: a.regelFarbe)
          : Kampf(eigen, fremd, r, regel: a.regel, regelFarbe: a.regelFarbe);
      final angreiferSiegt = k.spielen();
      if (angreiferSiegt != a.verteidigt) siege++;
      for (var p = 0; p < eigen.length; p++) {
        if (eigen[p].lebt) lebt[p] += 1;
      }
    }
    jeTeam.add(siege / a.kaempfe);
    ueber.add([for (final x in lebt) x / a.kaempfe]);
  }
  return PruefErgebnis(jeTeam, ueber);
}

/// Eigene Funktion, damit der Isolate-Auftrag nur die Kampfdaten mitnimmt
/// (eine Closure in einer UI-Funktion würde den ganzen Bildschirm-Zustand mitschleppen).
Future<PruefErgebnis> _imIsolat(_Auftrag a) => Isolate.run(() => _pruefen(a));

/// Prüft mehrere Kandidaten parallel. [fortschritt] wird nach jedem fertigen Kandidaten gerufen.
Future<List<PruefErgebnis>> kandidatenPruefen(
  Datenbank db,
  List<List<SimEinheit>> kandidaten,
  List<PruefTeam> pruefung, {
  required bool verteidigt,
  required double zielStaerke,
  required int talent,
  int kaempfe = 100,
  void Function(int fertig, int gesamt)? fortschritt,
  KriegsRegel regel = KriegsRegel.keine,
  String? regelFarbe,
}) async {
  final gegner = [for (final t in pruefung) pruefEinheiten(t.helden, zielStaerke, talent)];
  final famGegner = [for (final t in pruefung) familienWerte(db, t.helden)];
  final out = List<PruefErgebnis?>.filled(kandidaten.length, null);
  var fertig = 0;
  const parallel = 4;
  for (var start = 0; start < kandidaten.length; start += parallel) {
    final ende = math.min(kandidaten.length, start + parallel);
    await Future.wait([
      for (var i = start; i < ende; i++)
        () async {
          final auftrag = _Auftrag(kandidaten[i], familienWerte(db, kandidaten[i].map((e) => e.held).toList()), gegner, famGegner,
              verteidigt, kaempfe,
              regel: regel, regelFarbe: regelFarbe);
          out[i] = await _imIsolat(auftrag);
          fertig++;
          fortschritt?.call(fertig, kandidaten.length);
        }(),
    ]);
  }
  return [for (final e in out) e!];
}

/// Für Tests: ohne Isolate
PruefErgebnis kandidatPruefenSync(Datenbank db, List<SimEinheit> team, List<PruefTeam> pruefung,
    {required bool verteidigt, required double zielStaerke, required int talent, int kaempfe = 40}) {
  final gegner = [for (final t in pruefung) pruefEinheiten(t.helden, zielStaerke, talent)];
  return _pruefen(_Auftrag(team, familienWerte(db, team.map((e) => e.held).toList()), gegner,
      [for (final t in pruefung) familienWerte(db, t.helden)], verteidigt, kaempfe));
}
