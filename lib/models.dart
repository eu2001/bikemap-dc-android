import 'localization.dart';
// Models shared with BikeMap SJC's code (route planner, point community,
// admin). SP's own POI / POIType / InfraFeature live in models/ and are
// re-exported here so ported files can `import 'models.dart'`.
import 'package:latlong2/latlong.dart';

import 'models/poi.dart';
import 'models/poi_type.dart';
import 'dc_bounds.dart';

export 'models/poi.dart';
export 'models/poi_type.dart';
export 'models/bike.dart';

// ---------------------------------------------------------------------------
// Area check: Greater São Paulo (dc_bounds.dart)
// ---------------------------------------------------------------------------

bool dcContains(LatLng coord) => insideDC(coord.latitude, coord.longitude);

String get dcOutOfBoundsMsg => L(
    'This spot is outside the DC area. Choose a place in DC or the close-in suburbs.',
    'Este punto está fuera del área de DC. Elige un lugar en DC o sus alrededores.');

// ---------------------------------------------------------------------------
// Bike route (Phase 2 — route planning)
// ---------------------------------------------------------------------------

/// A bike-optimized route returned by the `bike-route` edge function.
/// `points` is in `LatLng` order ready for a flutter_map [Polyline].
class BikeRoute {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final String profile;

  const BikeRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.profile,
  });

  /// Formatted "X km" or "X m" for the banner.
  String get distanceLabel => formatRouteDistance(distanceMeters);

  /// Formatted "X min" (rounded up), or "Xh Ymin" if long.
  String get durationLabel {
    final mins = (durationSeconds / 60).ceil();
    if (mins < 60) return '$mins min';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}min';
  }
}

// ---------------------------------------------------------------------------
// Safe route planner (edge function `bike-route`, routes + safety + parking)
// ---------------------------------------------------------------------------

