// E&P Team-Analyzer – Ausbau-Planer („Wen als Nächstes leveln?“) und Emblem-Empfehlung
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Beide rechnen mit der aktuellen Sammlung UND den gespeicherten Teams:
// Wechselst du einen Helden im Team oder planst einen neuen, ändert sich die Empfehlung mit.

import 'analyse.dart';
import 'datenbank.dart';
import 'gegner_stand.dart';
import 'meine_teams.dart';
import 'sammlung.dart';
import 'sprache.dart';
import 'talente.dart';
import 'team_builder.dart';
import 'truppen_besitz.dart';
import 'werte.dart';

/// Eigene Helden mit echter Stärke und echten Werten (Level, LB, Kostüme)
({List<Held> pool, Map<String, int> kraft, Map<String, Stand> werte, List<EigeneTruppe> truppen, Map<String, int> talent})
    poolAusSammlung(Sammlung sammlung, Datenbank db) {
  final pool = <Held>[];
  final kraft = <String, int>{};
  final werte = <String, Stand>{};
  final talent = <String, int>{};
  for (final e in sammlung.mitHelden(db)) {
    if (e.key.kommend) continue;
    pool.add(e.key);
    final k = sammlung.staerke(db, e.key, e.value);
    kraft[e.key.id] = k;
    // Leben/Verteidigung/Angriff aus Level, Limit Break und Kostümen;
    // weicht die Spiel-Stärke ab (Embleme), anteilig hochrechnen
    // Ohne Spiel-Stärke fehlen sonst die Emblem-Werte (mit Spiel-Stärke stecken sie schon drin)
    var st = sammlung.werte(db, e.key, e.value);
    if (e.value.staerke == null) st = mitTalentWerten(e.key, e.value.talent, st);
    werte[e.key.id] = _skaliert(st, k);
    if (e.value.talent > 0) talent[e.key.id] = e.value.talent;
  }
  return (pool: pool, kraft: kraft, werte: werte, truppen: sammlung.truppen, talent: talent);
}

Stand _skaliert(Stand st, int kraft) {
  if (st.kraft <= 0 || (kraft - st.kraft).abs() <= 5) return st;
  final f = kraft / st.kraft;
  return Stand((st.angriff * f).round(), (st.verteidigung * f).round(), (st.leben * f).round(), kraft);
}

/// Stand eines Helden aus der Sammlung (oder null, wenn nicht im Besitz)
GegnerStand? standAusBesitz(Sammlung s, Datenbank db, Held h) {
  final b = s.besitz(h.id);
  if (b == null) return null;
  return GegnerStand(stufe: b.stufe, level: b.level, lb: b.lb, talent: b.talent, kost: s.kostuemStufen(db, h), staerke: b.staerke);
}

/// Helden eines gespeicherten Teams (nur bekannte IDs)
List<Held> teamHelden(Datenbank db, GespeichertesTeam t) => [
      for (final id in t.helden)
        if (id != null && db.nachId[id] != null) db.nachId[id]!,
    ];

class AusbauVorschlag {
  final Held held;
  final GegnerStand jetzt, ziel;
  final Stand werteJetzt, werteZiel;
  final double punkte; // Verbesserung des Teamwerts (×100)
  final double wirkungJetzt, wirkungZiel;
  final List<String> gruende;
  final List<String> aufwand;
  const AusbauVorschlag(this.held, this.jetzt, this.ziel, this.werteJetzt, this.werteZiel, this.punkte, this.wirkungJetzt,
      this.wirkungZiel, this.gruende, this.aufwand);
}

/// Geplanter Held, der dir noch fehlt (steht in einem gespeicherten Team, ist aber nicht in „Meine“)
class FehlenderHeld {
  final Held held;
  final List<GespeichertesTeam> teams;
  const FehlenderHeld(this.held, this.teams);
}

class AusbauPlan {
  final List<AusbauVorschlag> vorschlaege; // beste zuerst
  final List<FehlenderHeld> fehlend;
  const AusbauPlan(this.vorschlaege, this.fehlend);
}

class AusbauPlaner {
  final Datenbank db;
  final Sammlung s;
  AusbauPlaner(this.db, this.s);

  static const _modi = [Modus.verteidigung, Modus.angriff];

  /// Voll ausgebaut in der aktuellen Limit-Break-Stufe (Talent und Kostüme bleiben)
  static GegnerStand maxStand(Held h, GegnerStand jetzt) {
    final st = stufenAnzahl(h.sterne);
    return GegnerStand(
        stufe: st, level: maxLevel(h.sterne, st, jetzt.lb), lb: jetzt.lb, talent: jetzt.talent, kost: Map.of(jetzt.kost));
  }

