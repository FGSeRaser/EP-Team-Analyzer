// E&P Team-Analyzer – Kriegsregeln (Allianzkrieg)
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Jeder Allianzkrieg hat eine Regel, die bestimmt, welche Helden stark oder schwach sind.
// Wirkung und Empfehlungen nach dem offiziellen Leitfaden „Alliance War Rules – Explained“
// (empiresandpuzzles.com). Genaue Zahlen veröffentlicht Small Giant nicht – die Werte im
// Kampfsimulator sind deshalb Schätzungen, die Richtung (wer profitiert) stimmt.

import 'datenbank.dart';
import 'sprache.dart';

enum KriegsRegel {
  keine,
  blutigerKrieg,
  untoteHorde,
  sturmangriff,
  feldhilfe,
  pfeilhagel,
  manasturm,
  kleefeld,
  kriegsausgleich,
  elementarladung,
  steinverstaerkung,
  angriffsbonus,
  himmelsfeuer,
}

/// Regeln, bei denen eine Farbe dazugehört („Elementarladung (Feuer)“)
bool regelMitFarbe(KriegsRegel r) => r == KriegsRegel.elementarladung || r == KriegsRegel.steinverstaerkung;

String regelName(KriegsRegel r) => switch (r) {
      KriegsRegel.keine => tx('Keine / Standard', 'None / standard'),
      KriegsRegel.blutigerKrieg => tx('Blutiger Krieg', 'Bloody War'),
      KriegsRegel.untoteHorde => tx('Untote Horde', 'Undead Horde'),
      KriegsRegel.sturmangriff => tx('Sturmangriff', 'Rush Attack'),
      KriegsRegel.feldhilfe => tx('Feldhilfe', 'Field Aid'),
      KriegsRegel.pfeilhagel => tx('Pfeilhagel', 'Arrow Barrage'),
      KriegsRegel.manasturm => tx('Manasturm', 'Mana Storm'),
      KriegsRegel.kleefeld => tx('Kleefeld', 'Clover Field'),
      KriegsRegel.kriegsausgleich => tx('Kriegsausgleich', 'War Equalizer'),
      KriegsRegel.elementarladung => tx('Elementarladung', 'Elemental Charge'),
      KriegsRegel.steinverstaerkung => tx('Steinverstärkung', 'Tile Enhancement'),
      KriegsRegel.angriffsbonus => tx('Angriffsbonus', 'Attack Boost'),
      KriegsRegel.himmelsfeuer => tx('Himmelsfeuer', 'Skyfire'),
    };

/// Englischer Name aus dem Spiel (zum Wiedererkennen, wenn das Spiel auf Englisch läuft)
String regelNameEn(KriegsRegel r) => switch (r) {
      KriegsRegel.keine => 'None',
      KriegsRegel.blutigerKrieg => 'Bloody War',
      KriegsRegel.untoteHorde => 'Undead Horde',
      KriegsRegel.sturmangriff => 'Rush Attack',
      KriegsRegel.feldhilfe => 'Field Aid',
      KriegsRegel.pfeilhagel => 'Arrow Barrage',
      KriegsRegel.manasturm => 'Mana Storm',
      KriegsRegel.kleefeld => 'Clover Field',
      KriegsRegel.kriegsausgleich => 'War Equalizer',
      KriegsRegel.elementarladung => 'Elemental Charge',
      KriegsRegel.steinverstaerkung => 'Tile Enhancement',
      KriegsRegel.angriffsbonus => 'Attack Boost',
      KriegsRegel.himmelsfeuer => 'Skyfire',
    };

