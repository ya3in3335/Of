import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n_ext.dart';
import '../../core/providers.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/customer.dart';
import '../../data/services/geo_services.dart';
import '../../data/services/routing_service.dart';
import '../../domain/customer_search.dart';
import '../../domain/directory_controller.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/feedback.dart';
import '../auth/auth_controller.dart';
import '../customers/customer_actions.dart';
import '../settings/app_settings_controller.dart';
import 'customer_location_screen.dart';
import 'map_widgets.dart';

/// All customers with a GPS point, clustered, with search on the map itself:
/// the employee types the name from the invoice, the matching customers are
/// listed under the field and only those stay pinned on the map. Tapping a
/// result flies to its pin. Customers without coordinates are listed too,
/// marked as such, and never placed at a guessed position.
class MapOverviewScreen extends ConsumerStatefulWidget {
  const MapOverviewScreen({super.key});

  @override
  ConsumerState<MapOverviewScreen> createState() => _MapOverviewScreenState();
}

class _MapOverviewScreenState extends ConsumerState<MapOverviewScreen> {
  final _map = MapController();
  final _search = TextEditingController();
  final _focus = FocusNode();
  Customer? _selected;
  LatLng? _me;
  bool _locating = false;
  bool _fitted = false;
  String _query = '';
  bool _showResults = false;
  bool _nearestFirst = false;
  DrivingRoute? _route;
  bool _routing = false;

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _fitAll(List<Customer> located) {
    if (located.isEmpty) return;
    if (located.length == 1) {
      _map.move(located.first.point!, 15);
      return;
    }
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: located.map((c) => c.point!).toList(),
        padding: const EdgeInsets.all(56),
        maxZoom: 15,
      ),
    );
  }

  Future<void> _locateMe() async {
    setState(() => _locating = true);
    final result = await ref.read(locationServiceProvider).currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (result.point == null) {
      showLocationFailure(context, ref, result.failure!);
      return;
    }
    setState(() => _me = result.point);
    _map.move(result.point!, 14);
  }

  /// Draws the road to this customer on the map instead of handing the task
  /// to another app. Needs the phone's position, so it asks for it first.
  Future<void> _routeTo(Customer customer) async {
    final point = customer.point;
    if (point == null) return;
    setState(() => _routing = true);
    try {
      var me = _me;
      if (me == null) {
        final result = await ref.read(locationServiceProvider).currentPosition();
        if (!mounted) return;
        if (result.point == null) {
          showLocationFailure(context, ref, result.failure!);
          return;
        }
        me = result.point;
        setState(() => _me = me);
      }
      final route = await ref.read(routingServiceProvider).drive(from: me!, to: point);
      if (!mounted) return;
      setState(() => _route = route);
      _fitPoints(route.points);
    } catch (e) {
      if (mounted) showErrorToast(context, e);
    } finally {
      if (mounted) setState(() => _routing = false);
    }
  }

  void _clearRoute() => setState(() => _route = null);

  void _fitPoints(List<LatLng> points) {
    if (points.length < 2) return;
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(48, 110, 48, 230),
        maxZoom: 16,
      ),
    );
  }

  void _clearSearch() {
    _search.clear();
    _focus.unfocus();
    setState(() {
      _query = '';
      _showResults = false;
      _nearestFirst = false;
    });
  }

  /// Focus a result: fly to its pin and open its card. A customer with no
  /// coordinates cannot be shown on the map, so the profile is offered instead.
  void _openHit(Customer customer) {
    _focus.unfocus();
    if (!customer.hasLocation) {
      setState(() => _showResults = false);
      _noLocationSheet(customer);
      return;
    }
    setState(() {
      _selected = customer;
      _showResults = false;
      _route = null;
    });
    _map.move(customer.point!, 16);
  }

  void _noLocationSheet(Customer customer) {
    final l10n = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  InitialsAvatar(initials: customer.initials, seed: customer.id, size: 40),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(customer.fullName, style: Theme.of(sheetContext).textTheme.titleSmall),
                        Text(
                          '${customer.address}, ${customer.commune}',
                          style: Theme.of(sheetContext).textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Container(
                padding: const EdgeInsets.all(Space.sm),
                decoration: BoxDecoration(color: AppColors.warningSoft, borderRadius: Radii.field),
                child: Row(
                  children: [
                    const Icon(Icons.location_off_rounded, size: 18, color: AppColors.warning),
                    const SizedBox(width: Space.xs),
                    Expanded(
                      child: Text(l10n.mapNoLocationHint, style: Theme.of(sheetContext).textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    ref.read(recentCustomersProvider.notifier).touch(customer.id);
                    context.push(Routes.customer(customer.id));
                  },
                  child: Text(l10n.actionViewProfile),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Search hits for the current query, nearest first when asked and the
  /// user's own position is known. Customers without a point stay at the end.
  List<SearchHit> _rank(List<SearchHit> hits) {
    if (!_nearestFirst || _me == null) return hits;
    final ranked = [...hits];
    ranked.sort((a, b) {
      final pa = a.customer.point;
      final pb = b.customer.point;
      if (pa == null && pb == null) return 0;
      if (pa == null) return 1;
      if (pb == null) return -1;
      return LocationService.distanceMeters(_me!, pa).compareTo(LocationService.distanceMeters(_me!, pb));
    });
    return ranked;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isAdmin = ref.watch(authControllerProvider.select((s) => s.isAdmin));
    final directory = ref.watch(directoryProvider);
    final customers = directory.customers;
    final settings = ref.watch(appSettingsProvider).value;
    final active = customers.where((c) => !c.isArchived).toList();
    final located = active.where((c) => c.hasLocation).toList();
    final missing = active.length - located.length;
    final selected = _selected == null ? null : ref.watch(customerByIdProvider(_selected!.id));

    final query = _query.trim();
    final searching = query.isNotEmpty;
    final hits = searching ? _rank(directory.engine.search(query)) : const <SearchHit>[];
    // While searching, only the matching customers stay pinned.
    final pinned = searching ? [for (final h in hits) if (h.customer.hasLocation) h.customer] : located;

    final center = settings == null
        ? const LatLng(36.7538, 3.0588)
        : LatLng(settings.defaultLatitude, settings.defaultLongitude);

    // Height of the floating navigation bar (extendBody shell).
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final resultsMaxHeight = MediaQuery.sizeOf(context).height * 0.42;
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: center,
              initialZoom: settings?.defaultZoom ?? 11,
              minZoom: 4,
              maxZoom: 19,
              onTap: (_, _) {
                _focus.unfocus();
                setState(() {
                  _selected = null;
                  _showResults = false;
                  _route = null;
                });
              },
              onMapReady: () {
                if (!_fitted && located.isNotEmpty) {
                  _fitted = true;
                  _fitAll(located);
                }
              },
            ),
            children: [
              const BaseTiles(),
              if (_route != null)
                PolylineLayer(
                  polylines: [
                    // A casing under the line keeps it readable over any tile.
                    Polyline(points: _route!.points, strokeWidth: 9, color: Colors.white),
                    Polyline(points: _route!.points, strokeWidth: 5, color: AppColors.blue),
                  ],
                ),
              MarkerClusterLayerWidget(
                // Rebuild the cluster layer when the pinned set changes.
                key: ValueKey('pins-${pinned.length}-$query'),
                options: MarkerClusterLayerOptions(
                  maxClusterRadius: 60,
                  size: const Size(46, 46),
                  padding: const EdgeInsets.all(60),
                  markers: [
                    for (final c in pinned)
                      customerMarker(
                        c.point!,
                        key: ValueKey(c.id),
                        selected: c.id == selected?.id,
                        color: searching ? AppColors.blue : AppColors.navy,
                      ),
                  ],
                  onMarkerTap: (marker) {
                    final id = (marker.key as ValueKey<String>?)?.value;
                    final c = id == null ? null : ref.read(customerByIdProvider(id));
                    if (c != null) {
                      _focus.unfocus();
                      setState(() {
                        _selected = c;
                        _showResults = false;
                        _route = null;
                      });
                    }
                  },
                  builder: (context, markers) => Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: searching ? AppColors.blue : AppColors.navy,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: Shadows.card,
                    ),
                    child: Text(
                      '${markers.length}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
              if (_me != null)
                MarkerLayer(
                  markers: [Marker(point: _me!, width: 26, height: 26, child: const MyLocationDot())],
                ),
            ],
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SearchField(
                    controller: _search,
                    focusNode: _focus,
                    hint: l10n.mapSearchHint,
                    // Tapping the field again brings the list back without retyping.
                    onTap: () {
                      if (_query.trim().isNotEmpty && !_showResults) setState(() => _showResults = true);
                    },
                    onChanged: (v) => setState(() {
                      _query = v;
                      _showResults = v.trim().isNotEmpty;
                      if (v.trim().isEmpty) _nearestFirst = false;
                    }),
                    onSubmitted: (_) {
                      _focus.unfocus();
                      setState(() => _showResults = false);
                      _fitAll(pinned);
                    },
                  ),
                  const SizedBox(height: Space.xs),
                  _PillRow(
                    searching: searching,
                    isAdmin: isAdmin,
                    located: located.length,
                    missing: missing,
                    matches: hits.length,
                    canSortByDistance: _me != null,
                    nearestFirst: _nearestFirst,
                    onToggleNearest: () => setState(() => _nearestFirst = !_nearestFirst),
                    onClear: _clearSearch,
                  ),
                  if (searching && _showResults) ...[
                    const SizedBox(height: Space.xs),
                    _ResultsPanel(
                      hits: hits,
                      me: _me,
                      maxHeight: resultsMaxHeight,
                      onTap: _openHit,
                    ),
                  ],
                ],
              ),
            ),
          ),
          PositionedDirectional(
            end: Space.md,
            bottom: (selected != null ? 190 : Space.md) + bottomInset,
            child: Column(
              children: [
                MapControlButton(
                  icon: Icons.my_location_rounded,
                  tooltip: l10n.mapMyLocation,
                  busy: _locating,
                  onPressed: _locateMe,
                ),
                const SizedBox(height: Space.xs),
                MapControlButton(
                  icon: Icons.zoom_out_map_rounded,
                  tooltip: l10n.mapShowAll,
                  onPressed: pinned.isEmpty ? null : () => _fitAll(pinned),
                ),
              ],
            ),
          ),
          if (pinned.isEmpty && !(_showResults && searching))
            Center(
              child: Container(
                margin: const EdgeInsets.all(Space.xxl),
                padding: const EdgeInsets.all(Space.lg),
                decoration: BoxDecoration(color: Colors.white, borderRadius: Radii.card, boxShadow: Shadows.floating),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      searching ? Icons.person_search_rounded : Icons.map_outlined,
                      size: 36,
                      color: AppColors.blue,
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      searching ? l10n.mapSearchNoResults : l10n.mapEmptyTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      searching
                          ? l10n.searchNoResultsBody
                          : (isAdmin ? l10n.mapEmptyAdmin : l10n.mapEmptyEmployee),
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          Positioned(bottom: bottomInset, left: 0, child: const MapAttribution()),
          AnimatedPositioned(
            duration: Motion.normal,
            curve: Motion.curve,
            left: Space.md,
            right: Space.md,
            bottom: selected != null ? Space.md + bottomInset : -220,
            child: selected == null
                ? const SizedBox.shrink()
                : _SelectedCard(
                    customer: selected,
                    me: _me,
                    route: _route,
                    routing: _routing,
                    onRoute: () => _routeTo(selected),
                    onClearRoute: _clearRoute,
                  ),
          ),
        ],
      ),
    );
  }
}

/// Counters above the map, plus the search-result controls while searching.
class _PillRow extends StatelessWidget {
  const _PillRow({
    required this.searching,
    required this.isAdmin,
    required this.located,
    required this.missing,
    required this.matches,
    required this.canSortByDistance,
    required this.nearestFirst,
    required this.onToggleNearest,
    required this.onClear,
  });

  final bool searching;
  final bool isAdmin;
  final int located;
  final int missing;
  final int matches;
  final bool canSortByDistance;
  final bool nearestFirst;
  final VoidCallback onToggleNearest;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.zero,
        children: [
          if (searching) ...[
            _Pill(
              icon: Icons.filter_alt_rounded,
              color: AppColors.blue,
              label: l10n.mapFilterResults(matches),
            ),
            const SizedBox(width: Space.xs),
            if (canSortByDistance) ...[
              _Pill(
                icon: nearestFirst ? Icons.near_me_rounded : Icons.near_me_outlined,
                color: nearestFirst ? AppColors.success : AppColors.textSecondary,
                label: l10n.mapNearestFirst,
                onTap: onToggleNearest,
              ),
              const SizedBox(width: Space.xs),
            ],
            _Pill(icon: Icons.close_rounded, color: AppColors.textSecondary, label: l10n.actionClear, onTap: onClear),
          ] else ...[
            _Pill(icon: Icons.location_on_rounded, color: AppColors.success, label: l10n.mapLocatedCount(located)),
            const SizedBox(width: Space.xs),
            if (missing > 0)
              _Pill(
                icon: Icons.location_off_rounded,
                color: AppColors.warning,
                label: l10n.mapMissingCount(missing),
                onTap: isAdmin ? () => context.go(Routes.customers) : null,
              ),
          ],
        ],
      ),
    );
  }
}

