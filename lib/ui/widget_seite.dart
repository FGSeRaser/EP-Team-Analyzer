// E&P Team-Analyzer – Startbildschirm-Widget: Design wählen (mit Vorschau) und hinzufügen
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import '../daten/datenbank.dart';
import '../daten/sprache.dart';
import '../widget/startbild_widget.dart';

class WidgetSeite extends StatefulWidget {
  final Datenbank db;
  const WidgetSeite({super.key, required this.db});

  @override
  State<WidgetSeite> createState() => _WidgetSeiteState();
}

class _WidgetSeiteState extends State<WidgetSeite> {
  WidgetInhalt? _inhalt;
  String _design = 'gold';
  bool _speichert = false;

  @override
  void initState() {
    super.initState();
    StartbildWidget.designId().then((d) => mounted ? setState(() => _design = d) : null);
    widgetInhaltLaden(widget.db).then((i) => mounted ? setState(() => _inhalt = i) : null);
  }

  Future<void> _waehlen(String id) async {
    setState(() {
      _design = id;
      _speichert = true;
    });
    await StartbildWidget.designSetzen(id);
    await StartbildWidget.aktualisieren(widget.db, inhalt: _inhalt);
    if (mounted) setState(() => _speichert = false);
  }

  Future<void> _anheften(String name) async {
    try {
      final geht = await HomeWidget.isRequestPinWidgetSupported() ?? false;
      if (geht) {
        await StartbildWidget.aktualisieren(widget.db, inhalt: _inhalt);
        await HomeWidget.requestPinWidget(qualifiedAndroidName: name);
        return;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tx('Startbildschirm lange gedrückt halten → Widgets → „E&P Analyzer“ suchen und aufs Display ziehen.',
              'Long-press the home screen → Widgets → find "E&P Analyzer" and drag it onto the screen.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final i = _inhalt;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Startbildschirm-Widget', 'Home screen widget'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
        Text(
          tx('Zeigt den nächsten 5★-Helden mit Termin, laufende Events und den neuesten Geschenkcode – ohne die App zu öffnen. Es gibt ein breites (4×2) und ein kleines (2×2) Widget. Antippen öffnet die App.',
              'Shows the next 5★ hero with date, running events and the latest gift code – without opening the app. There is a wide (4×2) and a small (2×2) widget. Tap opens the app.'),
          style: t.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _anheften(widgetBreit),
              icon: const Icon(Icons.add_to_home_screen),
              label: Text(tx('Breit hinzufügen', 'Add wide')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: () => _anheften(widgetKlein),
              icon: const Icon(Icons.add_to_home_screen),
              label: Text(tx('Klein hinzufügen', 'Add small')),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text(tx('Design wählen', 'Choose design'), style: t.textTheme.titleMedium)),
          if (_speichert) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 8),
        if (i == null)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else
          for (final d in widgetDesigns)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => _waehlen(d.id),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                        color: _design == d.id ? t.colorScheme.primary : t.colorScheme.outlineVariant, width: _design == d.id ? 2.5 : 1),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(_design == d.id ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: _design == d.id ? t.colorScheme.primary : null, size: 20),
                      const SizedBox(width: 6),
                      Text(d.name, style: t.textTheme.titleSmall),
                    ]),
                    const SizedBox(height: 8),
                    // Vorschau: breit + klein nebeneinander, maßstabsgetreu verkleinert
                    LayoutBuilder(builder: (ctx, c) {
                      final gesamt = groesseBreit.width + 10 + groesseKlein.width;
                      final f = (c.maxWidth / gesamt).clamp(0.4, 1.0);
                      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(
                          width: groesseBreit.width * f,
                          height: groesseBreit.height * f,
                          child: FittedBox(
                            child: SizedBox.fromSize(size: groesseBreit, child: widgetHuelle(WidgetBreit(d, i))),
                          ),
                        ),
                        SizedBox(width: 10 * f),
                        SizedBox(
                          width: groesseKlein.width * f,
                          height: groesseKlein.height * f,
                          child: FittedBox(
                            child: SizedBox.fromSize(size: groesseKlein, child: widgetHuelle(WidgetKlein(d, i))),
                          ),
                        ),
                      ]);
                    }),
                  ]),
                ),
              ),
            ),
        Text(
          tx('Das Widget aktualisiert sich, wenn du die App öffnest (neue Helden, Events, Codes).',
              'The widget refreshes whenever you open the app (new heroes, events, codes).'),
          style: t.textTheme.bodySmall,
        ),
      ]),
    );
  }
}
