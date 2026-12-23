import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'clay/skin.dart';
import 'controls/look.dart';
import 'controls/skin.dart';
import 'glass2/skin.dart';
import 'instrument/skin.dart';
import 'pocket/skin.dart';

/// Registry and picker order. Names are persisted, never enum ordinals.
/// Pair a day variant with its night entry to share one picker card.
enum Finish {
  night2('Glass v2', Icons.auto_awesome_rounded, GlassSkin()),
  day2(
    'Glass v2 day',
    Icons.wb_sunny_rounded,
    GlassSkin(day: true),
    night: night2,
  ),
  instrument('Instrument', Icons.speed_rounded, InstrumentSkin()),
  clay('Clay', Icons.bubble_chart_rounded, ClaySkin()),
  pocket('Pocket', Icons.videogame_asset_rounded, PocketSkin()),
  dark.legacy(
    'Dark glass',
    Icons.dark_mode_rounded,
    Palette(
      base: Color(0xff101013),
      surface: Color(0xff242427),
      text: Color(0xfff4f1ec),
      secondary: Color(0xffbab6b0),
      accent: Color(0xffc6fa63),
      rule: Color(0x20ffffff),
    ),
    card: 'Glass',
  ),
  light.legacy(
    'Light glass',
    Icons.light_mode_rounded,
    Palette(
      day: true,
      base: Color(0xffe5e0d7),
      surface: Color(0xfff7f4ee),
      text: Color(0xff241f18),
      secondary: Color(0xff60594f),
      accent: Color(0xff38680c),
      rule: Color(0x30605139),
    ),
    night: dark,
  ),
  original.legacy(
    'Original',
    Icons.layers_outlined,
    Palette(
      base: Color(0xff101412),
      surface: Color(0xff1a201d),
      text: Color(0xfff4f6f3),
      secondary: Color(0xffa7b0a9),
      accent: Color(0xffc6fa63),
      rule: Color(0xff303933),
    ),
  );

  const Finish(this.label, this.icon, Skin style, {this.night})
    : skin = style,
      _legacy = null,
      card = label;
  const Finish.legacy(
    this.label,
    this.icon,
    Palette colors, {
    this.night,
    String? card,
  }) : skin = null,
       _legacy = colors,
       card = card ?? label;

  final String label, card;
  final IconData icon;
  final Palette? _legacy;
  Palette get colors => skin?.colors ?? _legacy!;
  final Skin? skin;
  final Finish? night;
  String get thumbnail => 'assets/previews/$name.png';
  static final cards = values
      .where((f) => f.night == null)
      .toList(growable: false);
  static final legacyOptions = values
      .where((f) => !f.v2 || f.night == null)
      .toList(growable: false);
  Finish variant(bool daylight) => daylight
      ? values.firstWhere((f) => f.night == this, orElse: () => this)
      : this;
  bool get glass => this != original;
  bool get v2 => skin != null;
  bool get day => colors.day;
  Color get floor => colors.floor;
  Color get base => colors.base;
  Color get surface => colors.surface;
  Color get text => colors.text;
  Color get secondary => colors.secondary;
  Color get accent => colors.accent;
  Color get rule => colors.rule;
  Color get blue => day ? const Color(0xff15568b) : const Color(0xffbcd6ff);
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
  ThemeData _build() => v2 ? _controls(_material()) : _material();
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

  /// A fixed face can opt out of the weight and width axes used by Mona Sans.
  TextStyle lettering(
    double size, {
    double weight = 500,
    double width = 108,
    double spacing = 0,
    double? height,
    Color? color,
    bool tabular = false,
  }) {
    final family = skin?.controlsFont;
    if (family == null) {
      return mona(
        size,
        weight: weight,
        width: width,
        spacing: spacing,
        height: height,
        color: color,
        tabular: tabular,
      );
    }
    return TextStyle(
      fontFamily: family,
      fontSize: size,
      height: height ?? 1.15,
      color: color,
    );
  }

  /// Typography shared by finishes with latch controls.
  ThemeData _controls(ThemeData t) {
    TextStyle? face(TextStyle? s, double weight) => s?.merge(
      lettering(s.fontSize ?? 14, weight: weight, width: 104, color: s.color),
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
        titleTextStyle: lettering(21, weight: 560, width: 112, color: text),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: lettering(14, weight: 560),
        ),
      ),
      snackBarTheme: t.snackBarTheme.copyWith(
        contentTextStyle: lettering(14, color: base),
      ),
    );
  }
}

class Appearance extends InheritedWidget {
  const Appearance(this.finish, {this.assets, required super.child, super.key});
  final Finish finish;
  final ThemeAssets? assets;
  @override
  bool updateShouldNotify(Appearance old) =>
      finish != old.finish || assets != old.assets;
}

extension AppColors on BuildContext {
  ThemeAssets? get assets =>
      dependOnInheritedWidgetOfExactType<Appearance>()?.assets;

  Finish get finish =>
      dependOnInheritedWidgetOfExactType<Appearance>()?.finish ??
      Finish.original;
}
