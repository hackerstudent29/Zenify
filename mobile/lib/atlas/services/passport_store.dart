import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/track.dart';
import '../data/atlas_repository.dart';
import '../models/atlas_models.dart';

/// Stamps collected by the user. Persisted locally; idempotent.
class PassportStore extends ChangeNotifier {
  PassportStore._();
  static final PassportStore instance = PassportStore._();

  static const _key = 'atlas.stamps.v1';
  static const _unseenKey = 'atlas.unseen_stamps.v1';
  static const _unseenIdsKey = 'atlas.unseen_stamp_ids.v1';

  final Map<String, DateTime> _stamps = {};
  final Set<String> _unseenIds = {};
  bool _loaded = false;
  Future<void>? _loading;
  int _unseenCount = 0;

  bool get loaded => _loaded;
  int get count => _stamps.length;
  int get unseenCount => _unseenCount;
  bool get hasNewStamp => _unseenCount > 0;
  Set<String> get unseenIds => Set.unmodifiable(_unseenIds);

  /// City ids, newest first.
  List<String> get ids {
    final e = _stamps.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final x in e) x.key];
  }

  bool isStamped(String cityId) => _stamps.containsKey(cityId);

  Future<void> load() => _loading ??= _doLoad();

  Future<void> _doLoad() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) {
        (jsonDecode(raw) as Map<String, dynamic>).forEach((k, v) {
          final d = DateTime.tryParse(v as String);
          if (d != null) _stamps[k] = d;
        });
      }
      _unseenCount = prefs.getInt(_unseenKey) ?? 0;
      _unseenIds
        ..clear()
        ..addAll(prefs.getStringList(_unseenIdsKey) ?? const []);
    } catch (_) {
      // Corrupt data must never crash the app; start clean.
    }
    _loaded = true;
    notifyListeners();
  }

  /// Returns true only when the stamp is new.
  Future<bool> stamp(String cityId) async {
    await load();
    if (_stamps.containsKey(cityId)) return false;
    _stamps[cityId] = DateTime.now();
    _unseenCount++;
    _unseenIds.add(cityId);
    notifyListeners();
    await _save();
    return true;
  }

  /// Stamps a city and unlocks its country stamp only when all listed cities
  /// in that country have been stamped.
  Future<bool> stampCity(AtlasCity city, {AtlasData? data}) async {
    final added = await stamp(city.id);
    try {
      final d = data ??
          AtlasRepository.instance.data ??
          await AtlasRepository.instance.load();
      final countryCities = d.citiesInCountry(city.iso);
      if (countryCities.isNotEmpty &&
          countryCities.every((c) => isStamped(c.id))) {
        await stamp('country_${city.iso.toUpperCase()}');
      }
    } catch (_) {}
    return added;
  }

  /// Stamps any matching Atlas city (and country if all its cities are collected)
  /// when a track is played anywhere in Zenify.
  Future<void> stampForTrack(Track track) async {
    if (track.isLocal) return;
    try {
      await load();
      final data = AtlasRepository.instance.data ??
          await AtlasRepository.instance.load();
      final candidates = <String>{
        ...track.artistNames,
        if (track.artist.trim().isNotEmpty) track.artist.trim(),
      };
      for (final rawName in candidates) {
        final city = data.cityOfArtist(rawName.trim());
        if (city != null) {
          await stampCity(city, data: data);
        }
      }
    } catch (_) {}
  }

  Future<void> markSeen() async {
    await load();
    if (_unseenCount == 0 && _unseenIds.isEmpty) return;
    _unseenCount = 0;
    _unseenIds.clear();
    notifyListeners();
    await _save();
  }

  Future<void> clear() async {
    _stamps.clear();
    _unseenCount = 0;
    _unseenIds.clear();
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          for (final e in _stamps.entries) e.key: e.value.toIso8601String(),
        }),
      );
      await prefs.setInt(_unseenKey, _unseenCount);
      await prefs.setStringList(_unseenIdsKey, _unseenIds.toList());
    } catch (_) {}
  }
}
