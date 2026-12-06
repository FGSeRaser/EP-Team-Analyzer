// E&P Team-Analyzer – letztes Scan-Foto ansehen (zur Fehlersuche)
// Autor: FGSeRaser – https://github.com/FGSeRaser

import 'dart:io';

import 'package:flutter/material.dart';

import '../daten/sprache.dart';
import 'auto_scan.dart';

void scanFotoZeigen(BuildContext context) {
  final pfad = AutoScan.letztesFoto;
  if (pfad == null || !File(pfad).existsSync()) return;
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(tx('Letztes Scan-Foto', 'Last scan photo'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          Text(AutoScan.diagnose, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          InteractiveViewer(maxScale: 5, child: Image.file(File(pfad))),
        ]),
      ),
    ),
  );
}
