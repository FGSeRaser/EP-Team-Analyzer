// E&P Team-Analyzer – Reiter „Empires“: Spiel starten mit Overlay-Blase, Benachrichtigungen
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';

import '../daten/benachrichtigung.dart';
import '../daten/sprache.dart';
import '../overlay/overlay_steuerung.dart';

class SpielenSeite extends StatefulWidget {
  const SpielenSeite({super.key});

  @override
  State<SpielenSeite> createState() => _SpielenSeiteState();
}

class _SpielenSeiteState extends State<SpielenSeite> with WidgetsBindingObserver {
  bool _erlaubt = false;
  bool _aktiv = false;
  bool _benachrichtigung = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _stand();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Zurück aus den Android-Einstellungen -> Berechtigung neu prüfen
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _stand();
  }

  Future<void> _stand() async {
    final e = await OverlaySteuerung.erlaubt();
    final a = await OverlaySteuerung.aktiv();
    final b = await Benachrichtigung.an();
    if (mounted) setState(() {
      _erlaubt = e;
      _aktiv = a;
      _benachrichtigung = b;
    });
  }

  Future<void> _starten({bool mitBlase = true}) async {
    if (mitBlase) {
      if (!await OverlaySteuerung.erlaubt()) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tx('Über anderen Apps einblenden', 'Display over other apps')),
            content: Text(tx(
                'Damit die Blase über dem Spiel erscheinen kann, braucht die App einmal die Erlaubnis „Über anderen Apps einblenden“. Android öffnet gleich die Einstellung – dort „E&P Analyzer“ einschalten und zurückkommen.',
                'For the bubble to appear over the game, the app needs the "Display over other apps" permission once. Android opens the setting – turn on "E&P Analyzer" and come back.')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Abbrechen', 'Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Weiter', 'Continue'))),
            ],
          ),
        );
        if (ok != true) return;
        await OverlaySteuerung.erlauben();
        await _stand();
        if (!_erlaubt) return;
      }
      if (_benachrichtigung) await Benachrichtigung.erlauben();
      await OverlaySteuerung.blaseZeigen();
    }
    await OverlaySteuerung.spielStarten();
    await _stand();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Empires & Puzzles')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Icon(Icons.sports_esports, size: 56, color: t.colorScheme.primary),
              const SizedBox(height: 8),
              Text(tx('Spielen mit Analyzer-Blase', 'Play with the Analyzer bubble'),
                  style: t.textTheme.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                tx('Startet Empires & Puzzles und legt eine kleine Blase an den Rand. Blase antippen = der Analyzer klappt verkleinert unten über dem Spiel auf (Helden, Teams, Allianz-Chat …). Pfeil runter = wieder Blase. Die Blase lässt sich verschieben und zeigt neue Allianz-Nachrichten an.',
                    'Starts Empires & Puzzles and puts a small bubble at the edge. Tap the bubble = the Analyzer opens small at the bottom over the game (heroes, teams, alliance chat …). Arrow down = back to bubble. The bubble can be moved and shows new alliance messages.'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _starten(),
                icon: const Icon(Icons.play_arrow),
                label: Text(tx('Empires starten', 'Start Empires')),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => _starten(mitBlase: false),
                child: Text(tx('Ohne Blase starten', 'Start without bubble')),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          leading: Icon(_erlaubt ? Icons.check_circle : Icons.error_outline, color: _erlaubt ? Colors.green : Colors.orange),
          title: Text(tx('Über anderen Apps einblenden', 'Display over other apps')),
          subtitle: Text(_erlaubt ? tx('erlaubt', 'allowed') : tx('noch nicht erlaubt – wird beim Start abgefragt', 'not allowed yet – asked on start')),
          trailing: _erlaubt ? null : TextButton(onPressed: () async {
            await OverlaySteuerung.erlauben();
            await _stand();
          }, child: Text(tx('Erlauben', 'Allow'))),
        ),
        ListTile(
          leading: Icon(_aktiv ? Icons.bubble_chart : Icons.bubble_chart_outlined, color: _aktiv ? t.colorScheme.primary : null),
          title: Text(_aktiv ? tx('Blase ist an', 'Bubble is on') : tx('Blase ist aus', 'Bubble is off')),
          trailing: _aktiv
              ? TextButton(onPressed: () async {
                  await OverlaySteuerung.schliessen();
                  await _stand();
                }, child: Text(tx('Ausschalten', 'Turn off')))
              : TextButton(onPressed: () async {
                  if (!_erlaubt) await OverlaySteuerung.erlauben();
                  if (await OverlaySteuerung.erlaubt()) await OverlaySteuerung.blaseZeigen();
                  await _stand();
                }, child: Text(tx('Nur Blase', 'Bubble only'))),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_active),
          title: Text(tx('Benachrichtigungen bei neuen Allianz-Nachrichten', 'Notify on new alliance messages')),
          subtitle: Text(tx('Solange die Blase an ist, sofort – sonst etwa alle 15 Minuten.', 'Instantly while the bubble is on – otherwise about every 15 minutes.')),
          value: _benachrichtigung,
          onChanged: (v) async {
            if (v) await Benachrichtigung.erlauben();
            await Benachrichtigung.setzen(v);
            await _stand();
          },
        ),
      ]),
    );
  }
}
