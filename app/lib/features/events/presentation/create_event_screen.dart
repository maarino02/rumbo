import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/place.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_validators.dart';
import 'package:rumbo/features/events/presentation/my_events_provider.dart';

/// The default length of an event, as in the data model.
const defaultEventLength = Duration(hours: 2);

/// Form to create an event: title, description, place and dates.
class CreateEventScreen extends ConsumerStatefulWidget {
  const CreateEventScreen({super.key});

  @override
  ConsumerState<CreateEventScreen> createState() => _CreateEventScreenState();
}

class _CreateEventScreenState extends ConsumerState<CreateEventScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _placeName = TextEditingController();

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

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _placeName.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await _pickDateTime(
      initial: _startsAt ?? DateTime(now.year, now.month, now.day, 20),
      firstDate: now,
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
    final startError = validateNewEventStart(_startsAt, DateTime.now());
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
    final placeName = _placeName.text.trim();
    final Event event;
    try {
      event = await ref
          .read(eventsRepositoryProvider)
          .create(
            title: _title.text,
            description: _description.text,
            startsAt: _undated ? null : _startsAt,
            endsAt: _undated ? null : _endsAt,
            place: placeName.isEmpty ? null : Place(name: placeName),
          );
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
    // The list on the home screen is fetched again with the new event.
    ref.invalidate(myEventsProvider);
    // The messenger belongs to the whole app, so the message stays visible
    // on the next screen.
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Quedada creada')));
    // go and not push: the form is replaced, so "back" from the event goes
    // to the home screen and not to the form again.
    context.go(AppRoutes.event(event.id));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Nueva quedada')),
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
                    TextFormField(
                      controller: _placeName,
                      decoration: const InputDecoration(
                        labelText: 'Lugar (opcional)',
                      ),
                      textCapitalization: TextCapitalization.sentences,
                      validator: validatePlaceName,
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
                      label: 'Crear quedada',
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
