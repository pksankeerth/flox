import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        ValueNotifier,
        compute,
        debugPrint,
        defaultTargetPlatform,
        kIsWeb;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';
import 'iptv_ingestion.dart';
import 'profile_storage.dart';
import 'services/media_taxonomy.dart';
import 'services/parental_control_service.dart';
import 'services/sports_channel_matcher.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';

class FloxGroupCount {
  final String name;
  final int count;
  final bool isPinned;

  const FloxGroupCount({
    required this.name,
    required this.count,
    this.isPinned = false,
  });
}

class FloxEpgProgram {
  final String channelId;
  final String title;
  final String description;
  final DateTime startUtc;
  final DateTime stopUtc;

  const FloxEpgProgram({
    required this.channelId,
    required this.title,
    required this.description,
    required this.startUtc,
    required this.stopUtc,
  });

  DateTime get startAdjusted =>
      startUtc.add(Duration(minutes: (FloxExtendedSettingsStore.iptvEpgTimeOffsetHours * 60).round()));

  DateTime get stopAdjusted =>
      stopUtc.add(Duration(minutes: (FloxExtendedSettingsStore.iptvEpgTimeOffsetHours * 60).round()));

  double progressAt(DateTime nowUtc) {
    final total = stopUtc.difference(startUtc).inMilliseconds;
    if (total <= 0) return 0.0;
    final elapsed = nowUtc.difference(startUtc).inMilliseconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  String formattedStart() {
    final d = startAdjusted.toLocal();
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String formattedRange() {
    final s = startAdjusted.toLocal();
    final e = stopAdjusted.toLocal();
    final ss = '${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')}';
    final es = '${e.hour.toString().padLeft(2, '0')}:${e.minute.toString().padLeft(2, '0')}';
    return '$ss - $es';
  }
}

class FloxVodItem {
  final String id;
  final String kind; // 'movie' | 'series'
  final String name;
  final String categoryId;
  final String group;
  final String sourceName;
  final String posterUrl;
  final String backdropUrl;
  final String streamUrl;
  final String containerExt;
  final String rating;
  final String releaseDate;
  final String duration;
  final String genre;
  final String plot;
  final int addedTs;
  final String xtreamBaseUrl;
  final String xtreamUsername;
  final String xtreamPassword;
  final String xtreamStreamId;
  final String xtreamSeriesId;
  final String customHeader;
  final String tmdbId;
  final String mediaClass; // 'Movies' | 'Series' | 'Soap' | 'Shows'
  final bool isHidden;

  const FloxVodItem({
    required this.id,
    required this.kind,
    required this.name,
    this.categoryId = '',
    this.group = 'All',
    this.sourceName = 'FLOX',
    this.posterUrl = '',
    this.backdropUrl = '',
    this.streamUrl = '',
    this.containerExt = 'mp4',
    this.rating = '',
    this.releaseDate = '',
    this.duration = '',
    this.genre = '',
    this.plot = '',
    this.addedTs = 0,
    this.xtreamBaseUrl = '',
    this.xtreamUsername = '',
    this.xtreamPassword = '',
    this.xtreamStreamId = '',
    this.xtreamSeriesId = '',
    this.customHeader = '',
    this.tmdbId = '',
    this.mediaClass = '',
    this.isHidden = false,
  });

  bool get isSeries => kind == 'series';

  factory FloxVodItem.fromDb(Map<String, Object?> row, String kind) {
    return FloxVodItem(
      id: (row['id'] ?? '').toString(),
      kind: kind,
      name: (row['name'] ?? '').toString(),
      categoryId: (row['category_id'] ?? '').toString(),
      group: (row['group_name'] ?? 'VOD').toString(),
      sourceName: (row['source_name'] ?? 'FLOX').toString(),
      posterUrl: (row['poster'] ?? '').toString(),
      backdropUrl: (row['backdrop'] ?? '').toString(),
      streamUrl: (row['stream_url'] ?? '').toString(),
      containerExt: (row['container_ext'] ?? 'mp4').toString(),
      rating: (row['rating'] ?? '').toString(),
      releaseDate: (row['release_date'] ?? '').toString(),
      duration: (row['duration'] ?? '').toString(),
      genre: (row['genre'] ?? '').toString(),
      plot: (row['plot'] ?? '').toString(),
      addedTs: (row['added_ts'] as num?)?.toInt() ?? 0,
      xtreamBaseUrl: (row['xtream_base_url'] ?? '').toString(),
      xtreamUsername: (row['xtream_user'] ?? '').toString(),
      xtreamPassword: (row['xtream_pass'] ?? '').toString(),
      xtreamStreamId: (row['xtream_stream_id'] ?? '').toString(),
      xtreamSeriesId: (row['xtream_series_id'] ?? '').toString(),
      customHeader: (row['custom_header'] ?? '').toString(),
      tmdbId: (row['tmdb_id'] ?? '').toString(),
      mediaClass: (row['media_class'] ?? '').toString(),
      isHidden: ((row['is_hidden'] as num?)?.toInt() ?? 0) == 1,
    );
  }
}

class FloxVodEpisode {
  final String id;
  final int seasonNumber;
  final int episodeNumber;
  final String title;
  final String plot;
  final String duration;
  final String stillUrl;
  final String streamUrl;
  final String containerExt;

  const FloxVodEpisode({
    required this.id,
    required this.seasonNumber,
    required this.episodeNumber,
    required this.title,
    this.plot = '',
    this.duration = '',
    this.stillUrl = '',
    required this.streamUrl,
    this.containerExt = 'mp4',
  });

  String get formattedCode =>
      'S${seasonNumber.toString().padLeft(2, '0')}E${episodeNumber.toString().padLeft(2, '0')}';
}

class FloxVodSeason {
  final int seasonNumber;
  final String title;
  final List<FloxVodEpisode> episodes;

  const FloxVodSeason({
    required this.seasonNumber,
    required this.title,
    required this.episodes,
  });
}

class FloxVodSeriesDetails {
  final FloxVodItem series;
  final String plot;
  final String genre;
  final String releaseDate;
  final String rating;
  final String backdropUrl;
  final List<FloxVodSeason> seasons;

  const FloxVodSeriesDetails({
    required this.series,
    required this.plot,
    required this.genre,
    required this.releaseDate,
    required this.rating,
    required this.backdropUrl,
    required this.seasons,
  });

  int get totalEpisodes =>
      seasons.fold<int>(0, (sum, s) => sum + s.episodes.length);
}

class FloxWatchHistoryItem {
  final String itemId;
  final String kind;
  final String title;
  final String subtitle;
  final String poster;
  final String streamUrl;
  final String parentId;
  final int seasonNum;
  final int episodeNum;
  final int positionMs;
  final int durationMs;
  final bool watched;
  final int updatedAt;

  const FloxWatchHistoryItem({
    required this.itemId,
    required this.kind,
    required this.title,
    this.subtitle = '',
    this.poster = '',
    this.streamUrl = '',
    this.parentId = '',
    this.seasonNum = 0,
    this.episodeNum = 0,
    required this.positionMs,
    required this.durationMs,
    required this.watched,
    required this.updatedAt,
  });

  double get progress =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;

