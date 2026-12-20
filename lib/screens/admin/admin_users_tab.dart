import '../../localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../moderation.dart' show ProfileAvatar;
import 'admin_api.dart';
import 'admin_user_file_screen.dart';

get _filters => <(String, String)>[
  ('all', L('All', 'Todos')),
  ('new', L('New', 'Nuevos')),
  ('active', L('Active', 'Activos')),
  ('reported', L('Reported', 'Denunciados')),
  ('banned', L('Banned', 'Baneados')),
  ('admins', L('Team', 'Equipo')),
  ('demo', 'Demo'),
];

get _sorts => <(String, String)>[
  ('newest', L('Newest', 'Más nuevos')),
  ('oldest', L('Oldest', 'Más antiguos')),
  ('az', 'A–Z'),
  ('points', L('Most points', 'Más puntos')),
  ('km', L('Most miles', 'Más millas')),
  ('last_seen', L('Last active', 'Última actividad')),
];

const _pageSize = 50;

/// Usuários tab. With [onPick] set, tapping a row returns the user instead of
/// opening their file (used by "Mensagens" → +).
class AdminUsersList extends StatefulWidget {
  final ValueChanged<AdminUserRow>? onPick;
  final String initialFilter;
  const AdminUsersList({super.key, this.onPick, this.initialFilter = 'all'});

  @override
  State<AdminUsersList> createState() => AdminUsersListState();
}

class AdminUsersListState extends State<AdminUsersList> {
  final _search = TextEditingController();
  Timer? _debounce;
  late String _filter = widget.initialFilter;
  String _sort = 'newest';
  List<AdminUserRow> _rows = [];
  bool _loading = true;
  bool _hasMore = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Lets the panel jump here with a filter (e.g. "Denunciados").
  void setFilter(String f) {
    if (f == _filter) return;
    setState(() => _filter = f);
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    final gen = ++_generation;
    setState(() {
      _loading = true;
      if (reset) _error = null;
    });
    try {
      final page = await AdminApi.users(
        query: _search.text.trim(),
        filter: _filter,
        sort: _sort,
        limit: _pageSize,
        offset: reset ? 0 : _rows.length,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _rows = reset ? page : [..._rows, ...page];
        _hasMore = page.length == _pageSize;
        _loading = false;
      });
    } catch (e) {
      debugPrint('admin_users error: $e');
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _error = adminErrorText(e);
      });
    }
  }

  void _onQuery(String _) {
    _debounce?.cancel();
    _debounce = Timer(
        const Duration(milliseconds: 350), () => _load(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    final sortLabel = _sorts.firstWhere((s) => s.$1 == _sort).$2;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: _onQuery,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: L('Search by name or email', 'Buscar por nombre o correo'),
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: L('Sort', 'Ordenar'),
                initialValue: _sort,
                onSelected: (v) {
                  setState(() => _sort = v);
                  _load(reset: true);
                },
                itemBuilder: (_) => [
                  for (final s in _sorts)
                    PopupMenuItem(value: s.$1, child: Text(s.$2)),
                ],
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sort, size: 18),
                      const SizedBox(width: 4),
                      Text(sortLabel, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        AdminChips<String>(
          options: _filters,
          selected: _filter,
          onSelected: (f) {
            setState(() => _filter = f);
            _load(reset: true);
          },
        ),
        const SizedBox(height: 6),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              children: [
                if (_error != null && _rows.isEmpty)
                  AdminEmpty(_error!)
                else if (_rows.isEmpty && !_loading)
                  AdminEmpty(L('No users found.', 'No se encontraron usuarios.')),
                for (final u in _rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AdminUserTile(
                      user: u,
                      onTap: () {
                        if (widget.onPick != null) {
                          widget.onPick!(u);
                        } else {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    AdminUserFileScreen(userId: u.userId)),
                          );
                        }
                      },
                    ),
                  ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_hasMore)
                  Center(
                    child: TextButton(
                      onPressed: () => _load(reset: false),
                      child: Text(L('Load more', 'Cargar más')),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class AdminUserTile extends StatelessWidget {
  final AdminUserRow user;
  final VoidCallback onTap;
  const AdminUserTile({super.key, required this.user, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final u = user;
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    return AdminWhiteCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProfileAvatar(
              avatarUrl: u.avatarUrl,
              assetAvatar: u.avatar ?? 'bobcat',
              size: 44),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 2,
                  children: [
                    Text(u.username ?? '—',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    if (u.isAdmin)
                      u.isOwner
                          ? const AdminBadge('ADMIN')
                          : AdminBadge(L('MODERATOR', 'MODERADOR'), color: Colors.indigo),
                    if (u.isBanned) const AdminBadge('BANIDO', color: Colors.red),
                    if (u.isDemo) const AdminBadge('DEMO', color: Colors.grey),
                    if (u.openReports > 0)
                      AdminBadge(
                          L('${u.openReports} report${u.openReports == 1 ? '' : 's'}', '${u.openReports} denuncia${u.openReports == 1 ? '' : 's'}'),
                          color: Colors.red),
                  ],
                ),
                if ((u.email ?? '').isNotEmpty)
                  Text(u.email!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: grey),
                const SizedBox(height: 2),
                Text(
                  L('Joined ${adminShortDate(u.createdAt)} · Last sign-in ${u.lastSignInAt == null ? 'never' : '${adminAgo(u.lastSignInAt)} ago'}', 'Se unió ${adminShortDate(u.createdAt)} · Último acceso ${u.lastSignInAt == null ? 'nunca' : 'hace ${adminAgo(u.lastSignInAt)}'}'),
                  style: grey,
                ),
                const SizedBox(height: 2),
                Text(
                  L('📍${u.points} · 📷${u.photos} · 🚲${u.rides} rides · ${adminKm(u.km)} mi · 👥${u.friends}', '📍${u.points} · 📷${u.photos} · 🚲${u.rides} paseos · ${adminKm(u.km)} mi · 👥${u.friends}'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Mensagens" → +: choose who to write to.
class AdminUserPickerScreen extends StatelessWidget {
  const AdminUserPickerScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: adminBg,
        appBar: AppBar(
          title: Text(L('Choose user', 'Elegir usuario')),
          backgroundColor: adminBg,
        ),
        body: AdminUsersList(onPick: (u) => Navigator.pop(context, u)),
      );
}
