// E&P Team-Analyzer – Team-Builder: beste Teams aus der eigenen Sammlung
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../daten/analyse.dart';
import '../daten/datenbank.dart';
import '../daten/sprache.dart';
import '../daten/team_builder.dart';
import '../daten/titan.dart';
import '../daten/truppen_besitz.dart';
import '../daten/werte.dart';
import '../erkennung/screenshot.dart';
import '../erkennung/titan_text.dart';
import 'sammlung_scope.dart';
import 'team_karte.dart';
import 'widgets.dart';

/// Eigene Helden + ihre Stärke (Spiel-Stärke, sonst berechnet)
({List<Held> pool, Map<String, int> kraft, Map<String, Stand> werte, List<EigeneTruppe> truppen}) eigenerPool(
    BuildContext context, Datenbank db) {
  final sammlung = SammlungScope.lesen(context);
  final pool = <Held>[];
  final kraft = <String, int>{};
  final werte = <String, Stand>{};
  for (final e in sammlung.mitHelden(db)) {
    if (e.key.kommend) continue;
    pool.add(e.key);
    final k = sammlung.staerke(db, e.key, e.value);
    kraft[e.key.id] = k;
    // Leben/Verteidigung/Angriff aus Level, Limit Break und Kostümen;
    // weicht die Spiel-Stärke ab (Embleme), anteilig hochrechnen
    var st = sammlung.werte(db, e.key, e.value);
    if (st.kraft > 0 && (k - st.kraft).abs() > 5) {
      final f = k / st.kraft;
      st = Stand((st.angriff * f).round(), (st.verteidigung * f).round(), (st.leben * f).round(), k);
    }
    werte[e.key.id] = st;
  }
  return (pool: pool, kraft: kraft, werte: werte, truppen: sammlung.truppen);
}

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
    });
    await Future<void>.delayed(const Duration(milliseconds: 50)); // Ladeanzeige zeigen
    final b = TeamBuilder(
      Analyse(widget.db),
      kraftVon: p.kraft,
      werteVon: p.werte,
      farbMuster: _farbMuster,
      farbWunsch: _farbWunsch,
      truppenInventar: p.truppen,
      zufall: wuerfeln ? math.Random() : null,
      schonGezeigt: wuerfeln ? List.of(_gezeigt) : const [],
      titan: _modus == Modus.titan ? _titan : null,
    );
    var erg = _modus == Modus.krieg
        ? b.krieg(pool)
        : b.baue(pool, _modus, titanFarbe: _modus == Modus.titan ? _titan.farbe : null);
    // Alles schon gesehen? Dann wieder von vorn mischen.
    if (erg.isEmpty && wuerfeln) {
      _gezeigt.clear();
      final b2 = TeamBuilder(Analyse(widget.db),
          kraftVon: p.kraft, werteVon: p.werte,
      farbMuster: _farbMuster,
      farbWunsch: _farbWunsch, truppenInventar: p.truppen, zufall: math.Random(), titan: _modus == Modus.titan ? _titan : null);
      erg = _modus == Modus.krieg ? b2.krieg(pool) : b2.baue(pool, _modus, titanFarbe: _modus == Modus.titan ? _titan.farbe : null);
    }
    if (!mounted) return;
    setState(() {
      _ergebnis = erg;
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
          _farbBereich(t),
          if (_modus == Modus.titan) _titanBereich(t),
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
          if (_laeuft) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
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
                titel: _modus == Modus.krieg
                    ? tx('Kriegsteam ${i + 1}', 'War team ${i + 1}')
                    : (i == 0 ? tx('Bestes Team', 'Best team') : tx('Alternative $i', 'Alternative $i')),
                positionen: _modus == Modus.verteidigung,
              ),
          if (erg != null && erg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tx('Bewertet werden Aufgaben im Team (Tank, Heilung, Reinigen, Bannen …), wie sich die Helden gegenseitig '
                        'unterstützen (Verstärker + Schadensmacher, Mana-Helfer + langsame Helden, Farb-Stapel), '
                        'ausgewogene Rollen, Stärke, Mana-Tempo und beim Titan der Farbvorteil. '
                        'Gefällt dir ein Team nicht: „Neu würfeln“.',
                    'Rated: team tasks (tank, healing, cleanse, dispel …), how heroes support each other '
                        '(boosters + damage dealers, mana helpers + slow heroes, color stacks), balanced roles, '
                        'power, mana speed and, for titans, the color advantage. Don\'t like a team? "Reroll".'),
                style: t.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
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
