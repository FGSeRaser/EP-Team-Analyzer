import 'package:ep_team_analyzer/daten/krieg_verlauf.dart';
import 'package:flutter_test/flutter_test.dart';

/// Baut die Wörter einer Zeile nach, wie sie die Texterkennung liefert
List<KriegWort> _zeile(double y, List<(String, double, bool)> teile, {bool rotHinten = false}) => [
      for (final (text, x, rot) in teile) KriegWort(text, x, y, x + text.length * 22.0, y + 36, rot: rot, rotHinten: rotHinten),
    ];

List<KriegWort> _kopf() => [
      const KriegWort('5082', 285, 160, 360, 198),
      const KriegWort('3551', 730, 160, 795, 198),
      const KriegWort('Drachenküste', 280, 208, 457, 240),
      const KriegWort('Smågodis', 675, 208, 800, 240),
      const KriegWort('SIEG', 505, 255, 575, 285),
      const KriegWort('STURM-ANGRIFF', 763, 262, 910, 280),
      const KriegWort('BenKenobi', 755, 345, 890, 372),
      const KriegWort('58', 905, 345, 945, 372),
      const KriegWort('ANGRIFFSINFOS', 355, 620, 725, 660),
      const KriegWort('ANGRIFFSVERLAUF', 150, 740, 470, 772),
      const KriegWort('TOP-ANGREIFER', 635, 740, 905, 772),
      const KriegWort('OK', 505, 1740, 575, 1785),
    ];

