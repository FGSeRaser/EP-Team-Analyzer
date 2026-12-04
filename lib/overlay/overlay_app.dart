// E&P Team-Analyzer – Inhalt des Overlays: Blase <-> verkleinerte App über dem Spiel
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/benachrichtigung.dart';
import '../daten/sammlung.dart';
import '../daten/sprache.dart';
import '../main.dart' show AnalyzerApp;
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
  int _ungelesen = 0;
  Timer? _timer;
  OverlayPosition? _blasenPos;

  @override
  void initState() {
    super.initState();
    Sprache.instanz.laden();
    _pruefen();
    // Allianz-Chat im Blick behalten, solange die Blase da ist
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _pruefen());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _pruefen() async {
    final n = await ChatWaechter.pruefen(melden: !_offen);
    if (mounted && n != _ungelesen) setState(() => _ungelesen = n);
  }

  Future<void> _aufklappen() async {
    final p = await SharedPreferences.getInstance();
    final h = p.getDouble('overlay_bild_h') ?? 800;
    try {
      _blasenPos = await FlutterOverlayWindow.getOverlayPosition();
    } catch (_) {}
    setState(() {
      _offen = true;
      _appGebaut = true;
    });
    // Tastatur erlauben (Chat), dann unten über die ganze Breite aufziehen
    await FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
    await FlutterOverlayWindow.updateOverlay(x: 0, y: 0, width: WindowSize.matchParent, height: (h * 0.62).round(), enableDrag: false);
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
    _pruefen();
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
      child: Stack(children: [
        // Die App bleibt nach dem ersten Öffnen im Speicher – beim nächsten Aufklappen ist sie sofort da
        if (_appGebaut)
          Offstage(
            offstage: !_offen,
            child: AnalyzerApp(sammlung: _sammlung, kopf: _kopf),
          ),
        if (!_offen)
          Center(
            child: GestureDetector(
              onTap: _aufklappen,
              child: Badge(
                isLabelVisible: _ungelesen > 0,
                label: Text('$_ungelesen'),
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
            ),
          ),
      ]),
    );
  }
}
