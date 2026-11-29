import 'package:flutter/material.dart';

import '../models/audience_mode.dart';
import '../utils/theme.dart';

@immutable
class ListeningColors extends ThemeExtension<ListeningColors> {
  const ListeningColors({
    required this.panel,
    required this.raisedPanel,
    required this.mutedText,
  });

  final Color panel;
  final Color raisedPanel;
  final Color mutedText;

  @override
  ListeningColors copyWith({
    Color? panel,
    Color? raisedPanel,
    Color? mutedText,
  }) => ListeningColors(
    panel: panel ?? this.panel,
    raisedPanel: raisedPanel ?? this.raisedPanel,
    mutedText: mutedText ?? this.mutedText,
  );

  @override
  ListeningColors lerp(covariant ListeningColors? other, double t) =>
      other == null
      ? this
      : ListeningColors(
          panel: Color.lerp(panel, other.panel, t)!,
          raisedPanel: Color.lerp(raisedPanel, other.raisedPanel, t)!,
          mutedText: Color.lerp(mutedText, other.mutedText, t)!,
        );
}

ThemeData buildListeningTheme(AudienceMode mode, Locale locale) {
  final adult = mode == AudienceMode.r18;
  final background = Color(adult ? 0xFF160B12 : 0xFF121212);
  final accent = Color(adult ? 0xFFFF2D95 : 0xFF1ED760);
  final colors = ListeningColors(
    panel: Color(adult ? 0xFF24101D : 0xFF181818),
    raisedPanel: Color(adult ? 0xFF341426 : 0xFF242424),
    mutedText: Color(adult ? 0xFFC5B5BF : 0xFFB3B3B3),
  );
  // Edge's theme picks fonts without a locale.
  final base = AppTheme.darkTheme(null);
  final scheme = base.colorScheme.copyWith(
    primary: accent,
    onPrimary: const Color(0xFF101010),
    primaryContainer: colors.raisedPanel,
    onPrimaryContainer: accent,
    secondary: accent,
    onSecondary: const Color(0xFF101010),
    secondaryContainer: colors.raisedPanel,
    onSecondaryContainer: Colors.white,
    surface: background,
    surfaceContainerLowest: background,
    surfaceContainerLow: colors.panel,
    surfaceContainer: colors.panel,
    surfaceContainerHigh: colors.raisedPanel,
    surfaceContainerHighest: colors.raisedPanel,
    onSurface: Colors.white,
    onSurfaceVariant: colors.mutedText,
    outline: colors.mutedText.withValues(alpha: 0.35),
    outlineVariant: colors.mutedText.withValues(alpha: 0.16),
    surfaceTint: Colors.transparent,
  );
  return base.copyWith(
    splashFactory: InkRipple.splashFactory,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    canvasColor: background,
    extensions: [colors],
    focusColor: accent.withValues(alpha: 0.24),
    dividerColor: scheme.outlineVariant,
    textTheme: base.textTheme.apply(
      bodyColor: Colors.white,
      displayColor: Colors.white,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: colors.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      indicatorColor: colors.raisedPanel,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? accent
              : colors.mutedText,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          color: states.contains(WidgetState.selected)
              ? accent
              : colors.mutedText,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: colors.raisedPanel,
      selectedColor: accent,
      side: BorderSide.none,
      shape: const StadiumBorder(),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: accent,
      thumbColor: accent,
      inactiveTrackColor: colors.mutedText.withValues(alpha: 0.25),
      trackHeight: 3,
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: colors.panel,
      surfaceTintColor: Colors.transparent,
    ),
  );
}
