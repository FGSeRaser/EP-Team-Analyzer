// Tests für die Analyse-Logik – Autor: FGSeRaser (github.com/FGSeRaser)

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ep_team_analyzer/daten/ausbau.dart';
import 'package:ep_team_analyzer/daten/meine_teams.dart';
import 'package:ep_team_analyzer/daten/pull_rechner.dart';
import 'package:ep_team_analyzer/daten/krieg_auswertung.dart';
import 'package:ep_team_analyzer/ui/kommende_seite.dart';
import 'package:ep_team_analyzer/daten/analyse.dart';
import 'package:ep_team_analyzer/daten/datenbank.dart';
import 'package:ep_team_analyzer/daten/namen_suche.dart';
import 'package:ep_team_analyzer/daten/werte.dart';
import 'package:ep_team_analyzer/daten/sammlung.dart';
import 'package:ep_team_analyzer/erkennung/erkennung.dart';
import 'package:ep_team_analyzer/erkennung/kartentext.dart';
import 'package:ep_team_analyzer/erkennung/truppen_text.dart';
import 'package:ep_team_analyzer/erkennung/titan_text.dart';
import 'package:ep_team_analyzer/daten/titan.dart';
import 'package:ep_team_analyzer/daten/gegner_stand.dart';
import 'package:ep_team_analyzer/daten/konter.dart';
import 'package:ep_team_analyzer/daten/talente.dart';
import 'package:ep_team_analyzer/daten/news.dart';
import 'package:ep_team_analyzer/daten/chat_texte.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:ep_team_analyzer/daten/team_builder.dart';
import 'package:ep_team_analyzer/sim/kampf.dart';
import 'package:ep_team_analyzer/sim/pruefung.dart';
import 'package:ep_team_analyzer/daten/truppen.dart';
import 'package:ep_team_analyzer/daten/truppen_besitz.dart';

Datenbank _lade() {
  final j = jsonDecode(File('assets/data/helden.json').readAsStringSync()) as Map<String, dynamic>;
  final helden = (j['helden'] as List).map((x) => Held.ausJson(x as Map<String, dynamic>)).toList();
  final bedrohungen = <String, Bedrohung>{};
  (j['bedrohungen'] as Map<String, dynamic>).forEach((k, v) {
    final m = v as Map<String, dynamic>;
    bedrohungen[k] = Bedrohung(k, m['label'] as String, List<String>.from(m['counters'] as List), '');
  });
  final effekte = <String, Effekt>{};
  (j['effekte'] as Map<String, dynamic>).forEach((k, v) {
    final m = v as Map<String, dynamic>;
    effekte[k] = Effekt(k, m['l'] as String, m['g'] as String);
  });
  return Datenbank(
    version: 'test',
    quelle: '',
    effekte: effekte,
    bedrohungen: bedrohungen,
    leidenBedrohungen: Set<String>.from(j['leidenBedrohungen'] as List),
    rollen: const {},
    passive: const {},
    familien: const {},
    helden: helden,
    truppenRoh: (j['truppen'] as Map<String, dynamic>?) ?? const {},
  );
}

