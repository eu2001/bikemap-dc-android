import '../localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../backend.dart';
import '../models.dart';
import '../ride_recorder.dart';
import '../services/local_notifications.dart';
import '../voice_alerts.dart';

// "Pontos críticos — aviso (não desviar)": bike-accident spots without bike
// lane. The planner does NOT avoid them; the app only warns:
//  • route panel row + list, orange circles on the map;
//  • proximity alert (banner + haptic, local notification in background)
//    while a planned route is shown or a ride is being recorded.

const _orange = Color(0xFFEA580C);
const _alertExtraM = 50.0;
const _cooldown = Duration(minutes: 30);
const _bannerTime = Duration(seconds: 8);
const _distance = Distance();

String _plural(int n, String one, String many) => n == 1 ? one : many;

/// "N acidentes com ciclistas", plus ", F com morte" when F > 0.
String criticalPointStats(CriticalPoint p) {
  final acc = L('${p.accidents} ${_plural(p.accidents, 'crash', 'crashes')} involving cyclists', '${p.accidents} ${_plural(p.accidents, 'accidente', 'accidentes')} con ciclistas');
  return p.fatal > 0 ? L('$acc, ${p.fatal} fatal', '$acc, ${p.fatal} con muertes') : acc;
}

// ---------------------------------------------------------------------------
// Route panel row
// ---------------------------------------------------------------------------

/// "⚠️ Sua rota passa por N ponto(s) crítico(s)"; tap expands the list.
class CriticalPointsRouteRow extends StatefulWidget {
  final List<CriticalPoint> points;
  final ValueChanged<LatLng>? onFocus;
  const CriticalPointsRouteRow({super.key, required this.points, this.onFocus});

  @override
  State<CriticalPointsRouteRow> createState() => _CriticalPointsRouteRowState();
}

class _CriticalPointsRouteRowState extends State<CriticalPointsRouteRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pts = widget.points;
    if (pts.isEmpty) return const SizedBox.shrink();
    final n = pts.length;
    final title = n == 1
        ? L('⚠️ Your route passes 1 danger spot', '⚠️ Tu ruta pasa por 1 zona peligrosa')
        : L('⚠️ Your route passes through $n danger spots', '⚠️ Tu ruta pasa por $n zonas peligrosas');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED), // orange-50
        border: Border.all(color: const Color(0xFFFDBA74)), // orange-300
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            color: Color(0xFF9A3412), // orange-800
                            fontWeight: FontWeight.w700,
                            fontSize: 14)),
                  ),
                  Icon(_open ? Icons.expand_less : Icons.expand_more,
                      color: const Color(0xFF9A3412)),
                ],
              ),
            ),
          ),
          if (_open) ...[
            for (final p in pts)
              InkWell(
                onTap: widget.onFocus == null
                    ? null
                    : () => widget.onFocus!(p.latLng),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Text(
                    L('${p.name} · ${criticalPointStats(p)} · ${(p.alongMeters / 1000 * milesPerKm).toStringAsFixed(1)} mi from the start', '${p.name} · ${criticalPointStats(p)} · a ${(p.alongMeters / 1000 * milesPerKm).toStringAsFixed(1)} mi del inicio'),
                    style: const TextStyle(fontSize: 13, height: 1.3),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Text(
                L('Places without a bike lane and with many crashes (DC Open Data, Vision Zero). Stay alert.', 'Lugares sin ciclovía y con muchos accidentes (DC Open Data, Vision Zero). Mucha atención.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Map layers
// ---------------------------------------------------------------------------

/// Orange 150 m circles + ⚠️ markers for the selected route's critical points.
List<Widget> criticalPointsMapLayers(List<CriticalPoint> points,
    {ValueChanged<LatLng>? onTap}) {
  if (points.isEmpty) return const [];
  return [
    CircleLayer(circles: [
      for (final p in points)
        CircleMarker(
          point: p.latLng,
          radius: 150,
          useRadiusInMeter: true,
          color: _orange.withValues(alpha: 0.18),
          borderColor: _orange.withValues(alpha: 0.7),
          borderStrokeWidth: 1.5,
        ),
    ]),
    MarkerLayer(markers: [
      for (final p in points)
        Marker(
          point: p.latLng,
          width: 30,
          height: 30,
          child: GestureDetector(
            onTap: onTap == null ? null : () => onTap(p.latLng),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: _orange, width: 2.5),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 4)
                ],
              ),
              child: const Center(
                  child: Text('⚠️', style: TextStyle(fontSize: 14))),
            ),
          ),
        ),
    ]),
  ];
}

