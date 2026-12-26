import 'package:flutter/material.dart';
import '../profile_storage.dart';
import '../tv_focus.dart';

/// Centralized Parental Control & Profile Access state and filtering service.
///
/// Enforces strict app-wide parental guidance whenever `isAdultUnlocked == false`
/// or whenever the active profile defines `maxRating` or `blockedGenres`:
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

  FloxProfile? get _activeProfile =>
      FloxProfileStorage.activeProfileNotifier.value;

  /// Effective maximum content certification for the active profile.
  /// Returns `''` only when adult content is unlocked and the profile sets no
  /// explicit cap; otherwise defaults to `'PG'` for kid profiles and `'PG-13'`
  /// for locked/PIN-protected sessions.
  String get effectiveMaxRating {
    final profile = _activeProfile;
    final configured = profile?.maxRating.trim().toUpperCase() ?? '';
    if (configured.isNotEmpty && configured != 'UNRESTRICTED' && configured != 'NONE') {
      if (!isAdultUnlocked && _ratingRank(configured) > _ratingRank('UA16+')) {
        return 'PG-13';
      }
      if (profile?.role == ProfileRole.kid &&
          _ratingRank(configured) > _ratingRank('PG')) {
        return 'PG';
      }
      return configured;
    }
    if (profile?.role == ProfileRole.kid) return 'PG';
    if (!isAdultUnlocked) return 'PG-13';
    return '';
  }

  /// Normalized lowercase set of genre names blocked by the active profile.
  Set<String> get blockedGenres {
    final profile = _activeProfile;
    if (profile == null || profile.blockedGenres.isEmpty) return const {};
    return {
      for (final g in profile.blockedGenres)
        if (g.trim().isNotEmpty) g.trim().toLowerCase(),
    };
  }

  static const Map<String, List<int>> _movieGenreNameToTmdbIds = {
    'action': [28],
    'adventure': [12],
    'animation': [16],
    'comedy': [35],
    'crime': [80],
    'documentary': [99],
    'drama': [18],
    'family': [10751],
    'fantasy': [14],
    'history': [36],
    'horror': [27],
    'music': [10402],
    'mystery': [9648],
    'romance': [10749],
    'sci-fi': [878],
    'science fiction': [878],
    'thriller': [53],
    'war': [10752],
    'western': [37],
  };

  static const Map<String, List<int>> _tvGenreNameToTmdbIds = {
    'action': [10759],
    'adventure': [10759],
    'action & adventure': [10759],
    'animation': [16],
    'comedy': [35],
    'crime': [80],
    'documentary': [99],
    'drama': [18],
    'family': [10751],
    'kids': [10762],
    'mystery': [9648],
    'news': [10763],
    'reality': [10764],
    'sci-fi': [10765],
    'fantasy': [10765],
    'sci-fi & fantasy': [10765],
    'soap': [10766],
    'talk': [10767],
    'war': [10768],
    'war & politics': [10768],
    'western': [37],
    'horror': [9648],
    'thriller': [9648],
  };

  static const Map<int, String> _tmdbGenreIdToName = {
    28: 'action',
    12: 'adventure',
    16: 'animation',
    35: 'comedy',
    80: 'crime',
    99: 'documentary',
    18: 'drama',
    10751: 'family',
    14: 'fantasy',
    36: 'history',
    27: 'horror',
    10402: 'music',
    9648: 'mystery',
    10749: 'romance',
    878: 'sci-fi',
    53: 'thriller',
    10752: 'war',
    37: 'western',
    10759: 'action',
    10762: 'kids',
    10763: 'news',
    10764: 'reality',
    10765: 'sci-fi',
    10766: 'soap',
    10767: 'talk',
    10768: 'war',
  };

  List<int> blockedTmdbGenreIds({required bool isTv}) {
    final blocked = blockedGenres;
    if (blocked.isEmpty) return const [];
    final map = isTv ? _tvGenreNameToTmdbIds : _movieGenreNameToTmdbIds;
    final ids = <int>{};
    for (final name in blocked) {
      final mapped = map[name];
      if (mapped != null) ids.addAll(mapped);
    }
    return ids.toList(growable: false);
  }

  static int _ratingRank(String cert) {
    final norm = cert.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (norm.isEmpty || norm == 'NR' || norm == 'UNRATED') return 0;
    return switch (norm) {
      'G' || 'TV-G' || 'TVG' || 'U' || 'ALL' => 1,
      'TV-Y' || 'TVY' || 'TV-Y7' || 'TVY7' || 'TV-Y7-FV' || 'TVY7FV' => 2,
      'PG' || 'TV-PG' || 'TVPG' || 'UA7+' || 'U/A7+' || '7+' => 3,
      'PG-13' ||
      'PG13' ||
      'TV-14' ||
      'TV14' ||
      'UA' ||
      'U/A' ||
      'UA13+' ||
      'U/A13+' ||
      '13+' ||
      '12A' ||
      '12' =>
        4,
      'UA16+' || 'U/A16+' || '15' || '16+' => 5,
      'R' || 'TV-MA' || 'TVMA' || 'MA' => 6,
      'NC-17' ||
      'NC17' ||
      'A' ||
      '18+' ||
      'X' ||
      'X-RATED' ||
      'XXX' ||
      'ADULT' =>
        7,
      _ => 0,
    };
  }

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
    if (!profile.hasPin) return true;
    return profile.isAdultUnlocked;
  }

  void syncFromProfile(FloxProfile? profile) => _syncFromProfile(profile);

  void setAdultUnlocked(bool unlocked) {
    final profile = FloxProfileStorage.activeProfileNotifier.value;
    final effective = profile == null || profile.role == ProfileRole.kid
        ? false
        : (!profile.hasPin ? true : unlocked);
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

  /// Whether the active profile is a Kid profile (adult genres are hidden
  /// completely rather than shown with a PIN padlock).
  bool get isKidProfile => _activeProfile?.role == ProfileRole.kid;

  /// Returns true if a genre name is explicitly listed in the active
  /// profile's `blockedGenres` (independent of PIN-lock state).
  bool isProfileBlockedGenre(String genreName) {
    final trimmed = genreName.trim();
    if (trimmed.isEmpty) return false;
    final blocked = blockedGenres;
    if (blocked.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    for (final b in blocked) {
      if (lower == b || lower.contains(b)) return true;
    }
    return false;
  }

  /// Returns true if a genre should appear with a padlock icon and prompt for
  /// PIN before selection (non-Kid, locked session, adult/erotic genre).
  bool isGenreLockedByPin(String genreName) {
    if (isKidProfile) return false;
    return !isAdultUnlocked && isAdultLabel(genreName);
  }

  /// Returns true if a genre name is blocked by the active profile's
  /// `blockedGenres` list (or is an adult genre while locked).
  bool isGenreBlocked(String genreName) {
    final trimmed = genreName.trim();
    if (trimmed.isEmpty) return false;
    if (!isAdultUnlocked && isAdultLabel(trimmed)) return true;
    return isProfileBlockedGenre(trimmed);
  }

  /// Returns true if a maturity rating / certification exceeds the active
  /// profile's `effectiveMaxRating`.
  bool isRatingBlocked(String ratingOrCert) {
    final maxR = effectiveMaxRating;
    if (maxR.isEmpty) return false;
    final trimmed = ratingOrCert.trim();
    if (trimmed.isEmpty) return false;
    if (!isAdultUnlocked && adultTagOrCertRegex.hasMatch(trimmed)) return true;
    final itemRank = _ratingRank(trimmed);
    final maxRank = _ratingRank(maxR);
    if (itemRank == 0 || maxRank == 0) return false;
    return itemRank > maxRank;
  }

  /// Unified profile filter for Cinemeta, Home, Discover, and OTT Hub items.
  bool shouldHideItem({
    bool isAdult = false,
    String title = '',
    String rating = '',
    Iterable<String> genres = const [],
  }) {
    if (!isAdultUnlocked) {
      if (isAdult) return true;
      if (title.isNotEmpty && adultKeywordRegex.hasMatch(title)) return true;
    }
    if (rating.isNotEmpty && isRatingBlocked(rating)) return true;
    for (final g in genres) {
      if (isGenreBlocked(g)) return true;
    }
    return false;
  }

  /// Returns true if an IPTV group-title, channel name, EPG title, or VOD title
  /// matches adult/18+/XXX keywords.
  bool isAdultIptvText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    return adultKeywordRegex.hasMatch(trimmed);
  }

  /// Returns true if a raw TMDB JSON item should be hidden under the active
  /// profile's PIN unlock state, `maxRating`, and `blockedGenres`.
  bool isAdultTmdbItem(Map<String, dynamic> item) {
    if (!isAdultUnlocked && item['adult'] == true) return true;
    final cert = (item['certification'] ?? item['maturity'] ?? '').toString();
    if (cert.isNotEmpty && isRatingBlocked(cert)) return true;

    final title = (item['title'] ??
            item['name'] ??
            item['original_title'] ??
            item['original_name'] ??
            '')
        .toString();
    if (!isAdultUnlocked && adultKeywordRegex.hasMatch(title)) return true;

    final genreNames = item['genres'];
    if (genreNames is List) {
      for (final g in genreNames) {
        final gName = g is Map ? (g['name'] ?? '').toString() : g.toString();
        if (isGenreBlocked(gName)) return true;
      }
    }
    final genreIds = item['genre_ids'];
    if (genreIds is List && blockedGenres.isNotEmpty) {
      for (final gid in genreIds) {
        final idInt = gid is int ? gid : int.tryParse(gid.toString());
        final gName = idInt != null ? _tmdbGenreIdToName[idInt] : null;
        if (gName != null && isGenreBlocked(gName)) return true;
      }
    }
    final tags = item['tags'];
    if (tags is List) {
      for (final t in tags) {
        if (!isAdultUnlocked && isAdultLabel(t.toString())) return true;
      }
    }
    return false;
  }

  /// Filters raw TMDB JSON result lists against the active profile rules.
  List<Map<String, dynamic>> filterTmdbItems(List<Map<String, dynamic>> items) {
    if (isAdultUnlocked &&
        blockedGenres.isEmpty &&
        effectiveMaxRating.isEmpty) {
      return items;
    }
    return items.where((item) => !isAdultTmdbItem(item)).toList();
  }

  /// Appends strict parental-safe TMDB query parameters (`include_adult`,
  /// `certification.lte`, and `without_genres`) based on active profile rules.
  Map<String, String> enforceTmdbDiscoverParams(
    Map<String, String> params, {
    bool isDiscoverEndpoint = true,
    bool isTv = false,
  }) {
    final out = Map<String, String>.from(params);
    if (!isAdultUnlocked) {
      out['include_adult'] = 'false';
    }
    if (isDiscoverEndpoint) {
      final maxR = effectiveMaxRating;
      if (maxR.isNotEmpty) {
        final normMax = maxR.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
        final tmdbCertLte = switch (normMax) {
          'G' || 'U' || 'TV-G' || 'TVG' => 'G',
          'TV-Y' || 'TVY' || 'TV-Y7' || 'TVY7' || 'TV-Y7-FV' || 'TVY7FV' =>
            isTv ? 'TV-Y7' : 'G',
          'PG' || 'TV-PG' || 'TVPG' || 'UA7+' || 'U/A7+' => 'PG',
          'PG-13' || 'PG13' || 'TV-14' || 'TV14' || 'UA13+' || 'U/A13+' =>
            'PG-13',
          'UA16+' || 'U/A16+' => isTv ? 'TV-14' : 'PG-13',
          'R' || 'TV-MA' || 'TVMA' => 'R',
          'NC-17' || 'NC17' || 'A' || '18+' => 'NC-17',
          'NR' || 'UNRATED' || 'NOTRATED' => '',
          _ => maxR,
        };
        if (tmdbCertLte.isNotEmpty) {
          final existing = out['certification.lte'];
          if (existing == null ||
              existing.isEmpty ||
              _ratingRank(tmdbCertLte) < _ratingRank(existing)) {
            out['certification_country'] = 'US';
            out['certification.lte'] = tmdbCertLte;
          }
        }
      }
      final blockedIds = blockedTmdbGenreIds(isTv: isTv);
      if (blockedIds.isNotEmpty) {
        final existing = (out['without_genres'] ?? '')
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet();
        for (final id in blockedIds) {
          existing.add('$id');
        }
        out['without_genres'] = existing.join(',');
      }
    }
    return out;
  }

  /// Checks whether playback should be blocked at `FloxPlayerScreen` entry.
  bool shouldBlockPlayback({
    bool isAdultFlag = false,
    String title = '',
    String group = '',
    String certification = '',
    Iterable<String> genres = const [],
  }) {
    if (!isAdultUnlocked) {
      if (isAdultFlag) return true;
      if (title.isNotEmpty && adultKeywordRegex.hasMatch(title)) return true;
      if (group.isNotEmpty && adultKeywordRegex.hasMatch(group)) return true;
    }
    if (certification.isNotEmpty && isRatingBlocked(certification)) return true;
    for (final g in genres) {
      if (isGenreBlocked(g)) return true;
    }
    return false;
  }

  /// Checks parental access for a title/category and prompts the D-pad 4-digit
  /// PIN modal if locked. Returns `true` if allowed to proceed.
  Future<bool> ensureParentalAccess(
    BuildContext context, {
    bool isAdultFlag = false,
    String title = '',
    String group = '',
    String certification = '',
    Iterable<String> genres = const [],
  }) async {
    if (!shouldBlockPlayback(
      isAdultFlag: isAdultFlag,
      title: title,
      group: group,
      certification: certification,
      genres: genres,
    )) {
      return true;
    }
    final profile = _activeProfile;
    if (isKidProfile) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Blocked by Kid profile maturity limit.'),
          ),
        );
      }
      return false;
    }
    if (profile == null || !profile.hasPin) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Blocked by Parental Controls. Set a 4-digit PIN in Settings > Profiles.',
            ),
          ),
        );
      }
      return false;
    }
    final entered = await showParentalPinModal(
      context,
      title: 'Parental Control PIN',
      subtitle: 'Enter 4-digit PIN to access restricted content',
      verifyAgainstProfile: profile,
    );
    if (entered != null) {
      setAdultUnlocked(true);
      return true;
    }
    return false;
  }

  /// D-pad-friendly 4-digit numeric keypad modal (top-first `#00D4FF` focus).
  static Future<String?> showParentalPinModal(
    BuildContext context, {
    String title = 'Parental Control PIN',
    String? subtitle,
    FloxProfile? verifyAgainstProfile,
  }) {
    return showFloxDialogWithFocusRestore<String>(
      context: context,
      builder: (ctx) => _ParentalPinKeypadDialog(
        title: title,
        subtitle: subtitle,
        verifyAgainstProfile: verifyAgainstProfile,
      ),
    );
  }
}

