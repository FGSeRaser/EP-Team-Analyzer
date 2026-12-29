// E&P Team-Analyzer – Team-Builder und Gegner-Analyse
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Baut aus der eigenen Sammlung die besten 5er-Teams je Spielmodus und schätzt
// gegen ein Gegnerteam die Gewinnchance. Die Chance ist eine SCHÄTZUNG aus
// Stärke, Farbvorteil, Kontern und Grundbausteinen (der echte Kampfsimulator liegt in lib/sim/).

import 'dart:math' as math;

import 'analyse.dart';
import 'datenbank.dart';
import 'konter.dart';
import 'kriegsregel.dart';
import 'sprache.dart';
import 'talente.dart';
import 'titan.dart';
import 'truppen.dart';
import 'truppen_besitz.dart';
import 'werte.dart';

enum Modus { verteidigung, angriff, krieg, titan, gegner }

String modusName(Modus m) => switch (m) {
      Modus.verteidigung => tx('Verteidigung', 'Defense'),
      Modus.angriff => tx('Angriff / Raid', 'Attack / raid'),
      Modus.krieg => tx('Allianzkrieg', 'Alliance war'),
      Modus.titan => 'Titan',
      Modus.gegner => tx('Gegen ein Team', 'Against a team'),
    };

/// Farbe schlägt Farbe: Feuer > Natur > Eis > Feuer, Heilig <> Finster
const Map<String, String> staerkerAls = {
  'rot': 'gruen',
  'gruen': 'blau',
  'blau': 'rot',
  'gelb': 'lila',
  'lila': 'gelb',
};

/// +1 = Angreifer im Vorteil (doppelter Schaden), -1 = im Nachteil (halber Schaden)
int farbVorteil(String angreifer, String ziel) {
  if (staerkerAls[angreifer] == ziel) return 1;
  if (staerkerAls[ziel] == angreifer) return -1;
  return 0;
}

/// Welche Farbe ist stark gegen [ziel]?
String? starkGegen(String ziel) {
  for (final e in staerkerAls.entries) {
    if (e.value == ziel) return e.key;
  }
  return null;
}

class TeamVorschlag {
  /// Bei Verteidigung in Aufstellung: Flanke, Flügel, Tank, Flügel, Flanke
  final List<Held> helden;
  final double wert;
  final int? chance;
  final List<String> staerken;
  final List<String> schwaechen;

  /// Held-ID -> was er in diesem Team macht
  final Map<String, String> aufgaben;

  /// Held-ID -> zugeteilte eigene Truppe (falls Truppen eingetragen)
  final Map<String, EigeneTruppe> truppen;

  /// So spielt man das Team: Reihenfolge, Ziele, Tipps
  final List<String> plan;
  const TeamVorschlag(this.helden, this.wert,
      {this.chance,
      this.staerken = const [],
      this.schwaechen = const [],
      this.aufgaben = const {},
      this.truppen = const {},
      this.plan = const []});
}

class TeamBuilder {
  final Analyse a;

  /// Stärke je Held-ID (z. B. aus der Sammlung / dem Screenshot); sonst Max-Stärke
  final Map<String, int> kraftVon;

  /// Stärke der Gegner-Helden (aus dem Gegner-Screenshot). Ohne Angabe:
  /// Max-Stärke +10 % (Gegner haben meist Embleme, die eigene Stärke aus dem Spiel enthält sie auch)
  final Map<String, int> gegnerKraft;
  final Map<String, Map<String, int>> _rollenCache = {};

  /// Eigene Truppen (für die Zuteilung)
  final List<EigeneTruppe> truppenInventar;

  /// Zufall für „Neu würfeln“ – ohne Zufall kommt immer dasselbe beste Team
  final math.Random? zufall;

  /// Bereits gezeigte Teams (Basis-IDs) – neue Würfe sollen sich davon unterscheiden
  final List<Set<String>> schonGezeigt;

  /// Echte Werte je Held-ID (Level, Limit Break, Kostüme aus der Sammlung).
  /// Ohne Angabe: Max-Werte, auf die bekannte Stärke umgerechnet.
  final Map<String, Stand> werteVon;

  /// Talentpunkte (Embleme) je Held-ID, 0..25 – schaltet das Klassen-Talent frei
  final Map<String, int> talentVon;

  /// Was bringt das Klassen-Talent dieses Helden in diesem Modus? (Chance × Nutzen)
  double talentNutzen(Held h, Modus m) {
    final p = talentVon[h.id] ?? 0;
    final kt = KlassenTalent.alle[h.klasseKey];
    if (kt == null || p <= 0) return 0;
    final w = switch (m) { Modus.verteidigung => 0, Modus.titan => 2, _ => 1 };
    // Gewicht je Klasse: [Verteidigung, Angriff/Krieg, Titan]
    const g = <String, List<double>>{
      'fighter': [0.10, 0.06, 0.03],
      'rogue': [0.12, 0.06, 0.01],
      'paladin': [0.08, 0.04, 0.03],
      'monk': [0.08, 0.06, 0.04],
      'cleric': [0.06, 0.05, 0.02],
      'druid': [0.04, 0.03, 0.04],
      'barbarian': [0.05, 0.06, 0.09],
      'sorcerer': [0.05, 0.06, 0.0],
      'ranger': [0.03, 0.08, 0.04],
      'wizard': [0.04, 0.07, 0.07],
    };
    var nutzen = kt.chance(p) * (g[h.klasseKey]?[w] ?? 0.04);
    // Der Tank wird am meisten getroffen – Beschützen/Ausweichen/Wiederbeleben zählen dort mehr
    if (m == Modus.verteidigung && hauptRolle(h) == 'tank' && const ['paladin', 'rogue', 'fighter'].contains(h.klasseKey)) nutzen *= 1.5;
    return nutzen;
  }

  TeamBuilder(this.a,
      {this.kraftVon = const {},
      this.werteVon = const {},
      this.talentVon = const {},
      this.farbMuster,
      this.farbWunsch = const [],
      this.gegnerKraft = const {},
      this.truppenInventar = const [],
      this.zufall,
      this.schonGezeigt = const [],
      this.titan,
      this.konter,
      this.gegnerFarbe,
      this.regel = KriegsRegel.keine,
      this.regelFarbe,
      this.tankFarbe,
      this.imKrieg = false});

  /// Kriegsregel des aktuellen Allianzkriegs (wirkt im Modus Krieg und bei der Kriegs-Verteidigung)
  final KriegsRegel regel;

  /// Farbe bei „Elementarladung“ / „Steinverstärkung“
  final String? regelFarbe;

  /// Tankfarbe: im Krieg-Angriff die Farbe des GEGNER-Tanks, in der Verteidigung die Farbe des EIGENEN Tanks.
  /// Nicht final: der Krieg-Modus kann je Team eine andere Gegner-Tankfarbe vorgeben.
  String? tankFarbe;

  /// Verteidigung ist eine Kriegs-Verteidigung (dann zählt die Kriegsregel)
  final bool imKrieg;

  /// Wirkt die Kriegsregel in diesem Modus?
  bool regelAktiv(Modus m) => regel != KriegsRegel.keine && (m == Modus.krieg || (m == Modus.verteidigung && imKrieg));

  final Map<String, ({double wert, String? gut, String? schlecht})> _regelCache = {};

  /// Wie gut passt der Held zur Kriegsregel? (0 = neutral)
  ({double wert, String? gut, String? schlecht}) regelVon(Held h) => _regelCache.putIfAbsent(
      h.id,
      () => regelHeld(regel, h,
          farbe: regelFarbe, hauptRolle: hauptRolle(h), haltbarkeit: haltbarkeit(h), schlagkraft: schlagkraft(h)));

  /// Tank-Farbvorteil im Krieg-Angriff: +1 = trifft den Gegner-Tank doppelt, −1 = halber Schaden
  int tankVorteil(Held h) {
    final tf = tankFarbe;
    if (tf == null) return 0;
    return farbVorteil(h.element, tf);
  }

  /// Event-Helfer: Gegner sind überwiegend in dieser Farbe → Farbvorteil zählt
  final String? gegnerFarbe;

  /// Bauplan gegen ein bestimmtes Gegnerteam (Modus.gegner)
  final KonterPlan? konter;

  /// Titan mit Besonderheiten (für den Titan-Modus)
  final TitanInfo? titan;

  /// Gewünschte Farbverteilung, z. B. [2, 2, 1] oder [3, 1, 1] (Summe 5). null = egal
  final List<int>? farbMuster;

  /// Feste Farbe je Gruppe im Muster (gleiche Reihenfolge), null = beliebige Farbe
  final List<String?> farbWunsch;

  /// Wie viele Helden passen nicht zur gewünschten Farbverteilung? (0 = passt)
  /// Funktioniert auch für halbe Teams: zählt nur, was sich nicht mehr einfügen lässt.
  int farbFehler(List<Held> t) {
    final muster = farbMuster;
    if (muster == null || muster.isEmpty) return 0;
    final anzahl = <String, int>{};
    for (final h in t) {
      anzahl[h.element] = (anzahl[h.element] ?? 0) + 1;
    }
    var platziert = 0;
    final festeFarben = <String>{};
    final freieGruppen = <int>[];
    for (var i = 0; i < muster.length; i++) {
      final f = i < farbWunsch.length ? farbWunsch[i] : null;
      if (f != null && festeFarben.add(f)) {
        platziert += math.min(anzahl[f] ?? 0, muster[i]);
      } else {
        freieGruppen.add(muster[i]);
      }
    }
    // Übrige Farben auf die freien Gruppen verteilen: größte Farbe in die größte Gruppe
    final rest = [for (final e in anzahl.entries) if (!festeFarben.contains(e.key)) e.value]..sort((x, y) => y.compareTo(x));
    freieGruppen.sort((x, y) => y.compareTo(x));
    for (var i = 0; i < math.min(rest.length, freieGruppen.length); i++) {
      platziert += math.min(rest[i], freieGruppen[i]);
    }
    return t.length - platziert;
  }

  /// Text zur Farbwahl, z. B. „2× Eis (blau), 2× beliebig, 1× beliebig“
  String farbText() {
    final muster = farbMuster;
    if (muster == null) return '';
    return [
      for (var i = 0; i < muster.length; i++)
        '${muster[i]}× ${(i < farbWunsch.length ? farbWunsch[i] : null) == null ? tx('beliebig', 'any') : _farbName(farbWunsch[i]!)}',
    ].join(', ');
  }

  final Map<String, double> _rauschen = {};
  double _rauschenVon(Held h) => zufall == null ? 0 : _rauschen.putIfAbsent(h.basisId, () => zufall!.nextDouble() * 0.10);

  /// Jedem Helden die beste eigene Truppe seiner Farbe zuteilen (jede Truppe einmal pro Team)
  Map<String, EigeneTruppe> truppenZuteilen(List<Held> team, Modus m) {
    if (truppenInventar.isEmpty) return const {};
    final wissen = truppenVon(db);
    final rest = <EigeneTruppe, int>{for (final t in truppenInventar) t: t.anzahl};
    final out = <String, EigeneTruppe>{};
    // Langsame Helden zuerst – ihnen hilft Mana am meisten
    final reihenfolge = [...team]..sort((x, y) => tempoWert(x.tempoId).compareTo(tempoWert(y.tempoId)));
    for (final h in reihenfolge) {
      EigeneTruppe? beste;
      var besterWert = -1.0;
      for (final e in rest.entries) {
        if (e.value <= 0 || e.key.farbe != h.element) continue;
        final w = wissen.truppenWert(e.key, h, m, rollen(h));
        if (w > besterWert) {
          besterWert = w;
          beste = e.key;
        }
      }
      if (beste != null) {
        out[h.id] = beste;
        rest[beste] = rest[beste]! - 1;
      }
    }
    return out;
  }

  int kraftGegner(Held h) => gegnerKraft[h.id] ?? (h.kraft * 1.1).round();

  Datenbank get db => a.db;
  int kraft(Held h) => kraftVon[h.id] ?? h.kraft;
  Map<String, int> rollen(Held h) => _rollenCache.putIfAbsent(h.id, () => a.rollenWerte(h));

