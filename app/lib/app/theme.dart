import 'package:material_ui/material_ui.dart';

/// Brand color. A strong orange stands out on OpenStreetMap tiles, which are
/// mostly beige, green, white and blue.
const _seedColor = Color(0xFFE65100);

/// Builds the Material 3 theme of the app for the given [brightness].
///
/// The whole color scheme is generated from a single seed color, so the light
/// and dark themes share the same palette with accessible contrast.
ThemeData buildTheme(Brightness brightness) {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: brightness,
      // The default variant (tonalSpot) turns this orange into a muted brown;
      // fidelity keeps the colors close to the seed while keeping the contrast.
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    ),
  );
}