/// Results list floating under the search field, over the map.
class _ResultsPanel extends StatelessWidget {
  const _ResultsPanel({required this.hits, required this.me, required this.maxHeight, required this.onTap});

  final List<SearchHit> hits;
  final LatLng? me;
  final double maxHeight;
  final ValueChanged<Customer> onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(color: Colors.white, borderRadius: Radii.card, boxShadow: Shadows.floating),
      clipBehavior: Clip.antiAlias,
      child: hits.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Row(
                children: [
                  const Icon(Icons.person_search_rounded, size: 18, color: AppColors.textTertiary),
                  const SizedBox(width: Space.xs),
                  Expanded(child: Text(l10n.mapSearchNoResults, style: text.bodySmall)),
                ],
              ),
            )
          : ListView.separated(
              shrinkWrap: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.zero,
              itemCount: hits.length,
              separatorBuilder: (_, _) => const Divider(height: 1, color: AppColors.divider),
              itemBuilder: (context, i) => _ResultRow(hit: hits[i], me: me, onTap: () => onTap(hits[i].customer)),
            ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.hit, required this.me, required this.onTap});

  final SearchHit hit;
  final LatLng? me;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final c = hit.customer;
    final point = c.point;
    final distance = (me != null && point != null)
        ? Formatters.distance(context, LocationService.distanceMeters(me!, point))
        : null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
        child: Row(
          children: [
            InitialsAvatar(initials: c.initials, seed: c.id, size: 36),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(c.fullName, style: text.titleSmall, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 6),
                      ReferencePill(c.reference),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${c.commune} · ${Formatters.phone(c.primaryPhone)}',
                          style: text.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (distance != null) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.straighten_rounded, size: 13, color: AppColors.blue),
                        const SizedBox(width: 2),
                        Text(distance, style: text.labelSmall?.copyWith(color: AppColors.blue)),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.xs),
            if (point == null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: AppColors.warningSoft, borderRadius: Radii.chip),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.location_off_rounded, size: 13, color: AppColors.warning),
                    const SizedBox(width: 3),
                    Text(l10n.mapNoLocation, style: text.labelSmall?.copyWith(color: AppColors.warning)),
                  ],
                ),
              )
            else
              Tooltip(
                message: l10n.mapShowOnMap,
                child: const Icon(Icons.my_location_rounded, size: 18, color: AppColors.navy),
              ),
          ],
        ),
      ),
    );
  }
}

