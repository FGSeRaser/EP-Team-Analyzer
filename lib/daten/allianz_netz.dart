// E&P Team-Analyzer – Allianz-Verbindung (Supabase, nur öffentlicher Schlüssel)
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Jedes Gerät bekommt eine zufällige Spieler-ID mit Geheimnis (lokal gespeichert).
// Alles läuft über geprüfte Server-Funktionen (supabase/ep_allianz.sql).

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'krieg_auswertung.dart';
import 'sprache.dart';

const _url = 'https://jepxpqlriubrqreuqwbl.supabase.co';
const _schluessel = 'sb_publishable_D23vQvVhjw4Ddj_JzZCdzg_04q3aRku';

/// Inhalt des QR-Codes zum Beitreten
String qrInhalt(String code) => 'EPTA-ALLIANZ:$code';

/// Code aus QR-Inhalt oder Eingabe (8 Zeichen, Bindestriche/Leerzeichen egal)
String? codeAus(String roh) {
  var s = roh.trim().toUpperCase();
  if (s.startsWith('EPTA-ALLIANZ:')) s = s.substring('EPTA-ALLIANZ:'.length);
  s = s.replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^[A-Z0-9]{8}$').hasMatch(s) ? s : null;
}

class AllianzMitglied {
  final String id, name, rang;
  final DateTime? gesehen;
  const AllianzMitglied(this.id, this.name, this.rang, this.gesehen);
}

class AllianzInfo {
  final String name, code, rang;
  final List<AllianzMitglied> mitglieder;
  const AllianzInfo(this.name, this.code, this.rang, this.mitglieder);
  bool get darfEintragen => rang == 'anfuehrer' || rang == 'vize';
  bool get istAnfuehrer => rang == 'anfuehrer';
}

class ChatNachricht {
  final int id;
  final String? von;
  final String name, text;
  final DateTime zeit;
  const ChatNachricht(this.id, this.von, this.name, this.text, this.zeit);
}

class GespeicherterKrieg {
  final int? id; // null = nur auf diesem Gerät
  final KriegAuswertung auswertung;
  final String? von;
  final DateTime? geaendert;
  const GespeicherterKrieg(this.id, this.auswertung, {this.von, this.geaendert});
}

class AllianzFehler implements Exception {
  final String text;
  AllianzFehler(this.text);
  @override
  String toString() => text;
}

class AllianzNetz {
  AllianzNetz._();
  static final AllianzNetz i = AllianzNetz._();

  String? id, _geheim;
  String name = '';

  bool get angemeldet => id != null;

  Future<void> laden() async {
    final p = await SharedPreferences.getInstance();
    id = p.getString('allianz_id');
    _geheim = p.getString('allianz_geheim');
    name = p.getString('allianz_name') ?? '';
  }

  /// Einmalig: Spieler anlegen (mit Spielername aus E&P)
  Future<void> anmelden(String spielername) async {
    await laden();
    final p = await SharedPreferences.getInstance();
    if (id == null) {
      final r = Random.secure();
      final geheim = base64Url.encode(List<int>.generate(24, (_) => r.nextInt(256)));
      final neu = await _rpc('ep_anmelden', {'p_geheim': geheim, 'p_name': spielername.trim()}) as String;
      id = neu;
      _geheim = geheim;
      await p.setString('allianz_id', neu);
      await p.setString('allianz_geheim', geheim);
    } else {
      await _mit('ep_name_setzen', {'p_name': spielername.trim()});
    }
    name = spielername.trim();
    await p.setString('allianz_name', name);
  }

  Future<String> gruenden(String allianzName) async => await _mit('ep_allianz_gruenden', {'p_name': allianzName.trim()}) as String;
  Future<String> beitreten(String code) async => await _mit('ep_allianz_beitreten', {'p_code': code}) as String;
  Future<void> verlassen() => _mit('ep_allianz_verlassen', {});
  Future<String> codeNeu() async => await _mit('ep_code_neu', {}) as String;
  Future<void> rangSetzen(String ziel, String rang) => _mit('ep_rang_setzen', {'p_ziel': ziel, 'p_rang': rang});

