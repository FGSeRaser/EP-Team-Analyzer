// E&P Team-Analyzer – Verteidigungs-Check: deine Verteidigung gegen viele starke Angriffsteams
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';

import '../daten/analyse.dart';
import '../daten/datenbank.dart';
import '../daten/sprache.dart';
import '../daten/team_builder.dart';
import '../sim/pruefung.dart';
import '../sim/sim_aufbau.dart';
import 'duell_seite.dart';
import 'helden_liste.dart';
import 'sammlung_scope.dart';
import 'team_builder_seite.dart' show eigenerPool;
import 'widgets.dart';

class VerteidigungsCheckSeite extends StatefulWidget {
  final Datenbank db;
  final List<Held>? team;
  const VerteidigungsCheckSeite({super.key, required this.db, this.team});

  @override
  State<VerteidigungsCheckSeite> createState() => _VerteidigungsCheckSeiteState();
}

class _VerteidigungsCheckSeiteState extends State<VerteidigungsCheckSeite> {
  late final List<Held?> _team = List<Held?>.generate(5, (i) => i < (widget.team?.length ?? 0) ? widget.team![i] : null);
  double _staerke = 1.0; // Angreifer gleich stark / +10 % / +20 %
  int _kaempfe = 100;
  bool _laeuft = false;
  String _status = '';
  double _anteil = 0;
  List<PruefTeam> _angreifer = const [];
  PruefErgebnis? _erg;
  List<Held>? _geprueft;
  (List<Held>, PruefErgebnis)? _besser;
  String? _fehler;

  /// Zum Vergleich: wie oft eine typische starke Verteidigung gegen dieselben Angreifer hält
  int? _vergleich;
  static final Map<String, int> _vergleichCache = {};

  static List<String> get _pos => [tx('Flanke', 'Flank'), tx('Flügel', 'Wing'), 'Tank', tx('Flügel', 'Wing'), tx('Flanke', 'Flank')];

  Future<void> _waehle(int i) async {
    final h = await Navigator.push<Held>(
      context,
      MaterialPageRoute(
          builder: (_) => HeldenListe(db: widget.db, auswahl: true, nurMeineStart: true, titel: tx('Verteidiger wählen', 'Pick defender'))),
    );
    if (h == null) return;
    setState(() {
      _team[i] = h;
      _erg = null;
      _besser = null;
    });
  }

