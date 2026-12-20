import 'localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'bottom_gap.dart';
import 'moderation.dart';
import 'my_stats.dart';
import 'rides_state.dart';
import 'screens/admin/admin_messages_tab.dart' show openAdminChat;
import 'widgets/ride_widgets.dart';

/// Opens the summary of another cyclist: photo, name, when they joined, rides,
/// km, badges, friends and ride groups. The server (user_summary) decides what
/// the person lets others see; no map or place of a ride is ever shown.
Future<void> showUserSummary(
  BuildContext context, {
  required String userId,
  required String username,
  required String avatar,
  String? avatarUrl,
  ValueChanged<String>? onFriendship,
  VoidCallback? onBlocked,
}) {
  final state = context.read<AppState>();
  if (!state.isLoggedIn) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: const Color(0xFFF2F2F7),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (_, controller) => UserSummaryView(
        userId: userId,
        username: username,
        avatar: avatar,
        avatarUrl: avatarUrl,
        onFriendship: onFriendship,
        onBlocked: onBlocked,
        controller: controller,
      ),
    ),
  );
}

class UserSummaryView extends StatefulWidget {
  final String userId, username, avatar;
  final String? avatarUrl;
  final ValueChanged<String>? onFriendship;
  final VoidCallback? onBlocked;
  final ScrollController? controller;

  /// "Meu Perfil": [headerAction] sits beside the name, [note] under it and
  /// [footer] after the sections. [reloadKey]: reloads when it changes.
  final Widget? headerAction;
  final String? note;
  final List<Widget> footer;
  final Object? reloadKey;
  const UserSummaryView({
    super.key,
    required this.userId,
    required this.username,
    required this.avatar,
    this.avatarUrl,
    this.onFriendship,
    this.onBlocked,
    this.controller,
    this.headerAction,
    this.note,
    this.footer = const [],
    this.reloadKey,
  });

  @override
  State<UserSummaryView> createState() => _UserSummaryViewState();
}

class _UserSummaryViewState extends State<UserSummaryView> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(UserSummaryView old) {
    super.didUpdateWidget(old);
    if (old.reloadKey != widget.reloadKey || old.userId != widget.userId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await supabase
          .rpc('user_summary', params: {'target': widget.userId});
      if (!mounted) return;
      setState(() {
        _data = r is Map ? Map<String, dynamic>.from(r) : null;
        _loading = false;
      });
    } catch (e) {
      debugPrint('user_summary error: $e');
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> _list(String key) =>
      ((_data?[key] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _connect() async {
    setState(() => _busy = true);
    // Also accepts, when the request came from them.
    final status =
        await context.read<RidesState>().sendFriendRequest(widget.userId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (status == null) return;
    widget.onFriendship?.call(status);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final name = (d?['username'] as String?) ?? widget.username;
    final joined = DateTime.tryParse('${d?['created_at']}')?.toLocal();
    final mutual = _list('friends').where((f) => f['mutual'] == true).length;
    final list = ListView(
      controller: widget.controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + bottomGap(context)),
      children: [
        Row(
          children: [
            ProfileAvatar(
                avatarUrl: (d?['avatar_url'] as String?) ?? widget.avatarUrl,
                assetAvatar: (d?['avatar'] as String?) ?? widget.avatar,
                size: 76),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.isEmpty ? L('Rider', 'Ciclista') : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  if (joined != null)
                    Text(
                        L('Joined ${DateFormat("MMMM y", 'en_US').format(joined)}', 'Se unió en ${DateFormat('MMMM y', 'es').format(joined)}'),
                        style: TextStyle(color: Colors.grey.shade700)),
                  if (mutual > 0)
                    Text(
                        mutual == 1
                            ? L('1 mutual friend', '1 amigo en común')
                            : L('$mutual mutual friends', '$mutual amigos en común'),
                        style: TextStyle(color: Colors.grey.shade700)),
                ],
              ),
            ),
            if (widget.headerAction != null) widget.headerAction!,
            // Every person can be reported or blocked.
            if (d != null && d['friendship'] != 'self')
              UserActionsMenu(
                userId: widget.userId,
                username: name.isEmpty ? L('Rider', 'Ciclista') : name,
                onBlocked: () {
                  widget.onBlocked?.call();
                  if (mounted) Navigator.of(context).pop();
                },
              ),
          ],
        ),
        if (widget.note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(widget.note!,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
          ),
        const SizedBox(height: 14),
        if (_loading && d == null)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_failed && d == null)
          RideCard(
            child: Column(children: [
              Text(L('Couldn\'t load the summary.', 'No se pudo cargar el resumen.')),
              TextButton(
                  onPressed: _load, child: Text(L('Try again', 'Intentar de nuevo'))),
            ]),
          )
        else if (d == null)
          RideCard(child: Text(L('This profile isn\'t available.', 'Este perfil no está disponible.')))
        else ...[
          _friendButton(d['friendship'] as String? ?? 'none'),
          // Admin → user; the person reads it in Perfil → Mensagens da equipe.
          if (d['friendship'] != 'self' &&
              context.select<AppState, bool>((s) => s.isAdmin))
            TextButton.icon(
              icon: const Icon(Icons.mail_outline),
              label: Text(L('Send team message', 'Enviar mensaje del equipo')),
              onPressed: () => openAdminChat(context,
                  userId: widget.userId,
                  username: name,
                  avatar: (d['avatar'] as String?) ?? widget.avatar,
                  avatarUrl: d['avatar_url'] as String?),
            ),
          if (d['limited'] == true)
            Padding(
              padding: EdgeInsets.only(top: 14),
              child: RideCard(
                  child: Text(L('Only friends see this person\'s summary.', 'Solo los amigos ven el resumen de esta persona.'))),
            )
          else
            ..._summary(d),
        ],
        ...widget.footer,
      ],
    );
    return widget.headerAction == null
        ? list
        : RefreshIndicator(onRefresh: _load, child: list);
  }