  AusbauPlan berechnen() {
    final p = poolAusSammlung(s, db);
    final a = Analyse(db);
    final b0 = TeamBuilder(a, kraftVon: p.kraft, werteVon: p.werte, talentVon: p.talent);
    final beste = <Modus, List<Held>>{};
    if (p.pool.length >= 5) {
      for (final m in _modi) {
        final v = b0.baue(p.pool, m, anzahl: 1);
        if (v.isNotEmpty) beste[m] = v.first.helden;
      }
    }
    final spitze = b0.bezugsStaerke;

    final teams = [for (final t in s.teams) (t, teamHelden(db, t))];

    // Fehlende Helden aus geplanten Teams
    final fehlend = <String, FehlenderHeld>{};
    for (final (t, helden) in teams) {
      for (final h in helden) {
        if (h.kommend) continue;
        final hat = s.besitz(h.id) != null || db.varianten(h).any((v) => s.besitz(v.id) != null);
        if (!hat) {
          final alt = fehlend[h.basisId];
          fehlend[h.basisId] = FehlenderHeld(h, [...?alt?.teams, t]);
        }
      }
    }

    final vorschlaege = <AusbauVorschlag>[];
    for (final e in s.mitHelden(db)) {
      final h = e.key;
      if (h.kommend) continue;
      final jetzt = standAusBesitz(s, db, h)!;
      // Ziel: geplanter Stand aus einem Team (wenn höher), sonst voll ausgebaut
      var ziel = maxStand(h, jetzt);
      for (final (t, _) in teams) {
        final pl = t.plan[h.id];
        if (pl != null && pl.werte(db, h).kraft > ziel.werte(db, h).kraft) ziel = pl.kopie()..staerke = null;
      }
      final kraftJetzt = p.kraft[h.id]!;
      final rechnerJetzt = jetzt.werte(db, h);
      final rechnerZiel = ziel.werte(db, h);
      if (rechnerZiel.kraft <= rechnerJetzt.kraft + 3) continue; // schon fertig
      // Embleme (in der Spiel-Stärke enthalten) bleiben: anteilig übernehmen
      final f = rechnerJetzt.kraft > 0 ? kraftJetzt / rechnerJetzt.kraft : 1.0;
      final werteJetzt = p.werte[h.id]!;
      final kraftZiel = (rechnerZiel.kraft * f).round();
      final werteZiel = _skaliert(rechnerZiel, kraftZiel);

      final b1 = TeamBuilder(a, kraftVon: {...p.kraft, h.id: kraftZiel}, werteVon: {...p.werte, h.id: werteZiel}, talentVon: p.talent)
        ..bezugsStaerke = spitze;

      final gruende = <String>[];
      var bester = 0.0;
      for (final m in _modi) {
        final t0 = beste[m];
        if (t0 == null || t0.length < 5) continue;
        final v0 = b0.teamWert(t0, m);
        var g = 0.0;
        String? statt;
        if (t0.any((x) => x.basisId == h.basisId)) {
          g = b1.teamWert(t0, m) - v0;
        } else {
          for (var i = 0; i < t0.length; i++) {
            final t = [...t0]..[i] = h;
            final d = b1.teamWert(t, m) - v0;
            if (d > g) {
              g = d;
              statt = t0[i].nameL;
            }
          }
        }
        if (g > 0.004) {
          gruende.add(statt == null
              ? tx('${modusName(m)}: bestes Team +${(g * 100).toStringAsFixed(1)}', '${modusName(m)}: best team +${(g * 100).toStringAsFixed(1)}')
              : tx('${modusName(m)}: käme ins beste Team (statt $statt), +${(g * 100).toStringAsFixed(1)}',
                  '${modusName(m)}: would join the best team (instead of $statt), +${(g * 100).toStringAsFixed(1)}'));
        }
        if (g > bester) bester = g;
      }
      var teamPlus = 0.0;
      for (final (t, helden) in teams) {
        if (!helden.any((x) => x.id == h.id)) continue;
        final d = b1.teamWert(helden, t.modus) - b0.teamWert(helden, t.modus);
        if (d <= 0.002) continue;
        teamPlus += d;
        gruende.add(tx('Dein Team „${t.name}“: +${(d * 100).toStringAsFixed(1)}', 'Your team "${t.name}": +${(d * 100).toStringAsFixed(1)}'));
      }
      final punkte = (bester + 1.5 * teamPlus) * 100;

      final aufwand = <String>[];
      if (ziel.stufe > jetzt.stufe) {
        aufwand.add(tx('Aufstieg ${jetzt.stufe} → ${ziel.stufe}', 'Ascension ${jetzt.stufe} → ${ziel.stufe}'));
        final letzte = stufenAnzahl(h.sterne);
        final fruehe = (letzte - 1).clamp(0, 9);
        if (jetzt.stufe < fruehe) aufwand.add(tx('seltene (3★) Aufstiegsmaterialien', 'rare (3★) ascension materials'));
        if (ziel.stufe == letzte && h.sterne >= 4) {
          aufwand.add(tx('letzter Aufstieg: epische (4★) Materialien', 'final ascension: epic (4★) materials'));
        } else if (ziel.stufe == letzte && jetzt.stufe >= fruehe) {
          aufwand.add(tx('seltene (3★) Aufstiegsmaterialien', 'rare (3★) ascension materials'));
        }
      }
      if (ziel.stufe != jetzt.stufe || ziel.level > jetzt.level) {
        aufwand.add(tx('Level ${ziel.stufe == jetzt.stufe ? jetzt.level : 1} → ${ziel.level}', 'level ${ziel.stufe == jetzt.stufe ? jetzt.level : 1} → ${ziel.level}'));
      }
      if (ziel.lb > jetzt.lb) aufwand.add(tx('Limit Break ${jetzt.lb} → ${ziel.lb}', 'limit break ${jetzt.lb} → ${ziel.lb}'));
      if (ziel.talent > jetzt.talent) {
        aufwand.add(tx('+${ziel.talent - jetzt.talent} Talentpunkte', '+${ziel.talent - jetzt.talent} talent points'));
      }
      if (ziel.kostuemStufen > jetzt.kostuemStufen) aufwand.add(tx('Kostüm-Stufen', 'costume levels'));

      final m = beste.isEmpty ? Modus.angriff : Modus.verteidigung;
      vorschlaege.add(AusbauVorschlag(h, jetzt, ziel, werteJetzt, werteZiel, punkte, b0.wirkung(h, m), b1.wirkung(h, m),
          gruende, aufwand));
    }
    vorschlaege.sort((x, y) {
      final c = y.punkte.compareTo(x.punkte);
      return c != 0 ? c : (y.werteZiel.kraft - y.werteJetzt.kraft).compareTo(x.werteZiel.kraft - x.werteJetzt.kraft);
    });
    final fl = fehlend.values.toList()..sort((x, y) => y.teams.length.compareTo(x.teams.length));
    return AusbauPlan(vorschlaege, fl);
  }
}