  Future<void> _pruefen({bool aufstellung = false}) async {
    final team = _team.whereType<Held>().toList();
    if (team.length < 5) {
      setState(() => _fehler = tx('Setz 5 Helden in die Verteidigung.', 'Put 5 heroes into the defense.'));
      return;
    }
    setState(() {
      _laeuft = true;
      _fehler = null;
      _status = tx('Stelle starke Angriffsteams zusammen …', 'Putting together strong attack teams …');
      _anteil = 0;
      if (!aufstellung) _besser = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final db = widget.db;
      if (!mounted) return;
      final sammlung = SammlungScope.lesen(context);
      final p = eigenerPool(context, db);
      final angreifer = pruefTeams(db, Modus.angriff, anzahl: 8);
      if (angreifer.isEmpty) throw StateError(tx('Keine Prüf-Teams gefunden', 'No test teams found'));
      final b = TeamBuilder(Analyse(db), kraftVon: p.kraft, werteVon: p.werte, talentVon: p.talent, truppenInventar: p.truppen);
      final besten = ([...p.pool]..sort((x, y) => b.kraft(y).compareTo(b.kraft(x)))).take(10).toList();
      final mass = eigenerMassstab(eigeneEinheiten(db, sammlung, besten, modus: Modus.angriff));
      final reihen = aufstellung ? [team, ...b.aufstellungenTop(team, 8).where((a) => !_gleich(a, team))] : [team];
      final erg = await kandidatenPruefen(
        db,
        [for (final r in reihen) eigeneEinheiten(db, sammlung, r, modus: Modus.verteidigung)],
        angreifer,
        verteidigt: true,
        zielStaerke: mass.staerke * _staerke,
        talent: mass.talent,
        kaempfe: aufstellung ? (_kaempfe ~/ 2).clamp(40, 100) : _kaempfe,
        fortschritt: (f, n) {
          if (mounted) {
            setState(() {
              _status = aufstellung
                  ? tx('Teste Aufstellungen $f/$n', 'Testing formations $f/$n')
                  : tx('Kämpfe laufen …', 'Fighting …');
              _anteil = f / n;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _angreifer = angreifer;
        if (aufstellung) {
          var beste = 0;
          for (var i = 1; i < erg.length; i++) {
            if (erg[i].gesamt > erg[beste].gesamt) beste = i;
          }
          // Nur als besser melden, wenn der Unterschied deutlich ist
          _besser = beste > 0 && erg[beste].gesamt - erg[0].gesamt >= 0.03 ? (reihen[beste], erg[beste]) : null;
          _erg ??= erg[0];
          _geprueft ??= team;
          if (_besser == null) _status = tx('Deine Aufstellung ist schon die beste der getesteten.', 'Your formation is already the best tested.');
        } else {
          _erg = erg[0];
          _geprueft = team;
          _status = '';
        }
      });
      if (!aufstellung) {
        // Vergleichswert: 3 starke Prüf-Verteidigungen gleicher Stärke gegen dieselben Angreifer
        final key = '${db.version}|${mass.staerke.round()}|${mass.talent}|$_staerke';
        var vgl = _vergleichCache[key];
        if (vgl == null) {
          if (mounted) setState(() => _status = tx('Berechne Vergleichswert …', 'Computing reference value …'));
          final refs = pruefTeams(db, Modus.verteidigung, anzahl: 6).take(3).toList();
          final ve = await kandidatenPruefen(
            db,
            [for (final r in refs) pruefEinheiten(r.helden, mass.staerke, mass.talent)],
            angreifer,
            verteidigt: true,
            zielStaerke: mass.staerke * _staerke,
            talent: mass.talent,
            kaempfe: 50,
          );
          if (ve.isNotEmpty) {
            vgl = (ve.map((x) => x.gesamt).reduce((a, b) => a + b) / ve.length * 100).round();
            _vergleichCache[key] = vgl;
          }
        }
        if (mounted) {
          setState(() {
            _vergleich = vgl;
            _status = '';
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _fehler = tx('Check fehlgeschlagen: ${_kurz(e)}', 'Check failed: ${_kurz(e)}'));
    }
    if (mounted) setState(() => _laeuft = false);
  }

  static bool _gleich(List<Held> a, List<Held> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final erg = _erg;
    return Scaffold(
      appBar: AppBar(title: Text(tx('Verteidigungs-Check', 'Defense check'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Abschnitt(tx('Deine Verteidigung', 'Your defense'), icon: Icons.castle, kinder: [
          Row(children: [
            for (var i = 0; i < 5; i++)
              Expanded(
                child: InkWell(
                  onTap: _laeuft ? null : () => _waehle(i),
                  child: Column(children: [
                    if (_team[i] != null)
                      HeldBild(_team[i]!, groesse: 52)
                    else
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: t.colorScheme.outline)),
                        child: const Icon(Icons.add),
                      ),
                    const SizedBox(height: 3),
                    Text(_team[i]?.nameL ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelSmall),
                    Text(_pos[i], style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          Text(
              tx('Von links nach rechts wie im Spiel. Werte, Embleme und Truppen kommen aus deiner Sammlung.',
                  'Left to right as in the game. Stats, emblems and troops come from your collection.'),
              style: t.textTheme.bodySmall),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tx('Stärke der Angreifer', 'Attacker strength'), style: t.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final s in const [(1.0, 'gleich stark', 'equal'), (1.1, '+10 %', '+10 %'), (1.2, '+20 %', '+20 %')])
                ChoiceChip(label: Text(tx(s.$2, s.$3)), selected: _staerke == s.$1, onSelected: (_) => setState(() => _staerke = s.$1)),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Text(tx('Kämpfe je Angriffsteam:', 'Fights per attack team:')),
              const SizedBox(width: 8),
              for (final n in const [100, 200])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text('$n'), selected: _kaempfe == n, onSelected: (_) => setState(() => _kaempfe = n)),
                ),
            ]),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _laeuft ? null : () => _pruefen(),
                icon: const Icon(Icons.shield),
                label: Text(tx('Verteidigung prüfen', 'Check defense')),
              ),
            ),
            if (_laeuft) ...[
              const SizedBox(height: 10),
              Text(_status),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: _anteil <= 0 ? null : _anteil),
            ],
            if (_fehler != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_fehler!, style: TextStyle(color: t.colorScheme.error))),
          ]),
        ),
        if (erg != null && _geprueft != null) ..._ergebnis(t, erg, _geprueft!),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            tx('So funktioniert der Check: Die App stellt aus aktuellen 5★-Helden 8 starke, unterschiedliche Angriffsteams zusammen '
                    'und passt ihre Werte an die Stärke deiner besten Helden an. Jedes Team greift deine Verteidigung viele Male im '
                    'Kampfsimulator an – mit Spielbrett, Fähigkeiten, Truppen, Emblemen und der Spiel-KI deiner Verteidigung. '
                    '„Hält“ heißt: der Angreifer verliert.',
                'How the check works: the app builds 8 strong, different attack teams from current 5★ heroes and scales their stats '
                    'to your best heroes. Each team attacks your defense many times in the battle simulator – with board, skills, '
                    'troops, emblems and the game AI for your defense. "Holds" means the attacker loses.'),
            style: t.textTheme.bodySmall,
          ),
        ),
      ]),
    );
  }