  Widget _friendButton(String friendship) => switch (friendship) {
        'self' => const SizedBox.shrink(),
        'friends' => OutlinedButton(
            onPressed: null, child: Text(L('✓ You\'re friends', '✓ Son amigos'))),
        'sent' => OutlinedButton(
            onPressed: null, child: Text(L('Request sent', 'Solicitud enviada'))),
        _ => FilledButton(
            onPressed: _busy ? null : _connect,
            child: Text(friendship == 'received'
                ? L('Accept friend request', 'Aceptar solicitud de amistad')
                : L('Connect', 'Conectar'))),
      };

  List<Widget> _summary(Map<String, dynamic> d) {
    final stats =
        MyStats.fromJson(Map<String, dynamic>.from(d['stats'] as Map));
    final ridesHidden = d['rides_hidden'] == true;
    final badges = earnedBadges(stats);
    final friends = _list('friends');
    final groups = _list('groups');
    final rides = _list('rides');
    return [
      const SizedBox(height: 14),
      RideCard(
        child: Row(
          children: [
            _number(ridesHidden ? '—' : '${stats.totalRides}',
                stats.totalRides == 1 ? L('ride', 'paseo') : L('rides', 'paseos')),
            _number(
                ridesHidden
                    ? '—'
                    : formatDecimal(stats.totalKm * milesPerKm,
                        decimals: stats.totalKm >= 100 ? 0 : 1),
                L('miles', 'millas')),
            _number('${stats.pointsAdded}',
                stats.pointsAdded == 1 ? L('place on the map', 'lugar en el mapa') : L('places on the map', 'lugares en el mapa')),
          ],
        ),
      ),
      if (ridesHidden)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(L('This person prefers not to show their rides.', 'Esta persona prefiere no mostrar sus paseos.'),
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
        ),
      if (!ridesHidden) ...[
        SectionTitle(L('Latest rides', 'Últimos paseos')),
        _rows('rides', rides, 3, L('No rides to show.', 'No hay paseos para mostrar.'), (r) {
          final at = DateTime.tryParse('${r['started_at']}')?.toLocal();
          return ListTile(
            title: Text((r['title'] as String?) ?? L('Ride', 'Paseo'),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: at == null
                ? null
                : Text(DateFormat(L('MMM d, y', 'd \'de\' MMM \'de\' y'), appLocale).format(at)),
            trailing: Text(
                formatKm(((r['distance_m'] as num?) ?? 0) / 1000),
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600)),
          );
        }),
      ],
      SectionTitle(L('Badges (${badges.length})', 'Insignias (${badges.length})')),
      RideCard(
        padding: EdgeInsets.fromLTRB(14, 14, 14, badges.length > 3 ? 4 : 14),
        child: badges.isEmpty
            ? _empty(L('No badges yet.', 'Aún no hay insignias.'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final b in _cut('badges', badges, 3))
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text('${b.emoji} ${b.title}',
                              style: const TextStyle(fontSize: 13)),
                        ),
                    ],
                  ),
                  _more('badges', badges.length, 3),
                ],
              ),
      ),
      SectionTitle(L('Friends (${friends.length})', 'Amigos (${friends.length})')),
      _friendsGrid(friends),
      SectionTitle(L('Group rides (${groups.length})', 'Rodadas grupales (${groups.length})')),
      _rows(
          'groups',
          groups,
          3,
          L('Not in any group rides.', 'No participa en ninguna rodada grupal.'),
          (g) => ListTile(
                leading: const Text('🚴', style: TextStyle(fontSize: 24)),
                title: Text((g['title'] as String?) ?? L('Group ride', 'Rodada grupal'),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
              )),
    ];
  }

  /// Faces, 4 per line: two lines, the rest behind "Ver mais".
  Widget _friendsGrid(List<Map<String, dynamic>> friends) {
    if (friends.isEmpty) {
      return RideCard(
          child: SizedBox(
              width: double.infinity,
              child: _empty(L('No friends to show.', 'No hay amigos para mostrar.'))));
    }
    final shown = _cut('friends', friends, 8).toList();
    return RideCard(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Column(children: [
        for (var i = 0; i < shown.length; i += 4)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var k = i; k < i + 4; k++)
                Expanded(
                    child: k < shown.length
                        ? _friendFace(shown[k])
                        : const SizedBox.shrink()),
            ],
          ),
        _more('friends', friends.length, 8),
      ]),
    );
  }

  Widget _friendFace(Map<String, dynamic> f) {
    final id = f['id'] as String;
    final name = (f['username'] as String?) ?? L('Rider', 'Ciclista');
    final avatar = (f['avatar'] as String?) ?? 'bobcat';
    final me = id == context.read<AppState>().currentUserId;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: me
          ? null
          : () => showUserSummary(context,
              userId: id,
              username: name,
              avatar: avatar,
              avatarUrl: f['avatar_url'] as String?),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Column(children: [
          ProfileAvatar(
              avatarUrl: f['avatar_url'] as String?,
              assetAvatar: avatar,
              size: 48),
          const SizedBox(height: 4),
          Text(me ? L('You', 'Tú') : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _number(String value, String label) => Expanded(
        child: Column(
          children: [
            Text(value,
                style: const TextStyle(
                    fontSize: 22, fontWeight: FontWeight.bold)),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ],
        ),
      );

  Widget _empty(String text) =>
      Text(text, style: TextStyle(color: Colors.grey.shade600));

  Iterable<T> _cut<T>(String key, List<T> all, int limit) =>
      _expanded.contains(key) ? all : all.take(limit);

  Widget _rows(String key, List<Map<String, dynamic>> all, int limit,
          String empty, Widget Function(Map<String, dynamic>) row) =>
      RideCard(
        padding: all.isEmpty ? const EdgeInsets.all(14) : EdgeInsets.zero,
        child: all.isEmpty
            ? SizedBox(width: double.infinity, child: _empty(empty))
            : Column(children: [
                for (final r in _cut(key, all, limit)) row(r),
                _more(key, all.length, limit),
              ]),
      );

  /// "Ver mais (n)" / "Ver menos".
  Widget _more(String key, int total, int limit) {
    if (total <= limit) return const SizedBox.shrink();
    final open = _expanded.contains(key);
    return TextButton(
      onPressed: () => setState(
          () => open ? _expanded.remove(key) : _expanded.add(key)),
      child: Text(open ? L('Show less', 'Ver menos') : L('See more (${total - limit})', 'Ver más (${total - limit})')),
    );
  }
}
