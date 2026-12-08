// E&P Team-Analyzer – Abgleich: Simulator-Prognose gegen echte Kampfergebnisse
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Nach einer Simulation trägt man ein, wie der echte Kampf ausging. Daraus sieht man,
// wie gut der Simulator liegt – und die Daten helfen, die Formeln nachzustellen.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class AbgleichEintrag {
  final DateTime zeit;
  final int prognose; // Siegchance laut Simulator in % (aus Sicht des eigenen Teams)
  final String ergebnis; // sieg, knapp, niederlage
  final bool verteidigt;
  final List<String> meins, gegner;
  const AbgleichEintrag(this.zeit, this.prognose, this.ergebnis, this.verteidigt, this.meins, this.gegner);

  bool get gewonnen => ergebnis != 'niederlage';

  Map<String, dynamic> toJson() =>
      {'t': zeit.toIso8601String(), 'p': prognose, 'e': ergebnis, 'v': verteidigt, 'm': meins, 'g': gegner};

  factory AbgleichEintrag.ausJson(Map<String, dynamic> j) => AbgleichEintrag(
        DateTime.tryParse(j['t'] as String? ?? '') ?? DateTime.now(),
        (j['p'] as num?)?.toInt() ?? 0,
        j['e'] as String? ?? 'sieg',
        j['v'] == true,
        List<String>.from(j['m'] as List? ?? const []),
        List<String>.from(j['g'] as List? ?? const []),
      );
}

class Abgleich {
  static const _key = 'sim_abgleich';

  static Future<List<AbgleichEintrag>> laden() async {
    final p = await SharedPreferences.getInstance();
    final roh = p.getString(_key);
    if (roh == null) return [];
    try {
      return [for (final x in jsonDecode(roh) as List) AbgleichEintrag.ausJson((x as Map).cast<String, dynamic>())];
    } catch (_) {
      return [];
    }
  }

  static Future<void> dazu(AbgleichEintrag e) async {
    final l = await laden()
      ..add(e);
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode([for (final x in l.skip(l.length > 500 ? l.length - 500 : 0)) x.toJson()]));
  }

  static Future<void> leeren() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_key);
  }

  /// Kurzbilanz: (Anzahl, Prognose im Schnitt, echte Siegquote)
  static (int, double, double) bilanz(List<AbgleichEintrag> l) {
    if (l.isEmpty) return (0, 0, 0);
    final prog = l.map((e) => e.prognose).reduce((a, b) => a + b) / l.length;
    final echt = l.where((e) => e.gewonnen).length * 100 / l.length;
    return (l.length, prog, echt);
  }

  /// Text zum Kopieren/Weitergeben (für die Auswertung)
  static String alsText(List<AbgleichEintrag> l) {
    final b = bilanz(l);
    final buf = StringBuffer('E&P Team-Analyzer – Simulator-Abgleich (FGSeRaser)\n')
      ..writeln('${b.$1} Kämpfe · Prognose ${b.$2.toStringAsFixed(0)} % · echt gewonnen ${b.$3.toStringAsFixed(0)} %');
    for (final e in l) {
      buf.writeln('${e.zeit.toIso8601String().substring(0, 16)} | ${e.verteidigt ? 'Verteidigung' : 'Angriff'} | '
          'Prognose ${e.prognose} % | ${e.ergebnis} | ${e.meins.join(', ')} vs ${e.gegner.join(', ')}');
    }
    return buf.toString();
  }
}
