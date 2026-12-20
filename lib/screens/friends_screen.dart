import '../localization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models/poi.dart' show POI;
import '../models/poi_type.dart' show POIType;
import '../moderation.dart';
import '../ride_models.dart';
import '../rides_state.dart';
import '../user_summary.dart';
import '../widgets/ride_widgets.dart';
import 'group_rides_screen.dart';
import 'ranking_screen.dart' show MyPositionCard, RankingScreen;
import 'ride_detail_screen.dart';
import '../bottom_gap.dart';

/// Amigos tab: friends' activity feed, friend management and km ranking.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

enum _Segment { activity, friends, ranking }

/// Top control of the tab: "Amigos" | "Grupos de pedal".
enum _Top { friends, groups }

class _FriendsScreenState extends State<FriendsScreen> {
  _Segment _segment = _Segment.activity;
  _Top _top = _Top.friends;
  int _handledGroupsRequest = 0;
  int _handledFriendsRequest = 0;

  void _onShown() {
    final rides = context.read<RidesState>();
    rides.fetchFeed();
    rides.fetchFriends();
    rides.fetchSuggestions();
    rides.reportArea(); // no-op unless a location is known
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = context.select<AppState, bool>((s) => s.isLoggedIn);
    final pending = context.select<RidesState, int>(
        (r) => r.friends.where((f) => f.relation == 'received').length);
    // A group-ride notification was opened: show "Grupos de pedal".
    final groupsRequest =
        context.select<AppState, int>((s) => s.groupRidesRequestId);
    if (groupsRequest != _handledGroupsRequest) {
      _handledGroupsRequest = groupsRequest;
      if (_top != _Top.groups) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _top = _Top.groups);
        });
      }
    }
    // A friend request was opened: show Amigos → Amigos.
    final friendsRequest =
        context.select<AppState, int>((s) => s.friendsRequestId);
    if (friendsRequest != _handledFriendsRequest) {
      _handledFriendsRequest = friendsRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _top = _Top.friends;
          _segment = _Segment.friends;
        });
      });
    }
    final topControl = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<_Top>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: _Top.friends,
              label: Badge(
                isLabelVisible: pending > 0 && _top != _Top.friends,
                label: Text('$pending'),
                offset: const Offset(12, -6),
                child: Text(L('Friends', 'Amigos')),
              ),
            ),
            ButtonSegment(
                value: _Top.groups, label: Text(L('Group rides', 'Rodadas grupales'))),
          ],
          selected: {_top},
          onSelectionChanged: (s) => setState(() => _top = s.first),
        ),
      ),
    );

    return WithToast(
      child: Scaffold(
        backgroundColor: const Color(0xFFF2F2F7),
        appBar: AppBar(
          title: Text(L('Friends', 'Amigos'),
              style: TextStyle(fontWeight: FontWeight.bold)),
          centerTitle: true,
          backgroundColor: const Color(0xFFF2F2F7),
          foregroundColor: Colors.black,
          elevation: 0,
          automaticallyImplyLeading: false,
        ),
        body: !loggedIn
            ? Column(
                children: [
                  topControl,
                  Expanded(
                    child: _top == _Top.groups
                        ? LoginPrompt(
                            icon: Icons.groups,
                            title: L('Group rides', 'Rodadas grupales'),
                            message: L('Sign in to see and share group rides.', 'Inicia sesión para ver y compartir rodadas grupales.'),
                          )
                        : LoginPrompt(
                            icon: Icons.people,
                            title: L('Ride with friends', 'Pedalea con amigos'),
                            message: L('Sign in to add friends, see their rides and the mileage leaderboard.', 'Inicia sesión para agregar amigos, ver sus paseos y el ranking de kilómetros.'),
                          ),
                  ),
                ],
              )
            : OnTabShown(
                onShown: _onShown,
                child: Column(
                  children: [
                    topControl,
                    Expanded(
                      child: IndexedStack(
                        index: _top.index,
                        children: [
                          _friendsBody(pending),
                          GroupRidesView(
                            active: _top == _Top.groups,
                            refreshToken: groupsRequest,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  /// The "Amigos" segment: Atividade | Amigos | Ranking.
  Widget _friendsBody(int pending) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<_Segment>(
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(
                                value: _Segment.activity,
                                label: Text(L('Activity', 'Actividad'))),
                            ButtonSegment(
                              value: _Segment.friends,
                              label: Badge(
                                isLabelVisible: pending > 0,
                                label: Text('$pending'),
                                offset: const Offset(12, -6),
                                child: Text(L('Friends', 'Amigos')),
                              ),
                            ),
                            ButtonSegment(
                                value: _Segment.ranking,
                                label: Text(L('Leaderboard', 'Ranking'))),
                          ],
                          selected: {_segment},
                          onSelectionChanged: (s) =>
                              setState(() => _segment = s.first),
                        ),
                      ),
                    ),
                    // The Amigos segment has its own list of requests.
                    if (_segment != _Segment.friends)
                      _PendingRequests(
                          onSeeAll: () => setState(
                              () => _segment = _Segment.friends)),
                    Expanded(
                      child: IndexedStack(
                        index: _segment.index,
                        children: [
                          const _ActivityFeed(),
                          _FriendsList(
                              active: _top == _Top.friends &&
                                  _segment == _Segment.friends),
                          _Ranking(
                              active: _top == _Top.friends &&
                                  _segment == _Segment.ranking),
                        ],
                      ),
                    ),
                  ],
                );
}

void _openRide(BuildContext context, RideSummary ride) {
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => RideDetailScreen(ride: ride)));
}

/// Recusar / Aceitar: small buttons leave room for the name.
final _compactButton = ButtonStyle(
  visualDensity: VisualDensity.compact,
  minimumSize: WidgetStateProperty.all(const Size(0, 40)),
  padding:
      WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 10)),
);

