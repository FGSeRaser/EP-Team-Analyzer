// E&P Team-Analyzer – Konter-Bauplan: Was braucht man gegen dieses Gegnerteam?
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Schaut sich ALLE fünf Gegner an (nicht nur den Tank) und leitet daraus ab:
// - welche Farbe(n) man mitnehmen sollte (Angriff auf Tank/Flanken, Risiko durch Gegner-Schaden)
// - welche Werkzeuge man braucht (Reinigen, Bannen, Lakaien zerstören …) und warum
// - wen man zuerst ausschalten muss
// Der Team-Builder nutzt den Bauplan, um Teams aus der eigenen Sammlung zu bewerten.

import 'dart:math' as math;

import 'datenbank.dart';
import 'sprache.dart';

/// Ein Werkzeug, das man gegen dieses Team braucht
class KonterBedarf {
  final String key;
  final String titel;

  /// Effekte, die das Problem wirklich lösen
  final List<String> hart;

  /// Effekte, die es nur abmildern
  final List<String> weich;

  /// Wie wichtig (0.3 … 2.5)
  final double gewicht;

  /// Was der Gegner macht und wer es macht
  final List<({String was, List<Held> wer})> gruende;

  const KonterBedarf(this.key, this.titel, this.hart, this.weich, this.gewicht, this.gruende);

  String get warum => gruende.map((g) => '${g.was} (${g.wer.map((h) => h.nameL).join(', ')})').join('; ');

  /// Wie gut kann der Held dieses Problem lösen? 1 = hart, 0.4 = abmildern, 0 = gar nicht
  double loest(Held h) {
    if (hart.any(h.effekte.contains)) return 1.0;
    if (weich.any(h.effekte.contains)) return 0.4;
    return 0.0;
  }
}

class GegnerZiel {
  final Held held;
  final double gefahr;
  final String grund;
  const GegnerZiel(this.held, this.gefahr, this.grund);
}

class KonterPlan {
  final List<Held> gegner;
  final List<KonterBedarf> bedarf;

  /// Farben nach Eignung sortiert (beste zuerst) mit Wert
  final List<({String farbe, double wert})> farben;
  final List<GegnerZiel> ziele;
  final List<String> hinweise;

  const KonterPlan(this.gegner, this.bedarf, this.farben, this.ziele, this.hinweise);

  String get hauptFarbe => farben.first.farbe;
  String? get zweitFarbe => farben.length > 1 && farben[1].wert > 0.3 ? farben[1].farbe : null;
}

/// Farbe schlägt Farbe: Feuer > Natur > Eis > Feuer, Heilig <> Finster
const Map<String, String> _staerker = {'rot': 'gruen', 'gruen': 'blau', 'blau': 'rot', 'gelb': 'lila', 'lila': 'gelb'};

int _vorteil(String angreifer, String ziel) {
  if (_staerker[angreifer] == ziel) return 1;
  if (_staerker[ziel] == angreifer) return -1;
  return 0;
}

String farbName(String e) => switch (e) {
      'rot' => tx('Feuer (rot)', 'Fire (red)'),
      'blau' => tx('Eis (blau)', 'Ice (blue)'),
      'gruen' => tx('Natur (grün)', 'Nature (green)'),
      'gelb' => tx('Heilig (gelb)', 'Holy (yellow)'),
      'lila' => tx('Finster (lila)', 'Dark (purple)'),
      _ => e,
    };

double _tempo(String t) => switch (t) {
      'very_fast' => 1.0,
      'fast' => 0.9,
      'average' => 0.75,
      'slow' => 0.55,
      'very_slow' => 0.4,
      _ => 0.75,
    };

const _schaden = ['hit_aoe', 'hit_three', 'hit_single', 'hit_spread', 'hit_random', 'hit_chain', 'hit_edges', 'extra_attack'];
const _heilung = ['heal', 'heal_ot', 'health_boost', 'lifesteal'];