void main() {
  final db = _lade();

  test('Edwin hat die richtigen Max-Werte', () {
    final edwin = db.nachId['halloween_edwin']!;
    expect(edwin.werte[2], [1137, 1097, 2087, 1122]);
    expect(edwin.effekte, contains('hit_aoe'));
    expect(edwin.effekte, contains('bypass'));
  });

  test('Team ohne Reiniger hat Lücke bei Mana-Verlangsamung', () {
    final team = [db.nachId['halloween_edwin']!];
    final b = Analyse(db).team(team);
    expect(b.luecken, contains('mana_debuff'));
  });

  test('Werteformel: Stufe/Level/LB wie im Spiel', () {
    final edwin = db.nachId['halloween_edwin']!;
    final max = berechne(5, edwin.basis, 4, 80, 0);
    expect([max.angriff, max.verteidigung, max.leben], [922, 889, 1693]);
    final lb2 = berechne(5, edwin.basis, 4, 90, 2);
    expect([lb2.angriff, lb2.verteidigung, lb2.leben, lb2.kraft], [1137, 1097, 2087, 1122]);
    expect(maxLevel(5, 4, 1), 85);
    expect(maxLevel(4, 2, 0), 50);
  });

  test('Namenssuche findet Helden auch mit Tippfehler', () {
    expect(sucheNamen(db, 'Vivica').first.name, 'Vivica');
    expect(sucheNamen(db, 'vivika').map((h) => h.name), contains('Vivica'));
    final z = zeilenLesen('2x Kiril\nTelluria x3, Proteus');
    expect(z.map((e) => e.anzahl).toList(), [2, 3, 1]);
    expect(z.map((e) => e.name).toList(), ['Kiril', 'Telluria', 'Proteus']);
  });

  test('Farb-Histogramm-Fächer wie in Python', () {
    expect(binIndex(30, 30, 30), 36);
    expect(binIndex(200, 200, 200), 39);
    expect(binIndex(220, 30, 30), 2);
    expect(binIndex(30, 200, 40), 14);
  });

  test('Porträt-Fingerabdrücke passen zur Datenbank', () {
    final meta = jsonDecode(File('assets/data/portraits.json').readAsStringSync()) as Map<String, dynamic>;
    final roh = File('assets/data/portraits.bin').readAsBytesSync();
    final ids = List<String>.from(meta['ids'] as List);
    expect(roh.length, ids.length * (tw * th * 3 + bins));
    expect(ids, contains('halloween_edwin'));
  });

  test('Kartentext: Name, Level, Talent, Stärke – TEAM-Schild wird ignoriert', () {
    // Raster und Textpositionen wie in einem echten Screenshot (Heldenliste, 5 Spalten)
    const r = Raster(14.8, 195.3, 91.2, 123.6, 104.9, 256.0);
    final zellen = r.zellen(540, 940);
    final labblub = zellen.firstWhere((z) => z.zeile == 0 && z.spalte == 3);
    TextZeile zeile(String t, double x0, double y0, double x1, double y1) => TextZeile(t, x0 / 2, y0 / 2, x1 / 2, y1 / 2);
    final texte = [
      zeile('TEAM 3467', 655, 348, 820, 372), // über der Karte
      zeile('25', 805, 566, 840, 594), // Talent-Abzeichen
      zeile('LVL 90', 668, 645, 770, 672),
      zeile('Labblub', 668, 690, 790, 720),
      zeile('STÄRKE', 715, 765, 790, 782),
      zeile('1654', 705, 785, 800, 815),
      zeile('TEAM 3467', 655, 860, 820, 884), // Schild der nächsten Reihe
      zeile('1557', 920, 785, 1010, 815), // Nachbarkarte
    ];
    final k = kartenTextLesen(labblub, r, texte);
    expect(k.name, 'Labblub');
    expect(k.level, 90);
    expect(k.talent, 25);
    expect(k.staerke, 1654);
  });

  test('Level aus Screenshot -> Stufe und Limit Break', () {
    expect(standAusLevel(5, 90), (stufe: 4, level: 90, lb: 2));
    expect(standAusLevel(5, 85), (stufe: 4, level: 85, lb: 1));
    expect(standAusLevel(5, 80), (stufe: 4, level: 80, lb: 0));
    expect(standAusLevel(5, 70), (stufe: 3, level: 70, lb: 0));
    expect(standAusLevel(4, 75), (stufe: 4, level: 75, lb: 1));
  });

  test('Team-Builder baut gültige Teams aus einer Sammlung', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(60).toList();
    final b = TeamBuilder(Analyse(db));
    for (final m in [Modus.verteidigung, Modus.angriff, Modus.titan]) {
      final v = b.baue(pool, m, titanFarbe: 'rot');
      expect(v, isNotEmpty);
      expect(v.first.helden.length, 5);
      expect(v.first.helden.map((h) => h.basisId).toSet().length, 5);
    }
    final krieg = b.krieg(pool);
    expect(krieg.length, 6);
    final alle = krieg.expand((t) => t.helden.map((h) => h.basisId)).toList();
    expect(alle.toSet().length, alle.length); // jeder Held nur einmal
  });

  test('Team-Builder: alte, schwache 5★ fliegen raus, Leben und Verteidigung zählen', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(200).toList();
    final b = TeamBuilder(Analyse(db));
    final werte = pool.map(b.haltbarkeit).toList()..sort();
    final median = werte[werte.length ~/ 2];
    for (final m in [Modus.verteidigung, Modus.angriff]) {
      final v = b.baue(pool, m).first;
      final schnitt = v.helden.map(b.haltbarkeit).reduce((x, y) => x + y) / 5;
      expect(schnitt, greaterThan(median), reason: '$m: ${v.helden.map((h) => h.nameL).join(', ')}');
      expect(v.helden.every((h) => b.wirkung(h, m) >= 0.5), isTrue, reason: '$m: ${v.helden.map((h) => '${h.nameL} ${b.wirkung(h, m).toStringAsFixed(2)}').join(', ')}');
    }
    // Ein kaum gelevelter Held ist schwächer als derselbe Held voll ausgebaut
    final h = pool.first;
    final klein = TeamBuilder(Analyse(db), werteVon: {h.id: berechne(5, h.basis, 1, 1, 0)});
    expect(klein.wirkung(h, Modus.verteidigung), lessThan(b.wirkung(h, Modus.verteidigung)));
  });

  test('Team-Builder: Farbwahl 2-2-1 und 3-2 wird eingehalten', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(250).toList();
    Map<String, int> zaehle(List<Held> t) {
      final m = <String, int>{};
      for (final h in t) {
        m[h.element] = (m[h.element] ?? 0) + 1;
      }
      return m;
    }

    final fest = TeamBuilder(Analyse(db), farbMuster: const [2, 2, 1], farbWunsch: const ['blau', 'rot', null]);
    for (final m in [Modus.verteidigung, Modus.angriff]) {
      final v = fest.baue(pool, m);
      expect(v, isNotEmpty);
      for (final team in v) {
        final z = zaehle(team.helden);
        expect(z['blau'], 2, reason: '$z');
        expect(z['rot'], 2, reason: '$z');
        expect(z.length, 3, reason: '$z');
      }
    }
    final frei = TeamBuilder(Analyse(db), farbMuster: const [3, 2]);
    for (final team in frei.baue(pool, Modus.angriff)) {
      final z = zaehle(team.helden).values.toList()..sort();
      expect(z, [2, 3]);
    }
    expect(frei.farbFehler(pool.where((h) => h.element == 'gelb').take(4).toList()), 1);
  });

  test('Ausbau-Planer und Embleme rechnen mit gespeicherten Teams und geplanten Helden', () async {
    SharedPreferences.setMockInitialValues({});
    final sammlung = Sammlung();
    final helden = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(40).toList();
    await sammlung.hinzufuegen(helden);
    // ein Held kaum gelevelt
    final schwach = helden[3];
    await sammlung.aktualisieren(Besitz(id: schwach.id, stufe: 1, level: 1));
    final geplant = db.helden.firstWhere((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null && !sammlung.hat(h.id));
    await sammlung.teamSpeichern(GespeichertesTeam(
      id: 't1',
      name: 'Test',
      zweck: 'verteidigung',
      helden: [helden[0].id, helden[1].id, schwach.id, geplant.id, helden[2].id],
    ));
    final plan = AusbauPlaner(db, sammlung).berechnen();
    expect(plan.vorschlaege.map((v) => v.held.id), contains(schwach.id));
    final v = plan.vorschlaege.firstWhere((v) => v.held.id == schwach.id);
    expect(v.werteZiel.leben, greaterThan(v.werteJetzt.leben));
    expect(v.gruende.any((g) => g.contains('Test')), isTrue, reason: v.gruende.join(' | '));
    expect(plan.fehlend.map((f) => f.held.id), contains(geplant.id));
    final emb = EmblemPlaner(db, sammlung).berechnen();
    expect(emb.values.expand((l) => l).map((e) => e.held.id), contains(helden[0].id));
    // Team ändern -> Empfehlung ändert sich mit
    await sammlung.teamEntfernen('t1');
    expect(AusbauPlaner(db, sammlung).berechnen().fehlend, isEmpty);
    // Speichern/Laden
    final j = sammlung.exportieren();
    final s2 = Sammlung();
    await s2.importieren(j, ersetzen: true);
    expect(s2.anzahlVerschiedene, sammlung.anzahlVerschiedene);
  });

  test('Zieh-Rechner rechnet wie empuzzled', () {
    // 10 Züge mit ~5,2 % pro Zug -> ~41 %
    expect(PullRechner.mindestens(0.052, 10), closeTo(0.414, 0.01));
    expect(PullRechner.zuegeFuer(0.052, 0.5), 13);
    expect(PullRechner.zuegeFuer(0.052, 0.95), 57);
    // 2 Treffer brauchen mehr Züge als 1
    expect(PullRechner.mindestens(0.01, 100, k: 2), lessThan(PullRechner.mindestens(0.01, 100)));
    expect(PullRechner.mindestens(0.01, 100, k: 2), closeTo(0.264, 0.002));
    expect(PullRechner.zuegeFuer(0.01, 0.5, k: 2)!, greaterThan(PullRechner.zuegeFuer(0.01, 0.5)!));
    expect(PullRechner.oder([0.01, 0.013]), closeTo(0.02287, 0.00001));
  });

  test('Kriegstabelle aus Text: Spieler, Summen, Spalten wie in der Allianz-Tabelle', () {
    const text = '''
Mi/Do	02.12.26	03.12.26		War mode: Rush
	Name	Defs	Defeats	Defs/Defeat	Point loss	Points/Def	Points	Points/Att	+/-
1	PistelP33t	9	3	3,0	307	34,1	300	50,0	15,9
2	SeRaser	8	3	2,7	317	39,6	368	61,3	21,7
3	Drakoud	8	3	2,7	325	40,6	486	81,0	40,4
6	Bergkristall26	6	3	2,0	304	50,7	132	22,0	-28,7
9	bahi1312	5	3	1,7	278	55,6	206	34,3	-21,3
15	HomZ88	4	4	1,0	384	96,0	53	8,8	-87,2
	90	48	1,9	4861	54,0	4235	49,2
Ø Opponent	Ø Home Team
8600	90	48,0	1,9	4861,0	54,0	8529
''';
    final k = KriegAuswertung.ausText(text)!;
    expect(k.spieler.map((s) => s.name), ['PistelP33t', 'SeRaser', 'Drakoud', 'Bergkristall26', 'bahi1312', 'HomZ88']);
    final se = k.spieler[1];
    expect([se.defs, se.defeats, se.punkteVerloren, se.punkte], [8, 3, 317, 368]);
    expect(se.verlustProDef, closeTo(39.6, 0.05));
    expect(se.punkteProAngriff(6), closeTo(61.3, 0.05));
    expect(se.plusMinus(6), closeTo(21.7, 0.05));
    expect(k.info.datum, '02.12.26 – 03.12.26');
    expect(k.info.modus, 'Rush');
    expect(k.info.staerkeGegner, 8600);
    expect(k.info.staerkeWir, 8529);
    expect(k.bewertung(k.spieler.last).join(), contains('verpasst'));
    // Speichern/Laden
    final k2 = KriegAuswertung.ausJson(k.toJson());
    expect(k2.punkteWir, k.punkteWir);
    expect(k2.info.staerkeWir, 8529);
    expect(k.zusammenfassung(ich: 'SeRaser'), contains('SeRaser'));
    // Texterkennung: Stücke einer Zeile werden wieder zusammengesetzt
    final zeilen = KriegAuswertung.zeilenAusStuecken([
      (text: 'SeRaser', x: 50, y: 101, h: 20), (text: '8', x: 200, y: 99, h: 20), (text: '3', x: 260, y: 100, h: 20),
      (text: '317', x: 400, y: 102, h: 20), (text: '368', x: 600, y: 100, h: 20),
      (text: 'Drakoud', x: 50, y: 131, h: 20), (text: '486', x: 600, y: 130, h: 20), (text: '8', x: 200, y: 130, h: 20),
      (text: '3', x: 260, y: 131, h: 20), (text: '325', x: 400, y: 129, h: 20),
    ]);
    final k3 = KriegAuswertung.ausText(zeilen)!;
    expect(k3.spieler.map((s) => '${s.name} ${s.punkte}'), ['SeRaser 368', 'Drakoud 486']);
  });

  test('Kommende 5★: frühester Termin zuerst, ohne Termin am Ende, keine Kostüme', () {
    final l = kommendeHelden(db);
    expect(l, isNotEmpty);
    expect(l.every((h) => h.sterne == 5 && h.kommend && h.kostuemVon == null), isTrue);
    final mitDatum = l.where((h) => h.datum.isNotEmpty).map((h) => h.datum).toList();
    expect(mitDatum, [...mitDatum]..sort());
    final ersteOhne = l.indexWhere((h) => h.datum.isEmpty);
    if (ersteOhne >= 0) expect(l.skip(ersteOhne).every((h) => h.datum.isEmpty), isTrue);
  });

  test('Gegner-Analyse: Chance zwischen 3 und 97 %, Farbvorteil zählt', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(80).toList();
    final gegner = pool.skip(60).take(5).toList();
    final b = TeamBuilder(Analyse(db));
    final v = b.baue(pool.take(60).toList(), Modus.gegner, gegner: gegner);
    expect(v, isNotEmpty);
    expect(v.first.chance, inInclusiveRange(3, 97));
    expect(farbVorteil('rot', 'gruen'), 1);
    expect(farbVorteil('gruen', 'rot'), -1);
    expect(farbVorteil('gelb', 'lila'), 1);
  });

  test('Konter-Bauplan: alle Gegner zählen, Werkzeuge und Farbe passen', () {
    final aktuell = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).toList();
    // Eis-Mono-Team mit Mana-Verlangsamung und Heilung
    final blau = aktuell.where((h) => h.element == 'blau').toList();
    final gegner = <Held>[];
    void nimm(String fx, [int n = 1]) =>
        gegner.addAll(blau.where((h) => h.effekte.contains(fx) && !gegner.any((g) => g.basisId == h.basisId)).take(n));
    nimm('mana_debuff');
    nimm('heal');
    nimm('def_up');
    nimm('hit_aoe', 2);
    final heiler = gegner[1];
    final plan = konterPlan(db, gegner);
    expect(plan.hauptFarbe, 'gruen', reason: plan.farben.toString());
    expect(plan.bedarf.any((b) => b.hart.contains('cleanse')), isTrue);
    expect(plan.bedarf.any((b) => b.hart.contains('heal_block')), isTrue);
    expect(plan.ziele.length, gegner.length);
    // Der Heiler gehört nach vorne in die Ziel-Liste
    expect(plan.ziele.take(3).map((z) => z.held), contains(heiler));

    // Mit Bauplan: das beste Team bringt einen Reiniger mit, wenn es einen gibt
    final pool = aktuell.where((h) => !gegner.contains(h)).take(150).toList();
    final b = TeamBuilder(Analyse(db), konter: plan);
    final v = b.baue(pool, Modus.gegner, gegner: gegner);
    expect(v, isNotEmpty);
    expect(v.first.chance, inInclusiveRange(3, 97));
    final reiniger = plan.bedarf.firstWhere((x) => x.hart.contains('cleanse'));
    expect(v.first.helden.any((h) => reiniger.loest(h) >= 1), isTrue, reason: v.first.helden.map((h) => h.nameL).join(', '));
    expect(v.first.helden.where((h) => h.element == 'gruen').length, greaterThanOrEqualTo(2),
        reason: v.first.helden.map((h) => '${h.nameL} ${h.element}').join(', '));
    expect(v.first.helden.every((h) => b.wirkung(h, Modus.angriff) >= 0.5), isTrue);
  });

  test('Verteidigung: keine gleiche Farbe nebeneinander, Tank in der Mitte', () {
    final aktuell = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).toList();
    List<Held> von(String e, int n) => aktuell.where((h) => h.element == e).take(n).toList();
    final team = [...von('gelb', 2), ...von('gruen', 2), ...von('blau', 1)];
    final b = TeamBuilder(Analyse(db));
    final a = b.aufstellen(team);
    expect(a.toSet(), team.toSet());
    for (var i = 0; i < 4; i++) {
      expect(a[i].element == a[i + 1].element, isFalse, reason: a.map((h) => '${h.nameL}:${h.element}').join(' | '));
    }
    expect(TeamBuilder.unvermeidbareNachbarn(team), 0);
    expect(TeamBuilder.unvermeidbareNachbarn([...von('gelb', 4), ...von('blau', 1)]), 2);
    final plan = b.spielplan(a, Modus.verteidigung);
    expect(plan.any((p) => p.contains('Keine gleiche Farbe')), isTrue);
  });

  test('Kombos: Gegenangriff + Heiler, Schutz vor Bannen, Spott ohne Schutz', () {
    final aktuell = db.helden.where((h) => !h.kommend && h.kostuemVon == null).toList();
    final konter = aktuell.firstWhere((h) => h.effekte.contains('counter'));
    final heiler = aktuell.where((h) => h.effekte.contains('heal') && h.basisId != konter.basisId).take(2).toList();
    final schutz = aktuell.firstWhere((h) => h.effekte.contains('dispel_protect') && h.basisId != konter.basisId && !heiler.contains(h));
    final rest = aktuell.where((h) => h.effekte.contains('hit_aoe') && ![konter, ...heiler, schutz].contains(h)).take(1).toList();
    final t = [konter, ...heiler, schutz, ...rest];
    final b = TeamBuilder(Analyse(db));
    final z = b.zusammenspiel(t, Modus.verteidigung);
    expect(z.gut.any((g) => g.contains('Gegenangriff')), isTrue, reason: z.gut.join('\n'));
    expect(z.gut.any((g) => g.contains('vor Bannen')), isTrue, reason: z.gut.join('\n'));
    expect(z.wert, greaterThan(0.05));
  });

  test('Echtes Team (Daemon, Cleopatra, Shaw, Zarga, Lazara): Rollen und Kombo-Texte stimmen', () {
    Held h(String n) => db.helden.firstWhere((x) => (x.name == n || x.nameEn == n) && x.kostuemVon == null && !x.kommend);
    final t = [h('Daemon'), h('Cleopatra'), h('Shaw'), h('Zarga'), h('Lazara')];
    expect(TeamBuilder.hauptRolle(h('Lazara')), isNot('heiler'));
    final b = TeamBuilder(Analyse(db));
    final z = b.zusammenspiel(t, Modus.verteidigung);
    final alle = z.gut.join('\n');
    expect(alle.contains('Zarga, Zarga'), isFalse);
    expect(RegExp(r'Zarga lässt das Ziel mehr Schaden erleiden – [^\n]*Zarga').hasMatch(alle), isFalse, reason: alle);
    expect(alle.contains('Shaw belebt'), isFalse, reason: alle);
    expect(b.harmonie(t, Modus.verteidigung).gruende.any((g) => g.contains('Heiler')), isFalse);
  });

  test('Klassen-Talente: Embleme zählen (Werte + Talent-Fähigkeit)', () {
    TalentRaster.fuerTests = TalentRaster.ausJson(File('assets/data/talente.json').readAsStringSync());
    Held h(String n) => db.helden.firstWhere((x) => (x.name == n || x.nameEn == n) && x.kostuemVon == null && !x.kommend);
    final daemon = h('Daemon'); // Kämpfer
    expect(KlassenTalent.alle['fighter']!.chance(20), closeTo(0.30, 0.001));
    expect(KlassenTalent.alle['fighter']!.chance(3), closeTo(0.06, 0.001));
    final basis = Stand(daemon.angriff, daemon.verteidigung, daemon.leben, daemon.kraft);
    final mit = mitTalentWerten(daemon, 20, basis);
    expect(mit.angriff + mit.verteidigung + mit.leben, greaterThan(basis.angriff + basis.verteidigung + basis.leben + 100));
    final t = [daemon, h('Cleopatra'), h('Shaw'), h('Zarga'), h('Lazara')];
    final ohne = TeamBuilder(Analyse(db)).zusammenspiel(t, Modus.verteidigung);
    final mitT = TeamBuilder(Analyse(db), talentVon: {for (final x in t) x.id: 20}).zusammenspiel(t, Modus.verteidigung);
    expect(mitT.wert, greaterThan(ohne.wert));
    expect(mitT.gut.any((g) => g.contains('Klassen-Talente') && g.contains('Daemon')), isTrue, reason: mitT.gut.join('\n'));
  });

  test('Prüfkämpfe: Prüf-Teams, faire und wiederholbare Bewertung, Stärke wirkt, Tempo', () {
    TalentRaster.fuerTests = TalentRaster.ausJson(File('assets/data/talente.json').readAsStringSync());
    final uhr = Stopwatch()..start();
    final verteidigungen = pruefTeams(db, Modus.verteidigung, anzahl: 6);
    final angriffe = pruefTeams(db, Modus.angriff, anzahl: 8);
    // ignore: avoid_print
    print('Prüf-Teams gebaut in ${uhr.elapsedMilliseconds} ms');
    expect(verteidigungen.length, greaterThanOrEqualTo(4));
    expect(angriffe.length, greaterThanOrEqualTo(5));
    for (final t in [...verteidigungen, ...angriffe]) {
      expect(t.helden.length, 5);
      expect(t.helden.map((h) => h.basisId).toSet().length, 5);
    }
    // Unterschiedliche Prüf-Teams
    for (var i = 0; i < verteidigungen.length; i++) {
      for (var j = i + 1; j < verteidigungen.length; j++) {
        final a = verteidigungen[i].helden.map((h) => h.basisId).toSet();
        expect(verteidigungen[j].helden.where((h) => a.contains(h.basisId)).length, lessThan(3));
      }
    }
    Held h(String n) => db.helden.firstWhere((x) => (x.name == n || x.nameEn == n) && x.kostuemVon == null && !x.kommend);
    final team = [h('Daemon'), h('Cleopatra'), h('Shaw'), h('Zarga'), h('Lazara')];
    SimEinheit e(Held x, double f) => SimEinheit(x, x.angriff * f, x.verteidigung * f, x.leben * f, talent: 20, aether: true);
    final normal = [for (final x in team) e(x, 1.0)];
    final mass = eigenerMassstab(normal);
    uhr.reset();
    final r1 = kandidatPruefenSync(db, normal, verteidigungen, verteidigt: false, zielStaerke: mass.staerke, talent: 20, kaempfe: 30);
    final ms = uhr.elapsedMilliseconds;
    // ignore: avoid_print
    print('Prüfung: ${verteidigungen.length * 30} Kämpfe in $ms ms (${(ms / (verteidigungen.length * 30)).toStringAsFixed(2)} ms/Kampf), Ergebnis ${r1.prozent} %, je Team ${r1.jeTeam}');
    final r2 = kandidatPruefenSync(db, normal, verteidigungen, verteidigt: false, zielStaerke: mass.staerke, talent: 20, kaempfe: 30);
    expect(r2.jeTeam, r1.jeTeam, reason: 'gleiche Zufallszahlen → gleiches Ergebnis');
    expect(r1.gesamt, inInclusiveRange(0.0, 1.0));
    final stark = kandidatPruefenSync(db, [for (final x in team) e(x, 1.35)], verteidigungen,
        verteidigt: false, zielStaerke: mass.staerke, talent: 20, kaempfe: 30);
    final schwach = kandidatPruefenSync(db, [for (final x in team) e(x, 0.7)], verteidigungen,
        verteidigt: false, zielStaerke: mass.staerke, talent: 20, kaempfe: 30);
    expect(stark.gesamt, greaterThan(r1.gesamt));
    expect(schwach.gesamt, lessThan(r1.gesamt));
    // Verteidigung prüfen: Überleben je Held wird gemeldet
    final v = kandidatPruefenSync(db, normal, angriffe.take(3).toList(), verteidigt: true, zielStaerke: mass.staerke, talent: 20, kaempfe: 20);
    expect(v.ueberlebenGesamt.length, 5);
    // ignore: avoid_print
    print('Verteidigung hält ${v.prozent} %, Überleben ${v.ueberlebenGesamt}');
  });

  test('Truppen: legendäre Truppe passt zur Klasse', () {
    final w = truppenVon(db);
    expect(w.legendaer.length, 20);
    final edwin = db.nachId['halloween_edwin']!; // Paladin
    final leg = w.legendaerFuer(edwin, Analyse(db));
    expect(leg, isNotEmpty);
    expect(leg.every((e) => e.legendaer!.klasse1 == 'paladin' || e.legendaer!.klasse2 == 'paladin'), isTrue);
    expect(w.epischFuer(edwin).length, 3);
  });

  test('Kostümbonus: Athena (Toon) mit 2 Kostümen, LB2, Talent 25 = 1751 wie im Spiel', () {
    final athena = db.nachId['ice_god_athena_costume_cute']!;
    final tabelle = db.kostuemTabelle(athena);
    expect(tabelle.length, 8); // 2 Kostüme × 4 Stufen
    final w = berechne(5, athena.basis, 4, 90, 2, talent: 25, kostuemBonus: kostuemBonusFuer(tabelle, 8));
    expect(w.kraft, 1751);
    // Rückrechnung aus der Spiel-Stärke
    final b = Besitz(id: athena.id, stufe: 4, level: 90, lb: 2, talent: 25, staerke: 1751);
    expect(Sammlung().kostuemStufenAusStaerke(db, athena, b), 8);
    expect(db.kostuemeVon(athena).length, 2);
  });

  test('Team-Builder: ausgewogene Teams – nie mehr als 2 Heiler oder 2 Sniper im Angriff', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(150).toList();
    final b = TeamBuilder(Analyse(db));
    for (final v in b.baue(pool, Modus.angriff)) {
      final rollen = v.helden.map(TeamBuilder.hauptRolle).toList();
      expect(rollen.where((r) => r == 'heiler').length, lessThanOrEqualTo(2), reason: rollen.join(','));
      expect(rollen.where((r) => r == 'sniper').length, lessThanOrEqualTo(2), reason: rollen.join(','));
      expect(v.aufgaben.length, 5);
    }
  });

  test('Truppen-Zuteilung: Farbe passt, jede Truppe einmal pro Team', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(60).toList();
    final inventar = [
      for (final f in ['rot', 'blau', 'gruen', 'gelb', 'lila']) ...[
        EigeneTruppe(id: 'm$f', farbe: f, typ: 'magie', level: 25),
        EigeneTruppe(id: 'k$f', farbe: f, typ: 'krit', level: 30),
      ],
    ];
    final b = TeamBuilder(Analyse(db), truppenInventar: inventar);
    final v = b.baue(pool, Modus.angriff).first;
    final ids = <String>[];
    for (final h in v.helden) {
      final tr = v.truppen[h.id];
      if (tr != null) {
        expect(tr.farbe, h.element);
        ids.add(tr.id);
      }
    }
    expect(ids.toSet().length, ids.length);
    final w = truppenVon(db);
    expect(EigeneTruppe(id: 'x', farbe: 'rot', typ: 'magie', level: 23).manaProzent(w), 17);
    expect(EigeneTruppe(id: 'y', farbe: 'rot', typ: 'krit', level: 30).kritProzent(w), 13);
  });

  test('Truppen-Fähigkeiten zählen in der Team-Analyse', () {
    final w = truppenVon(db);
    final h = db.helden.firstWhere((x) => x.sterne == 5 && x.element == 'rot' && !x.effekte.contains('crit_up'));
    final krit = EigeneTruppe(id: 'k', farbe: 'rot', typ: 'krit', level: 30);
    expect(w.truppenEffekte(krit, h).effekte, contains('crit_up'));
    final mit = w.teamMitTruppen([h], {h.id: krit}).first;
    expect(mit.effekte, contains('crit_up'));
    expect(h.effekte.contains('crit_up'), isFalse, reason: 'Original bleibt unverändert');
  });

  test('Neu würfeln liefert andere Teams, die trotzdem ausgewogen sind', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 4 && h.kostuemVon == null).take(120).toList();
    final erst = TeamBuilder(Analyse(db)).baue(pool, Modus.angriff);
    expect(erst, isNotEmpty);
    expect(erst.every((v) => v.helden.every((h) => h.sterne == 4)), isTrue);
    final gezeigt = [for (final v in erst) v.helden.map((h) => h.basisId).toSet()];
    final neu = TeamBuilder(Analyse(db), zufall: math.Random(7), schonGezeigt: gezeigt).baue(pool, Modus.angriff);
    expect(neu, isNotEmpty);
    for (final v in neu) {
      final ids = v.helden.map((h) => h.basisId).toSet();
      expect(gezeigt.any((g) => g.length == ids.length && g.containsAll(ids)), isFalse, reason: 'kein Team doppelt');
      final rollen = v.helden.map(TeamBuilder.hauptRolle).toList();
      expect(rollen.where((r) => r == 'heiler').length, lessThanOrEqualTo(2));
    }
  });

  test('Truppen aus Screenshot-Text: Name, Level und Farbe', () {
    final w = truppenVon(db);
    final zeilen = [
      const TextZeile('Mystic Mages', 100, 400, 260, 420),
      const TextZeile('Level 23/30', 110, 425, 240, 440),
      const TextZeile('Divine Wizards', 400, 400, 560, 420),
      const TextZeile('Lvl 17', 420, 425, 500, 440),
      const TextZeile('Mana +5 %', 100, 500, 200, 520),
    ];
    final t = truppenAusText(zeilen, w);
    expect(t.length, 2);
    expect((t[0].farbe, t[0].typ, t[0].level), ('lila', 'mana', 23));
    expect((t[1].farbe, t[1].typ, t[1].level), ('gelb', 'magie', 17));
    expect(truppeAusName('Barbaric Alpha Minotaur', w)?.$2, 'krit');
    // Farbe aus Pixeln: komplett blaues Bild
    final rgba = Uint8List(20 * 20 * 4);
    for (var i = 0; i < 400; i++) {
      rgba[i * 4] = 30;
      rgba[i * 4 + 1] = 80;
      rgba[i * 4 + 2] = 220;
      rgba[i * 4 + 3] = 255;
    }
    expect(farbeImBereich(Bild(rgba, 20, 20), 0, 0, 19, 19), 'blau');
  });

  test('Titan: Spielplan mit Farbe, Schwachpunkt und Zünd-Reihenfolge', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(150).toList();
    final ti = TitanInfo(farbe: 'gruen', sterne: 12, eigenschaften: {'reflekt'});
    final v = TeamBuilder(Analyse(db), titan: ti).baue(pool, Modus.titan, titanFarbe: 'gruen');
    expect(v, isNotEmpty);
    final plan = v.first.plan.join('\n');
    expect(plan, contains('Schwachpunkt'));
    expect(plan, contains('reflektiert'));
    expect(v.first.plan.first, startsWith('Zünd-Reihenfolge'));
    // Mehrheit mit Farbvorteil (rot gegen grün)
    expect(v.first.helden.where((h) => h.element == 'rot').length, greaterThanOrEqualTo(3));
  });

  test('Gegner: Spielplan nennt Ziel und Gegner-Stand rechnet Kostüme ein', () {
    final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(100).toList();
    final gegner = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).skip(200).take(5).toList();
    final v = TeamBuilder(Analyse(db)).baue(pool, Modus.gegner, gegner: gegner);
    expect(v.first.plan.any((p) => p.startsWith('Zuerst ausschalten')), isTrue);
    final athena = db.nachId[db.nachId['ice_god_athena_costume_cute']!.basisId]!;
    final ohne = GegnerStand.standard(athena);
    final mit = GegnerStand.standard(athena)..kost = {for (final k in db.kostuemeVon(athena)) k.id: db.kostuemStufen(athena)};
    expect(mit.kraft(db, athena), greaterThan(ohne.kraft(db, athena)));
    expect((GegnerStand.standard(athena)..staerke = 1234).kraft(db, athena), 1234);
  });

  test('Titan aus Screenshot-Text', () {
    final e = titanAusText(const [TextZeile('Titan 11★', 0, 0, 50, 10), TextZeile('Reflektiert Schaden', 0, 20, 90, 30), TextZeile('Natur', 0, 40, 30, 50)]);
    expect(e.sterne, 11);
    expect(e.farbe, 'gruen');
    expect(e.eigenschaften, contains('reflekt'));
  });

  test('Hero-Analyser: Talent-Raster und Empfehlung je Einsatz', () {
    final raster = TalentRaster.ausJson(File('assets/data/talente.json').readAsStringSync());
    expect(raster.length, 10);
    final monk = raster['monk']!;
    expect(monk.gabeln.length, 9);
    expect(monk.pflicht.firstWhere((k) => k.nr == 10).typ, 'crit');
    expect(monk.pflicht.firstWhere((k) => k.nr == 20).typ, 'mana');

    final held = db.helden.firstWhere((h) =>
        !h.kommend && h.sterne == 5 && h.kostuemVon == null && raster.containsKey(h.klasseKey) && h.effekte.contains('hit_single'));
    final st = GegnerStand.standard(held).werte(db, held);
    final r = raster[held.klasseKey]!;
    final titan = TalentAnalyse.empfehlen(held, r, st, Einsatz.titan, 'flanke');
    final tank = TalentAnalyse.empfehlen(held, r, st, Einsatz.verteidigung, 'tank');
    expect(titan.summe['atk']!, greaterThan(tank.summe['atk']!));
    expect(tank.summe['def']! + tank.summe['hp']!, greaterThan(titan.summe['def']! + titan.summe['hp']!));
    expect(tank.positionen.length, 3);
    expect(titan.gabeln.length, 9);
    expect(TalentAnalyse.empfehlen(held, r, st, Einsatz.titan, 'flanke', meister: false).gabeln.length, 7);
  });

  test('News: Held des Monats, erwähnte Helden, News-Datei', () {
    final hdm = heldenDesMonats(db, 2026, 11);
    expect(hdm, isNotEmpty);
    expect(hdm.first.sterne, 5);
    final namen = erwaehnteHelden(db, 'Balance changes: Adelitza gets +10% damage.').map((h) => h.nameEn);
    expect(namen, contains('Adelitza'));
    final j = jsonDecode(File('news/news.json').readAsStringSync()) as Map<String, dynamic>;
    final artikel = [for (final a in j['artikel'] as List) NewsArtikel.ausJson(a as Map<String, dynamic>)];
    expect(artikel, isNotEmpty);
    expect(artikel.first.titel, isNotEmpty);
    final t = EventTermin.ausJson({'name': 'Goblin Village', 'symbol': '👺', 'start': '2026-11-20T07:00Z', 'ende': '2026-11-24T07:00Z', 'artikel': ''});
    expect(t.dauer.inDays, 4);
    expect(t.laeuft(DateTime.utc(2026, 11, 21)), isTrue);
    expect(t.laeuft(DateTime.utc(2026, 11, 25)), isFalse);
  });

  test('„Kommt“ endet am Erscheinungstag automatisch', () {
    final j = jsonDecode(File('assets/data/helden.json').readAsStringSync()) as Map<String, dynamic>;
    final roh = Map<String, dynamic>.from((j['helden'] as List).first as Map);
    expect(Held.ausJson({...roh, 'neu': 1, 'd': '2000-01-01'}).kommend, isFalse);
    expect(Held.ausJson({...roh, 'neu': 1, 'd': '2999-01-01'}).kommend, isTrue);
    expect(Held.ausJson({...roh, 'neu': 1, 'd': ''}).kommend, isTrue);
    final stand = jsonDecode(File('assets/data/stand.json').readAsStringSync()) as Map<String, dynamic>;
    expect((stand['dateien'] as Map).length, 4);
  });

  test('Chat-Tool: Farben, Größe und Emotes', () {
    final t = chatParsen('[#6bf9ff]:star: Hallo\nWelt [#FF3333][%150]KRIEG :Swords: :gibtsnicht:');
    expect(t.first.emote, 'star');
    expect(t.first.farbe, 0xFF6BF9FF);
    final welt = t.firstWhere((x) => x.text.contains('Welt'));
    expect(welt.farbe, 0xFF6BF9FF, reason: 'Farbe gilt über Zeilen hinweg');
    final krieg = t.firstWhere((x) => x.text.contains('KRIEG'));
    expect((krieg.farbe, krieg.groesse), (0xFFFF3333, 1.5));
    expect(t.any((x) => x.emote == 'swords'), isTrue);
    expect(t.any((x) => x.unbekannt && x.text == ':gibtsnicht:'), isTrue);
    expect(emotesKlein(':FLEX: :Star:'), ':flex: :star:');
    expect(chatEmotes.length, greaterThanOrEqualTo(64));
  });

  test('Hero-Analyser: nicht jeder Held gehört in die Mitte', () {
    final helden = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).toList();
    var mitte = 0;
    for (final h in helden) {
      final w = GegnerStand.standard(h).werte(db, h);
      if (TalentAnalyse.positionsTipps(h, w).first.position == 'tank') mitte++;
    }
    expect(mitte / helden.length, lessThan(0.3), reason: 'nur ein kleiner Teil soll als Tank empfohlen werden');
    final spott = helden.where((h) => h.effekte.contains('taunt')).toList();
    final spottTank = spott.where((h) => TalentAnalyse.positionsTipps(h, GegnerStand.standard(h).werte(db, h)).first.position == 'tank');
    expect(spottTank.length, greaterThan(spott.length ~/ 2), reason: 'Helden mit Spott sind meist Tanks');
  });
}

