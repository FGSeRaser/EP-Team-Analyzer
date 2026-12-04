// E&P Team-Analyzer – Zieh-Chancen (wie empuzzled.com/pull-calculator)
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Jeder Zug ist unabhängig: Chance auf mindestens k Treffer bei n Zügen
// mit Chance p pro Zug = 1 − Σ_{i<k} C(n,i)·p^i·(1−p)^(n−i)

import 'dart:math' as math;

class PullRechner {
  /// Chance (0..1), in [n] Zügen mindestens [k] Treffer zu haben; [p] = Chance pro Zug (0..1)
  static double mindestens(double p, int n, {int k = 1}) {
    if (k <= 0) return 1;
    if (p <= 0 || n < k) return 0;
    if (p >= 1) return 1;
    if (k == 1) return 1 - math.pow(1 - p, n).toDouble();
    // Σ_{i<k} über Logarithmen, damit es auch bei 1000 Zügen stabil bleibt
    var summe = 0.0;
    var logC = 0.0; // log C(n, 0)
    final lp = math.log(p), lq = math.log(1 - p);
    for (var i = 0; i < k; i++) {
      if (i > 0) logC += math.log((n - i + 1) / i);
      summe += math.exp(logC + i * lp + (n - i) * lq);
    }
    return (1 - summe).clamp(0.0, 1.0);
  }

  /// Wie viele Züge braucht man, um mit [ziel] (0..1) Sicherheit [k] Treffer zu haben? (null = über [max])
  static int? zuegeFuer(double p, double ziel, {int k = 1, int max = 5000}) {
    if (p <= 0) return null;
    if (k == 1) {
      if (p >= 1) return 1;
      final n = (math.log(1 - ziel) / math.log(1 - p)).ceil();
      return n > max ? null : math.max(n, 1);
    }
    // Binäre Suche (die Chance steigt mit jedem Zug)
    var lo = k, hi = max;
    if (mindestens(p, hi, k: k) < ziel) return null;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (mindestens(p, mid, k: k) >= ziel) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  /// Im Schnitt nötige Züge für [k] Treffer
  static double schnitt(double p, {int k = 1}) => p <= 0 ? double.infinity : k / p;

  /// Chance pro Zug für „einer von mehreren“ (z. B. Featured-Held ODER Held des Monats)
  static double oder(Iterable<double> chancen) => 1 - chancen.fold(1.0, (a, c) => a * (1 - c));
}
