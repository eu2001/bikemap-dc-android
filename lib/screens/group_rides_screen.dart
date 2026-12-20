import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../user_summary.dart';
import '../app_state.dart';
import '../moderation.dart';
import '../rides_state.dart';
import '../widgets/ride_widgets.dart';
import '../bottom_gap.dart';

// "Grupos de pedal": a small forum inside the Amigos tab where cyclists share
// group rides (place, days, time), like them, comment, ask to join and see
// who takes part. Backed by sql/22_community_features.sql (group_rides_feed,
// create_group_ride, toggle_group_ride_like, request_join_group_ride, …).
// Every interaction between users can be reported (report_content /
// report_user) and the author blocked (block_user).

// ── Models ────────────────────────────────────────────────────────────────────

DateTime? _date(dynamic v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// "19:00" from the server as "7:00 PM".
String? _clock(String? s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s ?? '');
  if (m == null) return s;
  final h = int.parse(m[1]!);
  return '${h % 12 == 0 ? 12 : h % 12}:${m[2]} ${h < 12 ? 'AM' : 'PM'}';
}

int _int(dynamic v) => v is num ? v.toInt() : 0;

/// Weekday codes stored by the server, in display order.
const kGroupRideDays = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sab'];
get _dayLabels => {
  'dom': L('Sun', 'Dom'),
  'seg': L('Mon', 'Lun'),
  'ter': L('Tue', 'Mar'),
  'qua': L('Wed', 'Mié'),
  'qui': L('Thu', 'Jue'),
  'sex': L('Fri', 'Vie'),
  'sab': L('Sat', 'Sáb'),
};

/// "Seg · Qua · Sex" (always in week order).
String formatGroupRideDays(List<String> days) =>
    kGroupRideDays.where(days.contains).map((d) => _dayLabels[d]!).join(' · ');

/// Row from `group_rides_feed`. Counters are mutable for optimistic updates.
class GroupRide {
  final String id;
  final String authorId;
  final String username;
  final String avatar;
  final String? avatarUrl;
  final bool isMine;
  final String title;
  final String place;
  final List<String> days;
  final String? timeOfDay;
  final String details;
  final DateTime? createdAt;
  int likeCount;
  bool likedByMe;
  int commentCount;
  int memberCount;
  String? myStatus; // 'owner' | 'pending' | 'accepted' | null
  int pendingCount;

  GroupRide({
    required this.id,
    required this.authorId,
    required this.username,
    required this.avatar,
    required this.avatarUrl,
    required this.isMine,
    required this.title,
    required this.place,
    required this.days,
    required this.timeOfDay,
    required this.details,
    required this.createdAt,
    required this.likeCount,
    required this.likedByMe,
    required this.commentCount,
    required this.memberCount,
    required this.myStatus,
    required this.pendingCount,
  });

  factory GroupRide.fromJson(Map<String, dynamic> j) => GroupRide(
    id: j['id'] as String,
    authorId: j['author_id'] as String,
    username: (j['username'] as String?) ?? '',
    avatar: (j['avatar'] as String?) ?? '',
    avatarUrl: j['avatar_url'] as String?,
    isMine: j['is_mine'] == true,
    title: (j['title'] as String?) ?? '',
    place: (j['place'] as String?) ?? '',
    days: ((j['days'] as List?) ?? const []).whereType<String>().toList(),
    timeOfDay: _clock(j['time_of_day'] as String?),
    details: (j['details'] as String?) ?? '',
    createdAt: _date(j['created_at']),
    likeCount: _int(j['like_count']),
    likedByMe: j['liked_by_me'] == true,
    commentCount: _int(j['comment_count']),
    memberCount: _int(j['member_count']),
    myStatus: j['my_status'] as String?,
    pendingCount: _int(j['pending_count']),
  );

  String get displayName => username.isEmpty ? L('Rider', 'Ciclista') : username;
}

/// Row from `group_ride_people`.
class GroupRidePerson {
  final String userId;
  final String username;
  final String avatar;
  final String? avatarUrl;
  String status; // 'owner' | 'accepted' | 'pending'
  final bool isMe;
  bool isFriend;
  bool requestPending;

  GroupRidePerson.fromJson(Map<String, dynamic> j)
    : userId = j['user_id'] as String,
      username = (j['username'] as String?) ?? '',
      avatar = (j['avatar'] as String?) ?? '',
      avatarUrl = j['avatar_url'] as String?,
      status = (j['status'] as String?) ?? 'accepted',
      isMe = j['is_me'] == true,
      isFriend = j['is_friend'] == true,
      requestPending = j['request_pending'] == true;

  String get displayName => username.isEmpty ? L('Rider', 'Ciclista') : username;
}

/// Row from `group_ride_comments_list`.
class GroupRideComment {
  final String id;
  final String authorId;
  final String username;
  final String avatar;
  final String? avatarUrl;
  final bool isMine;
  final String body;
  final DateTime? createdAt;

  GroupRideComment.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      authorId = j['author_id'] as String,
      username = (j['username'] as String?) ?? '',
      avatar = (j['avatar'] as String?) ?? '',
      avatarUrl = j['avatar_url'] as String?,
      isMine = j['is_mine'] == true,
      body = (j['body'] as String?) ?? '',
      createdAt = _date(j['created_at']);

