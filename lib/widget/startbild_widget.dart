// E&P Team-Analyzer – Startbildschirm-Widgets (breit 4×2 und klein 2×2) in mehreren Designs.
// Das Widget wird in Flutter gezeichnet, als Bild gespeichert und vom Android-Widget angezeigt.
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/datenbank.dart';
import '../daten/news.dart';
import '../daten/sprache.dart';
import '../ui/kommende_seite.dart' show kommendeHelden;
import '../ui/widgets.dart' show elementFarbe, elementName;

const widgetPaket = 'de.fgseraser.ep_team_analyzer';
const widgetBreit = '$widgetPaket.EpWidgetBreit';
const widgetKlein = '$widgetPaket.EpWidgetKlein';

/// Größen (logische Pixel) – passen zu 4×2 bzw. 2×2 Feldern
const groesseBreit = Size(360, 170);
const groesseKlein = Size(170, 170);

// ---------------------------------------------------------------------------
// Designs
// ---------------------------------------------------------------------------

class WidgetDesign {
  final String id, name;
  final List<Color> verlauf; // Hintergrund
  final Color text, leise, akzent, rahmen;
  final bool elementFarben; // Hintergrund in der Farbe des nächsten Helden
  final bool leuchten; // Neon-Glühen
  final String? schrift;
  const WidgetDesign(this.id, this.name,
      {required this.verlauf,
      required this.text,
      required this.leise,
      required this.akzent,
      required this.rahmen,
      this.elementFarben = false,
      this.leuchten = false,
      this.schrift});
}

const widgetDesigns = <WidgetDesign>[
  WidgetDesign('gold', 'Gold & Nacht',
      verlauf: [Color(0xFF1B1F3A), Color(0xFF0C0E1C)],
      text: Color(0xFFF5E6C8),
      leise: Color(0xFFB9A98A),
      akzent: Color(0xFFFFC23D),
      rahmen: Color(0x80FFC23D)),
  WidgetDesign('element', 'Element',
      verlauf: [Color(0xFF4A2A8A), Color(0xFF1A0F33)],
      text: Colors.white,
      leise: Color(0xCCFFFFFF),
      akzent: Colors.white,
      rahmen: Color(0x55FFFFFF),
      elementFarben: true),
  WidgetDesign('pergament', 'Pergament',
      verlauf: [Color(0xFFF3E3C3), Color(0xFFDCC197)],
      text: Color(0xFF3E2A14),
      leise: Color(0xFF6E5435),
      akzent: Color(0xFF8B2E1A),
      rahmen: Color(0xFF8B6B3E),
      schrift: 'serif'),
  WidgetDesign('neon', 'Neon',
      verlauf: [Color(0xFF07070D), Color(0xFF120A24)],
      text: Color(0xFFE8F7FF),
      leise: Color(0xFF8FB8CC),
      akzent: Color(0xFF00E5FF),
      rahmen: Color(0xFFFF2BD6),
      leuchten: true),
  WidgetDesign('glas', 'Glas hell',
      verlauf: [Color(0xF2FFFFFF), Color(0xE6E9EEF6)],
      text: Color(0xFF1C2333),
      leise: Color(0xFF5B6577),
      akzent: Color(0xFF3A6FF7),
      rahmen: Color(0x33000000)),
];

WidgetDesign designNach(String? id) => widgetDesigns.firstWhere((d) => d.id == id, orElse: () => widgetDesigns.first);

// ---------------------------------------------------------------------------
// Inhalt
// ---------------------------------------------------------------------------

class WidgetInhalt {
  final Held? held; // nächster 5★ (kommend) oder neuester 5★
  final bool heldKommend;
  final ui.Image? bild; // Porträt, schon dekodiert
  final List<EventTermin> events; // laufende zuerst, sonst nächste
  final String? code;
  const WidgetInhalt({this.held, this.heldKommend = true, this.bild, this.events = const [], this.code});
}

String _tag(DateTime d) {
  const de = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${(Sprache.en ? en : de)[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.';
}

String heldDatumText(Held h, bool kommend) {
  final d = DateTime.tryParse(h.datum);
  if (!kommend) return d == null ? tx('neu', 'new') : tx('neu seit ${_tag(d)}', 'new since ${_tag(d)}');
  if (d == null) return tx('angekündigt', 'announced');
  final heute = DateTime.now();
  final rest = DateTime(d.year, d.month, d.day).difference(DateTime(heute.year, heute.month, heute.day)).inDays;
  final bald = rest <= 0 ? tx('ab heute', 'from today') : rest == 1 ? tx('morgen', 'tomorrow') : tx('in $rest Tagen', 'in $rest days');
  return '${tx('ab', 'from')} ${_tag(d)} · $bald';
}

String eventText(EventTermin e) {
  final jetzt = DateTime.now();
  final l = e.ende.toLocal(), s = e.start.toLocal();
  return e.laeuft(jetzt) ? tx('bis ${_tag(l)}', 'until ${_tag(l)}') : tx('ab ${_tag(s)}', 'from ${_tag(s)}');
}

Future<ui.Image?> _bildLaden(String url) async {
  if (url.isEmpty) return null;
  try {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final req = await c.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != 200) return null;
    final bytes = await consolidateHttpClientResponseBytes(res);
    c.close();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 256);
    return (await codec.getNextFrame()).image;
  } catch (_) {
    return null;
  }
}