String regelWirkung(KriegsRegel r) => switch (r) {
      KriegsRegel.keine => tx('Keine Sonderregel.', 'No special rule.'),
      KriegsRegel.blutigerKrieg =>
        tx('Heilung, Wiederbelebung und ähnliche Effekte wirken nicht.', 'Healing, revival and similar effects have no effect.'),
      KriegsRegel.untoteHorde => tx('Jeder Held bekommt einen Skelett-Lakaien, der einen Teil seines Angriffs und Lebens hat – auf beiden Seiten.',
          'Every hero gets a Skeleton Minion that shares part of its attack and HP – on both sides.'),
      KriegsRegel.sturmangriff => tx('Das Mana-Tempo aller Helden ist „sehr schnell“.', 'Mana speed of all heroes is set to Very Fast.'),
      KriegsRegel.feldhilfe => tx('Die verteidigenden Helden heilen sich jede Runde.', 'Defending heroes recover health each turn.'),
      KriegsRegel.pfeilhagel => tx('Die angreifenden Helden bekommen regelmäßig Schaden – abhängig von ihrem aktuellen Leben.',
          'Attacking heroes take periodic damage based on their current health.'),
      KriegsRegel.manasturm => tx('Alle Helden bekommen regelmäßig Mana dazu.', 'All heroes periodically gain mana.'),
      KriegsRegel.kleefeld => tx('Jeder Held hat eine Chance, seine Spezialfähigkeit mehrmals hintereinander zu zünden.',
          'Each hero has a chance to cast its special skill several times in a row.'),
      KriegsRegel.kriegsausgleich => tx('Entfernt regelmäßig alle Statuseffekte und Stapel von allen Helden (nicht die dauerhaften).',
          'Periodically removes all status effects and stacks from all heroes (not interminable ones).'),
      KriegsRegel.elementarladung => tx('Helden der genannten Farbe bekommen zusätzliche Bonus-Effekte.', 'Heroes of the named element gain bonus status effects.'),
      KriegsRegel.steinverstaerkung =>
        tx('Die Steine der genannten Farbe werden verstärkt – Helden dieser Farbe profitieren.', 'Tiles of the named element are enhanced – heroes of that element benefit.'),
      KriegsRegel.angriffsbonus => tx('Die Verteidiger bekommen regelmäßig einen Angriffsbonus, der sich aufbaut – schnell und hart zuschlagen.',
          'Defenders periodically get an attack boost that builds up – hit hard and fast.'),
      KriegsRegel.himmelsfeuer => tx('Hilfsdrachen sind aktiv (jeder einmal pro Angriff, Boni stapeln sich in der Kette). Die Helden ändern sich kaum – die Drachen-Reihenfolge zählt.',
          'Assist Dragons are enabled (each once per attack, bonuses stack in a chain). Heroes matter less – dragon order counts.'),
    };

