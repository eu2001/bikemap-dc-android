import '../localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/activity.dart';
import '../models/bike.dart';
import '../models/poi.dart';
import '../moderation.dart';
import '../services/app_state.dart';
import 'about_sheet.dart';
import 'intro_screen.dart';
import '../map_style.dart' show DarkMapToggle;
import '../my_stats.dart' show AchievementsSection;
import '../voice_alerts.dart' show VoiceAlertsToggle;
import 'terms_screen.dart';
import 'add_bike_screen.dart';
import 'admin/admin_panel_screen.dart';
import 'team_messages_screen.dart';
import '../bike_poster.dart';
import '../widgets/critical_points.dart';
import '../widgets/edit_profile_sheet.dart';
import '../rides_state.dart';
import 'admin_screen.dart';
import '../user_summary.dart' show UserSummaryView;
import '../widgets/ride_widgets.dart' show SectionTitle;
import 'main_scaffold.dart';
import 'ride_detail_screen.dart';

/// "Meu Perfil" modal sheet — mirrors the iOS layout:
/// header (Meu Perfil + Fechar), profile card (avatar + name + edit pencil),
/// Administração (Painel do Administrador, admins only), Minhas bikes,
/// Contribuições (Total de pontos), and Sair da conta.
class ProfileScreen extends StatefulWidget {
  /// Shown as the "Perfil" tab: no "Fechar" button, and actions that used
  /// to close the sheet switch to the map tab instead.
  final bool asTab;
  const ProfileScreen({super.key, this.asTab = false});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  // Long lists show [_shortList] rows and a "Ver mais" button (like SJC).
  static const _shortList = 3;
  bool _allBikes = false;
  bool _allFavorites = false;
  bool _allContribs = false;
  bool _allNotifs = false;
  static const _shortNotifs = 10;