class _ParentalPinKeypadDialog extends StatefulWidget {
  final String title;
  final String? subtitle;
  final FloxProfile? verifyAgainstProfile;

  const _ParentalPinKeypadDialog({
    required this.title,
    this.subtitle,
    this.verifyAgainstProfile,
  });

  @override
  State<_ParentalPinKeypadDialog> createState() =>
      _ParentalPinKeypadDialogState();
}

class _ParentalPinKeypadDialogState extends State<_ParentalPinKeypadDialog> {
  String _pin = '';
  String? _error;
  final FocusNode _firstKeyFocus = FocusNode(debugLabel: 'pin_key_1');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      safeRequestFocus(_firstKeyFocus, isMounted: () => mounted);
    });
  }

  @override
  void dispose() {
    _firstKeyFocus.dispose();
    super.dispose();
  }

  void _onDigit(String d) {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length == 4) {
      final profile = widget.verifyAgainstProfile;
      if (profile == null ||
          FloxProfileStorage.verifyProfilePin(profile, _pin)) {
        Navigator.of(context).pop(_pin);
      } else {
        setState(() {
          _pin = '';
          _error = 'Incorrect PIN. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const keys = [
      '1', '2', '3',
      '4', '5', '6',
      '7', '8', '9',
      'CLR', '0', 'DEL',
    ];
    return AlertDialog(
      backgroundColor: const Color(0xFF0E131F),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFF00D4FF), width: 1.5),
      ),
      title: Text(
        widget.title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.subtitle != null) ...[
                Text(
                  widget.subtitle!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(4, (i) {
                  final filled = i < _pin.length;
                  return Container(
                    width: 38,
                    height: 44,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF141B2D),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: filled ? kFloxTvAccent : Colors.white24,
                        width: filled ? 2.0 : 1.0,
                      ),
                    ),
                    child: Text(
                      filled ? '●' : '',
                      style: const TextStyle(
                        color: kFloxTvAccent,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  );
                }),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFF87171),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: keys.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.8,
                ),
                itemBuilder: (_, idx) {
                  final label = keys[idx];
                  return FocusTraversalOrder(
                    order: NumericFocusOrder(idx.toDouble()),
                    child: FloxTvFocusable(
                      focusNode: idx == 0 ? _firstKeyFocus : null,
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        if (label == 'CLR') {
                          setState(() {
                            _pin = '';
                            _error = null;
                          });
                        } else if (label == 'DEL') {
                          if (_pin.isNotEmpty) {
                            setState(() {
                              _pin = _pin.substring(0, _pin.length - 1);
                              _error = null;
                            });
                          }
                        } else {
                          _onDigit(label);
                        }
                      },
                      builder: (_, focused) => Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: focused
                              ? kFloxTvFocusFill
                              : const Color(0xFF141B2D),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: focused ? kFloxTvAccent : Colors.white12,
                            width: focused ? 2.5 : 1.0,
                          ),
                          boxShadow:
                              focused ? kFloxTvDoubleRingShadows : null,
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: focused ? kFloxTvInvertedText : Colors.white,
                            fontSize: label.length > 1 ? 12 : 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              FocusTraversalOrder(
                order: const NumericFocusOrder(99),
                child: FloxTvFocusable(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => Navigator.of(context).pop(null),
                  builder: (_, focused) => Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: focused
                          ? kFloxTvFocusFill
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: focused ? kFloxTvAccent : Colors.white24,
                        width: focused ? 2.5 : 1.0,
                      ),
                      boxShadow: focused ? kFloxTvDoubleRingShadows : null,
                    ),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: focused ? kFloxTvInvertedText : Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
