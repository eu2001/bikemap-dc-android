import '../../localization.dart';
import 'package:flutter/material.dart';

import '../../moderation.dart' show AdminUsersScreen;
import '../../widgets/point_community.dart' show AdminReportsScreen;
import 'admin_api.dart';
import 'admin_messages_tab.dart';
import 'admin_user_file_screen.dart';

/// Denúncias: "Usuários" (existing screen) · "Pontos e fotos" (existing
/// screen) · "Conteúdo" (group rides, comments, road issues).
class AdminReportsTab extends StatefulWidget {
  final int initialSegment;
  const AdminReportsTab({super.key, this.initialSegment = 0});

  @override
  State<AdminReportsTab> createState() => AdminReportsTabState();
}

class AdminReportsTabState extends State<AdminReportsTab> {
  late int _segment = widget.initialSegment;

  void showSegment(int s) => setState(() => _segment = s);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 0, label: Text(L('Users', 'Usuarios'))),
                ButtonSegment(value: 1, label: Text(L('Points and photos', 'Puntos y fotos'))),
                ButtonSegment(value: 2, label: Text(L('Content', 'Contenido'))),
              ],
              selected: {_segment},
              onSelectionChanged: (s) => setState(() => _segment = s.first),
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _segment,
            children: const [
              AdminUsersScreen(embedded: true),
              AdminReportsScreen(embedded: true),
              _ContentReports(),
            ],
          ),
        ),
      ],
    );
  }
}

class _ContentReports extends StatefulWidget {
  const _ContentReports();

  @override
  State<_ContentReports> createState() => _ContentReportsState();
}

class _ContentReportsState extends State<_ContentReports> {
  bool _open = true;
  List<AdminContentReport>? _rows;
  String? _error;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await AdminApi.contentReports(open: _open);
      if (mounted) {
        setState(() {
          _rows = rows;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('admin_content_reports error: $e');
      if (mounted) setState(() => _error = adminErrorText(e));
    }
  }

  Future<void> _resolve(AdminContentReport r, String action) async {
    if (action == 'remove') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(L('Delete this content?', '¿Eliminar este contenido?')),
          content: Text(
              L('It will be removed for all users. This can\'t be undone.', 'Se eliminará para todos los usuarios. No se puede deshacer.')),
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
      if (ok != true) return;
    }
    setState(() => _busy = r.contentId);
    try {
      await AdminApi.resolveContent(r.contentType, r.contentId, action);
      await _load();
    } catch (e) {
      debugPrint('admin_resolve_content error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(L('❌ Couldn\'t finish.', '❌ No se pudo completar.'))));
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                ButtonSegment(value: true, label: Text(L('Open', 'Abiertas'))),
                ButtonSegment(value: false, label: Text(L('All', 'Todas'))),
              ],
              selected: {_open},
              onSelectionChanged: (s) {
                setState(() {
                  _open = s.first;
                  _rows = null;
                });
                _load();
              },
            ),
          ),
          const SizedBox(height: 8),
          if (rows == null && _error == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (rows == null)
            AdminEmpty(_error!)
          else if (rows.isEmpty)
            AdminEmpty(L('No content reports.', 'No hay denuncias de contenido.'))
          else
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _card(r),
              ),
        ],
      ),
    );
  }

  Widget _card(AdminContentReport r) {
    final disabled = _busy != null;
    final busy = _busy == r.contentId;
    return AdminWhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(r.typeLabel,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, color: adminPurple)),
              if (r.isHidden)
                AdminBadge(L('Automatically hidden', 'Oculto automáticamente'),
                    color: Colors.red),
              if (r.resolved) AdminBadge(L('Resolved', 'Resuelta'), color: Colors.green),
              const Spacer(),
              Text(adminAgo(r.lastReportAt),
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
              border: Border(
                  left: BorderSide(color: Colors.grey.shade400, width: 3)),
            ),
            child: Text('“${r.contentText}”',
                style: const TextStyle(
                    fontSize: 14, fontStyle: FontStyle.italic)),
          ),
          const SizedBox(height: 6),
          Text(
            L('${r.reports} report${r.reports == 1 ? '' : 's'}: ${_reasons(r.reasons)}', '${r.reports} denuncia${r.reports == 1 ? '' : 's'}: ${_reasons(r.reasons)}'),
            style: const TextStyle(fontSize: 13, color: Colors.orange),
          ),
          const SizedBox(height: 2),
          GestureDetector(
            onTap: r.authorId == null
                ? null
                : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              AdminUserFileScreen(userId: r.authorId!)),
                    ),
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: 'Autor: ',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              TextSpan(
                  text: r.authorUsername ?? '—',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A56DB))),
            ])),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                onPressed: disabled ? null : () => _resolve(r, 'dismiss'),
                child: Text(L('Keep', 'Mantener')),
              ),
              OutlinedButton(
                onPressed: disabled ? null : () => _resolve(r, 'hide'),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.orange),
                child: Text(L('Hide', 'Ocultar')),
              ),
              FilledButton(
                onPressed: disabled ? null : () => _resolve(r, 'remove'),
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                child: Text(L('Delete', 'Eliminar')),
              ),
              if (r.authorId != null)
                TextButton.icon(
                  onPressed: () => openAdminChat(context,
                      userId: r.authorId!,
                      username: r.authorUsername,
                      contextText:
                          '${r.typeLabel}: ${_short(r.contentText)}'),
                  icon: const Icon(Icons.mail_outline, size: 18),
                  label: Text(L('Message to author', 'Mensaje al autor')),
                ),
              if (busy)
                const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
        ],
      ),
    );
  }

  static String _short(String s) {
    final line = s.split('\n').first;
    return line.length > 60 ? '${line.substring(0, 60)}…' : line;
  }

  static String _reasons(String raw) => raw
      .split(',')
      .map((e) => switch (e.trim()) {
            'harassment' => L('Harassment or abuse', 'Acoso u ofensa'),
            'inappropriate' => L('Inappropriate content', 'Contenido inapropiado'),
            'spam' => L('Spam or advertising', 'Spam o publicidad'),
            'fake' => L('False information', 'Información falsa'),
            'other' => L('Other reason', 'Otro motivo'),
            final x => x,
          })
      .join(', ');
}