/// Wer bei der Regel stark / schwach ist (für die Erklärung in der App)
({String gut, String schlecht}) regelEmpfehlung(KriegsRegel r) => switch (r) {
      KriegsRegel.keine => (gut: '', schlecht: ''),
      KriegsRegel.blutigerKrieg => (
          gut: tx('Reine Schadenshelden, Verteidigung runter, Angriff hoch, Gegenangriff, Schaden über Zeit, Lakaien',
              'Pure damage dealers, defense down, attack up, counterattack, damage over time, minions'),
          schlecht: tx('Heiler, Heilung über Zeit, Wiederbeleber, Lebensraub', 'Healers, heal over time, revivers, lifesteal')
        ),
      KriegsRegel.untoteHorde => (
          gut: tx('Helden mit Lakaien-Synergie und alle, die von einem Lebenspuffer profitieren', 'Minion-synergy heroes and heroes that benefit from a free HP buffer'),
          schlecht: tx('Anti-Lakaien-Helden (die Skelette helfen beiden Seiten)', 'Anti-minion heroes (the skeletons help both sides)')
        ),
      KriegsRegel.sturmangriff => (
          gut: tx('Langsame und sehr langsame Helden (starke Fähigkeiten, jetzt schnell), Mana-Kontrolle, starker Auftakt (Nuke, Verteidigung runter)',
              'Slow and very slow heroes (big specials, now fast), mana control, strong openers (nukes, defense down)'),
          schlecht: tx('Schnelle Helden verlieren ihren Vorteil, Mana-Helfer sind nutzlos', 'Fast heroes lose their edge, mana boosters are useless')
        ),
      KriegsRegel.feldhilfe => (
          gut: tx('Burst-Schaden, Verteidigung runter, Mana-Kontrolle, schnelle Nuker, Heilung blockieren',
              'Burst damage, defense down, mana control, fast nukers, heal block'),
          schlecht: tx('Langsames Zermürben und Einzelziel-Kleinschaden – die Heilung ist schneller', 'Slow attrition and single-target chip damage – the healing outpaces it')
        ),
      KriegsRegel.pfeilhagel => (
          gut: tx('Viel Leben und Verteidigung, Tanks, Heiler, Schadensschilde', 'High HP and defense, tanks, healers, damage shields'),
          schlecht: tx('Zerbrechliche Sniper und Zauberer (Sorcerer) mit wenig Leben', 'Fragile low-HP snipers and sorcerers')
        ),
      KriegsRegel.manasturm => (
          gut: tx('Langsame Helden und Mana-Kontrolle', 'Slower heroes and mana control'),
          schlecht: tx('Mana-Aushungern und schnelle Helden', 'Mana starvation and fast heroes')
        ),
      KriegsRegel.kleefeld => (
          gut: tx('Starke Spezialfähigkeiten: große Nukes, starke Heilung, schwere Schwächungen', 'High-impact specials: big nukes, strong heals, heavy debuffs'),
          schlecht: tx('Schwache Spezialfähigkeiten (die Wiederholung ist Zufall)', 'Weak specials (the repeat is random)')
        ),
      KriegsRegel.kriegsausgleich => (
          gut: tx('Burst- und Direktschaden, schnelle Helden, die oft neu zünden', 'Burst and direct damage, fast re-casters'),
          schlecht: tx('Helden, die mit Stapeln aufbauen, Schaden über Zeit, Dauer-Kontrolle', 'Stack-builders, damage over time, sustained control')
        ),
      KriegsRegel.elementarladung => (
          gut: tx('Helden der verstärkten Farbe – im Angriff und in der Verteidigung stapeln', 'Heroes of the boosted color – stack them on offense and defense'),
          schlecht: tx('Andere Farben bekommen nichts', 'Other colors gain nothing')
        ),
      KriegsRegel.steinverstaerkung => (
          gut: tx('Helden der verstärkten Farbe', 'Heroes of the enhanced color'),
          schlecht: tx('Andere Farben profitieren nicht', 'Other colors don\'t benefit')
        ),
      KriegsRegel.angriffsbonus => (
          gut: tx('Harte Schläger und Sniper – den Gegner erledigen, bevor sein Bonus wächst', 'Hard hitters and snipers – finish the enemy before the boost grows'),
          schlecht: tx('Langsame Teams, die auf Zeit spielen', 'Slow teams that play for time')
        ),
      KriegsRegel.himmelsfeuer => (
          gut: tx('Teams, die die Drachen in der passenden Farbe verketten', 'Teams built to chain the dragons, especially element-matched'),
          schlecht: ''
        ),
    };

