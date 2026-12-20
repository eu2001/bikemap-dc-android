import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models.dart';
import 'point_community.dart';
import 'poi_check_section.dart';

// Furto reports embed the photo URL in the description as either
// `🖼️ <url>` (iOS) or `📷 <url>` (legacy Flutter). Render the photo as an
// image and strip the URL from the displayed text so it doesn't show as a
// raw link.
final _photoRegex = RegExp(r'(?:🖼️|📷)\s*(https?://\S+)');
String? _extractPhotoUrl(String text) =>
    _photoRegex.firstMatch(text)?.group(1);

// Never show raw "Lat: x.xxx Lng: y.yyy" left in old/imported descriptions.
final _coordRegex = RegExp(
    r'\s*\b(lat(itude)?|lng|long|longitude)\s*[:=]?\s*-?\d+\.\d+\b[,\s]*',
    caseSensitive: false);
String _cleanDescription(String text) => text
    .replaceAll(_photoRegex, '')
    .replaceAll(_coordRegex, ' ')
    .trim();

/// Card shown when a point is tapped on the map. Top to bottom: photos (or
/// an "Adicionar uma foto" box), title with the round "Como chegar" button,
/// description, and three small buttons (share, report, info). Admin edit /
/// delete sit in one small menu at the top. Mirrors POIDetailView (iOS).
class POIDetailCard extends StatelessWidget {
  final POI poi;
  final VoidCallback onClose;
  final VoidCallback? onRoute;  // round blue "Como chegar" button
  final VoidCallback? onEdit;   // != null → admin menu shows "Editar"
  final VoidCallback? onDelete; // != null → admin menu shows "Excluir"
  final bool routeLoading;
  final String? routeError;

  const POIDetailCard({
    super.key,
    required this.poi,
    required this.onClose,
    this.onRoute,
    this.onEdit,
    this.onDelete,
    this.routeLoading = false,
    this.routeError,
  });

  @override
  Widget build(BuildContext context) {
    final legacyPhoto = _extractPhotoUrl(poi.description);
    final description = _cleanDescription(poi.description);
    final hasAdmin = onEdit != null || onDelete != null;

    return Material(
      borderRadius: BorderRadius.circular(16),
      elevation: 8,
      color: Colors.white,
      // Photos can make the card tall: keep it on screen and scroll inside.
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.6),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top bar: admin menu (left) and close (right).
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    if (hasAdmin) _adminMenu(),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: L('Close', 'Cerrar'),
                      onPressed: onClose,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),

              // 1. Photos on top (or the dashed "Adicionar uma foto" box).
              POIPhotosSection(
                  key: ValueKey(poi.id), poi: poi, legacyPhotoUrl: legacyPhoto),

              // 2. Title with the round route button on its side.
              Row(
                children: [
                  Expanded(
                    child: Text(poi.title,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 19)),
                  ),
                  if (poi.canBeFavorite) ...[
                    const SizedBox(width: 12),
                    FavoriteButton(poi: poi),
                  ],
                  if (onRoute != null) ...[
                    const SizedBox(width: 12),
                    _routeButton(),
                  ],
                ],
              ),
              if (routeError != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        size: 14, color: Colors.orange),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(routeError!,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.orange)),
                    ),
                  ],
                ),
              ],

              // 3. Description.
              if (description.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(description,
                    style: const TextStyle(
                        color: Colors.black54, fontSize: 15)),
              ],

              // 4. Bicicletários: "Como está este bicicletário?"
              if (poiSupportsCheck(poi))
                PoiCheckSection(key: ValueKey('check-${poi.id}'), poi: poi),

              // 5. Share / report / info.
              const SizedBox(height: 14),
              POICardActions(poi: poi),
            ],
          ),
        ),
      ),
    );
  }

  Widget _routeButton() {
    return Tooltip(
      message: L('Directions', 'Cómo llegar'),
      child: Semantics(
        button: true,
        label: L('Directions', 'Cómo llegar'),
        excludeSemantics: true,
        child: Material(
          color: const Color(0xFF1D4ED8),
          shape: const CircleBorder(),
          elevation: 3,
          shadowColor: const Color(0x661D4ED8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: routeLoading ? null : onRoute,
            child: SizedBox(
              width: 52,
              height: 52,
              child: Center(
                child: routeLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Icon(Icons.directions,
                        color: Colors.white, size: 28),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _adminMenu() {
    return PopupMenuButton<String>(
      tooltip: L('Administration', 'Administración'),
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.edit_outlined, size: 20, color: Color(0xFF1A56DB)),
      onSelected: (v) {
        if (v == 'edit') onEdit?.call();
        if (v == 'delete') onDelete?.call();
      },
      itemBuilder: (_) => [
        if (onEdit != null)
          PopupMenuItem(
            value: 'edit',
            child: Row(children: [
              Icon(Icons.edit, size: 20),
              SizedBox(width: 12),
              Text(L('Edit', 'Editar')),
            ]),
          ),
        if (onDelete != null)
          PopupMenuItem(
            value: 'delete',
            child: Row(children: [
              Icon(Icons.delete_outline, size: 20, color: Colors.red),
              SizedBox(width: 12),
              Text(L('Delete place from map', 'Eliminar lugar del mapa'), style: TextStyle(color: Colors.red)),
            ]),
          ),
      ],
    );
  }
}

/// Round heart button next to "Como chegar": outline grey / filled pink.
/// Mirrors FavoriteButton (iOS).
class FavoriteButton extends StatelessWidget {
  final POI poi;
  const FavoriteButton({super.key, required this.poi});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final fav = state.isFavorite(poi);
    final label = fav ? L('Remove from favorites', 'Quitar de favoritos') : L('Add to favorites', 'Agregar a favoritos');
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: const Color(0xFFF2F2F7),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.read<AppState>().toggleFavorite(poi),
            child: SizedBox(
              width: 52,
              height: 52,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, anim) =>
                      ScaleTransition(scale: anim, child: child),
                  child: Icon(
                    fav ? Icons.favorite : Icons.favorite_border,
                    key: ValueKey(fav),
                    color: fav ? Colors.pink : Colors.grey.shade600,
                    size: 26,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
