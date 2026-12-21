import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show ValueNotifier, VoidCallback, compute, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'flox_platform_io.dart' as flox_io;
import 'flox_qr_import.dart';
import 'profile_storage.dart';
import 'services/parental_control_service.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';

class IptvIngestionProgress {
  final bool isUpdating;
  final String phaseLabel;
  final int processedCount;
  final String currentSourceName;
  final double? fraction;
  final int? etaSeconds;
  final int elapsedSeconds;
  final bool isSilentBackground;
  final int stepIndex;
  final int totalSteps;

  const IptvIngestionProgress({
    this.isUpdating = false,
    this.phaseLabel = 'Idle',
    this.processedCount = 0,
    this.currentSourceName = '',
    this.fraction,
    this.etaSeconds,
    this.elapsedSeconds = 0,
    this.isSilentBackground = false,
    this.stepIndex = 0,
    this.totalSteps = 0,
  });

  String get etaLabel {
    if (!isUpdating) return '';
    final parts = <String>[];
    if (stepIndex > 0 && totalSteps > 0) {
      parts.add('Step $stepIndex/$totalSteps');
    }
    if (elapsedSeconds > 0) {
      parts.add('${elapsedSeconds}s elapsed');
    }
    if (etaSeconds != null && etaSeconds! > 0) {
      parts.add('~${etaSeconds}s left');
    }
    if (fraction != null && fraction! > 0 && fraction! <= 1.0) {
      parts.add('${(fraction! * 100).round()}%');
    } else if (processedCount > 0) {
      parts.add('$processedCount items');
    }
    return parts.isEmpty ? 'Syncing…' : parts.join(' • ');
  }
}

class IptvSyncCancelledException implements Exception {
  final String message;
  const IptvSyncCancelledException([this.message = 'Update cancelled']);
  @override
  String toString() => message;
}

class IptvSyncCancellationToken {
  bool _cancelled = false;
  final Completer<void> _abortCompleter = Completer<void>();
  final Set<http.Client> _activeClients = {};

  bool get isCancelled => _cancelled;
  Future<void> get abortTrigger => _abortCompleter.future;

  void registerClient(http.Client client) {
    if (_cancelled) {
      try {
        client.close();
      } catch (_) {}
      return;
    }
    _activeClients.add(client);
  }

  void unregisterClient(http.Client client) {
    _activeClients.remove(client);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    if (!_abortCompleter.isCompleted) {
      _abortCompleter.complete();
    }
    final clients = List<http.Client>.from(_activeClients);
    _activeClients.clear();
    for (final c in clients) {
      try {
        c.close();
      } catch (_) {}
    }
  }
}

class FloxTmdbReleaseEntry {
  final String tmdbId;
  final String canonicalKey;
  final String mediaType;
  final String title;
  final String overview;
  final String releaseDate;
  final String year;
  final String rating;
  final String posterUrl;
  final String backdropUrl;
  final List<int> genreIds;
  final bool isAdult;

  const FloxTmdbReleaseEntry({
    required this.tmdbId,
    required this.canonicalKey,
    required this.mediaType,
    required this.title,
    required this.overview,
    required this.releaseDate,
    required this.year,
    required this.rating,
    required this.posterUrl,
    required this.backdropUrl,
    this.genreIds = const [],
    this.isAdult = false,
  });
}

class IptvHydratedCounts {
  final int liveCount;
  final int vodCount;
  final int seriesCount;
  final int programCount;
  final DateTime? lastUpdatedAt;
  final int lastLatencyMs;
  final String serverStatus;

  const IptvHydratedCounts({
    this.liveCount = 0,
    this.vodCount = 0,
    this.seriesCount = 0,
    this.programCount = 0,
    this.lastUpdatedAt,
    this.lastLatencyMs = 0,
    this.serverStatus = 'Standby',
  });

  bool get hasAny => liveCount > 0 || vodCount > 0 || seriesCount > 0;

  String get detailedSummary =>
      'Live TV = $liveCount • Movies = $vodCount • Series = $seriesCount • TV Programs = $programCount';

  String get shortSummary =>
      'Live Channels: $liveCount | Movies: $vodCount | Series: $seriesCount';
}

final RegExp _countryUsRe =
    RegExp(r'(^|[\s\|\[:\-/])(US|USA|U\.S\.)($|[\s\|\]:\-/])');
final RegExp _countryUkRe =
    RegExp(r'(^|[\s\|\[:\-/])(UK|GB|ENG)($|[\s\|\]:\-/])');
final RegExp _countryAuRe =
    RegExp(r'(^|[\s\|\[:\-/])(AU|AUS)($|[\s\|\]:\-/])');
final RegExp _countryNzRe =
    RegExp(r'(^|[\s\|\[:\-/])(NZ|NZL)($|[\s\|\]:\-/])');
final RegExp _countryInRe =
    RegExp(r'(^|[\s\|\[:\-/])(IN|IND)($|[\s\|\]:\-/])');

String _detectCountryTagInIsolate(String name, String group) {
  final upper = '${group.trim()} ${name.trim()}'.toUpperCase();
  if (_countryUsRe.hasMatch(upper) ||
      upper.contains('UNITED STATES') ||
      upper.contains('ESPN') ||
      upper.contains('NBC') ||
      upper.contains('CBS ') ||
      upper.contains('FOX SPORTS')) {
    return 'US';
  }
  if (_countryUkRe.hasMatch(upper) ||
      upper.contains('UNITED KINGDOM') ||
      upper.contains('BRITISH') ||
      upper.contains('BBC ') ||
      upper.contains('ITV') ||
      upper.contains('SKY SPORTS') ||
      upper.contains('TNT SPORTS')) {
    return 'UK';
  }
  if (_countryAuRe.hasMatch(upper) ||
      upper.contains('AUSTRALIA') ||
      upper.contains('FOXTEL') ||
      upper.contains('KAYO')) {
    return 'AU';
  }
  if (_countryNzRe.hasMatch(upper) ||
      upper.contains('NEW ZEALAND') ||
      upper.contains('SKY SPORT NZ')) {
    return 'NZ';
  }
  if (_countryInRe.hasMatch(upper) ||
      upper.contains('INDIA') ||
      upper.contains('STAR SPORTS') ||
      upper.contains('SONY TEN') ||
      upper.contains('SONYLIV') ||
      upper.contains('JIO')) {
    return 'IN';
  }
  return '';
}

Map<String, Object> _buildChannelFilterIndexIsolate(
  Map<String, Object> payload,
) {
  final names = (payload['names'] as List).cast<String>();
  final groups = (payload['groups'] as List).cast<String>();
  final kinds = (payload['kinds'] as List).cast<String>();
  final favs = (payload['favs'] as List).cast<bool>();
  final sortAz = payload['sortAz'] == true;

  final byGroup = <String, List<int>>{};
  final byCountry = <String, List<int>>{
    'US': <int>[],
    'UK': <int>[],
    'AU': <int>[],
    'NZ': <int>[],
    'IN': <int>[],
  };
  final liveIndices = <int>[];
  final movieIndices = <int>[];
  final seriesIndices = <int>[];
  final favIndices = <int>[];
  final categorySet = <String>{'All', 'Events'};
  final categoryList = <String>[];

  for (int i = 0; i < names.length; i++) {
    final g = groups[i].trim();
    final gLower = g.toLowerCase();
    if (g.isNotEmpty) {
      if (categorySet.add(g)) categoryList.add(g);
      (byGroup[gLower] ??= <int>[]).add(i);
    }
    if (gLower.contains('event') || names[i].toLowerCase().contains('event')) {
      (byGroup['events'] ??= <int>[]).add(i);
    }
    switch (kinds[i]) {
      case 'live':
        liveIndices.add(i);
        break;
      case 'movie':
        movieIndices.add(i);
        break;
      case 'series':
        seriesIndices.add(i);
        break;
    }
    if (favs[i]) {
      favIndices.add(i);
    }
    final country = _detectCountryTagInIsolate(names[i], g);
    if (country.isNotEmpty) {
      byCountry[country]?.add(i);
    }
  }

  if (sortAz) {
    categoryList.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  return <String, Object>{
    'byGroup': byGroup,
    'byCountry': byCountry,
    'liveIndices': liveIndices,
    'movieIndices': movieIndices,
    'seriesIndices': seriesIndices,
    'favIndices': favIndices,
    'categories': <String>['All', 'Events', ...categoryList],
  };
}

List<IptvChannelEntry> _parseM3uContentCompute(Map<String, String> args) {
  return FloxIptvIngestionService.parseM3uContent(
    sourceLabel: args['sourceLabel'] ?? 'IPTV',
    content: args['content'] ?? '',
    customHeader: args['customHeader'] ?? '',
  );
}

List<IptvChannelEntry> _parseM3uBytesCompute(Map<String, Object> args) {
  final bytes = args['bytes'] as List<int>? ?? const <int>[];
  final content = utf8.decode(bytes, allowMalformed: true);
  return FloxIptvIngestionService.parseM3uContent(
    sourceLabel: (args['sourceLabel'] ?? 'IPTV').toString(),
    content: content,
    customHeader: (args['customHeader'] ?? '').toString(),
  );
}

List<IptvChannelEntry> _parseXtreamLiveCompute(Map<String, Object> args) {
  final bytes = args['bytes'] as List<int>? ?? const <int>[];
  final list = FloxIptvIngestionService._decodeJsonList(bytes);
  final catMap = (args['catMap'] as Map).cast<String, String>();
  final sourceLabel = (args['sourceLabel'] ?? 'IPTV').toString();
  final base = (args['base'] ?? '').toString();
  final pathUser = (args['pathUser'] ?? '').toString();
  final pathPass = (args['pathPass'] ?? '').toString();
  final username = (args['username'] ?? '').toString();
  final password = (args['password'] ?? '').toString();
  final liveExt = (args['liveExt'] ?? 'ts').toString();
  final customHeader = (args['customHeader'] ?? '').toString();

  final out = <IptvChannelEntry>[];
  for (int i = 0; i < list.length; i++) {
    final item = list[i];
    if (item is! Map) continue;
    final streamId = (item['stream_id'] ?? '').toString();
    if (streamId.isEmpty) continue;
    final name = (item['name'] ?? 'Live Channel ${i + 1}').toString();
    final cid = (item['category_id'] ?? '').toString();
    final group = catMap[cid] ?? 'Live TV';
    final icon = (item['stream_icon'] ?? '').toString();
    final lower = '$name $group'.toLowerCase();
    final restricted =
        lower.contains('adult') || lower.contains('erotic') || lower.contains('xxx');

    out.add(
      IptvChannelEntry(
        id: 'xt-$sourceLabel-live-$streamId',
        number: (item['num'] ?? (100 + i + 1)).toString(),
        name: name,
        group: group,
        sourceName: sourceLabel,
        mediaKind: 'live',
        maturity: restricted ? 'TV-MA' : 'LIVE',
        streamUrl: '$base/live/$pathUser/$pathPass/$streamId.$liveExt',
        backdropUrl: icon,
        currentProgram: 'Live Channel Broadcast',
        currentTimeRange: 'LIVE',
        nextProgram: 'Scheduled Guide',
        epgSynopsis: '$sourceLabel Live TV • $group',
        progress: 0.5,
        isLive: true,
        isRestricted: restricted,
        xtreamBaseUrl: base,
        xtreamUsername: username,
        xtreamPassword: password,
        xtreamStreamId: streamId,
        customHeader: customHeader,
      ),
    );
  }
  return out;
}

List<IptvChannelEntry> _parseXtreamVodCompute(Map<String, Object> args) {
  final bytes = args['bytes'] as List<int>? ?? const <int>[];
  final list = FloxIptvIngestionService._decodeJsonList(bytes);
  final catMap = (args['catMap'] as Map).cast<String, String>();
  final sourceLabel = (args['sourceLabel'] ?? 'IPTV').toString();
  final base = (args['base'] ?? '').toString();
  final pathUser = (args['pathUser'] ?? '').toString();
  final pathPass = (args['pathPass'] ?? '').toString();
  final username = (args['username'] ?? '').toString();
  final password = (args['password'] ?? '').toString();
  final customHeader = (args['customHeader'] ?? '').toString();

  final out = <IptvChannelEntry>[];
  for (int i = 0; i < list.length; i++) {
    final item = list[i];
    if (item is! Map) continue;
    final streamId = (item['stream_id'] ?? '').toString();
    if (streamId.isEmpty) continue;
    final name = (item['name'] ?? 'Movie ${i + 1}').toString();
    final extRaw = (item['container_extension'] ?? 'mp4').toString().trim();
    final ext = extRaw.isEmpty ? 'mp4' : extRaw;
    final cid = (item['category_id'] ?? '').toString();
    final group = catMap[cid] ?? 'VOD Movies';
    final cover = (item['stream_icon'] ?? '').toString();
    final lower = '$name $group'.toLowerCase();
    final restricted =
        lower.contains('adult') || lower.contains('erotic') || lower.contains('xxx');

    out.add(
      IptvChannelEntry(
        id: 'xt-$sourceLabel-vod-$streamId',
        number: 'M${i + 1}',
        name: name,
        group: group,
        sourceName: sourceLabel,
        mediaKind: 'movie',
        maturity: restricted ? 'R' : 'VOD',
        streamUrl: '$base/movie/$pathUser/$pathPass/$streamId.$ext',
        backdropUrl: cover,
        currentProgram: 'On-Demand Movie ($ext)',
        currentTimeRange: 'VOD',
        nextProgram: 'Instant Stream',
        epgSynopsis: '$sourceLabel VOD Movie • $group',
        progress: 0.2,
        isLive: false,
        isRestricted: restricted,
        xtreamBaseUrl: base,
        xtreamUsername: username,
        xtreamPassword: password,
        xtreamStreamId: streamId,
        customHeader: customHeader,
      ),
    );
  }
  return out;
}

List<IptvChannelEntry> _parseXtreamSeriesCompute(Map<String, Object> args) {
  final bytes = args['bytes'] as List<int>? ?? const <int>[];
  final list = FloxIptvIngestionService._decodeJsonList(bytes);
  final catMap = (args['catMap'] as Map).cast<String, String>();
  final sourceLabel = (args['sourceLabel'] ?? 'IPTV').toString();
  final base = (args['base'] ?? '').toString();
  final pathUser = (args['pathUser'] ?? '').toString();
  final pathPass = (args['pathPass'] ?? '').toString();
  final username = (args['username'] ?? '').toString();
  final password = (args['password'] ?? '').toString();
  final customHeader = (args['customHeader'] ?? '').toString();

  final out = <IptvChannelEntry>[];
  for (int i = 0; i < list.length; i++) {
    final item = list[i];
    if (item is! Map) continue;
    final seriesId = (item['series_id'] ?? '').toString();
    if (seriesId.isEmpty) continue;
    final name = (item['name'] ?? 'Series ${i + 1}').toString();
    final cid = (item['category_id'] ?? '').toString();
    final group = catMap[cid] ?? 'VOD Series';
    final cover = (item['cover'] ?? '').toString();
    final plot = (item['plot'] ?? 'Xtream Series catalog entry').toString();
    final lower = '$name $group'.toLowerCase();
    final restricted =
        lower.contains('adult') || lower.contains('erotic') || lower.contains('xxx');

    out.add(
      IptvChannelEntry(
        id: 'xt-$sourceLabel-series-$seriesId',
        number: 'S${i + 1}',
        name: name,
        group: group,
        sourceName: sourceLabel,
        mediaKind: 'series',
        maturity: restricted ? 'TV-MA' : 'SERIES',
        streamUrl: '$base/series/$pathUser/$pathPass/$seriesId.mp4',
        backdropUrl: cover,
        currentProgram: 'Series • $group',
        currentTimeRange: 'SERIES',
        nextProgram: 'Episode catalog via series_id $seriesId',
        epgSynopsis: '$sourceLabel • $plot',
        progress: 0.3,
        isLive: false,
        isRestricted: restricted,
        xtreamBaseUrl: base,
        xtreamUsername: username,
        xtreamPassword: password,
        xtreamSeriesId: seriesId,
        customHeader: customHeader,
      ),
    );
  }
  return out;
}

class IptvChannelFilterIndex {
  static const List<String> countryFilterCodes = [
    'All',
    'US',
    'UK',
    'AU',
    'NZ',
    'IN',
  ];

  final List<IptvChannelEntry> channels;
  final Map<String, List<int>> byGroup;
  final Map<String, List<int>> byCountry;
  final Map<String, Set<int>> byCountrySet;
  final List<int> liveIndices;
  final List<int> movieIndices;
  final List<int> seriesIndices;
  final List<int> favIndices;
  final List<String> categories;
  final int revision;

  const IptvChannelFilterIndex({
    required this.channels,
    required this.byGroup,
    required this.byCountry,
    required this.byCountrySet,
    required this.liveIndices,
    required this.movieIndices,
    required this.seriesIndices,
    required this.favIndices,
    required this.categories,
    this.revision = 0,
  });

  static const IptvChannelFilterIndex empty = IptvChannelFilterIndex(
    channels: <IptvChannelEntry>[],
    byGroup: <String, List<int>>{},
    byCountry: <String, List<int>>{},
    byCountrySet: <String, Set<int>>{},
    liveIndices: <int>[],
    movieIndices: <int>[],
    seriesIndices: <int>[],
    favIndices: <int>[],
    categories: <String>['All', 'Events'],
  );

  /// Instant (<16ms) pre-indexed category + media kind + country pill filter.
  /// [mediaFilter] is one of `'all'`, `'live'`, `'movies'`, `'series'`, `'favourites'`, `'category'`.
  List<IptvChannelEntry> filter({
    String mediaFilter = 'all',
    String category = 'All',
    String country = 'All',
    Set<String>? liveFavouriteIds,
  }) {
    if (channels.isEmpty) return const <IptvChannelEntry>[];

    List<int>? baseIndices;
    switch (mediaFilter) {
      case 'live':
        baseIndices = liveIndices;
        break;
      case 'movies':
        baseIndices = movieIndices;
        break;
      case 'series':
        baseIndices = seriesIndices;
        break;
      case 'favourites':
        if (liveFavouriteIds != null) {
          final countrySet =
              country == 'All' ? null : (byCountrySet[country] ?? const <int>{});
          final out = <IptvChannelEntry>[];
          for (int i = 0; i < channels.length; i++) {
            if (!liveFavouriteIds.contains(channels[i].id)) continue;
            if (countrySet != null && !countrySet.contains(i)) continue;
            out.add(channels[i]);
          }
          return out;
        }
        baseIndices = favIndices;
        break;
      case 'category':
        final catKey = category.trim().toLowerCase();
        if (catKey.isEmpty || catKey == 'all') {
          baseIndices = null;
        } else if (byGroup.containsKey(catKey)) {
          baseIndices = byGroup[catKey];
        } else {
          final merged = <int>[];
          byGroup.forEach((gKey, idxs) {
            if (gKey.contains(catKey)) merged.addAll(idxs);
          });
          baseIndices = merged;
        }
        break;
      default:
        baseIndices = null;
    }

    if (country == 'All') {
      if (baseIndices == null) return channels;
      return [
        for (final idx in baseIndices)
          if (idx >= 0 && idx < channels.length) channels[idx],
      ];
    }

    final countryIndices = byCountry[country];
    if (countryIndices == null || countryIndices.isEmpty) {
      return const <IptvChannelEntry>[];
    }
    if (baseIndices == null) {
      return [
        for (final idx in countryIndices)
          if (idx >= 0 && idx < channels.length) channels[idx],
      ];
    }

    final countrySet = byCountrySet[country] ?? countryIndices.toSet();
    return [
      for (final idx in baseIndices)
        if (idx >= 0 && idx < channels.length && countrySet.contains(idx))
          channels[idx],
    ];
  }
}

class IptvChannelEntry {
  final String id;
  final String number;
  final String name;
  final String group;
  final String sourceName;
  final String mediaKind; // 'live', 'movie', 'series'
  final String maturity;
  final String streamUrl;
  final String backdropUrl;
  final String currentProgram;
  final String currentTimeRange;
  final String nextProgram;
  final String epgSynopsis;
  final double progress;
  final bool isLive;
  final bool isRestricted;
  final String xtreamBaseUrl;
  final String xtreamUsername;
  final String xtreamPassword;
  final String xtreamSeriesId;
  final String xtreamStreamId;
  final String customHeader;

  const IptvChannelEntry({
    required this.id,
    required this.number,
    required this.name,
    required this.group,
    this.sourceName = 'FLOX',
    this.mediaKind = 'live',
    this.maturity = 'NR',
    required this.streamUrl,
    this.backdropUrl = '',
    required this.currentProgram,
    required this.currentTimeRange,
    required this.nextProgram,
    required this.epgSynopsis,
    this.progress = 0.45,
    this.isLive = true,
    this.isRestricted = false,
    this.xtreamBaseUrl = '',
    this.xtreamUsername = '',
    this.xtreamPassword = '',
    this.xtreamSeriesId = '',
    this.xtreamStreamId = '',
    this.customHeader = '',
  });

  IptvChannelEntry copyWithEpg({
    String? currentProgram,
    String? currentTimeRange,
    String? nextProgram,
    String? epgSynopsis,
    double? progress,
  }) =>
      IptvChannelEntry(
        id: id,
        number: number,
        name: name,
        group: group,
        sourceName: sourceName,
        mediaKind: mediaKind,
        maturity: maturity,
        streamUrl: streamUrl,
        backdropUrl: backdropUrl,
        currentProgram: currentProgram ?? this.currentProgram,
        currentTimeRange: currentTimeRange ?? this.currentTimeRange,
        nextProgram: nextProgram ?? this.nextProgram,
        epgSynopsis: epgSynopsis ?? this.epgSynopsis,
        progress: progress ?? this.progress,
        isLive: isLive,
        isRestricted: isRestricted,
        xtreamBaseUrl: xtreamBaseUrl,
        xtreamUsername: xtreamUsername,
        xtreamPassword: xtreamPassword,
        xtreamSeriesId: xtreamSeriesId,
        xtreamStreamId: xtreamStreamId,
        customHeader: customHeader,
      );

  bool get currentlyOnLive =>
      isLive &&
      mediaKind == 'live' &&
      streamUrl.trim().isNotEmpty &&
      currentProgram.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'name': name,
        'group': group,
        'sourceName': sourceName,
        'mediaKind': mediaKind,
        'maturity': maturity,
        'streamUrl': streamUrl,
        'backdropUrl': backdropUrl,
        'currentProgram': currentProgram,
        'currentTimeRange': currentTimeRange,
        'nextProgram': nextProgram,
        'epgSynopsis': epgSynopsis,
        'progress': progress,
        'isLive': isLive,
        'isRestricted': isRestricted,
        'xtreamBaseUrl': xtreamBaseUrl,
        'xtreamUsername': xtreamUsername,
        'xtreamPassword': xtreamPassword,
        'xtreamSeriesId': xtreamSeriesId,
        'xtreamStreamId': xtreamStreamId,
        'customHeader': customHeader,
      };

  factory IptvChannelEntry.fromJson(Map<String, dynamic> m) => IptvChannelEntry(
        id: (m['id'] ?? '').toString(),
        number: (m['number'] ?? '0').toString(),
        name: (m['name'] ?? '').toString(),
        group: (m['group'] ?? 'Live TV').toString(),
        sourceName: (m['sourceName'] ?? 'FLOX').toString(),
        mediaKind: (m['mediaKind'] ?? 'live').toString(),
        maturity: (m['maturity'] ?? 'NR').toString(),
        streamUrl: (m['streamUrl'] ?? '').toString(),
        backdropUrl: (m['backdropUrl'] ?? '').toString(),
        currentProgram: (m['currentProgram'] ?? 'Live Broadcast').toString(),
        currentTimeRange: (m['currentTimeRange'] ?? 'LIVE').toString(),
        nextProgram: (m['nextProgram'] ?? 'Scheduled Guide').toString(),
        epgSynopsis: (m['epgSynopsis'] ?? '').toString(),
        progress: (m['progress'] as num?)?.toDouble() ?? 0.5,
        isLive: m['isLive'] != false,
        isRestricted: m['isRestricted'] == true,
        xtreamBaseUrl: (m['xtreamBaseUrl'] ?? '').toString(),
        xtreamUsername: (m['xtreamUsername'] ?? '').toString(),
        xtreamPassword: (m['xtreamPassword'] ?? '').toString(),
        xtreamSeriesId: (m['xtreamSeriesId'] ?? '').toString(),
        xtreamStreamId: (m['xtreamStreamId'] ?? '').toString(),
        customHeader: (m['customHeader'] ?? '').toString(),
      );
}