  String get displayName => username.isEmpty ? L('Rider', 'Ciclista') : username;
}

// ── Data ──────────────────────────────────────────────────────────────────────

/// Feed + actions. Lives in the Grupos de pedal view and is handed to the
/// detail screen so both stay in step.
class GroupRidesStore extends ChangeNotifier {
  final AppState app;
  GroupRidesStore(this.app);

  static const _pageSize = 30;

  List<GroupRide> items = [];
  bool loading = false;
  bool loadingMore = false;
  bool loaded = false;
  bool hasMore = false;
  bool failed = false;
  DateTime? _lastLoad;

  bool get isStale =>
      _lastLoad == null ||
      DateTime.now().difference(_lastLoad!) > const Duration(seconds: 60);

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    notifyListeners();
    try {
      final rows = await supabase.rpc(
        'group_rides_feed',
        params: {'p_limit': _pageSize},
      );
      items = (rows as List)
          .map((r) => GroupRide.fromJson(r as Map<String, dynamic>))
          .toList();
      hasMore = items.length >= _pageSize;
      failed = false;
      _lastLoad = DateTime.now();
    } catch (e) {
      debugPrint('group_rides_feed error: $e');
      failed = true;
    }
    loading = false;
    loaded = true;
    notifyListeners();
  }

  Future<void> loadMore() async {
    if (loading || loadingMore || !hasMore || items.isEmpty) return;
    final before = items.last.createdAt;
    if (before == null) return;
    loadingMore = true;
    notifyListeners();
    try {
      final rows = await supabase.rpc(
        'group_rides_feed',
        params: {
          'p_limit': _pageSize,
          'p_before': before.toUtc().toIso8601String(),
        },
      );
      final more = (rows as List)
          .map((r) => GroupRide.fromJson(r as Map<String, dynamic>))
          .where((g) => !items.any((x) => x.id == g.id))
          .toList();
      items = [...items, ...more];
      hasMore = (rows).length >= _pageSize;
    } catch (e) {
      debugPrint('group_rides_feed (more) error: $e');
      hasMore = false;
    }
    loadingMore = false;
    notifyListeners();
  }

  /// Returns null on success, or the message to show.
  Future<String?> create({
    required String title,
    required String place,
    required List<String> days,
    required String time,
    required String details,
  }) async {
    try {
      await supabase.rpc(
        'create_group_ride',
        params: {
          'p_title': title,
          'p_place': place,
          'p_days': days,
          'p_time': time,
          'p_details': details,
        },
      );
      await refresh();
      return null;
    } catch (e) {
      debugPrint('create_group_ride error: $e');
      if ('$e'.contains('too_many_posts')) {
        return L('You\'ve already posted 5 groups today. Try again tomorrow.', 'Ya publicaste 5 grupos hoy. Inténtalo mañana.');
      }
      return L('Couldn\'t post. Try again.', 'No se pudo publicar. Inténtalo de nuevo.');
    }
  }

  /// Optimistic like toggle.
  Future<void> toggleLike(GroupRide g) async {
    final was = g.likedByMe;
    g.likedByMe = !was;
    g.likeCount = (g.likeCount + (was ? -1 : 1)).clamp(0, 1 << 30);
    notifyListeners();
    try {
      final res = await supabase.rpc(
        'toggle_group_ride_like',
        params: {'p_id': g.id},
      );
      if (res is bool && res != g.likedByMe) {
        g.likedByMe = res;
        g.likeCount = (g.likeCount + (res ? 1 : -1)).clamp(0, 1 << 30);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('toggle_group_ride_like error: $e');
      g.likedByMe = was;
      g.likeCount = (g.likeCount + (was ? 1 : -1)).clamp(0, 1 << 30);
      notifyListeners();
      app.showToast(L('Couldn\'t like this right now.', 'No se pudo dar me gusta ahora.'));
    }
  }

  Future<bool> requestJoin(GroupRide g) async {
    try {
      final res = await supabase.rpc(
        'request_join_group_ride',
        params: {'p_id': g.id},
      );
      // No approval: whoever wants to join is in.
      final status = res is String ? res : 'accepted';
      if (status == 'accepted' && g.myStatus != 'accepted') g.memberCount++;
      g.myStatus = status;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('request_join_group_ride error: $e');
      app.showToast(L('Couldn\'t join the group.', 'No se pudo unir al grupo.'));
      return false;
    }
  }

  Future<bool> leave(GroupRide g) async {
    try {
      await supabase.rpc('leave_group_ride', params: {'p_id': g.id});
      if (g.myStatus == 'accepted' && g.memberCount > 1) g.memberCount--;
      g.myStatus = null;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('leave_group_ride error: $e');
      app.showToast(L('Couldn\'t complete this.', 'No se pudo completar.'));
      return false;
    }
  }

  Future<bool> delete(GroupRide g) async {
    try {
      await supabase.rpc('delete_group_ride', params: {'p_id': g.id});
      items = items.where((x) => x.id != g.id).toList();
      notifyListeners();
      app.showToast(L('Post deleted.', 'Publicación eliminada.'));
      return true;
    } catch (e) {
      debugPrint('delete_group_ride error: $e');
      app.showToast(L('Couldn\'t delete.', 'No se pudo eliminar.'));
      return false;
    }
  }

  /// After blocking someone: their posts disappear from the feed.
  void removeAuthor(String userId) {
    items = items.where((x) => x.authorId != userId).toList();
    notifyListeners();
    refresh();
  }

  void changed() => notifyListeners();
}

