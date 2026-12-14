import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../profile_storage.dart';
import 'content_rating_service.dart';
import 'firebase_vault_service.dart';
import 'parental_control_service.dart';

enum WatchlistMediaFilter {
  all,
  movies,
  tvShows,
}

enum WatchlistSortMode {
  recentlyAdded,
  titleAsc,
  releaseYear,
}

extension WatchlistSortModeLabel on WatchlistSortMode {
  String get label {
    switch (this) {
      case WatchlistSortMode.recentlyAdded:
        return 'Recently Added';
      case WatchlistSortMode.titleAsc:
        return 'Title (A–Z)';
      case WatchlistSortMode.releaseYear:
        return 'Release Year';
    }
  }

  WatchlistSortMode get next {
    switch (this) {
      case WatchlistSortMode.recentlyAdded:
        return WatchlistSortMode.titleAsc;
      case WatchlistSortMode.titleAsc:
        return WatchlistSortMode.releaseYear;
      case WatchlistSortMode.releaseYear:
        return WatchlistSortMode.recentlyAdded;
    }
  }
}

class FloxWatchlistItem {
  final String tmdbId;
  final String mediaType; // 'movie' or 'series'
  final String title;
  final String posterPath;
  final String releaseYear;
  final DateTime addedAt;

  const FloxWatchlistItem({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    required this.posterPath,
    required this.releaseYear,
    required this.addedAt,
  });

  static String normalizeMediaType(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'series' || lower == 'tv' || lower == 'show') {
      return 'series';
    }
    return 'movie';
  }

  String get normalizedMediaType => normalizeMediaType(mediaType);

  String get uniqueKey => '${normalizedMediaType}_${tmdbId.trim()}';

  bool get isSeries => normalizedMediaType == 'series';

  int get numericYear => int.tryParse(releaseYear.trim()) ?? 0;

  String get resolvedPosterUrl {
    final trimmed = posterPath.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final cleanPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return 'https://image.tmdb.org/t/p/w500$cleanPath';
  }

  FloxWatchlistItem copyWith({
    String? tmdbId,
    String? mediaType,
    String? title,
    String? posterPath,
    String? releaseYear,
    DateTime? addedAt,
  }) {
    return FloxWatchlistItem(
      tmdbId: tmdbId ?? this.tmdbId,
      mediaType: mediaType ?? this.mediaType,
      title: title ?? this.title,
      posterPath: posterPath ?? this.posterPath,
      releaseYear: releaseYear ?? this.releaseYear,
      addedAt: addedAt ?? this.addedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'tmdbId': tmdbId.trim(),
        'mediaType': normalizedMediaType,
        'title': title,
        'posterPath': posterPath,
        'releaseYear': releaseYear,
        'addedAt': addedAt.toUtc().toIso8601String(),
      };

  factory FloxWatchlistItem.fromJson(Map<String, dynamic> json) {
    final rawId = (json['tmdbId'] ?? json['id'] ?? '').toString().trim();
    final rawType =
        (json['mediaType'] ?? json['type'] ?? 'movie').toString().trim();
    final rawTitle = (json['title'] ?? json['name'] ?? '').toString().trim();
    final rawPoster =
        (json['posterPath'] ?? json['posterUrl'] ?? '').toString().trim();
    final rawYear =
        (json['releaseYear'] ?? json['year'] ?? '').toString().trim();
    final rawAddedAt = (json['addedAt'] ?? '').toString().trim();
    final parsedAddedAt = DateTime.tryParse(rawAddedAt)?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return FloxWatchlistItem(
      tmdbId: rawId,
      mediaType: normalizeMediaType(rawType),
      title: rawTitle,
      posterPath: rawPoster,
      releaseYear: rawYear,
      addedAt: parsedAddedAt,
    );
  }
}

class FloxWatchlistRepository extends ChangeNotifier {
  FloxWatchlistRepository._();
  static final FloxWatchlistRepository instance = FloxWatchlistRepository._();

  static const String prefsKey = 'flox_watchlist_items_v1';

  final List<FloxWatchlistItem> _items = <FloxWatchlistItem>[];
  bool _loaded = false;
  Future<void>? _loadingFuture;

  List<FloxWatchlistItem> get items => List<FloxWatchlistItem>.unmodifiable(_items);

