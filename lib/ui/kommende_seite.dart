// E&P Team-Analyzer – kommende Helden (5★ zuerst), nach Termin sortiert, neu angekündigte markiert
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/datenbank.dart';
import '../daten/sprache.dart';
import 'held_detail.dart';
import 'widgets.dart';

/// Kommende Helden, frühester Termin zuerst, ohne Termin ans Ende
List<Held> kommendeHelden(Datenbank db, {Set<int> sterne = const {5}, bool kostueme = false}) {
  final l = db.helden.where((h) => h.kommend && sterne.contains(h.sterne) && (kostueme || h.kostuemVon == null)).toList()
    ..sort((a, b) {
      if (a.datum.isEmpty != b.datum.isEmpty) return a.datum.isEmpty ? 1 : -1;
      final c = a.datum.compareTo(b.datum);
      return c != 0 ? c : a.nameL.compareTo(b.nameL);
    });
  return l;
}

/// Merkt sich, welche kommenden Helden schon gesehen wurden -> „NEU“-Markierung
class AnkuendigungGesehen {
  static const _key = 'kommend_gesehen';

  static Future<Set<String>> laden() async => ((await SharedPreferences.getInstance()).getStringList(_key) ?? const []).toSet();

  static Future<void> merken(Iterable<String> ids) async {
    final p = await SharedPreferences.getInstance();
    final alt = (p.getStringList(_key) ?? const []).toSet();
    await p.setStringList(_key, {...alt, ...ids}.toList());
  }
}

class KommendeSeite extends StatefulWidget {
  final Datenbank db;
  const KommendeSeite({super.key, required this.db});

  @override
  State<KommendeSeite> createState() => _KommendeSeiteState();
}

class _KommendeSeiteState extends State<KommendeSeite> {
  final Set<int> _sterne = {5};
  bool _kostueme = false;
  Set<String>? _gesehen;

  @override
  void initState() {
    super.initState();
    AnkuendigungGesehen.laden().then((g) async {
      if (!mounted) return;
      setState(() => _gesehen = g);
      // Beim Verlassen gelten alle als gesehen
      await AnkuendigungGesehen.merken(widget.db.helden.where((h) => h.kommend).map((h) => h.id));
    });
  }

  String _datum(String d) {
    final x = DateTime.tryParse(d);
    if (x == null) return tx('noch ohne Termin', 'no date yet');
    const tage = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final wt = (Sprache.en ? days : tage)[x.weekday - 1];
    final rest = x.difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)).inDays;
    final bald = rest <= 0 ? tx('ab heute', 'from today') : (rest == 1 ? tx('morgen', 'tomorrow') : tx('in $rest Tagen', 'in $rest days'));
    return '$wt ${x.day.toString().padLeft(2, '0')}.${x.month.toString().padLeft(2, '0')}.${x.year} · $bald';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = kommendeHelden(widget.db, sterne: _sterne, kostueme: _kostueme);
    final gesehen = _gesehen;
    // Nach Monat gruppieren
    final gruppen = <String, List<Held>>{};
    for (final h in l) {
      final d = DateTime.tryParse(h.datum);
      final k = d == null ? '' : '${d.year}-${d.month.toString().padLeft(2, '0')}';
      gruppen.putIfAbsent(k, () => []).add(h);
    }
    const monate = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    String monat(String k) {
      if (k.isEmpty) return tx('Angekündigt, noch ohne Termin', 'Announced, no date yet');
      final j = int.parse(k.substring(0, 4)), m = int.parse(k.substring(5));
      return '${(Sprache.en ? months : monate)[m - 1]} $j';
    }

    return Scaffold(
      appBar: AppBar(title: Text(tx('Kommende Helden', 'Upcoming heroes'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Wrap(spacing: 6, runSpacing: 4, children: [
            for (final s in const [5, 4, 3])
              FilterChip(
                label: Text('$s★'),
                selected: _sterne.contains(s),
                onSelected: (an) => setState(() => an ? _sterne.add(s) : (_sterne.length > 1 ? _sterne.remove(s) : null)),
              ),
            FilterChip(
              label: Text(tx('Kostüme', 'Costumes')),
              selected: _kostueme,
              onSelected: (an) => setState(() => _kostueme = an),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text(
            tx('${l.length} Helden angekündigt. Daten werden täglich aktualisiert – Werte und Fähigkeiten können sich bis zum Erscheinen noch ändern.',
                '${l.length} heroes announced. Data updates daily – stats and skills may still change until release.'),
            style: t.textTheme.bodySmall,
          ),
        ),
        if (l.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(tx('Gerade nichts angekündigt.', 'Nothing announced right now.'), textAlign: TextAlign.center),
          ),
        for (final e in gruppen.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(monat(e.key).toUpperCase(),
                style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary, letterSpacing: 1.5)),
          ),
          for (final h in e.value) _karte(t, h, gesehen != null && !gesehen.contains(h.id)),
        ],
      ]),
    );
  }

  Widget _karte(ThemeData t, Held h, bool neu) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HeldDetail(db: widget.db, held: h))),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            HeldBild(h, groesse: 60),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(h.nameL, style: t.textTheme.titleMedium)),
                  if (neu)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: Colors.orange, borderRadius: BorderRadius.circular(6)),
                      child: Text(tx('NEU', 'NEW'), style: t.textTheme.labelSmall?.copyWith(color: Colors.black, fontWeight: FontWeight.bold)),
                    ),
                ]),
                Text(_datum(h.datum), style: t.textTheme.bodySmall?.copyWith(color: Colors.orange)),
                Text('${'★' * h.sterne} · ${elementName(h.element)} · ${h.klasseL} · ${h.tempoL}',
                    style: t.textTheme.bodySmall?.copyWith(color: elementFarbe(h.element))),
                if (h.werte.length > 2)
                  Text(tx('Angriff ${h.angriff} · Verteidigung ${h.verteidigung} · Leben ${h.leben}',
                          'Attack ${h.angriff} · defense ${h.verteidigung} · HP ${h.leben}'),
                      style: t.textTheme.bodySmall),
                if (h.spezialNameL.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(h.spezialNameL, style: t.textTheme.labelLarge),
                  Text(h.spezialL.take(3).join(' · '), style: t.textTheme.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
                ],
                if (h.unvollstaendig)
                  Text(tx('Fähigkeit im Spiel noch Platzhalter', 'Skill still a placeholder in the game'),
                      style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.error)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
