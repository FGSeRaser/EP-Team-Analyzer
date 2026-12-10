// Tests für den Kampfsimulator
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ep_team_analyzer/daten/datenbank.dart';
import 'package:ep_team_analyzer/sim/duell.dart';
import 'package:ep_team_analyzer/sim/kampf.dart';

Datenbank _lade() {
  final j = jsonDecode(File('assets/data/helden.json').readAsStringSync()) as Map<String, dynamic>;
  final helden = (j['helden'] as List).map((x) => Held.ausJson(x as Map<String, dynamic>)).toList();
  final familien = <String, Familie>{};
  (j['familien'] as Map<String, dynamic>).forEach((k, v) {
    final m = v as Map<String, dynamic>;
    familien[k] = Familie(k, (m['n'] ?? k) as String, List<String>.from(m['b'] as List? ?? const []), (m['ne'] ?? '') as String,
        List<String>.from(m['be'] as List? ?? const []));
  });
  return Datenbank(
    version: 'test',
    quelle: '',
    effekte: const {},
    bedrohungen: const {},
    leidenBedrohungen: const {},
    rollen: const {},
    passive: const {},
    familien: familien,
    helden: helden,
    truppenRoh: (j['truppen'] as Map<String, dynamic>?) ?? const {},
  );
}

/// Testheld mit eigenen Bausteinen
Held testHeld(String id, String el, List<Map<String, dynamic>> sp,
        {String tempo = 'average', int a = 1000, int d = 1000, int hp = 2000, String klasse = ''}) =>
    Held.ausJson({
      'id': id,
      'n': id,
      's': 5,
      'e': el,
      'sp': tempo,
      'kk': klasse,
      'w': [
        [a, d, hp, 0],
        [a, d, hp, 0],
        [a, d, hp, 0],
      ],
      'sm': {'sp': sp, 'ok': 1.0},
    });

SimEinheit einheit(Held h) => SimEinheit(h, h.angriff.toDouble(), h.verteidigung.toDouble(), h.leben.toDouble());

List<Kaempfer> team(List<Held> hs, int seite) => [for (var i = 0; i < hs.length; i++) Kaempfer(einheit(hs[i]), seite, i)];

