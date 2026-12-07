// E&P Team-Analyzer – Krieg aus den Spiel-Screenshots „Angriffsinfos“ auswerten
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Zwei Ansichten im Spiel:
//  - ANGRIFFSVERLAUF: je Zeile „Angreifer  Punkte  Verteidiger“. Rote/rosa Namen = Gegner,
//    weiße Namen = eigene Allianz.
//  - TOP-ANGREIFER: „Platz  Name  Punkte“, rote Zeile = Gegner, blaue Zeile = eigene Allianz.
// Oben steht der Spielstand (unsere Punkte links, Gegner rechts) und SIEG/NIEDERLAGE.
//
// Die Texterkennung liefert Wörter mit Position und Farbe (siehe erkennung/krieg_screenshot.dart).
// Hier wird daraus der Verlauf gebaut, über mehrere Screenshots zusammengefügt (Überlappungen
// zählen nur einmal) und eine Statistik je Spieler berechnet.

import 'krieg_auswertung.dart';
import 'sprache.dart';

/// Ein erkanntes Wort auf dem Screenshot
class KriegWort {
  final String text;
  final double x0, y0, x1, y1;

  /// Schrift ist rot/rosa (Gegner) – nur im Angriffsverlauf sinnvoll
  final bool rot;

  /// Zeilen-Hintergrund rechts/links neben dem Wort ist rot (Gegner) – nur bei Top-Angreifer sinnvoll.
  /// Getrennt, weil links vom Namen das (bunte) Porträt sitzt.
  final bool rotRechts;
  final bool rotLinks;
  const KriegWort(this.text, this.x0, this.y0, this.x1, this.y1,
      {this.rot = false, bool rotHinten = false, bool? rotRechts, bool? rotLinks})
      : rotRechts = rotRechts ?? rotHinten,
        rotLinks = rotLinks ?? rotHinten;
  double get my => (y0 + y1) / 2;
  double get h => y1 - y0;
}

class KriegAngriff {
  final String angreifer;
  final int punkte;
  final String verteidiger;

  /// true = einer von uns greift an
  final bool wir;

  /// Farbe war eindeutig (sonst wird die Seite später über die Namen bestimmt)
  final bool sicher;
  const KriegAngriff(this.angreifer, this.punkte, this.verteidiger, this.wir, {this.sicher = true});

  Map<String, dynamic> toJson() => {'a': angreifer, 'p': punkte, 'v': verteidiger, 'w': wir};
  factory KriegAngriff.ausJson(Map<String, dynamic> j) =>
      KriegAngriff(j['a'] as String, (j['p'] as num).toInt(), j['v'] as String, j['w'] == true);

  String get schluessel => '${nameSchluessel(angreifer)}|$punkte|${nameSchluessel(verteidiger)}';
}

class TopEintrag {
  final int platz;
  final String name;
  final int punkte;
  final bool wir;
  const TopEintrag(this.platz, this.name, this.punkte, this.wir);
  Map<String, dynamic> toJson() => {'r': platz, 'n': name, 'p': punkte, 'w': wir};
  factory TopEintrag.ausJson(Map<String, dynamic> j) =>
      TopEintrag((j['r'] as num).toInt(), j['n'] as String, (j['p'] as num).toInt(), j['w'] == true);
}

/// Vergleichsschlüssel für Namen: Lesefehler wie l/I/1 und O/0 und Leerzeichen/Klammern egal
String nameSchluessel(String n) => n
    .toLowerCase()
    .replaceAll(RegExp(r'[|l1!]'), 'i')
    .replaceAll('0', 'o')
    .replaceAll(RegExp(r'[^a-z0-9äöüßåøæ]'), '');

final _zahl = RegExp(r'^\d{1,4}$');

/// Wörter zu Zeilen gruppieren (gleiche Höhe), jede Zeile von links nach rechts
List<List<KriegWort>> _zeilen(List<KriegWort> w) {
  final s = [...w]..sort((a, b) => a.my.compareTo(b.my));
  final out = <List<KriegWort>>[];
  for (final x in s) {
    if (out.isNotEmpty) {
      final z = out.last;
      final my = z.map((e) => e.my).reduce((a, b) => a + b) / z.length;
      final h = z.map((e) => e.h).reduce((a, b) => a > b ? a : b);
      if ((x.my - my).abs() < h * 0.55) {
        z.add(x);
        continue;
      }
    }
    out.add([x]);
  }
  for (final z in out) {
    z.sort((a, b) => a.x0.compareTo(b.x0));
  }
  return out;
}

