import '../../localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../models.dart';
import 'admin_api.dart';
import 'admin_user_file_screen.dart';

get _statuses => <(String?, String)>[
  (null, L('All', 'Todos')),
  ('approved', L('Approved', 'Aprobados')),
  ('pending', L('Pending', 'Pendientes')),
  ('rejected', L('Rejected', 'Rechazados')),
];

get _periods => <(int?, String)>[
  (null, L('Always', 'Siempre')),
  (7, L('7 days', '7 días')),
  (30, L('30 days', '30 días')),
];

const _pageSize = 100;

/// Pontos: every point of the city, any status.
class AdminPointsTab extends StatefulWidget {
  const AdminPointsTab({super.key});

  @override
  State<AdminPointsTab> createState() => _AdminPointsTabState();
}

class _AdminPointsTabState extends State<AdminPointsTab> {
  final _search = TextEditingController();
  Timer? _debounce;
  String? _status;
  String? _type;
  int? _days;
  List<AdminPointRow> _rows = [];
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

  Future<void> _load({required bool reset}) async {
    final gen = ++_generation;
    setState(() {
      _loading = true;
      if (reset) _error = null;
    });
    try {
      final page = await AdminApi.points(
        status: _status,
        type: _type,
        query: _search.text.trim(),
        since: _days == null
            ? null
            : DateTime.now().subtract(Duration(days: _days!)),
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
      debugPrint('admin_points error: $e');
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _error = adminErrorText(e);
      });
    }
  }

  void _openOnMap(AdminPointRow p) {
    final state = context.read<AppState>();
    final poi = state.pois.where((x) => x.id == p.id).firstOrNull ??
        POI(
          id: p.id,
          typeRaw: p.type,
          lat: p.lat,
          lng: p.lng,
          title: p.title,
          description: '',
          authorUsername: p.authorUsername ?? '',
          authorId: p.authorId,
        );
    showPointOnMap(context, poi);
  }

  Future<void> _delete(AdminPointRow p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete this place from the map?', '¿Eliminar este lugar del mapa?')),
        content: Text(
            L('"${p.title}" will be removed for all users. This can\'t be undone.', '"${p.title}" se eliminará para todos los usuarios. No se puede deshacer.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(L('Delete point', 'Eliminar punto')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final state = context.read<AppState>();
    try {
      final poi = state.pois.where((x) => x.id == p.id).firstOrNull ??
          POI(
            id: p.id,
            typeRaw: p.type,
            lat: p.lat,
            lng: p.lng,
            title: p.title,
            description: '',
            authorUsername: p.authorUsername ?? '',
          );
      await state.adminDeletePOI(poi);
      if (mounted) setState(() => _rows.removeWhere((x) => x.id == p.id));
    } catch (e) {
      debugPrint('admin delete point error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(L('❌ Couldn\'t delete the point.', '❌ No se pudo eliminar el punto.'))));
      }
    }
  }

  void _openAuthor(AdminPointRow p) {
    if (p.authorId == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => AdminUserFileScreen(userId: p.authorId!)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final typeLabel = _type == null
        ? L('Type', 'Tipo')
        : (POIType.fromString(_type!)?.label ?? _type!);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: TextField(
            controller: _search,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 350),
                  () => _load(reset: true));
            },
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: L('Search by name, author or code', 'Buscar por nombre, autor o código'),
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
        AdminChips<String?>(
          options: _statuses,
          selected: _status,
          onSelected: (s) {
            setState(() => _status = s);
            _load(reset: true);
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(
            children: [
              PopupMenuButton<String>(
                tooltip: L('Place type', 'Tipo de lugar'),
                onSelected: (v) {
                  setState(() => _type = v.isEmpty ? null : v);
                  _load(reset: true);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: '', child: Text(L('All types', 'Todos los tipos'))),
                  for (final t in POIType.values)
                    PopupMenuItem(
                        value: t.raw, child: Text('${t.emoji}  ${t.label}')),
                ],
                child: Chip(
                  avatar: const Icon(Icons.category_outlined, size: 16),
                  label: Text(typeLabel,
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const Spacer(),
              SegmentedButton<int?>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                    visualDensity: VisualDensity.compact),
                segments: [
                  for (final p in _periods)
                    ButtonSegment(value: p.$1, label: Text(p.$2)),
                ],
                selected: {_days},
                onSelectionChanged: (s) {
                  setState(() => _days = s.first);
                  _load(reset: true);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
              children: [
                if (_error != null && _rows.isEmpty)
                  AdminEmpty(_error!)
                else if (_rows.isEmpty && !_loading)
                  AdminEmpty(L('No points found.', 'No se encontraron puntos.')),
                for (final p in _rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _row(p),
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

  Widget _row(AdminPointRow p) {
    final type = POIType.fromString(p.type);
    final grey = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    return AdminWhiteCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      onTap: () => _openOnMap(p),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(type?.emoji ?? '📍', style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(p.title.isEmpty ? '—' : p.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                    StatusChip(p.status),
                  ],
                ),
                const SizedBox(height: 2),
                GestureDetector(
                  onTap: p.authorId == null ? null : () => _openAuthor(p),
                  child: Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: 'por '),
                      TextSpan(
                        text: p.authorUsername ?? '—',
                        style: TextStyle(
                            color: p.authorId == null
                                ? null
                                : const Color(0xFF1A56DB),
                            fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: ' · ${adminShortDate(p.createdAt)}'),
                    ]),
                    style: grey,
                  ),
                ),
                const SizedBox(height: 2),
                Text('📷${p.photos} ♥${p.favorites} 🚩${p.openReports}',
                    style: TextStyle(
                        fontSize: 12,
                        color: p.openReports > 0 ? Colors.red : null)),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: Colors.grey.shade600),
            onSelected: (v) {
              switch (v) {
                case 'map':
                  _openOnMap(p);
                case 'author':
                  _openAuthor(p);
                case 'delete':
                  _delete(p);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'map', child: Text(L('View on map', 'Ver en el mapa'))),
              if (p.authorId != null)
                PopupMenuItem(value: 'author', child: Text(L('Author profile', 'Ficha del autor'))),
              PopupMenuItem(
                value: 'delete',
                child: Text(L('Delete point', 'Eliminar punto'), style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
