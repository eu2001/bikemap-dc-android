import '../../localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../admin_screen.dart';
import 'admin_activity_tab.dart';
import 'admin_api.dart';
import 'admin_messages_tab.dart';
import 'admin_points_tab.dart';
import 'admin_reports_tab.dart';
import 'admin_team_tab.dart';
import 'admin_trends_card.dart';
import 'admin_users_tab.dart';

/// "Painel do Administrador": Resumo · Usuários · Atividade · Pontos ·
/// Denúncias · Mensagens · Moderadores. Opened from the admin entry in Perfil.
class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

const _tabUsers = 1, _tabPoints = 3, _tabReports = 4, _tabMessages = 5;

class _AdminPanelScreenState extends State<AdminPanelScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 7, vsync: this);
  final _usersKey = GlobalKey<AdminUsersListState>();
  final _reportsKey = GlobalKey<AdminReportsTabState>();
  final _summaryKey = GlobalKey<_SummaryTabState>();
  String _usersFilter = 'all';
  int _reportsSegment = 0;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _goUsers(String filter) {
    _usersFilter = filter;
    _usersKey.currentState?.setFilter(filter);
    _tabs.animateTo(_tabUsers);
  }

  void _goReports(int segment) {
    _reportsSegment = segment;
    _reportsKey.currentState?.showSegment(segment);
    _tabs.animateTo(_tabReports);
  }

  Future<void> _openPending() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AdminScreen()),
    );
    if (!mounted) return;
    context.read<AppState>().refreshPendingCount();
    _summaryKey.currentState?.load();
  }

  void _onTile(String key) {
    switch (key) {
      case 'points_pending':
        _openPending();
      case 'user_reports_open':
        _goReports(0);
      case 'point_reports_open':
        _goReports(1);
      case 'content_reports_open':
        _goReports(2);
      case 'messages_unread':
        _tabs.animateTo(_tabMessages);
      case 'users':
        _goUsers('all');
      case 'users_new_7d' || 'users_new_30d':
        _goUsers('new');
      case 'users_active_7d':
        _goUsers('active');
      case 'banned':
        _goUsers('banned');
      case 'points' || 'points_new_7d' || 'photos_7d':
        _tabs.animateTo(_tabPoints);
      case 'crashes_last_month' || 'thefts_last_month' || 'friendships':
        break; // just numbers
      default:
        _tabs.animateTo(2); // Atividade
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: adminBg,
      appBar: AppBar(
        title: Text(L('Admin panel', 'Panel de administrador')),
        backgroundColor: adminBg,
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: L('Summary', 'Resumen')),
            Tab(text: L('Users', 'Usuarios')),
            Tab(text: L('Activity', 'Actividad')),
            Tab(text: L('Points', 'Puntos')),
            Tab(text: L('Reports', 'Denuncias')),
            Tab(text: L('Messages', 'Mensajes')),
            Tab(text: L('Moderators', 'Moderadores')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _SummaryTab(key: _summaryKey, onTile: _onTile),
          AdminUsersList(key: _usersKey, initialFilter: _usersFilter),
          const AdminActivityList(),
          const AdminPointsTab(),
          AdminReportsTab(key: _reportsKey, initialSegment: _reportsSegment),
          const AdminInboxTab(),
          const AdminTeamTab(),
        ],
      ),
    );
  }
}

// ── Resumo ────────────────────────────────────────────────────────────────────

/// (key, label, needs action when > 0)
get _tiles => <(String, String, bool)>[
  ('users', L('Users', 'Usuarios'), false),
  ('users_new_7d', L('New (7 days)', 'Nuevos (7 días)'), false),
  ('users_active_7d', L('Active (7 days)', 'Activos (7 días)'), false),
  ('points', L('Points on the map', 'Puntos en el mapa'), false),
  ('points_new_7d', L('New points (7 days)', 'Puntos nuevos (7 días)'), false),
  ('rides_7d', L('Rides (7 days)', 'Paseos (7 días)'), false),
  ('crashes_last_month', L('Crashes', 'Accidentes'), false),
  ('thefts_last_month', L('Bike thefts', 'Robos de bicis'), false),
  ('friendships', L('User connections', 'Conexiones entre usuarios'), false),
];

/// Month of the official numbers: " (nov)" for "2026-11-01".
String _monthSuffix(dynamic month) {
  final d = DateTime.tryParse('$month');
  if (d == null) return '';
  return ' (${DateFormat('MMM', appLocale).format(d).replaceAll('.', '')})';
}

class _SummaryTab extends StatefulWidget {
  final ValueChanged<String> onTile;
  const _SummaryTab({super.key, required this.onTile});

  @override
  State<_SummaryTab> createState() => _SummaryTabState();
}

class _SummaryTabState extends State<_SummaryTab>
    with AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _data;
  String? _error;
  final _trendsKey = GlobalKey<AdminTrendsCardState>();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final d = await AdminApi.dashboard();
      if (mounted) {
        setState(() {
          _data = d;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('admin_dashboard error: $e');
      if (mounted) setState(() => _error = adminErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final d = _data;
    return RefreshIndicator(
      onRefresh: () => Future.wait([
        load(),
        if (_trendsKey.currentState != null) _trendsKey.currentState!.load(),
      ]),
      child: d == null
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                if (_error != null)
                  AdminEmpty(_error!)
                else
                  const Padding(
                    padding: EdgeInsets.all(60),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            )
          : CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (context.watch<AppState>().pendingCount > 0)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: Colors.orange.shade800,
                            minimumSize: const Size.fromHeight(48)),
                        onPressed: () => widget.onTile('points_pending'),
                        icon: const Icon(Icons.verified_outlined),
                        label: Text(L('Awaiting approval (${context.watch<AppState>().pendingCount})', 'Pendientes de aprobación (${context.watch<AppState>().pendingCount})')),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        // 3 tiles per row → 3 rows of 3.
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisExtent: 104,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                        ),
                    itemCount: _tiles.length,
                    itemBuilder: (_, i) {
                      final (key, label, action) = _tiles[i];
                      final value = adminNum(d[key]);
                      final highlight = action && value > 0;
                      return Material(
                        color: highlight ? Colors.orange : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => widget.onTile(key),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  label +
                                      (key == 'crashes_last_month'
                                          ? _monthSuffix(d['crashes_month'])
                                          : key == 'thefts_last_month'
                                          ? _monthSuffix(d['thefts_month'])
                                          : ''),
                                  maxLines: 2,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: highlight
                                        ? Colors.white
                                        : Colors.grey.shade700,
                                  ),
                                ),
                                Text(
                                  NumberFormat.decimalPattern('pt_BR').format(value.round()),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    color: highlight
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.all(12),
                  sliver: SliverToBoxAdapter(
                    child: AdminTrendsCard(key: _trendsKey),
                  ),
                ),
              ],
            ),
    );
  }
}
