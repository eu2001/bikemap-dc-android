import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../backend.dart';
import '../models/poi.dart' show NotificationEntry;
import 'local_notifications.dart';

/// Payload carried by a notification banner; when the user taps it,
/// LocalNotifications.onTap (main.dart) parses it and opens the right place:
/// the point on the map, the group rides or the team messages.
String? notificationTapPayload({
  required String type,
  required String title,
  required String body,
  String? poiId,
  double? lat,
  double? lng,
}) {
  if (poiId == null) {
    if (type.startsWith('group_ride')) return 'open=group_rides';
    if (type == 'admin_message') return 'open=admin_messages';
    if (type.startsWith('friend_')) return 'open=friends';
    return 'open=notifications';
  }
  return 'poi=$poiId&lat=${lat ?? 0}&lng=${lng ?? 0}&t=${Uri.encodeComponent(title)}&b=${Uri.encodeComponent(body)}';
}

/// "No-Firebase" push fallback: a WorkManager periodic task that polls
/// the Supabase `notifications` table every 15 minutes (Android-minimum
/// interval) and posts a local system banner for any new community-alert
/// (furto) rows since the last poll. Surfaces banners even when the app
/// has been swiped away — Android wakes the isolate on schedule.
///
/// Setup happens in `BackgroundPoll.schedule()` from main.dart. The
/// callback runs in a *separate isolate*, so it re-initialises Supabase
/// (the SDK persists sessions via SharedPreferences, so the user stays
/// authenticated after restoreSession()).

const _taskName = 'bikemap_sp.community_alert_poll';
const _lastSeenPrefKey = 'community_alert_poll_last_seen_iso';

// Match the constants used by AppState — keep in sync if you change these.


class BackgroundPoll {
  BackgroundPoll._();

  static Future<void> init() async {
    try {
      await Workmanager().initialize(callbackDispatcher,
          isInDebugMode: kDebugMode);
    } catch (e) {
      debugPrint('BackgroundPoll init error: $e');
    }
  }

  /// Registers (or replaces) the recurring poll. Safe to call multiple times
  /// — Workmanager dedupes by uniqueName.
  static Future<void> schedule() async {
    try {
      await Workmanager().registerPeriodicTask(
        _taskName,
        _taskName,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        backoffPolicy: BackoffPolicy.linear,
        backoffPolicyDelay: const Duration(minutes: 1),
      );
    } catch (e) {
      debugPrint('BackgroundPoll schedule error: $e');
    }
  }

  /// A notification was already shown by the open app: the poll must not
  /// show it again.
  static Future<void> markShown(String? createdAt) async {
    if (createdAt == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSeenPrefKey, createdAt);
    } catch (_) {}
  }

  /// Cancel the periodic task (e.g. on logout).
  static Future<void> cancel() async {
    try {
      await Workmanager().cancelByUniqueName(_taskName);
    } catch (_) {}
  }
}

/// Top-level entry point Workmanager invokes in a background isolate.
/// Must be a top-level function and annotated with @pragma to survive
/// release-mode tree-shaking.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await Supabase.initialize(
          url: supabaseUrl, anonKey: supabaseAnonKey, headers: supabaseHeaders);
      final supabase = Supabase.instance.client;
      if (supabase.auth.currentUser == null) {
        // Not logged in — nothing to poll. Will retry on next tick.
        return Future.value(true);
      }

      final prefs = await SharedPreferences.getInstance();
      // First-ever run: anchor at "now" so we don't replay months of history.
      await prefs.reload();
      var lastSeenIso = prefs.getString(_lastSeenPrefKey);
      if (lastSeenIso == null) {
        lastSeenIso = DateTime.now()
            .toUtc()
            .subtract(const Duration(minutes: 15))
            .toIso8601String();
        // Saved even when nothing is new: Android often runs this late, and
        // a window that moves with the clock would lose what came between.
        await prefs.setString(_lastSeenPrefKey, lastSeenIso);
      }

      final rows = await supabase
          .from('notifications')
          .select('id, type, title, body, created_at, lat, lng, poi_id')
          .eq('user_id', supabase.auth.currentUser!.id)
          .gt('created_at', lastSeenIso)
          .isFilter('read_at', null)
          .order('created_at', ascending: true)
          .limit(20);

      final list = (rows as List).cast<Map<String, dynamic>>();
      if (list.isEmpty) return Future.value(true);

      // Fire a banner for each NEW notification. Furto alerts get the
      // urgent (heads-up + red accent) treatment, same as the foreground
      // realtime path.
      await LocalNotifications.instance.init(background: true);
      for (final n in list) {
        final type = (n['type'] as String?) ?? '';
        final title = (n['title'] as String?) ?? 'BikeMap DC';
        final body = (n['body'] as String?) ?? '';
        await LocalNotifications.instance.show(
          title: type == 'furto_alert'
              ? (title.startsWith('🚨') ? title : '🚨 $title')
              : title,
          body: body,
          urgent: type == 'furto_alert',
          social: NotificationEntry.isSocial(type),
          payload: notificationTapPayload(
            type: type,
            title: title,
            body: body,
            poiId: n['poi_id'] as String?,
            lat: (n['lat'] as num?)?.toDouble(),
            lng: (n['lng'] as num?)?.toDouble(),
          ),
        );
      }

      // Advance the watermark to the latest created_at we just processed.
      final newest = list.last['created_at'] as String;
      await prefs.setString(_lastSeenPrefKey, newest);
      return Future.value(true);
    } catch (e) {
      debugPrint('background poll error: $e');
      // Returning false makes WorkManager apply the backoff policy.
      return Future.value(false);
    }
  });
}
