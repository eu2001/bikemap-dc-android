import '../risk_maps.dart' show RiskKind;
import 'package:geolocator/geolocator.dart';
import '../theft_risk.dart' show theftRiskLayerKey;
import '../localization.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io' show HttpClient, HttpHeaders, Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:crypto/crypto.dart' show sha256;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../backend.dart';
import '../models/activity.dart';
import '../models/bike.dart';
import '../models/poi.dart';
import '../models/poi_type.dart';
import '../models.dart' show POITypeCommunity, AdminReportRow, AlreadyReportedException, BikeRoute, PoiPhoto, ReportReason, RouteDestination, RouteOption, RoutePlan;
import '../dc_bounds.dart';
import '../road_issues.dart';
import '../terms_of_use.dart';
import 'background_poll.dart';
import 'local_cache.dart';
import 'local_notifications.dart';

/// Central app state. Holds the authenticated user, the visible map data
/// (POIs + infra), layer visibility, notifications, and admin tools.
///
/// Mirrors the iOS `AppState` Swift class.
class AppState extends ChangeNotifier {
  final _supabase = Supabase.instance.client;

  // ---- Auth ----
  Profile? _currentProfile;
  Profile? get currentProfile => _currentProfile;
  bool get isAuthenticated => _supabase.auth.currentUser != null;
  /// Same as [isAuthenticated]; the name used by code shared with SJC.
  bool get isLoggedIn => isAuthenticated;

  /// Opens Amigos → Grupos de pedal (group-ride notifications). The Amigos
  /// tab watches [groupRidesRequestId] and switches its top segment.
  int groupRidesRequestId = 0;
  void openGroupRides() {
    groupRidesRequestId++;
    requestTab(2); // Amigos
  }

  /// Opens Amigos → Amigos, where the friend requests are.
  int friendsRequestId = 0;
  void openFriends() {
    friendsRequestId++;
    requestTab(2); // Amigos
  }

  /// Opens Perfil → Notificações.
  int notificationsRequestId = 0;
  void openNotifications() {
    notificationsRequestId++;
    requestTab(3); // Perfil
  }

  /// Set by RidesState: reloads friends and requests.
  VoidCallback? onFriendsChanged;

  // ---- Tabs (MainScaffold) ----
  int requestedTab = 0;
  int tabRequestId = 0;
  /// Asks MainScaffold to switch to [tab] (see MainScaffold.*Tab).
  void requestTab(int tab) {
    requestedTab = tab;
    tabRequestId++;
    notifyListeners();
  }
  String? get currentUserId => _supabase.auth.currentUser?.id;
  bool get isAdmin => _currentProfile?.isAdmin == true;

  /// The admin, who chooses the moderators.
  bool get isOwner => isAdmin && _currentProfile?.isOwner == true;

  bool _guestAccess = false;
  bool get guestAccess => _guestAccess;
  void setGuestAccess(bool v) { _guestAccess = v; notifyListeners(); }

  /// Asks the map to open the sign-in sheet (guests start on the map).
  int welcomeRequestId = 0;
  void requestWelcome() {
    welcomeRequestId++;
    notifyListeners();
  }

  // ---- Data ----
  List<POI> _pois = [];
  List<POI> get pois => _pois;

  List<InfraFeature> _infraFeatures = [];
  List<InfraFeature> get infraFeatures => _infraFeatures;

  List<NotificationEntry> _notifications = [];
  List<NotificationEntry> get notifications => _notifications;

  /// Number shown on the profile photo and on the Perfil tab.
  int get unreadNotifications =>
      _notifications.where((n) => n.readAt == null).length;

  /// Unread when the list was last opened: they keep the blue dot.
  Set<String> justReadNotifications = {};

  /// The person opened the notifications list: clears the number.
  Future<void> markNotificationsRead() async {
    final uid = currentUserId;
    final unread = {
      for (final n in _notifications)
        if (n.readAt == null) n.id
    };
    if (uid == null || unread.isEmpty) return;
    justReadNotifications = unread;
    _notifications = [for (final n in _notifications) n.asRead()];
    notifyListeners();
    try {
      await _supabase
          .from('notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('user_id', uid)
          .isFilter('read_at', null);
    } catch (e) {
      debugPrint('markNotificationsRead error: $e');
    }
  }

  // Community activity feed (recent approvals/rejections/furto) — shown
  // on the Notifications tab in Meu Perfil. Independent from the
  // per-user notifications table.
  List<ActivityEntry> _recentActivity = [];
  List<ActivityEntry> get recentActivity => _recentActivity;

  List<NotificationEntry> get unreadAlerts =>
      _notifications.where((n) => n.type == 'furto_alert' && n.readAt == null).toList();

  // ---- Layer visibility ----
  final Map<String, bool> _layerVisibility = {
    for (final t in InfraType.values)
      t.raw: t != InfraType.signed_route && t != InfraType.mountain_bike_trail,
    // All point layers start on (the map only draws the points around the
    // visible area), except the two accident layers — too much at once.
    for (final t in POIType.values)
      t.raw: t != POIType.acidente_ferido && t != POIType.acidente_morte,
    theftRiskLayerKey: false,
    roadIssueLayerKey: true, // "Problemas na ciclovia"
    'critical_areas': true, // "Áreas críticas (mais acidentes)"
  };
  /// SJC names for the same map (keys are the DB type strings).
  Map<String, bool> get layerVisibility => _layerVisibility;
  void setLayerVisibility(String key, bool value) => setLayerVisible(key, value);
  bool isLayerVisible(String raw) => _layerVisibility[raw] ?? false;
  /// The risk map on screen, if any. Only one at a time.
  RiskKind? get riskOnMap {
    for (final k in RiskKind.shown) {
      if (isLayerVisible(k.layerKey)) return k;
    }
    return null;
  }

  void setLayerVisible(String raw, bool v) {
    final risks = [for (final k in RiskKind.shown) k.layerKey, theftRiskLayerKey];
    if (v && risks.contains(raw)) {
      for (final k in risks) {
        _layerVisibility[k] = false;
      }
    }
    _layerVisibility[raw] = v;
    notifyListeners();
  }

  /// Adding places and reports: only from in or near DC. Says why if not.
  Future<bool> canContributeHere() async {
    try {
      final p = await Geolocator.getLastKnownPosition() ?? await Geolocator.getCurrentPosition();
      if (kmOutsideDC(p.latitude, p.longitude) <= maxRouteKmOutside) return true;
    } catch (_) {}
    showToast(contributeTooFarMessage);
    return false;
  }

  // ---- UI state ----
  POI? selectedPOI;
  void setSelectedPOI(POI? p) { selectedPOI = p; notifyListeners(); }

  /// When non-null, the map listens and pans+zooms to this coordinate
  /// (e.g. after the user taps a stolen-bike notification). The map
  /// clears it back to null once consumed.
  List<double>? pendingMapCenter; // [lat, lng]
  void requestMapCenter(double lat, double lng) {
    pendingMapCenter = [lat, lng];
    notifyListeners();
  }
  void clearMapCenter() { pendingMapCenter = null; }

  String? toastMessage;
  void showToast(String msg) {
    toastMessage = msg;
    notifyListeners();
    Future.delayed(const Duration(seconds: 3), () {
      if (toastMessage == msg) {
        toastMessage = null;
        notifyListeners();
      }
    });
  }

  // ---- Session ----
  Future<void> restoreSession() async {
    final session = _supabase.auth.currentSession;
    if (session != null) {
      await fetchProfile(session.user.id);
      _startNotificationListener();
      if (isAuthenticated) await checkTerms(session.user.id);
    }
    await fetchPOIs();
    await fetchInfraFeatures();
    unawaited(fetchRoadIssues()); // loaded together with the points
    // Road issues expire fast: refresh them when the app comes back.
    // Also the notifications that arrived in the meantime.
    _lifecycle ??= AppLifecycleListener(onResume: () {
      fetchRoadIssues();
      fetchNotifications();
      onFriendsChanged?.call();
    });
    if (isAuthenticated) {
      await fetchNotifications();
      unawaited(loadFavorites());
      unawaited(refreshAdminUnread());
    }
    notifyListeners();
  }

  // ---- Supabase Realtime: live notifications ----
  //
  // Subscribes to INSERTs on `public.notifications` filtered by the current
  // user's id. When a new row arrives (i.e. admin just approved a community
  // alert), we re-fetch the list so the unread banner + profile inbox update
  // without polling.

  RealtimeChannel? _notifChannel;

  void _startNotificationListener() {
    _notifChannel?.unsubscribe();
    final uid = currentUserId;
    if (uid == null) return;
    // Logout cancels the poll: turn it on again with the new session.
    unawaited(BackgroundPoll.schedule());
    _notifChannel = _supabase
        .channel('notifications-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: uid,
          ),
          callback: (payload) {
            final row = payload.newRecord;
            // Shared database: ignore notifications from another city's app,
            // except those between people.
            if ((row['city'] ?? appCity) != appCity &&
                !NotificationEntry.isSocial((row['type'] as String?) ?? '')) {
              return;
            }
            // Refresh the in-app inbox.
            fetchNotifications();
            if (((row['type'] as String?) ?? '').startsWith('friend_')) {
              onFriendsChanged?.call();
            }
            // Post an OS-level banner so the user sees the alert even when
            // the app is not in focus (no FCM — works while the websocket
            // is alive, i.e. foreground or recently backgrounded).
            final type = (row['type'] as String?) ?? '';
            final title = (row['title'] as String?) ?? L('New notification', 'Nueva notificación');
            final body = (row['body'] as String?) ?? '';
            // Message from the BikeMap team: refresh the unread badge.
            if (type == 'admin_message') unawaited(refreshAdminUnread());
            unawaited(BackgroundPoll.markShown(row['created_at'] as String?));
            LocalNotifications.instance.show(
              title: type == 'furto_alert'
                  ? L('🚨 ${title.isNotEmpty ? title : "Community alert"}', '🚨 ${title.isNotEmpty ? title : "Alerta de la comunidad"}')
                  : title,
              body: body,
              urgent: type == 'furto_alert',
              social: NotificationEntry.isSocial(type),
              // Tapping it opens the point / group rides / team messages.
              payload: notificationTapPayload(
                type: type,
                title: title,
                body: body,
                poiId: row['poi_id'] as String?,
                lat: (row['lat'] as num?)?.toDouble(),
                lng: (row['lng'] as num?)?.toDouble(),
              ),
            );
          },
        )
        .subscribe();
  }

