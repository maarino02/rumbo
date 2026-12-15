import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/core/presentation/widgets/date_time_field.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/events/domain/event_length.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/open_ended_switch.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/places/presentation/place_picker.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/presentation/poll_failure_message.dart';
import 'package:rumbo/features/polls/presentation/poll_providers.dart';
import 'package:rumbo/features/polls/presentation/poll_validators.dart';

/// A date option while it is being written, in local time. A record: values
/// with names, compared by value (two equal dates are `==`).
typedef _DateDraft = ({DateTime startsAt, DateTime endsAt, bool openEnded});

/// Form to open a poll of [kind] in an event: its options and when it closes.
class NewPollScreen extends ConsumerStatefulWidget {
  const NewPollScreen({required this.eventId, required this.kind, super.key});

  final String eventId;
  final PollKind kind;

  @override
  ConsumerState<NewPollScreen> createState() => _NewPollScreenState();
}

class _NewPollScreenState extends ConsumerState<NewPollScreen> {
  // Only the list of the kind of the poll is used.
  final _dates = <_DateDraft>[];
  final _places = <Place>[];
  late DateTime _closesAt;

  /// After the first attempt to send, the errors are shown and follow every
  /// change. They are not stored: build works them out from the options.
  var _showErrors = false;
  var _submitting = false;
  PollFailure? _failure;

  bool get _isDate => widget.kind == PollKind.date;
  int get _count => _isDate ? _dates.length : _places.length;

  @override
  void initState() {
    super.initState();
    final now = ref.read(clockProvider)();
    final closes = now.add(defaultPollDuration);
    // Whole minutes: the pickers do not show seconds.
    _closesAt = DateTime(
      closes.year,
      closes.month,
      closes.day,
      closes.hour,
      closes.minute,
    );
  }

  Future<void> _pickClosing() async {
    final now = ref.read(clockProvider)();
    final picked = await pickDateTime(
      context,
      initial: _closesAt,
      firstDate: now,
    );
    if (picked == null || !mounted) return;
    setState(() => _closesAt = picked);
  }

  Future<void> _addDate() async {
    // The day after the poll closes, at 20:00: a likely first proposal.
    final next = _closesAt.add(const Duration(days: 1));
    final picked = await pickDateTime(
      context,
      initial: DateTime(next.year, next.month, next.day, 20),
      firstDate: ref.read(clockProvider)(),
    );
    // Closing the pickers adds nothing: there are never empty rows.
    if (picked == null || !mounted) return;
    setState(
      () => _dates.add((
        startsAt: picked,
        endsAt: picked.add(defaultEventLength),
        openEnded: false,
      )),
    );
  }

  Future<void> _pickStart(int index) async {
    final draft = _dates[index];
    final picked = await pickDateTime(
      context,
      initial: draft.startsAt,
      firstDate: ref.read(clockProvider)(),
    );
    if (picked == null || !mounted) return;
    // The end moves with the start and keeps the length of the option.
    final length = draft.endsAt.difference(draft.startsAt);
    setState(
      () => _dates[index] = (
        startsAt: picked,
        endsAt: picked.add(length),
        openEnded: draft.openEnded,
      ),
    );
  }

  Future<void> _pickEnd(int index) async {
    final draft = _dates[index];
    final picked = await pickDateTime(
      context,
      initial: draft.endsAt,
      firstDate: draft.startsAt,
    );
    if (picked == null || !mounted) return;
    setState(
      () => _dates[index] = (
        startsAt: draft.startsAt,
        endsAt: picked,
        openEnded: false,
      ),
    );
  }

  void _setOpenEnded(int index, bool value) => setState(() {
    final startsAt = _dates[index].startsAt;
    _dates[index] = (
      startsAt: startsAt,
      endsAt: startsAt.add(value ? openEndedLength : defaultEventLength),
      openEnded: value,
    );
  });

  Future<void> _addPlace() async {
    final picked = await showPlacePicker(context);
    if (picked == null || !mounted) return;
    setState(() => _places.add(picked));
  }

  void _remove(int index) => setState(() {
    if (_isDate) {
      _dates.removeAt(index);
    } else {
      _places.removeAt(index);
    }
  });

  /// The error of each option, in order.
  List<String?> _optionErrors() {
    final duplicates = duplicateOptionErrors(_isDate ? _dates : _places);
    return [
      for (var i = 0; i < _count; i++)
        (_isDate
                ? validateDateOption(
                    _dates[i].startsAt,
                    _dates[i].endsAt,
                    _closesAt,
                  )
                : null) ??
            duplicates[i],
    ];
  }

  bool get _isValid =>
      validateOptionCount(_count) == null &&
      validatePollClosing(_closesAt, ref.read(clockProvider)()) == null &&
      _optionErrors().every((error) => error == null);

