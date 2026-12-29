import 'package:flutter/material.dart';

/// Semantic color tone for status pills and badges.
enum CleanBadgeTone {
  approved,
  correction,
  pending,
  info,
  neutral,
  cf,
  mcf,
  aobs,
}

/// Centralized design tokens matching RIQMA-Pro's teal theme for Light & Dark modes.
class AppDesignTokens {
  AppDesignTokens._();

  /// Primary Renom brand teal.
  static const Color primaryTeal = Color(0xFF00897B);

  /// Deeper teal used in gradients and pressed states.
  static const Color primaryTealDark = Color(0xFF00695C);

  /// Login accent teal.
  static const Color accentTeal = Color(0xFF0BA1AC);

  /// Canvas background per theme brightness.
  static Color canvas(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF121212)
          : const Color(0xFFF8FAFC);

  /// Elevated card surface per theme brightness.
  static Color cardSurface(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF1E1E1E)
          : Colors.white;

  /// Subtle secondary container surface.
  static Color subtleSurface(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF262A33)
          : const Color(0xFFF1F5F9);

  /// Hairline 1px border color.
  static Color hairlineBorder(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.12)
          : const Color(0xFFE2E8F0);

  /// Primary high-contrast text color.
  static Color primaryText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFF8FAFC)
          : const Color(0xFF0F172A);

  /// Secondary muted text color.
  static Color mutedText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF94A3B8)
          : const Color(0xFF64748B);

  /// Primary interactive teal adjusted for dark mode legibility.
  static Color brandColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF26A69A)
          : primaryTeal;

  /// Existing mint-teal gradient AppBar decoration matching [DashboardScreen].
  static BoxDecoration? appBarDecoration(BuildContext context) {
    if (Theme.of(context).brightness == Brightness.dark) {
      return const BoxDecoration(
        color: Color(0xFF1E1E1E),
        border: Border(
          bottom: BorderSide(color: Color(0x1FFFFFFF), width: 1),
        ),
      );
    }
    return const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFFE0F7FA), Color(0xFFE8F5E9)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      border: Border(
        bottom: BorderSide(color: Color(0xFFCCFBF1), width: 1),
      ),
    );
  }

  /// Resolves foreground, background, and border colors for a semantic tone.
  static ({Color fg, Color bg, Color border}) badgeColors(
    BuildContext context,
    CleanBadgeTone tone,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    switch (tone) {
      case CleanBadgeTone.approved:
        return (
          fg: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
          bg: isDark
              ? const Color(0xFF10B981).withValues(alpha: 0.16)
              : const Color(0xFFECFDF5),
          border: isDark
              ? const Color(0xFF10B981).withValues(alpha: 0.35)
              : const Color(0xFFA7F3D0),
        );
      case CleanBadgeTone.correction:
      case CleanBadgeTone.cf:
        return (
          fg: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
          bg: isDark
              ? const Color(0xFFEF4444).withValues(alpha: 0.16)
              : const Color(0xFFFEF2F2),
          border: isDark
              ? const Color(0xFFEF4444).withValues(alpha: 0.35)
              : const Color(0xFFFECACA),
        );
      case CleanBadgeTone.pending:
        return (
          fg: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          bg: isDark
              ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
              : const Color(0xFFFFFBEB),
          border: isDark
              ? const Color(0xFFF59E0B).withValues(alpha: 0.35)
              : const Color(0xFFFDE68A),
        );
      case CleanBadgeTone.mcf:
        return (
          fg: isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
          bg: isDark
              ? const Color(0xFF2563EB).withValues(alpha: 0.18)
              : const Color(0xFFEFF6FF),
          border: isDark
              ? const Color(0xFF3B82F6).withValues(alpha: 0.40)
              : const Color(0xFFBFDBFE),
        );
      case CleanBadgeTone.info:
        return (
          fg: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
          bg: isDark
              ? const Color(0xFF0284C7).withValues(alpha: 0.16)
              : const Color(0xFFF0F9FF),
          border: isDark
              ? const Color(0xFF0284C7).withValues(alpha: 0.35)
              : const Color(0xFFBAE6FD),
        );
      case CleanBadgeTone.aobs:
        return (
          fg: isDark ? const Color(0xFFF8FAFC) : const Color(0xFF000000),
          bg: isDark
              ? const Color(0xFF0F172A)
              : const Color(0xFF000000).withValues(alpha: 0.08),
          border: isDark
              ? const Color(0xFF64748B)
              : const Color(0xFF111827),
        );
      case CleanBadgeTone.neutral:
        return (
          fg: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
          bg: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFF1F5F9),
          border: isDark
              ? Colors.white.withValues(alpha: 0.16)
              : const Color(0xFFE2E8F0),
        );
    }
  }
}
