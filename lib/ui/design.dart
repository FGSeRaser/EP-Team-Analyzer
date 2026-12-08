// E&P Team-Analyzer – Designs (Farbthemen): dunkel, hell, Neon, Gold …
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/sprache.dart';

class AppDesign {
  final String id, de, en;
  final Brightness helligkeit;
  final Color seed;

  /// Optional feste Farben (für Neon/Gold/Schwarz)
  final Color? hintergrund, flaeche, haupt, zweit;

  /// Karten mit leuchtendem Rand (Neon)
  final bool leuchtRand;
  const AppDesign(this.id, this.de, this.en, this.helligkeit, this.seed,
      {this.hintergrund, this.flaeche, this.haupt, this.zweit, this.leuchtRand = false});

  String get name => tx(de, en);
  bool get hell => helligkeit == Brightness.light;

  ThemeData get theme {
    var cs = ColorScheme.fromSeed(seedColor: seed, brightness: helligkeit);
    cs = cs.copyWith(
      primary: haupt,
      secondary: zweit,
      tertiary: zweit,
      surface: flaeche ?? hintergrund,
      onPrimary: haupt == null ? null : (ThemeData.estimateBrightnessForColor(haupt!) == Brightness.dark ? Colors.white : Colors.black),
      primaryContainer: haupt?.withAlpha(70),
      onPrimaryContainer: haupt == null ? null : (hell ? Colors.black : Colors.white),
      secondaryContainer: zweit?.withAlpha(60),
      onSecondaryContainer: zweit == null ? null : (hell ? Colors.black : Colors.white),
      surfaceContainerLowest: hintergrund,
      surfaceContainerLow: flaeche,
      surfaceContainer: flaeche,
      surfaceContainerHigh: flaeche == null ? null : Color.lerp(flaeche, hell ? Colors.black : Colors.white, 0.05),
      surfaceContainerHighest: flaeche == null ? null : Color.lerp(flaeche, hell ? Colors.black : Colors.white, 0.09),
    );
    final rand = leuchtRand ? BorderSide(color: cs.primary.withAlpha(150), width: 1.2) : BorderSide.none;
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: hintergrund ?? cs.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: hintergrund ?? cs.surface,
        foregroundColor: leuchtRand ? cs.primary : null,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: flaeche,
        elevation: leuchtRand ? 6 : null,
        shadowColor: leuchtRand ? cs.primary.withAlpha(120) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: rand),
      ),
      navigationBarTheme: hintergrund == null
          ? null
          : NavigationBarThemeData(backgroundColor: flaeche ?? hintergrund, indicatorColor: cs.primary.withAlpha(70)),
    );
  }

  /// Vorschaufarben für die Auswahl
  List<Color> get vorschau {
    final t = theme;
    return [t.scaffoldBackgroundColor, t.colorScheme.surfaceContainer, t.colorScheme.primary, t.colorScheme.secondary];
  }
}

