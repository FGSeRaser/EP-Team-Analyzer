// E&P Team-Analyzer – Kampfsimulator: spielt einen Raid/Kriegskampf Zug für Zug durch
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Grundlage (Community-Messungen, Small Giant veröffentlicht die Formeln nicht):
//  - Steinschaden: 25,5 × A/V (+0,04 × (A − 0,94 V), wenn A/V > 0,94) × (1 + Krit + Farbe + Combo)
//    A = Angriff aller lebenden Helden in der Farbe des Steins, V = Verteidigung des Ziels
//  - Spezialfähigkeit: derselbe Grundwert × 3 × 90 % (Angreifer) bzw. × 110 % (Verteidigung) × Prozent
//  - Farbvorteil ×2, Nachteil ×0,5; Combo +10 % je Kaskade (max. +50 %)
//  - Mana: sehr schnell 6,5 / schnell 8 / mittel 10 / langsam 12 / sehr langsam 13,5 Steine,
//    Geister-Steine doppelt, Verteidiger bekommen pro Treffer halb so viel
//  - Verteidiger schlagen jeden zweiten Zug normal zu (Start-Countdown 1–4), zünden von links nach rechts
// Referenz-Fassung zum Prüfen: tools/sim_ref.py

import 'dart:math' as math;

import '../daten/datenbank.dart';
import '../daten/kriegsregel.dart';
import '../daten/team_builder.dart' show farbVorteil;

const simFarben = ['rot', 'blau', 'gruen', 'gelb', 'lila'];
const _kacheln = {
  'very_fast': 6.5,
  'fast': 8.0,
  'average': 10.0,
  'slow': 12.0,
  'very_slow': 13.5,
  'charge_magic': 5.0,
  'charge_ninja': 5.0,
  'side_dependent_fast_slow': 8.0,
};
const _spuren = [0, 1, 2, 2, 2, 3, 4]; // Spalte → Gegnerposition
const _breite = 7, _hoehe = 5;

/// Mana, das jeder Verteidiger pro Zug von selbst bekommt (in Steinen)
const verteidigungRieseln = 1.2;

/// Anteil der KI-Spezialfähigkeiten, die gezielt den schwächsten Helden treffen
const kiFokus = 0.6;

const _talentBasis = {
  'barbarian': 0.06,
  'cleric': 0.07,
  'druid': 0.03,
  'fighter': 0.06,
  'monk': 0.06,
  'paladin': 0.05,
  'ranger': 0.05,
  'rogue': 0.04,
  'sorcerer': 0.03,
  'wizard': 0.05,
};

double _d(Map<String, dynamic> s, String k, [double std = 0]) => (s[k] as num?)?.toDouble() ?? std;
int _i(Map<String, dynamic> s, String k, [int std = 3]) => (s[k] as num?)?.toInt() ?? std;
String _s(Map<String, dynamic> s, String k, [String std = '']) => (s[k] as String?) ?? std;

/// Grundschaden aus Angriff und Verteidigung
double simRoh(double a, double v) {
  final d = math.max(v, 1.0);
  final r = a / d;
  var x = 25.5 * r;
  if (r > 0.94) x += 0.04 * (a - 0.94 * d);
  return math.max(x, 1.0);
}

double _elementFaktor(String angreifer, String ziel) => switch (farbVorteil(angreifer, ziel)) { 1 => 2.0, -1 => 0.5, _ => 1.0 };

/// Zusatzwerte durch die Truppe
class TruppenWerte {
  final double atk, def, hp, mana, krit;

  /// Fähigkeiten der neuen legendären Truppen (Anteile 0..1)
  final double wiederbeleben, widerstehen, doppelt, gegnerWiederbeleben;
  const TruppenWerte(
      {this.atk = 0,
      this.def = 0,
      this.hp = 0,
      this.mana = 0,
      this.krit = 0,
      this.wiederbeleben = 0,
      this.widerstehen = 0,
      this.doppelt = 0,
      this.gegnerWiederbeleben = 0});
}

/// Was für einen Kämpfer bekannt sein muss
class SimEinheit {
  final Held held;
  final double angriff, verteidigung, leben;
  final int talent;
  final TruppenWerte truppe;
  final bool aether;
  const SimEinheit(this.held, this.angriff, this.verteidigung, this.leben,
      {this.talent = 0, this.truppe = const TruppenWerte(), this.aether = false});
}

class SimEffekt {
  final String k;
  double v;
  int n;
  final bool gut, nd;
  Object? x;
  SimEffekt(this.k, this.v, this.n, this.gut, {this.nd = false, this.x});
}

class _Diener {
  double hp;
  final double atk;
  _Diener(this.hp, this.atk);
}

class Kaempfer {
  final Held held;
  final int seite, pos;
  final String el, klasse;
  final double atk0, def0;
  double maxhp, hp, boost = 0, mana = 0;
  double tiles;
  final double krit, heilBonus, talentChance;
  bool lebt = true;
  final List<SimEffekt> fx = [];
  final List<_Diener> diener = [];
  final Map<String, double> flach = {'atk': 0, 'def': 0};
  double wahnsinn = 0;
  int schlag = 2;
  int wiederbelebt = 0;
  final List<Map<String, dynamic>> sp, pa;
  final Map<String, double> im;
  final Set<String> passive;
  double schadenGemacht = 0, geheilt = 0;
  int gezuendet = 0;
  final TruppenWerte truppe;
  int truppenRevives = 0, talentRevives = 0;

  Kaempfer(SimEinheit e, this.seite, this.pos, {Map<String, double> familie = const {}})
      : held = e.held,
        el = e.held.element,
        klasse = e.held.klasseKey,
        atk0 = e.angriff * (1 + (familie['atk'] ?? 0) + e.truppe.atk),
        def0 = e.verteidigung * (1 + (familie['def'] ?? 0) + e.truppe.def),
        maxhp = e.leben * (1 + (familie['hp'] ?? 0) + e.truppe.hp),
        hp = e.leben * (1 + (familie['hp'] ?? 0) + e.truppe.hp),
        tiles = (_kacheln[e.held.tempoId] ?? 10) / (1 + e.truppe.mana + (familie['mana'] ?? 0)),
        krit = e.truppe.krit + (familie['crit'] ?? 0),
        heilBonus = familie['heal'] ?? 0,
        talentChance = (_talentBasis[e.held.klasseKey] ?? 0) * const [1, 4, 7, 12, 15].where((n) => n <= e.talent).length,
        sp = [for (final s in (e.held.sim['sp'] as List? ?? const [])) (s as Map).cast<String, dynamic>()],
        pa = [
          for (final s in (e.held.sim['pa'] as List? ?? const []))
            if (e.aether || (s as Map)['ae'] != 1) (s as Map).cast<String, dynamic>()
        ],
        im = e.held.immun,
        passive = e.held.passive.toSet(),
        truppe = e.truppe;

