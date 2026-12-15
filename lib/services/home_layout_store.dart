import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:shared_preferences/shared_preferences.dart';
import '../profile_storage.dart';
import 'firebase_vault_service.dart';

class FloxHomeRowMeta {
  final String id;
  final String label;

  const FloxHomeRowMeta(this.id, this.label);
}

/// Persists Home Screen row order and custom tile ordering for Indian OTT,
/// Rest of the World OTT, and Genres in SharedPreferences and syncs with
/// Firestore (`users/{uid}/apps/flox`).
class FloxHomeLayoutStore extends ChangeNotifier {
  FloxHomeLayoutStore._();
  static final FloxHomeLayoutStore instance = FloxHomeLayoutStore._();

  static const String _prefsKey = 'flox_home_layout_v2';

  static const List<FloxHomeRowMeta> allRows = [
    FloxHomeRowMeta('popular_movies', 'Popular Movies'),
    FloxHomeRowMeta('popular_series', 'Popular Series'),
    FloxHomeRowMeta('popular_soap', 'Popular Soap'),
    FloxHomeRowMeta('popular_shows', 'Popular Shows'),
    FloxHomeRowMeta('live_tv', 'Live TV Channels'),
    FloxHomeRowMeta('indian_ott', 'Indian OTT'),
    FloxHomeRowMeta('world_ott', 'Rest of the World OTT'),
    FloxHomeRowMeta('genres', 'Genres'),
    FloxHomeRowMeta('new_movies', 'New Releases • Movies'),
    FloxHomeRowMeta('new_series', 'New Releases • Series'),
  ];

  static List<String> get defaultRowIds =>
      allRows.map((r) => r.id).toList(growable: false);

  static String labelForRow(String id) {
    for (final r in allRows) {
      if (r.id == id) return r.label;
    }
    return id;
  }

  List<String> _homeRowOrder = List<String>.from(defaultRowIds);
  List<String> _indianOttOrder = const [];
  List<String> _worldOttOrder = const [];
  List<String> _genreOrder = const [];
  bool _loaded = false;

  List<String> get homeRowOrder => List<String>.unmodifiable(_homeRowOrder);
  List<String> get indianOttOrder => List<String>.unmodifiable(_indianOttOrder);
  List<String> get worldOttOrder => List<String>.unmodifiable(_worldOttOrder);
  List<String> get genreOrder => List<String>.unmodifiable(_genreOrder);

  List<String> _normalizeRowOrder(List<String> raw) {
    final valid = defaultRowIds.toSet();
    final out = <String>[];
    for (final id in raw) {
      if (valid.contains(id) && !out.contains(id)) {
        out.add(id);
      }
    }
    for (final id in defaultRowIds) {
      if (!out.contains(id)) out.add(id);
    }
    return out;
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _applyFromMap(Map<String, dynamic>.from(decoded));
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  /// Collapses legacy duplicate Hotstar IDs (`disney_hotstar_in`, `hotstar`,
  /// `jiocinema`) into a single `jiohotstar` entry while preserving order.
  static List<String> migrateIndianOttOrder(List<String> raw) {
    const legacyHotstarIds = {'disney_hotstar_in', 'hotstar', 'jiocinema'};
    final out = <String>[];
    for (final id in raw) {
      final normalized = legacyHotstarIds.contains(id) ? 'jiohotstar' : id;
      if (!out.contains(normalized)) {
        out.add(normalized);
      }
    }
    return out;
  }

  void _applyFromMap(Map<String, dynamic> map) {
    if (map['homeRowOrder'] is List) {
      _homeRowOrder = _normalizeRowOrder(
        (map['homeRowOrder'] as List).map((e) => e.toString()).toList(),
      );
    }
    if (map['indianOttOrder'] is List) {
      _indianOttOrder = migrateIndianOttOrder(
        (map['indianOttOrder'] as List).map((e) => e.toString()).toList(),
      );
    }
    if (map['worldOttOrder'] is List) {
      _worldOttOrder =
          (map['worldOttOrder'] as List).map((e) => e.toString()).toList();
    }
    if (map['genreOrder'] is List) {
      _genreOrder =
          (map['genreOrder'] as List).map((e) => e.toString()).toList();
    }
  }

  Future<void> _persist({bool syncCloud = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(toJson()));
    } catch (_) {}
    notifyListeners();
    if (syncCloud) {
      unawaited(FloxProfileStorage.writeConnectionsBackupSnapshot());
      FloxFirebaseVaultService.instance.scheduleBackgroundPush();
    }
  }

  Future<void> setHomeRowOrder(List<String> nextOrder) async {
    _homeRowOrder = _normalizeRowOrder(nextOrder);
    await _persist();
  }

  Future<void> moveHomeRow(String rowId, int delta) async {
    final idx = _homeRowOrder.indexOf(rowId);
    if (idx < 0) return;
    final target = (idx + delta).clamp(0, _homeRowOrder.length - 1);
    if (target == idx) return;
    final copy = List<String>.from(_homeRowOrder);
    final moved = copy.removeAt(idx);
    copy.insert(target, moved);
    _homeRowOrder = copy;
    await _persist();
  }

  Future<void> setIndianOttOrder(List<String> ids) async {
    _indianOttOrder = migrateIndianOttOrder(ids);
    await _persist();
  }

  Future<void> setWorldOttOrder(List<String> ids) async {
    _worldOttOrder = List<String>.from(ids);
    await _persist();
  }

  Future<void> setGenreOrder(List<String> ids) async {
    _genreOrder = List<String>.from(ids);
    await _persist();
  }

  Future<void> resetToDefaults() async {
    _homeRowOrder = List<String>.from(defaultRowIds);
    _indianOttOrder = const [];
    _worldOttOrder = const [];
    _genreOrder = const [];
    await _persist();
  }

  Map<String, dynamic> toJson() => {
        'homeRowOrder': _homeRowOrder,
        'indianOttOrder': _indianOttOrder,
        'worldOttOrder': _worldOttOrder,
        'genreOrder': _genreOrder,
      };

  Future<void> loadFromJson(Map<String, dynamic> json) async {
    _applyFromMap(json);
    await _persist(syncCloud: false);
  }
}