// ---------------------------------------------------------------------------
// Proximity alerts
// ---------------------------------------------------------------------------

/// "Áreas críticas" layer: every critical area of the city, on the main map
/// (orange; red if someone died there). Same as iOS.
const criticalAreasLayerKey = 'critical_areas';

class CriticalAreasLayer extends StatefulWidget {
  const CriticalAreasLayer({super.key, required this.onTap});
  final ValueChanged<CriticalPoint> onTap;

  @override
  State<CriticalAreasLayer> createState() => _CriticalAreasLayerState();
}

class _CriticalAreasLayerState extends State<CriticalAreasLayer> {
  static const _red = Color(0xFFDC2626);

  @override
  void initState() {
    super.initState();
    unawaited(CriticalPointsAlerts.instance.loadPoints());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CriticalPointsAlerts.instance,
      builder: (context, _) {
        final pts = CriticalPointsAlerts.instance.points;
        if (pts.isEmpty) return const SizedBox.shrink();
        Color tint(CriticalPoint p) => p.fatal > 0 ? _red : _orange;
        return Stack(children: [
          CircleLayer(circles: [
            for (final p in pts)
              CircleMarker(
                point: p.latLng,
                radius: p.radiusMeters,
                useRadiusInMeter: true,
                color: tint(p).withValues(alpha: 0.25),
                borderColor: tint(p).withValues(alpha: 0.9),
                borderStrokeWidth: 2,
              ),
          ]),
          MarkerLayer(markers: [
            for (final p in pts)
              Marker(
                point: p.latLng,
                width: 30,
                height: 30,
                child: GestureDetector(
                  onTap: () => widget.onTap(p),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: tint(p), width: 2.5),
                    ),
                    child: const Center(
                        child: Text('⚠️', style: TextStyle(fontSize: 14))),
                  ),
                ),
              ),
          ]),
        ]);
      },
    );
  }
}

class CriticalPointsAlerts extends ChangeNotifier {
  CriticalPointsAlerts._() {
    _loadPref();
  }
  static final CriticalPointsAlerts instance = CriticalPointsAlerts._();

  static const _prefKey = 'critical_points_alerts';

  bool _enabled = true;
  bool get enabled => _enabled;

  List<CriticalPoint>? _points; // cached once per session

  /// Every critical area of the city, for the "Áreas críticas" map layer.
  List<CriticalPoint> get points => _points ?? const [];
  Future<void> loadPoints() => _ensurePoints();
  bool _loading = false;
  final Map<String, DateTime> _alerted = {};

  AppState? _app;
  RideRecorder? _recorder;
  StreamSubscription<Position>? _posSub;
  LatLng? _lastChecked;

  /// Current banner text (title, body); null when hidden.
  (String, String)? banner;
  Timer? _hide;

