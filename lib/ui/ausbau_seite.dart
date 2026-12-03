// E&P Team-Analyzer – Ausbau-Planer und Emblem-Empfehlung
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';

import '../daten/ausbau.dart';
import '../daten/datenbank.dart';
import '../daten/sprache.dart';
import '../daten/talente.dart';
import 'held_analyse_seite.dart';
import 'held_detail.dart';
import 'meine_teams_seite.dart';
import 'sammlung_scope.dart';
import 'widgets.dart';

/// Rechnet neu, sobald sich Sammlung oder Teams ändern
mixin _NeuRechnen<T extends StatefulWidget, E> on State<T> {
  String _stand = '';
  E? ergebnis;

  E rechnen();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final neu = SammlungScope.of(context).exportieren();
    if (neu == _stand) return;
    _stand = neu;
    ergebnis = null;
    // nach dem ersten Bild rechnen, damit die Ladeanzeige erscheint
    Future<void>.delayed(const Duration(milliseconds: 60), () {
      if (!mounted || _stand != neu) return;
      final e = rechnen();
      if (mounted && _stand == neu) setState(() => ergebnis = e);
    });
  }
}

Widget _teamsHinweis(BuildContext context, Datenbank db) {
  final n = SammlungScope.of(context).teams.length;
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    child: Row(children: [
      Expanded(
        child: Text(
          n == 0
              ? tx('Tipp: Speichere deine Teams – dann rechnet die Empfehlung mit genau diesen Teams (auch mit geplanten Helden).',
                  'Tip: save your teams – the advice then uses exactly those teams (planned heroes too).')
              : tx('Berücksichtigt deine $n gespeicherten Teams und die besten Teams aus deiner Sammlung.',
                  'Uses your $n saved teams and the best teams from your collection.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      TextButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MeineTeamsSeite(db: db))),
        child: Text(tx('Meine Teams', 'My teams')),
      ),
    ]),
  );
}

class AusbauSeite extends StatefulWidget {
  final Datenbank db;
  const AusbauSeite({super.key, required this.db});

  @override
  State<AusbauSeite> createState() => _AusbauSeiteState();
}

class _AusbauSeiteState extends State<AusbauSeite> with _NeuRechnen<AusbauSeite, AusbauPlan> {
  bool _alle = false;

  @override
  AusbauPlan rechnen() => AusbauPlaner(widget.db, SammlungScope.lesen(context)).berechnen();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final plan = ergebnis;
    final lohnt = plan?.vorschlaege.where((v) => v.punkte >= 0.5).toList() ?? const [];
    final rest = plan?.vorschlaege.where((v) => v.punkte < 0.5).toList() ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(tx('Ausbau-Planer', 'Upgrade planner'))),
      body: plan == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(tx('Wen solltest du als Nächstes leveln? Oben stehen die Helden, die deine Teams am meisten verbessern.',
                    'Who should you level next? On top: the heroes that improve your teams the most.')),
              ),
              _teamsHinweis(context, widget.db),
              if (plan.fehlend.isNotEmpty)
                Abschnitt(tx('Geplant, aber noch nicht in deiner Sammlung', 'Planned, but not in your collection yet'),
                    icon: Icons.flag, kinder: [
                  for (final f in plan.fehlend)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: HeldBild(f.held, groesse: 40),
                      title: Text(f.held.nameL),
                      subtitle: Text(tx('in: ${f.teams.map((x) => x.name).join(', ')}', 'in: ${f.teams.map((x) => x.name).join(', ')}')),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HeldDetail(db: widget.db, held: f.held))),
                    ),
                ]),
              if (plan.vorschlaege.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    SammlungScope.of(context).anzahlVerschiedene == 0
                        ? tx('Trag zuerst deine Helden unter „Meine“ ein – am besten mit Level (Screenshot).',
                            'First add your heroes under "Mine" – ideally with level (screenshot).')
                        : tx('Alle deine Helden sind schon voll ausgebaut. Stark! Trag Level ein, falls das nicht stimmt.',
                            'All your heroes are fully upgraded. Nice! Enter levels if that isn\'t right.'),
                    textAlign: TextAlign.center,
                  ),
                ),
              for (var i = 0; i < lohnt.length; i++) _karte(t, i + 1, lohnt[i]),
              if (rest.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        tx('${rest.length} weitere Helden würden deine Teams gerade kaum verbessern.',
                            '${rest.length} more heroes would barely improve your teams right now.'),
                        style: t.textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _alle = !_alle),
                      child: Text(_alle ? tx('Ausblenden', 'Hide') : tx('Zeigen', 'Show')),
                    ),
                  ]),
                ),
              if (_alle)
                for (final v in rest) _karte(t, null, v),
            ]),
    );
  }

  Widget _karte(ThemeData t, int? platz, AusbauVorschlag v) {
    final h = v.held;
    String plus(int a, int b) => b > a ? '$a → $b' : '$a';
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HeldDetail(db: widget.db, held: h))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Column(children: [
              if (platz != null) Text('#$platz', style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary)),
              HeldBild(h, groesse: 52),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(h.nameL, style: t.textTheme.titleMedium)),
                  if (v.punkte >= 0.5)
                    Text('+${v.punkte.toStringAsFixed(1)}', style: t.textTheme.titleMedium?.copyWith(color: Colors.green)),
                ]),
                Text(v.aufwand.join(' · '), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary)),
                const SizedBox(height: 4),
                Text(
                  tx('Leben ${plus(v.werteJetzt.leben, v.werteZiel.leben)} · Verteidigung ${plus(v.werteJetzt.verteidigung, v.werteZiel.verteidigung)} · Angriff ${plus(v.werteJetzt.angriff, v.werteZiel.angriff)}',
                      'HP ${plus(v.werteJetzt.leben, v.werteZiel.leben)} · defense ${plus(v.werteJetzt.verteidigung, v.werteZiel.verteidigung)} · attack ${plus(v.werteJetzt.angriff, v.werteZiel.angriff)}'),
                  style: t.textTheme.bodySmall,
                ),
                Text(
                  tx('Durchhalten im Kampf: ${(v.wirkungJetzt * 100).round()} % → ${(v.wirkungZiel * 100).round()} %',
                      'Staying power in battle: ${(v.wirkungJetzt * 100).round()}% → ${(v.wirkungZiel * 100).round()}%'),
                  style: t.textTheme.bodySmall,
                ),
                for (final g in v.gruende) Text('• $g', style: t.textTheme.bodySmall?.copyWith(color: Colors.green)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class EmblemeSeite extends StatefulWidget {
  final Datenbank db;
  const EmblemeSeite({super.key, required this.db});

  @override
  State<EmblemeSeite> createState() => _EmblemeSeiteState();
}

class _EmblemeSeiteState extends State<EmblemeSeite> with _NeuRechnen<EmblemeSeite, Map<String, List<EmblemVorschlag>>> {
  @override
  Map<String, List<EmblemVorschlag>> rechnen() => EmblemPlaner(widget.db, SammlungScope.lesen(context)).berechnen();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final e = ergebnis;
    final klassen = e?.keys.toList()?..sort();
    return Scaffold(
      appBar: AppBar(title: Text(tx('Embleme verteilen', 'Assign emblems'))),
      body: e == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(tx(
                    'Embleme gehören zu einer Klasse. Je Klasse steht oben, wer sie zuerst bekommen sollte – das sind die Helden, die du wirklich spielst. Helden, die in keinem Team stecken, bekommen keine Embleme.',
                    'Emblems belong to a class. For each class, the hero on top should get them first – the heroes you actually play. Heroes in no team get no emblems.')),
              ),
              _teamsHinweis(context, widget.db),
              if (e.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tx('Noch keine Helden in Teams – speichere Teams oder trag Helden unter „Meine“ ein.',
                      'No heroes in teams yet – save teams or add heroes under "Mine".')),
                ),
              for (final k in klassen!)
                Abschnitt(k, icon: Icons.military_tech, kinder: [
                  for (var i = 0; i < e[k]!.length && i < 5; i++) _zeile(t, i + 1, e[k]![i]),
                ]),
            ]),
    );
  }

  Widget _zeile(ThemeData t, int platz, EmblemVorschlag v) {
    final voll = v.talent >= 25;
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HeldAnalyseSeite(db: widget.db, start: v.held))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 26,
            child: Text('$platz.', style: t.textTheme.titleSmall?.copyWith(color: platz == 1 ? t.colorScheme.primary : null)),
          ),
          HeldBild(v.held, groesse: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(v.held.nameL, style: t.textTheme.titleSmall)),
                Text(voll ? tx('voll (+25)', 'full (+25)') : '+${v.talent}/25',
                    style: t.textTheme.labelMedium?.copyWith(color: voll ? Colors.green : null)),
              ]),
              Text(
                '${einsatzName(v.einsatz)}${v.einsatz == Einsatz.verteidigung ? ' · ${positionName(v.position)}' : ''} · ${v.reihenfolge}',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary),
              ),
              Text(v.gruende.join(' · '), style: t.textTheme.bodySmall),
              Text(tx('Antippen: Talentweg im Hero-Analyser', 'Tap: talent path in the hero analyser'),
                  style: t.textTheme.labelSmall?.copyWith(fontSize: 10)),
            ]),
          ),
        ]),
      ),
    );
  }
}