String _name(List<KriegWort> w) => w.map((e) => e.text).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();

bool _mehrheitRot(List<KriegWort> w) {
  var rot = 0.0, alle = 0.0;
  for (final x in w) {
    final g = (x.x1 - x.x0).abs();
    alle += g;
    if (x.rot) rot += g;
  }
  return alle > 0 && rot / alle > 0.5;
}

/// Levenshtein-Abstand (für Lesefehler wie „JNT904“/„JN1904“)
int abstand(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var vor = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final akt = List<int>.filled(b.length + 1, 0);
    akt[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final k = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final x = vor[j] + 1, y = akt[j - 1] + 1, z = vor[j - 1] + k;
      akt[j] = x < y ? (x < z ? x : z) : (y < z ? y : z);
    }
    vor = akt;
  }
  return vor[b.length];
}

/// Zwei gelesene Namen meinen vermutlich denselben Spieler
bool nameAehnlich(String a, String b) {
  final ka = nameSchluessel(a), kb = nameSchluessel(b);
  if (ka == kb) return true;
  final l = ka.length > kb.length ? ka.length : kb.length;
  if (l < 4) return false;
  // Kurze Namen: nur ein vertauschtes Zeichen („JNT904“/„JN1904“) – „Dirk“/„Dirk2“ bleiben getrennt
  if (l < 8) return ka.length == kb.length && abstand(ka, kb) <= 1;
  return abstand(ka, kb) <= 2;
}

bool _zeileGleich(KriegAngriff x, KriegAngriff y) =>
    x.punkte == y.punkte && nameAehnlich(x.angreifer, y.angreifer) && nameAehnlich(x.verteidiger, y.verteidiger);

/// Ergebnis eines Screenshots
class KriegSeite {
  final List<KriegAngriff> verlauf;
  final List<TopEintrag> top;
  final int? punkteWir, punkteGegner;
  final String? allianzWir, allianzGegner;

  /// 'sieg', 'niederlage', 'unentschieden' oder null
  final String? ergebnis;
  const KriegSeite(this.verlauf, this.top, this.punkteWir, this.punkteGegner, this.allianzWir, this.allianzGegner, this.ergebnis);
}

