import '../dc_bounds.dart';
import '../theft_risk.dart';
import '../localization.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../ride_recorder.dart';
import '../saved_routes.dart';
import 'critical_points.dart';

/// Centre of São Paulo (MASP), used as the search focus when the user's
/// location is unknown.
const routeSearchDefaultFocus = dcCenter;

// ---------------------------------------------------------------------------
// "Para onde?" search bar (bottom of the map, above "Adicionar bicicletário")
// ---------------------------------------------------------------------------

class RouteSearchPill extends StatelessWidget {
  final VoidCallback onTap;
  const RouteSearchPill({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 6,
      shadowColor: Colors.black38,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Icon(Icons.search, color: Color(0xFF1D4ED8), size: 26),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    L('Where to?', '¿A dónde?'),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF374151),
                    ),
                  ),
                ),
                Text('🛡️', style: TextStyle(fontSize: 18)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Full-screen route search: "De onde" + "Para onde?" (like Google Maps)
// ---------------------------------------------------------------------------

/// What the user picked in the route search. [origin] null means
/// "Minha localização". Either end may be [RouteDestination.myLocation]
/// (after a swap).
class RouteSearchResult {
  final RouteDestination? origin;
  final RouteDestination destination;
  const RouteSearchResult({required this.origin, required this.destination});
}

/// Opens the route search. Resolves to the chosen origin + destination, or
/// null if the user backed out.
Future<RouteSearchResult?> showRouteSearch(BuildContext context) {
  return Navigator.of(context).push<RouteSearchResult>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => const RouteSearchScreen(),
  ));
}

enum _Field { origin, destination }

const _blue = Color(0xFF1D4ED8);

class RouteSearchScreen extends StatefulWidget {
  const RouteSearchScreen({super.key});

  @override
  State<RouteSearchScreen> createState() => _RouteSearchScreenState();
}

class _RouteSearchScreenState extends State<RouteSearchScreen> {
  final _originCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  final _originFocus = FocusNode();
  final _destFocus = FocusNode();
  _Field _active = _Field.destination;

  /// Chosen places. Origin null + empty field = "Minha localização".
  RouteDestination? _origin;
  RouteDestination? _dest;

  Timer? _debounce;
  LatLng _focus = routeSearchDefaultFocus;
  List<RouteDestination> _addresses = const [];
  bool _searching = false;
  int _searchSeq = 0;
  List<SavedRoute> _savedRoutes = SavedRoutesApi.cache;

  TextEditingController get _activeCtrl =>
      _active == _Field.origin ? _originCtrl : _destCtrl;

  @override
  void initState() {
    super.initState();
    _originFocus.addListener(() {
      if (_originFocus.hasFocus) _setActive(_Field.origin);
    });
    _destFocus.addListener(() {
      if (_destFocus.hasFocus) _setActive(_Field.destination);
    });
    _loadFocus();
    _loadSavedRoutes();
  }

  Future<void> _loadSavedRoutes() async {
    // Called from initState: no setState before the first await.
    if (!context.read<AppState>().isLoggedIn) {
      _savedRoutes = SavedRoutesApi.cache = const [];
      return;
    }
    try {
      final list = await SavedRoutesApi.list();
      if (mounted) setState(() => _savedRoutes = list);
    } catch (e) {
      debugPrint('saved_routes error: $e');
    }
  }

  /// Tap on a saved route: plan it right away.
  void _openSavedRoute(SavedRoute r) {
    _debounce?.cancel();
    Navigator.of(context).pop(
        RouteSearchResult(origin: r.origin, destination: r.destination));
  }

