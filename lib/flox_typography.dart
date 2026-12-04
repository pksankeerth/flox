import 'package:flutter/material.dart';

/// Standardized compact 10-foot Fire TV typography scale.
///
/// Scale (paired with global 0.68 TextScaler):
/// - Hero / Banner Titles (`heroTitle` / `heroTitleSize`): 24.0
/// - Screen / Page Headers (`pageHeader` / `screenTitleSize`): 18.0
/// - Section / Sub-Pane Headers (`sectionHeader` / `sectionHeaderSize`): 14.0
/// - Card Titles / Settings Rows (`cardTitle` / `bodyTitleSize`): 11.5
/// - Body Copy (`body`): 10.5
/// - Captions / Subtitles / Metadata (`caption` / `subtitleSize`): 9.5
/// - Eyebrow Labels / Badges / Pills (`badge` / `badgeSize`): 8.0
class FloxTypography {
  static const double heroTitle = 24.0;
  static const double pageHeader = 18.0;
  static const double sectionHeader = 14.0;
  static const double cardTitle = 11.5;
  static const double body = 10.5;
  static const double caption = 9.5;
  static const double badge = 8.0;

  // Backward-compatible aliases kept in sync for zero breakage across screens.
  static const double heroTitleSize = heroTitle;
  static const double screenTitleSize = pageHeader;
  static const double sectionHeaderSize = sectionHeader;
  static const double bodyTitleSize = cardTitle;
  static const double subtitleSize = caption;
  static const double badgeSize = badge;

  static TextTheme buildTextTheme() {
    return const TextTheme(
      displayLarge: TextStyle(
        fontSize: heroTitle,
        fontWeight: FontWeight.w900,
        color: Colors.white,
      ),
      displayMedium: TextStyle(
        fontSize: heroTitle,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
      displaySmall: TextStyle(
        fontSize: heroTitle,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
      headlineLarge: TextStyle(
        fontSize: pageHeader,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
      headlineMedium: TextStyle(
        fontSize: pageHeader,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
      headlineSmall: TextStyle(
        fontSize: pageHeader,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
      titleLarge: TextStyle(
        fontSize: sectionHeader,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
      titleMedium: TextStyle(
        fontSize: sectionHeader,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
      titleSmall: TextStyle(
        fontSize: cardTitle,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
      bodyLarge: TextStyle(
        fontSize: cardTitle,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
      bodyMedium: TextStyle(
        fontSize: body,
        fontWeight: FontWeight.w500,
        color: Colors.white,
      ),
      bodySmall: TextStyle(
        fontSize: caption,
        fontWeight: FontWeight.w500,
        color: Colors.white70,
      ),
      labelLarge: TextStyle(
        fontSize: cardTitle,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
      labelMedium: TextStyle(
        fontSize: caption,
        fontWeight: FontWeight.w700,
        color: Colors.white70,
      ),
      labelSmall: TextStyle(
        fontSize: badge,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.7,
        color: Colors.white70,
      ),
    );
  }
}
