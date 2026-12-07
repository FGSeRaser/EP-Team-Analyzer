// E&P Team-Analyzer – Kriegsauswertung: eintragen (Hand, Einfügen, Screenshot), Tabelle, Erklärung
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/krieg_auswertung.dart';
import '../daten/sprache.dart';
import '../erkennung/screenshot.dart';
import 'krieg_scan_seite.dart';

String _z(double x) => x.toStringAsFixed(1).replaceAll('.', Sprache.en ? '.' : ',');

/// Erklärung der Spalten (aufklappbar)
class KriegLegende extends StatelessWidget {
  const KriegLegende({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final zeilen = [
      ('Defs', tx('So oft wurde die Verteidigung angegriffen', 'How often the defense was attacked'), ''),
      ('Defeats', tx('So oft hat die Verteidigung verloren', 'How often the defense lost'), tx('wenig = gut', 'low = good')),
      ('Defs/Defeat', tx('Angriffe, die der Gegner pro Sieg brauchte', 'Attacks the enemy needed per win'), tx('hoch = gut', 'high = good')),
      ('Point loss', tx('Punkte, die der Gegner an der Verteidigung geholt hat', 'Points the enemy scored on the defense'), tx('wenig = gut', 'low = good')),
      ('Points/Def', tx('Punkte für den Gegner pro Angriff auf dich', 'Enemy points per attack on you'), tx('niedrig = gut', 'low = good')),
      ('Points', tx('Eigene Angriffspunkte', 'Own attack points'), tx('viel = gut', 'high = good')),
      ('Points/Att', tx('Eigene Punkte pro Angriff', 'Own points per attack'), tx('hoch = gut', 'high = good')),
      ('+/-', tx('Points/Att minus Points/Def', 'Points/Att minus Points/Def'), tx('positiv = gut', 'positive = good')),
    ];
    return ExpansionTile(
      leading: const Icon(Icons.help_outline),
      title: Text(tx('Was bedeuten die Spalten?', 'What do the columns mean?')),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        for (final (k, b, g) in zeilen)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 92, child: Text(k, style: t.textTheme.labelLarge)),
              Expanded(child: Text(g.isEmpty ? b : '$b ($g)', style: t.textTheme.bodySmall)),
            ]),
          ),
      ],
    );
  }
}

/// Eine Auswertung anzeigen
class KriegDetailSeite extends StatefulWidget {
  final KriegAuswertung k;
  final String? ich;
  final String? von;
  final Future<void> Function(KriegAuswertung)? speichern;
  final Future<void> Function()? loeschen;
  final List<String> namen;
  const KriegDetailSeite({super.key, required this.k, this.ich, this.von, this.speichern, this.loeschen, this.namen = const []});

  @override
  State<KriegDetailSeite> createState() => _KriegDetailSeiteState();
}

class _KriegDetailSeiteState extends State<KriegDetailSeite> {
  late KriegAuswertung k = widget.k;
  int _spalte = 4; // Points/Def
  bool _auf = true;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final a = k.angriffe;
    final werte = <num Function(KriegSpieler)>[
      (s) => s.defs,
      (s) => s.defeats,
      (s) => s.defsProNiederlage,
      (s) => s.punkteVerloren,
      (s) => s.verlustProDef,
      (s) => s.punkte,
      (s) => s.punkteProAngriff(a),
      (s) => s.plusMinus(a),
    ];
    final liste = [...k.spieler]..sort((x, y) {
        final c = werte[_spalte](x).compareTo(werte[_spalte](y));
        return _auf ? c : -c;
      });
    final diff = k.punkteWir - k.punkteGegner;
    final titel = [k.info.datum, k.info.modus].whereType<String>().join(' · ');

