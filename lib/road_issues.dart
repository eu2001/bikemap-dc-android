import 'localization.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'content_report.dart';
import 'moderation.dart' show confirmBlockUser, showReportUserSheet;
import 'bottom_gap.dart';

// "Problemas na ciclovia": short-lived warnings (buraco, obra, carro parado…)
// that disappear by themselves. RPCs report_road_issue / road_issues_active /
// vote_road_issue (sql/22_community_features.sql).

const roadIssueLayerKey = 'road_issues';
const roadIssueOrange = Color(0xFFF97316);

enum RoadIssueKind {
  buraco('Pothole‖Bache', '🕳️'),
  obra('Construction‖Obra', '🚧'),
  carro('Car in bike lane‖Auto en la ciclovía', '🚗'),
  alagamento('Flooding‖Inundación', '🌊'),
  vidro('Glass or debris‖Vidrio o escombros', '🔨'),
  outro('Other problem‖Otro problema', '⚠️');

  final String _label;
  String get label => Lx(_label);
  final String emoji;
  const RoadIssueKind(this._label, this.emoji);

  static RoadIssueKind fromString(String? s) =>
      values.where((k) => k.name == s).firstOrNull ?? RoadIssueKind.outro;
}

class RoadIssue {
  final String id;
  final RoadIssueKind kind;
  final double lat;
  final double lng;
  final String? note;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final bool isMine;
  final String? username;
  final String? authorId;
  final int stillThereVotes;
  final bool? myVote;

  const RoadIssue({
    required this.id,
    required this.kind,
    required this.lat,
    required this.lng,
    this.note,
    this.createdAt,
    this.expiresAt,
    this.isMine = false,
    this.username,
    this.authorId,
    this.stillThereVotes = 0,
    this.myVote,
  });

  LatLng get latLng => LatLng(lat, lng);

  factory RoadIssue.fromJson(Map<String, dynamic> j) {
    DateTime? d(String k) =>
        j[k] is String ? DateTime.tryParse(j[k] as String)?.toLocal() : null;
    return RoadIssue(
      id: j['id'].toString(),
      kind: RoadIssueKind.fromString(j['kind'] as String?),
      lat: (j['lat'] as num).toDouble(),
      lng: (j['lng'] as num).toDouble(),
      note: j['note'] as String?,
      createdAt: d('created_at'),
      expiresAt: d('expires_at'),
      isMine: j['is_mine'] as bool? ?? false,
      username: j['username'] as String?,
      authorId: j['author_id']?.toString(),
      stillThereVotes: (j['still_there_votes'] as num?)?.toInt() ?? 0,
      myVote: j['my_vote'] as bool?,
    );
  }
}

class RoadIssuesApi {
  static Future<List<RoadIssue>> active() async {
    final rows = await supabase.rpc('road_issues_active');
    return (rows as List)
        .map((r) => RoadIssue.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  static Future<void> report(
          RoadIssueKind kind, double lat, double lng, String note) =>
      supabase.rpc('report_road_issue', params: {
        'p_kind': kind.name,
        'p_lat': lat,
        'p_lng': lng,
        'p_note': note,
      });

  static Future<void> vote(String id, bool stillThere) =>
      supabase.rpc('vote_road_issue',
          params: {'p_id': id, 'p_still_there': stillThere});
}

// ── Map marker ────────────────────────────────────────────────────────────────

/// Small round marker with the kind's emoji and an orange ring.
class RoadIssueMarkerIcon extends StatelessWidget {
  final RoadIssue issue;
  final VoidCallback onTap;
  const RoadIssueMarkerIcon(
      {super.key, required this.issue, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: issue.kind.label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: roadIssueOrange, width: 2.5),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 3),
            ],
          ),
          child: Center(
            child: Text(issue.kind.emoji, style: const TextStyle(fontSize: 13)),
          ),
        ),
      ),
    );
  }
}

// ── "Problema na ciclovia" form ───────────────────────────────────────────────

/// Pops with true after the issue was sent.
class RoadIssueFormSheet extends StatefulWidget {
  final LatLng location;
  const RoadIssueFormSheet({super.key, required this.location});

  @override
  State<RoadIssueFormSheet> createState() => _RoadIssueFormSheetState();
}

