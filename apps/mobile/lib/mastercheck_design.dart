import 'package:flutter/material.dart';

abstract final class MasterCheckDesign {
  static const paper = Color(0xfffff8ee);
  static const surface = Color(0xfffffdf8);
  static const ink = Color(0xff2b2925);
  static const muted = Color(0xff5e584f);
  static const line = Color(0xffeadccb);
  static const sage = Color(0xffe8eee1);
  static const green = Color(0xff365044);
  static const accent = Color(0xff984d45);
  static const accentPressed = Color(0xff7d3935);
  static const warm = Color(0xfff4e5d7);
  static const tint = Color(0xfffaefea);
  static const mutedAccent = Color(0xff783d37);

  static const logo = 'assets/approved/logo.png';
  static const room = 'assets/approved/room.jpg';
  static const clean = 'assets/approved/clean.jpg';
  static const maker = 'assets/approved/maker.jpg';

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(seedColor: accent).copyWith(
      primary: accent,
      onPrimary: Colors.white,
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: muted,
      outline: line,
      secondaryContainer: tint,
      onSecondaryContainer: mutedAccent,
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: line),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'MasterCheck Sans',
      scaffoldBackgroundColor: paper,
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: line),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: tint,
        height: 62,
        elevation: 0,
      ),
      dividerTheme: const DividerThemeData(color: line),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 46),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.pressed) ||
                    states.contains(WidgetState.hovered)
                ? accentPressed
                : null,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 46),
          foregroundColor: mutedAccent,
          side: const BorderSide(color: line),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: border,
        enabledBorder: border,
        disabledBorder: border,
        focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: accent, width: 1.5)),
      ),
    );
  }
}

class MasterCheckMark extends StatelessWidget {
  const MasterCheckMark({super.key, this.size = 33});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        MasterCheckDesign.logo,
        width: size,
        height: size,
        excludeFromSemantics: true,
      );
}