Future<WidgetInhalt> widgetInhaltLaden(Datenbank db, {NewsStand? news}) async {
  final kommend = kommendeHelden(db).where((h) => h.datum.isNotEmpty).toList();
  Held? held;
  var istKommend = true;
  if (kommend.isNotEmpty) {
    held = kommend.first;
  } else {
    final neu = db.helden.where((h) => h.sterne == 5 && h.kostuemVon == null && !h.kommend && h.datum.isNotEmpty).toList()
      ..sort((a, b) => b.datum.compareTo(a.datum));
    held = neu.isEmpty ? null : neu.first;
    istKommend = false;
  }
  NewsStand? n = news;
  if (n == null) {
    try {
      n = await NewsDienst.laden();
    } catch (_) {}
  }
  final jetzt = DateTime.now();
  final termine = n?.termine ?? const <EventTermin>[];
  final laufend = termine.where((e) => e.laeuft(jetzt)).toList()..sort((a, b) => a.ende.compareTo(b.ende));
  final naechste = termine.where((e) => e.start.isAfter(jetzt)).toList();
  return WidgetInhalt(
    held: held,
    heldKommend: istKommend,
    bild: held == null ? null : await _bildLaden(held.bildUrl),
    events: [...laufend, ...naechste].take(3).toList(),
    code: (n?.codes.isNotEmpty ?? false) ? n!.codes.first.code : null,
  );
}

// ---------------------------------------------------------------------------
// Zeichnen
// ---------------------------------------------------------------------------

class _Rahmen extends StatelessWidget {
  final WidgetDesign d;
  final WidgetInhalt i;
  final Widget kind;
  const _Rahmen(this.d, this.i, this.kind);

  @override
  Widget build(BuildContext context) {
    var verlauf = d.verlauf;
    if (d.elementFarben && i.held != null) {
      final f = elementFarbe(i.held!.element);
      verlauf = [Color.lerp(f, Colors.black, 0.15)!, Color.lerp(f, Colors.black, 0.7)!];
    }
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: verlauf),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: d.rahmen, width: d.leuchten ? 1.6 : 1.2),
        boxShadow: d.leuchten ? [BoxShadow(color: d.rahmen.withValues(alpha: 0.55), blurRadius: 12, spreadRadius: -2)] : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        // dezentes Muster: großer Kreis oben rechts
        Positioned(
          right: -40,
          top: -50,
          child: Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(shape: BoxShape.circle, color: d.akzent.withValues(alpha: 0.08)),
          ),
        ),
        Padding(padding: const EdgeInsets.all(12), child: kind),
      ]),
    );
  }
}

TextStyle _s(WidgetDesign d, double groesse, {Color? farbe, FontWeight gewicht = FontWeight.w500, bool glow = false}) => TextStyle(
      fontSize: groesse,
      color: farbe ?? d.text,
      fontWeight: gewicht,
      fontFamily: d.schrift,
      decoration: TextDecoration.none,
      height: 1.15,
      shadows: d.leuchten && glow ? [Shadow(color: (farbe ?? d.akzent).withValues(alpha: 0.8), blurRadius: 8)] : null,
    );

Widget _portraet(WidgetDesign d, WidgetInhalt i, double groesse) {
  final h = i.held;
  final f = h == null ? d.akzent : elementFarbe(h.element);
  return Container(
    width: groesse,
    height: groesse,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(groesse * 0.22),
      border: Border.all(color: f, width: 2.5),
      color: f.withValues(alpha: 0.25),
      boxShadow: [BoxShadow(color: (d.leuchten ? f : Colors.black).withValues(alpha: 0.45), blurRadius: d.leuchten ? 10 : 6)],
    ),
    clipBehavior: Clip.antiAlias,
    child: i.bild != null
        ? RawImage(image: i.bild, fit: BoxFit.cover)
        : Center(child: Text(h == null ? '★' : h.nameL.substring(0, 1), style: _s(d, groesse * 0.45, farbe: f, gewicht: FontWeight.bold))),
  );
}

Widget _kopf(WidgetDesign d, String text) => Row(children: [
      Icon(Icons.shield, size: 13, color: d.akzent),
      const SizedBox(width: 4),
      Expanded(child: Text(text, style: _s(d, 10.5, farbe: d.akzent, gewicht: FontWeight.w700, glow: true), maxLines: 1)),
    ]);

