import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'backend.dart';
import 'localization.dart';
import 'models/poi.dart';
import 'services/app_state.dart';
import 'risk_maps.dart' show RiskCardStyle, RiskInfo, RiskLine;

export 'risk_maps.dart' show RiskCardStyle;

// Theft risk (0 to 10) and stolen bikes by area.
//
// The server makes one document a month (functions/dc-open-data, table
// theft_risk_maps) with the past 12 months: a 0-10 grade for areas of about
// 400 m and how many bikes were reported stolen in each ZIP code. Bike Index
// only publishes the ZIP code of a theft, so thousands of pins would sit on
// the same few spots: the map shows one summary per ZIP code instead.

const theftRiskLayerKey = 'theft_risk';

class TheftZip {
  final String zip;
  final int n;
  final LatLng latLng;
  final bool block;
  TheftZip.fromJson(Map<String, dynamic> j)
      : zip = j['zip'] as String,
        n = (j['n'] as num).toInt(),
        latLng = LatLng((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
        block = j['block'] == true;
}

class TheftRiskMap {
  final String from, to; // "2025-12"
  final double minLat, minLng, dLat, dLng;
  final List<TheftZip> zips;

  /// row * 1000 + column -> (grade x 10, index in [zips]).
  final Map<int, (int, int)> grid;

  TheftRiskMap._(this.from, this.to, this.minLat, this.minLng, this.dLat, this.dLng, this.zips, this.grid);

  factory TheftRiskMap.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num).toDouble();
    final zips = [for (final z in j['zips'] as List) TheftZip.fromJson(z as Map<String, dynamic>)];
    final grid = <int, (int, int)>{};
    for (final c in j['cells'] as List) {
      final v = [for (final x in c as List) (x as num).toInt()];
      if (v.length == 4 && v[3] >= 0 && v[3] < zips.length) grid[v[0] * 1000 + v[1]] = (v[2], v[3]);
    }
    return TheftRiskMap._(j['from'] as String, j['to'] as String, d('minLat'), d('minLng'), d('dLat'), d('dLng'), zips, grid);
  }

  static String _month(String s) {
    final d = DateTime.tryParse('$s-01');
    return d == null ? s : DateFormat('MMMM yyyy', appLocale).format(d);
  }

  /// "December 2025 to December 2026"
  String get period => L('${_month(from)} to ${_month(to)}', '${_month(from)} a ${_month(to)}');

  TheftRisk? at(LatLng p) {
    if (p.latitude < minLat || p.longitude < minLng) return null;
    final r = ((p.latitude - minLat) / dLat).floor(), c = ((p.longitude - minLng) / dLng).floor();
    final g = c < 1000 ? grid[r * 1000 + c] : null;
    return g == null ? null : TheftRisk(g.$1 / 10, zips[g.$2]);
  }
}

class TheftRisk {
  final double score;
  final TheftZip zip;
  const TheftRisk(this.score, this.zip);

  String get label => switch (score) {
        < 2 => L('Very low', 'Muy bajo'),
        < 4 => L('Low', 'Bajo'),
        < 6 => L('Medium', 'Medio'),
        < 8 => L('High', 'Alto'),
        _ => L('Very high', 'Muy alto'),
      };
  String get text => score.toStringAsFixed(1);
  Color get color => colorOf(score);
  bool get lowConfidence => zip.n < 3 || !zip.block;

  /// Green (0) to yellow (5) to red (10).
  static Color colorOf(double score) {
    final t = (score / 10).clamp(0.0, 1.0);
    return HSVColor.fromAHSV(1, 130 * (1 - t), 0.85, t < 0.5 ? 0.72 + 0.4 * t : 0.92).toColor();
  }

  static final gradient = LinearGradient(colors: [for (var i = 0; i <= 4; i++) colorOf(i * 2.5)]);
}

class TheftRiskStore extends ChangeNotifier {
  TheftRiskStore._();
  static final TheftRiskStore instance = TheftRiskStore._();

  TheftRiskMap? map;
  bool _loaded = false;

  Future<File> _cache() async => File('${(await getApplicationCacheDirectory()).path}/theft_risk.json');