  bool get isLoaded => _loaded;
  int get totalCount => _items.length;
  int get moviesCount => _items.where((i) => !i.isSeries).length;
  int get tvShowsCount => _items.where((i) => i.isSeries).length;

  bool contains(String tmdbId, String mediaType) {
    final key =
        '${FloxWatchlistItem.normalizeMediaType(mediaType)}_${tmdbId.trim()}';
    return _items.any((item) => item.uniqueKey == key);
  }

  List<FloxWatchlistItem> queryItems({
    WatchlistMediaFilter filter = WatchlistMediaFilter.all,
    WatchlistSortMode sort = WatchlistSortMode.recentlyAdded,
  }) {
    final filtered = _items.where((item) {
      if (!ParentalControlService.instance.isAdultUnlocked) {
        if (ParentalControlService.instance.isAdultLabel(item.title)) {
          return false;
        }
        final cachedCert = FloxContentRatingService.instance
            .getCachedSync(item.tmdbId, isTv: item.isSeries);
        if (cachedCert != null &&
            ParentalControlService.instance.isAdultLabel(cachedCert)) {
          return false;
        }
      }
      switch (filter) {
        case WatchlistMediaFilter.all:
          return true;
        case WatchlistMediaFilter.movies:
          return !item.isSeries;
        case WatchlistMediaFilter.tvShows:
          return item.isSeries;
      }
    }).toList();

    filtered.sort((a, b) {
      switch (sort) {
        case WatchlistSortMode.recentlyAdded:
          final cmp = b.addedAt.compareTo(a.addedAt);
          if (cmp != 0) return cmp;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case WatchlistSortMode.titleAsc:
          final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
          if (cmp != 0) return cmp;
          return b.addedAt.compareTo(a.addedAt);
        case WatchlistSortMode.releaseYear:
          final cmp = b.numericYear.compareTo(a.numericYear);
          if (cmp != 0) return cmp;
          return b.addedAt.compareTo(a.addedAt);
      }
    });

    return filtered;
  }

  Future<void> load({SharedPreferences? prefs}) {
    final inFlight = _loadingFuture;
    if (inFlight != null) return inFlight;
    final future = _loadInternal(prefs: prefs);
    _loadingFuture = future;
    return future.whenComplete(() {
      if (identical(_loadingFuture, future)) {
        _loadingFuture = null;
      }
    });
  }