/// Wie schlimm ist welche Gegner-Fähigkeit? (Grundgewicht)
const Map<String, double> _gewichte = {
  'mana_debuff': 1.2,
  'mana_steal': 1.0,
  'mana_cut': 0.8,
  'special_block': 1.2,
  'insanity': 0.9,
  'def_down': 0.9,
  'elem_def_down': 0.7,
  'dmg_taken_up': 0.7,
  'atk_down': 0.6,
  'acc_down': 0.6,
  'dot': 0.5,
  'heal_block': 0.6,
  'maxhp_down': 0.4,
  'buff_block': 0.4,
  'cleanse_block': 0.5,
  'dispel': 0.4,
  'steal_buff': 0.5,
  'taunt': 0.9,
  'counter': 0.7,
  'def_up': 0.6,
  'dmg_reduction': 0.6,
  'dodge': 0.9,
  'mimic': 0.6,
  'minions': 0.6,
  'fiend': 0.5,
  'revive': 1.0,
  'self_revive': 0.8,
  'heal': 0.7,
  'ghost': 0.4,
};

/// Titel für eine Gruppe von Gegenmitteln
String _werkzeugTitel(List<String> hart, String fallback) {
  if (hart.contains('cleanse')) return tx('Reinigen / Leiden-Immunität', 'Cleanse / ailment immunity');
  if (hart.contains('ailment_immune') && !hart.contains('cleanse')) return tx('Leiden-Immunität (Reinigung wird blockiert)', 'Ailment immunity (cleanse is blocked)');
  if (hart.contains('dispel')) return tx('Bannen (Gegner-Buffs entfernen)', 'Dispel (remove enemy buffs)');
  if (hart.contains('dispel_protect')) return tx('Schutz vor Bannen', 'Dispel protection');
  if (hart.contains('minion_destroy')) return tx('Lakaien zerstören', 'Destroy minions');
  if (hart.contains('fiend_destroy')) return tx('Fiends zerstören', 'Destroy fiends');
  if (hart.contains('revive_block')) return tx('Wiederbelebung verhindern', 'Block revives');
  if (hart.contains('heal_block')) return tx('Heilung blockieren', 'Block healing');
  return fallback;
}

