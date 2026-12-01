import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/theme.dart';

void main() {
  test('builds a light and a dark theme with the requested brightness', () {
    expect(
      buildTheme(Brightness.light).colorScheme.brightness,
      Brightness.light,
    );
    expect(buildTheme(Brightness.dark).colorScheme.brightness, Brightness.dark);
  });

  test('keeps the brand orange as primary color in both themes', () {
    for (final brightness in Brightness.values) {
      final primary = buildTheme(brightness).colorScheme.primary;
      final hue = HSVColor.fromColor(primary).hue;

      // Orange hues are roughly between 10 and 35 degrees on the color wheel.
      expect(hue, inInclusiveRange(10, 35), reason: '$brightness theme');
    }
  });

  test('keeps a vivid orange container in the light theme', () {
    // The fidelity variant keeps the container close to the seed color; the
    // default variant turns it into a pale pastel, useless for map markers.
    final container = buildTheme(Brightness.light).colorScheme.primaryContainer;

    expect(HSVColor.fromColor(container).saturation, greaterThan(0.8));
  });
}
