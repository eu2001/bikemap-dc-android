import 'localization.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient, HttpHeaders;

import 'package:flutter/material.dart';

// "Clima": Open-Meteo (no key) for a fixed point in the centre of São Paulo
// — never the user's location. Fetched at most every 30 min.

class WeatherHour {
  final DateTime time;
  final double temp;
  final int rainChance;
  final int code;
  const WeatherHour(this.time, this.temp, this.rainChance, this.code);
}

class WeatherNow {
  final double temp;
  final int code;
  final double windKmh;
  final List<WeatherHour> hours;
  const WeatherNow(this.temp, this.code, this.windKmh, this.hours);

  int get rainChanceNow => hours.isEmpty ? 0 : hours.first.rainChance;

  /// Chance of rain ≥ 60% in the next 3 hours.
  bool get bringRaincoat => hours.take(3).any((h) => h.rainChance >= 60);
}

/// Emoji for a WMO weather code.
String weatherEmoji(int code) {
  if (code == 0) return '☀️';
  if (code <= 2) return '🌤️';
  if (code == 3) return '☁️';
  if (code == 45 || code == 48) return '🌫️';
  if (code >= 51 && code <= 57) return '🌦️';
  if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) return '🌧️';
  if ((code >= 71 && code <= 77) || code == 85 || code == 86) return '🌨️';
  if (code >= 95) return '⛈️';
  return '🌤️';
}

class WeatherService extends ChangeNotifier {
  WeatherService._();
  static final WeatherService instance = WeatherService._();

  static const _refresh = Duration(minutes: 30);
  static final _uri = Uri.parse(
      'https://api.open-meteo.com/v1/forecast?latitude=38.91&longitude=-77.04&temperature_unit=fahrenheit&wind_speed_unit=mph&current=temperature_2m,weather_code,wind_speed_10m&hourly=temperature_2m,precipitation_probability,weather_code&forecast_hours=6&timezone=America%2FNew_York');

  WeatherNow? data;
  DateTime? _fetchedAt;
  DateTime? _triedAt;
  bool _busy = false;

  /// Fetches unless the last attempt was less than 30 min ago.
  Future<void> refreshIfStale() async {
    final last = _triedAt;
    if (_busy ||
        (last != null && DateTime.now().difference(last) < _refresh)) {
      return;
    }
    _busy = true;
    _triedAt = DateTime.now();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(_uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      data = _parse(jsonDecode(body) as Map<String, dynamic>);
      _fetchedAt = DateTime.now();
    } catch (e) {
      debugPrint('weather error: $e');
      // Hide the chip once the last good data is too old.
      if (_fetchedAt == null ||
          DateTime.now().difference(_fetchedAt!) > const Duration(hours: 2)) {
        data = null;
      }
    } finally {
      client.close(force: true);
      _busy = false;
      notifyListeners();
    }
  }

  static WeatherNow _parse(Map<String, dynamic> j) {
    num n(dynamic v) => v is num ? v : 0;
    final cur = j['current'] as Map<String, dynamic>;
    final h = j['hourly'] as Map<String, dynamic>;
    final times = (h['time'] as List).cast<String>();
    final temps = h['temperature_2m'] as List;
    final rain = h['precipitation_probability'] as List;
    final codes = h['weather_code'] as List;
    final hours = <WeatherHour>[
      for (var i = 0; i < times.length; i++)
        WeatherHour(
          DateTime.parse(times[i]),
          n(i < temps.length ? temps[i] : null).toDouble(),
          n(i < rain.length ? rain[i] : null).round(),
          n(i < codes.length ? codes[i] : null).toInt(),
        ),
    ];
    return WeatherNow(
      n(cur['temperature_2m']).toDouble(),
      n(cur['weather_code']).toInt(),
      n(cur['wind_speed_10m']).toDouble(),
      hours,
    );
  }
}

/// Small chip for the map ("☀️ 27° · chuva 10%"). Hidden when there is no
/// data (request failed).
class WeatherChip extends StatefulWidget {
  const WeatherChip({super.key});

  @override
  State<WeatherChip> createState() => _WeatherChipState();
}

class _WeatherChipState extends State<WeatherChip> {
  final _service = WeatherService.instance;
  Timer? _timer;
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    _service.refreshIfStale();
    _timer = Timer.periodic(
        const Duration(minutes: 5), (_) => _service.refreshIfStale());
    _life = AppLifecycleListener(onResume: _service.refreshIfStale);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _life?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final w = _service.data;
        if (w == null) return const SizedBox.shrink();
        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          elevation: 3,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showWeatherSheet(context, w),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(weatherEmoji(w.code),
                      style: const TextStyle(fontSize: 15)),
                  const SizedBox(width: 5),
                  Text(L('${w.temp.round()}° · ${w.rainChanceNow}% rain', '${w.temp.round()}° · lluvia ${w.rainChanceNow}%'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

void showWeatherSheet(BuildContext context, WeatherNow w) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(L('Weather in Washington, DC', 'Clima en Washington, DC'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
              L('${weatherEmoji(w.code)} ${w.temp.round()}° now · Wind ${w.windKmh.round()} mph', '${weatherEmoji(w.code)} ${w.temp.round()}° ahora · Viento ${w.windKmh.round()} mph'),
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
            ),
            if (w.bringRaincoat) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0ECFF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(L('Bring a rain jacket 🌧️', 'Lleva impermeable 🌧️'),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1A56DB))),
              ),
            ],
            const SizedBox(height: 12),
            for (final h in w.hours)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 52,
                      child: Text('${h.time.hour % 12 == 0 ? 12 : h.time.hour % 12} ${h.time.hour < 12 ? 'AM' : 'PM'}',
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                    SizedBox(
                      width: 40,
                      child: Text(weatherEmoji(h.code),
                          style: const TextStyle(fontSize: 20)),
                    ),
                    Expanded(
                      child: Text('${h.temp.round()}°',
                          style: const TextStyle(fontSize: 15)),
                    ),
                    Text('💧 ${h.rainChance}%',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: h.rainChance >= 60
                                ? FontWeight.w700
                                : FontWeight.normal,
                            color: h.rainChance >= 60
                                ? const Color(0xFF1A56DB)
                                : Colors.grey.shade700)),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text(L('Data: Open-Meteo', 'Datos: Open-Meteo'),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
          ],
        ),
      ),
    ),
  );
}