  // ------------------------------------------------------------------------
  // Überleben und Schlagkraft: Ein Held mit tollen Effekten nützt nichts,
  // wenn er nach einem Treffer umfällt, bevor er zündet.
  // ------------------------------------------------------------------------

  /// Bezugswerte: ein aktueller, voll ausgebauter 5★-Held (ohne Embleme)
  static const double refAngriff = 1450, refVerteidigung = 1450, refLeben = 2650;

  final Map<String, Stand> _standCache = {};

  /// Werte, mit denen der Held wirklich kämpft
  Stand stand(Held h) => _standCache.putIfAbsent(h.id, () {
        final s = werteVon[h.id];
        if (s != null) return s;
        final k = kraftVon[h.id];
        if (k == null || h.kraft <= 0) return Stand(h.angriff, h.verteidigung, h.leben, h.kraft);
        final f = k / h.kraft;
        return Stand((h.angriff * f).round(), (h.verteidigung * f).round(), (h.leben * f).round(), k);
      });

  /// Wie viel hält der Held aus? 1.0 ≈ aktueller, voll ausgebauter 5★-Held
  double haltbarkeit(Held h) {
    final s = stand(h);
    return 0.6 * s.leben / refLeben + 0.4 * s.verteidigung / refVerteidigung;
  }

  /// Wie hart schlägt der Held zu? 1.0 ≈ aktueller, voll ausgebauter 5★-Held
  double schlagkraft(Held h) => stand(h).angriff / refAngriff;

  final Map<String, double> _wirkungCache = {};

  /// Wie viel von seinen Effekten kommt wirklich an? (0.15 … 1.0)
  /// Unter etwa 70 % eines aktuellen Helden fällt der Nutzen schnell ab –
  /// alte oder kaum gelevelte Helden sterben, bevor sie zünden.
  double wirkung(Held h, Modus m) => _wirkungCache.putIfAbsent('${m.name}|${h.id}', () {
        final halt = haltbarkeit(h), schlag = schlagkraft(h);
        final mix = switch (m) {
          Modus.verteidigung => 0.75 * halt + 0.25 * schlag,
          Modus.titan => 0.35 * halt + 0.65 * schlag,
          _ => 0.55 * halt + 0.45 * schlag,
        };
        final x = ((mix - 0.45) / 0.45).clamp(0.0, 1.0);
        return 0.15 + 0.85 * x * x * (3 - 2 * x);
      });

  /// Eignung als Tank: Leben und Verteidigung zählen mehr als die Effekte
  double tankWert(Held h) =>
      (0.4 * (rollen(h)['tank'] ?? 0) / 100 + 0.6 * haltbarkeit(h).clamp(0.0, 1.2) / 1.2).clamp(0.0, 1.0);

  /// Abzug für Helden, die zu schwach sind (das schwächste Glied entscheidet oft den Kampf)
  double schwachAbzug(List<Held> t, Modus m) {
    var abzug = 0.0;
    for (final h in t) {
      final w = wirkung(h, m);
      if (w < 0.7) abzug += 0.25 * (0.7 - w);
    }
    return abzug;
  }

  /// Helden, die im Team zu schwach sind – mit Begründung
  List<String> zuSchwach(List<Held> t, Modus m) => [
        for (final h in t)
          if (wirkung(h, m) < 0.5)
            tx('${h.nameL} ist zu schwach (Leben ${stand(h).leben}, Verteidigung ${stand(h).verteidigung}, Angriff ${stand(h).angriff}) – fällt schnell um',
                '${h.nameL} is too weak (HP ${stand(h).leben}, defense ${stand(h).verteidigung}, attack ${stand(h).angriff}) – goes down fast'),
      ];

  static bool _hat(List<Held> t, List<String> fx) => t.any((h) => fx.any(h.effekte.contains));

  static const _heilung = ['heal', 'heal_ot', 'health_boost', 'lifesteal'];
  static const _reinigen = ['cleanse', 'ailment_immune', 'ailment_block'];
  static const _bannen = ['dispel', 'steal_buff'];
  static const _flaeche = ['hit_aoe', 'hit_three'];
  static const _vertRunter = ['def_down', 'elem_def_down', 'dmg_taken_up'];
  static const _manaKontrolle = ['mana_debuff', 'mana_cut', 'special_block'];
  static const _schutz = ['def_up', 'dmg_reduction', 'special_def_up', 'share_damage'];
  static const _tankFx = ['taunt', 'def_up', 'counter', 'dmg_reduction', 'mimic', 'dodge'];

  /// Wie früh kommt die Spezialfähigkeit? (schnelle Helden machen ihre Aufgabe öfter)
  static double tempoWert(String t) => switch (t) {
        'very_fast' => 1.0,
        'fast' => 0.9,
        'average' => 0.75,
        'slow' => 0.55,
        'very_slow' => 0.4,
        _ => 0.75,
      };

  /// Aufgaben im Team je Modus – angepasst an die Kriegsregel
  List<Aufgabe> aufgaben(Modus m) {
    final basis = _grundAufgaben(m);
    if (!regelAktiv(m)) return basis;
    final out = <Aufgabe>[];
    for (final a in basis) {
      switch (regel) {
        case KriegsRegel.blutigerKrieg:
          if (a.key == 'heilung') continue; // Heilung wirkt nicht
          if (a.key == 'vert' || a.key == 'angriff' || a.key == 'schaden') {
            out.add(Aufgabe(a.key, a.name, a.effekte, a.gewicht * 1.3, a.anzahl));
            continue;
          }
        case KriegsRegel.pfeilhagel:
          if (a.key == 'heilung' || a.key == 'schutz') {
            out.add(Aufgabe(a.key, a.name, a.effekte, a.gewicht * 1.4, a.anzahl));
            continue;
          }
        case KriegsRegel.feldhilfe:
          if (a.key == 'vert' || a.key == 'mana') {
            out.add(Aufgabe(a.key, a.name, a.effekte, a.gewicht * 1.25, a.anzahl));
            continue;
          }
        case KriegsRegel.sturmangriff:
        case KriegsRegel.manasturm:
          if (a.key == 'mana' && m != Modus.titan) {
            out.add(Aufgabe(a.key, a.name, a.effekte, a.gewicht * 1.3, a.anzahl));
            continue;
          }
        case KriegsRegel.kriegsausgleich:
          if (a.key == 'angriff' || a.key == 'schutz') {
            out.add(Aufgabe(a.key, a.name, a.effekte, a.gewicht * 0.6, a.anzahl));
            continue;
          }
        default:
          break;
      }
      out.add(a);
    }
    if (regel == KriegsRegel.feldhilfe) {
      out.add(Aufgabe('heilblock', tx('Heilung blockieren', 'Heal block'), const ['heal_block'], 0.9, 1));
    }
    if (regel == KriegsRegel.untoteHorde) {
      out.add(Aufgabe('lakaien', tx('Lakaien', 'Minions'), const ['minions', 'mega_minions'], 0.6, 1));
    }
    return out;
  }

  List<Aufgabe> _grundAufgaben(Modus m) => switch (m) {
        Modus.verteidigung => [
            Aufgabe('tank', tx('Tank', 'Tank'), _tankFx, 1.6, 1),
            Aufgabe('schaden', tx('Flächenschaden', 'AoE damage'), _flaeche, 1.2, 2),
            Aufgabe('mana', tx('Mana-Kontrolle', 'Mana control'), _manaKontrolle, 0.8, 1),
            Aufgabe('heilung', tx('Heilung', 'Healing'), _heilung, 0.8, 1),
            Aufgabe('bannen', tx('Bannen', 'Dispel'), _bannen, 0.6, 1),
            Aufgabe('reinigen', tx('Reinigen', 'Cleanse'), _reinigen, 0.6, 1),
            Aufgabe('vert', tx('Verteidigung runter', 'Defense down'), _vertRunter, 0.5, 1),
          ],
        Modus.titan => [
            Aufgabe('vert', tx('Verteidigung runter', 'Defense down'), _vertRunter, 2.2, 1),
            Aufgabe('angriff', tx('Angriff hoch', 'Attack up'), const ['atk_up'], 1.6, 1),
            Aufgabe('krit', tx('Krit hoch', 'Crit up'), const ['crit_up'], 0.6, 1),
            Aufgabe('heilung', tx('Heilung', 'Healing'), _heilung, 0.6, 1),
            Aufgabe('reinigen', tx('Reinigen', 'Cleanse'), _reinigen, 0.3, 1),
            Aufgabe('mana', tx('Mana hoch', 'Mana up'), const ['mana_up', 'mana_gain'], 0.4, 1),
          ],
        _ => [
            Aufgabe('heilung', tx('Heilung', 'Healing'), _heilung, 1.2, 1),
            Aufgabe('reinigen', tx('Reinigen', 'Cleanse'), _reinigen, 1.1, 1),
            Aufgabe('vert', tx('Verteidigung runter', 'Defense down'), _vertRunter, 1.2, 1),
            Aufgabe('bannen', tx('Bannen', 'Dispel'), _bannen, 1.0, 1),
            Aufgabe('schaden', tx('Schaden', 'Damage'), const ['hit_aoe', 'hit_three', 'hit_single', 'extra_attack'], 1.0, 2),
            Aufgabe('angriff', tx('Angriff hoch', 'Attack up'), const ['atk_up', 'crit_up'], 0.6, 1),
            Aufgabe('mana', tx('Mana-Kontrolle', 'Mana control'), _manaKontrolle, 0.5, 1),
            Aufgabe('schutz', tx('Schutz', 'Protection'), _schutz, 0.4, 1),
          ],
      };

  /// Erfüllung der Aufgaben: der schnellste passende Held zählt voll, weitere nur wenig
  ({double wert, double max, Map<String, List<String>> zuordnung}) _aufgabenWert(List<Held> t, Modus m) {
    var wert = 0.0, max = 0.0;
    final zuordnung = <String, List<String>>{};
    for (final auf in aufgaben(m)) {
      max += auf.gewicht * (auf.anzahl == 1 ? 1 : 1.5);
      double nutzen(Held h) => tempoWert(h.tempoId) * wirkung(h, m);
      final anbieter = t.where((h) => auf.effekte.any(h.effekte.contains)).toList()
        ..sort((x, y) => nutzen(y).compareTo(nutzen(x)));
      if (auf.key == 'tank' && t.isNotEmpty) {
        // Tank: viel Leben/Verteidigung plus Verteidigungseffekte (bei fester Tankfarbe nur Helden dieser Farbe)
        final tf = m == Modus.verteidigung ? tankFarbe : null;
        final moeglich = tf == null ? t : t.where((h) => h.element == tf).toList();
        if (moeglich.isEmpty) continue;
        final bester = moeglich.reduce((x, y) => tankWert(x) >= tankWert(y) ? x : y);
        wert += auf.gewicht * tankWert(bester);
        zuordnung.putIfAbsent(bester.id, () => []).add(auf.name);
        continue;
      }
      for (var i = 0; i < anbieter.length; i++) {
        final faktor = i == 0 ? 1.0 : (i < auf.anzahl ? 0.5 : 0.08);
        wert += auf.gewicht * faktor * nutzen(anbieter[i]);
        if (i < auf.anzahl) zuordnung.putIfAbsent(anbieter[i].id, () => []).add(auf.name);
      }
    }
    return (wert: wert, max: max, zuordnung: zuordnung);
  }

