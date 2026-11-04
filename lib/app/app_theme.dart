import 'package:flutter/material.dart';

/// Shared SwineSense colors, gradients and shapes.
abstract final class SwineTokens {
  static const green = Color(0xFF58B52E);
  static const greenDark = Color(0xFF176929);
  static const pink = Color(0xFFF68D9E);
  static const text = Color(0xFF17492A);
  static const secondary = Color(0xFF4B6B55);
  static const muted = Color(0xFF6E8A76);
  static const border = Color(0xFFD5EBD9);
  static const card = Color(0xFFFFFFFF);
  static const cardRadius = 26.0;
  static const greenGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF7AD23A), green, greenDark],
  );
  static const cardGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFFAFEFA), Color(0xFFEAF7EC)],
  );
  static const shadow = BoxShadow(
    color: Color(0x421B5E2F),
    offset: Offset(0, 7),
    blurRadius: 14,
  );
}

class AppTheme {
  AppTheme._();
  static ThemeData get light => _buildTheme(Brightness.light);
  static ThemeData get dark => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final cs =
        ColorScheme.fromSeed(
          seedColor: SwineTokens.greenDark,
          brightness: brightness,
        ).copyWith(
          primary: dark ? const Color(0xFFA5EE7C) : SwineTokens.greenDark,
          secondary: SwineTokens.pink,
          surface: dark ? const Color(0xFF14251A) : Colors.white,
          onSurface: dark ? const Color(0xFFE4F4E6) : SwineTokens.text,
        );
    final base = ThemeData(brightness: brightness, fontFamily: 'Poppins');
    return ThemeData(
      colorScheme: cs,
      brightness: brightness,
      useMaterial3: true,
      fontFamily: 'Poppins',
      textTheme: base.textTheme.apply(
        bodyColor: cs.onSurface,
        displayColor: cs.onSurface,
      ),
      scaffoldBackgroundColor: cs.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Poppins',
          color: cs.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: dark ? const Color(0xFF203C29) : SwineTokens.card,
        surfaceTintColor: Colors.transparent,
        shadowColor: const Color(0x421B5E2F),
        elevation: 3,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: dark ? const Color(0xFF355B3D) : SwineTokens.border,
            width: 1,
          ),
          borderRadius: BorderRadius.circular(SwineTokens.cardRadius),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SwineTokens.greenDark,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: const StadiumBorder(),
          minimumSize: const Size(double.infinity, 50),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SwineTokens.greenDark,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: dark ? cs.primary : SwineTokens.greenDark,
          side: BorderSide(color: cs.primary),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: const StadiumBorder(),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)),
        filled: true,
        fillColor: dark ? const Color(0xFF203C29) : const Color(0xFFF7FCF7),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(
          color: dark ? const Color(0xFF355B3D) : SwineTokens.border,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        height: 70,
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: dark ? Colors.black26 : const Color(0x241B5E2F),
        indicatorColor: dark
            ? const Color(0xFF355B3D)
            : const Color(0xFFD5F3D8),
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected)
                ? cs.primary
                : cs.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Poppins',
            fontSize: 10,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? cs.primary
                : cs.onSurfaceVariant,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: dark ? const Color(0xFF355B3D) : SwineTokens.border,
        space: 1,
      ),
    );
  }
}
