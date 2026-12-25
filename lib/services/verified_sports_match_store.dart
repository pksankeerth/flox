import 'dart:convert';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import 'sports_channel_matcher.dart';

class VerifiedSportsMatchEntry {
  final String broadcasterKey;
  final String channelId;
  final String providerName;
  final String channelTitle;
  final int savedAtMs;
  final bool manualPin;

  const VerifiedSportsMatchEntry({
    required this.broadcasterKey,
    required this.channelId,
    required this.providerName,
    required this.channelTitle,
    required this.savedAtMs,
    this.manualPin = false,
  });

  Map<String, Object?> toJson() => {
        'channelId': channelId,
        'providerName': providerName,
        'channelTitle': channelTitle,
        'savedAt': savedAtMs,
        'manualPin': manualPin,
      };

  factory VerifiedSportsMatchEntry.fromJson(
    String broadcasterKey,
    Map<String, dynamic> map,
  ) =>
      VerifiedSportsMatchEntry(
        broadcasterKey: broadcasterKey,
        channelId: (map['channelId'] ?? '').toString().trim(),
        providerName: (map['providerName'] ?? '').toString().trim(),
        channelTitle: (map['channelTitle'] ?? '').toString().trim(),
        savedAtMs: (map['savedAt'] as num?)?.toInt() ?? 0,
        manualPin: map['manualPin'] == true,
      );
}

/// Lightweight local store mapping normalized `broadcasterKey` (e.g. `"nbc"`)
/// to the user's auto-learned or manually pinned Verified Match IPTV channel.
class VerifiedSportsMatchStore {
  VerifiedSportsMatchStore._();
  static final VerifiedSportsMatchStore instance = VerifiedSportsMatchStore._();

  static const String _prefsKey = 'omiatv_verified_sports_matches_v1';

  final Map<String, VerifiedSportsMatchEntry> _entries = {};
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  bool _loaded = false;
  Future<void>? _loadingFuture;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loadingFuture ??= _load();
    await _loadingFuture;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _entries.clear();
          decoded.forEach((k, v) {
            final key = SportsChannelMatcher.canonicalBroadcasterKey(k.toString());
            if (key.isEmpty || v is! Map) return;
            final entry = VerifiedSportsMatchEntry.fromJson(
              key,
              Map<String, dynamic>.from(v),
            );
            if (entry.channelId.isNotEmpty || entry.channelTitle.isNotEmpty) {
              _entries[key] = entry;
            }
          });
        }
      }
    } catch (e) {
      debugPrint('[VerifiedSportsMatchStore] load warning: $e');
    } finally {
      _loaded = true;
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = <String, Object?>{
        for (final e in _entries.entries) e.key: e.value.toJson(),
      };
      await prefs.setString(_prefsKey, jsonEncode(encoded));
    } catch (e) {
      debugPrint('[VerifiedSportsMatchStore] save warning: $e');
    }
  }

  VerifiedSportsMatchEntry? getForBroadcaster(String rawBroadcasterKey) {
    final key = SportsChannelMatcher.canonicalBroadcasterKey(rawBroadcasterKey);
    if (key.isEmpty) return null;
    return _entries[key];
  }

  /// Returns an isolate-safe map for `compute(matchAndRankSportsChannels, payload)`.
  Map<String, Map<String, Object?>> getForBroadcasters(
    Iterable<String> rawBroadcasterKeys,
  ) {
    final out = <String, Map<String, Object?>>{};
    for (final raw in rawBroadcasterKeys) {
      final key = SportsChannelMatcher.canonicalBroadcasterKey(raw);
      if (key.isEmpty) continue;
      final entry = _entries[key];
      if (entry != null) {
        out[key] = entry.toJson();
      }
    }
    return out;
  }

  /// Returns all saved channel IDs matching any of [rawBroadcasterKeys].
  List<String> getPinnedChannelIds(Iterable<String> rawBroadcasterKeys) {
    final ids = <String>{};
    for (final raw in rawBroadcasterKeys) {
      final entry = getForBroadcaster(raw);
      if (entry != null && entry.channelId.isNotEmpty) {
        ids.add(entry.channelId);
      }
    }
    return ids.toList();
  }

  bool isPinned(
    String rawBroadcasterKey, {
    required String channelId,
    required String providerName,
    required String channelTitle,
  }) {
    final entry = getForBroadcaster(rawBroadcasterKey);
    if (entry == null) return false;
    if (channelId.trim().isNotEmpty &&
        entry.channelId.isNotEmpty &&
        entry.channelId == channelId.trim()) {
      return true;
    }
    final normProv =
        SportsChannelMatcher.sanitizeProviderLabel(providerName).toLowerCase();
    final savedProv = SportsChannelMatcher.sanitizeProviderLabel(
      entry.providerName,
    ).toLowerCase();
    final normTitle = SportsChannelMatcher.normalize(channelTitle);
    final savedTitle = SportsChannelMatcher.normalize(entry.channelTitle);
    return normProv == savedProv &&
        normTitle.isNotEmpty &&
        normTitle == savedTitle;
  }

  /// Saves a Verified Match for [rawBroadcasterKey].
  /// Manual pins always overwrite; auto-learned saves never override an
  /// explicit user manual pin for the same network.
  Future<void> saveMatch({
    required String rawBroadcasterKey,
    required String channelId,
    required String providerName,
    required String channelTitle,
    bool manualPin = false,
  }) async {
    await ensureLoaded();
    final key = SportsChannelMatcher.canonicalBroadcasterKey(rawBroadcasterKey);
    if (key.isEmpty ||
        (channelId.trim().isEmpty && channelTitle.trim().isEmpty)) {
      return;
    }
    final existing = _entries[key];
    if (!manualPin && existing != null && existing.manualPin) {
      return;
    }
    _entries[key] = VerifiedSportsMatchEntry(
      broadcasterKey: key,
      channelId: channelId.trim(),
      providerName: SportsChannelMatcher.sanitizeProviderLabel(providerName),
      channelTitle: channelTitle.trim(),
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
      manualPin: manualPin,
    );
    revision.value = revision.value + 1;
    await _persist();
  }

  Future<void> removeMatch(String rawBroadcasterKey) async {
    await ensureLoaded();
    final key = SportsChannelMatcher.canonicalBroadcasterKey(rawBroadcasterKey);
    if (key.isEmpty) return;
    if (_entries.remove(key) != null) {
      revision.value = revision.value + 1;
      await _persist();
    }
  }
}
