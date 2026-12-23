import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'glass2/look.dart';

/// The app surface and the optional motor controls are independent preferences.
enum Finish {
  night2('Glass v2', Icons.auto_awesome_rounded),
  day2('Glass v2 day', Icons.wb_sunny_rounded),
  dark('Dark glass', Icons.dark_mode_rounded),
  light('Light glass', Icons.light_mode_rounded),
  original('Original', Icons.layers_outlined),
  instrument('Instrument', Icons.speed_rounded);

  const Finish(this.label, this.icon);
  final String label;
  final IconData icon;
  bool get glass => this != original;

  /// Built from the Glass v2 components, in glass or in metal.
  bool get v2 => this == night2 || this == day2 || steel;
  bool get steel => this == instrument;
  bool get day => this == light || this == day2 || steel;

  /// Where the Glass v2 page ends, behind the latch.
  Color get floor => steel
      ? const Color(0xffc3c0ba)
      : day
      ? const Color(0xffd2dbdd)
      : const Color(0xff0a1114);

  Color get base => switch (this) {
    instrument => const Color(0xffcac7c1),
    night2 => const Color(0xff070c0e),
    day2 => const Color(0xffe9eeed),
    light => const Color(0xffe5e0d7),
    dark => const Color(0xff101013),
    original => const Color(0xff101412),
  };
  Color get surface => switch (this) {
    instrument => const Color(0xffd8d5cf),
    night2 => const Color(0xff141c1f),
    day2 => const Color(0xfff6f9f8),
    light => const Color(0xfff7f4ee),
    dark => const Color(0xff242427),
    original => const Color(0xff1a201d),
  };
  Color get text => switch (this) {
    instrument => const Color(0xff161615),
    night2 => const Color(0xffedf4f5),
    day2 => const Color(0xff14211f),
    light => const Color(0xff241f18),
    dark => const Color(0xfff4f1ec),
    original => const Color(0xfff4f6f3),
  };
  Color get secondary => switch (this) {
    instrument => const Color(0xff403e39),
    night2 => const Color(0xff93a5ab),
    day2 => const Color(0xff4b5e63),
    light => const Color(0xff60594f),
    dark => const Color(0xffbab6b0),
    original => const Color(0xffa7b0a9),
  };
  Color get accent => switch (this) {
    instrument => const Color(0xff8a300a),
    night2 => const Color(0xffffb27c),
    day2 => const Color(0xffa93a0b),
    light => const Color(0xff38680c),
    _ => const Color(0xffc6fa63),
  };
  Color get blue => day ? const Color(0xff15568b) : const Color(0xffbcd6ff);
  Color get rule => switch (this) {
    instrument => const Color(0x38201d18),
    night2 => const Color(0x1fb9d6df),
    day2 => const Color(0x26304a52),
    light => const Color(0x30605139),
    dark => const Color(0x20ffffff),
    original => const Color(0xff303933),
  };
  Color get danger => day ? const Color(0xff952c0a) : const Color(0xffffc2a7);
  Color get errorFill =>
      day ? const Color(0xffffe5d7) : const Color(0xff3a2821);
  SystemUiOverlayStyle get overlay =>
      (day ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      );

  ThemeData get theme => _themes.putIfAbsent(this, _build);
  static final _themes = <Finish, ThemeData>{};
  ThemeData _build() => v2 ? _glass2(_material()) : _material();
  ThemeData _material() {
    final brightness = day ? Brightness.light : Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      primary: accent,
      onPrimary: base,
      surface: surface,
    );
    final field = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide.none,
    );
    final button = FilledButton.styleFrom(
      minimumSize: const Size(double.infinity, 64),
      textStyle: const TextStyle(
        fontFamily: 'Roboto',
        fontWeight: FontWeight.w700,
        fontSize: 18,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(21)),
    );
    final originalTheme = ThemeData(
      brightness: brightness,
      useMaterial3: true,
      scaffoldBackgroundColor: base,
      colorScheme: colors,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: field,
      ),
      filledButtonTheme: FilledButtonThemeData(style: button),
    );
    if (!glass) return originalTheme;
    final edge = BorderSide(
      color: day ? const Color(0x8cffffff) : const Color(0x30ffffff),
    );
    final outline = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(28),
      side: edge,
    );
    return originalTheme.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      colorScheme: colors.copyWith(
        onSurface: text,
        onSurfaceVariant: secondary,
        outline: secondary,
        error: danger,
      ),
      iconTheme: IconThemeData(color: text),
      textTheme: originalTheme.textTheme.apply(
        bodyColor: text,
        displayColor: text,
      ),
      dividerColor: rule,
      dividerTheme: DividerThemeData(color: rule),
      appBarTheme: AppBarThemeData(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: text,
        systemOverlayStyle: overlay,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: text,
          fontWeight: FontWeight.w700,
          fontSize: 22,
          letterSpacing: -.65,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: day ? const Color(0x73ffffff) : const Color(0x47000000),
        labelStyle: TextStyle(color: secondary),
        hintStyle: TextStyle(color: secondary),
        helperStyle: TextStyle(color: secondary),
        prefixIconColor: secondary,
        enabledBorder: field.copyWith(borderSide: edge),
        focusedBorder: field.copyWith(
          borderSide: BorderSide(color: accent, width: 1.35),
        ),
        errorBorder: field.copyWith(borderSide: BorderSide(color: danger)),
        focusedErrorBorder: field.copyWith(
          borderSide: BorderSide(color: danger),
        ),
        border: field,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          backgroundColor: day
              ? const Color(0x66ffffff)
              : const Color(0x10ffffff),
          side: edge,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface.withValues(alpha: .96),
        shape: outline,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface.withValues(alpha: .97),
        shape: outline,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: text,
        contentTextStyle: TextStyle(color: base),
        behavior: SnackBarBehavior.floating,
        shape: outline,
      ),
    );
  }

  /// The same component theme, set in the Glass v2 typeface.
  ThemeData _glass2(ThemeData t) {
    TextStyle? face(TextStyle? s, double weight) => s?.merge(
      mona(s.fontSize ?? 14, weight: weight, width: 104, color: s.color),
    );
    final type = t.textTheme;
    return t.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      textTheme: type.copyWith(
        bodyLarge: face(type.bodyLarge, 480),
        bodyMedium: face(type.bodyMedium, 450),
        bodySmall: face(type.bodySmall, 450),
        titleLarge: face(type.titleLarge, 580),
        titleMedium: face(type.titleMedium, 540),
        titleSmall: face(type.titleSmall, 540),
        labelLarge: face(type.labelLarge, 560),
        labelMedium: face(type.labelMedium, 500),
        headlineSmall: face(type.headlineSmall, 560),
      ),
      appBarTheme: t.appBarTheme.copyWith(
        titleTextStyle: mona(21, weight: 560, width: 112, color: text),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: mona(14, weight: 560),
        ),
      ),
      snackBarTheme: t.snackBarTheme.copyWith(
        contentTextStyle: mona(14, color: base),
      ),
    );
  }
}

class Appearance extends InheritedWidget {
  const Appearance(this.finish, {required super.child, super.key});
  final Finish finish;
  @override
  bool updateShouldNotify(Appearance old) => finish != old.finish;
}

extension AppColors on BuildContext {
  Finish get finish =>
      dependOnInheritedWidgetOfExactType<Appearance>()?.finish ??
      Finish.original;
}
