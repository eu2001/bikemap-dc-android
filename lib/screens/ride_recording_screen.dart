import '../dc_bounds.dart';
import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../ride_models.dart';
import '../ride_recorder.dart';
import '../ride_alerts.dart';
import '../rides_state.dart';
import '../widgets/critical_points.dart';
import '../widgets/ride_widgets.dart';
import '../bottom_gap.dart';

/// Opens the full-screen recorder (the recording itself lives in
/// [RideRecorder], so closing this screen keeps it going).
Future<void> openRideRecording(BuildContext context) {
  return Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => const RideRecordingScreen(),
  ));
}

/// Starts a new recording and opens the recorder; toasts on failure.
Future<void> startRideRecording(BuildContext context) async {
  final recorder = context.read<RideRecorder>();
  final app = context.read<AppState>();
  if (!recorder.isRecording) {
    final error = await recorder.start();
    if (error != null) {
      app.showToast(error);
      return;
    }
  }
  if (context.mounted) await openRideRecording(context);
}

class RideRecordingScreen extends StatefulWidget {
  const RideRecordingScreen({super.key});

  /// How many recording screens are open (the "still riding?" check opens
  /// one only when none is).
  static int openCount = 0;

  @override
  State<RideRecordingScreen> createState() => _RideRecordingScreenState();
}

class _RideRecordingScreenState extends State<RideRecordingScreen> {
  // MASP (Av. Paulista) — before the first GPS fix.
  static const _spCenter = dcCenter;

  final _map = MapController();
  late final RideRecorder _recorder;
  bool _mapReady = false;
  bool _follow = true;
  LatLng? _lastCentered;

  @override
  void initState() {
    super.initState();
    _recorder = context.read<RideRecorder>();
    _recorder.addListener(_followUser);
    _recorder.addListener(_maybeAskStillRiding);
    RideRecordingScreen.openCount++;
    // Opened from the notification / the check: ask right away.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _maybeAskStillRiding());
  }

  @override
  void dispose() {
    _recorder.removeListener(_followUser);
    _recorder.removeListener(_maybeAskStillRiding);
    RideRecordingScreen.openCount--;
    super.dispose();
  }

  bool _askOpen = false;
  BuildContext? _askContext;