/// Einen Screenshot auswerten. [breite]/[hoehe] = Bildgröße in denselben Koordinaten wie die Wörter.
KriegSeite kriegSeiteLesen(List<KriegWort> woerter, double breite, double hoehe) {
  // ------------------------------------------------ Kopf: Spielstand und Ergebnis
  int? pWir, pGeg;
  String? aWir, aGeg, ergebnis;
  final oben = woerter.where((w) => w.my < hoehe * 0.16).toList();
  for (final w in oben) {
    final t = w.text.replaceAll(RegExp(r'[.,\s]'), '');
    if (RegExp(r'^\d{3,6}$').hasMatch(t)) {
      final v = int.parse(t);
      if (w.x1 < breite * 0.55) {
        pWir ??= v;
      } else if (w.x0 > breite * 0.45) {
        pGeg ??= v;
      }
    }
  }
  // Allianznamen: Zeile direkt unter den Punkten
  final zahlY = oben.where((w) => RegExp(r'^\d{3,6}$').hasMatch(w.text.replaceAll(RegExp(r'[.,\s]'), ''))).map((w) => w.y1).fold<double>(0, (a, b) => b > a ? b : a);
  if (zahlY > 0) {
    final namen = oben.where((w) => w.y0 >= zahlY - 2 && w.y0 < zahlY + (hoehe * 0.015) && !RegExp(r'\d').hasMatch(w.text)).toList();
    final links = namen.where((w) => w.x1 < breite * 0.5).toList()..sort((a, b) => a.x0.compareTo(b.x0));
    final rechts = namen.where((w) => w.x0 > breite * 0.5).toList()..sort((a, b) => a.x0.compareTo(b.x0));
    if (links.isNotEmpty) aWir = _name(links);
    if (rechts.isNotEmpty) aGeg = _name(rechts);
  }
  final kopf = woerter.where((w) => w.my < hoehe * 0.2).map((w) => w.text.toUpperCase()).join(' ');
  if (RegExp(r'SIEG|VICTORY').hasMatch(kopf)) {
    ergebnis = 'sieg';
  } else if (RegExp(r'NIEDERLAGE|DEFEAT').hasMatch(kopf)) {
    ergebnis = 'niederlage';
  } else if (RegExp(r'UNENTSCHIEDEN|DRAW').hasMatch(kopf)) {
    ergebnis = 'unentschieden';
  }

  // ------------------------------------------------ Listenbereich: zwischen Reitern und OK-Knopf
  double? listeOben, listeUnten;
  for (final w in woerter) {
    final t = w.text.toUpperCase();
    if (t.contains('ANGRIFFSVERLAUF') || t.contains('TOP-ANGREIFER') || t.contains('ATTACK HISTORY') || t.contains('TOP ATTACKERS')) {
      listeOben = listeOben == null ? w.y1 : (w.y1 > listeOben ? w.y1 : listeOben);
    }
    if (t == 'OK' && w.my > hoehe * 0.5) listeUnten = w.y0;
  }
  listeOben ??= hoehe * 0.3;
  listeUnten ??= hoehe * 0.8;
  // Nur Wörter im Dialog – Namensreste am linken/rechten Bildrand (Spielfeld dahinter) weglassen
  final liste = woerter
      .where((w) => w.my > listeOben! + 4 && w.my < listeUnten! && w.x0 > breite * 0.05 && w.x1 < breite * 0.95)
      .toList();
  final zeilen = _zeilen(liste);
  if (zeilen.isEmpty) return KriegSeite(const [], const [], pWir, pGeg, aWir, aGeg, ergebnis);

  // Abgeschnittene Zeilen am oberen/unteren Rand der Liste weglassen
  final hoehen = zeilen.map((z) => z.map((w) => w.h).reduce((a, b) => a > b ? a : b)).toList()..sort();
  final normal = hoehen[hoehen.length ~/ 2];
  bool abgeschnitten(List<KriegWort> z) {
    final h = z.map((w) => w.h).reduce((a, b) => a > b ? a : b);
    final top = z.map((w) => w.y0).reduce((a, b) => a < b ? a : b);
    final bot = z.map((w) => w.y1).reduce((a, b) => a > b ? a : b);
    if (h < normal * 0.7) return true;
    return top < listeOben! + normal * 0.3 || bot > listeUnten! - normal * 0.1;
  }

  // ------------------------------------------------ Welche Ansicht? Top-Liste: Platz links (schmal), Punkte ganz rechts
  var topStimmen = 0, verlaufStimmen = 0;
  for (final z in zeilen) {
    final zahlen = z.where((w) => _zahl.hasMatch(w.text)).toList();
    if (zahlen.isEmpty) continue;
    final ersteZahl = _zahl.hasMatch(z.first.text);
    final letzteZahl = _zahl.hasMatch(z.last.text);
    if (ersteZahl && letzteZahl && z.length >= 3) {
      topStimmen++;
    } else if (!ersteZahl && !letzteZahl) {
      verlaufStimmen++;
    }
  }
  final istTop = topStimmen > verlaufStimmen;

  final verlauf = <KriegAngriff>[];
  final top = <TopEintrag>[];
  for (final z in zeilen) {
    if (abgeschnitten(z)) continue;
    if (istTop) {
      if (z.length < 3 || !_zahl.hasMatch(z.first.text) || !_zahl.hasMatch(z.last.text)) continue;
      // Zahlen mitten in der Zeile sind Abzeichen auf dem Porträt (z. B. „2026“, „7“) – weg damit
      final name = _name(z.sublist(1, z.length - 1).where((w) => !_zahl.hasMatch(w.text)).toList());
      if (name.isEmpty) continue;
      // Seite über den Hintergrund zwischen Name und Punkten (links vom Namen sitzt das bunte Porträt)
      final namenW = z.sublist(1, z.length - 1).where((w) => !_zahl.hasMatch(w.text)).toList();
      final rot = (namenW.isNotEmpty && namenW.last.rotRechts) || z.last.rotLinks;
      top.add(TopEintrag(int.parse(z.first.text), name, int.parse(z.last.text), !rot));
    } else {
      // Mittlere Zahl suchen: die Zahl, die der Bildmitte am nächsten ist
      final mitte = breite / 2;
      var bestI = -1;
      var bestD = double.infinity;
      for (var i = 1; i < z.length - 1; i++) {
        if (!_zahl.hasMatch(z[i].text)) continue;
        final d = ((z[i].x0 + z[i].x1) / 2 - mitte).abs();
        if (d < bestD) {
          bestD = d;
          bestI = i;
        }
      }
      if (bestI < 1) continue;
      final links = z.sublist(0, bestI), rechts = z.sublist(bestI + 1);
      final a = _name(links), v = _name(rechts);
      if (a.isEmpty || v.isEmpty) continue;
      final aRot = _mehrheitRot(links), vRot = _mehrheitRot(rechts);
      // Angreifer weiß und Verteidiger rot = wir greifen an (und umgekehrt).
      // Sind beide gleich gefärbt (Farbe nicht erkannt), wird es später über die Namen geklärt.
      verlauf.add(KriegAngriff(a, int.parse(z[bestI].text), v, !aRot, sicher: aRot != vRot));
    }
  }
  return KriegSeite(verlauf, top, pWir, pGeg, aWir, aGeg, ergebnis);
}

