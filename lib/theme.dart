import 'package:material_ui/material_ui.dart';

const appControlHeight = 48.0;
const appControlMinSize = Size(appControlHeight, appControlHeight);
const appControlRadius = 12.0;
const appControlPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 12);

double controlHeight(BuildContext context) =>
    appControlHeight / 2 +
    MediaQuery.textScalerOf(context).scale(appControlHeight / 2);

InputDecoration controlDecoration({
  String? label,
  String? hint,
  String? error,
  String? prefixText,
  Widget? prefixIcon,
  Widget? suffixIcon,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  errorText: error,
  prefixText: prefixText,
  prefixIcon: prefixIcon,
  suffixIcon: suffixIcon,
  isDense: true,
  constraints: const BoxConstraints(minHeight: appControlHeight),
  contentPadding: appControlPadding,
);

class SteelPalette {
  const SteelPalette(this.dark);

  factory SteelPalette.of(BuildContext context) =>
      SteelPalette(Theme.of(context).brightness == Brightness.dark);

  final bool dark;

  Color get navy => Color(dark ? 0xff121b29 : 0xff172230);
  Color get canvas => Color(dark ? 0xff0e1520 : 0xffedf1f5);
  Color get panel => Color(dark ? 0xff1b2534 : 0xffffffff);
  Color get inset => Color(dark ? 0xff242e3a : 0xfff3f6fa);
  Color get ink => Color(dark ? 0xffe8edf4 : 0xff1c2d42);
  Color get secondary => Color(dark ? 0xffc0cddd : 0xff40536b);
  Color get border => Color(dark ? 0xff3e4b5c : 0xffc8d3e0);
  Color get controlBorder => Color(dark ? 0xff8497ae : 0xff687e96);
  Color get disabledFill => Color(dark ? 0xff2a323d : 0xffe0e5eb);
  Color get disabledInk => Color(dark ? 0xff8693a3 : 0xff738091);
  Color get selected => Color(dark ? 0xff40301e : 0xfff9ebd9);
  Color get amberInk => Color(dark ? 0xffffd094 : 0xff75410b);
  Color get focus => Color(dark ? 0xffffb454 : 0xff8c4a0a);
  Color get total => Color(dark ? 0xff1e344c : 0xffe4edf8);
  Color get totalInk => Color(dark ? 0xffd5e7ff : 0xff203f65);
  Color get error => Color(dark ? 0xffffb4ab : 0xffb42318);
  Color get success => Color(dark ? 0xff183c2a : 0xffe1f1e8);
  Color get successInk => Color(dark ? 0xff8be0b4 : 0xff216443);
  Color get navigationBorder => Color(dark ? 0xff354253 : 0xff36475c);
  Color get shadow =>
      const Color(0xff10151c).withValues(alpha: dark ? .45 : .16);
  Color get steelBorder => Color.lerp(border, controlBorder, .45)!;
  Color get warmBorder => Color.lerp(border, focus, dark ? .34 : .28)!;
  Color get toolbarEnd => Color(dark ? 0xff1e344c : 0xff293e55);
  Color get heroEnd => Color(dark ? 0xff1b2d42 : 0xfff7faff);
  Color get totalEnd => Color(dark ? 0xff244967 : 0xff203f65);
  LinearGradient get navigationGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, toolbarEnd],
  );
  LinearGradient get summaryGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [total, heroEnd],
  );
  LinearGradient get totalGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, totalEnd],
  );
  static const action = Color(0xffa85a00);
  static const onNavigation = Color(0xfff0f4fa);
  static const navigationSecondary = Color(0xffc0cded);
  static const navigationAccent = Color(0xffffd094);
}

