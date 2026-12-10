import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The map images (tiles) of OpenStreetMap's own servers.
const _tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// Sent in the User-Agent of every tile request, as the OpenStreetMap tile usage
/// policy asks, so that heavy users can be identified and contacted.
const _appId = 'io.github.maarino02.rumbo';

final _copyrightUrl = Uri.parse('https://www.openstreetmap.org/copyright');

/// Makes the object that downloads the tiles of one map.
///
/// A factory rather than a single instance: each [TileLayer] disposes its tile
/// provider when it goes away, so a shared one would break the other maps.
/// Tests override it so that no test downloads anything.
final tileProviderFactoryProvider = Provider<TileProvider Function()>(
  // On Android and iOS it keeps the tiles on the device for a while, which
  // the usage policy also asks for.
  (ref) => NetworkTileProvider.new,
);

/// The OpenStreetMap tiles, for the `children` of a `FlutterMap`.
///
/// Stateful so that its tile provider is made once: [TileLayer] does not
/// notice a new one on a rebuild, and only disposes the last one it was given.
class OsmTileLayer extends ConsumerStatefulWidget {
  const OsmTileLayer({super.key});

  @override
  ConsumerState<OsmTileLayer> createState() => _OsmTileLayerState();
}

class _OsmTileLayerState extends ConsumerState<OsmTileLayer> {
  // `late final` with an initializer: made the first time it is read, in the
  // first build, where `ref` can already be used.
  late final TileProvider _tileProvider = ref.read(
    tileProviderFactoryProvider,
  )();

  @override
  Widget build(BuildContext context) => TileLayer(
    urlTemplate: _tileUrl,
    userAgentPackageName: _appId,
    tileProvider: _tileProvider,
  );
}

/// The "© OpenStreetMap contributors" notice that every map with their tiles
/// must show, with a link to the copyright page. Last in the `children`, so
/// it is drawn above the tiles and the markers.
class OsmAttribution extends StatelessWidget {
  const OsmAttribution({super.key});

  @override
  Widget build(BuildContext context) => SimpleAttributionLayer.singleLink(
    text: '© OpenStreetMap contributors',
    onTap: () => launchUrl(_copyrightUrl),
  );
}

/// A pin on [point], for the `children` of a `FlutterMap`, after the tiles.
class PlacePinLayer extends StatelessWidget {
  const PlacePinLayer(this.point, {super.key});

  final LatLng point;

  static const _size = 40.0;

  @override
  Widget build(BuildContext context) => MarkerLayer(
    markers: [
      Marker(
        point: point,
        width: _size,
        height: _size,
        // The tip of the pin, at the bottom of the icon, on the point.
        alignment: Alignment.topCenter,
        child: Icon(
          Icons.location_on,
          size: _size,
          color: Theme.of(context).colorScheme.primary,
          // Not the name of the place: screens show it next to the map, and
          // screen readers would say it twice.
          semanticLabel: 'Lugar en el mapa',
        ),
      ),
    ],
  );
}