  /// Perfil | Notificações.
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() {
      if (_tabs.index == 1 && !_tabs.indexIsChanging) _seen();
    });
  int _handledNotificationsRequest = 0;

  /// The list is on screen: clears the number on the photo.
  void _seen() => context.read<AppState>().markNotificationsRead();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final s = context.read<AppState>();
      await s.fetchUserPOIs();
      await s.fetchNotifications();
      await s.fetchBikes();
      await s.fetchRecentActivity();
      await s.refreshPendingCount();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final profile = state.currentProfile;
    // The photo on the map (or a notification) asked for the list.
    if (state.notificationsRequestId != _handledNotificationsRequest) {
      _handledNotificationsRequest = state.notificationsRequestId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _tabs.index = 1;
        _seen();
        state.fetchNotifications();
      });
    }

    return Material(
      color: const Color(0xFFEFEFF4),
      child: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(L('My profile', 'Mi perfil'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  if (!widget.asTab) Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 4, offset: const Offset(0, 1)),
                        ],
                      ),
                      child: TextButton(
                        onPressed: _close,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                        ),
                        child: Text(L('Close', 'Cerrar'),
                            style: TextStyle(fontSize: 16)),
                      ),
                    ),
                  ),
                  if (state.isAuthenticated) Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: L('Settings', 'Configuración'),
                      icon: Badge(
                        isLabelVisible: state.adminUnread > 0 ||
                            (state.isAdmin && state.pendingCount > 0),
                        smallSize: 9,
                        child: const Icon(Icons.settings, size: 26),
                      ),
                      onPressed: () => _openPage(L('Settings', 'Configuración'), _settings),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5E5EA),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: TabBar(
                        controller: _tabs,
                        indicator: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 2),
                          ],
                        ),
                        indicatorSize: TabBarIndicatorSize.tab,
                        indicatorPadding: const EdgeInsets.all(3),
                        dividerColor: Colors.transparent,
                        labelColor: Colors.black,
                        unselectedLabelColor: Colors.black54,
                        labelStyle: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                        tabs: [
                          Tab(text: L('Profile', 'Perfil')),
                          Tab(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(L('Notifications', 'Notificaciones')),
                                if (state.unreadNotifications > 0) ...[
                                  const SizedBox(width: 6),
                                  Badge(
                                      label: Text(
                                          state.unreadNotifications > 9
                                              ? '9+'
                                              : '${state.unreadNotifications}')),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabs,
                        children: [
                          _perfilTab(context, state, profile),
                          _notificationsTab(context, state),
                        ],
                      ),
                    ),
                  ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One of my points: tap shows it on the map.
  Widget _contributionRow(POI poi, AppState state) {
    final t = poi.type;
    final date = poi.createdAt;
    final subtitle = [
      t?.label ?? poi.typeRaw,
      if (date != null) L('${date.month}/${date.day}/${date.year}', '${date.day}/${date.month}/${date.year}'),
      if (poi.status == 'pending') L('awaiting approval', 'pendiente de aprobación'),
    ].join(' · ');
    return ListTile(
      leading: Container(
        width: 40, height: 40,
        decoration: BoxDecoration(
          color: (t?.color ?? Colors.grey).withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(t?.emoji ?? '📍', style: const TextStyle(fontSize: 20)),
      ),
      title: Text(poi.title.isEmpty ? (t?.label ?? L('Place', 'Lugar')) : poi.title,
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 13)),
      onTap: poi.status == 'pending'
          ? null
          : () {
              state.requestFocusPOI(poi);
              state.requestTab(MainScaffold.mapTab);
              _toMap();
            },
    );
  }

  String _notifEmoji(String type) => switch (type) {
        'furto_alert' => '🚨',
        'poi_approved' => '✅',
        'poi_rejected' => '🗑️',
        'friend_request' => '👋',
        'friend_accepted' => '🤝',
        'group_ride_join' || 'group_ride_accepted' => '🚴',
        'ride_like' || 'group_ride_like' => '❤️',
        'group_ride_comment' => '💬',
        'admin_message' => '📩',
        _ => '🔔',
      };

  String _relative(DateTime d) {
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return L('now', 'ahora');
    if (diff.inMinutes < 60) return L('${diff.inMinutes} min ago', 'hace ${diff.inMinutes} min');
    if (diff.inHours < 24) return L('${diff.inHours}h ago', 'hace ${diff.inHours} h');
    if (diff.inDays < 7) return L('${diff.inDays}d ago', 'hace ${diff.inDays} d');
    return L('${d.month}/${d.day}/${d.year}', '${d.day}/${d.month}/${d.year}');
  }

  /// The signed-in user's own notifications. Tap: marks it read and opens
  /// the point on the map, the group rides or the team messages.
  Widget _notificationsCard(AppState state) {
    final notifs = state.notifications;
    if (notifs.isEmpty) {
      return _card(child: Padding(
        padding: EdgeInsets.all(14),
        child: Text(L('No notifications yet.', 'Aún no hay notificaciones.'),
            style: TextStyle(fontSize: 14, color: Colors.black54)),
      ));
    }
    final visible = _allNotifs ? notifs : notifs.take(_shortNotifs).toList();
    return _card(child: Column(children: [
      for (final (i, n) in visible.indexed) ...[
        if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
        InkWell(
          onTap: () async {
            await state.openNotification(n);
            if (!mounted) return;
            if (n.type.startsWith('group_ride')) {
              if (!widget.asTab) Navigator.pop(context);
              state.openGroupRides();
            } else if (n.type == 'admin_message') {
              state.openTeamMessages();
            } else if (n.type.startsWith('friend_')) {
              state.openFriends();
            } else if (n.type == 'ride_like') {
              final ride = context
                  .read<RidesState>()
                  .myRides
                  .where((r) => r.id == n.refId)
                  .firstOrNull;
              if (ride == null) {
                state.requestTab(1); // Pedaladas
              } else {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => RideDetailScreen(ride: ride)));
              }
            } else if (n.poiId != null) {
              final p = state.selectedPOI;
              if (p != null) state.requestFocusPOI(p);
              state.requestTab(MainScaffold.mapTab);
              _close();
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_notifEmoji(n.type), style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The icon on the left already shows the emoji.
                      Text(n.title.replaceFirst(
                              RegExp(r'^[^\p{L}\p{N}"]+', unicode: true), ''),
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: n.type == 'furto_alert'
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: n.type == 'furto_alert'
                                ? Colors.red
                                : Colors.black87,
                          )),
                      if (n.body.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(n.body,
                            maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54)),
                      ],
                      const SizedBox(height: 2),
                      Text(_relative(n.createdAt),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black45)),
                    ],
                  ),
                ),
                if (n.readAt == null ||
                    state.justReadNotifications.contains(n.id)) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 8, height: 8,
                    decoration: const BoxDecoration(
                        color: Colors.blue, shape: BoxShape.circle),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
      _SeeMoreButton(
        total: notifs.length,
        limit: _shortNotifs,
        expanded: _allNotifs,
        onTap: () => setState(() => _allNotifs = !_allNotifs),
      ),
    ]));
  }

  /// "Sobre o BikeMap DC" — the map's logo used to open this.
  Widget _aboutRow() {
    return _card(child: ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.asset('assets/branding/logo.png',
            width: 30, height: 30, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.info_outline, color: Colors.black87)),
      ),
      title: Text(L('About BikeMap DC', 'Acerca de BikeMap DC'),
          style: TextStyle(fontSize: 17)),
      trailing: const Icon(Icons.chevron_right, color: Colors.black26),
      onTap: () => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: const Color(0xFFEFEFF4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        ),
        builder: (ctx) => SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.85,
          child: const AboutSheet(),
        ),
      ),
    ));
  }

  /// Guest (not signed in): sign-in prompt plus "Sobre", like SJC.
  Widget _guestTab(BuildContext context, AppState state) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L('You\'re not signed in', 'No has iniciado sesión'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                L('Sign in to add places, record rides and follow your friends.', 'Inicia sesión para agregar lugares, grabar paseos y seguir a tus amigos.'),
                style: TextStyle(fontSize: 14, color: Colors.black54),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => state.requestWelcome(),
                  child: Text(L('Sign in or create account', 'Iniciar sesión o crear cuenta')),
                ),
              ),
            ],
          ),
        )),
        const SizedBox(height: 24),
        _aboutRow(),
        const SizedBox(height: 24),
        _card(child: Column(
          children: [
            _linkTile(Icons.description_outlined, L('Terms of use and rules', 'Términos de uso y reglas'),
                () => openTermsReadOnly(context)),
            const Divider(height: 1, indent: 50),
            _linkTile(Icons.privacy_tip_outlined, L('Privacy policy', 'Política de privacidad'),
                () => openPrivacyPolicy(context)),
          ],
        )),
      ],
    );
  }

  Widget _perfilTab(BuildContext context, AppState state, dynamic profile) {
    if (!state.isAuthenticated) return _guestTab(context, state);
    if (profile == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final String note = profile.ridesPrivate == true
        ? L('You chose not to show your rides: only you see the miles and rides below. To change this, tap the gear.', 'Elegiste no mostrar tus paseos: solo tú ves las millas y los paseos de abajo. Para cambiarlo, toca el engranaje.')
        : profile.hideFromSearch == true
            ? L('Only your friends see this summary. To change this, tap the gear.', 'Solo tus amigos ven este resumen. Para cambiarlo, toca el engranaje.')
            : L('This is how other riders see your profile.', 'Así ven tu perfil los otros ciclistas.');
    final rides = context.watch<RidesState>().myRides.length;
    return UserSummaryView(
      userId: state.currentUserId!,
      username: profile.username,
      avatar: profile.avatar,
      avatarUrl: profile.avatarUrl,
      note: note,
      reloadKey: '$rides|${state.userPOIs.length}|${profile.username}|${profile.avatar}|${profile.avatarUrl}',
      headerAction: IconButton.filled(
        tooltip: L('Edit profile', 'Editar perfil'),
        style: IconButton.styleFrom(backgroundColor: const Color(0xFF0A66C2)),
        icon: const Icon(Icons.edit, color: Colors.white, size: 20),
        onPressed: _editProfile,
      ),
      footer: [
        SectionTitle(L('Only you see this', 'Solo tú lo ves')),
        _card(child: Column(children: [
          _countTile('🚲', L('My bikes', 'Mis bicis'), state.bikes.length,
              () => _openPage(L('My bikes', 'Mis bicis'), _bikesSection)),
          const Divider(height: 1, indent: 56),
          _countTile('♥️', L('My favorites', 'Mis favoritos'), _favorites(state).length,
              () => _openPage(L('My favorites', 'Mis favoritos'), _favoritesSection)),
          const Divider(height: 1, indent: 56),
          _countTile('📍', L('My contributions', 'Mis contribuciones'), state.userPOIs.length,
              () => _openPage(L('My contributions', 'Mis contribuciones'), _contributionsSection)),
          const Divider(height: 1, indent: 56),
          _countTile('🏅', L('Monthly challenge and badges', 'Reto del mes e insignias'), null,
              () => _openPage(L('Badges', 'Insignias'), (_, __) => const [AchievementsSection()])),
        ])),
      ],
    );
  }

  void _editProfile() => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const EditProfileSheet(),
      );

  Widget _countTile(String emoji, String title, int? count, VoidCallback onTap) =>
      ListTile(
        leading: Text(emoji, style: const TextStyle(fontSize: 22)),
        title: Text(title, style: const TextStyle(fontSize: 17)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (count != null)
            Text('$count',
                style: const TextStyle(fontSize: 16, color: Colors.black54)),
          const Icon(Icons.chevron_right, color: Colors.black26),
        ]),
        onTap: onTap,
      );

  VoidCallback? _refreshPage;

  /// setState for this screen and for the page opened on top of it.
  void _toggle(VoidCallback change) {
    setState(change);
    _refreshPage?.call();
  }

  /// A page on top of the profile ("Configurações", "Minhas bikes"…).
  Future<void> _openPage(String title,
      List<Widget> Function(BuildContext, AppState) content) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) {
      return Scaffold(
        backgroundColor: const Color(0xFFEFEFF4),
        appBar: AppBar(
          title: Text(title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          centerTitle: true,
          backgroundColor: const Color(0xFFEFEFF4),
          surfaceTintColor: Colors.transparent,
        ),
        body: StatefulBuilder(builder: (ctx, refresh) {
          _refreshPage = () {
            if (ctx.mounted) refresh(() {});
          };
          return SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: content(ctx, ctx.watch<AppState>()),
            ),
          );
        }),
      );
    }));
    _refreshPage = null;
  }

  /// Leaves the page opened by [_openPage] and shows the map.
  void _toMap() {
    if (_refreshPage != null) Navigator.pop(context);
    _close();
  }

  List<Widget> _bikesSection(BuildContext context, AppState state) => [
                  if (state.bikes.isEmpty)
                    _card(child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        L('Save your bike\'s details. If it\'s lost or stolen, you\'ll have everything you need to help recover it and alert the community.', 'Guarda los datos de tu bici. Si se pierde o te la roban, tendrás toda la información para recuperarla y avisar a la comunidad.'),
                        style: TextStyle(fontSize: 14, color: Colors.black87),
                      ),
                    ))
                  else
                    _card(child: Column(
                      children: [
                        for (final (i, b) in (_allBikes
                                ? state.bikes
                                : state.bikes.take(_shortList))
                            .indexed) ...[
                          if (i > 0)
                            const Padding(
                              padding: EdgeInsets.only(left: 76),
                              child: Divider(height: 1),
                            ),
                          _bikeRow(b, state),
                        ],
                        _SeeMoreButton(
                          total: state.bikes.length,
                          limit: _shortList,
                          expanded: _allBikes,
                          onTap: () => _toggle(() => _allBikes = !_allBikes),
                        ),
                      ],
                    )),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF3B82F6),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Text('🚲',
                          style: TextStyle(fontSize: 18)),
                      label: Text(L('Register your bike', 'Registra tu bici'),
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600)),
                      onPressed: () => showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        backgroundColor: const Color(0xFFEFEFF4),
                        shape: const RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.vertical(top: Radius.circular(14)),
                        ),
                        builder: (ctx) => SizedBox(
                          height: MediaQuery.of(ctx).size.height * 0.92,
                          child: AnimatedPadding(
                            duration: const Duration(milliseconds: 150),
                            curve: Curves.easeOut,
                            padding: EdgeInsets.only(
                                bottom:
                                    MediaQuery.of(ctx).viewInsets.bottom),
                            child: const AddBikeScreen(),
                          ),
                        ),
                      ),
                    ),
                  ),

      ];

  List<Widget> _contributionsSection(BuildContext context, AppState state) {
    final profile = state.currentProfile;
    return [
                  _card(child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(L('Total places', 'Total de lugares'),
                              style: TextStyle(fontSize: 17)),
                        ),
                        Text(
                          '${profile?.contributionCount ?? 0}',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  )),
                  if (state.userPOIs.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _card(child: Column(children: [
                      for (final (i, c) in (_allContribs
                              ? state.userPOIs
                              : state.userPOIs.take(_shortList))
                          .indexed) ...[
                        if (i > 0) const Divider(height: 1, indent: 68),
                        _contributionRow(c, state),
                      ],
                      _SeeMoreButton(
                        total: state.userPOIs.length,
                        limit: _shortList,
                        expanded: _allContribs,
                        onTap: () =>
                            _toggle(() => _allContribs = !_allContribs),
                      ),
                    ])),
                  ],

    ];
  }

  List<Widget> _favoritesSection(BuildContext context, AppState state) => [
                  if (_favorites(state).isEmpty)
                    _card(child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        L('Tap the ♥︎ on a bike rack, shop, shower or other place to save it here.', 'Toca el ♥︎ de un biciestacionamiento, tienda, regadera u otro lugar para guardarlo aquí.'),
                        style: TextStyle(fontSize: 14, color: Colors.black54),
                      ),
                    ))
                  else
                    _card(child: Column(children: [
                      for (final f in (_allFavorites
                          ? _favorites(state)
                          : _favorites(state).take(_shortList)))
                        ListTile(
                          leading: Text(f.type?.emoji ?? '📍',
                              style: const TextStyle(fontSize: 24)),
                          title: Text(f.title,
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(f.type?.label ?? ''),
                          trailing: IconButton(
                            tooltip: L('Remove from favorites', 'Quitar de favoritos'),
                            icon: const Icon(Icons.favorite, color: Colors.pink),
                            onPressed: () => state.toggleFavorite(f),
                          ),
                          onTap: () {
                            state.requestFocusPOI(f);
                            state.requestTab(MainScaffold.mapTab);
                            _toMap();
                          },
                        ),
                      _SeeMoreButton(
                        total: _favorites(state).length,
                        limit: _shortList,
                        expanded: _allFavorites,
                        onTap: () =>
                            _toggle(() => _allFavorites = !_allFavorites),
                      ),
                    ])),
      ];

  /// The gear: everything that is a setting.
  List<Widget> _settings(BuildContext context, AppState state) => [
                  if (state.isAdmin) ...[
                    _sectionLabel(L('Administration', 'Administración')),
                    _card(
                      child: ListTile(
                        leading: const Icon(Icons.verified_outlined),
                        title: Text(L('Approve places and thefts', 'Aprobar lugares y robos')),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (state.pendingCount > 0)
                            Badge(label: Text('${state.pendingCount}')),
                          const Icon(Icons.chevron_right, color: Colors.black26),
                        ]),
                        onTap: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const AdminScreen()));
                          state.refreshPendingCount();
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    _card(child: _linkTile(Icons.person_off_outlined,
                        L('Reported and banned users', 'Usuarios denunciados y baneados'),
                        () => Navigator.push(context, MaterialPageRoute(
                            builder: (_) => const AdminUsersScreen())))),
                    const SizedBox(height: 10),
                    _card(child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      // Full admin panel (Resumo, Usuários, Atividade, Pontos,
                      // Denúncias, Mensagens) — same as BikeMap SJC.
                      onTap: () => Navigator.push(context, MaterialPageRoute(
                          builder: (_) => const AdminPanelScreen())),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        child: Row(
                          children: [
                            const Icon(Icons.shield, color: Color(0xFF9333EA)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(L('Admin panel', 'Panel de administrador'),
                                  style: TextStyle(
                                      fontSize: 17,
                                      color: Color(0xFF9333EA),
                                      fontWeight: FontWeight.w600)),
                            ),
                            if (state.pendingCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.red,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                constraints:
                                    const BoxConstraints(minWidth: 24),
                                alignment: Alignment.center,
                                child: Text(
                                  '${state.pendingCount}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                          ],
                        ),
                      ),
                    )),
                  ],
                  if (state.isAdmin) const SizedBox(height: 24),
                  _sectionLabel(L('Account', 'Cuenta')),
                  _card(child: Column(children: [
                      _linkTile(Icons.person_outline, L('Edit profile', 'Editar perfil'), _editProfile),
                      const Divider(height: 1, indent: 50),
                      _linkTile(Icons.lock_outline, L('Change password', 'Cambiar contraseña'),
                          () => showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (_) => const _ChangePasswordSheet(),
                              )),
                  ])),
                  const SizedBox(height: 24),
                  _sectionLabel(L('Map', 'Mapa')),
                  _card(child: const DarkMapToggle()),
                  const SizedBox(height: 24),
                  _sectionLabel(L('Language', 'Idioma')),
                  _card(
                    child: RadioGroup<String>(
                      groupValue: AppLanguage.instance.choice,
                      onChanged: (v) => AppLanguage.instance.set(v ?? 'system'),
                      child: Column(children: [
                        for (final (id, name) in [
                          ('system', L('Same as the phone', 'Igual que el teléfono')),
                          ('en', 'English'),
                          ('es', 'Español'),
                        ])
                          RadioListTile<String>(value: id, title: Text(name)),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _card(child: const CriticalPointsToggle()),
                  const SizedBox(height: 8),
                  _card(child: const VoiceAlertsToggle()),
                  const SizedBox(height: 24),
                  _sectionLabel(L('Privacy and security', 'Privacidad y seguridad')),
                  _card(child: Column(
                    children: [
                      const PrivacyToggles(),
                      const Divider(height: 1),
                      _linkTile(Icons.block, L('Blocked users', 'Usuarios bloqueados'),
                          () => Navigator.push(context, MaterialPageRoute(
                              builder: (_) => const BlockedUsersScreen()))),
                      const Divider(height: 1, indent: 50),
                      _linkTile(Icons.description_outlined,
                          L('Terms of use and rules', 'Términos de uso y reglas'),
                          () => openTermsReadOnly(context)),
                      const Divider(height: 1, indent: 50),
                      _linkTile(Icons.privacy_tip_outlined,
                          L('Privacy policy', 'Política de privacidad'),
                          () => openPrivacyPolicy(context)),
                    ],
                  )),
                  const SizedBox(height: 24),
                  _sectionLabel(L('Help and contact', 'Ayuda y contacto')),
                  _card(child: const TeamMessagesRow()),
                  const SizedBox(height: 8),
                  _card(
                      child: _linkTile(
                          Icons.school_outlined,
                          L('Replay the app intro', 'Ver de nuevo la introducción'),
                          () => IntroScreen.open(context))),
                  const SizedBox(height: 8),
                  _aboutRow(),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(L('To reach the team, tap About BikeMap.', 'Para hablar con el equipo, toca Acerca de BikeMap.'),
                        style: TextStyle(fontSize: 13, color: Colors.black54)),
                  ),
                  const SizedBox(height: 24),
                  _card(child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      await state.logout();
                      if (!mounted) return;
                      _toMap();
                    },
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                      child: Row(
                        children: [
                          Icon(Icons.logout, color: Colors.red),
                          SizedBox(width: 12),
                          Text(L('Sign out', 'Cerrar sesión'),
                              style: TextStyle(
                                  fontSize: 17,
                                  color: Colors.red,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  )),
                  const SizedBox(height: 24),
                  _card(child:
                      _linkTile(Icons.delete_outline, L('Delete account', 'Eliminar cuenta'),
                          () => _confirmDeleteAccount(state),
                          color: Colors.red)),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(
                        L('Your bikes and personal data are deleted forever. Your contributions to the map stay anonymous.', 'Tus bicis y datos personales se eliminan para siempre. Tus aportes al mapa quedan de forma anónima.'),
                        style: TextStyle(fontSize: 13, color: Colors.black54)),
                  ),
      ];

  /// The person's own notifications, then what is new on the map.
  Widget _notificationsTab(BuildContext context, AppState state) {
    final activity = state.recentActivity;
    return RefreshIndicator(
      onRefresh: () async {
        await state.fetchNotifications();
        await state.markNotificationsRead();
        await state.fetchRecentActivity();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _sectionLabel(L('For you', 'Para ti')),
          _notificationsCard(state),
          if (activity.isNotEmpty) ...[
            const SizedBox(height: 24),
            _sectionLabel(L('What\'s new on the map', 'Novedades en el mapa')),
            for (final a in activity) ...[
              _activityTile(context, state, a),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }

  Widget _activityTile(BuildContext context, AppState state, ActivityEntry a) {
    final isFurto = a.kind == ActivityKind.furtoAlert;
    final emoji = switch (a.kind) {
      ActivityKind.furtoAlert => '🚨',
      ActivityKind.approved => '✅',
      ActivityKind.rejected => '🗑️',
    };
    final label = switch (a.kind) {
      ActivityKind.furtoAlert => L('Missing bike', 'Bici desaparecida'),
      ActivityKind.approved => L('Place approved · ${a.type?.label ?? a.typeRaw}', 'Lugar aprobado · ${a.type?.label ?? a.typeRaw}'),
      ActivityKind.rejected => L('Place removed · ${a.type?.label ?? a.typeRaw}', 'Lugar eliminado · ${a.type?.label ?? a.typeRaw}'),
    };
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: a.poi == null
            ? null
            : () {
                state.setSelectedPOI(a.poi);
                state.requestMapCenter(a.poi!.lat, a.poi!.lng);
                _close();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title.isNotEmpty ? a.title : label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: isFurto ? FontWeight.w800 : FontWeight.w600,
                        color: isFurto ? Colors.red : Colors.black,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(label,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (a.authorUsername != null &&
                            a.authorUsername!.isNotEmpty)
                          '@${a.authorUsername}',
                        _relative(a.when),
                      ].join(' · '),
                      style: const TextStyle(
                          fontSize: 12, color: Colors.black45),
                    ),
                  ],
                ),
              ),
              if (a.poi != null)
                const Icon(Icons.chevron_right, color: Colors.black26),
            ],
          ),
        ),
      ),
    );
  }

  // The legacy per-user notification tile is no longer rendered (we moved
  // to a community activity feed). Keep the function out of the unused-import
  // warning path by leaving the original notifs variable alone here.
  // ignore: unused_element
  Widget _unusedKeepNotifs(BuildContext context, AppState state) {
    final notifs = state.notifications;
    if (notifs.isEmpty) {
      return const SizedBox.shrink();
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      itemCount: notifs.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) => _notifTile(context, state, notifs[i]),
    );
  }

  Widget _notifTile(BuildContext context, AppState state, NotificationEntry n) {
    final isFurto = n.type == 'furto_alert';
    final emoji = switch (n.type) {
      'furto_alert' => '🚨',
      'poi_approved' => '✅',
      'poi_rejected' => '🗑️',
      _ => '🔔',
    };
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          // Message from the BikeMap team → open the conversation.
          if (n.type == 'admin_message') {
            unawaited(state.openNotification(n));
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const TeamMessagesScreen()));
            return;
          }
          await state.openNotification(n);
          if (!context.mounted) return;
          if (state.selectedPOI != null) _close();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: isFurto ? FontWeight.w800 : FontWeight.w600,
                        color: isFurto ? Colors.red : Colors.black,
                      ),
                    ),
                    if (n.body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(n.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, color: Colors.black54)),
                    ],
                    const SizedBox(height: 4),
                    Text(_relative(n.createdAt),
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black45)),
                  ],
                ),
              ),
              if (n.readAt == null) ...[
                const SizedBox(width: 8),
                Container(
                  width: 8, height: 8,
                  decoration: const BoxDecoration(
                    color: Colors.blue, shape: BoxShape.circle),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }



  void _showSoon(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: Colors.black87,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      content: Text(msg),
    ));
  }

  /// Closes the profile sheet, or (as a tab) goes back to the map.
  void _close() {
    if (widget.asTab) {
      context.read<AppState>().requestTab(0);
    } else {
      Navigator.pop(context);
    }
  }

  Widget _linkTile(IconData icon, String title, VoidCallback onTap,
      {Color? color}) {
    return ListTile(
      leading: Icon(icon, color: color ?? Colors.black87),
      title: Text(title,
          style: TextStyle(fontSize: 17, color: color ?? Colors.black)),
      trailing: color == null
          ? const Icon(Icons.chevron_right, color: Colors.black26)
          : null,
      onTap: onTap,
    );
  }

  Future<void> _confirmDeleteAccount(AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete account?', '¿Eliminar cuenta?')),
        content: Text(
          L('This action is permanent. Your account, registered bikes and photos will be removed. The places you created stay on the map anonymously.\n\nAre you sure you want to continue?', 'Esta acción es permanente. Se eliminarán tu cuenta, tus bicis registradas y tus fotos. Los lugares que creaste quedan en el mapa de forma anónima.\n\n¿Seguro que quieres continuar?'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L('Delete account', 'Eliminar cuenta')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await state.deleteAccount();
      if (mounted) _toMap();
    } catch (e) {
      if (!mounted) return;
      _showSoon(context,
          L('Couldn\'t delete the account. Try again in a few minutes.', 'No se pudo eliminar la cuenta. Inténtalo de nuevo en unos minutos.'));
    }
  }

  List<POI> _favorites(AppState state) => state.pois
      .where((p) => state.favoriteIds.contains(p.id))
      .toList();

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(text,
            style: const TextStyle(
                fontSize: 18, fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }

  Widget _bikeRow(Bike b, AppState state) {
    return InkWell(
      // Tap → "Editar bike".
      onTap: () => _openBikeForm(bike: b),
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 48, height: 48,
            decoration: BoxDecoration(
              color: const Color(0xFFE5E5EA),
              borderRadius: BorderRadius.circular(10),
            ),
            clipBehavior: Clip.antiAlias,
            child: b.imageUrl != null
                ? Image.network(b.imageUrl!, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.pedal_bike, color: Colors.black45))
                : const Icon(Icons.pedal_bike, color: Colors.black45),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.nickname,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600)),
                if (b.brand.isNotEmpty || b.color.isNotEmpty || b.aro.isNotEmpty)
                  Text(
                    [
                      if (b.brand.isNotEmpty) b.brand,
                      if (b.color.isNotEmpty) b.color,
                      if (b.aro.isNotEmpty) L('Wheel ${b.aro}', 'Rodado ${b.aro}'),
                    ].join(' · '),
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
              ],
            ),
          ),
          // Cartaz de bicicleta desaparecida (made on the phone only).
          IconButton(
            tooltip: L('Poster', 'Cartel'),
            icon: const Icon(Icons.description_outlined, color: Color(0xFF0A66C2)),
            onPressed: () => showBikePosterSheet(context, b),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: Text(L('Delete ${b.nickname}?', '¿Eliminar ${b.nickname}?')),
                  content: Text(L('This can\'t be undone.', 'Esta acción no se puede deshacer.')),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(L('Cancel', 'Cancelar'))),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Colors.red),
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(L('Delete', 'Eliminar')),
                    ),
                  ],
                ),
              );
              if (ok == true) await state.deleteBike(b);
            },
          ),
        ],
      ),
      ),
    );
  }

  /// "Registrar sua magrela" (new) or "Editar bike" (existing).
  void _openBikeForm({Bike? bike}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFFEFEFF4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.92,
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: AddBikeScreen(bike: bike),
        ),
      ),
    );
  }

}