  Future<void> _deleteSavedRoute(SavedRoute r) async {
    final previous = _savedRoutes;
    setState(() => _savedRoutes =
        _savedRoutes.where((x) => x.id != r.id).toList());
    try {
      await SavedRoutesApi.delete(r.id);
    } catch (e) {
      debugPrint('delete saved_route error: $e');
      if (mounted) {
        setState(() => _savedRoutes = previous);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(L('Couldn\'t delete. Try again.', 'No se pudo eliminar. Inténtalo de nuevo.'))));
      }
    }
  }

  Future<void> _savedRouteMenu(SavedRoute r) async {
    final delete = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(r.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${r.fromLabel} → ${r.toName}'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: Text(L('Delete', 'Eliminar'),
                  style: TextStyle(color: Colors.red)),
              onTap: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );
    if (delete == true) await _deleteSavedRoute(r);
  }

  Future<void> _loadFocus() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getLastKnownPosition();
      if (pos != null && mounted) {
        _focus = LatLng(pos.latitude, pos.longitude);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _originCtrl.dispose();
    _destCtrl.dispose();
    _originFocus.dispose();
    _destFocus.dispose();
    super.dispose();
  }

  void _setActive(_Field f) {
    if (_active == f) return;
    setState(() => _active = f);
    _onChanged(_activeCtrl.text, fromEdit: false);
  }

  void _onChanged(String text, {bool fromEdit = true}) {
    if (fromEdit) {
      // Editing a field un-picks its place.
      if (_active == _Field.origin) {
        _origin = null;
      } else {
        _dest = null;
      }
    }
    _debounce?.cancel();
    if (text.trim().length < 3) {
      _searchSeq++;
      setState(() {
        _addresses = const [];
        _searching = false;
      });
      return;
    }
    setState(() {}); // refresh local POI matches + clear button
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(text));
  }

  Future<void> _search(String text) async {
    final seq = ++_searchSeq;
    setState(() => _searching = true);
    final results =
        await context.read<AppState>().searchAddresses(text, _focus);
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _addresses = results;
      _searching = false;
    });
  }

  List<POI> _poiMatches(AppState state) {
    final q = _activeCtrl.text.trim().toLowerCase();
    if (q.length < 2) return const [];
    final matches = state.pois
        .where((p) =>
            (p.status == null || p.status == 'approved') &&
            // Only places a cyclist would ride to.
            p.canBeFavorite &&
            p.title.toLowerCase().contains(q))
        .toList();
    // Favorites first.
    final favs = matches.where((p) => state.favoriteIds.contains(p.id));
    final rest = matches.where((p) => !state.favoriteIds.contains(p.id));
    return [...favs, ...rest].take(6).toList();
  }

  /// Shown before the person types anything: their favorite places.
  List<POI> _favoritePOIs(AppState state) {
    if (state.favoriteIds.isEmpty) return const [];
    return state.pois
        .where((p) => state.favoriteIds.contains(p.id))
        .toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  RouteDestination _poiDestination(POI p) => RouteDestination(
        name: p.title,
        latLng: p.latLng,
        emoji: p.poiType.emoji,
      );

  bool get _originSet => _origin != null || _originCtrl.text.trim().isEmpty;

  void _pick(RouteDestination place) {
    _debounce?.cancel();
    _searchSeq++;
    if (_active == _Field.origin) {
      setState(() {
        if (place.isMyLocation) {
          _origin = null;
          _originCtrl.clear();
        } else {
          _origin = place;
          _originCtrl.text = place.name;
        }
        _addresses = const [];
        _searching = false;
      });
      if (_dest != null) {
        _finishIfReady();
      } else {
        _destFocus.requestFocus();
      }
      return;
    }
    setState(() {
      _dest = place;
      _destCtrl.text = place.name;
      _addresses = const [];
      _searching = false;
    });
    _finishIfReady();
  }

  void _finishIfReady() {
    final dest = _dest;
    if (dest == null) {
      _destFocus.requestFocus();
      return;
    }
    if (!_originSet) {
      _originFocus.requestFocus();
      return;
    }
    Navigator.of(context)
        .pop(RouteSearchResult(origin: _origin, destination: dest));
  }

  void _swap() {
    final oldOrigin = _origin ??
        (_originCtrl.text.trim().isEmpty ? RouteDestination.myLocation : null);
    final oldOriginText = _originCtrl.text;
    final oldDest = _dest;
    final oldDestText = _destCtrl.text;
    setState(() {
      // Origin takes the old destination.
      if (oldDest != null && oldDest.isMyLocation) {
        _origin = null;
        _originCtrl.clear();
      } else {
        _origin = oldDest;
        _originCtrl.text = oldDestText;
      }
      // Destination takes the old origin.
      _dest = oldOrigin;
      _destCtrl.text = oldOrigin?.isMyLocation == true
          ? RouteDestination.myLocation.name
          : oldOriginText;
    });
    _onChanged(_activeCtrl.text, fromEdit: false);
    if (_dest != null && _originSet) _finishIfReady();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pois = _poiMatches(state);
    final text = _activeCtrl.text.trim();
    final favorites = text.length < 2 ? _favoritePOIs(state) : const <POI>[];
    final savedRoutes =
        text.length < 2 && state.isLoggedIn ? _savedRoutes : const <SavedRoute>[];
    final picked = _active == _Field.origin ? _origin : _dest;
    // Results already settled for this field (its text is the picked place).
    final showResults = picked == null || picked.name != _activeCtrl.text;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: Text(L('Plan route', 'Planear ruta'),
            style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          // ── De onde / Para onde ──
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
            child: Row(
              children: [
                Column(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: _blue,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 2)
                        ],
                      ),
                    ),
                    Container(
                      width: 2,
                      height: 26,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: Colors.black12,
                    ),
                    const Icon(Icons.location_on, color: _red, size: 20),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    children: [
                      _SearchField(
                        controller: _originCtrl,
                        focusNode: _originFocus,
                        hint: L('My location', 'Mi ubicación'),
                        hintColor: _blue,
                        active: _active == _Field.origin,
                        onChanged: _onChanged,
                        onSubmitted: _submit,
                      ),
                      const SizedBox(height: 8),
                      _SearchField(
                        controller: _destCtrl,
                        focusNode: _destFocus,
                        autofocus: true,
                        hint: L('Where to? Address or place', '¿A dónde? Dirección o lugar'),
                        hintColor: Colors.black45,
                        active: _active == _Field.destination,
                        onChanged: _onChanged,
                        onSubmitted: _submit,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: L('Reverse', 'Invertir'),
                  onPressed: _swap,
                  icon: const Icon(Icons.swap_vert, color: _blue),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (_searching) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (_active == _Field.origin)
                  ListTile(
                    leading: const _EmojiCircle('📍', _blue),
                    title: Text(L('My location', 'Mi ubicación'),
                        style: TextStyle(
                            color: _blue, fontWeight: FontWeight.w600)),
                    onTap: () => _pick(RouteDestination.myLocation),
                  ),
                if (showResults) ...[
                  if (savedRoutes.isNotEmpty)
                    _SectionHeader(L('Saved routes', 'Rutas guardadas'),
                        icon: Icons.bookmark, iconColor: _blue),
                  ...savedRoutes.map((r) => Dismissible(
                        key: ValueKey('saved-route-${r.id}'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          color: Colors.red,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Text(L('Delete', 'Eliminar'),
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700)),
                        ),
                        onDismissed: (_) => _deleteSavedRoute(r),
                        child: ListTile(
                          leading: const _EmojiCircle('🔖', _blue),
                          title: Text(r.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${r.fromLabel} → ${r.toName}',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => _openSavedRoute(r),
                          onLongPress: () => _savedRouteMenu(r),
                        ),
                      )),
                  if (favorites.isNotEmpty)
                    _SectionHeader(L('My favorites', 'Mis favoritos'),
                        icon: Icons.favorite, iconColor: Colors.pink),
                  ...favorites.map((p) => ListTile(
                        leading: _EmojiCircle(p.poiType.emoji, p.poiType.color),
                        title: Text(p.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('♥︎ ${p.poiType.label}'),
                        onTap: () => _pick(_poiDestination(p)),
                      )),
                  if (pois.isNotEmpty) _SectionHeader(L('Map places', 'Lugares del mapa')),
                  ...pois.map((p) => ListTile(
                        leading: _EmojiCircle(p.poiType.emoji, p.poiType.color),
                        title: Text(p.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            L('${state.favoriteIds.contains(p.id) ? '♥︎ Favorite · ' : ''}${p.poiType.label}', '${state.favoriteIds.contains(p.id) ? '♥︎ Favorito · ' : ''}${p.poiType.label}')),
                        onTap: () => _pick(_poiDestination(p)),
                      )),
                  if (_addresses.isNotEmpty) _SectionHeader(L('Addresses', 'Direcciones')),
                  ..._addresses.map((a) => ListTile(
                        leading: const _EmojiCircle('📍', _red),
                        title: Text(a.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: a.subtitle == null
                            ? null
                            : Text(a.subtitle!,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                        onTap: () => _pick(a),
                      )),
                  if (text.length >= 3 &&
                      !_searching &&
                      pois.isEmpty &&
                      _addresses.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(L('No results found.', 'No se encontraron resultados.'),
                            style: TextStyle(color: Colors.black54)),
                      ),
                    ),
                ],
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 20, 20, 24),
                  child: Text(
                    L('The route favors bike lanes and warns you about crash spots.', 'La ruta prioriza ciclovías y avisa sobre lugares con accidentes.'),
                    style: TextStyle(color: Colors.black54, fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _submit(String t) {
    _debounce?.cancel();
    if (t.trim().length >= 3) _search(t);
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final Color hintColor;
  final bool active;
  final bool autofocus;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.hintColor,
    required this.active,
    required this.onChanged,
    required this.onSubmitted,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: active ? _blue : Colors.transparent, width: 1.5),
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        textInputAction: TextInputAction.search,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textAlignVertical: TextAlignVertical.center,
        style: const TextStyle(fontSize: 15.5),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: hintColor, fontWeight: FontWeight.w500),
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          suffixIcon: controller.text.isEmpty || !active
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Color? iconColor;
  const _SectionHeader(this.text, {this.icon, this.iconColor});

  @override
  Widget build(BuildContext context) {
    final label = Text(text.toUpperCase(),
        style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Colors.black45,
            letterSpacing: 0.5));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: icon == null
          ? label
          : Row(children: [
              Icon(icon, size: 14, color: iconColor ?? Colors.black45),
              const SizedBox(width: 6),
              label,
            ]),
    );
  }
}

class _EmojiCircle extends StatelessWidget {
  final String emoji;
  final Color color;
  const _EmojiCircle(this.emoji, this.color);

  @override
  Widget build(BuildContext context) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(emoji, style: const TextStyle(fontSize: 18)),
      );
}

// ---------------------------------------------------------------------------
// "Calculando rotas…" card
// ---------------------------------------------------------------------------

class RouteLoadingCard extends StatelessWidget {
  const RouteLoadingCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 12),
            Expanded(
              child: Text(L('Calculating routes…', 'Calculando rutas…'),
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Route panel (draggable bottom sheet over the map)
// ---------------------------------------------------------------------------

const _green = Color(0xFF16A34A);
const _red = Color(0xFFDC2626);
const _warnOrange = Color(0xFFEA580C);
const _infoBlue = Color(0xFF2563EB);

/// Titles only state facts computed from the options shown (the most bike
/// lanes and/or the quickest), never a "safest" rating: accidents can
/// happen anywhere.
String routeOptionTitle(RouteOption o, List<RouteOption> all) {
  if (all.length <= 1) return L('🚲 Suggested route', '🚲 Ruta sugerida');
  final maxLanes = all.map((e) => e.protectedPercent).reduce(math.max);
  final minTime = all.map((e) => e.durationSeconds).reduce(math.min);
  final lanes = maxLanes > 0 && o.protectedPercent == maxLanes;
  final fastest = o.durationSeconds == minTime;
  if (lanes && fastest) return L('🚲 More bike lanes and faster', '🚲 Más ciclovías y más rápida');
  if (lanes) return L('🚲 More bike lanes', '🚲 Más ciclovías');
  if (fastest) return L('⚡ Faster', '⚡ Más rápida');
  final others = all.where((e) => !identical(e, o)).map((e) => e.hotspots);
  if (others.isNotEmpty && o.hotspots < others.reduce(math.min)) {
    return L('⚠️ Fewer danger areas', '⚠️ Menos zonas peligrosas');
  }
  return L('Alternative', 'Alternativa');
}

/// Describes the bike infrastructure on the route (laneShare), not "safety".
(String, Color) _infraLabel(RouteOption o) {
  final share = o.protectedPercent;
  if (share >= 60) return (L('Lots of bike infrastructure', 'Mucha infraestructura ciclista'), _green);
  if (share >= 20) return (L('Some bike infrastructure', 'Algo de infraestructura ciclista'), _infoBlue);
  return (L('Little bike infrastructure', 'Poca infraestructura ciclista'), _warnOrange);
}

String _durationLabel(double seconds) {
  final mins = (seconds / 60).ceil();
  if (mins < 60) return '$mins min';
  final h = mins ~/ 60, m = mins % 60;
  return m == 0 ? '${h}h' : '${h}h ${m}min';
}

String _plural(int n, String singular, String plural) =>
    n == 1 ? singular : plural;

class RoutePlanPanel extends StatefulWidget {
  final RoutePlan plan;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onClose;
  final ValueChanged<LatLng> onFocus;
  /// "Ir para cá" on a bike rack near the destination.
  final ValueChanged<RouteParkingSpot> onParkingTap;
  /// "Ir ao destino" while heading to a bike rack.
  final VoidCallback onBackToDestination;
  /// "Iniciar pedalada nesta rota" (shown to logged-in users only).
  final VoidCallback? onStartRide;

  const RoutePlanPanel({
    super.key,
    required this.plan,
    required this.selectedIndex,
    required this.onSelect,
    required this.onClose,
    required this.onFocus,
    required this.onParkingTap,
    required this.onBackToDestination,
    this.onStartRide,
  });

  /// Tallest the panel gets (it scrolls beyond that).
  static const maxHeight = 460.0;

  @override
  State<RoutePlanPanel> createState() => _RoutePlanPanelState();
}

class _RoutePlanPanelState extends State<RoutePlanPanel> {
  bool _accidentsOpen = false;
  bool _collapsed = false;
  bool _saved = false;
  bool _saving = false;

  /// "☆ Salvar rota": asks for a name and stores origin + destination.
  Future<void> _saveRoute() async {
    final state = context.read<AppState>();
    if (!state.isLoggedIn) {
      state.showToast(L('Sign in to save routes.', 'Inicia sesión para guardar rutas.'));
      return;
    }
    final name = await askSavedRouteName(context);
    if (name == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await SavedRoutesApi.save(name, widget.plan);
      if (mounted) setState(() => _saved = true);
      state.showToast(L('Route saved!', '¡Ruta guardada!'));
    } catch (e) {
      debugPrint('save saved_route error: $e');
      state.showToast(e.toString().contains('saved_routes_limit')
          ? L('You already have 20 saved routes. Delete one to save another.', 'Ya tienes 20 rutas guardadas. Elimina una para guardar otra.')
          : L('Couldn\'t save the route.', 'No se pudo guardar la ruta.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final safety = plan.safetyAvailable;
    final selected =
        plan.options[widget.selectedIndex.clamp(0, plan.options.length - 1)];
    final recording =
        context.select<RideRecorder, bool>((r) => r.isRecording);
    final finalDest = plan.finalDestination;
    final media = MediaQuery.of(context);
    final maxH = (media.size.height * 0.6).clamp(220.0, RoutePlanPanel.maxHeight);

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH + media.padding.bottom),
        child: Material(
          color: Colors.white,
          elevation: 12,
          shadowColor: Colors.black38,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + media.padding.bottom),
            children: [
              // Grab handle: tap to collapse / expand.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _collapsed = !_collapsed),
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.black12,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
              // ── Header ──
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: Icon(Icons.flag_rounded, color: _blue),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L('From: ${plan.originName}', 'Desde: ${plan.originName}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: plan.originIsMyLocation
                                ? _blue
                                : Colors.black54,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          plan.destinationName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: L('End route', 'Terminar ruta'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF3F4F6),
                    ),
                  ),
                ],
              ),
              // ── ☆ Salvar rota ──
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _saved || _saving ? null : _saveRoute,
                  style: TextButton.styleFrom(
                    foregroundColor: _blue,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(_saved ? L('★ Route saved', '★ Ruta guardada') : L('☆ Save route', '☆ Guardar ruta'),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 4),

              // ── Heading to a bike rack near the real destination ──
              if (finalDest != null) ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _green.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Text('🚲', style: TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          L('Heading to the bike rack — near ${finalDest.name}', 'Yendo al biciestacionamiento — cerca de ${finalDest.name}'),
                          style: const TextStyle(
                              color: Color(0xFF166534),
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5),
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onBackToDestination,
                        style: TextButton.styleFrom(foregroundColor: _green),
                        child: Text(L('Go to destination', 'Ir al destino'),
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // ── Start a ride on this route ──
              if (widget.onStartRide != null) ...[
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: widget.onStartRide,
                    style: FilledButton.styleFrom(
                      backgroundColor: _green,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: Icon(recording
                        ? Icons.fiber_manual_record
                        : Icons.directions_bike),
                    label: Text(
                      recording
                          ? L('Back to ride', 'Volver al paseo')
                          : L('Start ride on this route', 'Iniciar paseo en esta ruta'),
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (_collapsed)
                _RouteOptionTile(
                  option: selected,
                  title: routeOptionTitle(selected, plan.options),
                  selected: true,
                  showSafety: safety,
                  onTap: () => setState(() => _collapsed = false),
                )
              else ...[
                // ── Options ──
                for (var i = 0; i < plan.options.length; i++)
                  _RouteOptionTile(
                    option: plan.options[i],
                    title: routeOptionTitle(plan.options[i], plan.options),
                    selected: i == widget.selectedIndex,
                    showSafety: safety,
                    onTap: () => widget.onSelect(i),
                  ),

                // ── Pontos críticos (warned, not avoided) ──
                if (selected.criticalPoints.isNotEmpty)
                  CriticalPointsRouteRow(
                    key: ValueKey(widget.selectedIndex),
                    points: selected.criticalPoints,
                    onFocus: widget.onFocus,
                  ),

                // ── Altimetria ──
                if (selected.elevationProfile.length >= 2) ...[
                  const SizedBox(height: 6),
                  _ElevationChart(profile: selected.elevationProfile),
                ],

                // ── Parking near the destination ──
                TheftRiskCard(latLng: plan.destination, style: RiskCardStyle.line),
                const SizedBox(height: 14),
                Text(
                  plan.parking.isEmpty
                      ? L('Where to park', 'Dónde estacionar')
                      : L('🚲 Bike racks near the destination', '🚲 Biciestacionamientos cerca del destino'),
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                if (plan.theftsNearDestination > 0)
                  _WarningRow(
                    text: L('🔒 ${plan.theftsNearDestination} bike ${_plural(plan.theftsNearDestination, 'theft', 'thefts')} ${_plural(plan.theftsNearDestination, 'was', 'were')} reported near the destination in the last 12 months', '🔒 ${plan.theftsNearDestination} ${_plural(plan.theftsNearDestination, 'robo', 'robos')} de bicicleta ${_plural(plan.theftsNearDestination, 'registrado', 'registrados')} cerca del destino en los últimos 12 meses'),
                    color: _red,
                  ),
                if (plan.parking.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                        L('No bike racks listed within a quarter mile of the destination.', 'No hay biciestacionamientos registrados a menos de un cuarto de milla del destino.'),
                        style: TextStyle(color: Colors.black54)),
                  )
                else
                  ...plan.parking.take(3).map((p) => _ParkingTile(
                        spot: p,
                        onTap: () => widget.onFocus(p.latLng),
                        onGo: () => widget.onParkingTap(p),
                      )),

                // ── Warnings ──
                if (safety) ...[
                  const SizedBox(height: 12),
                  ..._warnings(selected),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _warnings(RouteOption o) {
    final share = o.protectedPercent;
    final accidents =
        math.max(o.accidents.length, o.fatalCount + o.injuredCount);
    final out = <Widget>[
      Padding(
        padding: EdgeInsets.only(bottom: 4),
        child: Text(L('About the route', 'Sobre el recorrido'),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ),
    ];
    if (o.prohibitedMeters > 30) {
      out.add(_WarningRow(
          text: L('🚫 Section on a road closed to bikes', '🚫 Tramo en una vía prohibida para bicicletas'), color: _red));
    }
    if (share >= 60) {
      out.add(_WarningRow(
          text: L('🚲 Sections with plenty of bike infrastructure', '🚲 Tramos con mucha infraestructura ciclista'),
          color: _green));
    } else if (share < 20) {
      out.add(_WarningRow(
          text: L('🛣️ Sections without bike infrastructure on your route', '🛣️ Tramos sin infraestructura ciclista en tu recorrido'),
          color: _warnOrange));
    }
    if (accidents >= 3) {
      out.add(_WarningRow(
          text: L('⚠️ Sections with a high crash rate on your route', '⚠️ Tramos con alto índice de accidentes en tu recorrido'),
          color: _warnOrange));
    } else if (accidents > 0) {
      out.add(_WarningRow(
          text: L('⚠️ Sections with reported crashes on your route', '⚠️ Tramos con accidentes registrados en tu recorrido'),
          color: _warnOrange));
    } else {
      out.add(_WarningRow(
          text: L('📉 Sections with a low rate of reported crashes', '📉 Tramos con bajo índice de accidentes registrados'),
          color: _green));
    }
    if (o.accidents.isNotEmpty) {
      out.add(InkWell(
        onTap: () => setState(() => _accidentsOpen = !_accidentsOpen),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Text(
                _accidentsOpen ? L('Hide crashes', 'Ocultar accidentes') : L('See crashes along the way', 'Ver accidentes en el camino'),
                style: const TextStyle(
                    color: Color(0xFF1D4ED8), fontWeight: FontWeight.w600),
              ),
              Icon(_accidentsOpen ? Icons.expand_less : Icons.expand_more,
                  color: const Color(0xFF1D4ED8)),
            ],
          ),
        ),
      ));
      if (_accidentsOpen) {
        final fmt = DateFormat('MM/dd/yyyy');
        out.addAll(o.accidents.map((a) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Text(a.emoji, style: const TextStyle(fontSize: 20)),
              title: Text(a.title,
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                if (a.date != null) fmt.format(a.date!),
                L('${(a.alongMeters / 1000 * milesPerKm).toStringAsFixed(1)} mi from the start', 'a ${(a.alongMeters / 1000 * milesPerKm).toStringAsFixed(1)} mi del inicio'),
              ].join(' · ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onFocus(a.latLng),
            )));
      }
    }
    out.add(Padding(
      padding: EdgeInsets.only(top: 6),
      child: Text(
          L('Crashes can happen anywhere. Ride carefully.', 'Los accidentes pueden ocurrir en cualquier tramo. Pedalea con atención.'),
          style: TextStyle(color: Colors.black45, fontSize: 12)),
    ));
    return out;
  }
}

class _RouteOptionTile extends StatelessWidget {
  final RouteOption option;
  final String title;
  final bool selected;
  final bool showSafety;
  final VoidCallback onTap;

  const _RouteOptionTile({
    required this.option,
    required this.title,
    required this.selected,
    required this.showSafety,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (infraText, infraColor) = _infraLabel(option);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? const Color(0xFFEFF6FF) : const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? const Color(0xFF1D4ED8) : Colors.black12,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    formatRouteDistance(option.distanceMeters),
                    _durationLabel(option.durationSeconds),
                    if (showSafety)
                      L('${option.protectedPercent}% on bike lanes', '${option.protectedPercent}% en ciclovía'),
                  ].join(' · '),
                  style: const TextStyle(color: Colors.black87, fontSize: 13),
                ),
                if (showSafety) ...[
                  const SizedBox(height: 6),
                  _InfraBadge(infraText, infraColor),
                ],
                if (option.ascentMeters != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    L('↗ ${(option.ascentMeters! * feetPerMeter).round()} ft climb${option.descentMeters != null ? ' · ↘ ${(option.descentMeters! * feetPerMeter).round()} ft descent' : ''}', '↗ ${(option.ascentMeters! * feetPerMeter).round()} ft de subida${option.descentMeters != null ? ' · ↘ ${(option.descentMeters! * feetPerMeter).round()} ft de bajada' : ''}'),
                    style: const TextStyle(color: Colors.black54, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfraBadge extends StatelessWidget {
  final String label;
  final Color color;
  const _InfraBadge(this.label, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class _WarningRow extends StatelessWidget {
  final String text;
  final Color color;
  const _WarningRow({required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text(text,
            style: TextStyle(
                color: color, fontWeight: FontWeight.w600, fontSize: 13.5)),
      );
}

class _ParkingTile extends StatelessWidget {
  final RouteParkingSpot spot;
  final VoidCallback onTap;
  final VoidCallback onGo;
  const _ParkingTile(
      {required this.spot, required this.onTap, required this.onGo});

  @override
  Widget build(BuildContext context) {
    final n = spot.thefts12m;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const _EmojiCircle('🚲', _blue),
      title: Text(spot.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text.rich(
        TextSpan(children: [
          TextSpan(text: L('${(spot.distanceMeters * feetPerMeter).round()} ft from destination ', '${(spot.distanceMeters * feetPerMeter).round()} ft del destino')),
          TextSpan(
            text: n == 0
                ? L('· no thefts', '· sin robos')
                : L('· 🔒 $n ${_plural(n, 'theft', 'thefts')}', '· 🔒 $n ${_plural(n, 'robo', 'robos')}'),
            style: TextStyle(
                color: n == 0 ? _green : _red, fontWeight: FontWeight.w600),
          ),
        ]),
        maxLines: 2,
      ),
      trailing: FilledButton(
        onPressed: onGo,
        style: FilledButton.styleFrom(
          backgroundColor: _green,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: const Size(0, 34),
          visualDensity: VisualDensity.compact,
        ),
        child: Text(L('Go here', 'Ir aquí'),
            style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      onTap: onTap,
    );
  }
}

// ---------------------------------------------------------------------------
// Altimetria (elevation profile of the selected option)
// ---------------------------------------------------------------------------

const _orange = Color(0xFFFC5200);

class _ElevationChart extends StatelessWidget {
  final List<(double, double)> profile;
  const _ElevationChart({required this.profile});

  @override
  Widget build(BuildContext context) {
    var minE = profile.first.$2, maxE = profile.first.$2;
    for (final p in profile) {
      if (p.$2 < minE) minE = p.$2;
      if (p.$2 > maxE) maxE = p.$2;
    }
    final total = profile.last.$1;
    String km(double m) =>
        '${(m / 1000 * milesPerKm).toStringAsFixed(m < 16000 ? 1 : 0)} mi';
    const labelStyle = TextStyle(fontSize: 11, color: Colors.black45);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(L('Elevation', 'Altimetría'),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            Text('${(minE * feetPerMeter).round()}–${(maxE * feetPerMeter).round()} ft',
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 80,
          child: CustomPaint(
            painter: _ElevationPainter(profile, minE, maxE),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i <= 3; i++) Text(km(total * i / 3), style: labelStyle),
          ],
        ),
      ],
    );
  }
}

class _ElevationPainter extends CustomPainter {
  final List<(double, double)> profile;
  final double minE, maxE;
  _ElevationPainter(this.profile, this.minE, this.maxE);

  @override
  void paint(Canvas canvas, Size size) {
    final total = profile.last.$1 <= 0 ? 1.0 : profile.last.$1;
    // Pad the range so flat routes don't look like mountains.
    final range = (maxE - minE) < 20 ? 20.0 : (maxE - minE);
    final base = minE - range * 0.1;
    final span = range * 1.2;
    Offset pt((double, double) p) => Offset(
          p.$1 / total * size.width,
          size.height - (p.$2 - base) / span * size.height,
        );

    final line = Path()..moveTo(pt(profile.first).dx, pt(profile.first).dy);
    for (final p in profile.skip(1)) {
      final o = pt(p);
      line.lineTo(o.dx, o.dy);
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _orange.withValues(alpha: 0.35),
            _orange.withValues(alpha: 0.04),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = Colors.black12
        ..strokeWidth = 1,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = _orange
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ElevationPainter old) =>
      old.profile != profile || old.minE != minE || old.maxE != maxE;
}
