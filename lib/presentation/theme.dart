import 'package:material_ui/material_ui.dart';

/// Palette indicative de BRANDING.md.
const brandNavy = Color(0xFF16283B);
const brandAmber = Color(0xFFFFB347);

ThemeData allureTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandNavy,
    brightness: brightness,
    primary: brightness == Brightness.light ? brandNavy : brandAmber,
    onPrimary: brightness == Brightness.light ? Colors.white : brandNavy,
    secondary: brightness == Brightness.light
        ? const Color(0xFF8A5100)
        : brandAmber,
  );
  return ThemeData(
    colorScheme: scheme,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    appBarTheme: const AppBarTheme(
      backgroundColor: brandNavy,
      foregroundColor: Colors.white,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Color(0xFFCAD3DD),
      indicatorColor: brandAmber,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
    cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(vertical: 6)),
  );
}

/// Actions de la barre : un bouton inactif reste visible sur le bleu.
final barActionStyle = IconButton.styleFrom(
  foregroundColor: Colors.white,
  disabledForegroundColor: Colors.white54,
);
