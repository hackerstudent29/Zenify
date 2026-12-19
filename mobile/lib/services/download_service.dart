// lib/services/download_service.dart
//
// Complete Offline Download System for Zenify Mobile
// Stores lightweight offline audio (< 5 MB), compressed cover artwork, and synced lyrics.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/track.dart';
import '../utils/media_normalizer.dart';
import 'api_service.dart';
import 'innertube_service.dart';
import 'lyrics_service.dart';
import 'settings_service.dart';
import 'stream_resolver_service.dart';
import 'system_notification_service.dart';
import 'zen_player.dart';

class DownloadedSong {
  const DownloadedSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.coverUrl,
    required this.audioPath,
    required this.coverPath,
    this.lyricsPath,
    required this.durationSeconds,
    required this.fileSizeBytes,
    required this.downloadedAt,
    this.albumBrowseId,
    this.isVideo = false,
    this.videoPath,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String coverUrl;
  final String audioPath;
  final String coverPath;
  final String? lyricsPath;
  final int durationSeconds;
  final int fileSizeBytes;
  final int downloadedAt;
  final String? albumBrowseId;
  final bool isVideo;
  final String? videoPath;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'coverUrl': coverUrl,
    'audioPath': audioPath,
    'coverPath': coverPath,
    'lyricsPath': lyricsPath,
    'durationSeconds': durationSeconds,
    'fileSizeBytes': fileSizeBytes,
    'downloadedAt': downloadedAt,
    'albumBrowseId': albumBrowseId,
    'isVideo': isVideo,
    'videoPath': videoPath,
  };

  factory DownloadedSong.fromJson(Map<String, dynamic> json) => DownloadedSong(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    artist: json['artist'] as String? ?? '',
    album: json['album'] as String? ?? '',
    coverUrl: json['coverUrl'] as String? ?? '',
    audioPath: json['audioPath'] as String? ?? '',
    coverPath: json['coverPath'] as String? ?? '',
    lyricsPath: json['lyricsPath'] as String?,
    durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
    fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
    downloadedAt: (json['downloadedAt'] as num?)?.toInt() ?? 0,
    albumBrowseId: json['albumBrowseId'] as String?,
    isVideo: json['isVideo'] as bool? ?? false,
    videoPath: json['videoPath'] as String?,
  );

  Track toTrack() => Track(
    id: id,
    title: title,
    artist: artist,
    album: album,
    coverUrl: File(coverPath).existsSync() ? 'file://$coverPath' : coverUrl,
    durationSeconds: durationSeconds,
    albumBrowseId: albumBrowseId,
    isVideo: isVideo,
  );

  String get formattedSize {
    var bytes = fileSizeBytes;
    if (bytes <= 0 && audioPath.isNotEmpty) {
      try {
        final f = File(audioPath);
        if (f.existsSync()) bytes += f.lengthSync();
        if (videoPath != null && videoPath != audioPath) {
          final vf = File(videoPath!);
          if (vf.existsSync()) bytes += vf.lengthSync();
        }
      } catch (_) {}
    }
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb < 1000) return '${mb.toStringAsFixed(1)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }
}

class DownloadService extends ChangeNotifier {
  DownloadService._();
  static final DownloadService instance = DownloadService._();

  static const String _kIndexFile = 'index.json';
  static const String _kDownloadsSubdir = 'downloads';

  Directory? _downloadsDir;
  final Map<String, DownloadedSong> _items = {};
  final Map<String, double> _downloadingProgress = {};
  final Map<String, Track> _activeTracks = {};
  final Map<String, HttpClient> _activeClients = {};
  final Set<String> _cancelledIds = {};
  bool _bulkCancelled = false;
  bool _initialized = false;

  bool get isInitialized => _initialized;
  int get downloadedCount => _items.length;
  List<({Track track, double progress})> get activeDownloads => [
    for (final e in _downloadingProgress.entries)
      if (_activeTracks[e.key] != null)
        (track: _activeTracks[e.key]!, progress: e.value),
  ];

  void cancelDownload(String trackId) {
    _cancelledIds.add(trackId);
    final client = _activeClients.remove(trackId);
    if (client != null) {
      try {
        client.close(force: true);
      } catch (_) {}
    }
    _activeTracks.remove(trackId);
    _downloadingProgress.remove(trackId);
    notifyListeners();
  }

