// E&P Team-Analyzer – Kriegs-Screenshots (Angriffsinfos) lesen: Wörter mit Position und Farbe
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../daten/krieg_verlauf.dart';
import 'erkennung.dart';
import 'screenshot.dart';

/// Ist die Schrift in diesem Kasten rot/rosa? (Gegner im Angriffsverlauf)
bool _schriftRot(Bild b, double x0, double y0, double x1, double y1) {
  var hell = 0, rot = 0;
  final xa = x0.clamp(0, b.w - 1).toInt(), xb = x1.clamp(0, b.w - 1).toInt();
  final ya = y0.clamp(0, b.h - 1).toInt(), yb = y1.clamp(0, b.h - 1).toInt();
  for (var y = ya; y <= yb; y += 1) {
    for (var x = xa; x <= xb; x += 1) {
      final r = b.r(x, y), g = b.g(x, y), bl = b.b(x, y);
      final m = r > g ? (r > bl ? r : bl) : (g > bl ? g : bl);
      if (m < 150) continue; // dunkler Rand/Hintergrund
      hell++;
      if (r - g > 45 && r - bl > 20) rot++;
    }
  }
  return hell > 8 && rot / hell > 0.3;
}

/// Ist der Zeilen-Hintergrund neben dem Wort rot? (Gegner in der Top-Angreifer-Liste)
bool _hintergrundRot(Bild b, double x0, double y0, double x1, double y1) {
  var r = 0, bl = 0, n = 0;
  final ya = (y0 + (y1 - y0) * 0.2).clamp(0, b.h - 1).toInt(), yb = (y1 - (y1 - y0) * 0.2).clamp(0, b.h - 1).toInt();
  for (final xs in [
    [x1 + 6, x1 + 40],
    [x0 - 40, x0 - 6],
  ]) {
    final xa = xs[0].clamp(0, b.w - 1).toInt(), xb = xs[1].clamp(0, b.w - 1).toInt();
    for (var y = ya; y <= yb; y += 2) {
      for (var x = xa; x <= xb; x += 2) {
        r += b.r(x, y);
        bl += b.b(x, y);
        n++;
      }
    }
  }
  return n > 0 && (r - bl) / n > 25;
}

/// Wörter (Elemente) mit Position und Farbe aus dem Screenshot lesen
Future<List<KriegWort>> kriegWoerterLesen(Screenshot s) async {
  if (s.pfad == null || s.originalBreite == 0) return const [];
  final erkenner = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final erg = await erkenner.processImage(InputImage.fromFilePath(s.pfad!));
    final f = s.bild.w / s.originalBreite;
    final out = <KriegWort>[];
    for (final block in erg.blocks) {
      for (final zeile in block.lines) {
        for (final e in zeile.elements) {
          final r = e.boundingBox;
          final x0 = r.left * f, y0 = r.top * f, x1 = r.right * f, y1 = r.bottom * f;
          out.add(KriegWort(e.text, x0, y0, x1, y1,
              rot: _schriftRot(s.bild, x0, y0, x1, y1), rotHinten: _hintergrundRot(s.bild, x0, y0, x1, y1)));
        }
      }
    }
    return out;
  } catch (_) {
    return const [];
  } finally {
    await erkenner.close();
  }
}

/// Einen Kriegs-Screenshot komplett auswerten
Future<KriegSeite> kriegScreenshotLesen(Screenshot s) async {
  final w = await kriegWoerterLesen(s);
  return kriegSeiteLesen(w, s.bild.w.toDouble(), s.bild.h.toDouble());
}
