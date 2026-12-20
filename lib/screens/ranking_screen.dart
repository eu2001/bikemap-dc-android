import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/poi.dart';
import '../moderation.dart';
import '../services/app_state.dart';
import '../user_summary.dart';

/// 🏆 Ranking sheet — mirrors the iOS layout:
/// "🏆 Ranking" centered + Fechar pill, then a single rounded card listing
/// every contributor (medal/position, circular avatar, username + badges,
/// "N pontos"). The current user's row is highlighted in pale blue.
class RankingScreen extends StatefulWidget {
  /// Inside the Amigos tab: no header / "Fechar", just the list.
  final bool embedded;
  const RankingScreen({super.key, this.embedded = false});
  @override
  State<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends State<RankingScreen> {
  List<({int rank, bool isMe, Profile profile})> _ranked = [];
  bool _failed = false;
  bool _loading = true;
  /// Set when I'm not in the list.
  ({int rank, bool isMe, Profile profile})? _mine;

  @override
  void initState() { super.initState(); _reload(); }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final rows = await context.read<AppState>().rankedUsers();
    if (!mounted) return;
    setState(() {
      _failed = rows == null;
      final all = rows ?? const [];
      // My own row comes after the 20 first when I'm further down.
      final last = all.lastOrNull;
      _mine = last != null &&
              last.isMe &&
              (all.length > 20 || last.profile.contributionCount == 0)
          ? last
          : null;
      _ranked = _mine == null ? all : all.sublist(0, all.length - 1);
      _loading = false;
    });
  }

