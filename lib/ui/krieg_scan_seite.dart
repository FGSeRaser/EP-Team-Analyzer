// E&P Team-Analyzer – Krieg aus Spiel-Screenshots (Angriffsinfos) automatisch auswerten
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/krieg_auswertung.dart';
import '../daten/krieg_verlauf.dart';
import '../daten/sprache.dart';
import '../erkennung/krieg_screenshot.dart';
import '../erkennung/screenshot.dart';

/// Gespeicherte Einstellung „Angriffe pro Spieler“ (Standard 6)
Future<int> angriffeProSpielerLaden() async => (await SharedPreferences.getInstance()).getInt('krieg_angriffe') ?? 6;
Future<void> angriffeProSpielerSpeichern(int n) async => (await SharedPreferences.getInstance()).setInt('krieg_angriffe', n);

String _datumHeute() {
  final d = DateTime.now();
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

/// Screenshots auswählen → Bericht → speichern (gibt eine KriegAuswertung zurück)
class KriegScanSeite extends StatefulWidget {
  const KriegScanSeite({super.key});

  @override
  State<KriegScanSeite> createState() => _KriegScanSeiteState();
}

class _KriegScanSeiteState extends State<KriegScanSeite> {
  final _bericht = KriegBericht();
  int _bilder = 0;
  bool _laeuft = false;
  String? _fortschritt;

  Future<void> _waehlen() async {
    final dateien = await ImagePicker().pickMultiImage();
    if (dateien.isEmpty) return;
    _bericht.angriffeProSpieler = await angriffeProSpielerLaden();
    setState(() => _laeuft = true);
    for (final (i, d) in dateien.indexed) {
      setState(() => _fortschritt = tx('Lese Bild ${i + 1} von ${dateien.length} …', 'Reading image ${i + 1} of ${dateien.length} …'));
      try {
        final shot = await screenshotLaden(await d.readAsBytes(), pfad: d.path);
        final seite = await kriegScreenshotLesen(shot);
        _bericht.hinzufuegen(seite);
        _bilder++;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Bild ${i + 1} nicht lesbar: $e', 'Image ${i + 1} not readable: $e'))));
        }
      }
    }
    _bericht.aufloesen();
    if (mounted) {
      setState(() {
        _laeuft = false;
        _fortschritt = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tx('Krieg aus Screenshots', 'War from screenshots'))),
      floatingActionButton: _bericht.leer
          ? null
          : FloatingActionButton.extended(
              onPressed: () => Navigator.pop(context, _bericht.alsAuswertung(datum: _datumHeute())),
              icon: const Icon(Icons.save),
              label: Text(tx('Speichern', 'Save')),
            ),
      body: ListView(padding: const EdgeInsets.only(bottom: 96), children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tx('So geht’s', 'How it works'), style: t.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(tx(
                  '1. Im Spiel nach dem Krieg auf das Schild-Symbol rechts → „Angriffsinfos“.\n'
                  '2. Reiter ANGRIFFSVERLAUF: Screenshot, ein Stück scrollen, Screenshot … bis zum Ende. Überlappungen sind egal.\n'
                  '3. Reiter TOP-ANGREIFER: genauso.\n'
                  '4. Hier alle Screenshots in der Reihenfolge auswählen, in der du sie gemacht hast.',
                  '1. After the war, tap the shield icon on the right → "Attack info".\n'
                  '2. ATTACK HISTORY tab: screenshot, scroll a bit, screenshot … to the end. Overlaps don’t matter.\n'
                  '3. TOP ATTACKERS tab: the same.\n'
                  '4. Select all screenshots here in the order you took them.')),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _laeuft ? null : _waehlen,
                icon: const Icon(Icons.photo_library),
                label: Text(_bilder == 0 ? tx('Screenshots auswählen', 'Select screenshots') : tx('Weitere Screenshots', 'More screenshots')),
              ),
              if (_fortschritt != null) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
                Text(_fortschritt!, style: t.textTheme.bodySmall),
              ],
            ]),
          ),
        ),
        if (_bilder > 0 && _bericht.leer)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(tx('Auf den Bildern wurde keine Angriffsliste gefunden. Sind es Screenshots der „Angriffsinfos“?',
                'No attack list found in the images. Are these screenshots of the "Attack info"?')),
          ),
        if (!_bericht.leer) KriegBerichtAnsicht(bericht: _bericht, bilder: _bilder),
      ]),
    );
  }
}

/// Ergebnis-Ansicht (auch in der gespeicherten Kriegsauswertung)
class KriegBerichtAnsicht extends StatefulWidget {
  final KriegBericht bericht;
  final int? bilder;