  Future<void> loadIfNeeded() async {
    if (_loaded) return;
    _loaded = true;
    // The copy saved last time, or the one that came with the app.
    if (map == null) {
      try {
        _set(jsonDecode(await (await _cache()).readAsString()));
      } catch (_) {
        try {
          _set(jsonDecode(await rootBundle.loadString('assets/theft_risk_dc.json')));
        } catch (e) {
          debugPrint('theft risk file error: $e');
        }
      }
    }
    try {
      final rows = await Supabase.instance.client.from('theft_risk_maps').select('data').eq('city', appCity);
      if (rows.isEmpty) return;
      _set(rows.first['data']);
      await (await _cache()).writeAsString(jsonEncode(rows.first['data']));
    } catch (e) {
      _loaded = false;
      debugPrint('theft risk error: $e');
    }
  }

  void _set(dynamic json) {
    map = TheftRiskMap.fromJson(json as Map<String, dynamic>);
    notifyListeners();
  }
}

// ---------------------------------------------------------------------------
// On the map
// ---------------------------------------------------------------------------

class TheftRiskLayer extends StatelessWidget {
  const TheftRiskLayer({super.key});
  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return ListenableBuilder(
      listenable: TheftRiskStore.instance,
      builder: (_, _) {
        final m = TheftRiskStore.instance.map;
        if (m == null) return const SizedBox.shrink();
        return MobileLayerTransformer(
          child: CustomPaint(size: Size.infinite, painter: _RiskPainter(m, camera)),
        );
      },
    );
  }
}

class _RiskPainter extends CustomPainter {
  final TheftRiskMap m;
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
      final r = k ~/ 1000, c = k % 1000;
      if (r < r0 || r > r1 || c < c0 || c > c1) return;
      paint.color = TheftRisk.colorOf(g.$1 / 10).withValues(alpha: 0.38);
      canvas.drawRect(Rect.fromLTRB(x(c), y(r + 1), x(c + 1), y(r)), paint);
    });
  }

  @override
  bool shouldRepaint(_RiskPainter old) => old.m != m || old.camera != camera;
}

/// "26" on a lock: bikes reported stolen in each ZIP code.
class TheftAreasLayer extends StatelessWidget {
  final void Function(TheftZip) onTap;
  const TheftAreasLayer({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return ListenableBuilder(
      listenable: TheftRiskStore.instance,
      builder: (_, _) {
        final zips = [...?TheftRiskStore.instance.map?.zips.where((z) => z.n > 0)]..sort((a, b) => b.n.compareTo(a.n));
        // Zoomed out, the areas with more thefts hide their neighbours.
        final shown = <Offset>[];
        final markers = <Marker>[];
        for (final z in zips) {
          final o = camera.getOffsetFromOrigin(z.latLng);
          if (shown.any((s) => (s.dx - o.dx).abs() < 56 && (s.dy - o.dy).abs() < 30)) continue;
          shown.add(o);
          markers.add(Marker(
            point: z.latLng,
            width: 58,
            height: 30,
            child: Semantics(
              button: true,
              label: L('${z.n} bikes stolen in ${z.zip}', '${z.n} bicis robadas en ${z.zip}'),
              child: GestureDetector(
                onTap: () => onTap(z),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF4A5666),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: ExcludeSemantics(
                    child: Text('🔓 ${z.n}',
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
            ),
          ));
        }
        return MarkerLayer(markers: markers);
      },
    );
  }
}

/// Scale shown on the map while the risk map is on.
class TheftRiskLegend extends StatelessWidget {
  final VoidCallback onClose;
  const TheftRiskLegend({super.key, required this.onClose});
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
                Text(L('Bike theft risk · tap a place to see its grade', 'Riesgo de robo · toca un lugar para ver su nota'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Row(children: [
                  const Text('0', style: TextStyle(fontSize: 11)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                        height: 7,
                        decoration: BoxDecoration(gradient: TheftRisk.gradient, borderRadius: BorderRadius.circular(4))),
                  ),
                  const SizedBox(width: 6),
                  const Text('10', style: TextStyle(fontSize: 11)),
                ]),
              ]),
            ),
            IconButton(
                tooltip: L('Hide the risk map', 'Ocultar el mapa de riesgo'),
                icon: const Icon(Icons.cancel, color: Colors.black38),
                onPressed: onClose),
          ]),
        ),
      );
}

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