ThemeData steelTheme(Brightness brightness) {
  final palette = SteelPalette(brightness == Brightness.dark);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: SteelPalette.action,
        brightness: brightness,
      ).copyWith(
        primary: SteelPalette.action,
        onPrimary: Colors.white,
        primaryContainer: palette.selected,
        onPrimaryContainer: palette.amberInk,
        secondary: palette.totalInk,
        onSecondary: palette.total,
        secondaryContainer: palette.selected,
        onSecondaryContainer: palette.amberInk,
        surface: palette.panel,
        onSurface: palette.ink,
        onSurfaceVariant: palette.secondary,
        surfaceContainerLowest: palette.panel,
        surfaceContainerLow: palette.panel,
        surfaceContainer: palette.inset,
        surfaceContainerHigh: palette.inset,
        surfaceContainerHighest: palette.inset,
        outline: palette.controlBorder,
        outlineVariant: palette.border,
        error: palette.error,
      );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Roboto');
  final radius = BorderRadius.circular(appControlRadius);
  final buttonShape = RoundedRectangleBorder(borderRadius: radius);
  OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: color, width: width),
      );
  final buttonOverlay = WidgetStateProperty.resolveWith<Color?>(
    (states) => states.contains(WidgetState.focused)
        ? palette.focus.withValues(alpha: .24)
        : null,
  );

  return base.copyWith(
    scaffoldBackgroundColor: palette.canvas,
    shadowColor: palette.shadow,
    dividerColor: palette.border,
    dividerTheme: DividerThemeData(color: palette.border, thickness: 1),
    textTheme: base.textTheme
        .copyWith(
          headlineSmall: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
          titleLarge: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: const TextStyle(fontSize: 16),
          bodyMedium: const TextStyle(fontSize: 14),
        )
        .apply(
          fontFamily: 'Roboto',
          bodyColor: palette.ink,
          displayColor: palette.ink,
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.navy,
      foregroundColor: SteelPalette.onNavigation,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: Colors.transparent,
      indicatorShape: const StadiumBorder(),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? palette.amberInk
              : SteelPalette.onNavigation,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Roboto',
          fontSize: 10,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? SteelPalette.navigationAccent
              : SteelPalette.onNavigation,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 2,
      shadowColor: palette.shadow,
      color: palette.panel,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      constraints: const BoxConstraints(minHeight: appControlHeight),
      filled: true,
      fillColor: palette.panel,
      labelStyle: TextStyle(color: palette.secondary),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.error)
              ? palette.error
              : palette.secondary,
        ),
      ),
      prefixIconColor: palette.secondary,
      errorStyle: TextStyle(color: palette.error),
      errorMaxLines: 4,
      contentPadding: appControlPadding,
      border: fieldBorder(palette.controlBorder),
      enabledBorder: fieldBorder(palette.controlBorder),
      focusedBorder: fieldBorder(palette.focus, 2),
      errorBorder: fieldBorder(palette.error),
      focusedErrorBorder: fieldBorder(palette.error, 2),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: palette.focus,
      selectionColor: palette.focus.withValues(alpha: .30),
      selectionHandleColor: palette.focus,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: buttonShape,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            minimumSize: appControlMinSize,
            shape: buttonShape,
            elevation: 2,
            shadowColor: palette.shadow,
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            disabledBackgroundColor: palette.disabledFill,
            disabledForegroundColor: palette.disabledInk,
          ).copyWith(
            elevation: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled) ? 0 : 2,
            ),
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? const BorderSide(color: Colors.white, width: 2)
                  : null,
            ),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            foregroundColor: palette.amberInk,
            backgroundColor: palette.selected,
            disabledForegroundColor: palette.disabledInk,
            disabledBackgroundColor: palette.disabledFill,
            minimumSize: appControlMinSize,
            shape: buttonShape,
          ).copyWith(
            overlayColor: buttonOverlay,
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? BorderSide(color: palette.border)
                  : states.contains(WidgetState.focused)
                  ? BorderSide(color: palette.focus, width: 2)
                  : BorderSide(color: palette.focus),
            ),
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.totalInk,
        disabledForegroundColor: palette.disabledInk,
        minimumSize: appControlMinSize,
        shape: buttonShape,
      ).copyWith(overlayColor: buttonOverlay),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: appControlMinSize,
        disabledForegroundColor: palette.disabledInk,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      showDragHandle: true,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      textColor: palette.ink,
      collapsedTextColor: palette.secondary,
      iconColor: palette.totalInk,
      collapsedIconColor: palette.secondary,
      shape: Border(top: BorderSide(color: palette.border)),
      collapsedShape: Border(top: BorderSide(color: palette.border)),
    ),
  );
}
