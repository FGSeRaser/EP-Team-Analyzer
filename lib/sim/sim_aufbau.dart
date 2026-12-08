// E&P Team-Analyzer – baut die Kämpfer für den Simulator aus Sammlung bzw. Gegner-Ausbau
// Autor: FGSeRaser – https://github.com/FGSeRaser

import '../daten/analyse.dart';
import '../daten/ausbau.dart';
import '../daten/datenbank.dart';
import '../daten/gegner_stand.dart';
import '../daten/sammlung.dart';
import '../daten/talente.dart';
import '../daten/team_builder.dart';
import '../daten/truppen.dart';
import '../daten/werte.dart';
import 'kampf.dart';
import 'duell.dart';

/// Eigene Helden mit echten Werten, Emblemen, Truppen und Äther (Limit Break)
List<SimEinheit> eigeneEinheiten(Datenbank db, Sammlung sammlung, List<Held> team, {Modus modus = Modus.angriff}) {
  final p = poolAusSammlung(sammlung, db);
  final zugeteilt = TeamBuilder(Analyse(db), truppenInventar: p.truppen).truppenZuteilen(team, modus);
  final wissen = truppenVon(db);
  return [
    for (final h in team)
      () {
        final st = p.werte[h.id];
        final b = sammlung.besitz(h.id);
        if (st == null) return gegnerEinheit(db, h, null);
        return SimEinheit(h, st.angriff.toDouble(), st.verteidigung.toDouble(), st.leben.toDouble(),
            talent: p.talent[h.id] ?? 0, truppe: truppenWerte(zugeteilt[h.id], wissen), aether: (b?.lb ?? 0) >= 1);
      }(),
  ];
}

/// Mehr als 20 Talente (Meister-Talente) gibt es nur mit Limit Break → dann Level 90 (LB2) annehmen
GegnerStand simGegnerStand(Held h, GegnerStand? stand) {
  final s = stand ?? GegnerStand.standard(h);
  if (s.talent > 20 && s.lb == 0) {
    return GegnerStand(
        stufe: s.stufe, level: maxLevel(h.sterne, s.stufe, 2), lb: 2, talent: s.talent, kost: Map.of(s.kost), staerke: s.staerke);
  }
  return s;
}

/// Typische Truppen eines Gegners (unbekannt): Krit-Truppen mittleren Levels
const gegnerTruppe = TruppenWerte(atk: 0.15, def: 0.08, hp: 0.06, krit: 0.10);

/// Gegner mit eingestelltem (oder Standard-)Ausbau
SimEinheit gegnerEinheit(Datenbank db, Held h, GegnerStand? stand) {
  final s = simGegnerStand(h, stand);
  // Emblem-Werte dazu (Angriff/Verteidigung/Leben aus dem Talent-Raster)
  final w = s.staerke == null ? mitTalentWerten(h, s.talent, s.werte(db, h)) : s.werte(db, h);
  return SimEinheit(h, w.angriff.toDouble(), w.verteidigung.toDouble(), w.leben.toDouble(),
      talent: s.talent, truppe: gegnerTruppe, aether: s.lb >= 1);
}
