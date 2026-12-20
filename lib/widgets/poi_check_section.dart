import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../bottom_gap.dart';

// "Como está este bicicletário?" — quick crowd check of a paraciclo /
// bike_sharing point. RPCs poi_check_summary / check_poi
// (sql/22_community_features.sql).

class PoiCheckSummary {
  final int checks;
  final int safeYes, safeNo;
  final int coveredYes, coveredNo;
  final int spaceYes, spaceNo;
  final DateTime? lastCheck;
  final DateTime? myLast;

  const PoiCheckSummary({
    this.checks = 0,
    this.safeYes = 0,
    this.safeNo = 0,
    this.coveredYes = 0,
    this.coveredNo = 0,
    this.spaceYes = 0,
    this.spaceNo = 0,
    this.lastCheck,
    this.myLast,
  });

  factory PoiCheckSummary.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    DateTime? d(String k) =>
        j[k] is String ? DateTime.tryParse(j[k] as String)?.toLocal() : null;
    return PoiCheckSummary(
      checks: n('checks'),
      safeYes: n('safe_yes'),
      safeNo: n('safe_no'),
      coveredYes: n('covered_yes'),
      coveredNo: n('covered_no'),
      spaceYes: n('space_yes'),
      spaceNo: n('space_no'),
      lastCheck: d('last_check'),
      myLast: d('my_last'),
    );
  }
}

class PoiCheckApi {
  static Future<PoiCheckSummary> summary(String poiId) async {
    final rows = await supabase.rpc('poi_check_summary', params: {'p_poi': poiId});
    if (rows is List && rows.isNotEmpty) {
      return PoiCheckSummary.fromJson(rows.first as Map<String, dynamic>);
    }
    if (rows is Map<String, dynamic>) return PoiCheckSummary.fromJson(rows);
    return const PoiCheckSummary();
  }

  /// null = "Não sei".
  static Future<void> check(
          String poiId, bool? safe, bool? covered, bool? space) =>
      supabase.rpc('check_poi', params: {
        'p_poi': poiId,
        'p_safe': safe,
        'p_covered': covered,
        'p_space': space,
      });
}

/// Only bicicletários (paraciclo) and bike sharing stations get the check.
bool poiSupportsCheck(POI poi) =>
    poi.poiType == POIType.secure_parking; // bike-share stations can't be rated

class PoiCheckSection extends StatefulWidget {
  final POI poi;
  const PoiCheckSection({super.key, required this.poi});

  @override
  State<PoiCheckSection> createState() => _PoiCheckSectionState();
}

class _PoiCheckSectionState extends State<PoiCheckSection> {
  PoiCheckSummary? _summary;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await PoiCheckApi.summary(widget.poi.id);
      if (mounted) setState(() { _summary = s; _failed = false; });
    } catch (e) {
      debugPrint('poi_check_summary error: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _rate() async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      state.showToast(L('Sign in to rate.', 'Inicia sesión para calificar.'));
      return;
    }
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PoiCheckSheet(poiId: widget.poi.id),
    );
    if (sent == true) {
      state.showToast(L('Thanks for rating!', '¡Gracias por calificar!'));
      _load();
    }
  }

  static String _percent(int yes, int no) {
    final total = yes + no;
    if (total == 0) return '—';
    return '${(yes * 100 / total).round()}%';
  }

  static String _majority(int yes, int no) {
    if (yes + no == 0) return '—';
    return yes >= no ? L('Yes', 'Sí') : 'No';
  }

  static String _ago(DateTime t) {
    final days = DateTime.now().difference(t).inDays;
    if (days <= 0) return L('today', 'hoy');
    return L('$days ${days == 1 ? 'day' : 'days'} ago', 'hace $days ${days == 1 ? 'día' : 'días'}');
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
                child: Text(label,
                    style: const TextStyle(fontSize: 14, color: Colors.black87))),
            Text(value,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L('How is this bike rack?', '¿Cómo está este biciestacionamiento?'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (s == null && !_failed)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (s == null || s.checks == 0)
            Text(L('No ratings yet.', 'Aún sin calificaciones.'),
                style: TextStyle(fontSize: 14, color: Colors.black54))
          else ...[
            _row(L('🔒 Secure', '🔒 Seguro'), _percent(s.safeYes, s.safeNo)),
            _row(L('☂️ Covered', '☂️ Techado'), _majority(s.coveredYes, s.coveredNo)),
            _row(L('🅿️ Usually has space', '🅿️ Suele haber lugar'), _percent(s.spaceYes, s.spaceNo)),
            if (s.lastCheck != null) ...[
              const SizedBox(height: 4),
              Text(
                  L('Last confirmed: ${_ago(s.lastCheck!)} (by ${s.checks} ${s.checks == 1 ? 'person' : 'people'})', 'Última confirmación: ${_ago(s.lastCheck!)} (por ${s.checks} ${s.checks == 1 ? 'persona' : 'personas'})'),
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ],
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _rate,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: const Color(0xFF1D4ED8),
              ),
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: Text(L('Rate now', 'Calificar ahora'),
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Avaliar bicicletário": three Sim / Não / Não sei questions.
class _PoiCheckSheet extends StatefulWidget {
  final String poiId;
  const _PoiCheckSheet({required this.poiId});

  @override
  State<_PoiCheckSheet> createState() => _PoiCheckSheetState();
}

enum _Answer { yes, no, unknown }

class _PoiCheckSheetState extends State<_PoiCheckSheet> {
  _Answer _safe = _Answer.unknown;
  _Answer _covered = _Answer.unknown;
  _Answer _space = _Answer.unknown;
  bool _sending = false;
  String? _error;

  static bool? _value(_Answer a) => switch (a) {
        _Answer.yes => true,
        _Answer.no => false,
        _Answer.unknown => null,
      };

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await PoiCheckApi.check(
          widget.poiId, _value(_safe), _value(_covered), _value(_space));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('check_poi error: $e');
      if (mounted) {
        setState(() {
          _sending = false;
          _error = L('Couldn\'t send. Try again.', 'No se pudo enviar. Inténtalo de nuevo.');
        });
      }
    }
  }

  Widget _question(String text, _Answer value, ValueChanged<_Answer> onChanged) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<_Answer>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: _Answer.yes, label: Text(L('Yes', 'Sí'))),
                ButtonSegment(value: _Answer.no, label: Text('No')),
                ButtonSegment(value: _Answer.unknown, label: Text(L('Not sure', 'No sé'))),
              ],
              selected: {value},
              onSelectionChanged: (s) => onChanged(s.first),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: bottomGap(context)),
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
                  child: Text(L('Rate bike rack', 'Calificar biciestacionamiento'),
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                TextButton(
                  onPressed: _sending ? null : _send,
                  child: Text(L('Send', 'Enviar'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          _question(L('Is it safe to leave your bike here?', '¿Es seguro dejar la bici aquí?'), _safe,
              (a) => setState(() => _safe = a)),
          _question(L('Is it covered?', '¿Está techado?'), _covered,
              (a) => setState(() => _covered = a)),
          _question(L('Was there space?', '¿Había lugar?'), _space, (a) => setState(() => _space = a)),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_error!,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
