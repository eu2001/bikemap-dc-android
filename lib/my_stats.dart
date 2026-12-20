import 'localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'rides_state.dart';
import 'share_image.dart';
import 'widgets/ride_widgets.dart';

// "Conquistas e desafios" (Perfil) and "Resumo do mês" (Pedaladas), both from
// the my_stats(p_year, p_month) RPC (sql/22_community_features.sql).

double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

class MyStats {
  final double totalKm, longestKm, monthKm, monthLongestKm;
  final int totalRides, monthRides, monthMinutes, monthActiveDays;
  final int pointsAdded, checksDone, issuesReported, favorites;
  final int groupRidesJoined, friends, weeksStreak;

  const MyStats({
    this.totalKm = 0,
    this.longestKm = 0,
    this.monthKm = 0,
    this.monthLongestKm = 0,
    this.totalRides = 0,
    this.monthRides = 0,
    this.monthMinutes = 0,
    this.monthActiveDays = 0,
    this.pointsAdded = 0,
    this.checksDone = 0,
    this.issuesReported = 0,
    this.favorites = 0,
    this.groupRidesJoined = 0,
    this.friends = 0,
    this.weeksStreak = 0,
  });

  factory MyStats.fromJson(Map<String, dynamic> j) => MyStats(
        totalKm: _d(j['total_km']),
        longestKm: _d(j['longest_km']),
        monthKm: _d(j['month_km']),
        monthLongestKm: _d(j['month_longest_km']),
        totalRides: _i(j['total_rides']),
        monthRides: _i(j['month_rides']),
        monthMinutes: _i(j['month_minutes']),
        monthActiveDays: _i(j['month_active_days']),
        pointsAdded: _i(j['points_added']),
        checksDone: _i(j['checks_done']),
        issuesReported: _i(j['issues_reported']),
        favorites: _i(j['favorites']),
        groupRidesJoined: _i(j['group_rides_joined']),
        friends: _i(j['friends']),
        weeksStreak: _i(j['weeks_streak']),
      );

  /// my_stats for the given month (null = current month). Null on error.
  static Future<MyStats?> fetch({int? year, int? month}) async {
    try {
      final rows = await supabase.rpc('my_stats', params: {
        'p_year': year,
        'p_month': month,
      });
      if (rows is List && rows.isNotEmpty) {
        return MyStats.fromJson(rows.first as Map<String, dynamic>);
      }
      if (rows is Map<String, dynamic>) return MyStats.fromJson(rows);
      return const MyStats();
    } catch (e) {
      debugPrint('my_stats error: $e');
      return null;
    }
  }
}

