import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/map/osm_map_layers.dart';
import 'package:rumbo/features/events/domain/place.dart';

/// A small map of where an event takes place, with a pin on it.
///
/// Only for places with coordinates: a place with just a name has nothing to
/// show on a map. It cannot be moved or zoomed, because it lives inside a
/// scrolling list and would steal the drags meant to scroll it.
class EventPlaceMap extends StatelessWidget {
  EventPlaceMap(this.place, {super.key})
    : assert(place.hasCoordinates, 'The place has no coordinates');

  final Place place;

  /// About a neighbourhood: enough to see the streets around the place.
  static const _zoom = 16.0;
  static const _height = 180.0;
  static const _pinSize = 40.0;

  @override
  Widget build(BuildContext context) {
    final point = LatLng(place.latitude!, place.longitude!);
    return SizedBox(
      height: _height,
      child: FlutterMap(
        options: MapOptions(
          initialCenter: point,
          initialZoom: _zoom,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.none,
          ),
        ),
        // Layers are drawn in order: tiles, then the pin, then the notice.
        children: [
          const OsmTileLayer(),
          MarkerLayer(
            markers: [
              Marker(
                point: point,
                width: _pinSize,
                height: _pinSize,
                // The tip of the pin, at the bottom of the icon, on the point.
                alignment: Alignment.topCenter,
                child: Icon(
                  Icons.location_on,
                  size: _pinSize,
                  color: Theme.of(context).colorScheme.primary,
                  // Not the name of the place: it is already in the text
                  // above the map, and screen readers would say it twice.
                  semanticLabel: 'Lugar en el mapa',
                ),
              ),
            ],
          ),
          const OsmAttribution(),
        ],
      ),
    );
  }
}