// ── Feed (Amigos → Grupos de pedal) ──────────────────────────────────────────

/// The "Grupos de pedal" segment of the Amigos tab. [refreshToken] changes
/// when a group-ride notification is opened, forcing a reload.
class GroupRidesView extends StatefulWidget {
  final bool active;
  final int refreshToken;
  const GroupRidesView({
    super.key,
    required this.active,
    this.refreshToken = 0,
  });

  @override
  State<GroupRidesView> createState() => _GroupRidesViewState();
}

class _GroupRidesViewState extends State<GroupRidesView> {
  late final GroupRidesStore _store = GroupRidesStore(context.read<AppState>());

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _store.refresh();
      });
    }
  }

  @override
  void didUpdateWidget(GroupRidesView old) {
    super.didUpdateWidget(old);
    final forced = widget.refreshToken != old.refreshToken;
    if (widget.active && (forced || (!old.active && _store.isStale))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _store.refresh();
      });
    }
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  Future<void> _openCreate() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => NewGroupRideScreen(store: _store),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final items = _store.items;
        return RefreshIndicator(
          onRefresh: _store.refresh,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) {
                _store.loadMore();
              }
              return false;
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              itemCount: items.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ShareCard(onShare: _openCreate),
                  );
                }
                if (i == items.length + 1) return _footer();
                final g = items[i - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GroupRideCard(
                    ride: g,
                    store: _store,
                    onTap: () => openGroupRideDetail(context, g, _store),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _footer() {
    if (_store.loading && _store.items.isEmpty || _store.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (!_store.loaded || _store.items.isNotEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
      child: Column(
        children: [
          Icon(Icons.groups_outlined, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            _store.failed
                ? L('Couldn\'t load groups. Pull to try again.', 'No se pudieron cargar los grupos. Desliza para intentar de nuevo.')
                : L('No group rides yet. Be the first to share one!', 'Aún no hay rodadas grupales. ¡Sé el primero en compartir una!'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}

/// "Você conhece uma pedalada em grupo?" — always the first card.
class _ShareCard extends StatelessWidget {
  final VoidCallback onShare;
  const _ShareCard({required this.onShare});

  @override
  Widget build(BuildContext context) {
    return RideCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L('Know of a group ride?', '¿Conoces una rodada grupal?'),
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            L('Share the place, time and days of the week so other cyclists can find it.', 'Cuenta el lugar, el horario y los días de la semana para que otros ciclistas la conozcan.'),
            style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onShare,
              icon: const Icon(Icons.add),
              label: Text(L('Share a group ride', 'Compartir una rodada grupal')),
            ),
          ),
        ],
      ),
    );
  }
}

void openGroupRideDetail(
  BuildContext context,
  GroupRide ride,
  GroupRidesStore store,
) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => GroupRideDetailScreen(ride: ride, store: store),
    ),
  );
}

/// One group ride. [full] shows all of the details (detail screen).
class GroupRideCard extends StatelessWidget {
  final GroupRide ride;
  final GroupRidesStore store;
  final VoidCallback? onTap;
  final bool full;

  /// Called after the post is deleted or its author blocked.
  final VoidCallback? onGone;

  const GroupRideCard({
    super.key,
    required this.ride,
    required this.store,
    this.onTap,
    this.full = false,
    this.onGone,
  });

  @override
  Widget build(BuildContext context) {
    final g = ride;
    final grey = Colors.grey.shade600;
    final days = formatGroupRideDays(g.days);
    return RideCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 6),
            child: Row(
              children: [
                ProfileAvatar(
                  avatarUrl: g.avatarUrl,
                  assetAvatar: g.avatar,
                  size: 38,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        g.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        formatRelative(g.createdAt),
                        style: TextStyle(fontSize: 12, color: grey),
                      ),
                    ],
                  ),
                ),
                _PostMenu(ride: g, store: store, onGone: onGone),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              g.title,
              maxLines: full ? null : 2,
              overflow: full ? null : TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Text(
              '📍 ${g.place}',
              maxLines: full ? null : 2,
              overflow: full ? null : TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15),
            ),
          ),
          if (days.isNotEmpty || (g.timeOfDay ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (days.isNotEmpty) _Pill('🗓 $days'),
                  if ((g.timeOfDay ?? '').isNotEmpty)
                    _Pill('🕖 ${g.timeOfDay}'),
                ],
              ),
            ),
          if (g.details.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Text(
                g.details.trim(),
                maxLines: full ? null : 3,
                overflow: full ? null : TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: Colors.grey.shade800),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
            child: Row(
              children: [
                _LikeButton(ride: g, store: store),
                const SizedBox(width: 6),
                Icon(Icons.chat_bubble_outline, size: 19, color: grey),
                const SizedBox(width: 4),
                Text(
                  '${g.commentCount}',
                  style: TextStyle(fontSize: 14, color: grey),
                ),
                const SizedBox(width: 12),
                Icon(Icons.people_outline, size: 20, color: grey),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    L('${g.memberCount} ${g.memberCount == 1 ? 'member' : 'members'}', '${g.memberCount} ${g.memberCount == 1 ? 'participante' : 'participantes'}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: grey),
                  ),
                ),
                const Spacer(),
                _JoinButton(ride: g, store: store),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  const _Pill(this.text);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0xFFF2F2F7),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    ),
  );
}