/// Überlappung zweier Screenshots finden – mit Lesefehlern: Zeilen gelten als gleich, wenn die Punkte
/// stimmen und die Namen ähnlich sind; bei längeren Überlappungen darf eine Zeile ganz abweichen.
int _ueberlappungUnscharf(List<KriegAngriff> alt, List<KriegAngriff> neu) {
  for (var n = alt.length < neu.length ? alt.length : neu.length; n >= 1; n--) {
    var treffer = 0;
    for (var i = 0; i < n; i++) {
      if (_zeileGleich(alt[alt.length - n + i], neu[i])) treffer++;
    }
    if (treffer == n || (n >= 4 && treffer >= n - 1)) return n;
  }
  return 0;
}

/// Der ganze Krieg aus mehreren Screenshots
class KriegBericht {
  final List<KriegAngriff> verlauf = [];
  final Map<String, TopEintrag> top = {};
  int? punkteWir, punkteGegner;

  /// Angriffe pro Spieler im Krieg (im Spiel immer 6) – einstellbar, wird gespeichert
  int angriffeProSpieler = 6;

  KriegBericht();
  String? allianzWir, allianzGegner, ergebnis;

  /// Screenshots in der Reihenfolge hinzufügen, in der man durch die Liste scrollt
  void hinzufuegen(KriegSeite s) {
    punkteWir ??= s.punkteWir;
    punkteGegner ??= s.punkteGegner;
    allianzWir ??= s.allianzWir;
    allianzGegner ??= s.allianzGegner;
    ergebnis ??= s.ergebnis;
    if (s.verlauf.isNotEmpty) {
      final n = _ueberlappungUnscharf(verlauf, s.verlauf);
      verlauf.addAll(s.verlauf.skip(n));
    }
    for (final t in s.top) {
      top[nameSchluessel(t.name)] = t;
    }
  }

  bool get leer => verlauf.isEmpty && top.isEmpty;

  /// Wie viele abgeschnittene Namen beim Einlesen zusammengeführt wurden
  int zusammengefuehrt = 0;

  /// Angriffe mit unklarer Farbe über bekannte Namen der Seiten zuordnen
  void aufloesen() {
    final seite = <String, bool>{};
    for (final t in top.values) {
      seite[nameSchluessel(t.name)] = t.wir;
    }
    for (final a in verlauf.where((a) => a.sicher)) {
      seite[nameSchluessel(a.angreifer)] = a.wir;
      seite[nameSchluessel(a.verteidiger)] = !a.wir;
    }
    for (var i = 0; i < verlauf.length; i++) {
      final a = verlauf[i];
      if (a.sicher) continue;
      final sa = seite[nameSchluessel(a.angreifer)];
      final sv = seite[nameSchluessel(a.verteidiger)];
      final wir = sa ?? (sv == null ? a.wir : !sv);
      verlauf[i] = KriegAngriff(a.angreifer, a.punkte, a.verteidiger, wir, sicher: sa != null || sv != null);
    }
    zusammengefuehrt += _seitenAusVerlauf();
    zusammengefuehrt += _aehnlicheZusammenfuehren();
    zusammengefuehrt += _ueberPunkteZusammenfuehren();
    zusammengefuehrt += abgeschnitteneZusammenfuehren();
    doppelteEntfernt += _doppelteKuerzen();
  }

