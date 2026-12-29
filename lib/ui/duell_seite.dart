// E&P Team-Analyzer – Kampfsimulator: dein Team gegen ein Gegnerteam, viele Kämpfe durchgespielt
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../daten/kriegsregel.dart';
import '../daten/ausbau.dart';
import '../daten/datenbank.dart';
import '../daten/gegner_stand.dart';
import '../daten/sammlung.dart';
import '../daten/sprache.dart';
import '../daten/talente.dart';
import '../daten/team_builder.dart';
import '../sim/abgleich.dart';
import '../sim/duell.dart';
import '../sim/kampf.dart';
import '../sim/sim_aufbau.dart';
import 'gegner_held_sheet.dart';
import 'helden_liste.dart';
import 'kriegsregel_wahl.dart';
import 'sammlung_scope.dart';
import 'widgets.dart';

class DuellSeite extends StatefulWidget {
  final Datenbank db;
  final List<Held?>? meins;
  final List<Held?>? gegner;
  final Map<int, GegnerStand>? gegnerStand;
  final bool verteidigt;

  /// Allianzkrieg: Kriegsregel, die im Kampf gilt
  final KriegsRegel regel;
  final String? regelFarbe;
  const DuellSeite(
      {super.key,
      required this.db,
      this.meins,
      this.gegner,
      this.gegnerStand,
      this.verteidigt = false,
      this.regel = KriegsRegel.keine,
      this.regelFarbe});

  @override
  State<DuellSeite> createState() => _DuellSeiteState();
}

class _DuellSeiteState extends State<DuellSeite> {
  late final List<Held?> _meins = List<Held?>.generate(5, (i) => i < (widget.meins?.length ?? 0) ? widget.meins![i] : null);
  late final List<Held?> _gegner = List<Held?>.generate(5, (i) => i < (widget.gegner?.length ?? 0) ? widget.gegner![i] : null);
  late final Map<int, GegnerStand> _stand = {...?widget.gegnerStand};
  late KriegsRegel _regel = widget.regel;
  late String? _regelFarbe = widget.regelFarbe;

  /// Eigene Helden: Ausbau für die Simulation geändert (Level, Limit Break, Talente, Kostüme)
  final Map<int, GegnerStand> _eigenStand = {};

  GegnerStand _eigenStandVon(int i) {
    final h = _meins[i]!;
    return _eigenStand[i] ?? standAusBesitz(SammlungScope.lesen(context), widget.db, h) ?? GegnerStand.standard(h);
  }

