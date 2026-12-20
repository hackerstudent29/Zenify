import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

/// Resolves, caches, and persists representative dominant artwork colours for
/// Apple Music-style flat placeholders without extra network requests.
class ArtworkColorService {
  ArtworkColorService._();

  static final ArtworkColorService instance = ArtworkColorService._();

  static const int maxEntries = 2048;
  static const int maxPersistedEntries = 10000;
  static const int _maxConcurrentExtractions = 3;
  static const int _flushBatchThreshold = 32;
  static const Duration _flushDelay = Duration(milliseconds: 1500);
  static const Color defaultPlaceholder = Color(0xFF29292B);

  /// Rich, low-glare dark fallback tones used only until a card's real
  /// dominant artwork colour is extracted and persisted — never flat grey.
  static const List<Color> _richFallbacks = <Color>[
    Color(0xFF3B1D2E), // deep rosewood
    Color(0xFF1D2B3E), // midnight slate
    Color(0xFF242038), // muted indigo
    Color(0xFF1B3332), // deep teal
    Color(0xFF3A281D), // warm espresso
    Color(0xFF2B1F36), // plum dusk
    Color(0xFF1E3228), // dark pine
    Color(0xFF3D2224), // dark crimson
    Color(0xFF222C3C), // steel navy
    Color(0xFF35262B), // muted wine
  ];

  /// Returns the cached dominant colour for [rawKeyOrUrl] if known, or a
  /// deterministic rich dark tint derived from the key so cards never flash
  /// flat grey or blank black before artwork finishes loading.
  Color colorForKey(String rawKeyOrUrl) {
    final key = stableKey(rawKeyOrUrl);
    if (key.isNotEmpty) {
      final cached = get(key);
      if (cached != null) return cached;
      var hash = 0x811c9dc5;
      for (var i = 0; i < key.length; i++) {
        hash ^= key.codeUnitAt(i);
        hash = (hash * 0x01000193) & 0x7fffffff;
      }
      return _richFallbacks[hash % _richFallbacks.length];
    }
    return _richFallbacks[0];
  }

  final LinkedHashMap<String, Color> _cache = LinkedHashMap<String, Color>();
  final Map<String, Future<Color?>> _pending = <String, Future<Color?>>{};
  // Widgets own the live notifiers. A failed image must not pin a listener
  // forever, and evicting a colour must not dispose a mounted widget's signal.
  final _notifiers = <String, WeakReference<ValueNotifier<Color?>>>{};
  int _newSignals = 0;
  int _generation = 0;
  final Map<String, int> _dirty = <String, int>{};

  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  int _activeExtractions = 0;

  final LinkedHashMap<String, _PersistedEntry> _persisted =
      LinkedHashMap<String, _PersistedEntry>();
  File? _storeFile;
  Future<void>? _initFuture;
  Timer? _flushTimer;
  bool _storeDirty = false;

  static final Set<String> _transientQueryKeys = <String>{
    'token',
    'auth',
    'sig',
    'signature',
    'expires',
    'expire',
    'x-amz-signature',
    'x-amz-credential',
    'x-amz-date',
    'x-amz-expires',
    'x-amz-security-token',
  };

