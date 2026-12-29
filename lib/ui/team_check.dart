// E&P Team-Analyzer – Team-Check: 5 Helden wählen, Stärken und Lücken sehen
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';

import '../daten/analyse.dart';
import '../daten/team_builder.dart';
import '../daten/truppen.dart';
import '../daten/truppen_besitz.dart';
import '../daten/datenbank.dart';
import '../daten/gegner_stand.dart';
import '../daten/kriegsregel.dart';
import '../daten/meine_teams.dart';
import '../daten/sammlung.dart';
import '../daten/sprache.dart';
import 'gegner_held_sheet.dart';
import 'held_detail.dart';
import 'helden_liste.dart';
import 'kriegsregel_wahl.dart';
import 'meine_truppen_seite.dart';
import 'sammlung_scope.dart';
import 'verteidigung_check_seite.dart' show verteidigungPruefen;
import 'widgets.dart';

class TeamCheck extends StatefulWidget {
  final Datenbank db;

  /// Optional: Team, mit dem die Seite startet (z. B. aus dem Team-Builder)
  final List<Held> start;

  /// Optional: Truppen je Held-ID (z. B. aus dem Team-Builder)
  final Map<String, EigeneTruppe> startTruppen;

  /// Gespeichertes Team, das hier bearbeitet wird (Änderungen werden dorthin gespeichert)
  final GespeichertesTeam? team;

  /// Vorschlag für den Zweck beim Speichern (z. B. aus dem Team-Builder)
  final Modus? zweck;
  const TeamCheck(
      {super.key, required this.db, this.start = const [], this.startTruppen = const {}, this.team, this.zweck});

  @override
  State<TeamCheck> createState() => _TeamCheckState();
}

class _TeamCheckState extends State<TeamCheck> {
  final List<Held?> _slots = List<Held?>.filled(5, null);
  final List<EigeneTruppe?> _truppen = List<EigeneTruppe?>.filled(5, null);

  /// Ausbau je Platz: Stufe, Level, LB, Talent, Kostüme (aus „Meine“ oder eingestellt)
  final List<GegnerStand?> _stand = List<GegnerStand?>.filled(5, null);

  /// Das gespeicherte Team, an dem gerade gearbeitet wird (null = noch nicht gespeichert)
  GespeichertesTeam? _team;
  String _gespeichert = '';

  /// Kriegs-Check: Regel, Angriff oder Verteidigung, Gegner-Tankfarbe (Angriff)
  KriegsRegel _regel = KriegsRegel.keine;
  String? _regelFarbe;
  bool _kriegVert = false;
  String? _gegnerTank;

  @override
  void initState() {
    super.initState();
    _kriegVert = (widget.team?.zweck ?? (widget.zweck == null ? null : modusZweck(widget.zweck!))) == 'verteidigung';
    kriegsRegelLaden().then((r) {
      if (mounted) {
        setState(() {
          _regel = r.$1;
          _regelFarbe = r.$2;
        });
      }
    });
    final sammlung = SammlungScope.lesen(context);
    final team = widget.team;
    if (team != null) {
      _team = team;
      for (var i = 0; i < 5; i++) {
        final h = team.helden[i] == null ? null : widget.db.nachId[team.helden[i]!];
        if (h == null) continue;
        _slots[i] = h;
        _truppen[i] = sammlung.truppen.where((x) => x.id == team.truppen[i]).firstOrNull;
        final aktuell = standAusSammlung(sammlung, widget.db, h);
        final plan = team.plan[h.id];
        // Plan nur, solange er über dem echten Stand liegt (sonst ist der Held schon weiter)
        _stand[i] = plan != null && (aktuell == null || plan.kraft(widget.db, h) > aktuell.kraft(widget.db, h)) ? plan : aktuell;
      }
      _gespeichert = _signatur();
    } else {
      for (var i = 0; i < widget.start.length && i < 5; i++) {
        _slots[i] = widget.start[i];
        _truppen[i] = widget.startTruppen[widget.start[i].id];
        _stand[i] = standAusSammlung(sammlung, widget.db, widget.start[i]);
      }
    }
  }

