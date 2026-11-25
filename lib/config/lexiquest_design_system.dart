import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Production Design System Tokens for LexiQuest.
/// Fuses modern Glassmorphism, Precision Chronometer dial mechanics, 3D Keycap haptics,
/// and Neural Pedagogical Insights into a cohesive Flutter design contract.
abstract final class LQColors {
  // Obsidian & Deep Glass
  static const Color obsidianBackdrop = Color(0xFF070B18);
  static const Color obsidianDeep = Color(0xFF03060E);
  static const Color glassSurface = Color(0xFF0F172A);
  static const Color glassSurfaceElevated = Color(0xFF1E293B);
  static const Color glassBorder = Color(0x26FFFFFF); // 15% Specular White
  static const Color glassBorderBright = Color(
    0x40FFFFFF,
  ); // 25% Specular White

  // Neon & Vivid Accents
  static const Color electricCyan = Color(0xFF00F0FF);
  static const Color electricCyanGlow = Color(0x4000F0FF);
  static const Color vividIndigo = Color(0xFF4F46E5);
  static const Color indigoSurface = Color(0xFF1E1B4B);
  static const Color neonEmerald = Color(0xFF10B981);
  static const Color emeraldSurface = Color(0xFF022C22);
  static const Color emeraldDark = Color(0xFF064E3B);
  static const Color amberGold = Color(0xFFF59E0B);
  static const Color amberSurface = Color(0xFF451A03);
  static const Color amberDark = Color(0xFF78350F);
  static const Color coralRose = Color(0xFFF43F5E);
  static const Color roseSurface = Color(0xFF450A0A);
  static const Color roseDark = Color(0xFF881337);

  // Typography Inks
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);
  static const Color textOnAccent = Colors.white;

  // Gradients
  static const LinearGradient heroMesh = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1E1B4B), Color(0xFF312E81), Color(0xFF4F46E5)],
  );

  static const LinearGradient emeraldKeycap = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF34D399), Color(0xFF059669)],
  );

  static const LinearGradient cyanKeycap = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
  );

  static const LinearGradient indigoKeycap = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF818CF8), Color(0xFF4F46E5)],
  );

  static const LinearGradient roseKeycap = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFFB7185), Color(0xFFE11D48)],
  );
}

/// Corner Radii Scale
abstract final class LQRounds {
  static const double xs = 6.0;
  static const double sm = 10.0;
  static const double md = 14.0;
  static const double lg = 18.0;
  static const double xl = 24.0;
  static const double sheet = 28.0;
  static const double pill = 999.0;

  static const BorderRadius roundedXs = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius roundedSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius roundedMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius roundedLg = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius roundedXl = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius roundedSheet = BorderRadius.vertical(
    top: Radius.circular(sheet),
  );
  static const BorderRadius roundedPill = BorderRadius.all(
    Radius.circular(pill),
  );
}

/// Precise Typography Scale
abstract final class LQTypography {
  static const String fontFamily = 'NotoSansThai';

  static const TextStyle display = TextStyle(
    fontFamily: fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w900,
    color: LQColors.textPrimary,
    letterSpacing: -0.5,
    height: 1.2,
  );

  static const TextStyle headline = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w800,
    color: LQColors.textPrimary,
    letterSpacing: -0.3,
    height: 1.25,
  );

  static const TextStyle title = TextStyle(
    fontFamily: fontFamily,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: LQColors.textPrimary,
    height: 1.3,
  );

  static const TextStyle body = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: LQColors.textSecondary,
    height: 1.45,
  );

  static const TextStyle bodyEmphasis = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: LQColors.textPrimary,
    height: 1.4,
  );

  static const TextStyle label = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: LQColors.textSecondary,
    letterSpacing: 0.2,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w400,
    color: LQColors.textMuted,
    height: 1.3,
  );
}

/// Haptic Feedback Service
abstract final class LQHaptics {
  static void light() => HapticFeedback.lightImpact();
  static void medium() => HapticFeedback.mediumImpact();
  static void heavy() => HapticFeedback.heavyImpact();
  static void selection() => HapticFeedback.selectionClick();
  static void error() {
    HapticFeedback.heavyImpact();
    Future<void>.delayed(
      const Duration(milliseconds: 100),
      HapticFeedback.heavyImpact,
    );
  }
}
