import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../my_stats.dart';
import '../ride_models.dart';
import '../ride_recorder.dart';
import '../rides_state.dart';
import '../widgets/ride_widgets.dart';
import 'ride_detail_screen.dart';
import 'ride_recording_screen.dart';

/// Pedaladas tab: my stats, "Iniciar pedalada" and my rides.
class RidesScreen extends StatelessWidget {
  const RidesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final loggedIn = context.select<AppState, bool>((s) => s.isLoggedIn);

    return WithToast(
      child: Scaffold(
        backgroundColor: const Color(0xFFF2F2F7),
        appBar: AppBar(
          title: Text(L('Rides', 'Paseos'),
              style: TextStyle(fontWeight: FontWeight.bold)),
          centerTitle: true,
          backgroundColor: const Color(0xFFF2F2F7),
          foregroundColor: Colors.black,
          elevation: 0,
          automaticallyImplyLeading: false,
        ),
        body: loggedIn
            ? OnTabShown(
                // Each time the tab opens: send rides saved offline, refresh.
                onShown: () {
                  final rides = context.read<RidesState>();
                  rides.retryPendingRides();
                  rides.fetchStats();
                  rides.fetchMyRides();
                },
                child: const _RidesBody(),
              )
            : LoginPrompt(
                icon: Icons.directions_bike,
                title: L('Record your rides', 'Graba tus paseos'),
                message:
                    L('Sign in to record your routes and track distance, time and speed.', 'Inicia sesión para grabar tus rutas y seguir la distancia, el tiempo y la velocidad.'),
              ),
      ),
    );
  }
}

class _RidesBody extends StatelessWidget {
  const _RidesBody();

  @override
  Widget build(BuildContext context) {
    final rides = context.watch<RidesState>();
    final recording = context.select<RideRecorder, bool>((r) => r.isRecording);

    return RefreshIndicator(
      onRefresh: () async {
        await rides.retryPendingRides();
        await Future.wait([rides.fetchStats(), rides.fetchMyRides()]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (recording) ...[
            const _RecordingBanner(),
            const SizedBox(height: 12),
          ],
          const MonthSummaryCard(),
          const SizedBox(height: 12),
          _StatsCard(stats: rides.stats),
          const SizedBox(height: 16),
          SizedBox(
            height: 60,
            child: FilledButton.icon(
              onPressed: () => startRideRecording(context),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              icon: Icon(recording ? Icons.fiber_manual_record : Icons.play_arrow,
                  size: 28),
              label: Text(
                recording ? L('Back to recording', 'Volver a la grabación') : L('Start ride', 'Iniciar paseo'),
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          SectionTitle(L('My rides', 'Mis paseos')),
          if (rides.myRides.isEmpty)
            RideCard(
              child: rides.myRidesLoading
                  ? const Center(
                      child: Padding(
                      padding: EdgeInsets.all(8),
                      child: CircularProgressIndicator(),
                    ))
                  : Text(
                      L('No rides yet. Tap "Start ride" to record your first one!', 'Aún no hay paseos. ¡Toca "Iniciar paseo" para grabar el primero!'),
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
            )
          else
            for (final r in rides.myRides) ...[
              _RideTile(ride: r),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

/// "Gravando…" — tap to go back to the recorder.
class _RecordingBanner extends StatelessWidget {
  const _RecordingBanner();

  @override
  Widget build(BuildContext context) {
    final rec = context.watch<RideRecorder>();
    return Material(
      color: rec.isPaused ? Colors.orange.shade600 : Colors.red.shade600,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => openRideRecording(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(rec.isPaused ? Icons.pause_circle : Icons.fiber_manual_record,
                  color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  rec.isPaused ? L('Recording paused', 'Grabación en pausa') : L('Recording…', 'Grabando…'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '${formatKm(rec.distanceKm, decimals: 2)} · ${formatClock(rec.movingTime)}',
                style: const TextStyle(color: Colors.white),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  final RideStats stats;
  const _StatsCard({required this.stats});

  @override
  Widget build(BuildContext context) {
    return RideCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                  child: StatValue(L('Week', 'Semana'), formatKm(stats.weekKm), size: 18)),
              Expanded(
                  child: StatValue(L('Month', 'Mes'), formatKm(stats.monthKm), size: 18)),
              Expanded(
                  child: StatValue(L('Year', 'Año'), formatKm(stats.yearKm), size: 18)),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                  child: StatValue(L('Rides', 'Paseos'), '${stats.rides}', size: 18)),
              Expanded(
                  child: StatValue(
                      L('Hours', 'Horas'), formatDecimal(stats.hours), size: 18)),
              Expanded(
                  child: StatValue(L('CO₂ avoided', 'CO₂ evitado'),
                      '${formatDecimal(stats.co2Kg * 2.20462)} lb', size: 18)),
            ],
          ),
        ],
      ),
    );
  }
}

class _RideTile extends StatelessWidget {
  final RideSummary ride;
  const _RideTile({required this.ride});

  @override
  Widget build(BuildContext context) {
    return RideCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RideDetailScreen(ride: ride))),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFFC5200).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.directions_bike, color: Color(0xFFFC5200)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ride.title.isEmpty ? L('Ride', 'Paseo') : ride.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(formatRideDate(ride.startedAt),
                    style:
                        TextStyle(fontSize: 13, color: Colors.grey.shade600)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatKm(ride.km),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              Text(formatDuration(ride.durationS),
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
            ],
          ),
          const SizedBox(width: 8),
          Icon(visibilityIcon(ride.visibility),
              size: 18, color: Colors.grey.shade500),
        ],
      ),
    );
  }
}
