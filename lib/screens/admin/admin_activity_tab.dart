import '../../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/poi.dart';
import '../../services/app_state.dart';
import 'admin_api.dart';
import 'admin_user_file_screen.dart';

get _kinds => <(String?, String)>[
  (null, L('All', 'Todo')),
  ('signup', L('Accounts', 'Cuentas')),
  ('point', L('Points', 'Puntos')),
  ('photo', L('Photos', 'Fotos')),
  ('ride', L('Rides', 'Paseos')),
  ('friend', L('Friendships', 'Amistades')),
  ('group_ride', L('Groups', 'Grupos')),
  ('comment', L('Comments', 'Comentarios')),
  ('road_issue', L('Issues', 'Problemas')),
  ('check', L('Reviews', 'Evaluaciones')),
  ('report', L('Reports', 'Denuncias')),
];

get _ranges => <(int, String)>[
  (1, '24h'),
  (7, L('7 days', '7 días')),
  (30, L('30 days', '30 días')),
];

String _emoji(String kind) => switch (kind) {
      'signup' => '👋',
      'point' => '📍',
      'photo' => '📷',
      'ride' => '🚲',
      'friend' => '🤝',
      'group_ride' => '👥',
      'comment' => '💬',
      'road_issue' => '⚠️',
      'check' => '✅',
      'report' => '🚩',
      _ => '•',
    };

/// Atividade: every action, newest first. With [userId] it shows only that
/// person ("Ver atividade" on the user file) and rows don't reopen the file.
class AdminActivityList extends StatefulWidget {
  final String? userId;
  const AdminActivityList({super.key, this.userId});

  @override
  State<AdminActivityList> createState() => _AdminActivityListState();
}

class _AdminActivityListState extends State<AdminActivityList> {
  late int _days = widget.userId == null ? 7 : 30;
  String? _kind;
  List<AdminActivityRow>? _rows;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final gen = ++_generation;
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final rows = await AdminApi.activity(
        since: DateTime.now().subtract(Duration(days: _days)),
        kind: _kind,
        userId: widget.userId,
        limit: 300,
      );
      if (mounted && gen == _generation) setState(() => _rows = rows);
    } catch (e) {
      debugPrint('admin_activity error: $e');
      if (mounted && gen == _generation) {
        setState(() => _error = adminErrorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (final r in _ranges)
                ButtonSegment(value: r.$1, label: Text(r.$2)),
            ],
            selected: {_days},
            onSelectionChanged: (s) {
              _days = s.first;
              _load();
            },
          ),
        ),
        AdminChips<String?>(
          options: _kinds,
          selected: _kind,
          onSelected: (k) {
            _kind = k;
            _load();
          },
        ),
        const SizedBox(height: 6),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: rows == null
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (_error != null)
                        AdminEmpty(_error!)
                      else
                        const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                    ],
                  )
                : rows.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          AdminEmpty(L('No activity in this period.', 'Sin actividad en este período.'))
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, i) => _row(rows[i]),
                      ),
          ),
        ),
      ],
    );
  }

  bool _opening = false;

  void _openUser(AdminActivityRow r) {
    if (r.userId == null || widget.userId != null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => AdminUserFileScreen(userId: r.userId!)),
    );
  }

  /// Goes to where it happened: the point or road problem on the map, or the
  /// ride groups. Accounts, rides and friendships open the person's file.
  Future<void> _open(AdminActivityRow r) async {
    if (_opening) return;
    final state = context.read<AppState>();
    if (r.kind == 'group_ride' || r.kind == 'comment') {
      Navigator.of(context).popUntil((route) => route.isFirst);
      state.openGroupRides();
      return;
    }
    if (!const {'point', 'photo', 'check', 'report', 'road_issue'}
        .contains(r.kind)) {
      _openUser(r);
      return;
    }
    _opening = true;
    Map<String, dynamic>? place;
    try {
      place = await AdminApi.activityPlace(r);
    } catch (e) {
      debugPrint('admin_activity_place error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(L('Couldn\'t open the place. Try again.', 'No se pudo abrir el lugar. Inténtalo de nuevo.'))));
      }
      return;
    } finally {
      _opening = false;
    }
    if (!mounted) return;
    if (place == null || place['lat'] == null || place['lng'] == null) {
      _openUser(r); // e.g. a report about a person
      return;
    }
    final lat = adminNum(place['lat']).toDouble();
    final lng = adminNum(place['lng']).toDouble();
    if (r.kind == 'road_issue' || place['deleted'] == true) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      state.requestMapCenter(lat, lng);
      state.requestTab(0);
      if (place['deleted'] == true) {
        state.showToast(L('This point was deleted. It used to be here.', 'Este punto fue eliminado. Estaba aquí.'));
      }
      return;
    }
    final id = place['id'].toString();
    showPointOnMap(
      context,
      state.pois.where((p) => p.id == id).firstOrNull ??
          POI(
            id: id,
            typeRaw: (place['type'] as String?) ?? 'secure_parking',
            lat: lat,
            lng: lng,
            title: (place['title'] as String?) ?? '',
            description: (place['description'] as String?) ?? '',
            authorUsername: r.kind == 'point' ? (r.username ?? '') : '',
            authorId: place['author_id'] as String?,
            status: (place['status'] as String?) ?? 'approved',
          ),
    );
  }

  Widget _row(AdminActivityRow r) {
    return AdminWhiteCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      onTap: () => _open(r),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_emoji(r.kind), style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: r.username ?? '—',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const TextSpan(text: '  '),
                    TextSpan(text: r.title),
                  ]),
                  style: const TextStyle(fontSize: 14),
                ),
                if ((r.detail ?? '').isNotEmpty)
                  Text(r.detail!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(adminAgo(r.at),
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              if (r.userId != null && widget.userId == null)
                IconButton(
                  tooltip: L('View user', 'Ver usuario'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.person_outline, size: 20),
                  onPressed: () => _openUser(r),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
