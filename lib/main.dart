import 'localization.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backend.dart';
import 'models/poi.dart';
import 'services/app_state.dart';
import 'services/background_poll.dart';
import 'services/launch_sound.dart';
import 'services/local_notifications.dart';
import 'screens/intro_screen.dart';
import 'screens/terms_screen.dart';
import 'ride_recorder.dart';
import 'rides_state.dart';
import 'screens/main_scaffold.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Portuguese month/day names for ride dates and stats.
  await initializeDateFormatting('en_US');
  await initializeDateFormatting('es_US');
  await AppLanguage.instance.load();
  // Shared database (SP, SJC, DC): the x-app-city header picks SP's map
  // points, lanes and notifications. The server defaults to 'sp' too.
  await Supabase.initialize(
    url: supabaseUrl,
    anonKey: supabaseAnonKey,
    headers: supabaseHeaders,
  );
  // Create AppState eagerly so the notification-tap handler can route the
  // user: a point on the map, the group rides or the team messages. Set
  // before init() so a cold launch from a notification is handled too.
  final appState = AppState()..restoreSession();
  LocalNotifications.instance.onTap = (payload) {
    // payload format: poi=<id>&lat=<n>&lng=<n>&t=<title>&b=<body>
    final params = Uri.splitQueryString(payload);
    if (params['open'] == 'group_rides') {
      appState.openGroupRides();
      return;
    }
    if (params['open'] == 'admin_messages') {
      appState.openTeamMessages();
      return;
    }
    if (params['open'] == 'friends') {
      appState.openFriends();
      return;
    }
    if (params['open'] == 'notifications') {
      appState.openNotifications();
      return;
    }
    final poiId = params['poi'];
    if (poiId == null) return;
    final existing = appState.pois.where((p) => p.id == poiId).firstOrNull;
    appState.requestFocusPOI(existing ??
        POI(
          id: poiId,
          typeRaw: 'furto',
          lat: double.tryParse(params['lat'] ?? '') ?? 0,
          lng: double.tryParse(params['lng'] ?? '') ?? 0,
          title: params['t'] ?? '',
          description: params['b'] ?? '',
          authorUsername: '',
        ));
    appState.requestTab(0); // the map
  };
  // Prime the local-notifications plugin (creates the channels + asks for
  // POST_NOTIFICATIONS on Android 13+).
  unawaited(LocalNotifications.instance.init());
  // Wake the WorkManager isolate every 15 min to poll for notifications
  // even when the app is fully closed (no Firebase / FCM).
  unawaited(BackgroundPoll.init().then((_) => BackgroundPoll.schedule()));
  // Bird-chirp once on cold launch — parity with iOS.
  Future.delayed(const Duration(milliseconds: 250), LaunchSound.playOnce);
  runApp(ListenableBuilder(
    listenable: AppLanguage.instance,
    // A new language redraws every screen.
    builder: (_, _) => BikeMapDCApp(
        key: ValueKey(AppLanguage.instance.isSpanish), appState: appState),
  ));
}


class BikeMapDCApp extends StatelessWidget {
  final AppState appState;
  const BikeMapDCApp({super.key, required this.appState});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: appState),
        // Rides + stats (shared code with SJC); needs AppState.
        ChangeNotifierProvider(
            lazy: false, create: (ctx) => RidesState(ctx.read<AppState>())),
        // GPS ride recorder (Pedaladas tab).
        ChangeNotifierProvider(create: (_) => RideRecorder()),
      ],
      child: MaterialApp(
        title: 'BikeMap DC',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.red.shade700),
          useMaterial3: true,
        ),
        // Held sideways, Android puts its navigation buttons (or the camera
        // cutout) at the side: keep every screen and sheet clear of them.
        builder: (context, child) => ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(top: false, bottom: false, child: child!),
        ),
        home: const _Root(),
      ),
    );
  }
}

/// Everyone starts on the map (guests too, like BikeMap SJC): the map
/// screen opens the sign-in sheet for guests. A signed-in user must accept
/// the current terms first (after the one-time Google/Apple setup).
class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  bool _showSplash = true;

  /// First-run introduction; null until the saved flag is read.
  bool? _introSeen;

  @override
  void initState() {
    super.initState();
    IntroScreen.wasSeen().then((seen) {
      if (mounted) setState(() => _introSeen = seen);
    });
    Future.delayed(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _showSplash = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_showSplash || _introSeen == null) return const _SplashView();
    if (_introSeen == false) {
      return IntroScreen(onDone: () {
        IntroScreen.markSeen();
        setState(() => _introSeen = true);
      });
    }
    final gate = context.select<AppState, bool>((s) =>
        s.isAuthenticated &&
        s.needsTerms &&
        s.currentProfile?.needsSetup != true);
    return gate ? const TermsGateScreen() : const MainScaffold();
  }
}

/// Pulsing logo while the app starts.
class _SplashView extends StatefulWidget {
  const _SplashView();

  @override
  State<_SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<_SplashView> {
  bool _bright = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _bright = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Center(
        child: AnimatedOpacity(
          opacity: _bright ? 1.0 : 0.35,
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeInOut,
          onEnd: () => setState(() => _bright = !_bright),
          child: Image.asset('assets/branding/logo.png',
              width: 240, height: 240, fit: BoxFit.contain),
        ),
      ),
    );
  }
}
