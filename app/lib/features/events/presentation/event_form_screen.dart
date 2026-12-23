import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/core/presentation/widgets/date_time_field.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_length.dart';
import 'package:rumbo/features/events/domain/repeat_dates.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_place_map.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/events/presentation/event_validators.dart';
import 'package:rumbo/features/events/presentation/my_events_provider.dart';
import 'package:rumbo/features/events/presentation/open_ended_switch.dart';
import 'package:rumbo/features/notifications/presentation/notifications_offer.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/places/presentation/place_picker.dart';

/// Form to create an event or, given [event], to edit it: title,
/// description, place and dates.
class EventFormScreen extends ConsumerStatefulWidget {
  const EventFormScreen({
    this.event,
    this.repeatOf,
    this.datesLocked = false,
    this.placeLocked = false,
    super.key,
  }) : assert(event == null || repeatOf == null, 'Edit or repeat, not both');

  /// The event to edit, or `null` to create a new one.
  final Event? event;

  /// The event that the new one repeats (ADR-0010), to start from its title,
  /// description and place, and the same weekday and time.
  final Event? repeatOf;

  /// Whether an open poll is deciding the dates or the place. The database
  /// rejects changing them meanwhile, so the form shows them read-only and
  /// does not send them.
  final bool datesLocked;
  final bool placeLocked;

  @override
  ConsumerState<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends ConsumerState<EventFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();

  /// The whole place, coordinates included: keeping only its name would lose
  /// the point on the map when an event is edited.
  Place? _place;

  /// In local time, as the pickers return them. Converted to UTC when sent.
  DateTime? _startsAt;
  DateTime? _endsAt;

  /// No end time: [_endsAt] follows the start and is not shown.
  var _openEnded = false;
  var _undated = false;

  // Errors of the dates, which are not text fields of the Form.
  String? _startError;
  String? _endError;

  var _submitting = false;
  EventFailure? _failure;
  var _autovalidate = AutovalidateMode.disabled;

  // What the form started from when editing. Saving sends only what differs
  // from them, so what others wrote meanwhile is kept.
  var _baseTitle = '';
  var _baseDescription = '';
  EventDates _baseDates = noDates;
  Place? _basePlace;

  bool get _isNew => widget.event == null;

  /// The dates as the form would save them, in UTC like the event's.
  EventDates get _dates => _undated
      ? noDates
      : (
          startsAt: _startsAt?.toUtc(),
          endsAt: _endsAt?.toUtc(),
          openEnded: _openEnded,
        );

  static EventDates _datesOf(Event event) => (
    startsAt: event.startsAt,
    endsAt: event.endsAt,
    openEnded: event.openEnded,
  );

  @override
  void initState() {
    super.initState();
    // initState runs once, before the first build: the place to fill the
    // form with the event being edited.
    if (widget.event case final event?) {
      _title.text = _baseTitle = event.title;
      _description.text = _baseDescription = event.description ?? '';
      _showDates(event);
      _place = _basePlace = event.place;
    } else if (widget.repeatOf case final original?) {
      // A new event: what it starts from is not a base to compare with.
      _title.text = original.title;
      _description.text = original.description ?? '';
      _place = original.place;
      final dates = repeatDates(original, ref.read(clockProvider)());
      _undated = dates.startsAt == null;
      _startsAt = dates.startsAt?.toLocal();
      _endsAt = dates.endsAt?.toLocal();
      _openEnded = dates.openEnded;
    }
  }

  /// Runs when the parent builds this form again with new arguments: the
  /// event changed while it was open (in real time, for example when a poll
  /// closes and gives it a date). The state is kept, so initState does not
  /// run again.
  ///
  /// The dates and the place the user has not touched follow the event; the
  /// ones they changed stay as they are. The ones a poll locked are never
  /// touched, so they show the result once it arrives, whichever of the poll
  /// and the event is loaded first. Title and description are not followed:
  /// they could change under the user's fingers while typing.
  @override
  void didUpdateWidget(EventFormScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final event = widget.event;
    if (event == null) return;
    final dates = _datesOf(event);
    if (_dates == _baseDates && dates != _baseDates) _showDates(event);
    if (_place == _basePlace && event.place != _basePlace) {
      _place = _basePlace = event.place;
    }
  }

