import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/now_provider.dart';
import 'package:rumbo/core/presentation/map/osm_map_layers.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_window.dart';
import 'package:rumbo/features/locations/domain/traveller.dart';
import 'package:rumbo/features/locations/presentation/location_providers.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';
import 'package:url_launcher/url_launcher.dart';

final _routesUrl = Uri.parse('https://openrouteservice.org/');

/// Who is on their way to an event: where they are, on a map, and when they
/// arrive, in a list. It moves on its own as the positions arrive.
class LiveMapScreen extends ConsumerWidget {
  const LiveMapScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventProvider(eventId));
    final members = ref.watch(eventMembersProvider(eventId));
    final locations = ref.watch(liveLocationsProvider(eventId));
    final now = ref.watch(nowProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('En camino')),
      body: SafeArea(
        child: switch ((event, members, locations)) {
          // The event keeps its last value after an error, but then it was
          // deleted or is no longer theirs to see.
          (
            AsyncValue(value: final event?, hasError: false),
            AsyncValue(value: final members?),
            AsyncValue(value: final locations?),
          ) =>
            // When the window closes the database deletes the positions, but
            // the notice of a deletion may get lost: this screen does not
            // wait for it.
            switch (LocationWindow.of(event)) {
              _ when event.isCancelled => const _Closed(),
              final window? when window.isOverAt(now) => const _Closed(),
              final window => _LiveMap(
                place: event.place,
                travellers: window != null && window.isOpenAt(now)
                    ? travellersByArrival(members, locations, event.place)
                    : const [],
              ),
            },
          (AsyncValue(hasError: true), _, _) ||
          (_, AsyncValue(hasError: true), _) ||
          (_, _, AsyncValue(hasError: true)) => _LoadError(
            onRetry: () => ref
              ..invalidate(eventProvider(eventId))
              ..invalidate(eventMembersProvider(eventId))
              ..invalidate(liveLocationsProvider(eventId)),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _LiveMap extends ConsumerStatefulWidget {
  const _LiveMap({required this.place, required this.travellers});

  final Place? place;
  final List<Traveller> travellers;

  @override
  ConsumerState<_LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends ConsumerState<_LiveMap> {
  final _controller = MapController();

  /// As close as the map goes on its own: enough to see the streets.
  static const _maxZoom = 16.0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  LatLng? get _placePoint => switch (widget.place) {
    Place(:final latitude?, :final longitude?) => LatLng(latitude, longitude),
    _ => null,
  };

  List<LatLng> get _points => [
    ?_placePoint,
    for (final traveller in widget.travellers) _pointOf(traveller),
  ];

  /// The view with everybody and the place.
  CameraFit get _everybody => CameraFit.coordinates(
    coordinates: _points,
    padding: const EdgeInsets.all(48),
    maxZoom: _maxZoom,
  );

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowProvider);
    final travellers = widget.travellers;
    return Column(
      children: [
        // Without a place and with nobody on their way there is nothing to
        // frame.
        if (_points.isNotEmpty)
          Expanded(
            flex: 3,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _controller,
                  options: MapOptions(
                    // Only the first view: later the map stays where the user
                    // left it, however much the others move.
                    initialCameraFit: _everybody,
                    interactionOptions: const InteractionOptions(
                      // North is always up.
                      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                    ),
                  ),
                  children: [
                    const OsmTileLayer(),
                    _ApproximateAreas(travellers),
                    if (_placePoint case final point?) PlacePinLayer(point),
                    _TravellerMarkers(travellers, widget.place, now),
                    const OsmAttribution(),
                  ],
                ),
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: IconButton.filledTonal(
                    tooltip: 'Ver a todos',
                    onPressed: () => _controller.fitCamera(_everybody),
                    icon: const Icon(Icons.zoom_out_map),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          flex: 2,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(travellersSummary(travellers, widget.place)),
              ),
              for (final traveller in travellers)
                ListTile(
                  key: ValueKey(traveller.location.id),
                  leading: ProfileAvatar(profile: traveller.member.profile),
                  title: Text(traveller.member.profile.displayName),
                  subtitle: Text(
                    arrivalText(traveller.location, widget.place, now),
                  ),
                  trailing: Icon(
                    travelModeIcon(traveller.location.travelMode),
                    semanticLabel: travelModeLabel(
                      traveller.location.travelMode,
                    ),
                  ),
                  onTap: () => _controller.move(_pointOf(traveller), _maxZoom),
                ),
              if (travellers.any((t) => t.location.eta != null))
                const _RoutesAttribution(),
            ],
          ),
        ),
      ],
    );
  }
}

LatLng _pointOf(Traveller traveller) =>
    LatLng(traveller.location.latitude, traveller.location.longitude);

/// The photo of each attendee where they are.
class _TravellerMarkers extends StatelessWidget {
  const _TravellerMarkers(this.travellers, this.place, this.now);

  final List<Traveller> travellers;
  final Place? place;
  final DateTime now;

  /// Faded when they may no longer be there. Not those who have arrived:
  /// they stop sending their position, and they are still at the place.
  double _opacityOf(LiveLocation location) =>
      location.isOutOfDateAt(now) && !location.hasArrivedAt(place) ? 0.5 : 1;

  static const _radius = 18.0;
  static const _border = 3.0;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return MarkerLayer(
      markers: [
        // The first to arrive on top of the others.
        for (final traveller in travellers.reversed)
          Marker(
            key: ValueKey(traveller.location.id),
            point: _pointOf(traveller),
            width: 2 * (_radius + _border),
            height: 2 * (_radius + _border),
            child: Semantics(
              // One for each person: otherwise they are all read as one.
              container: true,
              label: '${traveller.member.profile.displayName} en el mapa',
              // Not the initial inside the circle.
              excludeSemantics: true,
              child: Opacity(
                opacity: _opacityOf(traveller.location),
                child: CircleAvatar(
                  radius: _radius + _border,
                  backgroundColor: color,
                  child: ProfileAvatar(
                    profile: traveller.member.profile,
                    radius: _radius,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The area where someone may be, for those who share an approximate
/// location: without it, the photo would look like an exact point.
class _ApproximateAreas extends StatelessWidget {
  const _ApproximateAreas(this.travellers);

  final List<Traveller> travellers;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return CircleLayer(
      circles: [
        for (final traveller in travellers)
          if (traveller.location.isApproximate)
            CircleMarker(
              point: _pointOf(traveller),
              radius: traveller.location.accuracyM,
              useRadiusInMeter: true,
              color: color.withValues(alpha: 0.15),
              borderColor: color,
              borderStrokeWidth: 1,
            ),
      ],
    );
  }
}

/// Who computes the distances and the arrival times, in the words their terms
/// of service ask for.
class _RoutesAttribution extends StatelessWidget {
  const _RoutesAttribution();

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton(
      onPressed: () => launchUrl(_routesUrl),
      child: Text(
        '© openrouteservice by HeiGIT | Data from OpenStreetMap',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  );
}

/// What is left once nobody can share or see a position any more.
class _Closed extends StatelessWidget {
  const _Closed();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Text(
        'Ya no se comparte la ubicación en esta quedada.',
        textAlign: TextAlign.center,
      ),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('No hemos podido cargar el mapa.'),
        const SizedBox(height: 16),
        FilledButton(onPressed: onRetry, child: const Text('Reintentar')),
      ],
    ),
  );
}