/// Breites Widget (4×2): nächster 5★-Held, Events, Geschenkcode
class WidgetBreit extends StatelessWidget {
  final WidgetDesign d;
  final WidgetInhalt i;
  const WidgetBreit(this.d, this.i, {super.key});

  @override
  Widget build(BuildContext context) {
    final h = i.held;
    return _Rahmen(
      d,
      i,
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // links: Held
        SizedBox(
          width: 128,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kopf(d, i.heldKommend ? tx('NÄCHSTER 5★', 'NEXT 5★') : tx('NEUESTER 5★', 'NEWEST 5★')),
            const SizedBox(height: 6),
            Row(children: [
              _portraet(d, i, 56),
              const SizedBox(width: 8),
              if (h != null)
                Expanded(
                  child: Text(elementName(h.element), style: _s(d, 10, farbe: elementFarbe(h.element), gewicht: FontWeight.w600), maxLines: 2),
                ),
            ]),
            const SizedBox(height: 6),
            Text(h?.nameL ?? tx('Keine Ankündigung', 'Nothing announced'),
                style: _s(d, 15, gewicht: FontWeight.w800, glow: true), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (h != null) Text(heldDatumText(h, i.heldKommend), style: _s(d, 10.5, farbe: d.leise), maxLines: 1),
          ]),
        ),
        Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: 10), color: d.rahmen),
        // rechts: Events + Code
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kopf(d, tx('EVENTS', 'EVENTS')),
            const SizedBox(height: 4),
            if (i.events.isEmpty) Text(tx('Gerade nichts', 'Nothing right now'), style: _s(d, 11, farbe: d.leise)),
            for (final e in i.events.take(i.code == null ? 3 : 2))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${e.symbol.isEmpty ? '•' : e.symbol} ${e.nameL}',
                      style: _s(d, 11.5, gewicht: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(eventText(e), style: _s(d, 9.5, farbe: d.leise), maxLines: 1),
                ]),
              ),
            const Spacer(),
            if (i.code != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: d.akzent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: d.akzent.withValues(alpha: 0.6)),
                ),
                child: Text('🎁 ${i.code}', style: _s(d, 11, farbe: d.akzent, gewicht: FontWeight.w800, glow: true), maxLines: 1),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Kleines Widget (2×2): nächster 5★-Held groß mit Countdown
class WidgetKlein extends StatelessWidget {
  final WidgetDesign d;
  final WidgetInhalt i;
  const WidgetKlein(this.d, this.i, {super.key});

  @override
  Widget build(BuildContext context) {
    final h = i.held;
    return _Rahmen(
      d,
      i,
      Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
        _kopf(d, i.heldKommend ? tx('NÄCHSTER 5★', 'NEXT 5★') : tx('NEUESTER 5★', 'NEWEST 5★')),
        const Spacer(),
        _portraet(d, i, 70),
        const SizedBox(height: 6),
        Text(h?.nameL ?? '–', style: _s(d, 14, gewicht: FontWeight.w800, glow: true), maxLines: 1, overflow: TextOverflow.ellipsis),
        if (h != null)
          Text(heldDatumText(h, i.heldKommend), style: _s(d, 9.5, farbe: d.leise), maxLines: 1, overflow: TextOverflow.ellipsis),
        const Spacer(),
      ]),
    );
  }
}

/// Für Vorschau und Bild: braucht keine MaterialApp
Widget widgetHuelle(Widget kind) => Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(style: const TextStyle(decoration: TextDecoration.none), child: kind),
    );

// ---------------------------------------------------------------------------
// Aktualisieren
// ---------------------------------------------------------------------------

class StartbildWidget {
  static Future<String> designId() async => (await SharedPreferences.getInstance()).getString('widget_design') ?? 'gold';
  static Future<void> designSetzen(String id) async => (await SharedPreferences.getInstance()).setString('widget_design', id);

  /// Beide Widgets neu zeichnen (beim App-Start und nach Design-Wechsel)
  static Future<void> aktualisieren(Datenbank db, {NewsStand? news, WidgetInhalt? inhalt}) async {
    if (!Platform.isAndroid) return;
    try {
      final d = designNach(await designId());
      final i = inhalt ?? await widgetInhaltLaden(db, news: news);
      await HomeWidget.renderFlutterWidget(widgetHuelle(WidgetBreit(d, i)), key: 'bild_breit', logicalSize: groesseBreit, pixelRatio: 2.5);
      await HomeWidget.renderFlutterWidget(widgetHuelle(WidgetKlein(d, i)), key: 'bild_klein', logicalSize: groesseKlein, pixelRatio: 2.5);
      await HomeWidget.updateWidget(qualifiedAndroidName: widgetBreit);
      await HomeWidget.updateWidget(qualifiedAndroidName: widgetKlein);
    } catch (e) {
      debugPrint('Widget: $e');
    }
  }
}
