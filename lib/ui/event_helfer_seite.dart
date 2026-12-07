// E&P Team-Analyzer – Event-Helfer: beste Teams unter den Regeln eines Events
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Events und Turniere haben eigene Regeln (nur bis 3★, nur eine Farbe,
// Regenbogen, keine Heilung, Gegner meist in einer Farbe …). Hier stellst du
// die Regeln ein – die App baut aus deinen Helden die passenden Teams.

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../daten/analyse.dart';
import '../daten/datenbank.dart';
import '../daten/news.dart';
import '../daten/sprache.dart';
import '../daten/team_builder.dart';
import 'kalender_seite.dart' show dauerText, eventIcon;
import 'team_builder_seite.dart' show eigenerPool;
import 'team_karte.dart';
import 'widgets.dart';

enum _Aufbau { frei, mono, regenbogen }

class EventHelferSeite extends StatefulWidget {
  final Datenbank db;
  const EventHelferSeite({super.key, required this.db});

  @override
  State<EventHelferSeite> createState() => _EventHelferSeiteState();
}

class _EventHelferSeiteState extends State<EventHelferSeite> {
  static const _alleFarben = ['rot', 'blau', 'gruen', 'gelb', 'lila'];
  static const _heilung = ['heal', 'heal_ot', 'health_boost', 'lifesteal'];

  late final Future<NewsStand> _news = NewsDienst.laden();
  EventTermin? _event;

  final Set<int> _sterne = {1, 2, 3, 4, 5};
  final Set<String> _farben = {..._alleFarben};
  _Aufbau _aufbau = _Aufbau.frei;
  bool _keineHeilung = false;
  String? _gegnerFarbe;
  bool _verteidigung = false;

  bool _laeuft = false;
  List<TeamVorschlag>? _ergebnis;

  void _vorlage(Set<int> sterne, {_Aufbau aufbau = _Aufbau.frei}) => setState(() {
        _sterne
          ..clear()
          ..addAll(sterne);
        _aufbau = aufbau;
        _ergebnis = null;
      });

  List<Held> _pool() {
    final p = eigenerPool(context, widget.db);
    return p.pool.where((h) {
      if (!_sterne.contains(h.sterne)) return false;
      if (!_farben.contains(h.element)) return false;
      if (_keineHeilung && h.effekte.any(_heilung.contains)) return false;
      return true;
    }).toList();
  }

  Future<void> _bauen() async {
    final pool = _pool();
    if (pool.map((h) => h.basisId).toSet().length < 5) {
      setState(() => _ergebnis = const []);
      return;
    }
    setState(() {
      _laeuft = true;
      _ergebnis = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    final p = eigenerPool(context, widget.db);
    final muster = switch (_aufbau) {
      _Aufbau.frei => null,
      _Aufbau.mono => [5],
      _Aufbau.regenbogen => [1, 1, 1, 1, 1],
    };
    final b = TeamBuilder(Analyse(widget.db),
        kraftVon: p.kraft,
        werteVon: p.werte, talentVon: p.talent,
        truppenInventar: p.truppen,
        farbMuster: muster,
        gegnerFarbe: _gegnerFarbe);
    final erg = b.baue(pool, _verteidigung ? Modus.verteidigung : Modus.angriff, anzahl: 3);
    if (!mounted) return;
    setState(() {
      _ergebnis = erg;
      _laeuft = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final erg = _ergebnis;
    final anzahl = _pool().map((h) => h.basisId).toSet().length;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Event-Helfer', 'Event helper'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        _events(t),
        Abschnitt(tx('Regeln des Events', 'Event rules'), icon: Icons.rule, kinder: [
          Text(tx('Die Regeln stehen im Spiel auf dem Event-Bildschirm (ⓘ). Stell sie hier ein:',
              'The rules are shown in-game on the event screen (ⓘ). Set them here:'),
              style: t.textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            ActionChip(label: Text(tx('Bis 3★', 'Up to 3★')), onPressed: () => _vorlage({1, 2, 3})),
            ActionChip(label: Text(tx('Bis 4★', 'Up to 4★')), onPressed: () => _vorlage({1, 2, 3, 4})),
            ActionChip(label: Text(tx('Nur 4★', 'Only 4★')), onPressed: () => _vorlage({4})),
            ActionChip(label: Text(tx('Alle Helden', 'All heroes')), onPressed: () => _vorlage({1, 2, 3, 4, 5})),
            ActionChip(label: Text(tx('Turnier: Regenbogen', 'Tournament: rainbow')), onPressed: () => _vorlage({..._sterne}, aufbau: _Aufbau.regenbogen)),
          ]),
          const SizedBox(height: 12),
          Text(tx('Sterne', 'Stars'), style: t.textTheme.labelLarge),
          Wrap(spacing: 6, children: [
            for (var st = 1; st <= 5; st++)
              FilterChip(
                label: Text('$st★'),
                selected: _sterne.contains(st),
                onSelected: (v) => setState(() {
                  if (v) {
                    _sterne.add(st);
                  } else if (_sterne.length > 1) {
                    _sterne.remove(st);
                  }
                  _ergebnis = null;
                }),
              ),
          ]),
          const SizedBox(height: 8),
          Text(tx('Erlaubte Farben', 'Allowed colors'), style: t.textTheme.labelLarge),
          Wrap(spacing: 6, children: [
            for (final f in _alleFarben)
              FilterChip(
                avatar: CircleAvatar(backgroundColor: elementFarbe(f), radius: 7),
                label: Text(elementName(f)),
                selected: _farben.contains(f),
                onSelected: (v) => setState(() {
                  if (v) {
                    _farben.add(f);
                  } else if (_farben.length > 1) {
                    _farben.remove(f);
                  }
                  _ergebnis = null;
                }),
              ),
          ]),
          const SizedBox(height: 8),
          Text(tx('Team-Aufbau', 'Team setup'), style: t.textTheme.labelLarge),
          const SizedBox(height: 4),
          SegmentedButton<_Aufbau>(
            segments: [
              ButtonSegment(value: _Aufbau.frei, label: Text(tx('Frei', 'Free'))),
              ButtonSegment(value: _Aufbau.mono, label: Text(tx('Eine Farbe', 'One color'))),
              ButtonSegment(value: _Aufbau.regenbogen, label: Text(tx('Regenbogen', 'Rainbow'))),
            ],
            selected: {_aufbau},
            onSelectionChanged: (v) => setState(() {
              _aufbau = v.first;
              _ergebnis = null;
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tx('Keine Heilung erlaubt', 'No healing allowed')),
            value: _keineHeilung,
            onChanged: (v) => setState(() {
              _keineHeilung = v;
              _ergebnis = null;
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tx('Verteidigungs-Team (Turnier)', 'Defense team (tournament)')),
            subtitle: Text(tx('Aus: Angriffs-Team für die Event-Stufen', 'Off: attack team for the event stages')),
            value: _verteidigung,
            onChanged: (v) => setState(() {
              _verteidigung = v;
              _ergebnis = null;
            }),
          ),
          Text(tx('Gegner sind meist …', 'Enemies are mostly …'), style: t.textTheme.labelLarge),
          Wrap(spacing: 6, children: [
            ChoiceChip(
              label: Text(tx('gemischt', 'mixed')),
              selected: _gegnerFarbe == null,
              onSelected: (_) => setState(() {
                _gegnerFarbe = null;
                _ergebnis = null;
              }),
            ),
            for (final f in _alleFarben)
              ChoiceChip(
                avatar: CircleAvatar(backgroundColor: elementFarbe(f), radius: 7),
                label: Text(elementName(f)),
                selected: _gegnerFarbe == f,
                onSelected: (_) => setState(() {
                  _gegnerFarbe = f;
                  _ergebnis = null;
                }),
              ),
          ]),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(tx('$anzahl deiner Helden passen zu diesen Regeln.', '$anzahl of your heroes fit these rules.'),
              style: t.textTheme.bodySmall),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _laeuft ? null : _bauen,
            icon: const Icon(Icons.auto_awesome),
            label: Text(_event == null ? tx('Teams für das Event bauen', 'Build teams for the event') : tx('Teams für ${_event!.nameL}', 'Teams for ${_event!.nameL}')),
          ),
        ),
        if (_laeuft) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
        if (erg != null && erg.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(tx('Zu wenige deiner Helden passen zu den Regeln (mindestens 5 nötig). Trag mehr Helden unter „Meine“ ein oder lockere die Regeln.',
                'Too few of your heroes fit the rules (at least 5 needed). Add more heroes under "Mine" or loosen the rules.')),
          ),
        if (erg != null)
          for (var i = 0; i < erg.length; i++)
            TeamKarte(
              db: widget.db,
              v: erg[i],
              positionen: _verteidigung,
              modus: _verteidigung ? Modus.verteidigung : Modus.angriff,
              titel: i == 0 ? tx('Bestes Team', 'Best team') : tx('Alternative $i', 'Alternative $i'),
            ),
      ]),
    );
  }

  /// Laufende und bald startende Events aus dem offiziellen Kalender
  Widget _events(ThemeData t) => FutureBuilder<NewsStand>(
        future: _news,
        builder: (context, snap) {
          final jetzt = DateTime.now().toUtc();
          final alle = snap.data?.termine ?? const <EventTermin>[];
          final relevant = alle
              .where((e) => e.ende.isAfter(jetzt) && e.start.isBefore(jetzt.add(const Duration(days: 4))))
              .where((e) => eventArt(e.name).name != tx('Beschwörung', 'Summon'))
              .toList()
            ..sort((a, b) => a.start.compareTo(b.start));
          return Abschnitt(tx('Events jetzt & bald', 'Events now & soon'), icon: Icons.event, kinder: [
            if (snap.connectionState != ConnectionState.done) const LinearProgressIndicator(),
            if (snap.connectionState == ConnectionState.done && relevant.isEmpty)
              Text(tx('Gerade keine Events im Kalender – du kannst die Regeln trotzdem einstellen.',
                  'No events in the calendar right now – you can still set the rules.')),
            for (final e in relevant)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                selected: identical(e, _event),
                leading: Icon(eventIcon(e.name)),
                title: Text('${e.symbol} ${e.nameL}'),
                subtitle: Text(e.laeuft(jetzt)
                    ? tx('läuft noch ${dauerText(e.ende.difference(jetzt))} · ${eventArt(e.name).name}',
                        'ends in ${dauerText(e.ende.difference(jetzt))} · ${eventArt(e.name).name}')
                    : tx('startet in ${dauerText(e.start.difference(jetzt))}', 'starts in ${dauerText(e.start.difference(jetzt))}')),
                trailing: e.artikel.isEmpty
                    ? null
                    : IconButton(
                        tooltip: tx('Offizieller Artikel', 'Official article'),
                        icon: const Icon(Icons.open_in_new, size: 20),
                        onPressed: () => launchUrl(Uri.parse(e.artikel), mode: LaunchMode.externalApplication),
                      ),
                onTap: () => setState(() {
                  _event = identical(_event, e) ? null : e;
                  _ergebnis = null;
                }),
              ),
          ]);
        },
      );
}
