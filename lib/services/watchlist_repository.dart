import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../iptv_ingestion.dart';
import '../profile_storage.dart';
import 'content_rating_service.dart';
import 'firebase_vault_service.dart';
import 'media_taxonomy.dart';
import 'parental_control_service.dart';

enum WatchlistMediaFilter {
  all,
  movies,
  series,
  soap,
  shows,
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
  final String voteAverage;
  final List<String> genres;
  final String certification;

  const FloxWatchlistItem({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    required this.posterPath,
    required this.releaseYear,
    required this.addedAt,
    this.voteAverage = '',
    this.genres = const [],
    this.certification = '',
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

  FloxMediaCategory get mediaCategory => FloxMediaTaxonomy.classify(
        mediaType: normalizedMediaType,
        genreNames: genres,
        title: title,
      );

  int get numericYear => int.tryParse(releaseYear.trim()) ?? 0;

  String get resolvedPosterUrl {
    var trimmed = posterPath.trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    if (lower == 'null' ||
        lower == 'n/a' ||
        lower == 'na' ||
        lower == 'undefined' ||
        lower == 'none') {
      return '';
    }
    if (trimmed.contains(r'$1/')) {
      trimmed = trimmed.replaceFirst(RegExp(r'^file:///+'), '');
      trimmed = trimmed.replaceAll(RegExp(r'\$1/+'), '');
      if (trimmed.isEmpty) return '';
    }
    if (trimmed.startsWith('file://')) return '';
    if (trimmed.startsWith('//')) {
      trimmed = 'https:$trimmed';
    } else if (trimmed.startsWith('http://image.tmdb.org/')) {
      trimmed = 'https://${trimmed.substring(7)}';
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final parsed = Uri.tryParse(trimmed);
      if (parsed == null || parsed.host.isEmpty) return '';
      return trimmed.replaceFirst(
        RegExp(r'/t/p/w(?:92|154|185|300|342)/'),
        '/t/p/w500/',
      );
    }
    final cleanPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    if (cleanPath.startsWith('/t/p/')) {
      return 'https://image.tmdb.org$cleanPath';
    }
    return 'https://image.tmdb.org/t/p/w500$cleanPath';
  }

  FloxWatchlistItem copyWith({
    String? tmdbId,
    String? mediaType,
    String? title,
    String? posterPath,
    String? releaseYear,
    DateTime? addedAt,
    String? voteAverage,
    List<String>? genres,
    String? certification,
  }) {
    return FloxWatchlistItem(
      tmdbId: tmdbId ?? this.tmdbId,
      mediaType: mediaType ?? this.mediaType,
      title: title ?? this.title,
      posterPath: posterPath ?? this.posterPath,
      releaseYear: releaseYear ?? this.releaseYear,
      addedAt: addedAt ?? this.addedAt,
      voteAverage: voteAverage ?? this.voteAverage,
      genres: genres ?? this.genres,
      certification: certification ?? this.certification,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'tmdbId': tmdbId.trim(),
        'mediaType': normalizedMediaType,
        'title': title,
        'posterPath': posterPath,
        'releaseYear': releaseYear,
        'addedAt': addedAt.toUtc().toIso8601String(),
        if (voteAverage.isNotEmpty) 'voteAverage': voteAverage,
        if (genres.isNotEmpty) 'genres': genres,
        if (certification.isNotEmpty) 'certification': certification,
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
    final rawVote =
        (json['voteAverage'] ?? json['vote_average'] ?? '').toString().trim();
    final rawGenres = (json['genres'] is List)
        ? (json['genres'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .take(3)
            .toList()
        : const <String>[];
    final rawCert =
        (json['certification'] ?? json['maturity'] ?? '').toString().trim();

    return FloxWatchlistItem(
      tmdbId: rawId,
      mediaType: normalizeMediaType(rawType),
      title: rawTitle,
      posterPath: rawPoster,
      releaseYear: rawYear,
      addedAt: parsedAddedAt,
      voteAverage: rawVote,
      genres: rawGenres,
      certification: rawCert,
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
  int get moviesCount =>
      _items.where((i) => i.mediaCategory == FloxMediaCategory.movies).length;
  int get seriesCount =>
      _items.where((i) => i.mediaCategory == FloxMediaCategory.series).length;
  int get soapCount =>
      _items.where((i) => i.mediaCategory == FloxMediaCategory.soap).length;
  int get showsCount =>
      _items.where((i) => i.mediaCategory == FloxMediaCategory.shows).length;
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
          return item.mediaCategory == FloxMediaCategory.movies;
        case WatchlistMediaFilter.series:
          return item.mediaCategory == FloxMediaCategory.series;
        case WatchlistMediaFilter.soap:
          return item.mediaCategory == FloxMediaCategory.soap;
        case WatchlistMediaFilter.shows:
          return item.mediaCategory == FloxMediaCategory.shows;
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
      unawaited(backfillMissingMetadata(prefs: sp));
    } catch (e) {
      debugPrint('FloxWatchlistRepository.load warning: $e');
    }
  }

  bool _backfilling = false;

  /// Backfills missing poster, rating (`vote_average`), genres, and parental
  /// certification (`release_dates` / `content_ratings`) for saved items.
  Future<void> backfillMissingMetadata({SharedPreferences? prefs}) async {
    if (_backfilling || _items.isEmpty) return;
    _backfilling = true;
    try {
      final apiKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
      var anyUpdated = false;

      for (var i = 0; i < _items.length; i++) {
        final item = _items[i];
        final rawPosterTrim = item.posterPath.trim();
        final posterMissing = rawPosterTrim.isEmpty ||
            const {'null', 'n/a', 'na', 'undefined', 'none'}
                .contains(rawPosterTrim.toLowerCase()) ||
            rawPosterTrim.startsWith('file://');
        final needsBackfill = posterMissing ||
            item.voteAverage.trim().isEmpty ||
            item.genres.isEmpty ||
            item.certification.trim().isEmpty;
        if (!needsBackfill) continue;

        var poster = posterMissing ? '' : rawPosterTrim;
        var vote = item.voteAverage.trim();
        var genres = List<String>.from(item.genres);
        var cert = item.certification.trim();
        var year = item.releaseYear.trim();

        final rawId = item.tmdbId.trim();
        var numericId = FloxContentRatingService.extractNumericTmdbId(rawId);

        if (apiKey.isNotEmpty) {
          if (numericId == null && RegExp(r'^tt\d+$').hasMatch(rawId)) {
            try {
              final findReq = FloxIptvIngestionService.buildTmdbRequest(
                '/3/find/$rawId',
                queryParameters: const {'external_source': 'imdb_id'},
                apiKeyOrToken: apiKey,
              );
              final findRes = await FloxIptvIngestionService.resilientGet(
                findReq.uri.toString(),
                extraHeaders: findReq.headers,
                timeout: const Duration(seconds: 6),
              );
              if (findRes.statusCode == 200) {
                final fDec = jsonDecode(findRes.body);
                if (fDec is Map) {
                  final bucket = item.isSeries
                      ? fDec['tv_results']
                      : fDec['movie_results'];
                  if (bucket is List &&
                      bucket.isNotEmpty &&
                      bucket.first is Map) {
                    numericId = (bucket.first as Map)['id']?.toString();
                  }
                }
              }
            } catch (_) {}
          }

          if (numericId != null && numericId.isNotEmpty) {
            try {
              final endpoint =
                  item.isSeries ? '/3/tv/$numericId' : '/3/movie/$numericId';
              final append = item.isSeries ? 'content_ratings' : 'release_dates';
              final req = FloxIptvIngestionService.buildTmdbRequest(
                endpoint,
                queryParameters: {'append_to_response': append},
                apiKeyOrToken: apiKey,
              );
              final res = await FloxIptvIngestionService.resilientGet(
                req.uri.toString(),
                extraHeaders: req.headers,
                timeout: const Duration(seconds: 6),
              );
              if (res.statusCode == 200) {
                final dec = jsonDecode(res.body);
                if (dec is Map<String, dynamic>) {
                  if (poster.isEmpty) {
                    final p = (dec['poster_path'] ?? '').toString().trim();
                    if (p.isNotEmpty) poster = p;
                  }
                  if (vote.isEmpty) {
                    final v = dec['vote_average'];
                    if (v is num && v > 0) vote = v.toStringAsFixed(1);
                  }
                  if (genres.isEmpty && dec['genres'] is List) {
                    genres = (dec['genres'] as List)
                        .whereType<Map>()
                        .map((g) => (g['name'] ?? '').toString().trim())
                        .where((g) => g.isNotEmpty)
                        .take(2)
                        .toList();
                  }
                  if (cert.isEmpty) {
                    if (item.isSeries && dec['content_ratings'] is Map) {
                      cert = FloxContentRatingService.parseTvContentRatings(
                            Map<String, dynamic>.from(
                                dec['content_ratings'] as Map),
                          ) ??
                          '';
                    } else if (!item.isSeries && dec['release_dates'] is Map) {
                      cert = FloxContentRatingService.parseMovieReleaseDates(
                            Map<String, dynamic>.from(
                                dec['release_dates'] as Map),
                          ) ??
                          '';
                    }
                  }
                  if (year.isEmpty) {
                    final d = (dec['release_date'] ??
                            dec['first_air_date'] ??
                            '')
                        .toString()
                        .trim();
                    if (d.length >= 4) year = d.substring(0, 4);
                  }
                }
              }
            } catch (_) {}
          }
        }

        if ((poster.isEmpty || vote.isEmpty || genres.isEmpty) &&
            RegExp(r'^tt\d+$').hasMatch(rawId)) {
          try {
            final uri = Uri.https(
              'v3-cinemeta.strem.io',
              '/meta/${item.isSeries ? 'series' : 'movie'}/$rawId.json',
            );
            final res = await http.get(uri).timeout(const Duration(seconds: 5));
            if (res.statusCode == 200) {
              final dec = jsonDecode(res.body);
              final meta = dec is Map ? dec['meta'] : null;
              if (meta is Map) {
                if (poster.isEmpty) {
                  final p = (meta['poster'] ?? '').toString().trim();
                  if (p.isNotEmpty) poster = p;
                }
                if (vote.isEmpty) {
                  final r = (meta['imdbRating'] ?? '').toString().trim();
                  if (r.isNotEmpty) vote = r;
                }
                if (genres.isEmpty && meta['genres'] is List) {
                  genres = (meta['genres'] as List)
                      .map((e) => e.toString().trim())
                      .where((e) => e.isNotEmpty)
                      .take(2)
                      .toList();
                }
              }
            }
          } catch (_) {}
        }

        if (poster != item.posterPath ||
            vote != item.voteAverage ||
            genres.join(',') != item.genres.join(',') ||
            cert != item.certification ||
            year != item.releaseYear) {
          final currentIdx =
              _items.indexWhere((e) => e.uniqueKey == item.uniqueKey);
          if (currentIdx >= 0) {
            _items[currentIdx] = _items[currentIdx].copyWith(
              posterPath: poster,
              voteAverage: vote,
              genres: genres,
              certification: cert,
              releaseYear: year,
            );
            anyUpdated = true;
          }
        }
      }

      if (anyUpdated) {
        notifyListeners();
        await _persistToPrefs(prefs: prefs);
      }
    } catch (e) {
      debugPrint('FloxWatchlistRepository.backfillMissingMetadata warning: $e');
    } finally {
      _backfilling = false;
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
    if (_items.any((item) => item.resolvedPosterUrl.isEmpty)) {
      unawaited(backfillMissingMetadata(prefs: prefs));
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
