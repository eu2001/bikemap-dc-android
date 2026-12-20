import '../risk_maps.dart';
import 'dart:math' as math;
import '../dc_bounds.dart';
import '../theft_risk.dart';
import '../localization.dart';
import '../map_style.dart' show AppTileLayer;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../moderation.dart';
import '../ride_recorder.dart';
import '../rides_state.dart';
import '../road_issues.dart';
import '../services/app_state.dart';
import '../weather.dart';
import '../widgets/critical_points.dart';
import '../widgets/poi_check_section.dart';
import '../widgets/poi_detail_sheet.dart' show FavoriteButton;
import '../widgets/point_community.dart';
import '../widgets/route_planner.dart';
import 'ride_recording_screen.dart';
import 'add_point_screen.dart';
import 'add_point_type_sheet.dart';
import 'main_scaffold.dart';
import 'report_furto_screen.dart';
import 'welcome_screen.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, this.active = true});

  /// False while another tab is in front.
  final bool active;
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _mapController = MapController();
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // MASP (Av. Paulista, 1578) — fallback center matching iOS.
  static const _masp = dcCenter;

  /// Non-null when the user picked a POI type and is now expected to
  /// tap the map to drop the pin. Drives the blue "Toque no mapa…" banner.
  POIType? _pendingType;

  /// "Avisar problema na ciclovia": same pick-on-map flow as [_pendingType].
  bool _addingRoadIssue = false;
  bool get _picking => _pendingType != null || _addingRoadIssue;

  // Taps on the grey alternative-route polylines (hitValue = option index).
  final LayerHitNotifier<int> _altRouteHit = ValueNotifier(null);

  // ---- Points around the visible area (like SP iOS) ----
  // All point layers can be on, so only the points inside the visible area
  // plus half a screen on each side are drawn, at most [_maxMarkers] closest
  // to the centre. Re-filtered when the map stops moving.
  static const _maxMarkers = 400;
  LatLngBounds? _viewBounds;
  LatLng? _viewCenter;
  Timer? _viewDebounce;

  void _onMapMoved(MapCamera camera) {
    _viewDebounce?.cancel();
    _viewDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _viewBounds = camera.visibleBounds;
        _viewCenter = camera.center;
        _viewZoom = camera.zoom;
      });
    });
  }

  double _viewZoom = 15;

  List<POI> _visiblePOIs(AppState state) {
    final exp = (math.log(34 / (256 * math.pow(2, _viewZoom))) / math.ln2).ceil();
    final side = math.pow(2.0, exp).toDouble();
    final racks = <(int, int), POI>{};
    final b = _viewBounds;
    final c = _viewCenter;
    final candidates = <POI>[];
    double? minLat, maxLat, minLng, maxLng;
    if (b != null) {
      final dLat = (b.north - b.south) / 2;
      final dLng = (b.east - b.west) / 2;
      minLat = b.south - dLat;
      maxLat = b.north + dLat;
      minLng = b.west - dLng;
      maxLng = b.east + dLng;
    }
    for (final poi in state.pois) {
      if (poi.type == null) continue;
      // Bike Index thefts: one summary per ZIP code (theft_risk.dart).
      if (poi.id.startsWith('bikeindex:')) continue;
      if (!state.isLayerVisible(poi.typeRaw)) continue;
      // "Só favoritos" filter (layer on/off still applies).
      if (state.onlyFavorites && !state.favoriteIds.contains(poi.id)) continue;
      if (minLat != null &&
          (poi.lat < minLat || poi.lat > maxLat! ||
              poi.lng < minLng! || poi.lng > maxLng!)) {
        continue;
      }
      if (exp > -20 && poi.type == POIType.secure_parking) { // -20 = about 100 ft
        final s = math.sin(poi.lat * math.pi / 180);
        final key = (
          ((poi.lng + 180) / 360 / side).floor(),
          ((0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) / side).floor()
        );
        final k = racks[key];
        if (k == null || poi.id.compareTo(k.id) < 0) racks[key] = poi;
        continue;
      }
      candidates.add(poi);
    }
    candidates.addAll(racks.values);
    if (candidates.length > _maxMarkers && c != null) {
      double d2(POI p) {
        final dy = p.lat - c.latitude, dx = p.lng - c.longitude;
        return dx * dx + dy * dy;
      }
      candidates.sort((a, b) => d2(a).compareTo(d2(b)));
      // Keep the open card's point even when it is far away.
      final sel = state.selectedPOI;
      final kept = candidates.take(_maxMarkers).toList();
      if (sel != null && !kept.any((p) => p.id == sel.id)) {
        final match = candidates.where((p) => p.id == sel.id);
        if (match.isNotEmpty) kept.add(match.first);
      }
      return kept;
    }
    return candidates;
  }

  /// Last known device position (blue dot), set by [_goToUserLocation].
  LatLng? _userPos;

  @override
  void initState() {
    super.initState();
    TheftRiskStore.instance.loadIfNeeded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      // Guests start on the map with the sign-in sheet on top (SJC).
      if (!state.isAuthenticated) _showWelcomeSheet(dismissible: false);
      // Google/Apple accounts pick their username once.
      _appState = state..addListener(_onAppStateChange);
      _handledWelcomeRequest = state.welcomeRequestId;
      _maybeShowSetup();
      _goToUserLocation(quiet: true);
    });
  }

  @override
  void dispose() {
    _appState?.removeListener(_onAppStateChange);
    _viewDebounce?.cancel();
    _altRouteHit.dispose();
    super.dispose();
  }

  AppState? _appState;
  bool _setupOpen = false;
  bool _welcomeOpen = false;
  int _handledWelcomeRequest = 0;

  void _onAppStateChange() {
    final state = _appState;
    if (state == null || !mounted) return;
    // Another screen asked for the sign-in sheet (guest tapped "Entrar").
    if (state.welcomeRequestId != _handledWelcomeRequest) {
      _handledWelcomeRequest = state.welcomeRequestId;
      if (!state.isAuthenticated) _showWelcomeSheet(dismissible: true);
    }
    _maybeShowSetup();
  }

  /// Sign-in / sign-up sheet. At launch it can only be closed with
  /// "Continuar sem conta", like BikeMap SJC.
  void _showWelcomeSheet({required bool dismissible}) {
    if (_welcomeOpen) return;
    _welcomeOpen = true;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: dismissible,
      enableDrag: dismissible,
      backgroundColor: Colors.transparent,
      builder: (_) => const WelcomeSheet(),
    ).then((_) {
      _welcomeOpen = false;
      _maybeShowSetup();
    });
  }

  /// Opens the one-time username sheet for new Google/Apple accounts. Waits
  /// until nothing else (like the welcome sheet) is on top of the map.
  void _maybeShowSetup() {
    if (!mounted || _setupOpen) return;
    if (_appState?.currentProfile?.needsSetup != true) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _setupOpen = true;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => const ProfileSetupSheet(),
    ).then((_) => _setupOpen = false);
  }

  /// Blue "my location" button (top right): centers the map on the rider.
  Future<void> _goToUserLocation({bool quiet = false}) async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever ||
          !await Geolocator.isLocationServiceEnabled()) {
        if (!quiet) _showSnack(L('Turn on location to see where you are.', 'Activa la ubicación para ver dónde estás.'));
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final here = LatLng(pos.latitude, pos.longitude);
      setState(() => _userPos = here);
      // Rough area for friend suggestions (once per launch, when signed in).
      context.read<RidesState>().reportArea(here);
      _mapController.move(here, 16);
    } catch (_) {
      if (!quiet) _showSnack(L('Couldn\'t get your location.', 'No se pudo obtener tu ubicación.'));
    }
  }

  // ---- Route planner (ported from BikeMap SJC) ----

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Current device position, asking for permission if needed.
  Future<LatLng?> _deviceLocation() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever ||
          !await Geolocator.isLocationServiceEnabled()) {
        _showSnack(L('Turn on location to plan a route.', 'Activa la ubicación para planear una ruta.'));
        return null;
      }
      final pos = await Geolocator.getCurrentPosition();
      return LatLng(pos.latitude, pos.longitude);
    } catch (_) {
      _showSnack(L('Turn on location to plan a route.', 'Activa la ubicación para planear una ruta.'));
      return null;
    }
  }

  /// "Para onde?" — De onde / Para onde search, then plan the route.
  Future<void> _openRouteSearch(AppState state) async {
    final result = await showRouteSearch(context);
    if (result == null || !mounted) return;
    final dest = result.destination;
    LatLng destLatLng = dest.latLng;
    if (dest.isMyLocation) {
      final here = await _deviceLocation();
      if (here == null) return;
      destLatLng = here;
    }
    await _planRouteTo(state, destLatLng, dest.name, origin: result.origin);
  }

  /// "Como chegar" on a point card.
  Future<void> _routeToPoi(AppState state, POI poi) => _planRouteTo(
      state, poi.latLng, poi.title.isEmpty ? poi.poiType.label : poi.title);

  Future<void> _planRouteTo(AppState state, LatLng dest, String name,
      {RouteDestination? origin, RouteDestination? finalDestination}) async {
    state.setSelectedPOI(null);
    final place = origin == null || origin.isMyLocation ? null : origin;
    final LatLng from;
    if (place == null) {
      final here = await _deviceLocation();
      if (here == null) return;
      from = here;
    } else {
      from = place.latLng;
    }
    final plan = await state.planRoute(from, dest,
        destinationName: name,
        originName: place?.name ?? L('My location', 'Mi ubicación'),
        originIsMyLocation: place == null,
        finalDestination: finalDestination);
    if (!mounted) return;
    if (plan == null) {
      _showSnack(state.routeError ??
          L('Couldn\'t calculate the route. Try again.', 'No se pudo calcular la ruta. Inténtalo de nuevo.'));
      return;
    }
    _fitSelectedRoute(state);
  }

  /// "Ir para cá" on a bike rack near the destination.
  Future<void> _routeToParking(AppState state, RouteParkingSpot spot) {
    final plan = state.routePlan;
    if (plan == null) return _planRouteTo(state, spot.latLng, spot.title);
    return _planRouteTo(state, spot.latLng, spot.title,
        origin: plan.originPlace,
        finalDestination: plan.finalDestination ??
            RouteDestination(
                name: plan.destinationName, latLng: plan.destination));
  }

  /// "Ir ao destino": back from the bike rack to the original destination.
  Future<void> _routeBackToDestination(AppState state) async {
    final plan = state.routePlan;
    final dest = plan?.finalDestination;
    if (plan == null || dest == null) return;
    await _planRouteTo(state, dest.latLng, dest.name, origin: plan.originPlace);
  }

  /// "Iniciar pedalada nesta rota".
  Future<void> _startRideOnRoute(AppState state) async {
    final option = state.selectedRouteOption;
    final recorder = context.read<RideRecorder>();
    if (!recorder.isRecording) {
      final error = await recorder.start();
      if (error != null) {
        state.showToast(error);
        return;
      }
    }
    if (option != null) recorder.setGuideRoute(option.points);
    if (mounted) await openRideRecording(context);
  }

  void _fitSelectedRoute(AppState state) {
    final option = state.selectedRouteOption;
    if (option == null || option.points.length < 2) return;
    final h = MediaQuery.of(context).size.height;
    _mapController.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(option.points),
      padding: EdgeInsets.fromLTRB(
          40, 110, 40, (h * 0.6).clamp(220.0, RoutePlanPanel.maxHeight) + 30),
    ));
  }

  void _selectRouteOption(AppState state, int index) {
    if (index == state.selectedRouteIndex) return;
    state.selectRouteOption(index);
    _fitSelectedRoute(state);
  }

  Marker _routeMarker(LatLng point, String emoji, Color color,
          {VoidCallback? onTap}) =>
      Marker(
        point: point,
        width: 30,
        height: 30,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 2.5),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
            ),
            child: Center(
                child: Text(emoji, style: const TextStyle(fontSize: 13))),
          ),
        ),
      );

  Future<void> _startAddPointFlow() async {
    final state = context.read<AppState>();
    if (!state.isAuthenticated) {
      state.requestWelcome();
      return;
    }
    final picked = await showModalBottomSheet<POIType>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFEFEFF4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (_) => const AddPointTypeSheet(),
    );
    if (picked != null && mounted) {
      setState(() {
        _addingRoadIssue = false;
        _pendingType = picked;
      });
    }
  }

  /// "Avisar problema na ciclovia" — pick the spot on the map.
  void _startRoadIssueFlow() {
    final state = context.read<AppState>();
    if (!state.isAuthenticated) {
      state.requestWelcome();
      return;
    }
    setState(() {
      _pendingType = null;
      _addingRoadIssue = true;
    });
  }

  Future<void> _handleMapTapForAdd(LatLng coord) async {
    final type = _pendingType;
    if (type == null && !_addingRoadIssue) return;
    // Points and road issues only inside Greater São Paulo.
    if (!dcContains(coord)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(dcOutOfBoundsMsg),
          behavior: SnackBarBehavior.floating));
      return;
    }
    if (type == null) {
      final sent = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: RoadIssueFormSheet(location: coord),
        ),
      );
      if (sent == true && mounted) {
        setState(() => _addingRoadIssue = false);
      }
      return;
    }
    setState(() => _pendingType = null);
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFFEFEFF4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.92,
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: type == POIType.furto
              ? ReportFurtoScreen(initialCoord: coord)
              : AddPointScreen(initialCoord: coord, initialType: type),
        ),
      ),
    );
    // No snackbar here — AppState.showToast() already shows the
    // publish / review message at the bottom.
    // Touching `created` keeps the future return value used elsewhere.
    if (created == true) {/* handled by AppState toast */}
  }

  /// Admin: edit the point's title and description.
  Future<void> _showEditPoiDialog(AppState state, POI poi) async {
    final titleCtrl = TextEditingController(text: poi.title);
    final descCtrl = TextEditingController(text: poi.description);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L('Edit point', 'Editar punto')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: InputDecoration(
                  labelText: L('Title', 'Título'),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                minLines: 3,
                maxLines: 8,
                decoration: InputDecoration(
                  labelText: L('Description', 'Descripción'),
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L('Cancel', 'Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L('Save', 'Guardar')),
          ),
        ],
      ),
    );
    if (result == true) {
      final newTitle = titleCtrl.text.trim();
      if (newTitle.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(L('The title can\'t be empty.', 'El título no puede estar vacío.'))),
          );
        }
      } else {
        try {
          await state.updatePOIContent(poi,
              title: newTitle, description: descCtrl.text.trim());
        } catch (_) {/* toast already shown */}
      }
    }
    titleCtrl.dispose();
    descCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    // Drain any pending map-center request (e.g. tapping a notification or
    // an activity-feed row should pan/zoom to the incident location).
    final pending = state.pendingMapCenter;
    if (pending != null) {
      state.clearMapCenter();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.move(LatLng(pending[0], pending[1]), 17);
      });
    }

    // Focus request (admin panel, notifications): pan + open the card.
    final focus = state.pendingFocusPOI;
    if (focus != null) {
      state.clearPendingFocusPOI();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.move(focus.latLng, 18);
        state.setLayerVisible(focus.typeRaw, true);
        state.setSelectedPOI(focus);
      });
    }

    final plan = state.routePlan;
    final selectedOption = state.selectedRouteOption;
    final routeUiActive = plan != null || state.routeLoading;

    final markers = <Marker>[];
    for (final poi in _visiblePOIs(state)) {
      markers.add(Marker(
        point: LatLng(poi.lat, poi.lng),
        width: 30, height: 30,
        child: GestureDetector(
          onTap: () => state.setSelectedPOI(poi),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: poi.type!.color, width: 2),
            ),
            alignment: Alignment.center,
            child: Text(poi.type!.emoji, style: const TextStyle(fontSize: 15)),
          ),
        ),
      ));
    }

    final polylines = <Polyline>[];
    for (final infra in state.infraFeatures) {
      if (infra.type == null) continue;
      if (!state.isLayerVisible(infra.typeRaw)) continue;
      polylines.add(Polyline(
        points: infra.coordinates.map((c) => LatLng(c[1], c[0])).toList(),
        color: infra.type!.color,
        strokeWidth: 3,
        pattern: infra.type!.dashed
            ? StrokePattern.dashed(segments: const [10, 6])
            : const StrokePattern.solid(),
      ));
    }

    // Android back button: close what is open on the map before leaving.
    return PopScope(
      canPop: !widget.active ||
          (state.selectedPOI == null && !_picking && !routeUiActive),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !widget.active) return;
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState!.closeDrawer();
        } else if (state.selectedPOI != null) {
          state.setSelectedPOI(null);
        } else if (_picking) {
          setState(() {
            _pendingType = null;
            _addingRoadIssue = false;
          });
        } else if (routeUiActive) {
          state.clearBikeRoute();
        }
      },
      child: Scaffold(
      key: _scaffoldKey,
      drawerEdgeDragWidth: 24,
      drawer: Drawer(
        backgroundColor: const Color(0xFFEFEFF4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
        ),
        child: _layersPanel(state),
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              onMapReady: () => _onMapMoved(_mapController.camera),
              onPositionChanged: (camera, _) => _onMapMoved(camera),
              initialCenter: _masp,
              initialZoom: 15,
              minZoom: 3, maxZoom: 19,
              onTap: (_, coord) {
                if (_picking) {
                  _handleMapTapForAdd(coord);
                } else {
                  state.setSelectedPOI(null);
                  final kind = state.riskOnMap;
                  if (kind != null && RiskStore.of(kind).doc?.at(coord) != null) {
                    showRiskSpot(context, kind, coord);
                  } else if (state.isLayerVisible(theftRiskLayerKey) &&
                      TheftRiskStore.instance.map?.at(coord) != null) {
                    showTheftArea(context, state, coord);
                  }
                }
              },
            ),
            children: [
              const AppTileLayer(),
              if (state.isLayerVisible(theftRiskLayerKey))
                const TheftRiskLayer(),
              if (state.riskOnMap case final kind?)
                AreaRiskLayer(key: ValueKey(kind), kind: kind),
              PolylineLayer(polylines: polylines),
              // Not with the risk map: the warnings would cover it.
              if (state.isLayerVisible(criticalAreasLayerKey) &&
                  state.riskOnMap == null &&
                  !state.isLayerVisible(theftRiskLayerKey))
                CriticalAreasLayer(
                  onTap: (p) => state.showToast(
                      L('⚠️ Danger area: ${p.name}\n${criticalPointStats(p)}. Stay alert.', '⚠️ Zona peligrosa: ${p.name}\n${criticalPointStats(p)}. Redobla la atención.')),
                ),
              // Alternative route options — thin grey, tap to select.
              if (plan != null && plan.options.length > 1)
                GestureDetector(
                  onTap: () {
                    final hit = _altRouteHit.value?.hitValues;
                    if (hit != null && hit.isNotEmpty) {
                      _selectRouteOption(state, hit.first);
                    }
                  },
                  child: PolylineLayer<int>(
                    hitNotifier: _altRouteHit,
                    polylines: [
                      for (var i = 0; i < plan.options.length; i++)
                        if (i != state.selectedRouteIndex &&
                            plan.options[i].points.length >= 2)
                          Polyline<int>(
                            points: plan.options[i].points,
                            color: const Color(0xFF9CA3AF),
                            strokeWidth: 4,
                            borderColor: Colors.white,
                            borderStrokeWidth: 1.5,
                            hitValue: i,
                          ),
                    ],
                  ),
                ),
              // Selected route (above the infra so it stays visible).
              if (state.currentRoute != null &&
                  state.currentRoute!.points.length >= 2)
                PolylineLayer(polylines: [
                  Polyline(
                    points: state.currentRoute!.points,
                    color: const Color(0xFF1D4ED8),
                    strokeWidth: 6,
                    borderColor: Colors.white,
                    borderStrokeWidth: 2,
                  ),
                ]),
              // Pontos críticos of the selected route (warned, not avoided).
              if (plan != null && selectedOption != null)
                ...criticalPointsMapLayers(selectedOption.criticalPoints,
                    onTap: (pt) => _mapController.move(pt, 17)),
              MarkerLayer(markers: markers),
              if (state.isLayerVisible(POIType.furto.raw))
                TheftAreasLayer(
                    onTap: (z) => showTheftArea(context, state, z.latLng, zip: z)),
              if (_userPos != null)
                MarkerLayer(markers: [
                  Marker(
                    point: _userPos!,
                    width: 22,
                    height: 22,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A73E8),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 4)
                        ],
                      ),
                    ),
                  ),
                ]),
              // Problemas na ciclovia (small markers, orange ring).
              if (state.isLayerVisible(roadIssueLayerKey) &&
                  state.roadIssues.isNotEmpty)
                MarkerLayer(markers: [
                  for (final issue in state.roadIssues)
                    Marker(
                      point: issue.latLng,
                      width: 28,
                      height: 28,
                      child: RoadIssueMarkerIcon(
                        issue: issue,
                        onTap: () => showRoadIssueSheet(context, issue),
                      ),
                    ),
                ]),
              // Accidents on the selected route + parking near destination.
              if (plan != null)
                MarkerLayer(markers: [
                  ...plan.parking.take(3).map((p) => _routeMarker(
                        p.latLng, '🚲', Colors.blue,
                        onTap: () => _routeToParking(state, p),
                      )),
                  if (plan.safetyAvailable && selectedOption != null)
                    ...selectedOption.accidents.map((a) => _routeMarker(
                          a.latLng, a.emoji,
                          a.isFatal
                              ? POIType.acidente_morte.color
                              : POIType.acidente_ferido.color,
                          onTap: () => _mapController.move(a.latLng, 17),
                        )),
                ]),
            ],
          ),

          // Top bar
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 12, right: 12,
            child: _topBar(state, routeUiActive: routeUiActive),
          ),

          // Clima (under the menu button)
          if (!_picking && !routeUiActive)
            Positioned(
              left: 12,
              top: MediaQuery.of(context).padding.top + 8 + 42 + 8,
              child: const WeatherChip(),
            ),

          // Pick-mode banner ("Toque no mapa para adicionar um ponto")
          if (_picking)
            Positioned(
              top: MediaQuery.of(context).padding.top + 72,
              left: 12, right: 12,
              child: _pickBanner(),
            ),

          // "Para onde?" — safe route planner.
          if (state.selectedPOI == null && !routeUiActive && !_picking)
            Positioned(
              left: 12,
              right: 12,
              bottom: 16 + MediaQuery.of(context).padding.bottom,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (state.riskOnMap case final kind?) ...[
                  RiskLegend(
                      kind: kind,
                      onClose: () => state.setLayerVisible(kind.layerKey, false)),
                  const SizedBox(height: 8),
                ],
                if (state.isLayerVisible(theftRiskLayerKey)) ...[
                  TheftRiskLegend(
                      onClose: () => state.setLayerVisible(theftRiskLayerKey, false)),
                  const SizedBox(height: 8),
                ],
                RouteSearchPill(onTap: () => _openRouteSearch(state)),
              ]),
            ),

          // Route panel
          if (state.routeLoading && plan == null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24 + MediaQuery.of(context).padding.bottom,
              child: const RouteLoadingCard(),
            ),
          if (plan != null && plan.options.isNotEmpty)
            Positioned.fill(
              child: RoutePlanPanel(
                key: ValueKey(plan),
                plan: plan,
                selectedIndex: state.selectedRouteIndex,
                onSelect: (i) => _selectRouteOption(state, i),
                onClose: state.clearBikeRoute,
                onFocus: (pt) => _mapController.move(pt, 17),
                onParkingTap: (p) => _routeToParking(state, p),
                onBackToDestination: () => _routeBackToDestination(state),
                onStartRide: state.isAuthenticated
                    ? () => _startRideOnRoute(state)
                    : null,
              ),
            ),
          if (plan != null && state.routeLoading)
            Positioned(
              top: MediaQuery.of(context).padding.top + 66,
              left: 16,
              right: 16,
              child: const RouteLoadingCard(),
            ),

          // Ponto crítico à frente (planned route / recording)
          const CriticalPointsBanner(),

          // Toast
          if (state.toastMessage != null)
            Positioned(
              bottom: 100, left: 16, right: 16,
              child: _toast(state.toastMessage!),
            ),

          // POI detail sheet
          if (state.selectedPOI != null)
            Positioned.fill(child: _poiSheet(state, state.selectedPOI!)),

],
      ),
      ),
    );
  }

  Widget _topBar(AppState state, {required bool routeUiActive}) {
    // Quick-add bicicletário (logged in only): skips the type picker and
    // goes straight to "pick a spot on the map" with paraciclo selected.
    final showAdd = state.isAuthenticated &&
        !_picking &&
        state.selectedPOI == null &&
        !routeUiActive;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          children: [
            // Hamburger menu — opens the layers drawer from the left
            _circleButton(
              child: const Icon(Icons.menu, size: 22, color: Colors.black87),
              shape: BoxShape.rectangle,
              onTap: () => _scaffoldKey.currentState?.openDrawer(),
            ),
            // "Sobre" lives in the Perfil tab and the ranking in Amigos.
            const Spacer(),
            // My location — blue, next to the profile picture.
            _locationButton(),
            const SizedBox(width: 10),
            // Avatar (current user) — opens Profile / Welcome
            _avatarButton(state),
          ],
        ),
        if (showAdd) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 42,
            child: FloatingActionButton.extended(
              heroTag: 'add-bicicletario-fab',
              backgroundColor: Colors.green.shade600,
              foregroundColor: Colors.white,
              onPressed: () => setState(() {
                _addingRoadIssue = false;
                _pendingType = POIType.secure_parking;
              }),
              label: Text(L('Add bike rack', 'Agregar biciestacionamiento'),
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ],
    );
  }

  /// Blue round "my location" button (top right, next to the avatar).
  Widget _locationButton() {
    return Material(
      color: const Color(0xFF1A56DB),
      shape: const CircleBorder(),
      elevation: 4,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _goToUserLocation,
        child: const SizedBox(
          width: 42,
          height: 42,
          child: Icon(Icons.my_location, color: Colors.white, size: 22),
        ),
      ),
    );
  }

  Widget _circleButton({
    required Widget child,
    required VoidCallback onTap,
    Color? borderColor,
    BoxShape shape = BoxShape.circle,
  }) {
    final radius = shape == BoxShape.circle ? null : BorderRadius.circular(12);
    return Material(
      color: Colors.white,
      shape: shape == BoxShape.circle
          ? CircleBorder(
              side: borderColor != null
                  ? BorderSide(color: borderColor, width: 2)
                  : BorderSide.none)
          : RoundedRectangleBorder(
              borderRadius: radius!,
              side: borderColor != null
                  ? BorderSide(color: borderColor, width: 2)
                  : BorderSide.none),
      elevation: 2,
      shadowColor: Colors.black26,
      child: InkWell(
        customBorder: shape == BoxShape.circle ? const CircleBorder() : null,
        borderRadius: radius,
        onTap: onTap,
        child: SizedBox(
          width: 42, height: 42,
          child: Center(child: child),
        ),
      ),
    );
  }

  Widget _avatarButton(AppState state) {
    final profile = state.currentProfile;
    final button = Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      shadowColor: Colors.black26,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          if (!state.isAuthenticated) {
            state.requestWelcome();
            return;
          }
          // Profile lives in the "Perfil" tab now (MainScaffold).
          // With something new it opens on the notifications.
          if (state.unreadNotifications > 0) {
            state.openNotifications();
          } else {
            state.requestTab(MainScaffold.profileTab);
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(2),
          // The user's own photo, or the chosen avatar without one.
          child: profile != null
              ? ProfileAvatar(
                  avatarUrl: profile.avatarUrl,
                  assetAvatar: profile.avatar,
                  size: 38)
              : const Icon(Icons.account_circle,
                  size: 38, color: Colors.black54),
        ),
      ),
    );
    final unread = state.unreadNotifications;
    return Badge(
      isLabelVisible: unread > 0,
      label: Text(unread > 9 ? '9+' : '$unread'),
      largeSize: 18,
      offset: const Offset(2, -2),
      child: button,
    );
  }

  Widget _pickBanner() {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF3B82F6),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 6, offset: const Offset(0, 2)),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            const Icon(Icons.touch_app, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _addingRoadIssue
                    ? L('Tap the map where the problem is', 'Toca el mapa donde está el problema')
                    : L('Tap the map to add a place', 'Toca el mapa para agregar un lugar'),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w500),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => setState(() {
                _pendingType = null;
                _addingRoadIssue = false;
              }),
              child: Text(L('Cancel', 'Cancelar'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toast(String msg) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.85),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(msg, style: const TextStyle(color: Colors.white)),
      ),
    );
  }

  Widget _layersPanel(AppState state) {
    return SafeArea(
      child: StatefulBuilder(
        builder: (sheetContext, setLocalState) {
          void toggle(String raw) {
            state.setLayerVisible(raw, !state.isLayerVisible(raw));
            setLocalState(() {});
          }

          void setAll(bool on) {
            for (final t in InfraType.values) {
              state.setLayerVisible(t.raw, on);
            }
            for (final t in POIType.values) {
              state.setLayerVisible(t.raw, on);
            }
            // The risk map covers everything: "Show all" leaves it as it is.
            if (!on) {
              state.setLayerVisible(theftRiskLayerKey, false);
              for (final k in RiskKind.shown) {
                state.setLayerVisible(k.layerKey, false);
              }
            }
            state.setLayerVisible(roadIssueLayerKey, on);
            state.setLayerVisible(criticalAreasLayerKey, on);
            setLocalState(() {});
          }

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    const Text('🚲', style: TextStyle(fontSize: 22)),
                    const SizedBox(width: 8),
                    Text(L('Bike map', 'Mapa ciclista'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              _sectionHeader(L('Safety', 'Seguridad'), '🛡️'),
              for (final k in RiskKind.shown)
                _emojiRow(k.icon, k.layerTitle, Colors.green,
                    state.isLayerVisible(k.layerKey), () => toggle(k.layerKey)),
              _emojiRow('🔐', L('Theft risk map (0 to 10)', 'Mapa de riesgo de robo (0 a 10)'),
                  Colors.green, state.isLayerVisible(theftRiskLayerKey),
                  () => toggle(theftRiskLayerKey)),
              const Divider(height: 24, indent: 16, endIndent: 16),

              // Section: Infraestrutura Ciclável
              _sectionHeader(L('Bike infrastructure', 'Infraestructura ciclista'), '🛣️'),
              for (final t in InfraType.values)
                _infraRow(t, state.isLayerVisible(t.raw), () => toggle(t.raw)),

              const Divider(height: 24, indent: 16, endIndent: 16),

              // Section: Pontos de Interesse
              _sectionHeader(L('Points of interest', 'Puntos de interés'), '📍'),
              for (final t in POIType.values)
                _poiRow(t, state.isLayerVisible(t.raw), () => toggle(t.raw)),
              _emojiRow('🚧', L('Bike lane problems${state.roadIssues.isEmpty ? '' : ' (${state.roadIssues.length})'}', 'Problemas en la ciclovía${state.roadIssues.isEmpty ? '' : ' (${state.roadIssues.length})'}'),
                  roadIssueOrange, state.isLayerVisible(roadIssueLayerKey),
                  () => toggle(roadIssueLayerKey)),
              _emojiRow('⚠️', L('Danger areas (most crashes)', 'Zonas peligrosas (más accidentes)'), Colors.red,
                  state.isLayerVisible(criticalAreasLayerKey),
                  () => toggle(criticalAreasLayerKey)),
              if (state.isAuthenticated)
                _emojiRow('❤️', L('My favorites only${state.favoriteIds.isEmpty ? '' : ' (${state.favoriteIds.length})'}', 'Solo mis favoritos${state.favoriteIds.isEmpty ? '' : ' (${state.favoriteIds.length})'}'),
                    Colors.pink, state.onlyFavorites, () {
                  state.onlyFavorites = !state.onlyFavorites;
                  setLocalState(() {});
                }),

              const Divider(height: 24, indent: 16, endIndent: 16),

              // Action rows
              Row(children: [
                Expanded(
                  child: _actionRow(L('Show all', 'Mostrar todo'), Icons.visibility,
                      Colors.black87, () => setAll(true)),
                ),
                Expanded(
                  child: _actionRow(L('Clear map', 'Limpiar mapa'), Icons.cancel_outlined,
                      Colors.red, () => setAll(false)),
                ),
              ]),

              const SizedBox(height: 16),

              // Bottom CTAs
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    _ctaButton(
                      bg: const Color(0xFF60A5FA),
                      iconCircleBg: Colors.white24,
                      iconChild: const Icon(Icons.add,
                          size: 20, color: Colors.white),
                      label: L('Add place', 'Agregar lugar'),
                      onTap: () {
                        Navigator.pop(context);
                        _startAddPointFlow();
                      },
                    ),
                    const SizedBox(height: 10),
                    _ctaButton(
                      bg: roadIssueOrange,
                      iconCircleBg: Colors.white24,
                      iconChild: const Text('🚧',
                          style: TextStyle(fontSize: 18)),
                      label: L('Report a bike lane problem', 'Avisar de un problema en la ciclovía'),
                      onTap: () {
                        Navigator.pop(context);
                        _startRoadIssueFlow();
                      },
                    ),
                  ],
                ),
              ),

              SizedBox(height: 32 + MediaQuery.of(context).padding.bottom),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionHeader(String label, String emoji) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 18)),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _checkCircle(bool on, Color color) {
    return Container(
      width: 28, height: 28,
      decoration: BoxDecoration(
        color: on ? color : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
      alignment: Alignment.center,
      child: on
          ? const Icon(Icons.check, size: 18, color: Colors.white)
          : null,
    );
  }

  Widget _infraRow(InfraType t, bool on, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            _checkCircle(on, t.color),
            const SizedBox(width: 14),
            // Mini line preview matching style + color
            SizedBox(
              width: 36, height: 14,
              child: CustomPaint(painter: _LinePreviewPainter(t.color, t.dashed)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(t.label,
                  style: const TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ctaButton({
    required Color bg,
    required Color iconCircleBg,
    required Widget iconChild,
    required String label,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 30, height: 30,
                  decoration: BoxDecoration(
                    color: iconCircleBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: iconChild,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionRow(String label, IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: color, fontWeight: FontWeight.w500)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emojiRow(String emoji, String label, Color color, bool on,
      VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            _checkCircle(on, color),
            const SizedBox(width: 14),
            SizedBox(
              width: 36,
              child: Center(
                child: Text(emoji, style: const TextStyle(fontSize: 22)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _poiRow(POIType t, bool on, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            _checkCircle(on, t.color),
            const SizedBox(width: 14),
            SizedBox(
              width: 36,
              child: Center(
                child: Text(t.emoji, style: const TextStyle(fontSize: 22)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(t.label, style: const TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinePreviewPainter extends CustomPainter {
  final Color color;
  final bool dashed;
  _LinePreviewPainter(this.color, this.dashed);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    const dash = 6.0, gap = 4.0;
    double x = 0;
    while (x < size.width) {
      final end = (x + dash).clamp(0, size.width).toDouble();
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x = end + gap;
    }
  }

  @override
  bool shouldRepaint(_LinePreviewPainter old) =>
      old.color != color || old.dashed != dashed;
}

extension on _MapScreenState {
  /// Round blue "Como chegar" button (safe route planner).
  Widget _routeButton(AppState state, POI poi) {
    return Tooltip(
      message: L('Directions', 'Cómo llegar'),
      child: Material(
        color: const Color(0xFF1D4ED8),
        shape: const CircleBorder(),
        elevation: 3,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: state.routeLoading ? null : () => _routeToPoi(state, poi),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: state.routeLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white))
                  : const Icon(Icons.directions,
                      color: Colors.white, size: 24),
            ),
          ),
        ),
      ),
    );
  }

  Widget _poiSheet(AppState state, POI poi) {
    // For stolen-bike (and any) POIs the user may have attached a photo
    // when submitting — we appended its URL as "🖼️ <url>" to the
    // description. Pull it out so we can render an inline thumbnail and
    // hide that line from the body text.
    final imgMatch =
        RegExp(r'🖼️\s*(https?:\S+)').firstMatch(poi.cardDescription);
    final photoUrl = imgMatch?.group(1);
    // Source and author are behind the ⓘ button.
    final descNoUrl = imgMatch == null
        ? poi.cardDescription
        : poi.cardDescription.replaceAll(imgMatch.group(0)!, '').trim();
    return GestureDetector(
      onTap: () => state.setSelectedPOI(null),
      child: Container(
        color: Colors.black.withOpacity(0.35),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            onTap: () {},
            child: Container(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.75),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                24 + MediaQuery.of(context).padding.bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Text(poi.type?.emoji ?? '📍',
                          style: const TextStyle(fontSize: 32)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(poi.type?.label ?? '',
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.grey)),
                            Text(poi.title,
                                style: const TextStyle(
                                    fontSize: 18, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                      if (poi.canBeFavorite && state.isAuthenticated) ...[
                        FavoriteButton(poi: poi),
                        const SizedBox(width: 8),
                      ],
                      _routeButton(state, poi),
                      IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => state.setSelectedPOI(null)),
                    ]),
                    // Community photos (or "Adicionar uma foto").
                    const SizedBox(height: 12),
                    POIPhotosSection(
                        key: ValueKey(poi.id),
                        poi: poi,
                        legacyPhotoUrl: photoUrl),
                    if (descNoUrl.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(descNoUrl),
                    ],
                    // Bicicletários: "Como está este bicicletário?"
                    if (poi.type == POIType.secure_parking)
                      TheftRiskCard(latLng: poi.latLng, style: RiskCardStyle.line),
                    if (poiSupportsCheck(poi))
                      PoiCheckSection(
                          key: ValueKey('check-${poi.id}'), poi: poi),
                    // Share / report / info.
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        POICardActions(poi: poi),
                        const SizedBox(width: 8),
                        // Report / block the author (App Store 1.2).
                        if (state.isAuthenticated &&
                            poi.authorId != null &&
                            poi.authorId != state.currentUserId)
                          UserActionsMenu(
                            userId: poi.authorId!,
                            username: poi.authorUsername,
                            onBlocked: () => state.setSelectedPOI(null),
                          ),
                      ],
                    ),
                    if (state.isAdmin) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(L('Edit title and description', 'Editar título y descripción'),
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w600)),
                          onPressed: () => _showEditPoiDialog(state, poi),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.delete_outline),
                          label: Text(L('Delete place from map', 'Eliminar lugar del mapa'),
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w600)),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (_) => AlertDialog(
                                title: Text(L('Delete this point?', '¿Eliminar este punto?')),
                                content: Text(
                                    L('"${poi.title}" will be permanently removed from the map.', '"${poi.title}" se eliminará del mapa de forma permanente.')),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: Text(L('Cancel', 'Cancelar')),
                                  ),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                        backgroundColor: Colors.red),
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: Text(L('Delete', 'Eliminar')),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await state.adminDeletePOI(poi);
                              if (mounted) state.setSelectedPOI(null);
                            }
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