/// Bauplan gegen ein Gegnerteam (Plätze 0–4: Flanke, Flügel, Tank, Flügel, Flanke)
KonterPlan konterPlan(Datenbank db, List<Held> gegner) {
  if (gegner.isEmpty) return const KonterPlan([], [], [(farbe: 'rot', wert: 0.0)], [], []);
  final tankIndex = gegner.length >= 3 ? 2 : 0;
  final tank = gegner[tankIndex];

  // Gewicht je Platz: Tank wird am meisten getroffen, Flanken laden am schnellsten
  double platzGewicht(int i) => i == tankIndex ? 1.0 : (gegner.length == 5 && (i == 0 || i == 4) ? 0.55 : 0.4);

  // ---------------------------------------------------------------- Werkzeuge
  final gruppen = <String, ({List<String> hart, List<String> weich, double gewicht, List<({String was, List<Held> wer})> gruende})>{};
  for (final e in _gewichte.entries) {
    final bed = db.bedrohungen[e.key];
    if (bed == null) continue;
    final traeger = gegner.where((g) => g.effekte.contains(e.key)).toList();
    if (traeger.isEmpty) continue;
    // Schnelle Gegner und mehrere Träger machen es schlimmer
    final tempo = traeger.map((g) => _tempo(g.tempoId)).reduce(math.max);
    final w = e.value * (0.6 + 0.6 * tempo) * (traeger.length >= 2 ? 1.35 : 1.0);
    final hart = bed.counters.isEmpty ? bed.weich : bed.counters;
    final weich = bed.counters.isEmpty ? const <String>[] : bed.weich;
    if (hart.isEmpty) continue;
    final gk = ([...hart]..sort()).join(',');
    final alt = gruppen[gk];
    gruppen[gk] = (
      hart: hart,
      weich: {...?alt?.weich, ...weich}.toList(),
      // mehrere Probleme mit demselben Gegenmittel: das Gegenmittel wird wichtiger, aber nicht linear
      gewicht: alt == null ? w : math.max(alt.gewicht, w) + 0.35 * math.min(alt.gewicht, w),
      gruende: [...?alt?.gruende, (was: bed.label, wer: traeger)],
    );
  }
  final bedarf = <KonterBedarf>[
    for (final e in gruppen.entries)
      KonterBedarf(e.key, _werkzeugTitel(e.value.hart, e.value.gruende.first.was), e.value.hart, e.value.weich,
          e.value.gewicht.clamp(0.3, 2.5).toDouble(), e.value.gruende),
  ];

  // Viel Flächenschaden beim Gegner → Heilung und Schutz werden Pflicht
  final flaeche = gegner.where((g) => g.effekte.any(const ['hit_aoe', 'hit_three', 'hit_spread'].contains)).toList();
  if (flaeche.length >= 2) {
    bedarf.add(KonterBedarf(
      'heilen',
      tx('Heilung', 'Healing'),
      _heilung,
      const ['def_up', 'dmg_reduction', 'special_def_up'],
      0.6 + 0.25 * flaeche.length,
      [(was: tx('viel Flächenschaden', 'lots of AoE damage'), wer: flaeche)],
    ));
  }
  // Robuster Tank (Verteidigung hoch, viel Leben) → Verteidigung runter / Angriff hoch
  final zaeh = gegner.where((g) => g.effekte.any(const ['def_up', 'dmg_reduction', 'taunt', 'share_damage'].contains)).toList();
  if (zaeh.isNotEmpty || tank.verteidigung > 1300) {
    bedarf.add(KonterBedarf(
      'aufbrechen',
      tx('Verteidigung runter / Angriff hoch', 'Defense down / attack up'),
      const ['def_down', 'elem_def_down', 'dmg_taken_up', 'atk_up'],
      const ['crit_up', 'elem_dmg_up'],
      zaeh.isEmpty ? 0.5 : 0.8,
      [(was: tx('zäher Tank / Schutz-Buffs', 'sturdy tank / protective buffs'), wer: zaeh.isEmpty ? [tank] : zaeh)],
    ));
  }
  bedarf.sort((x, y) => y.gewicht.compareTo(x.gewicht));

  // ---------------------------------------------------------------- Farben
  double farbWert(String c) {
    var w = 0.0;
    for (var i = 0; i < gegner.length; i++) {
      w += platzGewicht(i) * _vorteil(c, gegner[i].element);
      // Risiko: Gegner, die Schaden machen und gegen diese Farbe stark sind, treffen doppelt
      final g = gegner[i];
      if (g.effekte.any(_schaden.contains) && _vorteil(g.element, c) == 1) {
        w -= g.effekte.contains('hit_aoe') ? 0.35 : 0.22;
      }
    }
    return w;
  }

  final farben = [for (final c in const ['rot', 'blau', 'gruen', 'gelb', 'lila']) (farbe: c, wert: farbWert(c))]
    ..sort((x, y) => y.wert.compareTo(x.wert));

  // ---------------------------------------------------------------- Ziele
  double gefahr(Held g) {
    final fx = g.effekte;
    var w = 0.0;
    if (fx.any(const ['revive', 'self_revive'].contains)) w += 3;
    if (fx.any(_heilung.contains)) w += 2;
    if (fx.any(const ['mana_debuff', 'mana_cut', 'mana_steal', 'special_block'].contains)) w += 1.8;
    if (fx.contains('hit_aoe')) w += 1.2;
    if (fx.any(const ['def_down', 'elem_def_down', 'dmg_taken_up'].contains)) w += 1.0;
    if (fx.any(const ['dispel', 'steal_buff'].contains)) w += 0.6;
    if (fx.contains('insanity')) w += 1.0;
    if (fx.contains('taunt')) w -= 1.5; // Spott-Helden zieht man nicht zuerst
    w += _tempo(g.tempoId) * 2;
    return w;
  }

  String grund(Held g) {
    final fx = g.effekte;
    final l = <String>[
      if (fx.any(const ['revive', 'self_revive'].contains)) tx('belebt wieder', 'revives'),
      if (fx.any(_heilung.contains)) tx('heilt', 'heals'),
      if (fx.any(const ['mana_debuff', 'mana_cut', 'mana_steal'].contains)) tx('bremst euer Mana', 'slows your mana'),
      if (fx.contains('special_block')) tx('legt Spezialfähigkeiten lahm', 'blocks specials'),
      if (fx.contains('hit_aoe')) tx('Flächenschaden', 'AoE damage'),
      if (fx.any(const ['def_down', 'elem_def_down', 'dmg_taken_up'].contains)) tx('senkt eure Verteidigung', 'lowers your defense'),
      if (g.tempoId == 'fast' || g.tempoId == 'very_fast') tx('schnell', 'fast'),
    ];
    return l.isEmpty ? tx('Schadensmacher', 'damage dealer') : l.take(3).join(', ');
  }

  final ziele = [for (final g in gegner) GegnerZiel(g, gefahr(g), grund(g))]..sort((x, y) => y.gefahr.compareTo(x.gefahr));

  // ---------------------------------------------------------------- Hinweise
  final hinweise = <String>[];
  final best = farben.first;
  final tankStark = _staerker.entries.where((e) => e.value == tank.element).map((e) => e.key).firstOrNull;
  if (tankStark != null && best.farbe != tankStark) {
    hinweise.add(tx(
        '${farbName(tankStark)} wäre stark gegen den Tank ${tank.nameL}, aber die Gegner-Schadensmacher treffen diese Farbe hart – ${farbName(best.farbe)} ist insgesamt sicherer.',
        '${farbName(tankStark)} would be strong vs the tank ${tank.nameL}, but the enemy hitters punish that color – ${farbName(best.farbe)} is safer overall.'));
  }
  final schnelleKontrolle = gegner.where((g) =>
      (g.tempoId == 'fast' || g.tempoId == 'very_fast') && g.effekte.any(const ['mana_debuff', 'special_block', 'mana_steal'].contains));
  if (schnelleKontrolle.isNotEmpty) {
    hinweise.add(tx(
        '${schnelleKontrolle.map((g) => g.nameL).join(', ')} ${schnelleKontrolle.length == 1 ? 'ist' : 'sind'} schnell und lähmt euer Mana – euer Reiniger sollte selbst schnell sein oder eine Truppe mit Mana bekommen.',
        '${schnelleKontrolle.map((g) => g.nameL).join(', ')} ${schnelleKontrolle.length == 1 ? 'is' : 'are'} fast and cripple your mana – your cleanser should be fast too or get a mana troop.'));
  }
  final farbenGegner = gegner.map((g) => g.element).toSet();
  if (farbenGegner.length == 1) {
    hinweise.add(tx('Mono-Team in ${farbName(tank.element)}: Ein Farb-Stapel mit 4–5 Helden in ${farbName(best.farbe)} ist hier besonders stark.',
        'Mono team in ${farbName(tank.element)}: a 4–5 hero stack in ${farbName(best.farbe)} is especially strong here.'));
  } else if (farbenGegner.length >= 4) {
    hinweise.add(tx('Regenbogen-Team: Kein Farbstapel schlägt alle – auf den Tank und die gefährlichste Flanke konzentrieren.',
        'Rainbow team: no stack beats everyone – focus the tank and the most dangerous flank.'));
  }
  if (gegner.any((g) => g.effekte.contains('taunt'))) {
    final spott = gegner.firstWhere((g) => g.effekte.contains('taunt'));
    hinweise.add(tx(
        '${spott.nameL} zieht mit Spott alle Treffer auf sich – Bannen hebt das auf, Flächenschaden trifft trotzdem alle.',
        '${spott.nameL} taunts and pulls all hits – dispel removes it, AoE still hits everyone.'));
  }
  return KonterPlan(gegner, bedarf, farben, ziele, hinweise);
}
