import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../ride_models.dart';
import '../rides_state.dart';
import '../widgets/ride_widgets.dart';
import '../moderation.dart' show ProfileAvatar;
import '../bottom_gap.dart';

/// One ride: map fitted to the track, numbers and — for my own rides —
/// rename / visibility / delete.
class RideDetailScreen extends StatelessWidget {
  final RideSummary ride;
  const RideDetailScreen({super.key, required this.ride});

  Future<void> _rename(BuildContext context) async {
    final rides = context.read<RidesState>();
    final ctrl = TextEditingController(text: ride.title);
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Rename ride', 'Renombrar paseo')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: L('Title', 'Título')),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(L('Cancel', 'Cancelar'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: Text(L('Save', 'Guardar'))),
        ],
      ),
    );
    ctrl.dispose();
    final t = title?.trim();
    if (t == null || t.isEmpty || t == ride.title) return;
    await rides.updateRide(ride, title: t);
  }

  Future<void> _delete(BuildContext context) async {
    final rides = context.read<RidesState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete ride?', '¿Eliminar paseo?')),
        content: Text(
            L('The ride and its route will be erased. This can\'t be undone.', 'El paseo y su ruta se borrarán. Esto no se puede deshacer.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Delete', 'Eliminar')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (await rides.deleteRide(ride) && context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild when the ride is renamed / its visibility changes.
    context.watch<RidesState>();
    final title = ride.title.isEmpty ? L('Ride', 'Paseo') : ride.title;

    return WithToast(
      child: Scaffold(
        backgroundColor: const Color(0xFFF2F2F7),
        appBar: AppBar(
          title: Text(title, overflow: TextOverflow.ellipsis),
          backgroundColor: const Color(0xFFF2F2F7),
          foregroundColor: Colors.black,
          elevation: 0,
          actions: [
            if (ride.isMine)
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'rename') _rename(context);
                  if (v == 'delete') _delete(context);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'rename',
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text(L('Rename', 'Renombrar')),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(Icons.delete_outline, color: Colors.red),
                      title: Text(L('Delete', 'Eliminar'),
                          style: TextStyle(color: Colors.red)),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + bottomGap(context)),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: RideTrackMap(
                rideId: ride.id,
                height: 300,
                interactive: true,
                showEndpoints: ride.isMine,
              ),
            ),
            if (!ride.isMine)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  L('The start and end of the route are hidden for privacy.', 'El inicio y el final de la ruta se ocultan por privacidad.'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ),
            const SizedBox(height: 12),
            // ── Owner + date ────────────────────────────────────────────────
            RideCard(
              child: Row(
                children: [
                  ProfileAvatar(
                      avatarUrl: ride.avatarUrl,
                      assetAvatar: ride.avatar,
                      size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ride.isMine ? L('You', 'Tú') : ride.username,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                        Text(formatRideDate(ride.startedAt),
                            style: TextStyle(
                                fontSize: 13, color: Colors.grey.shade600)),
                      ],
                    ),
                  ),
                  Icon(visibilityIcon(ride.visibility),
                      size: 20, color: Colors.grey.shade600),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // ── Numbers ─────────────────────────────────────────────────────
            RideCard(
              child: Row(
                children: [
                  Expanded(
                      child: StatValue(L('Distance', 'Distancia'), formatKm(ride.km, decimals: 2))),
                  Expanded(
                      child: StatValue(
                          L('Moving time', 'Tiempo en movimiento'), formatDuration(ride.durationS))),
                  Expanded(
                      child: StatValue(L('Avg. speed', 'Vel. promedio'),
                          '${formatDecimal(ride.avgKmh * milesPerKm)} mph')),
                ],
              ),
            ),
            // ── Curtidas ────────────────────────────────────────────────────
            SectionTitle(L('Likes', 'Me gusta')),
            _RideLikesSection(ride: ride),
            // ── Visibility (my rides) ───────────────────────────────────────
            if (ride.isMine) ...[
              SectionTitle(L('Who can see', 'Quién puede ver')),
              SegmentedButton<RideVisibility>(
                segments: [
                  for (final v in RideVisibility.values)
                    ButtonSegment(
                        value: v,
                        icon: Icon(visibilityIcon(v)),
                        label: Text(v.label)),
                ],
                selected: {ride.visibility},
                onSelectionChanged: (s) => context
                    .read<RidesState>()
                    .updateRide(ride, visibility: s.first),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () => _rename(context),
                icon: const Icon(Icons.edit_outlined),
                label: Text(L('Rename', 'Renombrar')),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => _delete(context),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                icon: const Icon(Icons.delete_outline),
                label: Text(L('Delete ride', 'Eliminar paseo')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Curtidas" sheet: who liked a ride (only friends' names are shown).
Future<void> showRideLikersSheet(BuildContext context, String rideId) {
  final rides = context.read<RidesState>();
  final myId = context.read<AppState>().currentUserId;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => FutureBuilder<List<RideLiker>?>(
        future: rides.rideLikers(rideId),
        builder: (ctx, snap) {
          final loading = snap.connectionState != ConnectionState.done;
          final people = snap.data ?? const <RideLiker>[];
          return ListView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(0, 0, 0, 24 + bottomGap(ctx)),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(L('Likes', 'Me gusta'),
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                for (final p in people)
                  ListTile(
                    leading: ProfileAvatar(
                        avatarUrl: p.avatarUrl,
                        assetAvatar: p.avatar,
                        size: 36),
                    title: Text(p.userId == myId
                        ? L('You', 'Tú')
                        : (p.username.isEmpty ? '—' : p.username)),
                    trailing: const Icon(Icons.favorite, color: Colors.red),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Text(L('Only your friends\' names are shown.', 'Solo aparecen los nombres de tus amigos.'),
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

/// Likes on the ride detail screen: like button (not on my rides) and the
/// list of who liked it.
class _RideLikesSection extends StatefulWidget {
  final RideSummary ride;
  const _RideLikesSection({required this.ride});

  @override
  State<_RideLikesSection> createState() => _RideLikesSectionState();
}

class _RideLikesSectionState extends State<_RideLikesSection> {
  List<RideLiker> _people = [];
  bool _liked = false;
  bool _loaded = false;
  bool _busy = false;

  String? get _myId => context.read<AppState>().currentUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final people =
        await context.read<RidesState>().rideLikers(widget.ride.id) ?? [];
    if (!mounted) return;
    final me = _myId;
    setState(() {
      _people = people;
      _liked = people.any((p) => p.userId == me);
      _loaded = true;
    });
  }

  Future<void> _toggle() async {
    if (_busy) return;
    _busy = true;
    HapticFeedback.lightImpact();
    final rides = context.read<RidesState>();
    final r = await rides.toggleRideLike(widget.ride.id);
    if (r != null) {
      if (mounted) setState(() => _liked = r.liked);
      rides.syncFeedLike(widget.ride.id, r.liked, r.count);
    } else {
      rides.app.showToast(L('Couldn\'t like this right now.', 'No se pudo dar me gusta ahora.'));
    }
    await _load();
    _busy = false;
  }

  @override
  Widget build(BuildContext context) {
    final me = _myId;
    return RideCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.ride.isMine)
            ListTile(
              onTap: _toggle,
              leading: Icon(_liked ? Icons.favorite : Icons.favorite_border,
                  color: _liked
                      ? Colors.red
                      : Theme.of(context).colorScheme.primary),
              title: Text(_liked ? L('You liked', 'Te gustó') : L('Like ride', 'Dar me gusta al paseo'),
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _liked
                          ? Colors.red
                          : Theme.of(context).colorScheme.primary)),
            ),
          if (!_loaded)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2))),
            )
          else if (_people.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Text(
                  widget.ride.isMine
                      ? L('No likes yet.', 'Nadie ha dado me gusta aún.')
                      : L('Be the first to like.', 'Sé el primero en dar me gusta.'),
                  style: TextStyle(color: Colors.grey.shade600)),
            )
          else
            for (final p in _people)
              ListTile(
                dense: true,
                leading: ProfileAvatar(
                    avatarUrl: p.avatarUrl, assetAvatar: p.avatar, size: 30),
                title: Text(
                    p.userId == me
                        ? L('You', 'Tú')
                        : (p.username.isEmpty ? '—' : p.username),
                    style: const TextStyle(fontSize: 15)),
                trailing:
                    const Icon(Icons.favorite, color: Colors.red, size: 16),
              ),
        ],
      ),
    );
  }
}
