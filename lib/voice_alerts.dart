import 'localization.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Spoken alerts in pt-BR while riding ("Avisos por voz", Perfil → Mapa):
/// via proibida, critical points and road issues. Other audio (music,
/// podcasts) is ducked while it speaks, and it keeps working with the
/// screen locked during a recording (the GPS foreground service keeps the
/// app running). The same sentence is not repeated within 20 s.
class VoiceAlerts extends ChangeNotifier {
  VoiceAlerts._() {
    unawaited(_load());
  }
  static final VoiceAlerts instance = VoiceAlerts._();

  static const _prefKey = 'voice_alerts_enabled';
  static const _repeatGap = Duration(seconds: 20);

  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  bool _enabled = true; // default on
  final Map<String, DateTime> _lastSpoken = {};

  bool get enabled => _enabled;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_prefKey) ?? true;
    notifyListeners();
  }

  Future<void> setEnabled(bool v) async {
    _enabled = v;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, v);
    if (!v) await _tts.stop();
  }

  Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    try {
      await _tts.setLanguage(AppLanguage.instance.isSpanish ? 'es-US' : 'en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      if (Platform.isIOS) {
        // Speak over / duck other apps' audio, also with the screen locked.
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.duckOthers,
            IosTextToSpeechAudioCategoryOptions.interruptSpokenAudioAndMixWithOthers,
          ],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      }
    } catch (e) {
      debugPrint('VoiceAlerts init error: $e');
    }
  }

  /// Speaks [sentence] unless voice alerts are off or the same sentence was
  /// spoken less than 20 s ago.
  Future<void> say(String sentence) async {
    if (!_enabled) return;
    final now = DateTime.now();
    final last = _lastSpoken[sentence];
    if (last != null && now.difference(last) < _repeatGap) return;
    _lastSpoken[sentence] = now;
    _lastSpoken.removeWhere((_, t) => now.difference(t) > _repeatGap);
    await _init();
    try {
      // focus: true asks Android for "may duck" audio focus, so music
      // gets quieter instead of stopping.
      await _tts.speak(sentence, focus: true);
    } catch (e) {
      debugPrint('VoiceAlerts speak error: $e');
    }
  }
}

/// "Avisos por voz" switch (Perfil → Mapa).
class VoiceAlertsToggle extends StatelessWidget {
  const VoiceAlertsToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: VoiceAlerts.instance,
      builder: (context, _) => SwitchListTile(
        secondary: const Icon(Icons.record_voice_over_outlined),
        title: Text(L('Spoken alerts', 'Avisos por voz')),
        subtitle: Text(
            L('Speaks alerts for roads closed to bikes, danger spots and bike lane problems during the ride, even with the screen locked.', 'Dice en voz alta los avisos de vías prohibidas para bicis, zonas peligrosas y problemas en la ciclovía durante el paseo, incluso con la pantalla bloqueada.'),
            style: TextStyle(fontSize: 12, color: Colors.black54)),
        value: VoiceAlerts.instance.enabled,
        onChanged: VoiceAlerts.instance.setEnabled,
      ),
    );
  }
}