  /// Nach dem Bearbeiten von Namen (z. B. zum Speichern einer gespeicherten Auswertung)
  final VoidCallback? geaendert;
  const KriegBerichtAnsicht({super.key, required this.bericht, this.bilder, this.geaendert});

  @override
  State<KriegBerichtAnsicht> createState() => _KriegBerichtAnsichtState();
}

class _KriegBerichtAnsichtState extends State<KriegBerichtAnsicht> {
  bool _gegner = false;

  void _fertig() {
    setState(() {});
    widget.geaendert?.call();
  }

  /// Name antippen: umbenennen / zusammenführen, Seite wechseln, löschen
  Future<void> _bearbeiten(String name) async {
    final b = widget.bericht;
    final feld = TextEditingController(text: name);
    final andere = b.namenDerSeite(!_gegner).where((n) => n != name).toList();
    // Ähnliche Namen nach vorne (gleicher Anfang)
    final k = nameSchluessel(name);
    andere.sort((x, y) {
      int p(String n) {
        final s = nameSchluessel(n);
        return s.startsWith(k) || k.startsWith(s) ? 0 : (s.contains(k.length > 3 ? k.substring(0, 3) : k) ? 1 : 2);
      }

      final c = p(x).compareTo(p(y));
      return c != 0 ? c : x.compareTo(y);
    });
    final aktion = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(c).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tx('Spieler bearbeiten', 'Edit player'), style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: feld,
              autofocus: true,
              decoration: InputDecoration(
                labelText: tx('Name', 'Name'),
                helperText: tx('Gibt es den Namen schon, werden beide zusammengeführt.', 'If the name already exists, both are merged.'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (andere.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(tx('Zusammenführen mit …', 'Merge with …'), style: Theme.of(c).textTheme.labelLarge),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final n in andere.take(12))
                  ActionChip(
                    label: Text(n),
                    onPressed: () => setSheet(() => feld.text = n),
                  ),
              ]),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => Navigator.pop(c, 'umbenennen'),
              icon: const Icon(Icons.check),
              label: Text(tx('Übernehmen', 'Apply')),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pop(c, 'seite'),
                  icon: const Icon(Icons.swap_horiz),
                  label: Text(_gegner ? tx('Gehört zu uns', 'Belongs to us') : tx('Gehört zum Gegner', 'Belongs to enemy')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: Theme.of(c).colorScheme.error),
                  onPressed: () => Navigator.pop(c, 'loeschen'),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tx('Löschen', 'Delete')),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted || aktion == null) return;
    switch (aktion) {
      case 'umbenennen':
        if (feld.text.trim().isNotEmpty && feld.text.trim() != name) b.umbenennen(name, feld.text.trim());
      case 'seite':
        b.seiteWechseln(name);
      case 'loeschen':
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(tx('$name löschen?', 'Delete $name?')),
            content: Text(tx('Alle Angriffe und Verteidigungen dieses Namens werden entfernt. Ist es nur ein halb gelesener Name, besser „Zusammenführen“ nehmen.',
                'All attacks and defenses of this name are removed. If it is just a half-read name, better use "Merge".')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tx('Abbrechen', 'Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tx('Löschen', 'Delete'))),
            ],
          ),
        );
        if (ok != true) return;
        b.entfernen(name);
    }
    _fertig();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final b = widget.bericht;
    final liste = b.statistik(wir: !_gegner);
    final maxAngriffe = b.angriffeProSpieler;
    final pw = b.punkteWir, pg = b.punkteGegner;
    final sieg = b.ergebnis == 'sieg' || (b.ergebnis == null && pw != null && pg != null && pw > pg);

    // Höhepunkte
    final wir = b.statistik(wir: true);
    final besterSchlag = b.verlauf.where((a) => a.wir).fold<KriegAngriff?>(null, (x, a) => x == null || a.punkte > x.punkte ? a : x);
    final vert = wir.where((s) => s.verteidigt >= 2).toList()..sort((x, y) => x.abgegebenSchnitt.compareTo(y.abgegebenSchnitt));
    final fehlen = wir.where((s) => s.angriffe < maxAngriffe).toList();
    final zuviel = wir.where((s) => s.angriffe > maxAngriffe).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text('${b.allianzWir ?? tx('Wir', 'Us')}  ${pw ?? '?'} : ${pg ?? '?'}  ${b.allianzGegner ?? tx('Gegner', 'Enemy')}',
                    style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              ),
              if (b.ergebnisText != null)
                Chip(
                  label: Text(b.ergebnisText!),
                  backgroundColor: sieg ? Colors.green.withValues(alpha: 0.3) : Colors.red.withValues(alpha: 0.3),
                ),
            ]),
            Text(
              tx('${b.verlauf.length} Angriffe gelesen (${b.verlauf.where((a) => a.wir).length} von uns, ${b.verlauf.where((a) => !a.wir).length} vom Gegner)'
                  '${widget.bilder == null ? '' : ' aus ${widget.bilder} Bildern'}',
                  '${b.verlauf.length} attacks read (${b.verlauf.where((a) => a.wir).length} by us, ${b.verlauf.where((a) => !a.wir).length} by the enemy)'
                  '${widget.bilder == null ? '' : ' from ${widget.bilder} images'}'),
              style: t.textTheme.bodySmall,
            ),
            if (b.verlauf.isNotEmpty && b.top.isNotEmpty)
              Builder(builder: (_) {
                final v = b.summeVerlauf(true), tp = b.summeTop(true);
                final ok = v == tp;
                return Text(
                  tx('Kontrolle ${b.allianzWir ?? 'wir'}: Verlauf $v · Top-Liste $tp${pw == null ? '' : ' · Spielstand $pw'}${ok ? ' ✓' : ' – Abweichung: evtl. fehlt ein Screenshot oder eine Zeile wurde falsch gelesen (⚠️ in der Tabelle)'}',
                      'Check ${b.allianzWir ?? 'us'}: history $v · top list $tp${pw == null ? '' : ' · score $pw'}${ok ? ' ✓' : ' – mismatch: a screenshot may be missing or a row misread (⚠️ in the table)'}'),
                  style: t.textTheme.bodySmall?.copyWith(color: ok ? Colors.green : Colors.orange),
                );
              }),
            Row(children: [
              Expanded(child: Text(tx('Angriffe pro Spieler', 'Attacks per player'), style: t.textTheme.bodySmall)),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: maxAngriffe > 1
                    ? () {
                        b.angriffeProSpieler--;
                        angriffeProSpielerSpeichern(b.angriffeProSpieler);
                        _fertig();
                      }
                    : null,
                icon: const Icon(Icons.remove_circle_outline, size: 20),
              ),
              Text('$maxAngriffe', style: const TextStyle(fontWeight: FontWeight.bold)),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: maxAngriffe < 12
                    ? () {
                        b.angriffeProSpieler++;
                        angriffeProSpielerSpeichern(b.angriffeProSpieler);
                        _fertig();
                      }
                    : null,
                icon: const Icon(Icons.add_circle_outline, size: 20),
              ),
            ]),
            if (b.doppelteEntfernt > 0)
              Text(tx('${b.doppelteEntfernt} doppelt gelesene Angriffe entfernt (mehr als $maxAngriffe pro Spieler).', '${b.doppelteEntfernt} double-read attacks removed (more than $maxAngriffe per player).'),
                  style: t.textTheme.bodySmall),
            if (b.zusammengefuehrt > 0)
              Text(tx('${b.zusammengefuehrt} verlesene/abgeschnittene Namen automatisch zusammengeführt.', '${b.zusammengefuehrt} misread/cut-off names merged automatically.'),
                  style: t.textTheme.bodySmall),
            if (b.unsicher > 0)
              Text(tx('⚠️ ${b.unsicher} Angriffe konnten keiner Seite sicher zugeordnet werden.', '⚠️ ${b.unsicher} attacks could not be assigned to a side.'),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              if (wir.isNotEmpty) _Highlight('🏆', tx('MVP: ${wir.first.name} (${wir.first.gesamt})', 'MVP: ${wir.first.name} (${wir.first.gesamt})')),
              if (besterSchlag != null)
                _Highlight('💥', tx('Bester Treffer: ${besterSchlag.angreifer} ${besterSchlag.punkte} auf ${besterSchlag.verteidiger}',
                    'Best hit: ${besterSchlag.angreifer} ${besterSchlag.punkte} on ${besterSchlag.verteidiger}')),
              if (vert.isNotEmpty)
                _Highlight('🛡️', tx('Beste Verteidigung: ${vert.first.name} (Ø ${vert.first.abgegebenSchnitt.toStringAsFixed(0)} abgegeben)',
                    'Best defense: ${vert.first.name} (avg ${vert.first.abgegebenSchnitt.toStringAsFixed(0)} lost)')),
              if (zuviel.isNotEmpty)
                _Highlight('❗', tx('Mehr als $maxAngriffe Angriffe (doppelt gelesen?): ${zuviel.map((s) => '${s.name} (${s.angriffe})').join(', ')}',
                    'More than $maxAngriffe attacks (read twice?): ${zuviel.map((s) => '${s.name} (${s.angriffe})').join(', ')}')),
              if (fehlen.isNotEmpty && b.verlauf.isNotEmpty)
                _Highlight('⚠️', tx('Weniger als $maxAngriffe Angriffe: ${fehlen.map((s) => '${s.name} (${s.angriffe})').join(', ')}',
                    'Fewer than $maxAngriffe attacks: ${fehlen.map((s) => '${s.name} (${s.angriffe})').join(', ')}')),
            ]),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: b.zusammenfassung()));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Zusammenfassung kopiert – im Allianz-Chat einfügen.', 'Summary copied – paste it in the alliance chat.'))));
                }
              },
              icon: const Icon(Icons.copy_all),
              label: Text(tx('Zusammenfassung für den Chat kopieren', 'Copy summary for the chat')),
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(b.allianzWir ?? tx('Unsere Spieler', 'Our players'))),
            ButtonSegment(value: true, label: Text(b.allianzGegner ?? tx('Gegner', 'Enemy'))),
          ],
          selected: {_gegner},
          onSelectionChanged: (v) => setState(() => _gegner = v.first),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        child: DataTable(
          columnSpacing: 14,
          headingRowHeight: 40,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 44,
          columns: [
            DataColumn(label: Text(tx('Name', 'Name'))),
            DataColumn(numeric: true, label: Text(tx('Punkte', 'Points'))),
            DataColumn(numeric: true, label: Text(tx('Angr.', 'Att.'))),
            DataColumn(numeric: true, label: Text('Ø')),
            DataColumn(numeric: true, label: Text(tx('Bester', 'Best'))),
            DataColumn(numeric: true, label: Text(tx('0 Pkt', '0 pts'))),
            DataColumn(numeric: true, label: Text(tx('Angegriffen', 'Attacked'))),
            DataColumn(numeric: true, label: Text(tx('Ø abgegeben', 'Avg lost'))),
          ],
          rows: [
            for (final s in liste)
              DataRow(cells: [
                DataCell(onTap: () => _bearbeiten(s.name), Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(s.name, style: const TextStyle(decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted)),
                  if (s.abweichung)
                    Tooltip(
                      message: tx('Top-Liste sagt ${s.topPunkte} – evtl. fehlt ein Screenshot vom Verlauf', 'Top list says ${s.topPunkte} – a history screenshot may be missing'),
                      child: const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.warning_amber, size: 16, color: Colors.orange)),
                    ),
                ])),
                DataCell(Text('${s.gesamt}', style: const TextStyle(fontWeight: FontWeight.bold))),
                DataCell(Text(s.angriffe == 0 ? '–' : '${s.angriffe}',
                    style: TextStyle(
                        color: s.angriffe > maxAngriffe
                            ? Colors.red
                            : (!_gegner && s.angriffe < maxAngriffe && s.angriffe > 0 ? Colors.orange : null)))),
                DataCell(Text(s.angriffe == 0 ? '–' : s.schnitt.toStringAsFixed(0))),
                DataCell(Text(s.angriffe == 0 ? '–' : '${s.beste}')),
                DataCell(Text(s.angriffe == 0 ? '–' : '${s.nullRunden}')),
                DataCell(Text('${s.verteidigt}')),
                DataCell(Text(s.verteidigt == 0 ? '–' : s.abgegebenSchnitt.toStringAsFixed(0))),
              ]),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
            tx('Namen antippen zum Umbenennen, Zusammenführen (z. B. halb gelesene Namen), Seite wechseln oder Löschen. '
                'Punkte/Angr./Ø/Bester/0 Pkt: eigene Angriffe. Angegriffen/Ø abgegeben: wie oft die Verteidigung angegriffen wurde und wie viele Punkte der Gegner im Schnitt geholt hat (weniger = besser). „Punkte“ ist der offizielle Wert aus der Top-Angreifer-Liste (sonst die Summe aus dem Verlauf); ⚠️ = Verlauf ergibt eine andere Summe.',
                'Tap a name to rename, merge (e.g. half-read names), switch side or delete. '
                'Points/Att./Avg/Best/0 pts: own attacks. Attacked/Avg lost: how often the defense was attacked and how many points the enemy got on average (lower = better). "Points" is the official value from the top attackers list (otherwise the history sum); ⚠️ = history gives a different sum.'),
            style: t.textTheme.bodySmall),
      ),
    ]);
  }
}

class _Highlight extends StatelessWidget {
  final String symbol;
  final String text;
  const _Highlight(this.symbol, this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
        child: Text('$symbol $text'),
      );
}

/// Für andere Seiten: Auswertung starten und das Ergebnis zurückgeben
Future<KriegAuswertung?> kriegAusScreenshots(BuildContext context) =>
    Navigator.push<KriegAuswertung>(context, MaterialPageRoute(builder: (_) => const KriegScanSeite()));
