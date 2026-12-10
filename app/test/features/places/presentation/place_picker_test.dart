import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/map/osm_map_layers.dart';
import 'package:rumbo/features/places/data/place_search_repository.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/places/domain/place_search_failure.dart';
import 'package:rumbo/features/places/domain/place_search_result.dart';
import 'package:rumbo/features/places/presentation/place_picker.dart';
import 'package:rumbo/features/places/presentation/place_search_failure_message.dart';

import '../../../helpers/fake_place_search_repository.dart';
import '../../../helpers/fake_tile_provider.dart';

const _madrid = PlaceSearchResult(
  name: 'Plaza Mayor',
  address: 'Plaza Mayor, Sol, Centro, Madrid, 28012, España',
  latitude: 40.4155,
  longitude: -3.7074,
);

const _salamanca = PlaceSearchResult(
  name: 'Plaza Mayor',
  address: 'Plaza Mayor, Salamanca, Castilla y León, España',
  latitude: 40.965,
  longitude: -5.664,
);

final _query = find.widgetWithText(TextField, 'Busca un sitio o una dirección');
final _name = find.widgetWithText(TextField, 'Nombre del lugar');
final _use = find.widgetWithText(TextButton, 'Usar');

void main() {
  late FakePlaceSearchRepository places;

  /// What the picker returned, once it is closed.
  late Place? picked;
  late bool closed;

  setUp(() {
    places = FakePlaceSearchRepository()..results = const [_madrid, _salamanca];
    closed = false;
    picked = null;
  });

  /// A screen with a button that opens the picker, as the event form does.
  Future<void> openPicker(WidgetTester tester, {Place? initial}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          placeSearchRepositoryProvider.overrideWithValue(places),
          tileProviderFactoryProvider.overrideWithValue(FakeTileProvider.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  picked = await showPlacePicker(context, initial: initial);
                  closed = true;
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(_query, query);
    await tap(tester, find.byTooltip('Buscar'));
  }

  bool useEnabled(WidgetTester tester) =>
      tester.widget<TextButton>(_use).onPressed != null;

  testWidgets('starts with a map of Spain and nothing to use', (tester) async {
    await openPicker(tester);

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.bySemanticsLabel('Lugar en el mapa'), findsNothing);
    expect(useEnabled(tester), isFalse);
  });

  testWidgets('closing it returns no place', (tester) async {
    await openPicker(tester);

    await tap(tester, find.byType(CloseButton));

    expect(closed, isTrue);
    expect(picked, isNull);
  });

  testWidgets('a search result becomes the place', (tester) async {
    await openPicker(tester);

    await search(tester, 'plaza mayor');

    expect(places.queries, ['plaza mayor']);
    // Same name: the address tells them apart.
    expect(find.text(_madrid.address), findsOneWidget);
    expect(find.text(_salamanca.address), findsOneWidget);

    await tap(tester, find.text(_salamanca.address));

    // Back to the map, with the pin and the name.
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.bySemanticsLabel('Lugar en el mapa'), findsOneWidget);
    expect(tester.widget<TextField>(_name).controller!.text, 'Plaza Mayor');

    await tap(tester, _use);

    expect(picked, _salamanca.toPlace());
  });

  testWidgets('the name of a result can be changed', (tester) async {
    await openPicker(tester);
    await search(tester, 'plaza mayor');
    await tap(tester, find.text(_madrid.address));

    await tester.enterText(_name, 'Bajo el reloj');
    await tap(tester, _use);

    expect(
      picked,
      const Place(name: 'Bajo el reloj', latitude: 40.4155, longitude: -3.7074),
    );
  });

  testWidgets('a short query is not searched', (tester) async {
    await openPicker(tester);

    await search(tester, 'ab');

    expect(find.text('Escribe al menos 3 caracteres'), findsOneWidget);
    expect(places.queries, isEmpty);
  });

  testWidgets('a search with no results says so', (tester) async {
    places.results = const [];
    await openPicker(tester);

    await search(tester, 'xyzzy');

    expect(find.textContaining('No se ha encontrado ningún lugar'), findsOne);
    await tap(tester, find.text('Volver al mapa'));
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets('a failed search says why', (tester) async {
    places.failure = PlaceSearchFailure.rateLimited;
    await openPicker(tester);

    await search(tester, 'plaza mayor');

    expect(
      find.text(placeSearchFailureMessage(PlaceSearchFailure.rateLimited)),
      findsOneWidget,
    );
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets('a name alone is a place', (tester) async {
    await openPicker(tester);

    await tester.enterText(_name, '  Casa de Ana ');
    await tester.pump();
    expect(useEnabled(tester), isTrue);
    await tap(tester, _use);

    expect(picked, const Place(name: 'Casa de Ana'));
  });

  testWidgets('a name too long cannot be used', (tester) async {
    await openPicker(tester);

    await tester.enterText(_name, 'a' * 201);
    await tester.pump();

    expect(find.text('Usa como máximo 200 caracteres'), findsOneWidget);
    expect(useEnabled(tester), isFalse);
  });

  testWidgets('tapping the map marks a point', (tester) async {
    await openPicker(tester);

    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    // The map waits to see whether the tap is the first of a double tap.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Lugar en el mapa'), findsOneWidget);
    await tap(tester, _use);

    // The centre of the map of Spain, with no name.
    expect(picked!.name, isNull);
    expect(picked!.latitude, closeTo(40.2, 0.01));
    expect(picked!.longitude, closeTo(-3.7, 0.01));
  });

  testWidgets('starts from the current place, and its point can be removed', (
    tester,
  ) async {
    await openPicker(tester, initial: _madrid.toPlace());

    expect(tester.widget<TextField>(_name).controller!.text, 'Plaza Mayor');
    expect(find.bySemanticsLabel('Lugar en el mapa'), findsOneWidget);

    await tap(tester, find.text('Quitar el punto del mapa'));
    await tap(tester, _use);

    expect(picked, const Place(name: 'Plaza Mayor'));
  });
}
