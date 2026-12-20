import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backend.dart';
import 'localization.dart';

// Risk maps (0 to 10) by area.
//
// The server makes one document a month per city (crash_risk_maps and
// theft_risk_maps) with the past 12 months: a 0-10 grade for areas of about
// 400 m. The grade compares the areas of the city with each other.

String _tr(String pt, String en, String es) => L(en, es);
String get _locale => appLocale;

enum RiskKind {
  crash,
  theft;

  static const List<RiskKind> shown = [crash];

  String get layerKey => '${name}_risk';
  String get table => '${name}_risk_maps';
  String get icon => this == crash ? '🚦' : '🔐';

  String get layerTitle => this == crash
      ? _tr('Índice de acidentes (0 a 10)', 'Crash index (0 to 10)', 'Índice de accidentes (0 a 10)')
      : _tr('Índice de furto (0 a 10)', 'Theft index (0 to 10)', 'Índice de robo (0 a 10)');

  String get title => this == crash
      ? _tr('Risco de acidente', 'Crash risk', 'Riesgo de accidente')
      : _tr('Risco de furto de bicicleta', 'Bike theft risk', 'Riesgo de robo de bicis');

  String get legend => this == crash
      ? _tr('Acidentes com ciclistas · toque num lugar para ver a nota', 'Cyclist crashes · tap a place to see its grade',
          'Accidentes de ciclistas · toca un lugar para ver su nota')
      : _tr('Furto de bicicletas · toque num lugar para ver a nota', 'Bike theft · tap a place to see its grade',
          'Robo de bicis · toca un lugar para ver su nota');

  String get how =>
      _tr('Como funciona: 0 é o mais seguro e 10 o mais perigoso. Um 8 quer dizer que a área tem mais registros por perto do que cerca de 80% das áreas com registros. ',
          'How it works: 0 is the safest and 10 the most dangerous. An 8 means there are more reports near this area than near about 80% of the areas with reports. ',
          'Cómo funciona: 0 es lo más seguro y 10 lo más peligroso. Un 8 significa que hay más reportes cerca de esta zona que cerca del 80% de las zonas con reportes. ') +
      (this == crash
          ? _tr('Usa os acidentes com ciclistas do Infosiga-SP (Detran-SP) dos últimos 12 meses; feridos graves e mortes pesam mais. ',
              "It uses the crashes that injured cyclists in DC's official data (Vision Zero) over the past 12 months; serious injuries and deaths count more. ",
              'Usa los accidentes con ciclistas heridos de los datos oficiales de DC (Vision Zero) de los últimos 12 meses; los heridos graves y las muertes pesan más. ')
          : _tr('Usa os furtos e roubos de bicicleta dos boletins de ocorrência (SSP-SP) dos últimos 12 meses. ',
              'It uses the bike thefts reported in the past 12 months. ', 'Usa los robos de bicis reportados en los últimos 12 meses. ')) +
      _tr('É atualizado todo mês. Lugares com muito movimento de bicicleta tendem a ter mais registros, e nem todo caso é registrado: é uma estimativa, não uma estatística oficial.',
          'It is updated every month. Places with many riders tend to have more reports, and not every case is reported: it is an estimate, not an official statistic.',
          'Se actualiza cada mes. Los lugares con muchos ciclistas suelen tener más reportes, y no todos los casos se reportan: es una estimación, no una estadística oficial.');
}

class RiskDoc {
  final String from, to; // "2025-11"
  final double minLat, minLng, dLat, dLng;

  /// Areas without a cell: 0 (nothing happened near) or outside the data.
  final bool restIsZero;

  /// row * 10000 + column -> (grade x 10, reports within 400 m, deaths).
  final Map<int, (int, int, int)> grid;
  final int rows, cols;

  RiskDoc._(this.from, this.to, this.minLat, this.minLng, this.dLat, this.dLng, this.restIsZero, this.grid, this.rows, this.cols);