  void cancelAllDownloads() {
    _bulkCancelled = true;
    final ids = _downloadingProgress.keys.toList();
    for (final id in ids) {
      cancelDownload(id);
    }
  }
  List<DownloadedSong> get downloadedSongs =>
      _items.values.toList()
        ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));

  List<Track> get downloadedTracks =>
      downloadedSongs.map((s) => s.toTrack()).toList();

  int get totalDownloadedBytes =>
      _items.values.fold(0, (sum, item) => sum + item.fileSizeBytes);

  Future<({int audio, int video, int other})> measureDiskUsage() async {
    await init();
    final dir = _downloadsDir;
    if (dir == null || !await dir.exists()) {
      return (audio: 0, video: 0, other: 0);
    }
    var audio = 0;
    var video = 0;
    var other = 0;
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is! File) continue;
      try {
        final bytes = await entry.length();
        if (entry.path.endsWith('.m4a')) {
          audio += bytes;
        } else if (entry.path.endsWith('.mp4')) {
          video += bytes;
        } else {
          other += bytes;
        }
      } on FileSystemException {
        // A file can be moved or removed during enumeration.
      }
    }
    return (audio: audio, video: video, other: other);
  }

  String get formattedTotalSize {
    final bytes = totalDownloadedBytes;
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb < 1000) return '${mb.toStringAsFixed(1)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }

  bool isDownloaded(String trackId) => _items.containsKey(trackId);
  bool isDownloading(String trackId) =>
      _downloadingProgress.containsKey(trackId);
  double getDownloadProgress(String trackId) =>
      _downloadingProgress[trackId] ?? 0.0;
  DownloadedSong? getDownloaded(String trackId) => _items[trackId];

  String? getLocalAudioPath(String trackId) {
    final item = _items[trackId];
    if (item == null) return null;
    final file = File(item.audioPath);
    if (file.existsSync()) return file.path;
    if (_downloadsDir != null) {
      final safeId = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
      final fallbackMp4 = File('${_downloadsDir!.path}/$safeId.mp4');
      if (fallbackMp4.existsSync()) return fallbackMp4.path;
      final fallbackM4a = File('${_downloadsDir!.path}/$safeId.m4a');
      if (fallbackM4a.existsSync()) return fallbackM4a.path;
    }
    return null;
  }

  String? getLocalVideoPath(String trackId) {
    final item = _items[trackId];
    if (item == null) return null;
    if (item.videoPath != null) {
      final file = File(item.videoPath!);
      if (file.existsSync()) return file.path;
    }
    if (item.isVideo) {
      final file = File(item.audioPath);
      if (file.existsSync()) return file.path;
    }
    if (_downloadsDir != null) {
      final safeId = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
      final fallbackMp4 = File('${_downloadsDir!.path}/$safeId.mp4');
      if (fallbackMp4.existsSync()) return fallbackMp4.path;
    }
    return null;
  }

  String? getLocalCoverPath(String trackId) {
    final item = _items[trackId];
    if (item != null) {
      final file = File(item.coverPath);
      if (file.existsSync()) return file.path;
    }
    if (_downloadsDir != null) {
      final safeId = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
      final fallbackJpg = File('${_downloadsDir!.path}/$safeId.jpg');
      if (fallbackJpg.existsSync()) return fallbackJpg.path;
      final fallbackWebp = File('${_downloadsDir!.path}/$safeId.webp');
      if (fallbackWebp.existsSync()) return fallbackWebp.path;
      final fallbackPng = File('${_downloadsDir!.path}/$safeId.png');
      if (fallbackPng.existsSync()) return fallbackPng.path;
    }
    return null;
  }

  String? getLocalLyricsPath(String trackId) {
    final item = _items[trackId];
    if (item?.lyricsPath == null) return null;
    final file = File(item!.lyricsPath!);
    if (file.existsSync()) return file.path;
    if (_downloadsDir != null) {
      final safeId = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
      final fallback = File('${_downloadsDir!.path}/$safeId.lyrics.json');
      if (fallback.existsSync()) return fallback.path;
    }
    return null;
  }

  LyricsResult? getLocalLyrics(String trackId) {
    if (_items[trackId]?.isVideo == true) return null;
    final path = getLocalLyricsPath(trackId);
    if (path == null) return null;
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final lines =
          (json['lines'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final synced = json['synced'] == true;
      final source = json['source'] as String? ?? 'offline_download';
      final rawLrc = json['rawLrc'] as String?;
      return LyricsResult(
        lines: lines,
        synced: synced,
        source: source,
        rawLrc: rawLrc,
      );
    } catch (e) {
      debugPrint('[DownloadService] getLocalLyrics error: $e');
      return null;
    }
  }

  Future<void>? _initialization;

  Future<void> init() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    if (_initialized) return;
    try {
      final docDir = await getApplicationDocumentsDirectory();
      _downloadsDir = Directory('${docDir.path}/$_kDownloadsSubdir');
      if (!await _downloadsDir!.exists()) {
        await _downloadsDir!.create(recursive: true);
      }

      await for (final entry in _downloadsDir!.list(followLinks: false)) {
        if (entry is File && entry.path.endsWith('.part')) {
          try {
            await entry.delete();
          } on FileSystemException {
            // Leave inaccessible files alone and continue loading downloads.
          }
        }
      }

      final indexFile = File('${_downloadsDir!.path}/$_kIndexFile');
      if (await indexFile.exists()) {
        final content = await indexFile.readAsString();
        if (content.trim().isNotEmpty) {
          final List list = jsonDecode(content) as List;
          bool indexNeedsResave = false;
          for (final raw in list) {
            if (raw is Map<String, dynamic>) {
              var song = DownloadedSong.fromJson(raw);
              var audioFile = File(song.audioPath);
              if (!audioFile.existsSync() && _downloadsDir != null) {
                // Resilient path recovery: if stored absolute path moved across app update/container UUID change
                final fileName = song.audioPath.split(Platform.pathSeparator).last.split('/').last;
                final relFile = File('${_downloadsDir!.path}/$fileName');
                if (relFile.existsSync()) {
                  audioFile = relFile;
                  final coverName = song.coverPath.split(Platform.pathSeparator).last.split('/').last;
                  final relCover = File('${_downloadsDir!.path}/$coverName');
                  final relLyrics = song.lyricsPath != null
                      ? '${_downloadsDir!.path}/${song.lyricsPath!.split(Platform.pathSeparator).last.split('/').last}'
                      : null;
                  final relVideo = song.videoPath != null
                      ? '${_downloadsDir!.path}/${song.videoPath!.split(Platform.pathSeparator).last.split('/').last}'
                      : null;
                  song = DownloadedSong(
                    id: song.id,
                    title: song.title,
                    artist: song.artist,
                    album: song.album,
                    coverUrl: song.coverUrl,
                    audioPath: relFile.path,
                    coverPath: relCover.existsSync() ? relCover.path : song.coverPath,
                    lyricsPath: relLyrics != null && File(relLyrics).existsSync() ? relLyrics : song.lyricsPath,
                    durationSeconds: song.durationSeconds,
                    fileSizeBytes: song.fileSizeBytes,
                    downloadedAt: song.downloadedAt,
                    albumBrowseId: song.albumBrowseId,
                    isVideo: song.isVideo,
                    videoPath: relVideo != null && File(relVideo).existsSync() ? relVideo : song.videoPath,
                  );
                  indexNeedsResave = true;
                }
              }
              if (audioFile.existsSync()) {
                _items[song.id] = song;
              }
            }
          }
          if (indexNeedsResave) {
            await _saveIndex();
          }
        }
      }
      _initialized = true;
      notifyListeners();
    } catch (e) {
      debugPrint('[DownloadService] init error: $e');
      _initialized = true;
    }
  }

  final _indexWrites = _AsyncLock();

  Future<void> _saveIndex() => _indexWrites.synchronized(() async {
    final directory = _downloadsDir;
    if (directory == null) return;
    final indexFile = File('${directory.path}/$_kIndexFile');
    final partial = File('${indexFile.path}.part');
    try {
      final list = _items.values.map((song) => song.toJson()).toList();
      await partial.writeAsString(jsonEncode(list), flush: true);
      await partial.rename(indexFile.path);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  });

  void _applyHeaders(HttpClientRequest req, Map<String, String> headers) {
    if (headers.isNotEmpty) {
      headers.forEach((k, v) {
        final lk = k.toLowerCase();
        if (lk != 'host' &&
            lk != 'content-length' &&
            lk != 'connection' &&
            lk != 'range') {
          req.headers.set(k, v);
        }
      });
    } else {
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
      );
      req.headers.set(HttpHeaders.acceptHeader, '*/*');
    }
  }

  static const int _kChunkSize = 1048576; // 1 MB per chunk
  static const int _kMaxParallelWorkers = 3;

  /// High-speed multi-threaded chunked range downloader.
  /// Bypasses GoogleVideo CDN 16 KB/s playback rate-limiting by requesting
  /// discrete 1 MB byte ranges in parallel at full network wire speed.
  Future<void> _streamToFile({
    required HttpClient client,
    required String url,
    required Map<String, String> headers,
    required File targetFile,
    required int estimatedDurationSeconds,
    required double startProgress,
    required double endProgress,
    required String trackId,
    int? knownContentLength,
  }) async {
    final partial = File('${targetFile.path}.part');
    try {
      try {
        await _downloadStream(
          client: client,
          url: url,
          headers: headers,
          targetFile: partial,
          estimatedDurationSeconds: estimatedDurationSeconds,
          startProgress: startProgress,
          endProgress: endProgress,
          trackId: trackId,
          knownContentLength: knownContentLength,
        );
      } on FormatException {
        await _downloadStream(
          client: client,
          url: url,
          headers: headers,
          targetFile: partial,
          estimatedDurationSeconds: estimatedDurationSeconds,
          startProgress: startProgress,
          endProgress: endProgress,
          trackId: trackId,
          useRanges: false,
        );
      }
      await partial.rename(targetFile.path);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }

  Future<void> _downloadStream({
    required HttpClient client,
    required String url,
    required Map<String, String> headers,
    required File targetFile,
    required int estimatedDurationSeconds,
    required double startProgress,
    required double endProgress,
    required String trackId,
    int? knownContentLength,
    bool useRanges = true,
  }) async {
    // 1. Send initial Range probe for chunk 0 (0 to _kChunkSize - 1)
    final probeReq = await client.getUrl(Uri.parse(url));
    _applyHeaders(probeReq, headers);
    if (useRanges) {
      probeReq.headers.set(
        HttpHeaders.rangeHeader,
        'bytes=0-${_kChunkSize - 1}',
      );
    } else {
      probeReq.headers.removeAll(HttpHeaders.rangeHeader);
    }

    var probeRes = await probeReq.close();
    if (probeRes.statusCode >= 400) {
      // Retry plain GET once if the server rejected Range probing (e.g. 403/416)
      await probeRes.drain<void>();
      final plainReq = await client.getUrl(Uri.parse(url));
      _applyHeaders(plainReq, headers);
      probeRes = await plainReq.close();
      if (probeRes.statusCode >= 400) {
        throw Exception('Stream probe returned HTTP ${probeRes.statusCode}');
      }
    }

    // 2. Fallback: If server does not support Range (HTTP 200 returned instead of 206)
    if (probeRes.statusCode == 200) {
      final contentLength = probeRes.contentLength > 0
          ? probeRes.contentLength
          : (estimatedDurationSeconds > 0
              ? estimatedDurationSeconds * 20000
              : 4000000);

      var receivedBytes = 0;
      final output = await targetFile.open(mode: FileMode.writeOnly);
      int lastNotifyMs = 0;
      double lastProgress = startProgress;

      try {
        await for (final chunk in probeRes) {
          await output.writeFrom(chunk);
          receivedBytes += chunk.length;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastNotifyMs >= 200) {
            final fraction = (receivedBytes / contentLength).clamp(0.0, 1.0);
            final p = startProgress + (endProgress - startProgress) * fraction;
            if ((p - lastProgress) >= 0.04 || p >= (endProgress - 0.02)) {
              lastNotifyMs = now;
              lastProgress = p;
              _downloadingProgress[trackId] = p;
              notifyListeners();
            }
          }
        }
        if (receivedBytes == 0 ||
            (probeRes.contentLength > 0 &&
                receivedBytes != probeRes.contentLength)) {
          throw const FormatException('Incomplete media response');
        }
        await output.flush();
      } finally {
        await output.close();
      }
      return;
    }

    // 3. Partial Content supported (HTTP 206)
    int totalBytes = -1;
    final cr = probeRes.headers.value(HttpHeaders.contentRangeHeader);
    if (cr != null && cr.contains('/')) {
      final totalStr = cr.split('/').last.trim();
      totalBytes = int.tryParse(totalStr) ?? -1;
    }
    if (totalBytes <= 0 && knownContentLength != null && knownContentLength > 0) {
      totalBytes = knownContentLength;
    }

    final firstLength = min(_kChunkSize, totalBytes);
    if (!useRanges ||
        probeRes.statusCode != HttpStatus.partialContent ||
        totalBytes <= 0 ||
        cr != 'bytes 0-${firstLength - 1}/$totalBytes') {
      await probeRes.listen(null).cancel();
      throw const FormatException('Invalid initial media range');
    }
    final chunk0Bytes = await _readRange(probeRes, firstLength);

    if (chunk0Bytes.length == totalBytes) {
      await targetFile.writeAsBytes(chunk0Bytes, flush: true);
      return;
    }

    // 4. Multi-chunk parallel download
    RandomAccessFile? raf;
    try {
      raf = await targetFile.open(mode: FileMode.writeOnly);
      await raf.setPosition(0);
      await raf.writeFrom(chunk0Bytes);

      var receivedBytes = chunk0Bytes.length;
      final fraction0 = (receivedBytes / totalBytes).clamp(0.0, 1.0);
      _downloadingProgress[trackId] =
          startProgress + (endProgress - startProgress) * fraction0;
      notifyListeners();

      final tasks = <({int start, int end})>[];
      for (int start = chunk0Bytes.length; start < totalBytes; start += _kChunkSize) {
        final end = min(start + _kChunkSize - 1, totalBytes - 1);
        tasks.add((start: start, end: end));
      }

      if (tasks.isNotEmpty) {
        final taskQueue = List<({int start, int end})>.from(tasks);
        final writeLock = _AsyncLock();
        int lastNotifyMs = DateTime.now().millisecondsSinceEpoch;

        Future<void> worker() async {
          while (taskQueue.isNotEmpty) {
            final task = taskQueue.removeAt(0);
            Uint8List? chunkBytes;
            int retries = 2;
            while (retries-- > 0 && chunkBytes == null) {
              try {
                final req = await client.getUrl(Uri.parse(url));
                _applyHeaders(req, headers);
                req.headers.set(
                  HttpHeaders.rangeHeader,
                  'bytes=${task.start}-${task.end}',
                );
                final res = await req.close();
                final expectedRange = 'bytes ${task.start}-${task.end}/$totalBytes';
                if (res.statusCode != HttpStatus.partialContent ||
                    res.headers.value(HttpHeaders.contentRangeHeader) != expectedRange) {
                  await res.listen(null).cancel();
                  throw const FormatException('Server returned an invalid media range');
                }
                chunkBytes = await _readRange(res, task.end - task.start + 1);
              } on FormatException {
                rethrow;
              } catch (e) {
                if (retries <= 0) rethrow;
                await Future.delayed(const Duration(milliseconds: 150));
              }
            }

            if (chunkBytes == null || chunkBytes.isEmpty) {
              throw Exception('Empty payload for range ${task.start}-${task.end}');
            }

            await writeLock.synchronized(() async {
              await raf!.setPosition(task.start);
              await raf!.writeFrom(chunkBytes!);
            });

            receivedBytes += chunkBytes.length;
            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - lastNotifyMs >= 150 || receivedBytes >= totalBytes) {
              lastNotifyMs = now;
              final fraction = (receivedBytes / totalBytes).clamp(0.0, 1.0);
              _downloadingProgress[trackId] =
                  startProgress + (endProgress - startProgress) * fraction;
              notifyListeners();
            }
          }
        }

        final workerCount = min(_kMaxParallelWorkers, tasks.length);
        await Future.wait(List.generate(workerCount, (_) => worker()));
      }

      await raf.flush();
    } finally {
      if (raf != null) {
        try {
          await raf.close();
        } catch (_) {}
      }
    }
  }

  Future<Uint8List> _readRange(HttpClientResponse response, int expected) async {
    if (expected <= 0 || expected > _kChunkSize) {
      throw const FormatException('Invalid media range size');
    }
    final bytes = Uint8List(expected);
    var offset = 0;
    await for (final chunk in response) {
      if (offset + chunk.length > expected) {
        throw const FormatException('Media range exceeded its declared size');
      }
      bytes.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    if (offset != expected) {
      throw const FormatException('Media range ended early');
    }
    return bytes;
  }

  /// Downloads a single track or music video at jet speed:
  /// Uses direct on-device stream resolution honoring [SettingsState.downloadAudioQuality]
  /// and [SettingsState.downloadVideoQuality], with direct streaming I/O.
  Future<bool> downloadTrack(Track track) async {
    if (isDownloaded(track.id) || isDownloading(track.id)) return true;

    // Check Wi-Fi constraint if "Download on Wi-Fi Only" is enabled
    if (SettingsState.instance.downloadWifiOnly) {
      final isWifi = await ZenPlayer.instance.isWifiConnected();
      if (!isWifi) {
        if (kDebugMode) {
          debugPrint('[DownloadService] Download blocked: Wi-Fi connection required');
        }
        return false;
      }
    }

    await init();
    if (_downloadsDir == null) return false;
    if (isDownloaded(track.id) || isDownloading(track.id)) return true;

    _cancelledIds.remove(track.id);
    _activeTracks[track.id] = track;
    _downloadingProgress[track.id] = 0.05;
    notifyListeners();

    final safeId = track.id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final isVideo = track.isVideo ||
        Track.detectIsVideo(track.title, track.album, coverUrl: track.coverUrl);
    final audioFile = File('${_downloadsDir!.path}/$safeId.m4a');
    final videoFile = File('${_downloadsDir!.path}/$safeId.mp4');
    final coverFile = File('${_downloadsDir!.path}/$safeId.jpg');
    final lyricsFile = File('${_downloadsDir!.path}/$safeId.lyrics.json');

    HttpClient? httpClient;
    Timer? networkMonitor;
    var checkingNetwork = false;
    var lostAllowedNetwork = false;
    final wifiOnly = SettingsState.instance.downloadWifiOnly;
    Future<void> checkDownloadNetwork() async {
      if (lostAllowedNetwork ||
          (wifiOnly && !await ZenPlayer.instance.isWifiConnected())) {
        lostAllowedNetwork = true;
        throw const SocketException('Wi-Fi-only download lost its network');
      }
    }

    try {
      await checkDownloadNetwork();
      final dlAudioQuality = SettingsState.instance.downloadAudioQuality;
      final dlVideoQuality = SettingsState.instance.downloadVideoQuality;
      final dlImgQuality = SettingsState.instance.downloadImageQuality;
      final cleanVideoId = track.id.replaceFirst('yt-', '').trim();

      httpClient = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12)
        ..idleTimeout = const Duration(seconds: 20);
      _activeClients[track.id] = httpClient;

      if (wifiOnly) {
        networkMonitor = Timer.periodic(const Duration(seconds: 1), (_) async {
          if (checkingNetwork || lostAllowedNetwork) return;
          checkingNetwork = true;
          try {
            await checkDownloadNetwork();
          } on SocketException {
            httpClient?.close(force: true);
          } finally {
            checkingNetwork = false;
          }
        });
      }

      String audioPath = audioFile.path;
      String? videoPath;
      String? savedLyricsPath;

      // Start Cover Artwork and (for audio-only songs) Synced Lyrics in parallel
      final coverTargetUrl = MediaNormalizer.upgradeArtworkUrl(
        track.coverUrl,
        videoId: cleanVideoId,
        qualityOverride: dlImgQuality,
      );
      final coverDownloadFuture = () async {
        if (coverTargetUrl.isNotEmpty && coverTargetUrl.startsWith('http')) {
          try {
            await checkDownloadNetwork();
            final imgRes = await http
                .get(Uri.parse(coverTargetUrl))
                .timeout(const Duration(seconds: 5));
            if (imgRes.statusCode == 200 && imgRes.bodyBytes.isNotEmpty) {
              await coverFile.writeAsBytes(imgRes.bodyBytes);
            }
          } catch (_) {}
        }
      }();

      final Future<String?> lyricsDownloadFuture = isVideo
          ? Future<String?>.value(null)
          : () async {
              try {
                await checkDownloadNetwork();
                final lyrics = await LyricsService.instance
                    .fetchLyrics(track)
                    .timeout(const Duration(seconds: 4));
                if (lyrics != null && lyrics.lines.isNotEmpty) {
                  final lyricsMap = {
                    'lines': lyrics.lines,
                    'synced': lyrics.synced,
                    'source': lyrics.source,
                    'rawLrc': lyrics.rawLrc,
                  };
                  await lyricsFile.writeAsString(jsonEncode(lyricsMap));
                  return lyricsFile.path;
                }
              } catch (_) {}
              return null;
            }();

      if (isVideo) {
        // --- Video Song Download ---
        // Try each progressive video source lazily so a working native stream
        // starts downloading immediately without stalling on fallback lookups:
        // 1) Native YtEngine with allowHls=false (uses PoToken + EJS cipher solver)
        // 2) On-device StreamResolver quality-matched adaptive streams
        // 3) On-device StreamResolver muxed fallback stream
        final targetMaxH =
            StreamResolverService.videoQualityToMaxHeight(dlVideoQuality);

        bool isProgressiveVideo(String? u, {bool isHls = false}) =>
            u != null &&
            u.isNotEmpty &&
            !isHls &&
            !u.contains('.m3u8') &&
            !u.contains('/manifest/hls');

        Future<({String audioPath, String videoPath})> tryVideoCandidate({
          required String videoUrl,
          required String audioUrl,
          required Map<String, String> headers,
          int? audioLen,
        }) async {
          if (videoUrl == audioUrl) {
            _downloadingProgress[track.id] = 0.15;
            notifyListeners();
            await _streamToFile(
              client: httpClient!,
              url: videoUrl,
              headers: headers,
              targetFile: videoFile,
              estimatedDurationSeconds: track.durationSeconds,
              startProgress: 0.15,
              endProgress: 0.88,
              trackId: track.id,
            );
            return (audioPath: videoFile.path, videoPath: videoFile.path);
          } else {
            _downloadingProgress[track.id] = 0.15;
            notifyListeners();
            await _streamToFile(
              client: httpClient!,
              url: videoUrl,
              headers: headers,
              targetFile: videoFile,
              estimatedDurationSeconds: track.durationSeconds,
              startProgress: 0.15,
              endProgress: 0.65,
              trackId: track.id,
            );
            await _streamToFile(
              client: httpClient!,
              url: audioUrl,
              headers: headers,
              targetFile: audioFile,
              estimatedDurationSeconds: track.durationSeconds,
              startProgress: 0.65,
              endProgress: 0.88,
              trackId: track.id,
              knownContentLength: audioLen,
            );
            return (audioPath: audioFile.path, videoPath: videoFile.path);
          }
        }

        Object? lastVideoErr;
        var videoDownloaded = false;

        final resolvers = <Future<({
          String audioUrl,
          String? videoUrl,
          Map<String, String> headers,
          int? audioLen,
          bool isHls,
        })?> Function()>[
          () async {
            if (SettingsState.audioBitrateCeiling(dlAudioQuality) != null) {
              return null;
            }
            final n = await InnerTubeService.instance.getStreamUrl(
              cleanVideoId,
              quality: dlAudioQuality,
              wantVideo: true,
              maxVideoHeight: targetMaxH,
              allowHls: false,
            );
            if (n == null ||
                (n.videoHeight ?? 0) < 1 ||
                n.videoHeight! > targetMaxH) {
              return null;
            }
            return (
              audioUrl: n.url,
              videoUrl: n.videoUrl,
              headers: n.headers,
              audioLen: n.contentLength,
              isHls: n.isHls,
            );
          },
          () async {
            final r = await StreamResolverService.instance.resolveVideoStreams(
              cleanVideoId,
              quality: dlVideoQuality,
              audioQuality: dlAudioQuality,
              preferMuxed: false,
            );
            if (r == null) return null;
            return (
              audioUrl: r.audioUrl,
              videoUrl: r.videoUrl,
              headers: r.headers,
              audioLen: null,
              isHls: false,
            );
          },
          () async {
            final r = await StreamResolverService.instance.resolveVideoStreams(
              cleanVideoId,
              quality: dlVideoQuality,
              audioQuality: dlAudioQuality,
              preferMuxed: true,
            );
            if (r == null) return null;
            return (
              audioUrl: r.audioUrl,
              videoUrl: r.videoUrl,
              headers: r.headers,
              audioLen: null,
              isHls: false,
            );
          },
        ];

        for (final resolveCand in resolvers) {
          try {
            final cand = await resolveCand();
            if (cand == null ||
                !isProgressiveVideo(cand.videoUrl, isHls: cand.isHls) ||
                cand.audioUrl.isEmpty) {
              continue;
            }
            final paths = await tryVideoCandidate(
              videoUrl: cand.videoUrl!,
              audioUrl: cand.audioUrl,
              headers: cand.headers,
              audioLen: cand.audioLen,
            );
            audioPath = paths.audioPath;
            videoPath = paths.videoPath;
            videoDownloaded = true;
            break;
          } catch (e) {
            lastVideoErr = e;
            if (await videoFile.exists()) await videoFile.delete();
            if (await audioFile.exists()) await audioFile.delete();
            if (kDebugMode) {
              debugPrint(
                '[DownloadService] video candidate failed for $cleanVideoId: $e',
              );
            }
          }
        }
        if (!videoDownloaded) {
          throw lastVideoErr ??
              Exception(
                'Unable to resolve progressive video stream for $cleanVideoId',
              );
        }
      } else {
        // --- Audio Song Download ---
        String? streamUrl;
        Map<String, String> streamHeaders = {};
        int? resolvedContentLength;

        // Step A: Try Android native InnerTube channel with user's download quality
        final resolvedNative =
            SettingsState.audioBitrateCeiling(dlAudioQuality) == null
            ? await InnerTubeService.instance.getStreamUrl(
                cleanVideoId,
                quality: dlAudioQuality,
              )
            : null;
        if (resolvedNative != null && resolvedNative.url.isNotEmpty) {
          streamUrl = resolvedNative.url;
          streamHeaders = resolvedNative.headers;
          resolvedContentLength = resolvedNative.contentLength;
        }

        // Step B: Try on-device StreamResolverService (iOS client, clean direct GoogleVideo CDN)
        if (streamUrl == null || streamUrl.isEmpty) {
          final directStream = await StreamResolverService.instance.resolveTrack(
            track,
            quality: dlAudioQuality,
          );
          if (directStream != null && directStream.url.isNotEmpty) {
            streamUrl = directStream.url;
            streamHeaders = directStream.headers;
          }
        }

        // Step C: Try direct cleanVideoId on StreamResolverService
        if (streamUrl == null || streamUrl.isEmpty) {
          final directStream = await StreamResolverService.instance.resolveStream(
            cleanVideoId,
            quality: dlAudioQuality,
          );
          if (directStream != null && directStream.url.isNotEmpty) {
            streamUrl = directStream.url;
            streamHeaders = directStream.headers;
          }
        }

        // Step D: Fallback to proxy only if on-device resolution completely fails
        if (streamUrl == null || streamUrl.isEmpty) {
          if (SettingsState.audioBitrateCeiling(dlAudioQuality) != null) {
            throw StateError('No stream meets the download audio limit');
          }
          final watch = 'https://www.youtube.com/watch?v=$cleanVideoId';
          streamUrl =
              '${ApiService.liveCloudUrl}/api/utils/stream-youtube?url=${Uri.encodeComponent(watch)}&trackId=yt-$cleanVideoId';
        }

        _downloadingProgress[track.id] = 0.15;
        notifyListeners();

        await _streamToFile(
          client: httpClient,
          url: streamUrl,
          headers: streamHeaders,
          targetFile: audioFile,
          estimatedDurationSeconds: track.durationSeconds,
          startProgress: 0.15,
          endProgress: 0.88,
          trackId: track.id,
          knownContentLength: resolvedContentLength,
        );
        audioPath = audioFile.path;
      }

      _activeClients.remove(track.id);
      httpClient.close();
      httpClient = null;
      if (_cancelledIds.contains(track.id)) {
        throw StateError('Download cancelled');
      }

      _downloadingProgress[track.id] = 0.88;
      notifyListeners();

      await coverDownloadFuture;
      _downloadingProgress[track.id] = 0.94;
      notifyListeners();

      savedLyricsPath = await lyricsDownloadFuture;
      await checkDownloadNetwork();

      final totalSongBytes =
          (await File(audioPath).exists() ? await File(audioPath).length() : 0) +
          (videoPath != null && videoPath != audioPath && await File(videoPath).exists()
              ? await File(videoPath).length()
              : 0) +
          (await coverFile.exists() ? await coverFile.length() : 0) +
          (savedLyricsPath != null && await lyricsFile.exists()
              ? await lyricsFile.length()
              : 0);

      final song = DownloadedSong(
        id: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album,
        coverUrl: track.coverUrl,
        audioPath: audioPath,
        coverPath: coverFile.path,
        lyricsPath: savedLyricsPath,
        durationSeconds: track.durationSeconds,
        fileSizeBytes: totalSongBytes,
        downloadedAt: DateTime.now().millisecondsSinceEpoch,
        albumBrowseId: track.albumBrowseId,
        isVideo: isVideo,
        videoPath: videoPath,
      );

      _items[track.id] = song;
      try {
        await _saveIndex();
      } catch (_) {
        _items.remove(track.id);
        rethrow;
      }

      _activeTracks.remove(track.id);
      _downloadingProgress.remove(track.id);
      notifyListeners();

      unawaited(SystemNotificationService.instance.notifyDownloadComplete(
        title: track.title,
      ));

      return true;
    } catch (e) {
      networkMonitor?.cancel();
      debugPrint('[DownloadService] download failed for ${track.id}: $e');
      if (httpClient != null) {
        try {
          httpClient.close(force: true);
        } catch (_) {}
      }
      if (await audioFile.exists()) await audioFile.delete();
      if (await videoFile.exists()) await videoFile.delete();
      if (await coverFile.exists()) await coverFile.delete();
      if (await lyricsFile.exists()) await lyricsFile.delete();
      _activeClients.remove(track.id);
      _activeTracks.remove(track.id);
      _downloadingProgress.remove(track.id);
      notifyListeners();
      return false;
    } finally {
      _activeClients.remove(track.id);
      networkMonitor?.cancel();
    }
  }

  /// Bulk download all tracks in an album, playlist, or queue.
  Future<int> downloadBulk(List<Track> tracks) async {
    _bulkCancelled = false;
    if (SettingsState.instance.downloadWifiOnly) {
      final isWifi = await ZenPlayer.instance.isWifiConnected();
      if (!isWifi) {
        if (kDebugMode) {
          debugPrint('[DownloadService] Bulk download blocked: Wi-Fi connection required');
        }
        return 0;
      }
    }
    var successCount = 0;
    for (final track in tracks) {
      if (_bulkCancelled) break;
      if (!isDownloaded(track.id)) {
        final ok = await downloadTrack(track);
        if (ok) successCount++;
      }
    }
    return successCount;
  }

  /// Removes a downloaded song and deletes its local audio, video, image, and lyrics files.
  Future<bool> deleteDownload(String trackId) async {
    final item = _items[trackId];
    if (item == null) return false;

    try {
      final aFile = File(item.audioPath);
      if (await aFile.exists()) await aFile.delete();

      if (item.videoPath != null && item.videoPath != item.audioPath) {
        final vFile = File(item.videoPath!);
        if (await vFile.exists()) await vFile.delete();
      }

      final cFile = File(item.coverPath);
      if (await cFile.exists()) await cFile.delete();

      if (item.lyricsPath != null) {
        final lFile = File(item.lyricsPath!);
        if (await lFile.exists()) await lFile.delete();
      }

      _items.remove(trackId);
      await _saveIndex();
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[DownloadService] deleteDownload error: $e');
      return false;
    }
  }

  /// Deletes all downloaded songs and clears the downloads folder.
  Future<void> deleteAllDownloads() async {
    try {
      for (final item in _items.values) {
        try {
          final aFile = File(item.audioPath);
          if (await aFile.exists()) await aFile.delete();

          if (item.videoPath != null && item.videoPath != item.audioPath) {
            final vFile = File(item.videoPath!);
            if (await vFile.exists()) await vFile.delete();
          }

          final cFile = File(item.coverPath);
          if (await cFile.exists()) await cFile.delete();
          if (item.lyricsPath != null) {
            final lFile = File(item.lyricsPath!);
            if (await lFile.exists()) await lFile.delete();
          }
        } catch (_) {}
      }
      _items.clear();
      await _saveIndex();
      notifyListeners();
    } catch (e) {
      debugPrint('[DownloadService] deleteAllDownloads error: $e');
    }
  }
}

/// Simple lightweight async lock for sequential file I/O coordination.
class _AsyncLock {
  Future<void>? _last;
  Future<T> synchronized<T>(Future<T> Function() action) {
    final prev = _last;
    final completer = Completer<void>();
    _last = completer.future;
    return Future<T>(() async {
      if (prev != null) {
        try {
          await prev;
        } catch (_) {}
      }
      try {
        return await action();
      } finally {
        completer.complete();
      }
    });
  }
}
