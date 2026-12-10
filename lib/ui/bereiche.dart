// E&P Team-Analyzer – Übersichtsseiten "Teams" und "Wissen"
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';

import '../daten/datenbank.dart';
import '../daten/sprache.dart';
import 'ausbau_seite.dart';
import 'effekte_seite.dart';
import 'krieg_seite.dart';
import 'meine_teams_seite.dart';
import 'pull_seite.dart';
import 'chat_tool_seite.dart';
import 'duell_seite.dart';
import 'verteidigung_check_seite.dart';
import 'gegner_seite.dart';
import 'event_helfer_seite.dart';
import 'held_analyse_seite.dart';
import 'team_builder_seite.dart';
import 'team_check.dart';
import 'truppen_seite.dart';

class _Eintrag {
  final IconData icon;
  final String titel, text;
  final Widget Function() seite;
  final bool kopf; // Zwischenüberschrift
  const _Eintrag(this.icon, this.titel, this.text, this.seite) : kopf = false;
  const _Eintrag.kopf(this.titel)
      : icon = Icons.label,
        text = '',
        seite = _leer,
        kopf = true;
  static Widget _leer() => const SizedBox();
}

class _Bereich extends StatelessWidget {
  final String titel;
  final List<_Eintrag> eintraege;
  const _Bereich(this.titel, this.eintraege);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(titel)),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final e in eintraege)
            if (e.kopf)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Text(e.titel.toUpperCase(),
                    style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary, letterSpacing: 1.5)),
              )
            else
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => e.seite())),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: t.colorScheme.primaryContainer,
                      child: Icon(e.icon, color: t.colorScheme.onPrimaryContainer, size: 28),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.titel, style: t.textTheme.titleMedium),
                        const SizedBox(height: 4),
                        Text(e.text, style: t.textTheme.bodySmall),
                      ]),
                    ),
                    const Icon(Icons.chevron_right),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class TeamsBereich extends StatelessWidget {
  final Datenbank db;
  const TeamsBereich({super.key, required this.db});

  @override
  Widget build(BuildContext context) => _Bereich(tx('Zentrale', 'Hub'), [
        _Eintrag.kopf(tx('Allianz-Werkzeuge', 'Alliance tools')),
        _Eintrag(
          Icons.table_chart,
          tx('Kriegsauswertung', 'War report'),
          tx('Kriegstabelle per Screenshot, Einfügen oder von Hand – mit Erklärung jeder Spalte.',
              'War table by screenshot, paste or by hand – with every column explained.'),
          () => const KriegLokalSeite(),
        ),
        _Eintrag(
          Icons.forum,
          tx('Chat-Tool', 'Chat tool'),
          tx('Allianz-Nachricht, Rekrutierung & Co. mit Farben und Emotes schreiben, Vorschau sehen, speichern und kopieren.',
              'Write alliance messages, recruiting & more with colors and emotes, preview, save and copy.'),
          () => const ChatToolSeite(),
        ),

        _Eintrag.kopf(tx('Teams', 'Teams')),
        _Eintrag(
          Icons.auto_awesome,
          tx('Team-Builder', 'Team builder'),
          tx('Beste Teams aus deinen Helden für Verteidigung, Angriff, Krieg und Titan.',
              'Best teams from your heroes for defense, attack, war and titans.'),
          () => TeamBuilderSeite(db: db),
        ),
        _Eintrag(
          Icons.bookmarks,
          tx('Meine Teams', 'My teams'),
          tx('Gespeicherte Teams ändern, Helden tauschen oder neue Helden einplanen. Warnt bei doppelten Helden im Krieg.',
              'Edit saved teams, swap heroes or plan new ones. Warns about duplicate heroes in war.'),
          () => MeineTeamsSeite(db: db),
        ),
        _Eintrag(
          Icons.psychology,
          tx('Gegner-Analyse', 'Enemy analysis'),
          tx('Gegnerteam per Screenshot – Bauplan (Farben, nötige Konter, Ziele) und deine besten Konter-Teams.',
              'Enemy team by screenshot – build plan (colors, needed counters, targets) and your best counter teams.'),
          () => GegnerSeite(db: db),
        ),
        _Eintrag(
          Icons.sports_kabaddi,
          tx('Kampfsimulator', 'Battle simulator'),
          tx('Dein Team gegen ein Gegnerteam: hunderte Kämpfe Zug für Zug durchgespielt – Siegchance, wer was leistet, Beispielkampf.',
              'Your team vs an enemy team: hundreds of fights played turn by turn – win chance, who does what, example fight.'),
          () => DuellSeite(db: db),
        ),
        _Eintrag(
          Icons.shield,
          tx('Verteidigungs-Check', 'Defense check'),
          tx('Deine Verteidigung gegen 8 starke Angriffsteams im Simulator: wie oft sie hält, wer die Schwachstelle ist, beste Aufstellung.',
              'Your defense against 8 strong attack teams in the simulator: how often it holds, the weak spot, best formation.'),
          () => VerteidigungsCheckSeite(db: db),
        ),
        _Eintrag(
          Icons.emoji_events,
          tx('Event-Helfer', 'Event helper'),
          tx('Laufende Events sehen und Teams nach den Event-Regeln bauen: nur bis 3★/4★, eine Farbe, Regenbogen, ohne Heilung.',
              'See running events and build teams by the event rules: up to 3★/4★, one color, rainbow, no healing.'),
          () => EventHelferSeite(db: db),
        ),
        _Eintrag(
          Icons.groups,
          tx('Team-Check', 'Team check'),
          tx('5 Helden selbst wählen und Stärken und Lücken sehen.', 'Pick 5 heroes yourself and see strengths and gaps.'),
          () => TeamCheck(db: db),
        ),
        _Eintrag.kopf(tx('Helden & Ausbau', 'Heroes & upgrades')),
        _Eintrag(
          Icons.account_tree,
          'Hero-Analyser',
          tx('Beste Talente (Angriff, Verteidigung, Leben, Mana) je Held und Position – und ob eine andere Position besser passt.',
              'Best talents (attack, defense, health, mana) per hero and position – and whether another position fits better.'),
          () => HeldAnalyseSeite(db: db),
        ),
        _Eintrag(
          Icons.trending_up,
          tx('Ausbau-Planer', 'Upgrade planner'),
          tx('Wen solltest du als Nächstes leveln? Mit Aufstiegen, Materialien und was es deinen Teams bringt.',
              'Who to level next? With ascensions, materials and what it brings your teams.'),
          () => AusbauSeite(db: db),
        ),
        _Eintrag(
          Icons.military_tech,
          tx('Embleme verteilen', 'Assign emblems'),
          tx('Je Klasse: wer Embleme zuerst bekommt und welcher Talentweg passt.',
              'Per class: who gets emblems first and which talent path fits.'),
          () => EmblemeSeite(db: db),
        ),
      ]);
}

