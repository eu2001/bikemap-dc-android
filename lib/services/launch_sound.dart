import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Plays a brief bird-chirp once per app launch — same clip as the iOS app
/// (assets/audio/crow_caw.m4a, ~1.4s). Audio session is released as soon
/// as playback finishes so other apps' audio un-ducks.
class LaunchSound {
  static bool _played = false;

  static Future<void> playOnce() async {
    if (_played) return;
    _played = true;
    try {
      final p = AudioPlayer();
      // Match the iOS .playback / .duckOthers behavior.
      await p.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: false,
          audioMode: AndroidAudioMode.normal,
          usageType: AndroidUsageType.media,
          contentType: AndroidContentType.sonification,
          audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          stayAwake: false,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: const {AVAudioSessionOptions.mixWithOthers,
                          AVAudioSessionOptions.duckOthers},
        ),
      ));
      await p.setReleaseMode(ReleaseMode.release);
      await p.play(AssetSource('audio/crow_caw.m4a'), volume: 0.8);

      // Free the player when the clip ends (or after 5 s, whatever happens).
      await Future.any([
        p.onPlayerComplete.first,
        Future<void>.delayed(const Duration(seconds: 5)),
      ]);
      await p.dispose();
    } catch (e) {
      debugPrint('LaunchSound error: $e');
    }
  }
}
