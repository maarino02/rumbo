import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_place_map.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/events/presentation/event_validators.dart';
import 'package:rumbo/features/events/presentation/my_events_provider.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/places/presentation/place_picker.dart';

/// The default length of an event, as in the data model.
const defaultEventLength = Duration(hours: 2);

/// Form to create an event or, given [event], to edit it: title,
/// description, place and dates.
class EventFormScreen extends ConsumerStatefulWidget {
  const EventFormScreen({this.event, super.key});

  /// The event to edit, or `null` to create a new one.
  final Event? event;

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
  var _undated = false;

  // Errors of the dates, which are not text fields of the Form.
  String? _startError;
  String? _endError;

  var _submitting = false;
  EventFailure? _failure;
  var _autovalidate = AutovalidateMode.disabled;

  bool get _isNew => widget.event == null;

  @override
  void initState() {
    super.initState();
    // initState runs once, before the first build: the place to fill the
    // form with the event being edited.
    if (widget.event case final event?) {
      _title.text = event.title;
      _description.text = event.description ?? '';
      _place = event.place;
      _undated = event.startsAt == null;
      _startsAt = event.startsAt?.toLocal();
      _endsAt = event.endsAt?.toLocal();
    }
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
    final picked = await _pickDateTime(
      initial: _startsAt ?? DateTime(now.year, now.month, now.day, 20),
      // A new event starts today or later; an existing one may be corrected
      // to any date, even a past one.
      firstDate: _isNew ? now : DateTime(now.year - 5),
    );
    if (picked == null) return;
    setState(() {
      // The end moves with the start and keeps the length of the event.
      final length = switch ((_startsAt, _endsAt)) {
        (final start?, final end?) => end.difference(start),
        _ => defaultEventLength,
      };
      _startsAt = picked;
      _endsAt = picked.add(length);
      _startError = null;
      _endError = null;
    });
  }

  Future<void> _pickEnd() async {
    final picked = await _pickDateTime(
      initial: _endsAt!,
      firstDate: _startsAt!,
    );
    if (picked == null) return;
    setState(() {
      _endsAt = picked;
      _endError = null;
    });
  }

  /// A date and then a time; `null` if the user closes either picker.
  Future<DateTime?> _pickDateTime({
    required DateTime initial,
    required DateTime firstDate,
  }) async {
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: DateTime(firstDate.year + 5),
    );
    // After an await the screen may be gone: its context is no longer
    // valid, so check `mounted` before using it again.
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  /// Checks the dates and shows their errors. Returns whether they are valid.
  bool _validateDates() {
    if (_undated) return true;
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

    setState(() => _submitting = true);
    final place = _place;
    final startsAt = _undated ? null : _startsAt;
    final endsAt = _undated ? null : _endsAt;
    final repository = ref.read(eventsRepositoryProvider);
    final Event saved;
    try {
      saved = switch (widget.event) {
        null => await repository.create(
          title: _title.text,
          description: _description.text,
          startsAt: startsAt,
          endsAt: endsAt,
          place: place,
        ),
        final event => await repository.update(
          event.id,
          title: _title.text,
          description: _description.text,
          startsAt: startsAt,
          endsAt: endsAt,
          place: place,
        ),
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
    // The screens that show the event fetch it again with the changes.
    ref
      ..invalidate(myEventsProvider)
      ..invalidate(eventProvider(saved.id));
    // The messenger belongs to the whole app, so the message stays visible
    // on the next screen.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_isNew ? 'Quedada creada' : 'Cambios guardados')),
    );
    // go and not push: the form is replaced, so "back" from the event goes
    // to the home screen and not to the form again.
    context.go(AppRoutes.event(saved.id));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Nueva quedada' : 'Editar quedada')),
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
                    _PlaceField(
                      place: _place,
                      onPick: _pickPlace,
                      onRemove: () => setState(() => _place = null),
                    ),
                    const SizedBox(height: 8),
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
                    if (!_undated) ...[
                      const SizedBox(height: 8),
                      _DateTimeField(
                        label: 'Empieza',
                        value: _startsAt,
                        placeholder: 'Elige cuándo empieza',
                        error: _startError,
                        now: now,
                        onTap: _pickStart,
                      ),
                      // The end exists only once there is a start to follow.
                      if (_endsAt != null) ...[
                        const SizedBox(height: 16),
                        _DateTimeField(
                          label: 'Termina',
                          value: _endsAt,
                          placeholder: '',
                          error: _endError,
                          now: now,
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

/// A date and time that is chosen with the pickers, drawn like the text
/// fields around it (label, value, error).
class _DateTimeField extends StatelessWidget {
  const _DateTimeField({
    required this.label,
    required this.value,
    required this.placeholder,
    required this.error,
    required this.now,
    required this.onTap,
  });

  final String label;
  final DateTime? value;
  final String placeholder;
  final String? error;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = switch (value) {
      final value? => formatEventDateTime(value, now),
      null => placeholder,
    };
    // Announced as a button that opens the pickers.
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            suffixIcon: const Icon(Icons.event),
          ),
          child: Text(text),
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
