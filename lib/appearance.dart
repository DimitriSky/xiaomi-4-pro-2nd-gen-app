import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The app surface and the optional motor controls are independent preferences.
enum Finish {
  dark('Dark glass', Icons.dark_mode_rounded),
  light('Light glass', Icons.light_mode_rounded),
  original('Original', Icons.layers_outlined);

  const Finish(this.label, this.icon);
  final String label;
  final IconData icon;
  bool get glass => this != original;
  bool get day => this == light;

  Color get base => switch (this) {
    light => const Color(0xffe5e0d7),
    dark => const Color(0xff101013),
    original => const Color(0xff101412),
  };
  Color get surface => switch (this) {
    light => const Color(0xfff7f4ee),
    dark => const Color(0xff242427),
    original => const Color(0xff1a201d),
  };
  Color get text => switch (this) {
    light => const Color(0xff241f18),
    dark => const Color(0xfff4f1ec),
    original => const Color(0xfff4f6f3),
  };
  Color get secondary => switch (this) {
    light => const Color(0xff60594f),
    dark => const Color(0xffbab6b0),
    original => const Color(0xffa7b0a9),
  };
  Color get accent => day ? const Color(0xff38680c) : const Color(0xffc6fa63);
  Color get blue => day ? const Color(0xff15568b) : const Color(0xffbcd6ff);
  Color get rule => switch (this) {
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
  ThemeData _build() {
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