/// "Pedidos de conexão": requests waiting for my answer, on top of the tab
/// until each one is accepted or refused.
class _PendingRequests extends StatelessWidget {
  static const _max = 2;
  final VoidCallback onSeeAll;
  const _PendingRequests({required this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    final rides = context.watch<RidesState>();
    final received =
        rides.friends.where((f) => f.relation == 'received').toList();
    if (received.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: RideCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(L('👋 Connection requests (${received.length})', '👋 Solicitudes de conexión (${received.length})'),
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            for (final f in received.take(_max))
              _PersonRow(
                userId: f.userId,
                username: f.username,
                avatar: f.avatar,
                avatarUrl: f.avatarUrl,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      style: _compactButton,
                      onPressed: () =>
                          rides.respondFriendRequest(f.requestId, false),
                      child: Text(L('Decline', 'Rechazar')),
                    ),
                    FilledButton(
                      style: _compactButton,
                      onPressed: () =>
                          rides.respondFriendRequest(f.requestId, true),
                      child: Text(L('Accept', 'Aceptar')),
                    ),
                  ],
                ),
              ),
            if (received.length > _max)
              Center(
                child: TextButton(
                  onPressed: onSeeAll,
                  child: Text(L('See all (${received.length})', 'Ver todos (${received.length})')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Atividade ─────────────────────────────────────────────────────────────────

/// Friends' rides (with likes) and the places they added to the map.
class _ActivityFeed extends StatelessWidget {
  const _ActivityFeed();

  @override
  Widget build(BuildContext context) {
    final rides = context.watch<RidesState>();
    final feed = rides.feed;
    final weekStart = DateTime.now().subtract(const Duration(days: 7));
    final weekRides = feed
        .where((a) => a.isRide && !a.isMine && !a.at.isBefore(weekStart))
        .toList();

    return RefreshIndicator(
      onRefresh: rides.fetchFeed,
      child: feed.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 80),
                if (rides.feedLoading)
                  const Center(child: CircularProgressIndicator())
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40),
                    child: Column(
                      children: [
                        Icon(Icons.directions_bike,
                            size: 56, color: Colors.grey.shade400),
                        const SizedBox(height: 12),
                        Text(
                          L('Nothing here yet', 'Nada por aquí todavía'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          L('Add friends to see their rides and the places they add to the map.', 'Agrega amigos para ver sus paseos y los lugares que agregan al mapa.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 15, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              itemCount: feed.length + (weekRides.isEmpty ? 0 : 1),
              itemBuilder: (context, i) {
                if (weekRides.isNotEmpty) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _WeekSummary(rides: weekRides),
                    );
                  }
                  i--;
                }
                final item = feed[i];
                final Widget card;
                if (item.isRide && item.ride != null) {
                  card = _ActivityRideCard(item: item);
                } else if (item.isPoint) {
                  card = _ActivityPointCard(item: item);
                } else {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: card,
                );
              },
            ),
    );
  }
}

/// "Seus amigos esta semana": km, rides and friends in the last 7 days.
class _WeekSummary extends StatelessWidget {
  final List<ActivityItem> rides;
  const _WeekSummary({required this.rides});

  @override
  Widget build(BuildContext context) {
    final km = rides.fold<double>(0, (s, a) => s + (a.ride?.distanceM ?? 0)) /
        1000;
    final people = rides.map((a) => a.userId).toSet().length;
    final n = rides.length;
    return RideCard(
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.orange.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.local_fire_department,
                color: Colors.orange, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(L('Your friends this week', 'Tus amigos esta semana'),
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  L('${formatKm(km)} in $n ride${n == 1 ? '' : 's'} · $people friend${people == 1 ? '' : 's'}', '${formatKm(km)} en $n paseo${n == 1 ? '' : 's'} · $people amigo${people == 1 ? '' : 's'}'),
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityRideCard extends StatelessWidget {
  final ActivityItem item;
  const _ActivityRideCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final ride = item.ride!;
    return RideCard(
      padding: EdgeInsets.zero,
      onTap: () => _openRide(context, ride),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                GestureDetector(
                  onTap: item.isMine
                      ? null
                      : () => showUserSummary(context,
                          userId: item.userId,
                          username: item.name,
                          avatar: item.avatar,
                          avatarUrl: item.avatarUrl),
                  child: ProfileAvatar(
                      avatarUrl: item.avatarUrl,
                      assetAvatar: item.avatar,
                      size: 38),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                      Text(formatRelative(item.at),
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600)),
                    ],
                  ),
                ),
                Icon(visibilityIcon(ride.visibility),
                    size: 16, color: Colors.grey.shade500),
                if (!item.isMine)
                  UserActionsMenu(
                    userId: item.userId,
                    username: item.name,
                    onBlocked: () {
                      final rides = context.read<RidesState>();
                      rides.fetchFeed();
                      rides.fetchFriends();
                    },
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(ride.title.isEmpty ? L('Ride', 'Paseo') : ride.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: Row(
              children: [
                StatValue(L('Distance', 'Distancia'), formatKm(ride.km), size: 16),
                const SizedBox(width: 24),
                StatValue(L('Time', 'Tiempo'), formatDuration(ride.durationS), size: 16),
                const SizedBox(width: 24),
                StatValue(L('Average', 'Promedio'), '${formatDecimal(ride.avgKmh * milesPerKm)} mph',
                    size: 16),
              ],
            ),
          ),
          // Static preview; taps fall through to the card.
          IgnorePointer(
            child: RideTrackMap(rideId: ride.id, height: 140),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 14, 4),
            child: _LikeBar(item: item),
          ),
        ],
      ),
    );
  }
}

/// Heart + "Curtido por …". You can't like your own ride, but you see who
/// did.
class _LikeBar extends StatefulWidget {
  final ActivityItem item;
  const _LikeBar({required this.item});

  @override
  State<_LikeBar> createState() => _LikeBarState();
}

class _LikeBarState extends State<_LikeBar> {
  bool _busy = false;
  bool _bounce = false;

  Future<void> _toggle() async {
    if (_busy) return;
    _busy = true;
    HapticFeedback.lightImpact();
    setState(() => _bounce = true);
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _bounce = false);
    });
    await context.read<RidesState>().toggleFeedLike(widget.item);
    _busy = false;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final text = likedByText(item.likers, item.likeCount);
    final grey = Colors.grey.shade600;
    return Row(
      children: [
        if (item.isMine)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
            child: Icon(
              item.likeCount > 0 ? Icons.favorite : Icons.favorite_border,
              size: 22,
              color: item.likeCount > 0 ? Colors.red : Colors.grey.shade400,
            ),
          )
        else
          IconButton(
            onPressed: _toggle,
            tooltip: item.likedByMe ? L('Unlike', 'Quitar me gusta') : L('Like', 'Me gusta'),
            visualDensity: VisualDensity.compact,
            icon: AnimatedScale(
              scale: _bounce ? 1.35 : 1,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              child: Icon(
                item.likedByMe ? Icons.favorite : Icons.favorite_border,
                color: item.likedByMe ? Colors.red : Colors.black87,
              ),
            ),
          ),
        if (text != null)
          Flexible(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showRideLikersSheet(context, item.ride!.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: grey)),
              ),
            ),
          )
        else if (!item.isMine)
          Text(L('Be the first to like', 'Sé el primero en dar me gusta'),
              style: TextStyle(fontSize: 13, color: Colors.grey.shade400)),
      ],
    );
  }
}

