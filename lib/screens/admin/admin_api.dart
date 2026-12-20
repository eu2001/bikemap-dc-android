import '../../localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app_state.dart' show supabase;
import '../../backend.dart';

// Admin panel + team messages. Backed by sql/23_admin_tools.sql (every admin_*
// RPC raises 'admin only' for non-admins). Each app (SJC, SP, DC) asks for its own
// city.

DateTime? adminDate(dynamic v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

int adminInt(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

num adminNum(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;

/// "12,5" / "13" — km values come back as numeric.
String adminKm(dynamic v) {
  final n = adminNum(v) * milesPerKm;
  if (n == n.roundToDouble()) return n.toInt().toString();
  return NumberFormat('0.#', appLocale).format(n);
}

/// "dd/mm/aa".
String adminShortDate(DateTime? d) =>
    d == null ? '—' : DateFormat('MM/dd/yy', appLocale).format(d);

/// "dd/mm/aa HH:mm".
String adminDateTime(DateTime? d) =>
    d == null ? '—' : DateFormat('MM/dd/yy h:mm a', appLocale).format(d);

/// "agora", "5 min", "3 h", "2 dias", "4 meses".
String adminAgo(DateTime? d) {
  if (d == null) return L('never', 'nunca');
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return L('now', 'ahora');
  if (diff.inMinutes < 60) return '${diff.inMinutes} min';
  if (diff.inHours < 24) return '${diff.inHours} h';
  if (diff.inDays < 30) {
    return L('${diff.inDays} day${diff.inDays == 1 ? '' : 's'}', '${diff.inDays} día${diff.inDays == 1 ? '' : 's'}');
  }
  final months = diff.inDays ~/ 30;
  if (months < 12) return L('$months ${months == 1 ? 'month' : 'months'}', '$months ${months == 1 ? 'mes' : 'meses'}');
  final years = diff.inDays ~/ 365;
  return L('$years year${years == 1 ? '' : 's'}', '$years año${years == 1 ? '' : 's'}');
}

String providerLabel(String? p) => switch (p) {
      'apple' => 'Apple',
      'google' => 'Google',
      _ => 'E-mail',
    };

// ── Models ────────────────────────────────────────────────────────────────────

class AdminUserRow {
  final String userId;
  final String? username;
  final String? avatar;
  final String? avatarUrl;
  final String? email;
  final DateTime? createdAt;
  final DateTime? lastSignInAt;
  final String provider;
  final bool isAdmin, isOwner, isBanned, isDemo;
  final int points, photos, rides, friends, openReports;
  final num km;

  AdminUserRow.fromJson(Map<String, dynamic> j)
      : userId = j['user_id'].toString(),
        username = j['username'] as String?,
        avatar = j['avatar'] as String?,
        avatarUrl = j['avatar_url'] as String?,
        email = j['email'] as String?,
        createdAt = adminDate(j['created_at']),
        lastSignInAt = adminDate(j['last_sign_in_at']),
        provider = (j['provider'] as String?) ?? 'email',
        isAdmin = j['is_admin'] == true,
        isOwner = j['is_owner'] == true,
        isBanned = j['is_banned'] == true,
        isDemo = j['is_demo'] == true,
        points = adminInt(j['points']),
        photos = adminInt(j['photos']),
        rides = adminInt(j['rides']),
        friends = adminInt(j['friends']),
        openReports = adminInt(j['open_reports']),
        km = adminNum(j['km']);
}

class AdminActivityRow {
  final String kind;
  final DateTime? at;
  final String? userId;
  final String? username;
  final String? avatar;
  final String? avatarUrl;
  final String title;
  final String? detail;
  final String? refId;

  AdminActivityRow.fromJson(Map<String, dynamic> j)
      : kind = (j['kind'] as String?) ?? '',
        at = adminDate(j['at']),
        userId = j['user_id']?.toString(),
        username = j['username'] as String?,
        avatar = j['avatar'] as String?,
        avatarUrl = j['avatar_url'] as String?,
        title = (j['title'] as String?) ?? '',
        detail = j['detail'] as String?,
        refId = j['ref_id']?.toString();
}

class AdminPointRow {
  final String id;
  final String title;
  final String type;
  final String status;
  final double lat, lng;
  final DateTime? createdAt;
  final String? authorId;
  final String? authorUsername;
  final int photos, openReports, favorites;

  AdminPointRow.fromJson(Map<String, dynamic> j)
      : id = j['id'].toString(),
        title = (j['title'] as String?) ?? '',
        type = (j['type'] as String?) ?? '',
        status = (j['status'] as String?) ?? '',
        lat = adminNum(j['lat']).toDouble(),
        lng = adminNum(j['lng']).toDouble(),
        createdAt = adminDate(j['created_at']),
        authorId = j['author_id']?.toString(),
        authorUsername = j['author_username'] as String?,
        photos = adminInt(j['photos']),
        openReports = adminInt(j['open_reports']),
        favorites = adminInt(j['favorites']);
}

class AdminContentReport {
  final String contentType;
  final String contentId;
  final String? authorId;
  final String? authorUsername;
  final String contentText;
  final bool isHidden;
  final int reports;
  final String reasons;
  final DateTime? lastReportAt;
  final bool resolved;

  AdminContentReport.fromJson(Map<String, dynamic> j)
      : contentType = (j['content_type'] as String?) ?? '',
        contentId = j['content_id'].toString(),
        authorId = j['author_id']?.toString(),
        authorUsername = j['author_username'] as String?,
        contentText = (j['content_text'] as String?) ?? '',
        isHidden = j['is_hidden'] == true,
        reports = adminInt(j['reports']),
        reasons = (j['reasons'] as String?) ?? '',
        lastReportAt = adminDate(j['last_report_at']),
        resolved = j['resolved'] == true;

  String get typeLabel => switch (contentType) {
        'group_ride' => L('Group ride', 'Rodada grupal'),
        'group_ride_comment' => L('Comment', 'Comentario'),
        'road_issue' => L('Bike lane issue', 'Problema en la ciclovía'),
        _ => contentType,
      };
}

class AdminInboxRow {
  final String userId;
  final String? username;
  final String? avatar;
  final String? avatarUrl;
  final String lastBody;
  final bool lastFromAdmin;
  final DateTime? lastAt;
  final int unread;

  AdminInboxRow.fromJson(Map<String, dynamic> j)
      : userId = j['user_id'].toString(),
        username = j['username'] as String?,
        avatar = j['avatar'] as String?,
        avatarUrl = j['avatar_url'] as String?,
        lastBody = (j['last_body'] as String?) ?? '',
        lastFromAdmin = j['last_from_admin'] == true,
        lastAt = adminDate(j['last_at']),
        unread = adminInt(j['unread']);
}

/// One message of an admin ↔ user conversation (both sides use it).
class TeamMessage {
  final String id;
  final bool fromAdmin;
  final String? adminUsername;
  final String body;
  final String context;
  final DateTime? createdAt;
  final DateTime? readAt;

  TeamMessage.fromJson(Map<String, dynamic> j)
      : id = j['id'].toString(),
        fromAdmin = j['from_admin'] == true,
        adminUsername = j['admin_username'] as String?,
        body = (j['body'] as String?) ?? '',
        context = (j['context'] as String?) ?? '',
        createdAt = adminDate(j['created_at']),
        readAt = adminDate(j['read_at']);
}

/// One month of `admin_trends` (app usage, crashes and stolen bikes).
class AdminTrendMonth {
  final DateTime month;
  final int crashes, crashesFatal, thefts;
  final bool crashData, theftData;
  final int newUsers, totalUsers, activeUsers, rides, pointsAdded;
  final num km;

  AdminTrendMonth.fromJson(Map<String, dynamic> j)
      : month = _monthOf(j['month']),
        crashes = adminInt(j['crashes']),
        crashesFatal = adminInt(j['crashes_fatal']),
        crashData = j['crash_data'] == true,
        thefts = adminInt(j['thefts']),
        theftData = j['theft_data'] == true,
        newUsers = adminInt(j['new_users']),
        totalUsers = adminInt(j['total_users']),
        activeUsers = adminInt(j['active_users']),
        rides = adminInt(j['rides']),
        pointsAdded = adminInt(j['points_added']),
        km = adminNum(j['km']);

  /// "YYYY-MM-DD" parsed as a plain local date (no timezone shift).
  static DateTime _monthOf(dynamic v) {
    final s = '$v';
    final parts = s.split('-');
    if (parts.length >= 2) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null) return DateTime(y, m);
    }
    return DateTime.tryParse(s) ?? DateTime(1970);
  }
}

// ── Calls ─────────────────────────────────────────────────────────────────────

List<Map<String, dynamic>> _rows(dynamic r) =>
    (r as List).cast<Map<String, dynamic>>();

class AdminApi {
  static Future<Map<String, dynamic>> dashboard() async {
    final r = await supabase.rpc('admin_dashboard', params: {'p_city': appCity});
    return (r as Map).cast<String, dynamic>();
  }

  static Future<List<AdminTrendMonth>> trends({int months = 24}) async {
    final r = await supabase.rpc('admin_trends',
        params: {'p_city': appCity, 'p_months': months});
    return _rows(r).map(AdminTrendMonth.fromJson).toList()
      ..sort((a, b) => a.month.compareTo(b.month));
  }

  static Future<List<AdminUserRow>> users({
    String query = '',
    String filter = 'all',
    String sort = 'newest',
    int limit = 50,
    int offset = 0,
  }) async {
    final r = await supabase.rpc('admin_users', params: {
      'p_city': appCity,
      'p_query': query,
      'p_filter': filter,
      'p_sort': sort,
      'p_limit': limit,
      'p_offset': offset,
    });
    return _rows(r).map(AdminUserRow.fromJson).toList();
  }

  static Future<Map<String, dynamic>> userOverview(String userId) async {
    final r =
        await supabase.rpc('admin_user_overview', params: {'p_user': userId});
    return (r as Map).cast<String, dynamic>();
  }

  static Future<List<AdminActivityRow>> activity({
    DateTime? since,
    String? kind,
    String? userId,
    int limit = 200,
  }) async {
    final r = await supabase.rpc('admin_activity', params: {
      'p_city': appCity,
      'p_since': since?.toUtc().toIso8601String(),
      'p_kind': kind,
      'p_user': userId,
      'p_limit': limit,
    });
    return _rows(r).map(AdminActivityRow.fromJson).toList();
  }

  /// Where an activity row happened (admin_activity_place); null = no place.
  static Future<Map<String, dynamic>?> activityPlace(AdminActivityRow r) async {
    if (r.refId == null) return null;
    final v = await supabase.rpc('admin_activity_place',
        params: {'p_kind': r.kind, 'p_ref': r.refId});
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  static Future<List<AdminPointRow>> points({
    String? status,
    String? type,
    String query = '',
    DateTime? since,
    int limit = 100,
    int offset = 0,
  }) async {
    final r = await supabase.rpc('admin_points', params: {
      'p_city': appCity,
      'p_status': status,
      'p_type': type,
      'p_query': query,
      'p_since': since?.toUtc().toIso8601String(),
      'p_limit': limit,
      'p_offset': offset,
    });
    return _rows(r).map(AdminPointRow.fromJson).toList();
  }

  static Future<List<AdminContentReport>> contentReports(
      {required bool open}) async {
    final r = await supabase.rpc('admin_content_reports',
        params: {'p_open': open, 'p_city': appCity});
    return _rows(r).map(AdminContentReport.fromJson).toList();
  }

  /// [action]: dismiss | hide | remove | restore.
  static Future<void> resolveContent(String type, String id, String action) =>
      supabase.rpc('admin_resolve_content',
          params: {'p_type': type, 'p_id': id, 'p_action': action});

  static Future<List<AdminInboxRow>> inbox() async {
    final r = await supabase.rpc('admin_inbox', params: {'p_city': appCity});
    return _rows(r).map(AdminInboxRow.fromJson).toList();
  }

  static Future<List<TeamMessage>> thread(String userId) async {
    final r = await supabase.rpc('admin_thread', params: {'p_user': userId});
    return _rows(r).map(TeamMessage.fromJson).toList();
  }

  static Future<void> send(String userId, String body, {String context = ''}) =>
      supabase.rpc('admin_send_message',
          params: {'p_user': userId, 'p_body': body, 'p_context': context});

  // User side.
  static Future<List<TeamMessage>> myMessages() async {
    final r = await supabase.rpc('my_admin_messages');
    return _rows(r).map(TeamMessage.fromJson).toList();
  }

  static Future<void> reply(String body) =>
      supabase.rpc('reply_admin_message', params: {'p_body': body});
}

// ── Small shared widgets ──────────────────────────────────────────────────────

const adminBg = Color(0xFFF2F2F7);
const adminPurple = Color(0xFF9333EA);

class AdminBadge extends StatelessWidget {
  final String text;
  final Color color;
  const AdminBadge(this.text, {super.key, this.color = adminPurple});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 10, fontWeight: FontWeight.w700, color: color)),
      );
}

class AdminWhiteCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const AdminWhiteCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(12),
      this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// Centered grey message (empty lists, errors).
class AdminEmpty extends StatelessWidget {
  final String text;
  const AdminEmpty(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600)),
      );
}

/// Horizontal row of choice chips.
class AdminChips<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;
  const AdminChips(
      {super.key,
      required this.options,
      required this.selected,
      required this.onSelected});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final o in options)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(o.$2),
                  selected: o.$1 == selected,
                  onSelected: (_) => onSelected(o.$1),
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
      );
}

String adminErrorText(Object e) {
  final s = e.toString();
  if (s.contains('admin only')) return L('Only admins can see this.', 'Solo los administradores pueden ver esto.');
  return L('Couldn\'t load. Pull to refresh.', 'No se pudo cargar. Desliza para actualizar.');
}
