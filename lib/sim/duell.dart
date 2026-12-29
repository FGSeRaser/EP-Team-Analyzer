// E&P Team-Analyzer – Duell: viele Kämpfe Team gegen Team, Siegchance und Kampfprotokoll
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:isolate';
import 'dart:math' as math;

import '../daten/datenbank.dart';
import '../daten/kriegsregel.dart';
import '../daten/truppen.dart';
import '../daten/truppen_besitz.dart';
import 'kampf.dart';

/// Familienbonus je Wert (atk, def, hp, heal, mana, crit) für ein Team
Map<String, double> familienWerte(Datenbank db, List<Held> team) {
  final zahl = <String, int>{};
  for (final h in team) {
    if (h.familie.isNotEmpty) zahl[h.familie] = (zahl[h.familie] ?? 0) + 1;
  }
  final out = <String, double>{};
  zahl.forEach((id, n) {
    final f = db.familien[id];
    if (f == null) return;
    final zeilen = f.bonusEn.isNotEmpty ? f.bonusEn : f.bonusDe;
    List<int>? stufen;
    for (final z in zeilen) {
      final m = RegExp(r'Bonus for[^0-9]*((?:\d+\s*/\s*)+\d+)', caseSensitive: false).firstMatch(z);
      if (m != null) {
        stufen = RegExp(r'\d+').allMatches(m.group(1)!).map((x) => int.parse(x.group(0)!)).toList();
        continue;
      }
      final st = stufen;
      if (st == null) continue;
      final werte = RegExp(r'\+\s*(\d+(?:\.\d+)?)\s*%').allMatches(z).map((x) => double.parse(x.group(1)!)).toList();
      if (werte.length != st.length) continue;
      final t = z.toLowerCase();
      final key = t.contains('attack')
          ? 'atk'
          : t.contains('defense')
              ? 'def'
              : t.contains('health') && !t.contains('heal ')
                  ? 'hp'
                  : t.contains('heal')
                      ? 'heal'
                      : t.contains('mana')
                          ? 'mana'
                          : t.contains('crit')
                              ? 'crit'
                              : null;
      if (key == null) continue;
      for (var i = st.length - 1; i >= 0; i--) {
        if (n >= st[i]) {
          out[key] = (out[key] ?? 0) + werte[i] / 100;
          break;
        }
      }
    }
  });
  return out;
}

/// Werte, die eine eigene Truppe dem Helden gibt (angenähert aus Typ und Level)
TruppenWerte truppenWerte(EigeneTruppe? t, TruppenWissen? w) {
  if (t == null) return const TruppenWerte();
  final l = t.level.toDouble();
  double ausTabelle(List<List<int>> tab) {
    var v = 0;
    for (final e in tab) {
      if (l >= e[0]) v = e[1];
    }
    return v / 100;
  }

  switch (t.typ) {
    case 'leg2':
      final f = math.min(1.0, l / 30);
      final x = t.wert / 100;
      return TruppenWerte(
        atk: 0.27 * f,
        def: 0.20 * f,
        hp: 0.25 * f,
        mana: 0.11 * f,
        wiederbeleben: t.faehigkeit == 'wiederbeleben' ? x : 0,
        widerstehen: t.faehigkeit == 'widerstehen' ? x : 0,
        doppelt: t.faehigkeit == 'doppelt' ? x : 0,
        gegnerWiederbeleben: t.faehigkeit == 'gegner_wiederbeleben' ? x : 0,
      );
    case 'leg':
      final f = math.min(1.0, l / 30);
      return TruppenWerte(atk: 0.27 * f, def: 0.20 * f, hp: 0.25 * f, mana: 0.11 * f);
    case 'normal':
      return TruppenWerte(atk: 0.02 * t.sterne + 0.003 * l, hp: 0.01 * t.sterne);
    default:
      final ep = w?.epischNach(t.typ);
      return TruppenWerte(
        atk: 0.05 + 0.005 * l,
        def: 0.004 * l,
        hp: 0.003 * l,
        mana: ep == null ? 0 : ausTabelle(ep.mana),
        krit: ep == null ? 0 : ausTabelle(ep.krit),
      );
  }
}