  String get name => held.nameL;
  double summe(String k) {
    var s = 0.0;
    for (final e in fx) {
      if (e.k == k) s += e.v;
    }
    return s;
  }

  bool hat(String k) => fx.any((e) => e.k == k);
  double get atk => math.max(0.2, 1 + summe('atk')) * atk0 + flach['atk']!;
  double verteidigung({bool bypass = false}) {
    var s = 0.0;
    for (final e in fx) {
      if (e.k == 'def' && (!bypass || e.v < 0)) s += e.v;
    }
    return math.max(0.2, 1 + s) * def0 + flach['def']!;
  }

  double get anteil => (hp + boost) / maxhp;
}

class Kampf {
  final List<List<Kaempfer>> s;
  final math.Random r;
  final bool mitLog;
  final List<String> logbuch = [];
  int runde = 0;
  final int maxRunden;
  late List<List<String?>> brett;

  /// Kriegsregel (Allianzkrieg) – Zahlen sind Schätzungen, siehe lib/daten/kriegsregel.dart
  final KriegsRegel regel;
  final String? regelFarbe;

  bool get _blutig => regel == KriegsRegel.blutigerKrieg;

  Kampf(List<Kaempfer> angreifer, List<Kaempfer> verteidiger, this.r,
      {this.mitLog = false, this.maxRunden = 60, this.regel = KriegsRegel.keine, this.regelFarbe})
      : s = [angreifer, verteidiger] {
    brett = _neuesBrett();
    if (regel == KriegsRegel.sturmangriff) {
      // Mana-Tempo aller Helden „sehr schnell“ (Truppen-Mana wirkt weiter)
      for (final seite in s) {
        for (final k in seite) {
          k.tiles = k.tiles * _kacheln['very_fast']! / (_kacheln[k.held.tempoId] ?? 10);
        }
      }
    }
    if (regel == KriegsRegel.untoteHorde) _skeletteRufen();
    for (final k in verteidiger) {
      k.schlag = 1 + r.nextInt(4);
    }
    for (var i = 0; i < 2; i++) {
      for (final k in s[1 - i]) {
        _reviveFaktor[i] *= 1 - k.truppe.gegnerWiederbeleben;
      }
    }
    for (final seite in s) {
      for (final k in seite) {
        _passiveAnwenden(k);
        for (final st in k.pa) {
          for (final z in _ziele(k, _s(st, 'z', 'c'), null)) {
            _schritt(k, {...st, '_p': 1}, z);
          }
        }
      }
    }
  }

  /// Häufige Passivfähigkeiten (Heldenpassive) nach ihrer Kennung
  void _passiveAnwenden(Kaempfer k) {
    for (final p in k.passive) {
      if (p.startsWith('dodge_enemy_damage_special')) {
        k.fx.add(SimEffekt('dodge', 0.15, 999, true, nd: true));
      } else if (p.startsWith('special_damage_reduction') || p.startsWith('share_received_damage')) {
        k.fx.add(SimEffekt('dmgin', -0.1, 999, true, nd: true));
      } else if (p.startsWith('reduced_healing_for_all_enemies')) {
        for (final g in s[1 - k.seite]) {
          g.fx.add(SimEffekt('healin', -0.5, 999, false, nd: true));
        }
      } else if (p.startsWith('reduce_revival_health')) {
        _wenigerWiederbeleben[1 - k.seite] = true;
      } else if (p.startsWith('cheat_death') || p.startsWith('revive_chance')) {
        k.fx.add(SimEffekt('selfrev', p.startsWith('cheat_death') ? 0.05 : 0.5, 999, true, nd: true));
      }
    }
  }

  final _wenigerWiederbeleben = [false, false];

  /// Faktor auf jede Wiederbelebungs-Chance je Seite (Truppen-Fähigkeit des Gegners)
  final _reviveFaktor = [1.0, 1.0];

  void _log(String t) {
    if (mitLog) logbuch.add('$runde: $t');
  }

  String _wer(Kaempfer k) => k.seite == 0 ? k.name : '${k.name} (Gegner)';

  // ------------------------------------------------------------------ Brett
  List<List<String?>> _neuesBrett() {
    final b = List.generate(_breite, (_) => List<String?>.filled(_hoehe, null));
    for (var x = 0; x < _breite; x++) {
      for (var y = 0; y < _hoehe; y++) {
        while (true) {
          final c = simFarben[r.nextInt(5)];
          if (x >= 2 && b[x - 1][y] == c && b[x - 2][y] == c) continue;
          if (y >= 2 && b[x][y - 1] == c && b[x][y - 2] == c) continue;
          b[x][y] = c;
          break;
        }
      }
    }
    return b;
  }

  static Set<int> _treffer(List<List<String?>> b) {
    final m = <int>{};
    for (var y = 0; y < _hoehe; y++) {
      var x = 0;
      while (x < _breite) {
        final c = b[x][y];
        var e = x;
        while (e + 1 < _breite && b[e + 1][y] == c) {
          e++;
        }
        if (c != null && e - x >= 2) {
          for (var i = x; i <= e; i++) {
            m.add(i * 10 + y);
          }
        }
        x = e + 1;
      }
    }
    for (var x = 0; x < _breite; x++) {
      var y = 0;
      while (y < _hoehe) {
        final c = b[x][y];
        var e = y;
        while (e + 1 < _hoehe && b[x][e + 1] == c) {
          e++;
        }
        if (c != null && e - y >= 2) {
          for (var i = y; i <= e; i++) {
            m.add(x * 10 + i);
          }
        }
        y = e + 1;
      }
    }
    return m;
  }

