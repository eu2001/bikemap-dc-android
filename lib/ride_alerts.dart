import 'localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import 'app_state.dart';
import 'ride_recorder.dart';
import 'voice_alerts.dart';

// "Alertas no caminho": while recording a ride (with or without a planned
// route), warn when the rider is near a "Via proibida" line (25 m, at most
// once per 60 s per spot) or an active road issue (40 m, once per issue).

const _issueRadiusM = 40.0;
const _bannerTime = Duration(seconds: 6);


const _distance = Distance();

/// Watches the ride recorder app-wide (attached once in MainScaffold), so
/// the alerts — banner, vibration and voice — keep working when the
/// recording screen is minimized or the screen is locked.
class RideAlerts extends ChangeNotifier {
  RideAlerts._();
  static final RideAlerts instance = RideAlerts._();

  RideRecorder? _recorder;
  AppState? _app;

  // Reset when a new recording starts.
  DateTime? _session;
  final Set<String> _issuesAlerted = {};
  LatLng? _lastChecked;

  /// Banner shown on the recording screen: (text, colour).
  (String, Color)? banner;
  Timer? _hide;

  void attach(RideRecorder recorder, AppState app) {
    if (_recorder != null) return;
    _recorder = recorder;
    _app = app;
    recorder.addListener(_onRecorder);
  }

  void hideBanner() {
    _hide?.cancel();
    if (banner == null) return;
    banner = null;
    notifyListeners();
  }

  void _onRecorder() {
    final rec = _recorder!;
    if (!rec.isRecording) return;
    if (_session != rec.startedAt) {
      _session = rec.startedAt;
      _issuesAlerted.clear();
    }
    final pos = rec.lastPosition;
    // The recorder ticks every second; only check on a new position.
    if (pos == null || pos == _lastChecked) return;
    _lastChecked = pos;
    _check(pos);
  }

  void _check(LatLng pos) {
    final app = _app!;

    for (final issue in app.roadIssues) {
      if (_issuesAlerted.contains(issue.id)) continue;
      if (_distance.as(LengthUnit.Meter, pos, issue.latLng) <= _issueRadiusM) {
        _issuesAlerted.add(issue.id);
        _show(L('⚠️ ${issue.kind.label} ahead', '⚠️ ${issue.kind.label} adelante'), const Color(0xFFEA580C),
            spoken: L('Heads up: ${issue.kind.label.toLowerCase()} ahead.', 'Atención: ${issue.kind.label.toLowerCase()} adelante.'));
        return;
      }
    }
  }

  void _show(String text, Color color,
      {required String spoken, bool strong = false}) {
    if (strong) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
    unawaited(VoiceAlerts.instance.say(spoken));
    _hide?.cancel();
    banner = (text, color);
    notifyListeners();
    _hide = Timer(_bannerTime, hideBanner);
  }
}

/// Overlay for the recording screen's map Stack (place it last).
class RideAlertsBanner extends StatelessWidget {
  const RideAlertsBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: RideAlerts.instance,
      builder: (context, _) {
        final b = RideAlerts.instance.banner;
        return Positioned(
          left: 12,
          right: 12,
          top: MediaQuery.of(context).padding.top + 72,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: b == null
                ? const SizedBox.shrink()
                : Material(
                    key: ValueKey(b.$1),
                    color: b.$2,
                    elevation: 6,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: RideAlerts.instance.hideBanner,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        child: Text(b.$1,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}