class _RoadIssueFormSheetState extends State<RoadIssueFormSheet> {
  RoadIssueKind? _kind;
  final _note = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final kind = _kind;
    if (kind == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final state = context.read<AppState>();
    try {
      await RoadIssuesApi.report(kind, widget.location.latitude,
          widget.location.longitude, _note.text.trim());
      state.showToast(L('Thanks! Other cyclists will see the alert.', '¡Gracias! Otros ciclistas verán el aviso.'));
      state.fetchRoadIssues();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('report_road_issue error: $e');
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e.toString().contains('too_many')
              ? L('You\'ve sent a lot of reports today. Try again tomorrow.', 'Ya enviaste muchos avisos hoy. Inténtalo mañana.')
              : L('Couldn\'t send. Try again.', 'No se pudo enviar. Inténtalo de nuevo.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(L('Bike lane issue', 'Problema en la ciclovía'),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(L('Disappears on its own after a few days', 'Desaparece solo después de unos días'),
                  style: TextStyle(fontSize: 13, color: Colors.black54)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final k in RoadIssueKind.values)
                    ChoiceChip(
                      label: Text('${k.emoji} ${k.label}'),
                      selected: _kind == k,
                      selectedColor: roadIssueOrange.withValues(alpha: 0.2),
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _note,
                maxLength: 140,
                maxLines: 2,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: L('Details (optional)', 'Detalles (opcional)'),
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 4),
                Text(_error!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: _kind == null || _sending ? null : _send,
                  style: FilledButton.styleFrom(
                    backgroundColor: roadIssueOrange,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.5, color: Colors.white))
                      : Text(L('Report', 'Avisar'),
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Detail sheet (tap a marker) ───────────────────────────────────────────────

Future<void> showRoadIssueSheet(BuildContext context, RoadIssue issue) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _RoadIssueSheet(issue: issue),
  );
}

String _agoText(DateTime? t) {
  if (t == null) return '';
  final diff = DateTime.now().difference(t);
  if (diff.inHours < 1) return L('less than 1 hour ago', 'hace menos de 1 hora');
  if (diff.inHours < 24) {
    final h = diff.inHours;
    return L('$h ${h == 1 ? 'hour' : 'hours'} ago', 'hace $h ${h == 1 ? 'hora' : 'horas'}');
  }
  final d = diff.inDays;
  return L('$d ${d == 1 ? 'day' : 'days'} ago', 'hace $d ${d == 1 ? 'día' : 'días'}');
}

enum _IssueMenu { report, reportUser, block, delete }

class _RoadIssueSheet extends StatefulWidget {
  final RoadIssue issue;
  const _RoadIssueSheet({required this.issue});

  @override
  State<_RoadIssueSheet> createState() => _RoadIssueSheetState();
}

class _RoadIssueSheetState extends State<_RoadIssueSheet> {
  bool _sending = false;

  Future<void> _vote(bool stillThere) async {
    final state = context.read<AppState>();
    setState(() => _sending = true);
    try {
      await RoadIssuesApi.vote(widget.issue.id, stillThere);
      state.showToast(stillThere
          ? L('Thanks for confirming!', '¡Gracias por confirmar!')
          : L('Thanks! Resolved alerts disappear from the map.', '¡Gracias! Los avisos resueltos desaparecen del mapa.'));
      await state.fetchRoadIssues();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('vote_road_issue error: $e');
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            content: Text(L('Couldn\'t send. Try again.', 'No se pudo enviar. Inténtalo de nuevo.'))));
      }
    }
  }

  /// Admin: removes the warning for everyone (admin_resolve_content).
  Future<void> _adminDelete() async {
    final issue = widget.issue;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete this alert?', '¿Eliminar este aviso?')),
        content: issue.isMine
            ? null
            : Text(L('You\'re deleting as an administrator.', 'Estás eliminando como administrador.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(L('Delete', 'Eliminar')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final state = context.read<AppState>();
    try {
      await supabase.rpc('admin_resolve_content', params: {
        'p_type': 'road_issue',
        'p_id': issue.id,
        'p_action': 'remove',
      });
      state.roadIssues.removeWhere((i) => i.id == issue.id);
      state.showToast(L('🗑️ Alert deleted.', '🗑️ Aviso eliminado.'));
      if (mounted) Navigator.pop(context);
      await state.fetchRoadIssues();
    } catch (e) {
      debugPrint('admin_resolve_content error: $e');
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            content: Text(L('Couldn\'t delete. Try again.', 'No se pudo eliminar. Inténtalo de nuevo.'))));
      }
    }
  }

  Future<void> _onMenu(_IssueMenu action) async {
    final issue = widget.issue;
    if (action == _IssueMenu.delete) {
      await _adminDelete();
      return;
    }
    if (action == _IssueMenu.report) {
      await showReportContentSheet(context,
          type: 'road_issue', id: issue.id, title: L('Report alert', 'Denunciar aviso'));
      return;
    }
    final name = issue.username;
    final id = issue.authorId;
    if (id == null || name == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(L('Couldn\'t find this user.', 'No se pudo encontrar a este usuario.')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      return;
    }
    if (action == _IssueMenu.reportUser) {
      await showReportUserSheet(context, userId: id, username: name);
    } else {
      final state = context.read<AppState>();
      await confirmBlockUser(context,
          userId: id, username: name, onBlocked: state.fetchRoadIssues);
    }
  }

  @override
  Widget build(BuildContext context) {
    final issue = widget.issue;
    final loggedIn = context.select<AppState, bool>((s) => s.isLoggedIn);
    final isAdmin = context.select<AppState, bool>((s) => s.isAdmin);
    final votes = issue.stillThereVotes;
    final by = issue.username == null ? '' : L(' by ${issue.username}', ' por ${issue.username}');

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 8, 8, 20 + bottomGap(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: roadIssueOrange.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(color: roadIssueOrange, width: 2),
                ),
                alignment: Alignment.center,
                child: Text(issue.kind.emoji,
                    style: const TextStyle(fontSize: 22)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(issue.kind.label,
                    style: const TextStyle(
                        fontSize: 19, fontWeight: FontWeight.bold)),
              ),
              if (loggedIn && (!issue.isMine || isAdmin))
                PopupMenuButton<_IssueMenu>(
                  icon: Icon(Icons.more_horiz, color: Colors.grey.shade700),
                  tooltip: L('More options', 'Más opciones'),
                  onSelected: _onMenu,
                  itemBuilder: (_) => [
                    if (isAdmin)
                      PopupMenuItem(
                        value: _IssueMenu.delete,
                        child: ListTile(
                          leading: Icon(Icons.delete_outline, color: Colors.red),
                          title: Text(L('Delete alert', 'Eliminar aviso'),
                              style: TextStyle(color: Colors.red)),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    if (!issue.isMine) ...[
                    PopupMenuItem(
                      value: _IssueMenu.report,
                      child: ListTile(
                        leading: Icon(Icons.flag_outlined),
                        title: Text(L('Report', 'Denunciar')),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: _IssueMenu.reportUser,
                      child: ListTile(
                        leading: Icon(Icons.report_outlined),
                        title: Text(L('Report user', 'Denunciar usuario')),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: _IssueMenu.block,
                      child: ListTile(
                        leading: Icon(Icons.block, color: Colors.red),
                        title: Text(L('Block user', 'Bloquear usuario'),
                            style: TextStyle(color: Colors.red)),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    ],
                  ],
                ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: L('Close', 'Cerrar'),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if ((issue.note ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(issue.note!.trim(),
                      style: const TextStyle(fontSize: 15)),
                ],
                const SizedBox(height: 10),
                Text(L('Reported ${_agoText(issue.createdAt)}$by', 'Avisado ${_agoText(issue.createdAt)}$by'),
                    style:
                        const TextStyle(fontSize: 13, color: Colors.black54)),
                if (votes > 0) ...[
                  const SizedBox(height: 2),
                  Text(
                      L('Confirmed by $votes ${votes == 1 ? 'person' : 'people'}', 'Confirmado por $votes ${votes == 1 ? 'persona' : 'personas'}'),
                      style: const TextStyle(
                          fontSize: 13, color: Colors.black54)),
                ],
                const SizedBox(height: 16),
                if (!loggedIn)
                  Text(L('Sign in to confirm the alert.', 'Inicia sesión para confirmar el aviso.'),
                      style: TextStyle(fontSize: 13, color: Colors.black54))
                else
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _sending ? null : () => _vote(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: issue.myVote == true
                                ? roadIssueOrange
                                : roadIssueOrange.withValues(alpha: 0.85),
                            minimumSize: const Size.fromHeight(46),
                          ),
                          child: Text(
                              issue.myVote == true
                                  ? L('Still there ✓', 'Sigue ahí ✓')
                                  : L('Still there', 'Sigue ahí'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _sending ? null : () => _vote(false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF15803D),
                            minimumSize: const Size.fromHeight(46),
                          ),
                          child: Text(
                              issue.myVote == false
                                  ? L('Already fixed ✓', 'Ya se resolvió ✓')
                                  : L('Already fixed', 'Ya se resolvió'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
