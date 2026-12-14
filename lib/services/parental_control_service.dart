import 'package:flutter/foundation.dart';
import '../profile_storage.dart';

/// Centralized Parental Control & Profile Access state and filtering service.
///
/// Enforces strict app-wide parental guidance whenever `isAdultUnlocked == false`:
/// - Profiles without a PIN always enter with `isAdultUnlocked = false`.
/// - Profiles with a PIN only unlock `isAdultUnlocked = true` after PIN entry.
/// - Switching profiles immediately resets `isAdultUnlocked` to match the
///   newly selected profile's authentication state.
class ParentalControlService {
  ParentalControlService._() {
    FloxProfileStorage.activeProfileNotifier.addListener(_onProfileChanged);
    _syncFromProfile(FloxProfileStorage.activeProfileNotifier.value);
  }

  static final ParentalControlService instance = ParentalControlService._();

  final ValueNotifier<bool> isAdultUnlockedNotifier = ValueNotifier<bool>(false);

  bool get isAdultUnlocked => isAdultUnlockedNotifier.value;

  /// Word-boundary adult/18+/XXX keyword matcher so legitimate names like
  /// `JioHotstar` are unaffected.
  static final RegExp adultKeywordRegex = RegExp(
    r'(?:\b18\+(?=$|[^a-zA-Z0-9])|\b(?:xxx|adult|erotic|porn|nsfw|playboy|hustler|brazzers|vivid|penthouse|redlight|dorcel|babestation|uncensored|softcore|hardcore)\b)',
    caseSensitive: false,
  );

  static final RegExp adultTagOrCertRegex = RegExp(
    r'(?:\b18\+(?=$|[^a-zA-Z0-9])|\b(?:xxx|adult|erotic|nc-17|nc17|porn|nsfw|x-rated)\b)',
    caseSensitive: false,
  );

  void _onProfileChanged() {
    _syncFromProfile(FloxProfileStorage.activeProfileNotifier.value);
  }

  void _syncFromProfile(FloxProfile? profile) {
    final nextUnlocked = _computeUnlocked(profile);
    if (isAdultUnlockedNotifier.value != nextUnlocked) {
      isAdultUnlockedNotifier.value = nextUnlocked;
    }
  }

  static bool _computeUnlocked(FloxProfile? profile) {
    if (profile == null) return false;
    if (profile.role == ProfileRole.kid) return false;
    if (!profile.hasPin) return false;
    return profile.isAdultUnlocked;
  }

  void syncFromProfile(FloxProfile? profile) => _syncFromProfile(profile);

  void setAdultUnlocked(bool unlocked) {
    final profile = FloxProfileStorage.activeProfileNotifier.value;
    final effective =
        (profile != null && profile.role != ProfileRole.kid && profile.hasPin)
            ? unlocked
            : false;
    if (isAdultUnlockedNotifier.value != effective) {
      isAdultUnlockedNotifier.value = effective;
    }
  }

  /// Returns true if a UI label, genre chip, dropdown item, or row title
  /// represents Adult / 18+ / Erotic / NC-17 content.
  bool isAdultLabel(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return adultTagOrCertRegex.hasMatch(trimmed) ||
        adultKeywordRegex.hasMatch(trimmed);
  }

  /// Returns true if an IPTV group-title, channel name, EPG title, or VOD title
  /// matches adult/18+/XXX keywords.
  bool isAdultIptvText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return adultKeywordRegex.hasMatch(trimmed);
  }

  /// Returns true if a raw TMDB JSON item should be hidden when
  /// `isAdultUnlocked == false`.
  bool isAdultTmdbItem(Map<String, dynamic> item) {
    if (item['adult'] == true) return true;
    final cert = (item['certification'] ?? item['rating'] ?? '').toString();
    if (cert.isNotEmpty && adultTagOrCertRegex.hasMatch(cert)) return true;

    final title = (item['title'] ??
            item['name'] ??
            item['original_title'] ??
            item['original_name'] ??
            '')
        .toString();
    if (adultKeywordRegex.hasMatch(title)) return true;

    final genreNames = item['genres'];
    if (genreNames is List) {
      for (final g in genreNames) {
        final gName = g is Map ? (g['name'] ?? '').toString() : g.toString();
        if (isAdultLabel(gName)) return true;
      }
    }
    final tags = item['tags'];
    if (tags is List) {
      for (final t in tags) {
        if (isAdultLabel(t.toString())) return true;
      }
    }
    return false;
  }

  /// Filters raw TMDB JSON result lists when `isAdultUnlocked == false`.
  List<Map<String, dynamic>> filterTmdbItems(List<Map<String, dynamic>> items) {
    if (isAdultUnlocked) return items;
    return items.where((item) => !isAdultTmdbItem(item)).toList();
  }

  /// Appends strict parental-safe TMDB query parameters when
  /// `isAdultUnlocked == false`.
  Map<String, String> enforceTmdbDiscoverParams(
    Map<String, String> params, {
    bool isDiscoverEndpoint = true,
  }) {
    final out = Map<String, String>.from(params);
    if (isAdultUnlocked) {
      return out;
    }
    out['include_adult'] = 'false';
    if (isDiscoverEndpoint) {
      out['certification_country'] = 'US';
      out['certification.lte'] = 'PG-13';
    }
    return out;
  }

  /// Checks whether playback should be blocked at `FloxPlayerScreen` entry.
  bool shouldBlockPlayback({
    bool isAdultFlag = false,
    String title = '',
    String group = '',
    String certification = '',
  }) {
    if (isAdultUnlocked) return false;
    if (isAdultFlag) return true;
    if (certification.isNotEmpty && adultTagOrCertRegex.hasMatch(certification)) {
      return true;
    }
    if (title.isNotEmpty && adultKeywordRegex.hasMatch(title)) return true;
    if (group.isNotEmpty && adultKeywordRegex.hasMatch(group)) return true;
    return false;
  }
}
