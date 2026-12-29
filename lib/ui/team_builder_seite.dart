// E&P Team-Analyzer – Team-Builder: beste Teams aus der eigenen Sammlung
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/analyse.dart';
import '../daten/ausbau.dart';
import '../daten/datenbank.dart';
import '../daten/kriegsregel.dart';
import '../daten/sprache.dart';
import '../daten/team_builder.dart';
import '../daten/titan.dart';
import '../daten/truppen_besitz.dart';
import '../daten/werte.dart';
import '../erkennung/screenshot.dart';
import '../erkennung/titan_text.dart';
import '../sim/pruefung.dart';
import '../sim/sim_aufbau.dart';
import 'sammlung_scope.dart';
import 'team_karte.dart';
import 'widgets.dart';

/// Eigene Helden + ihre Stärke (Spiel-Stärke, sonst berechnet)
({List<Held> pool, Map<String, int> kraft, Map<String, Stand> werte, List<EigeneTruppe> truppen, Map<String, int> talent}) eigenerPool(
        BuildContext context, Datenbank db) =>
    poolAusSammlung(SammlungScope.lesen(context), db);

class TeamBuilderSeite extends StatefulWidget {
  final Datenbank db;
  const TeamBuilderSeite({super.key, required this.db});

  @override
  State<TeamBuilderSeite> createState() => _TeamBuilderSeiteState();
}

class _TeamBuilderSeiteState extends State<TeamBuilderSeite> {
  Modus _modus = Modus.verteidigung;
  TitanInfo _titan = TitanInfo();
  String? _titanMeldung;
  bool _laeuft = false;
  List<TeamVorschlag>? _ergebnis;

  /// Allianzkrieg: Regel, Regel-Farbe, Angriff/Verteidigung, Tankfarbe
  KriegsRegel _regel = KriegsRegel.keine;
  String? _regelFarbe;
  bool _kriegVert = false;

  /// Krieg-Angriff: Farbe des Gegner-Tanks · Verteidigung: Farbe des eigenen Tanks (null = egal)
  String? _tankFarbe;

  /// Krieg-Angriff: je Team eine andere Gegner-Tankfarbe (Feuer, Eis, Natur, Heilig, Finster, beliebig)
  bool _jeTankfarbe = false;
  static const _tankReihe = <String?>['rot', 'blau', 'gruen', 'gelb', 'lila', null];

  bool get _kriegAngriff => _modus == Modus.krieg && !_kriegVert;

  /// Womit der Builder tatsächlich rechnet (Kriegs-Verteidigung = Verteidigung mit Kriegsregel)
  Modus get _bauModus => _modus == Modus.krieg && _kriegVert ? Modus.verteidigung : _modus;

  @override
  void initState() {
    super.initState();
    _kriegEinstellungenLaden();
  }

  Future<void> _kriegEinstellungenLaden() async {
    final p = await SharedPreferences.getInstance();
    final r = p.getString('krieg_regel');
    if (!mounted) return;
    setState(() {
      _regel = KriegsRegel.values.firstWhere((x) => x.name == r, orElse: () => KriegsRegel.keine);
      _regelFarbe = p.getString('krieg_regel_farbe');
    });
  }