  factory RiskDoc.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num).toDouble();
    final grid = <int, (int, int, int)>{};
    var rows = 0, cols = 0;
    for (final c in j['cells'] as List) {
      final v = [for (final x in c as List) (x as num).toInt()];
      if (v.length < 4) continue;
      grid[v[0] * 10000 + v[1]] = (v[2], v[3], v.length > 4 ? v[4] : 0);
      if (v[0] >= rows) rows = v[0] + 1;
      if (v[1] >= cols) cols = v[1] + 1;
    }
    return RiskDoc._(j['from'] as String, j['to'] as String, d('minLat'), d('minLng'), d('dLat'), d('dLng'),
        j['restIsZero'] == true, grid, rows, cols);
  }

  static String _month(String s) {
    final d = DateTime.tryParse('$s-01');
    return d == null ? s : DateFormat(_tr("MMMM 'de' yyyy", 'MMMM yyyy', 'MMMM yyyy'), _locale).format(d);
  }

  String get period =>
      _tr('${_month(from)} a ${_month(to)}', '${_month(from)} to ${_month(to)}', '${_month(from)} a ${_month(to)}');

  /// The grade of any place; null outside the data.
  AreaRisk? at(LatLng p) {
    if (p.latitude < minLat || p.longitude < minLng) return null;
    final r = ((p.latitude - minLat) / dLat).floor(), c = ((p.longitude - minLng) / dLng).floor();
    final g = c < 10000 ? grid[r * 10000 + c] : null;
    if (g != null) return AreaRisk(g.$1 / 10, g.$2, g.$3);
    return restIsZero && r < rows && c < cols ? const AreaRisk(0, 0, 0) : null;
  }
}

class AreaRisk {
  final double score;
  final int reports, deaths;
  const AreaRisk(this.score, this.reports, this.deaths);

  String get text => NumberFormat('0.0', _locale).format(score);
  String get label => switch (score) {
        < 2 => _tr('Muito baixo', 'Very low', 'Muy bajo'),
        < 4 => _tr('Baixo', 'Low', 'Bajo'),
        < 6 => _tr('Médio', 'Medium', 'Medio'),
        < 8 => _tr('Alto', 'High', 'Alto'),
        _ => _tr('Muito alto', 'Very high', 'Muy alto'),
      };

  /// Green (0) to yellow (5) to red (10).
  static Color colorOf(double score) {
    final t = (score / 10).clamp(0.0, 1.0);
    return HSVColor.fromAHSV(1, 130 * (1 - t), 0.85, t < 0.5 ? 0.72 + 0.4 * t : 0.92).toColor();
  }

  static final gradient = LinearGradient(colors: [for (var i = 0; i <= 4; i++) colorOf(i * 2.5)]);
}

class RiskStore extends ChangeNotifier {
  RiskStore._(this.kind);
  static final _all = {for (final k in RiskKind.values) k: RiskStore._(k)};
  static RiskStore of(RiskKind k) => _all[k]!;

  final RiskKind kind;
  RiskDoc? doc;
  bool _loaded = false;

  Future<File> _cache() async => File('${(await getApplicationCacheDirectory()).path}/${kind.table}.json');

  Future<void> loadIfNeeded() async {
    if (_loaded) return;
    _loaded = true;
    if (doc == null) {
      try {
        _set(jsonDecode(await (await _cache()).readAsString()));
      } catch (_) {} // First time: no copy yet.
    }
    try {
      final rows = await Supabase.instance.client.from(kind.table).select('data').eq('city', appCity);
      if (rows.isEmpty) return;
      _set(rows.first['data']);
      await (await _cache()).writeAsString(jsonEncode(rows.first['data']));
    } catch (e) {
      _loaded = false;
      debugPrint('risk map error: $e');
    }
  }

  void _set(dynamic json) {
    doc = RiskDoc.fromJson(json as Map<String, dynamic>);
    notifyListeners();
  }
}

// ---------------------------------------------------------------------------
// On the map
// ---------------------------------------------------------------------------

class AreaRiskLayer extends StatefulWidget {
  final RiskKind kind;
  const AreaRiskLayer({super.key, required this.kind});
  @override
  State<AreaRiskLayer> createState() => _AreaRiskLayerState();
}

class _AreaRiskLayerState extends State<AreaRiskLayer> {
  @override
  void initState() {
    super.initState();
    RiskStore.of(widget.kind).loadIfNeeded();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), store = RiskStore.of(widget.kind);
    return ListenableBuilder(
      listenable: store,
      builder: (_, _) => store.doc == null
          ? const SizedBox.shrink()
          : MobileLayerTransformer(child: CustomPaint(size: Size.infinite, painter: _RiskPainter(store.doc!, camera))),
    );
  }
}

class _RiskPainter extends CustomPainter {
  final RiskDoc m;
  final MapCamera camera;
  _RiskPainter(this.m, this.camera);

