// E&P Team-Analyzer – Gegner-Analyse: welche eigenen Helden gegen dieses Team?
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../daten/analyse.dart';
import '../daten/datenbank.dart';
import '../daten/gegner_stand.dart';
import '../daten/konter.dart';
import '../daten/werte.dart';
import '../daten/sprache.dart';
import '../daten/team_builder.dart';
import '../erkennung/kartentext.dart';
import '../erkennung/erkennung.dart';
import '../erkennung/screenshot.dart';
import '../overlay/auto_scan.dart';
import '../overlay/overlay_steuerung.dart';
import '../overlay/scan_foto.dart';
import '../sim/duell.dart';
import '../sim/sim_aufbau.dart';
import 'duell_seite.dart';
import 'sammlung_scope.dart';
import 'gegner_held_sheet.dart';
import 'held_detail.dart';
import 'helden_liste.dart';
import 'team_builder_seite.dart';
import 'team_karte.dart';
import 'widgets.dart';

class GegnerSeite extends StatefulWidget {
  final Datenbank db;
  const GegnerSeite({super.key, required this.db});

  @override
  State<GegnerSeite> createState() => _GegnerSeiteState();
}

class _GegnerSeiteState extends State<GegnerSeite> {
  final List<Held?> _gegner = List<Held?>.filled(5, null);
  final Map<int, GegnerStand> _stand = {}; // Platz -> Ausbau des Gegners (eingestellt oder aus Screenshot)
  bool _laeuft = false;
  String? _meldung;
  List<TeamVorschlag>? _ergebnis;
  List<String> _titel = const [];
  List<int?> _sim = const [];

  /// Nur Helden nehmen, die stark genug ausgebaut sind, um mitzuhalten
  bool _nurBrauchbare = true;
  int _ausgelassen = 0;

  /// Ab dieser „Wirkung“ (0.15 … 1.0) zählt ein eigener Held als brauchbar
  static const _brauchbarAb = 0.55;

  static List<String> get _pos => [
        tx('Flanke', 'Flank'),
        tx('Flügel', 'Wing'),
        'Tank',
        tx('Flügel', 'Wing'),
        tx('Flanke', 'Flank'),
      ];

  Future<void> _waehle(int i) async {
    final h = await Navigator.push<Held>(
      context,
      MaterialPageRoute(builder: (_) => HeldenListe(db: widget.db, auswahl: true, titel: tx('Gegner wählen', 'Pick enemy'))),
    );
    if (h != null) {
      setState(() {
        _gegner[i] = h;
        _stand.remove(i);
        _ergebnis = null;
      });
      await _bearbeiten(i);
    }
  }

  /// Kostüm, Level, LB, Talent des Gegners einstellen
  Future<void> _bearbeiten(int i) async {
    final h = _gegner[i];
    if (h == null) return;
    final erg = await gegnerBearbeiten(context, widget.db, h, _stand[i] ?? GegnerStand.standard(h));
    if (erg == null || !mounted) return;
    if (erg.wechseln) {
      await _waehle(i);
      return;
    }
    setState(() {
      if (erg.held != null) _gegner[i] = erg.held;
      if (erg.stand != null) _stand[i] = erg.stand!;
      _ergebnis = null;
    });
  }

  Future<void> _screenshot() async {
    final datei = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (datei == null) return;
    setState(() {
      _laeuft = true;
      _meldung = null;
    });
    try {
      final shot = await screenshotLaden(await datei.readAsBytes(), pfad: datei.path);
      final texteF = textLesen(shot);
      final erg = await erkennen(shot);
      final texte = await texteF;
      final ref = await ReferenzDaten.laden();
      final trainer = ref.trainer.toSet();
      // Die 5 sichersten Treffer, von links nach rechts
      final treffer = erg.treffer.where((t) => !trainer.contains(t.kandidaten.first.id)).toList()
        ..sort((a, b) => b.kandidaten.first.wert.compareTo(a.kandidaten.first.wert));
      final beste = treffer.take(5).toList()
        ..sort((a, b) {
          final z = a.zelle.zeile.compareTo(b.zelle.zeile);
          return z != 0 ? z : a.zelle.spalte.compareTo(b.zelle.spalte);
        });
      _uebernehmen(beste, erg, texte);
    } catch (e) {
      setState(() => _meldung = tx('Screenshot konnte nicht gelesen werden: $e', 'Could not read screenshot: $e'));
    }
    if (mounted) setState(() => _laeuft = false);
  }