  Future<AllianzInfo?> info() async {
    if (!angemeldet) return null;
    final j = await _mit('ep_allianz_info', {});
    if (j == null) return null;
    final m = j as Map<String, dynamic>;
    return AllianzInfo(
      m['name'] as String,
      m['code'] as String,
      m['rang'] as String,
      [
        for (final x in (m['mitglieder'] as List? ?? const []))
          AllianzMitglied(x['id'] as String, (x['name'] ?? '') as String, (x['rang'] ?? 'mitglied') as String,
              DateTime.tryParse((x['gesehen'] ?? '') as String)),
      ],
    );
  }

  // ------------------------------------------------------------------ Kriege
  Future<List<GespeicherterKrieg>> kriege() async {
    final l = await _mit('ep_kriege', {}) as List;
    final out = [
      for (final x in l)
        GespeicherterKrieg((x['id'] as num).toInt(), KriegAuswertung.ausJson(Map<String, dynamic>.from(x['daten'] as Map)),
            von: x['von'] as String?, geaendert: DateTime.tryParse((x['geaendert'] ?? '') as String)),
    ];
    // Für unterwegs ohne Netz merken
    final p = await SharedPreferences.getInstance();
    await p.setString('kriege_cache', jsonEncode([
      for (final k in out) {'id': k.id, 'von': k.von, 'daten': k.auswertung.toJson()},
    ]));
    return out;
  }

  Future<List<GespeicherterKrieg>> kriegeAusCache() async {
    final p = await SharedPreferences.getInstance();
    try {
      final l = jsonDecode(p.getString('kriege_cache') ?? '[]') as List;
      return [
        for (final x in l)
          GespeicherterKrieg((x['id'] as num?)?.toInt(), KriegAuswertung.ausJson(Map<String, dynamic>.from(x['daten'] as Map)),
              von: x['von'] as String?),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<int> kriegSpeichern(int? kriegId, KriegAuswertung k) async =>
      ((await _mit('ep_krieg_speichern', {'p_krieg_id': kriegId, 'p_daten': k.toJson()})) as num).toInt();
  Future<void> kriegLoeschen(int kriegId) => _mit('ep_krieg_loeschen', {'p_krieg_id': kriegId});

  /// Kriege nur auf diesem Gerät (ohne Allianz)
  Future<List<KriegAuswertung>> lokaleKriege() async {
    final p = await SharedPreferences.getInstance();
    try {
      return [
        for (final x in jsonDecode(p.getString('kriege_lokal') ?? '[]') as List)
          KriegAuswertung.ausJson(Map<String, dynamic>.from(x as Map)),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> lokaleKriegeSpeichern(List<KriegAuswertung> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('kriege_lokal', jsonEncode([for (final k in l) k.toJson()]));
  }

  // ------------------------------------------------------------------ Chat
  Future<void> senden(String text) => _mit('ep_chat_senden', {'p_text': text});

  Future<List<ChatNachricht>> lesen(int nach) async {
    final l = await _mit('ep_chat_lesen', {'p_nach': nach}) as List;
    return [
      for (final x in l)
        ChatNachricht((x['id'] as num).toInt(), x['von'] as String?, (x['name'] ?? '') as String, (x['text'] ?? '') as String,
            DateTime.tryParse(x['zeit'] as String)?.toLocal() ?? DateTime.now()),
    ];
  }

  // ------------------------------------------------------------------ intern
  Future<Object?> _mit(String fn, Map<String, Object?> args) {
    if (id == null || _geheim == null) throw AllianzFehler(tx('Erst deinen Spielernamen eintragen.', 'Enter your player name first.'));
    return _rpc(fn, {'p_id': id, 'p_geheim': _geheim, ...args});
  }

  Future<Object?> _rpc(String fn, Map<String, Object?> args) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await c.postUrl(Uri.parse('$_url/rest/v1/rpc/$fn'));
      req.headers
        ..set('apikey', _schluessel)
        ..set('Authorization', 'Bearer $_schluessel')
        ..contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(args)));
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 300) {
        String meldung = text;
        try {
          meldung = (jsonDecode(text) as Map)['message'] as String? ?? text;
        } catch (_) {}
        if (res.statusCode == 404 || meldung.contains('Could not find the function')) {
          throw AllianzFehler(tx('Allianz-Server ist noch nicht eingerichtet (SQL fehlt).', 'Alliance server not set up yet (SQL missing).'));
        }
        throw AllianzFehler(meldung);
      }
      return text.isEmpty ? null : jsonDecode(text);
    } on SocketException {
      throw AllianzFehler(tx('Keine Verbindung – Internet prüfen.', 'No connection – check the internet.'));
    } finally {
      c.close();
    }
  }
}
