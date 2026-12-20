import 'package:latlong2/latlong.dart';

import 'poi_type.dart';

/// One row from `public.pois`. Matches the iOS `POIRow` / `POI` shape.
class POI {
  final String id;
  final String typeRaw;
  final double lat;
  final double lng;
  final String title;
  final String description;
  final String authorUsername;
  final String? authorId;
  final DateTime? createdAt;
  final String status;
  final String? code;

  POI({
    required this.id,
    required this.typeRaw,
    required this.lat,
    required this.lng,
    required this.title,
    required this.description,
    required this.authorUsername,
    this.authorId,
    this.createdAt,
    this.status = 'approved',
    this.code,
  });

  POIType? get type => POIType.fromRaw(typeRaw);

  // Names used by code shared with BikeMap SJC.
  POIType get poiType => type ?? POIType.secure_parking;
  String get author => authorUsername;
  LatLng get latLng => LatLng(lat, lng);

  static final _sourceLine =
      RegExp(r'^[ \t]*Source:[ \t]*(.+)$', multiLine: true);

  /// Some imported texts have a literal "\n" instead of a line break.
  String get _text => description.replaceAll(r'\n', '\n');

  /// Description without the "Fonte: …" line, for the card.
  String get cardDescription => _text.replaceAll(_sourceLine, '').trim();

  /// Where the data came from (the "Fonte: …" line), for the ⓘ button.
  String? get source => _sourceLine.firstMatch(_text)?.group(1)?.trim();

  factory POI.fromJson(Map<String, dynamic> json) => POI(
        id: json['id'] as String,
        typeRaw: json['type'] as String,
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        title: (json['title'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        authorUsername: (json['author_username'] as String?) ?? 'admin',
        authorId: json['author_id'] as String?,
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'] as String)
            : null,
        status: (json['status'] as String?) ?? 'approved',
        code: json['code'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': typeRaw,
        'lat': lat,
        'lng': lng,
        'title': title,
        'description': description,
        'author_username': authorUsername,
        if (authorId != null) 'author_id': authorId,
        if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
        'status': status,
        if (code != null) 'code': code,
      };
}

/// One row from `public.infra_features` — a polyline.
class InfraFeature {
  final String id;
  final String name;
  final String typeRaw;
  final List<List<double>> coordinates; // [[lng, lat], ...] from DB

  InfraFeature({
    required this.id,
    required this.name,
    required this.typeRaw,
    required this.coordinates,
  });

  InfraType? get type => InfraType.fromRaw(typeRaw);

  factory InfraFeature.fromJson(Map<String, dynamic> json) {
    final raw = json['coordinates'];
    final coords = <List<double>>[];
    if (raw is List) {
      for (final p in raw) {
        if (p is List && p.length >= 2) {
          coords.add([(p[0] as num).toDouble(), (p[1] as num).toDouble()]);
        }
      }
    }
    return InfraFeature(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? '',
      typeRaw: json['type'] as String,
      coordinates: coords,
    );
  }
}

/// `public.profiles` row.
class Profile {
  final String id;
  final String username;
  final String avatar;
  final int contributionCount;
  final bool isPremium;
  /// Admin or moderator: same powers, but only the admin chooses moderators.
  final bool isAdmin;
  final bool isOwner;
  final bool isBlocked;
  /// Uploaded profile photo (shared with SJC); null = use [avatar].
  final String? avatarUrl;
  /// Google/Apple account that still has to pick its username.
  final bool needsSetup;
  /// Why an admin suspended the account (shown in "Conta suspensa").
  final String? blockedReason;
  /// Privacy: not listed in user search / ranking.
  final bool hideFromSearch;
  /// Privacy: rides visible only to the owner.
  final bool ridesPrivate;

  Profile({
    required this.id,
    required this.username,
    required this.avatar,
    required this.contributionCount,
    required this.isPremium,
    required this.isAdmin,
    this.isOwner = false,
    required this.isBlocked,
    this.avatarUrl,
    this.needsSetup = false,
    this.blockedReason,
    this.hideFromSearch = false,
    this.ridesPrivate = false,
  });

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        id: json['id'] as String,
        username: json['username'] as String,
        avatar: (json['avatar'] as String?) ?? 'bemtevi',
        contributionCount: (json['contribution_count'] as int?) ?? 0,
        isPremium: (json['is_premium'] as bool?) ?? false,
        isAdmin: (json['is_admin'] as bool?) ?? false,
        isOwner: (json['is_owner'] as bool?) ?? false,
        isBlocked: (json['is_blocked'] as bool?) ?? false,
        avatarUrl: json['avatar_url'] as String?,
        needsSetup: (json['needs_setup'] as bool?) ?? false,
        blockedReason: json['blocked_reason'] as String?,
        hideFromSearch: (json['hide_from_search'] as bool?) ?? false,
        ridesPrivate: (json['rides_private'] as bool?) ?? false,
      );
}

/// `public.notifications` row.
class NotificationEntry {
  final String id;
  final String type;
  final String? poiId;
  final String title;
  final String body;
  final double? lat;
  final double? lng;
  final DateTime? readAt;
  final DateTime createdAt;
  /// What it is about: the ride, friend request or group (null on old rows).
  final String? refId;

  NotificationEntry({
    required this.id,
    required this.type,
    this.poiId,
    required this.title,
    required this.body,
    this.lat,
    this.lng,
    this.readAt,
    required this.createdAt,
    this.refId,
  });

  /// Person-to-person notifications show in every city's app.
  static bool isSocial(String type) =>
      type.startsWith('friend_') ||
      type.startsWith('group_ride_') ||
      type == 'ride_like' ||
      type == 'admin_message';

  NotificationEntry asRead() => NotificationEntry(
      id: id, type: type, poiId: poiId, title: title, body: body,
      lat: lat, lng: lng, refId: refId, createdAt: createdAt,
      readAt: readAt ?? DateTime.now());

  factory NotificationEntry.fromJson(Map<String, dynamic> json) =>
      NotificationEntry(
        id: json['id'] as String,
        type: json['type'] as String,
        poiId: json['poi_id'] as String?,
        title: (json['title'] as String?) ?? '',
        body: (json['body'] as String?) ?? '',
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
        readAt: json['read_at'] != null
            ? DateTime.tryParse(json['read_at'] as String)
            : null,
        createdAt: DateTime.parse(json['created_at'] as String),
        refId: json['ref_id'] as String?,
      );
}