// ---------------------------------------------------------------------------
// Embleme: Embleme gehören zu einer Klasse – je Klasse, wer sie zuerst bekommt
// ---------------------------------------------------------------------------

class EmblemVorschlag {
  final Held held;
  final int talent; // aktuelle Talentpunkte
  final double punkte;
  final Einsatz einsatz;
  final String position; // tank, fluegel, flanke
  final List<String> gruende;
  final String reihenfolge; // z. B. "Verteidigung > Leben > Angriff"
  const EmblemVorschlag(this.held, this.talent, this.punkte, this.einsatz, this.position, this.gruende, this.reihenfolge);
}

class EmblemPlaner {
  final Datenbank db;
  final Sammlung s;
  EmblemPlaner(this.db, this.s);

  static Einsatz _einsatz(Modus m) => switch (m) {
        Modus.verteidigung => Einsatz.verteidigung,
        Modus.titan => Einsatz.titan,
        _ => Einsatz.angriff,
      };

  static String _position(int platz) => switch (platz) {
        2 => 'tank',
        1 || 3 => 'fluegel',
        _ => 'flanke',
      };

  /// Klassenname -> Helden in der Reihenfolge, in der sie Embleme bekommen sollten
  Map<String, List<EmblemVorschlag>> berechnen() {
    final p = poolAusSammlung(s, db);
    final b = TeamBuilder(Analyse(db), kraftVon: p.kraft, werteVon: p.werte, talentVon: p.talent);
    final beste = <Modus, List<Held>>{};
    if (p.pool.length >= 5) {
      for (final m in const [Modus.verteidigung, Modus.angriff]) {
        final v = b.baue(p.pool, m, anzahl: 1);
        if (v.isNotEmpty) beste[m] = v.first.helden;
      }
    }
    final out = <String, List<EmblemVorschlag>>{};
    for (final h in p.pool) {
      if (h.sterne < 3 || h.klasseKey.isEmpty) continue;
      final besitz = s.besitz(h.id);
      var punkte = 0.0;
      final gruende = <String>[];
      Einsatz? einsatz;
      String? position;
      for (final t in s.teams) {
        final platz = t.helden.indexOf(h.id);
        if (platz < 0) continue;
        punkte += 3;
        gruende.add(tx('in deinem Team „${t.name}“', 'in your team "${t.name}"'));
        einsatz ??= _einsatz(t.modus);
        if (t.modus == Modus.verteidigung) position ??= _position(platz);
      }
      for (final e in beste.entries) {
        final platz = e.value.indexWhere((x) => x.id == h.id);
        if (platz < 0) continue;
        punkte += 2;
        gruende.add(tx('im besten ${modusName(e.key)}-Team', 'in the best ${modusName(e.key)} team'));
        einsatz ??= _einsatz(e.key);
        if (e.key == Modus.verteidigung) position ??= _position(platz);
      }
      if (punkte == 0) continue; // wird nirgends gespielt -> keine Embleme verschwenden
      punkte += b.wirkung(h, Modus.angriff) + p.kraft[h.id]! / 1500;
      einsatz ??= Einsatz.angriff;
      position ??= TalentAnalyse.positionsTipps(h, p.werte[h.id]!).first.position;
      final reihenfolge = TalentAnalyse.gewichte(h, einsatz, position).reihenfolge;
      out.putIfAbsent(h.klasseL, () => []).add(
          EmblemVorschlag(h, besitz?.talent ?? 0, punkte, einsatz, position, gruende, reihenfolge));
    }
    for (final l in out.values) {
      l.sort((x, y) => y.punkte.compareTo(x.punkte));
    }
    return out;
  }
}
