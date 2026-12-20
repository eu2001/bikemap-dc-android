import 'localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Base map: OSM tiles with softer colors, so lanes and points stand out.
// Optional dark map (_darkTiles; CARTO's dark tiles now need an API key) from
// 18:00 to 06:00 or when the phone is in dark mode: Perfil → "Mapa escuro à
// noite" (saved locally, default off).

const _osmTiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const _userAgent = 'com.bikemap.dc';

// Soft light map: saturation 60%, contrast 70% toward white.
const _softTiles = ColorFilter.matrix(<double>[
  0.4795, 0.2003, 0.0202, 0, 76.5, //
  0.0595, 0.6203, 0.0202, 0, 76.5, //
  0.0595, 0.2003, 0.4402, 0, 76.5, //
  0, 0, 0, 1, 0, //
]);

Widget _softTileBuilder(
        BuildContext context, Widget tileWidget, TileImage tile) =>
    ColorFiltered(colorFilter: _softTiles, child: tileWidget);

// Flips light and dark but keeps each hue, so parks stay green and water blue
// (a plain inversion turns parks purple). Per channel, with L = luma:
// out = 238 - 0.85 * (1.7 * L - 0.7 * channel), i.e. saturation 70% and a dark
// grey instead of pure black.
const _darkTiles = ColorFilter.matrix(<double>[
  0.2878, -1.0334, -0.1043, 0, 238, //
  -0.3072, -0.4384, -0.1043, 0, 238, //
  -0.3072, -1.0334, 0.4907, 0, 238, //
  0, 0, 0, 1, 0, //
]);

Widget _darkTileBuilder(
        BuildContext context, Widget tileWidget, TileImage tile) =>
    ColorFiltered(colorFilter: _darkTiles, child: tileWidget);

class MapStyle extends ChangeNotifier {
  MapStyle._() {
    _load();
    // Re-check the clock every minute (18:00 / 06:00 switch).
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      final night = _isNightNow();
      if (night != _night) {
        _night = night;
        notifyListeners();
      }
    });
  }
  static final MapStyle instance = MapStyle._();

  static const _prefKey = 'map_dark_at_night';

  // ignore: unused_field
  Timer? _timer;
  bool _darkAtNight = false;
  bool _night = _isNightNow();

  bool get darkAtNight => _darkAtNight;

  static bool _isNightNow() {
    final h = DateTime.now().hour;
    return h >= 18 || h < 6;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(_prefKey);
      if (v != null && v != _darkAtNight) {
        _darkAtNight = v;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('MapStyle load error: $e');
    }
  }

  Future<void> setDarkAtNight(bool value) async {
    _darkAtNight = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, value);
    } catch (e) {
      debugPrint('MapStyle save error: $e');
    }
  }

  /// Whether maps under [context] should use dark tiles now.
  bool useDark(BuildContext context) =>
      _darkAtNight &&
      (_night || MediaQuery.platformBrightnessOf(context) == Brightness.dark);
}

/// Base tile layer for every map in the app: soft OSM, or darkened
/// OSM when the user turned that on. Put it first in a FlutterMap's children.
class AppTileLayer extends StatelessWidget {
  const AppTileLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final style = MapStyle.instance;
    return ListenableBuilder(
      listenable: style,
      builder: (context, _) {
        final dark = style.useDark(context);
        if (!dark) {
          return TileLayer(
            key: const ValueKey('tiles-light'),
            urlTemplate: _osmTiles,
            userAgentPackageName: _userAgent,
            tileBuilder: _softTileBuilder,
          );
        }
        return TileLayer(
          key: const ValueKey('tiles-dark'),
          urlTemplate: _osmTiles,
          userAgentPackageName: _userAgent,
          tileBuilder: _darkTileBuilder,
        );
      },
    );
  }
}

/// Perfil toggle "Mapa escuro à noite".
class DarkMapToggle extends StatelessWidget {
  const DarkMapToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final style = MapStyle.instance;
    return ListenableBuilder(
      listenable: style,
      builder: (context, _) => SwitchListTile.adaptive(
        secondary: const Icon(Icons.dark_mode_outlined, color: Colors.black87),
        title: Text(L('Dark map at night', 'Mapa oscuro de noche'),
            style: TextStyle(fontSize: 16)),
        subtitle: Text(L('From 6 PM to 6 AM or when your phone is in dark mode', 'De 6 p. m. a 6 a. m. o con el celular en modo oscuro'),
            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
        value: style.darkAtNight,
        onChanged: style.setDarkAtNight,
      ),
    );
  }
}