  /// Produces a stable cache key from an artwork URL or local file path,
  /// stripping transient auth tokens while keeping content-identifying params.
  static String stableKey(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('file://') ||
        trimmed.startsWith('/') ||
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed)) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasQuery) return trimmed;
    final filtered = Map<String, String>.fromEntries(
      uri.queryParameters.entries.where(
        (e) => !_transientQueryKeys.contains(e.key.toLowerCase()),
      ),
    );
    return uri
        .replace(queryParameters: filtered.isEmpty ? null : filtered)
        .toString();
  }

  /// Preloads up to [maxEntries] recently used colours from SQLite into memory
  /// without blocking app startup.
  Future<void> init() {
    return _initFuture ??= _initInternal();
  }

  Future<void> _initInternal() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File(
        '${dir.path}${Platform.pathSeparator}zenify_artwork_colors.json',
      );
      _storeFile = file;
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final entries = <MapEntry<String, _PersistedEntry>>[];
      for (final e in decoded.entries) {
        final v = e.value;
        if (v is List && v.length >= 2 && v[0] is int && v[1] is int) {
          entries.add(
            MapEntry(e.key, _PersistedEntry(v[0] as int, v[1] as int)),
          );
        }
      }
      entries.sort((a, b) => a.value.updatedAt.compareTo(b.value.updatedAt));
      for (final e in entries) {
        _persisted[e.key] = e.value;
      }
      final start = entries.length > maxEntries
          ? entries.length - maxEntries
          : 0;
      for (var i = start; i < entries.length; i++) {
        _putMemoryOnly(entries[i].key, Color(entries[i].value.argb));
      }
    } catch (_) {
      // Non-fatal in unit tests or environments without path_provider plugin.
    }
  }

  Color? get(String key) {
    if (key.isEmpty) return null;
    final color = _cache.remove(key);
    if (color != null) {
      _cache[key] = color;
      return color;
    }
    final argb = _dirty[key] ?? _persisted[key]?.argb;
    if (argb == null) return null;
    final restored = Color(argb);
    _putMemoryOnly(key, restored);
    return restored;
  }

  ValueListenable<Color?> listenableFor(String key) {
    final live = _notifiers[key]?.target;
    if (live != null) return live;
    if (++_newSignals >= 128) {
      _newSignals = 0;
      _notifiers.removeWhere((_, ref) => ref.target == null);
    }
    final signal = ValueNotifier<Color?>(get(key));
    _notifiers[key] = WeakReference(signal);
    return signal;
  }

  void _putMemoryOnly(String key, Color color) {
    _cache.remove(key);
    _cache[key] = color;
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  void put(String key, Color color, {bool persist = true}) {
    if (key.isEmpty) return;
    _putMemoryOnly(key, color);
    final notifier = _notifiers[key]?.target;
    if (notifier != null && notifier.value != color) {
      notifier.value = color;
    }
    if (persist) {
      final argb = color.toARGB32();
      if ((_dirty[key] ?? _persisted[key]?.argb) == argb) return;
      _dirty[key] = argb;
      _storeDirty = true;
      if (_dirty.length >= _flushBatchThreshold) {
        unawaited(flush());
      } else {
        _flushTimer ??= Timer(_flushDelay, () {
          _flushTimer = null;
          unawaited(flush());
        });
      }
    }
  }

  Color? parseMetadata(String? value) {
    if (value == null) return null;
    final hex = value.trim().replaceFirst('#', '');
    if (hex.length == 6) {
      final parsed = int.tryParse(hex, radix: 16);
      return parsed == null ? null : Color(0xFF000000 | parsed);
    }
    if (hex.length == 8) {
      final parsed = int.tryParse(hex, radix: 16);
      return parsed == null ? null : Color(parsed);
    }
    return null;
  }

  void putMetadataColor(String rawKeyOrUrl, String? bgColor) {
    final color = parseMetadata(bgColor);
    if (color == null) return;
    final key = stableKey(rawKeyOrUrl);
    if (key.isNotEmpty) {
      put(key, color);
    }
  }

  /// Resolves the colour from [bytes] (24x24 dominant bucket quantisation),
  /// deduplicating concurrent requests and bounding parallel jobs.
  Future<Color?> resolve(String key, Uint8List bytes) {
    if (bytes.isEmpty) return Future.value(null);
    return _resolveOnce(key, () async => bytes);
  }

  Future<Color?> resolveFromCachedUrl(String key, String url) {
    if (url.isEmpty) return Future.value(null);
    return _resolveOnce(key, () async {
      final info = await DefaultCacheManager().getFileFromCache(url);
      if (info == null) return null;
      return info.file.readAsBytes();
    });
  }

  Future<Color?> resolveFromFile(String key, String filePath) {
    if (filePath.isEmpty) return Future.value(null);
    return _resolveOnce(key, () => File(filePath).readAsBytes());
  }

  /// Claim a slot before reading the file. Queued covers hold paths, not buffers.
  Future<Color?> _resolveOnce(String key, Future<Uint8List?> Function() load) {
    if (key.isEmpty) return Future.value(null);
    final existing = get(key);
    if (existing != null) return Future.value(existing);
    final generation = _generation;
    return _pending.putIfAbsent(key, () async {
      await _acquireSlot();
      try {
        if (generation != _generation) return null;
        final cached = get(key);
        if (cached != null) return cached;
        final bytes = await load();
        if (generation != _generation || bytes == null || bytes.isEmpty)
          return null;
        final color = await _extract(bytes);
        if (generation != _generation) return null;
        final metadata = get(key);
        if (metadata != null) return metadata;
        if (color != null) put(key, color);
        return color;
      } catch (_) {
        return null;
      } finally {
        _releaseSlot();
        if (generation == _generation) _pending.remove(key);
      }
    });
  }

  Future<void> _acquireSlot() async {
    if (_activeExtractions < _maxConcurrentExtractions) {
      _activeExtractions++;
      return;
    }
    final completer = Completer<void>();
    _waiters.addLast(completer);
    await completer.future;
  }

  void _releaseSlot() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
    } else if (_activeExtractions > 0) {
      _activeExtractions--;
    }
  }

  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    final file = _storeFile;
    if (!_storeDirty && _dirty.isEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in _dirty.entries) {
      _persisted.remove(entry.key);
      _persisted[entry.key] = _PersistedEntry(entry.value, now);
    }
    _dirty.clear();
    while (_persisted.length > maxPersistedEntries) {
      _persisted.remove(_persisted.keys.first);
    }
    _storeDirty = false;
    if (file == null) return;

    try {
      final encoded = jsonEncode(
        _persisted.map((k, v) => MapEntry(k, [v.argb, v.updatedAt])),
      );
      await file.writeAsString(encoded, flush: false);
    } catch (_) {}
  }

  Future<void> clear() async {
    _generation++;
    _pending.clear();
    _flushTimer?.cancel();
    _flushTimer = null;
    _dirty.clear();
    _persisted.clear();
    _storeDirty = false;
    _cache.clear();
    _notifiers.removeWhere((_, ref) => ref.target == null);
    for (final n in _notifiers.values.toList()) {
      n.target?.value = null;
    }
    try {
      final file = _storeFile;
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<Color?> _extract(Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? image;

    try {
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 24,
        targetHeight: 24,
      );

      final frame = await codec.getNextFrame();
      image = frame.image;

      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);

      if (data == null) return null;

      final pixels = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );

      final buckets = <int, List<int>>{};

      for (int i = 0; i + 3 < pixels.length; i += 4) {
        final r = pixels[i];
        final g = pixels[i + 1];
        final b = pixels[i + 2];
        final a = pixels[i + 3];

        if (a < 200) continue;

        final key = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5);

        final bucket = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);

        bucket[0] += r;
        bucket[1] += g;
        bucket[2] += b;
        bucket[3]++;
      }

      if (buckets.isEmpty) return null;

      final dominant = buckets.values.reduce((a, b) => a[3] >= b[3] ? a : b);

      final count = dominant[3];

      return Color.fromARGB(
        255,
        dominant[0] ~/ count,
        dominant[1] ~/ count,
        dominant[2] ~/ count,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }
}

class _PersistedEntry {
  const _PersistedEntry(this.argb, this.updatedAt);

  final int argb;
  final int updatedAt;
}