    return Scaffold(
      appBar: AppBar(
        title: Text(titel.isEmpty ? tx('Krieg', 'War') : titel),
        actions: [
          IconButton(
            tooltip: tx('Zusammenfassung kopieren', 'Copy summary'),
            icon: const Icon(Icons.copy_all),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: k.bericht?.zusammenfassung() ?? k.zusammenfassung(ich: widget.ich)));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Zusammenfassung kopiert – im Chat einfügen.', 'Summary copied – paste it in the chat.'))));
              }
            },
          ),
          if (widget.speichern != null)
            IconButton(
              tooltip: tx('Bearbeiten', 'Edit'),
              icon: const Icon(Icons.edit),
              onPressed: () async {
                final neu = await Navigator.push<KriegAuswertung>(
                    context, MaterialPageRoute(builder: (_) => KriegEditorSeite(start: k, namen: widget.namen)));
                if (neu == null) return;
                neu.bericht ??= k.bericht;
                await widget.speichern!(neu);
                setState(() => k = neu);
              },
            ),
          if (widget.loeschen != null)
            IconButton(
              tooltip: tx('Löschen', 'Delete'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(tx('Auswertung löschen?', 'Delete this war?')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Abbrechen', 'Cancel'))),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Löschen', 'Delete'))),
                    ],
                  ),
                );
                if (ok != true) return;
                await widget.loeschen!();
                if (context.mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        if (k.bericht != null) ...[
          const SizedBox(height: 12),
          KriegBerichtAnsicht(
            bericht: k.bericht!,
            geaendert: widget.speichern == null
                ? null
                : () async {
                    final neu = k.bericht!.alsAuswertung(datum: k.info.datum)
                      ..info.staerkeWir = k.info.staerkeWir
                      ..info.staerkeGegner = k.info.staerkeGegner;
                    await widget.speichern!(neu);
                    if (mounted) setState(() => k = neu);
                  },
          ),
          const Divider(height: 32),
        ],
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                diff >= 0 ? tx('Vorne: +$diff Punkte', 'Ahead: +$diff points') : tx('Hinten: $diff Punkte', 'Behind: $diff points'),
                style: t.textTheme.headlineSmall?.copyWith(color: diff >= 0 ? Colors.green : Colors.redAccent),
              ),
              Text(tx('Wir ${k.punkteWir} · Gegner ${k.punkteGegner}', 'Us ${k.punkteWir} · enemy ${k.punkteGegner}')),
              const SizedBox(height: 4),
              Text(
                tx('Ø pro Angriff: wir ${_z(k.punkteProAngriff)} · Gegner auf uns ${_z(k.verlustProDef)} · ${k.defs} Angriffe auf uns, ${k.defeats} verloren',
                    'Avg per attack: us ${_z(k.punkteProAngriff)} · enemy on us ${_z(k.verlustProDef)} · ${k.defs} attacks on us, ${k.defeats} lost'),
                style: t.textTheme.bodySmall,
              ),
              if (k.info.staerkeGegner != null || k.info.staerkeWir != null)
                Text(
                  tx('Ø Teamstärke: wir ${k.info.staerkeWir ?? '–'} · Gegner ${k.info.staerkeGegner ?? '–'}',
                      'Avg team power: us ${k.info.staerkeWir ?? '–'} · enemy ${k.info.staerkeGegner ?? '–'}'),
                  style: t.textTheme.bodySmall,
                ),
              Text(tx('$a Angriffe pro Spieler', '$a attacks per player'), style: t.textTheme.bodySmall),
              if (widget.von != null) Text(tx('eingetragen von ${widget.von}', 'entered by ${widget.von}'), style: t.textTheme.bodySmall),
            ]),
          ),
        ),
        const KriegLegende(),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            sortColumnIndex: _spalte + 1,
            sortAscending: _auf,
            columnSpacing: 14,
            headingRowHeight: 40,
            dataRowMinHeight: 34,
            dataRowMaxHeight: 52,
            columns: [
              DataColumn(label: Text(tx('Name', 'Name'))),
              for (final (i, n) in const ['Defs', 'Defeats', 'Defs/Def.', 'Pt. loss', 'Pts/Def', 'Points', 'Pts/Att', '+/-'].indexed)
                DataColumn(
                  numeric: true,
                  label: Text(n),
                  onSort: (_, __) => setState(() {
                    if (_spalte == i) {
                      _auf = !_auf;
                    } else {
                      _spalte = i;
                      _auf = i == 1 || i == 3 || i == 4; // „weniger ist besser“ aufsteigend
                    }
                  }),
                ),
            ],
            rows: [
              for (final s in liste)
                DataRow(
                  color: WidgetStatePropertyAll<Color?>(
                      widget.ich != null && s.name.toLowerCase() == widget.ich!.toLowerCase() ? t.colorScheme.primary.withValues(alpha: 0.15) : null),
                  cells: [
                    DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.name, style: t.textTheme.bodyMedium),
                      if (k.bewertung(s).isNotEmpty)
                        Text(k.bewertung(s).join(' · '),
                            style: t.textTheme.labelSmall?.copyWith(
                                fontSize: 10, color: k.bewertung(s).any((x) => x.contains('verpasst') || x.contains('missed') || x.contains('leicht') || x.contains('schwach') || x.contains('weak') || x.contains('easy')) ? Colors.orange : Colors.green)),
                    ])),
                    DataCell(Text('${s.defs}')),
                    DataCell(Text('${s.defeats}')),
                    DataCell(Text(_z(s.defsProNiederlage))),
                    DataCell(Text('${s.punkteVerloren}')),
                    DataCell(Text(_z(s.verlustProDef))),
                    DataCell(Text('${s.punkte}')),
                    DataCell(Text(_z(s.punkteProAngriff(a)))),
                    DataCell(Text(_z(s.plusMinus(a)),
                        style: TextStyle(color: s.plusMinus(a) >= 0 ? Colors.green : Colors.redAccent))),
                  ],
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