  Future<void> _eigenBearbeiten(int i) async {
    final h = _meins[i];
    if (h == null) return;
    final erg = await gegnerBearbeiten(context, widget.db, h, _eigenStandVon(i), eigen: true);
    if (erg == null || !mounted) return;
    if (erg.wechseln) {
      await _waehle(true, i);
      return;
    }
    final neuH = erg.held ?? h;
    final st = erg.stand;
    setState(() {
      _meins[i] = neuH;
      if (st != null) _eigenStand[i] = st;
      _erg = null;
    });
    if (erg.speichern && st != null) {
      final sammlung = SammlungScope.lesen(context);
      await sammlung.kostuemeSetzen(neuH.basisId, st.kost);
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

  /// Eigenen Helden mit dem eingestellten Ausbau rechnen (Truppe bleibt)
  SimEinheit _mitStand(SimEinheit e, GegnerStand? st) {
    if (st == null) return e;
    final s = simGegnerStand(e.held, st);
    final w = s.staerke == null ? mitTalentWerten(e.held, s.talent, s.werte(widget.db, e.held)) : s.werte(widget.db, e.held);
    return SimEinheit(e.held, w.angriff.toDouble(), w.verteidigung.toDouble(), w.leben.toDouble(),
        talent: s.talent, truppe: e.truppe, aether: s.lb >= 1);
  }

  /// false: du greifst an (Raid/Krieg); true: dein Team verteidigt gegen das andere Team
  late bool _meinTeamVerteidigt = widget.verteidigt;
  int _kaempfe = 300;
  bool _laeuft = false;
  DuellErgebnis? _erg;
  String? _fehler;

  // Für den Abgleich mit echten Kämpfen
  List<AbgleichEintrag> _abgleich = const [];
  int _eingetragen = 0;
  List<String> _simMeins = const [], _simGegner = const [];
  bool _simVerteidigt = false;

  @override
  void initState() {
    super.initState();
    Abgleich.laden().then((l) {
      if (mounted) setState(() => _abgleich = l);
    });
  }

  Future<void> _eintragen(String ergebnis) async {
    final erg = _erg;
    if (erg == null) return;
    final chance = ((_simVerteidigt ? 1 - erg.siegChance : erg.siegChance) * 100).round();
    await Abgleich.dazu(AbgleichEintrag(DateTime.now(), chance, ergebnis, _simVerteidigt, _simMeins, _simGegner));
    final l = await Abgleich.laden();
    if (!mounted) return;
    setState(() {
      _abgleich = l;
      _eingetragen++;
    });
  }

  static List<String> get _pos => [
        tx('Flanke', 'Flank'),
        tx('Flügel', 'Wing'),
        'Tank',
        tx('Flügel', 'Wing'),
        tx('Flanke', 'Flank'),
      ];

  Future<void> _waehle(bool mein, int i) async {
    final h = await Navigator.push<Held>(
      context,
      MaterialPageRoute(
          builder: (_) => HeldenListe(
              db: widget.db,
              auswahl: true,
              nurMeineStart: mein,
              titel: mein ? tx('Dein Held', 'Your hero') : tx('Gegner wählen', 'Pick enemy'))),
    );
    if (h == null) return;
    setState(() {
      (mein ? _meins : _gegner)[i] = h;
      (mein ? _eigenStand : _stand).remove(i);
      _erg = null;
    });
  }

  Future<void> _gegnerBearbeiten(int i) async {
    final h = _gegner[i];
    if (h == null) return;
    final erg = await gegnerBearbeiten(context, widget.db, h, _stand[i] ?? GegnerStand.standard(h));
    if (erg == null || !mounted) return;
    if (erg.wechseln) {
      await _waehle(false, i);
      return;
    }
    setState(() {
      if (erg.held != null) _gegner[i] = erg.held;
      if (erg.stand != null) _stand[i] = erg.stand!;
      _erg = null;
    });
  }

  Future<void> _rechnen() async {
    final meine = _meins.whereType<Held>().toList();
    final gegner = [
      for (var i = 0; i < 5; i++)
        if (_gegner[i] != null) (i, _gegner[i]!)
    ];
    if (meine.isEmpty || gegner.isEmpty) {
      setState(() => _fehler = tx('Wähle auf beiden Seiten mindestens einen Helden.', 'Pick at least one hero on each side.'));
      return;
    }
    setState(() {
      _laeuft = true;
      _fehler = null;
    });
    try {
      final sammlung = SammlungScope.lesen(context);
      final db = widget.db;
      final roh = eigeneEinheiten(db, sammlung, meine, modus: _meinTeamVerteidigt ? Modus.verteidigung : Modus.angriff);
      final plaetze = [for (var i = 0; i < 5; i++) if (_meins[i] != null) i];
      final eigen = [for (var j = 0; j < roh.length; j++) _mitStand(roh[j], _eigenStand[plaetze[j]])];
      final fremd = [for (final g in gegner) gegnerEinheit(db, g.$2, _stand[g.$1])];
      final famEigen = familienWerte(db, meine);
      final famFremd = familienWerte(db, gegner.map((g) => g.$2).toList());
      final erg = _meinTeamVerteidigt
          ? await duellRechnen(fremd, eigen,
              kaempfe: _kaempfe, famA: famFremd, famV: famEigen, regel: _regel, regelFarbe: _regelFarbe)
          : await duellRechnen(eigen, fremd,
              kaempfe: _kaempfe, famA: famEigen, famV: famFremd, regel: _regel, regelFarbe: _regelFarbe);
      if (mounted) {
        setState(() {
          _erg = erg;
          _eingetragen = 0;
          _simMeins = meine.map((h) => h.nameL).toList();
          _simGegner = gegner.map((g) => g.$2.nameL).toList();
          _simVerteidigt = _meinTeamVerteidigt;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _fehler = tx('Simulation fehlgeschlagen: $e', 'Simulation failed: $e'));
    }
    if (mounted) setState(() => _laeuft = false);
  }

  String _eigenKurz(int i) {
    final h = _meins[i]!;
    final st = _eigenStandVon(i);
    final k = st.kurz(h);
    final lv = 'Lv ${st.level}';
    return _eigenStand.containsKey(i) ? '$lv ${k.isEmpty ? '' : '· $k'} ✎' : (k.isEmpty ? lv : '$lv · $k');
  }

  Widget _reihe(bool mein) {
    final liste = mein ? _meins : _gegner;
    final t = Theme.of(context);
    return Row(children: [
      for (var i = 0; i < 5; i++)
        Expanded(
          child: InkWell(
            onTap: () => liste[i] == null
                ? _waehle(mein, i)
                : (mein ? _eigenBearbeiten(i) : _gegnerBearbeiten(i)),
            onLongPress: liste[i] == null
                ? null
                : () => setState(() {
                      liste[i] = null;
                      (mein ? _eigenStand : _stand).remove(i);
                      _erg = null;
                    }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                if (liste[i] != null)
                  HeldBild(liste[i]!, groesse: 52)
                else
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9), border: Border.all(color: t.colorScheme.outline)),
                    child: const Icon(Icons.add),
                  ),
                const SizedBox(height: 4),
                Text(liste[i]?.nameL ?? _pos[i],
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelSmall, textAlign: TextAlign.center),
                if (mein && liste[i] != null)
                  Text(_eigenKurz(i), style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary)),
                if (!mein && liste[i] != null)
                  Text(_stand[i] == null ? tx('Standard', 'default') : simGegnerStand(liste[i]!, _stand[i]).kurz(liste[i]!),
                      style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary)),
              ]),
            ),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final erg = _erg;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Kampfsimulator', 'Battle simulator'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Abschnitt(
            _meinTeamVerteidigt ? tx('Angreifer', 'Attacker') : tx('Dein Team (greift an)', 'Your team (attacks)'),
            icon: Icons.shield_moon,
            kinder: [
              _meinTeamVerteidigt ? _reihe(false) : _reihe(true),
              const SizedBox(height: 6),
              Text(
                  _meinTeamVerteidigt
                      ? tx('Antippen: Held wählen bzw. Ausbau einstellen · gedrückt halten: entfernen',
                          'Tap: pick hero or set build · long press: remove')
                      : tx('Antippen: Level, Limit Break, Talente und Kostüme einstellen (auch dauerhaft speicherbar) · leerer Platz: Held wählen · gedrückt halten: entfernen. '
                              'Ohne Änderung kommen Werte, Embleme und Truppen aus deiner Sammlung.',
                          'Tap: set level, limit break, talents and costumes (can be saved) · empty slot: pick hero · long press: remove. '
                              'Unchanged, stats, emblems and troops come from your collection.'),
                  style: t.textTheme.bodySmall),
            ],
          ),
          Abschnitt(
            _meinTeamVerteidigt ? tx('Dein Team (verteidigt)', 'Your team (defends)') : tx('Gegner (Verteidigung)', 'Enemy (defense)'),
            icon: Icons.castle,
            kinder: [
              _meinTeamVerteidigt ? _reihe(true) : _reihe(false),
              const SizedBox(height: 6),
              Text(
                  tx('Aufstellung von links nach rechts: Flanke, Flügel, Tank, Flügel, Flanke. Beim Gegner Antippen = Level, Limit Break und Embleme einstellen.',
                      'Formation left to right: flank, wing, tank, wing, flank. Tap an enemy to set level, limit break and emblems.'),
                  style: t.textTheme.bodySmall),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _meinTeamVerteidigt,
                onChanged: (v) => setState(() {
                  _meinTeamVerteidigt = v;
                  _erg = null;
                }),
                title: Text(tx('Mein Team verteidigt', 'My team defends')),
                subtitle: Text(tx('Testet deine Verteidigung: das andere Team greift an.',
                    'Tests your defense: the other team attacks.')),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                leading: const Icon(Icons.flag),
                title: Text(_regel == KriegsRegel.keine
                    ? tx('Kriegsregel: keine (Überfall)', 'War rule: none (raid)')
                    : tx('Kriegsregel: ${regelName(_regel)}', 'War rule: ${regelName(_regel)}')),
                children: [
                  KriegsRegelWahl(
                    titel: false,
                    regel: _regel,
                    farbe: _regelFarbe,
                    onChanged: (r, f) => setState(() {
                      _regel = r;
                      _regelFarbe = f;
                      _erg = null;
                    }),
                  ),
                ],
              ),
              Row(children: [
                Text(tx('Kämpfe:', 'Fights:')),
                const SizedBox(width: 8),
                for (final n in const [100, 300, 1000])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('$n'),
                      selected: _kaempfe == n,
                      onSelected: (_) => setState(() => _kaempfe = n),
                    ),
                  ),
              ]),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _laeuft ? null : _rechnen,
                  icon: _laeuft
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.play_arrow),
                  label: Text(_laeuft ? tx('Kämpfe laufen …', 'Fighting …') : tx('Kampf simulieren', 'Simulate battle')),
                ),
              ),
              if (_fehler != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_fehler!, style: TextStyle(color: t.colorScheme.error)),
                ),
            ]),
          ),
          if (erg != null) ..._ergebnis(erg),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              tx('So rechnet der Simulator: Er spielt jeden Kampf Zug für Zug durch – echtes 7×5-Spielbrett mit Kaskaden, '
                      'Steinschaden nach der von der Community gemessenen Formel, Farbvorteil, Mana je Tempo, Truppen, '
                      'Embleme samt Klassen-Talent, Familienbonus, Fähigkeiten aus dem Spieltext (Schaden, Buffs, Leiden, '
                      'Bannen, Reinigen, Spott, Gegenangriff, Wiederbeleben, Diener …). Der Angreifer spielt wie ein guter Spieler, '
                      'die Verteidigung wie die Spiel-KI (zündet sofort, von links nach rechts). Die geheimen Spielformeln '
                      'sind nur angenähert – die Siegchance ist deshalb eine gute Einschätzung, kein Versprechen.',
                  'How the simulator works: it plays every fight turn by turn – a real 7×5 board with cascades, '
                      'tile damage using the community-measured formula, color advantage, mana by speed, troops, emblems '
                      'incl. class talent, family bonus, skills from the game text (damage, buffs, ailments, dispel, cleanse, '
                      'taunt, counterattack, revive, minions …). The attacker plays like a good player, the defense like the '
                      'game AI (fires at once, left to right). The hidden game formulas are approximated – the win chance '
                      'is a good estimate, not a promise.'),
              style: t.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _abgleichKarte(ThemeData t) {
    final b = Abgleich.bilanz(_abgleich);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tx('Wie ist der echte Kampf ausgegangen?', 'How did the real fight end?'), style: t.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
              tx('Nach jedem echten Kampf mit diesen Teams einmal tippen – so sieht man, wie gut der Simulator liegt.',
                  'Tap once after each real fight with these teams – this shows how well the simulator does.'),
              style: t.textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilledButton.tonalIcon(
                onPressed: () => _eintragen('sieg'), icon: const Icon(Icons.emoji_events), label: Text(tx('Gewonnen', 'Won'))),
            FilledButton.tonalIcon(
                onPressed: () => _eintragen('knapp'), icon: const Icon(Icons.balance), label: Text(tx('Knapp gewonnen', 'Barely won'))),
            FilledButton.tonalIcon(
                onPressed: () => _eintragen('niederlage'), icon: const Icon(Icons.close), label: Text(tx('Verloren', 'Lost'))),
          ]),
          if (_eingetragen > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tx('$_eingetragen für diese Simulation eingetragen', '$_eingetragen recorded for this simulation'),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary)),
            ),
          if (b.$1 > 0) ...[
            const Divider(height: 20),
            Text(
                tx('Bisher ${b.$1} echte Kämpfe: Prognose im Schnitt ${b.$2.round()} %, wirklich gewonnen ${b.$3.round()} %',
                    'So far ${b.$1} real fights: average forecast ${b.$2.round()} %, actually won ${b.$3.round()} %'),
                style: t.textTheme.bodyMedium),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: Abgleich.alsText(_abgleich)));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(tx('Abgleich kopiert – einfach an Claude schicken', 'Comparison copied'))));
                },
                icon: const Icon(Icons.copy),
                label: Text(tx('Abgleich kopieren', 'Copy comparison')),
              ),
              TextButton(
                onPressed: () async {
                  await Abgleich.leeren();
                  if (mounted) setState(() => _abgleich = const []);
                },
                child: Text(tx('Zurücksetzen', 'Reset')),
              ),
            ]),
          ],
        ]),
      ),
    );
  }

  List<Widget> _ergebnis(DuellErgebnis erg) {
    final t = Theme.of(context);
    final meineSeite = _meinTeamVerteidigt ? erg.verteidiger : erg.angreifer;
    final andere = _meinTeamVerteidigt ? erg.angreifer : erg.verteidiger;
    final chance = ((_meinTeamVerteidigt ? 1 - erg.siegChance : erg.siegChance) * 100).round();
    final farbe = chance >= 70
        ? Colors.green
        : chance >= 45
            ? Colors.orange
            : Colors.red;
    Widget tabelle(String titel, List<DuellHeld> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titel, style: t.textTheme.titleSmall),
          const SizedBox(height: 4),
          Table(
            columnWidths: const {0: FlexColumnWidth(2.2), 1: FlexColumnWidth(1.2), 2: FlexColumnWidth(1.2), 3: FlexColumnWidth(1.1), 4: FlexColumnWidth(1)},
            children: [
              TableRow(children: [
                for (final k in [tx('Held', 'Hero'), tx('Schaden', 'Damage'), tx('Heilung', 'Healing'), tx('Lebt', 'Alive'), tx('Zündet', 'Fires')])
                  Text(k, style: t.textTheme.labelSmall),
              ]),
              for (final h in l)
                TableRow(children: [
                  Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
                  Text(h.schaden.round().toString(), style: t.textTheme.bodySmall),
                  Text(h.heilung.round().toString(), style: t.textTheme.bodySmall),
                  Text('${(h.ueberlebt * 100).round()} %', style: t.textTheme.bodySmall),
                  Text(h.zuendungen.toStringAsFixed(1), style: t.textTheme.bodySmall),
                ]),
            ],
          ),
        ]);
    return [
      Card(
        margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(_meinTeamVerteidigt ? tx('Deine Verteidigung hält', 'Your defense holds') : tx('Deine Siegchance', 'Your win chance'),
                    style: t.textTheme.titleMedium),
              ),
              Text('$chance %', style: t.textTheme.headlineMedium?.copyWith(color: farbe, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 4),
            Text(
                tx('${erg.kaempfe} Kämpfe · im Schnitt ${erg.runden.toStringAsFixed(1)} Züge · '
                        'Fähigkeiten zu ${(erg.abdeckung * 100).round()} % verstanden',
                    '${erg.kaempfe} fights · ${erg.runden.toStringAsFixed(1)} turns on average · '
                        'skills ${(erg.abdeckung * 100).round()} % understood'),
                style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            tabelle(tx('Dein Team (Schnitt je Kampf)', 'Your team (average per fight)'), meineSeite),
            const SizedBox(height: 12),
            tabelle(tx('Gegner', 'Enemy'), andere),
          ]),
        ),
      ),
      _abgleichKarte(t),
      Card(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: ExpansionTile(
          leading: const Icon(Icons.receipt_long),
          title: Text(tx('Beispielkampf ansehen', 'Show an example fight')),
          subtitle: Text(erg.beispielGewonnen ? tx('Angreifer gewinnt', 'Attacker wins') : tx('Verteidigung gewinnt', 'Defense wins')),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final z in erg.protokoll.take(200))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: Text(tx('Zug ', 'Turn ') + z, style: t.textTheme.bodySmall),
                  ),
              ]),
            ),
          ],
        ),
      ),
    ];
  }
}

/// Kurzer Einstieg von anderen Seiten (z. B. Konter-Team gegen gescannten Gegner)
Future<void> duellOeffnen(BuildContext context, Datenbank db,
        {List<Held?>? meins,
        List<Held?>? gegner,
        Map<int, GegnerStand>? gegnerStand,
        bool verteidigt = false,
        KriegsRegel regel = KriegsRegel.keine,
        String? regelFarbe}) =>
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DuellSeite(
                db: db,
                meins: meins,
                gegner: gegner,
                gegnerStand: gegnerStand,
                verteidigt: verteidigt,
                regel: regel,
                regelFarbe: regelFarbe)));