  /// Erkannte Gegner (von links nach rechts) samt Stärke/Level aus dem Kartentext übernehmen
  void _uebernehmen(List<Treffer> beste, ErkennungsErgebnis erg, List<TextZeile> texte) {
    setState(() {
      for (var i = 0; i < 5; i++) {
        _gegner[i] = null;
        _stand.remove(i);
      }
      for (var i = 0; i < beste.length; i++) {
        final t = beste[i];
        final g = widget.db.nachId[t.kandidaten.first.id];
        _gegner[i] = g;
        final k = kartenTextLesen(t.zelle, erg.raster, texte);
        if (g != null && (k.staerke != null || k.level != null)) {
          final st = GegnerStand.standard(g)..staerke = k.staerke;
          if (k.level != null) {
            final lv = standAusLevel(g.sterne, k.level!);
            st
              ..stufe = lv.stufe
              ..level = lv.level
              ..lb = lv.lb;
          }
          if (k.talent != null) st.talent = k.talent!;
          _stand[i] = st;
        }
      }
      _meldung = beste.length < 5
          ? tx('Nur ${beste.length} Helden erkannt – fehlende bitte antippen und wählen.',
              'Only ${beste.length} heroes recognized – tap the empty slots to pick them.')
          : tx('Erkannt – bitte kurz prüfen. Antippen zum Ändern.', 'Recognized – please check. Tap to change.');
      _ergebnis = null;
    });
  }

  /// In der Blase: klein machen, im Spiel die Gegner-Verteidigung öffnen lassen, automatisch erkennen
  Future<void> _autoErkennen() async {
    setState(() => _meldung = null);
    await OverlaySteuerung.klein?.call();
    ScanBild? bild;
    String? fehler;
    try {
      bild = await AutoScan.gegner();
    } on ScanFehler catch (e) {
      fehler = e.text;
    } catch (e) {
      fehler = tx('Erkennung fehlgeschlagen: $e', 'Recognition failed: $e');
    }
    await OverlaySteuerung.aufklappen?.call();
    if (!mounted) return;
    if (bild == null) {
      setState(() => _meldung = '${fehler ?? tx('Kein Gegnerteam erkannt (abgebrochen oder Zeit abgelaufen). Öffne im Spiel die Verteidigung des Gegners und versuch es nochmal.', 'No enemy team recognized (cancelled or timed out). Open the enemy defense in the game and try again.')}'
          '${AutoScan.diagnose.isEmpty ? '' : '\n(${AutoScan.diagnose})'}');
      return;
    }
    _uebernehmen(bild.beste, bild.erg, bild.texte);
    if (_gegner.every((g) => g != null)) await _berechnen();
  }

  /// Eigene Helden, getrennt in brauchbar und zu schwach
  ({List<Held> pool, TeamBuilder b, int ausgelassen}) _brauchbar(KonterPlan plan) {
    final p = eigenerPool(context, widget.db);
    final gegnerKraft = <String, int>{
      for (final e in _stand.entries)
        if (_gegner[e.key] != null) _gegner[e.key]!.id: e.value.kraft(widget.db, _gegner[e.key]!),
    };
    final b = TeamBuilder(Analyse(widget.db),
        kraftVon: p.kraft, werteVon: p.werte, talentVon: p.talent, gegnerKraft: gegnerKraft, truppenInventar: p.truppen, konter: plan);
    if (!_nurBrauchbare) return (pool: p.pool, b: b, ausgelassen: 0);
    final gut = p.pool.where((h) => b.wirkung(h, Modus.angriff) >= _brauchbarAb).toList();
    if (gut.length >= 8) return (pool: gut, b: b, ausgelassen: p.pool.length - gut.length);
    // Zu wenige ausgebaute Helden: die besten 8 nehmen, damit überhaupt ein Team entsteht
    final sortiert = [...p.pool]..sort((x, y) => b.wirkung(y, Modus.angriff).compareTo(b.wirkung(x, Modus.angriff)));
    final pool = sortiert.take(8).toList();
    return (pool: pool, b: b, ausgelassen: p.pool.length - pool.length);
  }