  /// Wie viele doppelt gelesene Angriffe entfernt wurden
  int doppelteEntfernt = 0;

  /// Mehr Angriffe als erlaubt? Dann sind es doppelt gelesene Zeilen (überlappende Screenshots):
  /// gleiche Angriffe (gleiche Punkte, gleiches Ziel) streichen, bis das Limit passt.
  int _doppelteKuerzen() {
    var n = 0;
    final zahl = <String, int>{};
    for (final a in verlauf) {
      zahl[nameSchluessel(a.angreifer)] = (zahl[nameSchluessel(a.angreifer)] ?? 0) + 1;
    }
    for (final e in zahl.entries.where((e) => e.value > angriffeProSpieler)) {
      var zuviel = e.value - angriffeProSpieler;
      for (var i = verlauf.length - 1; i >= 0 && zuviel > 0; i--) {
        final a = verlauf[i];
        if (nameSchluessel(a.angreifer) != e.key) continue;
        final frueher = verlauf.take(i).any((x) => _zeileGleich(x, a));
        if (frueher) {
          verlauf.removeAt(i);
          zuviel--;
          n++;
        }
      }
    }
    return n;
  }

  /// Wie oft kommt ein Name vor (Verlauf zählt, Top-Liste einmal)
  Map<String, int> _vorkommen() {
    final m = <String, int>{};
    for (final a in verlauf) {
      m[nameSchluessel(a.angreifer)] = (m[nameSchluessel(a.angreifer)] ?? 0) + 1;
      m[nameSchluessel(a.verteidiger)] = (m[nameSchluessel(a.verteidiger)] ?? 0) + 1;
    }
    for (final t in top.values) {
      m[nameSchluessel(t.name)] = (m[nameSchluessel(t.name)] ?? 0) + 1;
    }
    return m;
  }

  /// Seite der Top-Einträge über den Verlauf korrigieren (die Schriftfarbe im Verlauf ist zuverlässiger)
  int _seitenAusVerlauf() {
    final stimmen = <String, int>{};
    for (final a in verlauf.where((a) => a.sicher)) {
      stimmen[nameSchluessel(a.angreifer)] = (stimmen[nameSchluessel(a.angreifer)] ?? 0) + (a.wir ? 1 : -1);
      stimmen[nameSchluessel(a.verteidiger)] = (stimmen[nameSchluessel(a.verteidiger)] ?? 0) + (a.wir ? -1 : 1);
    }
    for (final e in top.entries.toList()) {
      final st = stimmen[e.key];
      if (st == null || st == 0) continue;
      final wir = st > 0;
      if (e.value.wir != wir) top[e.key] = TopEintrag(e.value.platz, e.value.name, e.value.punkte, wir);
    }
    return 0;
  }

  /// Leicht verlesene Namen derselben Seite zusammenführen („JNT904“ → „JN1904“, „BenkKenobi“ → „BenKenobi“)
  int _aehnlicheZusammenfuehren() {
    var n = 0;
    for (final wir in [true, false]) {
      var geaendert = true;
      while (geaendert) {
        geaendert = false;
        final namen = statistik(wir: wir).map((s) => s.name).toList();
        final vk = _vorkommen();
        outer:
        for (var i = 0; i < namen.length; i++) {
          for (var j = i + 1; j < namen.length; j++) {
            if (!nameAehnlich(namen[i], namen[j])) continue;
            final a = vk[nameSchluessel(namen[i])] ?? 0, b = vk[nameSchluessel(namen[j])] ?? 0;
            final (weg, bleibt) = a >= b ? (namen[j], namen[i]) : (namen[i], namen[j]);
            umbenennen(weg, bleibt);
            n++;
            geaendert = true;
            break outer;
          }
        }
      }
    }
    return n;
  }

