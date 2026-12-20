import '../../localization.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'admin_api.dart';

// "Estatísticas" — Resumo tab of the admin panel: app usage, crashes and stolen
// bikes per month, from admin_trends. Charts are drawn
// with CustomPainter (no chart dependency in this app).

const _crashColor = Color(0xFFF97316); // orange
const _fatalColor = Color(0xFFB91C1C); // dark red
const _theftColor = Color(0xFF8C4D1A); // brown
const _totalUsersColor = Color(0xFF2563EB);
const _activeUsersColor = Color(0xFF16A34A);
const _ridesColor = Color(0xFF9333EA);
const _pointsColor = Color(0xFFEAB308);
const _axisLeft = 34.0;
const _axisBottom = 18.0;

String _monthShort(DateTime d) =>
    DateFormat('MMM/yy', appLocale).format(d).replaceAll('.', '');

String _monthLong(DateTime d) {
  final s = DateFormat('MMMM yyyy', appLocale).format(d);
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

String _int(num v) => NumberFormat.decimalPattern('pt_BR').format(v);

class AdminTrendsCard extends StatefulWidget {
  const AdminTrendsCard({super.key});

  @override
  State<AdminTrendsCard> createState() => AdminTrendsCardState();
}

class AdminTrendsCardState extends State<AdminTrendsCard> {
  int _months = 24;
  List<AdminTrendMonth>? _data;
  String? _error;
  bool _loading = false;
  bool _showExtra = false;
  int? _selected;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final months = _months;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await AdminApi.trends(months: months);
      if (!mounted || months != _months) return;
      setState(() {
        _data = d;
        _selected = null;
        _loading = false;
      });
    } catch (e) {
      debugPrint('admin_trends error: $e');
      if (!mounted || months != _months) return;
      setState(() {
        _error = adminErrorText(e);
        _loading = false;
      });
    }
  }

  void _setMonths(int m) {
    if (m == _months) return;
    setState(() => _months = m);
    load();
  }

  void _tapMonth(int i) {
    final d = _data;
    if (d == null || i < 0 || i >= d.length) return;
    setState(() => _selected = i);
    final m = d[i];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_monthLong(m.month)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _popupRow(L('Users (total)', 'Usuarios (total)'), _int(m.totalUsers)),
            _popupRow(L('New users', 'Usuarios nuevos'), _int(m.newUsers)),
            _popupRow(L('Active users', 'Usuarios activos'), _int(m.activeUsers)),
            _popupRow(L('Rides', 'Paseos'), _int(m.rides)),
            _popupRow(L('Miles ridden', 'Millas recorridas'), adminKm(m.km)),
            _popupRow(L('Points added', 'Puntos agregados'), _int(m.pointsAdded)),
            const Divider(),
            if (m.crashData) ...[
              _popupRow(L('Crashes', 'Accidentes'), _int(m.crashes)),
              _popupRow(L('Fatal', 'Con muerte'), _int(m.crashesFatal)),
            ] else
              _popupRow(L('Crashes', 'Accidentes'), L('No data', 'Sin datos')),
            const Divider(),
            _popupRow(
              L('Bike thefts', 'Robos de bicis'),
              m.theftData ? _int(m.thefts) : L('No data', 'Sin datos'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    ).then((_) {
      if (mounted) setState(() => _selected = null);
    });
  }

  Widget _popupRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AdminWhiteCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L('Statistics', 'Estadísticas'),
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            L('Washington, DC · crashes: DC Open Data · stolen bikes: Bike Index', 'Washington, DC · accidentes: DC Open Data · bicis robadas: Bike Index'),
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (m, label) in [
                (12, L('12 months', '12 meses')),
                (24, L('24 months', '24 meses')),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _months == m,
                    onSelected: (_) => _setMonths(m),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              const Spacer(),
              if (_loading && _data != null)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ..._body(),
        ],
      ),
    );
  }

  List<Widget> _body() {
    final d = _data;
    if (d == null) {
      return [
        if (_error != null)
          AdminEmpty(_error!)
        else
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
      ];
    }
    if (d.isEmpty) return [AdminEmpty(L('No data for this period.', 'Sin datos para el período.'))];
    final lines = <_Series>[
      _Series(L('Users (total)', 'Usuarios (total)'), _totalUsersColor, [
        for (final m in d) m.totalUsers,
      ]),
      _Series(L('Active users', 'Usuarios activos'), _activeUsersColor, [
        for (final m in d) m.activeUsers,
      ]),
      if (_showExtra) ...[
        _Series(L('Rides', 'Paseos'), _ridesColor, [for (final m in d) m.rides]),
        _Series(L('Points added', 'Puntos agregados'), _pointsColor, [
          for (final m in d) m.pointsAdded,
        ]),
      ],
    ];
    return [
      _ChartTitle(L('App usage per month', 'Uso de la app por mes')),
      _TapChart(
        height: 150,
        count: d.length,
        onTap: _tapMonth,
        painter: _LinesPainter(d, lines, _selected),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final s in lines) _Legend(s.color, s.label, line: true),
        ],
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(
          L('Show rides and added places', 'Mostrar paseos y lugares agregados'),
          style: TextStyle(fontSize: 13),
        ),
        value: _showExtra,
        onChanged: (v) => setState(() => _showExtra = v),
      ),
      const Divider(height: 20),
      _ChartTitle(L('Crashes per month', 'Accidentes por mes')),
      _TapChart(
        height: 150,
        count: d.length,
        onTap: _tapMonth,
        painter: _BarsPainter(d, _selected, [
          for (final m in d) m.crashData ? m.crashes : null,
        ], _crashColor, fatal: [for (final m in d) m.crashesFatal]),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          _Legend(_crashColor, L('Crashes', 'Accidentes')),
          _Legend(_fatalColor, L('Fatal', 'Con muerte')),
          if (d.any((m) => !m.crashData)) _noData,
        ],
      ),
      const Divider(height: 28),
      _ChartTitle(L('Stolen bikes per month', 'Bicis robadas por mes')),
      _TapChart(
        height: 150,
        count: d.length,
        onTap: _tapMonth,
        painter: _BarsPainter(d, _selected, [
          for (final m in d) m.theftData ? m.thefts : null,
        ], _theftColor),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          _Legend(_theftColor, L('Stolen bikes', 'Bicis robadas')),
          if (d.any((m) => !m.theftData)) _noData,
        ],
      ),
      const SizedBox(height: 10),
      Text(
        L('Tap a month to see all the numbers.', 'Toca un mes para ver todos los números.'),
        style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
      ),
    ];
  }
}