  Future<void> _loadInternal({SharedPreferences? prefs}) async {
    try {
      final sp = prefs ?? await SharedPreferences.getInstance();
      final raw = sp.getString(prefsKey);
      _items.clear();
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _mergeInternal(decoded);
        }
      }
      _loaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('FloxWatchlistRepository.load warning: $e');
    }
  }

  Future<void> _persistToPrefs({SharedPreferences? prefs}) async {
    try {
      final sp = prefs ?? await SharedPreferences.getInstance();
      await sp.setString(prefsKey, jsonEncode(toJsonList()));
    } catch (e) {
      debugPrint('FloxWatchlistRepository._persistToPrefs warning: $e');
    }
  }

  void _triggerExternalSync({
    bool persistBackup = true,
    bool syncCloud = true,
  }) {
    if (persistBackup) {
      unawaited(FloxProfileStorage.writeConnectionsBackupSnapshot());
    }
    if (syncCloud) {
      FloxFirebaseVaultService.instance.scheduleBackgroundPush();
    }
  }

  Future<void> addItem(
    FloxWatchlistItem item, {
    SharedPreferences? prefs,
    bool persistBackup = true,
    bool syncCloud = true,
  }) async {
    if (item.tmdbId.trim().isEmpty) return;
    if (!_loaded) {
      await load(prefs: prefs);
    }
    final normalized = item.copyWith(
      tmdbId: item.tmdbId.trim(),
      mediaType: item.normalizedMediaType,
    );
    final idx = _items.indexWhere((e) => e.uniqueKey == normalized.uniqueKey);
    if (idx >= 0) {
      _items[idx] = normalized;
    } else {
      _items.insert(0, normalized);
    }
    _loaded = true;
    notifyListeners();
    await _persistToPrefs(prefs: prefs);
    _triggerExternalSync(persistBackup: persistBackup, syncCloud: syncCloud);
  }

  Future<FloxWatchlistItem?> removeItem(
    String tmdbId,
    String mediaType, {
    SharedPreferences? prefs,
    bool persistBackup = true,
    bool syncCloud = true,
  }) async {
    if (!_loaded) {
      await load(prefs: prefs);
    }
    final key =
        '${FloxWatchlistItem.normalizeMediaType(mediaType)}_${tmdbId.trim()}';
    final idx = _items.indexWhere((e) => e.uniqueKey == key);
    if (idx < 0) return null;
    final removed = _items.removeAt(idx);
    notifyListeners();
    await _persistToPrefs(prefs: prefs);
    _triggerExternalSync(persistBackup: persistBackup, syncCloud: syncCloud);
    return removed;
  }

  Future<bool> toggleItem(
    FloxWatchlistItem item, {
    SharedPreferences? prefs,
    bool persistBackup = true,
    bool syncCloud = true,
  }) async {
    if (!_loaded) {
      await load(prefs: prefs);
    }
    if (contains(item.tmdbId, item.mediaType)) {
      await removeItem(
        item.tmdbId,
        item.mediaType,
        prefs: prefs,
        persistBackup: persistBackup,
        syncCloud: syncCloud,
      );
      return false;
    }
    await addItem(
      item,
      prefs: prefs,
      persistBackup: persistBackup,
      syncCloud: syncCloud,
    );
    return true;
  }

  Future<void> restoreItem(
    FloxWatchlistItem item, {
    SharedPreferences? prefs,
    bool persistBackup = true,
    bool syncCloud = true,
  }) async {
    await addItem(
      item,
      prefs: prefs,
      persistBackup: persistBackup,
      syncCloud: syncCloud,
    );
  }

  Future<void> clearAll({
    SharedPreferences? prefs,
    bool notify = true,
  }) async {
    _items.clear();
    _loaded = true;
    await _persistToPrefs(prefs: prefs);
    if (notify) {
      notifyListeners();
    }
  }

  List<Map<String, dynamic>> toJsonList() =>
      _items.map((item) => item.toJson()).toList(growable: false);

  /// Merges incoming JSON items by `tmdbId + mediaType` without duplicates.
  Future<int> mergeFromJsonList(
    List<dynamic> rawList, {
    bool persist = true,
    SharedPreferences? prefs,
  }) async {
    final addedOrUpdated = _mergeInternal(rawList);
    _loaded = true;
    if (addedOrUpdated > 0) {
      notifyListeners();
      if (persist) {
        await _persistToPrefs(prefs: prefs);
      }
    }
    return addedOrUpdated;
  }

  int _mergeInternal(List<dynamic> rawList) {
    final byKey = <String, FloxWatchlistItem>{
      for (final item in _items) item.uniqueKey: item,
    };
    int changed = 0;

    for (final entry in rawList) {
      if (entry is! Map) continue;
      final parsed = FloxWatchlistItem.fromJson(
        Map<String, dynamic>.from(entry),
      );
      if (parsed.tmdbId.isEmpty) continue;

      final existing = byKey[parsed.uniqueKey];
      if (existing == null) {
        byKey[parsed.uniqueKey] = parsed;
        changed++;
      } else {
        final newerAddedAt = parsed.addedAt.isAfter(existing.addedAt)
            ? parsed.addedAt
            : existing.addedAt;
        final mergedPoster = existing.posterPath.isNotEmpty
            ? existing.posterPath
            : parsed.posterPath;
        final mergedYear = existing.releaseYear.isNotEmpty
            ? existing.releaseYear
            : parsed.releaseYear;
        final mergedTitle =
            existing.title.isNotEmpty ? existing.title : parsed.title;

        if (newerAddedAt != existing.addedAt ||
            mergedPoster != existing.posterPath ||
            mergedYear != existing.releaseYear ||
            mergedTitle != existing.title) {
          byKey[parsed.uniqueKey] = existing.copyWith(
            title: mergedTitle,
            posterPath: mergedPoster,
            releaseYear: mergedYear,
            addedAt: newerAddedAt,
          );
          changed++;
        }
      }
    }

    if (changed > 0) {
      _items
        ..clear()
        ..addAll(byKey.values);
      _items.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    }
    return changed;
  }
}
