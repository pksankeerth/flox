import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import '../profile_storage.dart';

class FloxPlaybackContextRecord {
  final String itemId;
  final String parentId;
  final int seasonNum;
  final int episodeNum;
  final int positionMs;
  final int durationMs;
  final String lastStreamUrl;
  final String lastStreamProviderId;
  final String lastStreamTitle;
  final String lastStreamQuality;
  final String lastAudioTrackLang;
  final int lastAudioTrackIndex;
  final String lastSubtitleLang;
  final bool lastSubtitleEnabled;
  final Map<String, dynamic> lastFilterSnapshot;
  final int updatedAtMs;

  const FloxPlaybackContextRecord({
    required this.itemId,
    this.parentId = '',
    this.seasonNum = 0,
    this.episodeNum = 0,
    this.positionMs = 0,
    this.durationMs = 0,
    this.lastStreamUrl = '',
    this.lastStreamProviderId = '',
    this.lastStreamTitle = '',
    this.lastStreamQuality = '',
    this.lastAudioTrackLang = '',
    this.lastAudioTrackIndex = -1,
    this.lastSubtitleLang = '',
    this.lastSubtitleEnabled = false,
    this.lastFilterSnapshot = const {},
    this.updatedAtMs = 0,
  });

  bool get isResumable =>
      positionMs > 10000 &&
      durationMs > 0 &&
      (positionMs / durationMs) < 0.95;

