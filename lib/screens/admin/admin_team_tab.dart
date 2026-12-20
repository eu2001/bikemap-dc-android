import '../../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../moderation.dart' show ProfileAvatar;
import 'admin_api.dart';
import 'admin_user_file_screen.dart';
import 'admin_users_tab.dart';

/// Painel → Moderadores (admin_team). Every moderator sees the list; only the
/// admin can add or remove people (the server checks it too).
class AdminTeamTab extends StatefulWidget {
  const AdminTeamTab({super.key});

  @override
  State<AdminTeamTab> createState() => _AdminTeamTabState();
}

class _AdminTeamTabState extends State<AdminTeamTab> {
  List<Map<String, dynamic>>? _team;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await supabase.rpc('admin_team');
      if (!mounted) return;
      setState(() {
        _team = (r as List).cast<Map<String, dynamic>>();
        _error = null;
      });
    } catch (e) {
      debugPrint('admin_team error: $e');
      if (mounted) setState(() => _error = adminErrorText(e));
    }
  }

  Future<void> _open(String id) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => AdminUserFileScreen(userId: id)));
    _load();
  }

  Future<void> _add() async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          backgroundColor: adminBg,
          appBar: AppBar(
              title: Text(L('Add moderator', 'Agregar moderador')),
              backgroundColor: adminBg),
          body: AdminUsersList(onPick: (u) => Navigator.pop(ctx, u.userId)),
        ),
      ),
    );
    // The person's file has the button, with the confirmation.
    if (id != null && mounted) await _open(id);
  }

  Future<void> _remove(Map<String, dynamic> m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Remove from moderators?', '¿Quitar de los moderadores?')),
        content: Text(
            L('They lose access to the panel and become a regular user again.', 'La persona pierde el acceso al panel y vuelve a ser un usuario común.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(L('Remove', 'Quitar'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase.rpc('set_moderator',
          params: {'p_user': m['user_id'], 'p_on': false});
    } catch (e) {
      debugPrint('set_moderator error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(L('Couldn\'t change it. Try again.', 'No se pudo cambiar. Inténtalo de nuevo.'))));
      }
    }
    await _load();
  }

  String _city(dynamic c) => switch (c) {
        'sp' => 'BikeMap DC',
        'dc' => 'BikeMap DC',
        _ => 'BikeMap SJC',
      };

  @override
  Widget build(BuildContext context) {
    final owner = context.select<AppState, bool>((s) => s.isOwner);
    final team = _team;
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    if (team == null) {
      return _error != null
          ? AdminEmpty(_error!)
          : const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
        children: [
          for (final m in team) ...[
            AdminWhiteCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                onTap: () => _open(m['user_id'].toString()),
                leading: ProfileAvatar(
                    avatarUrl: m['avatar_url'] as String?,
                    assetAvatar: (m['avatar'] as String?) ?? 'bobcat'),
                title: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text((m['username'] as String?) ?? '—',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (m['is_owner'] == true)
                      const AdminBadge('ADMIN')
                    else
                      AdminBadge(L('MODERATOR', 'MODERADOR'), color: Colors.indigo),
                  ],
                ),
                subtitle: Text(
                    '${m['email'] ?? ''}\n${_city(m['city'])}${m['last_sign_in_at'] == null ? '' : ' · ${adminShortDate(adminDate(m['last_sign_in_at']))}'}',
                    style: grey),
                isThreeLine: true,
                trailing: owner && m['is_owner'] != true
                    ? IconButton(
                        tooltip: L('Remove from moderators', 'Quitar de los moderadores'),
                        onPressed: () => _remove(m),
                        icon: const Icon(Icons.remove_moderator_outlined,
                            color: Colors.red))
                    : null,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Text(
                L('Moderators can do everything in the panel. Only the admin adds or removes moderators.', 'Los moderadores pueden hacer todo en el panel. Solo el administrador agrega o quita moderadores.'),
                style: grey),
          ),
          if (owner) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add_moderator_outlined),
              label: Text(L('Add moderator', 'Agregar moderador')),
            ),
          ],
        ],
      ),
    );
  }
}