  String _signatur() => [
        for (var i = 0; i < 5; i++)
          '${_slots[i]?.id}|${_truppen[i]?.id}|${_stand[i] == null ? '' : standJson(_stand[i]!)}',
      ].join(';');

  bool get _ungespeichert => _team != null && _signatur() != _gespeichert;

  /// Held ist nicht in „Meine“ (geplant) oder steht hier höher als in „Meine“ (Ziel)
  String? _planText(int i) {
    final h = _slots[i];
    if (h == null) return null;
    final aktuell = standAusSammlung(SammlungScope.lesen(context), widget.db, h);
    if (aktuell == null) return tx('geplant', 'planned');
    if (_stand[i] != null && _stand[i]!.kraft(widget.db, h) > aktuell.kraft(widget.db, h) + 3) return tx('Ziel', 'goal');
    return null;
  }

  Future<bool> _speichernDialog() async {
    final sammlung = SammlungScope.lesen(context);
    final alt = _team;
    final name = TextEditingController(text: alt?.name ?? '');
    var zweck = alt?.zweck ?? modusZweck(widget.zweck ?? Modus.angriff);
    var neu = alt == null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tx('Team speichern', 'Save team')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: name,
              autofocus: alt == null,
              decoration: InputDecoration(labelText: tx('Name (z. B. Krieg Tag 1)', 'Name (e.g. War day 1)')),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final z in teamZwecke)
                ChoiceChip(label: Text(zweckName(z)), selected: zweck == z, onSelected: (_) => setD(() => zweck = z)),
            ]),
            if (alt != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: neu,
                onChanged: (v) => setD(() => neu = v ?? false),
                title: Text(tx('Als neues Team speichern', 'Save as new team')),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Abbrechen', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Speichern', 'Save'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return false;
    final plan = <String, GegnerStand>{};
    for (var i = 0; i < 5; i++) {
      final h = _slots[i];
      if (h == null || _stand[i] == null) continue;
      final aktuell = standAusSammlung(sammlung, widget.db, h);
      if (aktuell == null || standJson(aktuell).toString() != standJson(_stand[i]!).toString()) plan[h.id] = _stand[i]!.kopie();
    }
    final anzahl = sammlung.teams.where((t) => t.zweck == zweck).length;
    final t = GespeichertesTeam(
      id: neu || alt == null ? DateTime.now().microsecondsSinceEpoch.toString() : alt.id,
      name: name.text.trim().isEmpty ? '${zweckName(zweck)} ${anzahl + 1}' : name.text.trim(),
      zweck: zweck,
      helden: [for (final h in _slots) h?.id],
      truppen: [for (final tr in _truppen) tr?.id],
      plan: plan,
    );
    await sammlung.teamSpeichern(t);
    if (!mounted) return true;
    setState(() {
      _team = t;
      _gespeichert = _signatur();
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tx('Team „${t.name}“ gespeichert – Ausbau-Planer und Embleme rechnen jetzt damit.',
            'Team "${t.name}" saved – the upgrade planner and emblems now use it.'))));
    return true;
  }

  Future<void> _verlassen() async {
    final wahl = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tx('Änderungen speichern?', 'Save changes?')),
        content: Text(tx('Du hast das Team „${_team!.name}“ geändert.', 'You changed the team "${_team!.name}".')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'weg'), child: Text(tx('Verwerfen', 'Discard'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tx('Abbrechen', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ja'), child: Text(tx('Speichern', 'Save'))),
        ],
      ),
    );
    if (!mounted || wahl == null) return;
    if (wahl == 'ja' && !await _speichernDialog()) return;
    if (mounted) Navigator.pop(context);
  }

  GegnerStand _standVon(int i) => _stand[i] ?? GegnerStand.standard(_slots[i]!);
  int _kraft(int i) => _standVon(i).kraft(widget.db, _slots[i]!);

  /// Kostüm, Level, LB, Talent einstellen – optional auch in „Meine“ speichern
  Future<void> _bearbeiten(int i) async {
    final h = _slots[i];
    if (h == null) return;
    final erg = await gegnerBearbeiten(context, widget.db, h, _standVon(i), eigen: true);
    if (erg == null || !mounted) return;
    if (erg.wechseln) {
      await _waehle(i);
      return;
    }
    final neuH = erg.held ?? h;
    final st = erg.stand;
    setState(() {
      _slots[i] = neuH;
      if (st != null) _stand[i] = st;
      if (_truppen[i] != null && _truppen[i]!.farbe != neuH.element) _truppen[i] = null;
    });
    if (erg.speichern && st != null) {
      final sammlung = SammlungScope.lesen(context);
      await sammlung.kostuemeSetzen(neuH.basisId, st.kost);
      // Alte Variante entfernen, wenn das Aussehen gewechselt wurde
      for (final v in widget.db.varianten(neuH)) {
        if (v.id != neuH.id && sammlung.hat(v.id)) await sammlung.entfernen(v.id);
      }
      final alt = sammlung.besitz(neuH.id);
      await sammlung.aktualisieren(Besitz(
        id: neuH.id,
        anzahl: alt?.anzahl ?? 1,
        stufe: st.stufe,
        level: st.level,
        lb: st.lb,
        talent: st.talent,
        staerke: st.staerke,
        notiz: alt?.notiz ?? '',
      ));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tx('${neuH.nameL} unter „Meine Helden“ gespeichert', '${neuH.nameL} saved under "My heroes"'))));
      }
    }
  }

  static List<String> get _positionen => [
        tx('Flanke L', 'Flank L'),
        tx('Flügel L', 'Wing L'),
        'Tank',
        tx('Flügel R', 'Wing R'),
        tx('Flanke R', 'Flank R'),
      ];

  Future<void> _waehle(int i) async {
    final hatSammlung = SammlungScope.lesen(context).anzahlVerschiedene > 0;
    final h = await Navigator.push<Held>(
      context,
      MaterialPageRoute(
        builder: (_) => HeldenListe(db: widget.db, auswahl: true, nurMeineStart: hatSammlung),
      ),
    );
    if (h != null) {
      final st = standAusSammlung(SammlungScope.lesen(context), widget.db, h);
      setState(() {
        _slots[i] = h;
        _stand[i] = st;
        if (_truppen[i] != null && _truppen[i]!.farbe != h.element) _truppen[i] = null;
      });
      // Nicht in „Meine“? Dann gleich einstellen lassen
      if (st == null) await _bearbeiten(i);
    }
  }

  /// Truppe für Platz i auswählen (nur Truppen in der Farbe des Helden)
  Future<void> _truppeWaehlen(int i) async {
    final h = _slots[i];
    if (h == null) return;
    final sammlung = SammlungScope.lesen(context);
    final w = truppenVon(widget.db);
    final passend = sammlung.truppen.where((x) => x.farbe == h.element).toList()
      ..sort((a, b) => w.truppenWert(b, h, Modus.angriff, Analyse(widget.db).rollenWerte(h))
          .compareTo(w.truppenWert(a, h, Modus.angriff, Analyse(widget.db).rollenWerte(h))));
    final wahl = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(tx('Truppe für ${h.nameL} (${elementName(h.element)})', 'Troop for ${h.nameL} (${elementName(h.element)})'),
                style: Theme.of(ctx).textTheme.titleMedium),
          ),
          if (passend.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tx('Keine Truppe in dieser Farbe eingetragen – unter „Meine → Truppen“ hinzufügen.',
                  'No troop of this color yet – add one under "Mine → Troops".')),
            ),
          for (final tr in passend)
            ListTile(
              leading: const Icon(Icons.shield),
              title: Text('${tr.typName(w)} · Level ${tr.level}'),
              subtitle: Text([
                if (tr.manaProzent(w) > 0) 'Mana +${tr.manaProzent(w)} %',
                if (tr.kritProzent(w) > 0) '${tx('Krit', 'Crit')} ${tr.kritProzent(w)} %',
                if (tr.umgehenProzent(w) > 0) '${tx('Umgehen', 'Bypass')} ${tr.umgehenProzent(w)} %',
              ].join(' · ')),
              onTap: () => Navigator.pop(ctx, tr),
            ),
          ListTile(
            leading: const Icon(Icons.add_circle_outline),
            title: Text(tx('Neue Truppe eintragen …', 'Add a new troop …')),
            onTap: () => Navigator.pop(ctx, 'neu'),
          ),
          ListTile(
            leading: const Icon(Icons.block),
            title: Text(tx('Keine Truppe', 'No troop')),
            onTap: () => Navigator.pop(ctx, 'keine'),
          ),
        ]),
      ),
    );
    if (wahl == null || !mounted) return;
    if (wahl == 'neu') {
      final neu = await truppeBearbeiten(context, widget.db, null, farbe: h.element);
      if (neu != null && neu.farbe == h.element) setState(() => _truppen[i] = neu);
      return;
    }
    setState(() => _truppen[i] = wahl is EigeneTruppe ? wahl : null);
  }

  void _truppenAutomatisch() {
    final team = _slots.whereType<Held>().toList();
    final b = TeamBuilder(Analyse(widget.db), truppenInventar: SammlungScope.lesen(context).truppen);
    final zuteilung = b.truppenZuteilen(team, Modus.angriff);
    setState(() {
      for (var i = 0; i < 5; i++) {
        final h = _slots[i];
        _truppen[i] = h == null ? null : zuteilung[h.id];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final team = _slots.whereType<Held>().toList();
    final db = widget.db;
    final truppenMap = <String, EigeneTruppe>{
      for (var i = 0; i < 5; i++)
        if (_slots[i] != null && _truppen[i] != null) _slots[i]!.id: _truppen[i]!,
    };
    // Truppen-Fähigkeiten (Krit, Umgehen, legendäre Passive) zählen in der Analyse mit
    final bericht = Analyse(db).team(truppenVon(db).teamMitTruppen(team, truppenMap));

    // Krieg: Helden, die schon in einem anderen Kriegsteam stecken
    final sammlung = SammlungScope.of(context);
    final doppelt = <String>[];
    if (_team?.zweck == 'krieg') {
      for (final h in team) {
        final andere = sammlung.teamsMit(db, h).where((x) => x.zweck == 'krieg' && x.id != _team!.id).map((x) => x.name).toList();
        if (andere.isNotEmpty) doppelt.add('${h.nameL} (${andere.join(', ')})');
      }
    }

    return PopScope(
      canPop: !_ungespeichert,
      onPopInvokedWithResult: (weg, _) {
        if (!weg) _verlassen();
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(_team?.name ?? tx('Team-Check', 'Team check')),
        actions: [
          if (team.isNotEmpty)
            IconButton(
              tooltip: tx('Team speichern', 'Save team'),
              icon: Icon(_ungespeichert ? Icons.save_as : Icons.save),
              color: _ungespeichert ? t.colorScheme.primary : null,
              onPressed: _speichernDialog,
            ),
          if (team.isNotEmpty && SammlungScope.of(context).truppen.isNotEmpty)
            IconButton(
              tooltip: tx('Truppen automatisch verteilen', 'Assign troops automatically'),
              icon: const Icon(Icons.shield),
              onPressed: _truppenAutomatisch,
            ),
          if (team.isNotEmpty)
            IconButton(
              tooltip: tx('Leeren', 'Clear'),
              icon: const Icon(Icons.delete_sweep),
              onPressed: () => setState(() {
                _slots.fillRange(0, 5, null);
                _truppen.fillRange(0, 5, null);
                _stand.fillRange(0, 5, null);
              }),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
            child: Row(
              children: [
                for (var i = 0; i < 5; i++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _slots[i] == null ? _waehle(i) : _bearbeiten(i),
                      onLongPress: _slots[i] == null
                          ? null
                          : () => Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => HeldDetail(db: db, held: _slots[i]!)),
                              ),
                      child: Column(children: [
                        _slots[i] == null
                            ? Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: t.colorScheme.outline),
                                ),
                                child: const Icon(Icons.add),
                              )
                            : HeldBild(_slots[i]!, groesse: 58),
                        const SizedBox(height: 4),
                        Text(
                          _slots[i]?.nameL ?? _positionen[i],
                          style: t.textTheme.labelSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (_slots[i] != null) ...[
                          if (_slots[i]!.kostuemVon != null)
                            Text(_slots[i]!.kostuemL,
                                style: t.textTheme.labelSmall?.copyWith(fontSize: 9, color: t.colorScheme.primary),
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text('${_kraft(i)}', style: t.textTheme.labelSmall),
                          if (_planText(i) != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(color: Colors.orange.withAlpha(60), borderRadius: BorderRadius.circular(4)),
                              child: Text(_planText(i)!, style: t.textTheme.labelSmall?.copyWith(fontSize: 9, color: Colors.orange)),
                            ),
                          Text(
                            [
                              'Lv ${_standVon(i).level}',
                              if (_standVon(i).kurz(_slots[i]!).isNotEmpty) _standVon(i).kurz(_slots[i]!),
                            ].join(' · '),
                            style: t.textTheme.labelSmall?.copyWith(fontSize: 9),
                            maxLines: 2,
                            textAlign: TextAlign.center,
                          ),
                        ],
                        if (_slots[i] != null)
                          InkWell(
                            onTap: () => _truppeWaehlen(i),
                            child: Container(
                              margin: const EdgeInsets.only(top: 2),
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: elementFarbe(_slots[i]!.element).withAlpha(150)),
                              ),
                              child: Text(
                                _truppen[i]?.kurz(truppenVon(db)) ?? tx('+ Truppe', '+ Troop'),
                                style: t.textTheme.labelSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        if (_slots[i] != null)
                          InkWell(
                            onTap: () => setState(() {
                              _slots[i] = null;
                              _truppen[i] = null;
                              _stand[i] = null;
                            }),
                            child: const Padding(
                              padding: EdgeInsets.all(2),
                              child: Icon(Icons.close, size: 16),
                            ),
                          ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          if (doppelt.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                tx('Achtung Krieg: schon in einem anderen Kriegsteam – ${doppelt.join(', ')}',
                    'Careful (war): already in another war team – ${doppelt.join(', ')}'),
                style: TextStyle(color: t.colorScheme.error),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
                tx('Leeren Platz antippen = Held wählen (auch Helden, die du noch nicht hast – zum Planen) · Held antippen = Kostüm, Level, LB, Talent (geplanten Ausbau einstellen) · Gedrückt halten = Details',
                    'Tap empty slot = pick hero (also heroes you don\'t own yet – for planning) · Tap hero = costume, level, LB, talent (set planned upgrade) · Long press = details'),
                style: t.textTheme.bodySmall, textAlign: TextAlign.center),
          ),
          if (team.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                tx('Teamstärke: ${[for (var i = 0; i < 5; i++) if (_slots[i] != null) _kraft(i)].fold(0, (a, b) => a + b)}',
                    'Team power: ${[for (var i = 0; i < 5; i++) if (_slots[i] != null) _kraft(i)].fold(0, (a, b) => a + b)}'),
                style: t.textTheme.titleSmall,
                textAlign: TextAlign.center,
              ),
            ),
          if (team.isEmpty)
            Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                tx('Wähle bis zu 5 Helden. Die App zeigt dir, gegen welche gegnerischen Effekte dein Team gewappnet ist und wo Lücken sind.',
                    'Pick up to 5 heroes. The app shows which enemy effects your team is prepared for and where the gaps are.'),
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            Abschnitt(tx('Truppen', 'Troops'), icon: Icons.shield, kinder: [
              Text(
                tx('Tippe bei jedem Helden auf „Truppe“. Ihre Fähigkeiten (Krit, Boni umgehen, legendäre Passive, Mana) werden unten in der Analyse mitgerechnet.',
                    'Tap "Troop" for each hero. Its abilities (crit, bypass, legendary passives, mana) are included in the analysis below.'),
                style: t.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < 5; i++)
                if (_slots[i] != null) _truppenZeile(t, i, _slots[i]!, _truppen[i]),
              if (SammlungScope.of(context).truppen.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _truppenAutomatisch,
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    label: Text(tx('Automatisch verteilen', 'Assign automatically')),
                  ),
                ),
            ]),
            _kriegsCheck(t, team),
            Abschnitt(tx('Überblick', 'Overview'), icon: Icons.insights, kinder: [
              Text(tx('Kraft gesamt: ${bericht.kraft}', 'Total power: ${bericht.kraft}')),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final e in bericht.farben.entries)
                  Chip(
                    avatar: CircleAvatar(backgroundColor: elementFarbe(e.key), radius: 7),
                    label: Text('${elementName(e.key)}: ${e.value}'),
                    visualDensity: VisualDensity.compact,
                  ),
                for (final e in bericht.tempo.entries)
                  Chip(label: Text('${e.key}: ${e.value}'), visualDensity: VisualDensity.compact),
              ]),
            ]),
            Abschnitt(tx('Grundbausteine', 'Essentials'), icon: Icons.checklist, kinder: [
              for (final b in bericht.bausteine.entries)
                Row(children: [
                  Icon(b.value ? Icons.check_circle : Icons.cancel,
                      color: b.value ? Colors.green : Colors.redAccent, size: 20),
                  const SizedBox(width: 8),
                  Text(bausteinName(b.key)),
                ]),
            ]),
            if (bericht.hinweise.isNotEmpty)
              Abschnitt(tx('Hinweise', 'Hints'), icon: Icons.lightbulb, kinder: [
                for (final h in bericht.hinweise)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $h'),
                  ),
              ]),
            Abschnitt(tx('Gewappnet gegen', 'Prepared for'), icon: Icons.verified_user, kinder: [
              if (bericht.abgedeckt.isEmpty) Text(tx('Noch nichts abgedeckt.', 'Nothing covered yet.')),
              for (final e in bericht.abgedeckt.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${db.bedrohungName(e.key)}: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                    TextSpan(text: e.value.map((h) => h.nameL).join(', ')),
                  ])),
                ),
            ]),
            if (bericht.teilweise.isNotEmpty)
              Abschnitt(tx('Nur abgefedert', 'Only softened'), icon: Icons.shield_outlined, kinder: [
                for (final e in bericht.teilweise.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '${db.bedrohungName(e.key)}: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                      TextSpan(text: e.value.map((h) => h.nameL).join(', ')),
                    ])),
                  ),
                Text(tx('Kein echter Konter – der Schaden wird nur gemildert.', 'No real counter – damage is only reduced.'), style: t.textTheme.bodySmall),
              ]),
            if (bericht.luecken.isNotEmpty)
              Abschnitt(tx('Schwach gegen', 'Weak against'), icon: Icons.warning_amber, kinder: [
                for (final k in bericht.luecken)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(db.bedrohungName(k), style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(db.bedrohungTipp(k), style: t.textTheme.bodySmall),
                      if ((db.bedrohungen[k]?.counters ?? const []).isNotEmpty)
                        Text('${tx('Hilft', 'Helps')}: ${db.bedrohungen[k]!.counters.take(4).map(db.effektName).join(', ')}',
                            style: t.textTheme.bodySmall?.copyWith(color: Colors.green)),
                    ]),
                  ),
              ]),
            if (bericht.immun.isNotEmpty)
              Abschnitt(tx('Immunitäten im Team', 'Immunities in the team'), icon: Icons.health_and_safety, kinder: [
                for (final e in bericht.immun.entries)
                  Text('${db.bedrohungName(e.key)}: ${e.value.map((h) => h.nameL).join(', ')}'),
              ]),
          ],
        ],
      ),
    ),
    );
  }

  /// Kriegs-Check: passt das Team zur Kriegsregel und Tankfarbe? (Angriff oder Kriegs-Verteidigung)
  Widget _kriegsCheck(ThemeData t, List<Held> team) {
    final farbe = regelMitFarbe(_regel) ? _regelFarbe : null;
    final komplett = _slots.every((h) => h != null);
    final b = TeamBuilder(Analyse(widget.db), regel: _regel, regelFarbe: farbe, imKrieg: true);
    final bewertung = kriegsBewerten(
      b,
      _kriegVert && komplett ? _slots.whereType<Held>().toList() : team,
      verteidigung: _kriegVert && komplett,
      gegnerTank: _kriegVert ? null : _gegnerTank,
    );
    return Abschnitt(tx('Kriegs-Check', 'War check'), icon: Icons.flag, kinder: [
      KriegsRegelWahl(
        titel: false,
        regel: _regel,
        farbe: _regelFarbe,
        onChanged: (r, f) => setState(() {
          _regel = r;
          _regelFarbe = f;
        }),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 4, children: [
        ChoiceChip(
          label: Text(tx('Kriegsangriff', 'War attack')),
          selected: !_kriegVert,
          onSelected: (_) => setState(() => _kriegVert = false),
        ),
        ChoiceChip(
          label: Text(tx('Kriegs-Verteidigung', 'War defense')),
          selected: _kriegVert,
          onSelected: (_) => setState(() => _kriegVert = true),
        ),
      ]),
      if (!_kriegVert) ...[
        const SizedBox(height: 8),
        Text(tx('🎯 Gegner-Tankfarbe', '🎯 Enemy tank color'), style: t.textTheme.titleSmall),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          ChoiceChip(
            label: Text(tx('Egal', 'Any')),
            selected: _gegnerTank == null,
            onSelected: (_) => setState(() => _gegnerTank = null),
          ),
          for (final f in elementFarben.keys)
            ChoiceChip(
              avatar: CircleAvatar(backgroundColor: elementFarben[f], radius: 7),
              label: Text(elementName(f)),
              selected: _gegnerTank == f,
              onSelected: (_) => setState(() => _gegnerTank = f),
            ),
        ]),
      ] else if (!komplett)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(tx('Setz alle 5 Plätze – der Tank ist die Mitte. Dann prüft die App auch die Farbe der Angreifer.',
              'Fill all 5 slots – the tank is the center. Then the app also checks the attackers\' color.'),
              style: t.textTheme.bodySmall),
        ),
      const Divider(height: 22),
      if (_regel == KriegsRegel.keine && bewertung.hinweise.isEmpty)
        Text(tx('Wähle oben die Kriegsregel des aktuellen Kriegs – dann siehst du, welche Helden passen.',
            'Pick the current war rule above – then you see which heroes fit.'), style: t.textTheme.bodySmall),
      KriegsBewertungAnzeige(bewertung: bewertung, regel: _regel, regelFarbe: farbe),
      if (_kriegVert && komplett) ...[
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => verteidigungPruefen(context, widget.db, _slots.whereType<Held>().toList(),
                krieg: true, regel: _regel, regelFarbe: farbe),
            icon: const Icon(Icons.shield),
            label: Text(tx('Kriegs-Verteidigung im Simulator prüfen', 'Check war defense in the simulator')),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => verteidigungPruefen(context, widget.db, _slots.whereType<Held>().toList()),
            icon: const Icon(Icons.bolt),
            label: Text(tx('Als Überfall-Verteidigung prüfen', 'Check as raid defense')),
          ),
        ),
      ],
    ]);
  }

  Widget _truppenZeile(ThemeData t, int platz, Held h, EigeneTruppe? tr) {
    final w = truppenVon(widget.db);
    final effekte = tr == null ? null : w.truppenEffekte(tr, h);
    final ohne = w.steine(h, 0);
    final mit = tr == null ? null : w.steine(h, tr.manaProzent(w));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        HeldBild(h, groesse: 40),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(h.nameL, style: t.textTheme.titleSmall),
            Text(tr == null ? tx('Keine Truppe', 'No troop') : '${tr.typName(w)} · Level ${tr.level}'),
            if (effekte != null && effekte.texte.isNotEmpty)
              Text(effekte.texte.join(' · '), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary)),
            if (ohne != null && mit != null && mit != ohne)
              Text(tx('$ohne → $mit Steine bis zur Spezialfähigkeit', '$ohne → $mit tiles to the special'),
                  style: t.textTheme.bodySmall?.copyWith(color: Colors.green)),
          ]),
        ),
        OutlinedButton(
          onPressed: () => _truppeWaehlen(platz),
          child: Text(tr == null ? tx('Truppe', 'Troop') : tx('Ändern', 'Change')),
        ),
      ]),
    );
  }
}