  @override
  void paint(Canvas canvas, Size size) {
    final b = camera.visibleBounds;
    final r0 = ((b.south - m.minLat) / m.dLat).floor() - 1, r1 = ((b.north - m.minLat) / m.dLat).ceil() + 1;
    final c0 = ((b.west - m.minLng) / m.dLng).floor() - 1, c1 = ((b.east - m.minLng) / m.dLng).ceil() + 1;
    // Edges shared by two areas are the same whole number: no thin lines.
    final xs = <int, double>{}, ys = <int, double>{};
    double x(int c) => xs[c] ??= camera.getOffsetFromOrigin(LatLng(m.minLat, m.minLng + c * m.dLng)).dx.roundToDouble();
    double y(int r) => ys[r] ??= camera.getOffsetFromOrigin(LatLng(m.minLat + r * m.dLat, m.minLng)).dy.roundToDouble();
    final paint = Paint()..isAntiAlias = false;
    m.grid.forEach((k, g) {
      final r = k ~/ 10000, c = k % 10000;
      if (r < r0 || r > r1 || c < c0 || c > c1) return;
      paint.color = AreaRisk.colorOf(g.$1 / 10).withValues(alpha: 0.38);
      canvas.drawRect(Rect.fromLTRB(x(c), y(r + 1), x(c + 1), y(r)), paint);
    });
  }

  @override
  bool shouldRepaint(_RiskPainter old) => old.m != m || old.camera != camera;
}

/// Scale shown on the map while a risk map is on.
class RiskLegend extends StatelessWidget {
  final RiskKind kind;
  final VoidCallback onClose;
  const RiskLegend({super.key, required this.kind, required this.onClose});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        elevation: 3,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 2, 6),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(kind.legend, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                const SizedBox(height: 4),
                Row(children: [
                  const Text('0', style: TextStyle(fontSize: 11)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                        height: 7,
                        decoration: BoxDecoration(gradient: AreaRisk.gradient, borderRadius: BorderRadius.circular(4))),
                  ),
                  const SizedBox(width: 6),
                  const Text('10', style: TextStyle(fontSize: 11)),
                ]),
              ]),
            ),
            IconButton(
                tooltip: _tr('Esconder o mapa de risco', 'Hide the risk map', 'Ocultar el mapa de riesgo'),
                icon: const Icon(Icons.cancel, color: Colors.black38),
                onPressed: onClose),
          ]),
        ),
      );
}

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

/// How much a risk card shows: one line on the place card, the details in its
/// info button, everything when a place is tapped on the risk map.
enum RiskCardStyle { line, info, full }

/// "Bike theft risk      6.4/10 · High"
class RiskLine extends StatelessWidget {
  final String title, value;
  const RiskLine({super.key, required this.title, required this.value});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
            Text(title, style: const TextStyle(fontSize: 15)),
            Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

/// The text shown inside the info button of a place.
class RiskInfo extends StatelessWidget {
  final String title;
  final List<String> lines;
  const RiskInfo({super.key, required this.title, required this.lines});
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        const Divider(height: 18),
        Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.black87)),
        for (final l in lines) ...[
          const SizedBox(height: 4),
          Text(l, style: const TextStyle(fontSize: 13, color: Colors.black54)),
        ],
      ]);
}

class AreaRiskCard extends StatefulWidget {
  final RiskKind kind;
  final LatLng latLng;
  final RiskCardStyle style;
  const AreaRiskCard({super.key, required this.kind, required this.latLng, this.style = RiskCardStyle.full});
  @override
  State<AreaRiskCard> createState() => _AreaRiskCardState();
}

class _AreaRiskCardState extends State<AreaRiskCard> {
  RiskStore get _store => RiskStore.of(widget.kind);

  @override
  void initState() {
    super.initState();
    _store.loadIfNeeded();
  }

  String _count(AreaRisk r, String period) {
    final n = r.reports, s = n == 1 ? '' : 's';
    if (widget.kind == RiskKind.crash) {
      final d = r.deaths, ds = d == 1 ? '' : 's';
      final dead = d == 0 ? '' : _tr(', $d morte$ds', ', $d death$ds', ', $d muerte$ds');
      return n == 0
          ? _tr('Nenhum acidente com ciclista registrado a menos de 400 m, $period.',
              'No cyclist crashes recorded within a quarter mile, $period.',
              'Ningún accidente de ciclista registrado a menos de 400 m, $period.')
          : _tr('$n acidente$s com ciclista$s a menos de 400 m$dead, $period.',
              '$n cyclist crash${n == 1 ? '' : 'es'} within a quarter mile$dead, $period.',
              '$n accidente$s de ciclista$s a menos de 400 m$dead, $period.');
    }
    return n == 0
        ? _tr('Nenhum furto de bicicleta registrado a menos de 400 m, $period.',
            'No bike thefts recorded within a quarter mile, $period.', 'Ningún robo de bici registrado a menos de 400 m, $period.')
        : _tr('$n furto$s ou roubo$s de bicicleta a menos de 400 m, $period.', '$n bike theft$s within a quarter mile, $period.',
            '$n robo$s de bici a menos de 400 m, $period.');
  }

