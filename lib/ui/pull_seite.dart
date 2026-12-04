// E&P Team-Analyzer – Zieh-Rechner und Farm-Ratgeber
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../daten/pull_rechner.dart';
import '../daten/sprache.dart';
import 'widgets.dart';

String _prozent(double x) {
  final p = x * 100;
  if (p >= 99.995) return '> 99,99 %';
  if (p > 0 && p < 0.01) return '< 0,01 %';
  return '${p.toStringAsFixed(p < 10 ? 2 : 1).replaceAll('.', Sprache.en ? '.' : ',')} %';
}

double? _zahl(String s) => double.tryParse(s.replaceAll(',', '.').replaceAll('%', '').trim());

class PullSeite extends StatefulWidget {
  const PullSeite({super.key});

  @override
  State<PullSeite> createState() => _PullSeiteState();
}

class _PullSeiteState extends State<PullSeite> {
  final _chance = TextEditingController(text: '1,0');
  final _bonus = TextEditingController();
  final _zuege = TextEditingController(text: '10');
  final _preis = TextEditingController(text: '3000');
  int _treffer = 1;

  @override
  void dispose() {
    for (final c in [_chance, _bonus, _zuege, _preis]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final haupt = (_zahl(_chance.text) ?? 0) / 100;
    final bonus = (_zahl(_bonus.text) ?? 0) / 100;
    final p = PullRechner.oder([haupt, if (bonus > 0) bonus]).clamp(0.0, 1.0);
    final n = (_zahl(_zuege.text) ?? 0).round().clamp(0, 100000);
    final preis10 = _zahl(_preis.text) ?? 0;
    final chance = PullRechner.mindestens(p, n, k: _treffer);
    String kosten(int zuege) => preis10 <= 0 ? '' : ' · ${(zuege * preis10 / 10).round()} ${tx('Edelsteine', 'gems')}';

    return Scaffold(
      appBar: AppBar(title: Text(tx('Zieh-Rechner', 'Pull calculator'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            tx('Wie hoch ist die Chance, den gewünschten Helden zu ziehen? Die Chance pro Zug steht im Spiel beim Portal unter (i) → Wahrscheinlichkeiten. Jeder Zug zählt einzeln.',
                'How likely are you to pull the hero you want? The chance per pull is shown in the game at the portal under (i) → odds. Every pull counts on its own.'),
            style: t.textTheme.bodySmall,
          ),
        ),
        Abschnitt(tx('Eingaben', 'Input'), icon: Icons.tune, kinder: [
          TextField(
            controller: _chance,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tx('Chance pro Zug in % (z. B. Featured-Held)', 'Chance per pull in % (e.g. featured hero)'),
              helperText: tx('Mehrere Wunsch-Helden? Ihre Chancen zusammenzählen.', 'Several wanted heroes? Add their chances.'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final v in const ['0,5', '1,0', '1,3', '2,6', '4,0'])
              ActionChip(label: Text('$v %'), onPressed: () => setState(() => _chance.text = v)),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _bonus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tx('Bonus-Chance in % (optional, z. B. Held des Monats)', 'Bonus chance in % (optional, e.g. Hero of the Month)'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _zuege,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tx('Anzahl Züge', 'Number of pulls')),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final v in const [1, 10, 30, 50, 100])
              ActionChip(label: Text('$v'), onPressed: () => setState(() => _zuege.text = '$v')),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(tx('Gewünschte Treffer', 'Wanted hits'))),
            IconButton(
                onPressed: _treffer > 1 ? () => setState(() => _treffer--) : null, icon: const Icon(Icons.remove_circle_outline)),
            Text('$_treffer', style: t.textTheme.titleMedium),
            IconButton(
                onPressed: _treffer < 10 ? () => setState(() => _treffer++) : null, icon: const Icon(Icons.add_circle_outline)),
          ]),
          TextField(
            controller: _preis,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tx('Preis für 10 Züge (Edelsteine, optional)', 'Price for 10 pulls (gems, optional)')),
            onChanged: (_) => setState(() {}),
          ),
        ]),
        Abschnitt(tx('Ergebnis', 'Result'), icon: Icons.casino, kinder: [
          if (p <= 0)
            Text(tx('Trag eine Chance pro Zug ein.', 'Enter a chance per pull.'))
          else ...[
            Text(_prozent(chance), style: t.textTheme.displaySmall?.copyWith(color: t.colorScheme.primary)),
            Text(
              tx('Chance auf mindestens $_treffer Treffer in $n Zügen${kosten(n)}',
                  'Chance of at least $_treffer hit(s) in $n pulls${kosten(n)}'),
              style: t.textTheme.bodyMedium,
            ),
            if (bonus > 0)
              Text(tx('Chance pro Zug zusammen: ${_prozent(p)}', 'Combined chance per pull: ${_prozent(p)}'),
                  style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            Text(tx('So viele Züge brauchst du', 'Pulls you need'), style: t.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final z in const [0.5, 0.75, 0.9, 0.95])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  SizedBox(width: 70, child: Text('${(z * 100).round()} %', style: t.textTheme.bodyMedium)),
                  Expanded(
                    child: Text(() {
                      final m = PullRechner.zuegeFuer(p, z, k: _treffer);
                      return m == null ? tx('über 5000 Züge', 'over 5000 pulls') : '$m ${tx('Züge', 'pulls')}${kosten(m)}';
                    }()),
                  ),
                ]),
              ),
            const SizedBox(height: 4),
            Text(
              tx('Im Schnitt: ${PullRechner.schnitt(p, k: _treffer).round()} Züge${kosten(PullRechner.schnitt(p, k: _treffer).round())}',
                  'On average: ${PullRechner.schnitt(p, k: _treffer).round()} pulls${kosten(PullRechner.schnitt(p, k: _treffer).round())}'),
              style: t.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              tx('Das sind Wahrscheinlichkeiten, keine Garantie – auch nach vielen Zügen kann der Held ausbleiben.',
                  'These are probabilities, not guarantees – the hero can still not show up after many pulls.'),
              style: t.textTheme.bodySmall,
            ),
          ],
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse('https://empuzzled.com/pull-calculator'), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new),
            label: Text(tx('Portal-Chancen bei empuzzled ansehen', 'See portal odds on empuzzled')),
          ),
        ),
      ]),
    );
  }
}

