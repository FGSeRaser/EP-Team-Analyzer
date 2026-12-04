// E&P Team-Analyzer – Allianz: per Code/QR beitreten, Chat, Kriege, Mitglieder
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../daten/allianz_netz.dart';
import '../daten/benachrichtigung.dart';
import '../daten/krieg_auswertung.dart';
import '../daten/sprache.dart';
import 'krieg_seite.dart';

final _netz = AllianzNetz.i;

class AllianzSeite extends StatefulWidget {
  const AllianzSeite({super.key});

  @override
  State<AllianzSeite> createState() => _AllianzSeiteState();
}

class _AllianzSeiteState extends State<AllianzSeite> {
  bool _laedt = true;
  AllianzInfo? _info;
  String? _fehler;

  @override
  void initState() {
    super.initState();
    _neu();
  }

  Future<void> _neu() async {
    setState(() {
      _laedt = true;
      _fehler = null;
    });
    try {
      await _netz.laden();
      _info = _netz.angemeldet ? await _netz.info() : null;
    } catch (e) {
      _fehler = '$e';
    }
    if (mounted) setState(() => _laedt = false);
  }

  void _melden(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _tun(Future<void> Function() f) async {
    try {
      await f();
      await _neu();
    } catch (e) {
      if (mounted) _melden('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_laedt) {
      return Scaffold(appBar: AppBar(title: Text(tx('Allianz', 'Alliance'))), body: const Center(child: CircularProgressIndicator()));
    }
    final info = _info;
    if (info == null) {
      return Scaffold(
        appBar: AppBar(title: Text(tx('Allianz', 'Alliance'))),
        body: _Start(fehler: _fehler, neu: _neu, tun: _tun),
      );
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(info.name),
          bottom: TabBar(tabs: [
            Tab(icon: const Icon(Icons.chat_bubble_outline), text: tx('Chat', 'Chat')),
            Tab(icon: const Icon(Icons.shield_outlined), text: tx('Krieg', 'War')),
            Tab(icon: const Icon(Icons.group_outlined), text: tx('Mitglieder', 'Members')),
          ]),
        ),
        body: TabBarView(children: [
          _Chat(info: info),
          KriegListe(info: info),
          _Mitglieder(info: info, tun: _tun, neu: _neu),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Noch in keiner Allianz: Name, Gründen, Beitreten (Code oder QR)
// ---------------------------------------------------------------------------

class _Start extends StatefulWidget {
  final String? fehler;
  final Future<void> Function() neu;
  final Future<void> Function(Future<void> Function()) tun;
  const _Start({required this.fehler, required this.neu, required this.tun});

  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  late final _name = TextEditingController(text: _netz.name);
  final _code = TextEditingController();
  final _allianz = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _allianz.dispose();
    super.dispose();
  }

  Future<void> _nameSichern() async {
    if (_name.text.trim().length < 2) throw AllianzFehler(tx('Bitte deinen Spielernamen aus E&P eintragen.', 'Please enter your E&P player name.'));
    if (!_netz.angemeldet || _netz.name != _name.text.trim()) await _netz.anmelden(_name.text);
  }

  Future<void> _beitreten(String roh) async {
    final c = codeAus(roh);
    if (c == null) throw AllianzFehler(tx('Der Code hat 8 Zeichen (Buchstaben und Zahlen).', 'The code has 8 characters (letters and digits).'));
    await _nameSichern();
    final n = await _netz.beitreten(c);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Willkommen bei $n!', 'Welcome to $n!'))));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(
        tx('Hier trifft sich deine Allianz: Chat, Kriegsauswertungen und Mitglieder an einem Ort – für jede Allianz, kostenlos.',
            'Your alliance in one place: chat, war reports and members – for every alliance, free.'),
      ),
      if (widget.fehler != null) ...[
        const SizedBox(height: 8),
        Text(widget.fehler!, style: TextStyle(color: t.colorScheme.error)),
        TextButton(onPressed: widget.neu, child: Text(tx('Nochmal versuchen', 'Try again'))),
      ],
      const SizedBox(height: 16),
      TextField(
        controller: _name,
        decoration: InputDecoration(
          labelText: tx('Dein Spielername (wie in E&P)', 'Your player name (as in E&P)'),
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 24),
      Text(tx('Einer Allianz beitreten', 'Join an alliance'), style: t.textTheme.titleMedium),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(labelText: tx('8-stelliger Code', '8-character code'), border: const OutlineInputBorder()),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: () => widget.tun(() => _beitreten(_code.text)), child: Text(tx('Beitreten', 'Join'))),
      ]),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () async {
          final roh = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const _QrScanner()));
          if (roh != null) await widget.tun(() => _beitreten(roh));
        },
        icon: const Icon(Icons.qr_code_scanner),
        label: Text(tx('QR-Code scannen', 'Scan QR code')),
      ),
      const SizedBox(height: 28),
      Text(tx('Neue Allianz anlegen', 'Create a new alliance'), style: t.textTheme.titleMedium),
      Text(tx('Du wirst Anführer und bekommst einen Code + QR-Code für deine Mitglieder.', 'You become leader and get a code + QR code for your members.'),
          style: t.textTheme.bodySmall),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _allianz,
            decoration: InputDecoration(labelText: tx('Name der Allianz', 'Alliance name'), border: const OutlineInputBorder()),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(
          onPressed: () => widget.tun(() async {
            await _nameSichern();
            await _netz.gruenden(_allianz.text);
          }),
          child: Text(tx('Anlegen', 'Create')),
        ),
      ]),
    ]);
  }
}