  /// Top-Eintrag ohne Verlauf + Spieler mit Verlauf ohne Top-Eintrag und gleicher Punktsumme = derselbe Spieler
  /// (z. B. „maxximust“ in der Top-Liste, „maxximus171“ im Verlauf)
  int _ueberPunkteZusammenfuehren() {
    var n = 0;
    for (final wir in [true, false]) {
      final st = statistik(wir: wir);
      final ohneVerlauf = st.where((s) => s.angriffe == 0 && s.verteidigt == 0 && s.topPunkte != null).toList();
      final ohneTop = st.where((s) => s.angriffe > 0 && s.topPunkte == null).toList();
      for (final t in ohneVerlauf) {
        final passend = ohneTop.where((s) => s.punkte == t.topPunkte).toList();
        if (passend.length == 1) {
          umbenennen(t.name, passend.first.name);
          ohneTop.remove(passend.first);
          n++;
        }
      }
    }
    return n;
  }

  // ------------------------------------------------------------ Namen bearbeiten

  bool _gleich(String a, String b) => nameSchluessel(a) == nameSchluessel(b);

  /// Namen ändern – gibt es den neuen Namen schon, werden beide zusammengeführt
  void umbenennen(String alt, String neu) {
    neu = neu.trim();
    if (neu.isEmpty) return;
    for (var i = 0; i < verlauf.length; i++) {
      final a = verlauf[i];
      if (_gleich(a.angreifer, alt) || _gleich(a.verteidiger, alt)) {
        verlauf[i] = KriegAngriff(_gleich(a.angreifer, alt) ? neu : a.angreifer, a.punkte,
            _gleich(a.verteidiger, alt) ? neu : a.verteidiger, a.wir, sicher: a.sicher);
      }
    }
    final t = top.remove(nameSchluessel(alt));
    if (t != null) {
      final vorhanden = top[nameSchluessel(neu)];
      // Beim Zusammenführen den Eintrag mit mehr Punkten behalten (der vollständig gelesene)
      if (vorhanden == null || t.punkte > vorhanden.punkte) {
        top[nameSchluessel(neu)] = TopEintrag(t.platz, neu, t.punkte, t.wir);
      }
    }
    final v = top[nameSchluessel(neu)];
    if (v != null && v.name != neu) top[nameSchluessel(neu)] = TopEintrag(v.platz, neu, v.punkte, v.wir);
  }

  /// Spieler komplett entfernen (seine Angriffe und Verteidigungen und der Top-Eintrag)
  void entfernen(String name) {
    verlauf.removeWhere((a) => _gleich(a.angreifer, name) || _gleich(a.verteidiger, name));
    top.remove(nameSchluessel(name));
  }

  /// Spieler gehört doch zur anderen Allianz
  void seiteWechseln(String name) {
    for (var i = 0; i < verlauf.length; i++) {
      final a = verlauf[i];
      if (_gleich(a.angreifer, name) || _gleich(a.verteidiger, name)) {
        verlauf[i] = KriegAngriff(a.angreifer, a.punkte, a.verteidiger, !a.wir);
      }
    }
    final t = top[nameSchluessel(name)];
    if (t != null) top[nameSchluessel(name)] = TopEintrag(t.platz, t.name, t.punkte, !t.wir);
  }

  /// Abgeschnitten gelesene Namen („Herzog“, „Rez_Dem“) mit dem vollständigen Namen derselben Seite
  /// zusammenführen, wenn es genau einen passenden längeren Namen gibt. Gibt die Anzahl zurück.
  int abgeschnitteneZusammenfuehren() {
    var n = 0;
    for (final wir in [true, false]) {
      final namen = statistik(wir: wir).map((s) => s.name).toList();
      for (final kurz in namen) {
        final k = nameSchluessel(kurz);
        // Vorsichtig: kurze Namen („Dirk“) und „Nevyn“/„Nevyn2“ (nur 1 Zeichen mehr) nicht automatisch zusammenlegen
        if (k.length < 5) continue;
        final lang = namen.where((x) => nameSchluessel(x).length >= k.length + 2 && nameSchluessel(x).startsWith(k)).toList();
        if (lang.length == 1) {
          umbenennen(kurz, lang.first);
          n++;
        }
      }
    }
    return n;
  }

