import 'localization.dart';
import 'package:flutter/material.dart';

import 'app_state.dart' show supabase;
import 'bottom_gap.dart';

// "Denunciar" for content written by another person (group rides, their
// comments, road issues). Backed by `report_content(p_type, p_id, p_reason,
// p_details)` from sql/22_community_features.sql. Reporting the person
// (report_user) and blocking them (block_user) live in moderation.dart.

enum ContentReportReason {
  harassment('Harassment or abuse‖Acoso u ofensa'),
  inappropriate('Inappropriate content‖Contenido inapropiado'),
  spam('Spam or advertising‖Spam o publicidad'),
  fake('False information‖Información falsa'),
  other('Other reason‖Otro motivo');

  final String _label;
  String get label => Lx(_label);
  const ContentReportReason(this._label);
}

class ContentReportApi {
  /// [type]: 'group_ride' | 'group_ride_comment' | 'road_issue'.
  static Future<void> report(String type, String id,
          ContentReportReason reason, String details) =>
      supabase.rpc('report_content', params: {
        'p_type': type,
        'p_id': id,
        'p_reason': reason.name,
        'p_details': details,
      });
}

get contentReportThanks => L('Thank you. An administrator will review it.', 'Gracias. Un administrador lo revisará.');

/// Opens the "Denunciar" sheet for a piece of content. After a successful
/// report shows "Obrigado. Um administrador vai analisar.".
Future<void> showReportContentSheet(
  BuildContext context, {
  required String type,
  required String id,
  String? title,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ReportContentSheet(type: type, id: id, title: title ?? L('Report', 'Denunciar')),
  );
  if (ok == true && context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(contentReportThanks),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }
}

class _ReportContentSheet extends StatefulWidget {
  final String type;
  final String id;
  final String title;
  const _ReportContentSheet(
      {required this.type, required this.id, required this.title});

  @override
  State<_ReportContentSheet> createState() => _ReportContentSheetState();
}

class _ReportContentSheetState extends State<_ReportContentSheet> {
  ContentReportReason _reason = ContentReportReason.inappropriate;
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
      await ContentReportApi.report(
          widget.type, widget.id, _reason, _details.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('report_content error: $e');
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
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
              child: Row(
                children: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(L('Cancel', 'Cancelar'))),
                  Expanded(
                    child: Text(widget.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                  TextButton(
                    onPressed: _sending ? null : _send,
                    child: Text(L('Send', 'Enviar'),
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(L('WHAT HAPPENED?', '¿QUÉ PASÓ?'),
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade600)),
            ),
            RadioGroup<ContentReportReason>(
              groupValue: _reason,
              onChanged: (v) {
                if (v != null) setState(() => _reason = v);
              },
              child: Column(
                children: [
                  for (final r in ContentReportReason.values)
                    RadioListTile<ContentReportReason>(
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
                minLines: 2,
                maxLines: 5,
                maxLength: 500,
                decoration: InputDecoration(
                  hintText: L('Tell us more (optional)', 'Cuéntanos más (opcional)'),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                  L('The report is anonymous. An admin reviews it and may remove the post or ban the account.', 'La denuncia es anónima. Un administrador la revisa y puede eliminar la publicación o banear la cuenta.'),
                  style:
                      TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ),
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