  Future<void> _moderate(Profile p) async {
    final action = await showModalBottomSheet<String>(context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(L('Moderate @${p.username}', 'Moderar a @${p.username}'),
                style: const TextStyle(fontWeight: FontWeight.bold))),
            ListTile(
              leading: Icon(p.isBlocked ? Icons.lock_open : Icons.block),
              title: Text(p.isBlocked ? L('Unban', 'Desbanear') : L('Ban from app', 'Suspender de la app')),
              onTap: () => Navigator.pop(context, p.isBlocked ? 'unban' : 'ban'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever, color: Colors.red),
              title: Text(L('Delete app user', 'Eliminar usuario de la app'),
                  style: TextStyle(color: Colors.red)),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
            ListTile(
              leading: const Icon(Icons.close),
              title: Text(L('Cancel', 'Cancelar')),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;

    // Ban: reason sheet → admin_ban_user (signs the user out, hides content).
    if (action == 'ban') {
      final msg = await showBanUserSheet(context,
          userId: p.id, username: p.username);
      if (msg == null || !mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
      await _reload();
      return;
    }
    if (action == 'unban') {
      var ok = true;
      try {
        await ModerationApi.unban(p.id);
      } catch (e) {
        debugPrint('admin_unban_user error: $e');
        ok = false;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? L('✅ @${p.username} unbanned.', '✅ Se quitó el bloqueo a @${p.username}.')
            : L('❌ Couldn\'t unban @${p.username}.', '❌ No se pudo quitar el bloqueo a @${p.username}.')),
      ));
      await _reload();
      return;
    }

    if (action == 'delete') {
      final confirmed = await showDialog<bool>(context: context,
        builder: (_) => AlertDialog(
          title: Text(L('Delete permanently?', '¿Eliminar definitivamente?')),
          content: Text(L('@${p.username} will be permanently removed. They won\'t be able to sign in again with this email.', '@${p.username} se eliminará de forma permanente. No podrá volver a entrar con este correo.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Cancel', 'Cancelar'))),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: Text(L('Delete account', 'Eliminar cuenta'))),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    final ok = await context.read<AppState>().moderateUser(p.id, action);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(
          action == 'block' ? L('🚫 @${p.username} blocked.', '🚫 @${p.username} bloqueado.')
          : action == 'unblock' ? L('✅ @${p.username} unblocked.', '✅ @${p.username} desbloqueado.')
          : L('🗑️ @${p.username} deleted.', '🗑️ @${p.username} eliminado.')
        )),
      );
      await _reload();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L('❌ Couldn\'t moderate @${p.username}.', '❌ No se pudo moderar a @${p.username}.'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Material(
      color: const Color(0xFFEFEFF4),
      child: SafeArea(
        top: !widget.embedded,
        child: Column(
          children: [
            // Header
            if (!widget.embedded) Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(L('🏆  Leaderboard', '🏆  Ranking'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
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
                        onPressed: () => Navigator.pop(context),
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
                ],
              ),
            ),

            if (!widget.embedded) Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(L('Map contributors', 'Colaboradores del mapa'),
                    style: TextStyle(
                        fontSize: 18,
                        color: Colors.black54,
                        fontWeight: FontWeight.w600)),
              ),
            ),

            if (!_loading && _mine != null) Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: MyPositionCard(
                position: _mine!.rank,
                text: switch (_mine!.profile.contributionCount) {
                  0 => L('You haven\'t added any places to the Washington, DC map yet', 'Aún no has agregado lugares al mapa de Washington, DC'),
                  1 => L('You added 1 place to the Washington, DC map', 'Agregaste 1 lugar al mapa de Washington, DC'),
                  final n => L('You added $n places to the Washington, DC map', 'Agregaste $n lugares al mapa de Washington, DC'),
                },
              ),
            ),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _ranked.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_failed
                                ? L('Couldn\'t load the leaderboard.', 'No se pudo cargar el ranking.')
                                : L('No contributors yet.', 'Aún no hay colaboradores.')),
                            if (_failed)
                              TextButton(
                                  onPressed: _reload,
                                  child: Text(L('Try again', 'Intentar de nuevo'))),
                          ],
                        ),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListView.separated(
                          itemCount: _ranked.length,
                          separatorBuilder: (_, __) => const Padding(
                            padding: EdgeInsets.only(left: 90),
                            child: Divider(height: 1),
                          ),
                          itemBuilder: (_, i) =>
                              _row(_ranked[i].profile, _ranked[i].rank, state),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(Profile p, int rank, AppState state) {
    final isMe = p.id == state.currentUserId;
    final canModerate = state.isAdmin && !isMe && !p.isAdmin;
    return Container(
      color: isMe ? const Color(0xFFE3EEFF) : Colors.transparent,
      child: InkWell(
        onTap: isMe
            ? null
            : () => showUserSummary(context,
                userId: p.id,
                username: p.username,
                avatar: p.avatar,
                avatarUrl: p.avatarUrl,
                onBlocked: _reload),
        child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: Center(child: _medal(rank)),
            ),
            const SizedBox(width: 6),
            // Uploaded photo wins over the asset avatar.
            ProfileAvatar(
                avatarUrl: p.avatarUrl, assetAvatar: p.avatar, size: 52),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(p.username,
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                    if (p.isAdmin) const Text('  🛡️', style: TextStyle(fontSize: 13)),
                    if (p.isBlocked) const Text('  🚫', style: TextStyle(fontSize: 13)),
                    if (isMe) Text(L('  (you)', '  (tú)'),
                        style: TextStyle(fontSize: 13, color: Colors.black54)),
                  ]),
                  const SizedBox(height: 2),
                  Text(
                      p.contributionCount == 1
                          ? L('1 place', '1 lugar')
                          : L('${p.contributionCount} places', '${p.contributionCount} lugares'),
                      style: const TextStyle(
                          fontSize: 14, color: Colors.black54)),
                ],
              ),
            ),
            if (!canModerate && !isMe && state.isAuthenticated)
              UserActionsMenu(
                  userId: p.id, username: p.username, onBlocked: _reload),
            if (canModerate)
              IconButton(
                onPressed: () => _moderate(p),
                icon: Container(
                  width: 32, height: 32,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5E5EA),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.more_horiz,
                      size: 18, color: Colors.black54),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _medal(int rank) {
    if (rank == 1) return const Text('🥇', style: TextStyle(fontSize: 24));
    if (rank == 2) return const Text('🥈', style: TextStyle(fontSize: 24));
    if (rank == 3) return const Text('🥉', style: TextStyle(fontSize: 24));
    return Text('${rank}º',
        style: const TextStyle(
            fontSize: 17, fontWeight: FontWeight.w600, color: Colors.black54));
  }

}

/// "41º — Sua posição", on top of a ranking when I'm not in its 20 first.
class MyPositionCard extends StatelessWidget {
  final int position;
  final String text;
  const MyPositionCard({super.key, required this.position, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Text('${position}º',
                style: const TextStyle(
                    fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(L('Your location', 'Tu ubicación'),
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  Text(text, style: TextStyle(color: Colors.grey.shade700)),
                ],
              ),
            ),
          ],
        ),
      );
}
