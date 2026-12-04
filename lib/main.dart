// E&P Team-Analyzer
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Schicht 1: Helden-Wissensdatenbank, Effekt-Lexikon, Team-Check
// Schicht 2: eigene Sammlung (Screenshot-Erkennung, Namen eintippen, Auswahl)
// Schicht 3: Truppen, Team-Builder, Gegner-Analyse, Deutsch/Englisch

import 'package:flutter/material.dart';
import 'package:workmanager/workmanager.dart';

import 'daten/benachrichtigung.dart';
import 'daten/datenbank.dart';
import 'daten/live_daten.dart';
import 'daten/sammlung.dart';
import 'daten/sprache.dart';
import 'daten/updater.dart';
import 'ui/bereiche.dart';
import 'ui/helden_liste.dart';
import 'ui/info_seite.dart';
import 'ui/news_seite.dart';
import 'ui/sammlung_scope.dart';
import 'ui/sammlung_seite.dart';
import 'ui/update_dialog.dart';
import 'overlay/overlay_app.dart';
import 'overlay/overlay_steuerung.dart';
import 'ui/spielen_seite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final sammlung = Sammlung()..laden();
  Sprache.instanz.laden();
  runApp(AnalyzerApp(sammlung: sammlung));
  _hintergrundStarten();
}

/// Etwa alle 15 Minuten im Hintergrund nach neuen Allianz-Nachrichten schauen
Future<void> _hintergrundStarten() async {
  try {
    await Workmanager().initialize(hintergrund);
    await Workmanager().registerPeriodicTask(
      'allianz_chat',
      'allianz_chat',
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  } catch (_) {}
}

@pragma('vm:entry-point')
void hintergrund() {
  Workmanager().executeTask((_, __) async {
    try {
      await ChatWaechter.pruefen();
    } catch (_) {}
    return true;
  });
}

/// Einstieg für das Overlay über Empires & Puzzles (eigener Flutter-Prozess)
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  imOverlay = true;
  runApp(const OverlayHuelle());
}

/// Aktuelle Datenbank – wird ausgetauscht, wenn neue Heldendaten von GitHub kommen
final ValueNotifier<Future<Datenbank>> datenbank = ValueNotifier(Datenbank.laden());
final GlobalKey<ScaffoldMessengerState> meldungen = GlobalKey<ScaffoldMessengerState>();

/// Neue Heldendaten holen (läuft im Hintergrund, höchstens alle 30 Minuten)
DateTime? _letztePruefung;
Future<void> datenPruefen() async {
  final jetzt = DateTime.now();
  if (_letztePruefung != null && jetzt.difference(_letztePruefung!) < const Duration(minutes: 30)) return;
  _letztePruefung = jetzt;
  final neu = await LiveDaten.aktualisieren();
  if (neu == null) return;
  final alt = await datenbank.value;
  LiveDaten.wechselMelden();
  final frisch = await Datenbank.laden();
  final altIds = {for (final h in alt.helden) h.id};
  final neueHelden = frisch.helden.where((h) => !altIds.contains(h.id) && h.kostuemVon == null).toList();
  final erschienen = frisch.helden.where((h) => !h.kommend && (alt.nachId[h.id]?.kommend ?? false)).toList();
  datenbank.value = Future.value(frisch);
  final namen = {...erschienen.map((h) => h.nameL), ...neueHelden.map((h) => h.nameL)}.take(5).join(', ');
  meldungen.currentState?.showSnackBar(SnackBar(
    duration: const Duration(seconds: 6),
    content: Text(namen.isEmpty
        ? tx('Heldendaten aktualisiert.', 'Hero data updated.')
        : tx('Heldendaten aktualisiert: $namen', 'Hero data updated: $namen')),
  ));
}

class AnalyzerApp extends StatelessWidget {
  final Sammlung sammlung;

  /// Kopfleiste im Overlay (Minimieren/Schließen)
  final Widget Function(BuildContext)? kopf;
  const AnalyzerApp({super.key, required this.sammlung, this.kopf});