/// Eintragen/Bearbeiten: von Hand, aus der Zwischenablage oder per Screenshot
class KriegEditorSeite extends StatefulWidget {
  final KriegAuswertung? start;
  final List<String> namen; // Allianz-Mitglieder als Vorschlag
  const KriegEditorSeite({super.key, this.start, this.namen = const []});

  @override
  State<KriegEditorSeite> createState() => _KriegEditorSeiteState();
}

class _Zeile {
  final name = TextEditingController();
  final defs = TextEditingController();
  final defeats = TextEditingController();
  final verlust = TextEditingController();
  final punkte = TextEditingController();
  _Zeile([KriegSpieler? s]) {
    if (s != null) {
      name.text = s.name;
      defs.text = '${s.defs}';
      defeats.text = '${s.defeats}';
      verlust.text = '${s.punkteVerloren}';
      punkte.text = '${s.punkte}';
    }
  }
  KriegSpieler? spieler() {
    final n = name.text.trim();
    if (n.isEmpty) return null;
    int z(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;
    return KriegSpieler(n, z(defs), z(defeats), z(verlust), z(punkte));
  }

  void weg() {
    for (final c in [name, defs, defeats, verlust, punkte]) {
      c.dispose();
    }
  }
}

class _KriegEditorSeiteState extends State<KriegEditorSeite> {
  final _datum = TextEditingController();
  final _modus = TextEditingController();
  final _gegner = TextEditingController();
  final _wir = TextEditingController();
  int _angriffe = 6;
  final List<_Zeile> _zeilen = [];
  bool _liest = false;

  @override
  void initState() {
    super.initState();
    final s = widget.start;
    if (s != null) {
      _uebernehmen(s);
    } else {
      angriffeProSpielerLaden().then((n) => mounted ? setState(() => _angriffe = n) : null);
      final h = DateTime.now();
      _datum.text = '${h.day.toString().padLeft(2, '0')}.${h.month.toString().padLeft(2, '0')}.${h.year % 100}';
      _modus.text = 'Rush';
      if (widget.namen.isNotEmpty) {
        _zeilen.addAll([for (final n in widget.namen) _Zeile()..name.text = n]);
      } else {
        _zeilen.addAll(List.generate(5, (_) => _Zeile()));
      }
    }
  }

  void _uebernehmen(KriegAuswertung k) {
    if (k.info.datum != null) _datum.text = k.info.datum!;
    if (k.info.modus != null) _modus.text = k.info.modus!;
    if (k.info.staerkeGegner != null) _gegner.text = '${k.info.staerkeGegner}';
    if (k.info.staerkeWir != null) _wir.text = '${k.info.staerkeWir}';
    _angriffe = k.angriffe;
    // vorhandene Zeilen mit gleichem Namen ersetzen, sonst anhängen; leere Zeilen weg
    for (final s in k.spieler) {
      final i = _zeilen.indexWhere((z) => z.name.text.trim().toLowerCase() == s.name.toLowerCase());
      if (i >= 0) {
        _zeilen[i].weg();
        _zeilen[i] = _Zeile(s);
      } else {
        _zeilen.add(_Zeile(s));
      }
    }
    _zeilen.removeWhere((z) {
      final leer = z.defs.text.isEmpty && z.punkte.text.isEmpty && z.verlust.text.isEmpty && z.name.text.trim().isEmpty;
      if (leer) z.weg();
      return leer;
    });
  }

  @override
  void dispose() {
    for (final c in [_datum, _modus, _gegner, _wir]) {
      c.dispose();
    }
    for (final z in _zeilen) {
      z.weg();
    }
    super.dispose();
  }