  Future<void> _loadPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(_prefKey);
      if (v != null && v != _enabled) {
        _enabled = v;
        _update();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('CriticalPointsAlerts pref error: $e');
    }
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    if (!value) hideBanner();
    _update();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, value);
    } catch (e) {
      debugPrint('CriticalPointsAlerts save error: $e');
    }
  }

  /// Starts watching the route plan and the ride recorder (idempotent).
  void attach(AppState app, RideRecorder recorder) {
    if (_app == app && _recorder == recorder) return;
    _app?.removeListener(_update);
    _recorder?.removeListener(_onRecorder);
    _app = app;
    _recorder = recorder;
    app.addListener(_update);
    recorder.addListener(_onRecorder);
    _update();
  }

  bool get _recording => _recorder?.isRecording == true;
  bool get _routeShown => _app?.routePlan != null;

  /// Own GPS stream only while a planned route is shown and no ride is
  /// being recorded (the recorder already has one).
  void _update() {
    final active = _enabled && (_routeShown || _recording);
    if (active) unawaited(_ensurePoints());
    final ownStream = _enabled && _routeShown && !_recording;
    if (ownStream && _posSub == null) {
      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 15,
        ),
      ).listen(
        (p) => _check(LatLng(p.latitude, p.longitude)),
        onError: (e) => debugPrint('CriticalPointsAlerts GPS error: $e'),
      );
    } else if (!ownStream && _posSub != null) {
      _posSub!.cancel();
      _posSub = null;
    }
  }

  void _onRecorder() {
    _update();
    if (!_recording) return;
    final pos = _recorder!.lastPosition;
    if (pos == null || pos == _lastChecked) return;
    _lastChecked = pos;
    _check(pos);
  }

  Future<void> _ensurePoints() async {
    if (_points != null || _loading) return;
    _loading = true;
    try {
      final res =
          await supabase.rpc('critical_points', params: {'p_city': appCity});
      _points = res is List
          ? res.map(CriticalPoint.tryParse).whereType<CriticalPoint>().toList()
          : const [];
      notifyListeners();
    } catch (e) {
      debugPrint('critical_points error: $e');
    } finally {
      _loading = false;
    }
  }

  void _check(LatLng pos) {
    final pts = _points;
    if (!_enabled || pts == null || pts.isEmpty) return;
    final now = DateTime.now();
    for (final p in pts) {
      final d = _distance.as(LengthUnit.Meter, pos, p.latLng);
      if (d > p.radiusMeters + _alertExtraM) continue;
      final last = _alerted[p.id];
      if (last != null && now.difference(last) < _cooldown) continue;
      _alerted[p.id] = now;
      _fire(p);
      return;
    }
  }

  void _fire(CriticalPoint p) {
    final title = L('⚠️ Danger spot ahead', '⚠️ Zona peligrosa adelante');
    final body = L('${p.name}: ${criticalPointStats(p)}. Stay alert.', '${p.name}: ${criticalPointStats(p)}. Redobla la atención.');
    HapticFeedback.heavyImpact();
    unawaited(VoiceAlerts.instance.say(
        L('Heads up: entering a danger area, ${p.name}. Stay alert.', 'Atención: entrando a una zona peligrosa, ${p.name}. Redobla la atención.')));
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      unawaited(LocalNotifications.instance
          .show(title: title, body: body, urgent: true));
    }
    _hide?.cancel();
    banner = (title, body);
    notifyListeners();
    _hide = Timer(_bannerTime, hideBanner);
  }

  void hideBanner() {
    _hide?.cancel();
    if (banner == null) return;
    banner = null;
    notifyListeners();
  }
}

/// Banner overlay for a map Stack (place it near the end). Also hooks the
/// alerts to the route plan / ride recorder.
class CriticalPointsBanner extends StatefulWidget {
  const CriticalPointsBanner({super.key});

  @override
  State<CriticalPointsBanner> createState() => _CriticalPointsBannerState();
}

class _CriticalPointsBannerState extends State<CriticalPointsBanner> {
  @override
  void initState() {
    super.initState();
    CriticalPointsAlerts.instance
        .attach(context.read<AppState>(), context.read<RideRecorder>());
  }

  @override
  Widget build(BuildContext context) {
    final alerts = CriticalPointsAlerts.instance;
    return Positioned(
      left: 12,
      right: 12,
      top: MediaQuery.of(context).padding.top + 72,
      child: ListenableBuilder(
        listenable: alerts,
        builder: (context, _) {
          final b = alerts.banner;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: b == null
                ? const SizedBox.shrink()
                : Material(
                    key: ValueKey(b),
                    color: _orange,
                    elevation: 6,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: alerts.hideBanner,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(b.$1,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(b.$2,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// Perfil toggle "Avisar perto de pontos críticos" (default on).
class CriticalPointsToggle extends StatelessWidget {
  const CriticalPointsToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final alerts = CriticalPointsAlerts.instance;
    return ListenableBuilder(
      listenable: alerts,
      builder: (context, _) => SwitchListTile.adaptive(
        secondary: const Icon(Icons.warning_amber_rounded, color: _orange),
        title: Text(L('Alert near danger spots', 'Avisar cerca de zonas peligrosas'),
            style: TextStyle(fontSize: 16)),
        value: alerts.enabled,
        onChanged: alerts.setEnabled,
      ),
    );
  }
}
