import '../theft_risk.dart';
import '../localization.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../app_state.dart';
import '../models.dart';
import 'profile_photo_picker.dart';
import '../screens/admin/admin_messages_tab.dart' show openAdminChat;

// Community features on map points: photos anyone can add, reporting a point
// or a photo, and sharing a point. Database: sql/09_reports_and_point_photos.sql.
// Mirrors PointCommunity.swift in the iOS app.

// ── Helpers ─────────────────────────────────────────────────────────────────

/// Global rect of the widget behind [context] (iPad share popover anchor).
Rect? _globalRect(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Opens a popup menu right below the widget behind [anchor].
Future<T?> _showMenuAt<T>(BuildContext anchor, List<PopupMenuEntry<T>> items) {
  final box = anchor.findRenderObject() as RenderBox;
  final overlay = Overlay.of(anchor).context.findRenderObject() as RenderBox;
  final position = RelativeRect.fromRect(
    Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    ),
    Offset.zero & overlay.size,
  );
  return showMenu<T>(context: anchor, position: position, items: items);
}

PopupMenuItem<String> _menuItem(String value, IconData icon, String label,
    {bool destructive = false}) {
  final color = destructive ? Colors.red : null;
  return PopupMenuItem<String>(
    value: value,
    child: Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: color)),
      ],
    ),
  );
}

/// Opens the system share sheet with the point's text.
Future<void> sharePOI(POI poi, {Rect? origin}) async {
  try {
    await SharePlus.instance.share(
      ShareParams(text: poi.shareText, sharePositionOrigin: origin),
    );
  } catch (e) {
    debugPrint('sharePOI error: $e');
  }
}

/// Report a point ([photo] and [legacyPhotoUrl] null), one of its photos, or
/// the photo kept inside the description of older points ([legacyPhotoUrl]).
Future<void> showReportSheet(
  BuildContext context, {
  required POI poi,
  PoiPhoto? photo,
  String? legacyPhotoUrl,
}) async {
  final state = context.read<AppState>();
  if (!state.isLoggedIn) {
    state.showToast(L('Sign in to report.', 'Inicia sesión para reportar.'));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ReportSheet(poi: poi, photo: photo, legacyPhotoUrl: legacyPhotoUrl),
  );
}

// ── Three small round buttons at the bottom of the point card ──────────────

/// "Adicionado por …": the admin account shows as the BikeMap team.
String poiAuthorName(POI poi) =>
    _importNames.contains(poi.author) ? L('BikeMap team', 'Equipo BikeMap') : poi.author;

/// Author names used by our own data imports (no user account).
const _importNames = {'admin', 'osm', 'tembici', 'infosiga', 'curated'};

/// Share, report and info, as 44 px round icon buttons with no labels.
class POICardActions extends StatelessWidget {
  final POI poi;
  const POICardActions({super.key, required this.poi});

  Widget _round(BuildContext anchor,
      {required IconData icon,
      required String tooltip,
      required VoidCallback onTap,
      Color color = const Color(0xFF1D4ED8)}) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          color: Colors.grey.shade200,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(icon, size: 20, color: color),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Builder(
          builder: (anchor) => _round(anchor,
              icon: Icons.ios_share,
              tooltip: L('Share place', 'Compartir lugar'),
              onTap: () => sharePOI(poi, origin: _globalRect(anchor))),
        ),
        const SizedBox(width: 14),
        Builder(
          builder: (anchor) => _round(anchor,
              icon: Icons.flag_outlined,
              tooltip: L('Report an error at this place', 'Reportar un error en este lugar'),
              color: Colors.orange.shade800,
              onTap: () => showReportSheet(anchor, poi: poi)),
        ),
        const SizedBox(width: 14),
        Builder(
          builder: (anchor) => _round(anchor,
              icon: Icons.info_outline,
              tooltip: L('Place info', 'Información del lugar'),
              onTap: () => _showMenuAt<void>(anchor, [
                    PopupMenuItem<void>(
                      enabled: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(poi.poiType.label,
                              style: TextStyle(
                                  fontSize: 12, color: poi.poiType.color)),
                          const SizedBox(height: 2),
                          Text(L('Added by ${poiAuthorName(poi)}', 'Agregado por ${poiAuthorName(poi)}'),
                              style: const TextStyle(
                                  fontSize: 14, color: Colors.black87)),
                          if (poi.source != null) ...[
                            const SizedBox(height: 2),
                            Text(L('Source: ${poi.source}', 'Fuente: ${poi.source}'),
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.black54)),
                          ],
                          if (poi.type == POIType.secure_parking)
                            TheftRiskCard(latLng: poi.latLng, style: RiskCardStyle.info),
                        ],
                      ),
                    ),
                  ])),
        ),
      ],
    );
  }
}

