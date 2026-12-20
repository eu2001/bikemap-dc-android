import 'localization.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'ride_models.dart';

/// Live GPS ride recorder. Lives above the widget tree (provided next to
/// AppState) so leaving the recording screen never loses the recording —
/// the Pedaladas tab shows a "Gravando…" banner to get back to it.
class RideRecorder extends ChangeNotifier {
  // Fixes worse than this (metres) are ignored.
  static const double maxAccuracyM = 30;
  // Jumps implying more than this speed (m/s, ~90 km/h) are GPS glitches.
  static const double maxSpeedMps = 25;
  // Rides shorter than this are not saved.
  static const double minDistanceM = 50;

  bool _recording = false;
  bool _paused = false;
  bool get isRecording => _recording;
  bool get isPaused => _paused;

  DateTime? startedAt;
  final List<RecordedPoint> points = [];
  /// Track split at pauses, one polyline per segment (no line across a gap).
  final List<List<LatLng>> segments = [];
  double distanceM = 0;

  /// Planned route to follow (from the map's route planner), drawn under the
  /// recorded track. Cleared when the ride is saved or discarded.
  List<LatLng>? guideRoute;

  void setGuideRoute(List<LatLng>? points) {
    guideRoute = points == null || points.length < 2 ? null : List.of(points);
    notifyListeners();
  }

  /// Latest good fix (also updated while paused, so the map keeps following).
  LatLng? lastPosition;
  double? _currentSpeedMps;

  // Moving time = time spent recording, excluding pauses.
  Duration _movingAccum = Duration.zero;
  DateTime? _segmentStart;
  // Set on Retomar: the next accepted fix starts a new segment.
  bool _newSegment = true;

  StreamSubscription<Position>? _posSub;
  Timer? _ticker;

  // ---- "Você ainda está pedalando?" ----
  // While recording (not paused), staying within [idleRadiusM] of the same
  // spot for [idleAfter] asks once; it re-arms after the rider moves more
  // than [idleRadiusM], and resets on pause, resume and stop.
  static const double idleRadiusM = 30;
  static const Duration idleAfter = Duration(minutes: 5);
  LatLng? _idleAnchor;
  DateTime? _idleSince;
  bool _idleAsked = false;
  bool _stillRidingAsk = false;

  /// True while the "still riding?" question waits for an answer.
  bool get stillRidingAsk => _stillRidingAsk;

  /// Called once when the check fires, so the app can show a dialog
  /// (visible) or a local notification (in the background).
  void Function()? onStillRidingCheck;

  void _clearIdle() {
    _idleAnchor = null;
    _idleSince = null;
    _idleAsked = false;
    _stillRidingAsk = false;
  }

  void _trackIdle(LatLng here) {
    final a = _idleAnchor;
    if (a == null ||
        Geolocator.distanceBetween(
                a.latitude, a.longitude, here.latitude, here.longitude) >
            idleRadiusM) {
      // Moved away: new anchor, and the question may be asked again.
      _idleAnchor = here;
      _idleSince = DateTime.now();
      _idleAsked = false;
      // Riding again: the open question (dialog or notification) goes away.
      _stillRidingAsk = false;
    }
  }

  /// Runs every second (the GPS sends nothing while the rider stands still).
  void _checkIdle() {
    if (!_recording || _paused || _idleAsked) return;
    // After Retomar (or before any new fix) the GPS stays silent while the
    // rider stands still (5 m filter): start counting from the last fix.
    if (_idleSince == null && lastPosition != null) {
      _idleAnchor = lastPosition;
      _idleSince = DateTime.now();
    }
    final since = _idleSince;
    if (since == null) return;
    if (DateTime.now().difference(since) < idleAfter) return;
    _idleAsked = true;
    _stillRidingAsk = true;
    notifyListeners();
    onStillRidingCheck?.call();
  }

  /// "Continuar": keep recording. Not asked again until the rider moves.
  void continueRiding() {
    if (!_stillRidingAsk) return;
    _stillRidingAsk = false;
    notifyListeners();
  }

  /// "Pausar": pauses and takes the stopped time out of the moving time.
  void pauseStopped() {
    final since = _idleSince;
    final stopped =
        since == null ? Duration.zero : DateTime.now().difference(since);
    pause();
    final m = _movingAccum - stopped;
    _movingAccum = m.isNegative ? Duration.zero : m;
    notifyListeners();
  }

  Duration get movingTime {
    final seg = (!_paused && _segmentStart != null)
        ? DateTime.now().difference(_segmentStart!)
        : Duration.zero;
    return _movingAccum + seg;
  }

  double get distanceKm => distanceM / 1000;

  double get avgKmh {
    final s = movingTime.inMilliseconds / 1000;
    return s > 0 ? (distanceM / s) * 3.6 : 0;
  }

  double get currentKmh =>
      _paused ? 0 : ((_currentSpeedMps ?? 0).clamp(0, 100) * 3.6);

