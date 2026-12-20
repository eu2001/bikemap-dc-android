import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Language of the app (Settings → Language): "system", "en" or "es".
class AppLanguage extends ChangeNotifier {
  AppLanguage._();
  static final AppLanguage instance = AppLanguage._();
  static const _key = 'appLanguage';

  String _choice = 'system';
  String get choice => _choice;

  bool get isSpanish => switch (_choice) {
        'es' => true,
        'en' => false,
        _ => PlatformDispatcher.instance.locale.languageCode == 'es',
      };

  Future<void> load() async {
    try {
      _choice = (await SharedPreferences.getInstance()).getString(_key) ?? 'system';
    } catch (_) {}
    notifyListeners();
  }

  Future<void> set(String v) async {
    _choice = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString(_key, v);
  }
}

/// Every text of the app, in English and Latin American Spanish.
// ignore: non_constant_identifier_names
String L(String en, String es) => AppLanguage.instance.isSpanish ? es : en;

/// Same, for the constant texts of an enum: "English‖Español".
// ignore: non_constant_identifier_names
String Lx(String both) {
  final p = both.split('‖');
  return p.length < 2 ? both : L(p[0], p[1]);
}

String get appLocale => AppLanguage.instance.isSpanish ? 'es_US' : 'en_US';

/// The database counts in km; people in DC read miles.
const milesPerKm = 0.621371;
const feetPerMeter = 3.28084;