const appDesigns = <AppDesign>[
  AppDesign('gold', 'Gold dunkel (Standard)', 'Gold dark (default)', Brightness.dark, Color(0xFFFFB300)),
  AppDesign('koenigsgold', 'Königsgold', 'Royal gold', Brightness.dark, Color(0xFFD4AF37),
      hintergrund: Color(0xFF0D0B07), flaeche: Color(0xFF1C170C), haupt: Color(0xFFE6C15A), zweit: Color(0xFFB8860B), leuchtRand: true),
  AppDesign('schwarz', 'Mitternacht (AMOLED)', 'Midnight (AMOLED)', Brightness.dark, Color(0xFFFFB300),
      hintergrund: Color(0xFF000000), flaeche: Color(0xFF111111)),
  AppDesign('neon_cyan', 'Neon Cyan', 'Neon cyan', Brightness.dark, Color(0xFF00E5FF),
      hintergrund: Color(0xFF05070D), flaeche: Color(0xFF0C1220), haupt: Color(0xFF00E5FF), zweit: Color(0xFFFF2BD6), leuchtRand: true),
  AppDesign('synthwave', 'Neon Synthwave', 'Neon synthwave', Brightness.dark, Color(0xFFFF2BD6),
      hintergrund: Color(0xFF14002B), flaeche: Color(0xFF220A40), haupt: Color(0xFFFF2BD6), zweit: Color(0xFF00E5FF), leuchtRand: true),
  AppDesign('neon_gruen', 'Neon Grün', 'Neon green', Brightness.dark, Color(0xFF39FF14),
      hintergrund: Color(0xFF020602), flaeche: Color(0xFF0B160B), haupt: Color(0xFF39FF14), zweit: Color(0xFFB2FF59), leuchtRand: true),
  AppDesign('neon_orange', 'Neon Lava', 'Neon lava', Brightness.dark, Color(0xFFFF6D00),
      hintergrund: Color(0xFF0D0503), flaeche: Color(0xFF1E0C06), haupt: Color(0xFFFF6D00), zweit: Color(0xFFFFD600), leuchtRand: true),
  AppDesign('blutmond', 'Blutmond', 'Blood moon', Brightness.dark, Color(0xFFC62828),
      hintergrund: Color(0xFF120506), flaeche: Color(0xFF220B0D), haupt: Color(0xFFFF5252)),
  AppDesign('ozean', 'Ozean', 'Ocean', Brightness.dark, Color(0xFF0277BD)),
  AppDesign('eis', 'Eis', 'Ice', Brightness.dark, Color(0xFF4FC3F7),
      hintergrund: Color(0xFF07131C), flaeche: Color(0xFF0E2130), haupt: Color(0xFF81D4FA), zweit: Color(0xFFE1F5FE)),
  AppDesign('smaragd', 'Smaragd', 'Emerald', Brightness.dark, Color(0xFF2E7D32)),
  AppDesign('mystik', 'Mystik Lila', 'Mystic purple', Brightness.dark, Color(0xFF7E57C2)),
  AppDesign('hell_gold', 'Hell Gold', 'Light gold', Brightness.light, Color(0xFFFFB300)),
  AppDesign('hell_blau', 'Hell Klassisch', 'Light classic', Brightness.light, Color(0xFF1565C0)),
  AppDesign('pastell', 'Pastell', 'Pastel', Brightness.light, Color(0xFFEC407A),
      hintergrund: Color(0xFFFFF7FA), flaeche: Color(0xFFFFFFFF), haupt: Color(0xFFD81B60), zweit: Color(0xFF7E57C2)),
  AppDesign('papier', 'Pergament', 'Parchment', Brightness.light, Color(0xFF8D6E63),
      hintergrund: Color(0xFFF5ECD7), flaeche: Color(0xFFFBF5E6), haupt: Color(0xFF6D4C41), zweit: Color(0xFFB8860B)),
];

/// Gewähltes Design (gespeichert)
class DesignWahl extends ChangeNotifier {
  DesignWahl._();
  static final DesignWahl instanz = DesignWahl._();
  static const _schluessel = 'design';

  String _id = 'gold';
  AppDesign get design => appDesigns.firstWhere((d) => d.id == _id, orElse: () => appDesigns.first);

  Future<void> laden() async {
    final p = await SharedPreferences.getInstance();
    _id = p.getString(_schluessel) ?? 'gold';
    notifyListeners();
  }

  Future<void> setzen(String id) async {
    if (id == _id) return;
    _id = id;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_schluessel, id);
  }
}

/// Auswahl als Kacheln (für die Einstellungen)
class DesignAuswahl extends StatelessWidget {
  const DesignAuswahl({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: DesignWahl.instanz,
        builder: (context, _) {
          final aktiv = DesignWahl.instanz.design.id;
          final t = Theme.of(context);
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in appDesigns)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => DesignWahl.instanz.setzen(d.id),
                child: Container(
                  width: 150,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: d.vorschau[0],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: d.id == aktiv ? t.colorScheme.primary : d.vorschau[2].withAlpha(90), width: d.id == aktiv ? 2.5 : 1),
                    boxShadow: d.leuchtRand ? [BoxShadow(color: d.vorschau[2].withAlpha(80), blurRadius: 8)] : null,
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      for (final c in d.vorschau.skip(1))
                        Container(
                          width: 18,
                          height: 18,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white24)),
                        ),
                      const Spacer(),
                      if (d.id == aktiv) Icon(Icons.check_circle, size: 18, color: d.vorschau[2]),
                    ]),
                    const SizedBox(height: 6),
                    Text(d.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: d.hell ? Colors.black87 : Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                  ]),
                ),
              ),
          ]);
        },
      );
}