/// Kurzer Spieltipp zur Regel (für den Spielplan eines Teams)
String regelTipp(KriegsRegel r, {String? farbe}) => switch (r) {
      KriegsRegel.keine => '',
      KriegsRegel.blutigerKrieg => tx('Blutiger Krieg: Keine Heilung, keine Wiederbelebung – schnell Schaden machen, Verteidigung runter und Angriff hoch direkt vor den großen Treffern.',
          'Bloody War: no healing, no revives – deal damage fast, fire defense down and attack up right before the big hits.'),
      KriegsRegel.untoteHorde => tx('Untote Horde: Jeder hat ein Skelett als Puffer – Flächenschaden räumt die Skelette der Gegner, Einzelziel-Treffer prallen erst am Skelett ab.',
          'Undead Horde: everyone has a skeleton buffer – AoE clears the enemy skeletons, single hits bounce off the skeleton first.'),
      KriegsRegel.sturmangriff => tx('Sturmangriff: Alle laden sehr schnell – auch der Gegner. Mana-Kontrolle früh zünden, dann die großen Fähigkeiten.',
          'Rush Attack: everyone charges very fast – the enemy too. Fire mana control early, then the big specials.'),
      KriegsRegel.feldhilfe => tx('Feldhilfe: Die Gegner heilen sich jede Runde – Schaden bündeln und einen Helden nach dem anderen erledigen, nicht verteilen.',
          'Field Aid: enemies heal every turn – focus damage and take out one hero at a time, don\'t spread it.'),
      KriegsRegel.pfeilhagel => tx('Pfeilhagel: Eure Helden verlieren regelmäßig Leben – Heilung nicht zu früh verbrauchen und zügig angreifen.',
          'Arrow Barrage: your heroes lose health periodically – don\'t waste healing early and attack swiftly.'),
      KriegsRegel.manasturm => tx('Manasturm: Regelmäßig Mana für alle – auch der Gegner zündet öfter. Reinigen und Mana-Kontrolle bereithalten.',
          'Mana Storm: periodic mana for everyone – the enemy fires more often too. Keep cleanse and mana control ready.'),
      KriegsRegel.kleefeld => tx('Kleefeld: Fähigkeiten können mehrfach zünden – die stärksten Fähigkeiten zuerst nutzen, wenn der Gegner geschwächt ist.',
          'Clover Field: specials can fire several times – use the strongest ones when the enemy is weakened.'),
      KriegsRegel.kriegsausgleich => tx('Kriegsausgleich: Effekte werden regelmäßig gelöscht – Buffs und Debuffs nur direkt vor dem Schaden zünden.',
          'War Equalizer: effects get wiped periodically – fire buffs and debuffs right before the damage.'),
      KriegsRegel.elementarladung => tx('Elementarladung${farbe == null ? '' : ' (${_farbe(farbe)})'}: Die Helden dieser Farbe bekommen Bonus-Effekte – ihre Steine bevorzugt kombinieren.',
          'Elemental Charge${farbe == null ? '' : ' (${_farbe(farbe)})'}: heroes of this color gain bonus effects – prefer their tiles.'),
      KriegsRegel.steinverstaerkung => tx('Steinverstärkung${farbe == null ? '' : ' (${_farbe(farbe)})'}: Steine dieser Farbe sind verstärkt – möglichst oft diese Farbe kombinieren.',
          'Tile Enhancement${farbe == null ? '' : ' (${_farbe(farbe)})'}: tiles of this color are enhanced – match that color as often as possible.'),
      KriegsRegel.angriffsbonus => tx('Angriffsbonus: Der Gegner wird mit der Zeit immer stärker – schnell durchbrechen, nicht auf Zeit spielen.',
          'Attack Boost: the enemy grows stronger over time – break through fast, don\'t play for time.'),
      KriegsRegel.himmelsfeuer => tx('Himmelsfeuer: Hilfsdrachen in der Kette einsetzen – gleiche Farbe hintereinander gibt den größten Bonus.',
          'Skyfire: chain the assist dragons – the same color in a row gives the biggest bonus.'),
    };

String _farbe(String e) => switch (e) {
      'rot' => tx('Feuer', 'Fire'),
      'blau' => tx('Eis', 'Ice'),
      'gruen' => tx('Natur', 'Nature'),
      'gelb' => tx('Heilig', 'Holy'),
      'lila' => tx('Finster', 'Dark'),
      _ => e,
    };

const _heilFx = ['heal', 'heal_ot', 'health_boost', 'lifesteal', 'heal_up'];
const _belebenFx = ['revive', 'self_revive'];
const _dotFx = ['dot', 'dot_poison', 'dot_burn', 'dot_bleed', 'dot_frost', 'dot_water', 'dot_sand', 'dot_curse', 'dot_other'];
const _manaKontrolleFx = ['mana_debuff', 'mana_cut', 'special_block'];
const _vertRunterFx = ['def_down', 'elem_def_down', 'dmg_taken_up'];

