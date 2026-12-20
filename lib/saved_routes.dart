import 'localization.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'app_state.dart' show supabase;
import 'models.dart';

// "Rotas salvas": table public.saved_routes (own rows only, max 20).
// from_lat / from_lng null = "Minha localização".

class SavedRoute {
  final String id;
  final String name;
  final String? fromName;
  final double? fromLat;
  final double? fromLng;
  final String toName;
  final double toLat;
  final double toLng;

  const SavedRoute({
    required this.id,
    required this.name,
    this.fromName,
    this.fromLat,
    this.fromLng,
    required this.toName,
    required this.toLat,
    required this.toLng,
  });

  bool get fromMyLocation => fromLat == null || fromLng == null;

  String get fromLabel =>
      fromMyLocation ? L('My location', 'Mi ubicación') : (fromName ?? L('From', 'Origen'));

  /// null = "Minha localização".
  RouteDestination? get origin => fromMyLocation
      ? null
      : RouteDestination(name: fromLabel, latLng: LatLng(fromLat!, fromLng!));

  RouteDestination get destination =>
      RouteDestination(name: toName, latLng: LatLng(toLat, toLng));

  factory SavedRoute.fromJson(Map<String, dynamic> j) {
    double? d(String k) => (j[k] as num?)?.toDouble();
    return SavedRoute(
      id: j['id'].toString(),
      name: j['name'] as String? ?? '',
      fromName: j['from_name'] as String?,
      fromLat: d('from_lat'),
      fromLng: d('from_lng'),
      toName: j['to_name'] as String? ?? '',
      toLat: d('to_lat') ?? 0,
      toLng: d('to_lng') ?? 0,
    );
  }
}

class SavedRoutesApi {
  /// Last list loaded, so the route search shows it right away.
  static List<SavedRoute> cache = const [];

  static Future<List<SavedRoute>> list() async {
    final rows = await supabase
        .from('saved_routes')
        .select()
        .order('created_at', ascending: false);
    cache = (rows as List)
        .map((r) => SavedRoute.fromJson(r as Map<String, dynamic>))
        .toList();
    return cache;
  }

  static Future<void> save(String name, RoutePlan plan) async {
    final mine = plan.originIsMyLocation;
    await supabase.from('saved_routes').insert({
      'name': name,
      'from_name': mine ? null : plan.originName,
      'from_lat': mine ? null : plan.origin.latitude,
      'from_lng': mine ? null : plan.origin.longitude,
      'to_name': plan.destinationName,
      'to_lat': plan.destination.latitude,
      'to_lng': plan.destination.longitude,
    });
  }

  static Future<void> delete(String id) async {
    await supabase.from('saved_routes').delete().eq('id', id);
    cache = cache.where((r) => r.id != id).toList();
  }
}

/// "Nome da rota" prompt. Returns the trimmed name, or null if cancelled.
Future<String?> askSavedRouteName(BuildContext context) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(L('Route name', 'Nombre de la ruta')),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: 40,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: L('E.g. Home → Work', 'Ej.: Casa → Trabajo')),
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
        },
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L('Cancel', 'Cancelar'))),
        FilledButton(
          onPressed: () {
            final v = ctrl.text.trim();
            if (v.isNotEmpty) Navigator.pop(ctx, v);
          },
          child: Text(L('Save', 'Guardar')),
        ),
      ],
    ),
  );
}