  List<(List<int>, Set<int>)> _zuege() {
    final b = brett;
    final out = <(List<int>, Set<int>)>[];
    for (var x = 0; x < _breite; x++) {
      for (var y = 0; y < _hoehe; y++) {
        for (final d in const [(1, 0), (0, 1)]) {
          final x2 = x + d.$1, y2 = y + d.$2;
          if (x2 >= _breite || y2 >= _hoehe || b[x][y] == b[x2][y2]) continue;
          final t = b[x][y];
          b[x][y] = b[x2][y2];
          b[x2][y2] = t;
          final m = _treffer(b);
          b[x2][y2] = b[x][y];
          b[x][y] = t;
          if (m.isNotEmpty) out.add(([x, y, x2, y2], m));
        }
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ Hilfen
  List<Kaempfer> lebende(int seite) => s[seite].where((k) => k.lebt).toList();
  List<Kaempfer> _gegner(Kaempfer k) => lebende(1 - k.seite);
  List<Kaempfer> _freunde(Kaempfer k) => lebende(k.seite);
  List<Kaempfer> _nachbarn(Kaempfer z) => lebende(z.seite).where((k) => (k.pos - z.pos).abs() == 1).toList();
  bool get vorbei => lebende(0).isEmpty || lebende(1).isEmpty;
  bool get gewonnen => lebende(0).isNotEmpty && lebende(1).isEmpty;

  // ------------------------------------------------------------------ Effekte
  bool _effekt(Kaempfer z, String k, double v, int n, bool gut, {bool nd = false, Object? x}) {
    if (!z.lebt) return false;
    if (gut) {
      if (z.hat('bblock') && !nd) return false;
      z.fx.removeWhere((e) => e.k == k && e.gut == gut && e.x != 'stack');
    } else {
      if (z.hat('immune')) return false;
      final schutz = z.im[k == 'dot' ? (x as String? ?? 'dot') : k];
      if (schutz != null && r.nextDouble() < schutz) return false;
      final alle = z.im['ailments'];
      if (alle != null && r.nextDouble() < alle) return false;
      if (z.klasse == 'monk' && r.nextDouble() < z.talentChance) return false;
      if (z.truppe.widerstehen > 0 && r.nextDouble() < z.truppe.widerstehen) return false;
      final res = z.summe('resist');
      if (res > 0 && r.nextDouble() < res) return false;
      if (k == 'dot') {
        z.fx.removeWhere((e) => e.k == k && e.x == x);
      } else {
        z.fx.removeWhere((e) => e.k == k && e.gut == gut && e.x != 'stack');
      }
    }
    z.fx.add(SimEffekt(k, v, n, gut, nd: nd, x: x));
    return true;
  }

  double _heilen(Kaempfer z, double menge, {bool boost = false, Kaempfer? quelle}) {
    if (!z.lebt || menge <= 0 || _blutig) return 0;
    menge *= math.max(0.0, 1 + z.summe('healin'));
    final fiend = z.fx.where((e) => e.k == 'fiend').firstOrNull;
    if (fiend != null) {
      final rest = (fiend.x as double) - menge;
      fiend.x = rest;
      if (rest <= 0) z.fx.remove(fiend);
      return 0;
    }
    final vor = z.hp + z.boost;
    if (boost) {
      final frei = z.maxhp - z.hp;
      z.hp += math.min(frei, menge);
      z.boost = math.min(z.maxhp, z.boost + math.max(0.0, menge - frei));
    } else {
      z.hp = math.min(z.maxhp, z.hp + menge);
    }
    final d = z.hp + z.boost - vor;
    if (quelle != null) quelle.geheilt += d;
    return d;
  }

  double _schaden(Kaempfer z, double menge, Kaempfer? quelle, {String art = 'spezial'}) {
    if (!z.lebt || menge <= 0) return 0;
    menge *= math.max(0.0, 1 + z.summe('dmgin'));
    if (art == 'dot') menge *= math.max(0.0, 1 + z.summe('dotin'));
    if (art != 'dot' && z.diener.isNotEmpty) {
      final m = z.diener.first;
      final ab = math.min(m.hp, menge);
      m.hp -= ab;
      menge -= ab;
      if (m.hp <= 0) z.diener.removeAt(0);
    }
    final ab = math.min(z.boost, menge);
    z.boost -= ab;
    menge -= ab;
    z.hp -= menge;
    final gesamt = ab + menge;
    if (quelle != null) quelle.schadenGemacht += gesamt;
    // „Erhält x % allen Schadens seiner Verbündeten“
    if (art != 'dot' && art != 'magnet') {
      for (final m in s[z.seite]) {
        if (m == z || !m.lebt) continue;
        final e = m.fx.where((e) => e.k == 'magnet').firstOrNull;
        if (e != null) _schaden(m, gesamt * e.v, quelle, art: 'magnet');
      }
    }
    if (art != 'dot' && z.passive.contains('mana_on_damage_received')) z.mana = math.min(1.0, z.mana + 0.02);
    if (z.hp > 0 && z.hp < z.maxhp * 0.3 && z.passive.contains('heal_mana_on_low_health_once') && !z.fx.any((e) => e.k == 'lowhp')) {
      z.fx.add(SimEffekt('lowhp', 0, 999, true, nd: true));
      if (!_blutig) z.hp += z.maxhp * 0.15;
      z.mana = math.min(1.0, z.mana + 0.15);
    }
    if (z.hp <= 0) {
      _tod(z);
    } else if (art != 'dot' && z.klasse == 'paladin' && r.nextDouble() < z.talentChance) {
      _effekt(z, 'def', 0.25, 2, true);
    }
    return gesamt;
  }

  void _tod(Kaempfer k) {
    if (_blutig) {
      // Blutiger Krieg: keine Wiederbelebung jeder Art
      k
        ..hp = 0
        ..boost = 0
        ..lebt = false
        ..mana = 0;
      k.fx.clear();
      k.diener.clear();
      _log('${_wer(k)} fällt');
      return;
    }
    final sr = k.fx.where((e) => e.k == 'selfrev').firstOrNull;
    // Kämpfer-Talent: jede weitere Wiederbelebung wird halb so wahrscheinlich (Renewal 2026)
    if (k.klasse == 'fighter' && r.nextDouble() < k.talentChance * math.pow(0.5, k.talentRevives) * _reviveFaktor[k.seite]) {
      k.talentRevives++;
      k.hp = 1;
      _log('${_wer(k)} steht wieder auf (Kämpfer-Talent)');
      return;
    }
    if (k.truppe.wiederbeleben > 0 &&
        r.nextDouble() < k.truppe.wiederbeleben * math.pow(0.5, k.truppenRevives) * _reviveFaktor[k.seite]) {
      k.truppenRevives++;
      k.hp = k.maxhp * 0.1;
      _log('${_wer(k)} steht wieder auf (Truppe)');
      return;
    }
    if (sr != null) {
      k.hp = k.maxhp * sr.v;
      k.fx.removeWhere((e) => e.k == 'selfrev');
      _log('${_wer(k)} wird wiederbelebt');
      return;
    }
    k
      ..hp = 0
      ..boost = 0
      ..lebt = false
      ..mana = 0;
    k.fx.clear();
    k.diener.clear();
    _log('${_wer(k)} fällt');
  }

  // ------------------------------------------------------------------ Ziele
  Kaempfer _zielWaehlen(Kaempfer k) {
    final g = _gegner(k);
    final spott = g.where((x) => x.hat('taunt')).toList();
    if (spott.isNotEmpty) return spott[r.nextInt(spott.length)];
    if (k.seite == 1) {
      // Die Spiel-KI konzentriert sich oft auf einen Helden (meist den schwächsten)
      if (r.nextDouble() < kiFokus) return g.reduce((a, b) => a.hp + a.boost <= b.hp + b.boost ? a : b);
      return g[r.nextInt(g.length)];
    }
    double wert(Kaempfer z) =>
        (1 + farbVorteil(k.el, z.el) * 0.5) / math.max(0.05, z.anteil) + (z.hp + z.boost < 600 ? 5 : 0);
    return g.reduce((a, b) => wert(a) >= wert(b) ? a : b);
  }

  List<Kaempfer> _ziele(Kaempfer k, String z, Kaempfer? haupt) {
    final g = _gegner(k);
    final f = _freunde(k);
    final spott = g.where((x) => x.hat('taunt')).toList();
    final zufall = z.length > 1 && z.startsWith('r') && int.tryParse(z.substring(1)) != null;
    if (spott.isNotEmpty && (z == 'ae' || z == 'ne' || z == 'ed' || z == 'lo' || zufall)) return spott;
    if (zufall) {
      final n = int.parse(z.substring(1));
      return g.isEmpty ? [] : [for (var i = 0; i < n; i++) g[r.nextInt(g.length)]];
    }
    switch (z) {
      case 't':
        return haupt != null && haupt.lebt ? [haupt] : [];
      case 'tn':
        return haupt == null ? [] : [if (haupt.lebt) haupt, ..._nachbarn(haupt)];
      case 'n':
        return haupt == null ? [] : _nachbarn(haupt);
      case 'ae':
        return g;
      case 'ne':
        return g.where((x) => x != haupt).toList();
      case 'ed':
        if (g.isEmpty) return [];
        return g.length == 1 ? [g.first] : [g.first, g.last];
      case 'hp':
        return g.isEmpty ? [] : [g.reduce((a, b) => a.hp >= b.hp ? a : b)];
      case 'c':
        return k.lebt ? [k] : [];
      case 'cn':
        return [if (k.lebt) k, ...f.where((x) => (x.pos - k.pos).abs() == 1)];
      case 'aa':
      case 'tna':
        return f;
      case 'ao':
        return f.where((x) => x != k).toList();
      case 'na':
        return f.where((x) => (x.pos - k.pos).abs() == 1).toList();
      case 'wa':
        return f.isEmpty ? [] : [f.reduce((a, b) => a.hp / a.maxhp <= b.hp / b.maxhp ? a : b)];
    }
    if (z.startsWith('el:')) return f.where((x) => x.el == z.substring(3)).toList();
    switch (z) {
      case 'lo':
        return g.isEmpty ? [] : [g.reduce((a, b) => a.hp + a.boost <= b.hp + b.boost ? a : b)];
      case 'mm':
        return g.isEmpty ? [] : [g.reduce((a, b) => a.mana >= b.mana ? a : b)];
      case 'aem':
        return g.where((x) => x.diener.isNotEmpty || x.hat('fiend')).toList();
    }
    if (z.startsWith('tel:')) {
      final farbe = z.substring(4);
      return [if (haupt != null && haupt.lebt) haupt, ...g.where((x) => x.el == farbe && x != haupt)];
    }
    if (z.startsWith('eel:')) return g.where((x) => x.el == z.substring(4)).toList();
    return [];
  }

  // ------------------------------------------------------------------ Spezialfähigkeit
  static const _gegenGerichtet = {
    'dmg', 'dmgf', 'dot', 'st', 'mcut', 'fiend', 'insan', 'dispel', 'cblock', 'bblock', 'sblock', 'silence', 'maxhp', 'stack', 'rvblock',
    'mindless', 'magnet', 'pdmgf', 'bkurz',
  };

  void zuenden(Kaempfer k, {bool nochmal = false}) {
    if (k.hat('silence') || !k.lebt) return;
    k.mana = 0;
    k.gezuendet++;
    // Sinnloser Angriff: statt der eigenen Fähigkeit wird ein Verbündeter getroffen
    if (k.hat('mindless')) {
      final f = _freunde(k).where((x) => x != k).toList();
      if (f.isNotEmpty) {
        final z = f[r.nextInt(f.length)];
        _log('${_wer(k)} greift sinnlos ${_wer(z)} an');
        _schaden(z, simRoh(k.atk, z.verteidigung()) * 3 * 0.9 * 2.0, k);
      }
      return;
    }
    final haupt = _gegner(k).isEmpty ? null : _zielWaehlen(k);
    final flags = <String, double>{
      for (final s in k.sp)
        if (s['a'] == 'flag') _s(s, 'k'): _d(s, 'ch', 1),
    };
    var bypass = flags.containsKey('bypass') && r.nextDouble() < flags['bypass']!;
    if (k.klasse == 'ranger' && r.nextDouble() < k.talentChance) bypass = true;
    if (k.hat('bypass')) bypass = true;
    final unmiss = flags.containsKey('unmiss') || k.passive.contains('never_miss_special');
    final statusGesperrt = k.hat('sblock');
    final wahnsinn = k.wahnsinn > 0 && r.nextDouble() < math.min(1.0, k.wahnsinn / 100);
    if (wahnsinn) _log('${_wer(k)} trifft im Wahnsinn die eigenen Leute');
    final extra = <String, double>{
      for (final s in k.sp)
        if (s['a'] == 'dmgx') _s(s, 'el'): _d(s, 'v', 1),
    };
    final exe = k.sp.where((s) => s['a'] == 'exe').firstOrNull;
    final bed = k.sp.where((s) => s['a'] == 'dmgbed').toList();
    final kritFaehig = flags.containsKey('crit');
    final acc = k.summe('acc');
    final getroffen = <Kaempfer, bool>{};
    _log('${_wer(k)} zündet${haupt != null ? ' auf ${_wer(haupt)}' : ''}');
    for (final st in k.sp) {
      final a = _s(st, 'a');
      if (a == 'flag' || a == 'dmgx' || a == 'exe' || a == 'onkill' || a == 'dmgbed') continue;
      if (statusGesperrt && !(a == 'dmg' || a == 'dmgf' || a == 'heal' || a == 'healf')) continue;
      var ziele = _ziele(k, _s(st, 'z', 't'), haupt);
      if (wahnsinn && (a == 'dmg' || a == 'dmgf' || a == 'dot' || a == 'fiend' || (a == 'st' && _d(st, 'v') < 0))) {
        final f = _freunde(k);
        ziele = f.isEmpty ? [] : [f[r.nextInt(f.length)]];
      }
      for (final z in ziele) {
        if (z.seite != k.seite && _gegenGerichtet.contains(a)) {
          final tr = getroffen.putIfAbsent(z, () {
            if (acc < 0 && !unmiss && r.nextDouble() < -acc) return false;
            if ((a == 'dmg' || a == 'dmgf') && !bypass) {
              final dodge = z.summe('dodge') + (z.klasse == 'rogue' ? z.talentChance : 0);
              if (r.nextDouble() < dodge) {
                _log('${_wer(z)} weicht aus');
                return false;
              }
            }
            return true;
          });
          if (!tr) continue;
        }
        _schritt(k, st, z, haupt: haupt, bypass: bypass, extra: extra, exe: exe, bed: bed, krit: kritFaehig);
      }
    }
    for (final s in k.sp.where((s) => s['a'] == 'onkill')) {
      if (getroffen.keys.any((z) => !z.lebt)) {
        if (_s(s, 'k') == 'mana') {
          k.mana = math.min(1.0, k.mana + _d(s, 'v'));
        } else {
          _heilen(k, k.maxhp * _d(s, 'v'), quelle: k);
        }
      }
    }
    k.fx.removeWhere((e) => e.k == 'spdmg' && e.x == 'einmal');
    // Familien-Passiv „… chance: deals 70% damage to all enemies …“
    if (k.passive.any((p) => p.contains('extra_special_damage')) && r.nextDouble() < 0.5) {
      for (final g in _gegner(k)) {
        _trefferSpezial(k, g, 0.7, false, const {}, null);
      }
    }
    _wiederbeleben(k);
    // Truppen-Fähigkeit: Spezialfähigkeit zündet ein zweites Mal
    if (!nochmal && k.truppe.doppelt > 0 && r.nextDouble() < k.truppe.doppelt && !vorbei) {
      _log('${_wer(k)} zündet ein zweites Mal (Truppe)');
      zuenden(k, nochmal: true);
    } else if (!nochmal && regel == KriegsRegel.kleefeld && r.nextDouble() < 0.15 && !vorbei) {
      _log('${_wer(k)} zündet noch einmal (Kleefeld)');
      zuenden(k, nochmal: true);
    }
  }

  bool _hatSchutz(Kaempfer z) =>
      z.diener.isNotEmpty || z.fx.any((e) => e.gut && (e.k == 'def' || e.k == 'dmgin' || e.k == 'dodge' || e.k == 'spdef' || e.k == 'taunt'));

  double _spezialSchaden(Kaempfer k, Kaempfer z, double mult,
      {bool bypass = false,
      Map<String, double> extra = const {},
      Map<String, dynamic>? exe,
      List<Map<String, dynamic>> bed = const [],
      bool krit = false}) {
    if (exe != null) {
      final th = _d(exe, 'th');
      // positive Schwelle: „unter x % Leben“, negative: „über x % Leben“
      if ((th >= 0 && z.hp / z.maxhp < th) || (th < 0 && z.hp / z.maxhp > -th)) mult = _d(exe, 'v');
    }
    for (final b in bed) {
      if (_s(b, 'k') == 'schutz' && _hatSchutz(z)) {
        mult = _i(b, 'rel', 0) == 1 ? mult * (1 + _d(b, 'v')) : math.max(mult, _d(b, 'v'));
      } else if (_s(b, 'k') == 'zusatz') {
        mult *= 1 + _d(b, 'v') + _d(b, 'f') * z.mana;
      }
    }
    if (krit && r.nextDouble() < k.krit + k.summe('crit')) mult *= 1.5;
    // Verteidigung gegen Spezialfähigkeiten
    mult *= math.max(0.2, 1 - z.summe('spdef'));
    var el = _elementFaktor(k.el, z.el);
    if (extra.containsKey(z.el) && el < 2) el = 1 + extra[z.el]!;
    final fakt = 3 * (k.seite == 1 ? 1.1 : 0.9);
    var mehr = 1 + k.summe('spdmg');
    if (k.klasse == 'wizard' && r.nextDouble() < k.talentChance) mehr += 0.15 * z.fx.where((e) => e.gut).length;
    return simRoh(k.atk, z.verteidigung(bypass: bypass)) * fakt * mult * el * mehr * (0.97 + 0.06 * r.nextDouble());
  }

  void _trefferSpezial(Kaempfer k, Kaempfer z, double mult, bool bypass, Map<String, double> extra, Map<String, dynamic>? exe,
      {List<Map<String, dynamic>> bed = const [], bool krit = false}) {
    if (!z.lebt) return;
    final dmg = _spezialSchaden(k, z, mult, bypass: bypass, extra: extra, exe: exe, bed: bed, krit: krit);
    final echt = _schaden(z, dmg, k);
    for (final s in k.sp.where((s) => s['a'] == 'steal')) {
      for (final f in _ziele(k, _s(s, 'z', 'c'), null)) {
        _heilen(f, echt * _d(s, 'v'), boost: _i(s, 'b', 0) == 1, quelle: k);
      }
    }
    final c = z.fx.where((e) => e.k == 'counter').firstOrNull;
    if (c != null && !bypass) _schaden(k, echt * c.v, z, art: 'konter');
  }

  void _schritt(Kaempfer k, Map<String, dynamic> st, Kaempfer z,
      {Kaempfer? haupt,
      bool bypass = false,
      Map<String, double> extra = const {},
      Map<String, dynamic>? exe,
      List<Map<String, dynamic>> bed = const [],
      bool krit = false}) {
    final a = _s(st, 'a');
    final n = math.max(1, _i(st, 'n') - _i(st, 'spaet', 0));
    final nd = _i(st, 'nd', 0) == 1;
    switch (a) {
      case 'dmg':
        final mult = _d(st, 'v');
        if (mult < 0) {
          for (var i = 0; i < _i(st, 'wdh', 1); i++) {
            if (r.nextDouble() < _d(st, 'ch', 0.5)) _trefferSpezial(k, z, 0.9, bypass, extra, null);
          }
          return;
        }
        _trefferSpezial(k, z, mult, bypass, extra, exe, bed: bed, krit: krit);
      case 'dmgf':
        _schaden(z, _d(st, 'v') * (k.seite == 1 ? 1.1 : 0.9), k);
      case 'heal':
        _heilen(z, z.maxhp * _d(st, 'v') * (1 + k.heilBonus), quelle: k);
      case 'healf':
        _heilen(z, _d(st, 'v') * (1 + k.heilBonus), quelle: k);
      case 'boost':
        _heilen(z, _d(st, 'v') * (1 + k.heilBonus), boost: true, quelle: k);
      case 'hot':
      case 'hotp':
        final v = _d(st, 'v') * (a == 'hotp' ? z.maxhp : 1);
        _effekt(z, 'hot', v / math.max(1, n), n, true, nd: nd, x: _i(st, 'b', 0));
      case 'st':
        if (_s(st, 'bed') == 'schutz' && !_hatSchutz(z)) return;
        final v = _d(st, 'v');
        final k2 = _s(st, 'k');
        final gut = k2 == 'bypass' ? true : (k2 == 'dmgin' || k2 == 'dotin' ? v < 0 : v > 0);
        _effekt(z, k2, v, n, gut, nd: nd, x: _i(st, 'einmal', 0) == 1 ? 'einmal' : null);
      case 'dot':
        if (r.nextDouble() > _d(st, 'ch', 1)) return;
        _effekt(z, 'dot', _d(st, 'v') / math.max(1, n), n, false, nd: nd, x: _s(st, 'k', 'dot'));
      case 'dispel':
        final schutz = z.im['dispel'];
        if (z.hat('dprot') || (schutz != null && r.nextDouble() < schutz)) return;
        var weg = z.fx.where((e) => e.gut && !e.nd && e.x != 'stack').toList();
        final anz = _i(st, 'anz', 0);
        if (anz > 0 && weg.length > anz) weg = weg.sublist(weg.length - anz); // nur die neuesten
        z.fx.removeWhere((e) => weg.contains(e));
        if (_i(st, 'steal', 0) == 1) {
          for (final e in weg) {
            _effekt(k, e.k, e.v, e.n, true);
          }
        }
      case 'cleanse':
        if (z.hat('cblock')) return;
        final anz = _i(st, 'anz', 0);
        if (anz > 0) {
          final schlecht = z.fx.where((e) => !e.gut && !e.nd && e.x != 'stack').toList();
          z.fx.removeWhere((e) => schlecht.reversed.take(anz).contains(e));
        } else {
          z.fx.removeWhere((e) => !e.gut && !e.nd);
          z.wahnsinn = 0;
        }
      case 'mcut':
        if (z.hat('mimmun')) return;
        final schutz = z.im['mana_cut'];
        if (schutz != null && r.nextDouble() < schutz) return;
        if (z.klasse == 'cleric' && r.nextDouble() < z.talentChance) return;
        z.mana = math.max(0.0, z.mana - _d(st, 'v'));
      case 'mgain':
        z.mana = math.min(1.0, z.mana + _d(st, 'v'));
      case 'mregen':
        _effekt(z, 'mregen', _d(st, 'v'), n, true);
      case 'taunt':
      case 'counter':
      case 'immune':
      case 'dprot':
        _effekt(z, a, a == 'counter' ? _d(st, 'v') : 1, n, true, nd: nd);
      case 'cblock':
      case 'bblock':
      case 'sblock':
      case 'silence':
      case 'rvblock':
        if ((a == 'silence' || a == 'sblock') && z.klasse == 'cleric' && r.nextDouble() < z.talentChance) return;
        if ((a == 'silence' || a == 'sblock') && z.hat('simmun')) return;
        _effekt(z, a, 1, n, false, nd: nd);
      case 'minion':
        if (z.hat('mblock')) return;
        z.diener.add(_Diener(k.maxhp * _d(st, 'v'), k.atk * _d(st, 'atk', 0.1)));
        while (z.diener.length > 3) {
          z.diener.removeAt(0);
        }
      case 'mdestroy':
        if (_i(st, 'steal', 0) == 1 && z.diener.isNotEmpty) k.diener.addAll(z.diener.take(3 - k.diener.length));
        z.diener.clear();
      case 'fiend':
        if (z.hat('mblock')) return;
        _effekt(z, 'fiend', simRoh(k.atk, z.verteidigung()) * _d(st, 'v'), 99, false, x: z.maxhp * 0.2);
      case 'share':
        _effekt(z, 'dmgin', -0.15, n, true);
      case 'maxhp':
        z.maxhp = math.max(z.maxhp * 0.3, z.maxhp - _d(st, 'v'));
        z.hp = math.min(z.hp, z.maxhp);
      case 'insan':
        if (z.im.containsKey('insanity')) return;
        z.wahnsinn += _d(st, 'v');
      case 'stack':
        final k2 = _s(st, 'k');
        final v = _d(st, 'v'), mx = _i(st, 'max', 10), x = _i(st, 'x', 1);
        final alt = z.fx.where((e) => e.k == k2 && e.x == 'stack').firstOrNull;
        final grenze = v.abs() * mx;
        if (alt != null) {
          alt.v = (alt.v + v * x).clamp(-grenze, grenze);
        } else {
          z.fx.add(SimEffekt(k2, v * x, 999, k2 == 'dmgin' ? v < 0 : v > 0, x: 'stack'));
        }
      case 'flat':
        final k2 = _s(st, 'k');
        z.flach[k2] = (z.flach[k2] ?? 0) + _d(st, 'v');
      case 'selfrev':
        _effekt(z, 'selfrev', _d(st, 'v'), n, true, nd: true);
      case 'cleanseot':
        _effekt(z, 'cleanseot', 1, n, true, nd: nd);
      case 'healspaet':
        _effekt(z, 'healspaet', _d(st, 'v') * (1 + k.heilBonus), n, true, nd: nd);
      case 'pdmg':
        // Wiederkehrender Schaden des Zaubernden (z. B. Astralstrahl, Rachegeist)
        _effekt(k, 'pdmg', _d(st, 'v'), n, true, nd: true, x: (k, _i(st, 'anz', 1), _d(st, 'maxhp'), _i(st, 'dispel', 0) == 1));
      case 'pdmgf':
        _effekt(z, 'pdmgf', _d(st, 'v'), math.max(1, _i(st, 'spaet', 2)), z.seite == k.seite ? false : false, nd: true);
      case 'mindless':
        _effekt(z, 'mindless', 1, n, false, nd: nd);
      case 'mblock':
        _effekt(z, 'mblock', 1, n, z.seite == k.seite, nd: nd);
      case 'mimmun':
      case 'simmun':
        _effekt(z, a, 1, n, true, nd: nd);
      case 'magnet':
        _effekt(z, 'magnet', _d(st, 'v'), n, false, nd: nd);
      case 'boostp':
        _heilen(z, z.maxhp * _d(st, 'v'), boost: true, quelle: k);
      case 'bkurz':
        for (final e in z.fx.where((e) => e.gut && e.x != 'stack')) {
          e.n -= _i(st, 'v', 1);
        }
        z.fx.removeWhere((e) => e.n <= 0);
      case 'lkurz':
        for (final e in z.fx.where((e) => !e.gut && e.x != 'stack')) {
          e.n -= _i(st, 'v', 1);
        }
        z.fx.removeWhere((e) => e.n <= 0);
      case 'mtick':
        _effekt(z, 'mtick', _d(st, 'v'), n, true, nd: nd);
    }
  }

  void _wiederbeleben(Kaempfer k) {
    if (_blutig) return;
    for (final s in k.sp.where((s) => s['a'] == 'revive')) {
      for (final f in this.s[k.seite]) {
        if (f.lebt) continue;
        if (r.nextDouble() < _d(s, 'ch', 1) * math.pow(0.5, f.wiederbelebt) * _reviveFaktor[f.seite]) {
          f.lebt = true;
          f.hp = f.maxhp * _d(s, 'v') * math.pow(0.5, f.wiederbelebt) * (_wenigerWiederbeleben[f.seite] ? 0.2 : 1);
          f.wiederbelebt++;
          _log('${_wer(f)} wird von ${_wer(k)} wiederbelebt');
        }
      }
    }
  }

  // ------------------------------------------------------------------ Zugende
  double _manaFaktor(Kaempfer k) => math.max(0.0, 1 + k.summe('mana'));

  void _ticken(int seite) {
    for (final k in s[seite]) {
      if (!k.lebt) continue;
      for (final e in List.of(k.fx)) {
        if (!k.lebt) break;
        switch (e.k) {
          case 'dot':
          case 'fiend':
            _schaden(k, e.v, null, art: 'dot');
          case 'hot':
            _heilen(k, e.v, boost: e.x == 1);
          case 'mregen':
            k.mana = math.min(1.0, k.mana + e.v / k.tiles * _manaFaktor(k));
          case 'mtick':
            k.mana = math.min(1.0, k.mana + e.v);
          case 'cleanseot':
            if (!k.hat('cblock')) k.fx.removeWhere((x) => !x.gut && !x.nd && x.x != 'stack');
          case 'healspaet':
            if (e.n == 1) _heilen(k, e.v);
          case 'pdmgf':
            if (e.n == 1) _schaden(k, e.v, null, art: 'dot');
          case 'pdmg':
            final (Kaempfer quelle, int anz, double maxhp, bool bannt) = e.x as (Kaempfer, int, double, bool);
            for (var i = 0; i < anz; i++) {
              final g = _gegner(quelle);
              if (g.isEmpty) break;
              final z = g[r.nextInt(g.length)];
              _schaden(z, simRoh(quelle.atk, z.verteidigung()) * 3 * (quelle.seite == 1 ? 1.1 : 0.9) * e.v, quelle);
              if (maxhp > 0 && z.lebt) {
                z.maxhp = math.max(z.maxhp * 0.3, z.maxhp - maxhp);
                z.hp = math.min(z.hp, z.maxhp);
              }
              if (bannt && z.lebt && !z.hat('dprot')) z.fx.removeWhere((x) => x.gut && !x.nd && x.x != 'stack');
            }
        }
      }
      for (final e in k.fx) {
        e.n--;
      }
      k.fx.removeWhere((e) => e.n <= 0);
      for (final m in List.of(k.diener)) {
        final g = _gegner(k);
        if (g.isEmpty) break;
        final z = g[r.nextInt(g.length)];
        _schaden(z, simRoh(m.atk, z.verteidigung()) * 1.5, k, art: 'normal');
      }
    }
  }

  // ------------------------------------------------------------------ Spieler
  int _rolle(Kaempfer k) {
    final arten = k.sp.map((s) => s['a']).toSet();
    final gegnerBuffs = _gegner(k).any((g) => g.fx.any((e) => e.gut));
    if ((arten.contains('dispel') || arten.contains('bblock')) && gegnerBuffs) return 0;
    if (k.sp.any((s) => s['a'] == 'st' && _d(s, 'v') < 0 && (s['k'] == 'def' || s['k'] == 'edef'))) return 1;
    if (k.sp.any((s) => s['a'] == 'st' && _d(s, 'v') > 0 && s['k'] == 'atk')) return 1;
    const heil = {'heal', 'hot', 'boost', 'cleanse', 'revive', 'healf', 'hotp'};
    if (arten.any(heil.contains) && !arten.contains('dmg')) return 5;
    return 3;
  }

  void _spielerZuenden() {
    final team = lebende(0);
    final geladen = team.where((k) => k.mana >= 0.999 && !k.hat('silence')).toList()
      ..sort((a, b) => _rolle(a).compareTo(_rolle(b)));
    for (final k in geladen) {
      if (!k.lebt || vorbei) continue;
      if (_rolle(k) == 5) {
        final tot = s[0].any((f) => !f.lebt);
        final summeHp = team.fold(0.0, (a, f) => a + f.hp), summeMax = team.fold(0.0, (a, f) => a + f.maxhp);
        final schwach = team.any((f) => f.hp / f.maxhp < 0.55) || summeHp / summeMax < 0.75;
        final leiden = team.any((f) => f.fx.any((e) => !e.gut));
        final will = schwach ||
            (tot && k.sp.any((s) => s['a'] == 'revive')) ||
            (leiden && k.sp.any((s) => s['a'] == 'cleanse'));
        if (!will) continue;
      }
      zuenden(k);
    }
  }

  (List<int>, Set<int>) _zugWaehlen(List<(List<int>, Set<int>)> zuege) {
    final gegner = {for (final g in lebende(1)) g.pos: g};
    final team = lebende(0);
    final farbAtk = <String, double>{};
    for (final k in team) {
      farbAtk[k.el] = (farbAtk[k.el] ?? 0) + k.atk;
    }
    (List<int>, Set<int>)? bester;
    var bw = -1e9;
    for (final z in zuege) {
      var w = 0.0;
      final p = z.$1;
      for (final t in z.$2) {
        final x = t ~/ 10, y = t % 10;
        var c = brett[x][y];
        if (x == p[0] && y == p[1]) {
          c = brett[p[2]][p[3]];
        } else if (x == p[2] && y == p[3]) {
          c = brett[p[0]][p[1]];
        }
        final ziel = gegner[_spuren[x]];
        if (ziel != null) {
          final a = farbAtk[c] ?? 0;
          if (a > 0) {
            final dmg = simRoh(a, ziel.verteidigung()) * _elementFaktor(c!, ziel.el);
            w += math.min(dmg, ziel.hp + ziel.boost) / ziel.maxhp * 10;
            if (dmg >= ziel.hp + ziel.boost) w += 3;
          }
        }
        final mana = ziel == null ? 2 : 1;
        for (final k in team) {
          if (k.el == c && k.mana < 1) w += mana / k.tiles * 6;
        }
      }
      w += z.$2.length * 0.05 + r.nextDouble() * 0.01;
      if (w > bw) {
        bw = w;
        bester = z;
      }
    }
    return bester!;
  }

  void _spielerZug() {
    _spielerZuenden();
    if (vorbei) return;
    var zuege = _zuege();
    if (zuege.isEmpty) {
      brett = _neuesBrett();
      zuege = _zuege();
      if (zuege.isEmpty) return;
    }
    final p = _zugWaehlen(zuege).$1;
    final b = brett;
    final tausch = b[p[0]][p[1]];
    b[p[0]][p[1]] = b[p[2]][p[3]];
    b[p[2]][p[3]] = tausch;
    var combo = 0;
    while (true) {
      final m = _treffer(b);
      if (m.isEmpty) break;
      _kachelnWirken(m, combo);
      combo++;
      for (final t in m) {
        b[t ~/ 10][t % 10] = null;
      }
      for (var x = 0; x < _breite; x++) {
        final spalte = [for (var y = 0; y < _hoehe; y++) if (b[x][y] != null) b[x][y]];
        while (spalte.length < _hoehe) {
          spalte.add(simFarben[r.nextInt(5)]);
        }
        for (var y = 0; y < _hoehe; y++) {
          b[x][y] = spalte[y];
        }
      }
      if (vorbei || combo > 20) break;
    }
  }

  void _kachelnWirken(Set<int> m, int combo) {
    final team = lebende(0);
    final gegner = {for (final g in lebende(1)) g.pos: g};
    final comb = 0.1 * math.min(combo, 5);
    final talente = <String>{};
    for (final t in m) {
      final x = t ~/ 10, y = t % 10;
      final c = brett[x][y];
      final ziel = gegner[_spuren[x]];
      final farbe = team.where((k) => k.el == c).toList();
      final geist = ziel == null || !ziel.lebt;
      for (final k in farbe) {
        k.mana = math.min(1.0, k.mana + (geist ? 2 : 1) / k.tiles * _manaFaktor(k));
      }
      if (ziel == null || !ziel.lebt) continue;
      var a = farbe.fold(0.0, (s, k) => s + k.atk);
      if (a <= 0) a = 0.05 * team.fold(0.0, (s, k) => s + k.atk);
      final v = farbVorteil(c!, ziel.el);
      final el = v == 1 ? 1.0 : (v == -1 ? -0.5 : 0.0);
      var krit = 0.0;
      if (farbe.isNotEmpty) {
        final kc = farbe.map((k) => k.krit + k.summe('crit')).reduce(math.max);
        if (r.nextDouble() < kc) krit = 1.0;
      }
      final bp = farbe.any((k) => k.hat('bypass'));
      final verstaerkt = regel == KriegsRegel.steinverstaerkung && c == regelFarbe ? 1.3 : 1.0;
      final dmg = simRoh(a, ziel.verteidigung(bypass: bp)) * (1 + krit + el + comb) * verstaerkt * (0.98 + 0.04 * r.nextDouble());
      _schaden(ziel, dmg, farbe.isEmpty ? null : farbe.first, art: 'normal');
      ziel.mana = math.min(1.0, ziel.mana + 0.5 / ziel.tiles * _manaFaktor(ziel));
      for (final k in farbe) {
        final key = '${k.pos}-${ziel.pos}';
        if (!talente.add(key)) continue;
        if (k.klasse == 'barbarian' && r.nextDouble() < k.talentChance) {
          _effekt(ziel, 'dot', dmg * 0.6 / 5, 5, false, x: 'bleed');
        }
        if (k.klasse == 'sorcerer' && r.nextDouble() < k.talentChance) _effekt(ziel, 'mana', -0.5, 2, false);
      }
    }
  }

  // ------------------------------------------------------------------ Verteidigung (KI)
  void _kiZug() {
    for (final k in lebende(1)) {
      k.mana = math.min(1.0, k.mana + verteidigungRieseln / k.tiles * _manaFaktor(k));
    }
    final reihe = lebende(1)..sort((a, b) => a.pos.compareTo(b.pos));
    for (final k in reihe) {
      if (k.lebt && k.mana >= 0.999 && !k.hat('silence') && !vorbei) zuenden(k);
    }
    for (final k in lebende(1)..sort((a, b) => a.pos.compareTo(b.pos))) {
      if (vorbei) break;
      k.schlag--;
      if (k.schlag > 0) continue;
      k.schlag = 2;
      final ziele = lebende(0);
      final z = ziele[r.nextInt(ziele.length)];
      final dmg = simRoh(k.atk, z.verteidigung()) * 3 * 1.1 * _elementFaktor(k.el, z.el) * (0.97 + 0.06 * r.nextDouble());
      _schaden(z, dmg, k, art: 'normal');
      z.mana = math.min(1.0, z.mana + 0.05 * _manaFaktor(z));
      if (k.klasse == 'barbarian' && r.nextDouble() < k.talentChance) _effekt(z, 'dot', dmg * 0.6 / 5, 5, false, x: 'bleed');
    }
  }

  // ------------------------------------------------------------------ Kriegsregeln
  void _skeletteRufen() {
    for (final seite in s) {
      for (final k in seite) {
        if (k.lebt && k.diener.isEmpty) k.diener.add(_Diener(k.maxhp * 0.2, k.atk0 * 0.2));
      }
    }
  }

  /// Wirkung der Kriegsregel am Ende einer Runde (Leiste füllt sich etwa alle 4 Züge)
  void _regelRunde() {
    if (regel == KriegsRegel.feldhilfe) {
      for (final k in lebende(1)) {
        k.hp = math.min(k.maxhp, k.hp + k.maxhp * 0.025);
      }
    }
    if (runde % 4 != 0) return;
    switch (regel) {
      case KriegsRegel.pfeilhagel:
        for (final k in lebende(0)) {
          k.hp -= k.hp * 0.08;
        }
      case KriegsRegel.manasturm:
        for (final seite in s) {
          for (final k in seite) {
            if (k.lebt) k.mana = math.min(1.0, k.mana + 0.25);
          }
        }
      case KriegsRegel.kriegsausgleich:
        for (final seite in s) {
          for (final k in seite) {
            k.fx.removeWhere((e) => !e.nd);
          }
        }
      case KriegsRegel.elementarladung:
        for (final seite in s) {
          for (final k in seite) {
            if (k.lebt && k.el == regelFarbe) {
              _effekt(k, 'atk', 0.2, 3, true);
              _effekt(k, 'def', 0.2, 3, true);
            }
          }
        }
      case KriegsRegel.angriffsbonus:
        for (final k in lebende(1)) {
          k.fx.add(SimEffekt('atk', 0.1, 999, true, nd: true, x: 'stack'));
        }
      case KriegsRegel.untoteHorde:
        _skeletteRufen();
      default:
        break;
    }
  }

  /// Für Tests: Zugende einer Seite (Effekte ticken)
  void spielenEinenZugEnde(int seite) => _ticken(seite);

  /// Ganzen Kampf spielen. true = Angreifer gewinnt.
  bool spielen() {
    while (runde < maxRunden && !vorbei) {
      runde++;
      _spielerZug();
      _ticken(1);
      if (vorbei) break;
      _kiZug();
      _ticken(0);
      if (regel != KriegsRegel.keine && !vorbei) _regelRunde();
    }
    return gewonnen;
  }
}