  Future<void> _submit() async {
    setState(() {
      _showErrors = true;
      _failure = null;
    });
    if (!_isValid) return;

    setState(() => _submitting = true);
    final List<PollChoice> choices = _isDate
        ? [
            for (final draft in _dates)
              DateChoice(
                startsAt: draft.startsAt,
                endsAt: draft.endsAt,
                openEnded: draft.openEnded,
              ),
          ]
        : [for (final place in _places) PlaceChoice(place)];
    try {
      await ref
          .read(pollsRepositoryProvider)
          .createPoll(
            eventId: widget.eventId,
            kind: widget.kind,
            closesAt: _closesAt,
            choices: choices,
          );
    } on PollFailure catch (failure) {
      if (mounted) {
        setState(() {
          _failure = failure;
          _submitting = false;
        });
      }
      return;
    }
    if (!mounted) return;
    // Realtime would bring it too, but the screen does not depend on it.
    unawaited(ref.read(eventPollsProvider(widget.eventId).notifier).reload());
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Votación creada')));
    // go and not push: the form is replaced, as after creating an event.
    context.go(AppRoutes.event(widget.eventId));
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final optionErrors = _showErrors
        ? _optionErrors()
        : List<String?>.filled(_count, null);
    final countError = _showErrors ? validateOptionCount(_count) : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isDate ? 'Proponer fechas' : 'Proponer sitios'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isDate
                        ? 'Los miembros votan todas las fechas que les vengan '
                              'bien. Al cerrar, la más votada pasa a ser la '
                              'fecha de la quedada.'
                        : 'Los miembros votan todos los sitios que les '
                              'vengan bien. Al cerrar, el más votado pasa a '
                              'ser el lugar de la quedada.',
                  ),
                  const SizedBox(height: 16),
                  DateTimeField(
                    label: 'Se cierra el',
                    text: formatEventDateTime(_closesAt, now),
                    error: _showErrors
                        ? validatePollClosing(_closesAt, now)
                        : null,
                    onTap: _pickClosing,
                  ),
                  for (var i = 0; i < _count; i++) ...[
                    const SizedBox(height: 16),
                    if (_isDate)
                      _DateOption(
                        number: i + 1,
                        draft: _dates[i],
                        now: now,
                        error: optionErrors[i],
                        onPickStart: () => _pickStart(i),
                        onPickEnd: () => _pickEnd(i),
                        onOpenEnded: (value) => _setOpenEnded(i, value),
                        onRemove: () => _remove(i),
                      )
                    else
                      _PlaceOption(
                        place: _places[i],
                        error: optionErrors[i],
                        onRemove: () => _remove(i),
                      ),
                  ],
                  const SizedBox(height: 16),
                  if (_count < maxPollOptions)
                    OutlinedButton.icon(
                      onPressed: _isDate ? _addDate : _addPlace,
                      icon: const Icon(Icons.add),
                      label: Text(_isDate ? 'Añadir fecha' : 'Añadir sitio'),
                    )
                  else
                    const Text('Has llegado al máximo de $maxPollOptions.'),
                  if (countError != null) ...[
                    const SizedBox(height: 8),
                    FormErrorMessage(countError),
                  ],
                  const SizedBox(height: 24),
                  if (_failure case final failure?) ...[
                    FormErrorMessage(pollFailureMessage(failure)),
                    const SizedBox(height: 16),
                  ],
                  SubmitButton(
                    label: 'Crear votación',
                    submitting: _submitting,
                    onPressed: _submit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A date option: its start, its end if it has one, and a button to remove
/// it.
class _DateOption extends StatelessWidget {
  const _DateOption({
    required this.number,
    required this.draft,
    required this.now,
    required this.error,
    required this.onPickStart,
    required this.onPickEnd,
    required this.onOpenEnded,
    required this.onRemove,
  });

  final int number;
  final _DateDraft draft;
  final DateTime now;
  final String? error;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;
  final ValueChanged<bool> onOpenEnded;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    // The error goes on the field to change: the end if it is not after the
    // start, and the start otherwise (too early, or repeated).
    final endIsWrong = !draft.endsAt.isAfter(draft.startsAt);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Fecha $number')),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Quitar la fecha $number',
                  onPressed: onRemove,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DateTimeField(
                    label: 'Empieza',
                    text: formatEventDateTime(draft.startsAt, now),
                    error: endIsWrong ? null : error,
                    onTap: onPickStart,
                  ),
                  const SizedBox(height: 8),
                  OpenEndedSwitch(
                    value: draft.openEnded,
                    onChanged: onOpenEnded,
                  ),
                  if (!draft.openEnded) ...[
                    const SizedBox(height: 8),
                    DateTimeField(
                      label: 'Termina',
                      text: formatEventDateTime(draft.endsAt, now),
                      error: endIsWrong ? error : null,
                      onTap: onPickEnd,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A place option: its name, a pin if it has a point, and a button to remove
/// it.
class _PlaceOption extends StatelessWidget {
  const _PlaceOption({
    required this.place,
    required this.error,
    required this.onRemove,
  });

  final Place place;
  final String? error;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final name = place.name ?? 'Punto en el mapa';
    return InputDecorator(
      decoration: InputDecoration(
        errorText: error,
        prefixIcon: place.hasCoordinates
            ? const Icon(Icons.place, semanticLabel: 'Con punto en el mapa')
            : null,
        suffixIcon: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Quitar $name',
          onPressed: onRemove,
        ),
      ),
      child: Text(name),
    );
  }
}
