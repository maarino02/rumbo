import 'package:rumbo/features/places/domain/place_search_failure.dart';

/// The message shown to the user for [failure].
String placeSearchFailureMessage(PlaceSearchFailure failure) =>
    switch (failure) {
      PlaceSearchFailure.network =>
        'No se ha podido buscar. Comprueba tu conexión.',
      PlaceSearchFailure.rateLimited =>
        'Demasiadas búsquedas seguidas. Espera un momento y vuelve a '
            'intentarlo.',
      PlaceSearchFailure.unknown =>
        'Algo ha fallado al buscar. Inténtalo de nuevo.',
    };