double _numOr(dynamic v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;

List<LatLng> _parseLngLatList(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .map<LatLng?>((pair) {
        if (pair is! List || pair.length < 2) return null;
        final lng = pair[0], lat = pair[1];
        if (lng is! num || lat is! num) return null;
        return LatLng(lat.toDouble(), lng.toDouble());
      })
      .whereType<LatLng>()
      .toList(growable: false);
}

/// "1.2 mi", or feet for short distances.
String formatRouteDistance(double meters) => meters >= 160
    ? '${(meters / 1000 * milesPerKm).toStringAsFixed(1)} mi'
    : '${(meters * feetPerMeter).round()} ft';

/// An accident (injured / fatal) registered close to a route option.
class RouteAccident {
  final String id;
  final String type; // acidente_morte | acidente_ferido
  final String title;
  final double lat;
  final double lng;
  final DateTime? date;
  final double alongMeters;

  const RouteAccident({
    required this.id,
    required this.type,
    required this.title,
    required this.lat,
    required this.lng,
    required this.date,
    required this.alongMeters,
  });

  bool get isFatal => type == 'acidente_morte';
  String get emoji => isFatal ? '❌' : '⚠️';
  LatLng get latLng => LatLng(lat, lng);

  static RouteAccident? tryParse(dynamic json) {
    if (json is! Map) return null;
    final lat = json['lat'], lng = json['lng'];
    if (lat is! num || lng is! num) return null;
    final type = json['type']?.toString() ?? 'acidente_ferido';
    return RouteAccident(
      id: json['id']?.toString() ?? '',
      type: type,
      title: (json['title']?.toString() ?? '').trim().isEmpty
          ? (type == 'acidente_morte' ? L('Fatal crash', 'Accidente fatal') : L('Cyclist crash', 'Accidente con ciclista'))
          : json['title'].toString(),
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      date: json['date'] != null ? DateTime.tryParse(json['date'].toString()) : null,
      alongMeters: _numOr(json['along_m']),
    );
  }
}

/// "Ponto crítico": bike-accident spot without bike lane (≥3 accidents within
/// 200 m, Infosiga). From a route's `critical_points` (with [alongMeters])
/// or from the `critical_points` RPC (with [radiusMeters]). Only warned
/// about, never avoided.
class CriticalPoint {
  final String id;
  final String name;
  final double lat;
  final double lng;
  final int accidents;
  final int fatal;
  final String years;
  final double alongMeters;
  final double radiusMeters;

  const CriticalPoint({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.accidents,
    required this.fatal,
    this.years = '',
    this.alongMeters = 0,
    this.radiusMeters = 150,
  });

  LatLng get latLng => LatLng(lat, lng);

  static CriticalPoint? tryParse(dynamic json) {
    if (json is! Map) return null;
    final lat = json['lat'], lng = json['lng'];
    if (lat is! num || lng is! num) return null;
    final name = json['name']?.toString().trim() ?? '';
    return CriticalPoint(
      id: json['id']?.toString() ?? '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}',
      name: name.isEmpty ? L('Danger spot', 'Zona peligrosa') : name,
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      accidents: _numOr(json['accidents']).round(),
      fatal: _numOr(json['fatal']).round(),
      years: json['years']?.toString() ?? '',
      alongMeters: _numOr(json['along_m']),
      radiusMeters: _numOr(json['radius_m'], 150),
    );
  }
}

/// One route alternative returned by the planner.
class RouteOption {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final List<String> labels; // 'safest' / 'fastest'
  final int? safetyScore; // 0..100, null when safety data is unavailable
  final double protectedMeters; // ciclovia / ciclofaixa
  final double calmMeters;
  final double prohibitedMeters;
  final int fatalCount;
  final int injuredCount;
  final List<RouteAccident> accidents;
  /// Total climb / descent in metres (null when the server sent none).
  final double? ascentMeters;
  final double? descentMeters;
  /// Elevation samples along the route: (distance from start m, elevation m).
  final List<(double, double)> elevationProfile;
  /// Pontos críticos along the route, ordered by distance from the start
  /// (absent in older responses).
  final int hotspots;
  final List<CriticalPoint> criticalPoints;

  const RouteOption({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    this.labels = const [],
    this.safetyScore,
    this.protectedMeters = 0,
    this.calmMeters = 0,
    this.prohibitedMeters = 0,
    this.fatalCount = 0,
    this.injuredCount = 0,
    this.accidents = const [],
    this.ascentMeters,
    this.descentMeters,
    this.elevationProfile = const [],
    this.hotspots = 0,
    this.criticalPoints = const [],
  });

  bool get isSafest => labels.contains('safest');
  bool get isFastest => labels.contains('fastest');

  /// Share of the route on ciclovia/ciclofaixa, 0..100.
  int get protectedPercent => distanceMeters <= 0
      ? 0
      : (protectedMeters / distanceMeters * 100).round().clamp(0, 100);

  factory RouteOption.fromJson(Map json) {
    final labelsRaw = json['labels'];
    final accRaw = json['accidents'];
    final accidents = accRaw is List
        ? accRaw.map(RouteAccident.tryParse).whereType<RouteAccident>().toList()
        : <RouteAccident>[];
    accidents.sort((a, b) => a.alongMeters.compareTo(b.alongMeters));
    final score = json['safety_score'];
    final asc = json['ascent_m'], desc = json['descent_m'];
    final profRaw = json['elevation_profile'];
    final profile = <(double, double)>[];
    if (profRaw is List) {
      for (final pair in profRaw) {
        if (pair is List && pair.length >= 2 && pair[0] is num && pair[1] is num) {
          profile.add(((pair[0] as num).toDouble(), (pair[1] as num).toDouble()));
        }
      }
    }
    final cpRaw = json['critical_points'];
    final critical = cpRaw is List
        ? cpRaw.map(CriticalPoint.tryParse).whereType<CriticalPoint>().toList()
        : <CriticalPoint>[];
    critical.sort((a, b) => a.alongMeters.compareTo(b.alongMeters));
    return RouteOption(
      points: _parseLngLatList(json['coordinates']),
      distanceMeters: _numOr(json['distance_m']),
      durationSeconds: _numOr(json['duration_s']),
      labels: labelsRaw is List
          ? labelsRaw.map((e) => e.toString()).toList()
          : const [],
      safetyScore: score is num ? score.round() : null,
      protectedMeters: _numOr(json['protected_m']),
      calmMeters: _numOr(json['calm_m']),
      prohibitedMeters: _numOr(json['prohibited_m']),
      fatalCount: _numOr(json['fatal_count']).round(),
      injuredCount: _numOr(json['injured_count']).round(),
      accidents: accidents,
      ascentMeters: asc is num ? asc.toDouble() : null,
      descentMeters: desc is num ? desc.toDouble() : null,
      elevationProfile: profile,
      hotspots: _numOr(json['hotspots'], critical.length.toDouble()).round(),
      criticalPoints: critical,
    );
  }

  BikeRoute toBikeRoute(String profile) => BikeRoute(
        points: points,
        distanceMeters: distanceMeters,
        durationSeconds: durationSeconds,
        profile: profile,
      );
}

/// A parking spot (paraciclo) near the destination.
class RouteParkingSpot {
  final String id;
  final String title;
  final double lat;
  final double lng;
  final double distanceMeters;
  final int thefts12m;

  const RouteParkingSpot({
    required this.id,
    required this.title,
    required this.lat,
    required this.lng,
    required this.distanceMeters,
    required this.thefts12m,
  });

  LatLng get latLng => LatLng(lat, lng);

  static RouteParkingSpot? tryParse(dynamic json) {
    if (json is! Map) return null;
    final lat = json['lat'], lng = json['lng'];
    if (lat is! num || lng is! num) return null;
    final title = json['title']?.toString() ?? '';
    return RouteParkingSpot(
      id: json['id']?.toString() ?? '',
      title: title.trim().isEmpty ? L('Bike rack', 'Biciestacionamiento') : title,
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      distanceMeters: _numOr(json['distance_m']),
      thefts12m: _numOr(json['thefts_12m']).round(),
    );
  }
}

/// Full answer of the planner: route options + parking near the destination.
class RoutePlan {
  final List<RouteOption> options;
  final int recommendedIndex;
  final List<RouteParkingSpot> parking;
  final int theftsNearDestination;
  final bool safetyAvailable;
  final String profile;
  final String destinationName;
  final LatLng destination;
  /// Where the route starts and how to show it ("Minha localização" or the
  /// chosen place's name).
  final LatLng origin;
  final String originName;
  final bool originIsMyLocation;
  /// Set while heading to a bike rack picked near the real destination:
  /// the place the user actually wanted to go ("Ir ao destino" goes back).
  final RouteDestination? finalDestination;

  RoutePlan({
    required this.options,
    required this.recommendedIndex,
    required this.parking,
    required this.theftsNearDestination,
    required this.safetyAvailable,
    required this.profile,
    required this.destinationName,
    required this.destination,
    required this.origin,
    required this.originName,
    this.originIsMyLocation = true,
    this.finalDestination,
  });

  /// The origin as a search result; null means "Minha localização".
  RouteDestination? get originPlace => originIsMyLocation
      ? null
      : RouteDestination(name: originName, latLng: origin);

  /// Parses the `bike-route` response. Falls back to the v1 single-route
  /// fields (coordinates / distance_m / duration_s) when `routes` is absent.
  factory RoutePlan.fromJson(
    Map json, {
    required String destinationName,
    required LatLng destination,
    required LatLng origin,
    required String originName,
    bool originIsMyLocation = true,
    RouteDestination? finalDestination,
    String fallbackProfile = 'cycling-regular',
  }) {
    final routesRaw = json['routes'];
    var options = routesRaw is List
        ? routesRaw
            .whereType<Map>()
            .map(RouteOption.fromJson)
            .where((o) => o.points.length >= 2)
            .toList()
        : <RouteOption>[];
    if (options.isEmpty) {
      final v1 = RouteOption.fromJson(json);
      if (v1.points.length >= 2) options = [v1];
    }
    final parkingRaw = json['parking'];
    final rec = _numOr(json['recommended']).round();
    return RoutePlan(
      options: options,
      recommendedIndex: rec >= 0 && rec < options.length ? rec : 0,
      parking: parkingRaw is List
          ? parkingRaw
              .map(RouteParkingSpot.tryParse)
              .whereType<RouteParkingSpot>()
              .toList()
          : const [],
      theftsNearDestination: _numOr(json['thefts_12m_near_destination']).round(),
      safetyAvailable: json['safety_available'] == true,
      profile: json['profile']?.toString() ?? fallbackProfile,
      destinationName: destinationName,
      destination: destination,
      origin: origin,
      originName: originName,
      originIsMyLocation: originIsMyLocation,
      finalDestination: finalDestination,
    );
  }
}

/// A place to route to — from the "Para onde?" search.
class RouteDestination {
  final String name;
  final String? subtitle;
  final LatLng latLng;
  final String emoji;
  /// The device location ("Minha localização"); [latLng] is a placeholder.
  final bool isMyLocation;

  const RouteDestination({
    required this.name,
    required this.latLng,
    this.subtitle,
    this.emoji = '📍',
    this.isMyLocation = false,
  });

  static get myLocation => RouteDestination(
    name: L('My location', 'Mi ubicación'),
    latLng: LatLng(0, 0),
    isMyLocation: true,
  );
}

// ---------------------------------------------------------------------------
// Point community: photos, reports, sharing (sql/09_reports_and_point_photos.sql)
// ---------------------------------------------------------------------------

/// A photo someone added to a point (table poi_photos, bucket poi-photos).
class PoiPhoto {
  final String id;
  final String poiId;
  final String? userId;
  final String url;
  final String path;
  final String status;

  const PoiPhoto({
    required this.id,
    required this.poiId,
    required this.userId,
    required this.url,
    required this.path,
    required this.status,
  });

  factory PoiPhoto.fromJson(Map<String, dynamic> json, {String? poiId}) {
    return PoiPhoto(
      id: json['id'] as String,
      poiId: json['poi_id'] as String? ?? poiId ?? '',
      userId: json['user_id'] as String?,
      url: json['url'] as String? ?? '',
      path: json['path'] as String? ?? '',
      status: json['status'] as String? ?? 'visible',
    );
  }
}

/// Reasons accepted by poi_reports.reason ([value] is what's stored).
enum ReportReason {
  // point
  doesNotExist('does_not_exist'),
  wrongLocation('wrong_location'),
  wrongInfo('wrong_info'),
  duplicate('duplicate'),
  spamInappropriate('spam_inappropriate'),
  // photo
  photoInappropriate('photo_inappropriate'),
  photoPrivate('photo_private'),
  photoNotThisPlace('photo_not_this_place'),
  other('other');

  final String value;
  const ReportReason(this.value);

  static ReportReason? fromString(String s) =>
      ReportReason.values.where((e) => e.value == s).firstOrNull;

  String get label {
    switch (this) {
      case ReportReason.doesNotExist:       return L('The place no longer exists', 'El lugar ya no existe');
      case ReportReason.wrongLocation:      return L('It\'s in the wrong spot on the map', 'Está en el lugar equivocado del mapa');
      case ReportReason.wrongInfo:          return L('Wrong info (name, description...)', 'Información incorrecta (nombre, descripción...)');
      case ReportReason.duplicate:          return L('Duplicate place', 'Lugar repetido');
      case ReportReason.spamInappropriate:  return L('Spam or inappropriate content', 'Spam o contenido inapropiado');
      case ReportReason.photoInappropriate: return L('Inappropriate or offensive image', 'Imagen inapropiada u ofensiva');
      case ReportReason.photoPrivate:       return L('Shows people, license plates or personal data', 'Muestra personas, placas o datos personales');
      case ReportReason.photoNotThisPlace:  return L('The photo isn\'t of this place', 'La foto no es de este lugar');
      case ReportReason.other:              return L('Other problem', 'Otro problema');
    }
  }

  static const forPoint = [
    ReportReason.doesNotExist, ReportReason.wrongLocation, ReportReason.wrongInfo,
    ReportReason.duplicate, ReportReason.spamInappropriate, ReportReason.other,
  ];
  static const forPhoto = [
    ReportReason.photoInappropriate, ReportReason.photoPrivate,
    ReportReason.photoNotThisPlace, ReportReason.other,
  ];
}

/// Thrown by AppState.reportPOI when this user already has an open report
/// for the same point / photo (unique index → Postgres 23505).
class AlreadyReportedException implements Exception {
  const AlreadyReportedException();
  @override
  String toString() => L('You\'ve already reported this. Thanks, we\'ll review it!', 'Ya reportaste esto. ¡Gracias, lo revisaremos!');
}

extension POITypeCommunity on POIType {
  /// Restrooms, showers and accidents: no photos (privacy / graphic content).
  /// Must match public.poi_type_allows_photos() in the database.
  bool get allowsPhotos =>
      !const ['restroom', 'acidente_ferido', 'acidente_morte'].contains(raw);
}

extension POIShare on POI {
  /// Text for the share sheet: what and where, plus where to get the app.
  String get shareText {
    final maps = 'https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
    return L('${poiType.emoji} ${poiType.label}: $title\n📍 $maps\n\nSeen on BikeMap DC 🚲\niPhone: https://apps.apple.com/us/app/bikemap-dc/id6769118888\nAndroid: https://play.google.com/store/apps/details?id=com.bikemap.dc', '${poiType.emoji} ${poiType.label}: $title\n📍 $maps\n\nLo vi en BikeMap DC 🚲\niPhone: https://apps.apple.com/us/app/bikemap-dc/id6769118888\nAndroid: https://play.google.com/store/apps/details?id=com.bikemap.dc');
  }
}

/// One open report, as listed in the admin "Denúncias" screen.
class AdminReportRow {
  final String id;
  final String reason;
  final String? details;
  final String createdAt;
  final String poiId;
  final String poiTitle;
  final String poiType;
  final String? poiAuthorId;
  final PoiPhoto? photo;

  const AdminReportRow({
    required this.id,
    required this.reason,
    required this.details,
    required this.createdAt,
    required this.poiId,
    required this.poiTitle,
    required this.poiType,
    this.poiAuthorId,
    required this.photo,
  });

  factory AdminReportRow.fromJson(Map<String, dynamic> json) {
    final poi = json['pois'] as Map<String, dynamic>;
    final photo = json['poi_photos'] as Map<String, dynamic>?;
    return AdminReportRow(
      id: json['id'] as String,
      reason: json['reason'] as String? ?? '',
      details: json['details'] as String?,
      createdAt: json['created_at'] as String? ?? '',
      poiId: poi['id'] as String,
      poiTitle: poi['title'] as String? ?? '',
      poiType: poi['type'] as String? ?? '',
      poiAuthorId: poi['author_id'] as String?,
      photo: photo == null ? null : PoiPhoto.fromJson(photo, poiId: poi['id'] as String),
    );
  }

  String get reasonLabel => ReportReason.fromString(reason)?.label ?? reason;
}

/// Favorite places (bicicletário, estação, loja, reparo, bomba, chuveiro).
/// Must match the insert policy on public.poi_favorites.
extension POITypeFavorite on POIType {
  bool get canBeFavorite => const [
        POIType.secure_parking,
        POIType.capital_bikeshare,
        POIType.bike_shop,
        POIType.fixit_stand,
        POIType.trail_access,
        POIType.water_fill,
        POIType.restroom,
        POIType.metrorail,
        POIType.commuter_rail,
        POIType.rec_center,
        POIType.landmark,
      ].contains(this);
}

extension POIFavorite on POI {
  /// Uses the raw type so unknown types (which fall back to paraciclo in
  /// [POI.poiType]) are never offered as favorites.
  bool get canBeFavorite => type?.canBeFavorite ?? false;
}