Widget get _noData =>
    _Legend(Colors.grey.shade400, L('No data', 'Sin datos'), outlined: true);

class _ChartTitle extends StatelessWidget {
  final String text;
  const _ChartTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
  );
}

// ── Legend ────────────────────────────────────────────────────────────────────

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final bool line, outlined;
  const _Legend(
    this.color,
    this.label, {
    this.line = false,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: line ? 14 : 10,
        height: line ? 3 : 10,
        decoration: BoxDecoration(
          color: outlined ? null : color,
          border: outlined ? Border.all(color: color, width: 1.5) : null,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 4),
      Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
    ],
  );
}

// ── Chart plumbing ────────────────────────────────────────────────────────────

class _Series {
  final String label;
  final Color color;
  final List<int> values;
  const _Series(this.label, this.color, this.values);
}

/// A painted chart whose x axis is split into [count] month slots; tapping a
/// slot calls [onTap] with its index.
class _TapChart extends StatelessWidget {
  final double height;
  final int count;
  final ValueChanged<int> onTap;
  final CustomPainter painter;
  const _TapChart({
    required this.height,
    required this.count,
    required this.onTap,
    required this.painter,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (e) {
        final slot = (c.maxWidth - _axisLeft) / count;
        if (slot <= 0) return;
        final i = ((e.localPosition.dx - _axisLeft) / slot).floor();
        if (i >= 0 && i < count) onTap(i);
      },
      child: CustomPaint(size: Size(c.maxWidth, height), painter: painter),
    ),
  );
}

/// Rounds [v] up to a "nice" axis maximum (1, 2, 5 × 10^n).
double _niceMax(num v) {
  if (v <= 0) return 1;
  final exp = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  for (final f in const [1, 2, 5, 10]) {
    if (f * exp >= v) return f * exp;
  }
  return 10 * exp;
}

void _text(
  Canvas canvas,
  String s,
  Offset at, {
  double size = 9,
  Color color = const Color(0xFF6B7280),
  TextAlign align = TextAlign.left,
  bool center = false,
  bool right = false,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontSize: size, color: color),
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
  )..layout();
  var dx = at.dx;
  if (center) dx -= tp.width / 2;
  if (right) dx -= tp.width;
  tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
}