  /// "Você ainda está pedalando?" — after 5 minutes stopped in one spot.
  Future<void> _maybeAskStillRiding() async {
    // The rider moved again: close the open question by itself.
    final open = _askContext;
    if (_askOpen && open != null && !_recorder.stillRidingAsk) {
      _askContext = null;
      if (open.mounted) Navigator.pop(open);
      return;
    }
    if (_askOpen || !mounted || !_recorder.stillRidingAsk) return;
    // Something else is on top (e.g. the finish sheet): try on next tick.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _askOpen = true;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        _askContext = ctx;
        return AlertDialog(
          title: Text(L('Still riding?', '¿Sigues pedaleando?')),
          content: Text(
              L('You\'ve been stopped in the same place for 5 minutes.', 'Llevas 5 minutos detenido en el mismo lugar.')),
          actionsOverflowDirection: VerticalDirection.down,
          actionsOverflowButtonSpacing: 4,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'finish'),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(L('Finish ride', 'Terminar paseo')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'pause'),
              child: Text(L('Pause', 'Pausar')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'continue'),
              child: Text(L('Continue', 'Continuar')),
            ),
          ],
        );
      },
    );
    _askContext = null;
    _askOpen = false;
    if (!mounted) return;
    switch (choice) {
      case 'pause':
        _recorder.pauseStopped();
      case 'finish':
        _recorder.continueRiding();
        await _finish();
      default:
        _recorder.continueRiding();
    }
  }

  /// Keeps the map centred on the rider unless they dragged it away.
  void _followUser() {
    final p = _recorder.lastPosition;
    if (!_mapReady || !_follow || p == null || p == _lastCentered) return;
    _lastCentered = p;
    _map.move(p, _map.camera.zoom);
  }

  void _recenter() {
    setState(() => _follow = true);
    _lastCentered = null;
    _followUser();
  }

  void _close() {
    if (_recorder.isRecording) {
      context
          .read<AppState>()
          .showToast(L('Recording continues. Go back from the Rides tab.', 'La grabación continúa. Vuelve desde la pestaña Paseos.'));
    }
    Navigator.of(context).pop();
  }

  Future<void> _finish() async {
    final app = context.read<AppState>();
    final rides = context.read<RidesState>();
    _recorder.pause();

    if (_recorder.isTooShort) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(L('Ride too short', 'Paseo muy corto')),
          content: Text(
              L('Ride at least 50 m to save the ride.', 'Pedalea al menos 50 m para guardar el paseo.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(L('Discard', 'Descartar')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Keep recording', 'Seguir grabando')),
            ),
          ],
        ),
      );
      if (discard == true) {
        _recorder.discard();
        app.showToast(L('Ride too short — not saved.', 'Paseo muy corto — no se guardó.'));
        if (mounted) Navigator.of(context).pop();
      } else if (discard == false) {
        _recorder.resume();
      }
      return;
    }

    if (!mounted) return;
    final result = await showModalBottomSheet<_FinishResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) =>
          _FinishSheet(startedAt: _recorder.startedAt ?? DateTime.now()),
    );
    if (result == null) return; // sheet dismissed: stay paused

    if (result.discard) {
      _recorder.discard();
      app.showToast(L('Ride discarded.', 'Paseo descartado.'));
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final data = _recorder.finish();
    if (mounted) Navigator.of(context).pop();
    await rides.saveRide(
      points: data.points,
      title: result.title,
      visibility: result.visibility,
      movingS: data.movingS,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rec = context.watch<RideRecorder>();
    final pos = rec.lastPosition;

    return WithToast(
      child: Scaffold(
        body: Column(
          children: [
            // ── Live map ──────────────────────────────────────────────────
            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter:
                          pos ?? rec.guideRoute?.first ?? _spCenter,
                      initialZoom: pos == null && rec.guideRoute == null ? 13 : 17,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onMapReady: () {
                        _mapReady = true;
                        if (_recorder.lastPosition != null) {
                          _map.move(_recorder.lastPosition!, 17);
                          _lastCentered = _recorder.lastPosition;
                        }
                      },
                      onPositionChanged: (_, hasGesture) {
                        if (hasGesture && _follow) {
                          setState(() => _follow = false);
                        }
                      },
                    ),
                    children: [
                      rideTileLayer(),
                      // Planned route (guide) under the recorded track.
                      if (rec.guideRoute != null)
                        PolylineLayer(polylines: [
                          Polyline(
                            points: rec.guideRoute!,
                            color: const Color(0xFF1D4ED8)
                                .withValues(alpha: 0.45),
                            strokeWidth: 7,
                          ),
                        ]),
                      // One polyline per segment: no line across pauses.
                      PolylineLayer(polylines: [
                        for (final seg in rec.segments)
                          if (seg.length >= 2)
                            Polyline(
                              points: List.of(seg),
                              color: const Color(0xFFFC5200),
                              strokeWidth: 5,
                            ),
                      ]),
                      if (pos != null)
                        MarkerLayer(markers: [
                          Marker(
                            point: pos,
                            width: 22,
                            height: 22,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.blue,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 3),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Colors.black26, blurRadius: 4),
                                ],
                              ),
                            ),
                          ),
                        ]),
                    ],
                  ),
                  // Close (keeps recording) + recenter
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          _RoundButton(
                            icon: Icons.keyboard_arrow_down,
                            tooltip: L('Minimize', 'Minimizar'),
                            onTap: _close,
                          ),
                          const Spacer(),
                          if (rec.isPaused)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.orange,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(L('PAUSED', 'EN PAUSA'),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold)),
                            ),
                          const Spacer(),
                          _RoundButton(
                            icon: _follow
                                ? Icons.my_location
                                : Icons.location_searching,
                            tooltip: L('Center', 'Centrar'),
                            onTap: _recenter,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (pos == null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 16,
                      child: Center(
                        child: Card(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            child: Text(L('Looking for GPS signal…', 'Buscando señal de GPS…')),
                          ),
                        ),
                      ),
                    ),
                  // Via proibida / problema na ciclovia à frente.
                  const RideAlertsBanner(),
                  // Ponto crítico à frente (alerts run app-wide).
                  const CriticalPointsBanner(),
                ],
              ),
            ),
            // ── Numbers + controls ─────────────────────────────────────────
            Container(
              color: Colors.white,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _BigNumber(
                              label: L('Distance (mi)', 'Distancia (mi)'),
                              value: formatDecimal(rec.distanceKm * milesPerKm, decimals: 2),
                            ),
                          ),
                          Expanded(
                            child: _BigNumber(
                              label: L('Moving time', 'Tiempo en movimiento'),
                              value: formatClock(rec.movingTime),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _BigNumber(
                              label: L('Avg. speed (mph)', 'Vel. promedio (mph)'),
                              value: formatDecimal(rec.avgKmh * milesPerKm),
                              small: true,
                            ),
                          ),
                          Expanded(
                            child: _BigNumber(
                              label: L('Current speed (mph)', 'Vel. actual (mph)'),
                              value: formatDecimal(rec.currentKmh * milesPerKm),
                              small: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 56,
                              child: FilledButton.tonalIcon(
                                onPressed: rec.isRecording
                                    ? (rec.isPaused
                                        ? rec.resume
                                        : rec.pause)
                                    : null,
                                icon: Icon(rec.isPaused
                                    ? Icons.play_arrow
                                    : Icons.pause),
                                label: Text(
                                    rec.isPaused ? L('Resume', 'Reanudar') : L('Pause', 'Pausar'),
                                    style: const TextStyle(fontSize: 17)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SizedBox(
                              height: 56,
                              child: FilledButton.icon(
                                onPressed: rec.isRecording ? _finish : null,
                                style: FilledButton.styleFrom(
                                    backgroundColor: Colors.red.shade600),
                                icon: const Icon(Icons.stop),
                                label: Text(L('Finish', 'Terminar'),
                                    style: TextStyle(fontSize: 17)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BigNumber extends StatelessWidget {
  final String label;
  final String value;
  final bool small;
  const _BigNumber(
      {required this.label, required this.value, this.small = false});

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(value,
              style: TextStyle(
                fontSize: small ? 26 : 38,
                fontWeight: FontWeight.bold,
                fontFeatures: const [FontFeature.tabularFigures()],
              )),
          Text(label,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        ],
      );
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _RoundButton(
      {required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 3,
        child: IconButton(
          icon: Icon(icon),
          tooltip: tooltip,
          onPressed: onTap,
        ),
      );
}

// ── Finish sheet: title + visibility, Salvar / Descartar ─────────────────────

class _FinishResult {
  final bool discard;
  final String title;
  final RideVisibility visibility;
  const _FinishResult.save(this.title, this.visibility) : discard = false;
  const _FinishResult.discarded()
      : discard = true,
        title = '',
        visibility = RideVisibility.friends;
}

class _FinishSheet extends StatefulWidget {
  final DateTime startedAt;
  const _FinishSheet({required this.startedAt});

  @override
  State<_FinishSheet> createState() => _FinishSheetState();
}

class _FinishSheetState extends State<_FinishSheet> {
  late final TextEditingController _title;
  RideVisibility _visibility = RideVisibility.friends;

  @override
  void initState() {
    super.initState();
    final h = widget.startedAt.hour;
    _title = TextEditingController(
        text: (h >= 5 && h < 12)
            ? L('Morning ride', 'Paseo de la mañana')
            : (h >= 12 && h < 18)
                ? L('Afternoon ride', 'Paseo de la tarde')
                : L('Evening ride', 'Paseo de la noche'));
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Discard ride?', '¿Descartar paseo?')),
        content: Text(L('The recorded route will be lost.', 'Se perderá la ruta grabada.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Discard', 'Descartar')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      Navigator.pop(context, const _FinishResult.discarded());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + bottomGap(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(L('Finish ride', 'Terminar paseo'),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: L('Title', 'Título'),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text(L('Who can see', 'Quién puede ver'),
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          SegmentedButton<RideVisibility>(
            segments: [
              for (final v in RideVisibility.values)
                ButtonSegment(
                    value: v, icon: Icon(visibilityIcon(v)), label: Text(v.label)),
            ],
            selected: {_visibility},
            onSelectionChanged: (s) => setState(() => _visibility = s.first),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: () => Navigator.pop(
                context,
                _FinishResult.save(
                  _title.text.trim().isEmpty
                      ? L('Ride', 'Paseo')
                      : _title.text.trim(),
                  _visibility,
                ),
              ),
              child: Text(L('Save', 'Guardar'), style: TextStyle(fontSize: 17)),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _confirmDiscard,
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Discard', 'Descartar')),
          ),
        ],
      ),
    );
  }
}