  // ------------------------------------------------------------------------
  // Bewertung eines Teams
  // ------------------------------------------------------------------------
  double teamWert(List<Held> t, Modus m, {String? titanFarbe, List<Held> gegner = const []}) {
    if (t.isEmpty) return 0;
    if (m == Modus.gegner && gegner.isNotEmpty) {
      return _logit(t, gegner) + 0.5 * _aufgabenAnteil(t, Modus.angriff) + 0.1 * _kraftAnteil(t) - 2 * schwachAbzug(t, Modus.angriff);
    }
    final aufgabe = _aufgabenAnteil(t, m);
    final kraftA = _kraftAnteil(t);
    // Echte Kampfkraft: Leben, Verteidigung, Angriff (nicht nur die Stärke-Zahl)
    final wirk = t.map((h) => wirkung(h, m)).reduce((x, y) => x + y) / t.length;
    final staerke = 0.4 * kraftA + 0.6 * wirk;
    final tempo = t.map((h) => tempoWert(h.tempoId)).reduce((x, y) => x + y) / t.length;

    var extra = 0.0;
    if (m == Modus.verteidigung) {
      final farben = t.map((h) => h.element).toSet().length;
      extra += farben >= 3 ? 0.04 : 0;
    }
    if (m == Modus.titan && titanFarbe != null) {
      // Farbvorteil ist beim Titan das Wichtigste (doppelter Steinschaden)
      final vorteil = t.map((h) => farbVorteil(h.element, titanFarbe)).reduce((x, y) => x + y) / t.length;
      extra += 0.35 * vorteil;
      extra += _titanExtra(t).wert;
    }
    final gf = gegnerFarbe;
    if (gf != null && m != Modus.titan) {
      // Doppelter Schaden gegen die Gegner, halber Schaden mit der falschen Farbe
      final vorteil = t.map((h) => farbVorteil(h.element, gf)).reduce((x, y) => x + y) / t.length;
      extra += 0.25 * vorteil;
    }
    extra += harmonie(t, m).wert;
    extra += zusammenspiel(t, m).wert;
    // Wer sich selbst schwächt, ist nur mit gutem Grund im Team
    extra -= 0.02 * t.where((h) => h.effekte.contains('self_debuff')).length;
    // Zu viele langsame Helden im Angriff
    if (m != Modus.verteidigung) {
      final langsam = t.where((h) => h.tempoId == 'slow' || h.tempoId == 'very_slow').length;
      if (langsam >= 3) extra -= 0.05 * (langsam - 2);
    }
    // Familienboni nach den echten Werten (z. B. +25 % Verteidigung = +0,05)
    extra += (familienBonus(t) * 0.002).clamp(0.0, 0.12);
    // Verteidigung: gleiche Farben, die man nicht auseinander stellen kann, sind ein Risiko
    if (m == Modus.verteidigung) extra -= 0.06 * unvermeidbareNachbarn(t);

    // Kriegsregel: Helden, die zur Regel passen, zählen mehr (Heiler im Blutigen Krieg fast nichts)
    if (regelAktiv(m)) {
      extra += t.map((h) => regelVon(h).wert).reduce((x, y) => x + y) / t.length;
      if (regelMitFarbe(regel) && regelFarbe != null) {
        final n = t.where((h) => h.element == regelFarbe).length;
        if (n >= 3) extra += 0.04;
      }
    }
    // Krieg-Angriff gegen eine Tankfarbe: Helden mit Farbvorteil brechen den Tank, Helden mit Nachteil machen halben Schaden
    if (m == Modus.krieg && tankFarbe != null) {
      final stark = t.where((h) => tankVorteil(h) == 1).length;
      final schwach = t.where((h) => tankVorteil(h) == -1).length;
      extra += 0.30 * stark / t.length - 0.20 * schwach / t.length;
    }
    // Verteidigung mit fester Tankfarbe: ohne Helden dieser Farbe geht es nicht
    if (m == Modus.verteidigung && tankFarbe != null && !t.any((h) => h.element == tankFarbe)) {
      extra -= t.length >= 3 ? 0.5 : 0.1;
    }

    extra -= schwachAbzug(t, m);

    // Aufgaben und echte Kampfkraft – ein Held muss seine Aufgabe auch überleben
    return 0.45 * aufgabe + 0.35 * staerke + 0.10 * tempo + extra;
  }

  /// Hauptrolle eines Helden – daran sieht man, ob ein Team ausgewogen ist
  static String hauptRolle(Held h) {
    final fx = h.effekte;
    bool hat(List<String> l) => l.any(fx.contains);
    final reinigt = hat(_reinigen);
    final flaeche = hat(_flaeche);
    final einzel = fx.contains('hit_single') && !flaeche;
    // Reinigen allein macht keinen Heiler: ein Flächen-Angreifer, der nebenbei reinigt, ist ein Unterstützer
    final heilt = hat(_heilung) || (reinigt && !flaeche && !einzel);
    final stuetzt = hat(_vertRunter) || fx.contains('atk_up') || hat(_bannen) || hat(_manaKontrolle) || reinigt ||
        hat(const ['cleanse_block', 'heal_block', 'buff_block', 'dmg_taken_up']);
    if (hat(const ['taunt', 'mimic']) || (fx.contains('counter') && hat(const ['def_up', 'dmg_reduction']))) return 'tank';
    if (heilt && !flaeche && !einzel) return 'heiler';
    if (heilt && (flaeche || einzel)) return stuetzt ? 'unterstuetzer' : 'heiler';
    if (einzel) return stuetzt ? 'unterstuetzer' : 'sniper';
    if (flaeche) return stuetzt ? 'unterstuetzer' : 'flaeche';
    if (stuetzt) return 'unterstuetzer';
    return 'sonstiges';
  }

  static String rollenName(String r) => switch (r) {
        'tank' => 'Tank',
        'heiler' => tx('Heiler', 'Healer'),
        'sniper' => tx('Sniper (Einzelziel)', 'Sniper (single target)'),
        'flaeche' => tx('Flächenschaden', 'AoE damage'),
        'unterstuetzer' => tx('Unterstützer', 'Support'),
        _ => tx('Sonstiges', 'Other'),
      };

  /// Zu viele Helden derselben Rolle bringen nichts (4 Heiler, 4 Sniper …).
  /// Liefert einen Abzug und die Gründe.
  ({double wert, List<String> gruende}) harmonie(List<Held> t, Modus m) {
    final zaehler = <String, int>{};
    for (final h in t) {
      final r = hauptRolle(h);
      zaehler[r] = (zaehler[r] ?? 0) + 1;
    }
    final grenzen = switch (m) {
      Modus.verteidigung => {'heiler': 1, 'sniper': 2, 'flaeche': 3, 'tank': 1, 'unterstuetzer': 3, 'sonstiges': 1},
      Modus.titan => {'heiler': 1, 'sniper': 3, 'flaeche': 2, 'tank': 1, 'unterstuetzer': 3, 'sonstiges': 1},
      _ => {'heiler': regelAktiv(m) && regel == KriegsRegel.blutigerKrieg ? 0 : 2, 'sniper': 2, 'flaeche': 3, 'tank': 1, 'unterstuetzer': 3, 'sonstiges': 1},
    };
    var wert = 0.0;
    final gruende = <String>[];
    zaehler.forEach((r, n) {
      final zuViel = n - (grenzen[r] ?? 2);
      if (zuViel > 0) {
        wert -= 0.09 * zuViel;
        gruende.add(tx('$n× ${rollenName(r)} – zu viele derselben Rolle', '$n× ${rollenName(r)} – too many of one role'));
      }
    });
    // Angriff braucht mindestens 2 echte Schadensquellen
    if (m != Modus.verteidigung) {
      final schaden = t.where((h) => h.effekte.any((e) => const ['hit_aoe', 'hit_three', 'hit_single'].contains(e))).length;
      if (schaden < 2 && t.length >= 4) {
        wert -= 0.08;
        gruende.add(tx('Zu wenig Schaden im Team', 'Not enough damage in the team'));
      }
    }
    // Helden ohne Aufgabe im Team
    final zuordnung = _aufgabenWert(t, m).zuordnung;
    final mitlaeufer = t.where((h) => !zuordnung.containsKey(h.id)).length;
    wert -= 0.04 * mitlaeufer;
    return (wert: wert, gruende: gruende);
  }

  /// Titan-Besonderheiten: Farb-Bonus, Reflektieren, Buffs/Debuffs entfernen, Titanjäger
  ({double wert, List<String> gut, List<String> schlecht}) _titanExtra(List<Held> t) {
    final ti = titan;
    var w = 0.0;
    final gut = <String>[], schlecht = <String>[];
    if (t.isEmpty) return (wert: 0.0, gut: gut, schlecht: schlecht);
    final jaeger = t.where((h) => h.familie == 'titan_hunter').toList();
    if (jaeger.isNotEmpty) {
      w += 0.03 * jaeger.length;
      gut.add(tx('${jaeger.map((h) => h.nameL).join(', ')}: Titanjäger – mehr Schaden gegen Titanen',
          '${jaeger.map((h) => h.nameL).join(', ')}: titan hunter – more damage vs titans'));
    }
    if (ti == null) return (wert: w, gut: gut, schlecht: schlecht);
    final heilt = _hat(t, _heilung);
    final schuetzt = _hat(t, _schutz);
    if (ti.hat('bonus') && ti.bonusFarbe != null) {
      final n = t.where((h) => h.element == ti.bonusFarbe).length;
      w += 0.15 * n / t.length;
      if (n > 0) {
        gut.add(tx('$n Helden in der Bonus-Farbe ${_farbName(ti.bonusFarbe!)}', '$n heroes in the bonus color ${_farbName(ti.bonusFarbe!)}'));
      }
    }
    if (ti.hat('reflekt') || ti.hat('hart') || ti.selten || ti.sterne >= 11) {
      final faktor = (ti.hat('reflekt') ? 1.0 : 0.0) + (ti.hat('hart') ? 1.0 : 0.0) + (ti.selten || ti.sterne >= 11 ? 0.5 : 0.0);
      if (heilt) {
        w += 0.04 * faktor;
      } else {
        w -= 0.05 * faktor;
        schlecht.add(tx('Keine Heilung – gegen diesen Titan riskant', 'No healing – risky against this titan'));
      }
      if (schuetzt) w += 0.02 * faktor;
    }
    final buffer = t.where((h) => h.effekte.any(const ['atk_up', 'crit_up', 'elem_dmg_up'].contains)).toList();
    final debuffer = t.where((h) => h.effekte.any(_vertRunter.contains)).toList();
    if (ti.hat('bannt')) {
      if (debuffer.isNotEmpty) w += 0.05;
      w -= 0.02 * buffer.where((h) => !debuffer.contains(h)).length;
      if (debuffer.isEmpty) {
        schlecht.add(tx('Titan entfernt Buffs, aber niemand senkt seine Verteidigung', 'Titan removes buffs, but nobody lowers its defense'));
      }
    }
    if (ti.hat('reinigt')) {
      if (buffer.isNotEmpty) w += 0.05;
      w -= 0.02 * debuffer.where((h) => !buffer.contains(h)).length;
      if (buffer.isEmpty) {
        schlecht.add(tx('Titan entfernt Debuffs, aber niemand verstärkt den eigenen Angriff', 'Titan removes debuffs, but nobody boosts your attack'));
      }
    }
    return (wert: w, gut: gut, schlecht: schlecht);
  }

  // ------------------------------------------------------------------------
  // Spielplan: in welcher Reihenfolge zünden, wen zuerst angreifen, Tipps
  // ------------------------------------------------------------------------

  /// Reihenfolge zum Zünden der Spezialfähigkeiten
  List<Held> zuendReihenfolge(List<Held> t, Modus m) {
    int prio(Held h) {
      final fx = h.effekte;
      if (m != Modus.titan && fx.any(_manaKontrolle.contains)) return 0;
      if (fx.any(_vertRunter.contains)) return 1;
      if (fx.any(const ['atk_up', 'crit_up', 'elem_dmg_up', 'mana_up', 'mana_gain'].contains)) return 2;
      if (fx.any(_treffer.contains) || fx.any(const ['dot', 'dot_poison', 'dot_burn', 'dot_bleed'].contains)) return 3;
      if (fx.any(_heilung.contains) || fx.any(_reinigen.contains)) return 4;
      return 3;
    }

    final out = [...t];
    out.sort((x, y) {
      final p = prio(x).compareTo(prio(y));
      if (p != 0) return p;
      // Bei Schadenshelden: der stärkste zuletzt (er profitiert von allen Buffs)
      if (prio(x) == 3) return kraft(x).compareTo(kraft(y));
      return tempoWert(y.tempoId).compareTo(tempoWert(x.tempoId));
    });
    return out;
  }