/// Wie gut passt ein Held zur Regel? Etwa −0,3 … +0,3 (0 = neutral) und der Grund.
/// [hauptRolle]: tank, heiler, sniper, flaeche, unterstuetzer, sonstiges
/// [haltbarkeit]/[schlagkraft]: 1.0 ≈ aktueller, voll ausgebauter 5★-Held
({double wert, String? gut, String? schlecht}) regelHeld(KriegsRegel r, Held h,
    {String? farbe, required String hauptRolle, double haltbarkeit = 1, double schlagkraft = 1}) {
  final fx = h.effekte;
  bool hat(List<String> l) => l.any(fx.contains);
  final langsam = h.tempoId == 'slow' || h.tempoId == 'very_slow';
  final schnell = h.tempoId == 'fast' || h.tempoId == 'very_fast';
  final flaeche = hat(const ['hit_aoe', 'hit_three']);
  final treffer = hat(const ['hit_aoe', 'hit_three', 'hit_single', 'extra_attack', 'hit_spread', 'hit_chain']);
  switch (r) {
    case KriegsRegel.keine:
    case KriegsRegel.himmelsfeuer:
      return (wert: 0.0, gut: null, schlecht: null);

    case KriegsRegel.blutigerKrieg:
      var w = 0.0;
      if (hauptRolle == 'heiler') {
        return (
          wert: -0.30,
          gut: null,
          schlecht: tx('ist vor allem Heiler – im Blutigen Krieg wirkt die Heilung nicht', 'is mainly a healer – healing does nothing in Bloody War')
        );
      }
      final heilAnteil = hat(_heilFx) || hat(_belebenFx);
      if (heilAnteil) w -= 0.06;
      if (flaeche) w += 0.07;
      if (hat(_vertRunterFx)) w += 0.07;
      if (fx.contains('atk_up') || fx.contains('crit_up')) w += 0.05;
      if (fx.contains('counter')) w += 0.05;
      if (hat(_dotFx)) w += 0.05;
      if (hat(const ['minions', 'mega_minions'])) w += 0.04;
      if (fx.contains('hit_single') && !flaeche) w += 0.03;
      return (
        wert: w,
        gut: w > 0.05 ? tx('macht Schaden ohne auf Heilung angewiesen zu sein', 'deals damage without relying on healing') : null,
        schlecht: heilAnteil && w <= 0 ? tx('ein Teil seiner Fähigkeit (Heilung/Wiederbelebung) verpufft', 'part of the special (heal/revive) is wasted') : null
      );

    case KriegsRegel.untoteHorde:
      var w = 0.0;
      if (hat(const ['minions', 'mega_minions'])) w += 0.12;
      if (hat(const ['minion_destroy', 'minion_block'])) w -= 0.07;
      if (fx.contains('health_boost') || fx.contains('share_damage')) w += 0.03;
      if (flaeche) w += 0.03;
      return (
        wert: w,
        gut: w >= 0.1
            ? tx('arbeitet mit Lakaien – passt perfekt zur Untoten Horde', 'works with minions – perfect for Undead Horde')
            : (w > 0.02 ? tx('Flächenschaden räumt die Skelette der Gegner ab', 'AoE clears the enemy skeletons') : null),
        schlecht: w < 0 ? tx('Anti-Lakaien-Effekt trifft auch die eigenen Skelette – hier eher schwach', 'anti-minion effect – the skeletons help both sides, weak here') : null
      );

    case KriegsRegel.sturmangriff:
      var w = 0.0;
      if (h.tempoId == 'very_slow') w += 0.14;
      if (h.tempoId == 'slow') w += 0.10;
      if (h.tempoId == 'fast') w -= 0.06;
      if (h.tempoId == 'very_fast') w -= 0.09;
      if (hat(const ['mana_up', 'mana_gain'])) w -= 0.10;
      if (hat(_manaKontrolleFx)) w += 0.06;
      if (flaeche && langsam) w += 0.03;
      if (hat(_vertRunterFx)) w += 0.02;
      return (
        wert: w,
        gut: langsam ? tx('langsam mit starker Fähigkeit – lädt jetzt sehr schnell', 'slow with a big special – now charges very fast') : (hat(_manaKontrolleFx) ? tx('Mana-Kontrolle ist bei Sturmangriff Gold wert', 'mana control is gold in Rush Attack') : null),
        schlecht: hat(const ['mana_up', 'mana_gain'])
            ? tx('Mana-Helfer – bei Sturmangriff ohne Nutzen', 'mana booster – useless in Rush Attack')
            : (schnell ? tx('schnell – verliert seinen Tempo-Vorteil', 'fast – loses the speed advantage') : null)
      );

    case KriegsRegel.feldhilfe:
      var w = 0.0;
      if (flaeche) w += 0.06;
      if (hat(_vertRunterFx)) w += 0.06;
      if (hat(_manaKontrolleFx)) w += 0.05;
      if (schnell && treffer) w += 0.04;
      if (fx.contains('heal_block')) w += 0.09;
      if (hat(_dotFx) && !flaeche && !fx.contains('hit_single')) w -= 0.05;
      if (hauptRolle == 'sniper' && !hat(_vertRunterFx)) w -= 0.02;
      return (
        wert: w,
        gut: fx.contains('heal_block')
            ? tx('senkt die Heilung der Gegner – kontert Feldhilfe direkt', 'cuts enemy healing – counters Field Aid directly')
            : (w > 0.05 ? tx('Burst-Schaden gegen die Dauerheilung', 'burst damage against the constant healing') : null),
        schlecht: w < 0 ? tx('zu langsamer Schaden – die Feldhilfe heilt schneller', 'damage too slow – Field Aid heals faster') : null
      );

    case KriegsRegel.pfeilhagel:
      var w = 0.15 * (haltbarkeit - 0.85).clamp(-0.6, 0.4);
      if (hat(const ['heal', 'heal_ot'])) w += 0.06;
      if (hat(const ['health_boost', 'dmg_reduction', 'def_up', 'share_damage'])) w += 0.05;
      if (h.klasseKey == 'sorcerer') w -= 0.05;
      if (hauptRolle == 'sniper' && haltbarkeit < 0.85) w -= 0.05;
      return (
        wert: w,
        gut: w > 0.05 ? tx('robust bzw. heilt/schützt – hält den Pfeilhagel aus', 'sturdy or heals/protects – withstands the arrows') : null,
        schlecht: w < -0.02 ? tx('zerbrechlich – der Pfeilhagel zehrt an ihm', 'fragile – the arrows wear it down') : null
      );

    case KriegsRegel.manasturm:
      var w = 0.0;
      if (h.tempoId == 'very_slow') w += 0.10;
      if (h.tempoId == 'slow') w += 0.08;
      if (h.tempoId == 'fast') w -= 0.04;
      if (h.tempoId == 'very_fast') w -= 0.06;
      if (hat(_manaKontrolleFx)) w += 0.05;
      if (hat(const ['mana_up', 'mana_gain'])) w -= 0.05;
      return (
        wert: w,
        gut: langsam ? tx('langsam – der Manasturm lädt ihn schnell auf', 'slow – the mana storm charges it quickly') : null,
        schlecht: schnell ? tx('schnell – profitiert kaum vom Manasturm', 'fast – barely benefits from the storm') : null
      );

    case KriegsRegel.kleefeld:
      var w = 0.0;
      if (flaeche) w += 0.06;
      if (hat(_vertRunterFx) || fx.contains('atk_down') || hat(_manaKontrolleFx)) w += 0.03;
      if (hauptRolle == 'heiler' && fx.contains('heal')) w += 0.03;
      if (h.tempoId == 'very_fast' && !flaeche) w -= 0.02;
      return (
        wert: w,
        gut: w >= 0.06 ? tx('starke Fähigkeit – doppelt gezündet ein Volltreffer', 'big special – a jackpot when it fires twice') : null,
        schlecht: null
      );

    case KriegsRegel.kriegsausgleich:
      var w = 0.0;
      if (treffer) w += 0.04;
      if (h.tempoId == 'fast') w += 0.04;
      if (h.tempoId == 'very_fast') w += 0.05;
      if (hat(_dotFx)) w -= 0.05;
      if (fx.contains('mana_debuff')) w -= 0.03;
      if (fx.contains('heal_ot')) w -= 0.03;
      if (!treffer && (fx.contains('atk_up') || hat(_vertRunterFx))) w -= 0.02;
      return (
        wert: w,
        gut: schnell && treffer ? tx('schneller Direktschaden – zündet neu, bevor gelöscht wird', 'fast direct damage – fires again before the wipe') : null,
        schlecht: w < 0 ? tx('baut auf Dauer-Effekte – der Kriegsausgleich löscht sie', 'relies on lasting effects – the equalizer wipes them') : null
      );

    case KriegsRegel.elementarladung:
    case KriegsRegel.steinverstaerkung:
      if (farbe == null) return (wert: 0.0, gut: null, schlecht: null);
      if (h.element == farbe) {
        return (
          wert: 0.18,
          gut: tx('hat die verstärkte Farbe ${_farbe(farbe)}', 'has the boosted color ${_farbe(farbe)}'),
          schlecht: null
        );
      }
      return (wert: 0.0, gut: null, schlecht: null);

    case KriegsRegel.angriffsbonus:
      var w = 0.10 * (schlagkraft - 0.85).clamp(-0.5, 0.4);
      if (hauptRolle == 'sniper') w += 0.04;
      if (flaeche) w += 0.03;
      if (langsam && !flaeche) w -= 0.03;
      return (
        wert: w,
        gut: w > 0.04 ? tx('schlägt hart zu – erledigt den Gegner, bevor sein Bonus wächst', 'hits hard – finishes the enemy before the boost grows') : null,
        schlecht: w < -0.02 ? tx('zu langsam – der Gegner wird währenddessen stärker', 'too slow – the enemy keeps getting stronger') : null
      );
  }
}
