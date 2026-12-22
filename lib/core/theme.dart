import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// ZakIQ brand colours. Teal carries the brand, saffron marks energy and
/// rewards, coral is reserved for wrong answers and destructive actions.
abstract final class Brand {
  static const name = 'ZakIQ';
  static const teal = Color(0xFF0C6B69);
  static const ink = Color(0xFF093C3E);
  static const saffron = Color(0xFFFFB31A);
  static const paper = Color(0xFFFBF7EE);
  static const gradient = LinearGradient(
    colors: [teal, ink],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Meanings that Material's scheme has no slot for.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({required this.good, required this.goodSoft, required this.bad, required this.badSoft, required this.reward});

  final Color good, goodSoft, bad, badSoft, reward;

  static const light = AppColors(
    good: Color(0xFF14713F), goodSoft: Color(0xFFDDF3E4),
    bad: Color(0xFFB3341F), badSoft: Color(0xFFFCE4DE), reward: Color(0xFF8A5A00),
  );
  static const dark = AppColors(
    good: Color(0xFF7FDBA3), goodSoft: Color(0xFF173D2A),
    bad: Color(0xFFFFB4A2), badSoft: Color(0xFF4B211A), reward: Color(0xFFFFC654),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < 0.5 ? this : other ?? this;
}

extension ThemeContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  AppColors get app => Theme.of(this).extension<AppColors>()!;
}

/// Tests turn this off, because fonts are fetched over the network.
bool useBrandFont = true;

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.teal,
    brightness: brightness,
  ).copyWith(
    primary: dark ? const Color(0xFF7ED4CF) : Brand.teal,
    onPrimary: dark ? const Color(0xFF00302F) : Colors.white,
    secondary: Brand.saffron,
    onSecondary: const Color(0xFF2B1D00),
    surface: dark ? const Color(0xFF0D1B1C) : Brand.paper,
    surfaceContainerLowest: dark ? const Color(0xFF122425) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF162A2B) : const Color(0xFFF5F0E3),
    surfaceContainer: dark ? const Color(0xFF1A3031) : const Color(0xFFF0EADB),
    surfaceContainerHigh: dark ? const Color(0xFF203839) : const Color(0xFFEAE3D2),
    error: dark ? const Color(0xFFFFB4A2) : const Color(0xFFB3341F),
    outlineVariant: dark ? const Color(0xFF2C4647) : const Color(0xFFE2DAC7),
  );
  final base = ThemeData(colorScheme: scheme, brightness: brightness);
  // Readex Pro covers Latin and Arabic with one voice.
  final body = useBrandFont ? GoogleFonts.readexProTextTheme(base.textTheme) : base.textTheme;
  final text = body.copyWith(
    displaySmall: body.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -1, height: 1.1),
    headlineMedium: body.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.6, height: 1.2),
    headlineSmall: body.headlineSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.4, height: 1.25),
    titleLarge: body.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
    titleMedium: body.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    titleSmall: body.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    labelLarge: body.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    bodyLarge: body.bodyLarge?.copyWith(height: 1.5),
    bodyMedium: body.bodyMedium?.copyWith(height: 1.45),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const buttonSize = Size(64, 52);

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    extensions: [dark ? AppColors.dark : AppColors.light],
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
    ),
    cardTheme: CardTheme(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: buttonSize, shape: shape, textStyle: text.labelLarge),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize, shape: shape, textStyle: text.labelLarge,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48), textStyle: text.labelLarge)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: shape),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      indicatorColor: Brand.saffron.withValues(alpha: dark ? 0.35 : 0.55),
      height: 70,
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      indicatorColor: Brand.saffron.withValues(alpha: dark ? 0.35 : 0.55),
    ),
    chipTheme: base.chipTheme.copyWith(shape: const StadiumBorder(), side: BorderSide(color: scheme.outlineVariant)),
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2)),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}

const _icons = <String, IconData>{
  'lightbulb': Icons.lightbulb_outline, 'science': Icons.science_outlined, 'calculate': Icons.calculate_outlined,
  'memory': Icons.memory, 'history_edu': Icons.history_edu, 'public': Icons.public,
  'sports_soccer': Icons.sports_soccer, 'menu_book': Icons.menu_book, 'translate': Icons.translate,
  'code': Icons.code, 'palette': Icons.palette_outlined, 'music_note': Icons.music_note, 'movie': Icons.movie_outlined,
  'eco': Icons.eco_outlined, 'psychology': Icons.psychology_outlined, 'savings': Icons.savings_outlined,
};

/// Icon names an administrator can choose from for a category.
Iterable<String> get categoryIconNames => _icons.keys;

IconData categoryIcon(String name) => _icons[name] ?? Icons.quiz_outlined;

IconData achievementIcon(String name) => switch (name) {
  'flag' => Icons.flag_outlined,
  'check' => Icons.done_all,
  'star' => Icons.star_outline,
  'fire' => Icons.local_fire_department_outlined,
  'trophy' => Icons.emoji_events_outlined,
  'bolt' => Icons.bolt,
  'calendar' => Icons.event_available,
  'group' => Icons.groups_outlined,
  'level' => Icons.trending_up,
  'science' => Icons.science_outlined,
  'mathematics' => Icons.calculate_outlined,
  'programming' => Icons.code,
  _ => Icons.military_tech_outlined,
};

Color parseHex(String hex) {
  final value = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
  return value == null ? Brand.teal : Color(0xFF000000 | value);
}