/// "Dezembro" for month 12.
String monthName(int month) {
  final s = DateFormat('MMMM', appLocale).format(DateTime(2000, month));
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// "Xh Ymin".
String formatMinutes(int minutes) => '${minutes ~/ 60}h ${minutes % 60}min';

// ═══════════════════════════════════════════════════════════════════════════
// Conquistas (Perfil)
// ═══════════════════════════════════════════════════════════════════════════

class _Badge {
  final String title;
  final String emoji;
  final num value;
  final num goal;
  final String unit;
  const _Badge(this.title, this.emoji, this.value, this.goal, [this.unit = '']);
  bool get achieved => value >= goal;
  String get progress {
    final v = value is double ? (value as double).floor() : value;
    return '$v/$goal$unit';
  }
}

List<_Badge> _badges(MyStats s) => [
      _Badge(L('First ride', 'Primer paseo'), '🚲', s.totalRides, 1),
      _Badge(L('10 rides', '10 paseos'), '🔟', s.totalRides, 10),
      _Badge('100 mi', '💯', s.totalKm * milesPerKm, 100, ' mi'),
      _Badge('500 mi', '🏅', s.totalKm * milesPerKm, 500, ' mi'),
      _Badge(L('Long ride', 'Paseo largo'), '🛣️', s.longestKm * milesPerKm, 20, ' mi'),
      _Badge(L('4 weeks in a row', '4 semanas seguidas'), '🔥', s.weeksStreak, 4),
      _Badge(L('Contributor', 'Colaborador'), '📍', s.pointsAdded, 1),
      _Badge(L('Mapper', 'Mapeador'), '🗺️', s.pointsAdded, 10),
      _Badge(L('Reviewer', 'Evaluador'), '✅', s.checksDone, 5),
      _Badge(L('Bike lane watcher', 'Ojo en la ciclovía'), '👀', s.issuesReported, 3),
      _Badge(L('Group rider', 'En grupo'), '👥', s.groupRidesJoined, 1),
      _Badge(L('Crew formed', 'Equipo formado'), '🤝', s.friends, 5),
    ];

/// Badges already earned, for another person's summary.
List<({String emoji, String title})> earnedBadges(MyStats s) => [
      for (final b in _badges(s))
        if (b.achieved) (emoji: b.emoji, title: b.title),
    ];

/// Perfil section "Conquistas": monthly 100 km challenge + badge grid.
/// Includes its own spacing and title (same look as the other sections).
class AchievementsSection extends StatefulWidget {
  const AchievementsSection({super.key});

  @override
  State<AchievementsSection> createState() => _AchievementsSectionState();
}

class _AchievementsSectionState extends State<AchievementsSection> {
  MyStats? _stats;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await MyStats.fetch();
    if (!mounted) return;
    setState(() {
      _stats = s ?? _stats;
      _failed = s == null && _stats == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 28),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(L('Badges', 'Insignias'),
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey.shade800)),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.all(14),
          child: s == null
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: Center(
                    child: _failed
                        ? TextButton.icon(
                            onPressed: () {
                              setState(() => _failed = false);
                              _load();
                            },
                            icon: const Icon(Icons.refresh),
                            label: Text(L('Try again', 'Reintentar')),
                          )
                        : const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MonthChallenge(miles: s.monthKm * milesPerKm),
                    const SizedBox(height: 16),
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 0.92,
                      children: [for (final b in _badges(s)) _BadgeTile(b)],
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _MonthChallenge extends StatelessWidget {
  final double miles;
  const _MonthChallenge({required this.miles});

  @override
  Widget build(BuildContext context) {
    final done = miles >= 60;
    final milesText = formatDecimal(miles, decimals: miles >= 60 ? 0 : 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(L('Monthly challenge: 60 mi', 'Reto del mes: 60 mi'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            if (done) const Text('🎉', style: TextStyle(fontSize: 18)),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (miles / 60).clamp(0, 1).toDouble(),
            minHeight: 10,
            backgroundColor: Colors.grey.shade200,
            color: done ? Colors.green.shade600 : const Color(0xFF1A56DB),
          ),
        ),
        const SizedBox(height: 6),
        Text(L('$milesText of 60 mi', '$milesText de 60 mi'),
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
      ],
    );
  }
}

class _BadgeTile extends StatelessWidget {
  final _Badge badge;
  const _BadgeTile(this.badge);

  static const _grey = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final ok = badge.achieved;
    final emoji = Text(badge.emoji, style: const TextStyle(fontSize: 30));
    return Container(
      decoration: BoxDecoration(
        color: ok ? const Color(0xFFE8F5E9) : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: ok ? Colors.green.shade300 : Colors.grey.shade300),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ok
              ? emoji
              : Opacity(
                  opacity: 0.45,
                  child: ColorFiltered(colorFilter: _grey, child: emoji)),
          const SizedBox(height: 4),
          Text(
            badge.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.15,
              fontWeight: FontWeight.w600,
              color: ok ? Colors.green.shade900 : Colors.grey.shade600,
            ),
          ),
          if (!ok)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(badge.progress,
                  style:
                      TextStyle(fontSize: 10.5, color: Colors.grey.shade500)),
            ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Resumo do mês (Pedaladas)
// ═══════════════════════════════════════════════════════════════════════════

const _co2PerKm = 0.12;
const _moneyPerKm = 0.435;

/// `Seu mês de <Mês>` card, with ‹ › to see previous months and
/// "Compartilhar" (1080×1080 image).
class MonthSummaryCard extends StatefulWidget {
  const MonthSummaryCard({super.key});

  @override
  State<MonthSummaryCard> createState() => _MonthSummaryCardState();
}

class _MonthSummaryCardState extends State<MonthSummaryCard> {
  late int _year;
  late int _month;
  MyStats? _stats;
  bool _loading = true;
  bool _sharing = false;
  Object? _lastRideStats;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _year = now.year;
    _month = now.month;
  }

  bool get _isCurrent {
    final now = DateTime.now();
    return _year == now.year && _month == now.month;
  }

  /// Reload whenever the Pedaladas tab refreshes its stats (new ride,
  /// pull to refresh, tab shown). Called from build.
  void _watchRideStats(BuildContext context) {
    final rs = context.watch<RidesState>().stats;
    if (!identical(rs, _lastRideStats)) {
      _lastRideStats = rs;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  Future<void> _load() async {
    final req = ++_req;
    if (mounted) setState(() => _loading = true);
    final s = await MyStats.fetch(
        year: _isCurrent ? null : _year, month: _isCurrent ? null : _month);
    if (!mounted || req != _req) return;
    setState(() {
      _loading = false;
      if (s != null) _stats = s;
    });
  }

  void _shift(int delta) {
    var m = _month + delta;
    var y = _year;
    if (m < 1) {
      m = 12;
      y--;
    } else if (m > 12) {
      m = 1;
      y++;
    }
    setState(() {
      _month = m;
      _year = y;
      _stats = null;
    });
    _load();
  }

  String get _monthLabel {
    final name = monthName(_month);
    return _year == DateTime.now().year ? name : L('$name $_year', '$name de $_year');
  }

  Future<void> _share(BuildContext buttonContext) async {
    final s = _stats;
    if (s == null || _sharing) return;
    final origin = shareOrigin(buttonContext);
    setState(() => _sharing = true);
    try {
      final png = await renderOffscreen(
        context,
        child: _MonthShareImage(
            stats: s, monthTitle: '${monthName(_month)} $_year'),
        logicalSize: const Size(360, 360),
        outWidth: 1080,
      );
      if (png == null) throw Exception('render failed');
      await sharePng(png, 'bikemap-dc-$_year-${_month.toString().padLeft(2, '0')}.png',
          origin: origin);
    } catch (e) {
      debugPrint('month share error: $e');
      if (mounted) {
        context.read<AppState>().showToast(L('Couldn\'t share.', 'No se pudo compartir.'));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _watchRideStats(context);
    final s = _stats;
    final grey = Colors.grey.shade600;
    return RideCard(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => _shift(-1),
                icon: const Icon(Icons.chevron_left),
                tooltip: L('Previous month', 'Mes anterior'),
              ),
              Expanded(
                child: Text(L('Your $_monthLabel', 'Tu mes de $_monthLabel'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                onPressed: _isCurrent ? null : () => _shift(1),
                icon: const Icon(Icons.chevron_right),
                tooltip: L('Next month', 'Mes siguiente'),
              ),
            ],
          ),
          if (s == null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: _loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(L('Couldn\'t load.', 'No se pudo cargar.'),
                        style: TextStyle(color: grey)),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                          child: StatValue(L('Distance', 'Distancia'), formatKm(s.monthKm))),
                      Expanded(
                          child: StatValue(L('Rides', 'Paseos'), '${s.monthRides}')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                          child: StatValue(
                              L('Time', 'Tiempo'), formatMinutes(s.monthMinutes))),
                      Expanded(
                        child: StatValue(L('CO₂ avoided', 'CO₂ evitado'),
                            L('${formatDecimal(s.monthKm * _co2PerKm * 2.20462)} lb of CO₂', '${formatDecimal(s.monthKm * _co2PerKm * 2.20462)} lb de CO₂'),
                            size: 17),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      L('💰 ≈ \$${formatDecimal(s.monthKm * _moneyPerKm, decimals: 2)} that stayed in your pocket instead of driving', '💰 ≈ \$${formatDecimal(s.monthKm * _moneyPerKm, decimals: 2)} que se quedaron en tu bolsillo en vez de ir en auto'),
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.green.shade900),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    L('Estimate: 0.4 lb of CO₂ and \$0.70 per mile driven.', 'Estimación: 0.4 lb de CO₂ y \$0.70 por milla en auto.'),
                    style: TextStyle(fontSize: 11.5, color: grey),
                  ),
                  const SizedBox(height: 10),
                  Builder(
                    builder: (bctx) => OutlinedButton.icon(
                      onPressed: _sharing ? null : () => _share(bctx),
                      icon: _sharing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.ios_share, size: 18),
                      label: Text(L('Share', 'Compartir')),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 360×360 logical (→ 1080×1080 px) share image.
class _MonthShareImage extends StatelessWidget {
  final MyStats stats;
  final String monthTitle;
  const _MonthShareImage({required this.stats, required this.monthTitle});

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    Widget number(String value, String label) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(value,
                maxLines: 1,
                style: const TextStyle(
                    color: white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.05)),
            Text(label,
                style: TextStyle(
                    color: white.withValues(alpha: 0.85), fontSize: 12.5)),
          ],
        );

    final km = formatDecimal(stats.monthKm * milesPerKm);
    final co2 = formatDecimal(stats.monthKm * _co2PerKm * 2.20462);
    final money = formatDecimal(stats.monthKm * _moneyPerKm, decimals: 2);

    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: 360,
        height: 360,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF16A34A), Color(0xFF1A56DB)],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(26, 24, 26, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: white,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Image.asset('assets/branding/logo.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                          Icons.directions_bike,
                          color: Color(0xFF16A34A),
                          size: 22)),
                ),
                const SizedBox(width: 10),
                const Text('BikeMap DC',
                    style: TextStyle(
                        color: white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 18),
            Text(L('My month on the bike', 'Mi mes en bici'),
                style: TextStyle(
                    color: white.withValues(alpha: 0.9), fontSize: 14)),
            Text(monthTitle,
                style: const TextStyle(
                    color: white, fontSize: 24, fontWeight: FontWeight.w800)),
            const Spacer(),
            Row(
              children: [
                Expanded(child: number('$km mi', 'pedalados')),
                Expanded(
                    child: number('${stats.monthRides}',
                        stats.monthRides == 1 ? L('ride', 'paseo') : L('rides', 'paseos'))),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                    child: number(
                        formatMinutes(stats.monthMinutes), L('on the bike', 'sobre la bici'))),
                Expanded(child: number('$co2 lb', L('of CO₂ avoided', 'de CO₂ evitado'))),
              ],
            ),
            const Spacer(),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(L('≈ \$$money stayed in your pocket', '≈ \$$money se quedaron en tu bolsillo'),
                  style: const TextStyle(
                      color: white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}