  void _showDates(Event event) {
    _baseDates = _datesOf(event);
    _undated = event.startsAt == null;
    _startsAt = event.startsAt?.toLocal();
    _endsAt = event.endsAt?.toLocal();
    _openEnded = event.openEnded;
    _startError = null;
    _endError = null;
  }

  /// What the user changed, compared with what the form started from.
  EventEdit _changes() {
    final title = _title.text.trim();
    final description = _description.text.trim();
    return EventEdit(
      title: title == _baseTitle ? null : title,
      description: description == _baseDescription ? null : description,
      dates: widget.datesLocked || _dates == _baseDates ? null : _dates,
      place: widget.placeLocked || _place == _basePlace
          ? null
          : (value: _place),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickPlace() async {
    final picked = await showPlacePicker(context, initial: _place);
    // null when the picker is closed without choosing: the place stays.
    if (picked == null || !mounted) return;
    setState(() => _place = picked);
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await pickDateTime(
      context,
      initial: _startsAt ?? DateTime(now.year, now.month, now.day, 20),
      // A new event starts today or later; an existing one may be corrected
      // to any date, even a past one.
      firstDate: _isNew ? now : DateTime(now.year - 5),
    );
    if (picked == null || !mounted) return;
    setState(() {
      // The end moves with the start and keeps the length of the event.
      final length = switch ((_startsAt, _endsAt)) {
        (final start?, final end?) => end.difference(start),
        _ => _openEnded ? openEndedLength : defaultEventLength,
      };
      _startsAt = picked;
      _endsAt = picked.add(length);
      _startError = null;
      _endError = null;
    });
  }

  Future<void> _pickEnd() async {
    final picked = await pickDateTime(
      context,
      initial: _endsAt!,
      firstDate: _startsAt!,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _endsAt = picked;
      _endError = null;
    });
  }

  void _setOpenEnded(bool value) => setState(() {
    _openEnded = value;
    // The end before the switch is not remembered: turning it off starts
    // again from the default length.
    _endsAt = _startsAt?.add(value ? openEndedLength : defaultEventLength);
    _endError = null;
  });

  /// Checks the dates and shows their errors. Returns whether they are valid.
  bool _validateDates() {
    if (_undated || widget.datesLocked) return true;
    final startError = validateEventStart(
      _startsAt,
      DateTime.now(),
      isNew: _isNew,
    );
    final endError = _startsAt == null
        ? null
        : validateEventEnd(_startsAt!, _endsAt!);
    setState(() {
      _startError = startError;
      _endError = endError;
    });
    return startError == null && endError == null;
  }

  Future<void> _submit() async {
    setState(() {
      _autovalidate = AutovalidateMode.onUserInteraction;
      _failure = null;
    });
    // Both run, so every error is shown at once.
    final fieldsValid = _formKey.currentState!.validate();
    final datesValid = _validateDates();
    if (!fieldsValid || !datesValid) return;

    final edit = _changes();
    if (widget.event case final event? when edit.isEmpty) {
      // Nothing to send: back to the event, as after saving.
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Sin cambios')));
      context.go(AppRoutes.event(event.id));
      return;
    }

    setState(() => _submitting = true);
    final repository = ref.read(eventsRepositoryProvider);
    final Event saved;
    try {
      saved = switch (widget.event) {
        null => await repository.create(
          title: _title.text,
          description: _description.text,
          dates: _dates,
          place: _place,
          repeatedFrom: widget.repeatOf?.id,
        ),
        final event => await repository.update(event.id, edit),
      };
    } on EventFailure catch (failure) {
      if (mounted) {
        setState(() {
          _failure = failure;
          _submitting = false;
        });
      }
      return;
    }
    if (!mounted) return;
    // The screens that show the event fetch it again with the changes. A
    // new event is not on any screen yet.
    ref.invalidate(myEventsProvider);
    if (!_isNew) {
      unawaited(ref.read(eventProvider(saved.id).notifier).reload());
    } else {
      setState(() => _submitting = false);
      await offerNotifications(context, ref);
      if (!mounted) return;
    }
    // The messenger belongs to the whole app, so the message stays visible
    // on the next screen.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (widget) {
          EventFormScreen(repeatOf: _?) =>
            'Quedada creada. Avisaremos a los de la última vez.',
          _ when _isNew => 'Quedada creada',
          _ => 'Cambios guardados',
        }),
      ),
    );
    // go and not push: the form is replaced, so "back" from the event goes
    // to the home screen and not to the form again.
    context.go(AppRoutes.event(saved.id));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (widget) {
          EventFormScreen(repeatOf: _?) => 'Repetir quedada',
          _ when _isNew => 'Nueva quedada',
          _ => 'Editar quedada',
        }),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                autovalidateMode: _autovalidate,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _title,
                      decoration: const InputDecoration(labelText: 'Título'),
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      validator: validateTitle,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _description,
                      decoration: const InputDecoration(
                        labelText: 'Descripción (opcional)',
                      ),
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 2,
                      maxLines: 5,
                      validator: validateDescription,
                    ),
                    const SizedBox(height: 16),
                    if (widget.placeLocked)
                      const _Locked(
                        icon: Icons.place,
                        title: 'Sitio en votación',
                      )
                    else
                      _PlaceField(
                        place: _place,
                        onPick: _pickPlace,
                        onRemove: () => setState(() => _place = null),
                      ),
                    const SizedBox(height: 8),
                    if (widget.datesLocked)
                      const _Locked(
                        icon: Icons.event,
                        title: 'Fecha en votación',
                      )
                    else
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Fecha por decidir'),
                        value: _undated,
                        onChanged: (value) => setState(() {
                          _undated = value;
                          _startError = null;
                          _endError = null;
                        }),
                      ),
                    if (!_undated && !widget.datesLocked) ...[
                      const SizedBox(height: 8),
                      DateTimeField(
                        label: 'Empieza',
                        text: switch (_startsAt) {
                          final startsAt? => formatEventDateTime(startsAt, now),
                          null => 'Elige cuándo empieza',
                        },
                        error: _startError,
                        onTap: _pickStart,
                      ),
                      const SizedBox(height: 8),
                      OpenEndedSwitch(
                        value: _openEnded,
                        onChanged: _setOpenEnded,
                      ),
                      // The end exists only once there is a start to follow.
                      if (_endsAt != null && !_openEnded) ...[
                        const SizedBox(height: 8),
                        DateTimeField(
                          label: 'Termina',
                          text: formatEventDateTime(_endsAt!, now),
                          error: _endError,
                          onTap: _pickEnd,
                        ),
                      ],
                    ],
                    const SizedBox(height: 24),
                    if (_failure case final failure?) ...[
                      FormErrorMessage(eventFailureMessage(failure)),
                      const SizedBox(height: 16),
                    ],
                    SubmitButton(
                      label: _isNew ? 'Crear quedada' : 'Guardar cambios',
                      submitting: _submitting,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The place of the event, drawn like the text fields around it. Tapping it
/// opens the place picker; with coordinates, a small map shows the point.
class _PlaceField extends StatelessWidget {
  const _PlaceField({
    required this.place,
    required this.onPick,
    required this.onRemove,
  });

  final Place? place;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final place = this.place;
    final text = switch (place) {
      null => 'Elige un lugar',
      Place(:final name?) => name,
      // A point tapped on the map, without a name.
      _ => 'Punto en el mapa',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          child: InkWell(
            onTap: onPick,
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'Lugar (opcional)',
                suffixIcon: place == null
                    ? const Icon(Icons.place)
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Quitar el lugar',
                        onPressed: onRemove,
                      ),
              ),
              child: Text(text),
            ),
          ),
        ),
        if (place != null && place.hasCoordinates) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: EventPlaceMap(place),
          ),
        ],
      ],
    );
  }
}

/// What an open poll is deciding, instead of its fields: it cannot change
/// until the poll closes.
class _Locked extends StatelessWidget {
  const _Locked({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(title),
    subtitle: const Text('Se decidirá al cerrar la votación.'),
  );
}