// ── Small dark round "⋯" over a photo ───────────────────────────────────────

class PhotoMenuButton extends StatelessWidget {
  final VoidCallback onReport;

  /// Null hides "Excluir foto" (not the author and not admin).
  final VoidCallback? onDelete;
  final double size;
  final Color background;

  const PhotoMenuButton({
    super.key,
    required this.onReport,
    this.onDelete,
    this.size = 32,
    this.background = Colors.black54,
  });

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: L('Photo options', 'Opciones de la foto'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            final choice = await _showMenuAt<String>(anchor, [
              _menuItem('report', Icons.flag_outlined, L('Report photo', 'Denunciar foto')),
              if (onDelete != null)
                _menuItem('delete', Icons.delete_outline, L('Delete photo', 'Eliminar foto'),
                    destructive: true),
            ]);
            if (choice == 'report') onReport();
            if (choice == 'delete') onDelete?.call();
          },
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: background, shape: BoxShape.circle),
              child: Icon(Icons.more_horiz, color: Colors.white, size: size * 0.55),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Report form ─────────────────────────────────────────────────────────────

class _ReportSheet extends StatefulWidget {
  final POI poi;
  final PoiPhoto? photo;
  final String? legacyPhotoUrl;

  const _ReportSheet({required this.poi, this.photo, this.legacyPhotoUrl});

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  ReportReason? _reason;
  final _details = TextEditingController();
  bool _sending = false;
  String? _error;

  bool get _isPhoto => widget.photo != null || widget.legacyPhotoUrl != null;