  factory FloxWatchHistoryItem.fromMap(Map<String, Object?> m) {
    return FloxWatchHistoryItem(
      itemId: (m['item_id'] ?? '').toString(),
      kind: (m['kind'] ?? 'vod').toString(),
      title: (m['title'] ?? '').toString(),
      subtitle: (m['subtitle'] ?? '').toString(),
      poster: (m['poster'] ?? '').toString(),
      streamUrl: (m['stream_url'] ?? '').toString(),
      parentId: (m['parent_id'] ?? '').toString(),
      seasonNum: (m['season_num'] as num?)?.toInt() ?? 0,
      episodeNum: (m['episode_num'] as num?)?.toInt() ?? 0,
      positionMs: (m['position_ms'] as num?)?.toInt() ?? 0,
      durationMs: (m['duration_ms'] as num?)?.toInt() ?? 0,
      watched: ((m['watched'] as num?)?.toInt() ?? 0) == 1,
      updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Computes normalized Sports region tag (`US`, `UK`, `IN`, `CA`, `AU`, `GLOBAL`)
/// and sports league tokens (`SPORTS,NFL,NBA,CRICKET,TENNIS,FOOTBALL,MOTORSPORT`)
/// inside the isolate so SQLite sports filtering is instant.
({String regionTag, String sportsTags}) computeSportsClassification(
  String name,
  String group,
) {
  final upper = '${group.trim()} ${name.trim()}'.toUpperCase();
  final lower = upper.toLowerCase();

  String region = 'GLOBAL';
  if (RegExp(r'(^|[\s\|\[:\-/])(US|USA|U\.S\.)($|[\s\|\]:\-/])').hasMatch(upper) ||
      lower.contains('united states') ||
      lower.contains('nfl ') ||
      lower.contains('nba ') ||
      lower.contains('espn') ||
      lower.contains('fox sports') ||
      lower.contains('fs1') ||
      lower.contains('fs2') ||
      lower.contains('nbc sports') ||
      lower.contains('cbs sports')) {
    region = 'US';
  } else if (RegExp(r'(^|[\s\|\[:\-/])(UK|GB|GBR|ENG)($|[\s\|\]:\-/])')
          .hasMatch(upper) ||
      lower.contains('sky sports') ||
      lower.contains('tnt sports') ||
      lower.contains('bt sport') ||
      lower.contains('premier sports')) {
    region = 'UK';
  } else if (RegExp(r'(^|[\s\|\[:\-/])(IN|IND|INDIA)($|[\s\|\]:\-/])')
          .hasMatch(upper) ||
      lower.contains('star sports') ||
      lower.contains('sony ten') ||
      lower.contains('willow') ||
      lower.contains('jiocinema') ||
      lower.contains('dd sports')) {
    region = 'IN';
  } else if (RegExp(r'(^|[\s\|\[:\-/])(CA|CAN|CANADA)($|[\s\|\]:\-/])')
          .hasMatch(upper) ||
      lower.contains('tsn') ||
      lower.contains('sportsnet')) {
    region = 'CA';
  } else if (RegExp(r'(^|[\s\|\[:\-/])(AU|AUS|AUSTRALIA)($|[\s\|\]:\-/])')
          .hasMatch(upper) ||
      lower.contains('kayo') ||
      lower.contains('optus sport') ||
      lower.contains('fox cricket') ||
      lower.contains('fox league')) {
    region = 'AU';
  }

  final tags = <String>{};
  final isSports = lower.contains('sport') ||
      lower.contains('nfl') ||
      lower.contains('nba') ||
      lower.contains('cricket') ||
      lower.contains('willow') ||
      lower.contains('tennis') ||
      lower.contains('espn') ||
      lower.contains('dazn') ||
      lower.contains('bein') ||
      lower.contains('soccer') ||
      lower.contains('football') ||
      lower.contains('premier league') ||
      lower.contains('f1') ||
      lower.contains('formula') ||
      lower.contains('motogp') ||
      lower.contains('nascar') ||
      lower.contains('ufc') ||
      lower.contains('ppv');

  if (isSports) tags.add('SPORTS');

  if (lower.contains('nfl') ||
      lower.contains('redzone') ||
      lower.contains('sunday ticket') ||
      (region == 'US' &&
          (lower.contains('fox sports') ||
              lower.contains('cbs') ||
              lower.contains('nbc') ||
              lower.contains('espn')))) {
    tags.add('NFL');
  }
  if (lower.contains('nba') ||
      lower.contains('basketball') ||
      (region == 'US' && (lower.contains('tnt') || lower.contains('espn')))) {
    tags.add('NBA');
  }
  if (lower.contains('cricket') ||
      lower.contains('willow') ||
      lower.contains('star sports') ||
      lower.contains('ten sports') ||
      lower.contains('ptv sports') ||
      lower.contains('astro cricket')) {
    tags.add('CRICKET');
  }
  if (lower.contains('tennis') ||
      lower.contains('atp') ||
      lower.contains('wta') ||
      lower.contains('wimbledon') ||
      lower.contains('roland garros') ||
      lower.contains('eurosport')) {
    tags.add('TENNIS');
  }
  if (lower.contains('soccer') ||
      lower.contains('football') ||
      lower.contains('premier league') ||
      lower.contains('champions') ||
      lower.contains('la liga') ||
      lower.contains('serie a') ||
      lower.contains('bundesliga') ||
      lower.contains('bein') ||
      lower.contains('sky sports') ||
      lower.contains('tnt sports')) {
    tags.add('FOOTBALL');
  }
  if (lower.contains('f1') ||
      lower.contains('formula') ||
      lower.contains('motorsport') ||
      lower.contains('motogp') ||
      lower.contains('nascar') ||
      lower.contains('racing')) {
    tags.add('MOTORSPORT');
  }

  return (regionTag: region, sportsTags: tags.join(','));
}

// Top-level isolate helpers for compute()

List<Map<String, Object?>> _parseXtreamLiveSqlRowsIsolate(Map<String, Object> args) {
  final bytes = args['bytes'] as List<int>? ?? const [];
  final list = FloxIptvIngestionService.decodeJsonListStatic(bytes);
  final catMap = (args['catMap'] as Map).cast<String, String>();
  final sourceLabel = (args['sourceLabel'] ?? 'FLOX').toString();
  final base = (args['base'] ?? '').toString();
  final pathUser = (args['pathUser'] ?? '').toString();
  final pathPass = (args['pathPass'] ?? '').toString();
  final username = (args['username'] ?? '').toString();
  final password = (args['password'] ?? '').toString();
  final liveExt = (args['liveExt'] ?? 'ts').toString();
  final customHeader = (args['customHeader'] ?? '').toString();
  final startOrder = (args['startOrder'] as int?) ?? 0;
  final catOrder = <String, int>{};
  var cIdx = 0;
  for (final k in catMap.keys) {
    catOrder[k] = cIdx++;
  }

  final rows = <Map<String, Object?>>[];
  for (int i = 0; i < list.length; i++) {
    final item = list[i];
    if (item is! Map) continue;
    final streamId = (item['stream_id'] ?? '').toString().trim();
    if (streamId.isEmpty) continue;
    final name = (item['name'] ?? 'Channel ${i + 1}').toString().trim();
    final cid = (item['category_id'] ?? '').toString().trim();
    final group = catMap[cid] ?? 'Live TV';
    final icon = (item['stream_icon'] ?? '').toString().trim();
    final epgId = (item['epg_channel_id'] ?? '').toString().trim();
    final numVal = int.tryParse((item['num'] ?? '').toString()) ?? (startOrder + i + 1);
    final lowerName = name.toLowerCase();
    final lowerGroup = group.toLowerCase();
    final restricted = lowerName.contains('adult') ||
        lowerName.contains('xxx') ||
        lowerGroup.contains('adult') ||
        lowerGroup.contains('xxx');
    final cls = computeSportsClassification(name, group);

    rows.add({
      'id': 'xt-$sourceLabel-live-$streamId',
      'num': numVal,
      'name': name,
      'name_lower': lowerName,
      'group_name': group,
      'group_lower': lowerGroup,
      'source_name': sourceLabel,
      'logo': icon,
      'stream_url': '$base/live/$pathUser/$pathPass/$streamId.$liveExt',
      'epg_channel_id': epgId,
      'xtream_base_url': base,
      'xtream_user': username,
      'xtream_pass': password,
      'xtream_stream_id': streamId,
      'custom_header': customHeader,
      'is_restricted': restricted ? 1 : 0,
      'sort_index': startOrder + i,
      'region_tag': cls.regionTag,
      'sports_tags': cls.sportsTags,
      'tv_archive':
          (int.tryParse((item['tv_archive'] ?? '0').toString()) ?? 0) > 0
              ? 1
              : 0,
      'tv_archive_duration':
          int.tryParse((item['tv_archive_duration'] ?? '0').toString()) ?? 0,
    });
  }
  return rows;
}

/// Strips Xtream provider prefixes, language/country tags, and quality brackets
/// (`4K |`, `FHD`, `EN -`, `IN:`, `[MULTI-SUB]`, `[4K]`, `(CAM)`, etc.)
/// so VOD metadata and TMDB matching resolve cleanly without altering raw titles unnecessarily.
String normalizeVodTitle(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return s;

  // Strip repeated leading provider/quality/language prefixes like "4K | ", "EN - ", "IN: ", "FHD "
  final prefixRegex = RegExp(
    r'^(?:\s*(?:4K|8K|UHD|FHD|HD|SD|CAM|TS|HDR|DOLBY|ATMOS|HEVC|H\.?265|EN|ENG|IN|IND|HI|HIN|US|USA|UK|CA|AU|AR|TR|PK|FR|ES|DE|MULTI[\s\-_]?SUB|SUB|DUB)\s*(?:\||:|\-|•|\/)\s*)+',
    caseSensitive: false,
  );
  s = s.replaceFirst(prefixRegex, '');

  // Strip bracketed or parenthesized provider/quality/subtitle tags
  final bracketTags = RegExp(
    r'\[(?:4K|8K|UHD|FHD|HD|SD|CAM|HDCAM|TS|HDR|HEVC|MULTI[\s\-_]?SUB|SUB|DUB|ENG|HIN|RAW|NEW|WEB[\s\-_]?DL|BLURAY|BDRIP)[^\]]*\]'
    r'|\((?:4K|8K|UHD|FHD|HD|SD|CAM|HDCAM|TS|HDR|HEVC|MULTI[\s\-_]?SUB|SUB|DUB|WEB[\s\-_]?DL|BLURAY|BDRIP)\)',
    caseSensitive: false,
  );
  s = s.replaceAll(bracketTags, ' ');

  // Strip standalone trailing quality tokens (e.g. "Movie Title 4K UHD")
  final trailingQuality = RegExp(
    r'(?:\s+(?:4K|8K|UHD|FHD|HDR10|DV|HEVC|MULTI[\s\-_]?SUB))+$',
    caseSensitive: false,
  );
  s = s.replaceFirst(trailingQuality, '');

  s = s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  s = s.replaceFirst(RegExp(r'^[\|\:\-]+\s*'), '').trim();
  return s.isEmpty ? raw.trim() : s;
}

/// Classifies an Xtream VOD entry into `Movies`, `Series`, `Soap`, or `Shows`.
String classifyVodMediaType({
  required String defaultClass,
  required String name,
  required String group,
  required String genre,
}) {
  final haystack = '${group.toLowerCase()} ${genre.toLowerCase()} ${name.toLowerCase()}';
  if (haystack.contains('soap') ||
      haystack.contains('telenovela') ||
      haystack.contains('daily serial') ||
      haystack.contains('indian serial') ||
      haystack.contains('hindi serial') ||
      haystack.contains('pakistani drama') ||
      haystack.contains('turkish drama') ||
      haystack.contains('tamil serial') ||
      haystack.contains('telugu serial')) {
    return 'Soap';
  }
  if (haystack.contains('talk show') ||
      haystack.contains('reality') ||
      haystack.contains('game show') ||
      haystack.contains('late night') ||
      haystack.contains('variety') ||
      haystack.contains('stand-up') ||
      haystack.contains('standup') ||
      haystack.contains('tv show') ||
      haystack.contains('shows') ||
      haystack.contains('wwe') ||
      haystack.contains('ufc') ||
      haystack.contains('concert') ||
      haystack.contains('award')) {
    return 'Shows';
  }
  return defaultClass;
}

String _extractTmdbId(dynamic raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty || s == '0' || s == 'null') return '';
  final digits = RegExp(r'\d+').firstMatch(s)?.group(0) ?? '';
  if (digits.isEmpty || digits == '0') return '';
  return digits;
}

List<Map<String, Object?>> _parseXtreamVodSqlRowsIsolate(Map<String, Object> args) {
  final bytes = args['bytes'] as List<int>? ?? const [];
  final list = FloxIptvIngestionService.decodeJsonListStatic(bytes);
  final catMap = (args['catMap'] as Map).cast<String, String>();
  final sourceLabel = (args['sourceLabel'] ?? 'FLOX').toString();
  final base = (args['base'] ?? '').toString();
  final pathUser = (args['pathUser'] ?? '').toString();
  final pathPass = (args['pathPass'] ?? '').toString();
  final username = (args['username'] ?? '').toString();
  final password = (args['password'] ?? '').toString();
  final customHeader = (args['customHeader'] ?? '').toString();
  final startOrder = (args['startOrder'] as int?) ?? 0;
  final catOrder = <String, int>{};
  var cIdx = 0;
  for (final k in catMap.keys) {
    catOrder[k] = cIdx++;
  }

  final rows = <Map<String, Object?>>[];
  for (int i = 0; i < list.length; i++) {
    final item = list[i];
    if (item is! Map) continue;
    final streamId = (item['stream_id'] ?? '').toString().trim();
    if (streamId.isEmpty) continue;
    final rawName = (item['name'] ?? 'Movie ${i + 1}').toString().trim();
    final name = normalizeVodTitle(rawName);
    final extRaw = (item['container_extension'] ?? 'mp4').toString().trim();
    final ext = extRaw.isEmpty ? 'mp4' : extRaw;
    final cid = (item['category_id'] ?? '').toString().trim();
    final group = catMap[cid] ?? 'VOD Movies';
    final poster = (item['stream_icon'] ?? '').toString().trim();
    final addedTs = int.tryParse((item['added'] ?? '0').toString()) ?? 0;
    final rating = (item['rating'] ?? item['rating_5based'] ?? '').toString().trim();
    final plot = (item['plot'] ?? '').toString().trim();
    final genre = (item['genre'] ?? group).toString().trim();
    final releaseDate = (item['releasedate'] ?? item['year'] ?? '').toString().trim();
    final duration = (item['duration'] ?? '').toString().trim();
    final tmdbId = _extractTmdbId(item['tmdb'] ?? item['tmdb_id']);
    final mediaClass = classifyVodMediaType(
      defaultClass: 'Movies',
      name: name,
      group: group,
      genre: genre,
    );

    rows.add({
      'id': 'xt-$sourceLabel-vod-$streamId',
      'name': name,
      'name_lower': name.toLowerCase(),
      'category_id': cid,
      'group_name': group,
      'group_lower': group.toLowerCase(),
      'source_name': sourceLabel,
      'poster': poster,
      'backdrop': poster,
      'stream_url': '$base/movie/$pathUser/$pathPass/$streamId.$ext',
      'container_ext': ext,
      'rating': rating,
      'release_date': releaseDate,
      'duration': duration,
      'genre': genre,
      'plot': plot,
      'added_ts': addedTs,
      'xtream_base_url': base,
      'xtream_user': username,
      'xtream_pass': password,
      'xtream_stream_id': streamId,
      'custom_header': customHeader,
      'tmdb_id': tmdbId,
      'media_class': mediaClass,
      'is_hidden': 0,
      'sort_index': startOrder + i,
      'cat_order': catOrder[cid] ?? 999999,
    });
  }
  return rows;
}

List<Map<String, Object?>> _parseXtreamSeriesSqlRowsIsolate(Map<String, Object> args) {
  final bytes = args['bytes'] as List<int>? ?? const [];
  final list = FloxIptvIngestionService.decodeJsonListStatic(bytes);
  final catMap = (args['catMap'] as Map).cast<String, String>();
  final sourceLabel = (args['sourceLabel'] ?? 'FLOX').toString();
  final base = (args['base'] ?? '').toString();
  final username = (args['username'] ?? '').toString();
  final password = (args['password'] ?? '').toString();
  final customHeader = (args['customHeader'] ?? '').toString();
  final startOrder = (args['startOrder'] as int?) ?? 0;
  final catOrder = <String, int>{};
  var cIdx = 0;
  for (final k in catMap.keys) {
    catOrder[k] = cIdx++;
  }

  final rows = <Map<String, Object?>>[];
  for (int i = 0; i < list.length; i++) {
    final item = list[i];
    if (item is! Map) continue;
    final seriesId = (item['series_id'] ?? '').toString().trim();
    if (seriesId.isEmpty) continue;
    final rawName = (item['name'] ?? 'Series ${i + 1}').toString().trim();
    final name = normalizeVodTitle(rawName);
    final cid = (item['category_id'] ?? '').toString().trim();
    final group = catMap[cid] ?? 'VOD Series';
    final cover = (item['cover'] ?? '').toString().trim();
    String backdrop = cover;
    final rawBackdrops = item['backdrop_path'];
    if (rawBackdrops is List && rawBackdrops.isNotEmpty) {
      final first = rawBackdrops.first.toString().trim();
      if (first.isNotEmpty) backdrop = first;
    } else if (rawBackdrops is String && rawBackdrops.trim().isNotEmpty) {
      backdrop = rawBackdrops.trim();
    }
    final plot = (item['plot'] ?? '').toString().trim();
    final genre = (item['genre'] ?? group).toString().trim();
    final releaseDate = (item['releaseDate'] ?? item['releasedate'] ?? item['year'] ?? '').toString().trim();
    final rating = (item['rating'] ?? item['rating_5based'] ?? '').toString().trim();
    final addedTs = int.tryParse((item['last_modified'] ?? '0').toString()) ?? 0;
    final tmdbId = _extractTmdbId(item['tmdb'] ?? item['tmdb_id']);
    final mediaClass = classifyVodMediaType(
      defaultClass: 'Series',
      name: name,
      group: group,
      genre: genre,
    );

    rows.add({
      'id': 'xt-$sourceLabel-series-$seriesId',
      'name': name,
      'name_lower': name.toLowerCase(),
      'category_id': cid,
      'group_name': group,
      'group_lower': group.toLowerCase(),
      'source_name': sourceLabel,
      'poster': cover,
      'backdrop': backdrop,
      'rating': rating,
      'release_date': releaseDate,
      'genre': genre,
      'plot': plot,
      'added_ts': addedTs,
      'xtream_base_url': base,
      'xtream_user': username,
      'xtream_pass': password,
      'xtream_series_id': seriesId,
      'custom_header': customHeader,
      'tmdb_id': tmdbId,
      'media_class': mediaClass,
      'is_hidden': 0,
      'sort_index': startOrder + i,
      'cat_order': catOrder[cid] ?? 999999,
    });
  }
  return rows;
}

List<Map<String, Object?>> _parseM3uLiveSqlRowsIsolate(Map<String, Object> args) {
  final content = (args['content'] ?? '').toString();
  final sourceLabel = (args['sourceLabel'] ?? 'M3U').toString();
  final customHeader = (args['customHeader'] ?? '').toString();
  final startOrder = (args['startOrder'] as int?) ?? 0;
  final entries = FloxIptvIngestionService.parseM3uContent(
    sourceLabel: sourceLabel,
    content: content,
    customHeader: customHeader,
  );
  final rows = <Map<String, Object?>>[];
  for (int i = 0; i < entries.length; i++) {
    final e = entries[i];
    if (e.mediaKind != 'live') continue;
    final cls = computeSportsClassification(e.name, e.group);
    rows.add({
      'id': e.id,
      'num': int.tryParse(e.number) ?? (startOrder + i + 1),
      'name': e.name,
      'name_lower': e.name.toLowerCase(),
      'group_name': e.group,
      'group_lower': e.group.toLowerCase(),
      'source_name': e.sourceName,
      'logo': e.backdropUrl,
      'stream_url': e.streamUrl,
      'epg_channel_id': '',
      'xtream_base_url': e.xtreamBaseUrl,
      'xtream_user': e.xtreamUsername,
      'xtream_pass': e.xtreamPassword,
      'xtream_stream_id': e.xtreamStreamId,
      'custom_header': customHeader,
      'is_restricted': e.isRestricted ? 1 : 0,
      'sort_index': startOrder + i,
      'region_tag': cls.regionTag,
      'sports_tags': cls.sportsTags,
      'tv_archive': 0,
      'tv_archive_duration': 0,
    });
  }
  return rows;
}

int? _parseXmltvTimestampMs(String raw) {
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?\s*([+-]\d{2}):?(\d{2})?')
      .firstMatch(raw.trim());
  if (m == null) return null;
  final year = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  final hour = int.parse(m.group(4)!);
  final minute = int.parse(m.group(5)!);
  final second = int.tryParse(m.group(6) ?? '0') ?? 0;
  var dt = DateTime.utc(year, month, day, hour, minute, second);
  final tzStr = m.group(7);
  if (tzStr != null && tzStr.length == 3) {
    final sign = tzStr.startsWith('-') ? -1 : 1;
    final tzH = int.tryParse(tzStr.substring(1)) ?? 0;
    final tzM = int.tryParse(m.group(8) ?? '0') ?? 0;
    dt = dt.subtract(Duration(minutes: sign * (tzH * 60 + tzM)));
  }
  return dt.millisecondsSinceEpoch;
}

String _unescapeXml(String raw) {
  if (!raw.contains('&')) return raw;
  return raw
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'");
}

Future<List<Map<String, Object?>>> _parseXmltvProgramsIsolate(
  Map<String, Object> args,
) async {
  final xmlText = (args['xml'] ?? '').toString();
  if (xmlText.isEmpty) return const [];
  final nowUtc = DateTime.now().toUtc();
  final minWindowMs = (args['minWindowMs'] as int?) ??
      nowUtc.subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
  final maxWindowMs = (args['maxWindowMs'] as int?) ??
      nowUtc.add(const Duration(hours: 48)).millisecondsSinceEpoch;
  final rawChannelIds = args['liveChannelIds'];
  final liveChannelIds = rawChannelIds is List
      ? rawChannelIds
          .map((e) => e.toString().trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toSet()
      : const <String>{};

  final out = <Map<String, Object?>>[];
  try {
    final nodesStream = Stream.value(xmlText)
        .toXmlEvents()
        .normalizeEvents()
        .selectSubtreeEvents((e) => e.name.toLowerCase() == 'programme')
        .toXmlNodes();

    await for (final nodeList in nodesStream) {
      for (final node in nodeList) {
        if (node is! XmlElement) continue;
        final chan = (node.getAttribute('channel') ?? '').trim();
        if (chan.isEmpty) continue;
        final chanLower = chan.toLowerCase();
        if (liveChannelIds.isNotEmpty && !liveChannelIds.contains(chanLower)) {
          continue;
        }

        final startRaw = (node.getAttribute('start') ?? '').trim();
        final stopRaw = (node.getAttribute('stop') ?? '').trim();
        if (startRaw.isEmpty || stopRaw.isEmpty) continue;

        final startMs = _parseXmltvTimestampMs(startRaw);
        final stopMs = _parseXmltvTimestampMs(stopRaw);
        if (startMs == null ||
            stopMs == null ||
            stopMs < minWindowMs ||
            startMs > maxWindowMs) {
          continue;
        }

        final titleEl = node.findElements('title').firstOrNull;
        final rawTitle = (titleEl?.innerText ?? '').trim();
        if (rawTitle.isEmpty) continue;
        final descEl = node.findElements('desc').firstOrNull;
        final rawDesc = (descEl?.innerText ?? '').trim();

        out.add({
          'channel_id': chan,
          'channel_key_lower': chanLower,
          'title': _unescapeXml(rawTitle),
          'description': _unescapeXml(rawDesc),
          'start_ms': startMs,
          'stop_ms': stopMs,
        });
        if (out.length >= 120000) break;
      }
      if (out.length >= 120000) break;
    }
  } catch (_) {}
  return out;
}

/// SQLite-backed indexed storage (`flox_iptv.db`) for FLOX Live TV channels,
/// Provider VOD (Movies & Series), XMLTV EPG schedules, Favorites, and Watch History.
///
/// Uses real SQLite `sqflite` indexed queries (`<15ms`) on Android/iOS/macOS, and
/// a lightweight in-memory indexed store fallback on Web and Windows desktop.
class FloxIptvDatabase {
  FloxIptvDatabase._() {
    FloxIptvIngestionService.addExternalCancelListener(cancelActiveSync);
  }

  static final FloxIptvDatabase instance = FloxIptvDatabase._();

  static const String _dbName = 'flox_iptv.db';
  static const int _dbVersion = 5;
  static const int _batchChunkSize = 2000;
  static const int _vodHarvestChunkSize = 750;
  static const String _vodHarvestCacheKey = 'flox_vod_harvest_cache_v1';
  static const String _seriesInfoCachePrefPrefix = 'flox_series_info_v1_';

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final ValueNotifier<bool> isSyncing = ValueNotifier<bool>(false);
  final ValueNotifier<String> syncStatus = ValueNotifier<String>('Ready');
  final ValueNotifier<bool> isHarvestingVod = ValueNotifier<bool>(false);
  final ValueNotifier<String> vodHarvestStatus = ValueNotifier<String>('Idle');

  Database? _db;
  Future<Database?>? _openFuture;

  // In-memory indexed fallback stores used on Web & Windows desktop
  final List<Map<String, Object?>> _memLive = [];
  final List<Map<String, Object?>> _memMovies = [];
  final List<Map<String, Object?>> _memSeries = [];
  final List<Map<String, Object?>> _memEpg = [];
  final Map<String, Map<String, Object?>> _memFavorites = {};
  final Set<String> _memPinnedGroups = {};
  final Map<String, Map<String, Object?>> _memHistory = {};
  final List<Map<String, Object?>> _memMyMedia = [];
  final List<Map<String, Object?>> _memSportsFixtures = [];
  final Map<String, FloxVodSeriesDetails> _seriesInfoCache = {};
  Future<({int liveCount, int vodCount, int seriesCount, int epgCount, String? error})>?
      _inFlightSync;
  Future<({int vodCount, int seriesCount, int providerCount, String? error})>?
      _inFlightVodHarvest;
  final Set<String> _inFlightProviders = <String>{};
  final Map<String, Future<({int liveCount, int vodCount, int seriesCount, int epgCount, String? error})>>
      _inFlightPlaylistSyncs = {};
  IptvSyncCancellationToken? _activeSyncCancelToken;

  void cancelActiveSync() {
    _activeSyncCancelToken?.cancel();
  }

  Duration? _parseAutoUpdateInterval() {
    switch (FloxExtendedSettingsStore.iptvAutoUpdateInterval) {
      case 'Every 6 hours':
        return const Duration(hours: 6);
      case 'Every 12 hours':
        return const Duration(hours: 12);
      case 'Every 24 hours':
        return const Duration(hours: 24);
      case 'Every 48 hours':
        return const Duration(hours: 48);
      case 'Manual':
      case 'Manual only':
        return null;
      default:
        return const Duration(hours: 24);
    }
  }

  /// Resolves ALL enabled IPTV/Xtream providers (`PrimeHub`, `Flix Stream`, and
  /// any other saved playlists + legacy `'iptv'` connection) regardless of the
  /// active Live TV playlist filter, so background VOD harvesting covers every
  /// configured provider simultaneously.
  List<({
    IptvPlaylistSource src,
    String base,
    String user,
    String pass,
    String encUser,
    String encPass,
  })> resolveAllXtreamProviders() {
    final allSources = <IptvPlaylistSource>[
      ...FloxSettingsStore.iptvSources
          .where((p) => p.isEnabled && p.serverOrUrl.trim().isNotEmpty),
    ];
    final iptvConn = FloxSettingsStore.connectionById('iptv');
    if (iptvConn.serverUrl.trim().isNotEmpty) {
      final normLegacy = iptvConn.serverUrl.trim().toLowerCase();
      final alreadyIncluded = allSources.any(
        (s) => s.serverOrUrl.trim().toLowerCase() == normLegacy,
      );
      if (!alreadyIncluded) {
        final hasCreds = iptvConn.username.trim().isNotEmpty &&
            iptvConn.password.trim().isNotEmpty;
        allSources.add(
          IptvPlaylistSource(
            id: 'iptv_default',
            loginType: hasCreds
                ? IptvSourceLoginType.xtreamLogin
                : IptvSourceLoginType.fromUrl,
            name: 'IPTV Portal',
            serverOrUrl: iptvConn.serverUrl.trim(),
            username: iptvConn.username.trim(),
            password: iptvConn.password.trim(),
            isEnabled: true,
          ),
        );
      }
    }

    final resolved = <({
      IptvPlaylistSource src,
      String base,
      String user,
      String pass,
      String encUser,
      String encPass,
    })>[];
    final seenKeys = <String>{};

    for (final src in allSources) {
      final extracted = FloxIptvIngestionService.extractXtreamCredentials(
        src.serverOrUrl,
      );
      final hasExplicitCreds =
          src.username.trim().isNotEmpty && src.password.trim().isNotEmpty;
      final isXtream = src.loginType == IptvSourceLoginType.xtreamLogin ||
          hasExplicitCreds ||
          extracted != null;
      if (!isXtream) continue;

      final san = FloxIptvIngestionService.sanitizeXtreamInputs(
        serverUrl: extracted != null ? extracted.baseUrl : src.serverOrUrl,
        username:
            hasExplicitCreds ? src.username : (extracted?.username ?? ''),
        password:
            hasExplicitCreds ? src.password : (extracted?.password ?? ''),
      );
      if (san.serverUrl.isEmpty || san.username.isEmpty) continue;
      final dedupeKey = '${san.serverUrl.toLowerCase()}|${san.username}';
      if (!seenKeys.add(dedupeKey)) continue;

      resolved.add((
        src: src,
        base: san.serverUrl,
        user: san.username,
        pass: san.password,
        encUser: Uri.encodeComponent(san.username),
        encPass: Uri.encodeComponent(san.password),
      ));
    }
    return resolved;
  }

  /// Resolves active IPTV playlists from [FloxSettingsStore.iptvSources] OR the
  /// legacy single `'iptv'` service connection so Live TV always stays synced
  /// with Settings.
  List<IptvPlaylistSource> resolveActivePlaylists() {
    var sources = FloxSettingsStore.iptvSources
        .where((p) => p.isEnabled && p.serverOrUrl.trim().isNotEmpty)
        .toList();
    final activeId = FloxExtendedSettingsStore.iptvActivePlaylistId;
    if (FloxExtendedSettingsStore.iptvAutoUpdateMode == 'active_only' &&
        activeId != 'all' &&
        sources.any((s) => s.id == activeId)) {
      sources = sources.where((s) => s.id == activeId).toList();
    }
    if (sources.isEmpty) {
      final iptvConn = FloxSettingsStore.connectionById('iptv');
      if (iptvConn.serverUrl.trim().isNotEmpty) {
        final hasCreds = iptvConn.username.trim().isNotEmpty &&
            iptvConn.password.trim().isNotEmpty;
        sources = [
          IptvPlaylistSource(
            id: 'iptv_default',
            loginType: hasCreds
                ? IptvSourceLoginType.xtreamLogin
                : IptvSourceLoginType.fromUrl,
            name: 'IPTV Portal',
            serverOrUrl: iptvConn.serverUrl.trim(),
            username: iptvConn.username.trim(),
            password: iptvConn.password.trim(),
            isEnabled: true,
          ),
        ];
      }
    }
    return sources;
  }

  bool hasActiveConfiguredPlaylist() => resolveActivePlaylists().isNotEmpty;

  /// Returns active playlists that have never completed an initial full sync
  /// and have zero cached items.
  List<IptvPlaylistSource> playlistsNeedingInitialSync() {
    return resolveActivePlaylists()
        .where(
          (s) =>
              !s.initialSyncCompleted &&
              s.serverOrUrl.trim().isNotEmpty &&
              s.tvCount == 0 &&
              s.movieCount == 0 &&
              s.seriesCount == 0,
        )
        .toList();
  }

  bool hasPlaylistsNeedingInitialSync() =>
      playlistsNeedingInitialSync().isNotEmpty;

  /// Evaluates which post-profile sync gate case applies:
  /// - `'no_playlist'` (Case A): no active enabled playlist configured.
  /// - `'up_to_date'` (Case B): all active playlists completed initial sync and
  ///   are within the configured auto-update interval (or interval is Manual).
  /// - `'needs_sync'` (Case C): at least one active playlist never completed
  ///   initial sync OR its configured update interval has expired.
  ({String mode, List<IptvPlaylistSource> targetSources})
      evaluatePostProfileSyncGate() {
    final active = resolveActivePlaylists();
    if (active.isEmpty) {
      return (
        mode: 'no_playlist',
        targetSources: const <IptvPlaylistSource>[],
      );
    }

    final interval = _parseAutoUpdateInterval();
    final now = DateTime.now();
    final staleOrPending = <IptvPlaylistSource>[];

    for (final src in active) {
      if (!src.initialSyncCompleted) {
        staleOrPending.add(src);
        continue;
      }
      if (interval == null) {
        // Manual / Manual only: never auto-sync on profile login.
        continue;
      }
      final rawTs = src.lastFullSyncAt.trim().isNotEmpty
          ? src.lastFullSyncAt.trim()
          : src.lastUpdatedAt.trim();
      final lastDt = DateTime.tryParse(rawTs);
      if (lastDt == null || now.difference(lastDt) >= interval) {
        staleOrPending.add(src);
      }
    }

    if (staleOrPending.isEmpty) {
      return (mode: 'up_to_date', targetSources: active);
    }
    return (mode: 'needs_sync', targetSources: staleOrPending);
  }

  bool get _supportsSqflite =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  Future<Database?> _getDb() async {
    if (!_supportsSqflite) return null;
    if (_db != null && _db!.isOpen) return _db;
    if (_openFuture != null) return _openFuture!;
    _openFuture = _openDatabaseImpl();
    try {
      _db = await _openFuture;
      return _db;
    } catch (e) {
      debugPrint('[FloxIptvDatabase] SQLite init fallback to RAM: $e');
      return null;
    } finally {
      _openFuture = null;
    }
  }

  Future<Database> _openDatabaseImpl() async {
    final String dbPath;
    if (kIsWeb) {
      dbPath = _dbName;
    } else {
      final dbDir = await getDatabasesPath();
      dbPath = p.join(dbDir, _dbName);
    }
    return openDatabase(
      dbPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE live_channels (
            id TEXT PRIMARY KEY,
            num INTEGER NOT NULL,
            name TEXT NOT NULL,
            name_lower TEXT NOT NULL,
            group_name TEXT NOT NULL,
            group_lower TEXT NOT NULL,
            source_name TEXT NOT NULL,
            logo TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            epg_channel_id TEXT NOT NULL,
            xtream_base_url TEXT NOT NULL,
            xtream_user TEXT NOT NULL,
            xtream_pass TEXT NOT NULL,
            xtream_stream_id TEXT NOT NULL,
            custom_header TEXT NOT NULL,
            is_restricted INTEGER NOT NULL DEFAULT 0,
            sort_index INTEGER NOT NULL DEFAULT 0,
            region_tag TEXT NOT NULL DEFAULT 'GLOBAL',
            sports_tags TEXT NOT NULL DEFAULT '',
            tv_archive INTEGER NOT NULL DEFAULT 0,
            tv_archive_duration INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_live_group ON live_channels (group_lower, sort_index)');
        await db.execute(
            'CREATE INDEX idx_live_name ON live_channels (name_lower)');
        await db.execute(
            'CREATE INDEX idx_live_epg ON live_channels (epg_channel_id)');
        await db.execute(
            'CREATE INDEX idx_live_region ON live_channels (region_tag, sort_index)');

        await db.execute('''
          CREATE TABLE vod_movies (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            name_lower TEXT NOT NULL,
            category_id TEXT NOT NULL,
            group_name TEXT NOT NULL,
            group_lower TEXT NOT NULL,
            source_name TEXT NOT NULL,
            poster TEXT NOT NULL,
            backdrop TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            container_ext TEXT NOT NULL,
            rating TEXT NOT NULL,
            release_date TEXT NOT NULL,
            duration TEXT NOT NULL,
            genre TEXT NOT NULL,
            plot TEXT NOT NULL,
            added_ts INTEGER NOT NULL DEFAULT 0,
            xtream_base_url TEXT NOT NULL,
            xtream_user TEXT NOT NULL,
            xtream_pass TEXT NOT NULL,
            xtream_stream_id TEXT NOT NULL,
            custom_header TEXT NOT NULL,
            tmdb_id TEXT NOT NULL DEFAULT '',
            media_class TEXT NOT NULL DEFAULT 'Movies',
            is_hidden INTEGER NOT NULL DEFAULT 0,
            sort_index INTEGER NOT NULL DEFAULT 0,
            cat_order INTEGER NOT NULL DEFAULT 999999
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_vod_movies_group ON vod_movies (group_lower, name_lower)');
        await db.execute(
            'CREATE INDEX idx_vod_movies_name ON vod_movies (name_lower)');
        await db.execute(
            'CREATE INDEX idx_vod_movies_added ON vod_movies (added_ts DESC)');

        await db.execute('''
          CREATE TABLE vod_series (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            name_lower TEXT NOT NULL,
            category_id TEXT NOT NULL,
            group_name TEXT NOT NULL,
            group_lower TEXT NOT NULL,
            source_name TEXT NOT NULL,
            poster TEXT NOT NULL,
            backdrop TEXT NOT NULL,
            rating TEXT NOT NULL,
            release_date TEXT NOT NULL,
            genre TEXT NOT NULL,
            plot TEXT NOT NULL,
            added_ts INTEGER NOT NULL DEFAULT 0,
            xtream_base_url TEXT NOT NULL,
            xtream_user TEXT NOT NULL,
            xtream_pass TEXT NOT NULL,
            xtream_series_id TEXT NOT NULL,
            custom_header TEXT NOT NULL,
            tmdb_id TEXT NOT NULL DEFAULT '',
            media_class TEXT NOT NULL DEFAULT 'Series',
            is_hidden INTEGER NOT NULL DEFAULT 0,
            sort_index INTEGER NOT NULL DEFAULT 0,
            cat_order INTEGER NOT NULL DEFAULT 999999
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_vod_series_group ON vod_series (group_lower, name_lower)');
        await db.execute(
            'CREATE INDEX idx_vod_series_name ON vod_series (name_lower)');
        await db.execute(
            'CREATE INDEX idx_vod_series_added ON vod_series (added_ts DESC)');

        await db.execute('''
          CREATE TABLE epg_programs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            channel_id TEXT NOT NULL,
            channel_key_lower TEXT NOT NULL,
            title TEXT NOT NULL,
            description TEXT NOT NULL,
            start_ms INTEGER NOT NULL,
            stop_ms INTEGER NOT NULL
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_epg_chan_time ON epg_programs (channel_key_lower, start_ms, stop_ms)');
        await db.execute(
            'CREATE INDEX idx_epg_time ON epg_programs (start_ms, stop_ms)');

        await db.execute('''
          CREATE TABLE favorites (
            item_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            group_name TEXT NOT NULL,
            logo TEXT NOT NULL,
            added_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_fav_kind ON favorites (kind, added_at DESC)');

        await db.execute('''
          CREATE TABLE pinned_groups (
            group_lower TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            pinned_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE watch_history (
            item_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            title TEXT NOT NULL,
            subtitle TEXT NOT NULL,
            poster TEXT NOT NULL,
            stream_url TEXT NOT NULL,
            parent_id TEXT NOT NULL,
            season_num INTEGER NOT NULL DEFAULT 0,
            episode_num INTEGER NOT NULL DEFAULT 0,
            position_ms INTEGER NOT NULL DEFAULT 0,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            watched INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_history_kind_time ON watch_history (kind, updated_at DESC)');
        await db.execute(
            'CREATE INDEX idx_history_parent ON watch_history (parent_id, season_num, episode_num)');
        await _createV2Tables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2Tables(db);
        }
        if (oldVersion < 3) {
          await _upgradeToV3(db);
        }
        if (oldVersion < 4) {
          await _upgradeToV4(db);
        }
        if (oldVersion < 5) {
          await _upgradeToV5(db);
        }
      },
    );
  }

  Future<void> _upgradeToV3(DatabaseExecutor db) async {
    const alters = <String>[
      "ALTER TABLE vod_movies ADD COLUMN tmdb_id TEXT NOT NULL DEFAULT ''",
      "ALTER TABLE vod_movies ADD COLUMN media_class TEXT NOT NULL DEFAULT 'Movies'",
      "ALTER TABLE vod_series ADD COLUMN tmdb_id TEXT NOT NULL DEFAULT ''",
      "ALTER TABLE vod_series ADD COLUMN media_class TEXT NOT NULL DEFAULT 'Series'",
    ];
    for (final sql in alters) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }
  }

  Future<void> _upgradeToV4(DatabaseExecutor db) async {
    const alters = <String>[
      'ALTER TABLE live_channels ADD COLUMN tv_archive INTEGER NOT NULL DEFAULT 0',
      'ALTER TABLE live_channels ADD COLUMN tv_archive_duration INTEGER NOT NULL DEFAULT 0',
    ];
    for (final sql in alters) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }
  }

  Future<void> _upgradeToV5(DatabaseExecutor db) async {
    const alters = <String>[
      'ALTER TABLE vod_movies ADD COLUMN cat_order INTEGER NOT NULL DEFAULT 999999',
      'ALTER TABLE vod_series ADD COLUMN cat_order INTEGER NOT NULL DEFAULT 999999',
    ];
    for (final sql in alters) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }
  }

  Future<void> _createV2Tables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS my_media_items (
        id TEXT PRIMARY KEY,
        source_kind TEXT NOT NULL,
        server_url TEXT NOT NULL,
        name TEXT NOT NULL,
        name_lower TEXT NOT NULL,
        subtitle TEXT NOT NULL,
        media_kind TEXT NOT NULL,
        is_folder INTEGER NOT NULL DEFAULT 0,
        folder_path TEXT NOT NULL,
        stream_url TEXT NOT NULL,
        poster_url TEXT NOT NULL,
        backdrop_url TEXT NOT NULL,
        overview TEXT NOT NULL,
        genres TEXT NOT NULL,
        year TEXT NOT NULL,
        imdb_id TEXT NOT NULL,
        media_source_id TEXT NOT NULL,
        container TEXT NOT NULL,
        server_user_id TEXT NOT NULL,
        access_token TEXT NOT NULL,
        sort_index INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_my_media_source ON my_media_items (source_kind, media_kind, sort_index)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_my_media_name ON my_media_items (source_kind, name_lower)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_my_media_folder ON my_media_items (source_kind, folder_path)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sports_fixtures (
        id TEXT PRIMARY KEY,
        sport TEXT NOT NULL,
        league TEXT NOT NULL,
        home_team TEXT NOT NULL,
        away_team TEXT NOT NULL,
        home_badge TEXT NOT NULL,
        away_badge TEXT NOT NULL,
        home_score TEXT NOT NULL,
        away_score TEXT NOT NULL,
        status TEXT NOT NULL,
        period_clock TEXT NOT NULL,
        kickoff_ms INTEGER NOT NULL DEFAULT 0,
        date_bucket TEXT NOT NULL,
        raw_json TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sports_bucket ON sports_fixtures (date_bucket, sport, kickoff_ms)');
  }

  Future<void> _batchInsertTable(
    String table,
    List<Map<String, Object?>> rows, {
    bool clearExisting = false,
  }) async {
    final db = await _getDb();
    if (db == null) {
      if (table == 'live_channels') {
        if (clearExisting) _memLive.clear();
        _memLive.addAll(rows);
      } else if (table == 'vod_movies') {
        if (clearExisting) _memMovies.clear();
        _memMovies.addAll(rows);
      } else if (table == 'vod_series') {
        if (clearExisting) _memSeries.clear();
        _memSeries.addAll(rows);
      } else if (table == 'epg_programs') {
        if (clearExisting) _memEpg.clear();
        _memEpg.addAll(rows);
      }
      return;
    }

    await db.transaction((txn) async {
      if (clearExisting) {
        await txn.delete(table);
      }
      for (int i = 0; i < rows.length; i += _batchChunkSize) {
        final end =
            (i + _batchChunkSize < rows.length) ? i + _batchChunkSize : rows.length;
        final batch = txn.batch();
        for (int j = i; j < end; j++) {
          batch.insert(
            table,
            rows[j],
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      }
    });
  }

  /// Replaces VOD/Series rows for a single [sourceName] in non-blocking chunks
  /// so large multi-provider catalogs (`PrimeHub`, `Flix Stream`, etc.) never
  /// stall UI rendering or truncate existing items from other providers.
  Future<void> _batchReplaceProviderTable(
    String table,
    String sourceName,
    List<Map<String, Object?>> rows,
  ) async {
    final db = await _getDb();
    if (db == null) {
      if (table == 'live_channels') {
        _memLive.removeWhere((r) => (r['source_name'] ?? '') == sourceName);
        _memLive.addAll(rows);
      } else if (table == 'vod_movies') {
        _memMovies.removeWhere((r) => (r['source_name'] ?? '') == sourceName);
        _memMovies.addAll(rows);
      } else if (table == 'vod_series') {
        _memSeries.removeWhere((r) => (r['source_name'] ?? '') == sourceName);
        _memSeries.addAll(rows);
      }
      return;
    }

    await db.delete(table, where: 'source_name = ?', whereArgs: [sourceName]);
    for (int i = 0; i < rows.length; i += _vodHarvestChunkSize) {
      final end = (i + _vodHarvestChunkSize < rows.length)
          ? i + _vodHarvestChunkSize
          : rows.length;
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (int j = i; j < end; j++) {
          batch.insert(
            table,
            rows[j],
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Background Multi-Provider Xtream VOD Harvester (`PrimeHub`, `Flix Stream`,
  /// and all saved Xtream providers).
  ///
  /// Iterates across ALL configured Xtream providers simultaneously, fetches
  /// `get_vod_categories`, `get_vod_streams`, `get_series_categories`, and
  /// `get_series`, normalizes titles, preserves `tmdb_id` + `media_class`
  /// (`Movies | Series | Soap | Shows`), and commits in non-blocking chunks
  /// with persistent local caching (6h TTL unless [force] is true).
  Future<({int vodCount, int seriesCount, int providerCount, String? error})>
      harvestAllProvidersVodInBackground({
    bool force = false,
    Duration cacheTtl = const Duration(hours: 6),
  }) {
    if (_inFlightVodHarvest != null) {
      return _inFlightVodHarvest!;
    }
    final fut = _executeHarvestAllProvidersVod(force: force, cacheTtl: cacheTtl);
    _inFlightVodHarvest = fut.whenComplete(() {
      _inFlightVodHarvest = null;
    });
    return _inFlightVodHarvest!;
  }

  Future<({int vodCount, int seriesCount, int providerCount, String? error})>
      _executeHarvestAllProvidersVod({
    required bool force,
    required Duration cacheTtl,
  }) async {
    final providers = resolveAllXtreamProviders();
    if (providers.isEmpty) {
      return (vodCount: 0, seriesCount: 0, providerCount: 0, error: null);
    }

    final configuredInterval = _parseAutoUpdateInterval();
    if (!force && configuredInterval == null) {
      return (vodCount: 0, seriesCount: 0, providerCount: 0, error: null);
    }
    final effectiveTtl =
        !force && configuredInterval != null ? configuredInterval : cacheTtl;

    isHarvestingVod.value = true;
    vodHarvestStatus.value =
        'Harvesting VOD across ${providers.length} provider(s)...';

    int totalVod = 0;
    int totalSeries = 0;
    int syncedProviders = 0;
    final errors = <String>[];

    try {
      final prefs = await SharedPreferences.getInstance();
      final rawCache = prefs.getString(_vodHarvestCacheKey) ?? '';
      final cacheMap = <String, dynamic>{};
      if (rawCache.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawCache);
          if (decoded is Map) {
            cacheMap.addAll(decoded.cast<String, dynamic>());
          }
        } catch (_) {}
      }

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final counts = await getCounts();
      final dbHasVod = counts.movies > 0 || counts.series > 0;

      final tasks = providers.map((xt) async {
        final cacheKey = '${xt.base.toLowerCase()}|${xt.user}';
        final entry = cacheMap[cacheKey];
        if (!force && !xt.src.initialSyncCompleted) {
          return;
        }
        if (!force && dbHasVod && entry is Map) {
          final lastMs = (entry['ts'] as num?)?.toInt() ?? 0;
          if (nowMs - lastMs < effectiveTtl.inMilliseconds) {
            totalVod += (entry['movies'] as num?)?.toInt() ?? 0;
            totalSeries += (entry['series'] as num?)?.toInt() ?? 0;
            return;
          }
        }

        int pMovies = 0;
        int pSeries = 0;

        // Fetch VOD categories + streams in parallel with Series categories + streams
        final vodFuture = () async {
          try {
            final vodCatMap = await _fetchXtreamCatMap(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_vod_categories',
              customHeader: xt.src.customHeader,
            );
            final res = await FloxIptvIngestionService.resilientGet(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_vod_streams',
              customHeader: xt.src.customHeader,
              useStreamHeaders: true,
              timeout: const Duration(seconds: 75),
            );
            if (res.statusCode == 200) {
              final rows = await compute(_parseXtreamVodSqlRowsIsolate, <String, Object>{
                'bytes': res.bodyBytes,
                'catMap': vodCatMap,
                'sourceLabel': xt.src.name,
                'base': xt.base,
                'pathUser': xt.encUser,
                'pathPass': xt.encPass,
                'username': xt.user,
                'password': xt.pass,
                'customHeader': xt.src.customHeader,
                'startOrder': 0,
              });
              await _batchReplaceProviderTable('vod_movies', xt.src.name, rows);
              pMovies = rows.length;
              xt.src.movieCount = pMovies;
            } else {
              errors.add('${xt.src.name} VOD HTTP ${res.statusCode}');
            }
          } catch (e) {
            errors.add('${xt.src.name} VOD: $e');
          }
        }();

        final seriesFuture = () async {
          try {
            final seriesCatMap = await _fetchXtreamCatMap(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_series_categories',
              customHeader: xt.src.customHeader,
            );
            final res = await FloxIptvIngestionService.resilientGet(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_series',
              customHeader: xt.src.customHeader,
              useStreamHeaders: true,
              timeout: const Duration(seconds: 75),
            );
            if (res.statusCode == 200) {
              final rows = await compute(_parseXtreamSeriesSqlRowsIsolate, <String, Object>{
                'bytes': res.bodyBytes,
                'catMap': seriesCatMap,
                'sourceLabel': xt.src.name,
                'base': xt.base,
                'username': xt.user,
                'password': xt.pass,
                'customHeader': xt.src.customHeader,
                'startOrder': 0,
              });
              await _batchReplaceProviderTable('vod_series', xt.src.name, rows);
              pSeries = rows.length;
              xt.src.seriesCount = pSeries;
            } else {
              errors.add('${xt.src.name} Series HTTP ${res.statusCode}');
            }
          } catch (e) {
            errors.add('${xt.src.name} Series: $e');
          }
        }();

        await Future.wait([vodFuture, seriesFuture]);

        if (pMovies > 0 || pSeries > 0) {
          syncedProviders++;
          totalVod += pMovies;
          totalSeries += pSeries;
          cacheMap[cacheKey] = <String, dynamic>{
            'ts': nowMs,
            'name': xt.src.name,
            'movies': pMovies,
            'series': pSeries,
          };
        }
      });

      await Future.wait(tasks);
      await prefs.setString(_vodHarvestCacheKey, jsonEncode(cacheMap));
      if (syncedProviders > 0) {
        revision.value++;
      }
      vodHarvestStatus.value =
          'VOD ready: $totalVod movies, $totalSeries series across ${providers.length} providers';
      return (
        vodCount: totalVod,
        seriesCount: totalSeries,
        providerCount: providers.length,
        error: errors.isEmpty ? null : errors.join(' • '),
      );
    } catch (e) {
      vodHarvestStatus.value = 'VOD harvest error: $e';
      return (
        vodCount: totalVod,
        seriesCount: totalSeries,
        providerCount: providers.length,
        error: e.toString(),
      );
    } finally {
      isHarvestingVod.value = false;
    }
  }

  /// Aqua-fast Live TV index sync with a strict hard timeout so initial setup
  /// can enter Home immediately while Movies/Series VOD continue in background.
  Future<({int liveCount, String? error})> syncLiveIndexFast({
    List<String>? onlySourceIds,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    isSyncing.value = true;
    FloxIptvIngestionStore.isSyncing = true;
    syncStatus.value = 'Syncing Live TV index…';
    final cancelToken = FloxIptvIngestionService.beginCancelToken();
    _activeSyncCancelToken = cancelToken;
    int liveTotal = 0;
    final errors = <String>[];

    try {
      var sources = resolveActivePlaylists();
      if (onlySourceIds != null && onlySourceIds.isNotEmpty) {
        final filter = onlySourceIds.toSet();
        final filtered = sources
            .where((s) => filter.contains(s.id) || filter.contains(s.name))
            .toList();
        if (filtered.isNotEmpty) {
          sources = filtered;
        }
      }
      if (sources.isEmpty) {
        return (liveCount: 0, error: 'No active IPTV playlists configured.');
      }

      final liveExt = FloxIptvIngestionService.effectiveXtreamLiveExtension;
      for (final src in sources) {
        if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
          break;
        }
        final extracted = FloxIptvIngestionService.extractXtreamCredentials(
          src.serverOrUrl,
        );
        final hasExplicitCreds =
            src.username.trim().isNotEmpty && src.password.trim().isNotEmpty;
        final isXtream = src.loginType == IptvSourceLoginType.xtreamLogin ||
            hasExplicitCreds ||
            extracted != null;
        if (isXtream) {
          final san = FloxIptvIngestionService.sanitizeXtreamInputs(
            serverUrl:
                extracted != null ? extracted.baseUrl : src.serverOrUrl,
            username: hasExplicitCreds
                ? src.username
                : (extracted?.username ?? ''),
            password: hasExplicitCreds
                ? src.password
                : (extracted?.password ?? ''),
          );
          if (san.serverUrl.isNotEmpty &&
              san.username.isNotEmpty &&
              san.password.isNotEmpty) {
            final encUser = Uri.encodeComponent(san.username);
            final encPass = Uri.encodeComponent(san.password);
            final base = san.serverUrl;
            try {
              syncStatus.value = 'Syncing Live TV (${src.name})…';
              final liveCatMap = await _fetchXtreamCatMap(
                '$base/player_api.php?username=$encUser&password=$encPass&action=get_live_categories',
                customHeader: src.customHeader,
              ).timeout(timeout, onTimeout: () => <String, String>{});
              final res = await FloxIptvIngestionService.resilientGet(
                '$base/player_api.php?username=$encUser&password=$encPass&action=get_live_streams',
                customHeader: src.customHeader,
                useStreamHeaders: true,
                timeout: timeout,
                cancelToken: cancelToken,
              ).timeout(timeout);
              if (FloxIptvIngestionService.isValidJsonResponse(res)) {
                final rows =
                    await compute(_parseXtreamLiveSqlRowsIsolate, <String, Object>{
                  'bytes': res.bodyBytes,
                  'catMap': liveCatMap,
                  'sourceLabel': src.name,
                  'base': base,
                  'pathUser': encUser,
                  'pathPass': encPass,
                  'username': san.username,
                  'password': san.password,
                  'liveExt': liveExt,
                  'customHeader': src.customHeader,
                  'startOrder': liveTotal,
                });
                await _batchReplaceProviderTable('live_channels', src.name, rows);
                liveTotal += rows.length;
                src.tvCount = rows.length;
                src.serverStatus = 'Online';
                src.lastUpdatedAt = DateTime.now().toIso8601String();
                revision.value++;
              } else {
                errors.add(
                  '${src.name} Live ${FloxIptvIngestionService.describeHttpError(res)}',
                );
              }
            } on TimeoutException {
              errors.add('${src.name} Live TV timed out (${timeout.inSeconds}s)');
            } catch (e) {
              errors.add('${src.name} Live: $e');
            }
          }
        } else if (src.serverOrUrl.trim().isNotEmpty) {
          try {
            syncStatus.value = 'Syncing Live TV (${src.name})…';
            final res = await FloxIptvIngestionService.resilientGet(
              src.serverOrUrl.trim(),
              customHeader: src.customHeader,
              useStreamHeaders: true,
              timeout: timeout,
              cancelToken: cancelToken,
            ).timeout(timeout);
            if (res.statusCode >= 200 &&
                res.statusCode < 300 &&
                !FloxIptvIngestionService.looksLikeHtmlBody(res.bodyBytes)) {
              final text = utf8.decode(res.bodyBytes, allowMalformed: true);
              final rows =
                  await compute(_parseM3uLiveSqlRowsIsolate, <String, Object>{
                'content': text,
                'sourceLabel': src.name,
                'customHeader': src.customHeader,
                'startOrder': liveTotal,
              });
              await _batchReplaceProviderTable('live_channels', src.name, rows);
              liveTotal += rows.length;
              src.tvCount = rows.length;
              src.serverStatus = 'Online';
              src.lastUpdatedAt = DateTime.now().toIso8601String();
              revision.value++;
            }
          } on TimeoutException {
            errors.add('${src.name} M3U timed out (${timeout.inSeconds}s)');
          } catch (e) {
            errors.add('${src.name} M3U: $e');
          }
        }
      }

      if (liveTotal > 0) {
        await FloxProfileStorage.saveConnections();
      }
      return (
        liveCount: liveTotal,
        error: errors.isEmpty ? null : errors.join(' | '),
      );
    } finally {
      if (identical(_activeSyncCancelToken, cancelToken)) {
        _activeSyncCancelToken = null;
      }
      isSyncing.value = false;
      FloxIptvIngestionStore.isSyncing = false;
    }
  }

  /// Alias matching [syncConfiguredSources] for auto-hydrating active playlists
  /// into `flox_iptv.db`.
  Future<({int liveCount, int vodCount, int seriesCount, int epgCount, String? error})>
      syncActivePlaylistToSqlite({
    bool includeEpg = true,
    bool force = false,
    bool isInitialSetup = false,
    bool silentBackground = false,
  }) =>
      syncConfiguredSources(
        includeEpg: includeEpg,
        force: force,
        isInitialSetup: isInitialSetup,
        silentBackground: silentBackground,
      );

  /// Syncs configured Xtream / M3U playlists & XMLTV EPG feeds directly into
  /// SQLite (`flox_iptv.db`) in background isolates without storing 100k+ entries
  /// in Dart heap.
  ///
  /// Uses a per-playlist single-flight mutex + strict configured update
  /// interval checks so overlapping triggers cannot duplicate runs and fresh
  /// playlists are never re-synced automatically.
  Future<({int liveCount, int vodCount, int seriesCount, int epgCount, String? error})>
      syncConfiguredSources({
    bool includeEpg = true,
    bool force = false,
    List<String>? onlySourceIds,
    bool isInitialSetup = false,
    bool silentBackground = false,
    bool skipLive = false,
  }) {
    final targetKeys = (onlySourceIds != null && onlySourceIds.isNotEmpty)
        ? onlySourceIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toList()
        : resolveActivePlaylists()
            .map((s) => s.id.isNotEmpty ? s.id : s.name)
            .toList();

    for (final key in targetKeys) {
      final existing = _inFlightPlaylistSyncs[key];
      if (existing != null) {
        return existing;
      }
    }
    if (_inFlightSync != null) {
      return _inFlightSync!;
    }

    final fut = _executeSyncConfiguredSources(
      includeEpg: includeEpg,
      force: force,
      onlySourceIds: onlySourceIds,
      isInitialSetup: isInitialSetup,
      silentBackground: silentBackground,
      skipLive: skipLive,
    );
    late final Future<({int liveCount, int vodCount, int seriesCount, int epgCount, String? error})>
        wrapped;
    wrapped = fut.whenComplete(() {
      if (identical(_inFlightSync, wrapped)) {
        _inFlightSync = null;
      }
      for (final key in targetKeys) {
        if (identical(_inFlightPlaylistSyncs[key], wrapped)) {
          _inFlightPlaylistSyncs.remove(key);
        }
      }
    });
    _inFlightSync = wrapped;
    for (final key in targetKeys) {
      _inFlightPlaylistSyncs[key] = wrapped;
    }
    return wrapped;
  }

  Future<({int liveCount, int vodCount, int seriesCount, int epgCount, String? error})>
      _executeSyncConfiguredSources({
    required bool includeEpg,
    required bool force,
    List<String>? onlySourceIds,
    bool isInitialSetup = false,
    bool silentBackground = false,
    bool skipLive = false,
  }) async {
    final showForegroundProgress = !silentBackground || isInitialSetup;
    isSyncing.value = true;
    if (showForegroundProgress) {
      FloxIptvIngestionStore.isSyncing = true;
    }
    final cancelToken = FloxIptvIngestionService.beginCancelToken();
    _activeSyncCancelToken = cancelToken;
    final sw = Stopwatch()..start();
    Timer? elapsedTimer;
    String currentPhase = 'Connecting to playlists…';
    int currentProcessed = 0;
    int currentStepIndex = 0;
    const int totalSyncSteps = 5;
    double? currentFraction;

    int? computeEtaSeconds(double? frac, int elapsed) {
      if (frac == null || frac < 0.08 || frac >= 0.99 || elapsed < 2) {
        return null;
      }
      return (elapsed * (1.0 - frac) / frac).round().clamp(1, 300);
    }

    void emitProgress({
      required String phase,
      int? processed,
      String sourceName = '',
      double? fraction,
      int? stepIndex,
    }) {
      currentPhase = phase;
      if (processed != null) currentProcessed = processed;
      if (fraction != null) currentFraction = fraction;
      if (stepIndex != null) currentStepIndex = stepIndex;
      if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) return;
      if (!showForegroundProgress) return;
      final elapsed = sw.elapsed.inSeconds;
      FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
        isUpdating: true,
        phaseLabel: currentPhase,
        processedCount: currentProcessed,
        currentSourceName: sourceName,
        fraction: currentFraction,
        etaSeconds: computeEtaSeconds(currentFraction, elapsed),
        elapsedSeconds: elapsed,
        isSilentBackground: false,
        stepIndex: currentStepIndex,
        totalSteps: totalSyncSteps,
      );
    }

    if (showForegroundProgress) {
      elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) return;
        final cur = FloxIptvIngestionStore.progressNotifier.value;
        if (!cur.isUpdating) return;
        final elapsed = sw.elapsed.inSeconds;
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: true,
          phaseLabel: currentPhase,
          processedCount: currentProcessed,
          currentSourceName: cur.currentSourceName,
          fraction: currentFraction,
          etaSeconds: computeEtaSeconds(currentFraction, elapsed),
          elapsedSeconds: elapsed,
          isSilentBackground: false,
          stepIndex: currentStepIndex,
          totalSteps: totalSyncSteps,
        );
      });
    }

    syncStatus.value = 'Connecting to playlists…';
    emitProgress(phase: 'Syncing Categories…', fraction: 0.05, stepIndex: 1);

    int liveTotal = 0;
    int vodTotal = 0;
    int seriesTotal = 0;
    int epgTotal = 0;
    final errors = <String>[];
    final lockedProviders = <String>[];
    bool wasCancelled = false;

    try {
      var sources = resolveActivePlaylists();
      if (FloxExtendedSettingsStore.iptvAutoUpdateMode == 'active_only' &&
          FloxExtendedSettingsStore.iptvActivePlaylistId != 'all') {
        final activeOnly = sources
            .where((s) => s.id == FloxExtendedSettingsStore.iptvActivePlaylistId)
            .toList();
        if (activeOnly.isNotEmpty) {
          sources = activeOnly;
        }
      }
      if (onlySourceIds != null && onlySourceIds.isNotEmpty) {
        final idSet = onlySourceIds.toSet();
        final filtered = sources.where((s) => idSet.contains(s.id)).toList();
        if (filtered.isNotEmpty) sources = filtered;
      }

      debugPrint(
        '[FloxIptvDatabase] syncConfiguredSources: activeSources=${sources.length} force=$force',
      );

      if (sources.isEmpty) {
        syncStatus.value = 'No active IPTV playlists configured';
        return (liveCount: 0, vodCount: 0, seriesCount: 0, epgCount: 0, error: null);
      }

      final ttl = _parseAutoUpdateInterval();
      final existingCounts = await getCounts();
      final hasExistingDb = existingCounts.live > 0 ||
          existingCounts.movies > 0 ||
          existingCounts.series > 0;
      final now = DateTime.now();

      final sourcesToSync = <IptvPlaylistSource>[];
      for (final src in sources) {
        final lockKey = src.id.isNotEmpty ? src.id : src.name;
        if (_inFlightProviders.contains(lockKey)) {
          debugPrint('[FloxIptvDatabase] Skipping ${src.name} (already in-flight)');
          continue;
        }
        if (!force && (hasExistingDb || src.initialSyncCompleted)) {
          if (ttl == null) {
            debugPrint(
              '[FloxIptvDatabase] Skipping ${src.name} (Manual interval)',
            );
            continue;
          }
          final rawTs = src.lastFullSyncAt.trim().isNotEmpty
              ? src.lastFullSyncAt.trim()
              : src.lastUpdatedAt.trim();
          final lastDt = DateTime.tryParse(rawTs);
          final hasSrcCounts =
              src.tvCount > 0 || src.movieCount > 0 || src.seriesCount > 0;
          if (lastDt != null &&
              (src.initialSyncCompleted || hasSrcCounts) &&
              now.difference(lastDt) < ttl) {
            debugPrint('[FloxIptvDatabase] Skipping fresh provider ${src.name}');
            continue;
          }
        }
        _inFlightProviders.add(lockKey);
        lockedProviders.add(lockKey);
        sourcesToSync.add(src);
      }

      if (sourcesToSync.isEmpty) {
        final counts = await getCounts();
        syncStatus.value =
            'Playlists up to date (${counts.live} Live • ${counts.movies} Movies • ${counts.series} Series)';
        return (
          liveCount: counts.live,
          vodCount: counts.movies,
          seriesCount: counts.series,
          epgCount: counts.epg,
          error: null,
        );
      }

      final allLiveChannelIds = <String>{};
      final xmltvUrls = <({String url, String customHeader})>[];
      final resolvedXtream = <({
        IptvPlaylistSource src,
        String base,
        String user,
        String pass,
        String encUser,
        String encPass,
      })>[];
      final m3uSources = <IptvPlaylistSource>[];

      for (final src in sourcesToSync) {
        if (src.epgUrl.trim().isNotEmpty) {
          xmltvUrls.add((url: src.epgUrl.trim(), customHeader: src.customHeader));
        }
        final extracted = FloxIptvIngestionService.extractXtreamCredentials(
          src.serverOrUrl,
        );
        final hasExplicitCreds =
            src.username.trim().isNotEmpty && src.password.trim().isNotEmpty;
        final isXtream = src.loginType == IptvSourceLoginType.xtreamLogin ||
            hasExplicitCreds ||
            extracted != null;

        if (isXtream) {
          final san = FloxIptvIngestionService.sanitizeXtreamInputs(
            serverUrl: extracted != null ? extracted.baseUrl : src.serverOrUrl,
            username: hasExplicitCreds
                ? src.username
                : (extracted?.username ?? ''),
            password: hasExplicitCreds
                ? src.password
                : (extracted?.password ?? ''),
          );
          if (san.serverUrl.isEmpty || san.username.isEmpty) continue;
          final encUser = Uri.encodeComponent(san.username);
          final encPass = Uri.encodeComponent(san.password);
          final base = san.serverUrl;
          xmltvUrls.add((
            url: '$base/xmltv.php?username=$encUser&password=$encPass',
            customHeader: src.customHeader,
          ));
          resolvedXtream.add((
            src: src,
            base: base,
            user: san.username,
            pass: san.password,
            encUser: encUser,
            encPass: encPass,
          ));
        } else if (src.serverOrUrl.trim().isNotEmpty) {
          m3uSources.add(src);
        }
      }

      // Phase 1: Download & insert Live TV channels per provider FIRST so UI shows channels fast!
      final liveExt = FloxIptvIngestionService.effectiveXtreamLiveExtension;
      if (!skipLive) {
      for (final xt in resolvedXtream) {
        if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
          wasCancelled = true;
          break;
        }
        try {
          syncStatus.value = 'Fetching Live TV channels (${xt.src.name})...';
          emitProgress(
            phase: 'Fetching Live TV channels (${xt.src.name})...',
            sourceName: xt.src.name,
            fraction: 0.15,
            stepIndex: 2,
          );
          final liveCatMap = await _fetchXtreamCatMap(
            '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_live_categories',
            customHeader: xt.src.customHeader,
          );
          if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
            wasCancelled = true;
            break;
          }
          final res = await FloxIptvIngestionService.resilientGet(
            '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_live_streams',
            customHeader: xt.src.customHeader,
            useStreamHeaders: true,
            timeout: const Duration(seconds: 60),
            cancelToken: cancelToken,
          );
          if (FloxIptvIngestionService.isValidJsonResponse(res)) {
            final rows =
                await compute(_parseXtreamLiveSqlRowsIsolate, <String, Object>{
              'bytes': res.bodyBytes,
              'catMap': liveCatMap,
              'sourceLabel': xt.src.name,
              'base': xt.base,
              'pathUser': xt.encUser,
              'pathPass': xt.encPass,
              'username': xt.user,
              'password': xt.pass,
              'liveExt': liveExt,
              'customHeader': xt.src.customHeader,
              'startOrder': liveTotal,
            });
            if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
              wasCancelled = true;
              break;
            }
            for (final r in rows) {
              final eid = (r['epg_channel_id'] ?? '').toString().trim().toLowerCase();
              if (eid.isNotEmpty) allLiveChannelIds.add(eid);
            }
            await _batchReplaceProviderTable('live_channels', xt.src.name, rows);
            liveTotal += rows.length;
            xt.src.tvCount = rows.length;
            xt.src.serverStatus = 'Online';
            xt.src.lastUpdatedAt = DateTime.now().toIso8601String();
            emitProgress(
              phase: 'Loaded ${rows.length} Live TV (${xt.src.name})',
              processed: liveTotal + vodTotal + seriesTotal,
              sourceName: xt.src.name,
              fraction: 0.35,
              stepIndex: 2,
            );
            revision.value++;
          } else {
            final err = FloxIptvIngestionService.describeHttpError(res);
            errors.add('${xt.src.name} Live $err');
            xt.src.lastError = err;
            xt.src.serverStatus = 'Error: $err';
          }
        } on IptvSyncCancelledException {
          wasCancelled = true;
          break;
        } catch (e) {
          errors.add('${xt.src.name} Live: $e');
        }
      }

      for (final src in m3uSources) {
        if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
          wasCancelled = true;
          break;
        }
        try {
          syncStatus.value = 'Fetching Live TV channels (${src.name})...';
          emitProgress(
            phase: 'Fetching Live TV channels (${src.name})...',
            sourceName: src.name,
            fraction: 0.25,
          );
          final res = await FloxIptvIngestionService.resilientGet(
            src.serverOrUrl.trim(),
            customHeader: src.customHeader,
            useStreamHeaders: true,
            timeout: const Duration(seconds: 60),
            cancelToken: cancelToken,
          );
          if (res.statusCode >= 200 &&
              res.statusCode < 300 &&
              !FloxIptvIngestionService.looksLikeHtmlBody(res.bodyBytes)) {
            final text = utf8.decode(res.bodyBytes, allowMalformed: true);
            final rows =
                await compute(_parseM3uLiveSqlRowsIsolate, <String, Object>{
              'content': text,
              'sourceLabel': src.name,
              'customHeader': src.customHeader,
              'startOrder': liveTotal,
            });
            if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
              wasCancelled = true;
              break;
            }
            for (final r in rows) {
              final eid = (r['epg_channel_id'] ?? '').toString().trim().toLowerCase();
              if (eid.isNotEmpty) allLiveChannelIds.add(eid);
            }
            await _batchReplaceProviderTable('live_channels', src.name, rows);
            liveTotal += rows.length;
            src.tvCount = rows.length;
            src.serverStatus = 'Online';
            src.lastUpdatedAt = DateTime.now().toIso8601String();
            emitProgress(
              phase: 'Loaded ${rows.length} M3U channels (${src.name})',
              processed: liveTotal + vodTotal + seriesTotal,
              sourceName: src.name,
              fraction: 0.4,
            );
            revision.value++;
          } else {
            final err = FloxIptvIngestionService.describeHttpError(res);
            errors.add('${src.name} M3U $err');
            src.lastError = err;
            src.serverStatus = 'Error: $err';
          }
        } on IptvSyncCancelledException {
          wasCancelled = true;
          break;
        } catch (e) {
          errors.add('${src.name} M3U: $e');
        }
      }
      } // end if (!skipLive)

      if (!wasCancelled) {
        // Phase 2: Index Provider VOD Movies & Series per provider
        for (final xt in resolvedXtream) {
          if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
            wasCancelled = true;
            break;
          }
          try {
            syncStatus.value = 'Indexing Movies (${xt.src.name})...';
            emitProgress(
              phase: 'Indexing Movies (${xt.src.name})...',
              processed: liveTotal + vodTotal + seriesTotal,
              sourceName: xt.src.name,
              fraction: 0.55,
              stepIndex: 3,
            );
            final vodCatMap = await _fetchXtreamCatMap(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_vod_categories',
              customHeader: xt.src.customHeader,
            );
            if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
              wasCancelled = true;
              break;
            }
            final res = await FloxIptvIngestionService.resilientGet(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_vod_streams',
              customHeader: xt.src.customHeader,
              useStreamHeaders: true,
              timeout: const Duration(seconds: 60),
              cancelToken: cancelToken,
            );
            if (FloxIptvIngestionService.isValidJsonResponse(res)) {
              final rows =
                  await compute(_parseXtreamVodSqlRowsIsolate, <String, Object>{
                'bytes': res.bodyBytes,
                'catMap': vodCatMap,
                'sourceLabel': xt.src.name,
                'base': xt.base,
                'pathUser': xt.encUser,
                'pathPass': xt.encPass,
                'username': xt.user,
                'password': xt.pass,
                'customHeader': xt.src.customHeader,
                'startOrder': vodTotal,
              });
              if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
                wasCancelled = true;
                break;
              }
              await _batchReplaceProviderTable('vod_movies', xt.src.name, rows);
              vodTotal += rows.length;
              xt.src.movieCount = rows.length;
              xt.src.lastUpdatedAt = DateTime.now().toIso8601String();
              emitProgress(
                phase: 'Indexed ${rows.length} Movies (${xt.src.name})',
                processed: liveTotal + vodTotal + seriesTotal,
                sourceName: xt.src.name,
                fraction: 0.7,
                stepIndex: 3,
              );
            } else {
              errors.add('${xt.src.name} Movies ${FloxIptvIngestionService.describeHttpError(res)}');
            }
          } on IptvSyncCancelledException {
            wasCancelled = true;
            break;
          } catch (e) {
            errors.add('${xt.src.name} Movies: $e');
          }

          if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
            wasCancelled = true;
            break;
          }

          try {
            syncStatus.value = 'Indexing Series (${xt.src.name})...';
            emitProgress(
              phase: 'Indexing Series (${xt.src.name})...',
              processed: liveTotal + vodTotal + seriesTotal,
              sourceName: xt.src.name,
              fraction: 0.8,
              stepIndex: 4,
            );
            final seriesCatMap = await _fetchXtreamCatMap(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_series_categories',
              customHeader: xt.src.customHeader,
            );
            if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
              wasCancelled = true;
              break;
            }
            final res = await FloxIptvIngestionService.resilientGet(
              '${xt.base}/player_api.php?username=${xt.encUser}&password=${xt.encPass}&action=get_series',
              customHeader: xt.src.customHeader,
              useStreamHeaders: true,
              timeout: const Duration(seconds: 60),
              cancelToken: cancelToken,
            );
            if (FloxIptvIngestionService.isValidJsonResponse(res)) {
              final rows = await compute(
                  _parseXtreamSeriesSqlRowsIsolate, <String, Object>{
                'bytes': res.bodyBytes,
                'catMap': seriesCatMap,
                'sourceLabel': xt.src.name,
                'base': xt.base,
                'username': xt.user,
                'password': xt.pass,
                'customHeader': xt.src.customHeader,
                'startOrder': seriesTotal,
              });
              if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
                wasCancelled = true;
                break;
              }
              await _batchReplaceProviderTable('vod_series', xt.src.name, rows);
              seriesTotal += rows.length;
              xt.src.seriesCount = rows.length;
              xt.src.lastUpdatedAt = DateTime.now().toIso8601String();
              emitProgress(
                phase: 'Indexed ${rows.length} Series (${xt.src.name})',
                processed: liveTotal + vodTotal + seriesTotal,
                sourceName: xt.src.name,
                fraction: 0.88,
                stepIndex: 4,
              );
            } else {
              errors.add('${xt.src.name} Series ${FloxIptvIngestionService.describeHttpError(res)}');
            }
          } on IptvSyncCancelledException {
            wasCancelled = true;
            break;
          } catch (e) {
            errors.add('${xt.src.name} Series: $e');
          }
        }
      }

      // Phase 3: Streaming XMLTV EPG feed
      if (!wasCancelled &&
          includeEpg &&
          xmltvUrls.isNotEmpty &&
          !cancelToken.isCancelled &&
          !FloxIptvIngestionStore.stopRequested) {
        final seenEpg = <String>{};
        final allEpgRows = <Map<String, Object?>>[];
        final nowUtc = DateTime.now().toUtc();
        final minWin =
            nowUtc.subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
        final maxWin =
            nowUtc.add(const Duration(hours: 48)).millisecondsSinceEpoch;

        for (final feed in xmltvUrls) {
          if (cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
            wasCancelled = true;
            break;
          }
          if (!seenEpg.add(feed.url)) continue;
          try {
            syncStatus.value = 'Syncing TV Guide…';
            emitProgress(
              phase: 'Syncing TV Guide…',
              processed: liveTotal + vodTotal + seriesTotal,
              fraction: 0.94,
              stepIndex: 5,
            );
            final res = await FloxIptvIngestionService.resilientGet(
              feed.url,
              customHeader: feed.customHeader,
              useStreamHeaders: true,
              timeout: const Duration(seconds: 45),
              cancelToken: cancelToken,
            );
            if (res.statusCode >= 200 &&
                res.statusCode < 300 &&
                res.bodyBytes.isNotEmpty) {
              final xml = utf8.decode(res.bodyBytes, allowMalformed: true);
              final rows =
                  await compute(_parseXmltvProgramsIsolate, <String, Object>{
                'xml': xml,
                'minWindowMs': minWin,
                'maxWindowMs': maxWin,
                'liveChannelIds': allLiveChannelIds.toList(),
              });
              allEpgRows.addAll(rows);
              if (allEpgRows.isNotEmpty) break;
            }
          } on IptvSyncCancelledException {
            wasCancelled = true;
            break;
          } catch (e) {
            debugPrint('[FloxIptvDatabase] XMLTV fetch skipped (${feed.url}): $e');
          }
        }
        if (!wasCancelled && allEpgRows.isNotEmpty) {
          await _batchInsertTable('epg_programs', allEpgRows, clearExisting: true);
          epgTotal = allEpgRows.length;
        }
      }

      if (wasCancelled || cancelToken.isCancelled || FloxIptvIngestionStore.stopRequested) {
        syncStatus.value = 'Update cancelled';
        return (
          liveCount: liveTotal,
          vodCount: vodTotal,
          seriesCount: seriesTotal,
          epgCount: epgTotal,
          error: 'Update cancelled',
        );
      }

      final dbCounts = await getCounts();
      final totalLiveAll = dbCounts.live > 0 ? dbCounts.live : liveTotal;
      final totalVodAll = dbCounts.movies > 0 ? dbCounts.movies : vodTotal;
      final totalSeriesAll = dbCounts.series > 0 ? dbCounts.series : seriesTotal;
      final totalEpgAll = epgTotal > 0 ? epgTotal : dbCounts.epg;
      final completedAt = DateTime.now();
      final completedIso = completedAt.toIso8601String();

      for (final src in sourcesToSync) {
        final hasAnyForSource =
            src.tvCount > 0 || src.movieCount > 0 || src.seriesCount > 0;
        if (hasAnyForSource) {
          src.initialSyncCompleted = true;
          src.lastFullSyncAt = completedIso;
          src.lastUpdatedAt = completedIso;
        }
      }

      FloxIptvIngestionStore.liveCount = totalLiveAll;
      FloxIptvIngestionStore.vodCount = totalVodAll;
      FloxIptvIngestionStore.seriesCount = totalSeriesAll;
      FloxIptvIngestionStore.epgProgramCount =
          totalEpgAll > 0 ? totalEpgAll : totalLiveAll * 2;
      FloxIptvIngestionStore.lastUpdatedAt = completedAt;
      FloxIptvIngestionStore.lastError = errors.isEmpty ? '' : errors.join('; ');
      FloxIptvIngestionStore.summaryText =
          'Live Channels: $totalLiveAll | Movies: $totalVodAll | Series: $totalSeriesAll';
      FloxIptvIngestionStore.serverStatus =
          totalLiveAll > 0 ? 'Online' : 'Standby';
      FloxIptvIngestionStore.countsNotifier.value = IptvHydratedCounts(
        liveCount: totalLiveAll,
        vodCount: totalVodAll,
        seriesCount: totalSeriesAll,
        programCount: totalEpgAll > 0 ? totalEpgAll : totalLiveAll * 2,
        lastUpdatedAt: FloxIptvIngestionStore.lastUpdatedAt,
        serverStatus: FloxIptvIngestionStore.serverStatus,
      );
      await FloxProfileStorage.saveConnections();
      FloxSettingsStore.notifySyncChanged();
      syncStatus.value =
          'Synced $totalLiveAll Live • $totalVodAll Movies • $totalSeriesAll Series';

      return (
        liveCount: totalLiveAll,
        vodCount: totalVodAll,
        seriesCount: totalSeriesAll,
        epgCount: totalEpgAll,
        error: errors.isEmpty ? null : errors.join('; '),
      );
    } on IptvSyncCancelledException {
      wasCancelled = true;
      syncStatus.value = 'Update cancelled';
      return (
        liveCount: liveTotal,
        vodCount: vodTotal,
        seriesCount: seriesTotal,
        epgCount: epgTotal,
        error: 'Update cancelled',
      );
    } catch (e) {
      errors.add('$e');
      syncStatus.value = 'Sync error: $e';
      FloxIptvIngestionStore.lastError = errors.join('; ');
      return (
        liveCount: liveTotal,
        vodCount: vodTotal,
        seriesCount: seriesTotal,
        epgCount: epgTotal,
        error: errors.join('; '),
      );
    } finally {
      elapsedTimer?.cancel();
      for (final key in lockedProviders) {
        _inFlightProviders.remove(key);
      }
      FloxIptvIngestionService.clearCancelToken(cancelToken);
      if (identical(_activeSyncCancelToken, cancelToken)) {
        _activeSyncCancelToken = null;
      }
      if (showForegroundProgress) {
        isSyncing.value = false;
        FloxIptvIngestionStore.isSyncing = false;
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: false,
          phaseLabel: (wasCancelled || FloxIptvIngestionStore.stopRequested)
              ? 'Update cancelled'
              : 'Idle',
          processedCount: liveTotal + vodTotal + seriesTotal,
          elapsedSeconds: sw.elapsed.inSeconds,
        );
      }
      revision.value++;
    }
  }

  Future<Map<String, String>> _fetchXtreamCatMap(
    String url, {
    String customHeader = '',
  }) async {
    final map = <String, String>{};
    try {
      final res = await FloxIptvIngestionService.resilientGet(
        url,
        customHeader: customHeader,
        useStreamHeaders: true,
        timeout: const Duration(seconds: 20),
      );
      if (res.statusCode == 200) {
        final list = FloxIptvIngestionService.decodeJsonListStatic(res.bodyBytes);
        for (final item in list) {
          if (item is Map) {
            final cid = (item['category_id'] ?? '').toString().trim();
            final cname = (item['category_name'] ?? '').toString().trim();
            if (cid.isNotEmpty && cname.isNotEmpty) {
              map[cid] = cname;
            }
          }
        }
      }
    } catch (_) {}
    return map;
  }

  /// Hydrates SQLite tables once from in-memory [FloxIptvIngestionStore.entries]
  /// when SQLite is empty (e.g. migrating existing users on first launch).
  Future<void> seedFromLegacyEntriesIfEmpty(List<IptvChannelEntry> entries) async {
    if (entries.isEmpty) return;
    final counts = await getCounts();
    if (counts.live > 0 || counts.movies > 0 || counts.series > 0) return;

    final liveRows = <Map<String, Object?>>[];
    final movieRows = <Map<String, Object?>>[];
    final seriesRows = <Map<String, Object?>>[];

    for (int i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (e.mediaKind == 'live') {
        final cls = computeSportsClassification(e.name, e.group);
        liveRows.add({
          'id': e.id,
          'num': int.tryParse(e.number) ?? (liveRows.length + 1),
          'name': e.name,
          'name_lower': e.name.toLowerCase(),
          'group_name': e.group,
          'group_lower': e.group.toLowerCase(),
          'source_name': e.sourceName,
          'logo': e.backdropUrl,
          'stream_url': e.streamUrl,
          'epg_channel_id': '',
          'xtream_base_url': e.xtreamBaseUrl,
          'xtream_user': e.xtreamUsername,
          'xtream_pass': e.xtreamPassword,
          'xtream_stream_id': e.xtreamStreamId,
          'custom_header': e.customHeader,
          'is_restricted': e.isRestricted ? 1 : 0,
          'sort_index': liveRows.length,
          'region_tag': cls.regionTag,
          'sports_tags': cls.sportsTags,
        });
      } else if (e.mediaKind == 'movie') {
        movieRows.add({
          'id': e.id,
          'name': e.name,
          'name_lower': e.name.toLowerCase(),
          'category_id': '',
          'group_name': e.group,
          'group_lower': e.group.toLowerCase(),
          'source_name': e.sourceName,
          'poster': e.backdropUrl,
          'backdrop': e.backdropUrl,
          'stream_url': e.streamUrl,
          'container_ext': 'mp4',
          'rating': '',
          'release_date': '',
          'duration': '',
          'genre': e.group,
          'plot': e.epgSynopsis,
          'added_ts': 0,
          'xtream_base_url': e.xtreamBaseUrl,
          'xtream_user': e.xtreamUsername,
          'xtream_pass': e.xtreamPassword,
          'xtream_stream_id': e.xtreamStreamId,
          'custom_header': e.customHeader,
          'is_hidden': 0,
          'sort_index': movieRows.length,
        });
      } else if (e.mediaKind == 'series') {
        seriesRows.add({
          'id': e.id,
          'name': e.name,
          'name_lower': e.name.toLowerCase(),
          'category_id': '',
          'group_name': e.group,
          'group_lower': e.group.toLowerCase(),
          'source_name': e.sourceName,
          'poster': e.backdropUrl,
          'backdrop': e.backdropUrl,
          'rating': '',
          'release_date': '',
          'genre': e.group,
          'plot': e.epgSynopsis,
          'added_ts': 0,
          'xtream_base_url': e.xtreamBaseUrl,
          'xtream_user': e.xtreamUsername,
          'xtream_pass': e.xtreamPassword,
          'xtream_series_id': e.xtreamSeriesId,
          'custom_header': e.customHeader,
          'is_hidden': 0,
          'sort_index': seriesRows.length,
        });
      }
    }

    if (liveRows.isNotEmpty) await _batchInsertTable('live_channels', liveRows);
    if (movieRows.isNotEmpty) await _batchInsertTable('vod_movies', movieRows);
    if (seriesRows.isNotEmpty) await _batchInsertTable('vod_series', seriesRows);
    revision.value++;
  }

  Future<({int live, int movies, int series, int epg})> getCounts() async {
    final db = await _getDb();
    if (db == null) {
      return (
        live: _memLive.length,
        movies: _memMovies.length,
        series: _memSeries.length,
        epg: _memEpg.length,
      );
    }
    final l = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM live_channels')) ??
        0;
    final m = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM vod_movies WHERE is_hidden = 0')) ??
        0;
    final s = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM vod_series WHERE is_hidden = 0')) ??
        0;
    final e = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM epg_programs')) ??
        0;
    return (live: l, movies: m, series: s, epg: e);
  }

  /// Queries distinct synced IPTV providers (`source_name`) with live channel counts.
  Future<List<({String providerName, int count})>> queryLiveProviders() async {
    final db = await _getDb();
    if (db == null) {
      final counts = <String, int>{};
      for (final row in _memLive) {
        final src = (row['source_name'] ?? 'OmiaTV IPTV').toString().trim();
        final label = src.isEmpty ? 'OmiaTV IPTV' : src;
        counts[label] = (counts[label] ?? 0) + 1;
      }
      final list = [
        for (final e in counts.entries) (providerName: e.key, count: e.value),
      ];
      list.sort((a, b) => b.count.compareTo(a.count));
      return list;
    }

    final rows = await db.rawQuery('''
      SELECT source_name, COUNT(*) AS cnt
      FROM live_channels
      GROUP BY source_name
      ORDER BY cnt DESC
    ''');
    return rows.map((r) {
      final src = (r['source_name'] ?? 'OmiaTV IPTV').toString().trim();
      return (
        providerName: src.isEmpty ? 'OmiaTV IPTV' : src,
        count: (r['cnt'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  /// Queries distinct Live TV category groups with channel counts, pinned-first.
  Future<List<FloxGroupCount>> queryLiveGroups({String providerName = ''}) async {
    final pinned = await getPinnedGroups('live');
    final normProvider = providerName.trim();
    final filterProvider =
        normProvider.isNotEmpty && normProvider != 'All';
    final db = await _getDb();
    if (db == null) {
      final counts = <String, int>{};
      final display = <String, String>{};
      for (final row in _memLive) {
        if (filterProvider &&
            (row['source_name'] ?? '').toString().trim() != normProvider) {
          continue;
        }
        final g = (row['group_name'] ?? 'Live TV').toString();
        final gl = g.toLowerCase();
        display[gl] = g;
        counts[gl] = (counts[gl] ?? 0) + 1;
      }
      final list = [
        for (final entry in counts.entries)
          FloxGroupCount(
            name: display[entry.key]!,
            count: entry.value,
            isPinned: pinned.contains(entry.key),
          ),
      ];
      list.sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      if (!ParentalControlService.instance.isAdultUnlocked) {
        return list
            .where((g) => !ParentalControlService.instance.isAdultIptvText(g.name))
            .toList();
      }
      return list;
    }

    final rows = filterProvider
        ? await db.rawQuery('''
            SELECT group_name, group_lower, COUNT(*) AS cnt
            FROM live_channels
            WHERE source_name = ?
            GROUP BY group_lower
            ORDER BY cnt DESC
          ''', [normProvider])
        : await db.rawQuery('''
            SELECT group_name, group_lower, COUNT(*) AS cnt
            FROM live_channels
            GROUP BY group_lower
            ORDER BY cnt DESC
          ''');
    final list = rows.map((r) {
      final gl = (r['group_lower'] ?? '').toString();
      return FloxGroupCount(
        name: (r['group_name'] ?? 'Live TV').toString(),
        count: (r['cnt'] as num?)?.toInt() ?? 0,
        isPinned: pinned.contains(gl),
      );
    }).toList();
    list.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.count.compareTo(a.count);
    });
    if (!ParentalControlService.instance.isAdultUnlocked) {
      return list
          .where((g) => !ParentalControlService.instance.isAdultIptvText(g.name))
          .toList();
    }
    return list;
  }

  /// Indexed SQLite Live TV query (`<15ms`) supporting category, Favorites,
  /// Recently Watched, search, and 3-tier cascading Sports filter (`Region` -> `League`).
  Future<({List<IptvChannelEntry> channels, int total})> queryLiveChannels({
    String group = 'All',
    String providerName = '',
    String country = 'All Countries',
    bool favoritesOnly = false,
    bool recentlyWatchedOnly = false,
    bool sportsOnly = false,
    String sportsRegion = 'All Regions',
    String sportsLeague = 'All Sports',
    String search = '',
    int limit = 120,
    int offset = 0,
  }) async {
    final db = await _getDb();
    final nowUtc = DateTime.now().toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final normSearch = search.trim().toLowerCase();
    final normProvider = providerName.trim();
    final filterProvider =
        normProvider.isNotEmpty && normProvider != 'All';

    String leagueToken = '';
    if (sportsOnly && sportsLeague != 'All Sports') {
      final l = sportsLeague.toLowerCase();
      if (l.contains('nfl')) {
        leagueToken = 'NFL';
      } else if (l.contains('nba')) {
        leagueToken = 'NBA';
      } else if (l.contains('cricket')) {
        leagueToken = 'CRICKET';
      } else if (l.contains('tennis')) {
        leagueToken = 'TENNIS';
      } else if (l.contains('football') || l.contains('soccer')) {
        leagueToken = 'FOOTBALL';
      } else if (l.contains('motor')) {
        leagueToken = 'MOTORSPORT';
      }
    }

    String regionCode = '';
    final effectiveRegion = (country.isNotEmpty &&
            country != 'All' &&
            country != 'All Countries')
        ? country
        : (sportsOnly && sportsRegion != 'All Regions' ? sportsRegion : '');
    if (effectiveRegion.isNotEmpty) {
      regionCode = switch (effectiveRegion) {
        'India' => 'IN',
        'Global' => 'GLOBAL',
        _ => effectiveRegion.toUpperCase(),
      };
    }

    if (db == null) {
      var list = List<Map<String, Object?>>.from(_memLive);
      if (!ParentalControlService.instance.isAdultUnlocked) {
        list = list.where((r) {
          if (((r['is_restricted'] as num?)?.toInt() ?? 0) == 1) return false;
          final n = (r['name'] ?? '').toString();
          final g = (r['group_name'] ?? '').toString();
          return !ParentalControlService.instance.isAdultIptvText(n) &&
              !ParentalControlService.instance.isAdultIptvText(g);
        }).toList();
      }
      if (filterProvider) {
        list = list
            .where((r) => (r['source_name'] ?? '').toString().trim() == normProvider)
            .toList();
      }
      if (favoritesOnly) {
        list = list.where((r) => _memFavorites.containsKey(r['id'])).toList();
      }
      if (recentlyWatchedOnly) {
        list = list.where((r) => _memHistory.containsKey(r['id'])).toList();
      }
      if (regionCode.isNotEmpty) {
        list = list
            .where((r) => (r['region_tag'] ?? '') == regionCode)
            .toList();
      }
      if (sportsOnly) {
        list = list
            .where((r) => (r['sports_tags'] ?? '').toString().contains('SPORTS'))
            .toList();
        if (leagueToken.isNotEmpty) {
          list = list
              .where((r) => (r['sports_tags'] ?? '').toString().contains(leagueToken))
              .toList();
        }
      } else if (group != 'All' && group != 'All channels' && group != 'Sports') {
        final gl = group.toLowerCase();
        list = list.where((r) => (r['group_lower'] ?? '') == gl).toList();
      }
      if (normSearch.isNotEmpty) {
        list = list
            .where((r) =>
                (r['name_lower'] ?? '').toString().contains(normSearch) ||
                (r['group_lower'] ?? '').toString().contains(normSearch))
            .toList();
      }
      final total = list.length;
      final slice = list.skip(offset).take(limit).toList();
      return (
        channels: [for (final r in slice) _mapLiveRowToEntry(r, const {}, nowUtc)],
        total: total,
      );
    }

    final whereParts = <String>[];
    final args = <Object?>[];

    if (filterProvider) {
      whereParts.add('source_name = ?');
      args.add(normProvider);
    }
    if (favoritesOnly) {
      whereParts.add("id IN (SELECT item_id FROM favorites WHERE kind = 'live')");
    }
    if (recentlyWatchedOnly) {
      whereParts.add("id IN (SELECT item_id FROM watch_history WHERE kind = 'live')");
    }
    if (regionCode.isNotEmpty) {
      whereParts.add('region_tag = ?');
      args.add(regionCode);
    }
    if (sportsOnly) {
      whereParts.add("sports_tags LIKE '%SPORTS%'");
      if (leagueToken.isNotEmpty) {
        whereParts.add('sports_tags LIKE ?');
        args.add('%$leagueToken%');
      }
    } else if (group.isNotEmpty &&
        group != 'All' &&
        group != 'All channels' &&
        group != 'Favorites' &&
        group != 'Recently watched' &&
        group != 'Sports') {
      whereParts.add('group_lower = ?');
      args.add(group.toLowerCase());
    }
    if (normSearch.isNotEmpty) {
      whereParts.add('(name_lower LIKE ? OR group_lower LIKE ?)');
      args.add('%$normSearch%');
      args.add('%$normSearch%');
    }

    final whereSql = whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final total = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM live_channels $whereSql', args),
        ) ??
        0;

    final rows = await db.rawQuery(
      'SELECT * FROM live_channels $whereSql ORDER BY sort_index ASC LIMIT ? OFFSET ?',
      [...args, limit, offset],
    );

    // Hydrate active/next EPG program for just this visible slice cleanly!
    final epgKeys = <String>{};
    for (final r in rows) {
      final eid = (r['epg_channel_id'] ?? '').toString().trim().toLowerCase();
      if (eid.isNotEmpty) epgKeys.add(eid);
      final nameL = (r['name_lower'] ?? '').toString().trim();
      if (nameL.isNotEmpty) epgKeys.add(nameL);
    }
    final epgMap = <String, List<FloxEpgProgram>>{};
    if (epgKeys.isNotEmpty) {
      final keyList = epgKeys.take(160).toList();
      final placeholders = List.filled(keyList.length, '?').join(',');
      final epgRows = await db.rawQuery(
        '''
        SELECT channel_key_lower, channel_id, title, description, start_ms, stop_ms
        FROM epg_programs
        WHERE channel_key_lower IN ($placeholders) AND stop_ms >= ?
        ORDER BY start_ms ASC
        LIMIT 400
        ''',
        [...keyList, nowMs],
      );
      for (final er in epgRows) {
        final key = (er['channel_key_lower'] ?? '').toString();
        epgMap.putIfAbsent(key, () => []).add(
              FloxEpgProgram(
                channelId: (er['channel_id'] ?? '').toString(),
                title: (er['title'] ?? '').toString(),
                description: (er['description'] ?? '').toString(),
                startUtc: DateTime.fromMillisecondsSinceEpoch(
                  (er['start_ms'] as num?)?.toInt() ?? 0,
                  isUtc: true,
                ),
                stopUtc: DateTime.fromMillisecondsSinceEpoch(
                  (er['stop_ms'] as num?)?.toInt() ?? 0,
                  isUtc: true,
                ),
              ),
            );
      }
    }

    final rawChannels = [
      for (final r in rows) _mapLiveRowToEntry(r, epgMap, nowUtc),
    ];
    if (!ParentalControlService.instance.isAdultUnlocked) {
      final filtered = rawChannels.where((c) {
        if (c.maturity == 'TV-MA') return false;
        return !ParentalControlService.instance.isAdultIptvText(c.name) &&
            !ParentalControlService.instance.isAdultIptvText(c.group) &&
            !ParentalControlService.instance.isAdultIptvText(c.currentProgram);
      }).toList();
      return (channels: filtered, total: total);
    }
    return (
      channels: rawChannels,
      total: total,
    );
  }

  IptvChannelEntry _mapLiveRowToEntry(
    Map<String, Object?> r,
    Map<String, List<FloxEpgProgram>> epgMap,
    DateTime nowUtc,
  ) {
    final epgId = (r['epg_channel_id'] ?? '').toString().trim().toLowerCase();
    final nameLower = (r['name_lower'] ?? '').toString().trim();
    final progs = epgMap[epgId] ?? epgMap[nameLower] ?? const <FloxEpgProgram>[];

    String curProg = 'Live Broadcast';
    String curRange = 'LIVE';
    String nextProg = 'Scheduled Guide';
    String synopsis = '${SportsChannelMatcher.sanitizeProviderLabel((r['source_name'] ?? '').toString())} • ${r['group_name'] ?? 'Live TV'}';
    double progFrac = 0.5;

    if (progs.isNotEmpty) {
      final activeIdx = progs.indexWhere(
        (p) => !p.startUtc.isAfter(nowUtc) && p.stopUtc.isAfter(nowUtc),
      );
      if (activeIdx >= 0) {
        final cur = progs[activeIdx];
        curProg = cur.title;
        curRange = cur.formattedRange();
        progFrac = cur.progressAt(nowUtc);
        if (cur.description.isNotEmpty) synopsis = cur.description;
        if (activeIdx + 1 < progs.length) {
          final nxt = progs[activeIdx + 1];
          nextProg = '${nxt.formattedStart()} ${nxt.title}';
        }
      } else {
        curProg = '${progs.first.formattedStart()} ${progs.first.title}';
        curRange = progs.first.formattedRange();
        progFrac = 0.0;
      }
    }

    return IptvChannelEntry(
      id: (r['id'] ?? '').toString(),
      number: (r['num'] ?? 1).toString(),
      name: (r['name'] ?? '').toString(),
      group: (r['group_name'] ?? 'Live TV').toString(),
      sourceName: SportsChannelMatcher.sanitizeProviderLabel(
        (r['source_name'] ?? '').toString(),
      ),
      mediaKind: 'live',
      maturity: ((r['is_restricted'] as num?)?.toInt() ?? 0) == 1 ? 'TV-MA' : 'LIVE',
      streamUrl: (r['stream_url'] ?? '').toString(),
      backdropUrl: (r['logo'] ?? '').toString(),
      currentProgram: curProg,
      currentTimeRange: curRange,
      nextProgram: nextProg,
      epgSynopsis: synopsis,
      progress: progFrac,
      isLive: true,
      isRestricted: ((r['is_restricted'] as num?)?.toInt() ?? 0) == 1,
      xtreamBaseUrl: (r['xtream_base_url'] ?? '').toString(),
      xtreamUsername: (r['xtream_user'] ?? '').toString(),
      xtreamPassword: (r['xtream_pass'] ?? '').toString(),
      xtreamStreamId: (r['xtream_stream_id'] ?? '').toString(),
      customHeader: (r['custom_header'] ?? '').toString(),
    );
  }

  /// Queries only `tv_archive`-enabled Live TV channels for the Catch-up screen.
  Future<({List<({IptvChannelEntry channel, int archiveDays})> items, int total})>
      queryCatchupChannels({
    String providerName = 'All',
    String country = 'All',
    String sport = 'All',
    String search = '',
    int limit = 250,
  }) async {
    final db = await _getDb();
    if (db == null) {
      return (
        items: const <({IptvChannelEntry channel, int archiveDays})>[],
        total: 0,
      );
    }
    final whereParts = <String>['tv_archive > 0'];
    final args = <Object>[];
    final normProvider = providerName.trim();
    if (normProvider.isNotEmpty && normProvider != 'All') {
      whereParts.add('source_name = ?');
      args.add(normProvider);
    }
    final normCountry = country.trim();
    if (normCountry.isNotEmpty && normCountry != 'All') {
      final mappedRegion = switch (normCountry.toUpperCase()) {
        'GLOBAL' => 'GLOBAL',
        'INDIA' || 'IN' => 'IN',
        _ => normCountry.toUpperCase(),
      };
      whereParts.add('region_tag = ?');
      args.add(mappedRegion);
    }
    final normSport = sport.trim().toLowerCase();
    if (normSport.isNotEmpty && normSport != 'all') {
      switch (normSport) {
        case 'american football':
          whereParts.add("sports_tags LIKE '%NFL%'");
          break;
        case 'basketball':
          whereParts.add("sports_tags LIKE '%NBA%'");
          break;
        case 'cricket':
          whereParts.add(
            "(sports_tags LIKE '%CRICKET%' OR name_lower LIKE '%cricket%' OR name_lower LIKE '%willow%' OR group_lower LIKE '%cricket%')",
          );
          break;
        case 'tennis':
          whereParts.add("sports_tags LIKE '%TENNIS%'");
          break;
        case 'football':
          whereParts.add("sports_tags LIKE '%FOOTBALL%'");
          break;
        case 'motor racing':
          whereParts.add("sports_tags LIKE '%MOTORSPORT%'");
          break;
        case 'boxing':
          whereParts.add(
            "(name_lower LIKE '%boxing%' OR name_lower LIKE '%dazn%' OR name_lower LIKE '%ppv%' OR group_lower LIKE '%boxing%')",
          );
          break;
        case 'fights':
          whereParts.add(
            "(name_lower LIKE '%ufc%' OR name_lower LIKE '%mma%' OR name_lower LIKE '%fight%' OR group_lower LIKE '%ufc%' OR group_lower LIKE '%fight%')",
          );
          break;
        default:
          whereParts.add('(name_lower LIKE ? OR group_lower LIKE ?)');
          args.add('%$normSport%');
          args.add('%$normSport%');
          break;
      }
    }
    final normSearch = search.trim().toLowerCase();
    if (normSearch.isNotEmpty) {
      whereParts.add('(name_lower LIKE ? OR group_lower LIKE ?)');
      args.add('%$normSearch%');
      args.add('%$normSearch%');
    }
    final whereSql = 'WHERE ${whereParts.join(' AND ')}';
    try {
      final total = Sqflite.firstIntValue(
            await db.rawQuery(
              'SELECT COUNT(*) FROM live_channels $whereSql',
              args,
            ),
          ) ??
          0;
      if (total == 0) {
        return (
          items: const <({IptvChannelEntry channel, int archiveDays})>[],
          total: 0,
        );
      }
      final rows = await db.rawQuery(
        'SELECT * FROM live_channels $whereSql ORDER BY sort_index ASC LIMIT ?',
        [...args, limit],
      );
      final items = [
        for (final r in rows)
          (
            channel: IptvChannelEntry(
              id: (r['id'] ?? '').toString(),
              number: (r['num'] ?? 1).toString(),
              name: (r['name'] ?? '').toString(),
              group: (r['group_name'] ?? 'Live TV').toString(),
              sourceName: (r['source_name'] ?? 'OmiaTV').toString(),
              mediaKind: 'live',
              maturity: ((r['is_restricted'] as num?)?.toInt() ?? 0) == 1
                  ? 'TV-MA'
                  : 'LIVE',
              streamUrl: (r['stream_url'] ?? '').toString(),
              backdropUrl: (r['logo'] ?? '').toString(),
              currentProgram: 'Catch-up Available',
              currentTimeRange: 'ARCHIVE',
              nextProgram: '',
              epgSynopsis: '',
              progress: 0.0,
              isLive: true,
              isRestricted: ((r['is_restricted'] as num?)?.toInt() ?? 0) == 1,
              xtreamBaseUrl: (r['xtream_base_url'] ?? '').toString(),
              xtreamUsername: (r['xtream_user'] ?? '').toString(),
              xtreamPassword: (r['xtream_pass'] ?? '').toString(),
              xtreamStreamId: (r['xtream_stream_id'] ?? '').toString(),
              customHeader: (r['custom_header'] ?? '').toString(),
            ),
            archiveDays: (r['tv_archive_duration'] as num?)?.toInt() ?? 0,
          ),
      ];
      return (items: items, total: total);
    } catch (_) {
      return (
        items: const <({IptvChannelEntry channel, int archiveDays})>[],
        total: 0,
      );
    }
  }

  /// Queries full EPG schedule for a single channel (used by Schedule-beside-list).
  Future<List<FloxEpgProgram>> queryChannelEpgSchedule(
    IptvChannelEntry channel, {
    int limit = 16,
  }) async {
    final db = await _getDb();
    final nowUtc = DateTime.now().toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;

    if (db != null) {
      final rows = await db.rawQuery(
        'SELECT epg_channel_id, name_lower FROM live_channels WHERE id = ? LIMIT 1',
        [channel.id],
      );
      final keys = <String>{channel.name.trim().toLowerCase()};
      if (rows.isNotEmpty) {
        final eid = (rows.first['epg_channel_id'] ?? '').toString().trim().toLowerCase();
        if (eid.isNotEmpty) keys.add(eid);
      }
      final placeholders = List.filled(keys.length, '?').join(',');
      final epgRows = await db.rawQuery(
        '''
        SELECT channel_id, title, description, start_ms, stop_ms
        FROM epg_programs
        WHERE channel_key_lower IN ($placeholders) AND stop_ms >= ?
        ORDER BY start_ms ASC
        LIMIT ?
        ''',
        [...keys, nowMs, limit],
      );
      if (epgRows.isNotEmpty) {
        final mapped = epgRows
            .map((er) => FloxEpgProgram(
                  channelId: (er['channel_id'] ?? '').toString(),
                  title: (er['title'] ?? '').toString(),
                  description: (er['description'] ?? '').toString(),
                  startUtc: DateTime.fromMillisecondsSinceEpoch(
                    (er['start_ms'] as num?)?.toInt() ?? 0,
                    isUtc: true,
                  ),
                  stopUtc: DateTime.fromMillisecondsSinceEpoch(
                    (er['stop_ms'] as num?)?.toInt() ?? 0,
                    isUtc: true,
                  ),
                ))
            .toList();
        if (!ParentalControlService.instance.isAdultUnlocked) {
          return mapped
              .where((p) =>
                  !ParentalControlService.instance.isAdultIptvText(p.title))
              .toList();
        }
        return mapped;
      }
    }

    // Fallback: live fetch short EPG if Xtream credentials are present
    if (channel.xtreamBaseUrl.isNotEmpty && channel.xtreamStreamId.isNotEmpty) {
      final shortEpg = await FloxIptvIngestionService.fetchXtreamShortEpg(
        serverUrl: channel.xtreamBaseUrl,
        username: channel.xtreamUsername,
        password: channel.xtreamPassword,
        streamId: channel.xtreamStreamId,
        customHeader: channel.customHeader,
      );
      if (shortEpg != null) {
        final baseNow = nowUtc;
        return [
          FloxEpgProgram(
            channelId: channel.id,
            title: shortEpg.currentProgram,
            description: shortEpg.synopsis,
            startUtc: baseNow.subtract(const Duration(minutes: 25)),
            stopUtc: baseNow.add(const Duration(minutes: 35)),
          ),
          if (shortEpg.nextProgram.isNotEmpty)
            FloxEpgProgram(
              channelId: channel.id,
              title: shortEpg.nextProgram,
              description: shortEpg.synopsis,
              startUtc: baseNow.add(const Duration(minutes: 35)),
              stopUtc: baseNow.add(const Duration(minutes: 95)),
            ),
        ];
      }
    }

    // Clean current/upcoming synthetic slot when provider supplies no XMLTV feed
    final hourStart = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
      nowUtc.hour,
    );
    return [
      FloxEpgProgram(
        channelId: channel.id,
        title: channel.currentProgram,
        description: channel.epgSynopsis,
        startUtc: hourStart,
        stopUtc: hourStart.add(const Duration(hours: 1)),
      ),
      FloxEpgProgram(
        channelId: channel.id,
        title: channel.nextProgram,
        description: '${channel.group} • Live Broadcast',
        startUtc: hourStart.add(const Duration(hours: 1)),
        stopUtc: hourStart.add(const Duration(hours: 2)),
      ),
    ];
  }

  // ==================== VOD (Movies & Series) ====================

  Future<List<FloxGroupCount>> queryVodGroups(String kind) async {
    final table = kind == 'series' ? 'vod_series' : 'vod_movies';
    final db = await _getDb();
    if (db == null) {
      final src = kind == 'series' ? _memSeries : _memMovies;
      final map = <String, int>{};
      final disp = <String, String>{};
      final catOrd = <String, int>{};
      final firstOrd = <String, int>{};
      for (final r in src) {
        if (((r['is_hidden'] as num?)?.toInt() ?? 0) == 1) continue;
        final g = (r['group_name'] ?? 'VOD').toString();
        final gl = g.toLowerCase();
        disp[gl] = g;
        map[gl] = (map[gl] ?? 0) + 1;
        final co = (r['cat_order'] as num?)?.toInt() ?? 999999;
        if (!catOrd.containsKey(gl) || co < catOrd[gl]!) catOrd[gl] = co;
        final so = (r['sort_index'] as num?)?.toInt() ?? 999999;
        if (!firstOrd.containsKey(gl) || so < firstOrd[gl]!) firstOrd[gl] = so;
      }
      final keys = map.keys.toList()
        ..sort((a, b) {
          final cCmp = (catOrd[a] ?? 999999).compareTo(catOrd[b] ?? 999999);
          if (cCmp != 0) return cCmp;
          final sCmp = (firstOrd[a] ?? 999999).compareTo(firstOrd[b] ?? 999999);
          if (sCmp != 0) return sCmp;
          return (map[b] ?? 0).compareTo(map[a] ?? 0);
        });
      final groups = [
        for (final k in keys)
          FloxGroupCount(name: disp[k]!, count: map[k]!),
      ];
      if (!ParentalControlService.instance.isAdultUnlocked) {
        return groups
            .where((g) => !ParentalControlService.instance.isAdultIptvText(g.name))
            .toList();
      }
      return groups;
    }

    final rows = await db.rawQuery('''
      SELECT group_name, COUNT(*) AS cnt, MIN(cat_order) AS cat_ord, MIN(sort_index) AS first_order
      FROM $table
      WHERE is_hidden = 0
      GROUP BY group_lower
      ORDER BY cat_ord ASC, first_order ASC, cnt DESC
    ''');
    final groups = rows
        .map((r) => FloxGroupCount(
              name: (r['group_name'] ?? 'VOD').toString(),
              count: (r['cnt'] as num?)?.toInt() ?? 0,
            ))
        .toList();
    if (!ParentalControlService.instance.isAdultUnlocked) {
      return groups
          .where((g) => !ParentalControlService.instance.isAdultIptvText(g.name))
          .toList();
    }
    return groups;
  }

  /// Queries distinct VOD genres from `vod_movies` or `vod_series`.
  Future<List<String>> queryVodGenres(String kind) async {
    final table = kind == 'series' ? 'vod_series' : 'vod_movies';
    final db = await _getDb();
    final counts = <String, int>{};

    void collect(String raw) {
      if (raw.trim().isEmpty) return;
      for (final part in raw.split(RegExp(r'[,/|•]+'))) {
        final g = part.trim();
        if (g.length < 2 || g.length > 36) continue;
        if (!ParentalControlService.instance.isAdultUnlocked &&
            ParentalControlService.instance.isAdultIptvText(g)) {
          continue;
        }
        counts[g] = (counts[g] ?? 0) + 1;
      }
    }

    if (db == null) {
      final list = kind == 'series' ? _memSeries : _memMovies;
      for (final r in list) {
        collect((r['genre'] ?? '').toString());
      }
    } else {
      final rows = await db.rawQuery(
        "SELECT genre, COUNT(*) as cnt FROM $table WHERE is_hidden = 0 AND genre != '' GROUP BY genre ORDER BY cnt DESC LIMIT 120",
      );
      for (final r in rows) {
        final raw = (r['genre'] ?? '').toString();
        final cnt = (r['cnt'] as num?)?.toInt() ?? 1;
        for (final part in raw.split(RegExp(r'[,/|•]+'))) {
          final g = part.trim();
          if (g.length < 2 || g.length > 36) continue;
          if (!ParentalControlService.instance.isAdultUnlocked &&
              ParentalControlService.instance.isAdultIptvText(g)) {
            continue;
          }
          counts[g] = (counts[g] ?? 0) + cnt;
        }
      }
    }

    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final byCnt = b.value.compareTo(a.value);
        return byCnt != 0 ? byCnt : a.key.compareTo(b.key);
      });
    return sorted.take(40).map((e) => e.key).toList();
  }

  static List<String> _languageMatchTokens(String language) {
    switch (language.toLowerCase()) {
      case 'english':
        return const ['english', '| en', 'en |', '(en)', '[en]', 'usa', 'uk'];
      case 'spanish':
        return const ['spanish', 'español', 'espanol', 'latino', 'castellano', '| es', 'es |', '(es)'];
      case 'hindi':
        return const ['hindi', 'bollywood', '| hi', 'hi |', '(hi)'];
      case 'telugu':
        return const ['telugu', 'tollywood', '| te', 'te |', '(te)'];
      case 'tamil':
        return const ['tamil', 'kollywood', '| ta', 'ta |', '(ta)'];
      case 'korean':
        return const ['korean', 'kdrama', 'k-drama', '| ko', 'ko |', '(ko)'];
      case 'japanese':
        return const ['japanese', 'anime', '| ja', 'ja |', '(ja)', '(jp)'];
      case 'french':
        return const ['french', 'français', 'francais', '| fr', 'fr |', '(fr)'];
      case 'arabic':
        return const ['arabic', '| ar', 'ar |', '(ar)'];
      default:
        return [language.toLowerCase()];
    }
  }

  static bool _matchesYearFilter(String releaseDate, String yearFilter) {
    if (yearFilter == 'All' || yearFilter.isEmpty) return true;
    final m = RegExp(r'\b(19|20)\d{2}\b').firstMatch(releaseDate);
    if (m == null) return false;
    final y = int.tryParse(m.group(0)!) ?? 0;
    if (y == 0) return false;
    switch (yearFilter) {
      case '2010s':
        return y >= 2010 && y <= 2019;
      case '2000s':
        return y >= 2000 && y <= 2009;
      case 'Classic':
        return y < 2000;
      default:
        final exact = int.tryParse(yearFilter);
        return exact != null && y == exact;
    }
  }

  /// Fast indexed SQLite query for Provider Movies or Series with:
  /// - `filterMode`: `'all'` | `'recent'` | `'hidden'` | `'favorites'`
  /// - `sortBy`: `'recent'` (default) | `'title_asc'` | `'title_desc'` | `'rating_desc'` | `'year_desc'`
  /// - `genre`, `year`, `minRating`, `language` Discovery-style filters
  Future<({List<FloxVodItem> items, int total})> queryVodItems({
    required String kind,
    String group = 'All',
    String filterMode = 'all',
    String sortBy = 'recent',
    String genre = 'All',
    String year = 'All',
    double minRating = 0,
    String language = 'All',
    String search = '',
    String startsWithLetter = '',
    String sourceName = '',
    int limit = 60,
    int offset = 0,
  }) async {
    final table = kind == 'series' ? 'vod_series' : 'vod_movies';
    final idCol = kind == 'series' ? 'xtream_series_id' : 'xtream_stream_id';
    final effectiveSort = filterMode == 'recent' ? 'recent' : sortBy;
    final db = await _getDb();
    final normSearch = search.trim().toLowerCase();
    final normSource = sourceName.trim().toLowerCase();
    final letter = startsWithLetter.trim().toLowerCase();
    final normGenre = genre.trim().toLowerCase();
    final langTokens = (language.isNotEmpty && language != 'All')
        ? _languageMatchTokens(language)
        : const <String>[];

    int extractIdNum(Map<String, Object?> r) =>
        int.tryParse((r[idCol] ?? '').toString()) ?? 0;

    if (db == null) {
      var list = List<Map<String, Object?>>.from(
        kind == 'series' ? _memSeries : _memMovies,
      );
      if (!ParentalControlService.instance.isAdultUnlocked) {
        list = list.where((r) {
          final n = (r['name'] ?? '').toString();
          final g = (r['group_name'] ?? '').toString();
          final gen = (r['genre'] ?? '').toString();
          return !ParentalControlService.instance.isAdultIptvText(n) &&
              !ParentalControlService.instance.isAdultIptvText(g) &&
              !ParentalControlService.instance.isAdultIptvText(gen);
        }).toList();
      }
      if (filterMode == 'hidden') {
        list = list.where((r) => ((r['is_hidden'] as num?)?.toInt() ?? 0) == 1).toList();
      } else {
        list = list.where((r) => ((r['is_hidden'] as num?)?.toInt() ?? 0) == 0).toList();
      }
      if (filterMode == 'favorites') {
        list = list.where((r) => _memFavorites.containsKey(r['id'])).toList();
      }
      if (normSource.isNotEmpty) {
        list = list
            .where((r) =>
                (r['source_name'] ?? '').toString().trim().toLowerCase() ==
                normSource)
            .toList();
      }
      if (group != 'All' && group.isNotEmpty) {
        if (group.startsWith('__PREFIX__:')) {
          final pref = group.substring('__PREFIX__:'.length).trim().toLowerCase();
          final vodPrefixRx = RegExp(r'^vod\s*(?:\||:|—|–|-|/)\s*');
          list = list.where((r) {
            final rawGl = (r['group_lower'] ?? '').toString().trim();
            final gl = rawGl.replaceFirst(vodPrefixRx, '').trim();
            return gl == pref ||
                gl.startsWith('$pref|') ||
                gl.startsWith('$pref |') ||
                gl.startsWith('$pref -') ||
                gl.startsWith('$pref:') ||
                gl.startsWith('$pref :');
          }).toList();
        } else {
          final gl = group.toLowerCase();
          list = list.where((r) => (r['group_lower'] ?? '') == gl).toList();
        }
      }
      if (normGenre.isNotEmpty && normGenre != 'all' && normGenre != 'all genres') {
        final aliases = FloxGenres.matchAliasesFor(normGenre);
        list = list.where((r) {
          final hay =
              '${(r['genre'] ?? '').toString().toLowerCase()} ${(r['group_lower'] ?? '').toString()}';
          return aliases.any(hay.contains);
        }).toList();
      }
      if (year.isNotEmpty && year != 'All') {
        list = list
            .where((r) => _matchesYearFilter((r['release_date'] ?? '').toString(), year))
            .toList();
      }
      if (minRating < 0) {
        list = list
            .where((r) =>
                (double.tryParse((r['rating'] ?? '').toString()) ?? 0.0) <= 0.0)
            .toList();
      } else if (minRating > 0) {
        list = list
            .where((r) =>
                (double.tryParse((r['rating'] ?? '').toString()) ?? 0.0) >= minRating)
            .toList();
      }
      if (langTokens.isNotEmpty) {
        list = list.where((r) {
          final hay =
              '${r['group_lower'] ?? ''} ${r['name_lower'] ?? ''} ${(r['genre'] ?? '').toString().toLowerCase()}';
          return langTokens.any(hay.contains);
        }).toList();
      }
      if (normSearch.isNotEmpty) {
        list = list
            .where((r) => (r['name_lower'] ?? '').toString().contains(normSearch))
            .toList();
      }
      if (letter.isNotEmpty) {
        if (letter == '#') {
          list = list
              .where((r) => RegExp(r'^[^a-z]').hasMatch((r['name_lower'] ?? '').toString()))
              .toList();
        } else {
          list = list
              .where((r) => (r['name_lower'] ?? '').toString().startsWith(letter))
              .toList();
        }
      }
      switch (effectiveSort) {
        case 'title_asc':
          list.sort((a, b) =>
              (a['name_lower'] ?? '').toString().compareTo((b['name_lower'] ?? '').toString()));
          break;
        case 'title_desc':
          list.sort((a, b) =>
              (b['name_lower'] ?? '').toString().compareTo((a['name_lower'] ?? '').toString()));
          break;
        case 'rating_desc':
          list.sort((a, b) =>
              (double.tryParse((b['rating'] ?? '').toString()) ?? 0.0)
                  .compareTo(double.tryParse((a['rating'] ?? '').toString()) ?? 0.0));
          break;
        case 'year_desc':
          list.sort((a, b) =>
              (b['release_date'] ?? '').toString().compareTo((a['release_date'] ?? '').toString()));
          break;
        case 'recent':
        default:
          list.sort((a, b) {
            final tsCmp = ((b['added_ts'] as num?)?.toInt() ?? 0)
                .compareTo((a['added_ts'] as num?)?.toInt() ?? 0);
            if (tsCmp != 0) return tsCmp;
            final idCmp = extractIdNum(b).compareTo(extractIdNum(a));
            if (idCmp != 0) return idCmp;
            return ((a['sort_index'] as num?)?.toInt() ?? 0)
                .compareTo((b['sort_index'] as num?)?.toInt() ?? 0);
          });
          break;
      }
      final total = list.length;
      return (
        items: [for (final r in list.skip(offset).take(limit)) FloxVodItem.fromDb(r, kind)],
        total: total,
      );
    }

    final whereParts = <String>[];
    final args = <Object?>[];

    if (filterMode == 'hidden') {
      whereParts.add('is_hidden = 1');
    } else {
      whereParts.add('is_hidden = 0');
    }

    if (filterMode == 'favorites') {
      whereParts.add("id IN (SELECT item_id FROM favorites WHERE kind = ?)");
      args.add(kind);
    }

    if (normSource.isNotEmpty) {
      whereParts.add('LOWER(source_name) = ?');
      args.add(normSource);
    }

    if (group.isNotEmpty && group != 'All') {
      if (group.startsWith('__PREFIX__:')) {
        final pref = group.substring('__PREFIX__:'.length).trim().toLowerCase();
        whereParts.add(
          '(group_lower = ? OR group_lower LIKE ? OR group_lower LIKE ? OR group_lower LIKE ? OR group_lower LIKE ? OR group_lower LIKE ? OR group_lower LIKE ? OR group_lower LIKE ? OR group_lower LIKE ? OR group_lower LIKE ?)',
        );
        args.add(pref);
        args.add('$pref|%');
        args.add('$pref |%');
        args.add('$pref -%');
        args.add('$pref:%');
        args.add('$pref :%');
        args.add('vod | $pref%');
        args.add('vod|$pref%');
        args.add('vod - $pref%');
        args.add('vod: $pref%');
      } else {
        whereParts.add('group_lower = ?');
        args.add(group.toLowerCase());
      }
    }

    if (normGenre.isNotEmpty && normGenre != 'all' && normGenre != 'all genres') {
      final aliases = FloxGenres.matchAliasesFor(normGenre);
      final clauses = <String>[];
      for (final alias in aliases) {
        clauses.add('(LOWER(genre) LIKE ? OR group_lower LIKE ?)');
        args.add('%$alias%');
        args.add('%$alias%');
      }
      whereParts.add('(${clauses.join(' OR ')})');
    }

    if (year.isNotEmpty && year != 'All') {
      switch (year) {
        case '2010s':
          whereParts.add(
              "(release_date LIKE '%2010%' OR release_date LIKE '%2011%' OR release_date LIKE '%2012%' OR release_date LIKE '%2013%' OR release_date LIKE '%2014%' OR release_date LIKE '%2015%' OR release_date LIKE '%2016%' OR release_date LIKE '%2017%' OR release_date LIKE '%2018%' OR release_date LIKE '%2019%')");
          break;
        case '2000s':
          whereParts.add(
              "(release_date LIKE '%2000%' OR release_date LIKE '%2001%' OR release_date LIKE '%2002%' OR release_date LIKE '%2003%' OR release_date LIKE '%2004%' OR release_date LIKE '%2005%' OR release_date LIKE '%2006%' OR release_date LIKE '%2007%' OR release_date LIKE '%2008%' OR release_date LIKE '%2009%')");
          break;
        case 'Classic':
          whereParts.add("release_date LIKE '%19%'");
          break;
        default:
          whereParts.add('release_date LIKE ?');
          args.add('%$year%');
          break;
      }
    }

    if (minRating < 0) {
      whereParts.add(
        "(rating IS NULL OR TRIM(rating) = '' OR CAST(NULLIF(rating, '') AS REAL) <= 0)",
      );
    } else if (minRating > 0) {
      whereParts.add("CAST(NULLIF(rating, '') AS REAL) >= ?");
      args.add(minRating);
    }

    if (langTokens.isNotEmpty) {
      final tokenClauses = <String>[];
      for (final tok in langTokens) {
        tokenClauses.add('(group_lower LIKE ? OR name_lower LIKE ? OR LOWER(genre) LIKE ?)');
        args.add('%$tok%');
        args.add('%$tok%');
        args.add('%$tok%');
      }
      whereParts.add('(${tokenClauses.join(' OR ')})');
    }

    if (normSearch.isNotEmpty) {
      whereParts.add('(name_lower LIKE ? OR genre LIKE ?)');
      args.add('%$normSearch%');
      args.add('%$normSearch%');
    }

    if (letter.isNotEmpty) {
      if (letter == '#') {
        whereParts.add("name_lower NOT GLOB '[a-z]*'");
      } else {
        whereParts.add('name_lower LIKE ?');
        args.add('$letter%');
      }
    }

    final whereSql = whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final String orderSql;
    switch (effectiveSort) {
      case 'title_asc':
        orderSql = 'ORDER BY name_lower ASC';
        break;
      case 'title_desc':
        orderSql = 'ORDER BY name_lower DESC';
        break;
      case 'rating_desc':
        orderSql = "ORDER BY CAST(NULLIF(rating, '') AS REAL) DESC, added_ts DESC";
        break;
      case 'year_desc':
        orderSql = 'ORDER BY release_date DESC, added_ts DESC';
        break;
      case 'recent':
      default:
        orderSql = 'ORDER BY added_ts DESC, CAST($idCol AS INTEGER) DESC, sort_index ASC';
        break;
    }

    final total = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM $table $whereSql', args),
        ) ??
        0;

    final rows = await db.rawQuery(
      'SELECT * FROM $table $whereSql $orderSql LIMIT ? OFFSET ?',
      [...args, limit, offset],
    );

    final items = [for (final r in rows) FloxVodItem.fromDb(r, kind)];
    if (!ParentalControlService.instance.isAdultUnlocked) {
      final filtered = items
          .where((v) =>
              !ParentalControlService.instance.isAdultIptvText(v.name) &&
              !ParentalControlService.instance.isAdultIptvText(v.group) &&
              !ParentalControlService.instance.isAdultIptvText(v.genre))
          .toList();
      return (items: filtered, total: total);
    }
    return (
      items: items,
      total: total,
    );
  }

  /// Fetches Xtream `get_series_info` seasons + episodes for a Provider Series item,
  /// using in-memory + persistent [SharedPreferences] caching.
  Future<FloxVodSeriesDetails> fetchSeriesDetails(FloxVodItem series) async {
    final cached = _seriesInfoCache[series.id];
    if (cached != null && cached.seasons.isNotEmpty) return cached;

    final seasons = <FloxVodSeason>[];
    String plot = series.plot;
    String genre = series.genre;
    String releaseDate = series.releaseDate;
    String rating = series.rating;
    String backdropUrl = series.backdropUrl.isNotEmpty ? series.backdropUrl : series.posterUrl;

    if (series.xtreamBaseUrl.isNotEmpty && series.xtreamSeriesId.isNotEmpty) {
      try {
        final encUser = Uri.encodeComponent(series.xtreamUsername);
        final encPass = Uri.encodeComponent(series.xtreamPassword);
        final encSid = Uri.encodeComponent(series.xtreamSeriesId);
        final prefKey = '$_seriesInfoCachePrefPrefix${series.id}';
        final prefs = await SharedPreferences.getInstance();
        String rawJson = prefs.getString(prefKey) ?? '';

        if (rawJson.isEmpty) {
          final url =
              '${series.xtreamBaseUrl}/player_api.php?username=$encUser&password=$encPass&action=get_series_info&series_id=$encSid';
          final res = await FloxIptvIngestionService.resilientGet(
            url,
            customHeader: series.customHeader,
            useStreamHeaders: true,
            timeout: const Duration(seconds: 25),
          );
          if (res.statusCode == 200) {
            rawJson = utf8.decode(res.bodyBytes, allowMalformed: true);
            if (rawJson.length < 512000) {
              unawaited(prefs.setString(prefKey, rawJson));
            }
          }
        }

        if (rawJson.isNotEmpty) {
          final decoded = jsonDecode(rawJson);
          if (decoded is Map) {
            final info = decoded['info'];
            if (info is Map) {
              if ((info['plot'] ?? '').toString().trim().isNotEmpty) {
                plot = info['plot'].toString().trim();
              }
              if ((info['genre'] ?? '').toString().trim().isNotEmpty) {
                genre = info['genre'].toString().trim();
              }
              if ((info['releaseDate'] ?? '').toString().trim().isNotEmpty) {
                releaseDate = info['releaseDate'].toString().trim();
              }
              if ((info['rating'] ?? '').toString().trim().isNotEmpty) {
                rating = info['rating'].toString().trim();
              }
              final bp = info['backdrop_path'];
              if (bp is List && bp.isNotEmpty && bp.first.toString().trim().isNotEmpty) {
                backdropUrl = bp.first.toString().trim();
              }
            }

            final rawEpisodes = decoded['episodes'];
            if (rawEpisodes is Map) {
              final seasonKeys = rawEpisodes.keys.toList()
                ..sort((a, b) => (int.tryParse(a.toString()) ?? 0)
                    .compareTo(int.tryParse(b.toString()) ?? 0));
              for (final sKey in seasonKeys) {
                final sNum = int.tryParse(sKey.toString()) ?? 1;
                final epListRaw = rawEpisodes[sKey];
                if (epListRaw is! List) continue;
                final episodes = <FloxVodEpisode>[];
                for (int i = 0; i < epListRaw.length; i++) {
                  final em = epListRaw[i];
                  if (em is! Map) continue;
                  final eid = (em['id'] ?? '').toString().trim();
                  if (eid.isEmpty) continue;
                  final epNum = int.tryParse((em['episode_num'] ?? (i + 1)).toString()) ?? (i + 1);
                  final epTitle = (em['title'] ?? 'Episode $epNum').toString().trim();
                  final ext = ((em['container_extension'] ?? 'mp4').toString().trim())
                      .ifEmpty('mp4');
                  final epInfo = em['info'] is Map ? (em['info'] as Map) : const {};
                  final epPlot = (epInfo['plot'] ?? '').toString().trim();
                  final epDur = (epInfo['duration'] ?? '').toString().trim();
                  final epStill = (epInfo['movie_image'] ?? '').toString().trim();
                  final streamUrl =
                      '${series.xtreamBaseUrl}/series/$encUser/$encPass/$eid.$ext';
                  episodes.add(
                    FloxVodEpisode(
                      id: eid,
                      seasonNumber: sNum,
                      episodeNumber: epNum,
                      title: epTitle,
                      plot: epPlot,
                      duration: epDur,
                      stillUrl: epStill,
                      streamUrl: streamUrl,
                      containerExt: ext,
                    ),
                  );
                }
                if (episodes.isNotEmpty) {
                  seasons.add(
                    FloxVodSeason(
                      seasonNumber: sNum,
                      title: 'Season $sNum',
                      episodes: episodes,
                    ),
                  );
                }
              }
            } else if (rawEpisodes is List) {
              final bySeason = <int, List<FloxVodEpisode>>{};
              for (int i = 0; i < rawEpisodes.length; i++) {
                final em = rawEpisodes[i];
                if (em is! Map) continue;
                final eid = (em['id'] ?? '').toString().trim();
                if (eid.isEmpty) continue;
                final sNum =
                    int.tryParse((em['season'] ?? 1).toString()) ?? 1;
                final epNum =
                    int.tryParse((em['episode_num'] ?? (i + 1)).toString()) ??
                        (i + 1);
                final epTitle =
                    (em['title'] ?? 'Episode $epNum').toString().trim();
                final ext = ((em['container_extension'] ?? 'mp4')
                        .toString()
                        .trim())
                    .ifEmpty('mp4');
                final epInfo =
                    em['info'] is Map ? (em['info'] as Map) : const {};
                final streamUrl =
                    '${series.xtreamBaseUrl}/series/$encUser/$encPass/$eid.$ext';
                bySeason.putIfAbsent(sNum, () => []).add(
                      FloxVodEpisode(
                        id: eid,
                        seasonNumber: sNum,
                        episodeNumber: epNum,
                        title: epTitle,
                        plot: (epInfo['plot'] ?? '').toString().trim(),
                        duration: (epInfo['duration'] ?? '').toString().trim(),
                        stillUrl:
                            (epInfo['movie_image'] ?? '').toString().trim(),
                        streamUrl: streamUrl,
                        containerExt: ext,
                      ),
                    );
              }
              final sortedSeasons = bySeason.keys.toList()..sort();
              for (final sNum in sortedSeasons) {
                final eps = bySeason[sNum]!
                  ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
                seasons.add(
                  FloxVodSeason(
                    seasonNumber: sNum,
                    title: 'Season $sNum',
                    episodes: eps,
                  ),
                );
              }
            }
          }
        }
      } catch (e) {
        debugPrint('[FloxIptvDatabase] get_series_info failed: $e');
      }
    }

    final result = FloxVodSeriesDetails(
      series: series,
      plot: plot.isEmpty ? 'Series • ${series.group}' : plot,
      genre: genre,
      releaseDate: releaseDate,
      rating: rating,
      backdropUrl: backdropUrl,
      seasons: seasons,
    );
    if (seasons.isNotEmpty) {
      _seriesInfoCache[series.id] = result;
    }
    return result;
  }

  // ==================== FAVORITES, PINNED GROUPS & WATCH HISTORY ====================

  Future<Set<String>> getFavoriteIds(String kind) async {
    final db = await _getDb();
    if (db == null) {
      return _memFavorites.entries
          .where((e) => e.value['kind'] == kind)
          .map((e) => e.key)
          .toSet();
    }
    final rows = await db.query(
      'favorites',
      columns: ['item_id'],
      where: 'kind = ?',
      whereArgs: [kind],
    );
    return rows.map((r) => (r['item_id'] ?? '').toString()).toSet();
  }

  Future<bool> toggleFavorite({
    required String itemId,
    required String kind,
    required String name,
    String groupName = '',
    String logo = '',
  }) async {
    final db = await _getDb();
    if (db == null) {
      if (_memFavorites.containsKey(itemId)) {
        _memFavorites.remove(itemId);
        revision.value++;
        return false;
      }
      _memFavorites[itemId] = {
        'item_id': itemId,
        'kind': kind,
        'name': name,
        'group_name': groupName,
        'logo': logo,
        'added_at': DateTime.now().millisecondsSinceEpoch,
      };
      revision.value++;
      return true;
    }

    final existing = await db.query(
      'favorites',
      columns: ['item_id'],
      where: 'item_id = ?',
      whereArgs: [itemId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await db.delete('favorites', where: 'item_id = ?', whereArgs: [itemId]);
      revision.value++;
      return false;
    } else {
      await db.insert(
        'favorites',
        {
          'item_id': itemId,
          'kind': kind,
          'name': name,
          'group_name': groupName,
          'logo': logo,
          'added_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      revision.value++;
      return true;
    }
  }

  Future<Set<String>> getPinnedGroups(String kind) async {
    final db = await _getDb();
    if (db == null) return _memPinnedGroups;
    final rows = await db.query(
      'pinned_groups',
      columns: ['group_lower'],
      where: 'kind = ?',
      whereArgs: [kind],
    );
    return rows.map((r) => (r['group_lower'] ?? '').toString()).toSet();
  }

  Future<bool> togglePinnedGroup(String groupName, String kind) async {
    final key = groupName.trim().toLowerCase();
    final db = await _getDb();
    if (db == null) {
      final added = !_memPinnedGroups.contains(key);
      if (added) {
        _memPinnedGroups.add(key);
      } else {
        _memPinnedGroups.remove(key);
      }
      revision.value++;
      return added;
    }
    final existing = await db.query(
      'pinned_groups',
      columns: ['group_lower'],
      where: 'group_lower = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await db.delete('pinned_groups', where: 'group_lower = ?', whereArgs: [key]);
      revision.value++;
      return false;
    } else {
      await db.insert(
        'pinned_groups',
        {
          'group_lower': key,
          'kind': kind,
          'pinned_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      revision.value++;
      return true;
    }
  }

  Future<void> setVodHidden(String id, String kind, bool hidden) async {
    final table = kind == 'series' ? 'vod_series' : 'vod_movies';
    final db = await _getDb();
    if (db == null) {
      final list = kind == 'series' ? _memSeries : _memMovies;
      for (final row in list) {
        if (row['id'] == id) row['is_hidden'] = hidden ? 1 : 0;
      }
      revision.value++;
      return;
    }
    await db.update(
      table,
      {'is_hidden': hidden ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    revision.value++;
  }

  Future<void> upsertWatchHistory({
    required String itemId,
    required String kind,
    required String title,
    String subtitle = '',
    String poster = '',
    String streamUrl = '',
    String parentId = '',
    int seasonNum = 0,
    int episodeNum = 0,
    required int positionMs,
    required int durationMs,
    bool? watched,
  }) async {
    final isWatched = watched ??
        (durationMs > 0 && (positionMs / durationMs) >= 0.92);
    final map = <String, Object?>{
      'item_id': itemId,
      'kind': kind,
      'title': title,
      'subtitle': subtitle,
      'poster': poster,
      'stream_url': streamUrl,
      'parent_id': parentId,
      'season_num': seasonNum,
      'episode_num': episodeNum,
      'position_ms': positionMs,
      'duration_ms': durationMs,
      'watched': isWatched ? 1 : 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };

    final db = await _getDb();
    if (db == null) {
      _memHistory[itemId] = map;
      revision.value++;
      return;
    }
    await db.insert(
      'watch_history',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    revision.value++;
  }

  Future<FloxWatchHistoryItem?> getWatchHistory(String itemId) async {
    if (itemId.trim().isEmpty) return null;
    final db = await _getDb();
    if (db == null) {
      final m = _memHistory[itemId];
      return m == null ? null : FloxWatchHistoryItem.fromMap(m);
    }
    final rows = await db.query(
      'watch_history',
      where: 'item_id = ?',
      whereArgs: [itemId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return FloxWatchHistoryItem.fromMap(rows.first);
  }

  Future<Map<String, FloxWatchHistoryItem>> getWatchHistoryForParent(
    String parentId,
  ) async {
    final db = await _getDb();
    if (db == null) {
      final map = <String, FloxWatchHistoryItem>{};
      for (final m in _memHistory.values) {
        if (m['parent_id'] == parentId) {
          final item = FloxWatchHistoryItem.fromMap(m);
          map[item.itemId] = item;
        }
      }
      return map;
    }
    final rows = await db.query(
      'watch_history',
      where: 'parent_id = ?',
      whereArgs: [parentId],
    );
    return {
      for (final r in rows)
        (r['item_id'] ?? '').toString(): FloxWatchHistoryItem.fromMap(r),
    };
  }

  Future<List<FloxWatchHistoryItem>> getContinueWatchingItems({
    int limit = 100,
  }) async {
    final db = await _getDb();
    if (db == null) {
      final list = _memHistory.values
          .where((m) => (m['kind'] ?? '').toString() != 'live')
          .map(FloxWatchHistoryItem.fromMap)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list.take(limit).toList(growable: false);
    }
    final rows = await db.query(
      'watch_history',
      where: "kind != 'live'",
      orderBy: 'updated_at DESC',
      limit: limit,
    );
    return rows.map(FloxWatchHistoryItem.fromMap).toList(growable: false);
  }

  Future<void> removeWatchHistoryItem(
    String itemId, {
    String parentId = '',
  }) async {
    final id = itemId.trim();
    final pid = parentId.trim();
    if (id.isEmpty && pid.isEmpty) return;
    final db = await _getDb();
    if (db == null) {
      _memHistory.removeWhere((k, m) {
        if (id.isNotEmpty && k == id) return true;
        if (pid.isNotEmpty &&
            ((m['parent_id'] ?? '').toString().trim() == pid || k == pid)) {
          return true;
        }
        return false;
      });
      revision.value++;
      return;
    }
    if (pid.isNotEmpty) {
      await db.delete(
        'watch_history',
        where: 'item_id = ? OR parent_id = ? OR item_id = ?',
        whereArgs: [id, pid, pid],
      );
    } else {
      await db.delete(
        'watch_history',
        where: 'item_id = ?',
        whereArgs: [id],
      );
    }
    revision.value++;
  }

  Future<void> clearContinueWatching() async {
    final db = await _getDb();
    if (db == null) {
      _memHistory.removeWhere((_, m) => (m['kind'] ?? '').toString() != 'live');
      revision.value++;
      return;
    }
    await db.delete(
      'watch_history',
      where: "kind != 'live'",
    );
    revision.value++;
  }

  // ---------------------------------------------------------------------------
  // My Media (Emby / Jellyfin / Silo / WebDAV) SQLite persistence
  // ---------------------------------------------------------------------------

  Future<void> replaceMyMediaItems(
    String sourceKind,
    List<Map<String, Object?>> rows, {
    bool appendOnly = false,
  }) async {
    final db = await _getDb();
    if (db == null) {
      if (!appendOnly) {
        _memMyMedia.removeWhere((r) => (r['source_kind'] ?? '') == sourceKind);
      }
      _memMyMedia.addAll(rows);
      revision.value++;
      return;
    }

    await db.transaction((txn) async {
      if (!appendOnly) {
        await txn.delete(
          'my_media_items',
          where: 'source_kind = ?',
          whereArgs: [sourceKind],
        );
      }
      for (int i = 0; i < rows.length; i += _batchChunkSize) {
        final end =
            (i + _batchChunkSize < rows.length) ? i + _batchChunkSize : rows.length;
        final batch = txn.batch();
        for (int j = i; j < end; j++) {
          batch.insert(
            'my_media_items',
            rows[j],
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      }
    });
    revision.value++;
  }

  Future<List<Map<String, Object?>>> queryMyMediaItems({
    required String sourceKind,
    String mediaKind = '',
    String search = '',
    String folderPath = '',
    int limit = 250,
    int offset = 0,
  }) async {
    final normSearch = search.trim().toLowerCase();
    final db = await _getDb();
    if (db == null) {
      var list = _memMyMedia
          .where((r) => (r['source_kind'] ?? '') == sourceKind)
          .toList();
      if (mediaKind.isNotEmpty) {
        list = list.where((r) => (r['media_kind'] ?? '') == mediaKind).toList();
      }
      if (folderPath.isNotEmpty) {
        list = list.where((r) => (r['folder_path'] ?? '') == folderPath).toList();
      }
      if (normSearch.isNotEmpty) {
        list = list
            .where((r) =>
                (r['name_lower'] ?? '').toString().contains(normSearch) ||
                (r['subtitle'] ?? '').toString().toLowerCase().contains(normSearch))
            .toList();
      }
      return list.skip(offset).take(limit).toList();
    }

    final whereParts = <String>['source_kind = ?'];
    final args = <Object?>[sourceKind];
    if (mediaKind.isNotEmpty) {
      whereParts.add('media_kind = ?');
      args.add(mediaKind);
    }
    if (folderPath.isNotEmpty) {
      whereParts.add('folder_path = ?');
      args.add(folderPath);
    }
    if (normSearch.isNotEmpty) {
      whereParts.add('(name_lower LIKE ? OR LOWER(subtitle) LIKE ?)');
      args.add('%$normSearch%');
      args.add('%$normSearch%');
    }

    return db.query(
      'my_media_items',
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'sort_index ASC, name_lower ASC',
      limit: limit,
      offset: offset,
    );
  }

  /// Instant prefix-ranked IPTV VOD search (`LIKE '$q%'` ranked ahead of `LIKE '%$q%'`).
  Future<List<FloxVodItem>> searchVodPrefixRanked({
    required String query,
    int limit = 60,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final db = await _getDb();
    if (db == null) {
      final matches = <({bool startsWith, FloxVodItem item})>[];
      for (final r in _memMovies) {
        final nameL = (r['name_lower'] ?? '').toString();
        if (nameL.contains(q)) {
          matches.add((
            startsWith: nameL.startsWith(q),
            item: FloxVodItem.fromDb(r, 'movie'),
          ));
        }
      }
      for (final r in _memSeries) {
        final nameL = (r['name_lower'] ?? '').toString();
        if (nameL.contains(q)) {
          matches.add((
            startsWith: nameL.startsWith(q),
            item: FloxVodItem.fromDb(r, 'series'),
          ));
        }
      }
      matches.sort((a, b) {
        if (a.startsWith != b.startsWith) return a.startsWith ? -1 : 1;
        return a.item.name.toLowerCase().compareTo(b.item.name.toLowerCase());
      });
      return matches.take(limit).map((e) => e.item).toList();
    }

    final half = (limit ~/ 2).clamp(15, 60);
    final movieRows = await db.rawQuery(
      'SELECT * FROM vod_movies WHERE name_lower LIKE ? ORDER BY CASE WHEN name_lower LIKE ? THEN 0 ELSE 1 END, name_lower ASC LIMIT ?',
      ['%$q%', '$q%', half],
    );
    final seriesRows = await db.rawQuery(
      'SELECT * FROM vod_series WHERE name_lower LIKE ? ORDER BY CASE WHEN name_lower LIKE ? THEN 0 ELSE 1 END, name_lower ASC LIMIT ?',
      ['%$q%', '$q%', half],
    );
    final combined = <({bool startsWith, FloxVodItem item})>[
      for (final r in movieRows)
        (
          startsWith: (r['name_lower'] ?? '').toString().startsWith(q),
          item: FloxVodItem.fromDb(r, 'movie'),
        ),
      for (final r in seriesRows)
        (
          startsWith: (r['name_lower'] ?? '').toString().startsWith(q),
          item: FloxVodItem.fromDb(r, 'series'),
        ),
    ];
    combined.sort((a, b) {
      if (a.startsWith != b.startsWith) return a.startsWith ? -1 : 1;
      return a.item.name.toLowerCase().compareTo(b.item.name.toLowerCase());
    });
    return combined.take(limit).map((e) => e.item).toList();
  }

  /// Instant prefix-ranked My Media SQLite search partitioned by `source_kind`.
  Future<List<Map<String, Object?>>> searchMyMediaPrefixRanked({
    required String sourceKind,
    required String query,
    int limit = 60,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final db = await _getDb();
    if (db == null) {
      final list = _memMyMedia
          .where((r) =>
              (r['source_kind'] ?? '') == sourceKind &&
              (r['name_lower'] ?? '').toString().contains(q))
          .toList();
      list.sort((a, b) {
        final aStarts = (a['name_lower'] ?? '').toString().startsWith(q);
        final bStarts = (b['name_lower'] ?? '').toString().startsWith(q);
        if (aStarts != bStarts) return aStarts ? -1 : 1;
        return (a['name_lower'] ?? '')
            .toString()
            .compareTo((b['name_lower'] ?? '').toString());
      });
      return list.take(limit).toList();
    }

    return db.rawQuery(
      'SELECT * FROM my_media_items WHERE source_kind = ? AND name_lower LIKE ? ORDER BY CASE WHEN name_lower LIKE ? THEN 0 ELSE 1 END, name_lower ASC LIMIT ?',
      [sourceKind, '%$q%', '$q%', limit],
    );
  }

  Future<int> countMyMediaItems({
    required String sourceKind,
    String mediaKind = '',
    String search = '',
  }) async {
    final normSearch = search.trim().toLowerCase();
    final db = await _getDb();
    if (db == null) {
      return _memMyMedia.where((r) {
        if ((r['source_kind'] ?? '') != sourceKind) return false;
        if (mediaKind.isNotEmpty && (r['media_kind'] ?? '') != mediaKind) {
          return false;
        }
        if (normSearch.isNotEmpty &&
            !(r['name_lower'] ?? '').toString().contains(normSearch)) {
          return false;
        }
        return true;
      }).length;
    }

    final whereParts = <String>['source_kind = ?'];
    final args = <Object?>[sourceKind];
    if (mediaKind.isNotEmpty) {
      whereParts.add('media_kind = ?');
      args.add(mediaKind);
    }
    if (normSearch.isNotEmpty) {
      whereParts.add('name_lower LIKE ?');
      args.add('%$normSearch%');
    }
    return Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM my_media_items WHERE ${whereParts.join(' AND ')}',
            args,
          ),
        ) ??
        0;
  }

  // ---------------------------------------------------------------------------
  // SportsHub Fixtures SQLite Cache & Live Broadcast Matcher
  // ---------------------------------------------------------------------------

  Future<void> replaceSportsFixtures(List<Map<String, Object?>> rows) async {
    final db = await _getDb();
    if (db == null) {
      _memSportsFixtures
        ..clear()
        ..addAll(rows);
      revision.value++;
      return;
    }
    await db.transaction((txn) async {
      await txn.delete('sports_fixtures');
      final batch = txn.batch();
      for (final row in rows) {
        batch.insert(
          'sports_fixtures',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    revision.value++;
  }

  Future<List<Map<String, Object?>>> querySportsFixtures({
    String dateBucket = '',
    String sport = '',
  }) async {
    final db = await _getDb();
    if (db == null) {
      var list = List<Map<String, Object?>>.from(_memSportsFixtures);
      if (dateBucket.isNotEmpty) {
        list = list
            .where((r) => (r['date_bucket'] ?? '') == dateBucket)
            .toList();
      }
      if (sport.isNotEmpty && sport != 'All Sports') {
        final sLower = sport.toLowerCase();
        list = list
            .where((r) => (r['sport'] ?? '').toString().toLowerCase() == sLower)
            .toList();
      }
      list.sort((a, b) =>
          ((a['kickoff_ms'] as int?) ?? 0).compareTo((b['kickoff_ms'] as int?) ?? 0));
      return list;
    }

    final whereParts = <String>[];
    final args = <Object?>[];
    if (dateBucket.isNotEmpty) {
      whereParts.add('date_bucket = ?');
      args.add(dateBucket);
    }
    if (sport.isNotEmpty && sport != 'All Sports') {
      whereParts.add('LOWER(sport) = ?');
      args.add(sport.toLowerCase());
    }
    return db.query(
      'sports_fixtures',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'kickoff_ms ASC',
    );
  }

  /// Parallel multi-provider live candidate fetch for SportsHub matching.
  /// Strictly queries `live_channels` + local `epg_programs` (NEVER VOD movies
  /// or series tables, and zero per-channel HTTP EPG calls).
  Future<List<({IptvChannelEntry channel, String epgTitle, String epgDesc})>>
      querySportsCandidatePool({
    required List<String> searchKeywords,
    required List<String> epgKeywords,
    List<String> pinnedChannelIds = const [],
    int perProviderPriorityLimit = 450,
    int perKeywordLimit = 45,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final horizonMs = nowMs + const Duration(hours: 2).inMilliseconds;
    final adultUnlocked = ParentalControlService.instance.isAdultUnlocked;

    bool isAllowedRow(Map<String, Object?> r) {
      final grp = (r['group_name'] ?? '').toString();
      if (SportsChannelMatcher.isVodLikeGroup(grp)) return false;
      if (!adultUnlocked) {
        if (((r['is_restricted'] as num?)?.toInt() ?? 0) == 1) return false;
        final n = (r['name'] ?? '').toString();
        if (ParentalControlService.instance.isAdultIptvText(n) ||
            ParentalControlService.instance.isAdultIptvText(grp)) {
          return false;
        }
      }
      return true;
    }

    final db = await _getDb();
    if (db == null) {
      final epgByKey = <String, ({String title, String desc})>{};
      for (final er in _memEpg) {
        final start = (er['start_ms'] as num?)?.toInt() ?? 0;
        final stop = (er['stop_ms'] as num?)?.toInt() ?? 0;
        if (stop < nowMs || start > horizonMs) continue;
        final key = (er['channel_key_lower'] ?? '').toString().trim().toLowerCase();
        if (key.isEmpty) continue;
        final title = (er['title'] ?? '').toString().trim();
        final desc = (er['description'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        if (!epgByKey.containsKey(key) || (start <= nowMs && stop >= nowMs)) {
          epgByKey[key] = (title: title, desc: desc);
        }
      }

      final cleanKw = searchKeywords
          .map((k) => k.trim().toLowerCase())
          .where((k) => k.length >= 3)
          .toList();
      final cleanEpgKw = epgKeywords
          .map((k) => k.trim().toLowerCase())
          .where((k) => k.length >= 3)
          .toList();

      final pinnedSet = pinnedChannelIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet();
      final out = <({IptvChannelEntry channel, String epgTitle, String epgDesc})>[];
      for (final r in _memLive) {
        if (!isAllowedRow(r)) continue;
        final id = (r['id'] ?? '').toString();
        final nameL = (r['name_lower'] ?? '').toString();
        final groupL = (r['group_lower'] ?? '').toString();
        final tags = (r['sports_tags'] ?? '').toString();
        final epgId = (r['epg_channel_id'] ?? '').toString().trim().toLowerCase();
        final prog = epgByKey[epgId] ?? epgByKey[nameL];
        final progL = prog != null ? '${prog.title} ${prog.desc}'.toLowerCase() : '';

        final isPinned = pinnedSet.contains(id);
        final isPriority = tags.contains('SPORTS') ||
            groupL.contains('sport') ||
            groupL.contains('ppv') ||
            groupL.contains('event') ||
            groupL.contains('local') ||
            groupL.contains('usa') ||
            groupL.contains('entertainment');
        final kwHit = cleanKw.any((k) => nameL.contains(k) || groupL.contains(k));
        final epgHit =
            progL.isNotEmpty && cleanEpgKw.any((k) => progL.contains(k));
        if (!isPinned && !isPriority && !kwHit && !epgHit) continue;

        final entry = _mapLiveRowToEntry(r, const {}, nowUtc);
        out.add((
          channel: entry,
          epgTitle: prog?.title ?? '',
          epgDesc: prog?.desc ?? '',
        ));
      }
      return out;
    }

    // 1. Fetch all distinct raw source_name values so every playlist is queried
    //    in parallel (including providers with legacy/blank source_name).
    final rawProviderRows = await db.rawQuery(
      'SELECT DISTINCT source_name FROM live_channels',
    );
    final rawProviders = rawProviderRows
        .map((r) => (r['source_name'] ?? '').toString())
        .toList();
    final rowById = <String, Map<String, Object?>>{};
    final matchedEpgKeys = <String>{};

    final futures = <Future<void>>[];

    // 1b. Explicitly fetch any pinned Verified Match channels regardless of group/offset
    final cleanPinnedIds = pinnedChannelIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (cleanPinnedIds.isNotEmpty) {
      final placeholders = List.filled(cleanPinnedIds.length, '?').join(',');
      futures.add(
        db.rawQuery(
          'SELECT * FROM live_channels WHERE id IN ($placeholders)',
          cleanPinnedIds,
        ).then((rows) {
          for (final r in rows) {
            if (!isAllowedRow(r)) continue;
            final id = (r['id'] ?? '').toString();
            if (id.isNotEmpty) rowById[id] = r;
          }
        }).catchError((_) {}),
      );
    }

    // 2. Per-provider broad priority live groups (US Local, USA, Entertainment, Sports, PPV, Live Events)
    for (final rawName in rawProviders) {
      futures.add(
        db.rawQuery(
          '''
          SELECT * FROM live_channels
          WHERE source_name = ?
            AND (
              sports_tags LIKE '%SPORTS%'
              OR group_lower LIKE '%sport%'
              OR group_lower LIKE '%ppv%'
              OR group_lower LIKE '%event%'
              OR group_lower LIKE '%local%'
              OR group_lower LIKE '%usa%'
              OR group_lower LIKE '%entertainment%'
            )
          LIMIT ?
          ''',
          [rawName, perProviderPriorityLimit],
        ).then((rows) {
          for (final r in rows) {
            if (!isAllowedRow(r)) continue;
            final id = (r['id'] ?? '').toString();
            if (id.isNotEmpty) rowById[id] = r;
          }
        }).catchError((_) {}),
      );
    }

    // 3. Parallel keyword search across all providers (teams, aliases, call signs)
    //    Also expand normalized ` plus` tokens back to `+` so raw M3U names
    //    like `ESPN+` / `Paramount+` hit SQLite `name_lower LIKE ?`.
    final cleanKwSet = <String>{};
    for (final raw in searchKeywords) {
      final k = raw.trim().toLowerCase();
      if (k.length < 3) continue;
      cleanKwSet.add(k);
      if (k.endsWith(' plus')) {
        cleanKwSet.add('${k.substring(0, k.length - 5)}+');
      } else if (k.contains(' plus ')) {
        cleanKwSet.add(k.replaceAll(' plus ', '+ '));
      }
    }
    final cleanKw = cleanKwSet.take(28).toList();
    for (final kw in cleanKw) {
      futures.add(
        db.rawQuery(
          '''
          SELECT * FROM live_channels
          WHERE name_lower LIKE ? OR group_lower LIKE ?
          LIMIT ?
          ''',
          ['%$kw%', '%$kw%', perKeywordLimit],
        ).then((rows) {
          for (final r in rows) {
            if (!isAllowedRow(r)) continue;
            final id = (r['id'] ?? '').toString();
            if (id.isNotEmpty) rowById[id] = r;
          }
        }).catchError((_) {}),
      );
    }

    // 4. Layer 1 active EPG search across ALL providers
    final cleanEpgKw = epgKeywords
        .map((k) => k.trim().toLowerCase())
        .where((k) => k.length >= 3)
        .toSet()
        .take(10)
        .toList();
    if (cleanEpgKw.isNotEmpty) {
      final likeSql = cleanEpgKw
          .map((_) => '(LOWER(title) LIKE ? OR LOWER(description) LIKE ?)')
          .join(' OR ');
      final likeArgs = <Object?>[nowMs, horizonMs];
      for (final kw in cleanEpgKw) {
        likeArgs.add('%$kw%');
        likeArgs.add('%$kw%');
      }
      futures.add(
        db.rawQuery(
          '''
          SELECT DISTINCT channel_key_lower
          FROM epg_programs
          WHERE stop_ms >= ? AND start_ms <= ? AND ($likeSql)
          LIMIT 250
          ''',
          likeArgs,
        ).then((rows) {
          for (final r in rows) {
            final key = (r['channel_key_lower'] ?? '').toString().trim().toLowerCase();
            if (key.isNotEmpty) matchedEpgKeys.add(key);
          }
        }).catchError((_) {}),
      );
    }

    await Future.wait(futures);

    // 5. Resolve channels matched via Layer 1 active EPG
    if (matchedEpgKeys.isNotEmpty) {
      final keys = matchedEpgKeys.take(180).toList();
      final placeholders = List.filled(keys.length, '?').join(',');
      try {
        final epgChanRows = await db.rawQuery(
          '''
          SELECT * FROM live_channels
          WHERE LOWER(epg_channel_id) IN ($placeholders)
             OR name_lower IN ($placeholders)
          LIMIT 300
          ''',
          [...keys, ...keys],
        );
        for (final r in epgChanRows) {
          if (!isAllowedRow(r)) continue;
          final id = (r['id'] ?? '').toString();
          if (id.isNotEmpty) rowById[id] = r;
        }
      } catch (_) {}
    }

    if (rowById.isEmpty) return const [];

    // 6. Single batched local EPG hydration (zero network HTTP calls!)
    final allRows = rowById.values.toList();
    final epgKeys = <String>{};
    for (final r in allRows) {
      final eid = (r['epg_channel_id'] ?? '').toString().trim().toLowerCase();
      if (eid.isNotEmpty) epgKeys.add(eid);
      final nameL = (r['name_lower'] ?? '').toString().trim();
      if (nameL.isNotEmpty) epgKeys.add(nameL);
    }

    final epgMap = <String, List<FloxEpgProgram>>{};
    final keyList = epgKeys.toList();
    final epgBatchFutures = <Future<void>>[];
    for (var i = 0; i < keyList.length; i += 160) {
      final chunk = keyList.sublist(
        i,
        i + 160 > keyList.length ? keyList.length : i + 160,
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      epgBatchFutures.add(
        db.rawQuery(
          '''
          SELECT channel_key_lower, channel_id, title, description, start_ms, stop_ms
          FROM epg_programs
          WHERE channel_key_lower IN ($placeholders) AND stop_ms >= ? AND start_ms <= ?
          ORDER BY start_ms ASC
          LIMIT 600
          ''',
          [...chunk, nowMs, horizonMs],
        ).then((epgRows) {
          for (final er in epgRows) {
            final key = (er['channel_key_lower'] ?? '').toString().toLowerCase();
            final title = (er['title'] ?? '').toString();
            if (!adultUnlocked &&
                ParentalControlService.instance.isAdultIptvText(title)) {
              continue;
            }
            epgMap.putIfAbsent(key, () => []).add(
                  FloxEpgProgram(
                    channelId: (er['channel_id'] ?? '').toString(),
                    title: title,
                    description: (er['description'] ?? '').toString(),
                    startUtc: DateTime.fromMillisecondsSinceEpoch(
                      (er['start_ms'] as num?)?.toInt() ?? 0,
                      isUtc: true,
                    ),
                    stopUtc: DateTime.fromMillisecondsSinceEpoch(
                      (er['stop_ms'] as num?)?.toInt() ?? 0,
                      isUtc: true,
                    ),
                  ),
                );
          }
        }).catchError((_) {}),
      );
    }
    if (epgBatchFutures.isNotEmpty) {
      await Future.wait(epgBatchFutures);
    }

    final results =
        <({IptvChannelEntry channel, String epgTitle, String epgDesc})>[];
    for (final r in allRows) {
      final epgId = (r['epg_channel_id'] ?? '').toString().trim().toLowerCase();
      final nameL = (r['name_lower'] ?? '').toString().trim();
      final progs = epgMap[epgId] ?? epgMap[nameL] ?? const <FloxEpgProgram>[];
      String epgTitle = '';
      String epgDesc = '';
      if (progs.isNotEmpty) {
        final active = progs.firstWhere(
          (p) => !p.startUtc.isAfter(nowUtc) && p.stopUtc.isAfter(nowUtc),
          orElse: () => progs.first,
        );
        epgTitle = active.title.trim();
        epgDesc = active.description.trim();
      }
      final entry = _mapLiveRowToEntry(r, epgMap, nowUtc);
      results.add((channel: entry, epgTitle: epgTitle, epgDesc: epgDesc));
    }
    return results;
  }

  /// Queries local SQLite `live_channels` across all active IPTV playlists
  /// for channels most likely broadcasting a live sporting fixture using
  /// [SportsChannelMatcher] normalization, alias dictionary, and ranking.
  Future<List<IptvChannelEntry>> findSportsBroadcastChannels({
    required String sport,
    required String league,
    required String homeTeam,
    required String awayTeam,
    int limit = 25,
  }) async {
    final primaryNetworks = <String>[];
    switch (sport.toLowerCase()) {
      case 'cricket':
        primaryNetworks.addAll([
          'Willow',
          'Star Sports',
          'Sky Sports',
          'Sony Sports',
          'Sony Ten',
          'JioCinema',
          'PTV Sports',
          'Astro Cricket',
          'Fox Cricket',
          'TNT Sports',
        ]);
        break;
      case 'nfl':
        primaryNetworks.addAll([
          'NFL Network',
          'RedZone',
          'ESPN',
          'FOX',
          'CBS',
          'NBC',
          'Sky Sports',
        ]);
        break;
      case 'nba':
        primaryNetworks.addAll([
          'NBA TV',
          'TNT',
          'ESPN',
          'ABC',
          'NBC',
          'TSN',
          'Sportsnet',
          'Sky Sports',
        ]);
        break;
      case 'tennis':
        primaryNetworks.addAll(['beIN Sports', 'ESPN', 'Sky Sports', 'TNT Sports']);
        break;
      case 'motorsport':
        primaryNetworks.addAll(['Sky Sports', 'ESPN', 'DAZN', 'TSN', 'Sportsnet']);
        break;
      case 'football':
      default:
        primaryNetworks.addAll([
          'Sky Sports',
          'TNT Sports',
          'beIN Sports',
          'DAZN',
          'USA Network',
          'Peacock',
          'NBC',
          'ESPN',
          'Star Sports',
          'Super Sport',
        ]);
        break;
    }

    final leagueAliases = <String>{
      if (league.trim().isNotEmpty) league.trim(),
      if (sport.trim().isNotEmpty) sport.trim(),
    }.toList();

    final searchKw = SportsChannelMatcher.buildSearchKeywords(
      homeTeam: homeTeam,
      awayTeam: awayTeam,
      networks: primaryNetworks,
      leagueAliases: leagueAliases,
    );
    final epgKw = <String>{
      ...SportsChannelMatcher.buildTeamAliases(homeTeam),
      ...SportsChannelMatcher.buildTeamAliases(awayTeam),
      if (league.trim().isNotEmpty) SportsChannelMatcher.normalize(league),
    }.where((k) => k.length >= 3).take(10).toList();

    final pool = await querySportsCandidatePool(
      searchKeywords: searchKw,
      epgKeywords: epgKw,
    );
    if (pool.isEmpty) return const [];

    final byId = <String, IptvChannelEntry>{
      for (final item in pool) item.channel.id: item.channel,
    };
    final payload = <String, Object?>{
      'homeTeam': homeTeam,
      'awayTeam': awayTeam,
      'league': league,
      'directChannelId': '',
      'primaryNetworks': primaryNetworks,
      'fallbackNetworks': const <String>[],
      'leagueAliases': leagueAliases,
      'countryCodes': const <String>[],
      'maxResults': limit,
      'candidates': [
        for (final item in pool)
          <String, Object?>{
            'id': item.channel.id,
            'name': item.channel.name,
            'group': item.channel.group,
            'sourceName': item.channel.sourceName,
            'streamUrl': item.channel.streamUrl,
            'epgTitle': item.epgTitle,
            'epgDesc': item.epgDesc,
          },
      ],
    };

    final ranked = pool.length > 150
        ? await compute(matchAndRankSportsChannels, payload)
        : matchAndRankSportsChannels(payload);

    return [
      for (final m in ranked)
        if (byId[(m['id'] ?? '').toString()] != null)
          byId[(m['id'] ?? '').toString()]!,
    ];
  }

  /// Looks up a single live channel by exact ID (`id`).
  Future<IptvChannelEntry?> getLiveChannelById(String channelId) async {
    final clean = channelId.trim();
    if (clean.isEmpty) return null;
    final nowUtc = DateTime.now().toUtc();
    final db = await _getDb();
    if (db == null) {
      for (final r in _memLive) {
        if ((r['id'] ?? '').toString() == clean) {
          return _mapLiveRowToEntry(r, const {}, nowUtc);
        }
      }
      return null;
    }
    final rows = await db.query(
      'live_channels',
      where: 'id = ?',
      whereArgs: [clean],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapLiveRowToEntry(rows.first, const {}, nowUtc);
  }

  /// Finds a browser-friendly sibling `FHD` / `HD` channel in the same
  /// provider/group when a `RAW` / `50FPS` channel fails with
  /// `fragParsingError` on Flutter Web.
  Future<IptvChannelEntry?> findSiblingHdFallback({
    required String channelId,
    required String channelName,
    String groupName = '',
    String providerName = '',
  }) async {
    final nowUtc = DateTime.now().toUtc();
    String cleanBase(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'\b(raw|50fps|60fps|hevc|h265|4k|uhd|fhd|hd|sd)\b'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();

    final targetBase = cleanBase(channelName);
    if (targetBase.isEmpty) return null;

    var resolvedProvider = providerName.trim();
    var resolvedGroup = groupName.trim();
    if (resolvedProvider.isEmpty && channelId.trim().isNotEmpty) {
      final orig = await getLiveChannelById(channelId);
      if (orig != null) {
        resolvedProvider = orig.sourceName.trim();
        if (resolvedGroup.isEmpty) resolvedGroup = orig.group.trim();
      }
    }

    final db = await _getDb();
    List<Map<String, Object?>> rows;
    if (db == null) {
      rows = _memLive.where((r) {
        if ((r['id'] ?? '').toString() == channelId) return false;
        if (resolvedGroup.isNotEmpty &&
            (r['group_lower'] ?? '').toString() != resolvedGroup.toLowerCase()) {
          return false;
        }
        return true;
      }).toList();
    } else if (resolvedGroup.isNotEmpty) {
      rows = await db.query(
        'live_channels',
        where: 'group_lower = ? AND id != ?',
        whereArgs: [resolvedGroup.toLowerCase(), channelId],
        limit: 200,
      );
    } else {
      final firstTok = targetBase.split(' ').first;
      rows = await db.query(
        'live_channels',
        where: 'name_lower LIKE ? AND id != ?',
        whereArgs: ['%$firstTok%', channelId],
        limit: 120,
      );
    }

    int bestScore = -999;
    Map<String, Object?>? bestRow;
    for (final r in rows) {
      final nameL = (r['name_lower'] ?? '').toString();
      if (nameL.contains('raw') ||
          nameL.contains('50fps') ||
          nameL.contains('hevc')) {
        continue;
      }
      final candBase = cleanBase(nameL);
      int score = 0;
      if (candBase == targetBase) {
        score += 50;
      } else if (candBase.contains(targetBase) || targetBase.contains(candBase)) {
        score += 30;
      } else {
        final words = targetBase.split(' ').where((w) => w.length >= 3);
        for (final w in words) {
          if (candBase.contains(w)) score += 10;
        }
      }
      if (score <= 0) continue;
      if (resolvedProvider.isNotEmpty &&
          (r['source_name'] ?? '').toString().trim() == resolvedProvider) {
        score += 20;
      }
      if (nameL.contains('fhd') || nameL.contains('1080')) score += 14;
      if (RegExp(r'\bhd\b').hasMatch(nameL)) score += 10;
      if (score > bestScore) {
        bestScore = score;
        bestRow = r;
      }
    }
    return bestRow == null ? null : _mapLiveRowToEntry(bestRow, const {}, nowUtc);
  }

  /// Queries active & upcoming sports programs from local `epg_programs`
  /// (`Cricket`, `Test Cricket`, `ODI`, `T20`, `IPL`, `Football`,
  /// `Premier League`, `NBA`, `NFL`, `Tennis`, `F1`) with exact matched `channelId`.
  Future<
      List<
          ({
            String id,
            String sport,
            String league,
            String title,
            String description,
            String channelId,
            String channelName,
            int startMs,
            int stopMs,
          })>> querySportsEpgEvents({int limit = 60}) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final horizonMs = nowMs + const Duration(hours: 72).inMilliseconds;
    const sportKeywords = <({String keyword, String sport, String league})>[
      (keyword: 'test cricket', sport: 'Cricket', league: 'Test Cricket'),
      (keyword: 'cricket', sport: 'Cricket', league: 'Cricket'),
      (keyword: 'ipl', sport: 'Cricket', league: 'IPL'),
      (keyword: 't20', sport: 'Cricket', league: 'T20 Cricket'),
      (keyword: 'odi', sport: 'Cricket', league: 'ODI Cricket'),
      (keyword: 'premier league', sport: 'Football', league: 'Premier League'),
      (keyword: 'champions league', sport: 'Football', league: 'UEFA Champions League'),
      (keyword: 'football', sport: 'Football', league: 'Football'),
      (keyword: 'nba', sport: 'NBA', league: 'NBA'),
      (keyword: 'nfl', sport: 'NFL', league: 'NFL'),
      (keyword: 'tennis', sport: 'Tennis', league: 'Tennis'),
      (keyword: 'formula 1', sport: 'Motorsport', league: 'Formula 1'),
      (keyword: 'f1 ', sport: 'Motorsport', league: 'Formula 1'),
    ];

    final db = await _getDb();
    List<Map<String, Object?>> progRows;
    Map<String, ({String id, String name})> chanByKey = {};

    if (db == null) {
      for (final c in _memLive) {
        final cid = (c['id'] ?? '').toString();
        final cname = (c['name'] ?? '').toString();
        final epgKey = (c['epg_channel_id'] ?? '').toString().trim().toLowerCase();
        final nameKey = (c['name_lower'] ?? '').toString().trim();
        if (epgKey.isNotEmpty) chanByKey[epgKey] = (id: cid, name: cname);
        if (nameKey.isNotEmpty) chanByKey[nameKey] = (id: cid, name: cname);
      }
      progRows = _memEpg.where((r) {
        final start = (r['start_ms'] as int?) ?? 0;
        final stop = (r['stop_ms'] as int?) ?? 0;
        return stop >= nowMs && start <= horizonMs;
      }).toList();
    } else {
      final likeSql = sportKeywords.map((_) => 'LOWER(title) LIKE ?').join(' OR ');
      final likeArgs = sportKeywords.map((k) => '%${k.keyword}%').toList();
      progRows = await db.rawQuery(
        'SELECT * FROM epg_programs WHERE stop_ms >= ? AND start_ms <= ? AND ($likeSql) ORDER BY start_ms ASC LIMIT ?',
        [nowMs, horizonMs, ...likeArgs, limit * 2],
      );
      final liveRows = await db.rawQuery(
        'SELECT id, name, name_lower, epg_channel_id FROM live_channels WHERE sports_tags LIKE \'%SPORTS%\' LIMIT 2000',
      );
      for (final c in liveRows) {
        final cid = (c['id'] ?? '').toString();
        final cname = (c['name'] ?? '').toString();
        final epgKey = (c['epg_channel_id'] ?? '').toString().trim().toLowerCase();
        final nameKey = (c['name_lower'] ?? '').toString().trim();
        if (epgKey.isNotEmpty) chanByKey[epgKey] = (id: cid, name: cname);
        if (nameKey.isNotEmpty) chanByKey[nameKey] = (id: cid, name: cname);
      }
    }

    final out = <({
      String id,
      String sport,
      String league,
      String title,
      String description,
      String channelId,
      String channelName,
      int startMs,
      int stopMs,
    })>[];
    final seen = <String>{};

    for (final r in progRows) {
      final title = (r['title'] ?? '').toString().trim();
      final desc = (r['description'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final tLow = '$title $desc'.toLowerCase();

      String matchedSport = '';
      String matchedLeague = '';
      for (final kw in sportKeywords) {
        if (tLow.contains(kw.keyword)) {
          matchedSport = kw.sport;
          matchedLeague = kw.league;
          break;
        }
      }
      if (matchedSport.isEmpty) continue;

      final chanKey = (r['channel_key_lower'] ?? '').toString().trim().toLowerCase();
      final rawChanId = (r['channel_id'] ?? '').toString().trim();
      final resolvedChan = chanByKey[chanKey] ?? chanByKey[rawChanId.toLowerCase()];
      final startMs = (r['start_ms'] as int?) ?? 0;
      final stopMs = (r['stop_ms'] as int?) ?? 0;
      final dedupeKey = '${title.toLowerCase()}_$startMs';
      if (!seen.add(dedupeKey)) continue;

      out.add((
        id: 'epg_${r['id'] ?? dedupeKey.hashCode}',
        sport: matchedSport,
        league: matchedLeague,
        title: title,
        description: desc,
        channelId: resolvedChan?.id ?? '',
        channelName: resolvedChan?.name ?? rawChanId,
        startMs: startMs,
        stopMs: stopMs,
      ));
      if (out.length >= limit) break;
    }
    return out;
  }
}

extension _FloxStrExt on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}