class _LikeButton extends StatefulWidget {
  final GroupRide ride;
  final GroupRidesStore store;
  const _LikeButton({required this.ride, required this.store});

  @override
  State<_LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<_LikeButton> {
  bool _bounce = false;

  void _toggle() {
    HapticFeedback.lightImpact();
    setState(() => _bounce = true);
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _bounce = false);
    });
    widget.store.toggleLike(widget.ride);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.ride;
    return InkWell(
      onTap: _toggle,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: _bounce ? 1.35 : 1,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              child: Icon(
                g.likedByMe ? Icons.favorite : Icons.favorite_border,
                size: 21,
                color: g.likedByMe ? Colors.red : Colors.black87,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '${g.likeCount}',
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quero participar (joins right away) / Participando ✓ / Seu grupo.
class _JoinButton extends StatefulWidget {
  final GroupRide ride;
  final GroupRidesStore store;
  const _JoinButton({required this.ride, required this.store});

  @override
  State<_JoinButton> createState() => _JoinButtonState();
}

class _JoinButtonState extends State<_JoinButton> {
  bool _busy = false;

  Future<void> _run(Future<bool> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await action();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmLeave(String title) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Yes', 'Sí')),
          ),
        ],
      ),
    );
    if (ok == true) await _run(() => widget.store.leave(widget.ride));
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.ride;
    const compact = VisualDensity.compact;
    const pad = EdgeInsets.symmetric(horizontal: 12);
    switch (g.myStatus) {
      case 'owner':
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              L('Your group', 'Tu grupo'),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade700,
              ),
            ),
            if (g.pendingCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  L('${g.pendingCount} ${g.pendingCount == 1 ? 'request' : 'requests'}', '${g.pendingCount} ${g.pendingCount == 1 ? 'solicitud' : 'solicitudes'}'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ],
        );
      case 'pending':
        return OutlinedButton(
          onPressed: _busy ? null : () => _confirmLeave(L('Cancel request?', '¿Cancelar solicitud?')),
          style: OutlinedButton.styleFrom(visualDensity: compact, padding: pad),
          child: Text(L('Request sent', 'Solicitud enviada')),
        );
      case 'accepted':
        return OutlinedButton(
          onPressed: _busy ? null : () => _confirmLeave(L('Leave the group?', '¿Salir del grupo?')),
          style: OutlinedButton.styleFrom(
            visualDensity: compact,
            padding: pad,
            foregroundColor: Colors.green.shade700,
          ),
          child: Text(L('Joined ✓', 'Participando ✓')),
        );
      default:
        return FilledButton(
          onPressed: _busy
              ? null
              : () => _run(() => widget.store.requestJoin(g)),
          style: FilledButton.styleFrom(visualDensity: compact, padding: pad),
          child: Text(L('I want to join', 'Quiero participar')),
        );
    }
  }
}

enum _PostAction { delete, reportPost, reportUser, block }

