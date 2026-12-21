import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/locations/data/trip_status.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/trip_content.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';

/// Keeps what is shown outside the app like what is being shared. It has no
/// value of its own: the app watches it only to keep it running.
///
/// Every way of ending (the user stops, signs out or arrives, the window of
/// the event closes...) comes here as the same change of [sharingProvider].
final tripStatusSyncProvider = NotifierProvider<TripStatusSync, void>(
  TripStatusSync.new,
);

class TripStatusSync extends Notifier<void> {
  late TripStatus _status;

  /// The event of the trip on show, or `null` if there is none.
  ProviderSubscription<AsyncValue<Event>>? _event;
  String? _eventId;

  /// The last content sent: most changes of the event change nothing here.
  TripContent? _shown;

  @override
  void build() {
    _status = ref.watch(tripStatusProvider);
    ref.listen(
      sharingProvider,
      (_, sharing) => _follow(sharing),
      fireImmediately: true,
    );
  }

  void _follow(SharingState sharing) {
    // While the permission is asked there is no trip yet. Coming from another
    // one (the user changed the event or how they move), that one is over.
    if (sharing is! SharingOn || sharing.phase == SharingPhase.requesting) {
      _end();
      return;
    }
    if (_eventId != sharing.eventId) {
      _end();
      _eventId = sharing.eventId;
      // While it is on show, the title and the place come from here.
      _event = ref.listen(eventProvider(sharing.eventId), (_, _) => _update());
      _status.start(
        TripContent(
          title: _title,
          text: 'Buscando tu posición…',
          shortText: '',
          updatedAt: ref.read(clockProvider)(),
          link: _link(sharing.eventId),
        ),
      );
    }
    _update();
  }

  void _update() {
    final sharing = ref.read(sharingProvider);
    if (sharing is! SharingOn || sharing.eventId != _eventId) return;
    final last = sharing.last;
    if (last == null) return;
    final place = _event?.read().value?.place;
    final content = TripContent(
      title: _title,
      text: tripText(last, place, sharing.travelMode),
      shortText: tripShortText(last, place),
      updatedAt: last.updatedAt,
      link: _link(sharing.eventId),
    );
    if (content == _shown) return;
    _shown = content;
    _status.update(content);
  }

  void _end() {
    if (_eventId == null) return;
    _event?.close();
    _event = null;
    _eventId = null;
    _shown = null;
    _status.end();
  }

  /// Also before the event is loaded, or without connection.
  String get _title => _event?.read().value?.title ?? 'En camino';

  /// A link of the app and not of the web: the notification must never open a
  /// browser.
  static Uri _link(String eventId) =>
      Uri.parse('rumbo://app${AppRoutes.liveMap(eventId)}');
}
