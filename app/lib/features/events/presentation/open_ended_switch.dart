import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/events/domain/event_length.dart';
import 'package:rumbo/features/locations/domain/location_window.dart';

/// Chooses whether an event, or a date of a poll, has an end time.
class OpenEndedSwitch extends StatelessWidget {
  const OpenEndedSwitch({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final hours = (openEndedLength + LocationWindow.margin).inHours;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Sin hora de fin'),
      // There is a limit the user does not choose, and it is about their
      // privacy: it is said here.
      subtitle: value
          ? Text(
              'La ubicación se podrá compartir hasta $hours horas después de '
              'empezar.',
            )
          : null,
      value: value,
      onChanged: onChanged,
    );
  }
}
