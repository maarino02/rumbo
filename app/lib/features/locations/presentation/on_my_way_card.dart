import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/now_provider.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/location_window.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/traveller.dart';
import 'package:rumbo/features/locations/presentation/location_providers.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';
import 'package:rumbo/features/locations/presentation/share_sheet.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';

/// "On my way", in the screen of an event: share the location or stop, say
/// "I have arrived", and how many are coming.
///
/// Nothing while the event has no date, nor once its window has closed.
class OnMyWayCard extends ConsumerWidget {
  const OnMyWayCard({required this.event, required this.members, super.key});

  final Event event;

  /// Empty while they load.
  final List<EventMember> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = LocationWindow.of(event);
    if (window == null) return const SizedBox.shrink();
    final now = ref.watch(nowProvider);
    if (window.isOverAt(now)) return const SizedBox.shrink();

    // Only a line until then: most events are days away.
    if (!window.isOpenAt(now)) {
      return ListTile(
        leading: const Icon(Icons.my_location),
        title: Text(
          'Podrás compartir tu ubicación desde '
          '${_opening(window.opensAt, now)}',
        ),
      );
    }

    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('En camino', style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 8),
            _Open(event: event, members: members, window: window),
          ],
        ),
      ),
    );
  }

  /// `las 19:00` if it is today; otherwise with the day.
  static String _opening(DateTime opensAt, DateTime now) {
    final (opening, today) = (opensAt.toLocal(), now.toLocal());
    return DateUtils.isSameDay(opening, today)
        ? 'las ${formatTime(opening)}'
        : 'el ${formatEventDateTime(opening, today)}';
  }
}

/// The content of the card while the window is open. Stateful for the action
/// in progress and its error.
class _Open extends ConsumerStatefulWidget {
  const _Open({
    required this.event,
    required this.members,
    required this.window,
  });

  final Event event;
  final List<EventMember> members;
  final LocationWindow window;

  @override
  ConsumerState<_Open> createState() => _OpenState();
}

class _OpenState extends ConsumerState<_Open> {
  var _busy = false;
  LocationFailure? _failure;

  String get _eventId => widget.event.id;

  Future<void> _start() async {
    final mode = await showShareSheet(
      context,
      window: widget.window,
      inBackground: ref.read(canShareInBackgroundProvider),
    );
    if (mode == null || !mounted) return;
    await _run((sharing) => sharing.start(_eventId, mode));
  }

  Future<void> _stop() => _run((sharing) => sharing.stop(_eventId));

  Future<void> _arrive() => _run((sharing) => sharing.markArrived(_eventId));

  Future<void> _run(Future<void> Function(SharingNotifier) action) async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await action(ref.read(sharingProvider.notifier));
      // Without waiting for the real-time notice, which may never come.
      if (mounted) {
        unawaited(ref.read(liveLocationsProvider(_eventId).notifier).reload());
      }
    } on LocationFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locations = ref.watch(liveLocationsProvider(_eventId));
    final place = widget.event.place;
    final userId = ref.watch(currentUserProvider)?.id;
    final mine = locations.value?.where((l) => l.userId == userId).firstOrNull;
    final travellers = travellersByArrival(
      widget.members,
      locations.value ?? const [],
      place,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (locations.hasError && !locations.hasValue)
          Row(
            children: [
              const Expanded(
                child: Text('No hemos podido cargar quién está de camino.'),
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(liveLocationsProvider(_eventId)),
                child: const Text('Reintentar'),
              ),
            ],
          )
        else if (locations.hasValue)
          Text(travellersSummary(travellers, place)),
        if (travellers.isNotEmpty || (place?.hasCoordinates ?? false))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => context.go(AppRoutes.liveMap(_eventId)),
              icon: const Icon(Icons.map),
              label: const Text('Ver mapa'),
            ),
          ),
        const Divider(),
        ..._mySharing(mine, userId),
        if (_failure case final failure?) ...[
          const SizedBox(height: 8),
          FormErrorMessage(locationFailureMessage(failure)),
        ],
      ],
    );
  }

  /// What the user can do about their own location; [mine] is the one the
  /// others see now, if any.
  List<Widget> _mySharing(LiveLocation? mine, String? userId) {
    final sharing = ref.watch(sharingProvider);
    final here = sharing is SharingOn && sharing.eventId == _eventId
        ? sharing
        : null;
    final place = widget.event.place;
    final arrive = [
      if (mine != null && mine.canMarkArrivalAt(place)) ...[
        FilledButton.icon(
          onPressed: _busy ? null : _arrive,
          icon: const Icon(Icons.flag),
          label: const Text('He llegado'),
        ),
        const SizedBox(height: 8),
      ],
    ];

    if (here != null) {
      return [
        Text(
          here.phase == SharingPhase.starting
              ? 'Buscando tu posición…'
              : 'Estás compartiendo tu ubicación.',
        ),
        if (mine != null)
          Text(arrivalText(mine, place, ref.watch(nowProvider))),
        const SizedBox(height: 8),
        ...arrive,
        OutlinedButton(
          // Also while it starts: it must always be possible to stop.
          onPressed: _busy && here.phase != SharingPhase.starting
              ? null
              : _stop,
          child: const Text('Dejar de compartir'),
        ),
      ];
    }
    // Arrived, or shared before the app was closed.
    if (mine != null) {
      return [
        Text(
          mine.arrivedAt != null
              ? 'Has llegado. Los demás ven tu última posición.'
              : 'Ya no estás enviando tu ubicación, pero los demás siguen '
                    'viendo la última.',
        ),
        const SizedBox(height: 8),
        ...arrive,
        OutlinedButton(
          onPressed: _busy ? null : _start,
          child: const Text('Volver a compartir'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : _stop,
          child: const Text('Borrar mi ubicación'),
        ),
      ];
    }
    final answer = widget.members
        .where((m) => m.userId == userId)
        .firstOrNull
        ?.rsvp;
    if (answer == Rsvp.notGoing) {
      return const [
        Text(
          'Has respondido que no vas, así que no puedes compartir tu '
          'ubicación.',
        ),
      ];
    }
    final reason = sharing is SharingOff && sharing.eventId == _eventId
        ? sharing.reason
        : null;
    return [
      if (reason != null) ...[
        FormErrorMessage(sharingStopMessage(reason)),
        if (_canFixInSettings(reason))
          TextButton(
            onPressed: () =>
                ref.read(deviceLocationProvider).openSettings(reason),
            child: const Text('Abrir ajustes'),
          ),
        const SizedBox(height: 8),
      ],
      FilledButton.icon(
        onPressed: _busy ? null : _start,
        icon: const Icon(Icons.my_location),
        label: const Text('Compartir mi ubicación'),
      ),
    ];
  }

  bool _canFixInSettings(SharingStopReason reason) =>
      ref.read(deviceLocationProvider).canOpenSettings &&
      switch (reason) {
        SharingStopReason.permissionDeniedForever ||
        SharingStopReason.locationDisabled => true,
        // The app can ask again, or nothing in the settings helps.
        SharingStopReason.permissionDenied ||
        SharingStopReason.notAllowed => false,
      };
}
