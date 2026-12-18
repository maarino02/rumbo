import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/locations/domain/location_window.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';

/// Asks how the user travels and explains what they are about to share.
/// Returns the mode, or `null` if they changed their mind.
Future<TravelMode?> showShareSheet(
  BuildContext context, {
  required LocationWindow window,
  required bool inBackground,
}) => showModalBottomSheet<TravelMode>(
  context: context,
  showDragHandle: true,
  // Taller than half of the screen if the text needs it.
  isScrollControlled: true,
  builder: (context) => _ShareSheet(window, inBackground: inBackground),
);

class _ShareSheet extends StatefulWidget {
  const _ShareSheet(this.window, {required this.inBackground});

  final LocationWindow window;

  /// Whether sharing goes on with the app in the background.
  final bool inBackground;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  var _mode = TravelMode.walking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('¿Cómo vas?', style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: 16),
            SegmentedButton<TravelMode>(
              segments: [
                for (final mode in TravelMode.values)
                  ButtonSegment(
                    value: mode,
                    label: Text(travelModeLabel(mode)),
                    icon: Icon(travelModeIcon(mode)),
                  ),
              ],
              selected: {_mode},
              showSelectedIcon: false,
              onSelectionChanged: (selection) =>
                  setState(() => _mode = selection.single),
            ),
            const SizedBox(height: 16),
            Text(
              'Los miembros de la quedada verán dónde estás y cuándo llegas, '
              'hasta que dejes de compartir o, como tarde, hasta las '
              '${formatTime(widget.window.closesAt)}.',
            ),
            const SizedBox(height: 8),
            Text(
              'Solo se guarda tu última posición. '
              '${whileSharingText(inBackground: widget.inBackground)} '
              'Para calcular tu llegada, openrouteservice recibe esa '
              'posición sin saber de quién es.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(_mode),
              icon: const Icon(Icons.my_location),
              label: const Text('Empezar a compartir'),
            ),
          ],
        ),
      ),
    );
  }
}