/// "Ver mais (X)" / "Ver menos" under a list longer than [limit] rows.
/// Renders nothing when the list fits.
class _SeeMoreButton extends StatelessWidget {
  final int total;
  final int limit;
  final bool expanded;
  final VoidCallback onTap;
  const _SeeMoreButton({
    required this.total,
    required this.limit,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (total <= limit) return const SizedBox.shrink();
    const blue = Color(0xFF1A56DB);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, color: Colors.grey.shade200),
        InkWell(
          onTap: onTap,
          borderRadius:
              const BorderRadius.vertical(bottom: Radius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  expanded ? L('Show less', 'Ver menos') : L('See more (${total - limit})', 'Ver más (${total - limit})'),
                  style: const TextStyle(
                      color: blue, fontSize: 15, fontWeight: FontWeight.w500),
                ),
                const SizedBox(width: 4),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  color: blue,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet();

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final _newPw  = TextEditingController();
  final _confPw = TextEditingController();
  bool _showNew  = false;
  bool _showConf = false;
  bool _loading  = false;
  bool _success  = false;
  String _error  = '';

  @override
  void dispose() { _newPw.dispose(); _confPw.dispose(); super.dispose(); }

  Future<void> _change() async {
    if (_newPw.text.length < 6) {
      setState(() => _error = L('The password must have at least 6 characters.', 'La contraseña debe tener al menos 6 caracteres.')); return;
    }
    if (_newPw.text != _confPw.text) {
      setState(() => _error = L('Passwords don\'t match.', 'Las contraseñas no coinciden.')); return;
    }
    setState(() { _loading = true; _error = ''; });
    try {
      await context.read<AppState>().changePassword(_newPw.text);
      setState(() => _success = true);
    } catch (_) {
      setState(() => _error = L('Couldn\'t change the password. Try again.', 'No se pudo cambiar la contraseña. Inténtalo de nuevo.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: _success ? _successBody() : _formBody(),
      ),
    );
  }

  Widget _successBody() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.shield_outlined, size: 56, color: Colors.green),
      const SizedBox(height: 12),
      Text(L('Password changed!', '¡Contraseña cambiada!'),
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(L('Your password was updated successfully.', 'Tu contraseña se actualizó correctamente.'),
          textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        style: FilledButton.styleFrom(backgroundColor: Colors.green,
            minimumSize: const Size.fromHeight(48)),
        child: Text(L('Close', 'Cerrar')),
      ),
      const SizedBox(height: 8),
    ],
  );

  Widget _formBody() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Icon(Icons.lock_outline, size: 48, color: Colors.blue),
      const SizedBox(height: 8),
      Text(L('Change password', 'Cambiar contraseña'),
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center),
      const SizedBox(height: 4),
      Text(L('Choose a password with at least 6 characters.', 'Elige una contraseña de al menos 6 caracteres.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey, fontSize: 13)),
      const SizedBox(height: 20),
      Container(
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            _pwRow(L('New password', 'Nueva contraseña'), _newPw, _showNew, () => setState(() => _showNew = !_showNew)),
            Divider(height: 1, color: Colors.grey.shade300),
            _pwRow(L('Confirm new password', 'Confirmar nueva contraseña'), _confPw, _showConf,
                () => setState(() => _showConf = !_showConf)),
          ],
        ),
      ),
      if (_error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_error, style: const TextStyle(color: Colors.red, fontSize: 12)),
        ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _loading || _newPw.text.isEmpty || _confPw.text.isEmpty ? null : _change,
        style: FilledButton.styleFrom(backgroundColor: Colors.blue,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: _loading
            ? const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : Text(L('Save new password', 'Guardar nueva contraseña'),
                style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      const SizedBox(height: 8),
    ],
  );

  Widget _pwRow(String hint, TextEditingController ctrl, bool show, VoidCallback toggle) =>
    Row(
      children: [
        Expanded(
          child: TextField(
            controller: ctrl,
            obscureText: !show,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: hint,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ),
        IconButton(
          icon: Icon(show ? Icons.visibility_off : Icons.visibility, color: Colors.grey),
          onPressed: toggle,
        ),
      ],
    );
}

/// Tappable row with an icon, a label and a chevron.