  bool get _canSend {
    if (_reason == null || _sending) return false;
    return _reason != ReportReason.other || _details.text.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) return;
    setState(() { _sending = true; _error = null; });
    final state = context.read<AppState>();
    var text = _details.text;
    if (widget.legacyPhotoUrl != null) {
      text = '[Photo in the description: ${widget.legacyPhotoUrl}] $text';
    }
    try {
      await state.reportPOI(
        poiId: widget.poi.id,
        photoId: widget.photo?.id,
        reason: reason,
        details: text,
      );
      state.showToast(L('✅ Thanks! Your report was sent.', '✅ ¡Gracias! Tu denuncia fue enviada.'));
      if (mounted) Navigator.pop(context);
    } on AlreadyReportedException catch (e) {
      state.showToast('ℹ️ $e');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('reportPOI error: $e');
      if (mounted) {
        setState(() => _error = L('Couldn\'t send. Check your internet and try again.', 'No se pudo enviar. Revisa tu internet e inténtalo de nuevo.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reasons = _isPhoto ? ReportReason.forPhoto : ReportReason.forPoint;
    const sectionStyle = TextStyle(
        fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black54);
    const footerStyle = TextStyle(fontSize: 12, color: Colors.black45);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(L('Cancel', 'Cancelar')),
                  ),
                  Expanded(
                    child: Text(
                      _isPhoto ? L('Report photo', 'Denunciar foto') : L('Report a problem', 'Reportar un problema'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 80),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _isPhoto
                    ? L('What\'s wrong with the photo?', '¿Qué tiene de malo la foto?')
                    : L('What\'s wrong with this place?', '¿Qué tiene de malo este lugar?'),
                style: sectionStyle,
              ),
              const SizedBox(height: 4),
              for (final r in reasons)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    _reason == r ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: _reason == r ? const Color(0xFF1A56DB) : Colors.grey,
                  ),
                  title: Text(r.label, style: const TextStyle(fontSize: 15)),
                  onTap: _sending ? null : () => setState(() => _reason = r),
                ),
              Text(
                _isPhoto
                    ? L('The team will review it. Photos reported by several people are taken down right away.', 'El equipo lo revisará. Las fotos denunciadas por varias personas se retiran de inmediato.')
                    : L('The team will review it and fix the map.', 'El equipo lo revisará y corregirá el mapa.'),
                style: footerStyle,
              ),
              const SizedBox(height: 16),
              Text(
                _reason == ReportReason.other
                    ? L('Tell us what happened *', 'Cuéntanos qué pasó *')
                    : L('Details (optional)', 'Detalles (opcional)'),
                style: sectionStyle,
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _details,
                minLines: 2,
                maxLines: 5,
                enabled: !_sending,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: L('E.g., the bike rack was removed in 2025', 'Ej.: el biciestacionamiento fue retirado en 2025'),
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(_error!,
                          style: const TextStyle(color: Colors.orange, fontSize: 13)),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _canSend ? _send : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _sending
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(L('Sending...', 'Enviando...'), style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(width: 10),
                          const SizedBox(
                            width: 16, height: 16,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                          ),
                        ],
                      )
                    : Text(L('Send', 'Enviar'), style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Photos on a point ───────────────────────────────────────────────────────

/// Photo strip at the top of the point card: the photo kept in the
/// description ([legacyPhotoUrl], e.g. furto reports) plus community photos.
/// Tap opens the viewer; long press reports (or deletes, for the author or an
/// admin). Ends with an "Adicionar" tile where the type allows photos; with
/// no photos it is a dashed "Adicionar uma foto" box, or nothing at all.
/// Give it `key: ValueKey(poi.id)`.
class POIPhotosSection extends StatefulWidget {
  final POI poi;
  final String? legacyPhotoUrl;
  const POIPhotosSection({super.key, required this.poi, this.legacyPhotoUrl});

  @override
  State<POIPhotosSection> createState() => _POIPhotosSectionState();
}

class _POIPhotosSectionState extends State<POIPhotosSection> {
  List<PoiPhoto> _photos = [];
  bool _loaded = false;
  bool _uploading = false;

  POI get _poi => widget.poi;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(POIPhotosSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.poi.id != widget.poi.id) {
      _photos = [];
      _loaded = false;
      _load();
    }
  }

  Future<void> _load() async {
    final poiId = _poi.id;
    final photos = await context.read<AppState>().fetchPOIPhotos(poiId);
    if (!mounted || poiId != _poi.id) return;
    setState(() { _photos = photos; _loaded = true; });
  }

  bool _canDelete(AppState state, PoiPhoto photo) =>
      state.isAdmin || (photo.userId != null && photo.userId == state.currentUserId);

  Future<void> _add() async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      state.showToast(L('Sign in to add photos.', 'Inicia sesión para agregar fotos.'));
      return;
    }
    final choice = await choosePhoto(context, purpose: PhotoPurpose.point);
    final bytes = choice?.bytes;
    if (bytes == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final photo = await state.addPOIPhoto(poiId: _poi.id, bytes: bytes);
      if (mounted) setState(() => _photos = [..._photos, photo]);
      state.showToast(L('📷 Photo added. Thanks!', '📷 Foto agregada. ¡Gracias!'));
    } catch (e) {
      debugPrint('addPOIPhoto error: $e');
      state.showToast(L('❌ Couldn\'t send the photo.', '❌ No se pudo enviar la foto.'));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _report(PoiPhoto photo) {
    if (!mounted) return;
    showReportSheet(context, poi: _poi, photo: photo);
  }

  Future<void> _delete(PoiPhoto photo) async {
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete this photo?', '¿Eliminar esta foto?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Delete photo', 'Eliminar foto')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final state = context.read<AppState>();
    try {
      await state.deletePOIPhoto(photo);
      if (mounted) {
        setState(() => _photos = _photos.where((p) => p.id != photo.id).toList());
      }
    } catch (e) {
      debugPrint('deletePOIPhoto error: $e');
      state.showToast(L('❌ Couldn\'t delete the photo.', '❌ No se pudo eliminar la foto.'));
    }
  }

  void _view(PoiPhoto photo, bool canDelete) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PhotoViewer(
          url: photo.url,
          onReport: () => _report(photo),
          onDelete: canDelete ? () => _delete(photo) : null,
        ),
      ),
    );
  }