  String _warum(Held h, Modus m) {
    final fx = h.effekte;
    if (m != Modus.titan && fx.any(_manaKontrolle.contains)) return tx('bremst das Mana der Gegner', 'slows enemy mana');
    if (fx.any(_vertRunter.contains)) return tx('senkt die Verteidigung', 'lowers defense');
    if (fx.contains('atk_up')) return tx('erhöht euren Angriff', 'raises your attack');
    if (fx.contains('crit_up')) return tx('erhöht die Krit-Chance', 'raises crit chance');
    if (fx.contains('elem_dmg_up')) return tx('verstärkt den Elementschaden', 'boosts element damage');
    if (fx.any(const ['mana_up', 'mana_gain'].contains)) return tx('lädt die anderen schneller auf', 'charges the others faster');
    if (fx.any(_flaeche.contains)) return tx('Flächenschaden', 'AoE damage');
    if (fx.any(_treffer.contains)) return tx('Schaden', 'damage');
    if (fx.any(_heilung.contains)) return tx('heilt', 'heals');
    if (fx.any(_reinigen.contains)) return tx('reinigt', 'cleanses');
    return rollenName(hauptRolle(h));
  }

  List<String> spielplan(List<Held> t, Modus m, {List<Held> gegner = const []}) {
    if (t.isEmpty) return const [];
    final plan = <String>[];
    if (regelAktiv(m)) {
      final tipp = regelTipp(regel, farbe: regelFarbe);
      if (tipp.isNotEmpty) plan.add(tipp);
    }
    final tf = tankFarbe;
    if (m == Modus.krieg && tf != null) {
      final stark = starkGegen(tf);
      final n = t.where((h) => tankVorteil(h) == 1).length;
      if (stark != null) {
        plan.add(tx('Gegen ${_farbName(tf)}-Tanks: ${_farbName(stark)} trifft doppelt ($n von ${t.length} Helden). Steine in der Mitte (unter dem Tank) in ${_farbName(stark)} kombinieren – so bricht der Tank zuerst.',
            'Against ${_farbName(tf)} tanks: ${_farbName(stark)} hits double ($n of ${t.length} heroes). Match ${_farbName(stark)} tiles in the middle (under the tank) so the tank breaks first.'));
      }
    }
    if (m == Modus.verteidigung) {
      if (t.length == 5) {
        plan.add(tx('Mitte (Tank): ${t[2].nameL} – bekommt die meisten Steine ab, deshalb der robusteste Held.',
            'Center (tank): ${t[2].nameL} – takes most tiles, so the sturdiest hero goes here.'));
        plan.add(tx('Flanken außen: ${t[0].nameL} und ${t[4].nameL} – werden seltener getroffen und laden ihre Spezialfähigkeit oft zuerst.',
            'Outer flanks: ${t[0].nameL} and ${t[4].nameL} – get hit less and often charge their special first.'));
        plan.add(tx('Flügel: ${t[1].nameL} und ${t[3].nameL} – stützen den Tank.', 'Wings: ${t[1].nameL} and ${t[3].nameL} – support the tank.'));
        final nachbarn = [for (var i = 0; i < 4; i++) if (t[i].element == t[i + 1].element) '${t[i].nameL}/${t[i + 1].nameL}'];
        if (nachbarn.isEmpty) {
          plan.add(tx('Keine gleiche Farbe nebeneinander – ein Gegner mit Farbvorteil kann nicht zwei Helden auf einmal doppelt treffen.',
              'No same color side by side – an enemy with color advantage can\'t hit two heroes double at once.'));
        } else {
          plan.add(tx('Achtung: gleiche Farbe nebeneinander (${nachbarn.join(', ')}) – bei dieser Farbverteilung nicht vermeidbar.',
              'Careful: same color side by side (${nachbarn.join(', ')}) – unavoidable with these colors.'));
        }
        final verstaerker = [for (final h in t) if (_zuendRang(h) < 3) h];
        if (verstaerker.isNotEmpty) {
          plan.add(tx(
              'Links nach rechts: Laden mehrere gleichzeitig, zündet das Spiel von links. ${verstaerker.map((h) => '${h.nameL} (${_warum(h, Modus.angriff)})').join(', ')} steht deshalb möglichst links von den Schadenshelden.',
              'Left to right: if several charge at once, the game fires from the left. ${verstaerker.map((h) => '${h.nameL} (${_warum(h, Modus.angriff)})').join(', ')} is placed left of the damage dealers where possible.'));
        }
        final fb = familienBonus(t);
        if (fb > 0) {
          plan.add(tx('Familienbonus aktiv: zusammen +${fb.toStringAsFixed(0)} % (Angriff/Verteidigung/Heilung …).',
              'Family bonus active: +${fb.toStringAsFixed(0)} % in total (attack/defense/healing …).'));
        }
      }
      return plan;
    }
    final reihe = zuendReihenfolge(t, m);
    plan.add(tx('Zünd-Reihenfolge: ${reihe.map((h) => '${h.nameL} (${_warum(h, m)})').join(' → ')}',
        'Firing order: ${reihe.map((h) => '${h.nameL} (${_warum(h, m)})').join(' → ')}'));
    final heiler = t.where((h) => h.effekte.any(_heilung.contains)).toList();
    final reiniger = t.where((h) => h.effekte.any(_reinigen.contains)).toList();
    final banner = t.where((h) => h.effekte.any(_bannen.contains)).toList();

    if (m == Modus.titan) {
      final ti = titan;
      final farbe = ti?.farbe;
      if (farbe != null) {
        final stark = starkGegen(farbe);
        final n = t.where((h) => farbVorteil(h.element, farbe) == 1).length;
        if (stark != null) {
          plan.add(tx('Farbe: ${_farbName(stark)} ist stark gegen den ${_farbName(farbe)}-Titan (doppelter Steinschaden) – $n von ${t.length} Helden haben den Vorteil. Diese Steine bevorzugt kombinieren.',
              'Color: ${_farbName(stark)} is strong against the ${_farbName(farbe)} titan (double tile damage) – $n of ${t.length} heroes have it. Prefer matching these tiles.'));
        }
      }
      plan.add(tx('Auf den Schwachpunkt zielen: Trifft man ihn, ist der Titan betäubt und greift nicht an – genau dann die großen Spezialfähigkeiten zünden.',
          'Aim for the weak spot: a hit stuns the titan so it skips its attack – fire the big specials right then.'));
      if (t.any((h) => h.effekte.any(_vertRunter.contains)) || t.any((h) => h.effekte.contains('atk_up'))) {
        plan.add(tx('Buffs und „Verteidigung runter“ halten nur wenige Züge – die Schadenshelden direkt danach zünden.',
            'Buffs and "defense down" last only a few turns – fire the damage heroes right after.'));
      } else {
        plan.add(tx('Niemand senkt die Verteidigung oder erhöht den Angriff – Kampfgegenstände wie Banner (z. B. Titan-Banner) mitnehmen.',
            'Nobody lowers defense or raises attack – bring battle items like banners (e.g. Titan Banner).'));
      }
      if (heiler.isNotEmpty) {
        plan.add(tx('${heiler.first.nameL} heilt: erst zünden, nachdem der Titan zugeschlagen hat – nicht auf Vorrat.',
            '${heiler.first.nameL} heals: fire after the titan has hit – not in advance.'));
      }
      if (ti != null) {
        if (ti.hat('reflekt')) {
          plan.add(tx('Titan reflektiert Schaden: nicht alle Spezialfähigkeiten auf einmal, Heilung bereithalten.',
              'Titan reflects damage: don\'t fire every special at once, keep healing ready.'));
        }
        if (ti.hat('bannt')) {
          plan.add(tx('Titan entfernt Buffs: „Angriff hoch“ erst unmittelbar vor dem Schaden zünden.',
              'Titan removes buffs: fire "attack up" right before the damage.'));
        }
        if (ti.hat('reinigt')) {
          plan.add(tx('Titan entfernt Debuffs: „Verteidigung runter“ direkt vor den Schadenshelden.',
              'Titan removes debuffs: fire "defense down" right before the damage heroes.'));
        }
        if (ti.hat('bonus') && ti.bonusFarbe != null) {
          plan.add(tx('Farb-Bonus: Helden in ${_farbName(ti.bonusFarbe!)} machen mehr Schaden – deren Steine nicht verschwenden.',
              'Color bonus: ${_farbName(ti.bonusFarbe!)} heroes deal more damage – don\'t waste their tiles.'));
        }
      }
      plan.add(tx('Die Helden stehen im Team in dieser Reihenfolge (links → rechts), damit du beim Zünden nicht suchen musst.',
          'The heroes are lined up in this order (left → right) so you don\'t have to search while firing.'));
      return plan;
    }

    if (gegner.isNotEmpty) {
      // Wen zuerst ausschalten?
      double gefahr(Held g) {
        final fx = g.effekte;
        var w = 0.0;
        if (fx.any(const ['revive', 'self_revive'].contains)) w += 3;
        if (fx.any(_heilung.contains)) w += 2;
        if (fx.any(_manaKontrolle.contains)) w += 1.5;
        if (fx.any(_bannen.contains) && t.any((h) => h.effekte.any(const ['atk_up', 'def_up', 'crit_up'].contains))) w += 1.5;
        if (fx.any(_flaeche.contains)) w += 1;
        if (fx.contains('taunt')) w -= 1;
        w += tempoWert(g.tempoId) * 2;
        return w;
      }

      String grund(Held g) {
        final fx = g.effekte;
        final l = <String>[
          if (fx.any(const ['revive', 'self_revive'].contains)) tx('belebt wieder', 'revives'),
          if (fx.any(_heilung.contains)) tx('heilt', 'heals'),
          if (fx.any(_manaKontrolle.contains)) tx('bremst euer Mana', 'slows your mana'),
          if (fx.any(_bannen.contains)) tx('bannt eure Buffs', 'dispels your buffs'),
          if (fx.any(_flaeche.contains)) tx('Flächenschaden', 'AoE damage'),
          if (g.tempoId == 'fast' || g.tempoId == 'very_fast') tx('schnell', 'fast'),
        ];
        return l.isEmpty ? rollenName(hauptRolle(g)) : l.take(3).join(', ');
      }

      final kz = konter?.ziele;
      final ziele = kz != null ? [for (final z in kz) z.held] : ([...gegner]..sort((x, y) => gefahr(y).compareTo(gefahr(x))));
      String warum(Held g) => kz?.firstWhere((z) => identical(z.held, g)).grund ?? grund(g);
      plan.add(tx('Zuerst ausschalten: ${ziele.take(2).map((g) => '${g.nameL} (${warum(g)})').join(', dann ')}.',
          'Take out first: ${ziele.take(2).map((g) => '${g.nameL} (${warum(g)})').join(', then ')}.'));
      final tank = gegner.length >= 3 ? gegner[2] : gegner.first;
      final gegenTank = t.where((h) => farbVorteil(h.element, tank.element) == 1).length;
      if (gegenTank >= 3) {
        plan.add(tx('$gegenTank Helden haben Farbvorteil gegen den Tank ${tank.nameL} – ihr könnt ihn direkt durchbrechen.',
            '$gegenTank heroes are strong against the tank ${tank.nameL} – you can break through directly.'));
      } else {
        plan.add(tx('Gegen den Tank ${tank.nameL} habt ihr kaum Farbvorteil – Steine lieber unter den Flanken kombinieren (Steine treffen den Gegner über ihrer Spalte).',
            'Little color advantage vs the tank ${tank.nameL} – match tiles under the flanks instead (tiles hit the enemy above their column).'));
      }
      final buffGegner = gegner.where((g) => g.effekte.any(const ['atk_up', 'def_up', 'dodge', 'dmg_reduction', 'counter'].contains)).toList();
      if (banner.isNotEmpty && buffGegner.isNotEmpty) {
        plan.add(tx('${banner.first.nameL} erst bannen, wenn ${buffGegner.first.nameL} seine Buffs gezündet hat.',
            'Fire ${banner.first.nameL}\'s dispel after ${buffGegner.first.nameL} has cast its buffs.'));
      }
      final leidGegner = gegner.where((g) => g.effekte.any(const ['def_down', 'atk_down', 'dot', 'dot_poison', 'dot_burn', 'mana_debuff', 'acc_down'].contains)).toList();
      if (reiniger.isNotEmpty && leidGegner.isNotEmpty) {
        plan.add(tx('${reiniger.first.nameL} aufheben, bis ${leidGegner.first.nameL} seine Leiden verteilt hat – dann reinigen.',
            'Save ${reiniger.first.nameL} until ${leidGegner.first.nameL} has applied its ailments – then cleanse.'));
      }
    } else {
      if (reiniger.isNotEmpty) {
        plan.add(tx('${reiniger.first.nameL} aufheben, bis ihr Leiden habt – dann reinigen.', 'Save ${reiniger.first.nameL} until you have ailments – then cleanse.'));
      }
      if (banner.isNotEmpty) {
        plan.add(tx('${banner.first.nameL} zünden, wenn der Gegner Buffs hat.', 'Fire ${banner.first.nameL} when the enemy has buffs.'));
      }
    }
    if (heiler.isNotEmpty) {
      plan.add(tx('${heiler.first.nameL} heilt – nach dem großen Schaden der Gegner zünden, nicht auf Vorrat.',
          '${heiler.first.nameL} heals – fire after the enemy\'s big hit, not in advance.'));
    }
    return plan;
  }