  String? _warning(AreaRisk r) {
    if (r.score < 6) return null;
    if (widget.kind == RiskKind.crash) {
      return r.score >= 8
          ? _tr('Área perigosa: vá devagar e prefira a ciclovia ou ruas calmas.',
              'Dangerous area: slow down and use protected lanes or quiet streets.',
              'Zona peligrosa: ve despacio y usa ciclovías o calles tranquilas.')
          : _tr('Risco alto: atenção redobrada nos cruzamentos.', 'High risk: take extra care at intersections.',
              'Riesgo alto: más atención en los cruces.');
    }
    return r.score >= 8
        ? _tr('Área perigosa: use duas boas trancas e não deixe a bicicleta à noite.',
            "Danger zone: use two good locks and don't leave the bike overnight.",
            'Zona peligrosa: usa dos buenos candados y no dejes la bici de noche.')
        : _tr('Risco alto: prenda o quadro e uma roda com uma boa tranca.',
            'High risk: lock the frame and a wheel with a good lock.', 'Riesgo alto: asegura el cuadro y una rueda con un buen candado.');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _store,
        builder: (_, _) {
          final m = _store.doc, r = m?.at(widget.latLng);
          if (m == null || r == null) return const SizedBox.shrink();
          if (widget.style == RiskCardStyle.line) {
            return RiskLine(title: widget.kind.title, value: '${r.text}/10 · ${r.label}');
          }
          if (widget.style == RiskCardStyle.info) {
            return RiskInfo(title: '${widget.kind.title}: ${r.text}/10', lines: [
              ?_warning(r),
              _count(r, m.period),
              if (r.score > 0 && r.reports < 3)
                _tr('Poucos registros aqui: é uma estimativa aproximada.', 'Few reports here, so this is a rough estimate.',
                    'Hay pocos reportes aquí: es una estimación aproximada.'),
              _tr('A nota é uma estimativa: 0 é o mais seguro e 10 o mais perigoso.',
                  'The grade is an estimate: 0 is the safest and 10 the most dangerous.',
                  'La nota es una estimación: 0 es lo más seguro y 10 lo más peligroso.'),
            ]);
          }
          const small = TextStyle(fontSize: 12.5, color: Colors.black54);
          final w = _warning(r), wc = r.score >= 8 ? Colors.red.shade700 : Colors.orange.shade800;
          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFF2F2F7), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Expanded(child: Text(widget.kind.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                Text(r.text, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AreaRisk.colorOf(r.score))),
                const Text(' / 10', style: TextStyle(color: Colors.black54)),
              ]),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (_, c) => SizedBox(
                  height: 18,
                  child: Stack(alignment: Alignment.centerLeft, children: [
                    Container(
                        height: 8,
                        decoration: BoxDecoration(gradient: AreaRisk.gradient, borderRadius: BorderRadius.circular(4))),
                    Positioned(
                      left: (c.maxWidth - 16) * (r.score / 10).clamp(0, 1),
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                            color: Colors.white, shape: BoxShape.circle, border: Border.all(color: Colors.black87, width: 2)),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              if (w != null)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.warning_amber_rounded, color: wc, size: 20),
                  const SizedBox(width: 6),
                  Expanded(child: Text(w, style: TextStyle(color: wc, fontWeight: FontWeight.w700, fontSize: 14))),
                ])
              else
                Text(r.label, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(_count(r, m.period), style: small),
              if (r.score > 0 && r.reports < 3) ...[
                const SizedBox(height: 4),
                Text(
                    _tr('Poucos registros aqui: é uma estimativa aproximada.', 'Few reports here, so this is a rough estimate.',
                        'Hay pocos reportes aquí: es una estimación aproximada.'),
                    style: small),
              ],
            ]),
          );
        },
      );
}

/// Opened by tapping a place while a risk map is on.
Future<void> showRiskSpot(BuildContext context, RiskKind kind, LatLng latLng) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(ctx).padding.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Center(
              child: Text(_tr('Este lugar', 'This place', 'Este lugar'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          AreaRiskCard(kind: kind, latLng: latLng),
          const SizedBox(height: 16),
          Text(kind.how, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
        ]),
      ),
    );
