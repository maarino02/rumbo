import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/map/osm_map_layers.dart';
import 'package:rumbo/features/places/data/place_search_repository.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/places/domain/place_search_failure.dart';
import 'package:rumbo/features/places/domain/place_search_result.dart';
import 'package:rumbo/features/places/presentation/place_search_failure_message.dart';

/// Opens the place picker over the current screen, starting from [initial].
///
/// Returns the chosen place, or `null` if the user closes the picker without
/// choosing one.
Future<Place?> showPlacePicker(BuildContext context, {Place? initial}) =>
    showDialog<Place>(
      context: context,
      builder: (context) => PlacePicker(initial: initial),
    );

/// Chooses a place: by searching for it, by tapping the map, by writing a
/// name, or a name and a point together.
///
/// A dialog that fills the screen and not a route: choosing a place is a step
/// of a form, not something to link to.
class PlacePicker extends ConsumerStatefulWidget {
  const PlacePicker({this.initial, super.key});

  final Place? initial;

  @override
  ConsumerState<PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends ConsumerState<PlacePicker> {
  final _query = TextEditingController();
  final _name = TextEditingController();
  LatLng? _point;

  /// The results of the last search, shown instead of the map; `null` while
  /// the map is shown.
  List<PlaceSearchResult>? _results;
  var _searching = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    if (widget.initial case final place?) {
      _name.text = place.name ?? '';
      if (place.hasCoordinates) {
        _point = LatLng(place.latitude!, place.longitude!);
      }
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _name.dispose();
    super.dispose();
  }

  String? get _nameError => _name.text.trim().runes.length > Place.maxNameLength
      ? 'Usa como máximo ${Place.maxNameLength} caracteres'
      : null;

  /// The place as chosen so far, or `null` if there is nothing to use yet.
  Place? get _place {
    final name = _name.text.trim();
    final point = _point;
    if (name.isEmpty && point == null) return null;
    return Place(
      name: name.isEmpty ? null : name,
      latitude: point?.latitude,
      longitude: point?.longitude,
    );
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    // Checked here too, to tell the user instead of silently finding nothing.
    if (query.runes.length < PlaceSearchRepository.minQueryLength) {
      setState(
        () => _searchError =
            'Escribe al menos ${PlaceSearchRepository.minQueryLength} '
            'caracteres',
      );
      return;
    }
    // Hides the keyboard, which would cover the results.
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await ref
          .read(placeSearchRepositoryProvider)
          .search(query);
      if (!mounted) return;
      setState(() => _results = results);
    } on PlaceSearchFailure catch (failure) {
      if (!mounted) return;
      setState(() => _searchError = placeSearchFailureMessage(failure));
    } finally {
      // `finally` runs after a `return` in try or catch too. The check is
      // still needed: the dialog may have been closed during the search.
      if (mounted) setState(() => _searching = false);
    }
  }

  void _choose(PlaceSearchResult result) {
    final place = result.toPlace();
    setState(() {
      _name.text = place.name ?? '';
      _point = LatLng(place.latitude!, place.longitude!);
      // Back to the map, which is built again centred on the new point.
      _results = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final place = _place;
    final nameError = _nameError;
    final results = _results;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          // Closes the dialog without a place.
          leading: const CloseButton(),
          title: const Text('Elegir lugar'),
          actions: [
            TextButton(
              // The place is read again when pressed, not taken from this
              // build: the name may have changed since the last frame.
              onPressed: place == null || nameError != null
                  ? null
                  : () => Navigator.of(context).pop(_place),
              child: const Text('Usar'),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _query,
                  decoration: InputDecoration(
                    labelText: 'Busca un sitio o una dirección',
                    errorText: _searchError,
                    errorMaxLines: 2,
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: 'Buscar',
                      onPressed: _searching ? null : _search,
                    ),
                  ),
                  textInputAction: TextInputAction.search,
                  // Searches only when asked, never on every key: Nominatim's
                  // usage policy forbids searching as the user types.
                  onSubmitted: (_) => _searching ? null : _search(),
                ),
              ),
              if (_searching) const LinearProgressIndicator(),
              Expanded(
                child: results == null
                    ? _PickerMap(
                        point: _point,
                        onTap: (point) => setState(() => _point = point),
                      )
                    : _Results(
                        results: results,
                        onChoose: _choose,
                        onBackToMap: () => setState(() => _results = null),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _name,
                      decoration: InputDecoration(
                        labelText: 'Nombre del lugar',
                        helperText: _point == null
                            ? 'Busca el sitio o toca el mapa para marcarlo'
                            : null,
                        errorText: nameError,
                      ),
                      textCapitalization: TextCapitalization.sentences,
                      // Rebuilds to enable "Usar" and to show the error.
                      onChanged: (_) => setState(() {}),
                    ),
                    if (_point != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _point = null),
                          icon: const Icon(Icons.location_off),
                          label: const Text('Quitar el punto del mapa'),
                        ),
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
}

/// A map to see the chosen point and to choose one by tapping.
class _PickerMap extends StatelessWidget {
  const _PickerMap({required this.point, required this.onTap});

  final LatLng? point;
  final ValueChanged<LatLng> onTap;

  /// With no point yet, the whole of Spain: the app does not know where the
  /// user is until the location arrives (phase 5).
  static const _spain = LatLng(40.2, -3.7);
  static const _countryZoom = 5.0;
  static const _streetZoom = 16.0;

  @override
  Widget build(BuildContext context) {
    final point = this.point;
    return FlutterMap(
      options: MapOptions(
        // Only used when the map is built: tapping moves the pin, not the map.
        initialCenter: point ?? _spain,
        initialZoom: point == null ? _countryZoom : _streetZoom,
        // Everything but rotating, which only gets in the way here.
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, tapped) => onTap(tapped),
      ),
      children: [
        const OsmTileLayer(),
        if (point != null) PlacePinLayer(point),
        const OsmAttribution(),
      ],
    );
  }
}

/// The results of a search, with their address to tell apart places with the
/// same name.
class _Results extends StatelessWidget {
  const _Results({
    required this.results,
    required this.onChoose,
    required this.onBackToMap,
  });

  final List<PlaceSearchResult> results;
  final ValueChanged<PlaceSearchResult> onChoose;
  final VoidCallback onBackToMap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: results.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No se ha encontrado ningún lugar. Prueba con otras '
                    'palabras o toca el mapa para marcarlo.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                children: [
                  for (final result in results)
                    ListTile(
                      leading: const Icon(Icons.place_outlined),
                      title: Text(result.toPlace().name ?? result.address),
                      subtitle: Text(
                        result.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => onChoose(result),
                    ),
                ],
              ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: onBackToMap,
          icon: const Icon(Icons.map_outlined),
          label: const Text('Volver al mapa'),
        ),
      ),
    ],
  );
}
