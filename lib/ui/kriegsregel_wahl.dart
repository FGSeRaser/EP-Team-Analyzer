// E&P Team-Analyzer – Auswahl der Kriegsregel (gemeinsam für Team-Builder, Team-Check und Verteidigungs-Check)
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/datenbank.dart';
import '../daten/kriegsregel.dart';
import '../daten/sprache.dart';
import '../daten/team_builder.dart';
import 'widgets.dart';

/// Zuletzt gewählte Kriegsregel – alle Seiten teilen sie, damit man sie nur einmal einstellt
Future<(KriegsRegel, String?)> kriegsRegelLaden() async {
  final p = await SharedPreferences.getInstance();
  final r = p.getString('krieg_regel');
  final regel = KriegsRegel.values.firstWhere((x) => x.name == r, orElse: () => KriegsRegel.keine);
  return (regel, regelMitFarbe(regel) ? p.getString('krieg_regel_farbe') : null);
}

Future<void> kriegsRegelSpeichern(KriegsRegel regel, String? farbe) async {
  final p = await SharedPreferences.getInstance();
  await p.setString('krieg_regel', regel.name);
  if (farbe == null) {
    await p.remove('krieg_regel_farbe');
  } else {
    await p.setString('krieg_regel_farbe', farbe);
  }
}

/// Dropdown mit allen Kriegsregeln, Farbwahl (Elementarladung / Steinverstärkung), Wirkung und Empfehlung
class KriegsRegelWahl extends StatelessWidget {
  final KriegsRegel regel;
  final String? farbe;
  final void Function(KriegsRegel regel, String? farbe) onChanged;
  final bool titel;
  const KriegsRegelWahl({super.key, required this.regel, required this.farbe, required this.onChanged, this.titel = true});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final emp = regelEmpfehlung(regel);
    void neu(KriegsRegel r, String? f) {
      final ff = regelMitFarbe(r) ? f : null;
      kriegsRegelSpeichern(r, ff);
      onChanged(r, ff);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (titel) Text(tx('⚔️ Kriegsregel', '⚔️ War rule'), style: t.textTheme.titleMedium),
      if (titel) const SizedBox(height: 4),
      DropdownButton<KriegsRegel>(
        isExpanded: true,
        value: regel,
        items: [
          for (final r in KriegsRegel.values)
            DropdownMenuItem(
              value: r,
              child: Text(Sprache.en || r == KriegsRegel.keine ? regelName(r) : '${regelName(r)} (${regelNameEn(r)})'),
            ),
        ],
        onChanged: (r) => neu(r ?? KriegsRegel.keine, farbe),
      ),
      if (regelMitFarbe(regel)) ...[
        const SizedBox(height: 4),
        Text(tx('Welche Farbe wird verstärkt?', 'Which color is boosted?'), style: t.textTheme.titleSmall),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final f in elementFarben.keys)
            ChoiceChip(
              avatar: CircleAvatar(backgroundColor: elementFarben[f], radius: 7),
              label: Text(elementName(f)),
              selected: farbe == f,
              onSelected: (_) => neu(regel, f),
            ),
        ]),
      ],
      if (regel != KriegsRegel.keine) ...[
        const SizedBox(height: 6),
        Text(regelWirkung(regel), style: t.textTheme.bodyMedium),
        if (emp.gut.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('✅ ${tx('Stark', 'Strong')}: ${emp.gut}', style: t.textTheme.bodySmall),
          ),
        if (emp.schlecht.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('❌ ${tx('Schwach', 'Weak')}: ${emp.schlecht}', style: t.textTheme.bodySmall),
          ),
      ],
    ]);
  }
}

/// Bewertung eines Teams für eine Kriegsregel und Tankfarbe (ohne Simulator, sofort)
class KriegsBewertung {
  /// je Held: Wert (+ passt, − passt nicht) und Begründung
  final List<({Held held, double wert, String? gut, String? schlecht})> helden;

  /// 0–100: wie gut das Team zur Regel passt (50 = neutral)
  final int regelPunkte;

  /// Angriff: Helden mit Vorteil / Nachteil gegen den Gegner-Tank.
  /// Verteidigung: Farbe, mit der Angreifer kommen, und wie viele deiner Helden sie doppelt trifft.
  final int stark, schwach;
  final String? angreiferFarbe;
  final List<String> hinweise;
  const KriegsBewertung(this.helden, this.regelPunkte, this.stark, this.schwach, this.angreiferFarbe, this.hinweise);
}