  void _melden(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _einfuegen() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final k = KriegAuswertung.ausText(d?.text ?? '');
    if (!mounted) return;
    if (k == null) {
      _melden(tx('In der Zwischenablage ist keine Kriegstabelle. Tabelle in Excel/Discord markieren und kopieren.',
          'No war table in the clipboard. Select the table in Excel/Discord and copy it.'));
      return;
    }
    setState(() => _uebernehmen(k));
    _melden(tx('${k.spieler.length} Spieler übernommen – bitte kurz prüfen.', '${k.spieler.length} players taken over – please check.'));
  }

  Future<void> _screenshot() async {
    final datei = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (datei == null) return;
    setState(() => _liest = true);
    try {
      final shot = await screenshotLaden(await datei.readAsBytes(), pfad: datei.path);
      final texte = await textLesen(shot);
      final text = KriegAuswertung.zeilenAusStuecken([
        for (final z in texte) (text: z.text, x: z.x0, y: (z.y0 + z.y1) / 2, h: z.y1 - z.y0),
      ]);
      final k = KriegAuswertung.ausText(text);
      if (!mounted) return;
      if (k == null) {
        _melden(tx('Auf dem Bild wurde keine Tabelle erkannt. Bild zuschneiden, damit nur die Tabelle zu sehen ist.',
            'No table found in the picture. Crop it so only the table is visible.'));
      } else {
        setState(() => _uebernehmen(k));
        _melden(tx('${k.spieler.length} Spieler erkannt – Zahlen bitte kurz prüfen.', '${k.spieler.length} players found – please check the numbers.'));
      }
    } catch (e) {
      if (mounted) _melden('$e');
    } finally {
      if (mounted) setState(() => _liest = false);
    }
  }

  void _fertig() {
    final spieler = _zeilen.map((z) => z.spieler()).whereType<KriegSpieler>().toList();
    if (spieler.isEmpty) {
      _melden(tx('Mindestens einen Spieler eintragen.', 'Enter at least one player.'));
      return;
    }
    final info = KriegInfo()
      ..datum = _datum.text.trim().isEmpty ? null : _datum.text.trim()
      ..modus = _modus.text.trim().isEmpty ? null : _modus.text.trim()
      ..staerkeGegner = int.tryParse(_gegner.text.trim())
      ..staerkeWir = int.tryParse(_wir.text.trim());
    Navigator.pop(context, KriegAuswertung(spieler, info, angriffe: _angriffe));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    InputDecoration deko(String l) => InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder());
    Widget zahl(TextEditingController c, String l) => Expanded(
          child: TextField(controller: c, keyboardType: TextInputType.number, decoration: deko(l), textAlign: TextAlign.right),
        );
    return Scaffold(
      appBar: AppBar(
        title: Text(tx('Krieg eintragen', 'Enter war')),
        actions: [TextButton(onPressed: _fertig, child: Text(tx('Speichern', 'Save')))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
        Row(children: [
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: _liest ? null : _screenshot,
              icon: _liest ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.image),
              label: Text(tx('Screenshot', 'Screenshot')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: _einfuegen,
              icon: const Icon(Icons.content_paste),
              label: Text(tx('Einfügen', 'Paste')),
            ),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            tx('Screenshot der Tabelle wählen oder die Tabelle (Excel, Discord, LINE) kopieren und „Einfügen“ tippen. Oder unten von Hand eintragen. Die Kommaspalten rechnet die App selbst.',
                'Pick a screenshot of the table or copy the table (Excel, Discord, LINE) and tap "Paste". Or fill it in below. The app calculates the decimal columns itself.'),
            style: t.textTheme.bodySmall,
          ),
        ),
        Row(children: [
          Expanded(child: TextField(controller: _datum, decoration: deko(tx('Datum', 'Date')))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _modus, decoration: deko(tx('Modus (z. B. Rush)', 'Mode (e.g. Rush)')))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          zahl(_wir, tx('Ø Stärke wir', 'Avg power us')),
          const SizedBox(width: 8),
          zahl(_gegner, tx('Ø Stärke Gegner', 'Avg power enemy')),
        ]),
        Row(children: [
          Expanded(child: Text(tx('Angriffe pro Spieler', 'Attacks per player'))),
          IconButton(
              onPressed: _angriffe > 1
                  ? () {
                      setState(() => _angriffe--);
                      angriffeProSpielerSpeichern(_angriffe);
                    }
                  : null,
              icon: const Icon(Icons.remove_circle_outline)),
          Text('$_angriffe', style: t.textTheme.titleMedium),
          IconButton(
              onPressed: _angriffe < 12
                  ? () {
                      setState(() => _angriffe++);
                      angriffeProSpielerSpeichern(_angriffe);
                    }
                  : null,
              icon: const Icon(Icons.add_circle_outline)),
        ]),
        const Divider(),
        for (final (i, z) in _zeilen.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              Row(children: [
                Expanded(child: TextField(controller: z.name, decoration: deko('${i + 1}. ${tx('Name', 'Name')}'))),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _zeilen.removeAt(i).weg()),
                ),
              ]),
              const SizedBox(height: 4),
              Row(children: [
                zahl(z.defs, 'Defs'),
                const SizedBox(width: 4),
                zahl(z.defeats, 'Defeats'),
                const SizedBox(width: 4),
                zahl(z.verlust, 'Pt. loss'),
                const SizedBox(width: 4),
                zahl(z.punkte, 'Points'),
              ]),
            ]),
          ),
        OutlinedButton.icon(
          onPressed: () => setState(() => _zeilen.add(_Zeile())),
          icon: const Icon(Icons.person_add),
          label: Text(tx('Spieler hinzufügen', 'Add player')),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _fertig,
        icon: const Icon(Icons.check),
        label: Text(tx('Speichern', 'Save')),
      ),
    );
  }
}

