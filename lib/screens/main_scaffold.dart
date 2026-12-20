import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../ride_alerts.dart';
import '../ride_recorder.dart';
import '../rides_state.dart';
import '../services/local_notifications.dart';
import 'map_screen.dart';
import 'friends_screen.dart';
import 'profile_screen.dart';
import 'ride_recording_screen.dart';
import 'rides_screen.dart';
import 'team_messages_screen.dart';

/// Root scaffold with a bottom [NavigationBar], like BikeMap SJC:
///
///   0. Mapa       (MapScreen)
///   1. Pedaladas  (rides: record, history, stats)
///   2. Amigos     (friends, feed, ranking, group rides)
///   3. Perfil     (ProfileScreen)
/// Uses [IndexedStack] so
/// switching tabs keeps each screen's state (map camera, scroll).
class MainScaffold extends StatefulWidget {
  const MainScaffold({super.key});

  static const mapTab = 0;
  static const ridesTab = 1;
  static const friendsTab = 2;
  static const profileTab = 3;

  @override
  State<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends State<MainScaffold>
    with WidgetsBindingObserver {
  int _index = 0;
  int _handledTabRequest = 0;
  int _handledTeamMessagesRequest = 0;

  // ---- "Você ainda está pedalando?" (ride recorder) ----
  late final RideRecorder _recorder;
  bool _stillRidingNotified = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recorder = context.read<RideRecorder>();
    _recorder.onStillRidingCheck = _onStillRidingCheck;
    _recorder.addListener(_onRecorderChange);
    // Via proibida / road-issue alerts follow the recorder app-wide.
    RideAlerts.instance.attach(_recorder, context.read<AppState>());
    LocalNotifications.instance.stillRidingTaps
        .addListener(_openStillRiding);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recorder.onStillRidingCheck = null;
    _recorder.removeListener(_onRecorderChange);
    LocalNotifications.instance.stillRidingTaps
        .removeListener(_openStillRiding);
    super.dispose();
  }

  bool get _appVisible =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// App visible: in-app dialog (on the recording screen). Background:
  /// local notification; tapping it (or coming back) shows the dialog.
  void _onStillRidingCheck() {
    if (_appVisible) {
      _openStillRiding();
    } else {
      _stillRidingNotified = true;
      LocalNotifications.instance.showStillRiding();
    }
  }

  void _onRecorderChange() {
    if (_stillRidingNotified && !_recorder.stillRidingAsk) {
      _stillRidingNotified = false;
      LocalNotifications.instance.cancelStillRiding();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _recorder.stillRidingAsk) {
      _openStillRiding();
    }
  }

  void _openStillRiding() {
    if (!mounted || !_recorder.stillRidingAsk) return;
    if (_stillRidingNotified) {
      _stillRidingNotified = false;
      LocalNotifications.instance.cancelStillRiding();
    }
    // An open recording screen shows the dialog itself.
    if (RideRecordingScreen.openCount > 0) return;
    openRideRecording(context);
  }

  bool _showingSuspended = false;

  /// Banned account: AppState signed it out and left a message to show.
  void _maybeShowSuspended(String? msg) {
    if (msg == null || _showingSuspended) return;
    _showingSuspended = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(L('Account suspended', 'Cuenta suspendida')),
          content: Text(msg),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      if (!mounted) return;
      context.read<AppState>().suspendedMessage = null;
      _showingSuspended = false;
    });
  }

  /// Tab icon with a number (nothing when zero).
  Widget _badged(IconData icon, int n) => Badge(
        isLabelVisible: n > 0,
        label: Text(n > 9 ? '9+' : '$n'),
        child: Icon(icon),
      );

  @override
  Widget build(BuildContext context) {
    _maybeShowSuspended(
        context.select<AppState, String?>((s) => s.suspendedMessage));
    // Another screen asked to switch tabs (e.g. "show on the map").
    final tabRequest = context.select<AppState, int>((s) => s.tabRequestId);
    if (tabRequest != _handledTabRequest) {
      _handledTabRequest = tabRequest;
      final tab = context.read<AppState>().requestedTab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _index != tab) setState(() => _index = tab);
      });
    }
    // A team-message notification was tapped: open the conversation.
    final teamRequest =
        context.select<AppState, int>((s) => s.teamMessagesRequestId);
    if (teamRequest != _handledTeamMessagesRequest) {
      _handledTeamMessagesRequest = teamRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const TeamMessagesScreen()));
      });
    }
    final unread =
        context.select<AppState, int>((s) => s.unreadNotifications);
    final pending = context.select<RidesState, int>(
        (r) => r.friends.where((f) => f.relation == 'received').length);
    final screens = <Widget>[
      MapScreen(active: _index == MainScaffold.mapTab),
      const RidesScreen(),
      const FriendsScreen(),
      const ProfileScreen(asTab: true),
    ];

    // Android back button: from another tab, go back to the map first.
    return PopScope(
      canPop: _index == MainScaffold.mapTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != MainScaffold.mapTab) {
          setState(() => _index = MainScaffold.mapTab);
        }
      },
      child: Scaffold(
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: L('Map', 'Mapa'),
          ),
          NavigationDestination(
            icon: Icon(Icons.directions_bike_outlined),
            selectedIcon: Icon(Icons.directions_bike),
            label: L('Rides', 'Paseos'),
          ),
          NavigationDestination(
            icon: _badged(Icons.people_outline, pending),
            selectedIcon: _badged(Icons.people, pending),
            label: L('Friends', 'Amigos'),
          ),
          NavigationDestination(
            icon: _badged(Icons.person_outline, unread),
            selectedIcon: _badged(Icons.person, unread),
            label: L('Profile', 'Perfil'),
          ),
        ],
      ),
      ),
    );
  }
}