/// "Ana adicionou um novo Paraciclo" — tap shows it on the map.
class _ActivityPointCard extends StatelessWidget {
  final ActivityItem item;
  const _ActivityPointCard({required this.item});

  POIType? get _type =>
      POIType.fromRaw(item.poiType);

  /// "um novo Paraciclo", "uma nova Bomba de Ar".
  String get _article => L('a new ', 'un nuevo ');

  void _openOnMap(BuildContext context) {
    final lat = item.poiLat, lng = item.poiLng;
    if (lat == null || lng == null) return;
    final app = context.read<AppState>();
    final poi = app.pois.where((p) => p.id == item.poiId).firstOrNull ??
        POI(
          id: item.poiId ?? '',
          typeRaw: item.poiType ?? 'secure_parking',
          lat: lat,
          lng: lng,
          title: item.title ?? '',
          description: '',
          authorUsername: item.username,
          authorId: item.userId,
        );
    app.setSelectedPOI(poi);
    app.requestMapCenter(lat, lng);
    app.requestTab(0); // Mapa
  }

  @override
  Widget build(BuildContext context) {
    final type = _type;
    final title = item.title?.trim() ?? '';
    return RideCard(
      onTap: () => _openOnMap(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            height: 46,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ProfileAvatar(
                    avatarUrl: item.avatarUrl,
                    assetAvatar: item.avatar,
                    size: 40),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Text(type?.emoji ?? '📍',
                        style: const TextStyle(fontSize: 14)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    style: const TextStyle(fontSize: 14, color: Colors.black),
                    children: [
                      TextSpan(
                          text: item.name,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      const TextSpan(text: ' adicionou '),
                      TextSpan(
                          text: _article + (type?.label ?? L('place', 'lugar')),
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                if (title.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: Colors.grey.shade600)),
                ],
                const SizedBox(height: 3),
                Text(formatRelative(item.at),
                    style:
                        TextStyle(fontSize: 11, color: Colors.grey.shade500)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.map_outlined,
                size: 22, color: Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
    );
  }
}

// ── Amigos ────────────────────────────────────────────────────────────────────

class _FriendsList extends StatefulWidget {
  /// True while the Amigos segment is on screen: "Pessoas no BikeMap"
  /// reloads its first page each time it opens.
  final bool active;
  const _FriendsList({required this.active});

  @override
  State<_FriendsList> createState() => _FriendsListState();
}

class _FriendsListState extends State<_FriendsList> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _searching = false;
  List<UserSearchResult> _results = [];

  // ── "Pessoas no BikeMap" (browse_users, newest first, max 100) ──────────
  static const _peoplePage = 15;
  static const _peopleMax = 100;
  List<UserSearchResult> _people = [];
  final Map<String, DateTime> _joinedAt = {};
  bool _peopleLoading = false;
  bool _peopleMore = false;
  int _peopleGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) Future.microtask(() => _loadPeople(reset: true));
  }

  @override
  void didUpdateWidget(covariant _FriendsList old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      Future.microtask(() => _loadPeople(reset: true));
    }
  }