  void _stopNotificationListener() {
    _notifChannel?.unsubscribe();
    _notifChannel = null;
  }

  /// Set when an admin suspended the account; MainScaffold shows it.
  String? suspendedMessage;

  Future<void> signIn(String email, String password) async {
    final res = await _supabase.auth.signInWithPassword(email: email, password: password);
    if (res.user != null) await _onSignedIn(res.user!.id);
  }

  Future<void> _onSignedIn(String uid) async {
    {
      await fetchProfile(uid);
      if (!isAuthenticated) return; // suspended
      await fetchNotifications();
      _startNotificationListener();
      _guestAccess = false;
      if (isAuthenticated) await checkTerms(uid);
      unawaited(loadFavorites());
      unawaited(refreshAdminUnread());
      notifyListeners();
    }
  }

  // ---- Termos de uso ----
  //
  // After sign-in the app shows the non-dismissible terms screen until the
  // user accepts the current version (shared with SJC/DC through
  // `profiles.terms_version`). Acceptance is cached per user id so an
  // offline start after accepting once doesn't block the app.

  /// True while the signed-in user still has to accept [currentTermsVersion].
  bool needsTerms = false;

  static String _termsKey(String uid) => 'termsAccepted_$uid';

  Future<void> checkTerms(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getInt(_termsKey(userId)) ?? 0) >= currentTermsVersion) {
      if (needsTerms) {
        needsTerms = false;
        notifyListeners();
      }
      return;
    }
    try {
      final res = await _supabase.rpc('my_terms_version');
      final version = res is num ? res.toInt() : int.tryParse('$res') ?? 0;
      if (currentUserId != userId) return;
      if (version >= currentTermsVersion) {
        await prefs.setInt(_termsKey(userId), version);
        needsTerms = false;
      } else {
        needsTerms = true;
      }
    } catch (e) {
      // Offline and never accepted on this device: ask (accepting needs
      // the connection anyway).
      debugPrint('my_terms_version error: $e');
      if (currentUserId != userId) return;
      needsTerms = true;
    }
    notifyListeners();
  }

  /// Saves acceptance of [currentTermsVersion]. Throws when the RPC fails.
  Future<void> acceptTerms() async {
    final uid = currentUserId;
    if (uid == null) return;
    await _supabase.rpc('accept_terms',
        params: {'p_version': currentTermsVersion});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_termsKey(uid), currentTermsVersion);
    needsTerms = false;
    notifyListeners();
  }

  /// Permanently deletes the signed-in user's account through the
  /// `delete-account` edge function (service role), then signs out.
  Future<void> deleteAccount() async {
    final session = _supabase.auth.currentSession;
    if (session == null) throw Exception(L('Not authenticated.', 'No autenticado.'));
    final res = await _supabase.functions.invoke(
      'delete-account',
      headers: {'Authorization': 'Bearer ${session.accessToken}'},
    );
    if (res.status >= 400) {
      throw Exception(L('Failed to delete account (${res.status}).', 'Error al eliminar la cuenta (${res.status}).'));
    }
    await logout();
    showToast(L('Your account was deleted. 👋', 'Tu cuenta fue eliminada. 👋'));
  }

  Future<void> signUp({required String email, required String password,
                       required String username, required String avatar,
                       Uint8List? photo}) async {
    final res = await _supabase.functions.invoke(
      'register-user',
      body: {
        'email': email, 'password': password, 'username': username,
        'avatar': avatar, 'city': appCity,
      },
    );
    if (res.status != 201) {
      final err = res.data is Map ? res.data['error'] as String? : null;
      throw Exception(err ?? L('Error creating account.', 'Error al crear la cuenta.'));
    }
    await signIn(email, password);
    // Optional profile photo chosen at sign-up. Non-fatal.
    if (photo != null && isAuthenticated) {
      try {
        await uploadAvatarPhoto(photo);
      } catch (e) {
        debugPrint('signUp photo failed (non-fatal): $e');
      }
    }
    showToast(L('🎉 Account created! Welcome, $username!', '🎉 ¡Cuenta creada! ¡Te damos la bienvenida, $username!'));
  }

  // ---- Google / Apple sign-in (like BikeMap SJC) ----
  //
  // Uses the account already saved on the phone. A first-time user gets a
  // profile from the database trigger with needs_setup = true; the app then
  // shows the one-time setup sheet (completeSetup) to choose the username.

  // Android finds its client by package name + key fingerprint, so it only
  // needs the Web client ID; iPhone also needs its own iOS client ID.
  static bool get googleSignInConfigured =>
      googleWebClientId.isNotEmpty &&
      (!Platform.isIOS || googleIosClientId.isNotEmpty);

  bool _googleReady = false;

  /// Returns false when the user cancelled.
  Future<bool> signInWithGoogle() async {
    final google = GoogleSignIn.instance;
    if (!_googleReady) {
      await google.initialize(
        clientId: Platform.isIOS ? googleIosClientId : null,
        serverClientId: googleWebClientId,
      );
      _googleReady = true;
    }
    final GoogleSignInAccount account;
    try {
      account = await google.authenticate();
    } on GoogleSignInException catch (e) {
      debugPrint('google sign-in: ${e.code} ${e.description}');
      if (e.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw Exception(L('Google didn\'t return the sign-in. Try again.', 'Google no devolvió el inicio de sesión. Inténtalo de nuevo.'));
    }
    // Google's ID token can carry an at_hash, which Supabase checks against
    // the access token, so send that too.
    const scopes = ['email', 'profile'];
    final authz =
        await account.authorizationClient.authorizationForScopes(scopes) ??
            await account.authorizationClient.authorizeScopes(scopes);
    await _supabase.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: authz.accessToken,
    );
    await _afterSocialSignIn();
    return true;
  }

  /// iPhone only. Returns false when the user cancelled.
  Future<bool> signInWithApple() async {
    final rawNonce = _supabase.auth.generateRawNonce();
    final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return false;
      rethrow;
    }
    final idToken = credential.identityToken;
    if (idToken == null) {
      throw Exception(L('Apple didn\'t return the sign-in. Try again.', 'Apple no devolvió el inicio de sesión. Inténtalo de nuevo.'));
    }
    await _supabase.auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: idToken,
      nonce: rawNonce,
    );
    await _afterSocialSignIn();
    return true;
  }

  Future<void> _afterSocialSignIn() async {
    final uid = currentUserId;
    if (uid == null) return;
    await _onSignedIn(uid);
    // Refresh the map behind the sheet; the sign-in is already done.
    unawaited(fetchPOIs());
  }

  /// One-time setup for Google/Apple accounts: saves the chosen username and
  /// moves the account to this app's city.
  Future<void> completeSetup(String username) async {
    final uid = currentUserId;
    if (uid == null) return;
    final name = username.trim();
    final patch = <String, dynamic>{
      'username': name,
      'city': appCity,
      'needs_setup': false,
    };
    try {
      await _supabase.from('profiles').update(patch).eq('id', uid);
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw Exception(L('Username already taken.', 'Nombre de usuario ya en uso.'));
      rethrow;
    }
    await fetchProfile(uid);
    showToast(L('🎉 Welcome, $name!', '🎉 ¡Te damos la bienvenida, $name!'));
  }

  /// "Esqueci minha senha": Supabase e-mails a reset link.
  Future<void> resetPassword(String email) async {
    await _supabase.auth.resetPasswordForEmail(email);
  }

  /// "Alterar senha" (signed in).
  Future<void> changePassword(String newPassword) async {
    await _supabase.auth.updateUser(UserAttributes(password: newPassword));
  }

  Future<void> logout() async {
    _stopNotificationListener();
    await BackgroundPoll.cancel(); // stop background polling
    if (_googleReady) {
      try { await GoogleSignIn.instance.signOut(); } catch (_) {}
    }
    await _supabase.auth.signOut();
    _currentProfile = null;
    _pois = [];
    _notifications = [];
    justReadNotifications = {};
    favoriteIds = {};
    _onlyFavorites = false;
    adminUnread = 0;
    clearBikeRoute();
    _guestAccess = false;
    needsTerms = false;
    notifyListeners();
  }

  // ---- Profile ----
  Future<void> fetchProfile(String userId) async {
    try {
      final rows = await _supabase
          .from('profiles')
          .select()
          .eq('id', userId)
          .limit(1);
      if ((rows as List).isEmpty) {
        showToast(L('Your account was removed by an admin.', 'Tu cuenta fue eliminada por el administrador.'));
        await logout();
        return;
      }
      final p = Profile.fromJson(rows.first as Map<String, dynamic>);
      if (p.isBlocked) {
        // Banned by an admin: sign out and explain why ("Conta suspensa").
        var msg = L('Your account was suspended for violating community rules.', 'Tu cuenta fue suspendida por violar las reglas de la comunidad.');
        final r = p.blockedReason?.trim() ?? '';
        if (r.isNotEmpty) msg += L('\n\nReason: $r', '\n\nMotivo: $r');
        suspendedMessage = msg;
        await logout();
        return;
      }
      _currentProfile = p;
      notifyListeners();
    } catch (e) {
      debugPrint('fetchProfile error: $e');
    }
  }

  // ---- POIs ----
  Future<void> fetchPOIs() async {
    // 1. Show cached data instantly if present (snappy cold-launch).
    //    Then always revalidate from Supabase so points added by other
    //    clients (iOS, other Androids) show up without waiting for the
    //    24h TTL — the TTL is now just a hint for "how stale data could
    //    be if the network is down at launch".
    final (cached, isFresh) = await LocalCache.load('pois_cache.json');
    if (cached != null) {
      _pois = cached.map(POI.fromJson).toList();
      notifyListeners();
      debugPrint('fetchPOIs cache hit (${_pois.length}, fresh=$isFresh) — revalidating');
    }

    // 2. Always paginate from Supabase to pick up new community points.
    try {
      final all = <Map<String, dynamic>>[];
      const pageSize = 1000;
      int offset = 0;
      while (true) {
        final rows = await _supabase
            .from('pois')
            .select()
            .eq('status', 'approved')
            .order('id', ascending: true)
            .range(offset, offset + pageSize - 1);
        if ((rows as List).isEmpty) break;
        all.addAll(rows.cast<Map<String, dynamic>>());
        if (rows.length < pageSize) break;
        offset += pageSize;
      }
      _pois = all.map(POI.fromJson).toList();
      await LocalCache.save('pois_cache.json', all);
      notifyListeners();
      debugPrint('fetchPOIs refreshed ${_pois.length} rows from network');
    } catch (e) {
      debugPrint('fetchPOIs error: $e');
    }
  }

  // ---- Infra ----
  Future<void> fetchInfraFeatures() async {
    final (cached, isFresh) = await LocalCache.load('infra_cache.json');
    if (cached != null) {
      _infraFeatures = cached.map(InfraFeature.fromJson).toList();
      notifyListeners();
      debugPrint('fetchInfraFeatures cache hit (${_infraFeatures.length}, fresh=$isFresh)');
      // Always revalidate (like fetchPOIs): new layers such as the
      // "proibida" streets must not wait for the 24h cache to expire.
    }

    try {
      final all = <Map<String, dynamic>>[];
      const pageSize = 1000;
      int offset = 0;
      while (true) {
        final rows = await _supabase
            .from('infra_features')
            .select('id,name,type,coordinates')
            .order('id', ascending: true)
            .range(offset, offset + pageSize - 1);
        if ((rows as List).isEmpty) break;
        all.addAll(rows.cast<Map<String, dynamic>>());
        if (rows.length < pageSize) break;
        offset += pageSize;
      }
      _infraFeatures = all.map(InfraFeature.fromJson).toList();
      await LocalCache.save('infra_cache.json', all);
      notifyListeners();
      debugPrint('fetchInfraFeatures refreshed ${_infraFeatures.length} from network');
    } catch (e) {
      debugPrint('fetchInfraFeatures error: $e');
    }
  }

  // ---- Notifications ----
  Future<void> fetchNotifications() async {
    if (currentUserId == null) return;
    try {
      final rows = await _supabase
          .from('notifications')
          .select('id,type,poi_id,title,body,lat,lng,read_at,created_at,ref_id')
          .eq('user_id', currentUserId!)
          .order('created_at', ascending: false)
          .limit(50);
      _notifications = (rows as List)
          .map((r) => NotificationEntry.fromJson(r as Map<String, dynamic>))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('fetchNotifications error: $e');
    }
  }

  Future<void> openNotification(NotificationEntry entry) async {
    if (entry.poiId != null) {
      POI? poi;
      try {
        poi = _pois.firstWhere((p) => p.id == entry.poiId);
      } catch (_) {
        if (entry.lat != null && entry.lng != null) {
          poi = POI(
            id: entry.poiId!,
            typeRaw: POIType.furto.raw,
            lat: entry.lat!, lng: entry.lng!,
            title: entry.title, description: entry.body,
            authorUsername: '',
          );
          _pois = [..._pois, poi];
        }
      }
      if (poi != null) {
        _layerVisibility[poi.typeRaw] = true;
        selectedPOI = poi;
      }
    }
    if (entry.readAt == null) {
      try {
        await _supabase
            .from('notifications')
            .update({'read_at': DateTime.now().toUtc().toIso8601String()})
            .eq('id', entry.id);
      } catch (_) {}
      await fetchNotifications();
    } else {
      notifyListeners();
    }
  }

  // ---- Add general POI (paraciclo, loja, etc.) ----
  Future<void> submitPOI({
    required POIType type,
    required double lat, required double lng,
    required String title, required String description,
    Uint8List? photo,
  }) async {
    final userId = currentUserId;
    final userName = _currentProfile?.username;
    if (userId == null || userName == null) {
      throw Exception(L('Not authenticated.', 'No autenticado.'));
    }
    final id = 'u_${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    await _supabase.from('pois').insert({
      'id': id, 'type': type.raw, 'title': title, 'description': description,
      // Points go live right away (no admin approval, like BikeMap SJC).
      // Theft reports still wait for an admin.
      'status': type == POIType.furto ? 'pending' : 'approved',
      'lat': lat, 'lng': lng,
      'author_username': userName, 'author_id': userId,
    });
    setLayerVisible(type.raw, true);
    // Optional photo, saved to poi_photos once the point exists. Non-fatal.
    if (photo != null && type.allowsPhotos) {
      try {
        await addPOIPhoto(poiId: id, bytes: photo);
      } catch (e) {
        debugPrint('submitPOI photo failed (non-fatal): $e');
      }
    }
    await fetchPOIs();
    showToast(type == POIType.furto
        ? L('✅ Report sent. It will show on the map once an admin approves it.', '✅ Reporte enviado. Aparecerá en el mapa cuando un admin lo apruebe.')
        : L('✅ Place published on the map! Thanks for contributing.', '✅ ¡Lugar publicado en el mapa! Gracias por contribuir.'));
  }

  // ---- Storage: photo upload for furto submissions ----
  // ---- My bikes ----
  List<Bike> _bikes = [];
  List<Bike> get bikes => _bikes;

  Future<void> fetchBikes() async {
    final uid = currentUserId;
    if (uid == null) return;
    try {
      final rows = await _supabase
          .from('bikes')
          .select()
          .eq('user_id', uid)
          .order('created_at', ascending: false);
      _bikes = (rows as List)
          .map((r) => Bike.fromJson(r as Map<String, dynamic>))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('fetchBikes error: $e');
    }
  }

  Future<String?> _uploadBikePhoto(List<int> bytes) async {
    try {
      final fileName = 'bike_${DateTime.now().millisecondsSinceEpoch ~/ 1000}.jpg';
      await _supabase.storage.from('bike-photos').uploadBinary(
            fileName,
            Uint8List.fromList(bytes),
            fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
          );
      return _supabase.storage.from('bike-photos').getPublicUrl(fileName);
    } catch (e) {
      debugPrint('uploadBikePhoto error: $e');
      return null;
    }
  }

  Future<Bike?> addBike({
    required String nickname,
    required String brand,
    required String color,
    required String aro,
    required String serialNumber,
    required String details,
    List<int>? imageBytes,
  }) async {
    final uid = currentUserId;
    if (uid == null) return null;
    String? imageUrl;
    if (imageBytes != null) imageUrl = await _uploadBikePhoto(imageBytes);

    final inserted = await _supabase.from('bikes').insert({
      'user_id': uid,
      'nickname': nickname,
      'brand': brand,
      'color': color,
      'aro': aro,
      'serial_number': serialNumber,
      'details': details,
      'image_url': imageUrl,
    }).select().single();

    final bike = Bike.fromJson(inserted);
    _bikes.insert(0, bike);
    notifyListeners();
    return bike;
  }

  /// "Editar bike": saves the fields and, optionally, a new or no photo.
  Future<void> updateBike(
    Bike bike, {
    required String nickname,
    required String brand,
    required String color,
    required String aro,
    required String serialNumber,
    required String details,
    Uint8List? newImageBytes,
    bool removeImage = false,
  }) async {
    String? imageUrl = removeImage ? null : bike.imageUrl;
    if (newImageBytes != null) {
      imageUrl = await _uploadBikePhoto(newImageBytes) ?? imageUrl;
    }
    final updated = await _supabase.from('bikes').update({
      'nickname': nickname,
      'brand': brand,
      'color': color,
      'aro': aro,
      'serial_number': serialNumber,
      'details': details,
      'image_url': imageUrl,
    }).eq('id', bike.id).select().single();
    final idx = _bikes.indexWhere((b) => b.id == bike.id);
    if (idx != -1) _bikes[idx] = Bike.fromJson(updated);
    notifyListeners();
  }

  Future<void> deleteBike(Bike b) async {
    try {
      await _supabase.from('bikes').delete().eq('id', b.id);
      _bikes.removeWhere((x) => x.id == b.id);
      notifyListeners();
    } catch (e) {
      debugPrint('deleteBike error: $e');
    }
  }

  Future<String?> uploadFurtoPhoto(List<int> bytes) async {
    try {
      final fileName = 'alert_${DateTime.now().millisecondsSinceEpoch ~/ 1000}.jpg';
      await _supabase.storage.from('community-alert-photos').uploadBinary(
        fileName,
        Uint8List.fromList(bytes),
        fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
      );
      final url = _supabase.storage
          .from('community-alert-photos')
          .getPublicUrl(fileName);
      return url;
    } catch (e) {
      debugPrint('uploadFurtoPhoto error: $e');
      return null;
    }
  }

  // ---- Community alert submission ----
  Future<void> submitFurtoAlert({
    required double lat, required double lng,
    required String title, required String description,
    DateTime? incidentAt,
    Uint8List? photo,
  }) async {
    final userId = currentUserId;
    final userName = _currentProfile?.username;
    if (userId == null || userName == null) {
      throw Exception(L('Not authenticated.', 'No autenticado.'));
    }
    final id = 'u_${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    await _supabase.from('pois').insert({
      'id': id, 'type': 'furto', 'title': title, 'description': description,
      'status': 'pending',
      'lat': lat, 'lng': lng,
      'author_username': userName, 'author_id': userId,
      if (incidentAt != null) 'incident_at': incidentAt.toUtc().toIso8601String(),
    });
    // Photo of the bike, in poi_photos: hidden until an admin approves.
    var photoLost = false;
    if (photo != null) {
      try {
        await addPOIPhoto(poiId: id, bytes: photo);
      } catch (e) {
        photoLost = true;
        debugPrint('submitFurtoAlert photo failed (non-fatal): $e');
      }
    }
    await fetchPOIs();
    showToast(photoLost
        ? L('⚠️ Submitted, but the photo wasn\'t. Check your connection.', '⚠️ Enviado, pero la foto no. Revisa tu conexión.')
        : L('✅ Report sent. It will show on the map once an admin approves it.', '✅ Reporte enviado. Aparecerá en el mapa cuando un admin lo apruebe.'));
    // Only admins are told, so they can review the report. Nobody else is
    // alerted (simple theft report, like BikeMap SJC).
    try {
      await _supabase.functions.invoke('notify-admin-furto', body: {
        'poi_id': id, 'title': title, 'description': description,
        'lat': lat.toString(), 'lng': lng.toString(), 'author': userName,
      });
    } catch (_) {}
  }

  // ---- User contributions ----
  List<POI> _userPOIs = [];
  List<POI> get userPOIs => _userPOIs;

  Future<void> fetchUserPOIs() async {
    if (currentUserId == null) return;
    try {
      final rows = await _supabase
          .from('pois')
          .select()
          .eq('author_id', currentUserId!)
          .order('created_at', ascending: false);
      _userPOIs = (rows as List)
          .map((r) => POI.fromJson(r as Map<String, dynamic>))
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('fetchUserPOIs error: $e');
    }
  }

  // ---- Community activity feed ----
  //
  // Shows the 5 most recent approved POIs (excluding furto) plus every
  // furto alert from the past 30 days. No rejected entries — keeps the
  // feed focused on map activity that's still visible.
  Future<void> fetchRecentActivity({
    int approvedLimit = 5,
    int furtoWindowDays = 30,
  }) async {
    try {
      // 5 latest non-furto approvals.
      final approvedRows = await _supabase
          .from('pois')
          .select()
          .eq('status', 'approved')
          .neq('type', 'furto')
          .order('created_at', ascending: false)
          .limit(approvedLimit);
      final approved = (approvedRows as List)
          .map((r) => POI.fromJson(r as Map<String, dynamic>))
          .map(ActivityEntry.fromApprovedPOI)
          .toList();

      // All furto alerts from the past N days.
      final since = DateTime.now()
          .toUtc()
          .subtract(Duration(days: furtoWindowDays))
          .toIso8601String();
      final furtoRows = await _supabase
          .from('pois')
          .select()
          .eq('status', 'approved')
          .eq('type', 'furto')
          .gte('created_at', since)
          .order('created_at', ascending: false);
      final furtos = (furtoRows as List)
          .map((r) => POI.fromJson(r as Map<String, dynamic>))
          .map(ActivityEntry.fromApprovedPOI)
          .toList();

      _recentActivity = [...approved, ...furtos]
        ..sort((a, b) => b.when.compareTo(a.when));
      notifyListeners();
    } catch (e) {
      debugPrint('fetchRecentActivity error: $e');
    }
  }

  // ---- Admin: pending POIs ----
  int _pendingCount = 0;
  int get pendingCount => _pendingCount;

  Future<List<POI>> fetchPendingPOIs() async {
    if (!isAdmin) return [];
    try {
      final rows = await _supabase
          .from('pois')
          .select()
          .eq('status', 'pending')
          .order('created_at', ascending: false);
      final list = (rows as List)
          .map((r) => POI.fromJson(r as Map<String, dynamic>))
          .toList();
      if (_pendingCount != list.length) {
        _pendingCount = list.length;
        notifyListeners();
      }
      return list;
    } catch (e) {
      debugPrint('fetchPendingPOIs error: $e');
      return [];
    }
  }

  Future<void> refreshPendingCount() async {
    if (!isAdmin) {
      if (_pendingCount != 0) {
        _pendingCount = 0;
        notifyListeners();
      }
      return;
    }
    try {
      final res = await _supabase
          .from('pois')
          .select('id')
          .eq('status', 'pending')
          .count();
      if (_pendingCount != res.count) {
        _pendingCount = res.count;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('refreshPendingCount error: $e');
    }
  }

  Future<void> approvePOI(POI poi) async {
    await _supabase.from('pois').update({'status': 'approved'}).eq('id', poi.id);
    // Re-fetch the row so we pick up the trigger-assigned code-prefixed title.
    POI finalPOI = poi;
    try {
      final rows = await _supabase.from('pois').select().eq('id', poi.id).limit(1);
      if ((rows as List).isNotEmpty) {
        finalPOI = POI.fromJson(rows.first as Map<String, dynamic>);
      }
    } catch (_) {}
    final idx = _pois.indexWhere((p) => p.id == finalPOI.id);
    if (idx >= 0) {
      _pois[idx] = finalPOI;
    } else {
      _pois.add(finalPOI);
    }
    _layerVisibility[finalPOI.typeRaw] = true;
    if (_pendingCount > 0) _pendingCount -= 1;
    showToast(L('✅ Point approved and published on the map.', '✅ Punto aprobado y publicado en el mapa.'));
    notifyListeners();
    // Fire notification fanout server-side (fail silently).
    try {
      await _supabase.functions.invoke('notify-poi-approved', body: {
        'poi_id': finalPOI.id, 'poi_type': finalPOI.typeRaw,
        'title': finalPOI.title, 'description': finalPOI.description,
        'lat': finalPOI.lat.toString(), 'lng': finalPOI.lng.toString(),
        // Including author_id lets the function (a) post a
        // "Seu ponto foi aprovado" notification to the author and
        // (b) exclude the author from the furto community fan-out.
        'author_id': finalPOI.authorId,
      });
    } catch (e) {
      debugPrint('notify-poi-approved invoke error: $e');
    }
  }

  Future<void> rejectPOI(POI poi) async {
    await _supabase.from('pois').delete().eq('id', poi.id);
    _pois.removeWhere((p) => p.id == poi.id);
    _userPOIs.removeWhere((p) => p.id == poi.id);
    if (_pendingCount > 0) _pendingCount -= 1;
    showToast(L('🗑️ Point rejected.', '🗑️ Punto rechazado.'));
    notifyListeners();
  }

  /// Admin: edit the title and description of any point.
  Future<void> updatePOIContent(POI poi,
      {required String title, required String description}) async {
    if (!isAdmin) return;
    try {
      await _supabase.from('pois').update({
        'title': title,
        'description': description,
      }).eq('id', poi.id);
      final updated = POI(
        id: poi.id, typeRaw: poi.typeRaw, lat: poi.lat, lng: poi.lng,
        title: title, description: description,
        authorUsername: poi.authorUsername, authorId: poi.authorId,
        createdAt: poi.createdAt, status: poi.status, code: poi.code,
      );
      final idx = _pois.indexWhere((p) => p.id == poi.id);
      if (idx >= 0) _pois[idx] = updated;
      if (selectedPOI?.id == poi.id) selectedPOI = updated;
      notifyListeners();
      showToast(L('✏️ Point updated.', '✏️ Punto actualizado.'));
    } catch (e) {
      debugPrint('updatePOIContent error: $e');
      showToast(L('❌ Couldn\'t update the point.', '❌ No se pudo actualizar el punto.'));
      rethrow;
    }
  }

  Future<void> adminDeletePOI(POI poi) async {
    if (!isAdmin) return;
    await _supabase.from('pois').delete().eq('id', poi.id);
    _pois.removeWhere((p) => p.id == poi.id);
    _userPOIs.removeWhere((p) => p.id == poi.id);
    if (selectedPOI?.id == poi.id) selectedPOI = null;
    showToast(L('🗑️ Point deleted from the map.', '🗑️ Punto eliminado del mapa.'));
    notifyListeners();
  }

  // ---- Ranking ----
  /// Who added points with this city's app (map_contributors), wherever the
  /// account was created: the 20 first, plus my own row when further down
  /// (last when I never added one). Null = could not load.
  Future<List<({int rank, bool isMe, Profile profile})>?> rankedUsers() async {
    try {
      final rows = await _supabase.rpc('map_contributors');
      return [
        for (final r in (rows as List).cast<Map<String, dynamic>>())
          (
            rank: (r['rank'] as num).toInt(),
            isMe: r['is_me'] == true,
            profile: Profile.fromJson(r),
          ),
      ];
    } catch (e) {
      debugPrint('rankedUsers error: $e');
      return null;
    }
  }

  // ---- Admin: moderate user (block / unblock / delete) ----
  Future<bool> moderateUser(String targetId, String action) async {
    if (!isAdmin) return false;
    try {
      await _supabase.functions.invoke('admin-moderate-user',
          body: {'target_user_id': targetId, 'action': action});
      return true;
    } catch (e) {
      debugPrint('moderateUser failed: $e');
      return false;
    }
  }

  // ---- Profile edit + uploaded photo (ported from BikeMap SJC) ----

  /// Saves username + asset avatar, then reloads the profile row.
  Future<void> updateProfile({required String username, required String avatar}) async {
    final userId = currentUserId;
    if (userId == null) return;
    await _supabase
        .from('profiles')
        .update({'username': username, 'avatar': avatar}).eq('id', userId);
    await fetchProfile(userId);
  }

  /// Uploads a cropped JPEG to `profile-photos/<user_id>/<ms>.jpg`, stores
  /// the public URL on the profile and deletes the photo it replaces.
  /// Returns the URL, or null on any error.
  Future<String?> uploadAvatarPhoto(Uint8List bytes) async {
    final userId = currentUserId;
    if (userId == null) return null;
    try {
      final fileName = '$userId/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await _supabase.storage.from('profile-photos').uploadBinary(
            fileName,
            bytes,
            fileOptions: const FileOptions(
                contentType: 'image/jpeg', upsert: true, cacheControl: '3600'),
          );
      final url = _supabase.storage.from('profile-photos').getPublicUrl(fileName);
      final oldUrl = currentProfile?.avatarUrl;
      await _supabase.from('profiles').update({'avatar_url': url}).eq('id', userId);
      await fetchProfile(userId);
      const marker = '/profile-photos/';
      final i = oldUrl?.indexOf(marker) ?? -1;
      if (i >= 0) {
        final oldKey = oldUrl!.substring(i + marker.length).split('?').first;
        if (oldKey != fileName) {
          try { await _supabase.storage.from('profile-photos').remove([oldKey]); } catch (_) {}
        }
      }
      return url;
    } catch (e) {
      debugPrint('uploadAvatarPhoto error: $e');
      return null;
    }
  }

  /// Removes the uploaded photo (column + best-effort storage delete).
  Future<void> clearAvatarPhoto() async {
    final userId = currentUserId;
    if (userId == null) return;
    final oldUrl = currentProfile?.avatarUrl;
    await _supabase.from('profiles').update({'avatar_url': null}).eq('id', userId);
    await fetchProfile(userId);
    const marker = '/profile-photos/';
    final i = oldUrl?.indexOf(marker) ?? -1;
    if (i >= 0) {
      try {
        await _supabase.storage
            .from('profile-photos')
            .remove([oldUrl!.substring(i + marker.length).split('?').first]);
      } catch (_) {}
    }
  }

  // =====================================================================
  // Ported from BikeMap SJC: road issues, favorites, point photos/reports,
  // focus on a point, team messages, route planner.
  // =====================================================================

  // ── Problemas na ciclovia (road_issues_active) ───────────────────────────
  List<RoadIssue> roadIssues = [];
  AppLifecycleListener? _lifecycle;

  Future<void> fetchRoadIssues() async {
    try {
      roadIssues = await RoadIssuesApi.active();
      notifyListeners();
    } catch (e) {
      debugPrint('road_issues_active error: $e');
    }
  }

  // ── Favorites (public.poi_favorites) ─────────────────────────────────────
  /// Ids of the places the signed-in person marked as favorite.
  Set<String> favoriteIds = {};

  /// Map filter: show only favorite places.
  bool _onlyFavorites = false;
  bool get onlyFavorites => _onlyFavorites;
  set onlyFavorites(bool v) {
    _onlyFavorites = v;
    notifyListeners();
  }

  bool isFavorite(POI poi) => favoriteIds.contains(poi.id);

  Future<void> loadFavorites() async {
    if (currentUserId == null) return;
    try {
      final rows = await _supabase.from('poi_favorites').select('poi_id');
      favoriteIds = {
        for (final r in rows as List) (r as Map)['poi_id'].toString(),
      };
      notifyListeners();
    } catch (e) {
      debugPrint('loadFavorites error: $e');
    }
  }

  /// Optimistic toggle; goes back if the server refuses.
  void toggleFavorite(POI poi) {
    final uid = currentUserId;
    if (uid == null) {
      showToast(L('Sign in to save favorites.', 'Inicia sesión para guardar favoritos.'));
      return;
    }
    final wasFav = favoriteIds.contains(poi.id);
    if (wasFav) {
      favoriteIds.remove(poi.id);
    } else {
      favoriteIds.add(poi.id);
    }
    HapticFeedback.lightImpact();
    notifyListeners();
    () async {
      try {
        if (wasFav) {
          await _supabase.from('poi_favorites').delete().eq('poi_id', poi.id);
        } else {
          await _supabase
              .from('poi_favorites')
              .insert({'user_id': uid.toLowerCase(), 'poi_id': poi.id});
        }
      } catch (e) {
        debugPrint('toggleFavorite error: $e');
        if (wasFav) {
          favoriteIds.add(poi.id);
        } else {
          favoriteIds.remove(poi.id);
        }
        notifyListeners();
        showToast(L('Couldn\'t save the favorite.', 'No se pudo guardar el favorito.'));
      }
    }();
  }


  // ── Point photos & reports (sql/09_reports_and_point_photos.sql) ────────

  static const _poiPhotoColumns = 'id,poi_id,user_id,url,path,status';

  Future<List<PoiPhoto>> fetchPOIPhotos(String poiId) async {
    try {
      final rows = await _supabase
          .from('poi_photos')
          .select(_poiPhotoColumns)
          .eq('poi_id', poiId)
          .eq('status', 'visible')
          .order('created_at', ascending: true);
      return (rows as List)
          .map((r) => PoiPhoto.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('fetchPOIPhotos error: $e');
      return [];
    }
  }

  /// Uploads to `poi-photos/<user id>/<point id>_<time>.jpg` and links it to
  /// the point. Throws on failure.
  Future<PoiPhoto> addPOIPhoto({required String poiId, required Uint8List bytes}) async {
    final userId = currentUserId?.toLowerCase();
    if (userId == null) throw Exception(L('Sign in to continue.', 'Inicia sesión para continuar.'));
    final safeId = poiId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final seconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final path = '$userId/${safeId}_$seconds.jpg';
    final bucket = _supabase.storage.from('poi-photos');
    await bucket.uploadBinary(
      path,
      bytes,
      fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
    );
    final url = bucket.getPublicUrl(path);
    try {
      final row = await _supabase
          .from('poi_photos')
          .insert({'poi_id': poiId, 'user_id': userId, 'url': url, 'path': path})
          .select(_poiPhotoColumns)
          .single();
      return PoiPhoto.fromJson(row);
    } catch (e) {
      // Don't leave an orphan file.
      try { await bucket.remove([path]); } catch (_) {}
      rethrow;
    }
  }

  /// Own photo, or any photo for admins. The file goes too.
  Future<void> deletePOIPhoto(PoiPhoto photo) async {
    await _supabase.from('poi_photos').delete().eq('id', photo.id);
    try {
      await _supabase.storage.from('poi-photos').remove([photo.path]);
    } catch (e) {
      debugPrint('deletePOIPhoto storage error (non-fatal): $e');
    }
  }

  /// Files a report about a point ([photoId] null) or one of its photos.
  /// Throws [AlreadyReportedException] if this user already has one open.
  Future<void> reportPOI({
    required String poiId,
    String? photoId,
    required ReportReason reason,
    required String details,
  }) async {
    final userId = currentUserId;
    if (userId == null) throw Exception(L('Sign in to continue.', 'Inicia sesión para continuar.'));
    final trimmed = details.trim();
    try {
      await _supabase.from('poi_reports').insert({
        'poi_id': poiId,
        'photo_id': photoId,
        'reporter_id': userId,
        'reason': reason.value,
        'details': trimmed.isEmpty ? null : trimmed,
      });
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw const AlreadyReportedException();
      rethrow;
    }
  }

  /// Admin: every open report, newest first.
  Future<List<AdminReportRow>> fetchOpenReports() async {
    try {
      final rows = await _supabase
          .from('poi_reports')
          .select('id,reason,details,created_at,pois!poi_reports_poi_id_fkey!inner(id,title,type,author_id),poi_photos!poi_reports_photo_id_fkey(id,url,path,status,user_id)')
          .isFilter('resolved_at', null)
          .order('created_at', ascending: false);
      return (rows as List)
          .map((r) => AdminReportRow.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('fetchOpenReports error: $e');
      return [];
    }
  }

  /// Admin: closes every open report about the same point ([photoId] null)
  /// or photo.
  Future<void> resolveReports({required String poiId, String? photoId}) async {
    var q = _supabase
        .from('poi_reports')
        .update({
          'resolved_at': DateTime.now().toUtc().toIso8601String(),
          'resolved_by': currentUserId,
        })
        .eq('poi_id', poiId)
        .isFilter('resolved_at', null);
    q = photoId != null ? q.eq('photo_id', photoId) : q.isFilter('photo_id', null);
    await q;
  }

  /// Admin: puts a photo hidden by reports back on the point.
  Future<void> setPOIPhotoVisible(String photoId) async {
    await _supabase.from('poi_photos').update({'status': 'visible'}).eq('id', photoId);
  }


  /// When non-null, the map screen pans+zooms to this POI's coordinate
  /// and opens its detail sheet. Set by notification taps from the
  /// profile screen. Map screen clears it after consuming.
  POI? pendingFocusPOI;
  void requestFocusPOI(POI p) {
    pendingFocusPOI = p;
    notifyListeners();
  }

  void clearPendingFocusPOI() { pendingFocusPOI = null; }


  /// Opens "Mensagens da equipe BikeMap" (admin_message notifications).
  /// The root scaffold watches [teamMessagesRequestId] and pushes the screen.
  int teamMessagesRequestId = 0;
  void openTeamMessages() {
    teamMessagesRequestId++;
    notifyListeners();
  }

  /// Unread messages from the BikeMap team (my_admin_unread()). Shown as a
  /// badge on the "Mensagens da equipe" row in Perfil.
  int adminUnread = 0;
  Future<void> refreshAdminUnread() async {
    if (currentUserId == null) {
      if (adminUnread != 0) {
        adminUnread = 0;
        notifyListeners();
      }
      return;
    }
    try {
      final n = await _supabase.rpc('my_admin_unread');
      final v = (n as num?)?.toInt() ?? 0;
      if (v != adminUnread) {
        adminUnread = v;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('my_admin_unread error: $e');
    }
  }


  // ── Route planning (Phase 2) ──────────────────────────────────────────────

  /// Currently displayed bike route. Set by [fetchBikeRoute], cleared by
  /// [clearBikeRoute]. `MapScreen` renders it as a Polyline on top of the
  /// infra features and shows a summary pill with distance + estimated time.
  BikeRoute? currentRoute;
  bool routeLoading = false;
  String? routeError;

  /// Full plan shown by the route panel (options, accidents, parking).
  /// [currentRoute] always mirrors the selected option.
  RoutePlan? routePlan;
  int selectedRouteIndex = 0;

  RouteOption? get selectedRouteOption {
    final plan = routePlan;
    if (plan == null || plan.options.isEmpty) return null;
    return plan.options[selectedRouteIndex.clamp(0, plan.options.length - 1)];
  }

  /// Ask the `bike-route` edge function for a bike-optimized route from
  /// [from] to [to]. Kept for older callers — delegates to [planRoute] and
  /// returns the recommended route.
  Future<BikeRoute?> fetchBikeRoute(LatLng from, LatLng to,
      {String profile = 'cycling-regular', String? destinationName}) async {
    final plan = await planRoute(from, to,
        destinationName: destinationName ?? L('Destination', 'Destino'), profile: profile);
    return plan == null ? null : currentRoute;
  }

  /// Safe route planner: asks `bike-route` for route options (safest /
  /// fastest), accidents along each one and parking near [to]. Sets
  /// [routePlan] + [currentRoute] on success; returns null on failure and
  /// populates [routeError] with a user-facing message.
  ///
  /// [originName] / [originIsMyLocation] describe [from] for the panel
  /// ("De: …"); [finalDestination] is set when heading to a bike rack near
  /// the place the user actually wants to reach.
  Future<RoutePlan?> planRoute(LatLng from, LatLng to,
      {required String destinationName,
      String? originName,
      bool originIsMyLocation = true,
      RouteDestination? finalDestination,
      String profile = 'cycling-regular'}) async {
    // Too far from Greater São Paulo: don't route over highways.
    if (kmOutsideDC(from.latitude, from.longitude) > maxRouteKmOutside ||
        kmOutsideDC(to.latitude, to.longitude) > maxRouteKmOutside) {
      routeError = routeTooFarMessage;
      notifyListeners();
      return null;
    }
    routeLoading = true;
    routeError = null;
    notifyListeners();
    try {
      // Offline simulator testing:
      // flutter run --dart-define=BIKEROUTE_MOCK=true (debug builds only).
      final dynamic data;
      if (kDebugMode && const bool.fromEnvironment('BIKEROUTE_MOCK')) {
        data = await _mockRoutePlan(from, to);
      } else {
        final resp = await _supabase.functions.invoke('bike-route', body: {
          'from_lat': from.latitude,
          'from_lng': from.longitude,
          'to_lat':   to.latitude,
          'to_lng':   to.longitude,
          'profile':  profile,
        });
        data = resp.data;
      }
      if (data is! Map) {
        routeError = _routeFailed;
        return null;
      }
      final plan = RoutePlan.fromJson(data,
          destinationName: destinationName,
          destination: to,
          origin: from,
          originName: originName ?? L('My location', 'Mi ubicación'),
          originIsMyLocation: originIsMyLocation,
          finalDestination: finalDestination,
          fallbackProfile: profile);
      if (plan.options.isEmpty) {
        routeError = _routeFailed;
        return null;
      }
      routePlan = plan;
      selectedRouteIndex = plan.recommendedIndex;
      currentRoute = selectedRouteOption!.toBikeRoute(plan.profile);
      return plan;
    } on FunctionException catch (e) {
      debugPrint('planRoute error: ${e.status} ${e.details}');
      routeError = _routeFailed;
      return null;
    } catch (e) {
      debugPrint('planRoute error: $e');
      routeError = _routeFailed;
      return null;
    } finally {
      routeLoading = false;
      notifyListeners();
    }
  }

  /// Debug-only: fakes 3 straight-line routes and scores them with the real
  /// database functions (route_safety / parking_near).
  Future<Map<String, dynamic>> _mockRoutePlan(LatLng from, LatLng to) async {
    List<List<double>> line(List<LatLng> pts) {
      final out = <List<double>>[];
      for (var i = 0; i + 1 < pts.length; i++) {
        for (var k = 0; k < 20; k++) {
          final t = k / 20;
          out.add([
            pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * t,
            pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * t,
          ]);
        }
      }
      out.add([pts.last.longitude, pts.last.latitude]);
      return out;
    }
    final lines = [
      line([from, LatLng(to.latitude, from.longitude), to]),
      line([from, to]),
      line([from, LatLng(from.latitude, to.longitude), to]),
    ];
    final rated = await _supabase.rpc('route_safety',
        params: {'p_city': appCity, 'p_routes': lines}) as Map<String, dynamic>;
    final park = await _supabase.rpc('parking_near',
        params: {'p_city': appCity, 'p_lat': to.latitude, 'p_lng': to.longitude}) as Map<String, dynamic>;
    final opts = <Map<String, dynamic>>[];
    final r = rated['routes'] as List;
    for (var i = 0; i < lines.length; i++) {
      final m = Map<String, dynamic>.from(r[i] as Map);
      final len = (m['length_m'] as num).toDouble();
      // Fake rolling hills so the altimetry chart has something to show.
      final profile = [
        for (var k = 0; k <= 40; k++)
          [len * k / 40, 600 + 25 * math.sin(k / 6 + i) + k * 0.4],
      ];
      double up = 0, down = 0;
      for (var k = 1; k < profile.length; k++) {
        final d = profile[k][1] - profile[k - 1][1];
        if (d > 0) { up += d; } else { down -= d; }
      }
      opts.add({...m, 'coordinates': lines[i], 'distance_m': len,
        'duration_s': len / 4.2, 'labels': <String>[],
        'ascent_m': up.round(), 'descent_m': down.round(),
        'elevation_profile': profile});
    }
    var fastest = 0, safest = 0;
    for (var i = 1; i < opts.length; i++) {
      if ((opts[i]['duration_s'] as double) < (opts[fastest]['duration_s'] as double)) fastest = i;
      if ((opts[i]['safety_score'] as num) > (opts[safest]['safety_score'] as num)) safest = i;
    }
    (opts[fastest]['labels'] as List<String>).add('fastest');
    (opts[safest]['labels'] as List<String>).add('safest');
    final ordered = [opts[safest], for (var i = 0; i < opts.length; i++) if (i != safest) opts[i]];
    return {
      'routes': ordered, 'recommended': 0,
      'parking': park['parking'],
      'thefts_12m_near_destination': park['thefts_12m_near_destination'],
      'safety_available': true, 'profile': 'cycling-regular',
    };
  }

  static get _routeFailed => L('Couldn\'t calculate the route. Try again.', 'No se pudo calcular la ruta. Inténtalo de nuevo.');

  /// Picks another route option of the current plan.
  void selectRouteOption(int index) {
    final plan = routePlan;
    if (plan == null || index < 0 || index >= plan.options.length) return;
    selectedRouteIndex = index;
    currentRoute = plan.options[index].toBikeRoute(plan.profile);
    notifyListeners();
  }

  /// Lower-case, accent-free text for comparisons.
  static String _fold(String s) {
    const from = 'áàâãäéèêëíìîïóòôõöúùûüç';
    const to = 'aaaaaeeeeiiiiooooouuuuc';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().trim().split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString();
  }

  /// Place search straight from the phone with Photon (OpenStreetMap):
  /// Supabase's servers are blocked by Photon, phones are not. Results are
  /// biased to [focus] and limited to places inside the official municipal
  /// limits of Greater São Paulo ([insideDC]); places elsewhere in
  /// Brazil are dropped.
  /// Returns [] for text shorter than 3 chars or on any error.
  Future<List<RouteDestination>> searchAddresses(String text, LatLng focus) async {
    final q = text.trim();
    if (q.length < 3) return const [];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https('photon.komoot.io', '/api/', {
        'q': q,
        'lat': focus.latitude.toString(),
        'lon': focus.longitude.toString(),
        // Ask for more: results outside the city are filtered out below.
        'limit': '20',
        'bbox': '$dcMinLng,$dcMinLat,$dcMaxLng,$dcMaxLat',
      });
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader,
          'BikeMapDC/1.0 (bike map app)');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        debugPrint('searchAddresses HTTP ${resp.statusCode}');
        return const [];
      }
      final data = jsonDecode(body);
      final features = data is Map ? data['features'] : null;
      if (features is! List) return const [];
      final out = <RouteDestination>[];
      for (final f in features.whereType<Map>()) {
        final coords = f['geometry'] is Map ? f['geometry']['coordinates'] : null;
        if (coords is! List || coords.length < 2 ||
            coords[0] is! num || coords[1] is! num) {
          continue;
        }
        final props = f['properties'] is Map ? f['properties'] as Map : const {};
        String? str(String k) {
          final v = props[k]?.toString().trim();
          return v == null || v.isEmpty ? null : v;
        }
        final name = str('name');
        final street = str('street');
        final number = str('housenumber');
        final title = name ??
            (street == null ? null : [street, ?number].join(', '));
        if (title == null) continue;
        final subtitle = [
          if (name != null) ?street,
          ?str('district'),
          ?str('city'),
        ].join(' · ');
        final latLng = LatLng(
            (coords[1] as num).toDouble(), (coords[0] as num).toDouble());
        // Only places inside Greater São Paulo, and not the city itself.
        if (!insideDC(latLng.latitude, latLng.longitude)) continue;
        if (_fold(title) == 'washington') continue;
        // Drop duplicates: same name at (roughly) the same spot.
        final dup = out.any((o) =>
            o.name.toLowerCase() == title.toLowerCase() &&
            (o.latLng.latitude - latLng.latitude).abs() < 0.002 &&
            (o.latLng.longitude - latLng.longitude).abs() < 0.002);
        if (dup) continue;
        out.add(RouteDestination(
          name: title,
          subtitle: subtitle.isEmpty ? null : subtitle,
          latLng: latLng,
        ));
      }
      return out.take(10).toList();
    } catch (e) {
      debugPrint('searchAddresses error: $e');
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  void clearBikeRoute() {
    currentRoute = null;
    routePlan = null;
    selectedRouteIndex = 0;
    routeError = null;
    notifyListeners();
  }
}
