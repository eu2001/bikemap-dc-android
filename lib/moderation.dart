import 'localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';


import 'package:provider/provider.dart';
import 'app_state.dart' show AppState, supabase;
import 'screens/admin/admin_messages_tab.dart' show openAdminChat;
import 'bottom_gap.dart';

/// Round avatar: the uploaded photo when there is one, else the bundled
/// animal (caxinguele is the only .jpeg).
class ProfileAvatar extends StatefulWidget {
  final String? avatarUrl;
  final String assetAvatar;
  final double size;
  const ProfileAvatar({
    super.key,
    required this.avatarUrl,
    required this.assetAvatar,
    this.size = 44,
  });

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar> {
  // A photo that failed to load (no signal when the app opened) is tried
  // again; the avatar shows meanwhile.
  static const _waits = [2, 5, 15, 30, 60];
  int _attempt = 0;
  Timer? _retry;
  late final AppLifecycleListener _lifecycle =
      AppLifecycleListener(onResume: () {
    if (!_failed || !mounted) return;
    _retry?.cancel();
    _retry = null;
    setState(() {
      _failed = false;
      _waited = 0;
      _attempt++;
    });
  });
  int _waited = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _lifecycle; // starts listening
  }

  @override
  void didUpdateWidget(ProfileAvatar old) {
    super.didUpdateWidget(old);
    if (old.avatarUrl != widget.avatarUrl) {
      _retry?.cancel();
      _retry = null;
      _waited = 0;
      _failed = false;
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _onError() {
    _failed = true;
    if (_retry != null || _waited >= _waits.length) return;
    _retry = Timer(Duration(seconds: _waits[_waited++]), () {
      _retry = null;
      if (!mounted) return;
      setState(() {
        _failed = false;
        _attempt++;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final url = widget.avatarUrl;
    final asset = 'assets/avatars/${widget.assetAvatar}.png';
    Widget fallback() => Image.asset(asset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        // Each city has its own animals: people from another city may have one
        // that is not in this app.
        errorBuilder: (_, __, ___) => Image.asset('assets/avatars/${'bobcat'}.png',
            width: size, height: size, fit: BoxFit.cover));
    final child = (url != null && url.isNotEmpty)
        ? Image.network(url,
            key: ValueKey('$url#$_attempt'),
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) {
              _onError();
              return fallback();
            })
        : fallback();
    return ClipOval(child: SizedBox(width: size, height: size, child: child));
  }
}

// Ban (admins), block and report (everyone). Backed by sql/13_moderation.sql
// (RPCs block_user, report_user, admin_ban_user, …). Mirrors the iOS app's
// Moderation.swift.

// ── Models ────────────────────────────────────────────────────────────────────

DateTime? _date(dynamic v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// Row from `my_blocked_users`.
class BlockedUser {
  final String userId;
  final String? username;
  final String? avatar;
  final String? avatarUrl;
  const BlockedUser(this.userId, this.username, this.avatar, this.avatarUrl);

  factory BlockedUser.fromJson(Map<String, dynamic> j) => BlockedUser(
      j['user_id'] as String,
      j['username'] as String?,
      j['avatar'] as String?,
      j['avatar_url'] as String?);
}

/// Row from `admin_user_reports`.
class UserReportRow {
  final String reportId;
  final String reportedId;
  final String? reportedUsername;
  final String? reportedAvatar;
  final String? reportedAvatarUrl;
  final String? reporterUsername;
  final String reason;
  final String? details;
  final DateTime? createdAt;
  final int openReports;
  final bool alreadyBanned;

  const UserReportRow({
    required this.reportId,
    required this.reportedId,
    this.reportedUsername,
    this.reportedAvatar,
    this.reportedAvatarUrl,
    this.reporterUsername,
    required this.reason,
    this.details,
    this.createdAt,
    required this.openReports,
    required this.alreadyBanned,
  });

  factory UserReportRow.fromJson(Map<String, dynamic> j) => UserReportRow(
        reportId: j['report_id'] as String,
        reportedId: j['reported_id'] as String,
        reportedUsername: j['reported_username'] as String?,
        reportedAvatar: j['reported_avatar'] as String?,
        reportedAvatarUrl: j['reported_avatar_url'] as String?,
        reporterUsername: j['reporter_username'] as String?,
        reason: (j['reason'] as String?) ?? 'other',
        details: j['details'] as String?,
        createdAt: _date(j['created_at']),
        openReports: (j['open_reports'] as num?)?.toInt() ?? 0,
        alreadyBanned: j['already_banned'] as bool? ?? false,
      );
}

/// Row from `admin_banned_users`.
class BannedUser {
  final String userId;
  final String? username;
  final String? avatar;
  final String? avatarUrl;
  final String? reason;
  final DateTime? bannedAt;
  const BannedUser(this.userId, this.username, this.avatar, this.avatarUrl,
      this.reason, this.bannedAt);

  factory BannedUser.fromJson(Map<String, dynamic> j) => BannedUser(
      j['user_id'] as String,
      j['username'] as String?,
      j['avatar'] as String?,
      j['avatar_url'] as String?,
      j['reason'] as String?,
      _date(j['banned_at']));
}

enum UserReportReason {
  harassment('Harassment or abuse‖Acoso u ofensa'),
  inappropriate('Inappropriate or illegal content‖Contenido inapropiado o ilegal'),
  spam('Spam or advertising‖Spam o publicidad'),
  fake('Fake profile‖Perfil falso'),
  other('Other reason‖Otro motivo');

  final String _label;
  String get label => Lx(_label);
  const UserReportReason(this._label);

  static String labelFor(String raw) =>
      values.where((r) => r.name == raw).firstOrNull?.label ?? raw;
}

// ── API ───────────────────────────────────────────────────────────────────────

class ModerationApi {
  static Future<void> block(String id) =>
      supabase.rpc('block_user', params: {'target': id});

  static Future<void> unblock(String id) =>
      supabase.rpc('unblock_user', params: {'target': id});

  static Future<List<BlockedUser>> blocked() async {
    final rows = await supabase.rpc('my_blocked_users');
    return (rows as List)
        .map((r) => BlockedUser.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  static Future<void> report(
          String id, UserReportReason reason, String details) =>
      supabase.rpc('report_user', params: {
        'p_user': id,
        'p_reason': reason.name,
        'p_details': details,
      });

  static Future<void> ban(String id,
      {required String reason,
      required bool hidePhotos,
      required bool hidePoints}) async {
    await supabase.rpc('admin_ban_user', params: {
      'p_user': id,
      'p_reason': reason,
      'p_hide_photos': hidePhotos,
      'p_hide_points': hidePoints,
    });
    try {
      await supabase.rpc('admin_resolve_user_reports',
          params: {'p_user': id, 'p_resolution': 'banned'});
    } catch (_) {}
  }

  static Future<void> unban(String id) =>
      supabase.rpc('admin_unban_user', params: {'p_user': id});

  static Future<void> dismissReports(String id) =>
      supabase.rpc('admin_resolve_user_reports',
          params: {'p_user': id, 'p_resolution': 'dismissed'});

  static Future<List<UserReportRow>> reports() async {
    final rows = await supabase.rpc('admin_user_reports');
    return (rows as List)
        .map((r) => UserReportRow.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  static Future<List<BannedUser>> banned() async {
    final rows = await supabase.rpc('admin_banned_users');
    return (rows as List)
        .map((r) => BannedUser.fromJson(r as Map<String, dynamic>))
        .toList();
  }
}

Future<void> _showMessage(BuildContext context, String msg) => showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(msg),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );

// ── "…" menu for another cyclist ──────────────────────────────────────────────

enum _UserAction { remove, removeFromGroup, report, block }

/// Small "…" button: Denunciar / Bloquear (and optionally Remover amigo).
/// [onBlocked] lets the list refresh.
class UserActionsMenu extends StatelessWidget {
  final String userId;
  final String username;
  final VoidCallback? onBlocked;

  /// When set, adds "Remover amigo" at the top of the menu.
  final VoidCallback? onRemoveFriend;

  /// When set, adds "Remover do grupo" (creator of a group ride or admin).
  final VoidCallback? onRemoveFromGroup;

  const UserActionsMenu({
    super.key,
    required this.userId,
    required this.username,
    this.onBlocked,
    this.onRemoveFriend,
    this.onRemoveFromGroup,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_UserAction>(
      icon: Icon(Icons.more_horiz, color: Colors.grey.shade600),
      tooltip: L('More options for $username', 'Más opciones para $username'),
      padding: EdgeInsets.zero,
      onSelected: (a) {
        switch (a) {
          case _UserAction.remove:
            onRemoveFriend?.call();
          case _UserAction.removeFromGroup:
            onRemoveFromGroup?.call();
          case _UserAction.report:
            showReportUserSheet(context, userId: userId, username: username);
          case _UserAction.block:
            confirmBlockUser(context,
                userId: userId, username: username, onBlocked: onBlocked);
        }
      },
      itemBuilder: (_) => [
        if (onRemoveFriend != null)
          PopupMenuItem(
            value: _UserAction.remove,
            child: ListTile(
              leading: Icon(Icons.person_remove_outlined),
              title: Text(L('Unfriend', 'Eliminar amistad')),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (onRemoveFromGroup != null)
          PopupMenuItem(
            value: _UserAction.removeFromGroup,
            child: ListTile(
              leading: Icon(Icons.group_remove_outlined),
              title: Text(L('Remove from group', 'Quitar del grupo')),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        PopupMenuItem(
          value: _UserAction.report,
          child: ListTile(
            leading: Icon(Icons.report_outlined),
            title: Text(L('Report user', 'Denunciar usuario')),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: _UserAction.block,
          child: ListTile(
            leading: Icon(Icons.block, color: Colors.red),
            title: Text(L('Block user', 'Bloquear usuario'), style: TextStyle(color: Colors.red)),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }
}

Future<void> confirmBlockUser(BuildContext context,
    {required String userId,
    required String username,
    VoidCallback? onBlocked}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(L('Block $username?', '¿Bloquear a $username?')),
      content: Text(
          L('You\'ll stop being friends, won\'t appear in each other\'s searches and won\'t see each other\'s rides. You can unblock in your profile.', 'Dejarán de ser amigos, no aparecerán en las búsquedas del otro y no verán los paseos del otro. Puedes desbloquear en tu perfil.')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar'))),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: Text(L('Block', 'Bloquear')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  String msg;
  try {
    await ModerationApi.block(userId);
    msg = L('$username was blocked.', '$username fue bloqueado.');
    onBlocked?.call();
  } catch (e) {
    debugPrint('block_user error: $e');
    msg = L('Couldn\'t block. Try again.', 'No se pudo bloquear. Inténtalo de nuevo.');
  }
  if (context.mounted) await _showMessage(context, msg);
}

Future<void> showReportUserSheet(BuildContext context,
    {required String userId, required String username}) async {
  final done = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ReportUserSheet(userId: userId, username: username),
  );
  if (done != null && context.mounted) await _showMessage(context, done);
}

class _ReportUserSheet extends StatefulWidget {
  final String userId;
  final String username;
  const _ReportUserSheet({required this.userId, required this.username});

  @override
  State<_ReportUserSheet> createState() => _ReportUserSheetState();
}

class _ReportUserSheetState extends State<_ReportUserSheet> {
  UserReportReason _reason = UserReportReason.harassment;
  final _details = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ModerationApi.report(widget.userId, _reason, _details.text.trim());
      if (mounted) {
        Navigator.pop(context,
            L('Report sent. Thanks for helping keep the community safe.', 'Denuncia enviada. Gracias por ayudar a mantener segura la comunidad.'));
      }
    } catch (e) {
      debugPrint('report_user error: $e');
      if (mounted) {
        setState(() {
          _error = L('Couldn\'t send. Try again.', 'No se pudo enviar. Inténtalo de nuevo.');
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: bottomGap(context)),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SheetHeader(
              title: L('Report ${widget.username}', 'Denunciar a ${widget.username}'),
              actionLabel: L('Send', 'Enviar'),
              onAction: _sending ? null : _send,
            ),
            _SheetLabel(L('What happened?', '¿Qué pasó?')),
            RadioGroup<UserReportReason>(
              groupValue: _reason,
              onChanged: (v) {
                if (v != null) setState(() => _reason = v);
              },
              child: Column(
                children: [
                  for (final r in UserReportReason.values)
                    RadioListTile<UserReportReason>(
                      value: r,
                      title: Text(r.label),
                      dense: true,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _details,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  hintText: L('Tell us more (optional)', 'Cuéntanos más (opcional)'),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            _SheetFooter(
                L('The report is anonymous: ${widget.username} won\'t know who reported. The team reviews it and may ban the account from the app.', 'La denuncia es anónima: ${widget.username} no sabrá quién denunció. El equipo la revisa y puede banear la cuenta de la app.')),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(_error!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  final String title;
  final String actionLabel;
  final VoidCallback? onAction;
  final Color? actionColor;
  const _SheetHeader(
      {required this.title,
      required this.actionLabel,
      required this.onAction,
      this.actionColor});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
        child: Row(
          children: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(L('Cancel', 'Cancelar'))),
            Expanded(
              child: Text(title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: actionColor),
              child: Text(actionLabel,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
}

class _SheetLabel extends StatelessWidget {
  final String text;
  const _SheetLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(text.toUpperCase(),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600)),
      );
}

class _SheetFooter extends StatelessWidget {
  final String text;
  const _SheetFooter(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: Text(text,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
      );
}

// ── Profile: blocked users ────────────────────────────────────────────────────

class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  List<BlockedUser> _rows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<BlockedUser> rows = [];
    try {
      rows = await ModerationApi.blocked();
    } catch (e) {
      debugPrint('my_blocked_users error: $e');
    }
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _unblock(BlockedUser u) async {
    try {
      await ModerationApi.unblock(u.userId);
    } catch (e) {
      debugPrint('unblock_user error: $e');
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(L('Blocked users', 'Usuarios bloqueados'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (_loading && _rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(L('You haven\'t blocked anyone.', 'No has bloqueado a nadie.'),
                    style: TextStyle(color: Colors.grey.shade600)),
              ),
            for (final u in _rows)
              ListTile(
                leading: ProfileAvatar(
                    avatarUrl: u.avatarUrl,
                    assetAvatar: u.avatar ?? 'bobcat',
                    size: 36),
                title: Text(u.username ?? '—'),
                trailing: OutlinedButton(
                  onPressed: () => _unblock(u),
                  child: Text(L('Unblock', 'Desbloquear')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Admin: reported and banned users ──────────────────────────────────────────

class AdminUsersScreen extends StatefulWidget {
  /// Inside the admin panel (Denúncias → Usuários): no app bar.
  final bool embedded;
  const AdminUsersScreen({super.key, this.embedded = false});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  List<UserReportRow> _reports = [];
  List<BannedUser> _banned = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      ModerationApi.reports().catchError((Object e) {
        debugPrint('admin_user_reports error: $e');
        return <UserReportRow>[];
      }),
      ModerationApi.banned().catchError((Object e) {
        debugPrint('admin_banned_users error: $e');
        return <BannedUser>[];
      }),
    ]);
    if (!mounted) return;
    setState(() {
      _reports = results[0] as List<UserReportRow>;
      _banned = results[1] as List<BannedUser>;
      _loading = false;
    });
  }

  /// One row per reported person, newest report first.
  List<UserReportRow> get _people {
    final seen = <String>{};
    return _reports.where((r) => seen.add(r.reportedId)).toList();
  }

  Future<void> _dismiss(UserReportRow p) async {
    try {
      await ModerationApi.dismissReports(p.reportedId);
    } catch (e) {
      debugPrint('admin_resolve_user_reports error: $e');
    }
    await _load();
  }

  Future<void> _ban(String id, String name) async {
    final msg = await showBanUserSheet(context, userId: id, username: name);
    if (msg == null) return;
    await _load();
    if (mounted) await _showMessage(context, msg);
  }

  Future<void> _unban(BannedUser b) async {
    String msg;
    try {
      await ModerationApi.unban(b.userId);
      msg = L('${b.username ?? 'User'} can use the app again.', '${b.username ?? 'Usuario'} puede volver a usar la app.');
    } catch (e) {
      debugPrint('admin_unban_user error: $e');
      msg = L('Couldn\'t unban.', 'No se pudo desbanear.');
    }
    await _load();
    if (mounted) await _showMessage(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    final fmt = DateFormat(L('MMM d, h:mm a', 'd MMM, h:mm a'), appLocale);
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(L('Reported users', 'Usuarios denunciados')),
              backgroundColor: const Color(0xFFF2F2F7),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + bottomGap(context)),
          children: [
            _AdminSectionTitle(L('Open reports', 'Denuncias abiertas')),
            if (_loading && _reports.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (people.isEmpty)
              _AdminCard(
                child: Text(L('No open reports.', 'No hay denuncias abiertas.'),
                    style: TextStyle(color: Colors.grey.shade600)),
              ),
            for (final p in people)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _AdminCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ProfileAvatar(
                              avatarUrl: p.reportedAvatarUrl,
                              assetAvatar: p.reportedAvatar ?? 'bobcat',
                              size: 36),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.reportedUsername ?? '—',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                Text(
                                    L('${p.openReports} report${p.openReports == 1 ? '' : 's'}', '${p.openReports} denuncia${p.openReports == 1 ? '' : 's'}'),
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.orange)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final r in _reports
                          .where((r) => r.reportedId == p.reportedId))
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(UserReportReason.labelFor(r.reason),
                                  style: const TextStyle(fontSize: 14)),
                              if ((r.details ?? '').isNotEmpty)
                                Text(r.details!,
                                    style: const TextStyle(fontSize: 12)),
                              Text(
                                  L('by ${r.reporterUsername ?? '—'}${r.createdAt != null ? ' · ${fmt.format(r.createdAt!)}' : ''}', 'por ${r.reporterUsername ?? '—'}${r.createdAt != null ? ' · ${fmt.format(r.createdAt!)}' : ''}'),
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: () => _dismiss(p),
                            child: Text(L('Dismiss', 'Ignorar')),
                          ),
                          IconButton(
                            tooltip: L('Send message', 'Enviar mensaje'),
                            icon: const Icon(Icons.mail_outline),
                            onPressed: () => openAdminChat(context,
                                userId: p.reportedId,
                                username: p.reportedUsername,
                                contextText: L('Report received', 'Denuncia recibida')),
                          ),
                          const Spacer(),
                          if (p.alreadyBanned)
                            Text(L('Already banned', 'Ya suspendido'),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600))
                          else
                            FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: Colors.red),
                              onPressed: () => _ban(p.reportedId,
                                  p.reportedUsername ?? L('user', 'usuario')),
                              child: Text(L('Ban from app', 'Suspender de la app')),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            _AdminSectionTitle(L('Banned users', 'Usuarios suspendidos')),
            _AdminCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  if (_banned.isEmpty && !_loading)
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(L('No one banned.', 'Nadie suspendido.'),
                            style: TextStyle(color: Colors.grey.shade600)),
                      ),
                    ),
                  for (final b in _banned)
                    ListTile(
                      leading: ProfileAvatar(
                          avatarUrl: b.avatarUrl,
                          assetAvatar: b.avatar ?? 'bobcat',
                          size: 34),
                      title: Text(b.username ?? '—'),
                      subtitle: (b.reason ?? '').isEmpty
                          ? null
                          : Text(b.reason!,
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: OutlinedButton(
                        onPressed: () => _unban(b),
                        child: Text(L('Unban', 'Desbanear')),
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
}

class _AdminSectionTitle extends StatelessWidget {
  final String text;
  const _AdminSectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: Text(text,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      );
}

class _AdminCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _AdminCard(
      {required this.child, this.padding = const EdgeInsets.all(14)});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      );
}

/// Opens the ban sheet. Returns the success message, or null if cancelled.
Future<String?> showBanUserSheet(BuildContext context,
        {required String userId, required String username}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _BanUserSheet(userId: userId, username: username),
    );

class _BanUserSheet extends StatefulWidget {
  final String userId;
  final String username;
  const _BanUserSheet({required this.userId, required this.username});

  @override
  State<_BanUserSheet> createState() => _BanUserSheetState();
}

class _BanUserSheetState extends State<_BanUserSheet> {
  final _reason = TextEditingController();
  bool _hidePhotos = true;
  bool _hidePoints = false;
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _ban() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await ModerationApi.ban(widget.userId,
          reason: _reason.text.trim(),
          hidePhotos: _hidePhotos,
          hidePoints: _hidePoints);
      if (mounted) Navigator.pop(context, L('${widget.username} was banned from the app.', '${widget.username} fue baneado de la app.'));
    } catch (e) {
      debugPrint('admin_ban_user error: $e');
      if (mounted) {
        setState(() {
          _error = L('Couldn\'t ban. $e', 'No se pudo banear. $e');
          _working = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canBan = !_working && _reason.text.trim().isNotEmpty;
    return Padding(
      padding:
          EdgeInsets.only(bottom: bottomGap(context)),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SheetHeader(
              title: L('Ban ${widget.username}', 'Banear a ${widget.username}'),
              actionLabel: L('Ban', 'Banear'),
              actionColor: Colors.red,
              onAction: canBan ? _ban : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _reason,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: L('Reason (the person sees this message)', 'Motivo (la persona ve este mensaje)'),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            SwitchListTile(
              title: Text(L('Hide this person\'s photos', 'Ocultar las fotos de esta persona')),
              value: _hidePhotos,
              onChanged: (v) => setState(() => _hidePhotos = v),
            ),
            SwitchListTile(
              title: Text(L('Hide this person\'s places', 'Ocultar los lugares de esta persona')),
              value: _hidePoints,
              onChanged: (v) => setState(() => _hidePoints = v),
            ),
            _SheetFooter(
                L('${widget.username} is signed out and can no longer post places, photos, rides or friend requests. Unbanning restores what was hidden.', '${widget.username} se desconecta y ya no puede publicar lugares, fotos, paseos ni solicitudes de amistad. Desbanear devuelve lo que se ocultó.')),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(_error!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

// ── Privacy (Perfil → Privacidade) ───────────────────────────────────────────

/// Saves the two privacy switches on the server (sql/19_privacy_and_furto_reports.sql),
/// so they apply in every app.
class PrivacyAPI {
  static Future<void> set({
    required bool hideFromSearch,
    required bool ridesPrivate,
  }) async {
    await supabase.rpc('set_my_privacy', params: {
      'p_hide_from_search': hideFromSearch,
      'p_rides_private': ridesPrivate,
    });
  }
}

/// Two switches for people who want to be more private.
class PrivacyToggles extends StatefulWidget {
  const PrivacyToggles({super.key});

  @override
  State<PrivacyToggles> createState() => _PrivacyTogglesState();
}

class _PrivacyTogglesState extends State<PrivacyToggles> {
  bool _hide = false;
  bool _ridesPrivate = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = context.read<AppState>().currentProfile;
    _hide = p?.hideFromSearch ?? false;
    _ridesPrivate = p?.ridesPrivate ?? false;
  }

  Future<void> _save({bool? hide, bool? ridesPrivate}) async {
    final state = context.read<AppState>();
    final h = hide ?? _hide;
    final r = ridesPrivate ?? _ridesPrivate;
    setState(() {
      _hide = h;
      _ridesPrivate = r;
      _saving = true;
    });
    try {
      await PrivacyAPI.set(hideFromSearch: h, ridesPrivate: r);
      final uid = state.currentUserId;
      if (uid != null) await state.fetchProfile(uid);
      if (mounted) setState(() => _saving = false);
    } catch (e) {
      debugPrint('set_my_privacy error: $e');
      if (!mounted) return;
      // Put the switches back to what is saved.
      final p = state.currentProfile;
      setState(() {
        _hide = p?.hideFromSearch ?? false;
        _ridesPrivate = p?.ridesPrivate ?? false;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(L('Couldn\'t save. Try again.', 'No se pudo guardar. Inténtalo de nuevo.')),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    const caption = TextStyle(fontSize: 12, color: Colors.black54);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          value: _hide,
          onChanged: _saving ? null : (v) => _save(hide: v),
          title: Text(L('Hide me from search', 'No aparecer en las búsquedas')),
          subtitle: Text(
              L('Nobody can find you in search or in "People you may know". Only friends see your summary. Your current friends stay.', 'Nadie te encuentra en la búsqueda ni en "Personas que quizás conozcas". Solo los amigos ven tu resumen. Tus amigos actuales se mantienen.'),
              style: caption),
        ),
        SwitchListTile(
          value: _ridesPrivate,
          onChanged: _saving ? null : (v) => _save(ridesPrivate: v),
          title: Text(L('Never show my rides', 'Nunca mostrar mis paseos')),
          subtitle: Text(
              L('No one sees your rides, your leaderboard miles or the places you add in the feed. Only you.', 'Nadie ve tus paseos, tus millas en el ranking ni los lugares que agregas en el feed. Solo tú.'),
              style: caption),
        ),
      ],
    );
  }
}