class FloxIptvIngestionStore {
  static List<IptvChannelEntry> entries = [];
  static int liveCount = 0;
  static int vodCount = 0;
  static int seriesCount = 0;
  static int epgProgramCount = 0;
  static String summaryText = 'Live Channels: 0 | Movies: 0 | Series: 0';
  static bool isSyncing = false;
  static bool stopRequested = false;
  static String lastError = '';
  static DateTime? lastUpdatedAt;
  static String lastReportSummary = 'No update run yet.';
  static int lastLatencyMs = 0;
  static String networkLabel = 'Wi-Fi';
  static String authStatus = 'OK';
  static String serverStatus = 'Standby';
  static final ValueNotifier<IptvIngestionProgress> progressNotifier =
      ValueNotifier<IptvIngestionProgress>(const IptvIngestionProgress());
  static final ValueNotifier<IptvHydratedCounts> countsNotifier =
      ValueNotifier<IptvHydratedCounts>(const IptvHydratedCounts());
  static final ValueNotifier<IptvChannelFilterIndex?> filterIndexNotifier =
      ValueNotifier<IptvChannelFilterIndex?>(null);

  static IptvChannelFilterIndex? get filterIndex => filterIndexNotifier.value;
  static int snapshotRevision = 0;
  static int _filterIndexRevision = 0;
  static final Map<String, Future<void>> _inFlightCacheLoads = {};

  static String formatErrorStatus(String rawError) {
    final trimmed = rawError.trim();
    if (trimmed.isEmpty) return 'Offline';
    final httpMatch = RegExp(r'HTTP\s+(\d{3})').firstMatch(trimmed);
    if (httpMatch != null) {
      return 'Error: HTTP ${httpMatch.group(1)}';
    }
    if (trimmed.contains('SocketException')) {
      return 'Error: SocketException';
    }
    if (trimmed.contains('HandshakeException')) {
      return 'Error: HandshakeException';
    }
    if (trimmed.contains('TimeoutException')) {
      return 'Error: TimeoutException';
    }
    if (trimmed.toLowerCase().contains('auth=0') ||
        trimmed.toLowerCase().contains('auth rejected')) {
      return 'Error: Auth Rejected';
    }
    if (trimmed.toLowerCase().contains('cors')) {
      return 'Error: CORS Blocked';
    }
    final cleaned = trimmed
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .split('\n')
        .first
        .trim();
    if (cleaned.isEmpty) return 'Error: Sync Failed';
    final short = cleaned.length > 36 ? '${cleaned.substring(0, 36)}...' : cleaned;
    return short.startsWith('Error:') ? short : 'Error: $short';
  }

