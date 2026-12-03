// E&P Team-Analyzer – gespeicherte Teams: ansehen, ändern, planen
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';

import '../daten/ausbau.dart';
import '../daten/datenbank.dart';
import '../daten/gegner_stand.dart';
import '../daten/meine_teams.dart';
import '../daten/sprache.dart';
import 'gegner_held_sheet.dart';
import 'sammlung_scope.dart';
import 'team_check.dart';
import 'widgets.dart';

class MeineTeamsSeite extends StatelessWidget {
  final Datenbank db;
  const MeineTeamsSeite({super.key, required this.db});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final sammlung = SammlungScope.of(context);
    final teams = sammlung.teams;

    // Krieg: jeder Held darf nur in einem Kriegsteam stehen
    final kriegZaehler = <String, List<String>>{};
    for (final tm in teams.where((x) => x.zweck == 'krieg')) {
      for (final h in teamHelden(db, tm)) {
        kriegZaehler.putIfAbsent(h.basisId, () => []).add(tm.name);
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(tx('Meine Teams', 'My teams'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TeamCheck(db: db))),
        icon: const Icon(Icons.add),
        label: Text(tx('Neues Team', 'New team')),
      ),
      body: teams.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tx('Noch keine Teams gespeichert.\n\nIm Team-Builder bei einem Team „Öffnen & speichern“ antippen – oder hier ein neues Team zusammenstellen. Du kannst auch Helden einplanen, die du noch nicht hast.',
                      'No teams saved yet.\n\nIn the team builder tap "Open & save" on a team – or build a new team here. You can also plan heroes you don\'t own yet.'),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
              children: [
                for (final z in teamZwecke)
                  if (teams.any((x) => x.zweck == z)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(zweckName(z), style: t.textTheme.titleMedium),
                    ),
                    for (final tm in teams.where((x) => x.zweck == z)) _karte(context, t, tm, kriegZaehler),
                  ],
              ],
            ),
    );
  }

  Widget _karte(BuildContext context, ThemeData t, GespeichertesTeam tm, Map<String, List<String>> krieg) {
    final sammlung = SammlungScope.lesen(context);
    final helden = [for (final id in tm.helden) id == null ? null : db.nachId[id]];
    var kraft = 0;
    final hinweise = <String>[];
    for (final h in helden) {
      if (h == null) continue;
      final aktuell = standAusSammlung(sammlung, db, h);
      final plan = tm.plan[h.id];
      if (aktuell == null) {
        hinweise.add(tx('${h.nameL} hast du noch nicht', 'you don\'t own ${h.nameL} yet'));
        kraft += (plan ?? GegnerStand.standard(h)).kraft(db, h);
      } else {
        final k = aktuell.kraft(db, h);
        if (plan != null && plan.kraft(db, h) > k + 3) {
          hinweise.add(tx('${h.nameL}: Ziel ${plan.kraft(db, h)} (jetzt $k)', '${h.nameL}: goal ${plan.kraft(db, h)} (now $k)'));
        }
        kraft += k;
      }
      if (tm.zweck == 'krieg' && (krieg[h.basisId]?.length ?? 0) > 1) {
        hinweise.add(tx('${h.nameL} steht in mehreren Kriegsteams', '${h.nameL} is in several war teams'));
      }
    }
    final leer = helden.where((h) => h == null).length;
    if (leer > 0) hinweise.add(tx('$leer Platz/Plätze frei', '$leer slot(s) empty'));

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TeamCheck(db: db, team: tm))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(tm.name, style: t.textTheme.titleMedium)),
              Text(tx('Stärke $kraft', 'Power $kraft'), style: t.textTheme.labelMedium),
              IconButton(
                tooltip: tx('Löschen', 'Delete'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(tx('„${tm.name}“ löschen?', 'Delete "${tm.name}"?')),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tx('Abbrechen', 'Cancel'))),
                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tx('Löschen', 'Delete'))),
                      ],
                    ),
                  );
                  if (ok == true) await sammlung.teamEntfernen(tm.id);
                },
              ),
            ]),
            const SizedBox(height: 4),
            Row(children: [
              for (final h in helden)
                Expanded(
                  child: Column(children: [
                    h == null
                        ? Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: t.colorScheme.outline),
                            ),
                          )
                        : Opacity(
                            opacity: standAusSammlung(sammlung, db, h) == null ? 0.55 : 1,
                            child: HeldBild(h, groesse: 48),
                          ),
                    const SizedBox(height: 2),
                    Text(h?.nameL ?? '–', style: t.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ]),
                ),
            ]),
            if (hinweise.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final x in hinweise)
                Text('• $x', style: t.textTheme.bodySmall?.copyWith(color: Colors.orange)),
            ],
          ]),
        ),
      ),
    );
  }
}