/// The index of a place, for the bike rack card, the route panel and the sheet.
class TheftRiskCard extends StatefulWidget {
  final LatLng latLng;
  final RiskCardStyle style;
  const TheftRiskCard({super.key, required this.latLng, this.style = RiskCardStyle.full});
  @override
  State<TheftRiskCard> createState() => _TheftRiskCardState();
}

class _TheftRiskCardState extends State<TheftRiskCard> {
  @override
  void initState() {
    super.initState();
    TheftRiskStore.instance.loadIfNeeded();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TheftRiskStore.instance,
        builder: (_, _) {
          final m = TheftRiskStore.instance.map, r = m?.at(widget.latLng);
          if (m == null || r == null) return const SizedBox.shrink();
          final n = r.zip.n, s = n == 1 ? '' : 's';
          if (widget.style == RiskCardStyle.line) {
            return RiskLine(title: L('Bike theft risk', 'Riesgo de robo de bicis'), value: '${r.text}/10 · ${r.label}');
          }
          final count = n == 0
                      ? L('No bikes reported stolen in ZIP code ${r.zip.zip}, ${m.period}.',
                          'Ninguna bici reportada robada en el código postal ${r.zip.zip}, ${m.period}.')
                      : L('$n bike$s reported stolen in ZIP code ${r.zip.zip}, ${m.period}.',
                          '$n bici$s reportada$s robada$s en el código postal ${r.zip.zip}, ${m.period}.');
          if (widget.style == RiskCardStyle.info) {
            return RiskInfo(title: L('Bike theft risk: ${r.text}/10', 'Riesgo de robo de bicis: ${r.text}/10'), lines: [
              if (r.score >= 8)
                L("Danger zone: use two good locks and don't leave the bike overnight.",
                    'Zona peligrosa: usa dos buenos candados y no dejes la bici de noche.')
              else if (r.score >= 6)
                L('High risk: lock the frame and a wheel with a good lock.',
                    'Riesgo alto: asegura el cuadro y una rueda con un buen candado.'),
              count,
              if (r.lowConfidence)
                L('Few reports here, so this is a rough estimate.', 'Hay pocos reportes aquí: es una estimación aproximada.'),
              L('The grade is an estimate: 0 is the safest and 10 the most dangerous.',
                  'La nota es una estimación: 0 es lo más seguro y 10 lo más peligroso.'),
            ]);
          }
          const small = TextStyle(fontSize: 12.5, color: Colors.black54);
          Widget warning(String t, Color c) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.warning_amber_rounded, color: c, size: 20),
                const SizedBox(width: 6),
                Expanded(child: Text(t, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 14))),
              ]);
          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFF2F2F7), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Expanded(
                    child: Text(L('Bike theft risk', 'Riesgo de robo de bicis'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                Text(r.text, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: r.color)),
                const Text(' / 10', style: TextStyle(color: Colors.black54)),
              ]),
              const SizedBox(height: 8),
              _RiskBar(r.score),
              const SizedBox(height: 8),
              if (r.score >= 8)
                warning(
                    L("Danger zone: use two good locks and don't leave the bike overnight.",
                        'Zona peligrosa: usa dos buenos candados y no dejes la bici de noche.'),
                    Colors.red.shade700)
              else if (r.score >= 6)
                warning(
                    L('High risk: lock the frame and a wheel with a good lock.',
                        'Riesgo alto: asegura el cuadro y una rueda con un buen candado.'),
                    Colors.orange.shade800)
              else
                Text(r.label, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(count, style: small),
              if (r.lowConfidence) ...[
                const SizedBox(height: 4),
                Text(
                    L('Few reports here, so this is a rough estimate.',
                        'Hay pocos reportes aquí: es una estimación aproximada.'),
                    style: small),
              ],
            ]),
          );
        },
      );
}

