import 'localization.dart';
import 'package:latlong2/latlong.dart';

// ---------------------------------------------------------------------------
// Rides + friends models (rows returned by the rides / friends RPCs)
// ---------------------------------------------------------------------------

double _num(dynamic v) => (v as num?)?.toDouble() ?? 0;
DateTime? _date(dynamic v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// Who can see a ride: 'private' | 'friends' | 'public'.
enum RideVisibility {
  friends('friends', 'Friends‖Amigos'),
  private('private', 'Only me‖Solo yo'),
  public('public', 'Public‖Pública');

  final String value;
  final String _label;
  String get label => Lx(_label);
  const RideVisibility(this.value, this._label);

  static RideVisibility fromString(String? s) =>
      values.where((v) => v.value == s).firstOrNull ?? RideVisibility.friends;
}

/// One ride, from the `rides` table (my own) or from `friends_feed`.
class RideSummary {
  final String id;
  final String userId;
  final String username;
  final String avatar;
  final String? avatarUrl;
  String title;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final double distanceM;
  final int durationS;
  RideVisibility visibility;
  final bool isMine;

  RideSummary({
    required this.id,
    required this.userId,
    required this.username,
    required this.avatar,
    this.avatarUrl,
    required this.title,
    this.startedAt,
    this.endedAt,
    required this.distanceM,
    required this.durationS,
    required this.visibility,
    required this.isMine,
  });

  /// Row from `friends_feed`.
  factory RideSummary.fromFeed(Map<String, dynamic> j) => RideSummary(
        id: j['ride_id'] as String,
        userId: j['user_id'] as String,
        username: (j['username'] as String?) ?? '',
        avatar: (j['avatar'] as String?) ?? 'bobcat',
        avatarUrl: j['avatar_url'] as String?,
        title: (j['title'] as String?) ?? '',
        startedAt: _date(j['started_at']),
        endedAt: _date(j['ended_at']),
        distanceM: _num(j['distance_m']),
        durationS: _num(j['duration_s']).round(),
        visibility: RideVisibility.fromString(j['visibility'] as String?),
        isMine: j['is_mine'] == true,
      );

  /// Row from the `rides` table (always mine); owner info comes from my profile.
  factory RideSummary.fromTable(Map<String, dynamic> j,
          {required String username,
          required String avatar,
          String? avatarUrl}) =>
      RideSummary(
        id: j['id'] as String,
        userId: j['user_id'] as String,
        username: username,
        avatar: avatar,
        avatarUrl: avatarUrl,
        title: (j['title'] as String?) ?? '',
        startedAt: _date(j['started_at']),
        endedAt: _date(j['ended_at']),
        distanceM: _num(j['distance_m']),
        durationS: _num(j['duration_s']).round(),
        visibility: RideVisibility.fromString(j['visibility'] as String?),
        isMine: true,
      );

  double get km => distanceM / 1000;

  /// Average speed over the moving time, km/h.
  double get avgKmh => durationS > 0 ? km / (durationS / 3600) : 0;
}

/// Result of `my_ride_stats()`.
class RideStats {
  final double weekKm, monthKm, yearKm, totalKm, hours, co2Kg;
  final int rides;

  const RideStats({
    this.weekKm = 0,
    this.monthKm = 0,
    this.yearKm = 0,
    this.totalKm = 0,
    this.rides = 0,
    this.hours = 0,
    this.co2Kg = 0,
  });

  factory RideStats.fromJson(Map<String, dynamic> j) => RideStats(
        weekKm: _num(j['week_km']),
        monthKm: _num(j['month_km']),
        yearKm: _num(j['year_km']),
        totalKm: _num(j['total_km']),
        rides: _num(j['rides']).round(),
        hours: _num(j['hours']),
        co2Kg: _num(j['co2_kg']),
      );
}

/// Friendship state between me and another user.
/// 'none' | 'sent' | 'received' | 'friends'.
typedef Friendship = String;

/// Row from `search_users`.
class UserSearchResult {
  final String id;
  final String username;
  final String avatar;
  final String? avatarUrl;
  Friendship friendship;

  UserSearchResult({
    required this.id,
    required this.username,
    required this.avatar,
    this.avatarUrl,
    required this.friendship,
  });

  factory UserSearchResult.fromJson(Map<String, dynamic> j) => UserSearchResult(
        id: j['id'] as String,
        username: (j['username'] as String?) ?? '',
        avatar: (j['avatar'] as String?) ?? 'bobcat',
        avatarUrl: j['avatar_url'] as String?,
        friendship: (j['friendship'] as String?) ?? 'none',
      );
}

/// Row from `my_friends` — accepted friends and pending requests both ways.
class FriendRow {
  final String requestId;
  final String userId;
  final String username;
  final String avatar;
  final String? avatarUrl;
  final String relation; // 'friends' | 'sent' | 'received'
  final double kmThisYear;
  final DateTime? lastRideAt;

  const FriendRow({
    required this.requestId,
    required this.userId,
    required this.username,
    required this.avatar,
    this.avatarUrl,
    required this.relation,
    required this.kmThisYear,
    this.lastRideAt,
  });

  factory FriendRow.fromJson(Map<String, dynamic> j) => FriendRow(
        requestId: j['request_id'] as String,
        userId: j['user_id'] as String,
        username: (j['username'] as String?) ?? '',
        avatar: (j['avatar'] as String?) ?? 'bobcat',
        avatarUrl: j['avatar_url'] as String?,
        relation: (j['relation'] as String?) ?? 'friends',
        kmThisYear: _num(j['km_this_year']),
        lastRideAt: _date(j['last_ride_at']),
      );
}

/// Row from `ride_ranking`.
class RankingRow {
  final int rank;
  final String userId;
  final String username;
  final String avatar;
  final String? avatarUrl;
  final double km;
  final int rides;
  final bool isMe;

  const RankingRow({
    required this.rank,
    required this.userId,
    required this.username,
    required this.avatar,
    this.avatarUrl,
    required this.km,
    required this.rides,
    required this.isMe,
  });

  factory RankingRow.fromJson(Map<String, dynamic> j) => RankingRow(
        rank: _num(j['rank']).round(),
        userId: j['user_id'] as String,
        username: (j['username'] as String?) ?? '',
        avatar: (j['avatar'] as String?) ?? 'bobcat',
        avatarUrl: j['avatar_url'] as String?,
        km: _num(j['km']),
        rides: _num(j['rides']).round(),
        isMe: j['is_me'] == true,
      );
}

/// One recorded GPS fix: what `save_ride` expects per point.
class RecordedPoint {
  final double lat, lng;
  final int epochS;
  final double? speedMps;
  /// First point after a pause: the server skips the gap before it.
  final bool afterPause;

  const RecordedPoint(this.lat, this.lng, this.epochS, this.speedMps,
      {this.afterPause = false});

  LatLng get latLng => LatLng(lat, lng);

  /// `[lng, lat, epoch_seconds, speed_mps_or_null]`, plus a 5th element `1`
  /// on the first point after a pause.
  List<dynamic> toJson() =>
      [lng, lat, epochS, speedMps, if (afterPause) 1];
}

/// One row of `friends_activity`: a friend's ride (with likes) or a place
/// a friend added to the map. Only friends' activity (and mine) is returned.
class ActivityItem {
  final String kind; // 'ride' | 'point'
  final DateTime at;
  final String userId;
  final String username;
  final String avatar;
  final String? avatarUrl;
  final bool isMine;
  final String? title;

  /// Set when [kind] is 'ride'.
  final RideSummary? ride;
  int likeCount;
  bool likedByMe;

  /// Up to 3 friend names who liked the ride.
  List<String> likers;

  // Set when [kind] is 'point'.
  final String? poiId;
  final String? poiType;
  final double? poiLat;
  final double? poiLng;

  ActivityItem({
    required this.kind,
    required this.at,
    required this.userId,
    required this.username,
    required this.avatar,
    this.avatarUrl,
    required this.isMine,
    this.title,
    this.ride,
    this.likeCount = 0,
    this.likedByMe = false,
    List<String>? likers,
    this.poiId,
    this.poiType,
    this.poiLat,
    this.poiLng,
  }) : likers = likers ?? [];

  bool get isRide => kind == 'ride';
  bool get isPoint => kind == 'point';
  String? get rideId => ride?.id;

  /// "Você" for my own items.
  String get name => isMine ? L('You', 'Tú') : (username.isEmpty ? L('Rider', 'Ciclista') : username);

  factory ActivityItem.fromJson(Map<String, dynamic> j) {
    final kind = (j['kind'] as String?) ?? 'ride';
    final rideId = j['ride_id'] as String?;
    final username = (j['username'] as String?) ?? '';
    final avatar = (j['avatar'] as String?) ?? 'bobcat';
    final avatarUrl = j['avatar_url'] as String?;
    final isMine = j['is_mine'] == true;
    final at = _date(j['at']) ?? _date(j['started_at']) ?? DateTime.now();
    return ActivityItem(
      kind: kind,
      at: at,
      userId: j['user_id'] as String,
      username: username,
      avatar: avatar,
      avatarUrl: avatarUrl,
      isMine: isMine,
      title: j['title'] as String?,
      ride: kind == 'ride' && rideId != null
          ? RideSummary(
              id: rideId,
              userId: j['user_id'] as String,
              username: username,
              avatar: avatar,
              avatarUrl: avatarUrl,
              title: (j['title'] as String?) ?? '',
              startedAt: _date(j['started_at']),
              endedAt: _date(j['ended_at']),
              distanceM: _num(j['distance_m']),
              durationS: _num(j['duration_s']).round(),
              visibility: RideVisibility.fromString(j['visibility'] as String?),
              isMine: isMine,
            )
          : null,
      likeCount: _num(j['like_count']).round(),
      likedByMe: j['liked_by_me'] == true,
      likers: (j['likers'] as List?)?.whereType<String>().toList(),
      poiId: j['poi_id']?.toString(),
      poiType: j['poi_type'] as String?,
      poiLat: (j['poi_lat'] as num?)?.toDouble(),
      poiLng: (j['poi_lng'] as num?)?.toDouble(),
    );
  }
}

/// "Curtido por ana, joão e mais 2" (null when nobody liked it).
String? likedByText(List<String> names, int total) {
  if (total <= 0) return null;
  final shown = names.take(2).toList();
  final rest = total - shown.length;
  if (shown.isEmpty) return total == 1 ? L('1 like', '1 me gusta') : L('$total likes', '$total me gusta');
  var s = L('Liked by ${shown.join(', ')}', 'Le gusta a ${shown.join(', ')}');
  if (rest > 0) s += L(' and $rest more', ' y $rest más');
  return s;
}

/// Row from `ride_likers` (only friends' names, plus mine).
class RideLiker {
  final String userId;
  final String username;
  final String avatar;
  final String? avatarUrl;

  const RideLiker({
    required this.userId,
    required this.username,
    required this.avatar,
    this.avatarUrl,
  });

  factory RideLiker.fromJson(Map<String, dynamic> j) => RideLiker(
        userId: j['user_id'] as String,
        username: (j['username'] as String?) ?? '',
        avatar: (j['avatar'] as String?) ?? 'bobcat',
        avatarUrl: j['avatar_url'] as String?,
      );
}

/// Row from `suggest_friends` ("Pessoas que você pode conhecer").
/// Never carries a reason, distance or place.
class SuggestedUser {
  final String id;
  final String username;
  final String avatar;
  final String? avatarUrl;

  const SuggestedUser({
    required this.id,
    required this.username,
    required this.avatar,
    this.avatarUrl,
  });

  factory SuggestedUser.fromJson(Map<String, dynamic> j) => SuggestedUser(
        id: j['id'] as String,
        username: (j['username'] as String?) ?? '',
        avatar: (j['avatar'] as String?) ?? 'bobcat',
        avatarUrl: j['avatar_url'] as String?,
      );
}
