import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/map/osm_map_layers.dart';
import 'package:rumbo/features/places/domain/place.dart';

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
          PlacePinLayer(point),
          const OsmAttribution(),
        ],
      ),
    );
  }
}