class _RiskBar extends StatelessWidget {
  final double score;
  const _RiskBar(this.score);
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, c) => SizedBox(
          height: 18,
          child: Stack(alignment: Alignment.centerLeft, children: [
            Container(
                height: 8,
                decoration: BoxDecoration(gradient: TheftRisk.gradient, borderRadius: BorderRadius.circular(4))),
            Positioned(
              left: (c.maxWidth - 16) * (score / 10).clamp(0, 1),
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle, border: Border.all(color: Colors.black87, width: 2)),
              ),
            ),
          ]),
        ),
      );
}

/// Opened by tapping a ZIP code summary ([zip]) or any place while the risk
/// map is on.
Future<void> showTheftArea(BuildContext context, AppState state, LatLng latLng, {TheftZip? zip}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _TheftAreaSheet(state: state, latLng: latLng, zip: zip),
    );

class _TheftAreaSheet extends StatelessWidget {
  final AppState state;
  final LatLng latLng;
  final TheftZip? zip;
  const _TheftAreaSheet({required this.state, required this.latLng, this.zip});

  /// "Stolen 2026-11-03 • ..." -> "2026-11-03"
  static String? _day(POI p) => RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(p.description)?.group(0);

  @override
  Widget build(BuildContext context) {
    final m = TheftRiskStore.instance.map;
    if (m == null) return const SizedBox.shrink();
    final code = zip?.zip ?? m.at(latLng)?.zip.zip;
    final reports = [
      for (final p in state.pois)
        if (p.id.startsWith('bikeindex:') &&
            code != null &&
            p.description.contains(code) &&
            (_day(p) ?? '').compareTo(m.from) >= 0)
          p
    ]..sort((a, b) => (_day(b) ?? '').compareTo(_day(a) ?? ''));
    final n = zip?.n ?? 0, s = n == 1 ? '' : 's';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.92,
      builder: (_, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).padding.bottom),
        children: [
          Text(zip == null ? L('Parking here', 'Estacionar aquí') : L('Stolen bikes', 'Bicis robadas'),
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          if (zip != null) ...[
            const SizedBox(height: 14),
            Text(L('$n bike$s reported stolen', '$n bici$s reportada$s robada$s'),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(L('ZIP code ${zip!.zip} · ${m.period}', 'Código postal ${zip!.zip} · ${m.period}'),
                style: const TextStyle(color: Colors.black54)),
            if (!state.isLayerVisible(theftRiskLayerKey))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.map_outlined),
                  label: Text(L('See the safer streets on the risk map', 'Ver las calles más seguras en el mapa de riesgo')),
                  onPressed: () {
                    state.setLayerVisible(theftRiskLayerKey, true);
                    Navigator.pop(context);
                  },
                ),
              ),
          ] else
            TheftRiskCard(latLng: latLng),
          if (reports.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(L('Latest reports in this ZIP code', 'Últimos reportes en este código postal'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final p in reports.take(30))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(p.title.replaceFirst('Stolen: ', ''), style: const TextStyle(fontSize: 15)),
                subtitle: Text(DateFormat.yMMMd(appLocale).format(DateTime.parse(_day(p)!))),
                trailing: const Icon(Icons.open_in_new, size: 18, color: Color(0xFF1A73E8)),
                onTap: () => launchUrl(
                    Uri.parse('https://bikeindex.org/bikes/${p.id.substring('bikeindex:'.length)}'),
                    mode: LaunchMode.externalApplication),
              ),
          ],
          const SizedBox(height: 16),
          Text(
              L('How it works: 0 is the safest and 10 the most dangerous. An 8 means the area has more thefts than about 80% of the parking spots around DC. It uses the bikes reported stolen to Bike Index and, inside DC, the theft reports of the police (MPD) of the past 12 months, and is updated every month. It is an estimate, not an official statistic.',
                  'Cómo funciona: 0 es lo más seguro y 10 lo más peligroso. Un 8 significa que la zona tiene más robos que cerca del 80% de los lugares para estacionar en el área de DC. Usa las bicis reportadas robadas en Bike Index y, dentro de DC, los reportes de robo de la policía (MPD) de los últimos 12 meses, y se actualiza cada mes. Es una estimación, no una estadística oficial.'),
              style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
        ],
      ),
    );
  }
}
