import '../localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Vibration pattern used on the alerts channel and on each urgent notification:
/// off / on / off / on (in ms). Long-short-long-short — distinctive enough that
/// users feel it through a pocket even with the screen off.
final Int64List _alertVibrationPattern =
    Int64List.fromList(<int>[0, 600, 200, 600]);

/// Thin wrapper around flutter_local_notifications used to display a system
/// banner when Supabase Realtime delivers a new `notifications` row while
/// the app is in the foreground (or recently backgrounded). This is the
/// "no Firebase" path — true push when the app is killed requires FCM.
class LocalNotifications {
  LocalNotifications._();
  static final LocalNotifications instance = LocalNotifications._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _id = 0;

  /// Called when the user taps a system notification banner — receives the
  /// `payload` string passed to `show(...)`. Set from main.dart so the app
  /// can route the user to the POI on the map.
  void Function(String payload)? onTap;

  // "Você ainda está pedalando?" (ride recorder, app in the background).
  static const stillRidingId = 9001;
  static const _stillRidingPayload = 'still_riding';
  static const _rideChannelId = 'ride_still_riding';
  static get _rideChannelName => L('Ride in progress', 'Paseo en curso');

  /// Bumped when the rider taps the "still riding?" notification.
  final stillRidingTaps = ValueNotifier<int>(0);

  void _handleTap(String payload) {
    if (payload == _stillRidingPayload) {
      stillRidingTaps.value++;
      return;
    }
    onTap?.call(payload);
  }

  // Channel IDs in Android are IMMUTABLE — once created, the OS ignores
  // changes to importance / sound / DnD bypass on subsequent app launches.
  // Bump the suffix (currently _v3) any time you need to ship stronger
  // channel settings; the OS will then create a fresh channel and pick up
  // the new attributes. The _birdsong → _birdsong_v3 jump fixes testers
  // who were stuck on the original Importance.high channel and reported
  // alerts appearing silently in the list instead of as a heads-up banner.
  static const _alertsChannelId = 'community_alerts_birdsong_v3';
  static get _alertsChannelName => L('Community alerts', 'Alertas de la comunidad');
  static get _alertsChannelDesc => L('Notifies you when someone reports a missing bike or a place is approved.', 'Te avisa cuando alguien reporta una bici desaparecida o se aprueba un lugar.');

  // Likes, friend requests, comments: normal sound, follows silent mode.
  static const _socialChannelId = 'social_v1';
  static get _socialChannelName => L('Friends and likes', 'Amigos y me gusta');
  static get _socialChannelDesc => L('Friend requests, likes, comments and messages.', 'Solicitudes de amistad, me gusta, comentarios y mensajes.');

