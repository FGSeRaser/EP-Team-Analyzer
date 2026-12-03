// E&P Team-Analyzer – gespeicherte Teams (mit geplanten Helden und Ziel-Ausbau)
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'gegner_stand.dart';
import 'sprache.dart';
import 'team_builder.dart';

/// Wofür ein gespeichertes Team gedacht ist
const teamZwecke = ['verteidigung', 'angriff', 'krieg', 'titan'];

String zweckName(String z) => switch (z) {
      'verteidigung' => tx('Verteidigung', 'Defense'),
      'krieg' => tx('Krieg', 'War'),
      'titan' => 'Titan',
      _ => tx('Angriff', 'Attack'),
    };

Modus zweckModus(String z) => switch (z) {
      'verteidigung' => Modus.verteidigung,
      'krieg' => Modus.krieg,
      'titan' => Modus.titan,
      _ => Modus.angriff,
    };

String modusZweck(Modus m) => switch (m) {
      Modus.verteidigung => 'verteidigung',
      Modus.krieg => 'krieg',
      Modus.titan => 'titan',
      _ => 'angriff',
    };

Map<String, dynamic> standJson(GegnerStand s) => {
      's': s.stufe,
      'l': s.level,
      if (s.lb != 0) 'lb': s.lb,
      if (s.talent != 0) 't': s.talent,
      if (s.kost.isNotEmpty) 'k': s.kost,
      if (s.staerke != null) 'st': s.staerke,
    };

GegnerStand standAusJson(Map<String, dynamic> j) => GegnerStand(
      stufe: (j['s'] as num?)?.toInt() ?? 1,
      level: (j['l'] as num?)?.toInt() ?? 1,
      lb: (j['lb'] as num?)?.toInt() ?? 0,
      talent: (j['t'] as num?)?.toInt() ?? 0,
      kost: j['k'] is Map ? {for (final e in (j['k'] as Map).entries) e.key as String: (e.value as num).toInt()} : null,
      staerke: (j['st'] as num?)?.toInt(),
    );

class GespeichertesTeam {
  final String id;
  String name;
  String zweck; // verteidigung, angriff, krieg, titan

  /// 5 Plätze (Verteidigung: Flanke, Flügel, Tank, Flügel, Flanke), null = leer
  List<String?> helden;

  /// Truppen-ID je Platz (eigene Truppen aus „Meine“)
  List<String?> truppen;

  /// Geplanter Ausbau je Held-ID – nur, wenn er vom Stand in „Meine“ abweicht
  /// oder der Held (noch) nicht in der Sammlung ist
  Map<String, GegnerStand> plan;

  int geaendert;

  GespeichertesTeam({
    required this.id,
    required this.name,
    required this.zweck,
    required this.helden,
    List<String?>? truppen,
    Map<String, GegnerStand>? plan,
    int? geaendert,
  })  : truppen = truppen ?? List<String?>.filled(5, null),
        plan = plan ?? {},
        geaendert = geaendert ?? DateTime.now().millisecondsSinceEpoch;

  Modus get modus => zweckModus(zweck);
  Iterable<String> get heldIds => helden.whereType<String>();

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'z': zweck,
        'h': helden,
        if (truppen.any((x) => x != null)) 'tr': truppen,
        if (plan.isNotEmpty) 'p': {for (final e in plan.entries) e.key: standJson(e.value)},
        'g': geaendert,
      };

  factory GespeichertesTeam.ausJson(Map<String, dynamic> j) {
    List<String?> fuenf(Object? x) {
      final l = x is List ? [for (final v in x) v as String?] : <String?>[];
      while (l.length < 5) {
        l.add(null);
      }
      return l.take(5).toList();
    }

    return GespeichertesTeam(
      id: j['id'] as String,
      name: (j['n'] as String?) ?? '',
      zweck: (j['z'] as String?) ?? 'angriff',
      helden: fuenf(j['h']),
      truppen: fuenf(j['tr']),
      plan: j['p'] is Map
          ? {for (final e in (j['p'] as Map).entries) e.key as String: standAusJson(Map<String, dynamic>.from(e.value as Map))}
          : null,
      geaendert: (j['g'] as num?)?.toInt(),
    );
  }
}
