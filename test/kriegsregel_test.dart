// Tests für die Kriegsregeln (Allianzkrieg) – Autor: FGSeRaser (github.com/FGSeRaser)

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ep_team_analyzer/daten/analyse.dart';
import 'package:ep_team_analyzer/daten/datenbank.dart';
import 'package:ep_team_analyzer/daten/kriegsregel.dart';
import 'package:ep_team_analyzer/daten/team_builder.dart';
import 'package:ep_team_analyzer/sim/kampf.dart';
import 'package:ep_team_analyzer/sim/duell.dart';
import 'package:ep_team_analyzer/sim/pruefung.dart';
import 'package:ep_team_analyzer/ui/kriegsregel_wahl.dart';

Datenbank _lade() {
  final j = jsonDecode(File('assets/data/helden.json').readAsStringSync()) as Map<String, dynamic>;
  final helden = (j['helden'] as List).map((x) => Held.ausJson(x as Map<String, dynamic>)).toList();
  return Datenbank(
    version: 'test',
    quelle: '',
    effekte: const {},
    bedrohungen: const {},
    leidenBedrohungen: const {},
    rollen: const {},
    passive: const {},
    familien: const {},
    helden: helden,
    truppenRoh: (j['truppen'] as Map<String, dynamic>?) ?? const {},
  );
}

Held _testHeld(String id, String el, List<Map<String, dynamic>> sp, {String tempo = 'average'}) => Held.ausJson({
      'id': id,
      'n': id,
      's': 5,
      'e': el,
      'sp': tempo,
      'w': [
        [1000, 1000, 2000, 0],
        [1000, 1000, 2000, 0],
        [1000, 1000, 2000, 0],
      ],
      'sm': {'sp': sp, 'ok': 1.0},
    });