/// "…" on a post: Excluir (mine, or any post for admins) and
/// Denunciar / Bloquear (others).
class _PostMenu extends StatelessWidget {
  final GroupRide ride;
  final GroupRidesStore store;
  final VoidCallback? onGone;
  const _PostMenu({required this.ride, required this.store, this.onGone});

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete post?', '¿Eliminar publicación?')),
        content: Text(ride.isMine
            ? L('Comments and members are removed too.', 'Los comentarios y participantes también se eliminan.')
            : L('You\'re deleting this as an admin.\nComments and members are removed too.', 'Lo estás eliminando como administrador.\nLos comentarios y participantes también se eliminan.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Delete', 'Eliminar')),
          ),
        ],
      ),
    );
    if (ok == true && await store.delete(ride)) onGone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final g = ride;
    final isAdmin = store.app.isAdmin;
    return PopupMenuButton<_PostAction>(
      icon: Icon(Icons.more_horiz, color: Colors.grey.shade600),
      tooltip: L('More options', 'Más opciones'),
      onSelected: (a) {
        switch (a) {
          case _PostAction.delete:
            _confirmDelete(context);
          case _PostAction.reportPost:
            showReportContentSheet(
              context,
              type: 'group_ride',
              id: g.id,
              title: L('Report post', 'Denunciar publicación'),
            );
          case _PostAction.reportUser:
            showReportUserSheet(
              context,
              userId: g.authorId,
              username: g.displayName,
            );
          case _PostAction.block:
            confirmBlockUser(
              context,
              userId: g.authorId,
              username: g.displayName,
              onBlocked: () {
                store.removeAuthor(g.authorId);
                onGone?.call();
              },
            );
        }
      },
      itemBuilder: (_) => [
            if (g.isMine || isAdmin)
              PopupMenuItem(
                value: _PostAction.delete,
                child: ListTile(
                  leading: Icon(Icons.delete_outline, color: Colors.red),
                  title: Text(L('Delete', 'Eliminar'), style: TextStyle(color: Colors.red)),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            if (!g.isMine) ...[
              PopupMenuItem(
                value: _PostAction.reportPost,
                child: ListTile(
                  leading: Icon(Icons.flag_outlined),
                  title: Text(L('Report post', 'Denunciar publicación')),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: _PostAction.reportUser,
                child: ListTile(
                  leading: Icon(Icons.report_outlined),
                  title: Text(L('Report user', 'Denunciar usuario')),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: _PostAction.block,
                child: ListTile(
                  leading: Icon(Icons.block, color: Colors.red),
                  title: Text(
                    L('Block user', 'Bloquear usuario'),
                    style: TextStyle(color: Colors.red),
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ],
    );
  }
}

// ── Create ────────────────────────────────────────────────────────────────────

class NewGroupRideScreen extends StatefulWidget {
  final GroupRidesStore store;
  const NewGroupRideScreen({super.key, required this.store});

  @override
  State<NewGroupRideScreen> createState() => _NewGroupRideScreenState();
}

class _NewGroupRideScreenState extends State<NewGroupRideScreen> {
  final _title = TextEditingController();
  final _place = TextEditingController();
  final _details = TextEditingController();
  final Set<String> _days = {};
  TimeOfDay? _time;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _details.dispose();
    super.dispose();
  }

  String? get _timeText => _time == null
      ? null
      : '${_time!.hour.toString().padLeft(2, '0')}:${_time!.minute.toString().padLeft(2, '0')}';

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 7, minute: 0),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t != null) setState(() => _time = t);
  }

  Future<void> _publish() async {
    final title = _title.text.trim();
    final place = _place.text.trim();
    String? err;
    if (title.length < 3) {
      err = L('The name must be at least 3 letters.', 'El nombre debe tener al menos 3 letras.');
    } else if (place.length < 3) {
      err = L('The location must be at least 3 letters.', 'El lugar debe tener al menos 3 letras.');
    } else if (_days.isEmpty) {
      err = L('Pick at least one day of the week.', 'Elige al menos un día de la semana.');
    } else if (_time == null) {
      err = L('Pick a time.', 'Elige la hora.');
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final res = await widget.store.create(
      title: title,
      place: place,
      days: kGroupRideDays.where(_days.contains).toList(),
      time: _timeText!,
      details: _details.text.trim(),
    );
    if (!mounted) return;
    if (res == null) {
      widget.store.app.showToast(L('Group ride posted!', '¡Rodada grupal publicada!'));
      Navigator.pop(context);
    } else {
      setState(() {
        _sending = false;
        _error = res;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: Text(L('New group ride', 'Nueva rodada grupal')),
        backgroundColor: const Color(0xFFF2F2F7),
        foregroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: L('Cancel', 'Cancelar'),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          TextButton(
            onPressed: _sending ? null : _publish,
            child: Text(
              L('Post', 'Publicar'),
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + bottomGap(context)),
        children: [
          Text(L('Group ride name', 'Nombre de la rodada'), style: label),
          const SizedBox(height: 6),
          TextField(
            controller: _title,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: L('E.g. Sunday Waterfront Ride', 'Ej.: Rodada del domingo'),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text(L('Meeting place', 'Punto de encuentro'), style: label),
          const SizedBox(height: 6),
          TextField(
            controller: _place,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: L('E.g. Meridian Hill Park, main entrance', 'Ej.: Meridian Hill Park, entrada principal'),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text(L('Days of the week', 'Días de la semana'), style: label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in kGroupRideDays)
                FilterChip(
                  label: Text(_dayLabels[d]!),
                  selected: _days.contains(d),
                  showCheckmark: false,
                  onSelected: (on) =>
                      setState(() => on ? _days.add(d) : _days.remove(d)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(L('Time', 'Horario'), style: label),
          const SizedBox(height: 6),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
            child: ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(
                _time?.format(context) ?? L('Pick a time', 'Elegir hora'),
                style: TextStyle(
                  color: _time == null ? Colors.grey.shade600 : null,
                ),
              ),
              onTap: _pickTime,
            ),
          ),
          const SizedBox(height: 16),
          Text(L('Details', 'Detalles'), style: label),
          const SizedBox(height: 6),
          TextField(
            controller: _details,
            maxLength: 1000,
            minLines: 3,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: L('pace, distance, level, group contact…', 'ritmo, distancia, nivel, contacto del grupo…'),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 14),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            L('Don\'t include phone numbers or home addresses. Posts can be reported.', 'No pongas teléfono ni dirección personal. Las publicaciones pueden denunciarse.'),
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _sending ? null : _publish,
            child: _sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(L('Post', 'Publicar')),
          ),
        ],
      ),
    );
  }
}

// ── Detail ────────────────────────────────────────────────────────────────────

class GroupRideDetailScreen extends StatefulWidget {
  final GroupRide ride;
  final GroupRidesStore store;
  const GroupRideDetailScreen({
    super.key,
    required this.ride,
    required this.store,
  });

  @override
  State<GroupRideDetailScreen> createState() => _GroupRideDetailScreenState();
}

class _GroupRideDetailScreenState extends State<GroupRideDetailScreen> {
  List<GroupRidePerson> _people = [];
  List<GroupRideComment> _comments = [];
  bool _loading = true;
  final _input = TextEditingController();
  bool _sending = false;
  final Set<String> _busy = {};
  String? _lastStatus;

  GroupRide get _g => widget.ride;
  GroupRidesStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _lastStatus = _g.myStatus;
    _store.addListener(_onStoreChanged);
    _load();
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _input.dispose();
    super.dispose();
  }

  /// Joining / leaving from the card changes the people list.
  void _onStoreChanged() {
    if (_g.myStatus != _lastStatus) {
      _lastStatus = _g.myStatus;
      _loadPeople();
    }
  }

  Future<void> _load() async {
    await Future.wait([_loadPeople(), _loadComments()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadPeople() async {
    try {
      final rows = await supabase.rpc(
        'group_ride_people',
        params: {'p_id': _g.id},
      );
      final list = (rows as List)
          .map((r) => GroupRidePerson.fromJson(r as Map<String, dynamic>))
          .toList();
      if (mounted) setState(() => _people = list);
    } catch (e) {
      debugPrint('group_ride_people error: $e');
    }
  }

  Future<void> _loadComments() async {
    try {
      final rows = await supabase.rpc(
        'group_ride_comments_list',
        params: {'p_id': _g.id},
      );
      final list = (rows as List)
          .map((r) => GroupRideComment.fromJson(r as Map<String, dynamic>))
          .toList();
      if (mounted) {
        setState(() => _comments = list);
        if (_g.commentCount != list.length) {
          _g.commentCount = list.length;
          _store.changed();
        }
      }
    } catch (e) {
      debugPrint('group_ride_comments_list error: $e');
    }
  }

  void _close() {
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _addFriend(GroupRidePerson p) async {
    if (_busy.contains(p.userId)) return;
    setState(() => _busy.add(p.userId));
    final status = await context.read<RidesState>().sendFriendRequest(p.userId);
    if (!mounted) return;
    setState(() {
      _busy.remove(p.userId);
      if (status == 'friends') {
        p.isFriend = true;
      } else if (status != null) {
        p.requestPending = true;
      }
    });
  }

  /// The creator or an admin takes someone out of the group.
  Future<void> _removeMember(GroupRidePerson p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Remove ${p.displayName} from the group?', '¿Eliminar a ${p.displayName} del grupo?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Remove', 'Quitar')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await supabase.rpc(
        'remove_group_ride_member',
        params: {'p_id': _g.id, 'p_user': p.userId},
      );
      if (_g.memberCount > 1) _g.memberCount--;
      _store.changed();
      if (mounted) setState(() => _people.remove(p));
    } catch (e) {
      debugPrint('remove_group_ride_member error: $e');
      _store.app.showToast(L('Couldn\'t remove from the group.', 'No se pudo eliminar del grupo.'));
    }
  }

  Future<void> _answer(GroupRidePerson p, bool accept) async {
    if (_busy.contains(p.userId)) return;
    setState(() => _busy.add(p.userId));
    try {
      await supabase.rpc(
        'answer_group_ride_member',
        params: {'p_id': _g.id, 'p_user': p.userId, 'p_accept': accept},
      );
      if (_g.pendingCount > 0) _g.pendingCount--;
      if (accept) _g.memberCount++;
      _store.changed();
      if (!mounted) return;
      setState(() {
        if (accept) {
          p.status = 'accepted';
        } else {
          _people.remove(p);
        }
      });
    } catch (e) {
      debugPrint('answer_group_ride_member error: $e');
      _store.app.showToast(L('Couldn\'t respond to the request.', 'No se pudo responder a la solicitud.'));
    }
    if (mounted) setState(() => _busy.remove(p.userId));
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await supabase.rpc(
        'add_group_ride_comment',
        params: {'p_id': _g.id, 'p_body': body},
      );
      _input.clear();
      if (mounted) FocusScope.of(context).unfocus();
      await _loadComments();
    } catch (e) {
      debugPrint('add_group_ride_comment error: $e');
      _store.app.showToast(
        '$e'.contains('too_many_comments')
            ? L('You\'ve commented a lot. Try again later.', 'Comentaste muchas veces. Intenta más tarde.')
            : L('Couldn\'t send the comment.', 'No se pudo enviar el comentario.'),
      );
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _deleteComment(GroupRideComment c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Delete comment?', '¿Eliminar comentario?')),
        content: c.isMine || _g.isMine
            ? null
            : Text(L('You\'re deleting as an administrator.', 'Estás eliminando como administrador.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Delete', 'Eliminar')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase.rpc('delete_group_ride_comment', params: {'p_id': c.id});
      await _loadComments();
    } catch (e) {
      debugPrint('delete_group_ride_comment error: $e');
      _store.app.showToast(L('Couldn\'t delete the comment.', 'No se pudo eliminar el comentario.'));
    }
  }

  void _onBlocked(String userId) {
    if (userId == _g.authorId) {
      _store.removeAuthor(userId);
      _close();
      return;
    }
    _store.refresh();
    _load();
  }

  /// Long-press or "…" on a comment.
  Future<void> _commentMenu(GroupRideComment c) async {
    final canDelete = c.isMine || _g.isMine || _store.app.isAdmin;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canDelete)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: Text(
                  L('Delete', 'Eliminar'),
                  style: TextStyle(color: Colors.red),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            if (!c.isMine) ...[
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: Text(L('Report comment', 'Denunciar comentario')),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
              ListTile(
                leading: const Icon(Icons.report_outlined),
                title: Text(L('Report user', 'Denunciar usuario')),
                onTap: () => Navigator.pop(ctx, 'reportUser'),
              ),
              ListTile(
                leading: const Icon(Icons.block, color: Colors.red),
                title: Text(
                  L('Block user', 'Bloquear usuario'),
                  style: TextStyle(color: Colors.red),
                ),
                onTap: () => Navigator.pop(ctx, 'block'),
              ),
            ],
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'delete':
        await _deleteComment(c);
      case 'report':
        await showReportContentSheet(
          context,
          type: 'group_ride_comment',
          id: c.id,
          title: L('Report comment', 'Denunciar comentario'),
        );
      case 'reportUser':
        await showReportUserSheet(
          context,
          userId: c.authorId,
          username: c.displayName,
        );
      case 'block':
        await confirmBlockUser(
          context,
          userId: c.authorId,
          username: c.displayName,
          onBlocked: () => _onBlocked(c.authorId),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return WithToast(
      child: Scaffold(
        backgroundColor: const Color(0xFFF2F2F7),
        appBar: AppBar(
          title: Text(L('Group ride', 'Rodada grupal')),
          backgroundColor: const Color(0xFFF2F2F7),
          foregroundColor: Colors.black,
          elevation: 0,
        ),
        body: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListenableBuilder(
                  listenable: _store,
                  builder: (context, _) => ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + bottomGap(context)),
                    children: [
                      GroupRideCard(
                        ride: _g,
                        store: _store,
                        full: true,
                        onGone: _close,
                      ),
                      SectionTitle(L('Participants', 'Participantes')),
                      _peopleCard(),
                      SectionTitle(L('Comments', 'Comentarios')),
                      _commentsCard(),
                    ],
                  ),
                ),
              ),
            ),
            _inputBar(),
          ],
        ),
      ),
    );
  }

  Widget _peopleCard() {
    if (_loading && _people.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return RideCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (int i = 0; i < _people.length; i++) ...[
            _personRow(_people[i]),
            if (i < _people.length - 1)
              Divider(height: 1, color: Colors.grey.shade200, indent: 66),
          ],
        ],
      ),
    );
  }

  void _openPerson(GroupRidePerson p) => showUserSummary(context,
      userId: p.userId,
      username: p.displayName,
      avatar: p.avatar,
      avatarUrl: p.avatarUrl,
      onBlocked: () => _onBlocked(p.userId));

  Widget _personRow(GroupRidePerson p) {
    final subtitle = switch (p.status) {
      'owner' => L('Organizer', 'Organizador'),
      'pending' => L('Request to join', 'Solicitud para unirse'),
      _ => null,
    };
    final busy = _busy.contains(p.userId);
    const compact = VisualDensity.compact;
    const pad = EdgeInsets.symmetric(horizontal: 10);
    Widget? action;
    if (p.isMe) {
      action = Text(L('You', 'Tú'), style: TextStyle(color: Colors.grey.shade600));
    } else if (_g.isMine && p.status == 'pending') {
      action = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton(
            onPressed: busy ? null : () => _answer(p, true),
            style: FilledButton.styleFrom(visualDensity: compact, padding: pad),
            child: Text(L('Accept', 'Aceptar')),
          ),
          const SizedBox(width: 6),
          OutlinedButton(
            onPressed: busy ? null : () => _answer(p, false),
            style: OutlinedButton.styleFrom(
              visualDensity: compact,
              padding: pad,
            ),
            child: Text(L('Decline', 'Rechazar')),
          ),
        ],
      );
    } else if (p.isFriend) {
      action = Text(L('Friends', 'Amigos'), style: TextStyle(color: Colors.grey.shade600));
    } else if (p.requestPending) {
      action = Text(
        L('Request sent', 'Solicitud enviada'),
        style: TextStyle(color: Colors.grey.shade600),
      );
    } else {
      action = OutlinedButton(
        onPressed: busy ? null : () => _addFriend(p),
        style: OutlinedButton.styleFrom(visualDensity: compact, padding: pad),
        child: Text(L('Add', 'Agregar')),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      child: Row(
        children: [
          GestureDetector(
            onTap: p.isMe ? null : () => _openPerson(p),
            child: ProfileAvatar(
              avatarUrl: p.avatarUrl,
              assetAvatar: p.avatar,
              size: 40,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: p.isMe ? null : () => _openPerson(p),
                  child: Text(
                  p.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
              ],
            ),
          ),
          action,
          if (p.isMe)
            const SizedBox(width: 10)
          else
            UserActionsMenu(
              userId: p.userId,
              username: p.displayName,
              onBlocked: () => _onBlocked(p.userId),
              onRemoveFromGroup:
                  p.status == 'accepted' && (_g.isMine || _store.app.isAdmin)
                      ? () => _removeMember(p)
                      : null,
            ),
        ],
      ),
    );
  }

  Widget _commentsCard() {
    if (_loading && _comments.isEmpty) return const SizedBox.shrink();
    if (_comments.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Text(
          L('No comments yet.', 'Aún no hay comentarios.'),
          style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
        ),
      );
    }
    return RideCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (int i = 0; i < _comments.length; i++) ...[
            _commentRow(_comments[i]),
            if (i < _comments.length - 1)
              Divider(height: 1, color: Colors.grey.shade200, indent: 58),
          ],
        ],
      ),
    );
  }

  Widget _commentRow(GroupRideComment c) {
    return InkWell(
      onLongPress: () => _commentMenu(c),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProfileAvatar(
              avatarUrl: c.avatarUrl,
              assetAvatar: c.avatar,
              size: 34,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          c.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        formatRelative(c.createdAt),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(c.body, style: const TextStyle(fontSize: 15)),
                ],
              ),
            ),
            IconButton(
              icon: Icon(
                Icons.more_horiz,
                size: 20,
                color: Colors.grey.shade600,
              ),
              tooltip: L('More options', 'Más opciones'),
              visualDensity: VisualDensity.compact,
              onPressed: () => _commentMenu(c),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inputBar() {
    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: L('Write about the group ride…', 'Escribe sobre la rodada grupal…'),
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: Color(0xFFF2F2F7),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _send,
                    tooltip: L('Send', 'Enviar'),
                    icon: _sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.send,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
                child: Text(
                  L('Group ride topics only. Comments can be reported.', 'Solo temas de la rodada grupal. Los comentarios pueden denunciarse.'),
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Report content (report_content RPC) ───────────────────────────────────────

/// Reasons accepted by `report_content`.
enum ContentReportReason {
  harassment('Harassment or abuse‖Acoso u ofensa'),
  inappropriate('Inappropriate content‖Contenido inapropiado'),
  spam('Spam or advertising‖Spam o publicidad'),
  fake('False information‖Información falsa'),
  other('Other reason‖Otro motivo');

  final String _label;
  String get label => Lx(_label);
  const ContentReportReason(this._label);
}

/// Sheet to report a piece of content ([type] = 'group_ride',
/// 'group_ride_comment' or 'road_issue'). Shows "Obrigado. Um administrador
/// vai analisar." when sent.
Future<void> showReportContentSheet(
  BuildContext context, {
  required String type,
  required String id,
  required String title,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ReportContentSheet(type: type, id: id, title: title),
  );
  if (sent == true && context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(L('Thank you. An administrator will review it.', 'Gracias. Un administrador lo revisará.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

class _ReportContentSheet extends StatefulWidget {
  final String type;
  final String id;
  final String title;
  const _ReportContentSheet({
    required this.type,
    required this.id,
    required this.title,
  });

  @override
  State<_ReportContentSheet> createState() => _ReportContentSheetState();
}

class _ReportContentSheetState extends State<_ReportContentSheet> {
  ContentReportReason _reason = ContentReportReason.harassment;
  final _details = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await supabase.rpc(
        'report_content',
        params: {
          'p_type': widget.type,
          'p_id': widget.id,
          'p_reason': _reason.name,
          'p_details': _details.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('report_content error: $e');
      if (mounted) {
        setState(() {
          _error = L('Couldn\'t send. Try again.', 'No se pudo enviar. Inténtalo de nuevo.');
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: bottomGap(context),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(L('Cancel', 'Cancelar')),
                  ),
                  Expanded(
                    child: Text(
                      widget.title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _sending ? null : _send,
                    child: Text(
                      L('Send', 'Enviar'),
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                L('WHAT HAPPENED?', '¿QUÉ PASÓ?'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade600,
                ),
              ),
            ),
            RadioGroup<ContentReportReason>(
              groupValue: _reason,
              onChanged: (v) {
                if (v != null) setState(() => _reason = v);
              },
              child: Column(
                children: [
                  for (final r in ContentReportReason.values)
                    RadioListTile<ContentReportReason>(
                      value: r,
                      title: Text(r.label),
                      dense: true,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _details,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  hintText: L('Tell us more (optional)', 'Cuéntanos más (opcional)'),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Text(
                L('Reports are anonymous. The team reviews them and may remove the content or ban the account from the app.', 'La denuncia es anónima. El equipo la revisa y puede eliminar el contenido o bloquear la cuenta de la app.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                ),
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