class DuellHeld {
  final String name;
  final double schaden, heilung, ueberlebt, zuendungen;
  const DuellHeld(this.name, this.schaden, this.heilung, this.ueberlebt, this.zuendungen);
}

class DuellErgebnis {
  final int kaempfe;
  final double siegChance;
  final double runden;
  final List<DuellHeld> angreifer, verteidiger;
  final List<String> protokoll;
  final bool beispielGewonnen;

  /// Wie gut die Fähigkeiten verstanden wurden (0..1, Durchschnitt beider Teams)
  final double abdeckung;
  const DuellErgebnis(this.kaempfe, this.siegChance, this.runden, this.angreifer, this.verteidiger, this.protokoll,
      this.beispielGewonnen, this.abdeckung);
}

/// Duell rechnen (ohne Isolate) – für Tests und als Kern
DuellErgebnis duellRechnenSync(List<SimEinheit> angriff, List<SimEinheit> verteidigung,
    {int kaempfe = 300,
    int seed = 1,
    Map<String, double> famA = const {},
    Map<String, double> famV = const {},
    KriegsRegel regel = KriegsRegel.keine,
    String? regelFarbe}) {
  final r = math.Random(seed);
  var siege = 0, runden = 0;
  final sumA = List.generate(angriff.length, (_) => [0.0, 0.0, 0.0, 0.0]);
  final sumV = List.generate(verteidigung.length, (_) => [0.0, 0.0, 0.0, 0.0]);
  List<String> protokoll = const [];
  var beispiel = false;
  for (var i = 0; i < kaempfe; i++) {
    final a = [for (var p = 0; p < angriff.length; p++) Kaempfer(angriff[p], 0, p, familie: famA)];
    final v = [for (var p = 0; p < verteidigung.length; p++) Kaempfer(verteidigung[p], 1, p, familie: famV)];
    final k = Kampf(a, v, r, mitLog: i == 0, regel: regel, regelFarbe: regelFarbe);
    final sieg = k.spielen();
    if (sieg) siege++;
    runden += k.runde;
    if (i == 0) {
      protokoll = k.logbuch;
      beispiel = sieg;
    }
    for (var p = 0; p < a.length; p++) {
      sumA[p][0] += a[p].schadenGemacht;
      sumA[p][1] += a[p].geheilt;
      sumA[p][2] += a[p].lebt ? 1 : 0;
      sumA[p][3] += a[p].gezuendet;
    }
    for (var p = 0; p < v.length; p++) {
      sumV[p][0] += v[p].schadenGemacht;
      sumV[p][1] += v[p].geheilt;
      sumV[p][2] += v[p].lebt ? 1 : 0;
      sumV[p][3] += v[p].gezuendet;
    }
  }
  List<DuellHeld> helden(List<SimEinheit> e, List<List<double>> s) => [
        for (var p = 0; p < e.length; p++)
          DuellHeld(e[p].held.nameL, s[p][0] / kaempfe, s[p][1] / kaempfe, s[p][2] / kaempfe, s[p][3] / kaempfe),
      ];
  final alle = [...angriff, ...verteidigung];
  final abdeckung = alle.isEmpty
      ? 0.0
      : alle.map((e) => ((e.held.sim['ok'] as num?) ?? 0).toDouble()).reduce((x, y) => x + y) / alle.length;
  return DuellErgebnis(kaempfe, siege / kaempfe, runden / kaempfe, helden(angriff, sumA), helden(verteidigung, sumV),
      protokoll, beispiel, abdeckung);
}

/// Duell im Hintergrund rechnen, damit die App flüssig bleibt
Future<DuellErgebnis> duellRechnen(List<SimEinheit> angriff, List<SimEinheit> verteidigung,
        {int kaempfe = 300,
        int seed = 1,
        Map<String, double> famA = const {},
        Map<String, double> famV = const {},
        KriegsRegel regel = KriegsRegel.keine,
        String? regelFarbe}) =>
    Isolate.run(() => duellRechnenSync(angriff, verteidigung,
        kaempfe: kaempfe, seed: seed, famA: famA, famV: famV, regel: regel, regelFarbe: regelFarbe));