void main() {
  final db = _lade();
  Held held(String n) => db.helden.firstWhere((x) => (x.name == n || x.nameEn == n) && x.kostuemVon == null && !x.kommend);
  SimEinheit echt(String n) {
    final h = held(n);
    return SimEinheit(h, h.angriff.toDouble(), h.verteidigung.toDouble(), h.leben.toDouble(), talent: 20, aether: true);
  }

  test('Schadensformel wie gemessen', () {
    expect(simRoh(1000, 1000), closeTo(25.5 + 0.04 * 60, 0.01));
    expect(simRoh(500, 1000), closeTo(12.75, 0.01));
  });

  test('Fähigkeiten sind übersetzt (Bausteine in den Heldendaten)', () {
    final mitSim = db.helden.where((h) => (h.sim['sp'] as List? ?? const []).isNotEmpty).length;
    expect(mitSim / db.helden.length, greaterThan(0.85));
    final daemon = held('Daemon');
    final arten = (daemon.sim['sp'] as List).map((s) => (s as Map)['a']).toSet();
    expect(arten, containsAll(['dispel', 'dmg']));
  });

  test('Kampf läuft durch und ist mit gleichem Startwert wiederholbar', () {
    final a = ['Daemon', 'Cleopatra', 'Shaw', 'Zarga', 'Starlass'].map(echt).toList();
    final v = ['Goorian', 'Lazara', 'Hysteria', 'Chitrangada', 'Ahmose'].map(echt).toList();
    bool einmal(int seed) {
      final k = Kampf([for (var i = 0; i < 5; i++) Kaempfer(a[i], 0, i)], [for (var i = 0; i < 5; i++) Kaempfer(v[i], 1, i)],
          math.Random(seed));
      final s = k.spielen();
      expect(k.runde, inInclusiveRange(1, 60));
      return s;
    }

    expect(einmal(7), einmal(7));
  });

  test('Duell: Spiegelkampf ist ausgeglichen, starkes Team schlägt schwaches', () {
    final a = ['Daemon', 'Cleopatra', 'Shaw', 'Zarga', 'Starlass'].map(echt).toList();
    final spiegel = duellRechnenSync(a, a, kaempfe: 120);
    expect(spiegel.siegChance, inInclusiveRange(0.1, 0.95));
    expect(spiegel.runden, inInclusiveRange(5, 40));
    expect(spiegel.protokoll, isNotEmpty);
    final schwach = [
      for (final e in a) SimEinheit(e.held, e.angriff * 0.4, e.verteidigung * 0.4, e.leben * 0.4),
    ];
    expect(duellRechnenSync(a, schwach, kaempfe: 60).siegChance, greaterThan(0.9));
    expect(duellRechnenSync(schwach, a, kaempfe: 60).siegChance, lessThan(0.1));
    expect(spiegel.abdeckung, greaterThan(0.5));
  });

  test('Bannen entfernt Buffs, Reinigen entfernt Leiden', () {
    final buffer = testHeld('buffer', 'rot', [
      {'a': 'st', 'z': 'aa', 'k': 'def', 'v': 0.5, 'n': 3}
    ]);
    final banner = testHeld('banner', 'blau', [
      {'a': 'dispel', 'z': 'ae'}
    ]);
    final schwaecher = testHeld('schwaecher', 'blau', [
      {'a': 'st', 'z': 'ae', 'k': 'def', 'v': -0.4, 'n': 3}
    ]);
    final reiniger = testHeld('reiniger', 'rot', [
      {'a': 'cleanse', 'z': 'aa'}
    ]);
    final a = team([buffer, reiniger], 0), v = team([banner, schwaecher], 1);
    final k = Kampf(a, v, math.Random(1));
    k.zuenden(a[0]);
    expect(a[1].summe('def'), closeTo(0.5, 1e-9));
    k.zuenden(v[0]);
    expect(a[1].summe('def'), 0);
    k.zuenden(v[1]);
    expect(a[0].summe('def'), closeTo(-0.4, 1e-9));
    k.zuenden(a[1]);
    expect(a[0].summe('def'), 0);
  });

  test('Spott lenkt Spezialfähigkeiten, Immunität blockt Leiden, Wiederbeleben holt Gefallene zurück', () {
    final spott = testHeld('spott', 'gelb', [
      {'a': 'taunt', 'z': 'c', 'n': 4}
    ], hp: 50000);
    final anderer = testHeld('anderer', 'gelb', [], hp: 50000);
    final sniper = testHeld('sniper', 'lila', [
      {'a': 'dmg', 'z': 't', 'v': 4.0}
    ]);
    final immun = testHeld('immun', 'gelb', [
      {'a': 'immune', 'z': 'aa', 'n': 3}
    ]);
    final gift = testHeld('gift', 'lila', [
      {'a': 'dot', 'z': 'ae', 'k': 'poison', 'v': 300, 'n': 3}
    ]);
    final a = team([anderer, spott, immun], 0), v = team([sniper, gift], 1);
    final k = Kampf(a, v, math.Random(2));
    k.zuenden(a[1]);
    for (var i = 0; i < 5; i++) {
      k.zuenden(v[0]);
    }
    expect(a[0].hp, a[0].maxhp, reason: 'Nur der Spötter wird getroffen');
    expect(a[1].hp, lessThan(a[1].maxhp));
    k.zuenden(a[2]);
    k.zuenden(v[1]);
    expect(a.every((x) => !x.fx.any((e) => e.k == 'dot')), isTrue);

    final heiler = testHeld('heiler', 'gruen', [
      {'a': 'revive', 'z': 'aa', 'ch': 1.0, 'v': 0.5}
    ], hp: 1000000);
    final opfer = testHeld('opfer', 'gruen', [], hp: 100);
    final killer = testHeld('killer', 'rot', [
      {'a': 'dmg', 'z': 'ae', 'v': 9.0}
    ], a: 5000);
    final a2 = team([heiler, opfer], 0), v2 = team([killer], 1);
    final k2 = Kampf(a2, v2, math.Random(3));
    k2.zuenden(v2[0]);
    expect(a2[1].lebt, isFalse);
    k2.zuenden(a2[0]);
    expect(a2[1].lebt, isTrue);
    expect(a2[1].hp, closeTo(50, 0.01));
  });


  test('Neue Effekte: Reinigen je Zug, sinnloser Angriff, wiederkehrender Schaden, Teil-Bannen, Spezialabwehr', () {
    final reiniger = testHeld('reinigerOT', 'gruen', [
      {'a': 'cleanseot', 'z': 'aa', 'n': 3}
    ]);
    final gift = testHeld('gift2', 'lila', [
      {'a': 'dot', 'z': 'ae', 'k': 'poison', 'v': 300, 'n': 3}
    ]);
    final a = team([reiniger], 0), v = team([gift], 1);
    final k = Kampf(a, v, math.Random(4));
    k.zuenden(a[0]);
    k.zuenden(v[0]);
    expect(a[0].fx.any((e) => e.k == 'dot'), isTrue);
    // Zugende: das Leiden wird entfernt
    k.spielenEinenZugEnde(0);
    expect(a[0].fx.any((e) => e.k == 'dot'), isFalse);

    final opfer = testHeld('opferM', 'rot', [
      {'a': 'dmg', 'z': 't', 'v': 3.0}
    ], hp: 50000);
    final freund = testHeld('freundM', 'rot', [], hp: 50000);
    final verwirrer = testHeld('verwirrer', 'blau', [
      {'a': 'mindless', 'z': 'ae', 'n': 3}
    ], hp: 50000);
    final a2 = team([opfer, freund], 0), v2 = team([verwirrer], 1);
    final k2 = Kampf(a2, v2, math.Random(5));
    k2.zuenden(v2[0]);
    k2.zuenden(a2[0]);
    expect(v2[0].hp, v2[0].maxhp, reason: 'Sinnloser Angriff trifft nicht den Gegner');
    expect(a2[1].hp, lessThan(a2[1].maxhp), reason: 'sondern einen Verbündeten');

    final strahl = testHeld('strahl', 'gelb', [
      {'a': 'pdmg', 'z': 'r1', 'v': 2.0, 'n': 3, 'anz': 1}
    ]);
    final ziel = testHeld('zielP', 'gruen', [], hp: 50000);
    final a3 = team([strahl], 0), v3 = team([ziel], 1);
    final k3 = Kampf(a3, v3, math.Random(6));
    k3.zuenden(a3[0]);
    final vorher = v3[0].hp;
    k3.spielenEinenZugEnde(0);
    expect(v3[0].hp, lessThan(vorher));

    final buffer = testHeld('buffer2', 'rot', [
      {'a': 'st', 'z': 'c', 'k': 'def', 'v': 0.5, 'n': 3},
      {'a': 'st', 'z': 'c', 'k': 'atk', 'v': 0.5, 'n': 3},
    ]);
    final teilBanner = testHeld('teilbanner', 'blau', [
      {'a': 'dispel', 'z': 't', 'anz': 1}
    ]);
    final a4 = team([buffer], 0), v4 = team([teilBanner], 1);
    final k4 = Kampf(a4, v4, math.Random(7));
    k4.zuenden(a4[0]);
    k4.zuenden(v4[0]);
    expect(a4[0].fx.where((e) => e.gut).length, 1, reason: 'Nur der neueste Buff wird gebannt');

    final schlaeger = testHeld('schlaeger', 'rot', [
      {'a': 'dmg', 'z': 't', 'v': 3.0}
    ]);
    final schild = testHeld('schild', 'gruen', [
      {'a': 'st', 'z': 'c', 'k': 'spdef', 'v': 0.5, 'n': 3}
    ], hp: 100000);
    final ohne = testHeld('ohne', 'gruen', [], hp: 100000);
    double treffer(Held verteidiger, bool schildAn) {
      final a5 = team([schlaeger], 0), v5 = team([verteidiger], 1);
      final k5 = Kampf(a5, v5, math.Random(8));
      if (schildAn) k5.zuenden(v5[0]);
      k5.zuenden(a5[0]);
      return v5[0].maxhp - v5[0].hp;
    }

    expect(treffer(schild, true), lessThan(treffer(ohne, false) * 0.6));
  });

  test('Übersetzte Fähigkeiten: neue Helden werden größtenteils verstanden', () {
    final neu = db.helden.where((h) => h.sterne >= 4 && h.datum.compareTo('2024-06') >= 0 && h.kostuemVon == null).toList();
    final ok = neu.map((h) => ((h.sim['ok'] as num?) ?? 0).toDouble()).reduce((a, b) => a + b) / neu.length;
    expect(ok, greaterThan(0.78), reason: 'Durchschnitt $ok');
  });

  test('Familienbonus wird je Wert gelesen', () {
    final fam = db.familien.entries.firstWhere((e) => e.value.bonusEn.any((z) => z.toLowerCase().contains('attack')));
    final mitglieder = db.helden.where((h) => h.familie == fam.key && h.kostuemVon == null).take(5).toList();
    final w = familienWerte(db, mitglieder);
    expect(w.values.any((v) => v > 0), isTrue, reason: '${fam.key}: $w');
  });
}
