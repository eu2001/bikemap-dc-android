import '../../localization.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../moderation.dart' show ModerationApi, showBanUserSheet;
import '../../moderation.dart' show ProfileAvatar;
import 'admin_activity_tab.dart';
import 'admin_api.dart';
import 'admin_messages_tab.dart';

/// "Ficha do usuário": everything about one account (admin_user_overview).
class AdminUserFileScreen extends StatefulWidget {
  final String userId;
  const AdminUserFileScreen({super.key, required this.userId});

  @override
  State<AdminUserFileScreen> createState() => _AdminUserFileScreenState();
}

class _AdminUserFileScreenState extends State<AdminUserFileScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await AdminApi.userOverview(widget.userId);
      if (mounted) {
        setState(() {
          _data = d;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('admin_user_overview error: $e');
      if (mounted) setState(() => _error = adminErrorText(e));
    }
  }

  Map<String, dynamic> get _profile =>
      ((_data?['profile'] as Map?) ?? const {}).cast<String, dynamic>();
  Map<String, dynamic> get _counts =>
      ((_data?['counts'] as Map?) ?? const {}).cast<String, dynamic>();
  List<Map<String, dynamic>> _list(String key) =>
      ((_data?[key] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  Future<void> _message() => openAdminChat(context,
      userId: widget.userId,
      username: _profile['username'] as String?,
      avatar: _profile['avatar'] as String?,
      avatarUrl: _profile['avatar_url'] as String?);

  Future<void> _banOrUnban() async {
    final name = (_profile['username'] as String?) ?? L('user', 'usuario');
    String? msg;
    if (_profile['is_banned'] == true) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(L('Unban $name?', '¿Quitar el bloqueo a $name?')),
          content: Text(L('They\'ll be able to use the app again.', 'La persona podrá usar la app de nuevo.')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(L('Cancel', 'Cancelar'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(L('Unban', 'Desbanear'))),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await ModerationApi.unban(widget.userId);
        msg = L('$name can use the app again.', '$name puede usar la app de nuevo.');
      } catch (e) {
        debugPrint('admin_unban_user error: $e');
        msg = L('Couldn\'t unban.', 'No se pudo desbanear.');
      }
    } else {
      if (!mounted) return;
      msg = await showBanUserSheet(context,
          userId: widget.userId, username: name);
      if (msg == null) return;
    }
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  void _openPoint(Map<String, dynamic> p) {
    final state = context.read<AppState>();
    final id = p['id'].toString();
    final poi = state.pois.where((x) => x.id == id).firstOrNull ??
        POI(
          id: id,
          typeRaw: (p['type'] as String?) ?? 'secure_parking',
          lat: adminNum(p['lat']).toDouble(),
          lng: adminNum(p['lng']).toDouble(),
          title: (p['title'] as String?) ?? '',
          description: '',
          authorUsername: (_profile['username'] as String?) ?? '',
        );
    showPointOnMap(context, poi);
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    final name = (p['username'] as String?) ?? L('User', 'Usuario');
    return Scaffold(
      backgroundColor: adminBg,
      appBar: AppBar(title: Text(name), backgroundColor: adminBg),
      body: _data == null
          ? (_error != null
              ? AdminEmpty(_error!)
              : const Center(child: CircularProgressIndicator()))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 40),
                children: [
                  _header(),
                  const SizedBox(height: 12),
                  _actions(),
                  _moderatorButton(),
                  const SizedBox(height: 14),
                  _countGrid(),
                  const SizedBox(height: 8),
                  ..._sections(),
                ],
              ),
            ),
    );
  }

  Widget _header() {
    final p = _profile;
    final email = (p['email'] as String?) ?? '';
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    final flags = <String>[
      if (p['email_confirmed'] == false) L('Email not confirmed', 'Correo no confirmado'),
      if (p['hide_from_search'] == true) L('Hidden from search', 'Oculto de la búsqueda'),
      if (p['rides_private'] == true) L('Private rides', 'Paseos privados'),
      if (p['needs_setup'] == true) L('Incomplete sign-up', 'Registro incompleto'),
    ];
    return AdminWhiteCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          ProfileAvatar(
              avatarUrl: p['avatar_url'] as String?,
              assetAvatar: (p['avatar'] as String?) ?? 'bobcat',
              size: 84),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text((p['username'] as String?) ?? '—',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              if (p['is_admin'] == true)
                p['is_owner'] == true
                    ? const AdminBadge('ADMIN')
                    : AdminBadge(L('MODERATOR', 'MODERADOR'), color: Colors.indigo),
              if (p['is_banned'] == true)
                const AdminBadge('BANIDO', color: Colors.red),
              if (p['is_demo'] == true)
                const AdminBadge('DEMO', color: Colors.grey),
            ],
          ),
          if (email.isNotEmpty)
            InkWell(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: email));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(L('Email copied.', 'Correo copiado.'))));
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(email,
                        style: const TextStyle(
                            fontSize: 14, color: Color(0xFF1A56DB))),
                    const SizedBox(width: 4),
                    const Icon(Icons.copy, size: 14, color: Color(0xFF1A56DB)),
                  ],
                ),
              ),
            ),
          Text(L('Signed in with ${providerLabel(p['provider'] as String?)}', 'Inició sesión con ${providerLabel(p['provider'] as String?)}'),
              style: grey),
          Text(
            L('Account created ${adminDateTime(adminDate(p['created_at']))} · Last sign-in ${p['last_sign_in_at'] == null ? 'never' : '${adminAgo(adminDate(p['last_sign_in_at']))} ago'}', 'Cuenta creada ${adminDateTime(adminDate(p['created_at']))} · Último acceso ${p['last_sign_in_at'] == null ? 'nunca' : 'hace ${adminAgo(adminDate(p['last_sign_in_at']))}'}'),
            textAlign: TextAlign.center,
            style: grey,
          ),
          if (flags.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final f in flags)
                  Chip(
                    label: Text(f, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
              ],
            ),
          ],
          if (p['is_banned'] == true) ...[
            const SizedBox(height: 8),
            Text(
              L('Banned ${adminDateTime(adminDate(p['banned_at']))}${(p['banned_reason'] as String?)?.isNotEmpty == true ? ': ${p['banned_reason']}' : ''}', 'Bloqueado ${adminDateTime(adminDate(p['banned_at']))}${(p['banned_reason'] as String?)?.isNotEmpty == true ? ': ${p['banned_reason']}' : ''}'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.red),
            ),
          ],
        ],
      ),
    );
  }

  Widget _actions() {
    final banned = _profile['is_banned'] == true;
    final name = (_profile['username'] as String?) ?? L('User', 'Usuario');
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: _message,
            icon: const Icon(Icons.mail_outline, size: 18),
            label: Text(L('Send message', 'Enviar mensaje')),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _banOrUnban,
            style: OutlinedButton.styleFrom(
                foregroundColor: banned ? Colors.green : Colors.red),
            icon: Icon(banned ? Icons.lock_open : Icons.gavel, size: 18),
            label: Text(banned ? L('Unban', 'Desbanear') : L('Ban', 'Banear')),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          tooltip: L('View activity', 'Ver actividad'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => Scaffold(
                backgroundColor: adminBg,
                appBar: AppBar(
                    title: Text(L('$name\'s activity', 'Actividad de $name')),
                    backgroundColor: adminBg),
                body: AdminActivityList(userId: widget.userId),
              ),
            ),
          ),
          icon: const Icon(Icons.timeline),
        ),
      ],
    );
  }

  /// Only the admin sees this (the server also checks).
  Widget _moderatorButton() {
    final p = _profile;
    final on = p['is_admin'] == true;
    final owner = context.select<AppState, bool>((s) => s.isOwner);
    if (!owner || p['is_owner'] == true || (!on && p['is_banned'] == true)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () => _setModerator(!on),
          style: OutlinedButton.styleFrom(
              foregroundColor: on ? Colors.red : Colors.indigo),
          icon: Icon(on ? Icons.remove_moderator_outlined : Icons.add_moderator_outlined, size: 18),
          label: Text(on ? L('Remove from moderators', 'Quitar de los moderadores') : L('Make moderator', 'Hacer moderador')),
        ),
      ),
    );
  }

  Future<void> _setModerator(bool on) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(on ? L('Make moderator?', '¿Hacer moderador?') : L('Remove from moderators?', '¿Quitar de los moderadores?')),
        content: Text(on
            ? L('They can do everything you do in the panel: approve, edit and delete places, see user data and ban people. Only you choose the moderators.', 'Podrá hacer todo lo que tú haces en el panel: aprobar, editar y eliminar lugares, ver los datos de los usuarios y suspenderlos. Solo tú eliges a los moderadores.')
            : L('They lose access to the panel and become a regular user again.', 'La persona pierde el acceso al panel y vuelve a ser un usuario común.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(on ? L('Make moderator', 'Hacer moderador') : L('Remove', 'Quitar'))),
        ],
      ),
    );
    if (ok != true) return;
    String msg;
    try {
      await supabase.rpc('set_moderator', params: {'p_user': widget.userId, 'p_on': on});
      msg = on ? L('Done: now a moderator.', 'Listo: ahora es moderador.') : L('Done: no longer a moderator.', 'Listo: ya no es moderador.');
    } catch (e) {
      debugPrint('set_moderator error: $e');
      msg = L('Couldn\'t change it. Try again.', 'No se pudo cambiar. Inténtalo de nuevo.');
    }
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Widget _countGrid() {
    final c = _counts;
    final tiles = <(String, String)>[
      (L('Points', 'Puntos'), '${adminInt(c['points'])}'),
      (L('Pending', 'Pendientes'), '${adminInt(c['points_pending'])}'),
      (L('Photos', 'Fotos'), '${adminInt(c['photos'])}'),
      (L('Rides', 'Paseos'), '${adminInt(c['rides'])}'),
      (L('Miles', 'Millas'), adminKm(c['km'])),
      (L('Friends', 'Amigos'), '${adminInt(c['friends'])}'),
      (L('Bikes', 'Bicis'), '${adminInt(c['bikes'])}'),
      (L('Favorites', 'Favoritos'), '${adminInt(c['favorites'])}'),
      (L('Reviews', 'Evaluaciones'), '${adminInt(c['checks'])}'),
      (L('Issues', 'Problemas'), '${adminInt(c['road_issues'])}'),
      (L('Groups', 'Grupos'), '${adminInt(c['group_rides'])}'),
      (L('Comments', 'Comentarios'), '${adminInt(c['comments'])}'),
      (L('Reports received', 'Denuncias recibidas'), '${adminInt(c['reports_against'])}'),
      (L('Reports made', 'Denuncias hechas'), '${adminInt(c['reports_filed'])}'),
      (L('Blocked by', 'Bloqueado por'), '${adminInt(c['blocked_by'])}'),
      (L('Blocking', 'Bloqueando'), '${adminInt(c['blocking'])}'),
    ];
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      childAspectRatio: 1.05,
      children: [
        for (final t in tiles)
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(t.$2,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800)),
                Text(t.$1,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style:
                        TextStyle(fontSize: 10, color: Colors.grey.shade700)),
              ],
            ),
          ),
      ],
    );
  }

  List<Widget> _sections() {
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    Widget tile(String title, String? sub, {VoidCallback? onTap, Widget? trailing, Widget? leading}) =>
        ListTile(
          dense: true,
          leading: leading,
          title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: sub == null || sub.isEmpty
              ? null
              : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: grey),
          trailing: trailing,
          onTap: onTap,
        );

    final points = _list('points');
    final photos = _list('photos');
    final rides = _list('rides');
    final friends = _list('friends');
    final against = _list('reports_against');
    final filed = _list('reports_filed');
    final bikes = _list('bikes');
    final groups = _list('group_rides');
    final comments = _list('comments');
    final issues = _list('road_issues');

    return [
      _Section(
        title: L('Points added', 'Puntos agregados'),
        count: points.length,
        builder: (n) => [
          for (final p in points.take(n))
            tile(
              (p['title'] as String?) ?? '—',
              '${POIType.fromString((p['type'] as String?) ?? '')?.label ?? p['type']} · ${adminShortDate(adminDate(p['created_at']))}',
              leading: Text(
                  POIType.fromString((p['type'] as String?) ?? '')?.emoji ?? '📍',
                  style: const TextStyle(fontSize: 20)),
              trailing: StatusChip(p['status'] as String?),
              onTap: () => _openPoint(p),
            ),
        ],
      ),
      _Section(
        title: L('Photos uploaded', 'Fotos subidas'),
        count: photos.length,
        builder: (n) => [
          Padding(
            padding: const EdgeInsets.all(8),
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              children: [
                for (final f in photos.take(n == 5 ? 6 : n))
                  GestureDetector(
                    onTap: () => showFullPhoto(context, f['url'] as String? ?? '',
                        caption: f['poi_title'] as String?),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CachedNetworkImage(
                            imageUrl: (f['url'] as String?) ?? '',
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => Container(
                                color: Colors.grey.shade200,
                                child: const Icon(Icons.image_outlined)),
                          ),
                          if (f['status'] != null && f['status'] != 'visible')
                            Positioned(
                              left: 4,
                              bottom: 4,
                              child: AdminBadge('${f['status']}'.toUpperCase(),
                                  color: Colors.red),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      _Section(
        title: L('Rides', 'Paseos'),
        count: rides.length,
        builder: (n) => [
          for (final r in rides.take(n))
            tile(
              ((r['title'] as String?)?.isNotEmpty ?? false)
                  ? r['title'] as String
                  : L('Ride', 'Paseo'),
              '${adminKm(r['km'])} mi · ${_duration(r['duration_s'])} · ${adminDateTime(adminDate(r['started_at']))} · ${r['visibility'] ?? ''}',
              leading: const Text('🚲', style: TextStyle(fontSize: 20)),
            ),
        ],
      ),
      _Section(
        title: L('Friends', 'Amigos'),
        count: friends.length,
        builder: (n) => [
          for (final f in friends.take(n))
            tile(
              (f['username'] as String?) ?? '—',
              L('${_friendStatus(f['status'] as String?, f['sent_by_user'] == true)} · since ${adminShortDate(adminDate(f['since']))}', '${_friendStatus(f['status'] as String?, f['sent_by_user'] == true)} · desde ${adminShortDate(adminDate(f['since']))}'),
              leading: ProfileAvatar(
                  avatarUrl: f['avatar_url'] as String?,
                  assetAvatar: (f['avatar'] as String?) ?? 'bobcat',
                  size: 32),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) =>
                        AdminUserFileScreen(userId: f['id'].toString())),
              ),
            ),
        ],
      ),
      _Section(
        title: L('Reports received', 'Denuncias recibidas'),
        count: against.length,
        builder: (n) => [
          for (final r in against.take(n))
            tile(
              '${_reason(r['reason'] as String?)}${r['content_type'] != null ? ' (${r['content_type']})' : ''}',
              [
                if ((r['details'] as String?)?.isNotEmpty == true) r['details'],
                L('by ${r['reporter'] ?? '—'} · ${adminShortDate(adminDate(r['created_at']))}${r['resolved_at'] != null ? ' · resolved${r['resolution'] != null ? ' (${r['resolution']})' : ''}' : ' · open'}', 'por ${r['reporter'] ?? '—'} · ${adminShortDate(adminDate(r['created_at']))}${r['resolved_at'] != null ? ' · resuelta${r['resolution'] != null ? ' (${r['resolution']})' : ''}' : ' · abierta'}'),
              ].join('\n'),
              leading: Icon(Icons.flag,
                  color: r['resolved_at'] == null ? Colors.red : Colors.grey),
            ),
        ],
      ),
      _Section(
        title: L('Reports made', 'Denuncias hechas'),
        count: filed.length,
        builder: (n) => [
          for (final r in filed.take(n))
            tile(
              '${r['kind'] ?? ''}: ${r['target'] ?? '—'}',
              '${_reason(r['reason'] as String?)}${(r['details'] as String?)?.isNotEmpty == true ? ' — ${r['details']}' : ''} · ${adminShortDate(adminDate(r['created_at']))}',
              leading: const Icon(Icons.outlined_flag),
            ),
        ],
      ),
      _Section(
        title: L('Registered bikes', 'Bicis registradas'),
        count: bikes.length,
        builder: (n) => [
          for (final b in bikes.take(n))
            tile(
              ((b['nickname'] as String?)?.isNotEmpty ?? false)
                  ? b['nickname'] as String
                  : ((b['brand'] as String?) ?? L('Bike', 'Bici')),
              [b['brand'], b['color'], if (b['aro'] != null) L('wheel ${b['aro']}', 'rodado ${b['aro']}')]
                  .where((e) => e != null && '$e'.isNotEmpty)
                  .join(' · '),
              leading: (b['image_url'] as String?)?.isNotEmpty == true
                  ? GestureDetector(
                      onTap: () =>
                          showFullPhoto(context, b['image_url'] as String),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: CachedNetworkImage(
                            imageUrl: b['image_url'] as String,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) =>
                                const Icon(Icons.pedal_bike)),
                      ),
                    )
                  : const Icon(Icons.pedal_bike),
            ),
        ],
      ),
      _Section(
        title: L('Group rides', 'Rodadas grupales'),
        count: groups.length,
        builder: (n) => [
          for (final g in groups.take(n))
            tile(
              (g['title'] as String?) ?? '—',
              '${g['place'] ?? ''} · ${adminShortDate(adminDate(g['created_at']))}',
              leading: const Text('👥', style: TextStyle(fontSize: 20)),
              trailing: g['hidden'] == true
                  ? const AdminBadge('ESCONDIDO', color: Colors.red)
                  : null,
            ),
        ],
      ),
      _Section(
        title: L('Comments', 'Comentarios'),
        count: comments.length,
        builder: (n) => [
          for (final c in comments.take(n))
            tile(
              (c['body'] as String?) ?? '',
              L('in ${c['group_title'] ?? '—'} · ${adminShortDate(adminDate(c['created_at']))}', 'en ${c['group_title'] ?? '—'} · ${adminShortDate(adminDate(c['created_at']))}'),
              leading: const Text('💬', style: TextStyle(fontSize: 20)),
              trailing: c['hidden'] == true
                  ? const AdminBadge('ESCONDIDO', color: Colors.red)
                  : null,
            ),
        ],
      ),
      _Section(
        title: L('Issues reported', 'Problemas avisados'),
        count: issues.length,
        builder: (n) => [
          for (final i in issues.take(n))
            tile(
              '${i['kind'] ?? ''}${(i['note'] as String?)?.isNotEmpty == true ? ': ${i['note']}' : ''}',
              adminDateTime(adminDate(i['created_at'])),
              leading: const Text('⚠️', style: TextStyle(fontSize: 20)),
              trailing: i['hidden'] == true
                  ? const AdminBadge('ESCONDIDO', color: Colors.red)
                  : null,
            ),
        ],
      ),
    ];
  }

  static String _duration(dynamic s) {
    final secs = adminInt(s);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    return h > 0 ? '${h}h${m.toString().padLeft(2, '0')}' : '$m min';
  }

  static String _friendStatus(String? s, bool sentByUser) => switch (s) {
        'accepted' => L('Friends', 'Amigos'),
        'pending' => sentByUser ? L('Request sent', 'Solicitud enviada') : L('Request received', 'Solicitud recibida'),
        'declined' || 'rejected' => L('Declined', 'Rechazada'),
        _ => s ?? '—',
      };

  static String _reason(String? r) => switch (r) {
        'harassment' => L('Harassment or abuse', 'Acoso u ofensa'),
        'inappropriate' => L('Inappropriate content', 'Contenido inapropiado'),
        'spam' => L('Spam or advertising', 'Spam o publicidad'),
        'fake' => L('False information', 'Información falsa'),
        'other' => L('Other reason', 'Otro motivo'),
        _ => r ?? '—',
      };
}