  bool get isTooShort => points.length < 2 || distanceM < minDistanceM;

  /// Starts recording. Returns a user-facing error message, or null on success.
  Future<String?> start() async {
    if (_recording) return null;
    if (!await Geolocator.isLocationServiceEnabled()) {
      return L('Turn on your device\'s location to record the ride.', 'Activa la ubicación del dispositivo para grabar el paseo.');
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return L('Allow location access to record the ride.', 'Permite el acceso a la ubicación para grabar el paseo.');
    }

    _reset();
    _recording = true;
    startedAt = DateTime.now();
    _segmentStart = startedAt;
    // The GPS plugin keeps a single shared stream and ignores the settings of
    // a second one. Let the route alerts release theirs first (they listen to
    // this notifier); otherwise the recording has no foreground service and
    // stops when the phone is locked.
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!_recording) return null;
    _posSub = Geolocator.getPositionStream(locationSettings: _settings())
        .listen(_onPosition, onError: (Object e) {
      debugPrint('RideRecorder position error: $e');
    });
    // Ticks the clock on screen.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_paused) return;
      _checkIdle();
      notifyListeners();
    });
    notifyListeners();
    return null;
  }

  /// High-accuracy stream, ~5 m filter, kept alive in the background.
  LocationSettings _settings() {
    const accuracy = LocationAccuracy.best;
    const filter = 5;
    if (Platform.isIOS || Platform.isMacOS) {
      return AppleSettings(
        accuracy: accuracy,
        distanceFilter: filter,
        activityType: ActivityType.fitness,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
        pauseLocationUpdatesAutomatically: false,
      );
    }
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: accuracy,
        distanceFilter: filter,
        // Default is 5 s (~25 m between points), which cuts corners.
        intervalDuration: const Duration(seconds: 2),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: L('Recording ride', 'Grabando paseo'),
          notificationText: L('BikeMap DC is recording your route.', 'BikeMap DC está grabando tu ruta.'),
          notificationChannelName: L('Ride recording', 'Grabación de paseo'),
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    return const LocationSettings(accuracy: accuracy, distanceFilter: filter);
  }

  void _onPosition(Position p) {
    if (!_recording) return;
    if (p.accuracy > maxAccuracyM) return;
    final here = LatLng(p.latitude, p.longitude);
    lastPosition = here;
    _currentSpeedMps = p.speed >= 0 ? p.speed : null;

    // Paused: follow the user on the map but record nothing.
    if (_paused) {
      notifyListeners();
      return;
    }
    _trackIdle(here);

    final epochMs = p.timestamp.millisecondsSinceEpoch;
    final afterPause = _newSegment && points.isNotEmpty;
    double step = 0;
    // The gap across a pause is not counted (the server skips it too).
    if (points.isNotEmpty && !afterPause) {
      final last = points.last;
      step = Geolocator.distanceBetween(
          last.lat, last.lng, p.latitude, p.longitude);
      final dt = epochMs / 1000 - last.epochS;
      if (dt <= 0) return; // same second: skip duplicate fix
      if (step / dt > maxSpeedMps) return; // GPS jump
    }

    points.add(RecordedPoint(p.latitude, p.longitude, epochMs ~/ 1000,
        p.speed >= 0 ? p.speed : null,
        afterPause: afterPause));
    if (_newSegment) segments.add(<LatLng>[]);
    segments.last.add(here);
    _newSegment = false;
    distanceM += step;
    notifyListeners();
  }

  void pause() {
    if (!_recording || _paused) return;
    _movingAccum = movingTime;
    _segmentStart = null;
    _paused = true;
    _clearIdle();
    notifyListeners();
  }

  void resume() {
    if (!_recording || !_paused) return;
    _segmentStart = DateTime.now();
    _paused = false;
    _newSegment = true;
    _clearIdle();
    notifyListeners();
  }

  /// Stops the GPS and returns everything needed by `save_ride`,
  /// then clears the recorder.
  ({List<RecordedPoint> points, int movingS, DateTime startedAt}) finish() {
    final result = (
      points: List<RecordedPoint>.of(points),
      movingS: movingTime.inSeconds,
      startedAt: startedAt ?? DateTime.now(),
    );
    discard();
    return result;
  }

  /// Stops the GPS and throws the recording away.
  void discard() {
    _posSub?.cancel();
    _posSub = null;
    _ticker?.cancel();
    _ticker = null;
    _reset();
    guideRoute = null;
    notifyListeners();
  }

  void _reset() {
    _recording = false;
    _paused = false;
    startedAt = null;
    points.clear();
    segments.clear();
    _newSegment = true;
    distanceM = 0;
    lastPosition = null;
    _currentSpeedMps = null;
    _movingAccum = Duration.zero;
    _segmentStart = null;
    _clearIdle();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _ticker?.cancel();
    super.dispose();
  }
}