class _QrScanner extends StatefulWidget {
  const _QrScanner();

  @override
  State<_QrScanner> createState() => _QrScannerState();
}

class _QrScannerState extends State<_QrScanner> {
  bool _fertig = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tx('Allianz-QR-Code scannen', 'Scan alliance QR code'))),
        body: MobileScanner(
          onDetect: (cap) {
            if (_fertig) return;
            for (final b in cap.barcodes) {
              final v = b.rawValue;
              if (v != null && codeAus(v) != null) {
                _fertig = true;
                Navigator.pop(context, v);
                return;
              }
            }
          },
        ),
      );
}

// ---------------------------------------------------------------------------
// Chat
// ---------------------------------------------------------------------------

class _Chat extends StatefulWidget {
  final AllianzInfo info;
  const _Chat({required this.info});

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final List<ChatNachricht> _nachrichten = [];
  final _text = TextEditingController();
  Timer? _timer;
  bool _sendet = false;
  String? _fehler;

  @override
  void initState() {
    super.initState();
    _holen();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _holen());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _holen() async {
    try {
      final neu = await _netz.lesen(_nachrichten.isEmpty ? 0 : _nachrichten.last.id);
      if (!mounted) return;
      if (neu.isNotEmpty || _fehler != null) {
        setState(() {
          _nachrichten.addAll(neu.where((n) => _nachrichten.every((m) => m.id != n.id)));
          _fehler = null;
        });
        if (_nachrichten.isNotEmpty) ChatWaechter.gelesenBis(_nachrichten.last.id);
      }
    } catch (e) {
      if (mounted && _fehler == null) setState(() => _fehler = '$e');
    }
  }

