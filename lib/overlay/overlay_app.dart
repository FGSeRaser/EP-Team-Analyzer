// E&P Team-Analyzer – Inhalt des Overlays: Blase <-> verkleinerte App über dem Spiel
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/sammlung.dart';
import '../daten/sprache.dart';
import '../main.dart' show AnalyzerApp;
import 'auto_scan.dart';
import 'overlay_steuerung.dart';

class OverlayHuelle extends StatefulWidget {
  const OverlayHuelle({super.key});

  @override
  State<OverlayHuelle> createState() => _OverlayHuelleState();
}

class _OverlayHuelleState extends State<OverlayHuelle> {
  final _sammlung = Sammlung()..laden();
  bool _offen = false;
  bool _appGebaut = false;

  /// Fenster wird gerade aufgezogen – solange nicht wegen „klein“ zurückspringen
  bool _wechselt = false;
  OverlayPosition? _blasenPos;

  @override
  void initState() {
    super.initState();
    Sprache.instanz.laden();
    OverlaySteuerung.klein = _kleinFuerScan;
    OverlaySteuerung.aufklappen = _aufklappen;
  }

  /// Während des Scans: App zu, kleiner Punkt an der Blasen-Position (frei verschiebbar)
  Future<void> _kleinFuerScan() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _offen = false);
    await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
    final pos = _blasenPos;
    await FlutterOverlayWindow.updateOverlay(
      x: pos?.x.round() ?? 0,
      y: pos?.y.round() ?? 160,
      width: 48,
      height: 48,
      enableDrag: true,
    );
  }

  Future<void> _aufklappen() async {
    final p = await SharedPreferences.getInstance();
    // Bildschirmhöhe (auch wenn die Blase automatisch mit Empires gestartet wurde)
    final anzeige = PlatformDispatcher.instance.views.first.display;
    final h = anzeige.size.height > 0 ? anzeige.size.height / anzeige.devicePixelRatio : (p.getDouble('overlay_bild_h') ?? 800);
    try {
      _blasenPos = await FlutterOverlayWindow.getOverlayPosition();
    } catch (_) {}
    _wechselt = true;
    setState(() {
      _offen = true;
      _appGebaut = true;
    });
    try {
      // Tastatur erlauben (Chat), dann unten über die ganze Breite aufziehen
      await FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
      await FlutterOverlayWindow.updateOverlay(x: 0, y: 0, width: WindowSize.matchParent, height: (h * 0.62).round(), enableDrag: false);
      // Kurz warten, bis Android das Fenster wirklich vergrößert hat
      await Future<void>.delayed(const Duration(milliseconds: 400));
    } finally {
      _wechselt = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _zuklappen() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _offen = false);
    await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
    final pos = _blasenPos;
    await FlutterOverlayWindow.updateOverlay(
      x: pos?.x.round() ?? 0,
      y: pos?.y.round() ?? 160,
      width: blasenGroesse,
      height: blasenGroesse,
      enableDrag: true,
    );
  }

  Widget _kopf(BuildContext context) {
    final t = Theme.of(context);
    return Material(
      color: t.colorScheme.surfaceContainerHighest,
      child: SizedBox(
        height: 40,
        child: Row(children: [
          const SizedBox(width: 12),
          Icon(Icons.shield, size: 18, color: t.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text('E&P Analyzer', style: t.textTheme.titleSmall)),
          IconButton(
            tooltip: tx('Minimieren', 'Minimize'),
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed: _zuklappen,
          ),
          IconButton(
            tooltip: tx('Blase schließen', 'Close bubble'),
            icon: const Icon(Icons.close),
            onPressed: () => FlutterOverlayWindow.closeOverlay(),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(builder: (context, c) {
        // Entscheidend ist die echte Fenstergröße: Ist das Fenster klein (z. B. weil die Blase
        // mit dem Spiel neu gestartet wurde, während die App noch „offen“ im Speicher lag),
        // wird immer die Blase gezeigt – sonst sähe man nur eine Ecke der App und nichts reagiert.
        final klein = c.maxWidth < 160 || c.maxHeight < 160;
        final offen = _offen && !klein;
        if (_offen && klein && !_wechselt) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_wechselt) setState(() => _offen = false);
          });
        }
        return Stack(children: [
          // Die App bleibt nach dem ersten Öffnen im Speicher – beim nächsten Aufklappen ist sie sofort da
          if (_appGebaut)
            Offstage(
              offstage: !offen,
              child: AnalyzerApp(sammlung: _sammlung, kopf: _kopf),
            ),
          if (!offen)
            ValueListenableBuilder<bool>(
              valueListenable: AutoScan.aktiv,
              builder: (context, scan, _) => scan ? _scanPunkt() : _blase(),
            ),
        ]);
      }),
    );
  }

  Widget _blase() => Center(
        child: GestureDetector(
          onTap: _aufklappen,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xEE16224E),
              border: Border.all(color: const Color(0xFFFFB300), width: 2),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6)],
            ),
            child: ClipOval(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Image.asset('assets/icon/icon.png', fit: BoxFit.contain),
              ),
            ),
          ),
        ),
      );

  /// Kleiner Punkt während des Scans: dreht sich, Antippen bricht ab
  Widget _scanPunkt() => Center(
        child: GestureDetector(
          onTap: AutoScan.abbrechen,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(alignment: Alignment.center, children: [
              Container(
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xCC16224E)),
              ),
              const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFFFB300))),
              ValueListenableBuilder<int?>(
                valueListenable: AutoScan.zahl,
                builder: (context, n, _) => n == null
                    ? const Icon(Icons.radar, size: 20, color: Colors.white)
                    : Text('$n', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold, decoration: TextDecoration.none)),
              ),
            ]),
          ),
        ),
      );
}