  Future<void> _kriegEinstellungenSpeichern() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('krieg_regel', _regel.name);
    if (_regelFarbe == null) {
      await p.remove('krieg_regel_farbe');
    } else {
      await p.setString('krieg_regel_farbe', _regelFarbe!);
    }
  }

  TeamBuilder _builder(({List<Held> pool, Map<String, int> kraft, Map<String, Stand> werte, List<EigeneTruppe> truppen, Map<String, int> talent}) p,
          {math.Random? zufall, List<Set<String>> schonGezeigt = const []}) =>
      TeamBuilder(
        Analyse(widget.db),
        kraftVon: p.kraft,
        werteVon: p.werte,
        talentVon: p.talent,
        farbMuster: _farbMuster,
        farbWunsch: _farbWunsch,
        truppenInventar: p.truppen,
        zufall: zufall,
        schonGezeigt: schonGezeigt,
        titan: _modus == Modus.titan ? _titan : null,
        regel: _modus == Modus.krieg ? _regel : KriegsRegel.keine,
        regelFarbe: _modus == Modus.krieg && regelMitFarbe(_regel) ? _regelFarbe : null,
        tankFarbe: (_modus == Modus.krieg || _modus == Modus.verteidigung) && !_jeTankfarbe ? _tankFarbe : null,
        imKrieg: _modus == Modus.krieg && _kriegVert,
      );

  List<TeamVorschlag> _rechnen(TeamBuilder b, List<Held> pool) {
    if (_kriegAngriff) return b.krieg(pool, tankFarben: _jeTankfarbe ? _tankReihe : null);
    return b.baue(pool, _bauModus, titanFarbe: _modus == Modus.titan ? _titan.farbe : null);
  }

  /// Gegner-Tankfarbe des Kriegsteams Nr. [i] (für Titel und Prüf-Teams)
  String? _tankFuerTeam(int i) => _jeTankfarbe ? (i < _tankReihe.length ? _tankReihe[i] : null) : _tankFarbe;

  /// Kandidaten im Kampfsimulator gegen Prüf-Teams testen
  bool _mitSim = true;
  String? _simStatus;
  double _simAnteil = 0;
  List<PruefErgebnis?> _simErg = const [];

  /// Prüf-Teams je angezeigtem Team (im Krieg je Tankfarbe verschieden)
  List<List<PruefTeam>> _pruefTeams = const [];

  /// Welche Sterne der Builder benutzen darf
  final Set<int> _sterne = {3, 4, 5};

  /// Farbwahl: Muster (z. B. [2, 2, 1]) und feste Farbe je Gruppe (null = beliebig)
  List<int>? _farbMuster;
  List<String?> _farbWunsch = const [];

  static const _muster = <List<int>>[
    [5],
    [4, 1],
    [3, 2],
    [3, 1, 1],
    [2, 2, 1],
    [1, 1, 1, 1, 1],
  ];

  /// Bisher gezeigte Teams – „Neu würfeln“ sucht andere Kombinationen
  final List<Set<String>> _gezeigt = [];
  int _wurf = 0;

  List<Held> _gefiltert(List<Held> pool) => pool.where((h) => _sterne.contains(h.sterne <= 3 ? 3 : h.sterne)).toList();

  void _zuruecksetzen() {
    _ergebnis = null;
    _gezeigt.clear();
    _wurf = 0;
  }

  Future<void> _bauen({bool wuerfeln = false}) async {
    final p = eigenerPool(context, widget.db);
    final pool = _gefiltert(p.pool);
    if (pool.length < 5) return;
    if (!wuerfeln) _gezeigt.clear();
    setState(() {
      _laeuft = true;
      _ergebnis = null;
      _simStatus = null;
      _simErg = const [];
    });
    await Future<void>.delayed(const Duration(milliseconds: 50)); // Ladeanzeige zeigen
    final b = _builder(p, zufall: wuerfeln ? math.Random() : null, schonGezeigt: wuerfeln ? List.of(_gezeigt) : const []);
    var erg = _rechnen(b, pool);
    // Alles schon gesehen? Dann wieder von vorn mischen.
    if (erg.isEmpty && wuerfeln) {
      _gezeigt.clear();
      erg = _rechnen(_builder(p, zufall: math.Random()), pool);
    }
    var simErg = <PruefErgebnis?>[];
    if (_mitSim && _modus != Modus.titan && mounted) {
      try {
        final r = await _simAuswahl(b, pool, erg, wuerfeln);
        erg = r.$1;
        simErg = r.$2;
      } catch (e) {
        simErg = [];
        _simStatus = tx('Simulator-Prüfung nicht möglich: ${e.toString().split('\n').first}', 'Simulator check failed: ${e.toString().split('\n').first}');
      }
    }
    if (!mounted) return;
    setState(() {
      _ergebnis = erg;
      _simErg = simErg;
      if (simErg.isNotEmpty) _simStatus = null;
      _laeuft = false;
      _wurf = wuerfeln ? _wurf + 1 : 0;
      for (final v in erg) {
        _gezeigt.add(v.helden.map((h) => h.basisId).toSet());
      }
      while (_gezeigt.length > 15) {
        _gezeigt.removeAt(0);
      }
    });
  }

  /// Mehr Kandidaten bauen, alle im Simulator gegen Prüf-Teams kämpfen lassen, die besten nehmen
  Future<(List<TeamVorschlag>, List<PruefErgebnis?>)> _simAuswahl(
      TeamBuilder b, List<Held> pool, List<TeamVorschlag> regelErg, bool wuerfeln) async {
    final db = widget.db;
    final sammlung = SammlungScope.lesen(context);
    final verteidigt = _bauModus == Modus.verteidigung;
    final regel = _modus == Modus.krieg ? _regel : KriegsRegel.keine;
    final regelFarbe = _modus == Modus.krieg && regelMitFarbe(_regel) ? _regelFarbe : null;
    void status(String text, double anteil) {
      if (mounted) {
        setState(() {
          _simStatus = text;
          _simAnteil = anteil;
        });
      }
    }

    status(tx('Stelle starke Prüf-Teams zusammen …', 'Putting together strong test teams …'), 0);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final pruef = pruefTeams(db, verteidigt ? Modus.angriff : Modus.verteidigung, anzahl: 6,
        tankFarbe: verteidigt ? null : (_kriegAngriff ? _tankFuerTeam(0) : null));
    _pruefTeams = [pruef];
    if (pruef.isEmpty) return (regelErg, <PruefErgebnis?>[]);
    // Maßstab: deine 10 stärksten Helden
    final besten = ([...pool]..sort((x, y) => b.kraft(y).compareTo(b.kraft(x)))).take(10).toList();
    final mass = eigenerMassstab(eigeneEinheiten(db, sammlung, besten, modus: _modus));
    Modus simMod(List<Held> t) => verteidigt ? Modus.verteidigung : Modus.angriff;

    Future<List<PruefErgebnis>> pruefe(List<List<Held>> teams, String was, double von, double bis, {List<PruefTeam>? gegen}) =>
        kandidatenPruefen(
          db,
          [for (final t in teams) eigeneEinheiten(db, sammlung, t, modus: simMod(t))],
          gegen ?? pruef,
          verteidigt: verteidigt,
          zielStaerke: mass.staerke,
          talent: mass.talent,
          kaempfe: _modus == Modus.krieg ? 60 : 100,
          regel: regel,
          regelFarbe: regelFarbe,
          fortschritt: (f, n) => status('$was $f/$n', von + (bis - von) * f / n),
        );

    if (_kriegAngriff) {
      // Für jeden Kriegsplatz mehrere Kandidaten bauen und den stärksten nehmen
      final rest = [...pool];
      final out = <TeamVorschlag>[];
      final ergs = <PruefErgebnis?>[];
      final jePlatz = <List<PruefTeam>>[];
      for (var platz = 0; platz < 6; platz++) {
        final tank = _tankFuerTeam(platz);
        b.tankFarbe = tank;
        // Prüf-Verteidigungen mit genau dieser Tankfarbe (sonst die allgemeinen)
        final gegen = tank == null ? pruef : pruefTeams(db, Modus.verteidigung, anzahl: 6, tankFarbe: tank);
        jePlatz.add(gegen);
        final kand = b.baue(rest, Modus.krieg, anzahl: 4);
        if (kand.isEmpty || kand.first.helden.length < 5) break;
        final e = await pruefe([for (final k in kand) k.helden],
            tx('Kriegsteam ${platz + 1}: Kandidaten im Simulator', 'War team ${platz + 1}: candidates in the simulator'),
            platz / 6, (platz + 1) / 6,
            gegen: gegen);
        var beste = 0;
        for (var i = 1; i < kand.length; i++) {
          if (e[i].gesamt > e[beste].gesamt + 0.01) beste = i;
        }
        out.add(kand[beste]);
        ergs.add(e[beste]);
        final benutzt = kand[beste].helden.map((h) => h.basisId).toSet();
        rest.removeWhere((h) => benutzt.contains(h.basisId));
      }
      _pruefTeams = jePlatz;
      return (out, ergs);
    }

    // Angriff / Verteidigung: bis zu 10 Teams, bei Verteidigung zusätzlich andere Aufstellungen
    final kand = <TeamVorschlag>[...b.baue(pool, _bauModus, anzahl: 10)];
    if (kand.isEmpty) return (regelErg, <PruefErgebnis?>[]);
    if (verteidigt) {
      for (final v in kand.take(3).toList()) {
        for (final a in b.aufstellungenTop(v.helden, 3).skip(1)) {
          if (kand.any((k) => _gleicheReihe(k.helden, a))) continue;
          kand.add(b.erklaere(a, _bauModus, feste: a));
        }
      }
    }
    final e = await pruefe([for (final k in kand) k.helden],
        tx('Teste Kandidaten im Kampfsimulator', 'Testing candidates in the battle simulator'), 0, 1);
    final idx = List<int>.generate(kand.length, (i) => i)
      ..sort((x, y) {
        final d = e[y].gesamt - e[x].gesamt;
        if (d.abs() > 0.015) return d > 0 ? 1 : -1;
        return x.compareTo(y); // fast gleich: Regel-Rangfolge entscheidet
      });
    // Gleiche Helden nur einmal zeigen (beste Aufstellung)
    final gezeigt = <String>{};
    final out = <TeamVorschlag>[];
    final ergs = <PruefErgebnis?>[];
    for (final i in idx) {
      final key = (kand[i].helden.map((h) => h.basisId).toList()..sort()).join('|');
      if (!gezeigt.add(key)) continue;
      out.add(kand[i]);
      ergs.add(e[i]);
      if (out.length >= 3) break;
    }
    return (out, ergs);
  }

  static bool _gleicheReihe(List<Held> a, List<Held> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  String _simText(PruefErgebnis e, int index) {
    if (_pruefTeams.isEmpty || e.jeTeam.isEmpty) return '';
    final pruef = index < _pruefTeams.length ? _pruefTeams[index] : _pruefTeams.first;
    var schwer = 0;
    for (var i = 1; i < e.jeTeam.length; i++) {
      if (e.jeTeam[i] < e.jeTeam[schwer]) schwer = i;
    }
    final verteidigt = _bauModus == Modus.verteidigung;
    final schwerTeam = schwer < pruef.length ? pruef[schwer].namen : '';
    return verteidigt
        ? tx('Hält ${e.prozent} % der Angriffe von ${e.jeTeam.length} starken Prüf-Teams. Am gefährlichsten: $schwerTeam (${(e.jeTeam[schwer] * 100).round()} % gehalten).',
            'Holds ${e.prozent} % of attacks by ${e.jeTeam.length} strong test teams. Most dangerous: $schwerTeam (${(e.jeTeam[schwer] * 100).round()} % held).')
        : tx('Gewinnt ${e.prozent} % gegen ${e.jeTeam.length} starke Prüf-Teams. Am schwersten: $schwerTeam (${(e.jeTeam[schwer] * 100).round()} %).',
            'Wins ${e.prozent} % against ${e.jeTeam.length} strong test teams. Hardest: $schwerTeam (${(e.jeTeam[schwer] * 100).round()} %).');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final gesamt = SammlungScope.of(context).anzahlVerschiedene;
    final anzahl = _gefiltert(eigenerPool(context, widget.db).pool).map((h) => h.basisId).toSet().length;
    final erg = _ergebnis;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Team-Builder', 'Team builder'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              tx('Die App sucht aus deinen $anzahl passenden Helden (von $gesamt) Teams, die zusammen funktionieren und sich gegenseitig unterstützen.',
                  'The app builds teams from your $anzahl matching heroes (of $gesamt) that work together and support each other.'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              for (final m in [Modus.verteidigung, Modus.angriff, Modus.krieg, Modus.titan])
                ChoiceChip(
                  label: Text(modusName(m)),
                  selected: _modus == m,
                  onSelected: (_) => setState(() {
                    _modus = m;
                    _zuruecksetzen();
                  }),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tx('Erlaubte Helden', 'Allowed heroes'), style: t.textTheme.titleSmall),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final st in const [5, 4, 3])
                  FilterChip(
                    label: Text(st == 3 ? '1–3★' : '$st★'),
                    selected: _sterne.contains(st),
                    onSelected: (an) => setState(() {
                      if (an) {
                        _sterne.add(st);
                      } else if (_sterne.length > 1) {
                        _sterne.remove(st);
                      }
                      _zuruecksetzen();
                    }),
                  ),
              ]),
            ]),
          ),
          if (_modus == Modus.krieg) _kriegBereich(t),
          if (_modus == Modus.verteidigung) _tankBereich(t, eigener: true),
          _farbBereich(t),
          if (_modus == Modus.titan) _titanBereich(t),
          if (_modus != Modus.titan)
            SwitchListTile(
              value: _mitSim,
              onChanged: (v) => setState(() => _mitSim = v),
              title: Text(tx('Im Kampfsimulator prüfen', 'Check in the battle simulator')),
              subtitle: Text(tx(
                  'Jedes Kandidaten-Team kämpft hunderte Male gegen starke Prüf-Teams – die besten gewinnen. Dauert ein paar Sekunden.',
                  'Every candidate fights hundreds of times against strong test teams – the best win. Takes a few seconds.')),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: anzahl < 5 || _laeuft ? null : () => _bauen(),
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(tx('Teams bauen', 'Build teams')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: anzahl < 5 || _laeuft ? null : () => _bauen(wuerfeln: true),
                  icon: const Icon(Icons.casino),
                  label: Text(tx('Neu würfeln', 'Reroll')),
                ),
              ),
            ]),
          ),
          if (_wurf > 0 && !_laeuft)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                tx('Wurf $_wurf – neue Kombinationen, die sich von den bisherigen unterscheiden.',
                    'Roll $_wurf – new combinations that differ from the previous ones.'),
                style: t.textTheme.bodySmall,
              ),
            ),
          if (anzahl < 5)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                gesamt < 5
                    ? tx('Trag zuerst mindestens 5 Helden unter „Meine“ ein.', 'First add at least 5 heroes under "Mine".')
                    : tx('Mit dieser Sterne-Auswahl hast du weniger als 5 Helden – wähl mehr Sterne aus.',
                        'Fewer than 5 heroes with this star filter – select more stars.'),
                style: TextStyle(color: t.colorScheme.error),
              ),
            ),
          if (_laeuft && _simStatus == null) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
          if (_laeuft && _simStatus != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_simStatus!),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: _simAnteil <= 0 ? null : _simAnteil),
              ]),
            ),
          if (!_laeuft && _simStatus != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(_simStatus!, style: TextStyle(color: t.colorScheme.error)),
            ),
          if (erg != null && erg.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_farbMuster == null
                  ? tx('Keine Teams gefunden.', 'No teams found.')
                  : tx('Keine Teams mit dieser Farbwahl gefunden – dir fehlen genug Helden in diesen Farben. Andere Farben oder „beliebig“ probieren.',
                      'No teams with this color choice – not enough heroes in these colors. Try other colors or "any".')),
            ),
          if (erg != null)
            for (var i = 0; i < erg.length; i++)
              TeamKarte(
                db: widget.db,
                v: erg[i],
                titel: _kriegAngriff
                    ? tx('Kriegsteam ${i + 1}', 'War team ${i + 1}') +
                        (_tankFuerTeam(i) == null ? '' : tx(' · gegen ${elementName(_tankFuerTeam(i)!)}-Tank', ' · vs ${elementName(_tankFuerTeam(i)!)} tank'))
                    : (_modus == Modus.krieg
                        ? (i == 0 ? tx('Kriegs-Verteidigung', 'War defense') : tx('Kriegs-Verteidigung – Alternative $i', 'War defense – alternative $i'))
                        : (i == 0 ? tx('Bestes Team', 'Best team') : tx('Alternative $i', 'Alternative $i'))),
                positionen: _bauModus == Modus.verteidigung,
                modus: _bauModus,
                simChance: i < _simErg.length ? _simErg[i]?.prozent : null,
                simInfo: i < _simErg.length && _simErg[i] != null ? _simText(_simErg[i]!, i) : null,
              ),
          if (erg != null && erg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tx('Bewertet werden Aufgaben im Team (Tank, Heilung, Reinigen, Bannen …), wie sich die Helden gegenseitig '
                        'unterstützen (Verstärker + Schadensmacher, Mana-Helfer + langsame Helden, Farb-Stapel), '
                        'ausgewogene Rollen, Stärke, Mana-Tempo und beim Titan der Farbvorteil. '
                        'Mit „Im Kampfsimulator prüfen“ baut die App bis zu 13 Kandidaten und lässt jeden hunderte Male gegen 6 starke, '
                        'unterschiedliche Prüf-Teams aus aktuellen Helden kämpfen (auf die Stärke deiner Helden angepasst, alle mit denselben '
                        'Zufallszahlen) – angezeigt werden die Teams, die dort am besten abschneiden. Bei Verteidigung werden auch andere '
                        'Aufstellungen getestet. Gefällt dir ein Team nicht: „Neu würfeln“.',
                    'Rated: team tasks (tank, healing, cleanse, dispel …), how heroes support each other '
                        '(boosters + damage dealers, mana helpers + slow heroes, color stacks), balanced roles, '
                        'power, mana speed and, for titans, the color advantage. With "Check in the battle simulator" up to 13 candidates '
                        'fight hundreds of times against 6 strong test teams; the best performers are shown. Don\'t like a team? "Reroll".'),
                style: t.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  /// Allianzkrieg: Kriegsregel, Angriff/Verteidigung, Tankfarbe
  Widget _kriegBereich(ThemeData t) {
    final emp = regelEmpfehlung(_regel);
    void neu(VoidCallback f) => setState(() {
          f();
          _zuruecksetzen();
        });
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('⚔️ Kriegsregel', '⚔️ War rule'), style: t.textTheme.titleMedium),
          const SizedBox(height: 4),
          DropdownButton<KriegsRegel>(
            isExpanded: true,
            value: _regel,
            items: [
              for (final r in KriegsRegel.values)
                DropdownMenuItem(
                  value: r,
                  child: Text(Sprache.en || r == KriegsRegel.keine ? regelName(r) : '${regelName(r)} (${regelNameEn(r)})'),
                ),
            ],
            onChanged: (r) => neu(() {
              _regel = r ?? KriegsRegel.keine;
              if (!regelMitFarbe(_regel)) _regelFarbe = null;
              _kriegEinstellungenSpeichern();
            }),
          ),
          if (regelMitFarbe(_regel)) ...[
            const SizedBox(height: 4),
            Text(tx('Welche Farbe wird verstärkt?', 'Which color is boosted?'), style: t.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final f in elementFarben.keys)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: elementFarben[f], radius: 7),
                  label: Text(elementName(f)),
                  selected: _regelFarbe == f,
                  onSelected: (_) => neu(() {
                    _regelFarbe = f;
                    _kriegEinstellungenSpeichern();
                  }),
                ),
            ]),
          ],
          if (_regel != KriegsRegel.keine) ...[
            const SizedBox(height: 6),
            Text(regelWirkung(_regel), style: t.textTheme.bodyMedium),
            if (emp.gut.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('✅ ${tx('Stark', 'Strong')}: ${emp.gut}', style: t.textTheme.bodySmall),
              ),
            if (emp.schlecht.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('❌ ${tx('Schwach', 'Weak')}: ${emp.schlecht}', style: t.textTheme.bodySmall),
              ),
          ],
          const Divider(height: 20),
          Wrap(spacing: 6, runSpacing: 4, children: [
            ChoiceChip(
              label: Text(tx('Angriff (6 Teams)', 'Attack (6 teams)')),
              selected: !_kriegVert,
              onSelected: (_) => neu(() => _kriegVert = false),
            ),
            ChoiceChip(
              label: Text(tx('Kriegs-Verteidigung', 'War defense')),
              selected: _kriegVert,
              onSelected: (_) => neu(() {
                _kriegVert = true;
                _jeTankfarbe = false;
              }),
            ),
          ]),
          const SizedBox(height: 8),
          _tankAuswahl(t, eigener: _kriegVert),
        ]),
      ),
    );
  }

  /// Tankfarbe für die normale Verteidigung
  Widget _tankBereich(ThemeData t, {required bool eigener}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: _tankAuswahl(t, eigener: eigener),
      );

  Widget _tankAuswahl(ThemeData t, {required bool eigener}) {
    void neu(VoidCallback f) => setState(() {
          f();
          _zuruecksetzen();
        });
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(eigener ? tx('🛡️ Eigene Tankfarbe (Mitte)', '🛡️ Your tank color (center)') : tx('🎯 Gegner-Tankfarbe', '🎯 Enemy tank color'),
          style: t.textTheme.titleSmall),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 4, children: [
        ChoiceChip(
          label: Text(tx('Egal', 'Any')),
          selected: _tankFarbe == null && !_jeTankfarbe,
          onSelected: (_) => neu(() {
            _tankFarbe = null;
            _jeTankfarbe = false;
          }),
        ),
        for (final f in elementFarben.keys)
          ChoiceChip(
            avatar: CircleAvatar(backgroundColor: elementFarben[f], radius: 7),
            label: Text(elementName(f)),
            selected: _tankFarbe == f && !_jeTankfarbe,
            onSelected: (_) => neu(() {
              _tankFarbe = f;
              _jeTankfarbe = false;
            }),
          ),
        if (!eigener && _kriegAngriff)
          ChoiceChip(
            label: Text(tx('Je Team eine Farbe', 'One color per team')),
            selected: _jeTankfarbe,
            onSelected: (_) => neu(() {
              _jeTankfarbe = true;
              _tankFarbe = null;
            }),
          ),
      ]),
      const SizedBox(height: 4),
      Text(
        eigener
            ? tx('Der Tank in der Mitte bekommt diese Farbe – z. B. wenn ihr in der Allianz eine Tankfarbe absprecht.',
                'The center tank gets this color – e.g. if your alliance agreed on a tank color.')
            : (_jeTankfarbe
                ? tx('Team 1–5 gegen Feuer-, Eis-, Natur-, Heilig- und Finster-Tanks, Team 6 allgemein – so hast du für jeden Gegner das passende Team.',
                    'Teams 1–5 vs fire, ice, nature, holy and dark tanks, team 6 general – a fitting team for every enemy.')
                : tx('Die Teams bekommen Helden, die diesen Tank doppelt treffen (Feuer > Natur > Eis > Feuer, Heilig ⇄ Finster).',
                    'Teams get heroes that hit this tank double (fire > nature > ice > fire, holy ⇄ dark).')),
        style: t.textTheme.bodySmall,
      ),
    ]);
  }

  Widget _farbBereich(ThemeData t) {
    final muster = _farbMuster;
    String musterText(List<int> m) => m.length == 5 ? tx('Regenbogen', 'Rainbow') : (m.length == 1 ? tx('Mono (5)', 'Mono (5)') : m.join('-'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tx('Farbwahl', 'Colors'), style: t.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          ChoiceChip(
            label: Text(tx('Egal', 'Any')),
            selected: muster == null,
            onSelected: (_) => setState(() {
              _farbMuster = null;
              _farbWunsch = const [];
              _zuruecksetzen();
            }),
          ),
          for (final m in _muster)
            ChoiceChip(
              label: Text(musterText(m)),
              selected: muster != null && muster.join('-') == m.join('-'),
              onSelected: (_) => setState(() {
                _farbMuster = m;
                _farbWunsch = List<String?>.filled(m.length, null);
                _zuruecksetzen();
              }),
            ),
        ]),
        if (muster != null && muster.length < 5) ...[
          const SizedBox(height: 6),
          for (var i = 0; i < muster.length; i++)
            Row(children: [
              SizedBox(width: 36, child: Text('${muster[i]}×', style: t.textTheme.titleSmall)),
              Expanded(
                child: DropdownButton<String?>(
                  isExpanded: true,
                  value: _farbWunsch[i],
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text(tx('beliebige Farbe', 'any color'))),
                    for (final f in elementFarben.keys)
                      // Eine Farbe nur in einer Gruppe
                      if (_farbWunsch[i] == f || !_farbWunsch.contains(f))
                        DropdownMenuItem<String?>(
                          value: f,
                          child: Row(children: [
                            CircleAvatar(backgroundColor: elementFarben[f], radius: 7),
                            const SizedBox(width: 8),
                            Text(elementName(f)),
                          ]),
                        ),
                  ],
                  onChanged: (f) => setState(() {
                    _farbWunsch = [..._farbWunsch]..[i] = f;
                    _zuruecksetzen();
                  }),
                ),
              ),
            ]),
          Text(
            tx('Ohne feste Farbe sucht die App die besten Farben selbst aus.', 'Without a fixed color the app picks the best colors itself.'),
            style: t.textTheme.bodySmall,
          ),
        ],
      ]),
    );
  }

  Future<void> _titanScreenshot() async {
    final datei = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (datei == null) return;
    setState(() => _titanMeldung = tx('Lese Screenshot …', 'Reading screenshot …'));
    try {
      final shot = await screenshotLaden(await datei.readAsBytes(), pfad: datei.path);
      final texte = await textLesen(shot);
      final e = titanAusText(texte, bild: shot.bild);
      if (!mounted) return;
      setState(() {
        _titan = e.anwenden(_titan);
        _zuruecksetzen();
        _titanMeldung = [
          e.farbe == null ? tx('Farbe nicht erkannt', 'Color not detected') : '${tx('Farbe', 'Color')}: ${elementName(e.farbe!)}',
          e.sterne == null ? tx('Sterne nicht erkannt', 'Stars not detected') : '${e.sterne}★',
          if (e.selten) tx('selten', 'rare'),
          ...e.eigenschaften.map((k) => titanEigenschaften.firstWhere((x) => x.key == k).name),
        ].join(' · ') +
            tx(' – bitte prüfen.', ' – please check.');
      });
    } catch (err) {
      if (mounted) setState(() => _titanMeldung = tx('Screenshot konnte nicht gelesen werden: $err', 'Could not read screenshot: $err'));
    }
  }

  Widget _titanBereich(ThemeData t) {
    void neu(VoidCallback f) => setState(() {
          f();
          _zuruecksetzen();
        });
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tx('Welcher Titan?', 'Which titan?'), style: t.textTheme.titleMedium)),
            TextButton.icon(
              onPressed: _titanScreenshot,
              icon: const Icon(Icons.photo_camera, size: 18),
              label: Text(tx('Screenshot', 'Screenshot')),
            ),
          ]),
          if (_titanMeldung != null) Text(_titanMeldung!, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary)),
          const SizedBox(height: 6),
          Text(tx('Farbe des Titanen', 'Titan color'), style: t.textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final f in elementFarben.keys)
              ChoiceChip(
                avatar: CircleAvatar(backgroundColor: elementFarben[f], radius: 7),
                label: Text(elementName(f)),
                selected: _titan.farbe == f,
                onSelected: (_) => neu(() => _titan.farbe = f),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(width: 90, child: Text('${_titan.sterne}★ Titan')),
            Expanded(
              child: Slider(
                value: _titan.sterne.toDouble(),
                min: 1,
                max: 14,
                divisions: 13,
                label: '${_titan.sterne}★',
                onChanged: (v) => neu(() => _titan.sterne = v.round()),
              ),
            ),
          ]),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(tx('Seltener / mythischer Titan', 'Rare / mythic titan')),
            value: _titan.selten,
            onChanged: (v) => neu(() => _titan.selten = v),
          ),
          Text(tx('Besonderheiten (was du im Spiel siehst)', 'Special traits (what you see in the game)'),
              style: t.textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final e in titanEigenschaften)
              FilterChip(
                label: Text(e.name),
                tooltip: e.erklaerung,
                selected: _titan.hat(e.key),
                onSelected: (an) => neu(() {
                  if (an) {
                    _titan.eigenschaften.add(e.key);
                  } else {
                    _titan.eigenschaften.remove(e.key);
                  }
                }),
              ),
          ]),
          if (_titan.hat('bonus')) ...[
            const SizedBox(height: 8),
            Text(tx('Welche Farbe bekommt den Bonus?', 'Which color gets the bonus?'), style: t.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final f in elementFarben.keys)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: elementFarben[f], radius: 7),
                  label: Text(elementName(f)),
                  selected: _titan.bonusFarbe == f,
                  onSelected: (_) => neu(() => _titan.bonusFarbe = f),
                ),
            ]),
          ],
          for (final e in titanEigenschaften.where((e) => _titan.hat(e.key)))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• ${e.name}: ${e.erklaerung}', style: t.textTheme.bodySmall),
            ),
        ]),
      ),
    );
  }
}