  static const _treffer = ['hit_aoe', 'hit_three', 'hit_single', 'hit_spread', 'hit_random', 'hit_chain', 'hit_edges', 'extra_attack'];

  /// Wie gut sich die Helden gegenseitig unterstützen: Verstärker brauchen
  /// Schadensmacher, Mana-Helfer brauchen langsame Helden, gleiche Buffs
  /// überschreiben sich im Spiel (sie stapeln nicht).
  ({double wert, List<String> gut, List<String> schlecht}) zusammenspiel(List<Held> t, Modus m) {
    var wert = 0.0;
    final gut = <String>[];
    final schlecht = <String>[];
    if (t.length < 3) return (wert: 0.0, gut: gut, schlecht: schlecht);
    List<Held> mit(List<String> fx) => t.where((h) => fx.any(h.effekte.contains)).toList();
    String namen(Iterable<Held> l) => l.map((h) => h.nameL).join(', ');
    final schadenMacher = mit(_treffer);

    // 1) Angriff hoch / Krit hoch verstärkt die Schadensmacher
    final booster = mit(const ['atk_up', 'crit_up']);
    if (m != Modus.verteidigung && booster.isNotEmpty) {
      final profitieren = schadenMacher.where((h) => !booster.contains(h)).toList();
      if (profitieren.length >= 2) {
        wert += 0.04;
        gut.add(tx('${booster.first.nameL} verstärkt den Schaden von ${namen(profitieren.take(3))}',
            '${booster.first.nameL} boosts the damage of ${namen(profitieren.take(3))}'));
      }
    }
    // 2) Verteidigung runter öffnet den Gegner für die Schadensmacher
    final oeffner = mit(_vertRunter);
    if (oeffner.isNotEmpty) {
      final profitieren = schadenMacher.where((h) => !oeffner.contains(h)).toList();
      if (profitieren.length >= 2) {
        wert += 0.04;
        gut.add(tx('${oeffner.first.nameL} senkt die Verteidigung – ${namen(profitieren.take(3))} treffen härter',
            '${oeffner.first.nameL} lowers defense – ${namen(profitieren.take(3))} hit harder'));
      }
    }
    // 3) Mana-Helfer machen langsame Helden schneller
    final manaHelfer = mit(const ['mana_up', 'mana_gain']);
    final langsam = t.where((h) => (h.tempoId == 'slow' || h.tempoId == 'very_slow') && !manaHelfer.contains(h)).toList();
    if (manaHelfer.isNotEmpty && langsam.isNotEmpty) {
      wert += 0.02 + 0.01 * math.min(langsam.length, 2);
      gut.add(tx('${manaHelfer.first.nameL} lädt die langsamen ${namen(langsam)} schneller auf',
          '${manaHelfer.first.nameL} charges the slow ${namen(langsam)} faster'));
    }
    // 4) Schaden über Zeit + „mehr Schaden erhalten“ / längere Leiden
    final dot = mit(const ['dot', 'dot_poison', 'dot_burn', 'dot_bleed', 'dot_water', 'dot_frost', 'dot_sand', 'dot_curse']);
    final dotHilfe = mit(const ['ailment_turns_up', 'dmg_taken_up']);
    if (dotHilfe.isNotEmpty) {
      final helfer = dotHilfe.first;
      final profitiert = (helfer.effekte.contains('dmg_taken_up') ? schadenMacher : dot).where((h) => h != helfer).toList();
      if (profitiert.isNotEmpty) {
        wert += 0.02;
        gut.add(helfer.effekte.contains('dmg_taken_up')
            ? tx('${helfer.nameL} lässt das Ziel mehr Schaden erleiden – ${namen(profitiert.take(3))} profitieren',
                '${helfer.nameL} makes the target take more damage – ${namen(profitiert.take(3))} benefit')
            : tx('${helfer.nameL} verlängert die Leiden von ${namen(profitiert.take(2))}',
                '${helfer.nameL} extends the ailments of ${namen(profitiert.take(2))}'));
      }
    }
    // 5) Tank + Heiler halten zusammen (vor allem Verteidigung/Titan)
    final tanks = t.where((h) => hauptRolle(h) == 'tank').toList();
    final heiler = mit(_heilung);
    if (tanks.isNotEmpty && heiler.any((h) => !tanks.contains(h)) && m != Modus.titan) {
      wert += 0.02;
    }
    // 6) Farb-Stapel mit Element-Verstärkung (z. B. 3× Rot + „Feuerschaden hoch“)
    if (m == Modus.angriff || m == Modus.titan || m == Modus.gegner) {
      final farben = <String, int>{};
      for (final h in t) {
        farben[h.element] = (farben[h.element] ?? 0) + 1;
      }
      final stapel = farben.entries.where((e) => e.value >= 3).toList();
      if (stapel.isNotEmpty && mit(const ['elem_dmg_up', 'elem_def_down']).isNotEmpty) {
        wert += 0.03;
        gut.add(tx('Farb-Stapel: ${stapel.first.value}× ${_farbName(stapel.first.key)} mit Element-Verstärkung',
            'Color stack: ${stapel.first.value}× ${_farbName(stapel.first.key)} with element boost'));
      }
    }
    // 7) Gleiche Buffs/Debuffs überschreiben sich – doppelt bringt fast nichts
    for (final gruppe in const [
      ['atk_up'],
      ['def_down'],
      ['def_up'],
      ['mana_up'],
    ]) {
      final reine = t.where((h) {
        if (!gruppe.any(h.effekte.contains)) return false;
        // Nur zählen, wenn der Held sonst wenig mitbringt (reiner Buffer)
        return !h.effekte.any(_treffer.contains) || h.effekte.length <= 3;
      }).toList();
      if (reine.length >= 2) {
        wert -= 0.03 * (reine.length - 1);
        schlecht.add(tx('${namen(reine)} geben denselben Effekt – der überschreibt sich im Spiel',
            '${namen(reine)} give the same effect – it overwrites itself in the game'));
      }
    }

    // ---------------- Fähigkeiten, die zusammenarbeiten (Kombos) ----------------
    final vert = m == Modus.verteidigung;
    // Halte-Kombos zählen in der Verteidigung mehr (der Gegner muss durch)
    final halteFaktor = vert ? 1.5 : (m == Modus.titan ? 0.6 : 1.0);
    void kombo(double w, String de, String en) {
      wert += w;
      gut.add(tx(de, en));
    }

    List<Held> andere(List<Held> l, List<Held> ohne) => l.where((h) => !ohne.contains(h)).toList();
    final buffGeber = mit(const ['def_up', 'atk_up', 'counter', 'dodge', 'dmg_reduction', 'heal_ot', 'health_boost', 'special_def_up', 'crit_up']);
    final heilerAlle = mit(_heilung);
    final wiederbeleber = mit(const ['revive']);
    final selbstZurueck = andere(mit(const ['self_revive']), wiederbeleber);
    final gegenangriff = mit(const ['counter']);
    final spott = mit(const ['taunt']);
    final schutzVorBannen = mit(const ['dispel_protect']);
    final immun = mit(const ['ailment_immune', 'ailment_block']);
    final reiniger = mit(_reinigen);

    // 8) Schutz vor Bannen: die eigenen Buffs bleiben stehen
    if (schutzVorBannen.isNotEmpty) {
      final geschuetzt = andere(buffGeber, schutzVorBannen);
      if (geschuetzt.isNotEmpty) {
        kombo(0.035 * halteFaktor, '${schutzVorBannen.first.nameL} schützt die Buffs von ${namen(geschuetzt.take(3))} vor Bannen',
            '${schutzVorBannen.first.nameL} protects the buffs of ${namen(geschuetzt.take(3))} from dispel');
      }
    }
    // 9) Gegenangriff + Heilung/Schutz: Das Team hält aus und schlägt bei jedem Treffer zurück
    if (gegenangriff.isNotEmpty) {
      final halter = andere(mit([..._heilung, 'def_up', 'dmg_reduction', 'revive', 'special_def_up']), gegenangriff);
      if (halter.length >= 2) {
        kombo(0.045 * halteFaktor, 'Gegenangriff von ${gegenangriff.first.nameL} + Heilung/Schutz von ${namen(halter.take(3))}: das Team hält aus und schlägt bei jedem Treffer zurück',
            'Counterattack from ${gegenangriff.first.nameL} + healing/protection from ${namen(halter.take(3))}: the team endures and hits back on every hit');
      }
      if (spott.isNotEmpty) {
        kombo(0.03, '${spott.first.nameL} zieht mit Spott die Treffer auf sich – der Gegenangriff schlägt dabei jedes Mal zurück',
            '${spott.first.nameL} taunts all hits – the counterattack strikes back every time');
      }
    }
    // 10) Wiederbelebung + Heilung: Gefallene kommen zurück und werden gleich wieder hochgeheilt
    if (wiederbeleber.isNotEmpty && andere(heilerAlle, wiederbeleber).isNotEmpty) {
      kombo(0.035 * halteFaktor, '${namen(wiederbeleber.take(2))} belebt gefallene Verbündete wieder, ${namen(andere(heilerAlle, wiederbeleber).take(2))} heilt sie gleich hoch',
          '${namen(wiederbeleber.take(2))} revives fallen allies, ${namen(andere(heilerAlle, wiederbeleber).take(2))} heals them up');
    }
    if (selbstZurueck.isNotEmpty && vert) {
      kombo(0.01 * selbstZurueck.length, '${namen(selbstZurueck.take(2))} steht nach dem Fallen selbst einmal wieder auf (nur sich selbst)',
          '${namen(selbstZurueck.take(2))} comes back once after falling (only themselves)');
    }
    // 11) Spott braucht Schutz: Verteidigung hoch / Schaden verringern / Heilung über Zeit von anderen
    if (spott.isNotEmpty) {
      final schutz = andere(mit(const ['def_up', 'dmg_reduction', 'heal_ot', 'health_boost', 'special_def_up']), spott);
      if (schutz.isNotEmpty) {
        kombo(0.03 * halteFaktor, '${spott.first.nameL} zieht die Treffer, ${namen(schutz.take(2))} hält ihn am Leben',
            '${spott.first.nameL} draws the hits, ${namen(schutz.take(2))} keeps them alive');
      } else {
        wert -= 0.02;
        schlecht.add(tx('${spott.first.nameL} zieht mit Spott alle Treffer, aber niemand schützt ihn (Verteidigung hoch / Schaden verringern)',
            '${spott.first.nameL} taunts all hits, but nobody protects them (defense up / damage reduction)'));
      }
    }
    // 12) Schaden teilen + Flächenheilung
    final teilen = mit(const ['share_damage', 'pain_share']);
    if (teilen.isNotEmpty && andere(heilerAlle, teilen).isNotEmpty) {
      kombo(0.012 * halteFaktor, '${teilen.first.nameL} verteilt erlittenen Schaden auf die anderen, ${namen(andere(heilerAlle, teilen).take(2))} heilt das wieder weg',
          '${teilen.first.nameL} passes received damage to allies, ${namen(andere(heilerAlle, teilen).take(2))} heals it away');
    }
    // 13) Leiden-Immunität schützt das ganze Team (Mana-Bremse, Verteidigung runter …)
    if (immun.isNotEmpty) {
      final selbst = andere(mit(const ['self_debuff']), immun);
      kombo(0.025 * halteFaktor + (selbst.isNotEmpty ? 0.015 : 0), '${immun.first.nameL} macht das Team immun gegen neue Leiden${selbst.isEmpty ? '' : ' – auch gegen den Selbst-Debuff von ${namen(selbst.take(2))}'}',
          '${immun.first.nameL} makes the team immune to new ailments${selbst.isEmpty ? '' : ' – also the self-debuff of ${namen(selbst.take(2))}'}');
    } else {
      // 14) Selbst-Debuff ohne Reiniger ist ein Risiko
      final selbst = mit(const ['self_debuff']);
      if (selbst.isNotEmpty && andere(reiniger, selbst).isEmpty) {
        wert -= 0.02;
        schlecht.add(tx('${namen(selbst.take(2))} schwächt sich selbst – niemand reinigt das', '${namen(selbst.take(2))} debuffs themselves – nobody cleanses it'));
      } else if (selbst.isNotEmpty) {
        kombo(0.015, '${namen(andere(reiniger, selbst).take(1))} reinigt den Selbst-Debuff von ${namen(selbst.take(2))}',
            '${namen(andere(reiniger, selbst).take(1))} cleanses the self-debuff of ${namen(selbst.take(2))}');
      }
    }
    // 15) Reinigung blockiert + Leiden: Der Gegner wird seine Leiden nicht mehr los
    final blockReinigen = mit(const ['cleanse_block']);
    if (blockReinigen.isNotEmpty && m != Modus.titan) {
      final leiden = andere(mit(const ['dot', 'dot_burn', 'dot_bleed', 'dot_poison', 'dot_frost', 'def_down', 'mana_debuff', 'insanity', 'atk_down']), blockReinigen);
      if (leiden.isNotEmpty) {
        kombo(0.03, '${blockReinigen.first.nameL} verhindert das Reinigen – die Leiden von ${namen(leiden.take(3))} bleiben sicher drauf',
            '${blockReinigen.first.nameL} blocks cleansing – the ailments from ${namen(leiden.take(3))} stay on');
      }
    }
    // 16) Buffs blockieren/stehlen + eigener Schaden
    final buffBlock = mit(const ['buff_block', 'steal_buff']);
    if (buffBlock.isNotEmpty && m != Modus.titan && andere(schadenMacher, buffBlock).length >= 2) {
      kombo(0.02, '${buffBlock.first.nameL} verhindert/klaut Gegner-Buffs – der Schaden der anderen kommt voll an',
          '${buffBlock.first.nameL} blocks/steals enemy buffs – the others\' damage lands fully');
    }
    // 17) Heilung + Maximale Leben erhöhen (Überheilung)
    final maxHp = mit(const ['health_boost']);
    if (maxHp.isNotEmpty && andere(heilerAlle, maxHp).isNotEmpty) {
      kombo(0.015 * halteFaktor, '${maxHp.first.nameL} erhöht die maximalen Leben – ${namen(andere(heilerAlle, maxHp).take(1))} heilt darüber hinaus',
          '${maxHp.first.nameL} raises max HP – ${namen(andere(heilerAlle, maxHp).take(1))} heals beyond it');
    }
    // 18) Lauter Heiler/Halter, aber kaum Schaden – außer Gegenangriffe machen den Schaden
    if (heilerAlle.length >= 3 && schadenMacher.length <= 1 && m != Modus.titan) {
      if (gegenangriff.isNotEmpty) {
        kombo(0.02, 'Halte-Team: viel Heilung, der Schaden kommt über die Gegenangriffe von ${gegenangriff.first.nameL}',
            'Sustain team: lots of healing, damage comes from ${gegenangriff.first.nameL}\'s counterattacks');
      } else {
        wert -= 0.04;
        schlecht.add(tx('Viele Heiler, aber kaum Schaden – der Kampf zieht sich, der Gegner heilt mit', 'Many healers but little damage – the fight drags on'));
      }
    }
    // 19) Ausweichen/Schaden verringern + Gegenangriff oder Spott: zäher Tank
    final ausweichen = mit(const ['dodge']);
    if (ausweichen.isNotEmpty && heilerAlle.isNotEmpty && vert) {
      kombo(0.015, '${ausweichen.first.nameL} lässt Treffer ins Leere laufen, Heilung füllt den Rest auf', '${ausweichen.first.nameL} dodges hits, healing covers the rest');
    }
    // 20) Klassen-Talente (Embleme): Wiederbeleben, Ausweichen, Manaschild, Wunde …
    final mitTalent = [
      for (final h in t)
        if ((talentVon[h.id] ?? 0) > 0 && KlassenTalent.alle[h.klasseKey] != null)
          (h, KlassenTalent.alle[h.klasseKey]!, KlassenTalent.alle[h.klasseKey]!.chance(talentVon[h.id]!)),
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    if (mitTalent.isNotEmpty) {
      wert += t.fold(0.0, (s, h) => s + talentNutzen(h, m));
      gut.add(tx(
          'Klassen-Talente: ${mitTalent.take(4).map((x) => '${x.$1.nameL} ${x.$2.anzeige} ${(x.$3 * 100).round()} %').join(', ')}',
          'Class talents: ${mitTalent.take(4).map((x) => '${x.$1.nameL} ${x.$2.anzeige} ${(x.$3 * 100).round()}%').join(', ')}'));
      // Barbaren-Wunde (Blutung) + Blutungs-Markierung eines anderen Helden
      final markierer = t.where((h) => h.effekte.contains('dot_bleed') && h.effekte.contains('dmg_taken_up')).toList();
      final wunde = mitTalent.where((x) => x.$1.klasseKey == 'barbarian' && !markierer.contains(x.$1)).toList();
      if (markierer.isNotEmpty && wunde.isNotEmpty && m != Modus.verteidigung) {
        kombo(0.015, 'Barbaren-Talent „Wunde“ von ${wunde.first.$1.nameL} legt zusätzliche Blutungen – die Markierung von ${markierer.first.nameL} stapelt schneller',
            'Barbarian talent "Wound" of ${wunde.first.$1.nameL} adds extra bleeds – ${markierer.first.nameL}\'s mark stacks faster');
      }
      // Schurken-Ausweichen auf dem Spott-Tank
      final spottSchurke = mitTalent.where((x) => x.$1.klasseKey == 'rogue' && x.$1.effekte.contains('taunt')).toList();
      if (spottSchurke.isNotEmpty) {
        kombo(0.015, '${spottSchurke.first.$1.nameL} zieht mit Spott die Spezialfähigkeiten auf sich und weicht ${(spottSchurke.first.$3 * 100).round()} % davon aus',
            '${spottSchurke.first.$1.nameL} taunts the specials and dodges ${(spottSchurke.first.$3 * 100).round()}% of them');
      }
    }
    return (wert: wert, gut: gut, schlecht: schlecht);
  }

  double _aufgabenAnteil(List<Held> t, Modus m) {
    final w = _aufgabenWert(t, m);
    return w.max == 0 ? 0 : (w.wert / w.max).clamp(0.0, 1.0);
  }

  /// Stärke im Verhältnis zu den 5 stärksten Helden im Pool (0..1)
  double _kraftAnteil(List<Held> t) {
    final schnitt = t.map(kraft).reduce((x, y) => x + y) / t.length;
    final bezug = _poolSpitze ?? 1500;
    return (schnitt / bezug).clamp(0.0, 1.1).toDouble();
  }

  double? _poolSpitze;

  /// Bezugsstärke (Schnitt der 5 stärksten Helden im Pool) – zum Vergleichen zweier Builder
  double? get bezugsStaerke => _poolSpitze;
  set bezugsStaerke(double? v) => _poolSpitze = v;

  // ------------------------------------------------------------------------
  // Gegner: geschätzte Gewinnchance
  // ------------------------------------------------------------------------
  double _logit(List<Held> t, List<Held> gegner, {List<String>? gruende, List<String>? probleme}) {
    var l = 0.0;
    // 1) Stärke
    final eigene = t.map(kraft).reduce((x, y) => x + y) / t.length;
    final fremde = gegner.map(kraftGegner).reduce((x, y) => x + y) / gegner.length;
    final verhaeltnis = fremde <= 0 ? 1.0 : eigene / fremde;
    l += 4 * math.log(verhaeltnis.clamp(0.5, 2.0));
    if (verhaeltnis > 1.05) gruende?.add(tx('Stärker als der Gegner (${(verhaeltnis * 100 - 100).round()} %)', 'Stronger than the enemy (${(verhaeltnis * 100 - 100).round()}%)'));
    if (verhaeltnis < 0.95) probleme?.add(tx('Schwächer als der Gegner (${(100 - verhaeltnis * 100).round()} %)', 'Weaker than the enemy (${(100 - verhaeltnis * 100).round()}%)'));

    // 2) Farben – alle Gegner zählen: Tank am meisten, Flanken mehr als Flügel
    final tankIndex = gegner.length >= 3 ? 2 : 0;
    final tank = gegner[tankIndex];
    double platz(int i) => i == tankIndex ? 0.18 : (gegner.length == 5 && (i == 0 || i == 4) ? 0.08 : 0.05);
    var farbe = 0.0;
    var gegenTank = 0;
    final getroffen = <String>{};
    final bedroher = <String>{};
    for (final h in t) {
      gegenTank += farbVorteil(h.element, tank.element);
      for (var i = 0; i < gegner.length; i++) {
        final g = gegner[i];
        farbe += platz(i) * farbVorteil(h.element, g.element);
        // Umgekehrt: Gegner, die gegen diesen Helden stark sind, treffen ihn doppelt
        if (farbVorteil(g.element, h.element) == 1 && g.effekte.any(_treffer.contains)) {
          farbe -= g.effekte.contains('hit_aoe') ? 0.06 : 0.04;
          getroffen.add(h.nameL);
          bedroher.add(g.nameL);
        }
      }
    }
    l += farbe;
    final stark = starkGegen(tank.element);
    if (gegenTank >= 2) gruende?.add(tx('$gegenTank Helden mit Farbvorteil gegen den Tank ${tank.nameL}', '$gegenTank heroes strong against the tank ${tank.nameL}'));
    if (gegenTank <= -1) {
      probleme?.add(tx('Farbnachteil gegen den Tank ${tank.nameL}${stark == null ? '' : ' – besser ${_farbName(stark)} nehmen'}',
          'Color disadvantage vs the tank ${tank.nameL}${stark == null ? '' : ' – better use ${_farbName(stark)}'}'));
    }
    if (getroffen.length >= 3) {
      probleme?.add(tx('${bedroher.join(', ')} treffen ${getroffen.length} eurer Helden mit doppeltem Farbschaden',
          '${bedroher.join(', ')} hit ${getroffen.length} of your heroes with double color damage'));
    }

    // 3) Gefahren des Gegners: haben wir Konter? (mit Bauplan: gewichtet, Tempo und Ausbau zählen)
    final plan = konter;
    if (plan != null) {
      for (final b in plan.bedarf) {
        // bester Löser: hart > weich, schnell und gut ausgebaut zählt mehr
        var bestWert = 0.0;
        Held? loeser;
        for (final h in t) {
          final q = b.loest(h) * (0.55 + 0.45 * tempoWert(h.tempoId)) * wirkung(h, Modus.angriff);
          if (q > bestWert) {
            bestWert = q;
            loeser = h;
          }
        }
        if (bestWert >= 0.5) {
          l += 0.25 * b.gewicht * bestWert;
          gruende?.add(tx('${b.titel}: ${loeser!.nameL} – gegen ${b.warum}', '${b.titel}: ${loeser!.nameL} – vs ${b.warum}'));
        } else if (bestWert > 0) {
          l += 0.05 * b.gewicht;
          probleme?.add(tx('${b.titel} nur schwach abgedeckt (${loeser!.nameL}) – gegen ${b.warum}',
              '${b.titel} only weakly covered (${loeser!.nameL}) – vs ${b.warum}'));
        } else {
          l -= 0.25 * b.gewicht;
          probleme?.add(tx('Fehlt: ${b.titel} – gegen ${b.warum}', 'Missing: ${b.titel} – vs ${b.warum}'));
        }
      }
    } else {
      for (final key in wichtigeBedrohungen) {
        final bed = db.bedrohungen[key];
        if (bed == null) continue;
        final traeger = gegner.where((g) => g.effekte.contains(key)).toList();
        if (traeger.isEmpty) continue;
        final w = math.min(traeger.length, 2).toDouble();
        final hart = t.where((h) => bed.counters.any(h.effekte.contains)).toList();
        final weich = t.where((h) => bed.weich.any(h.effekte.contains)).toList();
        final immun = t.where((h) => a.schutz(h, key) >= 0.75).length;
        if (hart.isNotEmpty) {
          l += 0.22 * w;
          gruende?.add(tx('${bed.label} (${traeger.map((g) => g.nameL).join(', ')}) gekontert von ${hart.map((h) => h.nameL).join(', ')}',
              '${bed.label} (${traeger.map((g) => g.nameL).join(', ')}) countered by ${hart.map((h) => h.nameL).join(', ')}'));
        } else if (weich.isNotEmpty || immun >= 3) {
          l += 0.0;
        } else {
          l -= 0.22 * w;
          probleme?.add(tx('Keine Antwort auf ${bed.label} von ${traeger.map((g) => g.nameL).join(', ')}',
              'No answer to ${bed.label} from ${traeger.map((g) => g.nameL).join(', ')}'));
        }
      }
    }

    // 4) Eigene Stärken, die der Gegner aushebelt
    var ausgehebelt = 0;
    for (final h in t) {
      for (final e in a.anfaelligFuer(h).entries) {
        if (gegner.any((g) => e.value.any(g.effekte.contains))) ausgehebelt++;
      }
    }
    l -= 0.06 * math.min(ausgehebelt, 6);
    if (ausgehebelt >= 3) {
      probleme?.add(tx('Der Gegner hebelt $ausgehebelt eurer Effekte aus (z. B. durch Bannen)', 'The enemy negates $ausgehebelt of your effects (e.g. by dispelling)'));
    }

    // 5) Grundbausteine
    if (!_hat(t, _heilung) && !(plan?.bedarf.any((b) => b.key == 'heilen') ?? false)) {
      l -= 0.3;
      probleme?.add(tx('Keine Heilung im Team', 'No healing in the team'));
    }
    if (!_hat(t, _vertRunter) && !_hat(t, ['atk_up'])) l -= 0.15;
    return l;
  }

  static String _farbName(String e) => switch (e) {
        'rot' => tx('Feuer (rot)', 'Fire (red)'),
        'blau' => tx('Eis (blau)', 'Ice (blue)'),
        'gruen' => tx('Natur (grün)', 'Nature (green)'),
        'gelb' => tx('Heilig (gelb)', 'Holy (yellow)'),
        'lila' => tx('Finster (lila)', 'Dark (purple)'),
        _ => e,
      };

  int chance(List<Held> t, List<Held> gegner) {
    final l = _logit(t, gegner);
    return (100 / (1 + math.exp(-l))).round().clamp(3, 97);
  }

  TeamVorschlag erklaere(List<Held> t, Modus m, {String? titanFarbe, List<Held> gegner = const [], List<Held>? feste}) {
    final gut = <String>[];
    final schlecht = <String>[];
    int? ch;
    if (m == Modus.gegner && gegner.isNotEmpty) {
      final l = _logit(t, gegner, gruende: gut, probleme: schlecht);
      ch = (100 / (1 + math.exp(-l))).round().clamp(3, 97);
    } else {
      final zugeteilt = truppenZuteilen(t, m);
      final bericht = a.team(truppenVon(db).teamMitTruppen(t, zugeteilt));
      for (final e in bericht.bausteine.entries) {
        if (e.value) gut.add(_bausteinName(e.key));
      }
      for (final k in bericht.abgedeckt.keys) {
        gut.add(tx('Gewappnet gegen ${db.bedrohungName(k)}', 'Prepared for ${db.bedrohungName(k)}'));
      }
      for (final k in bericht.luecken) {
        schlecht.add(tx('Schwach gegen ${db.bedrohungName(k)}', 'Weak against ${db.bedrohungName(k)}'));
      }
      for (final e in bericht.bausteine.entries) {
        if (!e.value) schlecht.add(tx('Fehlt: ${_bausteinName(e.key)}', 'Missing: ${_bausteinName(e.key)}'));
      }
      if (m == Modus.titan && titanFarbe != null) {
        final vorteil = t.where((h) => farbVorteil(h.element, titanFarbe) == 1).length;
        (vorteil >= 3 ? gut : schlecht).add(tx('$vorteil von ${t.length} Helden mit Farbvorteil gegen den Titan',
            '$vorteil of ${t.length} heroes strong against the titan'));
        final te = _titanExtra(t);
        gut.addAll(te.gut);
        schlecht.addAll(te.schlecht);
      }
    }
    final fuerAufgaben = m == Modus.gegner ? Modus.angriff : m;
    // Kriegsregel: wer profitiert, wer leidet
    if (regelAktiv(m)) {
      final rn = regelName(regel);
      for (final h in t) {
        final rv = regelVon(h);
        if (rv.gut != null && rv.wert > 0.02) gut.insert(0, '$rn: ${h.nameL} ${rv.gut}');
        if (rv.schlecht != null && rv.wert < 0) schlecht.insert(0, '$rn: ${h.nameL} ${rv.schlecht}');
      }
    }
    // Krieg-Angriff gegen eine Tankfarbe
    final tf = tankFarbe;
    if (m == Modus.krieg && tf != null) {
      final stark = t.where((h) => tankVorteil(h) == 1).toList();
      final schwach = t.where((h) => tankVorteil(h) == -1).toList();
      (stark.length >= 3 ? gut : schlecht).insert(
          0,
          tx('${stark.length} von ${t.length} Helden treffen einen ${_farbName(tf)}-Tank doppelt',
              '${stark.length} of ${t.length} heroes hit a ${_farbName(tf)} tank double'));
      if (schwach.isNotEmpty) {
        schlecht.add(tx('${schwach.map((h) => h.nameL).join(', ')} macht gegen einen ${_farbName(tf)}-Tank nur halben Schaden',
            '${schwach.map((h) => h.nameL).join(', ')} deals only half damage vs a ${_farbName(tf)} tank'));
      }
    }
    if (m == Modus.verteidigung && tf != null && t.length == 5) {
      final mitte = (feste ?? aufstellen(t))[2];
      (mitte.element == tf ? gut : schlecht).insert(
          0,
          mitte.element == tf
              ? tx('Tank in ${_farbName(tf)}: ${mitte.nameL}', 'Tank in ${_farbName(tf)}: ${mitte.nameL}')
              : tx('Kein passender ${_farbName(tf)}-Held für die Tank-Mitte', 'No suitable ${_farbName(tf)} hero for the tank spot'));
    }
    schlecht.insertAll(0, harmonie(t, fuerAufgaben).gruende);
    schlecht.insertAll(0, zuSchwach(t, fuerAufgaben));
    if (farbMuster != null && farbWunsch.any((f) => f != null) && farbFehler(t) == 0) gut.insert(0, tx('Farbwahl: ${farbText()}', 'Colors: ${farbText()}'));
    final zs = zusammenspiel(t, m);
    gut.insertAll(0, zs.gut);
    schlecht.addAll(zs.schlecht);
    final zuordnung = _aufgabenWert(t, fuerAufgaben).zuordnung;
    final aufgabenText = <String, String>{
      for (final h in t)
        h.id: (zuordnung[h.id] ?? const []).isEmpty ? rollenName(hauptRolle(h)) : zuordnung[h.id]!.join(' · '),
    };
    final helden = feste ?? (m == Modus.verteidigung ? aufstellen(t) : zuendReihenfolge(t, m));
    return TeamVorschlag(helden, teamWert(t, m, titanFarbe: titanFarbe, gegner: gegner),
        chance: ch,
        staerken: gut,
        schwaechen: schlecht,
        aufgaben: aufgabenText,
        truppen: truppenZuteilen(helden, fuerAufgaben),
        plan: spielplan(helden, m, gegner: gegner));
  }

  static String _bausteinName(String k) => Sprache.en
      ? const {
          'Heilung': 'Healing',
          'Reinigen': 'Cleanse',
          'Bannen': 'Dispel',
          'Flächenschaden': 'AoE damage',
          'Verteidigung runter': 'Defense down',
          'Angriff hoch': 'Attack up',
          'Mana-Kontrolle': 'Mana control',
        }[k] ?? k
      : k;

  /// Zünd-Rang für „links nach rechts“: Wer die anderen stärker macht, gehört nach links
  int _zuendRang(Held h) {
    final fx = h.effekte;
    if (fx.any(_manaKontrolle.contains)) return 0;
    if (fx.any(_vertRunter.contains)) return 1;
    if (fx.any(const ['atk_up', 'crit_up', 'elem_dmg_up', 'mana_up', 'mana_gain'].contains) || fx.any(_bannen.contains)) return 2;
    if (fx.any(_treffer.contains) || fx.any(const ['dot', 'dot_poison', 'dot_burn', 'dot_bleed'].contains)) return 3;
    return 4;
  }

  /// Bewertung einer Aufstellung (Plätze 0–4: Flanke, Flügel, Tank, Flügel, Flanke)
  double aufstellungsWert(List<Held> a) {
    var w = 0.0;
    // Tank: Leben und Verteidigung zählen am meisten
    w += 3.0 * tankWert(a[2]);
    // Feste Tankfarbe (z. B. Allianz-Absprache im Krieg): die Mitte muss diese Farbe haben
    if (tankFarbe != null && a[2].element != tankFarbe) w -= 8;
    // Flanken: schnelle Helden mit starker Spezialfähigkeit, die sich selbst halten können
    for (final i in const [0, 4]) {
      w += 1.0 * ((rollen(a[i])['flanke'] ?? 0) / 100) + 0.6 * tempoWert(a[i].tempoId) + 0.4 * haltbarkeit(a[i]).clamp(0.0, 1.2) / 1.2;
    }
    // Flügel: zweitbeste Haltbarkeit (werden mit dem Tank zusammen getroffen), Heiler/Reiniger gut geschützt
    for (final i in const [1, 3]) {
      w += 0.8 * haltbarkeit(a[i]).clamp(0.0, 1.2) / 1.2;
      if (a[i].effekte.any(_heilung.contains) || a[i].effekte.any(_reinigen.contains)) w += 0.3;
    }
    // Gleiche Farbe nebeneinander: Ein Gegner mit Farbvorteil trifft mit Treffer-3 / Nachbar-Schaden beide doppelt
    for (var i = 0; i < 4; i++) {
      if (a[i].element == a[i + 1].element) w -= 2.5;
    }
    // Fähigkeiten feuern bei gleichzeitigem Laden von links nach rechts: Verstärker links vom Schaden
    for (var i = 0; i < 5; i++) {
      for (var j = i + 1; j < 5; j++) {
        final ri = _zuendRang(a[i]), rj = _zuendRang(a[j]);
        if (ri < 3 && rj == 3) w += 0.15;
        if (ri == 3 && rj < 3) w -= 0.15;
      }
    }
    return w;
  }

  /// Die [k] besten Aufstellungen nach Regeln (für den Simulator-Vergleich)
  List<List<Held>> aufstellungenTop(List<Held> t, int k) {
    if (t.length != 5) return [t];
    final alle = <(List<Held>, double)>[];
    void perm(List<Held> rest, List<Held> bisher) {
      if (rest.isEmpty) {
        alle.add(([...bisher], aufstellungsWert(bisher)));
        return;
      }
      for (var i = 0; i < rest.length; i++) {
        perm([...rest.take(i), ...rest.skip(i + 1)], [...bisher, rest[i]]);
      }
    }

    perm(t, []);
    alle.sort((x, y) => y.$2.compareTo(x.$2));
    return [for (final x in alle.take(k)) x.$1];
  }

  /// Verteidigung: alle 120 Aufstellungen durchrechnen und die beste nehmen
  List<Held> aufstellen(List<Held> t) {
    if (t.length != 5) return t;
    List<Held>? beste;
    var besterWert = double.negativeInfinity;
    void perm(List<Held> rest, List<Held> bisher) {
      if (rest.isEmpty) {
        final w = aufstellungsWert(bisher);
        if (w > besterWert) {
          besterWert = w;
          beste = [...bisher];
        }
        return;
      }
      for (var i = 0; i < rest.length; i++) {
        perm([...rest.take(i), ...rest.skip(i + 1)], [...bisher, rest[i]]);
      }
    }

    perm(t, []);
    return beste ?? t;
  }

  /// Wie viele gleichfarbige Nachbarn lassen sich bei dieser Farbverteilung nicht vermeiden?
  static int unvermeidbareNachbarn(List<Held> t) {
    final z = <String, int>{};
    for (final h in t) {
      z[h.element] = (z[h.element] ?? 0) + 1;
    }
    final c = z.values.fold<int>(0, math.max);
    return math.max(0, 2 * c - 6);
  }

  /// Familienbonus nach den Bonus-Texten des Spiels (z. B. „Bonus für 2 / 3 / 4 / 5 … +1%/ +3%/ +5%/ +7% Angriff“).
  /// Gibt die Summe der Prozentpunkte zurück, die das Team bekommt.
  double familienBonus(List<Held> t) {
    final zahl = <String, int>{};
    for (final h in t) {
      if (h.familie.isNotEmpty) zahl[h.familie] = (zahl[h.familie] ?? 0) + 1;
    }
    var summe = 0.0;
    zahl.forEach((id, n) {
      final f = db.familien[id];
      if (f == null) return;
      final zeilen = f.bonusEn.isNotEmpty ? f.bonusEn : f.bonusDe;
      List<int>? stufen;
      for (final z in zeilen) {
        final m = RegExp(r'(?:Bonus for|Bonus für)[^0-9]*((?:\d+\s*/\s*)+\d+)').firstMatch(z);
        if (m != null) {
          stufen = RegExp(r'\d+').allMatches(m.group(1)!).map((x) => int.parse(x.group(0)!)).toList();
          continue;
        }
        final st = stufen;
        if (st == null) continue;
        final werte = RegExp(r'\+\s*(\d+(?:\.\d+)?)\s*%').allMatches(z).map((x) => double.parse(x.group(1)!)).toList();
        if (werte.length != st.length) continue;
        // höchste erreichte Stufe
        for (var i = st.length - 1; i >= 0; i--) {
          if (n >= st[i]) {
            summe += werte[i];
            break;
          }
        }
      }
    });
    return summe;
  }

  // ------------------------------------------------------------------------
  // Suche: gierig aufbauen, dann durch Tauschen verbessern
  // ------------------------------------------------------------------------
  List<TeamVorschlag> baue(
    List<Held> pool,
    Modus m, {
    int anzahl = 3,
    String? titanFarbe,
    List<Held> gegner = const [],
  }) {
    final kandidaten = _vorauswahl(pool, m, titanFarbe: titanFarbe, gegner: gegner);
    if (kandidaten.isEmpty) return const [];
    double basis(List<Held> t) => teamWert(t, m, titanFarbe: titanFarbe, gegner: gegner);
    // Beim Würfeln: kleines Zufallsrauschen je Held und Abzug für Teams,
    // die einem schon gezeigten Team zu sehr ähneln – so kommen neue Builds,
    // die trotzdem gut zusammenpassen.
    double wert(List<Held> t) {
      var w = basis(t) - 0.6 * farbFehler(t);
      if (zufall != null && t.isNotEmpty) w += t.map(_rauschenVon).reduce((x, y) => x + y) / t.length;
      if (schonGezeigt.isNotEmpty) {
        final ids = t.map((h) => h.basisId).toSet();
        final gleich = schonGezeigt.map((g) => g.intersection(ids).length).reduce(math.max);
        if (gleich >= 3) w -= 0.05 * (gleich - 2);
      }
      return w;
    }

    String schluessel(List<Held> t) => (t.map((h) => h.basisId).toList()..sort()).join('|');
    final verboten = {for (final g in schonGezeigt) (g.toList()..sort()).join('|')};
    final ergebnisse = <List<Held>>[];
    final startHelden = <Held>[];
    if (zufall != null) {
      // Zufällige Starthelden aus dem oberen Teil der Kandidaten
      final oben = kandidaten.take(math.max(12, anzahl * 4)).toList()..shuffle(zufall);
      startHelden.addAll(oben.take(anzahl * 3));
    } else {
      startHelden.addAll(kandidaten.take(anzahl * 2));
    }
    for (final start in startHelden) {
      final team = _suche(kandidaten, [start], wert);
      if (farbFehler(team) > 0) continue; // passt nicht zur gewünschten Farbwahl
      final k = schluessel(team);
      if (verboten.contains(k)) continue;
      if (ergebnisse.every((e) => schluessel(e) != k)) ergebnisse.add(team);
    }
    ergebnisse.sort((x, y) => wert(y).compareTo(wert(x)));
    return [
      for (final t in ergebnisse.take(anzahl)) erklaere(t, m, titanFarbe: titanFarbe, gegner: gegner),
    ];
  }

  /// Krieg: mehrere Teams, jeder Held nur einmal.
  /// [tankFarben]: Gegner-Tankfarbe je Team (null-Einträge = beliebig); ohne Angabe gilt [tankFarbe] für alle.
  List<TeamVorschlag> krieg(List<Held> pool, {int teams = 6, List<String?>? tankFarben}) {
    final rest = [...pool];
    final out = <TeamVorschlag>[];
    final fest = tankFarbe;
    for (var i = 0; i < teams; i++) {
      if (tankFarben != null) tankFarbe = i < tankFarben.length ? tankFarben[i] : fest;
      final v = baue(rest, Modus.krieg, anzahl: zufall == null ? 1 : 2);
      if (v.isEmpty || v.first.helden.length < 5) break;
      out.add(v.first);
      final benutzt = v.first.helden.map((h) => h.basisId).toSet();
      rest.removeWhere((h) => benutzt.contains(h.basisId));
    }
    tankFarbe = fest;
    return out;
  }

  List<Held> _vorauswahl(List<Held> pool, Modus m, {String? titanFarbe, List<Held> gegner = const []}) {
    // Pro Basis-Held nur die stärkste Variante (Kostüm oder nicht) – man kann ja nur eine benutzen
    final bester = <String, Held>{};
    for (final h in pool) {
      final alt = bester[h.basisId];
      if (alt == null || kraft(h) > kraft(alt)) bester[h.basisId] = h;
    }
    final liste = bester.values.toList();
    double einzel(Held h) {
      final r = rollen(h);
      final rolle = switch (m) {
        Modus.verteidigung => math.max(r['tank'] ?? 0, r['flanke'] ?? 0),
        Modus.titan => r['angreifer'] ?? 0,
        _ => [r['angreifer'] ?? 0, r['heiler'] ?? 0, r['konter'] ?? 0].reduce(math.max),
      };
      var w = kraft(h) / 1500 + rolle / 100 + 0.8 * wirkung(h, m == Modus.gegner ? Modus.angriff : m);
      if (m == Modus.titan && titanFarbe != null) w += 0.6 * farbVorteil(h.element, titanFarbe);
      if (gegnerFarbe != null && m != Modus.titan) w += 0.4 * farbVorteil(h.element, gegnerFarbe!);
      if (regelAktiv(m)) w += 1.5 * regelVon(h).wert;
      if (m == Modus.krieg && tankFarbe != null) w += 0.5 * tankVorteil(h);
      if (m == Modus.gegner && gegner.isNotEmpty) {
        final tank = gegner.length >= 3 ? gegner[2] : gegner.first;
        w += 0.3 * farbVorteil(h.element, tank.element);
        final plan = konter;
        if (plan != null) {
          final rang = plan.farben.indexWhere((f) => f.farbe == h.element);
          if (rang == 0) w += 0.15;
          if (rang >= 3) w -= 0.1;
          for (final b in plan.bedarf) {
            w += 0.08 * b.gewicht * b.loest(h);
          }
        } else {
          w += 0.1 * a.hilftGegen(h).where((k) => gegner.any((g) => g.effekte.contains(k))).length;
        }
      }
      return w;
    }

    final bewertet = {for (final h in liste) h: einzel(h)};
    liste.sort((x, y) => bewertet[y]!.compareTo(bewertet[x]!));
    _poolSpitze = () {
      final k = liste.map(kraft).toList()..sort((x, y) => y.compareTo(x));
      final top = k.take(5).toList();
      return top.isEmpty ? 1500.0 : top.reduce((x, y) => x + y) / top.length;
    }();
    // Die 30 besten insgesamt plus je Aufgabe die 6 besten Anbieter – so fehlt kein Spezialist
    final auswahl = <Held>{...liste.take(30)};
    final fuerAufgaben = m == Modus.gegner ? Modus.angriff : m;
    for (final auf in aufgaben(fuerAufgaben)) {
      final anbieter = liste.where((h) => auf.effekte.any(h.effekte.contains)).toList()
        ..sort((x, y) => (kraft(y) * tempoWert(y.tempoId) * wirkung(y, fuerAufgaben))
            .compareTo(kraft(x) * tempoWert(x.tempoId) * wirkung(x, fuerAufgaben)));
      auswahl.addAll(anbieter.take(6));
    }
    // Gegen ein Team: je benötigtem Werkzeug die 5 besten Anbieter (sonst fehlt evtl. der einzige Reiniger)
    final kp = konter;
    if (m == Modus.gegner && kp != null) {
      for (final b in kp.bedarf) {
        final anbieter = liste.where((h) => b.loest(h) >= 1).toList()
          ..sort((x, y) => (kraft(y) * tempoWert(y.tempoId) * wirkung(y, Modus.angriff))
              .compareTo(kraft(x) * tempoWert(x.tempoId) * wirkung(x, Modus.angriff)));
        auswahl.addAll(anbieter.take(5));
      }
      auswahl.addAll(liste.where((h) => h.element == kp.hauptFarbe).take(10));
    }
    // Feste Tankfarbe / Regel-Farbe / Gegner-Tank: genug Helden der passenden Farbe in die Auswahl
    if (m == Modus.verteidigung && tankFarbe != null) {
      auswahl.addAll((liste.where((h) => h.element == tankFarbe).toList()..sort((x, y) => tankWert(y).compareTo(tankWert(x)))).take(8));
    }
    if (m == Modus.krieg && tankFarbe != null) {
      auswahl.addAll(liste.where((h) => tankVorteil(h) == 1).take(15));
    }
    if (regelAktiv(m) && regelMitFarbe(regel) && regelFarbe != null) {
      auswahl.addAll(liste.where((h) => h.element == regelFarbe).take(12));
    }
    // Mit Farbwahl: je Farbe die besten Helden dazunehmen, damit genug von jeder Farbe da sind
    if (farbMuster != null) {
      for (final f in const ['rot', 'blau', 'gruen', 'gelb', 'lila']) {
        auswahl.addAll(liste.where((h) => h.element == f).take(12));
      }
    }
    final out = auswahl.toList()..sort((x, y) => bewertet[y]!.compareTo(bewertet[x]!));
    return out;
  }

  List<Held> _suche(List<Held> kandidaten, List<Held> start, double Function(List<Held>) wert) {
    final team = [...start];
    while (team.length < 5 && team.length < kandidaten.length) {
      Held? bester;
      var besterWert = -1e9;
      for (final c in kandidaten) {
        if (team.any((h) => h.basisId == c.basisId)) continue;
        final w = wert([...team, c]);
        if (w > besterWert) {
          besterWert = w;
          bester = c;
        }
      }
      if (bester == null) break;
      team.add(bester);
    }
    // Tauschen, solange es besser wird
    var aktuell = wert(team);
    for (var runde = 0; runde < 3; runde++) {
      var verbessert = false;
      for (var i = 0; i < team.length; i++) {
        for (final c in kandidaten) {
          if (team.any((h) => h.basisId == c.basisId)) continue;
          final probe = [...team]..[i] = c;
          final w = wert(probe);
          if (w > aktuell + 1e-6) {
            team[i] = c;
            aktuell = w;
            verbessert = true;
          }
        }
      }
      if (!verbessert) break;
    }
    return team;
  }
}

class Aufgabe {
  final String key;
  final String name;
  final List<String> effekte;
  final double gewicht;
  final int anzahl; // wie viele Helden für diese Aufgabe sinnvoll sind
  const Aufgabe(this.key, this.name, this.effekte, this.gewicht, this.anzahl);
}