/// Travel time, rounded the way a person would say it.
String _minutes(BuildContext context, double seconds) {
  final mins = (seconds / 60).round();
  if (mins < 60) return context.l10n.routeMinutes(mins);
  final h = mins ~/ 60;
  final m = mins % 60;
  return m == 0 ? context.l10n.routeHours(h) : context.l10n.routeHoursMinutes(h, m);
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.color, required this.label, this.onTap});
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: Radii.chip,
      elevation: 2,
      shadowColor: const Color(0x22123B70),
      child: InkWell(
        borderRadius: Radii.chip,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 4),
              Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedCard extends ConsumerWidget {
  const _SelectedCard({
    required this.customer,
    this.me,
    this.route,
    this.routing = false,
    required this.onRoute,
    required this.onClearRoute,
  });
  final Customer customer;
  final LatLng? me;

  /// The road currently drawn to this customer, if any.
  final DrivingRoute? route;
  final bool routing;
  final VoidCallback onRoute;
  final VoidCallback onClearRoute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final actions = CustomerActions(ref, context);
    final point = customer.point;
    final distance = (me != null && point != null)
        ? Formatters.distance(context, LocationService.distanceMeters(me!, point))
        : null;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(color: Colors.white, borderRadius: Radii.card, boxShadow: Shadows.floating),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InitialsAvatar(initials: customer.initials, seed: customer.id, size: 40),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(customer.fullName, style: text.titleSmall, overflow: TextOverflow.ellipsis),
                        ),
                        const SizedBox(width: 6),
                        ReferencePill(customer.reference),
                      ],
                    ),
                    Text(
                      '${customer.address}, ${customer.commune}',
                      style: text.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (distance != null)
                      Text(
                        l10n.mapDistanceAway(distance),
                        style: text.labelSmall?.copyWith(color: AppColors.blue),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.actionCall,
                onPressed: () => actions.call(customer),
                icon: const Icon(Icons.phone_rounded, color: AppColors.success),
              ),
            ],
          ),
          if (route != null) ...[
            const SizedBox(height: Space.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 6),
              decoration: BoxDecoration(color: AppColors.infoSoft, borderRadius: Radii.field),
              child: Row(
                children: [
                  const Icon(Icons.route_rounded, size: 18, color: AppColors.blue),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      l10n.routeSummary(
                        Formatters.distance(context, route!.meters),
                        _minutes(context, route!.seconds),
                      ),
                      style: text.bodySmall?.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
                  // Google Maps is still there for turn-by-turn with voice.
                  IconButton(
                    tooltip: l10n.routeOpenExternal,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => actions.navigate(customer),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                  onPressed: () {
                    ref.read(recentCustomersProvider.notifier).touch(customer.id);
                    context.push(Routes.customer(customer.id));
                  },
                  child: Text(l10n.actionViewProfile),
                ),
              ),
              const SizedBox(width: Space.xs),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  onPressed: routing ? null : (route == null ? onRoute : onClearRoute),
                  icon: routing
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Icon(route == null ? Icons.navigation_rounded : Icons.close_rounded, size: 18),
                  label: Text(route == null ? l10n.actionNavigate : l10n.routeClear),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