  /// [background]: WorkManager isolate, with no screen. Asking for the
  /// permission there throws, and then no notification was ever shown.
  Future<void> init({bool background = false}) async {
    if (_ready) return;
    const init = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(
      init,
      onDidReceiveNotificationResponse: (resp) {
        final payload = resp.payload;
        if (payload == null || payload.isEmpty) return;
        _handleTap(payload);
      },
    );

    // Pre-create the channel so the importance level is set correctly.
    // Importance.max + bypassDnd + an explicit vibration pattern maximize the
    // chances that OEM skins (Samsung One UI, MIUI, ColorOS, Moto OS) show
    // the alert as a heads-up popup instead of demoting it to a silent list
    // entry. audioAttributesUsage = alarm routes the sound through the
    // alarm/notification volume channel so it survives ringer silencing.
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(
      AndroidNotificationChannel(
        _alertsChannelId,
        _alertsChannelName,
        description: _alertsChannelDesc,
        importance: Importance.max,
        sound: const RawResourceAndroidNotificationSound('crow_caw'),
        playSound: true,
        enableVibration: true,
        vibrationPattern: _alertVibrationPattern,
        enableLights: true,
        ledColor: const Color(0xFFEF4444),
        showBadge: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
      ),
    );
    await android?.createNotificationChannel(
      AndroidNotificationChannel(
        _rideChannelId,
        _rideChannelName,
        description: L('Asks if you\'re still riding when you\'ve been stopped for 5 minutes during recording.', 'Te pregunta si sigues pedaleando cuando llevas 5 minutos detenido durante la grabación.'),
        importance: Importance.high,
      ),
    );
    await android?.createNotificationChannel(
      AndroidNotificationChannel(
        _socialChannelId,
        _socialChannelName,
        description: _socialChannelDesc,
        importance: Importance.defaultImportance,
      ),
    );
    // Android 13+ runtime permission. POST_NOTIFICATIONS is also declared
    // in AndroidManifest. Ask once — silently no-op on older OS versions.
    if (background) {
      _ready = true;
      return;
    }
    await android?.requestNotificationsPermission();

    // If the app was launched cold by tapping a notification, that tap was
    // queued before onDidReceiveNotificationResponse was registered. Drain
    // it here so we don't lose the routing intent.
    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true) {
      final payload = launchDetails!.notificationResponse?.payload;
      if (payload != null && payload.isNotEmpty) {
        // Defer slightly so AppState + map screen have time to construct.
        Future.delayed(const Duration(milliseconds: 600),
            () => _handleTap(payload));
      }
    }
    _ready = true;
  }

  Future<void> show({
    required String title,
    required String body,
    bool urgent = false,
    bool social = false,
    String? payload,
  }) async {
    if (!_ready) await init();
    // The background isolate restarts its counter: don't reuse its ids.
    final id = DateTime.now().millisecondsSinceEpoch ~/ 10 % 1000000000 +
        10000 + (++_id);
    if (social) {
      try {
        await _plugin.show(
          id,
          title,
          body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              _socialChannelId,
              _socialChannelName,
              channelDescription: _socialChannelDesc,
              category: AndroidNotificationCategory.social,
            ),
          ),
          payload: payload,
        );
      } catch (e) {
        debugPrint('LocalNotifications.show error: $e');
      }
      return;
    }
    debugPrint('LocalNotifications.show: "$title" (urgent=$urgent)');
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _alertsChannelId,
            _alertsChannelName,
            channelDescription: _alertsChannelDesc,
            importance: Importance.max,
            priority: Priority.max,
            visibility: NotificationVisibility.public,
            // No fullScreenIntent — Play Console requires a declaration
            // for that permission and our use case (community alert
            // banner) doesn't justify it. Importance.max + Priority.max
            // + matching channel settings already produce a heads-up
            // banner that wakes the screen.
            category: urgent
                ? AndroidNotificationCategory.alarm
                : AndroidNotificationCategory.message,
            color: urgent ? const Color(0xFFEF4444) : null,
            ticker: urgent ? L('Community alert', 'Alerta de la comunidad') : null,
            playSound: true,
            sound: const RawResourceAndroidNotificationSound('crow_caw'),
            audioAttributesUsage: AudioAttributesUsage.alarm,
            enableVibration: true,
            vibrationPattern: _alertVibrationPattern,
            enableLights: true,
            ledColor: const Color(0xFFEF4444),
            ledOnMs: 1000,
            ledOffMs: 500,
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint('LocalNotifications.show error: $e');
    }
  }

  Future<void> showStillRiding() async {
    if (!_ready) await init();
    try {
      await _plugin.show(
        stillRidingId,
        L('Still riding?', '¿Sigues pedaleando?'),
        L('You\'ve been stopped for 5 minutes. Tap to continue, pause or finish the ride.', 'Llevas 5 minutos detenido. Toca para continuar, pausar o finalizar el paseo.'),
        NotificationDetails(
          android: AndroidNotificationDetails(
            _rideChannelId,
            _rideChannelName,
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.reminder,
            autoCancel: true,
          ),
        ),
        payload: _stillRidingPayload,
      );
    } catch (e) {
      debugPrint('LocalNotifications.showStillRiding error: $e');
    }
  }

  Future<void> cancelStillRiding() async {
    try {
      await _plugin.cancel(stillRidingId);
    } catch (_) {}
  }
}