/// Kriegsauswertungen auf diesem Gerät speichern
class KriegSpeicher {
  static const _key = 'kriege_lokal';

  static Future<List<KriegAuswertung>> laden() async {
    final p = await SharedPreferences.getInstance();
    try {
      return [
        for (final x in jsonDecode(p.getString(_key) ?? '[]') as List)
          KriegAuswertung.ausJson(Map<String, dynamic>.from(x as Map)),
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> speichern(List<KriegAuswertung> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode([for (final k in l) k.toJson()]));
  }
}

/// Kriegsauswertung ohne Allianz (nur auf diesem Gerät)
class KriegLokalSeite extends StatefulWidget {
  const KriegLokalSeite({super.key});

  @override
  State<KriegLokalSeite> createState() => _KriegLokalSeiteState();
}

class _KriegLokalSeiteState extends State<KriegLokalSeite> {
  List<KriegAuswertung>? _l;

  @override
  void initState() {
    super.initState();
    KriegSpeicher.laden().then((l) => mounted ? setState(() => _l = l) : null);
  }

  Future<void> _sichern() => KriegSpeicher.speichern(_l!);

  @override
  Widget build(BuildContext context) {
    final l = _l;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Kriegsauswertung', 'War report'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final k = await Navigator.push<KriegAuswertung>(context, MaterialPageRoute(builder: (_) => const KriegEditorSeite()));
          if (k == null) return;
          setState(() => _l!.insert(0, k));
          await _sichern();
        },
        icon: const Icon(Icons.add),
        label: Text(tx('Krieg eintragen', 'Enter war')),
      ),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 96), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(tx('Kriegstabellen deiner Allianz auswerten – gespeichert auf diesem Gerät. „Zusammenfassung kopieren“ (oben in einer Auswertung) zum Teilen im Allianz-Chat.',
                    'Evaluate your alliance war tables – saved on this device. Use "Copy summary" (top of a report) to share it in your alliance chat.')),
              ),
              Card(
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                color: Theme.of(context).colorScheme.primaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.document_scanner_outlined),
                  title: Text(tx('Aus Spiel-Screenshots auswerten', 'Evaluate from game screenshots')),
                  subtitle: Text(tx('Angriffsverlauf + Top-Angreifer abfotografieren – Namen und Punkte werden automatisch erkannt.',
                      'Screenshot attack history + top attackers – names and points are recognized automatically.')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final k = await kriegAusScreenshots(context);
                    if (k == null) return;
                    setState(() => _l!.insert(0, k));
                    await _sichern();
                  },
                ),
              ),
              for (final (i, k) in l.indexed)
                Card(
                  margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: ListTile(
                    title: Text([k.info.datum, k.info.modus].whereType<String>().join(' · ')),
                    subtitle: Text(tx('Wir ${k.punkteWir} · Gegner ${k.punkteGegner}', 'Us ${k.punkteWir} · enemy ${k.punkteGegner}')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => KriegDetailSeite(
                          k: k,
                          speichern: (neu) async {
                            setState(() => l[i] = neu);
                            await _sichern();
                          },
                          loeschen: () async {
                            setState(() => l.removeAt(i));
                            await _sichern();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
    );
  }
}