KriegsBewertung kriegsBewerten(TeamBuilder b, List<Held> team, {required bool verteidigung, String? gegnerTank}) {
  final helden = [
    for (final h in team)
      () {
        final r = b.regelVon(h);
        return (held: h, wert: r.wert, gut: r.gut, schlecht: r.schlecht);
      }(),
  ];
  final schnitt = helden.isEmpty ? 0.0 : helden.map((x) => x.wert).reduce((a, c) => a + c) / helden.length;
  final punkte = (50 + schnitt * 300).round().clamp(0, 100);
  final hinweise = <String>[];
  var stark = 0, schwach = 0;
  String? angreiferFarbe;
  if (verteidigung) {
    if (team.length >= 3) {
      final tank = team[2].element;
      angreiferFarbe = starkGegen(tank);
      if (angreiferFarbe != null) {
        schwach = team.where((h) => farbVorteil(angreiferFarbe!, h.element) == 1).length;
        stark = team.where((h) => farbVorteil(h.element, angreiferFarbe!) == 1).length;
        hinweise.add(tx(
            'Angreifer bringen gegen deinen ${elementName(tank)}-Tank meist ${elementName(angreiferFarbe)} – das trifft $schwach von ${team.length} deiner Helden doppelt.',
            'Against your ${elementName(tank)} tank attackers usually bring ${elementName(angreiferFarbe)} – it hits $schwach of ${team.length} of your heroes double.'));
        if (schwach >= 3) {
          hinweise.add(tx('Viele Helden in der Tankfarbe: Mische andere Farben dazu, damit ein Konter-Team nicht alles doppelt trifft.',
              'Many heroes in the tank color: mix in other colors so one counter team doesn\'t hit everything double.'));
        }
        if (stark > 0) {
          hinweise.add(tx('$stark Held(en) treffen die Angreifer-Farbe ${elementName(angreiferFarbe)} doppelt zurück.',
              '$stark hero(es) hit the attacker color ${elementName(angreiferFarbe)} double in return.'));
        }
      }
    }
  } else if (gegnerTank != null) {
    stark = team.where((h) => farbVorteil(h.element, gegnerTank) == 1).length;
    schwach = team.where((h) => farbVorteil(h.element, gegnerTank) == -1).length;
    final s = starkGegen(gegnerTank);
    hinweise.add(tx('$stark von ${team.length} Helden treffen den ${elementName(gegnerTank)}-Tank doppelt${s == null ? '' : ' (${elementName(s)})'}.',
        '$stark of ${team.length} heroes hit the ${elementName(gegnerTank)} tank double${s == null ? '' : ' (${elementName(s)})'}.'));
    if (schwach > 0) {
      hinweise.add(tx('$schwach Held(en) machen gegen diesen Tank nur halben Schaden.', '$schwach hero(es) deal only half damage against this tank.'));
    }
    if (stark < 3) {
      hinweise.add(tx('Für Kriegsangriffe sind 3 oder mehr Helden in der starken Farbe ideal.', 'For war attacks, 3 or more heroes in the strong color are ideal.'));
    }
  }
  return KriegsBewertung(helden, punkte, stark, schwach, angreiferFarbe, hinweise);
}

/// Anzeige der Bewertung: Punkte, je Held passt / passt nicht, Hinweise
class KriegsBewertungAnzeige extends StatelessWidget {
  final KriegsBewertung bewertung;
  final KriegsRegel regel;
  final String? regelFarbe;
  const KriegsBewertungAnzeige({super.key, required this.bewertung, required this.regel, this.regelFarbe});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final b = bewertung;
    final p = b.regelPunkte;
    final farbe = p >= 62 ? Colors.green : (p >= 45 ? Colors.orange : Colors.red);
    final urteil = p >= 62
        ? tx('passt gut', 'fits well')
        : (p >= 45 ? tx('geht so', 'okay') : tx('passt schlecht', 'fits poorly'));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (regel != KriegsRegel.keine) ...[
        Row(children: [
          Expanded(child: Text(tx('Passt zu „${regelName(regel)}“', 'Fits "${regelName(regel)}"'), style: t.textTheme.titleSmall)),
          Text('$p / 100 · $urteil', style: t.textTheme.titleSmall?.copyWith(color: farbe, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(value: p / 100, color: farbe, minHeight: 6),
        ),
        const SizedBox(height: 8),
        for (final h in b.helden)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              HeldBild(h.held, groesse: 30),
              const SizedBox(width: 8),
              Icon(h.wert > 0.02 ? Icons.check_circle : (h.wert < -0.02 ? Icons.cancel : Icons.remove_circle_outline),
                  size: 18, color: h.wert > 0.02 ? Colors.green : (h.wert < -0.02 ? Colors.redAccent : t.colorScheme.outline)),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${h.held.nameL}: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text: h.wert > 0.02
                          ? (h.gut ?? tx('profitiert', 'benefits'))
                          : (h.wert < -0.02 ? (h.schlecht ?? tx('leidet unter der Regel', 'suffers from the rule')) : tx('neutral', 'neutral'))),
                ])),
              ),
            ]),
          ),
        if (regelTipp(regel, farbe: regelFarbe).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Text('💡 ${regelTipp(regel, farbe: regelFarbe)}', style: t.textTheme.bodySmall),
          ),
      ],
      for (final h in b.hinweise)
        Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $h', style: t.textTheme.bodyMedium)),
    ]);
  }
}