  static const double _stripHeight = 190;
  static const double _addTileWidth = 84;

  void _viewLegacy(String url) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PhotoViewer(
          url: url,
          onReport: () {
            if (mounted) showReportSheet(context, poi: _poi, legacyPhotoUrl: url);
          },
        ),
      ),
    );
  }

  Future<void> _longPressMenu(BuildContext anchor,
      {required VoidCallback onReport, VoidCallback? onDelete}) async {
    final choice = await _showMenuAt<String>(anchor, [
      _menuItem('report', Icons.flag_outlined, L('Report photo', 'Denunciar foto')),
      if (onDelete != null)
        _menuItem('delete', Icons.delete_outline, L('Delete photo', 'Eliminar foto'), destructive: true),
    ]);
    if (choice == 'report') onReport();
    if (choice == 'delete') onDelete?.call();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final allows = _poi.poiType.allowsPhotos;
    final legacy = widget.legacyPhotoUrl;

    // One builder per photo (legacy first), given the tile width.
    final tiles = <Widget Function(double width)>[
      if (legacy != null)
        (w) => _tile(
              url: legacy,
              width: w,
              onTap: () => _viewLegacy(legacy),
              onReport: () => showReportSheet(context, poi: _poi, legacyPhotoUrl: legacy),
            ),
      for (final photo in _photos)
        (w) {
          final canDelete = _canDelete(state, photo);
          return _tile(
            url: photo.url,
            width: w,
            onTap: () => _view(photo, canDelete),
            onReport: () => _report(photo),
            onDelete: canDelete ? () => _delete(photo) : null,
          );
        },
    ];

    if (tiles.isEmpty) {
      // Nothing to show until we know there are no community photos.
      if (!allows || !_loaded) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _addBox(),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: _stripHeight,
        child: LayoutBuilder(
          builder: (_, box) {
            if (tiles.length == 1) {
              // A single photo takes the full width (minus the add tile).
              final w = allows ? box.maxWidth - _addTileWidth - 8 : box.maxWidth;
              return Row(
                children: [
                  tiles.first(w),
                  if (allows) ...[const SizedBox(width: 8), _addTile()],
                ],
              );
            }
            final w = (box.maxWidth * 0.8).clamp(160.0, 280.0);
            return ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tiles.length + (allows ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => i < tiles.length ? tiles[i](w) : _addTile(),
            );
          },
        ),
      ),
    );
  }

  Widget _tile({
    required String url,
    required double width,
    required VoidCallback onTap,
    required VoidCallback onReport,
    VoidCallback? onDelete,
  }) {
    return Builder(
      builder: (anchor) => GestureDetector(
        onTap: onTap,
        onLongPress: () =>
            _longPressMenu(anchor, onReport: onReport, onDelete: onDelete),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: CachedNetworkImage(
            imageUrl: url,
            width: width,
            height: _stripHeight,
            fit: BoxFit.cover,
            placeholder: (_, _) => Container(
              color: Colors.grey.shade100,
              alignment: Alignment.center,
              child: const SizedBox(
                width: 22, height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            errorWidget: (_, _, _) => Container(
              color: Colors.grey.shade100,
              alignment: Alignment.center,
              child: Text(L('Photo unavailable', 'Foto no disponible'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ),
          ),
        ),
      ),
    );
  }

  /// Small "📷 Adicionar" tile at the end of the strip.
  Widget _addTile() {
    return Semantics(
      button: true,
      label: L('Add photo', 'Agregar foto'),
      excludeSemantics: true,
      child: Material(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _uploading ? null : _add,
          child: SizedBox(
            width: _addTileWidth,
            height: _stripHeight,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _uploading
                    ? const SizedBox(
                        width: 20, height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('📷', style: TextStyle(fontSize: 22)),
                const SizedBox(height: 6),
                Text(L('Add', 'Agregar'),
                    style: TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Dashed "Adicionar uma foto" box shown when the point has no photos.
  Widget _addBox() {
    return CustomPaint(
      foregroundPainter: _DashedRRectPainter(color: Colors.grey.shade400),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _uploading ? null : _add,
          child: SizedBox(
            height: 64,
            width: double.infinity,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _uploading
                    ? const SizedBox(
                        width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(Icons.photo_camera_outlined,
                        size: 22, color: Colors.grey.shade600),
                const SizedBox(width: 8),
                Text(L('Add a photo', 'Agregar una foto'),
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade700)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dashed rounded-rectangle outline (no extra package needed).
class _DashedRRectPainter extends CustomPainter {
  final Color color;
  const _DashedRRectPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final rrect = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.75), const Radius.circular(14));
    final path = Path()..addRRect(rrect);
    const dash = 6.0, gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) => old.color != color;
}

/// Full-screen photo with report / delete.
class PhotoViewer extends StatelessWidget {
  final String url;
  final VoidCallback onReport;
  final VoidCallback? onDelete;

  const PhotoViewer({super.key, required this.url, required this.onReport, this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              child: Center(
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.contain,
                  placeholder: (_, _) => const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                  errorWidget: (_, _, _) =>
                      const Icon(Icons.image_outlined, color: Colors.white54, size: 48),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.15),
                      shape: const CircleBorder(),
                      child: IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        tooltip: L('Close', 'Cerrar'),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                  ),
                  const Spacer(),
                  PhotoMenuButton(
                    size: 44,
                    background: Colors.white.withValues(alpha: 0.15),
                    onReport: () {
                      Navigator.pop(context);
                      onReport();
                    },
                    onDelete: onDelete == null
                        ? null
                        : () {
                            Navigator.pop(context);
                            onDelete!();
                          },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Admin: reports ──────────────────────────────────────────────────────────

class AdminReportsScreen extends StatefulWidget {
  /// Inside the admin panel (Denúncias → Pontos e fotos): no app bar.
  final bool embedded;
  const AdminReportsScreen({super.key, this.embedded = false});

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  List<AdminReportRow>? _reports;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final reports = await context.read<AppState>().fetchOpenReports();
    if (mounted) setState(() => _reports = reports);
  }

  Future<void> _act(AdminReportRow r, Future<void> Function() work) async {
    setState(() => _busy = r.id);
    try {
      await work();
      await _reload();
    } catch (e) {
      debugPrint('admin report action error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L('❌ Couldn\'t finish.', '❌ No se pudo completar.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _confirmDeletePoint(AdminReportRow r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete this place from the map?', '¿Eliminar este lugar del mapa?')),
        content: Text(L('Removes the place for all users. This can\'t be undone.', 'Elimina el lugar para todos los usuarios. No se puede deshacer.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(L('Delete point', 'Eliminar punto')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final state = context.read<AppState>();
    await _act(r, () async {
      final poi = state.pois.where((p) => p.id == r.poiId).firstOrNull ??
          POI(
            id: r.poiId,
            typeRaw: r.poiType,
            lat: 0,
            lng: 0,
            title: r.poiTitle,
            description: '',
            authorUsername: '',
          );
      await state.adminDeletePOI(poi); // its reports go with it
    });
  }

  @override
  Widget build(BuildContext context) {
    final reports = _reports;
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(L('Reports', 'Denuncias')),
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              elevation: 0,
            ),
      body: reports == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _reload,
              child: reports.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(height: 160),
                        Icon(Icons.verified_outlined, size: 48, color: Colors.grey),
                        SizedBox(height: 12),
                        Text(L('No reports', 'Sin denuncias'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                        SizedBox(height: 4),
                        Text(L('All good here.', 'Todo en orden por aquí.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey)),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      itemCount: reports.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => _card(reports[i]),
                    ),
            ),
    );
  }

  Widget _card(AdminReportRow r) {
    final state = context.read<AppState>();
    final type = POIType.fromString(r.poiType) ?? POIType.secure_parking;
    final photo = r.photo;
    final busy = _busy == r.id;
    final disabled = _busy != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(type.emoji, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(r.poiTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(photo == null ? Icons.place_outlined : Icons.image_outlined,
                    size: 16, color: Colors.orange),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    photo == null ? L('Place: ${r.reasonLabel}', 'Lugar: ${r.reasonLabel}') : L('Photo: ${r.reasonLabel}', 'Foto: ${r.reasonLabel}'),
                    style: const TextStyle(fontSize: 13, color: Colors.orange),
                  ),
                ),
              ],
            ),
            if (r.details != null && r.details!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(r.details!,
                  style: const TextStyle(fontSize: 13, color: Colors.black54)),
            ],
            if (photo != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: CachedNetworkImage(
                    imageUrl: photo.url,
                    fit: BoxFit.contain,
                    placeholder: (_, _) => const SizedBox(
                      height: 120,
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                    errorWidget: (_, _, _) => Container(
                      padding: const EdgeInsets.all(10),
                      color: Colors.grey.shade100,
                      child: Text(L('Photo unavailable', 'Foto no disponible'),
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    ),
                  ),
                ),
              ),
              if (photo.status == 'hidden') ...[
                const SizedBox(height: 4),
                Text(L('Automatically hidden (3+ reports)', 'Oculto automáticamente (3+ denuncias)'),
                    style: TextStyle(fontSize: 12, color: Colors.red)),
              ],
            ],
            // Photo reports → the photo's author; point reports → the
            // point's author.
            if ((photo?.userId ?? r.poiAuthorId) != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openAdminChat(context,
                      userId: (photo?.userId ?? r.poiAuthorId)!,
                      contextText: L('Place: ${r.poiTitle}', 'Lugar: ${r.poiTitle}')),
                  icon: const Icon(Icons.mail_outline, size: 18),
                  label: Text(L('Message the author', 'Enviar mensaje al autor')),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (photo != null) ...[
                  OutlinedButton(
                    onPressed: disabled
                        ? null
                        : () => _act(r, () async {
                              await state.setPOIPhotoVisible(photo.id);
                              await state.resolveReports(poiId: r.poiId, photoId: photo.id);
                            }),
                    child: Text(L('Keep photo', 'Conservar foto')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: disabled
                        ? null
                        : () => _act(r, () => state.deletePOIPhoto(photo)),
                    style: FilledButton.styleFrom(backgroundColor: Colors.red),
                    child: Text(L('Delete photo', 'Eliminar foto')),
                  ),
                ] else ...[
                  OutlinedButton(
                    onPressed: disabled
                        ? null
                        : () => _act(r, () => state.resolveReports(poiId: r.poiId)),
                    child: Text(L('Resolved', 'Resuelta')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: disabled ? null : () => _confirmDeletePoint(r),
                    style: FilledButton.styleFrom(backgroundColor: Colors.red),
                    child: Text(L('Delete point', 'Eliminar punto')),
                  ),
                ],
                if (busy) ...[
                  const SizedBox(width: 10),
                  const SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