/// Grid lines + y labels (0, max/2, max) and month labels along the bottom.
void _axes(
  Canvas canvas,
  Size size,
  double maxY,
  List<AdminTrendMonth> d,
  int? selected,
) {
  final chartH = size.height - _axisBottom;
  final chartW = size.width - _axisLeft;
  final grid = Paint()
    ..color = const Color(0xFFE5E7EB)
    ..strokeWidth = 1;
  for (final f in const [0.0, 0.5, 1.0]) {
    final y = chartH - chartH * f;
    canvas.drawLine(Offset(_axisLeft, y), Offset(size.width, y), grid);
    final v = maxY * f;
    _text(
      canvas,
      v >= 1000
          ? NumberFormat.compact(locale: appLocale).format(v)
          : _int(v.round()),
      Offset(_axisLeft - 4, y),
      right: true,
    );
  }
  final n = d.length;
  final slot = chartW / n;
  if (selected != null && selected >= 0 && selected < n) {
    canvas.drawRect(
      Rect.fromLTWH(_axisLeft + slot * selected, 0, slot, chartH),
      Paint()..color = const Color(0x1A2563EB),
    );
  }
  // Label every k-th month so labels never overlap (~38 px each).
  final k = math.max(1, (38 / slot).ceil());
  for (var i = 0; i < n; i++) {
    if ((n - 1 - i) % k != 0) continue; // always label the latest month
    _text(
      canvas,
      _monthShort(d[i].month),
      Offset(_axisLeft + slot * (i + 0.5), chartH + _axisBottom / 2 + 1),
      center: true,
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<AdminTrendMonth> d;
  final int? selected;

  /// One bar per month; null = no official data for that month yet.
  final List<int?> values;
  final Color color;

  /// Part of each bar drawn darker on top.
  final List<int>? fatal;
  _BarsPainter(this.d, this.selected, this.values, this.color, {this.fatal});

  @override
  void paint(Canvas canvas, Size size) {
    final chartH = size.height - _axisBottom;
    final chartW = size.width - _axisLeft;
    final maxY = _niceMax(
      values.fold<int>(0, (s, v) => math.max(s, v ?? 0)),
    );
    _axes(canvas, size, maxY, d, selected);
    final slot = chartW / d.length;
    final barW = math.max(2.0, slot * 0.66);
    final crashPaint = Paint()..color = color;
    final fatalPaint = Paint()..color = _fatalColor;
    for (var i = 0; i < d.length; i++) {
      final v = values[i];
      final x = _axisLeft + slot * i + (slot - barW) / 2;
      if (v == null) {
        // Grey hatched placeholder: no data for this month yet.
        final r = Rect.fromLTWH(x, chartH * 0.55, barW, chartH * 0.45);
        canvas.save();
        canvas.clipRect(r);
        final hatch = Paint()
          ..color = const Color(0xFFD1D5DB)
          ..strokeWidth = 1;
        for (var t = -r.height; t < r.width; t += 4) {
          canvas.drawLine(
            Offset(r.left + t, r.bottom),
            Offset(r.left + t + r.height, r.top),
            hatch,
          );
        }
        canvas.restore();
        canvas.drawRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = const Color(0xFF9CA3AF),
        );
        continue;
      }
      if (v <= 0) continue;
      final total = chartH * v / maxY;
      final top2 = chartH * math.min(fatal?[i] ?? 0, v) / maxY;
      final top = chartH - total;
      // Non-fatal part at the bottom, fatal part darker on top.
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, top, barW, total),
          topLeft: const Radius.circular(2),
          topRight: const Radius.circular(2),
        ),
        crashPaint,
      );
      if (top2 > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, top, barW, top2),
            topLeft: const Radius.circular(2),
            topRight: const Radius.circular(2),
          ),
          fatalPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.d != d || old.selected != selected;
}

class _LinesPainter extends CustomPainter {
  final List<AdminTrendMonth> d;
  final List<_Series> series;
  final int? selected;
  _LinesPainter(this.d, this.series, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    final chartH = size.height - _axisBottom;
    final chartW = size.width - _axisLeft;
    var maxV = 0;
    for (final s in series) {
      for (final v in s.values) {
        maxV = math.max(maxV, v);
      }
    }
    final maxY = _niceMax(maxV);
    _axes(canvas, size, maxY, d, selected);
    final slot = chartW / d.length;
    for (final s in series) {
      final paint = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      final path = Path();
      final dot = Paint()..color = s.color;
      for (var i = 0; i < s.values.length; i++) {
        final p = Offset(
          _axisLeft + slot * (i + 0.5),
          chartH - chartH * s.values[i] / maxY,
        );
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
        if (s.values.length <= 12 || i == selected) {
          canvas.drawCircle(p, 2.5, dot);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) =>
      old.d != d ||
      old.series.length != series.length ||
      old.selected != selected;
}