  String get remainingTimeLabel {
    if (durationMs <= 0 || positionMs <= 0) return '';
    final remSec = ((durationMs - positionMs) ~/ 1000).clamp(0, 864000);
    if (remSec < 60) return '${remSec}s left';
    final hours = remSec ~/ 3600;
    final mins = (remSec % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${mins}m left';
    return '${mins}m left';
  }

  String get timestampLabel {
    final totalSec = (positionMs ~/ 1000).clamp(0, 864000);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'parentId': parentId,
        'seasonNum': seasonNum,
        'episodeNum': episodeNum,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'lastStreamUrl': lastStreamUrl,
        'lastStreamProviderId': lastStreamProviderId,
        'lastStreamTitle': lastStreamTitle,
        'lastStreamQuality': lastStreamQuality,
        'lastAudioTrackLang': lastAudioTrackLang,
        'lastAudioTrackIndex': lastAudioTrackIndex,
        'lastSubtitleLang': lastSubtitleLang,
        'lastSubtitleEnabled': lastSubtitleEnabled,
        'lastFilterSnapshot': lastFilterSnapshot,
        'updatedAtMs': updatedAtMs,
      };

  factory FloxPlaybackContextRecord.fromJson(Map<String, dynamic> m) {
    final rawSnap = m['lastFilterSnapshot'];
    return FloxPlaybackContextRecord(
      itemId: (m['itemId'] ?? '').toString(),
      parentId: (m['parentId'] ?? '').toString(),
      seasonNum: (m['seasonNum'] as num?)?.toInt() ?? 0,
      episodeNum: (m['episodeNum'] as num?)?.toInt() ?? 0,
      positionMs: (m['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
      lastStreamUrl: (m['lastStreamUrl'] ?? '').toString(),
      lastStreamProviderId: (m['lastStreamProviderId'] ?? '').toString(),
      lastStreamTitle: (m['lastStreamTitle'] ?? '').toString(),
      lastStreamQuality: (m['lastStreamQuality'] ?? '').toString(),
      lastAudioTrackLang: (m['lastAudioTrackLang'] ?? '').toString(),
      lastAudioTrackIndex: (m['lastAudioTrackIndex'] as num?)?.toInt() ?? -1,
      lastSubtitleLang: (m['lastSubtitleLang'] ?? '').toString(),
      lastSubtitleEnabled: m['lastSubtitleEnabled'] == true,
      lastFilterSnapshot:
          rawSnap is Map ? Map<String, dynamic>.from(rawSnap) : const {},
      updatedAtMs: (m['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class FloxSeriesPlaybackPref {
  final String seriesId;
  final String providerId;
  final String quality;
  final String audioLang;
  final String subtitleLang;
  final bool subtitleEnabled;
  final Map<String, dynamic> filterSnapshot;
  final int updatedAtMs;

  const FloxSeriesPlaybackPref({
    required this.seriesId,
    this.providerId = '',
    this.quality = '',
    this.audioLang = '',
    this.subtitleLang = '',
    this.subtitleEnabled = false,
    this.filterSnapshot = const {},
    this.updatedAtMs = 0,
  });

  Map<String, dynamic> toJson() => {
        'seriesId': seriesId,
        'providerId': providerId,
        'quality': quality,
        'audioLang': audioLang,
        'subtitleLang': subtitleLang,
        'subtitleEnabled': subtitleEnabled,
        'filterSnapshot': filterSnapshot,
        'updatedAtMs': updatedAtMs,
      };

  factory FloxSeriesPlaybackPref.fromJson(Map<String, dynamic> m) {
    final rawSnap = m['filterSnapshot'];
    return FloxSeriesPlaybackPref(
      seriesId: (m['seriesId'] ?? '').toString(),
      providerId: (m['providerId'] ?? '').toString(),
      quality: (m['quality'] ?? '').toString(),
      audioLang: (m['audioLang'] ?? '').toString(),
      subtitleLang: (m['subtitleLang'] ?? '').toString(),
      subtitleEnabled: m['subtitleEnabled'] == true,
      filterSnapshot:
          rawSnap is Map ? Map<String, dynamic>.from(rawSnap) : const {},
      updatedAtMs: (m['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Per-profile persistence store for full playback resume context (stream URL,
/// provider/quality, audio/subtitle tracks, and filter snapshot) plus
/// series-level carryover preferences for seamless Next Episode playback.
class FloxPlaybackContextStore {
  FloxPlaybackContextStore._();
  static final FloxPlaybackContextStore instance = FloxPlaybackContextStore._();

  final Map<String, Map<String, dynamic>> _profileCache = {};

  String _storageKey(String profileId) {
    final id = profileId.trim().isEmpty ? 'default' : profileId.trim().toLowerCase();
    return 'flox_${id}_playback_context_v1';
  }

  Future<Map<String, dynamic>> _ensureLoaded() async {
    final key = _storageKey(FloxProfileStorage.activeProfileId);
    final cached = _profileCache[key];
    if (cached != null) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _profileCache[key] = decoded;
          return decoded;
        }
      }
    } catch (e) {
      debugPrint('[PlaybackContextStore] load warning: $e');
    }
    final fresh = <String, dynamic>{
      'items': <String, dynamic>{},
      'seriesPrefs': <String, dynamic>{},
    };
    _profileCache[key] = fresh;
    return fresh;
  }

  Future<void> _persist(Map<String, dynamic> data) async {
    final key = _storageKey(FloxProfileStorage.activeProfileId);
    _profileCache[key] = data;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(data));
    } catch (e) {
      debugPrint('[PlaybackContextStore] save warning: $e');
    }
  }

  Future<void> saveRecord(FloxPlaybackContextRecord record) async {
    if (record.itemId.trim().isEmpty) return;
    final data = await _ensureLoaded();
    final items = (data['items'] is Map)
        ? Map<String, dynamic>.from(data['items'] as Map)
        : <String, dynamic>{};
    items[record.itemId] = record.toJson();

    // Trim very old records so preferences remain compact on Fire TV.
    if (items.length > 250) {
      final entries = items.entries.toList()
        ..sort((a, b) {
          final ta = a.value is Map
              ? ((a.value as Map)['updatedAtMs'] as num?)?.toInt() ?? 0
              : 0;
          final tb = b.value is Map
              ? ((b.value as Map)['updatedAtMs'] as num?)?.toInt() ?? 0
              : 0;
          return tb.compareTo(ta);
        });
      items
        ..clear()
        ..addEntries(entries.take(250));
    }
    data['items'] = items;

    if (record.parentId.trim().isNotEmpty && record.seasonNum > 0) {
      final prefs = (data['seriesPrefs'] is Map)
          ? Map<String, dynamic>.from(data['seriesPrefs'] as Map)
          : <String, dynamic>{};
      prefs[record.parentId.trim()] = FloxSeriesPlaybackPref(
        seriesId: record.parentId.trim(),
        providerId: record.lastStreamProviderId,
        quality: record.lastStreamQuality,
        audioLang: record.lastAudioTrackLang,
        subtitleLang: record.lastSubtitleLang,
        subtitleEnabled: record.lastSubtitleEnabled,
        filterSnapshot: record.lastFilterSnapshot,
        updatedAtMs: record.updatedAtMs,
      ).toJson();
      data['seriesPrefs'] = prefs;
    }

    await _persist(data);
  }

  Future<FloxPlaybackContextRecord?> getRecord(String itemId) async {
    if (itemId.trim().isEmpty) return null;
    final data = await _ensureLoaded();
    final items = data['items'];
    if (items is! Map) return null;
    final raw = items[itemId];
    if (raw is! Map) return null;
    return FloxPlaybackContextRecord.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<FloxPlaybackContextRecord?> getLatestForSeries(String parentId) async {
    if (parentId.trim().isEmpty) return null;
    final data = await _ensureLoaded();
    final items = data['items'];
    if (items is! Map) return null;
    FloxPlaybackContextRecord? best;
    for (final raw in items.values) {
      if (raw is! Map) continue;
      final rec =
          FloxPlaybackContextRecord.fromJson(Map<String, dynamic>.from(raw));
      if (rec.parentId != parentId) continue;
      if (best == null || rec.updatedAtMs > best.updatedAtMs) {
        best = rec;
      }
    }
    return best;
  }

  Future<FloxSeriesPlaybackPref?> getSeriesPref(String seriesId) async {
    if (seriesId.trim().isEmpty) return null;
    final data = await _ensureLoaded();
    final prefs = data['seriesPrefs'];
    if (prefs is! Map) return null;
    final raw = prefs[seriesId.trim()];
    if (raw is! Map) return null;
    return FloxSeriesPlaybackPref.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<List<FloxPlaybackContextRecord>> getAllRecords() async {
    final data = await _ensureLoaded();
    final items = data['items'];
    if (items is! Map) return const [];
    final list = <FloxPlaybackContextRecord>[];
    for (final raw in items.values) {
      if (raw is! Map) continue;
      final rec =
          FloxPlaybackContextRecord.fromJson(Map<String, dynamic>.from(raw));
      if (rec.itemId.trim().isEmpty) continue;
      list.add(rec);
    }
    list.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return list;
  }

  Future<void> removeRecord(String itemId, {String parentId = ''}) async {
    final id = itemId.trim();
    final pid = parentId.trim();
    if (id.isEmpty && pid.isEmpty) return;
    final data = await _ensureLoaded();
    final items = (data['items'] is Map)
        ? Map<String, dynamic>.from(data['items'] as Map)
        : <String, dynamic>{};
    var changed = false;
    if (id.isNotEmpty && items.remove(id) != null) {
      changed = true;
    }
    if (pid.isNotEmpty) {
      final before = items.length;
      items.removeWhere((k, v) {
        if (k == pid) return true;
        if (v is Map && (v['parentId'] ?? '').toString().trim() == pid) {
          return true;
        }
        return false;
      });
      if (items.length != before) changed = true;
    }
    if (!changed) return;
    data['items'] = items;
    await _persist(data);
  }

  Future<void> clearAllRecords() async {
    final data = await _ensureLoaded();
    data['items'] = <String, dynamic>{};
    data['seriesPrefs'] = <String, dynamic>{};
    await _persist(data);
  }
}