class WissenBereich extends StatelessWidget {
  final Datenbank db;
  const WissenBereich({super.key, required this.db});

  @override
  Widget build(BuildContext context) => _Bereich(tx('Wissen', 'Knowledge'), [
        _Eintrag(
          Icons.menu_book,
          tx('Effekte & Konter', 'Effects & counters'),
          tx('Was kontert was – und welche Helden welche Effekte haben.', 'What counters what – and which heroes have which effects.'),
          () => EffekteSeite(db: db),
        ),
        _Eintrag(
          Icons.shield,
          tx('Truppen', 'Troops'),
          tx('Alle Truppenarten, legendäre Truppen nach Klasse, Mana-Stufen.',
              'All troop types, legendary troops by class, mana levels.'),
          () => TruppenSeite(db: db),
        ),
        _Eintrag(
          Icons.casino,
          tx('Zieh-Rechner', 'Pull calculator'),
          tx('Wie wahrscheinlich ziehst du deinen Wunsch-Helden in X Zügen – und was kostet das?',
              'How likely do you pull the hero you want in X pulls – and what does it cost?'),
          () => const PullSeite(),
        ),
        _Eintrag(
          Icons.inventory_2,
          tx('Farm-Ratgeber', 'Farming guide'),
          tx('Beste Stufen für Element-Kisten, Ressourcen, Avatare und Drachen (empuzzled).',
              'Best stages for element chests, resources, avatars and dragons (empuzzled).'),
          () => const FarmSeite(),
        ),
      ]);
}