  List<Widget> _ergebnis(ThemeData t, PruefErgebnis erg, List<Held> team) {
    Color farbe(double q) => q >= 0.6 ? Colors.green : (q >= 0.4 ? Colors.orange : Colors.red);
    final ueber = erg.ueberlebenGesamt;
    var schwach = 0;
    for (var i = 1; i < ueber.length; i++) {
      if (ueber[i] < ueber[schwach]) schwach = i;
    }
    final reihenfolge = List<int>.generate(erg.jeTeam.length, (i) => i)..sort((a, b) => erg.jeTeam[a].compareTo(erg.jeTeam[b]));
    final besser = _besser;
    return [
      Card(
        margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(tx('Deine Verteidigung hält', 'Your defense holds'), style: t.textTheme.titleMedium)),
              Text('${erg.prozent} %',
                  style: t.textTheme.headlineMedium?.copyWith(color: farbe(erg.gesamt), fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 4),
            Text(
                tx('gegen ${erg.jeTeam.length} starke Angriffsteams',
                    'against ${erg.jeTeam.length} strong attack teams'),
                style: t.textTheme.bodySmall),
            if (_vergleich != null) ...[
              const SizedBox(height: 6),
              Text(
                  erg.prozent >= _vergleich! + 5
                      ? tx('Besser als eine typische starke Verteidigung (die hält $_vergleich %).',
                          'Better than a typical strong defense (which holds $_vergleich %).')
                      : erg.prozent <= _vergleich! - 5
                          ? tx('Schwächer als eine typische starke Verteidigung (die hält $_vergleich %).',
                              'Weaker than a typical strong defense (which holds $_vergleich %).')
                          : tx('Etwa so gut wie eine typische starke Verteidigung (die hält $_vergleich %).',
                              'About as good as a typical strong defense (which holds $_vergleich %).'),
                  style: t.textTheme.bodyMedium?.copyWith(
                      color: erg.prozent >= _vergleich! + 5
                          ? Colors.green
                          : (erg.prozent <= _vergleich! - 5 ? Colors.orange : null))),
            ],
            const SizedBox(height: 12),
            Text(tx('Wer am längsten steht', 'Who survives longest'), style: t.textTheme.titleSmall),
            const SizedBox(height: 6),
            Row(children: [
              for (var i = 0; i < team.length && i < ueber.length; i++)
                Expanded(
                  child: Column(children: [
                    HeldBild(team[i], groesse: 40),
                    const SizedBox(height: 2),
                    Text('${(ueber[i] * 100).round()} %',
                        style: t.textTheme.labelMedium?.copyWith(color: i == schwach ? t.colorScheme.error : null)),
                  ]),
                ),
            ]),
            const SizedBox(height: 6),
            Text(
                tx('Schwachstelle: ${team[schwach].nameL} fällt am häufigsten – hier lohnt sich ein stärkerer oder besser geschützter Held.',
                    'Weak spot: ${team[schwach].nameL} falls most often – a stronger or better protected hero pays off here.'),
                style: t.textTheme.bodySmall),
          ]),
        ),
      ),
      Card(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tx('Gegen diese Angriffsteams (gefährlichste zuerst)', 'Against these attack teams (most dangerous first)'),
                style: t.textTheme.titleSmall),
            const SizedBox(height: 8),
            for (final i in reihenfolge)
              if (i < _angreifer.length)
                InkWell(
                  onTap: () => duellOeffnen(context, widget.db, meins: team, gegner: _angreifer[i].helden, verteidigt: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      for (final h in _angreifer[i].helden) Padding(padding: const EdgeInsets.only(right: 3), child: HeldBild(h, groesse: 30)),
                      const Spacer(),
                      Text('${(erg.jeTeam[i] * 100).round()} %',
                          style: t.textTheme.titleSmall?.copyWith(color: farbe(erg.jeTeam[i]))),
                      const Icon(Icons.chevron_right, size: 18),
                    ]),
                  ),
                ),
            Text(tx('Antippen: diesen Kampf im Simulator ansehen.', 'Tap: view this fight in the simulator.'), style: t.textTheme.bodySmall),
          ]),
        ),
      ),
      Card(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tx('Aufstellung verbessern', 'Improve formation'), style: t.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
                tx('Testet die 8 besten anderen Aufstellungen derselben Helden im Simulator.',
                    'Tests the 8 best other formations of the same heroes in the simulator.'),
                style: t.textTheme.bodySmall),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _laeuft ? null : () => _pruefen(aufstellung: true),
              icon: const Icon(Icons.swap_horiz),
              label: Text(tx('Aufstellungen testen', 'Test formations')),
            ),
            if (besser != null) ...[
              const SizedBox(height: 10),
              Text(tx('Besser: hält ${besser.$2.prozent} % statt ${erg.prozent} %', 'Better: holds ${besser.$2.prozent} % instead of ${erg.prozent} %'),
                  style: t.textTheme.bodyMedium?.copyWith(color: Colors.green)),
              const SizedBox(height: 6),
              Row(children: [
                for (var i = 0; i < besser.$1.length; i++)
                  Expanded(
                    child: Column(children: [
                      HeldBild(besser.$1[i], groesse: 40),
                      Text(_pos[i], style: t.textTheme.labelSmall),
                    ]),
                  ),
              ]),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => setState(() {
                  for (var i = 0; i < 5; i++) {
                    _team[i] = besser.$1[i];
                  }
                  _erg = besser.$2;
                  _geprueft = besser.$1;
                  _besser = null;
                }),
                child: Text(tx('Diese Aufstellung übernehmen', 'Use this formation')),
              ),
            ] else if (!_laeuft && _status.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(_status, style: t.textTheme.bodySmall)),
          ]),
        ),
      ),
    ];
  }
}

/// Einstieg von anderen Seiten
Future<void> verteidigungPruefen(BuildContext context, Datenbank db, List<Held> team) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => VerteidigungsCheckSeite(db: db, team: team)));

/// Fehlertext auf die erste Zeile kürzen
String _kurz(Object e) {
  final t = e.toString().split('\n').first;
  return t.length > 200 ? '${t.substring(0, 200)} …' : t;
}
