import 'poi.dart';
import 'poi_type.dart';

/// One row in the community activity feed shown on the Notifications tab.
/// Wraps either an approved POI (from `public.pois`) or a rejected POI
/// (from `public.pois_archive`) so they can be sorted/rendered uniformly.
enum ActivityKind { approved, rejected, furtoAlert }

class ActivityEntry {
  final String id;
  final ActivityKind kind;
  final POIType? type;
  final String typeRaw;
  final String title;
  final String? authorUsername;
  final double? lat;
  final double? lng;
  final DateTime when;
  // For approvals we also keep a reference to the live POI so taps can
  // jump straight to its detail sheet on the map.
  final POI? poi;

  ActivityEntry({
    required this.id,
    required this.kind,
    required this.type,
    required this.typeRaw,
    required this.title,
    required this.when,
    this.authorUsername,
    this.lat,
    this.lng,
    this.poi,
  });

  factory ActivityEntry.fromApprovedPOI(POI p) => ActivityEntry(
        id: 'approved_${p.id}',
        kind: p.typeRaw == 'furto' ? ActivityKind.furtoAlert : ActivityKind.approved,
        type: p.type,
        typeRaw: p.typeRaw,
        title: p.title,
        when: p.createdAt ?? DateTime.now(),
        authorUsername: p.authorUsername,
        lat: p.lat,
        lng: p.lng,
        poi: p,
      );

  factory ActivityEntry.fromArchivedRow(Map<String, dynamic> j) {
    final raw = (j['type'] as String?) ?? '';
    final archivedAt = j['archived_at'] as String?;
    return ActivityEntry(
      id: 'rejected_${j['archive_id']}',
      kind: ActivityKind.rejected,
      type: POIType.fromRaw(raw),
      typeRaw: raw,
      title: (j['title'] as String?) ?? '',
      authorUsername: j['author_username'] as String?,
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
      when: archivedAt != null
          ? DateTime.tryParse(archivedAt) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
