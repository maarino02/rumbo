import 'package:material_ui/material_ui.dart';

/// A date and time that is chosen with the pickers, drawn like the text
/// fields around it (label, value, error).
///
/// It shows [text] as given: the caller formats the date, so this widget
/// does not depend on how each feature writes its dates.
class DateTimeField extends StatelessWidget {
  const DateTimeField({
    required this.label,
    required this.text,
    required this.onTap,
    this.error,
    super.key,
  });

  final String label;
  final String text;
  final String? error;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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

/// Asks for a date and then a time, in local time; `null` if the user closes
/// either picker.
Future<DateTime?> pickDateTime(
  BuildContext context, {
  required DateTime initial,
  required DateTime firstDate,
}) async {
  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: firstDate,
    lastDate: DateTime(firstDate.year + 5),
  );
  // After an await the screen may be gone: its context is no longer valid,
  // so check `context.mounted` before using it again.
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}