  static String _sanitizePid(String profileId) => profileId
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_]'), '_');

  static int get effectiveLiveCount {
    if (liveCount > 0) return liveCount;
    final fromSources = FloxSettingsStore.iptvSources
        .where((s) => s.isEnabled)
        .fold<int>(0, (acc, s) => acc + s.tvCount);
    if (fromSources > 0) return fromSources;
    if (entries.isNotEmpty) {
      return entries.where((e) => e.mediaKind == 'live').length;
    }
    return 0;
  }

  static int get effectiveVodCount {
    if (vodCount > 0) return vodCount;
    final fromSources = FloxSettingsStore.iptvSources
        .where((s) => s.isEnabled)
        .fold<int>(0, (acc, s) => acc + s.movieCount);
    if (fromSources > 0) return fromSources;
    if (entries.isNotEmpty) {
      return entries.where((e) => e.mediaKind == 'movie').length;
    }
    return 0;
  }

  static int get effectiveSeriesCount {
    if (seriesCount > 0) return seriesCount;
    final fromSources = FloxSettingsStore.iptvSources
        .where((s) => s.isEnabled)
        .fold<int>(0, (acc, s) => acc + s.seriesCount);
    if (fromSources > 0) return fromSources;
    if (entries.isNotEmpty) {
      return entries.where((e) => e.mediaKind == 'series').length;
    }
    return 0;
  }

  static int get effectiveProgramCount {
    if (epgProgramCount > 0) return epgProgramCount;
    final fromSources = FloxSettingsStore.iptvSources
        .where((s) => s.isEnabled)
        .fold<int>(0, (acc, s) => acc + s.programCount);
    if (fromSources > 0) return fromSources;
    final l = effectiveLiveCount;
    return l > 0 ? l * 2 : 0;
  }

  static bool get hasHydratedContent =>
      entries.isNotEmpty ||
      effectiveLiveCount > 0 ||
      effectiveVodCount > 0 ||
      effectiveSeriesCount > 0;

  static String get effectiveSummaryText =>
      'Live Channels: $effectiveLiveCount | Movies: $effectiveVodCount | Series: $effectiveSeriesCount';

  static String get effectiveReportSummary {
    if (!hasHydratedContent) return lastReportSummary;
    final l = effectiveLiveCount;
    final v = effectiveVodCount;
    final s = effectiveSeriesCount;
    final p = effectiveProgramCount;
    return 'Live TV = $l • Movies = $v • Series = $s • TV Programs = $p'
        '${lastLatencyMs > 0 ? ' (${lastLatencyMs}ms)' : ''}'
        '${lastError.isNotEmpty ? ' • $lastError' : ''}';
  }

  static void _emitCounts() {
    countsNotifier.value = IptvHydratedCounts(
      liveCount: effectiveLiveCount,
      vodCount: effectiveVodCount,
      seriesCount: effectiveSeriesCount,
      programCount: effectiveProgramCount,
      lastUpdatedAt: lastUpdatedAt,
      lastLatencyMs: lastLatencyMs,
      serverStatus: serverStatus,
    );
  }

  static Future<void> _rebuildDefaultFilterIndex(
    List<IptvChannelEntry> items,
  ) async {
    final rev = ++_filterIndexRevision;
    if (items.isEmpty) {
      filterIndexNotifier.value = IptvChannelFilterIndex.empty;
      return;
    }
    try {
      final built = await FloxIptvIngestionService.buildChannelFilterIndex(
        items,
        sortCategoriesAz:
            FloxExtendedSettingsStore.iptvGroupSortMode == 'Sort A-Z',
        revision: rev,
      );
      if (rev == _filterIndexRevision) {
        filterIndexNotifier.value = built;
      }
    } catch (_) {}
  }

  static Future<void> _persistCountsToPrefs(
    String profileId, {
    required int live,
    required int vod,
    required int series,
    required int programs,
    int latencyMs = 0,
    String? updatedAtIso,
  }) async {
    if (live <= 0 && vod <= 0 && series <= 0) return;
    try {
      final pid = _sanitizePid(profileId);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'flox_${pid}_iptv_counts_v1',
        jsonEncode({
          'live': live,
          'vod': vod,
          'series': series,
          'programs': programs,
          'latencyMs': latencyMs,
          'updatedAt': updatedAtIso ?? DateTime.now().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  static Future<void> _loadCountsFromPrefsIfNeeded(String profileId) async {
    if (!FloxIptvIngestionService.hasConfiguredPlaylist()) return;
    if (liveCount > 0 || vodCount > 0 || seriesCount > 0) return;
    try {
      final pid = _sanitizePid(profileId);
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('flox_${pid}_iptv_counts_v1');
      if (raw == null || raw.isEmpty) return;
      final dec = jsonDecode(raw);
      if (dec is! Map) return;
      final l = (dec['live'] as num?)?.toInt() ?? 0;
      final v = (dec['vod'] as num?)?.toInt() ?? 0;
      final s = (dec['series'] as num?)?.toInt() ?? 0;
      final p = (dec['programs'] as num?)?.toInt() ?? 0;
      final lat = (dec['latencyMs'] as num?)?.toInt() ?? 0;
      final dt = DateTime.tryParse((dec['updatedAt'] ?? '').toString());
      if (l <= 0 && v <= 0 && s <= 0) return;
      if (liveCount == 0 && vodCount == 0 && seriesCount == 0) {
        liveCount = l;
        vodCount = v;
        seriesCount = s;
        epgProgramCount = p > 0 ? p : (l * 2);
        if (lat > 0 && lastLatencyMs == 0) lastLatencyMs = lat;
        if (dt != null && lastUpdatedAt == null) lastUpdatedAt = dt;
        serverStatus = 'Online';
        lastReportSummary =
            'Live TV = $liveCount • Movies = $vodCount • Series = $seriesCount • TV Programs = $epgProgramCount';
        summaryText =
            'Live Channels: $liveCount | Movies: $vodCount | Series: $seriesCount';
        _emitCounts();
        FloxSettingsStore.notifySyncChanged();
      }
    } catch (_) {}
  }

  static void hydrateFromSources(List<IptvPlaylistSource> sources) {
    resetStaleSyncStateOnColdStart();
    final enabled = sources.where((s) => s.isEnabled).toList();
    if (enabled.isEmpty) {
      _emitCounts();
      return;
    }
    int sumLive = 0;
    int sumVod = 0;
    int sumSeries = 0;
    int sumPrograms = 0;
    int bestLatency = 0;
    DateTime? latest;
    for (final s in enabled) {
      sumLive += s.tvCount;
      sumVod += s.movieCount;
      sumSeries += s.seriesCount;
      sumPrograms += s.programCount;
      if (s.lastLatencyMs > 0 &&
          (bestLatency == 0 || s.lastLatencyMs < bestLatency)) {
        bestLatency = s.lastLatencyMs;
      }
      final parsedDt = DateTime.tryParse(s.lastUpdatedAt.trim());
      if (parsedDt != null && (latest == null || parsedDt.isAfter(latest))) {
        latest = parsedDt;
      }
    }
    if (sumLive > 0 || sumVod > 0 || sumSeries > 0) {
      liveCount = sumLive;
      vodCount = sumVod;
      seriesCount = sumSeries;
      epgProgramCount = sumPrograms > 0 ? sumPrograms : (sumLive * 2);
      if (latest != null) lastUpdatedAt = latest;
      if (bestLatency > 0) lastLatencyMs = bestLatency;
      serverStatus = 'Online';
      lastReportSummary =
          'Live TV = $liveCount • Movies = $vodCount • Series = $seriesCount • TV Programs = $epgProgramCount';
      summaryText =
          'Live Channels: $liveCount | Movies: $vodCount | Series: $seriesCount';
      _emitCounts();
    }
  }

  static Future<void> saveChannelCache(
    List<IptvChannelEntry> items, {
    String? profileId,
  }) async {
    if (items.isEmpty) return;
    final pid = _sanitizePid(profileId ?? FloxProfileStorage.activeProfileId);
    final l = items.where((e) => e.mediaKind == 'live').length;
    final v = items.where((e) => e.mediaKind == 'movie').length;
    final s = items.where((e) => e.mediaKind == 'series').length;
    await _persistCountsToPrefs(
      pid,
      live: l > 0 ? l : liveCount,
      vod: v > 0 ? v : vodCount,
      series: s > 0 ? s : seriesCount,
      programs: epgProgramCount > 0 ? epgProgramCount : ((l > 0 ? l : liveCount) * 2),
      latencyMs: lastLatencyMs,
      updatedAtIso: lastUpdatedAt?.toIso8601String(),
    );
    if (kIsWeb) return;
    final rawMaps = [for (final e in items) e.toJson()];
    await flox_io.saveGzipJsonCache(pid, rawMaps);
  }

  static Future<void> loadCachedIntoStoreIfNeeded(String profileId) {
    final pid = _sanitizePid(profileId);
    final existing = _inFlightCacheLoads[pid];
    if (existing != null) return existing;

    final future = _loadCachedIntoStoreImpl(pid).whenComplete(() {
      _inFlightCacheLoads.remove(pid);
    });
    _inFlightCacheLoads[pid] = future;
    return future;
  }

  static Future<void> _loadCachedIntoStoreImpl(String pid) async {
    await _loadCountsFromPrefsIfNeeded(pid);
    if (kIsWeb || entries.isNotEmpty) return;
    try {
      final decodedMaps = await flox_io.loadGzipJsonCache(pid);
      if (decodedMaps.isEmpty || entries.isNotEmpty) return;
      final hydrated = [
        for (final m in decodedMaps) IptvChannelEntry.fromJson(m),
      ];
      final l = hydrated.where((e) => e.mediaKind == 'live').length;
      final v = hydrated.where((e) => e.mediaKind == 'movie').length;
      final s = hydrated.where((e) => e.mediaKind == 'series').length;
      updateSnapshot(
        nextEntries: hydrated,
        live: l > 0 ? l : liveCount,
        vod: v > 0 ? v : vodCount,
        series: s > 0 ? s : seriesCount,
        programs: epgProgramCount > 0
            ? epgProgramCount
            : ((l > 0 ? l : liveCount) * 2),
        persistCounts: false,
        preserveUpdatedAt: true,
      );
      FloxSettingsStore.notifySyncChanged();
    } catch (_) {}
  }

  static void resetStaleSyncStateOnColdStart({bool hasActiveWorker = false}) {
    if (hasActiveWorker || FloxIptvIngestionService.isRefreshing || isSyncing) {
      return;
    }
    if (progressNotifier.value.isUpdating) {
      stopRequested = false;
      progressNotifier.value = const IptvIngestionProgress(
        isUpdating: false,
        phaseLabel: 'Idle',
        processedCount: 0,
        etaSeconds: 0,
        elapsedSeconds: 0,
      );
    }
  }

  static void requestStopUpdate() {
    stopRequested = true;
    isSyncing = false;
    FloxIptvIngestionService.cancelActiveSync();
    FloxIptvIngestionService._stopEtaTicker();
    progressNotifier.value = const IptvIngestionProgress(
      isUpdating: false,
      phaseLabel: 'Update cancelled',
      processedCount: 0,
      etaSeconds: 0,
      elapsedSeconds: 0,
    );
  }

  static void updateSnapshot({
    required List<IptvChannelEntry> nextEntries,
    required int live,
    required int vod,
    required int series,
    int programs = 0,
    int latencyMs = 0,
    String error = '',
    String? report,
    bool persistCounts = true,
    bool preserveUpdatedAt = false,
  }) {
    snapshotRevision++;
    entries = List<IptvChannelEntry>.from(nextEntries);
    liveCount = live;
    vodCount = vod;
    seriesCount = series;
    epgProgramCount = programs > 0 ? programs : (live * 2);
    lastError = error;
    if (!preserveUpdatedAt || lastUpdatedAt == null) {
      lastUpdatedAt = DateTime.now();
    }
    if (latencyMs > 0) lastLatencyMs = latencyMs;
    serverStatus = nextEntries.isNotEmpty
        ? 'Online'
        : (error.isNotEmpty ? formatErrorStatus(error) : 'Standby');
    authStatus = error.toLowerCase().contains('auth') ? 'Auth Error' : 'OK';
    lastReportSummary = report ??
        'Live TV = $live • Movies = $vod • Series = $series • TV Programs = $epgProgramCount'
            '${latencyMs > 0 ? ' (${latencyMs}ms)' : ''}'
            '${error.isNotEmpty ? ' • $error' : ''}';
    summaryText = 'Live Channels: $live | Movies: $vod | Series: $series';
    _emitCounts();
    unawaited(_rebuildDefaultFilterIndex(entries));
    if (persistCounts && (live > 0 || vod > 0 || series > 0)) {
      unawaited(
        _persistCountsToPrefs(
          FloxProfileStorage.activeProfileId,
          live: live,
          vod: vod,
          series: series,
          programs: epgProgramCount,
          latencyMs: lastLatencyMs,
          updatedAtIso: lastUpdatedAt?.toIso8601String(),
        ),
      );
    }
  }

  static void clear() {
    snapshotRevision++;
    entries = [];
    liveCount = 0;
    vodCount = 0;
    seriesCount = 0;
    epgProgramCount = 0;
    lastError = '';
    serverStatus = 'Standby';
    summaryText = 'Live Channels: 0 | Movies: 0 | Series: 0';
    _filterIndexRevision++;
    filterIndexNotifier.value = null;
    FloxIptvIngestionService.resetSyncCooldown();
    _emitCounts();
  }
}

class IptvIngestionResult {
  final List<IptvChannelEntry> entries;
  final int liveCount;
  final int vodCount;
  final int seriesCount;
  final String? error;

  const IptvIngestionResult({
    required this.entries,
    required this.liveCount,
    required this.vodCount,
    required this.seriesCount,
    this.error,
  });
}

class FloxIptvIngestionService {
  // Reads per-profile Web CORS proxy prefix from FloxSettingsStore when kIsWeb is true.
  static String get webCorsProxyBase => FloxSettingsStore.webCorsProxyUrl.trim();

  static final Map<String, ({String ip, DateTime expiresAt})> _dohCache = {};

  // Strict singleton lock + Future deduplication + cooldown for iptv.provider refresh
  static bool _isRefreshing = false;
  static bool get isRefreshing => _isRefreshing;
  static Future<IptvIngestionResult>? _inFlightSyncFuture;
  static final Map<String, Future<IptvIngestionResult>> _inFlightPerPlaylist = {};
  static IptvSyncCancellationToken? _activeCancelToken;
  static IptvSyncCancellationToken? get activeCancelToken => _activeCancelToken;
  static final List<VoidCallback> _externalCancelListeners = [];

  static void addExternalCancelListener(VoidCallback listener) {
    if (!_externalCancelListeners.contains(listener)) {
      _externalCancelListeners.add(listener);
    }
  }

  static void removeExternalCancelListener(VoidCallback listener) {
    _externalCancelListeners.remove(listener);
  }

  static IptvSyncCancellationToken beginCancelToken() {
    _activeCancelToken?.cancel();
    final token = IptvSyncCancellationToken();
    _activeCancelToken = token;
    FloxIptvIngestionStore.stopRequested = false;
    return token;
  }

  static void cancelActiveSync() {
    _activeCancelToken?.cancel();
    for (final cb in List<VoidCallback>.from(_externalCancelListeners)) {
      try {
        cb();
      } catch (_) {}
    }
  }

  static void clearCancelToken(IptvSyncCancellationToken token) {
    if (identical(_activeCancelToken, token)) {
      _activeCancelToken = null;
    }
  }

  static bool looksLikeHtmlBody(List<int> bytes) {
    if (bytes.isEmpty) return false;
    final sampleLen = bytes.length < 256 ? bytes.length : 256;
    final prefix = utf8.decode(bytes.sublist(0, sampleLen), allowMalformed: true).trimLeft().toLowerCase();
    return prefix.startsWith('<!doctype') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<head') ||
        prefix.startsWith('<body') ||
        prefix.startsWith('<?xml');
  }

  static bool isValidJsonResponse(http.Response res) {
    return res.statusCode >= 200 &&
        res.statusCode < 300 &&
        !looksLikeHtmlBody(res.bodyBytes);
  }

  static String describeHttpError(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      if (looksLikeHtmlBody(res.bodyBytes)) {
        return 'HTTP ${res.statusCode} (provider returned HTML/challenge page)';
      }
      return 'HTTP ${res.statusCode}';
    }
    if (looksLikeHtmlBody(res.bodyBytes)) {
      return 'Provider returned HTML/challenge page instead of JSON';
    }
    return 'HTTP ${res.statusCode}';
  }

  static DateTime? _lastSuccessfulSyncAt;
  static DateTime? _lastSyncAttemptAt;
  static String _lastSyncedProfileId = '';
  static String _autoSyncedLoginKey = '';
  static Timer? _etaTicker;
  static int _lastMeasuredSyncSeconds = 14;
  static const Duration syncCooldown = Duration(seconds: 45);
  static const Duration failureCooldown = Duration(seconds: 8);

  static void resetSyncCooldown() {
    _lastSuccessfulSyncAt = null;
    _lastSyncAttemptAt = null;
    _lastSyncedProfileId = '';
    _autoSyncedLoginKey = '';
  }

  // Playback-active coordination so background sync/EPG never starves active decoding.
  static bool _isPlaybackActive = false;
  static Completer<void>? _playbackResumeCompleter;

  static void setPlaybackActive(bool active) {
    if (_isPlaybackActive == active) return;
    _isPlaybackActive = active;
    if (!active) {
      final c = _playbackResumeCompleter;
      _playbackResumeCompleter = null;
      if (c != null && !c.isCompleted) {
        c.complete();
      }
    }
  }

  static Future<void> _waitWhilePlaybackActive() async {
    while (_isPlaybackActive && !FloxIptvIngestionStore.stopRequested) {
      _playbackResumeCompleter ??= Completer<void>();
      try {
        await _playbackResumeCompleter!.future.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
  }

  static void _startEtaTicker(Stopwatch sw) {
    _stopEtaTicker();
    _etaTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isRefreshing || FloxIptvIngestionStore.stopRequested) {
        _stopEtaTicker();
        return;
      }
      if (_isPlaybackActive) return;
      final cur = FloxIptvIngestionStore.progressNotifier.value;
      if (!cur.isUpdating) return;
      final elapsed = sw.elapsed.inSeconds;
      int nextEta;
      final frac = cur.fraction;
      if (frac != null && frac >= 0.12 && frac < 0.99 && elapsed >= 2) {
        final projected =
            (elapsed * (1.0 - frac) / frac).round().clamp(1, 45);
        final prev = cur.etaSeconds;
        nextEta = prev != null && prev > 1
            ? ((prev - 1 + projected) ~/ 2).clamp(1, 45)
            : projected;
      } else if (cur.etaSeconds != null && cur.etaSeconds! > 1) {
        nextEta = cur.etaSeconds! - 1;
      } else {
        nextEta = (_lastMeasuredSyncSeconds - elapsed).clamp(1, 30);
      }
      FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
        isUpdating: true,
        phaseLabel: cur.phaseLabel,
        processedCount: cur.processedCount,
        currentSourceName: cur.currentSourceName,
        fraction: cur.fraction,
        etaSeconds: nextEta,
        elapsedSeconds: elapsed,
      );
    });
  }

  static void _stopEtaTicker() {
    _etaTicker?.cancel();
    _etaTicker = null;
  }

  static String detectCountryCode(String name, String group) =>
      _detectCountryTagInIsolate(name, group);

  /// Pre-indexes channels in a background isolate via [compute()] so switching
  /// categories or `All | US | UK | AU | NZ | IN` filter pills is <16ms.
  static Future<IptvChannelFilterIndex> buildChannelFilterIndex(
    List<IptvChannelEntry> channels, {
    Set<String> favouriteIds = const <String>{},
    bool sortCategoriesAz = false,
    int revision = 0,
  }) async {
    if (channels.isEmpty) {
      return IptvChannelFilterIndex.empty;
    }
    final names = [for (final c in channels) c.name];
    final groups = [for (final c in channels) c.group];
    final kinds = [for (final c in channels) c.mediaKind];
    final favs = [for (final c in channels) favouriteIds.contains(c.id)];

    final raw = await compute(_buildChannelFilterIndexIsolate, <String, Object>{
      'names': names,
      'groups': groups,
      'kinds': kinds,
      'favs': favs,
      'sortAz': sortCategoriesAz,
    });

    final byGroup = (raw['byGroup'] as Map).map(
      (k, v) => MapEntry(k.toString(), (v as List).cast<int>()),
    );
    final byCountry = (raw['byCountry'] as Map).map(
      (k, v) => MapEntry(k.toString(), (v as List).cast<int>()),
    );
    final byCountrySet = <String, Set<int>>{
      for (final entry in byCountry.entries) entry.key: entry.value.toSet(),
    };
    return IptvChannelFilterIndex(
      channels: List<IptvChannelEntry>.unmodifiable(channels),
      byGroup: byGroup,
      byCountry: byCountry,
      byCountrySet: byCountrySet,
      liveIndices: (raw['liveIndices'] as List).cast<int>(),
      movieIndices: (raw['movieIndices'] as List).cast<int>(),
      seriesIndices: (raw['seriesIndices'] as List).cast<int>(),
      favIndices: (raw['favIndices'] as List).cast<int>(),
      categories: (raw['categories'] as List).cast<String>(),
      revision: revision,
    );
  }

  static String? _effectiveDohEndpoint() {
    if (FloxExtendedSettingsStore.iptvDohEnabled) {
      final custom = FloxExtendedSettingsStore.iptvDohUrl.trim();
      if (custom.startsWith('http')) return custom;
    }
    switch (FloxExtendedSettingsStore.iptvDnsProvider) {
      case 'ControlD Free DNS':
        return 'https://freedns.controld.com/p0';
      case 'Cloudflare (1.1.1.1)':
      case 'Cloudflare 1.1.1.1':
        return 'https://cloudflare-dns.com/dns-query';
      case 'Google (8.8.8.8)':
      case 'Google DNS':
        return 'https://dns.google/dns-query';
      case 'NextDNS':
        return 'https://dns.nextdns.io/dns-query';
      default:
        return FloxExtendedSettingsStore.iptvDohEnabled
            ? 'https://cloudflare-dns.com/dns-query'
            : null;
    }
  }

  static bool get isDohActive => _effectiveDohEndpoint() != null;

  static http.Client createClient({
    Duration connectionTimeout = const Duration(seconds: 60),
  }) {
    return flox_io.createFloxHttpClient(
      connectionTimeout: connectionTimeout,
      dohHostResolver: (!kIsWeb && isDohActive) ? resolveHostViaDoh : null,
    );
  }

  static Future<String?> ensureDohProxyUrl() async {
    if (kIsWeb || !isDohActive) {
      if (!kIsWeb) {
        unawaited(flox_io.stopLocalDohProxy());
      }
      return null;
    }
    return flox_io.ensureLocalDohProxyStarted(resolveHostViaDoh);
  }

  static List<int> _buildDnsARecordQuery(String host) {
    final labels = host.split('.').where((s) => s.isNotEmpty).toList();
    final out = <int>[
      0x12, 0x34, // Transaction ID
      0x01, 0x00, // Standard recursive query
      0x00, 0x01, // QDCOUNT = 1
      0x00, 0x00, // ANCOUNT = 0
      0x00, 0x00, // NSCOUNT = 0
      0x00, 0x00, // ARCOUNT = 0
    ];
    for (final label in labels) {
      final bytes = utf8.encode(label);
      if (bytes.length > 63) continue;
      out.add(bytes.length);
      out.addAll(bytes);
    }
    out.addAll(const [
      0x00, // Root label
      0x00, 0x01, // QTYPE = A (1)
      0x00, 0x01, // QCLASS = IN (1)
    ]);
    return out;
  }

  static String? _parseFirstDnsIpv4Answer(List<int> packet) {
    if (packet.length < 12) return null;
    final qdCount = (packet[4] << 8) | packet[5];
    final anCount = (packet[6] << 8) | packet[7];
    int offset = 12;

    int skipName(int pos) {
      while (pos < packet.length) {
        final len = packet[pos];
        if (len == 0) return pos + 1;
        if ((len & 0xC0) == 0xC0) return pos + 2;
        pos += 1 + len;
      }
      return packet.length;
    }

    for (int i = 0; i < qdCount; i++) {
      offset = skipName(offset);
      offset += 4; // QTYPE + QCLASS
      if (offset > packet.length) return null;
    }

    for (int i = 0; i < anCount; i++) {
      offset = skipName(offset);
      if (offset + 10 > packet.length) return null;
      final type = (packet[offset] << 8) | packet[offset + 1];
      final rdLen = (packet[offset + 8] << 8) | packet[offset + 9];
      offset += 10;
      if (offset + rdLen > packet.length) return null;
      if (type == 1 && rdLen == 4) {
        return '${packet[offset]}.${packet[offset + 1]}.${packet[offset + 2]}.${packet[offset + 3]}';
      }
      offset += rdLen;
    }
    return null;
  }

  static Future<String?> resolveHostViaDoh(String host) async {
    final trimmed = host.trim();
    if (trimmed.isEmpty ||
        flox_io.isIpLiteral(trimmed) ||
        flox_io.isPrivateOrLanHost(trimmed) ||
        kIsWeb) {
      return null;
    }
    var endpoint = _effectiveDohEndpoint();
    if (endpoint == null) return null;
    if (endpoint.contains('dns.google/dns-query')) {
      endpoint = endpoint.replaceFirst('/dns-query', '/resolve');
    }
    final cacheKey = '$endpoint|$trimmed';
    final cached = _dohCache[cacheKey];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.ip;
    }

    // Bypass DoH connectionFactory for the DoH endpoint lookup itself.
    final dohClient = flox_io.createFloxHttpClient(
      connectionTimeout: const Duration(seconds: 6),
    );
    try {
      // 1. Try JSON DoH first (ControlD Free/Pro, Cloudflare, Google, NextDNS).
      try {
        final sep = endpoint.contains('?') ? '&' : '?';
        final dohUri = Uri.parse(
          '$endpoint${sep}name=${Uri.encodeQueryComponent(trimmed)}&type=A',
        );
        final res = await dohClient
            .get(dohUri, headers: const {'Accept': 'application/dns-json'})
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final dec = jsonDecode(res.body);
          final answers = (dec is Map ? dec['Answer'] as List? : null) ?? const [];
          for (final ans in answers) {
            if (ans is Map && ans['type'] == 1) {
              final ip = (ans['data'] ?? '').toString().trim();
              if (flox_io.isIpLiteral(ip)) {
                _dohCache[cacheKey] = (
                  ip: ip,
                  expiresAt: DateTime.now().add(const Duration(minutes: 15)),
                );
                return ip;
              }
            }
          }
        }
      } catch (_) {}

      // 2. Fallback: RFC 8484 wireformat application/dns-message POST.
      try {
        final wireEndpoint = endpoint.replaceFirst('/resolve', '/dns-query');
        final queryBytes = _buildDnsARecordQuery(trimmed);
        final wireRes = await dohClient
            .post(
              Uri.parse(wireEndpoint),
              headers: const {
                'Content-Type': 'application/dns-message',
                'Accept': 'application/dns-message',
              },
              body: queryBytes,
            )
            .timeout(const Duration(seconds: 6));
        if (wireRes.statusCode == 200) {
          final ip = _parseFirstDnsIpv4Answer(wireRes.bodyBytes);
          if (ip != null && flox_io.isIpLiteral(ip)) {
            _dohCache[cacheKey] = (
              ip: ip,
              expiresAt: DateTime.now().add(const Duration(minutes: 15)),
            );
            return ip;
          }
        }
      } catch (_) {}
    } finally {
      dohClient.close();
    }
    return null;
  }

  /// Returns the effective Xtream live stream extension (`'m3u8'` or `'ts'`)
  /// based on [FloxExtendedSettingsStore.playbackFormat] and platform.
  static String get effectiveXtreamLiveExtension {
    if (kIsWeb) return 'm3u8';
    switch (FloxExtendedSettingsStore.playbackFormat) {
      case 'hls':
        return 'm3u8';
      case 'mpegts':
        return 'ts';
      default:
        return FloxExtendedSettingsStore.iptvDeliveryFormat
                .toLowerCase()
                .contains('.ts')
            ? 'ts'
            : 'm3u8';
    }
  }

  /// Prepares stream URL for playback:
  /// - `'hls'` (or any `kIsWeb` platform, since browsers cannot play raw `.ts`):
  ///   rewrites `.ts` paths and `output=ts` query params to `.m3u8` / `output=m3u8`.
  /// - `'mpegts'` (native only): rewrites `.m3u8` paths and `output=m3u8` query
  ///   params to `.ts` / `output=ts`.
  /// - `'auto'`: keeps the playlist's default URL on native, and uses `.m3u8` on Web.
  static String preparePlayableStreamUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';

    final effectiveFormat =
        kIsWeb ? 'hls' : FloxExtendedSettingsStore.playbackFormat;

    String rewritten = trimmed;
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && effectiveFormat != 'auto') {
      final pathLower = parsed.path.toLowerCase();
      final isVodContainer = pathLower.endsWith('.mp4') ||
          pathLower.endsWith('.mkv') ||
          pathLower.endsWith('.avi') ||
          pathLower.endsWith('.mov') ||
          pathLower.endsWith('.webm');
      if (!isVodContainer) {
        var nextUri = parsed;
        if (effectiveFormat == 'hls') {
          if (pathLower.endsWith('.ts')) {
            final newPath =
                '${parsed.path.substring(0, parsed.path.length - 3)}.m3u8';
            nextUri = nextUri.replace(path: newPath);
          }
          if (nextUri.queryParameters['output']?.toLowerCase() == 'ts') {
            final qp = Map<String, String>.from(nextUri.queryParameters);
            qp['output'] = 'm3u8';
            nextUri = nextUri.replace(queryParameters: qp);
          }
        } else if (effectiveFormat == 'mpegts') {
          if (pathLower.endsWith('.m3u8')) {
            final newPath =
                '${parsed.path.substring(0, parsed.path.length - 5)}.ts';
            nextUri = nextUri.replace(path: newPath);
          }
          if (nextUri.queryParameters['output']?.toLowerCase() == 'm3u8') {
            final qp = Map<String, String>.from(nextUri.queryParameters);
            qp['output'] = 'ts';
            nextUri = nextUri.replace(queryParameters: qp);
          }
        }
        rewritten = nextUri.toString();
      }
    }
    return kIsWeb ? proxiedUri(rewritten).toString() : rewritten;
  }

  static const String defaultStreamUserAgent = 'VLC/3.0.20 LibVLC/3.0.20';
  static const String vlcFallbackUserAgent = 'VLC/3.0.20 LibVLC/3.0.20';
  static const String altStreamUserAgent = 'VLC/3.0.20 LibVLC/3.0.20';
  static const String defaultBrowserUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  static String stripBearerPrefix(String rawToken) {
    final trimmed = rawToken.trim();
    if (trimmed.toLowerCase().startsWith('bearer ')) {
      return trimmed.substring(7).trim();
    }
    return trimmed;
  }

  static String _activeTmdbHost = 'api.themoviedb.org';
  static const String _fallbackTmdbHost = 'api.tmdb.org';

  static String get activeTmdbHost => _activeTmdbHost;

  /// Builds a TMDB v3 or v4-token authenticated request (URI + headers) from
  /// saved settings so both 32-char v3 API keys and `eyJ...` v4 JWT tokens work.
  static ({Uri uri, Map<String, String> headers}) buildTmdbRequest(
    String path, {
    Map<String, String> queryParameters = const {},
    required String apiKeyOrToken,
    String? hostOverride,
  }) {
    final cleanKey = stripBearerPrefix(apiKeyOrToken)
        .replaceAll(RegExp(r'[\r\n\t ]+'), '')
        .trim();
    final isV4Token = cleanKey.startsWith('eyJ') || cleanKey.length > 40;
    final qp = <String, String>{
      ...queryParameters,
      if (!isV4Token && cleanKey.isNotEmpty) 'api_key': cleanKey,
    };
    if (!ParentalControlService.instance.isAdultUnlocked) {
      qp['include_adult'] = 'false';
      if (path.startsWith('/3/discover/')) {
        qp['certification_country'] = 'US';
        qp['certification.lte'] = 'PG-13';
      }
    }
    final uri = Uri.https(
      hostOverride ?? _activeTmdbHost,
      path,
      qp.isEmpty ? null : qp,
    );
    final headers = <String, String>{
      ...buildApiHeaders(),
      'Accept': 'application/json',
      if (isV4Token && cleanKey.isNotEmpty) 'Authorization': 'Bearer $cleanKey',
    };
    return (uri: uri, headers: headers);
  }

  /// Executes a TMDB GET request with automatic fallback from
  /// `api.themoviedb.org` to `api.tmdb.org` on timeout, DNS/connection error,
  /// or 5xx, remembering the working host for the current session.
  static Future<http.Response> getTmdb(
    String path, {
    Map<String, String> queryParameters = const {},
    required String apiKeyOrToken,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final primary = buildTmdbRequest(
      path,
      queryParameters: queryParameters,
      apiKeyOrToken: apiKeyOrToken,
    );
    try {
      final resp =
          await http.get(primary.uri, headers: primary.headers).timeout(timeout);
      if (resp.statusCode < 500 || _activeTmdbHost == _fallbackTmdbHost) {
        return resp;
      }
    } catch (_) {
      if (_activeTmdbHost == _fallbackTmdbHost) rethrow;
    }

    final fallback = buildTmdbRequest(
      path,
      queryParameters: queryParameters,
      apiKeyOrToken: apiKeyOrToken,
      hostOverride: _fallbackTmdbHost,
    );
    final resp =
        await http.get(fallback.uri, headers: fallback.headers).timeout(timeout);
    if (resp.statusCode < 500) {
      _activeTmdbHost = _fallbackTmdbHost;
    }
    return resp;
  }

  static String formatYmd(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static Map<String, String> buildFreshGlobalQueryParams({
    required bool isTv,
    String? genreId,
  }) {
    final now = DateTime.now();
    final start = formatYmd(now.subtract(const Duration(days: 180)));
    final end = formatYmd(now);
    final qp = <String, String>{
      'include_adult': 'false',
      if (!isTv) 'include_video': 'false',
      if (isTv) 'include_null_first_air_dates': 'false',
      'sort_by': isTv ? 'first_air_date.desc' : 'primary_release_date.desc',
      if (!isTv) 'primary_release_date.gte': start,
      if (!isTv) 'primary_release_date.lte': end,
      if (isTv) 'first_air_date.gte': start,
      if (isTv) 'first_air_date.lte': end,
      if (!isTv) 'with_release_type': '1|2|3|4|5|6',
    };
    if (genreId != null && genreId.isNotEmpty && genreId != 'all') {
      qp['with_genres'] = genreId;
    }
    return qp;
  }

  static Future<List<FloxTmdbReleaseEntry>> fetchTmdbDiscoverReleases({
    required bool isTv,
    required bool comingSoon,
    required String apiKeyOrToken,
    int limit = 24,
  }) async {
    if (apiKeyOrToken.trim().isEmpty) return const [];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final path = isTv ? '/3/discover/tv' : '/3/discover/movie';

    final Map<String, String> qp;
    if (comingSoon) {
      final tomorrow = today.add(const Duration(days: 1));
      final end = today.add(const Duration(days: 90));
      qp = <String, String>{
        'include_adult': 'false',
        if (!isTv) 'include_video': 'false',
        if (isTv) 'include_null_first_air_dates': 'false',
        'sort_by': 'popularity.desc',
        if (!isTv) 'primary_release_date.gte': formatYmd(tomorrow),
        if (!isTv) 'primary_release_date.lte': formatYmd(end),
        if (isTv) 'first_air_date.gte': formatYmd(tomorrow),
        if (isTv) 'first_air_date.lte': formatYmd(end),
        if (!isTv) 'with_release_type': '1|2|3|4|5|6',
        'page': '1',
      };
    } else {
      qp = <String, String>{
        ...buildFreshGlobalQueryParams(isTv: isTv),
        'page': '1',
      };
    }

    try {
      final resp = await getTmdb(
        path,
        queryParameters: qp,
        apiKeyOrToken: apiKeyOrToken,
      );
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
      if (decoded is! Map || decoded['results'] is! List) return const [];
      final rawList = decoded['results'] as List;

      final seenKeys = <String>{};
      final out = <FloxTmdbReleaseEntry>[];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final id = (raw['id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        final canonicalKey = '${isTv ? 'tv' : 'movie'}:$id';
        if (!seenKeys.add(canonicalKey)) continue;

        final posterPath = (raw['poster_path'] ?? '').toString().trim();
        final posterLower = posterPath.toLowerCase();
        if (posterPath.isEmpty ||
            posterLower == 'null' ||
            posterLower == 'n/a' ||
            posterLower == 'undefined') {
          continue;
        }

        final title = (isTv
                ? (raw['name'] ?? raw['original_name'] ?? '')
                : (raw['title'] ?? raw['original_title'] ?? ''))
            .toString()
            .trim();
        if (title.isEmpty) continue;

        final releaseDate = (isTv
                ? (raw['first_air_date'] ?? '')
                : (raw['release_date'] ?? ''))
            .toString()
            .trim();
        final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
        final backdropLower = backdropPath.toLowerCase();
        final validBackdrop = backdropPath.isNotEmpty &&
                backdropLower != 'null' &&
                backdropLower != 'n/a' &&
                backdropLower != 'undefined'
            ? 'https://image.tmdb.org/t/p/w780$backdropPath'
            : 'https://image.tmdb.org/t/p/w500$posterPath';
        final voteAvg = (raw['vote_average'] as num?)?.toDouble() ?? 0.0;
        final yearMatch = RegExp(r'\b(19|20)\d{2}\b').firstMatch(releaseDate);
        final genreIds = raw['genre_ids'] is List
            ? (raw['genre_ids'] as List)
                .map((e) => int.tryParse(e.toString()) ?? -1)
                .where((e) => e > 0)
                .toList()
            : const <int>[];

        out.add(FloxTmdbReleaseEntry(
          tmdbId: id,
          canonicalKey: canonicalKey,
          mediaType: isTv ? 'series' : 'movie',
          title: title,
          overview: (raw['overview'] ?? '').toString().trim(),
          releaseDate: releaseDate,
          year: yearMatch?.group(0) ?? '',
          rating: voteAvg > 0 ? voteAvg.toStringAsFixed(1) : '',
          posterUrl: 'https://image.tmdb.org/t/p/w500$posterPath',
          backdropUrl: validBackdrop,
          genreIds: genreIds,
          isAdult: raw['adult'] == true,
        ));
      }

      if (comingSoon) {
        out.sort((a, b) => a.releaseDate.compareTo(b.releaseDate));
      }
      if (out.length > limit) {
        return out.sublist(0, limit);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static const String _genreBackdropCacheKey = 'flox_tmdb_genre_backdrops_v1';
  static const String _genreBackdropCacheTsKey =
      'flox_tmdb_genre_backdrops_ts_v1';
  static const Duration _genreBackdropCacheTtl = Duration(days: 7);

  static bool _isValidTmdbPath(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('/')) return false;
    final lower = trimmed.toLowerCase();
    return lower != 'null' && lower != 'n/a' && lower != 'undefined';
  }

  /// Fetches unique `w780` TMDB movie backdrop URLs for each genre ID in
  /// [genreIdToTmdbMovieGenreId], deduplicating movie IDs and backdrop URLs
  /// across all genres and caching the result in `SharedPreferences` (7-day TTL).
  static Future<Map<String, String>> fetchUniqueGenreBackdrops({
    required Map<String, int> genreIdToTmdbMovieGenreId,
    required String apiKeyOrToken,
    bool forceRefresh = false,
  }) async {
    if (genreIdToTmdbMovieGenreId.isEmpty) return const {};

    final cachedByGenre = <String, ({String movieId, String backdropUrl})>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawJson = prefs.getString(_genreBackdropCacheKey);
      final tsMs = prefs.getInt(_genreBackdropCacheTsKey) ?? 0;
      if (rawJson != null && rawJson.isNotEmpty) {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final genreId = entry.key.toString();
            final val = entry.value;
            if (val is Map) {
              final movieId = (val['movieId'] ?? '').toString().trim();
              final url = (val['backdropUrl'] ?? '').toString().trim();
              if (movieId.isNotEmpty && url.isNotEmpty) {
                cachedByGenre[genreId] = (movieId: movieId, backdropUrl: url);
              }
            }
          }
        }
      }

      final ageMs = DateTime.now().millisecondsSinceEpoch - tsMs;
      final cacheFresh = tsMs > 0 &&
          ageMs >= 0 &&
          ageMs < _genreBackdropCacheTtl.inMilliseconds;

      final cachedUniqueMovieIds = <String>{};
      final allPresentAndUnique = genreIdToTmdbMovieGenreId.keys.every((gid) {
        final item = cachedByGenre[gid];
        return item != null && cachedUniqueMovieIds.add(item.movieId);
      });

      if (!forceRefresh && cacheFresh && allPresentAndUnique) {
        return {
          for (final gid in genreIdToTmdbMovieGenreId.keys)
            gid: cachedByGenre[gid]!.backdropUrl,
        };
      }
    } catch (_) {}

    final trimmedKey = apiKeyOrToken.trim();
    if (trimmedKey.isEmpty) {
      return {
        for (final entry in cachedByGenre.entries)
          if (genreIdToTmdbMovieGenreId.containsKey(entry.key))
            entry.key: entry.value.backdropUrl,
      };
    }

    final candidatesByGenre =
        <String, List<({String movieId, String backdropUrl})>>{};
    await Future.wait(
      genreIdToTmdbMovieGenreId.entries.map((entry) async {
        final genreId = entry.key;
        final tmdbGenreId = entry.value;
        try {
          final resp = await getTmdb(
            '/3/discover/movie',
            queryParameters: {
              'include_adult': 'false',
              'include_video': 'false',
              'sort_by': 'popularity.desc',
              'with_genres': '$tmdbGenreId',
              'language': 'en-US',
              'page': '1',
            },
            apiKeyOrToken: trimmedKey,
          );
          if (resp.statusCode != 200) return;
          final decoded =
              jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
          if (decoded is! Map || decoded['results'] is! List) return;
          final list = <({String movieId, String backdropUrl})>[];
          for (final raw in decoded['results'] as List) {
            if (raw is! Map) continue;
            final movieId = (raw['id'] ?? '').toString().trim();
            final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
            if (movieId.isEmpty || !_isValidTmdbPath(backdropPath)) continue;
            list.add((
              movieId: movieId,
              backdropUrl: 'https://image.tmdb.org/t/p/w780$backdropPath',
            ));
          }
          candidatesByGenre[genreId] = list;
        } catch (_) {}
      }),
    );

    final usedMovieIds = <String>{};
    final usedUrls = <String>{};
    final selected = <String, ({String movieId, String backdropUrl})>{};

    for (final genreId in genreIdToTmdbMovieGenreId.keys) {
      final candidates = candidatesByGenre[genreId] ?? const [];
      for (final c in candidates) {
        if (!usedMovieIds.contains(c.movieId) &&
            !usedUrls.contains(c.backdropUrl)) {
          usedMovieIds.add(c.movieId);
          usedUrls.add(c.backdropUrl);
          selected[genreId] = c;
          break;
        }
      }
      if (!selected.containsKey(genreId)) {
        final cached = cachedByGenre[genreId];
        if (cached != null &&
            !usedMovieIds.contains(cached.movieId) &&
            !usedUrls.contains(cached.backdropUrl)) {
          usedMovieIds.add(cached.movieId);
          usedUrls.add(cached.backdropUrl);
          selected[genreId] = cached;
        }
      }
    }

    if (selected.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final encoded = jsonEncode({
          for (final e in selected.entries)
            e.key: {
              'movieId': e.value.movieId,
              'backdropUrl': e.value.backdropUrl,
            },
        });
        await prefs.setString(_genreBackdropCacheKey, encoded);
        await prefs.setInt(
          _genreBackdropCacheTsKey,
          DateTime.now().millisecondsSinceEpoch,
        );
      } catch (_) {}
    }

    return {
      for (final e in selected.entries) e.key: e.value.backdropUrl,
    };
  }

  static String _decodeUserInfoSafe(String rawUserInfo) {
    final colonIdx = rawUserInfo.indexOf(':');
    if (colonIdx < 0) {
      try {
        return Uri.decodeComponent(rawUserInfo);
      } catch (_) {
        return rawUserInfo;
      }
    }
    final rawUser = rawUserInfo.substring(0, colonIdx);
    final rawPass = rawUserInfo.substring(colonIdx + 1);
    String decUser = rawUser;
    String decPass = rawPass;
    try {
      decUser = Uri.decodeComponent(rawUser);
    } catch (_) {}
    try {
      decPass = Uri.decodeComponent(rawPass);
    } catch (_) {}
    return '$decUser:$decPass';
  }

  static bool _hasHeaderIgnoreCase(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower && entry.value.trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  static Map<String, String> _withFallbackUserAgent(
    Map<String, String> headers,
    String ua,
  ) {
    final updated = <String, String>{};
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'user-agent') continue;
      updated[entry.key] = entry.value;
    }
    updated['User-Agent'] = ua;
    return updated;
  }

  /// Parses `Uri.userInfo` (`user:pass@`), strips it from the request URL on
  /// native platforms (so ExoPlayer/libmpv/http never fail on embedded URL auth),
  /// adds `Authorization: Basic ...`, and guarantees an explicit non-Dalvik
  /// `User-Agent` (`VLC/3.0.18 LibVLC/3.0.18` or browser UA) in `headers`.
  static ({String url, Map<String, String> headers}) extractUrlAuthAndHeaders(
    String rawUrl, {
    Map<String, String>? baseHeaders,
    String customHeader = '',
    bool useStreamHeaders = true,
  }) {
    final trimmed = rawUrl.trim();
    final merged = kIsWeb
        ? <String, String>{...?baseHeaders}
        : <String, String>{
            ...(useStreamHeaders
                ? buildRequestHeaders(customHeader: customHeader)
                : buildApiHeaders(customHeader: customHeader)),
            ...?baseHeaders,
          };
    if (kIsWeb) {
      if (customHeader.trim().isNotEmpty) {
        _applyCustomHeaderString(merged, customHeader);
      }
      merged.removeWhere(
        (k, _) =>
            k.toLowerCase() == 'user-agent' || k.toLowerCase() == 'connection',
      );
    }

    if (trimmed.isEmpty) {
      return (url: '', headers: merged);
    }

    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) {
      return (url: trimmed, headers: merged);
    }

    String cleanUrl = trimmed;
    if (!kIsWeb && parsed.userInfo.isNotEmpty) {
      final decodedInfo = _decodeUserInfoSafe(parsed.userInfo);
      if (!_hasHeaderIgnoreCase(merged, 'authorization')) {
        merged['Authorization'] =
            'Basic ${base64Encode(utf8.encode(decodedInfo))}';
      }
      cleanUrl = parsed.replace(userInfo: '').toString();
    }

    if (!kIsWeb && !_hasHeaderIgnoreCase(merged, 'user-agent')) {
      merged['User-Agent'] =
          useStreamHeaders ? defaultStreamUserAgent : defaultBrowserUserAgent;
    }

    return (url: cleanUrl, headers: merged);
  }

  /// Resolves redirects through DoH (when enabled) and returns final stream URL
  /// (rewritten to Control D edge IP + original `Host` header for HTTP when DoH
  /// is active) + active IPTV headers.
  static Future<({String url, Map<String, String> headers})> resolvePlayableStream(
    String rawUrl, {
    String customHeader = '',
    Map<String, String>? extraHeaders,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final prepared = preparePlayableStreamUrl(rawUrl);
    final initialAuth = extractUrlAuthAndHeaders(
      prepared,
      baseHeaders: extraHeaders,
      customHeader: customHeader,
      useStreamHeaders: true,
    );
    if (initialAuth.url.isEmpty) {
      return (url: '', headers: initialAuth.headers);
    }
    var currentUri = Uri.parse(initialAuth.url);
    var activeHeaders = Map<String, String>.from(initialAuth.headers);
    if (kIsWeb ||
        (currentUri.scheme != 'http' && currentUri.scheme != 'https')) {
      return (url: currentUri.toString(), headers: activeHeaders);
    }

    Future<({String url, Map<String, String> headers})> finalizeUri(
      Uri finalUri,
      Map<String, String> headers,
    ) async {
      final outHeaders = Map<String, String>.from(headers);
      if (isDohActive &&
          finalUri.scheme == 'http' &&
          finalUri.host.isNotEmpty &&
          !flox_io.isIpLiteral(finalUri.host) &&
          !flox_io.isPrivateOrLanHost(finalUri.host)) {
        final resolvedIp = await resolveHostViaDoh(finalUri.host);
        if (resolvedIp != null && resolvedIp.isNotEmpty) {
          final originalAuthority =
              finalUri.hasPort ? '${finalUri.host}:${finalUri.port}' : finalUri.host;
          if (!_hasHeaderIgnoreCase(outHeaders, 'host')) {
            outHeaders['Host'] = originalAuthority;
          }
          final ipUri = finalUri.replace(host: resolvedIp);
          return (url: ipUri.toString(), headers: outHeaders);
        }
      }
      return (url: finalUri.toString(), headers: outHeaders);
    }

    final client = createClient(connectionTimeout: timeout);
    try {
      final primaryUa = activeHeaders['User-Agent'] ?? defaultStreamUserAgent;
      final candidateUas = <String>[
        primaryUa,
        if (primaryUa != defaultStreamUserAgent) defaultStreamUserAgent,
        if (primaryUa != altStreamUserAgent) altStreamUserAgent,
        if (primaryUa != vlcFallbackUserAgent) vlcFallbackUserAgent,
        defaultBrowserUserAgent,
      ];

      for (final ua in candidateUas) {
        final attemptHeaders = _withFallbackUserAgent(activeHeaders, ua);
        var hopUri = currentUri;
        bool rejectedAuth = false;

        for (int hop = 0; hop < 5; hop++) {
          final hopAuth = extractUrlAuthAndHeaders(
            hopUri.toString(),
            baseHeaders: attemptHeaders,
            useStreamHeaders: true,
          );
          hopUri = Uri.parse(hopAuth.url);
          final req = http.Request('GET', hopUri);
          req.followRedirects = false;
          req.headers.addAll(hopAuth.headers);
          req.headers['Range'] = 'bytes=0-1023';
          final streamed = await client.send(req).timeout(timeout);
          final status = streamed.statusCode;
          unawaited(streamed.stream.drain<void>().catchError((_) {}));
          if (status == 301 ||
              status == 302 ||
              status == 303 ||
              status == 307 ||
              status == 308) {
            final loc = streamed.headers['location']?.trim() ?? '';
            if (loc.isEmpty) break;
            hopUri = hopUri.resolve(loc);
            continue;
          }
          if (status == 401 || status == 403) {
            rejectedAuth = true;
            currentUri = hopUri;
            activeHeaders = hopAuth.headers;
            break;
          }
          return await finalizeUri(hopUri, hopAuth.headers);
        }

        if (!rejectedAuth) {
          return await finalizeUri(hopUri, attemptHeaders);
        }
      }
    } catch (_) {
    } finally {
      client.close();
    }
    return await finalizeUri(currentUri, activeHeaders);
  }

  static Uri proxiedUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (!kIsWeb) return Uri.parse(trimmed);
    final proxy = webCorsProxyBase;
    if (proxy.isEmpty) return Uri.parse(trimmed);
    final lower = trimmed.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return Uri.parse(trimmed);
    }
    if (trimmed.startsWith(proxy)) {
      return Uri.parse(trimmed);
    }
    final proxyUri = Uri.tryParse(proxy);
    final targetUri = Uri.tryParse(trimmed);
    if (proxyUri != null &&
        targetUri != null &&
        proxyUri.host.isNotEmpty &&
        proxyUri.host == targetUri.host) {
      return targetUri;
    }
    if (proxy.contains('{url}')) {
      return Uri.parse(proxy.replaceAll('{url}', Uri.encodeComponent(trimmed)));
    }
    if (proxy.endsWith('?') || proxy.endsWith('=') || proxy.endsWith('&')) {
      return Uri.parse('$proxy${Uri.encodeComponent(trimmed)}');
    }
    if (proxy.endsWith('/')) {
      return Uri.parse('$proxy$trimmed');
    }
    return Uri.parse('$proxy/$trimmed');
  }

  static String normalizeServerBase(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static String normalizeXtreamServerBase(String raw) {
    var base = normalizeServerBase(raw);
    if (base.isEmpty) return '';
    final uri = Uri.tryParse(base);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return base;
    var path = uri.path;
    for (final marker in const [
      '/player_api.php',
      '/get.php',
      '/xmltv.php',
    ]) {
      final idx = path.toLowerCase().indexOf(marker);
      if (idx >= 0) {
        path = path.substring(0, idx);
        break;
      }
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return normalizeServerBase(
      Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: path,
      ).toString(),
    );
  }

  static void _applyCustomHeaderString(
    Map<String, String> headers,
    String customHeader,
  ) {
    final raw = customHeader.trim();
    if (raw.isEmpty) return;

    for (final part in raw.split(RegExp(r'[\r\n;]+'))) {
      final segment = part.trim();
      if (segment.isEmpty) continue;
      final eqIdx = segment.indexOf('=');
      final colonIdx = segment.indexOf(':');
      int splitIdx = -1;
      if (colonIdx > 0 && (eqIdx == -1 || colonIdx < eqIdx)) {
        splitIdx = colonIdx;
      } else if (eqIdx > 0) {
        splitIdx = eqIdx;
      }
      if (splitIdx > 0) {
        final key = segment.substring(0, splitIdx).trim();
        final val = segment.substring(splitIdx + 1).trim();
        if (key.isNotEmpty && val.isNotEmpty) {
          headers[key] = val;
        }
      }
    }
  }

  static Map<String, String> buildApiHeaders({String customHeader = ''}) {
    final headers = <String, String>{
      'User-Agent': defaultBrowserUserAgent,
      'Accept': '*/*',
    };
    _applyCustomHeaderString(headers, customHeader);
    return headers;
  }

  static Map<String, String> buildRequestHeaders({String customHeader = ''}) {
    final configuredUa = FloxExtendedSettingsStore.iptvUserAgent.trim();
    final effectiveUa = (configuredUa.isEmpty ||
            configuredUa == 'FLOX TV Player/1.0' ||
            configuredUa.startsWith('Dalvik') ||
            configuredUa.startsWith('Dart/') ||
            configuredUa.startsWith('AndroidXMedia3') ||
            configuredUa.startsWith('ExoPlayerLib'))
        ? defaultStreamUserAgent
        : configuredUa;
    final headers = <String, String>{
      'User-Agent': effectiveUa,
      'Accept': '*/*',
      'Connection': 'keep-alive',
    };
    _applyCustomHeaderString(headers, customHeader);
    return headers;
  }

  static Future<http.Response> resilientSend({
    required String method,
    required String rawUrl,
    Map<String, String>? extraHeaders,
    String? body,
    String customHeader = '',
    bool useStreamHeaders = false,
    bool retryOnAuthFailure = true,
    Duration timeout = const Duration(seconds: 60),
    IptvSyncCancellationToken? cancelToken,
    bool useActiveCancelToken = true,
  }) async {
    final effectiveToken =
        cancelToken ?? (useActiveCancelToken ? _activeCancelToken : null);
    if (effectiveToken?.isCancelled == true ||
        (useActiveCancelToken && FloxIptvIngestionStore.stopRequested)) {
      throw const IptvSyncCancelledException();
    }

    final initialAuth = extractUrlAuthAndHeaders(
      rawUrl.trim(),
      baseHeaders: extraHeaders,
      customHeader: customHeader,
      useStreamHeaders: useStreamHeaders,
    );
    final initialHeaders = initialAuth.headers;
    if (!kIsWeb && !initialHeaders.containsKey('Accept-Encoding')) {
      initialHeaders['Accept-Encoding'] = 'gzip';
    }
    final initialUri = proxiedUri(initialAuth.url);
    final initialMethod = method.toUpperCase();
    final client = createClient(connectionTimeout: timeout);
    effectiveToken?.registerClient(client);
    final requestAbort = Completer<void>();
    Timer? timeoutTimer;
    bool timedOut = false;
    timeoutTimer = Timer(timeout, () {
      timedOut = true;
      if (!requestAbort.isCompleted) {
        requestAbort.complete();
      }
    });
    if (effectiveToken != null) {
      unawaited(effectiveToken.abortTrigger.then((_) {
        if (!requestAbort.isCompleted) {
          requestAbort.complete();
        }
      }));
    }

    try {
      Future<http.Response> runAttempt(Map<String, String> attemptHeaders) async {
        var currentUri = initialUri;
        var currentHeaders = Map<String, String>.from(attemptHeaders);
        var currentMethod = initialMethod;
        for (int hop = 0; hop < 6; hop++) {
          if (effectiveToken?.isCancelled == true ||
              (useActiveCancelToken && FloxIptvIngestionStore.stopRequested)) {
            throw const IptvSyncCancelledException();
          }
          final hopAuth = kIsWeb
              ? (url: currentUri.toString(), headers: currentHeaders)
              : extractUrlAuthAndHeaders(
                  currentUri.toString(),
                  baseHeaders: currentHeaders,
                  useStreamHeaders: useStreamHeaders,
                );
          currentUri = Uri.parse(hopAuth.url);
          currentHeaders = hopAuth.headers;
          final req = http.AbortableRequest(
            currentMethod,
            currentUri,
            abortTrigger: requestAbort.future,
          );
          if (!kIsWeb) {
            req.followRedirects = false;
          }
          if (currentHeaders.isNotEmpty) {
            req.headers.addAll(currentHeaders);
          }
          if (body != null &&
              (currentMethod == 'POST' ||
                  currentMethod == 'PUT' ||
                  currentMethod == 'PATCH')) {
            req.body = body;
          }
          final streamed = await client.send(req).timeout(timeout);
          final status = streamed.statusCode;
          if (!kIsWeb &&
              (status == 301 ||
                  status == 302 ||
                  status == 303 ||
                  status == 307 ||
                  status == 308)) {
            final location = streamed.headers['location']?.trim() ?? '';
            await streamed.stream.drain<void>().catchError((_) {});
            if (location.isEmpty) {
              return http.Response('', status, headers: streamed.headers);
            }
            currentUri = currentUri.resolve(location);
            if (status == 303 ||
                ((status == 301 || status == 302) && currentMethod == 'POST')) {
              currentMethod = 'GET';
            }
            continue;
          }
          return await http.Response.fromStream(streamed).timeout(timeout);
        }
        throw Exception('Too many HTTP redirects');
      }

      var response = await runAttempt(initialHeaders);
      if (retryOnAuthFailure &&
          !kIsWeb &&
          (response.statusCode == 401 || response.statusCode == 403)) {
        final firstUa = initialHeaders['User-Agent'] ?? '';
        final fallbackUas = <String>[
          if (firstUa != defaultStreamUserAgent) defaultStreamUserAgent,
          if (firstUa != altStreamUserAgent) altStreamUserAgent,
          if (firstUa != vlcFallbackUserAgent) vlcFallbackUserAgent,
          if (firstUa != defaultBrowserUserAgent) defaultBrowserUserAgent,
        ];
        for (final altUa in fallbackUas) {
          if (effectiveToken?.isCancelled == true ||
              (useActiveCancelToken && FloxIptvIngestionStore.stopRequested)) {
            throw const IptvSyncCancelledException();
          }
          response = await runAttempt(
            _withFallbackUserAgent(initialHeaders, altUa),
          );
          if (response.statusCode != 401 && response.statusCode != 403) {
            break;
          }
        }
      }
      return response;
    } on IptvSyncCancelledException {
      rethrow;
    } on http.RequestAbortedException {
      if (effectiveToken?.isCancelled == true ||
          (useActiveCancelToken && FloxIptvIngestionStore.stopRequested)) {
        throw const IptvSyncCancelledException();
      }
      if (timedOut) {
        throw Exception(
          'TimeoutException (${initialUri.host}): Request timed out after ${timeout.inSeconds}s',
        );
      }
      rethrow;
    } on TimeoutException {
      throw Exception(
        'TimeoutException (${initialUri.host}): Request timed out after ${timeout.inSeconds}s',
      );
    } catch (e) {
      if (effectiveToken?.isCancelled == true ||
          (useActiveCancelToken && FloxIptvIngestionStore.stopRequested)) {
        throw const IptvSyncCancelledException();
      }
      final mapped = flox_io.mapNetworkException(e, initialUri.host);
      if (mapped != null) throw mapped;
      rethrow;
    } finally {
      timeoutTimer.cancel();
      effectiveToken?.unregisterClient(client);
      client.close();
    }
  }

  static Future<http.Response> resilientPost(
    String rawUrl, {
    Map<String, String>? headers,
    String? body,
    String customHeader = '',
    bool retryOnAuthFailure = true,
    Duration timeout = const Duration(seconds: 30),
  }) =>
      resilientSend(
        method: 'POST',
        rawUrl: rawUrl,
        extraHeaders: headers,
        body: body,
        customHeader: customHeader,
        retryOnAuthFailure: retryOnAuthFailure,
        timeout: timeout,
      );

  static Future<http.Response> resilientGet(
    String rawUrl, {
    Map<String, String>? extraHeaders,
    String customHeader = '',
    bool useStreamHeaders = false,
    bool retryOnAuthFailure = true,
    Duration timeout = const Duration(seconds: 60),
    IptvSyncCancellationToken? cancelToken,
    bool useActiveCancelToken = true,
  }) =>
      resilientSend(
        method: 'GET',
        rawUrl: rawUrl,
        extraHeaders: extraHeaders,
        customHeader: customHeader,
        useStreamHeaders: useStreamHeaders,
        retryOnAuthFailure: retryOnAuthFailure,
        timeout: timeout,
        cancelToken: cancelToken,
        useActiveCancelToken: useActiveCancelToken,
      );

  static ({
    String serverUrl,
    String username,
    String password,
    String? warning,
    bool extractedFromInput,
  }) sanitizeXtreamInputs({
    required String serverUrl,
    required String username,
    required String password,
  }) {
    var cleanSrv = serverUrl.trim();
    var cleanUser = username.trim();
    var cleanPass = password.trim();
    String? warning;
    bool extractedAny = false;

    bool looksLikeUrl(String val) {
      final lower = val.toLowerCase();
      return lower.startsWith('http://') ||
          lower.startsWith('https://') ||
          lower.contains('://') ||
          lower.contains('get.php') ||
          lower.contains('player_api.php') ||
          lower.contains('xmltv.php') ||
          lower.contains('username=');
    }

    if (cleanUser.isNotEmpty && looksLikeUrl(cleanUser)) {
      final parsedUserUrl = Uri.tryParse(normalizeServerBase(cleanUser));
      final extFromUser = extractXtreamCredentials(cleanUser);
      if (extFromUser != null) {
        if (cleanSrv.isEmpty || looksLikeUrl(cleanSrv)) {
          cleanSrv = extFromUser.baseUrl;
        }
        cleanUser = extFromUser.username;
        if (cleanPass.isEmpty) cleanPass = extFromUser.password;
        extractedAny = true;
        warning =
            'M3U/Xtream URL detected in Username — auto-extracted server & credentials.';
      } else if (parsedUserUrl != null && parsedUserUrl.hasScheme) {
        final qUser = (parsedUserUrl.queryParameters['username'] ??
                parsedUserUrl.queryParameters['user'] ??
                '')
            .trim();
        final qPass = (parsedUserUrl.queryParameters['password'] ??
                parsedUserUrl.queryParameters['pass'] ??
                '')
            .trim();
        if (qUser.isNotEmpty) {
          if (cleanSrv.isEmpty) {
            cleanSrv = normalizeXtreamServerBase(parsedUserUrl.toString());
          }
          cleanUser = qUser;
          if (cleanPass.isEmpty && qPass.isNotEmpty) cleanPass = qPass;
          extractedAny = true;
          warning =
              'URL detected in Username — auto-extracted query credentials.';
        } else {
          cleanUser = '';
          warning =
              'Username looks like a URL without M3U credentials — please enter only your Xtream username.';
        }
      }
    }

    if (cleanSrv.isNotEmpty) {
      final extFromSrv = extractXtreamCredentials(cleanSrv);
      if (extFromSrv != null) {
        cleanSrv = extFromSrv.baseUrl;
        if (cleanUser.isEmpty) cleanUser = extFromSrv.username;
        if (cleanPass.isEmpty) cleanPass = extFromSrv.password;
        extractedAny = true;
      } else {
        cleanSrv = normalizeXtreamServerBase(cleanSrv);
      }
    }

    return (
      serverUrl: cleanSrv,
      username: cleanUser,
      password: cleanPass,
      warning: warning,
      extractedFromInput: extractedAny,
    );
  }

  static ({String baseUrl, String username, String password})?
      extractXtreamCredentials(String rawUrl) {
    final normalized = normalizeServerBase(rawUrl);
    if (normalized.isEmpty) return null;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;

    final user =
        (uri.queryParameters['username'] ?? uri.queryParameters['user'] ?? '')
            .trim();
    final pass =
        (uri.queryParameters['password'] ?? uri.queryParameters['pass'] ?? '')
            .trim();
    if (user.isEmpty || pass.isEmpty) return null;

    final pathLower = uri.path.toLowerCase();
    final looksLikeXtreamEndpoint = pathLower.contains('get.php') ||
        pathLower.contains('player_api.php') ||
        pathLower.contains('xmltv.php') ||
        uri.queryParameters.containsKey('type');
    if (!looksLikeXtreamEndpoint) return null;

    var basePath = uri.path;
    for (final marker in const [
      '/get.php',
      '/player_api.php',
      '/xmltv.php',
    ]) {
      final idx = basePath.toLowerCase().indexOf(marker);
      if (idx >= 0) {
        basePath = basePath.substring(0, idx);
        break;
      }
    }
    while (basePath.endsWith('/')) {
      basePath = basePath.substring(0, basePath.length - 1);
    }

    final baseUri = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: basePath,
    );
    return (
      baseUrl: normalizeServerBase(baseUri.toString()),
      username: user,
      password: pass,
    );
  }

  static bool hasConfiguredPlaylist() {
    return FloxSettingsStore.iptvSources.any((s) => s.isEnabled) ||
        FloxSettingsStore.connectionById('iptv').serverUrl.trim().isNotEmpty;
  }

  static List<dynamic> decodeJsonListStatic(List<int> bodyBytes) =>
      _decodeJsonList(bodyBytes);

  static List<dynamic> _decodeJsonList(List<int> bodyBytes) {
    final text = utf8.decode(bodyBytes, allowMalformed: true).trim();
    if (text.isEmpty) return const [];
    final decoded = jsonDecode(text);
    if (decoded is List) return decoded;
    if (decoded is Map) {
      if (decoded.containsKey('user_info')) {
        final userInfo = decoded['user_info'];
        if (userInfo is Map && userInfo['auth'] == 0) {
          throw Exception('Xtream authentication rejected (auth=0)');
        }
        return const [];
      }
      return decoded.values.toList();
    }
    return const [];
  }

  static Future<IptvIngestionResult> fetchXtreamEntries({
    required String sourceLabel,
    required String serverUrl,
    required String username,
    required String password,
    String customHeader = '',
    IptvPlaylistSource? sourceRef,
    FutureOr<void> Function(List<IptvChannelEntry> liveEntries, int liveTotal)?
        onLiveReady,
  }) async {
    final sanitized = sanitizeXtreamInputs(
      serverUrl: serverUrl,
      username: username,
      password: password,
    );
    final base = sanitized.serverUrl;
    final cleanUser = sanitized.username;
    final cleanPass = sanitized.password;
    final encUser = Uri.encodeComponent(cleanUser);
    final encPass = Uri.encodeComponent(cleanPass);
    final pathUser = encUser;
    final pathPass = encPass;
    final liveExt = effectiveXtreamLiveExtension;
    final sw = Stopwatch()..start();

    final liveCatMap = <String, String>{};
    final vodCatMap = <String, String>{};
    final seriesCatMap = <String, String>{};
    String? accountError;

    Future<void> loadAccountInfo() async {
      try {
        final infoRes = await resilientGet(
          '$base/player_api.php?username=$encUser&password=$encPass',
          customHeader: customHeader,
          useStreamHeaders: true,
          timeout: const Duration(seconds: 30),
        );
        if (infoRes.statusCode != 200) {
          accountError = 'Account HTTP ${infoRes.statusCode}';
          if (sourceRef != null) {
            sourceRef.serverStatus = 'Error: HTTP ${infoRes.statusCode}';
          }
          return;
        }
        final dec =
            jsonDecode(utf8.decode(infoRes.bodyBytes, allowMalformed: true));
        if (dec is Map && dec['user_info'] is Map) {
          final ui = dec['user_info'] as Map;
          final expRaw = (ui['exp_date'] ?? '').toString().trim();
          final epoch = int.tryParse(expRaw);
          String formattedExp = 'N/A';
          if (epoch != null && epoch > 0) {
            final dt = DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
            formattedExp =
                '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
          } else if (expRaw.isEmpty || expRaw.toLowerCase() == 'null') {
            formattedExp = 'Unlimited';
          }
          if (ui['auth'] == 0) {
            accountError = 'Xtream authentication rejected (auth=0)';
          }
          if (sourceRef != null) {
            sourceRef.expirationDate = formattedExp;
            sourceRef.serverStatus =
                ui['auth'] == 0 ? 'Error: Auth Rejected' : 'Online';
          }
        }
      } catch (e) {
        accountError ??= '$e';
      }
    }

    Future<void> loadCats(String action, Map<String, String> target) async {
      try {
        final r = await resilientGet(
          '$base/player_api.php?username=$encUser&password=$encPass&action=$action',
          customHeader: customHeader,
          useStreamHeaders: true,
          timeout: const Duration(seconds: 60),
        );
        if (r.statusCode != 200) return;
        for (final c in _decodeJsonList(r.bodyBytes)) {
          if (c is Map) {
            final cid = (c['category_id'] ?? '').toString();
            final cname = (c['category_name'] ?? '').toString().trim();
            if (cid.isNotEmpty && cname.isNotEmpty) {
              target[cid] = cname;
            }
          }
        }
      } catch (_) {}
    }

    await Future.wait([
      loadAccountInfo(),
      loadCats('get_live_categories', liveCatMap),
      loadCats('get_vod_categories', vodCatMap),
      loadCats('get_series_categories', seriesCatMap),
    ]);

    final combined = <IptvChannelEntry>[];
    int liveTotal = 0;
    int vodTotal = 0;
    int seriesTotal = 0;
    final errors = <String>[];

    Future<void> loadLive() async {
      try {
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: !FloxIptvIngestionStore.stopRequested,
          phaseLabel: 'Fetching Live TV channels...',
          processedCount: 0,
          currentSourceName: sourceLabel,
          fraction: 0.15,
          etaSeconds: 8,
          elapsedSeconds: sw.elapsed.inSeconds,
        );
        final res = await resilientGet(
          '$base/player_api.php?username=$encUser&password=$encPass&action=get_live_streams',
          customHeader: customHeader,
          useStreamHeaders: true,
          timeout: const Duration(seconds: 60),
        );
        if (!isValidJsonResponse(res)) {
          errors.add('Live ${describeHttpError(res)}');
          return;
        }
        final liveEntries = await compute(_parseXtreamLiveCompute, <String, Object>{
          'bytes': res.bodyBytes,
          'catMap': liveCatMap,
          'sourceLabel': sourceLabel,
          'base': base,
          'pathUser': pathUser,
          'pathPass': pathPass,
          'username': cleanUser,
          'password': cleanPass,
          'liveExt': liveExt,
          'customHeader': customHeader,
        });
        if (!FloxIptvIngestionStore.stopRequested && liveEntries.isNotEmpty) {
          combined.addAll(liveEntries);
          liveTotal = liveEntries.length;
          if (sourceRef != null) {
            sourceRef.tvCount = liveTotal;
            sourceRef.programCount = liveTotal * 2;
            sourceRef.serverStatus = 'Online';
          }
          await onLiveReady?.call(liveEntries, liveTotal);
        }
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: !FloxIptvIngestionStore.stopRequested,
          phaseLabel: 'Loaded $liveTotal Live Channels',
          processedCount: liveTotal,
          currentSourceName: sourceLabel,
          fraction: 0.45,
          etaSeconds: (sw.elapsed.inSeconds * 1.1).round().clamp(3, 18),
          elapsedSeconds: sw.elapsed.inSeconds,
        );
      } catch (e) {
        errors.add('Live: $e');
      }
    }

    Future<void> loadVod() async {
      if (FloxIptvIngestionStore.stopRequested) return;
      try {
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: !FloxIptvIngestionStore.stopRequested,
          phaseLabel: 'Fetching Movies (VOD)...',
          processedCount: liveTotal,
          currentSourceName: sourceLabel,
          fraction: 0.55,
          etaSeconds: 6,
          elapsedSeconds: sw.elapsed.inSeconds,
        );
        final res = await resilientGet(
          '$base/player_api.php?username=$encUser&password=$encPass&action=get_vod_streams',
          customHeader: customHeader,
          useStreamHeaders: true,
          timeout: const Duration(seconds: 60),
        );
        if (!isValidJsonResponse(res)) {
          errors.add('VOD ${describeHttpError(res)}');
          return;
        }
        final vodEntries = await compute(_parseXtreamVodCompute, <String, Object>{
          'bytes': res.bodyBytes,
          'catMap': vodCatMap,
          'sourceLabel': sourceLabel,
          'base': base,
          'pathUser': pathUser,
          'pathPass': pathPass,
          'username': cleanUser,
          'password': cleanPass,
          'customHeader': customHeader,
        });
        if (!FloxIptvIngestionStore.stopRequested) {
          combined.addAll(vodEntries);
          vodTotal = vodEntries.length;
        }
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: !FloxIptvIngestionStore.stopRequested,
          phaseLabel: 'Loaded $vodTotal Movies',
          processedCount: liveTotal + vodTotal + seriesTotal,
          currentSourceName: sourceLabel,
          fraction: 0.75,
          etaSeconds: (sw.elapsed.inSeconds * 0.35).round().clamp(1, 10),
          elapsedSeconds: sw.elapsed.inSeconds,
        );
      } catch (e) {
        errors.add('VOD: $e');
      }
    }

    Future<void> loadSeries() async {
      if (FloxIptvIngestionStore.stopRequested) return;
      try {
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: !FloxIptvIngestionStore.stopRequested,
          phaseLabel: 'Fetching Series...',
          processedCount: liveTotal + vodTotal,
          currentSourceName: sourceLabel,
          fraction: 0.82,
          etaSeconds: 4,
          elapsedSeconds: sw.elapsed.inSeconds,
        );
        final res = await resilientGet(
          '$base/player_api.php?username=$encUser&password=$encPass&action=get_series',
          customHeader: customHeader,
          useStreamHeaders: true,
          timeout: const Duration(seconds: 60),
        );
        if (!isValidJsonResponse(res)) {
          errors.add('Series ${describeHttpError(res)}');
          return;
        }
        final seriesEntries =
            await compute(_parseXtreamSeriesCompute, <String, Object>{
          'bytes': res.bodyBytes,
          'catMap': seriesCatMap,
          'sourceLabel': sourceLabel,
          'base': base,
          'pathUser': pathUser,
          'pathPass': pathPass,
          'username': cleanUser,
          'password': cleanPass,
          'customHeader': customHeader,
        });
        if (!FloxIptvIngestionStore.stopRequested) {
          combined.addAll(seriesEntries);
          seriesTotal = seriesEntries.length;
        }
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: !FloxIptvIngestionStore.stopRequested,
          phaseLabel: 'Loaded $seriesTotal Series',
          processedCount: liveTotal + vodTotal + seriesTotal,
          currentSourceName: sourceLabel,
          fraction: 0.95,
          etaSeconds: 1,
          elapsedSeconds: sw.elapsed.inSeconds,
        );
      } catch (e) {
        errors.add('Series: $e');
      }
    }

    // Stream/parse Live TV first so Live channels save immediately without
    // exhausting Fire TV memory when VOD/Series contains 75,000+ entries.
    await loadLive();
    await loadVod();
    await loadSeries();
    if (combined.isEmpty && errors.isEmpty && accountError != null) {
      errors.add(accountError!);
    }
    sw.stop();
    if (sourceRef != null) {
      sourceRef.tvCount = liveTotal;
      sourceRef.movieCount = vodTotal;
      sourceRef.seriesCount = seriesTotal;
      sourceRef.programCount = liveTotal * 2;
      sourceRef.lastLatencyMs = sw.elapsedMilliseconds;
      sourceRef.lastUpdatedAt = DateTime.now().toIso8601String();
      sourceRef.lastError = errors.isEmpty ? '' : errors.join(' | ');
      if (combined.isNotEmpty) {
        sourceRef.serverStatus = 'Online';
      } else if (errors.isNotEmpty) {
        sourceRef.serverStatus =
            FloxIptvIngestionStore.formatErrorStatus(errors.join(' | '));
      }
    }

    return IptvIngestionResult(
      entries: combined,
      liveCount: liveTotal,
      vodCount: vodTotal,
      seriesCount: seriesTotal,
      error: errors.isEmpty ? null : errors.join(' | '),
    );
  }

  static List<IptvChannelEntry> parseM3uContent({
    required String sourceLabel,
    required String content,
    String customHeader = '',
  }) {
    final parsed = <IptvChannelEntry>[];
    final lines = const LineSplitter().convert(content);
    String pendingName = '';
    String pendingGroup = 'IPTV';
    String pendingLogo = '';
    bool pendingLive = true;
    int idx = 1;

    String extractAttr(String line, String attr) {
      final dq = RegExp('$attr="([^"]*)"', caseSensitive: false).firstMatch(line);
      if (dq != null) return (dq.group(1) ?? '').trim();
      final sq = RegExp("$attr='([^']*)'", caseSensitive: false).firstMatch(line);
      if (sq != null) return (sq.group(1) ?? '').trim();
      return '';
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        final grp = extractAttr(line, 'group-title');
        if (grp.isNotEmpty) pendingGroup = grp;
        final logo = extractAttr(line, 'tvg-logo');
        if (logo.isNotEmpty) pendingLogo = logo;
        final commaIdx = line.lastIndexOf(',');
        pendingName =
            commaIdx != -1 ? line.substring(commaIdx + 1).trim() : 'Channel $idx';
        final lowerInfo = line.toLowerCase();
        pendingLive =
            !lowerInfo.contains('vod') && !lowerInfo.contains('offline');
      } else if (line.startsWith('#EXTGRP:')) {
        final grp = line.substring('#EXTGRP:'.length).trim();
        if (grp.isNotEmpty) pendingGroup = grp;
      } else if (!line.startsWith('#')) {
        final name = pendingName.isNotEmpty ? pendingName : 'Channel $idx';
        final lower = '$name $pendingGroup $line'.toLowerCase();
        final urlLower = line.toLowerCase();
        final isSeries = urlLower.contains('/series/') ||
            urlLower.contains('/episode/') ||
            pendingGroup.toLowerCase().contains('series') ||
            RegExp(r'\bs\d{1,2}\s*e\d{1,2}\b', caseSensitive: false)
                .hasMatch(name);
        final isMovie = !isSeries &&
            (urlLower.contains('/movie/') ||
                urlLower.contains('/vod/') ||
                urlLower.endsWith('.mp4') ||
                urlLower.endsWith('.mkv') ||
                urlLower.endsWith('.avi') ||
                urlLower.endsWith('.mov') ||
                pendingGroup.toLowerCase().contains('movie') ||
                pendingGroup.toLowerCase().contains('vod'));

        final mediaKind = isSeries
            ? 'series'
            : isMovie
                ? 'movie'
                : 'live';
        final normalizedGroup =
            (pendingGroup.toLowerCase() == 'iptv' && lower.contains('event'))
                ? 'Events'
                : pendingGroup;
        final restricted = lower.contains('adult') ||
            lower.contains('erotic') ||
            lower.contains('xxx') ||
            lower.contains('nsfw');

        parsed.add(
          IptvChannelEntry(
            id: 'm3u-$sourceLabel-$idx',
            number: mediaKind == 'movie'
                ? 'M$idx'
                : mediaKind == 'series'
                    ? 'S$idx'
                    : '${200 + idx}',
            name: name,
            group: normalizedGroup,
            sourceName: sourceLabel,
            mediaKind: mediaKind,
            maturity: restricted
                ? 'TV-MA'
                : (mediaKind == 'live' ? 'NR' : mediaKind.toUpperCase()),
            streamUrl: line,
            backdropUrl: pendingLogo,
            currentProgram: mediaKind == 'live'
                ? (pendingLive ? 'Live Stream Feed' : 'Scheduled Feed')
                : (mediaKind == 'series'
                    ? 'Series • $normalizedGroup'
                    : 'VOD Movie • $normalizedGroup'),
            currentTimeRange: mediaKind == 'live'
                ? (pendingLive ? 'LIVE' : 'SCHEDULED')
                : mediaKind.toUpperCase(),
            nextProgram:
                mediaKind == 'live' ? 'Scheduled Broadcast' : 'Instant Stream',
            epgSynopsis: '$sourceLabel M3U • $normalizedGroup',
            progress: 0.5,
            isLive: mediaKind == 'live' && pendingLive,
            isRestricted: restricted,
            customHeader: customHeader,
          ),
        );
        idx++;
        pendingName = '';
        pendingGroup = 'IPTV';
        pendingLogo = '';
        pendingLive = true;
      }
    }
    return parsed;
  }

  static Future<({List<({String id, String name})> categories, String? error})>
      fetchXtreamLiveCategories({
    required String serverUrl,
    required String username,
    required String password,
    String customHeader = '',
  }) async {
    final sanitized = sanitizeXtreamInputs(
      serverUrl: serverUrl,
      username: username,
      password: password,
    );
    final base = sanitized.serverUrl;
    final encUser = Uri.encodeComponent(sanitized.username);
    final encPass = Uri.encodeComponent(sanitized.password);
    try {
      final res = await resilientGet(
        '$base/player_api.php?username=$encUser&password=$encPass&action=get_live_categories',
        customHeader: customHeader,
        useStreamHeaders: true,
        timeout: const Duration(seconds: 60),
      );
      if (res.statusCode != 200) {
        return (
          categories: const <({String id, String name})>[],
          error: 'HTTP ${res.statusCode}',
        );
      }
      final bodyBytes = res.bodyBytes;
      final list = await compute(_decodeJsonList, bodyBytes);
      final out = <({String id, String name})>[];
      for (final item in list) {
        if (item is Map) {
          final cid = (item['category_id'] ?? '').toString().trim();
          final cname = (item['category_name'] ?? '').toString().trim();
          if (cid.isNotEmpty && cname.isNotEmpty) {
            out.add((id: cid, name: cname));
          }
        }
      }
      return (categories: out, error: null);
    } catch (e) {
      return (categories: const <({String id, String name})>[], error: '$e');
    }
  }

  static Future<List<IptvChannelEntry>> fetchXtreamLiveStreamsByCategory({
    required String sourceLabel,
    required String serverUrl,
    required String username,
    required String password,
    required String categoryId,
    required String categoryName,
    String customHeader = '',
  }) async {
    final sanitized = sanitizeXtreamInputs(
      serverUrl: serverUrl,
      username: username,
      password: password,
    );
    final base = sanitized.serverUrl;
    final cleanUser = sanitized.username;
    final cleanPass = sanitized.password;
    final encUser = Uri.encodeComponent(cleanUser);
    final encPass = Uri.encodeComponent(cleanPass);
    final encCat = Uri.encodeComponent(categoryId.trim());
    final pathUser = encUser;
    final pathPass = encPass;
    final liveExt = effectiveXtreamLiveExtension;

    try {
      final res = await resilientGet(
        '$base/player_api.php?username=$encUser&password=$encPass&action=get_live_streams&category_id=$encCat',
        customHeader: customHeader,
        useStreamHeaders: true,
        timeout: const Duration(seconds: 60),
      );
      if (res.statusCode != 200) return const [];
      final bodyBytes = res.bodyBytes;
      final list = await compute(_decodeJsonList, bodyBytes);
      final out = <IptvChannelEntry>[];
      for (int i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is! Map) continue;
        final streamId = (item['stream_id'] ?? '').toString();
        if (streamId.isEmpty) continue;
        final name = (item['name'] ?? 'Live Channel ${i + 1}').toString();
        final icon = (item['stream_icon'] ?? '').toString();
        final lower = '$name $categoryName'.toLowerCase();
        final restricted = lower.contains('adult') ||
            lower.contains('erotic') ||
            lower.contains('xxx');
        out.add(
          IptvChannelEntry(
            id: 'xt-$sourceLabel-live-$streamId',
            number: (item['num'] ?? (100 + i + 1)).toString(),
            name: name,
            group: categoryName,
            sourceName: sourceLabel,
            mediaKind: 'live',
            maturity: restricted ? 'TV-MA' : 'LIVE',
            streamUrl: '$base/live/$pathUser/$pathPass/$streamId.$liveExt',
            backdropUrl: icon,
            currentProgram: 'Live Channel Broadcast',
            currentTimeRange: 'LIVE',
            nextProgram: 'Scheduled Guide',
            epgSynopsis: '$sourceLabel Live TV • $categoryName',
            progress: 0.5,
            isLive: true,
            isRestricted: restricted,
            xtreamBaseUrl: base,
            xtreamUsername: username.trim(),
            xtreamPassword: password.trim(),
            xtreamStreamId: streamId,
            customHeader: customHeader,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static String _decodePossiblyBase64(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    try {
      if (trimmed.length >= 4 &&
          trimmed.length % 4 == 0 &&
          RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(trimmed)) {
        final decoded = utf8.decode(base64Decode(trimmed), allowMalformed: true);
        if (decoded.trim().isNotEmpty && !decoded.contains('\uFFFD')) {
          return decoded.trim();
        }
      }
    } catch (_) {}
    return trimmed;
  }

  static Future<
      ({
        String currentProgram,
        String currentTimeRange,
        String nextProgram,
        String synopsis,
        double progress,
      })?> fetchXtreamShortEpg({
    required String serverUrl,
    required String username,
    required String password,
    required String streamId,
    String customHeader = '',
    http.Client? client,
  }) async {
    final sanitized = sanitizeXtreamInputs(
      serverUrl: serverUrl,
      username: username,
      password: password,
    );
    final base = sanitized.serverUrl;
    if (base.isEmpty || streamId.trim().isEmpty) return null;
    final encUser = Uri.encodeComponent(sanitized.username);
    final encPass = Uri.encodeComponent(sanitized.password);
    final encStream = Uri.encodeComponent(streamId.trim());
    final url =
        '$base/player_api.php?username=$encUser&password=$encPass&action=get_short_epg&stream_id=$encStream&limit=2';

    final ownClient = client == null;
    final activeClient = client ??
        createClient(connectionTimeout: const Duration(seconds: 10));
    try {
      final authReq = extractUrlAuthAndHeaders(
        proxiedUri(url).toString(),
        customHeader: customHeader,
        useStreamHeaders: true,
      );
      final req = http.Request('GET', Uri.parse(authReq.url));
      req.headers.addAll(authReq.headers);
      final streamed = await activeClient
          .send(req)
          .timeout(const Duration(seconds: 6));
      if (streamed.statusCode != 200) {
        await streamed.stream.drain<void>().catchError((_) {});
        return null;
      }
      final body = await streamed.stream
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['epg_listings'] is! List) return null;
      final listings = decoded['epg_listings'] as List;
      if (listings.isEmpty || listings.first is! Map) return null;

      final first = listings.first as Map;
      final curTitle = _decodePossiblyBase64((first['title'] ?? '').toString());
      final curDesc =
          _decodePossiblyBase64((first['description'] ?? '').toString());
      final startStr = (first['start'] ?? '').toString().trim();
      final endStr = (first['stop'] ?? first['end'] ?? '').toString().trim();
      String range = 'LIVE';
      if (startStr.length >= 16 && endStr.length >= 16) {
        range = '${startStr.substring(11, 16)} – ${endStr.substring(11, 16)}';
      }
      double progress = 0.5;
      final startTs = int.tryParse((first['start_timestamp'] ?? '').toString());
      final stopTs = int.tryParse((first['stop_timestamp'] ?? '').toString());
      if (startTs != null && stopTs != null && stopTs > startTs) {
        final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        progress =
            ((nowSec - startTs) / (stopTs - startTs)).clamp(0.05, 0.98);
      }

      String nextTitle = 'Scheduled Guide';
      if (listings.length > 1 && listings[1] is Map) {
        final second = listings[1] as Map;
        final nt = _decodePossiblyBase64((second['title'] ?? '').toString());
        if (nt.isNotEmpty) nextTitle = nt;
      }

      if (curTitle.isEmpty) return null;
      return (
        currentProgram: curTitle,
        currentTimeRange: range,
        nextProgram: nextTitle,
        synopsis: curDesc.isNotEmpty ? curDesc : '$curTitle ($range)',
        progress: progress,
      );
    } catch (_) {
      return null;
    } finally {
      if (ownClient) activeClient.close();
    }
  }

  static Future<({List<IptvChannelEntry> entries, String? error})>
      _streamDownloadAndParseM3u({
    required String url,
    required Map<String, String> headers,
    required String sourceLabel,
    required String customHeader,
  }) async {
    final parsed = <IptvChannelEntry>[];
    String pendingName = '';
    String pendingGroup = 'IPTV';
    String pendingLogo = '';
    bool pendingLive = true;
    int idx = 1;

    String extractAttr(String line, String attr) {
      final dq = RegExp('$attr="([^"]*)"', caseSensitive: false).firstMatch(line);
      if (dq != null) return (dq.group(1) ?? '').trim();
      final sq = RegExp("$attr='([^']*)'", caseSensitive: false).firstMatch(line);
      if (sq != null) return (sq.group(1) ?? '').trim();
      return '';
    }

    final client =
        createClient(connectionTimeout: const Duration(seconds: 60));
    final initialAuth = extractUrlAuthAndHeaders(
      url,
      baseHeaders: headers,
      customHeader: customHeader,
      useStreamHeaders: true,
    );
    final initialUri = Uri.parse(initialAuth.url);
    final initialHeaders = initialAuth.headers;
    try {
      Future<({http.StreamedResponse? stream, String? error})> openStream(
        Map<String, String> attemptHeaders,
      ) async {
        Uri currentUri = initialUri;
        Map<String, String> currentHeaders = Map<String, String>.from(attemptHeaders);
        for (int hop = 0; hop < 6; hop++) {
          final hopAuth = kIsWeb
              ? (url: currentUri.toString(), headers: currentHeaders)
              : extractUrlAuthAndHeaders(
                  currentUri.toString(),
                  baseHeaders: currentHeaders,
                  useStreamHeaders: true,
                );
          currentUri = Uri.parse(hopAuth.url);
          currentHeaders = hopAuth.headers;
          final req = http.Request('GET', currentUri);
          req.followRedirects = false;
          if (currentHeaders.isNotEmpty) {
            req.headers.addAll(currentHeaders);
          }
          final streamed =
              await client.send(req).timeout(const Duration(seconds: 60));
          final status = streamed.statusCode;
          if (status == 301 ||
              status == 302 ||
              status == 303 ||
              status == 307 ||
              status == 308) {
            final loc = streamed.headers['location']?.trim() ?? '';
            await streamed.stream.drain<void>().catchError((_) {});
            if (loc.isEmpty) {
              return (stream: null, error: 'M3U empty redirect ($status)');
            }
            currentUri = currentUri.resolve(loc);
            continue;
          }
          if (status != 200) {
            await streamed.stream.drain<void>().catchError((_) {});
            return (stream: null, error: 'M3U HTTP $status');
          }
          return (stream: streamed, error: null);
        }
        return (stream: null, error: 'Too many M3U redirects');
      }

      var openResult = await openStream(initialHeaders);
      if (openResult.stream == null &&
          (openResult.error == 'M3U HTTP 401' ||
              openResult.error == 'M3U HTTP 403')) {
        final firstUa = initialHeaders['User-Agent'] ?? '';
        final fallbackUas = <String>[
          if (firstUa != defaultStreamUserAgent) defaultStreamUserAgent,
          if (firstUa != altStreamUserAgent) altStreamUserAgent,
          if (firstUa != vlcFallbackUserAgent) vlcFallbackUserAgent,
          if (firstUa != defaultBrowserUserAgent) defaultBrowserUserAgent,
        ];
        for (final altUa in fallbackUas) {
          openResult = await openStream(
            _withFallbackUserAgent(initialHeaders, altUa),
          );
          if (openResult.stream != null ||
              (openResult.error != 'M3U HTTP 401' &&
                  openResult.error != 'M3U HTTP 403')) {
            break;
          }
        }
      }
      if (openResult.stream == null) {
        return (
          entries: const <IptvChannelEntry>[],
          error: openResult.error ?? 'M3U download failed',
        );
      }
      final finalStream = openResult.stream!;

      final lineStream = finalStream.stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      await for (final rawLine in lineStream.timeout(
        const Duration(seconds: 60),
      )) {
        final line = rawLine.trim();
        if (line.isEmpty) continue;
        if (line.startsWith('#EXTINF:')) {
          final grp = extractAttr(line, 'group-title');
          if (grp.isNotEmpty) pendingGroup = grp;
          final logo = extractAttr(line, 'tvg-logo');
          if (logo.isNotEmpty) pendingLogo = logo;
          final commaIdx = line.lastIndexOf(',');
          pendingName =
              commaIdx != -1 ? line.substring(commaIdx + 1).trim() : 'Channel $idx';
          final lowerInfo = line.toLowerCase();
          pendingLive =
              !lowerInfo.contains('vod') && !lowerInfo.contains('offline');
        } else if (line.startsWith('#EXTGRP:')) {
          final grp = line.substring('#EXTGRP:'.length).trim();
          if (grp.isNotEmpty) pendingGroup = grp;
        } else if (!line.startsWith('#')) {
          final name = pendingName.isNotEmpty ? pendingName : 'Channel $idx';
          final lower = '$name $pendingGroup $line'.toLowerCase();
          final urlLower = line.toLowerCase();
          final isSeries = urlLower.contains('/series/') ||
              urlLower.contains('/episode/') ||
              pendingGroup.toLowerCase().contains('series') ||
              RegExp(r'\bs\d{1,2}\s*e\d{1,2}\b', caseSensitive: false)
                  .hasMatch(name);
          final isMovie = !isSeries &&
              (urlLower.contains('/movie/') ||
                  urlLower.contains('/vod/') ||
                  urlLower.endsWith('.mp4') ||
                  urlLower.endsWith('.mkv') ||
                  urlLower.endsWith('.avi') ||
                  urlLower.endsWith('.mov') ||
                  pendingGroup.toLowerCase().contains('movie') ||
                  pendingGroup.toLowerCase().contains('vod'));

          final mediaKind = isSeries
              ? 'series'
              : isMovie
                  ? 'movie'
                  : 'live';
          final normalizedGroup =
              (pendingGroup.toLowerCase() == 'iptv' && lower.contains('event'))
                  ? 'Events'
                  : pendingGroup;
          final restricted = lower.contains('adult') ||
              lower.contains('erotic') ||
              lower.contains('xxx') ||
              lower.contains('nsfw');

          parsed.add(
            IptvChannelEntry(
              id: 'm3u-$sourceLabel-$idx',
              number: mediaKind == 'movie'
                  ? 'M$idx'
                  : mediaKind == 'series'
                      ? 'S$idx'
                      : '${100 + idx}',
              name: name,
              group: normalizedGroup,
              sourceName: sourceLabel,
              mediaKind: mediaKind,
              maturity: restricted
                  ? 'TV-MA'
                  : (mediaKind == 'live' ? 'LIVE' : mediaKind.toUpperCase()),
              streamUrl: line,
              backdropUrl: pendingLogo,
              currentProgram: mediaKind == 'live'
                  ? 'Live Channel Broadcast'
                  : '${mediaKind.toUpperCase()} Stream',
              currentTimeRange: mediaKind == 'live'
                  ? 'LIVE'
                  : mediaKind.toUpperCase(),
              nextProgram: mediaKind == 'live'
                  ? 'Scheduled Broadcast'
                  : 'Instant Stream',
              epgSynopsis: '$sourceLabel M3U • $normalizedGroup',
              progress: 0.5,
              isLive: mediaKind == 'live' && pendingLive,
              isRestricted: restricted,
              customHeader: customHeader,
            ),
          );
          idx++;
          pendingName = '';
          pendingGroup = 'IPTV';
          pendingLogo = '';
          pendingLive = true;
        }
      }
      if (parsed.isEmpty) {
        return (
          entries: parsed,
          error: 'Playlist returned 0 parseable channels',
        );
      }
      return (entries: parsed, error: null);
    } catch (e) {
      return (entries: const <IptvChannelEntry>[], error: '$e');
    } finally {
      client.close();
    }
  }

  static Future<({List<IptvChannelEntry> entries, String? error})>
      fetchM3uEntries({
    required String sourceLabel,
    required String url,
    String customHeader = '',
    bool isLocalFile = false,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return (entries: const <IptvChannelEntry>[], error: 'Empty playlist URL');
    }

    if (isLocalFile) {
      if (trimmed.startsWith('#EXTM3U') || trimmed.contains('#EXTINF:')) {
        return (
          entries: await compute(_parseM3uContentCompute, <String, String>{
            'sourceLabel': sourceLabel,
            'content': trimmed,
            'customHeader': customHeader,
          }),
          error: null,
        );
      }
      if (!kIsWeb) {
        try {
          final bytes = await flox_io.readLocalFileBytes(trimmed);
          if (bytes != null) {
            final entries = await compute(
              _parseM3uBytesCompute,
              <String, Object>{
                'sourceLabel': sourceLabel,
                'bytes': bytes,
                'customHeader': customHeader,
              },
            );
            return (entries: entries, error: null);
          }
          return (
            entries: const <IptvChannelEntry>[],
            error: 'Local playlist file not found: $trimmed',
          );
        } catch (e) {
          return (entries: const <IptvChannelEntry>[], error: '$e');
        }
      }
    }

    try {
      final authPrep = extractUrlAuthAndHeaders(
        proxiedUri(normalizeServerBase(trimmed)).toString(),
        customHeader: customHeader,
        useStreamHeaders: true,
      );
      final normalizedUrl = authPrep.url;
      final headers = authPrep.headers;
      if (kIsWeb) {
        return await _streamDownloadAndParseM3u(
          url: normalizedUrl,
          headers: headers,
          sourceLabel: sourceLabel,
          customHeader: customHeader,
        );
      }
      return await flox_io.runInBackground(
        () => _streamDownloadAndParseM3u(
          url: normalizedUrl,
          headers: headers,
          sourceLabel: sourceLabel,
          customHeader: customHeader,
        ),
      );
    } catch (e) {
      return (entries: const <IptvChannelEntry>[], error: '$e');
    }
  }

  /// Hydrates cached playlist & non-zero counts immediately on login, and
  /// strictly respects persisted `initialSyncCompleted`, `lastFullSyncAt`, and
  /// the configured update interval so reopening the app never triggers an
  /// unnecessary re-sync.
  static Future<IptvIngestionResult> triggerAutoSyncOnLogin({
    required String profileId,
    bool includeEpg = true,
  }) async {
    final pid = profileId.trim().toLowerCase();
    FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
    await FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(pid);

    if (!hasConfiguredPlaylist()) {
      return IptvIngestionResult(
        entries: FloxIptvIngestionStore.entries,
        liveCount: FloxIptvIngestionStore.effectiveLiveCount,
        vodCount: FloxIptvIngestionStore.effectiveVodCount,
        seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
      );
    }

    final activeKey = FloxExtendedSettingsStore.iptvActivePlaylistId.trim().isNotEmpty
        ? FloxExtendedSettingsStore.iptvActivePlaylistId.trim()
        : 'all';
    final inFlightForPlaylist = _inFlightPerPlaylist[activeKey];
    if (inFlightForPlaylist != null) {
      return inFlightForPlaylist;
    }
    if (_isRefreshing && _inFlightSyncFuture != null) {
      return _inFlightSyncFuture!;
    }

    final interval = FloxExtendedSettingsStore.iptvAutoUpdateIntervalDuration;
    if (!FloxExtendedSettingsStore.iptvAutoSyncOnLogin || interval == null) {
      return IptvIngestionResult(
        entries: FloxIptvIngestionStore.entries,
        liveCount: FloxIptvIngestionStore.effectiveLiveCount,
        vodCount: FloxIptvIngestionStore.effectiveVodCount,
        seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
      );
    }

    // Check persisted per-playlist completion flags & timestamps so app/web
    // restarts do not re-sync playlists that already synced within interval.
    final enabledSources =
        FloxSettingsStore.iptvSources.where((s) => s.isEnabled).toList();
    if (enabledSources.isNotEmpty) {
      final now = DateTime.now();
      final anyNeedsSync = enabledSources.any((s) {
        if (!s.initialSyncCompleted) return true;
        final rawTs = s.lastFullSyncAt.trim().isNotEmpty
            ? s.lastFullSyncAt.trim()
            : s.lastUpdatedAt.trim();
        final lastDt = DateTime.tryParse(rawTs);
        if (lastDt == null) return true;
        return now.difference(lastDt) >= interval;
      });
      if (!anyNeedsSync) {
        return IptvIngestionResult(
          entries: FloxIptvIngestionStore.entries,
          liveCount: FloxIptvIngestionStore.effectiveLiveCount,
          vodCount: FloxIptvIngestionStore.effectiveVodCount,
          seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
        );
      }
    }

    if (_autoSyncedLoginKey == pid &&
        _lastSyncedProfileId == pid &&
        _lastSuccessfulSyncAt != null &&
        FloxIptvIngestionStore.entries.isNotEmpty) {
      return IptvIngestionResult(
        entries: FloxIptvIngestionStore.entries,
        liveCount: FloxIptvIngestionStore.effectiveLiveCount,
        vodCount: FloxIptvIngestionStore.effectiveVodCount,
        seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
      );
    }

    if (_isPlaybackActive) {
      return IptvIngestionResult(
        entries: FloxIptvIngestionStore.entries,
        liveCount: FloxIptvIngestionStore.effectiveLiveCount,
        vodCount: FloxIptvIngestionStore.effectiveVodCount,
        seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
      );
    }

    _autoSyncedLoginKey = pid;
    return syncAllConfiguredProviders(force: false, includeEpg: includeEpg);
  }

  /// Strict singleton refresh for all configured `iptv.provider` playlists.
  /// Concurrent calls deduplicate onto the active in-flight [Future];
  /// subsequent non-forced calls within [cooldown] return cached entries.
  static Future<IptvIngestionResult> syncAllConfiguredProviders({
    bool force = false,
    Duration cooldown = syncCooldown,
    bool includeEpg = true,
  }) {
    final activeKey = FloxExtendedSettingsStore.iptvActivePlaylistId.trim().isNotEmpty
        ? FloxExtendedSettingsStore.iptvActivePlaylistId.trim()
        : 'all';
    final existingForPlaylist = _inFlightPerPlaylist[activeKey];
    if (existingForPlaylist != null) {
      return existingForPlaylist;
    }
    if (_isRefreshing && _inFlightSyncFuture != null) {
      return _inFlightSyncFuture!;
    }

    final currentPid = FloxProfileStorage.activeProfileId.trim().toLowerCase();
    final now = DateTime.now();
    if (!force && _lastSyncedProfileId == currentPid) {
      if (_lastSuccessfulSyncAt != null &&
          now.difference(_lastSuccessfulSyncAt!) < cooldown &&
          FloxIptvIngestionStore.entries.isNotEmpty) {
        return Future<IptvIngestionResult>.value(
          IptvIngestionResult(
            entries: FloxIptvIngestionStore.entries,
            liveCount: FloxIptvIngestionStore.effectiveLiveCount,
            vodCount: FloxIptvIngestionStore.effectiveVodCount,
            seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
          ),
        );
      }
      if (_lastSyncAttemptAt != null &&
          now.difference(_lastSyncAttemptAt!) < failureCooldown &&
          FloxIptvIngestionStore.lastError.isNotEmpty) {
        return Future<IptvIngestionResult>.value(
          IptvIngestionResult(
            entries: FloxIptvIngestionStore.entries,
            liveCount: FloxIptvIngestionStore.effectiveLiveCount,
            vodCount: FloxIptvIngestionStore.effectiveVodCount,
            seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
            error: FloxIptvIngestionStore.lastError,
          ),
        );
      }
      if (!force && _isPlaybackActive) {
        return Future<IptvIngestionResult>.value(
          IptvIngestionResult(
            entries: FloxIptvIngestionStore.entries,
            liveCount: FloxIptvIngestionStore.effectiveLiveCount,
            vodCount: FloxIptvIngestionStore.effectiveVodCount,
            seriesCount: FloxIptvIngestionStore.effectiveSeriesCount,
          ),
        );
      }
    }

    _isRefreshing = true;
    _lastSyncAttemptAt = now;
    _lastSyncedProfileId = currentPid;
    late final Future<IptvIngestionResult> future;
    future = _executeSyncAllConfiguredProviders(
      currentPid: currentPid,
      includeEpg: includeEpg,
      pauseWhenPlaybackActive: !force,
    ).whenComplete(() {
      _stopEtaTicker();
      _isRefreshing = false;
      if (identical(_inFlightSyncFuture, future)) {
        _inFlightSyncFuture = null;
      }
      if (identical(_inFlightPerPlaylist[activeKey], future)) {
        _inFlightPerPlaylist.remove(activeKey);
      }
      FloxIptvIngestionStore.isSyncing = false;
    });
    _inFlightSyncFuture = future;
    _inFlightPerPlaylist[activeKey] = future;
    return future;
  }

  static Future<IptvIngestionResult> _executeSyncAllConfiguredProviders({
    required String currentPid,
    required bool includeEpg,
    bool pauseWhenPlaybackActive = true,
  }) async {
    final sources = FloxSettingsStore.iptvSources;
    final iptvConn = FloxSettingsStore.connectionById('iptv');
    var enabledSources = sources.where((s) => s.isEnabled).toList();
    final activeId = FloxExtendedSettingsStore.iptvActivePlaylistId;
    if (FloxExtendedSettingsStore.iptvAutoUpdateMode == 'active_only' &&
        activeId != 'all' &&
        enabledSources.any((s) => s.id == activeId)) {
      enabledSources = enabledSources.where((s) => s.id == activeId).toList();
    }

    if (enabledSources.isEmpty && iptvConn.serverUrl.trim().isEmpty) {
      FloxIptvIngestionStore.clear();
      return const IptvIngestionResult(
        entries: [],
        liveCount: 0,
        vodCount: 0,
        seriesCount: 0,
      );
    }

    // Hydrate persisted counts immediately before network calls so UI never displays 0
    FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
    FloxIptvIngestionStore.isSyncing = true;
    final cancelToken = beginCancelToken();

    final totalSw = Stopwatch()..start();
    final initialEta = _lastMeasuredSyncSeconds.clamp(6, 30);
    FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
      isUpdating: true,
      phaseLabel: 'Connecting to playlists...',
      processedCount: FloxIptvIngestionStore.entries.length,
      fraction: 0.05,
      etaSeconds: initialEta,
      elapsedSeconds: 0,
    );
    _startEtaTicker(totalSw);

    final aggregated = <IptvChannelEntry>[];
    int totalLive = 0;
    int totalVod = 0;
    int totalSeries = 0;
    final errors = <String>[];

    Future<void> ingestSingleSource({
      required String label,
      required IptvSourceLoginType loginType,
      required String serverOrUrl,
      required String username,
      required String password,
      required String customHeader,
      IptvPlaylistSource? sourceRef,
    }) async {
      if (FloxIptvIngestionStore.stopRequested) return;
      final sanitized = sanitizeXtreamInputs(
        serverUrl: serverOrUrl,
        username: username,
        password: password,
      );
      final trimmedUrl = sanitized.serverUrl;
      final extracted = extractXtreamCredentials(trimmedUrl);

      final bool hasExplicitXtream = loginType == IptvSourceLoginType.xtreamLogin &&
          trimmedUrl.isNotEmpty &&
          sanitized.username.isNotEmpty &&
          sanitized.password.isNotEmpty;

      if (hasExplicitXtream || extracted != null) {
        final xtBase = extracted != null
            ? extracted.baseUrl
            : normalizeXtreamServerBase(trimmedUrl);
        final xtUser = hasExplicitXtream
            ? sanitized.username
            : extracted!.username.trim();
        final xtPass = hasExplicitXtream
            ? sanitized.password
            : extracted!.password.trim();

        final xtResult = await fetchXtreamEntries(
          sourceLabel: label,
          serverUrl: xtBase,
          username: xtUser,
          password: xtPass,
          customHeader: customHeader,
          sourceRef: sourceRef,
          onLiveReady: (liveEntries, liveTotal) async {
            if (liveEntries.isEmpty || FloxIptvIngestionStore.stopRequested) {
              return;
            }
            final liveSnapshot = <IptvChannelEntry>[
              ...aggregated,
              ...liveEntries,
            ];
            final liveSoFar = totalLive + liveTotal;
            FloxIptvIngestionStore.updateSnapshot(
              nextEntries: liveSnapshot,
              live: liveSoFar,
              vod: totalVod,
              series: totalSeries,
              programs: liveSoFar * 2,
              latencyMs: totalSw.elapsedMilliseconds,
              report:
                  'Live TV = $liveSoFar (loading VOD/Series...) • Movies = $totalVod • Series = $totalSeries',
            );
            await FloxIptvIngestionStore.saveChannelCache(
              liveSnapshot,
              profileId: currentPid,
            );
            FloxSettingsStore.notifySyncChanged();
          },
        );
        if (xtResult.entries.isNotEmpty) {
          aggregated.addAll(xtResult.entries);
          totalLive += xtResult.liveCount;
          totalVod += xtResult.vodCount;
          totalSeries += xtResult.seriesCount;
          if (xtResult.error != null) {
            errors.add('$label: ${xtResult.error}');
          }
          return;
        }
        if (xtResult.error != null) {
          errors.add('$label Xtream: ${xtResult.error}');
        }
      }

      if (FloxIptvIngestionStore.stopRequested) return;
      final cleanUser = sanitized.username;
      final cleanPass = sanitized.password;
      final extFormat = effectiveXtreamLiveExtension;
      final fallbackUrl = loginType == IptvSourceLoginType.xtreamLogin &&
              trimmedUrl.isNotEmpty &&
              cleanUser.isNotEmpty
          ? '${normalizeXtreamServerBase(trimmedUrl)}/get.php?username=${Uri.encodeComponent(cleanUser)}&password=${Uri.encodeComponent(cleanPass)}&type=m3u_plus&output=$extFormat'
          : trimmedUrl;

      if (fallbackUrl.isNotEmpty) {
        final curEta = FloxIptvIngestionStore.progressNotifier.value.etaSeconds ??
            initialEta;
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: true,
          phaseLabel: 'Downloading playlist: $label',
          processedCount: aggregated.length,
          currentSourceName: label,
          fraction: 0.25,
          etaSeconds: curEta,
          elapsedSeconds: totalSw.elapsed.inSeconds,
        );
        final m3uResult = await fetchM3uEntries(
          sourceLabel: label,
          url: fallbackUrl,
          customHeader: customHeader,
          isLocalFile: loginType == IptvSourceLoginType.fromFile,
        );
        if (m3uResult.entries.isNotEmpty) {
          aggregated.addAll(m3uResult.entries);
          final l =
              m3uResult.entries.where((e) => e.mediaKind == 'live').length;
          final v =
              m3uResult.entries.where((e) => e.mediaKind == 'movie').length;
          final s =
              m3uResult.entries.where((e) => e.mediaKind == 'series').length;
          totalLive += l;
          totalVod += v;
          totalSeries += s;
          if (sourceRef != null) {
            sourceRef.tvCount = l;
            sourceRef.movieCount = v;
            sourceRef.seriesCount = s;
            sourceRef.programCount = l * 2;
            sourceRef.lastUpdatedAt = DateTime.now().toIso8601String();
            sourceRef.serverStatus = 'Online';
          }
        } else if (m3uResult.error != null) {
          errors.add('$label: ${m3uResult.error}');
          if (sourceRef != null) {
            sourceRef.lastError = m3uResult.error!;
            sourceRef.serverStatus = 'Error';
          }
        }
      }
    }

    try {
      if (enabledSources.isNotEmpty) {
        for (final src in enabledSources) {
          if (FloxIptvIngestionStore.stopRequested) break;
          if (pauseWhenPlaybackActive) await _waitWhilePlaybackActive();
          if (FloxIptvIngestionStore.stopRequested) break;
          await ingestSingleSource(
            label: src.name,
            loginType: src.loginType,
            serverOrUrl: src.serverOrUrl,
            username: src.username,
            password: src.password,
            customHeader: src.customHeader,
            sourceRef: src,
          );
        }
      } else if (iptvConn.serverUrl.trim().isNotEmpty) {
        if (pauseWhenPlaybackActive) await _waitWhilePlaybackActive();
        final hasCreds = iptvConn.username.trim().isNotEmpty &&
            iptvConn.password.trim().isNotEmpty;
        await ingestSingleSource(
          label: 'IPTV',
          loginType: hasCreds
              ? IptvSourceLoginType.xtreamLogin
              : IptvSourceLoginType.fromUrl,
          serverOrUrl: iptvConn.serverUrl,
          username: iptvConn.username,
          password: iptvConn.password,
          customHeader: '',
        );
      }

      // Optional bounded EPG enrichment pass for top live channels
      if (includeEpg &&
          !_isPlaybackActive &&
          aggregated.isNotEmpty &&
          !FloxIptvIngestionStore.stopRequested) {
        final epgTargets = <int>[];
        for (int i = 0; i < aggregated.length && epgTargets.length < 12; i++) {
          final e = aggregated[i];
          if (e.mediaKind == 'live' &&
              e.xtreamBaseUrl.isNotEmpty &&
              e.xtreamStreamId.isNotEmpty) {
            epgTargets.add(i);
          }
        }
        if (epgTargets.isNotEmpty) {
          FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
            isUpdating: true,
            phaseLabel: 'Syncing TV guide (EPG)...',
            processedCount: aggregated.length,
            fraction: 0.96,
            etaSeconds: 2,
            elapsedSeconds: totalSw.elapsed.inSeconds,
          );
          final epgClient = createClient(
            connectionTimeout: const Duration(seconds: 6),
          );
          try {
            await Future.wait([
              for (final idx in epgTargets)
                fetchXtreamShortEpg(
                  serverUrl: aggregated[idx].xtreamBaseUrl,
                  username: aggregated[idx].xtreamUsername,
                  password: aggregated[idx].xtreamPassword,
                  streamId: aggregated[idx].xtreamStreamId,
                  customHeader: aggregated[idx].customHeader,
                  client: epgClient,
                ).then((epg) {
                  if (epg != null) {
                    aggregated[idx] = aggregated[idx].copyWithEpg(
                      currentProgram: epg.currentProgram,
                      currentTimeRange: epg.currentTimeRange,
                      nextProgram: epg.nextProgram,
                      epgSynopsis: epg.synopsis,
                      progress: epg.progress,
                    );
                  }
                }).catchError((_) {}),
            ]).timeout(const Duration(seconds: 3));
          } catch (_) {
          } finally {
            epgClient.close();
          }
        }
      }

      totalSw.stop();
      final errorMsg = errors.isEmpty ? null : errors.join(' • ');
      final programTotal = totalLive * 2;
      if (aggregated.isNotEmpty && !FloxIptvIngestionStore.stopRequested) {
        final completedAt = DateTime.now();
        final completedIso = completedAt.toIso8601String();
        _lastSuccessfulSyncAt = completedAt;
        _lastSyncedProfileId = currentPid;
        _lastMeasuredSyncSeconds = totalSw.elapsed.inSeconds.clamp(4, 35);
        for (final src in enabledSources) {
          src.initialSyncCompleted = true;
          src.lastFullSyncAt = completedIso;
          src.lastUpdatedAt = completedIso;
        }

        FloxIptvIngestionStore.updateSnapshot(
          nextEntries: aggregated,
          live: totalLive,
          vod: totalVod,
          series: totalSeries,
          programs: programTotal,
          latencyMs: totalSw.elapsedMilliseconds,
          error: errorMsg ?? '',
          report:
              'Live TV = $totalLive • Movies = $totalVod • Series = $totalSeries • TV Programs = $programTotal',
        );
        await FloxProfileStorage.saveConnections();
        unawaited(FloxIptvIngestionStore.saveChannelCache(aggregated));
        FloxSettingsStore.notifySyncChanged();
      } else if (!FloxIptvIngestionStore.stopRequested) {
        // Keep any hydrated/cached entries & non-zero counts intact on transient failure
        FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
        final errText = errorMsg ??
            (kIsWeb
                ? 'Browser blocked cross-origin IPTV API (CORS)'
                : 'Could not reach IPTV provider(s)');
        FloxIptvIngestionStore.lastError = errText;
        FloxIptvIngestionStore.serverStatus =
            FloxIptvIngestionStore.formatErrorStatus(errText);
        FloxIptvIngestionStore.lastReportSummary =
            FloxIptvIngestionStore.hasHydratedContent
                ? '${FloxIptvIngestionStore.effectiveReportSummary} • $errText'
                : errText;
        FloxIptvIngestionStore._emitCounts();
        FloxSettingsStore.notifySyncChanged();
      }

      final displayLive =
          totalLive > 0 ? totalLive : FloxIptvIngestionStore.effectiveLiveCount;
      final displayVod =
          totalVod > 0 ? totalVod : FloxIptvIngestionStore.effectiveVodCount;
      final displaySeries = totalSeries > 0
          ? totalSeries
          : FloxIptvIngestionStore.effectiveSeriesCount;
      final displayPrograms = programTotal > 0
          ? programTotal
          : FloxIptvIngestionStore.effectiveProgramCount;

      _stopEtaTicker();
      FloxIptvIngestionStore.isSyncing = false;
      FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
        isUpdating: false,
        phaseLabel: FloxIptvIngestionStore.stopRequested
            ? 'Update stopped'
            : 'Live TV = $displayLive • Movies = $displayVod • Series = $displaySeries • TV Programs = $displayPrograms',
        processedCount: aggregated.isNotEmpty
            ? aggregated.length
            : FloxIptvIngestionStore.entries.length,
        fraction: 1.0,
        etaSeconds: 0,
        elapsedSeconds: totalSw.elapsed.inSeconds,
      );

      return IptvIngestionResult(
        entries: aggregated.isNotEmpty
            ? aggregated
            : FloxIptvIngestionStore.entries,
        liveCount: displayLive,
        vodCount: displayVod,
        seriesCount: displaySeries,
        error: errorMsg,
      );
    } finally {
      _stopEtaTicker();
      clearCancelToken(cancelToken);
      FloxIptvIngestionStore.isSyncing = false;
      if (FloxIptvIngestionStore.progressNotifier.value.isUpdating) {
        FloxIptvIngestionStore.progressNotifier.value = IptvIngestionProgress(
          isUpdating: false,
          phaseLabel: FloxIptvIngestionStore.stopRequested
              ? 'Update cancelled'
              : 'Idle',
          processedCount: FloxIptvIngestionStore.entries.length,
          elapsedSeconds: totalSw.elapsed.inSeconds,
        );
      }
    }
  }

  static Future<String> sharePlaylistsViaCloudSync() async {
    final rawBase = FloxSettingsStore.webConfiguratorBaseUrl.trim();
    final base = rawBase.endsWith('/')
        ? rawBase.substring(0, rawBase.length - 1)
        : rawBase;
    final code = FloxSettingsStore.profilePairingKey
        .replaceAll('-', '')
        .trim()
        .toUpperCase();
    if (base.isEmpty || code.isEmpty) {
      return 'Missing FLOX Cloud Sync code or endpoint.';
    }

    final activeProfile = await FloxProfileStorage.getActiveProfile();
    final payload = {
      'code': code,
      'device': FloxSettingsStore.linkedDeviceLabel,
      'email': FloxSettingsStore.linkedAccountEmail,
      if (activeProfile != null) ...{
        'profile': FloxProfileStorage.buildSyncProfileMetadata(activeProfile),
        'profileName': activeProfile.name,
        'profileId': activeProfile.id,
      },
      'playlists': FloxSettingsStore.iptvSources
          .map((s) => {
                'name': s.name,
                'loginType': s.loginType.name,
                'serverOrUrl': s.serverOrUrl,
                'username': s.username,
                'password': s.password,
                'macAddress': s.macAddress,
                'customHeader': s.customHeader,
                'epgUrl': s.epgUrl,
              })
          .toList(),
      'iptvSettings': FloxExtendedSettingsStore.toJson(),
    };

    try {
      final res = await resilientPost(
        '$base/api/sync',
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
        timeout: const Duration(seconds: 12),
      );
      if (res.statusCode == 200) {
        FloxSettingsStore.lastSyncedAt = DateTime.now().toIso8601String();
        await FloxProfileStorage.saveConnections();
        return 'Shared ${FloxSettingsStore.iptvSources.length} playlist(s) via Cloud Sync ($code)!';
      }
      return 'Cloud Sync failed (HTTP ${res.statusCode})';
    } catch (e) {
      return 'Cloud Sync error: $e';
    }
  }

  static Future<String> importPlaylistsViaCloudSync({String? overrideCode}) async {
    final rawBase = FloxSettingsStore.webConfiguratorBaseUrl.trim();
    final base = rawBase.endsWith('/')
        ? rawBase.substring(0, rawBase.length - 1)
        : rawBase;
    final code = (overrideCode ?? FloxSettingsStore.profilePairingKey)
        .replaceAll('-', '')
        .trim()
        .toUpperCase();
    if (base.isEmpty || code.isEmpty) {
      return 'Enter a valid Cloud Sync pairing code.';
    }

    try {
      final res = await resilientGet(
        '$base/api/sync?code=${Uri.encodeQueryComponent(code)}',
        timeout: const Duration(seconds: 12),
      );
      if (res.statusCode != 200) {
        return 'Cloud Sync fetch failed (HTTP ${res.statusCode})';
      }
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (dec is! Map || dec['found'] != true || dec['payload'] is! Map) {
        return 'No Cloud Sync snapshot found for code $code.';
      }
      final payloadMap = Map<String, dynamic>.from(dec['payload'] as Map);
      final msg = await FloxQrImportService.applyPayload(
        rawPayload: jsonEncode(payloadMap),
      );
      if (payloadMap['iptvSettings'] is Map) {
        FloxExtendedSettingsStore.loadFromJson(
          Map<String, dynamic>.from(payloadMap['iptvSettings'] as Map),
        );
        await FloxProfileStorage.saveExtendedSettings();
      }
      return msg;
    } catch (e) {
      return 'Cloud Sync import failed: $e';
    }
  }

  static Future<
      List<({
        String name,
        String server,
        String auth,
        int latencyMs,
        String connections,
        bool ok,
        String status,
      })>> testActiveConnectionsDetailed() async {
    final sources = FloxSettingsStore.iptvSources.toList();
    if (sources.isEmpty) {
      final conn = FloxSettingsStore.connectionById('iptv');
      if (conn.serverUrl.trim().isEmpty) {
        return const [];
      }
      final sw = Stopwatch()..start();
      try {
        final r = await resilientGet(
          conn.serverUrl.trim(),
          useStreamHeaders: true,
          timeout: const Duration(seconds: 10),
          useActiveCancelToken: false,
        );
        sw.stop();
        final ok = r.statusCode >= 200 && r.statusCode < 300;
        return [
          (
            name: 'IPTV',
            server: Uri.tryParse(conn.serverUrl.trim())?.host ?? conn.serverUrl.trim(),
            auth: ok ? 'OK' : 'HTTP ${r.statusCode}',
            latencyMs: sw.elapsedMilliseconds,
            connections: '—',
            ok: ok,
            status: 'HTTP ${r.statusCode}',
          ),
        ];
      } catch (e) {
        sw.stop();
        return [
          (
            name: 'IPTV',
            server: Uri.tryParse(conn.serverUrl.trim())?.host ?? conn.serverUrl.trim(),
            auth: 'Failed',
            latencyMs: sw.elapsedMilliseconds,
            connections: '—',
            ok: false,
            status: FloxIptvIngestionStore.formatErrorStatus('$e'),
          ),
        ];
      }
    }

    final results = <({
      String name,
      String server,
      String auth,
      int latencyMs,
      String connections,
      bool ok,
      String status,
    })>[];

    for (final src in sources) {
      final sw = Stopwatch()..start();
      try {
        final sanitized = sanitizeXtreamInputs(
          serverUrl: src.serverOrUrl,
          username: src.username,
          password: src.password,
        );
        final extracted = extractXtreamCredentials(sanitized.serverUrl);
        final isXtream = src.loginType == IptvSourceLoginType.xtreamLogin ||
            (sanitized.username.isNotEmpty && sanitized.password.isNotEmpty) ||
            extracted != null;
        final baseUrl = extracted != null ? extracted.baseUrl : sanitized.serverUrl;
        final user = sanitized.username.isNotEmpty
            ? sanitized.username
            : (extracted?.username ?? '');
        final pass = sanitized.password.isNotEmpty
            ? sanitized.password
            : (extracted?.password ?? '');
        final probeUrl = isXtream && baseUrl.isNotEmpty && user.isNotEmpty
            ? '$baseUrl/player_api.php?username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}'
            : src.resolvedPlaybackUrl;
        final serverHost = Uri.tryParse(baseUrl)?.host ?? baseUrl;

        final res = await resilientGet(
          probeUrl,
          customHeader: src.customHeader,
          useStreamHeaders: true,
          timeout: const Duration(seconds: 10),
          useActiveCancelToken: false,
        );
        sw.stop();
        src.lastLatencyMs = sw.elapsedMilliseconds;

        String authLabel = res.statusCode >= 200 && res.statusCode < 300
            ? 'OK'
            : 'HTTP ${res.statusCode}';
        String connectionsLabel = '—';
        bool ok = res.statusCode >= 200 && res.statusCode < 300;
        String statusMsg = ok ? 'Online' : describeHttpError(res);

        if (ok && isXtream && isValidJsonResponse(res)) {
          try {
            final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
            if (dec is Map && dec['user_info'] is Map) {
              final ui = dec['user_info'] as Map;
              final authFlag = (ui['auth'] ?? '').toString();
              final userStatus = (ui['status'] ?? '').toString();
              final activeCons = (ui['active_cons'] ?? '').toString().trim();
              final maxCons = (ui['max_connections'] ?? '').toString().trim();
              if (activeCons.isNotEmpty || maxCons.isNotEmpty) {
                connectionsLabel =
                    '${activeCons.isEmpty ? '?' : activeCons} / ${maxCons.isEmpty ? '∞' : maxCons}';
              }
              if (authFlag == '0' ||
                  userStatus.toLowerCase() == 'expired' ||
                  userStatus.toLowerCase() == 'banned' ||
                  userStatus.toLowerCase() == 'disabled') {
                ok = false;
                authLabel = userStatus.isNotEmpty ? userStatus : 'Auth failed';
                statusMsg = 'Auth: $authLabel';
              } else {
                authLabel = userStatus.isNotEmpty ? userStatus : 'Active';
              }
            }
          } catch (_) {}
        } else if (ok && isXtream && looksLikeHtmlBody(res.bodyBytes)) {
          ok = false;
          authLabel = 'Blocked (HTML)';
          statusMsg = 'Provider returned HTML/challenge page';
        }

        src.serverStatus = ok ? 'Online' : 'Error: $statusMsg';
        results.add((
          name: src.name,
          server: serverHost.isEmpty ? src.name : serverHost,
          auth: authLabel,
          latencyMs: sw.elapsedMilliseconds,
          connections: connectionsLabel,
          ok: ok,
          status: statusMsg,
        ));
      } catch (e) {
        sw.stop();
        final err = FloxIptvIngestionStore.formatErrorStatus('$e');
        src.serverStatus = err;
        results.add((
          name: src.name,
          server: Uri.tryParse(src.serverOrUrl.trim())?.host ?? src.name,
          auth: 'Failed',
          latencyMs: sw.elapsedMilliseconds,
          connections: '—',
          ok: false,
          status: err,
        ));
      }
    }

    FloxIptvIngestionStore.lastLatencyMs =
        results.map((r) => r.latencyMs).where((ms) => ms > 0).firstOrNull ?? 0;
    return results;
  }

  static Future<String> testActiveConnections() async {
    final detailed = await testActiveConnectionsDetailed();
    if (detailed.isEmpty) {
      return 'No IPTV playlist configured to test.';
    }
    return detailed
        .map((r) =>
            '${r.name}: ${r.ok ? r.auth : r.status} (${r.latencyMs}ms${r.connections != '—' ? ', ${r.connections} conn' : ''})')
        .join(' • ');
  }
}
