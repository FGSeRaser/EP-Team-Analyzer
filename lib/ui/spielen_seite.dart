// E&P Team-Analyzer – Reiter „Empires“: Spiel starten mit Overlay-Blase
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  bool _auto = true;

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
    final auto = (await SharedPreferences.getInstance()).getBool('blase_auto') ?? true;
    if (mounted) setState(() {
      _erlaubt = e;
      _aktiv = a;
      _auto = auto;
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
                tx('Startet Empires & Puzzles und legt eine kleine Blase an den Rand. Blase antippen = der Analyzer klappt verkleinert unten über dem Spiel auf (Helden, Teams, Ausbau …). Pfeil runter = wieder Blase. Die Blase lässt sich verschieben.',
                    'Starts Empires & Puzzles and puts a small bubble at the edge. Tap the bubble = the Analyzer opens small at the bottom over the game (heroes, teams, upgrades …). Arrow down = back to bubble. The bubble can be moved.'),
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
        const Divider(),
        SwitchListTile(
          secondary: const Icon(Icons.auto_mode),
          title: Text(tx('Blase automatisch mit Empires starten', 'Start the bubble automatically with Empires')),
          subtitle: Text(tx('Auch wenn du Empires ganz normal über den Startbildschirm öffnest.',
              'Also when you open Empires normally from the home screen.')),
          value: _auto,
          onChanged: (v) async {
            await (await SharedPreferences.getInstance()).setBool('blase_auto', v);
            await _stand();
          },
        ),
        if (_auto)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                tx('Einmal einrichten: Einstellungen → Bedienungshilfen → (Heruntergeladene Apps) → „E&P Analyzer – Blase mit Empires starten“ einschalten. Der Dienst sieht nur, ob Empires gerade offen ist – er liest nichts und tippt nichts an. „Über anderen Apps einblenden“ muss auch erlaubt sein.',
                    'Set up once: Settings → Accessibility → (Downloaded apps) → turn on "E&P Analyzer – start bubble with Empires". The service only sees whether Empires is open – it reads nothing and taps nothing. "Display over other apps" must be allowed too.'),
                style: t.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                tx('Ist der Schalter dort grau („eingeschränkte Einstellung“)? Dann: App-Info von E&P Analyzer → ⋮ oben rechts → „Eingeschränkte Einstellungen zulassen“, danach nochmal.',
                    'Is the switch greyed out ("restricted setting")? Then: App info of E&P Analyzer → ⋮ top right → "Allow restricted settings", then try again.'),
                style: t.textTheme.bodySmall,
              ),
              TextButton.icon(
                onPressed: () => const AndroidIntent(
                  action: 'android.settings.ACCESSIBILITY_SETTINGS',
                  flags: [Flag.FLAG_ACTIVITY_NEW_TASK],
                ).launch(),
                icon: const Icon(Icons.settings_accessibility),
                label: Text(tx('Bedienungshilfen öffnen', 'Open accessibility settings')),
              ),
              TextButton.icon(
                onPressed: () => const AndroidIntent(
                  action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
                  data: 'package:de.fgseraser.ep_team_analyzer',
                  flags: [Flag.FLAG_ACTIVITY_NEW_TASK],
                ).launch(),
                icon: const Icon(Icons.info_outline),
                label: Text(tx('App-Info öffnen (Xiaomi: Autostart & Akku „Keine Einschränkungen“)', 'Open app info (Xiaomi: autostart & battery "No restrictions")')),
              ),
            ]),
          ),
      ]),
    );
  }
}
