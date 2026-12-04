// E&P Team-Analyzer – Benachrichtigungen für neue Allianz-Nachrichten
// Autor: FGSeRaser – https://github.com/FGSeRaser
//
// Wird von der App, der Overlay-Blase und dem Hintergrund-Check (alle ~15 Min.) benutzt.

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'allianz_netz.dart';
import 'sprache.dart';

class Benachrichtigung {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _bereit = false;

  static Future<void> _init() async {
    if (_bereit) return;
    await _plugin.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    _bereit = true;
  }

  /// Android 13+: einmal um Erlaubnis fragen
  static Future<bool> erlauben() async {
    await _init();
    final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await a?.requestNotificationsPermission() ?? true;
  }

  static Future<bool> an() async => (await SharedPreferences.getInstance()).getBool('benachrichtigung_an') ?? true;
  static Future<void> setzen(bool v) async => (await SharedPreferences.getInstance()).setBool('benachrichtigung_an', v);

  static Future<void> zeigen(int id, String titel, String text) async {
    await _init();
    await _plugin.show(
      id,
      titel,
      text,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'allianz_chat',
          'Allianz-Chat',
          channelDescription: 'Neue Nachrichten deiner Allianz',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}

/// Merkt sich, welche Nachrichten schon gemeldet/gelesen sind
class ChatWaechter {
  static const _gemeldet = 'chat_gemeldet';
  static const _gelesen = 'chat_gelesen';

  /// Chat wurde angesehen: alles bis [id] gilt als gelesen
  static Future<void> gelesenBis(int id) async {
    final p = await SharedPreferences.getInstance();
    if ((p.getInt(_gelesen) ?? 0) < id) await p.setInt(_gelesen, id);
    if ((p.getInt(_gemeldet) ?? 0) < id) await p.setInt(_gemeldet, id);
  }

  /// Neue Nachrichten holen, melden (wenn erwünscht) und die Zahl ungelesener zurückgeben
  static Future<int> pruefen({bool melden = true}) async {
    final netz = AllianzNetz.i;
    await netz.laden();
    if (!netz.angemeldet) return 0;
    final p = await SharedPreferences.getInstance();
    await p.reload(); // andere Prozesse (App/Overlay) können geschrieben haben
    final gelesen = p.getInt(_gelesen) ?? 0;
    final gemeldet = p.getInt(_gemeldet) ?? 0;
    List<ChatNachricht> neu;
    try {
      neu = await netz.lesen(gelesen);
    } catch (_) {
      return 0;
    }
    final fremd = neu.where((n) => n.von != netz.id).toList();
    if (gelesen == 0 && gemeldet == 0 && neu.isNotEmpty) {
      // Erster Start: alte Nachrichten nicht alle melden
      await gelesenBis(neu.last.id);
      return 0;
    }
    final zuMelden = fremd.where((n) => n.id > gemeldet).toList();
    if (melden && zuMelden.isNotEmpty && await Benachrichtigung.an()) {
      final letzte = zuMelden.last;
      await Benachrichtigung.zeigen(
        1001,
        zuMelden.length == 1 ? letzte.name : tx('${zuMelden.length} neue Nachrichten', '${zuMelden.length} new messages'),
        zuMelden.length == 1 ? letzte.text : zuMelden.map((n) => '${n.name}: ${n.text}').join('\n'),
      );
    }
    if (neu.isNotEmpty) await p.setInt(_gemeldet, neu.last.id > gemeldet ? neu.last.id : gemeldet);
    return fremd.length;
  }
}