  Future<void> _berechnen() async {
    final gegner = _gegner.whereType<Held>().toList();
    if (gegner.isEmpty) return;
    setState(() {
      _laeuft = true;
      _ergebnis = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    final plan = konterPlan(widget.db, _gegnerMitPlatz);
    final br = _brauchbar(plan);
    if (br.pool.length < 5) {
      setState(() {
        _ergebnis = const [];
        _laeuft = false;
      });
      return;
    }
    final p = eigenerPool(context, widget.db);
    final gegnerKraft = <String, int>{
      for (final e in _stand.entries)
        if (_gegner[e.key] != null) _gegner[e.key]!.id: e.value.kraft(widget.db, _gegner[e.key]!),
    };
    TeamBuilder neu({List<int>? muster, List<String?> wunsch = const []}) => TeamBuilder(Analyse(widget.db),
        kraftVon: p.kraft,
        werteVon: p.werte, talentVon: p.talent,
        gegnerKraft: gegnerKraft,
        truppenInventar: p.truppen,
        konter: plan,
        farbMuster: muster,
        farbWunsch: wunsch);

    // 1) Freie Suche: bestes Team egal welche Farben
    final frei = neu().baue(br.pool, Modus.gegner, gegner: _gegnerMitPlatz, anzahl: 3);
    // 2) Farb-Stapel in der empfohlenen Farbe (3 + Rest) – oft der stärkste Konter
    final stapelB = neu(muster: [3, 1, 1], wunsch: [plan.hauptFarbe]);
    final stapel = stapelB.baue(br.pool, Modus.gegner, gegner: _gegnerMitPlatz, anzahl: 1);

    String k(TeamVorschlag v) => (v.helden.map((h) => h.basisId).toList()..sort()).join('|');
    final liste = <({TeamVorschlag v, bool stapel})>[];
    void dazu(TeamVorschlag v, bool st) {
      if (liste.any((x) => k(x.v) == k(v))) return;
      liste.add((v: v, stapel: st));
    }

    if (frei.isNotEmpty) dazu(frei.first, false);
    if (stapel.isNotEmpty) dazu(stapel.first, true);
    for (final v in frei.skip(1)) {
      dazu(v, false);
    }
    // Jeden Kandidaten im Kampfsimulator gegen genau dieses Gegnerteam antreten lassen
    final sim = <String, double>{};
    try {
      if (!mounted) return;
      final sammlung = SammlungScope.lesen(context);
      final db = widget.db;
      final fremd = [
        for (var i = 0; i < 5; i++)
          if (_gegner[i] != null) gegnerEinheit(db, _gegner[i]!, _stand[i])
      ];
      final famFremd = familienWerte(db, _gegnerMitPlatz);
      for (final x in liste) {
        final eigen = eigeneEinheiten(db, sammlung, x.v.helden);
        final e = await duellRechnen(eigen, fremd, kaempfe: 200, famA: familienWerte(db, x.v.helden), famV: famFremd);
        sim[k(x.v)] = e.siegChance;
      }
    } catch (_) {
      sim.clear(); // Simulator nicht verfügbar → Schätzung bleibt
    }
    // Beste Chance zuerst (simuliert, sonst geschätzt)
    liste.sort((x, y) => sim.isNotEmpty
        ? (sim[k(y.v)] ?? 0).compareTo(sim[k(x.v)] ?? 0)
        : (y.v.chance ?? 0).compareTo(x.v.chance ?? 0));
    final stapelText = tx('Farb-Stapel: 3× ${farbName(plan.hauptFarbe)}', 'Color stack: 3× ${farbName(plan.hauptFarbe)}');
    var alt = 0;
    final titel = <String>[
      for (var i = 0; i < liste.length; i++)
        i == 0
            ? tx('Bester Konter', 'Best counter') + (liste[i].stapel ? ' · $stapelText' : '')
            : (liste[i].stapel ? stapelText : tx('Alternative ${++alt}', 'Alternative $alt')),
    ];
    if (!mounted) return;
    setState(() {
      _ergebnis = [for (final x in liste) x.v];
      _sim = [for (final x in liste) sim[k(x.v)] == null ? null : (sim[k(x.v)]! * 100).round()];
      _titel = titel;
      _ausgelassen = br.ausgelassen;
      _laeuft = false;
    });
  }

  /// Gegner in Platz-Reihenfolge (Flanke, Flügel, Tank, Flügel, Flanke); leere Plätze fallen weg
  List<Held> get _gegnerMitPlatz => _gegner.whereType<Held>().toList();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final gegner = _gegner.whereType<Held>().toList();
    final erg = _ergebnis;
    final tank = _gegner[2];
    final stark = tank == null ? null : starkGegen(tank.element);

    return Scaffold(
      appBar: AppBar(title: Text(tx('Gegner-Analyse', 'Enemy analysis'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(tx(
                'Gegnerteam per Screenshot einlesen oder die 5 Plätze antippen. Tippst du einen Gegner an, stellst du Kostüm, Stufe, Level, Limit Break und Talent so ein, wie er sie hat. Danach sucht die App aus deinen Helden die Teams mit der besten Chance – und sagt dir, wie du sie spielst.',
                'Load the enemy team from a screenshot or tap the 5 slots. Tap an enemy to set costume, ascension, level, limit break and talent like they have it. Then the app finds your teams with the best chance – and tells you how to play them.')),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: _laeuft ? null : _screenshot,
              icon: const Icon(Icons.photo_camera),
              label: Text(tx('Screenshot vom Gegnerteam', 'Enemy team screenshot')),
            ),
          ),
          if (imOverlay)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: FilledButton.tonalIcon(
                onPressed: _laeuft ? null : _autoErkennen,
                icon: const Icon(Icons.radar),
                label: Text(tx('Automatisch erkennen (im Spiel)', 'Auto-detect (in game)')),
              ),
            ),
          if (imOverlay)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                  tx('Die Blase wird klein. Öffne im Spiel die Verteidigung des Gegners und warte kurz – die Blase geht mit den Gegnern und deinen Konter-Teams wieder auf. Punkt antippen = abbrechen.',
                      'The bubble shrinks. Open the enemy defense in the game and wait a moment – the bubble reopens with the enemies and your counter teams. Tap the dot = cancel.'),
                  style: t.textTheme.bodySmall),
            ),
          if (_meldung != null)
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text(_meldung!, style: t.textTheme.bodySmall)),
          if (imOverlay && AutoScan.letztesFoto != null && _gegner.any((g) => g == null))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => scanFotoZeigen(context),
                icon: const Icon(Icons.image_search, size: 18),
                label: Text(tx('Letztes Scan-Foto ansehen', 'View last scan photo')),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
            child: Row(children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: GestureDetector(
                    onTap: () => _gegner[i] == null ? _waehle(i) : _bearbeiten(i),
                    onLongPress: _gegner[i] == null
                        ? null
                        : () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) => HeldDetail(db: widget.db, held: _gegner[i]!))),
                    child: Column(children: [
                      _gegner[i] == null
                          ? Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: t.colorScheme.outline),
                              ),
                              child: const Icon(Icons.add),
                            )
                          : HeldBild(_gegner[i]!, groesse: 56),
                      const SizedBox(height: 3),
                      Text(_gegner[i]?.nameL ?? _pos[i],
                          style: t.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (_gegner[i] != null && _stand[i] != null) ...[
                        Text('${_stand[i]!.kraft(widget.db, _gegner[i]!)}', style: t.textTheme.labelSmall),
                        if (_stand[i]!.kurz(_gegner[i]!).isNotEmpty)
                          Text(_stand[i]!.kurz(_gegner[i]!),
                              style: t.textTheme.labelSmall?.copyWith(fontSize: 9), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ] else if (_gegner[i] != null)
                        Text(tx('Standard', 'Default'), style: t.textTheme.labelSmall?.copyWith(fontSize: 9, color: t.disabledColor)),
                      Text(_pos[i], style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary)),
                    ]),
                  ),
                ),
            ]),
          ),
          if (tank != null && stark != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                CircleAvatar(backgroundColor: elementFarbe(stark), radius: 8),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(tx('Tank ${tank.nameL} ist ${elementName(tank.element)} – stark dagegen: ${elementName(stark)}',
                      'Tank ${tank.nameL} is ${elementName(tank.element)} – strong against it: ${elementName(stark)}')),
                ),
              ]),
            ),
          if (gegner.isNotEmpty) _bauplan(t, konterPlan(widget.db, _gegnerMitPlatz)),
          if (gegner.isNotEmpty)
            SwitchListTile(
              title: Text(tx('Nur gut ausgebaute Helden', 'Only well-built heroes')),
              subtitle: Text(tx('Lässt Helden weg, die zu wenig Leben, Verteidigung oder Angriff haben und schnell umfallen würden.',
                  'Skips heroes with too little HP, defense or attack that would go down fast.')),
              value: _nurBrauchbare,
              onChanged: (v) => setState(() {
                _nurBrauchbare = v;
                _ergebnis = null;
              }),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: gegner.isEmpty || _laeuft ? null : _berechnen,
              icon: const Icon(Icons.psychology),
              label: Text(tx('Beste Teams gegen diesen Gegner', 'Best teams against this enemy')),
            ),
          ),
          if (_laeuft) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
          if (erg != null && erg.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tx('Trag zuerst mindestens 5 eigene Helden unter „Meine“ ein.',
                  'First add at least 5 of your heroes under "Mine".')),
            ),
          if (erg != null && erg.isNotEmpty && _ausgelassen > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                  tx('$_ausgelassen deiner Helden wurden weggelassen, weil sie zu schwach ausgebaut sind.',
                      '$_ausgelassen of your heroes were skipped because they are not built up enough.'),
                  style: t.textTheme.bodySmall),
            ),
          if (erg != null)
            for (var i = 0; i < erg.length; i++)
              TeamKarte(
                db: widget.db,
                v: erg[i],
                titel: i < _titel.length ? _titel[i] : tx('Alternative $i', 'Alternative $i'),
                simChance: i < _sim.length ? _sim[i] : null,
                onSimulieren: () => duellOeffnen(context, widget.db, meins: erg[i].helden, gegner: _gegner, gegnerStand: _stand),
              ),
          if (erg != null && erg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tx('Die Prozentzahl mit dem Kampf-Symbol kommt aus dem Kampfsimulator: 200 Kämpfe deines Teams gegen genau dieses '
                        'Gegnerteam, Zug für Zug mit Spielbrett, Fähigkeiten, Truppen und Emblemen. Die Truppen des Gegners kennt die App nicht '
                        '(angenommen: Krit-Truppen), und die Spielformeln sind nur angenähert – „Kampf simulieren“ zeigt Details und einen Beispielkampf.',
                    'The percentage with the battle icon comes from the battle simulator: 200 fights of your team against exactly this '
                        'enemy team, turn by turn with board, skills, troops and emblems. The enemy troops are unknown (assumed: crit troops), '
                        'and the game formulas are approximated – "Simulate battle" shows details and an example fight.'),
                style: t.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  /// „So baust du dagegen“: Farben, nötige Werkzeuge mit deinen Kandidaten, Ziele, Tipps
  Widget _bauplan(ThemeData t, KonterPlan plan) {
    final br = _brauchbar(plan);
    final b = br.b;
    double guete(Held h) => b.wirkung(h, Modus.angriff) * (0.55 + 0.45 * TeamBuilder.tempoWert(h.tempoId)) * b.kraft(h);

    List<Held> kandidaten(KonterBedarf k) {
      final bester = <String, Held>{};
      for (final h in br.pool.where((h) => k.loest(h) >= 1)) {
        final alt = bester[h.basisId];
        if (alt == null || guete(h) > guete(alt)) bester[h.basisId] = h;
      }
      return bester.values.toList()..sort((x, y) => guete(y).compareTo(guete(x)));
    }

    final farbe1 = plan.hauptFarbe, farbe2 = plan.zweitFarbe;
    return Abschnitt(tx('So baust du dagegen', 'How to build against it'), icon: Icons.construction, kinder: [
      // Farben
      Row(children: [
        CircleAvatar(backgroundColor: elementFarbe(farbe1), radius: 9),
        if (farbe2 != null) ...[const SizedBox(width: 4), CircleAvatar(backgroundColor: elementFarbe(farbe2), radius: 9)],
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            farbe2 == null
                ? tx('Farbe: vor allem ${farbName(farbe1)}', 'Color: mainly ${farbName(farbe1)}')
                : tx('Farben: ${farbName(farbe1)}, dazu ${farbName(farbe2)}', 'Colors: ${farbName(farbe1)}, plus ${farbName(farbe2)}'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ]),
      for (final h in plan.hinweise)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $h', style: t.textTheme.bodySmall)),
      const Divider(height: 20),
      // Werkzeuge
      Text(tx('Das brauchst du im Team', 'What your team needs'), style: t.textTheme.titleSmall),
      const SizedBox(height: 4),
      if (plan.bedarf.isEmpty) Text(tx('Nichts Besonderes – einfach stark und mit Farbvorteil angreifen.', 'Nothing special – just attack strong with color advantage.')),
      for (final k in plan.bedarf) ...[
        Builder(builder: (_) {
          final kand = kandidaten(k);
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(kand.isEmpty ? Icons.cancel : Icons.check_circle, size: 18, color: kand.isEmpty ? t.colorScheme.error : Colors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(k.titel + (k.gewicht >= 1.2 ? tx('  · wichtig', '  · important') : ''),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(tx('gegen ${k.warum}', 'vs ${k.warum}'), style: t.textTheme.bodySmall),
                  Text(
                    kand.isEmpty
                        ? tx('Hast du nicht (gut ausgebaut) – Lücke, die du mit Gegenständen (z. B. Antidot, Mana-Trank) füllen musst',
                            'You don\'t have it (well built) – a gap to cover with items (e.g. antidote, mana potion)')
                        : tx('Deine Kandidaten: ${kand.take(3).map((h) => h.nameL).join(', ')}', 'Your candidates: ${kand.take(3).map((h) => h.nameL).join(', ')}'),
                    style: t.textTheme.bodySmall?.copyWith(color: kand.isEmpty ? t.colorScheme.error : t.colorScheme.primary),
                  ),
                ]),
              ),
            ]),
          );
        }),
      ],
      const Divider(height: 20),
      // Ziele
      Text(tx('Reihenfolge zum Ausschalten', 'Order to take them out'), style: t.textTheme.titleSmall),
      const SizedBox(height: 4),
      for (var i = 0; i < plan.ziele.length; i++)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(children: [
            SizedBox(width: 22, child: Text('${i + 1}.', style: const TextStyle(fontWeight: FontWeight.bold))),
            HeldBild(plan.ziele[i].held, groesse: 26),
            const SizedBox(width: 8),
            Expanded(child: Text('${plan.ziele[i].held.nameL} – ${plan.ziele[i].grund}', style: t.textTheme.bodySmall)),
          ]),
        ),
    ]);
  }
}
