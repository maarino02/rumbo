import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/on_the_way.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/domain/traveller.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// Where an attendee is, like `Llega a las 20:45 · 1,2 km · hace 5 min`.
///
/// The hour and not the time left: it still makes sense some minutes later,
/// when no new position has come.
String arrivalText(LiveLocation location, Place? place, DateTime now) {
  if (location.hasArrivedAt(place)) return 'Ha llegado';
  return [
    ..._distanceLeft(location, place),
    if (location.isOutOfDateAt(now)) _ago(now.difference(location.updatedAt)),
    if (location.isApproximate) 'ubicación aproximada',
  ].join(' · ');
}

/// The trip of the user, told to them outside the app, like `Llegas a las
/// 20:45 · 1,2 km · A pie`. Not how old it is: the system adds that.
String tripText(OnTheWay trip, Place? place, TravelMode mode) =>
    trip.isNextTo(place)
    ? 'Has llegado'
    : [
        ..._distanceLeft(trip, place, arrives: 'Llegas'),
        travelModeLabel(mode),
      ].join(' · ');

/// [tripText] in one or two words, like `20:45`, or empty without a place.
String tripShortText(OnTheWay trip, Place? place) {
  if (trip.isNextTo(place)) return 'Aquí';
  if (trip.expectedArrival case final arrival?) return formatTime(arrival);
  if (trip.metresTo(place) case final metres?) return formatDistance(metres);
  return '';
}

List<String> _distanceLeft(
  OnTheWay location,
  Place? place, {
  String arrives = 'Llega',
}) {
  if (location.expectedArrival case final arrival?) {
    return [
      '$arrives a las ${formatTime(arrival)}',
      if (location.distanceM case final metres?) formatDistance(metres),
    ];
  }
  // Without a route, at least how far away they are.
  if (location.metresTo(place) case final metres?) {
    return ['A ${formatDistance(metres)} en línea recta'];
  }
  return ['De camino'];
}

String _ago(Duration age) =>
    age.inHours > 0 ? 'hace ${age.inHours} h' : 'hace ${age.inMinutes} min';

/// `850 m`, `1,2 km` or `12 km`.
String formatDistance(num metres) {
  // In tens, as the position is not more exact than that. Rounded first, so
  // that 999 m is 1,0 km and not 1000 m.
  final rounded = (metres / 10).round() * 10;
  if (rounded < 1000) return '$rounded m';
  final km = rounded / 1000;
  return '${NumberFormat(km < 10 ? '0.0' : '0', 'es').format(km)} km';
}

/// A short count, like `2 de camino · 1 ha llegado`.
String travellersSummary(Iterable<Traveller> travellers, Place? place) {
  if (travellers.isEmpty) return 'Nadie está compartiendo su ubicación.';
  final arrived = travellers
      .where((t) => t.location.hasArrivedAt(place))
      .length;
  final onTheirWay = travellers.length - arrived;
  return [
    if (onTheirWay > 0) '$onTheirWay de camino',
    if (arrived > 0) '$arrived ${arrived == 1 ? 'ha' : 'han'} llegado',
  ].join(' · ');
}

String travelModeLabel(TravelMode mode) => switch (mode) {
  TravelMode.walking => 'A pie',
  TravelMode.cycling => 'En bici',
  TravelMode.driving => 'En coche',
};

IconData travelModeIcon(TravelMode mode) => switch (mode) {
  TravelMode.walking => Icons.directions_walk,
  TravelMode.cycling => Icons.directions_bike,
  TravelMode.driving => Icons.directions_car,
};

/// The text shown to the user when sharing stopped on its own or could not
/// start.
String sharingStopMessage(SharingStopReason reason) => switch (reason) {
  SharingStopReason.permissionDenied =>
    'Para compartir tu ubicación, Rumbo necesita tu permiso.',
  SharingStopReason.permissionDeniedForever =>
    'Rumbo no tiene permiso para ver tu ubicación. Puedes dárselo en los '
        'ajustes.',
  SharingStopReason.locationDisabled =>
    'La ubicación del dispositivo está desactivada. Actívala para compartir '
        'la tuya.',
  SharingStopReason.notAllowed =>
    'Has dejado de compartir tu ubicación: esta quedada ya no la admite.',
};

/// The text shown to the user for each [LocationFailure].
String locationFailureMessage(LocationFailure failure) => switch (failure) {
  LocationFailure.cannotShare =>
    'Ahora no puedes compartir tu ubicación en esta quedada.',
  LocationFailure.notSharing =>
    'No estás compartiendo tu ubicación. Compártela antes de decir que has '
        'llegado.',
  LocationFailure.tooFar =>
    'Tu última posición está a más de 500 m del sitio. Acércate un poco más.',
  LocationFailure.network =>
    'No hay conexión con el servidor. Comprueba tu conexión a internet.',
  LocationFailure.unknown => 'Algo ha fallado. Vuelve a intentarlo.',
};

/// What happens when the user leaves the app while sharing (ADR-0007).
String whileSharingText({required bool inBackground}) => inBackground
    ? 'Se sigue compartiendo aunque salgas de la app, hasta que pulses Parar.'
    : 'Mantén esta pestaña abierta mientras compartes.';