void main() {
  test('Angriffsverlauf: Seiten nach Farbe, Kopf, abgeschnittene Zeile', () {
    final w = [
      ..._kopf(),
      ..._zeile(837, [('Sephiroth', 340, true), ('1', 530, false), ('KodaKana', 585, false)]),
      ..._zeile(886, [('Dadgom', 363, true), ('98', 520, false), ('HomZ88', 585, false)]),
      ..._zeile(1180, [('Dirk', 417, false), ('107', 510, false), ('Rez_Demorel', 595, true)]),
      ..._zeile(1376, [('Herzog', 275, false), ('Igzorn', 390, false), ('80', 518, false), ('Strong', 585, true), ('king', 700, true)]),
      // halb abgeschnitten am unteren Rand (nur die obere Hälfte der Schrift ist zu sehen)
      ...[const KriegWort('Sephiroth', 340, 1628, 540, 1645, rot: true), const KriegWort('10', 520, 1628, 560, 1645), const KriegWort('TrapShow', 585, 1628, 760, 1645)],
      // Namensreste des Spielfelds am Bildrand
      const KriegWort('adgo', 0, 645, 40, 675),
      const KriegWort('evyr', 1040, 795, 1080, 825),
    ];
    final s = kriegSeiteLesen(w, 1080, 2424);
    expect(s.punkteWir, 5082);
    expect(s.punkteGegner, 3551);
    expect(s.allianzWir, 'Drachenküste');
    expect(s.allianzGegner, 'Smågodis');
    expect(s.ergebnis, 'sieg');
    expect(s.top, isEmpty);
    expect(s.verlauf.length, 4);
    expect(s.verlauf[0].angreifer, 'Sephiroth');
    expect(s.verlauf[0].wir, isFalse);
    expect(s.verlauf[2].wir, isTrue);
    expect(s.verlauf[3].angreifer, 'Herzog Igzorn');
    expect(s.verlauf[3].verteidiger, 'Strong king');
    expect(s.verlauf[3].punkte, 80);
  });

  test('Top-Angreifer: Platz, Name, Punkte, Seite über Hintergrund; Porträt-Abzeichen ignoriert', () {
    final w = [
      ..._kopf(),
      ..._zeile(830, [('1', 135, false), ('KodaKana', 400, false), ('607', 878, false)]),
      ..._zeile(1050, [('3', 135, false), ('7', 365, false), ('Herr', 400, false), ('Sol', 500, false), ('495', 878, false)], rotHinten: true),
      ..._zeile(1490, [('7', 135, false), ('2026', 355, false), ('JN1904', 400, false), ('338', 878, false)]),
    ];
    final s = kriegSeiteLesen(w, 1080, 2424);
    expect(s.verlauf, isEmpty);
    expect(s.top.length, 3);
    expect(s.top[1].name, 'Herr Sol');
    expect(s.top[1].wir, isFalse);
    expect(s.top[2].name, 'JN1904');
    expect(s.top[2].punkte, 338);
    expect(s.top[0].wir, isTrue);
  });

  test('Bericht: Überlappung zählt einmal, Statistik je Spieler', () {
    final b = KriegBericht();
    const a1 = KriegAngriff('Dirk', 107, 'Rez_Demorel', true);
    const a2 = KriegAngriff('Dadgom', 98, 'HomZ88', false);
    const a3 = KriegAngriff('Dirk', 114, 'Herr Sol', true);
    const a4 = KriegAngriff('Strong king', 0, 'BenKenobi', false);
    b.hinzufuegen(const KriegSeite([a1, a2, a3], [], 5082, 3551, 'Drachenküste', 'Smågodis', 'sieg'));
    // Zweites Bild überlappt mit den letzten zwei Zeilen (eine davon mit Lesefehler l/I)
    b.hinzufuegen(const KriegSeite([KriegAngriff('Dadgom', 98, 'HomZ88', false), a3, a4], [], null, null, null, null, null));
    expect(b.verlauf.length, 4);
    final wir = b.statistik(wir: true);
    final dirk = wir.firstWhere((s) => s.name == 'Dirk');
    expect(dirk.angriffe, 2);
    expect(dirk.punkte, 221);
    expect(dirk.beste, 114);
    final ben = wir.firstWhere((s) => s.name == 'BenKenobi');
    expect(ben.verteidigt, 1);
    expect(ben.gehalten, 1);
    final k = b.alsAuswertung(datum: '06.12.2026');
    expect(k.bericht, isNotNull);
    expect(k.punkteWir, 221);
    expect(b.zusammenfassung(), contains('Dirk'));
  });

  test('Unklare Farbe wird über bekannte Namen zugeordnet', () {
    final b = KriegBericht();
    b.hinzufuegen(const KriegSeite([
      KriegAngriff('Dirk', 107, 'Rez_Demorel', true),
      KriegAngriff('Rez_Demorel', 31, 'BenKenobi', true, sicher: false),
    ], [], null, null, null, null, null));
    b.aufloesen();
    expect(b.verlauf[1].wir, isFalse);
    expect(b.unsicher, 0);
  });

  test('Namen: abgeschnittene automatisch zusammenführen, umbenennen, löschen, Seite wechseln', () {
    final b = KriegBericht();
    b.hinzufuegen(const KriegSeite([
      KriegAngriff('Herzog Igzorn', 29, 'Nevyn2', true),
      KriegAngriff('Herzog', 80, 'Strong king', true),
      KriegAngriff('Dirk', 107, 'Rez_Demorel', true),
      KriegAngriff('Dirk2', 50, 'Rez_Demorel', true),
      KriegAngriff('Nevyn', 14, 'SeRaser', false),
    ], [], null, null, null, null, null));
    b.aufloesen();
    final wir = b.statistik(wir: true);
    // „Herzog“ gehört zu „Herzog Igzorn“, „Dirk“ und „Dirk2“ bleiben getrennt
    expect(wir.firstWhere((s) => s.name == 'Herzog Igzorn').angriffe, 2);
    expect(wir.any((s) => s.name == 'Herzog'), isFalse);
    expect(wir.any((s) => s.name == 'Dirk2'), isTrue);
    expect(b.zusammengefuehrt, 1);
    // „Nevyn“ von Hand mit „Nevyn2“ zusammenführen
    b.umbenennen('Nevyn', 'Nevyn2');
    final geg = b.statistik(wir: false);
    final nev = geg.firstWhere((s) => s.name == 'Nevyn2');
    expect(nev.angriffe, 1);
    expect(nev.verteidigt, 1);
    b.entfernen('Dirk2');
    expect(b.statistik(wir: true).any((s) => s.name == 'Dirk2'), isFalse);
    b.seiteWechseln('SeRaser');
    expect(b.statistik(wir: false).any((s) => s.name == 'SeRaser'), isTrue);
  });

  test('Echte Lesefehler: unscharfe Überlappung, falsche Seite in Top-Liste, verlesene Namen, Punkte-Abgleich', () {
    final b = KriegBericht();
    // Bild 1 endet mit drei Zeilen, die auf Bild 2 wieder oben stehen – einmal verlesen („Bergkristal26“)
    b.hinzufuegen(const KriegSeite([
      KriegAngriff('Ragge 5', 61, 'Dirk', false),
      KriegAngriff('FranzPecker', 88, 'Bergkristall26', false),
      KriegAngriff('flocke', 17, 'Aeon', true),
      KriegAngriff('flocke', 56, 'Nevyn2', true),
      KriegAngriff('JN1904', 108, 'Ragge 5', true),
    ], [], 5082, 3551, 'Drachenküste', 'Smågodis', 'sieg'));
    b.hinzufuegen(const KriegSeite([
      KriegAngriff('FranzPecker', 88, 'Bergkristal26', false),
      KriegAngriff('flocke', 17, 'Aeon', true),
      KriegAngriff('flocke', 56, 'Nevyn2', true),
      KriegAngriff('JNT904', 108, 'Ragge 5', true),
      KriegAngriff('JNT904', 34, 'Ragge 5', true),
      KriegAngriff('maxximus171', 72, 'Krille', true),
    ], [
      // Top-Liste: Aeon fälschlich als „wir“ erkannt (Porträt-Farbe), maxximus171 verlesen
      TopEintrag(13, 'flocke', 73, true),
      TopEintrag(26, 'Aeon', 168, true),
      TopEintrag(18, 'maxximust', 72, true),
      TopEintrag(7, 'JN1904', 142, true),
    ], null, null, null, null, null));
    b.aufloesen();
    expect(b.verlauf.length, 7);
    final wir = b.statistik(wir: true);
    expect(wir.any((s) => s.name == 'Aeon'), isFalse, reason: 'Aeon greift im Verlauf rot an → Gegner');
    expect(wir.where((s) => s.name.startsWith('JN')).length, 1);
    final jn = wir.firstWhere((s) => s.name.startsWith('JN'));
    expect(jn.angriffe, 2);
    expect(jn.gesamt, 142);
    expect(jn.abweichung, isFalse);
    expect(wir.any((s) => s.name == 'maxximust'), isFalse);
    expect(wir.firstWhere((s) => s.name == 'maxximus171').topPunkte, 72);
    expect(wir.where((s) => s.name.startsWith('Bergkrist')).length, 1);
    expect(wir.firstWhere((s) => s.name == 'flocke').angriffe, 2);
  });

  test('Mehr als 6 Angriffe: doppelt gelesene Zeilen werden gestrichen, Auswertung nutzt 6', () {
    final b = KriegBericht();
    const f = [
      KriegAngriff('flocke', 81, 'Sagge', true),
      KriegAngriff('flocke', 77, 'Aeon', true),
      KriegAngriff('flocke', 17, 'Aeon', true),
      KriegAngriff('flocke', 56, 'Nevyn2', true),
      KriegAngriff('flocke', 80, 'Strong king', true),
      KriegAngriff('flocke', 10, 'Aeon', true),
    ];
    b.hinzufuegen(const KriegSeite([...f], [], null, null, null, null, null));
    // Zweites Bild ohne erkannte Überlappung: zwei Zeilen kommen doppelt
    b.hinzufuegen(const KriegSeite([KriegAngriff('Dirk', 5, 'Krille', true), KriegAngriff('flocke', 56, 'Nevyn2', true), KriegAngriff('flocke', 80, 'Strong king', true)],
        [], null, null, null, null, null));
    b.aufloesen();
    final fl = b.statistik(wir: true).firstWhere((s) => s.name == 'flocke');
    expect(fl.angriffe, 6);
    expect(fl.punkte, 321);
    expect(b.doppelteEntfernt, 2);
    expect(b.alsAuswertung().angriffe, 6);
  });
}
