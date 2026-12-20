import 'localization.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_state.dart';
import 'ride_models.dart';

/// Rides + friends data: my stats and rides, the friends feed, friend
/// requests and the km ranking. Also saves finished recordings, queueing
/// them in SharedPreferences when offline and retrying later.
class RidesState extends ChangeNotifier {
  final AppState app;

  RidesState(this.app) {
    app.onFriendsChanged = fetchFriends;
    supabase.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedIn) {
        refreshAll();
        retryPendingRides();
        reportArea();
      } else if (data.event == AuthChangeEvent.signedOut) {
        _clear();
      }
    });
    if (app.isLoggedIn) {
      refreshAll();
      retryPendingRides();
    }
    // Back from the background: try again to send rides saved offline.
    _lifecycle = AppLifecycleListener(onResume: retryPendingRides);
  }

  late final AppLifecycleListener _lifecycle;

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  String? get _uid => app.currentUserId;

  // ── My rides ───────────────────────────────────────────────────────────────
  RideStats stats = const RideStats();
  List<RideSummary> myRides = [];
  bool myRidesLoading = false;

  // ── Friends activity (rides with likes + places added) ───────────────────
  static const int feedLimit = 60;
  List<ActivityItem> feed = [];
  bool feedLoading = false;

  // ── Friend suggestions ("Pessoas que você pode conhecer") ──────────────────
  List<SuggestedUser> suggestions = [];

  // ── Friends ────────────────────────────────────────────────────────────────
  List<FriendRow> friends = [];
  bool friendsLoading = false;

  // ── Ranking (by scope: 'friends' | 'city') ─────────────────────────────────
  final Map<String, List<RankingRow>> ranking = {};
  bool rankingLoading = false;

  Future<void> refreshAll() async {
    await Future.wait([
      fetchStats(),
      fetchMyRides(),
      fetchFeed(),
      fetchFriends(),
    ]);
  }

  void _clear() {
    stats = const RideStats();
    myRides = [];
    feed = [];
    suggestions = [];
    friends = [];
    ranking.clear();
    _trackCache.clear();
    notifyListeners();
  }

  Future<void> fetchStats() async {
    if (_uid == null) return;
    try {
      final res = await supabase.rpc('my_ride_stats');
      if (res is Map) {
        stats = RideStats.fromJson(Map<String, dynamic>.from(res));
        notifyListeners();
      }
    } catch (e) {
      debugPrint('fetchStats error: $e');
    }
  }

  Future<void> fetchMyRides() async {
    final uid = _uid;
    if (uid == null) return;
    myRidesLoading = true;
    notifyListeners();
    try {
      final rows = await supabase
          .from('rides')
          .select('id,user_id,title,started_at,ended_at,distance_m,duration_s,visibility')
          .eq('user_id', uid)
          .order('started_at', ascending: false)
          .limit(200);
      final p = app.currentProfile;
      myRides = (rows as List)
          .map((r) => RideSummary.fromTable(r as Map<String, dynamic>,
              username: p?.username ?? '',
              avatar: p?.avatar ?? 'bobcat',
              avatarUrl: p?.avatarUrl))
          .toList();
    } catch (e) {
      debugPrint('fetchMyRides error: $e');
    } finally {
      myRidesLoading = false;
      notifyListeners();
    }
  }

  /// Reloads the friends activity feed (`friends_activity`).
  Future<void> fetchFeed() async {
    if (_uid == null) return;
    feedLoading = true;
    notifyListeners();
    try {
      final rows = await supabase
          .rpc('friends_activity', params: {'p_limit': feedLimit});
      feed = (rows as List)
          .map((r) => ActivityItem.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('friends_activity error: $e');
    } finally {
      feedLoading = false;
      notifyListeners();
    }
  }

  // ── Likes ──────────────────────────────────────────────────────────────────

  /// Likes / unlikes a ride. Returns `(liked, count)` from the server, or
  /// null on error.
  Future<({bool liked, int count})?> toggleRideLike(String rideId) async {
    try {
      var res = await supabase.rpc('toggle_ride_like', params: {'p_ride': rideId});
      if (res is List && res.isNotEmpty) res = res.first;
      if (res is! Map) return null;
      return (
        liked: res['liked'] == true,
        count: ((res['count'] as num?) ?? 0).round(),
      );
    } catch (e) {
      debugPrint('toggle_ride_like error: $e');
      return null;
    }
  }

  /// Heart on a feed card: updates right away, the server answer corrects
  /// it, and an error puts it back.
  Future<void> toggleFeedLike(ActivityItem item) async {
    final id = item.rideId;
    if (id == null || item.isMine) return;
    final wasLiked = item.likedByMe;
    void apply(bool liked) {
      item.likedByMe = liked;
      item.likeCount = (item.likeCount + (liked ? 1 : -1)).clamp(0, 1 << 30);
      if (liked) {
        item.likers.insert(0, L('You', 'Tú'));
      } else {
        item.likers.remove(L('You', 'Tú'));
      }
    }

    apply(!wasLiked);
    notifyListeners();
    final r = await toggleRideLike(id);
    if (r != null) {
      item.likedByMe = r.liked;
      item.likeCount = r.count;
    } else {
      apply(wasLiked);
      app.showToast(L('Couldn\'t like this right now.', 'No se pudo dar me gusta ahora.'));
    }
    notifyListeners();
  }

  /// Keeps the feed card in step after a like from the ride detail screen.
  void syncFeedLike(String rideId, bool liked, int count) {
    for (final a in feed.where((a) => a.rideId == rideId)) {
      if (a.likedByMe != liked) {
        if (liked) {
          a.likers.insert(0, L('You', 'Tú'));
        } else {
          a.likers.remove(L('You', 'Tú'));
        }
      }
      a.likedByMe = liked;
      a.likeCount = count;
    }
    notifyListeners();
  }

  /// Who liked a ride (only friends' names are returned).
  Future<List<RideLiker>?> rideLikers(String rideId) async {
    try {
      final rows = await supabase.rpc('ride_likers', params: {'p_ride': rideId});
      return (rows as List)
          .map((r) => RideLiker.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('ride_likers error: $e');
      return null;
    }
  }

  // ── Friend suggestions + rough area ────────────────────────────────────────

  Future<void> fetchSuggestions() async {
    if (_uid == null) return;
    try {
      final rows =
          await supabase.rpc('suggest_friends', params: {'p_limit': 12});
      suggestions = (rows as List)
          .map((r) => SuggestedUser.fromJson(r as Map<String, dynamic>))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('suggest_friends error: $e');
    }
  }

  /// "×" on a suggestion: hide it now and don't suggest them again.
  Future<void> dismissSuggestion(String userId) async {
    suggestions.removeWhere((s) => s.id == userId);
    notifyListeners();
    try {
      await supabase
          .rpc('dismiss_friend_suggestion', params: {'p_target': userId});
    } catch (e) {
      debugPrint('dismiss_friend_suggestion error: $e');
    }
  }

  /// Last device location seen by the app (the map reports it).
  LatLng? lastLocation;
  bool _areaSent = false;

  /// Sends only a rough area for friend suggestions (the server rounds it to
  /// about 1 km, rate-limits it and never shows it to anyone). At most once
  /// per app launch, when signed in and a location is known. [location]
  /// updates the last known location first.
  Future<void> reportArea([LatLng? location]) async {
    if (location != null) lastLocation = location;
    if (_areaSent || _uid == null) return;
    var c = lastLocation;
    if (c == null) {
      // No prompt here: only use a location the app already has access to.
      try {
        final perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.always ||
            perm == LocationPermission.whileInUse) {
          final pos = await Geolocator.getLastKnownPosition();
          if (pos != null) c = lastLocation = LatLng(pos.latitude, pos.longitude);
        }
      } catch (_) {}
    }
    if (c == null || _areaSent || _uid == null) return;
    _areaSent = true;
    try {
      await supabase.rpc('set_my_area',
          params: {'p_lat': c.latitude, 'p_lng': c.longitude});
    } catch (e) {
      debugPrint('set_my_area error: $e');
    }
  }

  // ── Ride track (lazy, cached) ───────────────────────────────────────────────
  final Map<String, Future<List<LatLng>>> _trackCache = {};

  /// Track of a ride. For friends' rides the first/last 200 m are hidden by
  /// the database, so this can be empty.
  Future<List<LatLng>> rideTrack(String rideId) {
    return _trackCache[rideId] ??= _fetchTrack(rideId);
  }

  Future<List<LatLng>> _fetchTrack(String rideId) async {
    try {
      final res = await supabase.rpc('ride_track', params: {'p_ride': rideId});
      if (res is! List) return const [];
      return res
          .whereType<List>()
          .where((p) => p.length >= 2)
          .map((p) => LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()))
          .toList();
    } catch (e) {
      debugPrint('ride_track error: $e');
      _trackCache.remove(rideId); // allow a retry later
      return const [];
    }
  }

  // ── Edit / delete my rides (direct table access, RLS: own rows) ────────────

  Future<bool> updateRide(RideSummary ride,
      {String? title, RideVisibility? visibility}) async {
    final changes = <String, dynamic>{
      'title': ?title,
      if (visibility != null) 'visibility': visibility.value,
    };
    if (changes.isEmpty) return true;
    try {
      await supabase.from('rides').update(changes).eq('id', ride.id);
      // Same ride may be in both lists as separate objects.
      final feedRides = feed.map((a) => a.ride).whereType<RideSummary>();
      for (final r in [...myRides, ...feedRides].where((r) => r.id == ride.id)) {
        if (title != null) r.title = title;
        if (visibility != null) r.visibility = visibility;
      }
      if (title != null) ride.title = title;
      if (visibility != null) ride.visibility = visibility;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('updateRide error: $e');
      app.showToast(L('Couldn\'t save the change.', 'No se pudo guardar el cambio.'));
      return false;
    }
  }

  Future<bool> deleteRide(RideSummary ride) async {
    try {
      await supabase.from('rides').delete().eq('id', ride.id);
      myRides.removeWhere((r) => r.id == ride.id);
      feed.removeWhere((a) => a.rideId == ride.id);
      _trackCache.remove(ride.id);
      notifyListeners();
      fetchStats();
      app.showToast(L('Ride deleted.', 'Paseo eliminado.'));
      return true;
    } catch (e) {
      debugPrint('deleteRide error: $e');
      app.showToast(L('Couldn\'t delete the ride.', 'No se pudo eliminar el paseo.'));
      return false;
    }
  }

  // ── Save a finished recording ──────────────────────────────────────────────

  static const _pendingKey = 'pending_rides_v1';
  static const _maxPoints = 30000;
  bool _retrying = false;

  /// Saves a recording; if that fails it is queued and retried later.
  /// Returns true when it reached the server now.
  Future<bool> saveRide({
    required List<RecordedPoint> points,
    required String title,
    required RideVisibility visibility,
    required int movingS,
  }) async {
    final uid = _uid;
    if (uid == null) {
      app.showToast(L('Sign in to save the ride.', 'Inicia sesión para guardar el paseo.'));
      return false;
    }
    final payload = <String, dynamic>{
      'p_points': _thin(points).map((p) => p.toJson()).toList(),
      'p_title': title,
      'p_visibility': visibility.value,
      'p_moving_s': movingS,
    };
    try {
      await supabase.rpc('save_ride', params: payload);
      app.showToast(L('🚲 Ride saved!', '🚲 ¡Paseo guardado!'));
      await Future.wait([fetchStats(), fetchMyRides(), fetchFeed()]);
      return true;
    } catch (e) {
      debugPrint('save_ride error: $e');
      await _enqueue({'uid': uid, 'attempts': 0, 'params': payload});
      app.showToast(L('No connection? The ride was kept and will be uploaded later.', '¿Sin conexión? El paseo quedó guardado y se enviará después.'));
      return false;
    }
  }

  /// Keeps about [_maxPoints] (the server's limit), always keeping the last
  /// point and every after-pause point.
  List<RecordedPoint> _thin(List<RecordedPoint> pts) {
    if (pts.length <= _maxPoints) return pts;
    final step = (pts.length / (_maxPoints - 100)).ceil();
    final out = <RecordedPoint>[
      for (var i = 0; i < pts.length; i++)
        if (i % step == 0 || pts[i].afterPause) pts[i],
    ];
    if (!identical(out.last, pts.last)) out.add(pts.last);
    return out;
  }

  Future<List<Map<String, dynamic>>> _readQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_pendingKey) ?? const [];
    return [
      for (final s in raw)
        if (jsonDecode(s) case final Map<String, dynamic> m) m,
    ];
  }

  Future<void> _writeQueue(List<Map<String, dynamic>> q) async {
    final prefs = await SharedPreferences.getInstance();
    if (q.isEmpty) {
      await prefs.remove(_pendingKey);
    } else {
      await prefs.setStringList(_pendingKey, q.map(jsonEncode).toList());
    }
  }

  Future<void> _enqueue(Map<String, dynamic> item) async {
    final q = await _readQueue();
    q.add(item);
    await _writeQueue(q);
  }

  /// Sends rides saved while offline. Called on app open, sign-in and when
  /// the Pedaladas tab opens.
  Future<void> retryPendingRides() async {
    final uid = _uid;
    if (uid == null || _retrying) return;
    _retrying = true;
    try {
      final queue = await _readQueue();
      if (queue.isEmpty) return;
      final keep = <Map<String, dynamic>>[];
      var sent = 0;
      var offline = false;
      for (final item in queue) {
        // Someone else's ride (shared phone) or we're offline: keep it.
        if (item['uid'] != uid || offline) {
          keep.add(item);
          continue;
        }
        try {
          await supabase.rpc('save_ride',
              params: Map<String, dynamic>.from(item['params'] as Map));
          sent++;
        } on PostgrestException catch (e) {
          // The server rejected it: give up after a few tries.
          debugPrint('retry save_ride rejected: ${e.message}');
          final attempts = ((item['attempts'] as num?) ?? 0) + 1;
          if (attempts < 3) keep.add({...item, 'attempts': attempts});
        } catch (e) {
          // Still offline: stop and try again next time.
          offline = true;
          keep.add(item);
        }
      }
      await _writeQueue(keep);
      if (sent > 0) {
        app.showToast(sent == 1
            ? L('✅ Pending ride uploaded!', '✅ ¡Paseo pendiente enviado!')
            : L('✅ $sent pending rides uploaded!', '✅ ¡$sent paseos pendientes enviados!'));
        await Future.wait([fetchStats(), fetchMyRides(), fetchFeed()]);
      }
    } catch (e) {
      debugPrint('retryPendingRides error: $e');
    } finally {
      _retrying = false;
    }
  }

  // ── Friends ────────────────────────────────────────────────────────────────

  Future<void> fetchFriends() async {
    if (_uid == null) return;
    friendsLoading = true;
    notifyListeners();
    try {
      final rows = await supabase.rpc('my_friends');
      friends = (rows as List)
          .map((r) => FriendRow.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('my_friends error: $e');
    } finally {
      friendsLoading = false;
      notifyListeners();
    }
  }

  Future<List<UserSearchResult>> searchUsers(String q) async {
    if (q.trim().length < 2) return const [];
    try {
      final rows = await supabase.rpc('search_users', params: {'q': q.trim()});
      return (rows as List)
          .map((r) => UserSearchResult.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('search_users error: $e');
      return const [];
    }
  }

  /// Returns 'sent' or 'friends' (auto-accepted), or null on error.
  Future<String?> sendFriendRequest(String userId) async {
    try {
      final res = await supabase.rpc('send_friend_request',
          params: {'target': userId});
      final status = res is String ? res : 'sent';
      app.showToast(status == 'friends'
          ? L('🤝 You\'re friends now!', '🤝 ¡Ahora son amigos!')
          : L('Friend request sent.', 'Solicitud de amistad enviada.'));
      await fetchFriends();
      if (status == 'friends') fetchFeed();
      return status;
    } catch (e) {
      debugPrint('send_friend_request error: $e');
      app.showToast('$e'.contains('blocked')
          ? L('This person can\'t be added.', 'No se puede agregar a esta persona.')
          : L('Couldn\'t send the request.', 'No se pudo enviar la solicitud.'));
      return null;
    }
  }

  Future<bool> respondFriendRequest(String requestId, bool accept) async {
    try {
      await supabase.rpc('respond_friend_request',
          params: {'request_id': requestId, 'accept': accept});
      app.showToast(accept ? L('🤝 Request accepted!', '🤝 ¡Solicitud aceptada!') : L('Request declined.', 'Solicitud rechazada.'));
      await fetchFriends();
      if (accept) {
        fetchFeed();
        ranking.remove('friends');
        ranking.remove('friends_month');
      }
      return true;
    } catch (e) {
      debugPrint('respond_friend_request error: $e');
      app.showToast(L('Couldn\'t respond to the request.', 'No se pudo responder a la solicitud.'));
      return false;
    }
  }

  /// Unfriend, or cancel my pending request.
  Future<bool> removeFriend(String userId, {String? toast}) async {
    try {
      await supabase.rpc('remove_friend', params: {'other': userId});
      if (toast != null) app.showToast(toast);
      await fetchFriends();
      feed.removeWhere((a) => a.userId == userId);
      ranking.remove('friends');
      ranking.remove('friends_month');
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('remove_friend error: $e');
      app.showToast(L('Couldn\'t complete this.', 'No se pudo completar.'));
      return false;
    }
  }

  // ── Ranking ────────────────────────────────────────────────────────────────

  /// Km ranking for [scope] ('friends' / 'city'): this year, or this month
  /// when [month] (ride_ranking_month). Stored in [ranking] under
  /// [rankingKey].
  Future<void> fetchRanking(String scope, {bool month = false}) async {
    if (_uid == null) return;
    rankingLoading = true;
    notifyListeners();
    try {
      final rows = month
          ? await supabase
              .rpc('ride_ranking_month', params: {'p_scope': scope})
          : await supabase.rpc('ride_ranking',
              params: {'p_scope': scope, 'p_year': DateTime.now().year});
      ranking[rankingKey(scope, month: month)] = (rows as List)
          .map((r) => RankingRow.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('${month ? 'ride_ranking_month' : 'ride_ranking'} error: $e');
    } finally {
      rankingLoading = false;
      notifyListeners();
    }
  }

  static String rankingKey(String scope, {bool month = false}) =>
      month ? '${scope}_month' : scope;
}