/// Farm-Ratgeber: welche Stufen für eine Element-Kiste am meisten Gegner der Farbe haben
class FarmSeite extends StatefulWidget {
  const FarmSeite({super.key});

  @override
  State<FarmSeite> createState() => _FarmSeiteState();
}

class _FarmSeiteState extends State<FarmSeite> {
  final Set<String> _wahl = {'red'};
  bool _taeglich = false;

  Map<String, (String, Color)> get _farben => {
    'red': (tx('Feuer (rot)', 'Fire (red)'), Colors.red),
    'blue': (tx('Eis (blau)', 'Ice (blue)'), Colors.blue),
    'green': (tx('Natur (grün)', 'Nature (green)'), Colors.green),
    'yellow': (tx('Heilig (gelb)', 'Holy (yellow)'), Colors.amber),
    'purple': (tx('Finster (lila)', 'Dark (purple)'), Colors.purple),
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final elem = [if (_taeglich) 'daily', ..._wahl].join(',');
    final url = 'https://empuzzled.com/farming-guide?elem=${Uri.encodeComponent(elem)}';
    return Scaffold(
      appBar: AppBar(title: Text(tx('Element-Kiste farmen', 'Farm an element chest'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(
          tx('Für eine Element-Kiste musst du Gegner einer Farbe besiegen. Wähl die Farbe deiner Kiste – empuzzled zeigt dann je Saison die Stufen mit den meisten Gegnern dieser Farbe.',
              'For an element chest you have to defeat enemies of one color. Pick your chest color – empuzzled then shows the stages with the most enemies of that color per season.'),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final e in _farben.entries)
            FilterChip(
              avatar: CircleAvatar(backgroundColor: e.value.$2, radius: 7),
              label: Text(e.value.$1),
              selected: _wahl.contains(e.key),
              onSelected: (v) => setState(() => v ? _wahl.add(e.key) : _wahl.remove(e.key)),
            ),
          FilterChip(
            label: Text(tx('Tägliche Herausforderung', 'Daily challenge')),
            selected: _taeglich,
            onSelected: (v) => setState(() => _taeglich = v),
          ),
        ]),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _wahl.isEmpty && !_taeglich ? null : () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new),
          label: Text(tx('Beste Stufen anzeigen', 'Show best stages')),
        ),
        const SizedBox(height: 16),
        Text(
          tx('Tipps: Nimm eine Stufe, die du ohne Items sicher schaffst – Energie pro Gegner zählt mehr als die Stufe selbst.',
              'Tips: pick a stage you beat safely without items – energy per enemy matters more than the stage itself.'),
          style: t.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text(tx('Daten: empuzzled.com', 'Data: empuzzled.com'), style: t.textTheme.bodySmall?.copyWith(color: t.disabledColor)),
      ]),
    );
  }
}