void main() {
  final db = _lade();
  final pool = db.helden.where((h) => !h.kommend && h.sterne == 5 && h.kostuemVon == null).take(250).toList();

  test('Blutiger Krieg: keine reinen Heiler in den Kriegsteams', () {
    final b = TeamBuilder(Analyse(db), regel: KriegsRegel.blutigerKrieg);
    final teams = b.krieg(pool);
    expect(teams.length, 6);
    for (final t in teams) {
      final heiler = t.helden.where((h) => TeamBuilder.hauptRolle(h) == 'heiler').map((h) => h.nameL).toList();
      expect(heiler, isEmpty, reason: 'Heiler im Blutigen Krieg: $heiler');
    }
    // Ohne Regel dürfen Heiler vorkommen – die Regel muss also etwas ändern
    final ohne = TeamBuilder(Analyse(db)).krieg(pool);
    final heilerOhne = ohne.expand((t) => t.helden).where((h) => TeamBuilder.hauptRolle(h) == 'heiler').length;
    final heilerMit = teams.expand((t) => t.helden).where((h) => TeamBuilder.hauptRolle(h) == 'heiler').length;
    expect(heilerMit, lessThanOrEqualTo(heilerOhne));
  });

  test('Untote Horde bevorzugt Lakaien-Helden, Sturmangriff langsame Helden', () {
    int lakaien(List<TeamVorschlag> l) =>
        l.expand((t) => t.helden).where((h) => h.effekte.contains('minions') || h.effekte.contains('mega_minions')).length;
    final mit = TeamBuilder(Analyse(db), regel: KriegsRegel.untoteHorde).krieg(pool);
    final ohne = TeamBuilder(Analyse(db)).krieg(pool);
    expect(lakaien(mit), greaterThanOrEqualTo(lakaien(ohne)));

    int langsam(List<TeamVorschlag> l) =>
        l.expand((t) => t.helden).where((h) => h.tempoId == 'slow' || h.tempoId == 'very_slow').length;
    final sturm = TeamBuilder(Analyse(db), regel: KriegsRegel.sturmangriff).krieg(pool);
    expect(langsam(sturm), greaterThanOrEqualTo(langsam(ohne)));
  });

  test('Gegner-Tankfarbe: Teams bekommen die starke Farbe gegen den Tank', () {
    for (final tank in const ['rot', 'blau', 'gruen', 'gelb', 'lila']) {
      final b = TeamBuilder(Analyse(db), tankFarbe: tank);
      final t = b.krieg(pool, teams: 1).first;
      final stark = t.helden.where((h) => farbVorteil(h.element, tank) == 1).length;
      expect(stark, greaterThanOrEqualTo(3), reason: 'gegen $tank: ${t.helden.map((h) => '${h.nameL}/${h.element}').join(', ')}');
    }
    // Je Team eine Farbe
    final teams = TeamBuilder(Analyse(db)).krieg(pool, tankFarben: const ['rot', 'blau', 'gruen', 'gelb', 'lila', null]);
    expect(teams.length, 6);
    final alle = teams.expand((t) => t.helden.map((h) => h.basisId)).toList();
    expect(alle.toSet().length, alle.length);
  });

  test('Eigene Tankfarbe: die Mitte der Verteidigung hat diese Farbe', () {
    for (final tank in const ['blau', 'gelb']) {
      final v = TeamBuilder(Analyse(db), tankFarbe: tank).baue(pool, Modus.verteidigung).first;
      expect(v.helden[2].element, tank, reason: v.helden.map((h) => '${h.nameL}/${h.element}').join(', '));
    }
  });

  test('Elementarladung stapelt die verstärkte Farbe', () {
    final t = TeamBuilder(Analyse(db), regel: KriegsRegel.elementarladung, regelFarbe: 'gruen').krieg(pool, teams: 1).first;
    expect(t.helden.where((h) => h.element == 'gruen').length, greaterThanOrEqualTo(3));
  });

  test('Simulator: Blutiger Krieg blockiert Heilung, Sturmangriff macht alle sehr schnell', () {
    final heiler = _testHeld('heiler', 'blau', [
      {'a': 'heal', 'z': 'wa', 'v': 0.5}
    ]);
    final opfer = _testHeld('opfer', 'rot', [], tempo: 'very_slow');
    Kaempfer k(Held h, int s, int p) => Kaempfer(SimEinheit(h, 1000, 1000, 2000), s, p);
    final a = [k(heiler, 0, 0), k(opfer, 0, 1)];
    final v = [k(_testHeld('g', 'gruen', []), 1, 0)];
    final kampf = Kampf(a, v, math.Random(1), regel: KriegsRegel.blutigerKrieg);
    a[1].hp = 500;
    kampf.zuenden(a[0]);
    expect(a[1].hp, 500, reason: 'Heilung darf im Blutigen Krieg nicht wirken');

    final a2 = [k(opfer, 0, 0)];
    final v2 = [k(_testHeld('g2', 'gruen', []), 1, 0)];
    Kampf(a2, v2, math.Random(2), regel: KriegsRegel.sturmangriff);
    expect(a2[0].tiles, closeTo(6.5, 0.01));
  });

  test('Jede Regel hat Namen, Wirkung und läuft im Simulator durch', () {
    final namen = ['Daemon', 'Cleopatra', 'Shaw', 'Zarga', 'Starlass'];
    Held held(String n) => db.helden.firstWhere((x) => (x.name == n || x.nameEn == n) && x.kostuemVon == null && !x.kommend);
    for (final r in KriegsRegel.values) {
      expect(regelName(r), isNotEmpty);
      expect(regelWirkung(r), isNotEmpty);
      final a = [for (var i = 0; i < 5; i++) Kaempfer(SimEinheit(held(namen[i]), 1400, 1300, 2500, talent: 20), 0, i)];
      final v = [for (var i = 0; i < 5; i++) Kaempfer(SimEinheit(held(namen[4 - i]), 1400, 1300, 2500, talent: 20), 1, i)];
      final kampf = Kampf(a, v, math.Random(9), regel: r, regelFarbe: 'rot');
      kampf.spielen();
      expect(kampf.runde, greaterThan(0), reason: r.name);
    }
  });

  test('Kriegs-Angreifer: passen zur Regel und treffen den Tank der Verteidigung doppelt', () {
    final teams = kriegsAngreifer(db, regel: KriegsRegel.blutigerKrieg, tankFarbe: 'rot', anzahl: 6);
    expect(teams.length, greaterThanOrEqualTo(4));
    for (final t in teams) {
      expect(t.helden.length, 5);
      final blau = t.helden.where((h) => farbVorteil(h.element, 'rot') == 1).length;
      expect(blau, greaterThanOrEqualTo(3), reason: t.helden.map((h) => '${h.nameL}/${h.element}').join(', '));
      expect(t.helden.where((h) => TeamBuilder.hauptRolle(h) == 'heiler'), isEmpty);
    }
    // Jeder Held nur einmal (wie im Krieg)
    final ids = teams.expand((t) => t.helden.map((h) => h.basisId)).toList();
    expect(ids.toSet().length, ids.length);
  });

  test('Kriegs-Bewertung: Tankfarbe der Verteidigung und Regel-Punkte', () {
    final rot = pool.where((h) => h.element == 'rot').take(5).toList();
    expect(rot.length, 5);
    final b = TeamBuilder(Analyse(db), regel: KriegsRegel.blutigerKrieg, imKrieg: true);
    final v = kriegsBewerten(b, rot, verteidigung: true);
    expect(v.angreiferFarbe, 'blau');
    expect(v.schwach, 5);
    expect(v.regelPunkte, inInclusiveRange(0, 100));
    expect(v.hinweise, isNotEmpty);
    // Heiler-Team im Blutigen Krieg passt schlechter als ein Team ohne Heiler
    final heiler = pool.where((h) => TeamBuilder.hauptRolle(h) == 'heiler').take(5).toList();
    final keine = pool.where((h) => TeamBuilder.hauptRolle(h) == 'flaeche').take(5).toList();
    expect(kriegsBewerten(b, heiler, verteidigung: false).regelPunkte,
        lessThan(kriegsBewerten(b, keine, verteidigung: false).regelPunkte));
    // Angriff gegen einen Tank: Vorteil zählt
    final a = kriegsBewerten(b, pool.where((h) => h.element == 'blau').take(5).toList(), verteidigung: false, gegnerTank: 'rot');
    expect(a.stark, 5);
  });

  test('Duell mit Kriegsregel läuft durch', () {
    final namen = ['Daemon', 'Cleopatra', 'Shaw', 'Zarga', 'Starlass'];
    Held held(String n) => db.helden.firstWhere((x) => (x.name == n || x.nameEn == n) && x.kostuemVon == null && !x.kommend);
    final a = [for (final n in namen) SimEinheit(held(n), 1400, 1300, 2500, talent: 20)];
    final v = [for (final n in namen.reversed) SimEinheit(held(n), 1400, 1300, 2500, talent: 20)];
    final e = duellRechnenSync(a, v, kaempfe: 20, regel: KriegsRegel.untoteHorde);
    expect(e.kaempfe, 20);
    expect(e.siegChance, inInclusiveRange(0, 1));
  });
}
