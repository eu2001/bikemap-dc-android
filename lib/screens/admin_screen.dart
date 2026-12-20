import '../localization.dart';
import '../map_style.dart' show AppTileLayer;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models/poi.dart';
import '../widgets/point_community.dart' show AdminReportsScreen;
import 'admin/admin_messages_tab.dart' show openAdminChat;
import '../services/app_state.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  List<POI> _pending = [];
  bool _loading = true;
  String? _processingId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final rows = await context.read<AppState>().fetchPendingPOIs();
    if (!mounted) return;
    setState(() { _pending = rows; _loading = false; });
  }

  Future<void> _approve(POI poi) async {
    setState(() => _processingId = poi.id);
    await context.read<AppState>().approvePOI(poi);
    if (!mounted) return;
    setState(() {
      _pending.removeWhere((p) => p.id == poi.id);
      _processingId = null;
    });
  }

  Future<void> _reject(POI poi) async {
    final confirmed = await showDialog<bool>(context: context,
      builder: (_) => AlertDialog(
        title: Text(L('Reject this point?', '¿Rechazar este punto?')),
        content: Text(L('Permanently removes the point. It won\'t appear on the map or count toward the leaderboard.', 'Elimina el punto de forma permanente. No aparecerá en el mapa ni contará para el ranking.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L('Cancel', 'Cancelar'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: Text(L('Reject and delete', 'Rechazar y eliminar')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _processingId = poi.id);
    await context.read<AppState>().rejectPOI(poi);
    if (!mounted) return;
    setState(() {
      _pending.removeWhere((p) => p.id == poi.id);
      _processingId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFEFEFF4),
      child: SafeArea(
        child: Column(
          children: [
            // Header: refresh circle (left) + title + Fechar pill (right)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(L('Admin panel', 'Panel de admin'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(left: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 4, offset: const Offset(0, 1)),
                        ],
                      ),
                      child: IconButton(
                        onPressed: _reload,
                        icon: const Icon(Icons.refresh, color: Colors.black),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                    // Reports on points and photos (poi_reports).
                    IconButton(
                      tooltip: L('Reports', 'Denuncias'),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const AdminReportsScreen()),
                      ),
                      icon: const Icon(Icons.flag_outlined,
                          color: Colors.black),
                    ),
                    Container(
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 4, offset: const Offset(0, 1)),
                        ],
                      ),
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                        ),
                        child: Text(L('Close', 'Cerrar'),
                            style: TextStyle(fontSize: 16)),
                      ),
                    ),
                    ]),
                  ),
                ],
              ),
            ),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _pending.isEmpty
                      ? _empty()
                      : ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8, left: 4),
                              child: Text(
                                  L('${_pending.length} point(s) awaiting review', '${_pending.length} punto(s) pendiente(s) de revisión'),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                            ),
                            ..._pending.map(_card),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 100, height: 100,
            decoration: const BoxDecoration(
              color: Color(0xFF22C55E),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: const Icon(Icons.check, color: Colors.white, size: 56),
          ),
          const SizedBox(height: 18),
          Text(L('No pending points', 'Sin puntos pendientes'),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(L('All points have been reviewed.', 'Todos los puntos fueron revisados.'),
              style: TextStyle(color: Colors.black54, fontSize: 15)),
        ],
      ),
    );
  }

  Widget _card(POI poi) {
    final processing = _processingId == poi.id;
    // Parse the "🖼️ <url>" line we append in submitFurtoAlert/submitPOI so we
    // can render the bike photo before the admin approves/rejects.
    final imgMatch =
        RegExp(r'🖼️\s*(https?:\S+)').firstMatch(poi.description);
    final photoUrl = imgMatch?.group(1);
    final descNoUrl = imgMatch == null
        ? poi.description
        : poi.description.replaceAll(imgMatch.group(0)!, '').trim();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text(poi.type?.emoji ?? '📍', style: const TextStyle(fontSize: 32)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(poi.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(poi.type?.label ?? poi.typeRaw,
                        style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
            ]),
            if (photoUrl != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  photoUrl,
                  width: double.infinity,
                  height: 200,
                  fit: BoxFit.cover,
                  loadingBuilder: (_, child, p) {
                    if (p == null) return child;
                    return Container(
                      height: 200,
                      color: const Color(0xFFE5E5EA),
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    );
                  },
                  errorBuilder: (_, __, ___) => Container(
                    height: 200,
                    color: const Color(0xFFFEE2E2),
                    alignment: Alignment.center,
                    child: const Icon(Icons.broken_image,
                        color: Colors.black38),
                  ),
                ),
              ),
            ],
            _PendingPhotos(poiId: poi.id),
            const SizedBox(height: 10),
            SizedBox(
              height: 180,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: LatLng(poi.lat, poi.lng),
                    initialZoom: 17,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                    ),
                  ),
                  children: [
                    const AppTileLayer(),
                    MarkerLayer(markers: [
                      Marker(
                        point: LatLng(poi.lat, poi.lng),
                        width: 30, height: 30,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.9),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          alignment: Alignment.center,
                          child: Text(poi.type?.emoji ?? '📍',
                              style: const TextStyle(fontSize: 14)),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
            if (descNoUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(descNoUrl, style: const TextStyle(fontSize: 13)),
            ],
            const SizedBox(height: 6),
            Text(L('Submitted by: ${poi.authorUsername}', 'Enviado por: ${poi.authorUsername}'),
                style: const TextStyle(fontSize: 11, color: Colors.grey)),
            if (poi.authorId != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openAdminChat(context,
                      userId: poi.authorId!,
                      username: poi.authorUsername,
                      contextText: L('Point: ${poi.title}', 'Punto: ${poi.title}')),
                  icon: const Icon(Icons.mail_outline, size: 18),
                  label: Text(L('Message the author', 'Enviar mensaje al autor')),
                ),
              ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.close, color: Colors.red),
                  label: processing
                      ? const SizedBox(width: 14, height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.red))
                      : Text(L('Reject', 'Rechazar'), style: TextStyle(color: Colors.red)),
                  onPressed: processing ? null : () => _reject(poi),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.check),
                  label: processing
                      ? const SizedBox(width: 14, height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(L('Approve', 'Aprobar')),
                  style: FilledButton.styleFrom(backgroundColor: Colors.green),
                  onPressed: processing ? null : () => _approve(poi),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Photos sent with a point that is waiting for approval (poi_photos).
class _PendingPhotos extends StatefulWidget {
  final String poiId;
  _PendingPhotos({required this.poiId}) : super(key: ValueKey(poiId));

  @override
  State<_PendingPhotos> createState() => _PendingPhotosState();
}

class _PendingPhotosState extends State<_PendingPhotos> {
  late final _photos = context.read<AppState>().fetchPOIPhotos(widget.poiId);

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _photos,
        builder: (_, snap) => Column(children: [
          for (final p in snap.data ?? const [])
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(p.url,
                    width: double.infinity, height: 220, fit: BoxFit.contain),
              ),
            ),
        ]),
      );
}