  Future<void> _loadPeople({required bool reset}) async {
    if (!mounted || !context.read<AppState>().isLoggedIn) return;
    final gen = ++_peopleGeneration;
    setState(() => _peopleLoading = true);
    try {
      final rows = await supabase.rpc('browse_users', params: {
        'p_limit': _peoplePage,
        'p_offset': reset ? 0 : _people.length,
      });
      if (!mounted || gen != _peopleGeneration) return;
      final page = <UserSearchResult>[];
      for (final r in (rows as List).cast<Map<String, dynamic>>()) {
        final u = UserSearchResult.fromJson(r);
        final d = r['created_at'] is String
            ? DateTime.tryParse(r['created_at'] as String)?.toLocal()
            : null;
        if (d != null) _joinedAt[u.id] = d;
        page.add(u);
      }
      setState(() {
        _people = reset ? page : [..._people, ...page];
        _peopleMore =
            page.length == _peoplePage && _people.length < _peopleMax;
        _peopleLoading = false;
      });
    } catch (e) {
      debugPrint('browse_users error: $e');
      if (mounted && gen == _peopleGeneration) {
        setState(() => _peopleLoading = false);
      }
    }
  }

  /// "Ver menos": back to the first 15.
  void _collapsePeople() {
    _peopleGeneration++;
    setState(() {
      _people = _people.take(_peoplePage).toList();
      _peopleMore = _people.length == _peoplePage;
      _peopleLoading = false;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _runSearch(q));
    setState(() {}); // shows / hides the clear button
  }

  Future<void> _runSearch(String q) async {
    q = q.trim();
    _query = q;
    if (q.length < 2) {
      setState(() {
        _results = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    final res = await context.read<RidesState>().searchUsers(q);
    if (!mounted || q != _query) return; // a newer search is running
    setState(() {
      _results = res;
      _searching = false;
    });
  }

  Future<void> _addFromSearch(UserSearchResult u) async {
    final status = await context.read<RidesState>().sendFriendRequest(u.id);
    if (status != null && mounted) _syncResult(u.id, status);
  }

  Future<void> _confirmRemove(FriendRow f) async {
    final rides = context.read<RidesState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Remove ${f.username}?', '¿Eliminar a ${f.username}?')),
        content: Text(
            L('You\'ll stop seeing each other\'s rides.', 'Dejarán de ver los paseos del otro.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L('Cancel', 'Cancelar'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(L('Remove', 'Quitar')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (await rides.removeFriend(f.userId, toast: L('Friend removed.', 'Amistad eliminada.'))) {
      _syncResult(f.userId, 'none');
    }
  }

  /// After blocking someone: drop them from the results and refresh.
  void _onBlocked(String userId) {
    final rides = context.read<RidesState>();
    if (mounted) {
      setState(() {
        _results.removeWhere((r) => r.id == userId);
        _people.removeWhere((r) => r.id == userId);
      });
    }
    rides.fetchFriends();
    rides.fetchFeed();
  }

  /// Keeps the search results' buttons in step with list actions.
  void _syncResult(String userId, Friendship state) {
    if (!mounted) return;
    setState(() {
      for (final r in [..._results, ..._people].where((r) => r.id == userId)) {
        r.friendship = state;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rides = context.watch<RidesState>();
    final received =
        rides.friends.where((f) => f.relation == 'received').toList();
    final accepted =
        rides.friends.where((f) => f.relation == 'friends').toList();
    final sent = rides.friends.where((f) => f.relation == 'sent').toList();
    final loggedIn = context.select<AppState, bool>((s) => s.isLoggedIn);

    return RefreshIndicator(
      onRefresh: () async {
        rides.reportArea();
        await Future.wait([
          rides.fetchFriends(),
          rides.fetchSuggestions(),
          _loadPeople(reset: true),
        ]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + bottomGap(context)),
        children: [
          // ── Search ──────────────────────────────────────────────────────
          TextField(
            controller: _search,
            onChanged: _onQueryChanged,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: L('Search by username', 'Buscar por nombre de usuario'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _search.clear();
                        _onQueryChanged('');
                      },
                    ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (_searching)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_query.length >= 2) ...[
            const SizedBox(height: 8),
            if (_results.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(L('No one found for "$_query".', 'No se encontró a nadie con "$_query".'),
                    style: TextStyle(color: Colors.grey.shade600)),
              )
            else
              RideCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final u in _results)
                      _PersonRow(
                        userId: u.id,
                        onFriendship: (st) => _syncResult(u.id, st),
                        onBlocked: () => _onBlocked(u.id),
                        username: u.username,
                        avatar: u.avatar,
                        avatarUrl: u.avatarUrl,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _searchButton(u),
                            UserActionsMenu(
                              userId: u.id,
                              username: u.username.isEmpty
                                  ? L('Rider', 'Ciclista')
                                  : u.username,
                              onBlocked: () => _onBlocked(u.id),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],

          // ── Pessoas no BikeMap (everyone, newest first) ─────────────────
          if (loggedIn && _people.isNotEmpty) ...[
            SectionTitle(L('People on BikeMap', 'Personas en BikeMap')),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(L('Newest first', 'Más nuevos primero'),
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
            ),
            RideCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final u in _people)
                    _PersonRow(
                      userId: u.id,
                      onFriendship: (st) => _syncResult(u.id, st),
                      onBlocked: () => _onBlocked(u.id),
                      username: u.username,
                      avatar: u.avatar,
                      avatarUrl: u.avatarUrl,
                      subtitle: _joinedAt[u.id] == null
                          ? null
                          : L('Joined ${DateFormat("MMMM y", 'en_US').format(_joinedAt[u.id]!)}', 'Se unió en ${DateFormat('MMMM y', 'es').format(_joinedAt[u.id]!)}'),
                      subtitleStyle:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _searchButton(u),
                          UserActionsMenu(
                            userId: u.id,
                            username:
                                u.username.isEmpty ? L('Rider', 'Ciclista') : u.username,
                            onBlocked: () => _onBlocked(u.id),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (_peopleLoading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_peopleMore)
                    TextButton(
                      onPressed: () => _loadPeople(reset: false),
                      child: Text(L('Show more', 'Ver más')),
                    ),
                  if (_people.length > _peoplePage)
                    TextButton(
                      onPressed: _collapsePeople,
                      child: Text(L('Show less', 'Ver menos')),
                    ),
                ],
              ),
          ],

          // ── Pessoas que você pode conhecer (only with an empty search) ──
          if (_search.text.trim().isEmpty && rides.suggestions.isNotEmpty) ...[
            SectionTitle(L('People you may know', 'Personas que quizá conozcas')),
            _SuggestionsRow(people: rides.suggestions),
          ],

          // ── Pedidos recebidos ──────────────────────────────────────────
          if (received.isNotEmpty) ...[
            SectionTitle(L('Received requests', 'Solicitudes recibidas')),
            RideCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final f in received)
                    _PersonRow(
                      userId: f.userId,
                      onFriendship: (st) => _syncResult(f.userId, st),
                      onBlocked: () => _onBlocked(f.userId),
                      username: f.username,
                      avatar: f.avatar,
                      avatarUrl: f.avatarUrl,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            style: _compactButton,
                            onPressed: () async {
                              if (await rides.respondFriendRequest(
                                  f.requestId, false)) {
                                _syncResult(f.userId, 'none');
                              }
                            },
                            child: Text(L('Decline', 'Rechazar')),
                          ),
                          FilledButton(
                            style: _compactButton,
                            onPressed: () async {
                              if (await rides.respondFriendRequest(
                                  f.requestId, true)) {
                                _syncResult(f.userId, 'friends');
                              }
                            },
                            child: Text(L('Accept', 'Aceptar')),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],

          // ── Amigos ─────────────────────────────────────────────────────
          SectionTitle(L('Friends', 'Amigos')),
          if (accepted.isEmpty)
            RideCard(
              child: rides.friendsLoading && rides.friends.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : Text(
                      L('Search for your friends by username and tap Connect. Once they accept, you can see each other\'s rides.', 'Busca a tus amigos por nombre de usuario y toca Conectar. Cuando acepten, verán los paseos del otro.'),
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
            )
          else
            RideCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final f in accepted)
                    _PersonRow(
                      userId: f.userId,
                      onFriendship: (st) => _syncResult(f.userId, st),
                      onBlocked: () => _onBlocked(f.userId),
                      username: f.username,
                      avatar: f.avatar,
                      avatarUrl: f.avatarUrl,
                      subtitle: L('${formatKm(f.kmThisYear)} in ${DateTime.now().year}${f.lastRideAt != null ? ' · ${formatRelative(f.lastRideAt)}' : ''}', '${formatKm(f.kmThisYear)} en ${DateTime.now().year}${f.lastRideAt != null ? ' · ${formatRelative(f.lastRideAt)}' : ''}'),
                      onLongPress: () => _confirmRemove(f),
                      trailing: UserActionsMenu(
                        userId: f.userId,
                        username:
                            f.username.isEmpty ? L('Rider', 'Ciclista') : f.username,
                        onRemoveFriend: () => _confirmRemove(f),
                        onBlocked: () => _onBlocked(f.userId),
                      ),
                    ),
                ],
              ),
            ),

          // ── Pedidos enviados ───────────────────────────────────────────
          if (sent.isNotEmpty) ...[
            SectionTitle(L('Sent requests', 'Solicitudes enviadas')),
            RideCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final f in sent)
                    _PersonRow(
                      userId: f.userId,
                      onFriendship: (st) => _syncResult(f.userId, st),
                      onBlocked: () => _onBlocked(f.userId),
                      username: f.username,
                      avatar: f.avatar,
                      avatarUrl: f.avatarUrl,
                      subtitle: L('Awaiting reply', 'Esperando respuesta'),
                      trailing: TextButton(
                        onPressed: () async {
                          if (await rides.removeFriend(f.userId,
                              toast: L('Request canceled.', 'Solicitud cancelada.'))) {
                            _syncResult(f.userId, 'none');
                          }
                        },
                        child: Text(L('Cancel', 'Cancelar')),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Button that follows the friendship state of a search result.
  Widget _searchButton(UserSearchResult u) {
    switch (u.friendship) {
      case 'friends':
        return OutlinedButton(onPressed: null, child: Text(L('Friends', 'Amigos')));
      case 'sent':
        return OutlinedButton(
            onPressed: null, child: Text(L('Request sent', 'Solicitud enviada')));
      case 'received':
        // send_friend_request auto-accepts when they already asked me.
        return FilledButton(
            onPressed: () => _addFromSearch(u), child: Text(L('Accept', 'Aceptar')));
      default:
        return FilledButton.tonal(
            onPressed: () => _addFromSearch(u),
            child: Text(L('Connect', 'Conectar')));
    }
  }
}

/// Horizontal cards with "Conectar". No reason, distance or place is ever
/// shown.
class _SuggestionsRow extends StatefulWidget {
  final List<SuggestedUser> people;
  const _SuggestionsRow({required this.people});

  @override
  State<_SuggestionsRow> createState() => _SuggestionsRowState();
}

class _SuggestionsRowState extends State<_SuggestionsRow> {
  final Set<String> _sent = {};
  final Set<String> _busy = {};

  Future<void> _connect(SuggestedUser p) async {
    if (_busy.contains(p.id)) return;
    setState(() => _busy.add(p.id));
    // Shows "Não é possível adicionar essa pessoa." when blocked.
    final status = await context.read<RidesState>().sendFriendRequest(p.id);
    if (!mounted) return;
    setState(() {
      _busy.remove(p.id);
      if (status != null) _sent.add(p.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 172,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: widget.people.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) => _card(widget.people[i]),
      ),
    );
  }

  Widget _card(SuggestedUser p) {
    final sent = _sent.contains(p.id);
    return SizedBox(
      width: 130,
      child: Stack(
        children: [
          RideCard(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  InkWell(
                    onTap: () => showUserSummary(context,
                        userId: p.id,
                        username: p.username,
                        avatar: p.avatar,
                        avatarUrl: p.avatarUrl, onFriendship: (_) {
                      if (mounted) setState(() => _sent.add(p.id));
                    },
                        onBlocked: () => context
                            .read<RidesState>()
                            .dismissSuggestion(p.id)),
                    child: Column(children: [
                      ProfileAvatar(
                          avatarUrl: p.avatarUrl,
                          assetAvatar: p.avatar,
                          size: 56),
                      const SizedBox(height: 8),
                      Text(p.username.isEmpty ? L('Rider', 'Ciclista') : p.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 34,
                    child: sent
                        ? Center(
                            child: Text(L('Request sent', 'Solicitud enviada'),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600)),
                          )
                        : FilledButton(
                            onPressed: _busy.contains(p.id)
                                ? null
                                : () => _connect(p),
                            style: FilledButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              visualDensity: VisualDensity.compact,
                            ),
                            child: Text(L('Connect', 'Conectar')),
                          ),
                  ),
                ],
              ),
            ),
          ),
          if (!sent)
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: L('Don\'t suggest again', 'No sugerir de nuevo'),
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                icon: Icon(Icons.close, color: Colors.grey.shade500),
                onPressed: () =>
                    context.read<RidesState>().dismissSuggestion(p.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  final String username;
  final String avatar;
  final String? avatarUrl;
  final String? subtitle;
  final TextStyle? subtitleStyle;
  final Widget trailing;
  final VoidCallback? onLongPress;
  /// Tap: the person's summary (user_summary.dart).
  final String userId;
  final ValueChanged<String>? onFriendship;
  final VoidCallback? onBlocked;
  const _PersonRow({
    required this.userId,
    this.onFriendship,
    this.onBlocked,
    required this.username,
    required this.avatar,
    required this.avatarUrl,
    required this.trailing,
    this.subtitle,
    this.subtitleStyle,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        onLongPress: onLongPress,
        onTap: () => showUserSummary(context,
            userId: userId,
            username: username,
            avatar: avatar,
            avatarUrl: avatarUrl,
            onFriendship: onFriendship,
            onBlocked: onBlocked),
        leading:
            ProfileAvatar(avatarUrl: avatarUrl, assetAvatar: avatar, size: 40),
        title: Text(username,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle:
            subtitle == null ? null : Text(subtitle!, style: subtitleStyle),
        trailing: trailing,
      );
}

// ── Ranking ───────────────────────────────────────────────────────────────────

class _Ranking extends StatefulWidget {
  final bool active;
  const _Ranking({required this.active});

  @override
  State<_Ranking> createState() => _RankingState();
}

class _RankingState extends State<_Ranking> {
  /// 'friends' / 'city' = km ranking; 'contrib' = map contributors ranking.
  String _scope = 'friends';
  /// Km ranking period: "Este mês" (true) / "Este ano" (false).
  bool _month = false;

  @override
  void didUpdateWidget(_Ranking old) {
    super.didUpdateWidget(old);
    // Refresh each time the segment is opened.
    if (widget.active && !old.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    if (_scope == 'contrib') {
      return; // SP's contributors ranking loads itself (RankingScreen).
    } else {
      await context.read<RidesState>().fetchRanking(_scope, month: _month);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rides = context.watch<RidesState>();
    final rows = rides.ranking[RidesState.rankingKey(_scope, month: _month)];
    final period = _month ? L('this month', 'este mes') : L('this year', 'este año');
    // The city shows the 20 first; my own row comes after them when I'm
    // further down, and goes on top instead.
    const cityTop = 20;
    final listed = _scope == 'city' ? rows?.take(cityTop).toList() : rows;
    final meBelow = _scope == 'city'
        ? rows?.skip(cityTop).where((r) => r.isMe).firstOrNull
        : null;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + bottomGap(context)),
        children: [
          SegmentedButton<String>(
            // Text only: three labels with icons don't fit a phone's width.
            showSelectedIcon: false,
            style: const ButtonStyle(
              padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 6)),
            ),
            segments: [
              ButtonSegment(value: 'friends', label: Text(L('Friends', 'Amigos'))),
              ButtonSegment(value: 'city', label: Text(L('City', 'Ciudad'))),
              ButtonSegment(value: 'contrib', label: Text(L('Contributions', 'Contribuciones'))),
            ],
            selected: {_scope},
            onSelectionChanged: (s) {
              setState(() => _scope = s.first);
              _load();
            },
          ),
          if (_scope != 'contrib') ...[
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: true, label: Text(L('This month', 'Este mes'))),
                ButtonSegment(value: false, label: Text(L('This year', 'Este año'))),
              ],
              selected: {_month},
              onSelectionChanged: (s) {
                setState(() => _month = s.first);
                _load();
              },
            ),
          ],
          if (meBelow != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: MyPositionCard(
                position: meBelow.rank,
                text: L('You rode ${formatKm(meBelow.km)} ${_month ? 'this month' : 'in ${DateTime.now().year}'}', 'Pedaleaste ${formatKm(meBelow.km)} ${_month ? 'este mes' : 'en ${DateTime.now().year}'}'),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
            child: Text(
                _scope == 'contrib'
                    ? L('Map contributors', 'Colaboradores del mapa')
                    : _month
                        ? L('Miles in ${DateFormat('MMMM', 'en_US').format(DateTime.now())}', 'Millas en ${DateFormat('MMMM', 'es').format(DateTime.now())}')
                        : L('Miles in ${DateTime.now().year}', 'Millas en ${DateTime.now().year}'),
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ),
          if (_scope == 'contrib')
            // SP's contributors ranking, the same one as the map's 🏆.
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.62,
              child: const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(14)),
                child: RankingScreen(embedded: true),
              ),
            )
          else if (rows == null || (rows.isEmpty && rides.rankingLoading))
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (rows.isEmpty)
            RideCard(
              child: Text(
                _scope == 'friends'
                    ? L('No one has ridden $period yet. Add friends and record rides to show up here!', 'Nadie ha pedaleado $period todavía. ¡Agrega amigos y graba paseos para aparecer aquí!')
                    : L('No one has ridden $period yet.', 'Nadie ha pedaleado $period todavía.'),
                style: TextStyle(color: Colors.grey.shade600),
              ),
            )
          else
            RideCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [for (final r in listed!) _RankingTile(row: r)],
              ),
            ),
        ],
      ),
    );
  }
}

class _RankingTile extends StatelessWidget {
  final RankingRow row;
  const _RankingTile({required this.row});

  @override
  Widget build(BuildContext context) {
    const medals = {1: '🥇', 2: '🥈', 3: '🥉'};
    final medal = medals[row.rank];
    return Container(
      color: row.isMe
          ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      child: ListTile(
        onTap: row.isMe
            ? null
            : () => showUserSummary(context,
                userId: row.userId,
                username: row.username,
                avatar: row.avatar,
                avatarUrl: row.avatarUrl),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 32,
              child: Text(
                medal ?? '${row.rank}º',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: medal != null ? 22 : 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade700),
              ),
            ),
            const SizedBox(width: 8),
            ProfileAvatar(
                avatarUrl: row.avatarUrl, assetAvatar: row.avatar, size: 36),
          ],
        ),
        title: Text(row.isMe ? L('${row.username} (you)', '${row.username} (tú)') : row.username,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontWeight: row.isMe ? FontWeight.bold : FontWeight.w500)),
        subtitle:
            Text(row.rides == 1 ? L('1 ride', '1 paseo') : L('${row.rides} rides', '${row.rides} paseos')),
        trailing: Text(formatKm(row.km),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
