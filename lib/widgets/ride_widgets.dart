import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../map_style.dart';
import '../ride_models.dart';
import '../rides_state.dart';
import '../app_state.dart';
import 'toast_widget.dart';

// ---------------------------------------------------------------------------
// Shared bits for the Pedaladas / Amigos tabs
// ---------------------------------------------------------------------------

/// Tile layer used by every ride map (dark at night, see map_style.dart).
Widget rideTileLayer() => const AppTileLayer();

/// "12,34 km" (Brazilian decimal comma).
String formatKm(double km, {int decimals = 1}) =>
    '${(km * milesPerKm).toStringAsFixed(decimals)} mi';

/// "5,4" — a number with a decimal comma.
String formatDecimal(double v, {int decimals = 1}) =>
    v.toStringAsFixed(decimals);

/// "1h 05min" / "25 min".
String formatDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (h > 0) return L('${h}h ${m.toString().padLeft(2, '0')}min', '${h} h ${m.toString().padLeft(2, '0')} min');
  return '$m min';
}

/// "01:05:09".
String formatClock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

/// "qua, 17 de dez · 08:15".
String formatRideDate(DateTime? d) =>
    d == null ? '' : DateFormat(L('EEE, MMM d · h:mm a', 'EEE, d MMM · h:mm a'), appLocale).format(d);

/// "agora", "15 min atrás", "ontem", "3d atrás", "17/12/2026".
String formatRelative(DateTime? d) {
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return L('now', 'ahora');
  if (diff.inMinutes < 60) return L('${diff.inMinutes} min ago', 'hace ${diff.inMinutes} min');
  if (diff.inHours < 24) return L('${diff.inHours}h ago', 'hace ${diff.inHours} h');
  if (diff.inDays < 2) return L('yesterday', 'ayer');
  if (diff.inDays < 7) return L('${diff.inDays}d ago', 'hace ${diff.inDays} d');
  return DateFormat('M/d/yyyy').format(d);
}

IconData visibilityIcon(RideVisibility v) => switch (v) {
      RideVisibility.private => Icons.lock_outline,
      RideVisibility.friends => Icons.people_outline,
      RideVisibility.public => Icons.public,
    };

/// Wraps a screen so app toasts show on top of it (the map tab has its own).
class WithToast extends StatelessWidget {
  final Widget child;
  const WithToast({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned.fill(child: child),
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(child: ToastWidget()),
          ),
        ],
      );
}

/// Guests: leaves guest mode so SP shows its sign-in / sign-up screen.
void showLoginSheet(BuildContext context) {
  context.read<AppState>().requestWelcome();
}

/// Guest state of the Pedaladas / Amigos tabs.
class LoginPrompt extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  const LoginPrompt({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 72, color: scheme.primary),
            const SizedBox(height: 20),
            Text(title,
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(message,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
                textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => showLoginSheet(context),
              icon: const Icon(Icons.login),
              label: Text(L('Sign in or create account', 'Iniciar sesión o crear cuenta')),
            ),
          ],
        ),
      ),
    );
  }
}

/// White rounded card, same look as the profile screen cards.
class RideCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const RideCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// Small grey section title.
class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(text.toUpperCase(),
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
                color: Colors.grey.shade600)),
      );
}

/// Map of a ride's track, fitted to it. Loads `ride_track` lazily.
/// [interactive] false gives a static preview (feed cards).
class RideTrackMap extends StatelessWidget {
  final String rideId;
  final double height;
  final bool interactive;
  final bool showEndpoints;
  const RideTrackMap({
    super.key,
    required this.rideId,
    required this.height,
    this.interactive = false,
    this.showEndpoints = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: FutureBuilder<List<LatLng>>(
        future: context.read<RidesState>().rideTrack(rideId),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Container(
              color: const Color(0xFFE8EDE6),
              alignment: Alignment.center,
              child: const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          final pts = snap.data ?? const <LatLng>[];
          if (pts.length < 2) {
            return Container(
              color: const Color(0xFFE8EDE6),
              alignment: Alignment.center,
              child: Text(L('Route not available', 'Ruta no disponible'),
                  style: TextStyle(color: Colors.grey.shade600)),
            );
          }
          return FlutterMap(
            options: MapOptions(
              initialCameraFit: CameraFit.coordinates(
                coordinates: pts,
                padding: const EdgeInsets.all(24),
                maxZoom: 17,
              ),
              interactionOptions: InteractionOptions(
                flags: interactive
                    ? InteractiveFlag.all & ~InteractiveFlag.rotate
                    : InteractiveFlag.none,
              ),
            ),
            children: [
              rideTileLayer(),
              PolylineLayer(polylines: [
                Polyline(
                  points: pts,
                  color: Colors.white,
                  strokeWidth: 7,
                ),
                Polyline(
                  points: pts,
                  color: const Color(0xFFFC5200),
                  strokeWidth: 4,
                ),
              ]),
              if (showEndpoints)
                MarkerLayer(markers: [
                  _endpoint(pts.first, Colors.green),
                  _endpoint(pts.last, Colors.red),
                ]),
            ],
          );
        },
      ),
    );
  }

  Marker _endpoint(LatLng p, Color color) => Marker(
        point: p,
        width: 18,
        height: 18,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 3),
            ],
          ),
        ),
      );
}

/// A label + big value, used in stats rows.
class StatValue extends StatelessWidget {
  final String label;
  final String value;
  final double size;
  const StatValue(this.label, this.value, {super.key, this.size = 20});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(fontSize: size, fontWeight: FontWeight.bold)),
        ],
      );
}

/// Calls [onShown] whenever this widget becomes the visible tab of the
/// root IndexedStack (and once on first build if already visible).
class OnTabShown extends StatefulWidget {
  final VoidCallback onShown;
  final Widget child;
  const OnTabShown({super.key, required this.onShown, required this.child});

  @override
  State<OnTabShown> createState() => _OnTabShownState();
}

class _OnTabShownState extends State<OnTabShown> {
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = Visibility.of(context);
    if (visible && !_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onShown();
      });
    }
    _visible = visible;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