  Future<void> _senden() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sendet) return;
    setState(() => _sendet = true);
    try {
      await _netz.senden(t);
      _text.clear();
      await _holen();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    if (mounted) setState(() => _sendet = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final liste = _nachrichten.reversed.toList();
    return Column(children: [
      if (_fehler != null)
        Container(
          width: double.infinity,
          color: t.colorScheme.errorContainer,
          padding: const EdgeInsets.all(8),
          child: Text(_fehler!, style: TextStyle(color: t.colorScheme.onErrorContainer)),
        ),
      Expanded(
        child: liste.isEmpty
            ? Center(child: Text(tx('Noch keine Nachrichten – schreib die erste!', 'No messages yet – write the first one!')))
            : ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(8),
                itemCount: liste.length,
                itemBuilder: (_, i) {
                  final n = liste[i];
                  final ich = n.von == _netz.id;
                  final h = n.zeit;
                  final zeit = '${h.day}.${h.month}. ${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';
                  return Align(
                    alignment: ich ? Alignment.centerRight : Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
                      child: Card(
                        color: ich ? t.colorScheme.primaryContainer : null,
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        child: InkWell(
                          onLongPress: () {
                            Clipboard.setData(ClipboardData(text: n.text));
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Kopiert', 'Copied'))));
                          },
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              if (!ich)
                                Text(n.name, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.primary)),
                              SelectableText(n.text),
                              Align(alignment: Alignment.centerRight, child: Text(zeit, style: t.textTheme.labelSmall?.copyWith(fontSize: 10))),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: tx('Nachricht an die Allianz', 'Message to the alliance'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              onPressed: _sendet ? null : _senden,
              icon: _sendet ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
            ),
          ]),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Kriege (Allianz)
// ---------------------------------------------------------------------------

class KriegListe extends StatefulWidget {
  final AllianzInfo info;
  const KriegListe({super.key, required this.info});

  @override
  State<KriegListe> createState() => _KriegListeState();
}

class _KriegListeState extends State<KriegListe> {
  List<GespeicherterKrieg>? _kriege;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden() async {
    try {
      final k = await _netz.kriege();
      if (mounted) setState(() {
        _kriege = k;
        _offline = false;
      });
    } catch (_) {
      final k = await _netz.kriegeAusCache();
      if (mounted) setState(() {
        _kriege = k;
        _offline = true;
      });
    }
  }

  List<String> get _namen => [for (final m in widget.info.mitglieder) m.name];

  Future<void> _neu() async {
    final k = await Navigator.push<KriegAuswertung>(
        context, MaterialPageRoute(builder: (_) => KriegEditorSeite(namen: _namen)));
    if (k == null) return;
    try {
      await _netz.kriegSpeichern(null, k);
      await _laden();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = _kriege;
    return Scaffold(
      floatingActionButton: widget.info.darfEintragen
          ? FloatingActionButton.extended(onPressed: _neu, icon: const Icon(Icons.add), label: Text(tx('Krieg eintragen', 'Enter war')))
          : null,
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _laden,
              child: ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 96), children: [
                if (_offline)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text(tx('Offline – gespeicherter Stand.', 'Offline – saved data.'), style: TextStyle(color: t.colorScheme.error)),
                  ),
                if (l.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      widget.info.darfEintragen
                          ? tx('Noch keine Kriege. Tipp auf „Krieg eintragen“ – per Screenshot, Einfügen oder von Hand.',
                              'No wars yet. Tap "Enter war" – by screenshot, paste or by hand.')
                          : tx('Noch keine Kriege. Anführer und Vize können sie eintragen.', 'No wars yet. Leader and co-leaders can enter them.'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final g in l) _karte(t, g),
              ]),
            ),
    );
  }

  Widget _karte(ThemeData t, GespeicherterKrieg g) {
    final k = g.auswertung;
    final diff = k.punkteWir - k.punkteGegner;
    final ich = k.spieler.where((s) => s.name.toLowerCase() == _netz.name.toLowerCase()).firstOrNull;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: ListTile(
        leading: Icon(diff >= 0 ? Icons.emoji_events : Icons.trending_down, color: diff >= 0 ? Colors.amber : Colors.redAccent),
        title: Text([k.info.datum, k.info.modus].whereType<String>().join(' · ')),
        subtitle: Text([
          tx('Wir ${k.punkteWir} · Gegner ${k.punkteGegner}', 'Us ${k.punkteWir} · enemy ${k.punkteGegner}'),
          if (ich != null)
            tx('Du: ${ich.punkte} Punkte, +/- ${ich.plusMinus(k.angriffe).toStringAsFixed(1)}',
                'You: ${ich.punkte} points, +/- ${ich.plusMinus(k.angriffe).toStringAsFixed(1)}'),
        ].join('\n')),
        isThreeLine: ich != null,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => KriegDetailSeite(
              k: k,
              ich: _netz.name,
              von: g.von,
              namen: _namen,
              speichern: widget.info.darfEintragen && g.id != null
                  ? (neu) async {
                      await _netz.kriegSpeichern(g.id, neu);
                      await _laden();
                    }
                  : null,
              loeschen: widget.info.darfEintragen && g.id != null
                  ? () async {
                      await _netz.kriegLoeschen(g.id!);
                      await _laden();
                    }
                  : null,
            ),
          ),
        ),
      ),
    );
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
    _netz.lokaleKriege().then((l) => mounted ? setState(() => _l = l) : null);
  }

  Future<void> _sichern() => _netz.lokaleKriegeSpeichern(_l!);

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
                child: Text(tx('Nur auf diesem Gerät gespeichert. In einer Allianz (Zentrale → Allianz) sehen alle Mitglieder die Auswertungen.',
                    'Saved on this device only. In an alliance (Hub → Alliance) all members see the reports.')),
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

// ---------------------------------------------------------------------------
// Mitglieder, Code und QR
// ---------------------------------------------------------------------------

class _Mitglieder extends StatelessWidget {
  final AllianzInfo info;
  final Future<void> Function(Future<void> Function()) tun;
  final Future<void> Function() neu;
  const _Mitglieder({required this.info, required this.tun, required this.neu});

  String _rang(String r) => switch (r) {
        'anfuehrer' => tx('Anführer', 'Leader'),
        'vize' => tx('Vize', 'Co-leader'),
        _ => tx('Mitglied', 'Member'),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final code = '${info.code.substring(0, 4)}-${info.code.substring(4)}';
    return RefreshIndicator(
      onRefresh: neu,
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Text(tx('Neue Mitglieder einladen', 'Invite new members'), style: t.textTheme.titleMedium),
              const SizedBox(height: 10),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(8),
                child: QrImageView(data: qrInhalt(info.code), size: 180, backgroundColor: Colors.white),
              ),
              const SizedBox(height: 10),
              SelectableText(code, style: t.textTheme.headlineSmall?.copyWith(fontFamily: 'monospace', letterSpacing: 3)),
              Text(tx('In der App unter Zentrale → Allianz scannen oder den Code eintippen.', 'Scan in the app under Hub → Alliance or type the code.'),
                  style: t.textTheme.bodySmall, textAlign: TextAlign.center),
              Wrap(spacing: 8, children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(
                        text: tx('Komm in unsere Allianz „${info.name}“ im E&P Team-Analyzer! Code: $code',
                            'Join our alliance "${info.name}" in E&P Team-Analyzer! Code: $code')));
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('Einladung kopiert', 'Invite copied'))));
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(tx('Einladung kopieren', 'Copy invite')),
                ),
                if (info.istAnfuehrer)
                  TextButton.icon(
                    onPressed: () => tun(() async => _netz.codeNeu()),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(tx('Neuer Code', 'New code')),
                  ),
              ]),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(tx('${info.mitglieder.length} Mitglieder', '${info.mitglieder.length} members'), style: t.textTheme.titleMedium),
        ),
        for (final m in info.mitglieder)
          ListTile(
            leading: CircleAvatar(child: Text(m.name.isEmpty ? '?' : m.name[0].toUpperCase())),
            title: Text(m.name + (m.id == _netz.id ? tx(' (du)', ' (you)') : '')),
            subtitle: Text(_rang(m.rang)),
            trailing: info.istAnfuehrer && m.id != _netz.id
                ? PopupMenuButton<String>(
                    onSelected: (r) => tun(() => _netz.rangSetzen(m.id, r)),
                    itemBuilder: (_) => [
                      if (m.rang != 'vize') PopupMenuItem(value: 'vize', child: Text(tx('Zum Vize machen', 'Make co-leader'))),
                      if (m.rang == 'vize') PopupMenuItem(value: 'mitglied', child: Text(tx('Zum Mitglied machen', 'Make member'))),
                      PopupMenuItem(value: 'anfuehrer', child: Text(tx('Anführer übergeben', 'Hand over leadership'))),
                      PopupMenuItem(value: 'raus', child: Text(tx('Aus der Allianz entfernen', 'Remove from alliance'))),
                    ],
                  )
                : null,
          ),
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(tx('Allianz verlassen?', 'Leave alliance?')),
                  content: Text(info.istAnfuehrer
                      ? tx('Du bist Anführer – die Rolle geht an einen Vize oder das älteste Mitglied.', 'You are leader – the role goes to a co-leader or the oldest member.')
                      : tx('Du kannst später mit dem Code wieder beitreten.', 'You can rejoin later with the code.')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Abbrechen', 'Cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Verlassen', 'Leave'))),
                  ],
                ),
              );
              if (ok == true) await tun(_netz.verlassen);
            },
            icon: const Icon(Icons.logout),
            label: Text(tx('Allianz verlassen', 'Leave alliance')),
          ),
        ),
      ]),
    );
  }
}