/// Collapsible section: 5 rows + "Ver mais".
class _Section extends StatefulWidget {
  final String title;
  final int count;
  final List<Widget> Function(int shown) builder;
  const _Section(
      {required this.title, required this.count, required this.builder});

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  bool _open = true;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final shown = _all ? widget.count : 5;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: widget.count == 0
                  ? null
                  : () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('${widget.title} (${widget.count})',
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                    ),
                    if (widget.count > 0)
                      Icon(_open ? Icons.expand_less : Icons.expand_more,
                          color: Colors.grey),
                  ],
                ),
              ),
            ),
            if (_open && widget.count > 0) ...[
              const Divider(height: 1),
              ...widget.builder(shown),
              if (widget.count > 5)
                TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(_all ? L('Show less', 'Ver menos') : L('Show more', 'Ver más')),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Status chip for points: approved / pending / rejected.
class StatusChip extends StatelessWidget {
  final String? status;
  const StatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'approved' => (L('Approved', 'Aprobado'), Colors.green),
      'pending' => (L('Pending', 'Pendiente'), Colors.orange),
      'rejected' => (L('Rejected', 'Rechazado'), Colors.red),
      _ => (status ?? '—', Colors.grey),
    };
    return AdminBadge(label, color: color);
  }
}

/// Closes the admin screens and centers the map on [poi].
void showPointOnMap(BuildContext context, POI poi) {
  final state = context.read<AppState>();
  state.requestFocusPOI(poi);
  state.requestTab(0);
  Navigator.of(context).popUntil((r) => r.isFirst);
}

/// Full-screen photo (pinch to zoom).
Future<void> showFullPhoto(BuildContext context, String url,
        {String? caption}) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: caption == null ? null : Text(caption),
          ),
          body: InteractiveViewer(
            child: Center(
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                placeholder: (_, _) => const Center(
                    child: CircularProgressIndicator(color: Colors.white)),
                errorWidget: (_, _, _) => const Icon(Icons.image_outlined,
                    color: Colors.white54, size: 48),
              ),
            ),
          ),
        ),
      ),
    );