  /// Alle Namen einer Seite (für Vorschläge beim Umbenennen)
  List<String> namenDerSeite(bool wir) => statistik(wir: wir).map((s) => s.name).toList()..sort();

  /// Wie viele Angriffe konnten keiner Seite sicher zugeordnet werden?
  int get unsicher => verlauf.where((a) => !a.sicher).length;

  /// Anzeigename: der am häufigsten gelesene Schreibweise
  Map<String, String> get _namen {
    final z = <String, Map<String, int>>{};
    void zaehle(String n) => (z.putIfAbsent(nameSchluessel(n), () => {}))[n] = (z[nameSchluessel(n)]![n] ?? 0) + 1;
    for (final a in verlauf) {
      zaehle(a.angreifer);
      zaehle(a.verteidiger);
    }
    for (final t in top.values) {
      zaehle(t.name);
    }
    return {for (final e in z.entries) e.key: (e.value.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key};
  }

  /// Statistik je Spieler einer Seite
  List<SpielerStatistik> statistik({required bool wir}) {
    final namen = _namen;
    final m = <String, SpielerStatistik>{};
    SpielerStatistik s(String n) => m.putIfAbsent(nameSchluessel(n), () => SpielerStatistik(namen[nameSchluessel(n)] ?? n));
    for (final a in verlauf) {
      if (a.wir == wir) {
        s(a.angreifer)
          ..angriffe += 1
          ..punkte += a.punkte
          ..beste = a.punkte > s(a.angreifer).beste ? a.punkte : s(a.angreifer).beste
          ..nullRunden += a.punkte == 0 ? 1 : 0;
      } else {
        s(a.verteidiger)
          ..verteidigt += 1
          ..abgegeben += a.punkte
          ..gehalten += a.punkte == 0 ? 1 : 0;
      }
    }
    for (final t in top.values.where((t) => t.wir == wir)) {
      s(t.name)
        ..topPunkte = t.punkte
        ..topPlatz = t.platz;
    }
    return m.values.toList()..sort((a, b) => b.gesamt.compareTo(a.gesamt));
  }

  /// Kontrolle: Summen aus Verlauf und Top-Liste je Seite
  int summeVerlauf(bool wir) => verlauf.where((a) => a.wir == wir).fold(0, (x, a) => x + a.punkte);
  int summeTop(bool wir) => top.values.where((t) => t.wir == wir).fold(0, (x, t) => x + t.punkte);

  int get meisteAngriffe {
    final l = statistik(wir: true);
    return l.isEmpty ? 0 : l.map((s) => s.angriffe).reduce((a, b) => a > b ? a : b);
  }

  Map<String, dynamic> toJson() => {
        'verlauf': [for (final a in verlauf) a.toJson()],
        'top': [for (final t in top.values) t.toJson()],
        'pw': punkteWir,
        'pg': punkteGegner,
        'aw': allianzWir,
        'ag': allianzGegner,
        'e': ergebnis,
        'aps': angriffeProSpieler,
      };

  factory KriegBericht.ausJson(Map<String, dynamic> j) {
    final b = KriegBericht();
    b.verlauf.addAll([for (final x in (j['verlauf'] as List? ?? const [])) KriegAngriff.ausJson(Map<String, dynamic>.from(x as Map))]);
    for (final x in (j['top'] as List? ?? const [])) {
      final t = TopEintrag.ausJson(Map<String, dynamic>.from(x as Map));
      b.top[nameSchluessel(t.name)] = t;
    }
    b
      ..punkteWir = (j['pw'] as num?)?.toInt()
      ..punkteGegner = (j['pg'] as num?)?.toInt()
      ..allianzWir = j['aw'] as String?
      ..allianzGegner = j['ag'] as String?
      ..ergebnis = j['e'] as String?
      ..angriffeProSpieler = (j['aps'] as num?)?.toInt() ?? 6;
    return b;
  }

  /// In die bisherige Kriegsauswertung umrechnen (Tabelle, Vergleich, Speichern)
  KriegAuswertung alsAuswertung({String? datum}) {
    final wir = statistik(wir: true);
    final k = KriegAuswertung(
      [
        for (final s in wir)
          KriegSpieler(s.name, s.verteidigt, s.verteidigt - s.gehalten, s.abgegeben, s.gesamt),
      ],
      KriegInfo()
        ..datum = datum
        ..modus = [allianzGegner, ergebnisText].whereType<String>().join(' · '),
      angriffe: angriffeProSpieler,
    );
    k.bericht = this;
    return k;
  }

  String? get ergebnisText => switch (ergebnis) {
        'sieg' => tx('Sieg', 'Victory'),
        'niederlage' => tx('Niederlage', 'Defeat'),
        'unentschieden' => tx('Unentschieden', 'Draw'),
        _ => null,
      };

  /// Kurzer Text zum Teilen im Allianz-Chat
  String zusammenfassung() {
    final wir = statistik(wir: true);
    final geg = statistik(wir: false);
    final b = StringBuffer();
    b.writeln('⚔️ ${allianzWir ?? tx('Wir', 'Us')} ${punkteWir ?? '?'} : ${punkteGegner ?? '?'} ${allianzGegner ?? tx('Gegner', 'Enemy')}'
        '${ergebnisText == null ? '' : ' – $ergebnisText'}');
    if (wir.isNotEmpty) {
      b.writeln(tx('🏆 Top-Angreifer:', '🏆 Top attackers:'));
      for (final (i, s) in wir.take(5).indexed) {
        b.writeln('${i + 1}. ${s.name} – ${s.gesamt} (${s.angriffe} ${tx('Angr.', 'att.')}, Ø ${s.schnitt.toStringAsFixed(0)})');
      }
      final verteidiger = wir.where((s) => s.verteidigt >= 2).toList()..sort((a, b) => a.abgegebenSchnitt.compareTo(b.abgegebenSchnitt));
      if (verteidiger.isNotEmpty) {
        final v = verteidiger.first;
        b.writeln(tx('🛡️ Beste Verteidigung: ${v.name} (${v.verteidigt}× angegriffen, Ø ${v.abgegebenSchnitt.toStringAsFixed(0)} abgegeben)',
            '🛡️ Best defense: ${v.name} (${v.verteidigt}× attacked, avg ${v.abgegebenSchnitt.toStringAsFixed(0)} lost)'));
      }
      final max = angriffeProSpieler;
      final fehlen = wir.where((s) => s.angriffe < max).toList();
      if (fehlen.isNotEmpty && verlauf.isNotEmpty) {
        b.writeln(tx('⚠️ Weniger als $max Angriffe: ${fehlen.map((s) => '${s.name} (${s.angriffe})').join(', ')}',
            '⚠️ Fewer than $max attacks: ${fehlen.map((s) => '${s.name} (${s.angriffe})').join(', ')}'));
      }
    }
    if (geg.isNotEmpty) {
      b.writeln(tx('👹 Stärkster Gegner: ${geg.first.name} (${geg.first.gesamt})', '👹 Strongest enemy: ${geg.first.name} (${geg.first.gesamt})'));
    }
    b.write(tx('– ausgewertet mit dem E&P Team-Analyzer von FGSeRaser', '– evaluated with the E&P Team-Analyzer by FGSeRaser'));
    return b.toString();
  }
}

class SpielerStatistik {
  final String name;
  int angriffe = 0;
  int punkte = 0;
  int beste = 0;
  int nullRunden = 0;
  int verteidigt = 0;
  int abgegeben = 0;
  int gehalten = 0;
  int? topPunkte;
  int? topPlatz;
  SpielerStatistik(this.name);

  /// Gesamtpunkte: offiziell aus der Top-Liste, sonst aus dem Verlauf zusammengezählt
  int get gesamt => topPunkte ?? punkte;
  double get schnitt => angriffe == 0 ? 0 : punkte / angriffe;
  double get abgegebenSchnitt => verteidigt == 0 ? 0 : abgegeben / verteidigt;

  /// Verlauf und Top-Liste passen nicht zusammen (Screenshots fehlen?)
  bool get abweichung => topPunkte != null && angriffe > 0 && topPunkte != punkte;
}