  @override
  Widget build(BuildContext context) {
    // Bei Sprachwechsel wird die ganze App neu aufgebaut
    return ListenableBuilder(
      listenable: Sprache.instanz,
      builder: (context, _) => SammlungScope(
        sammlung: sammlung,
        child: MaterialApp(
          key: ValueKey(Sprache.en),
          title: 'E&P Team-Analyzer',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.dark,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFFB300)),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFFFB300),
              brightness: Brightness.dark,
            ),
          ),
          scaffoldMessengerKey: imOverlay ? null : meldungen,
          builder: kopf == null ? null : (ctx, kind) => Column(children: [kopf!(ctx), Expanded(child: kind!)]),
          home: ValueListenableBuilder<Future<Datenbank>>(
            valueListenable: datenbank,
            builder: (_, db, __) => Startseite(db: db),
          ),
        ),
      ),
    );
  }
}

class Startseite extends StatefulWidget {
  final Future<Datenbank> db;
  const Startseite({super.key, required this.db});

  @override
  State<Startseite> createState() => _StartseiteState();
}

class _StartseiteState extends State<Startseite> {
  static int _letzterTab = 0;
  static bool _updateGeprueft = false;
  late int _tab = _letzterTab;

  late final AppLifecycleListener _lebenszyklus;

  @override
  void dispose() {
    _lebenszyklus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Beim Zurückkehren in die App nach neuen Heldendaten schauen
    _lebenszyklus = AppLifecycleListener(onResume: imOverlay ? null : datenPruefen);
    if (imOverlay) {
      _updateGeprueft = true;
      if (_tab > 5) _tab = 0;
    }
    // Einmal pro App-Start (höchstens einmal am Tag) auf GitHub nach einer neuen Version schauen
    if (!_updateGeprueft) {
      _updateGeprueft = true;
      Future<void>.delayed(const Duration(seconds: 2), datenPruefen);
      Future<void>.delayed(const Duration(seconds: 3), () async {
        final info = await Updater.pruefenWennFaellig();
        if (info != null && mounted) await zeigeUpdate(context, info);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Datenbank>(
      future: widget.db,
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${tx('Datenbank konnte nicht geladen werden', 'Database could not be loaded')}:\n${snap.error}'),
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return Scaffold(
            body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(tx('Lade Heldenwissen …', 'Loading hero knowledge …')),
              ]),
            ),
          );
        }
        final db = snap.data!;
        final seiten = [
          HeldenListe(db: db),
          SammlungSeite(db: db),
          TeamsBereich(db: db),
          WissenBereich(db: db),
          NewsSeite(db: db),
          InfoSeite(db: db),
          if (!imOverlay) const SpielenSeite(),
        ];
        return Scaffold(
          body: IndexedStack(index: _tab, children: seiten),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) {
              setState(() => _tab = _letzterTab = i);
              if (i == 4) newsGelesen();
            },
            destinations: [
              NavigationDestination(icon: const Icon(Icons.people), label: tx('Helden', 'Heroes')),
              NavigationDestination(icon: const Icon(Icons.inventory_2), label: tx('Meine', 'Mine')),
              NavigationDestination(icon: const Icon(Icons.dashboard_customize), label: tx('Zentrale', 'Hub')),
              NavigationDestination(icon: const Icon(Icons.school), label: tx('Wissen', 'Knowledge')),
              NavigationDestination(
                icon: ValueListenableBuilder<int>(
                  valueListenable: ungeleseneNews,
                  builder: (_, n, kind) => Badge(isLabelVisible: n > 0, label: Text('$n'), child: kind),
                  child: const Icon(Icons.newspaper),
                ),
                label: 'News',
              ),
              const NavigationDestination(icon: Icon(Icons.info_outline), label: 'Info'),
              if (!imOverlay) NavigationDestination(icon: const Icon(Icons.sports_esports), label: 'Empires'),
            ],
          ),
        );
      },
    );
  }
}
