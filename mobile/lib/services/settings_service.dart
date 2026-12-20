import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'auth_service.dart';
import 'stream_resolver_service.dart';
import 'zen_player.dart';

class SettingsState extends ChangeNotifier {
  SettingsState._();
  static final SettingsState instance = SettingsState._();

  late SharedPreferences _prefs;
  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  Timer? _debounceTimer;
  final Map<String, String> _syncTimestamps = {};

  static int? audioBitrateCeiling(String quality) => switch (quality) {
    'ultra_low' => 60000,
    'low' => 85000,
    'medium' => 140000,
    _ => null,
  };

  Future<String> effectiveAudioQuality() async {
    final metered = await AudioPlayer.isMeteredConnection();
    const tiers = ['ultra_low', 'low', 'medium', 'high'];
    int rank(String quality) {
      final index = tiers.indexOf(quality);
      return index < 0 ? tiers.length - 1 : index;
    }
    final global = rank(audioQuality);
    final network = rank(metered ? cellularQuality : wifiQuality);
    return tiers[global < network ? global : network];
  }

  // ==================== AUDIO & VIDEO QUALITY SETTINGS ====================
  // high (160kbps Opus / 320kbps Studio) | medium (128kbps AAC) | low (70kbps Opus Data Saver) | ultra_low (50kbps Opus)
  String _audioQuality = 'high';
  String get audioQuality => _audioQuality;

  // 8k | 4k | 2k | 1080p | 720p | 480p | 360p
  String _videoQuality = '720p';
  String get videoQuality => _videoQuality;

  // high (1000px HD) | medium (450px standard) | low (200px compact)
  String _imageQuality = 'medium';
  String get imageQuality => _imageQuality;

  // 128 | 256 | 320 (low, high, lossless)
  String _wifiQuality = 'lossless';
  String get wifiQuality => _wifiQuality;

  String _cellularQuality = 'high';
  String get cellularQuality => _cellularQuality;

  String _downloadQuality = 'lossless';
  String get downloadQuality => _downloadQuality;

  // high | medium | low | ultra_low
  String _downloadAudioQuality = 'high';
  String get downloadAudioQuality => _downloadAudioQuality;

  // 8k | 4k | 2k | 1080p | 720p | 480p | 360p
  String _downloadVideoQuality = '720p';
  String get downloadVideoQuality => _downloadVideoQuality;

  // high | medium | low
  String _downloadImageQuality = 'medium';
  String get downloadImageQuality => _downloadImageQuality;

  bool _normalizeVolume = false;
  bool get normalizeVolume => _normalizeVolume;

  bool _explicitFilter = false;
  bool get explicitFilter => _explicitFilter;

  bool _monoAudio = false;
  bool get monoAudio => _monoAudio;

  bool _gaplessPlayback = true;
  bool get gaplessPlayback => _gaplessPlayback;

  // ==================== PLAYBACK SETTINGS ====================
  // 0 to 12 seconds crossfade (0 = off)
  int _crossfadeSeconds = 0;
  int get crossfadeSeconds => _crossfadeSeconds;

  String _crossfadeStyle = 'smooth';
  String get crossfadeStyle => _crossfadeStyle;

  bool _crossfadeAutoFx = true;
  bool get crossfadeAutoFx => _crossfadeAutoFx;

  Set<String> _disabledAutoCrossfadeStyles = const {};
  Set<String> get disabledAutoCrossfadeStyles => _disabledAutoCrossfadeStyles;

  bool _autoplaySimilar = true;
  bool get autoplaySimilar => _autoplaySimilar;

  bool _autoHideDetails = true;
  bool get autoHideDetails => _autoHideDetails;

  // Sleep timer minutes: 0 means inactive
  int _sleepTimerMinutes = 0;
  int get sleepTimerMinutes => _sleepTimerMinutes;

  bool _sleepFadeOut = true;
  bool get sleepFadeOut => _sleepFadeOut;

  bool _pauseOnDisconnect = true;
  bool get pauseOnDisconnect => _pauseOnDisconnect;

  bool _resumeWhereLeftOff = true;
  bool get resumeWhereLeftOff => _resumeWhereLeftOff;

  // original | tanglish | hinglish
  String _lyricsDefaultScript = 'original';
  String get lyricsDefaultScript => _lyricsDefaultScript;

  // original | english | both
  String _lyricsDisplayMode = 'both';
  String get lyricsDisplayMode => _lyricsDisplayMode;

  static String _normalizeLyricsDisplayMode(String? raw) => switch (raw) {
    'original' => 'original',
    'english' => 'english',
    'both' => 'both',
    _ => 'both',
  };

  static String lyricsDisplayModeLabel(String mode) => switch (mode) {
    'original' => 'Original',
    'english' => 'Translation',
    _ => 'Both',
  };

  String _preferredLyricsProvider = 'auto';
  String get preferredLyricsProvider => _preferredLyricsProvider;

  static const _trackLyricsProvidersKey = 'zen_track_lyrics_providers_v1';
  final Map<String, String> _trackLyricsProviders = <String, String>{};

  static String _normTrackLyricsKey(String trackId) =>
      trackId.replaceFirst('yt-', '').trim();

  String? trackLyricsProvider(String trackId) {
    final key = _normTrackLyricsKey(trackId);
    if (key.isEmpty) return null;
    return _trackLyricsProviders[key];
  }

  String effectiveLyricsProviderForTrack(String trackId) =>
      trackLyricsProvider(trackId) ?? _preferredLyricsProvider;

  double _lyricsScale = 1.0;
  double get lyricsScale => _lyricsScale;

  // ==================== AESTHETICS SETTINGS ====================
  // red | crimson | rose | cyan | emerald | violet | amber
  String _accentColor = 'crimson';
  String get accentColor => _accentColor;

  bool _dynamicAlbumColors = true;
  bool get dynamicAlbumColors => _dynamicAlbumColors;

  static const _classicCardsKey = 'zen_classic_album_playlist_cards';
  bool _classicAlbumPlaylistCards = false;
  bool get classicAlbumPlaylistCards => _classicAlbumPlaylistCards;

  bool _fluidMeshBg = true;
  bool get fluidMeshBg => _fluidMeshBg;

  bool _fullBleedArtworkPlayer = false;
  bool get fullBleedArtworkPlayer => _fullBleedArtworkPlayer;

  // 'art_mesh' | 'color' | 'black'
  String _albumBackdropMode = 'color';
  String get albumBackdropMode => _albumBackdropMode;

  String _artistBackdropMode = 'color';
  String get artistBackdropMode => _artistBackdropMode;

  String _playlistBackdropMode = 'color';
  String get playlistBackdropMode => _playlistBackdropMode;

  /// Returns the shared mode when Album, Artist, and Playlist all match,
  /// or `null` when customized individually.
  String? get unifiedBackdropMode =>
      (_albumBackdropMode == _artistBackdropMode &&
          _artistBackdropMode == _playlistBackdropMode)
      ? _albumBackdropMode
      : null;

  bool _beatReactiveBleed = true;
  bool get beatReactiveBleed => _beatReactiveBleed;

  bool _reduceMotion = false;
  bool get reduceMotion => _reduceMotion;

  bool _dockSliderPill = false;
  bool get dockSliderPill => _dockSliderPill;

  // system | dark | light
  String _themeMode = 'dark';
  String get themeMode => _themeMode;

  bool _glassEffects = true;
  bool get glassEffects => _glassEffects;

  // ==================== GLASS & SURFACE STYLING ====================
  // 0.0 (solid matte) to 1.0 (ultra-fluid liquid glass)
  double _glassFluidity = 0.715;
  double get glassFluidity => _glassFluidity;

  // 'fluid' | 'frosted' | 'grey' | 'black' | 'custom'
  String _glassStyle = 'custom';
  String get glassStyle => _glassStyle;

  // 'default' | 'black' | 'grey' | 'crimson'
  String _glassBaseColor = 'default';
  String get glassBaseColor => _glassBaseColor;

  double _glassBlur = 28.0;
  double get glassBlur => _glassBlur;

  bool _glassSpecularRim = false;
  bool get glassSpecularRim => _glassSpecularRim;

  bool _hapticsEnabled = true;
  bool get hapticsEnabled => _hapticsEnabled;

  // ==================== NOTIFICATIONS ====================
  bool _emailNotifications = false;
  bool get emailNotifications => _emailNotifications;

  bool _weeklySummaryEmail = false;
  bool get weeklySummaryEmail => _weeklySummaryEmail;

  bool _newReleaseAlerts = true;
  bool get newReleaseAlerts => _newReleaseAlerts;

  bool _playlistUpdates = true;
  bool get playlistUpdates => _playlistUpdates;

  bool _notifyBlendUpdates = true;
  bool get notifyBlendUpdates => _notifyBlendUpdates;

  bool _notifyTogetherInvites = true;
  bool get notifyTogetherInvites => _notifyTogetherInvites;

  bool _notifyProductNews = false;
  bool get notifyProductNews => _notifyProductNews;

  bool _notifyUpdates = true;
  bool get notifyUpdates => _notifyUpdates;

  bool _notifyDiscovery = true;
  bool get notifyDiscovery => _notifyDiscovery;

  bool _notifyWeeklyDigest = true;
  bool get notifyWeeklyDigest => _notifyWeeklyDigest;

  bool _notifyDownloads = true;
  bool get notifyDownloads => _notifyDownloads;

  // ==================== PRIVACY & PERSONALIZATION ====================
  bool _personalizationEnabled = true;
  bool get personalizationEnabled => _personalizationEnabled;

  bool _listeningActivityOnProfile = true;
  bool get listeningActivityOnProfile => _listeningActivityOnProfile;

  bool _saveListeningHistory = true;
  bool get saveListeningHistory => _saveListeningHistory;

  bool _privateSession = false;
  bool get privateSession => _privateSession;

  // public | friends | private
  String _profileVisibility = 'public';
  String get profileVisibility => _profileVisibility;

  bool _showTopArtists = true;
  bool get showTopArtists => _showTopArtists;

  bool _shareAnonymousErrors = true;
  bool get shareAnonymousErrors => _shareAnonymousErrors;

  // ==================== DOWNLOADS & STORAGE ====================
  bool _downloadWifiOnly = false;
  bool get downloadWifiOnly => _downloadWifiOnly;

  double _maxCacheGb = 0.125; // 0.1 to 1.0 GB live streaming cache cap
  double get maxCacheGb => _maxCacheGb;

  // ==================== CONTENT & REGION ====================
  String _musicCountry = 'IN';
  String get musicCountry => _musicCountry;

  List<String> _preferredLanguages = ['ta', 'en', 'hi'];
  List<String> get preferredLanguages => List.unmodifiable(_preferredLanguages);

  // ==================== SOCIAL ====================
  // dj | collab
  String _defaultRoomMode = 'dj';
  String get defaultRoomMode => _defaultRoomMode;

  // everyone | friends
  String _whoCanInvite = 'everyone';
  String get whoCanInvite => _whoCanInvite;

  // Initialize from SharedPreferences and trigger background remote pull
  Future<void> initialize() async {
    if (_isInitialized) return;
    _prefs = await SharedPreferences.getInstance();

    // 1. Load local SharedPreferences immediately
    _audioQuality = _prefs.getString('zen_audio_quality') ?? 'high';
    _videoQuality = _prefs.getString('zen_video_quality') ?? '720p';
    _imageQuality = _prefs.getString('zen_image_quality') ?? 'medium';
    _wifiQuality = _prefs.getString('zen_wifi_quality') ?? 'lossless';
    _cellularQuality = _prefs.getString('zen_cellular_quality') ?? 'high';
    _downloadQuality = _prefs.getString('zen_download_quality') ?? 'lossless';
    _downloadAudioQuality = _prefs.getString('zen_download_audio_quality') ?? 'high';
    _downloadVideoQuality = _prefs.getString('zen_download_video_quality') ?? '720p';
    _downloadImageQuality = _prefs.getString('zen_download_image_quality') ?? 'medium';
    _normalizeVolume = _prefs.getBool('zen_normalize_volume') ?? false;
    _explicitFilter = _prefs.getBool('zen_explicit_filter') ?? false;
    _monoAudio = _prefs.getBool('zen_mono_audio') ?? false;
    _gaplessPlayback = _prefs.getBool('zen_gapless_playback') ?? true;
    AudioPlayer.setGlobalAudioQuality(_audioQuality);
    AudioPlayer.setGlobalVideoQuality(_videoQuality);

    _crossfadeSeconds = (_prefs.getInt('zen_crossfade_sec') ?? 0).clamp(0, 12);
    _crossfadeStyle = _prefs.getString('zen_crossfade_style') ?? _prefs.getString('crossfadeStyle') ?? 'smooth';
    _crossfadeAutoFx = _prefs.getBool('zen_crossfade_auto_fx') ?? true;
    final disabledList =
        _prefs.getStringList('zen_crossfade_disabled_auto_styles') ?? const [];
    _disabledAutoCrossfadeStyles = disabledList.toSet();
    _pushCrossfade();
    _autoplaySimilar = _prefs.getBool('zen_autoplay_similar') ?? true;
    _autoHideDetails = _prefs.getBool('zen_auto_hide_details') ?? true;
    _pauseOnDisconnect = _prefs.getBool('zen_pause_on_disconnect') ?? true;
    _sleepFadeOut = _prefs.getBool('zen_sleep_fade_out') ?? true;
    _resumeWhereLeftOff = _prefs.getBool('zen_resume_where_left_off') ?? true;
    _lyricsDefaultScript = _prefs.getString('zen_lyrics_script') ?? 'original';
    _lyricsDisplayMode = _normalizeLyricsDisplayMode(
      _prefs.getString('zen_lyrics_display_mode'),
    );
    _preferredLyricsProvider = _prefs.getString('zen_lyrics_provider') ?? 'auto';
    _trackLyricsProviders.clear();
    final rawTrackProviders = _prefs.getString(_trackLyricsProvidersKey);
    if (rawTrackProviders != null && rawTrackProviders.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTrackProviders);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final k = entry.key.toString().trim();
            final v = entry.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty && v != 'auto') {
              _trackLyricsProviders[k] = v;
            }
          }
        }
      } catch (_) {}
    }
    _lyricsScale = _prefs.getDouble('zen_lyrics_scale') ?? 1.0;

    _accentColor = _prefs.getString('zen_accent_color') ?? 'crimson';
    _dynamicAlbumColors = _prefs.getBool('zen_dynamic_album_colors') ?? true;
    _classicAlbumPlaylistCards = _prefs.getBool(_classicCardsKey) ?? false;
    _fluidMeshBg = _prefs.getBool('zen_fluid_mesh_bg') ?? true;
    _fullBleedArtworkPlayer = _prefs.getBool('zen_full_bleed_artwork_player') ?? false;
    _albumBackdropMode = _normalizeBackdropMode(
      _prefs.getString('zen_album_backdrop_mode'),
    );
    _artistBackdropMode = _normalizeBackdropMode(
      _prefs.getString('zen_artist_backdrop_mode'),
    );
    _playlistBackdropMode = _normalizeBackdropMode(
      _prefs.getString('zen_playlist_backdrop_mode'),
    );
    _beatReactiveBleed = _prefs.getBool('zen_beat_reactive_bleed') ?? true;
    _reduceMotion = _prefs.getBool('zen_reduce_motion') ?? false;
    _dockSliderPill = _prefs.getBool('zen_dock_slider_pill') ?? false;
    _themeMode = _prefs.getString('zen_theme_mode') ?? 'dark';
    _glassEffects = _prefs.getBool('zen_glass_effects') ?? true;
    _glassFluidity = _prefs.getDouble('zen_glass_fluidity') ?? 0.715;
    _glassStyle = _prefs.getString('zen_glass_style') ?? 'custom';
    _glassBaseColor = _prefs.getString('zen_glass_base_color') ?? 'default';
    _glassBlur = _prefs.getDouble('zen_glass_blur') ?? 28.0;
    _glassSpecularRim = _prefs.getBool('zen_glass_specular_rim') ?? false;
    _hapticsEnabled = _prefs.getBool('zen_haptics_enabled') ?? true;

    _emailNotifications = _prefs.getBool('zen_email_notif') ?? false;
    _weeklySummaryEmail = _prefs.getBool('zen_weekly_summary') ?? false;
    _newReleaseAlerts = _prefs.getBool('zen_new_releases') ?? true;
    _playlistUpdates = _prefs.getBool('zen_playlist_updates') ?? true;
    _notifyBlendUpdates = _prefs.getBool('zen_notify_blend') ?? true;
    _notifyTogetherInvites = _prefs.getBool('zen_notify_together') ?? true;
    _notifyProductNews = _prefs.getBool('zen_notify_product') ?? false;
    _notifyUpdates = _prefs.getBool('zen_notify_updates') ?? true;
    _notifyDiscovery = _prefs.getBool('zen_notify_discovery') ?? true;
    _notifyWeeklyDigest = _prefs.getBool('zen_notify_weekly_digest') ?? true;
    _notifyDownloads = _prefs.getBool('zen_notify_downloads') ?? true;

    _personalizationEnabled = _prefs.getBool('zen_personalization') ?? true;
    _listeningActivityOnProfile = _prefs.getBool('zen_listening_activity') ?? true;
    _saveListeningHistory = _prefs.getBool('zen_save_history') ?? true;
    _privateSession = false; // Never persists private session across restarts
    _profileVisibility = _prefs.getString('zen_profile_visibility') ?? 'public';
    _showTopArtists = _prefs.getBool('zen_show_top_artists') ?? true;
    _shareAnonymousErrors = _prefs.getBool('zen_share_errors') ?? true;

    _downloadWifiOnly = _prefs.getBool('zen_download_wifi_only') ?? false;
    _maxCacheGb = _prefs.getDouble('zen_max_cache_gb') ?? 0.125;
    const MethodChannel('zenify/audio').invokeMethod('setMaxCacheSize', {
      'bytes': (_maxCacheGb * 1024 * 1024 * 1024).round(),
    }).catchError((_) {});

    _musicCountry = _prefs.getString('zen_music_country') ?? 'IN';
    _preferredLanguages = _prefs.getStringList('zen_preferred_langs') ?? ['ta', 'en', 'hi'];

    _defaultRoomMode = _prefs.getString('zen_default_room_mode') ?? 'dj';
    _whoCanInvite = _prefs.getString('zen_who_can_invite') ?? 'everyone';

    final rawTimestamps = _prefs.getString('zen_sync_timestamps');
    if (rawTimestamps != null) {
      try {
        final decoded = jsonDecode(rawTimestamps) as Map<String, dynamic>;
        decoded.forEach((k, v) => _syncTimestamps[k] = v.toString());
      } catch (_) {}
    }

    _isInitialized = true;
    AudioPlayer.setGlobalAudioQuality(_audioQuality);
    notifyListeners();

    // 2. Fetch server settings in background and reconcile
    unawaited(fetchServerSettings());
  }

  // Fetch settings from server and apply per-key timestamp conflict resolution
  Future<void> fetchServerSettings() async {
    final token = await AuthService.instance.getAccessToken();
    if (token == null) return;

    try {
      final res = await http.get(
        Uri.parse('${ApiService.baseUrl}/api/me/settings'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final s = json['settings'] as Map<String, dynamic>? ?? {};
        final serverTimestamps = json['syncTimestamps'] as Map<String, dynamic>? ?? {};

        bool changed = false;

        void applyIfNewer(String key, dynamic serverVal, Function() updater) {
          if (serverVal == null) return;
          final serverTimeStr = serverTimestamps[key]?.toString();
          final localTimeStr = _syncTimestamps[key];

          if (serverTimeStr != null && localTimeStr != null) {
            final serverTime = DateTime.tryParse(serverTimeStr)?.millisecondsSinceEpoch ?? 0;
            final localTime = DateTime.tryParse(localTimeStr)?.millisecondsSinceEpoch ?? 0;
            if (serverTime < localTime) return; // Local change is newer
          }

          updater();
          if (serverTimeStr != null) _syncTimestamps[key] = serverTimeStr;
          changed = true;
        }

        applyIfNewer('audioQuality', s['audioQuality'], () {
          final quality = s['audioQuality']?.toString();
          if (const ['ultra_low', 'low', 'medium', 'high', 'lossless'].contains(quality)) {
            _wifiQuality = quality!;
          }
          _prefs.setString('zen_wifi_quality', _wifiQuality);
        });

        applyIfNewer('cellularQuality', s['cellularQuality'], () {
          _cellularQuality = s['cellularQuality']?.toString() ?? 'high';
          _prefs.setString('zen_cellular_quality', _cellularQuality);
        });

        applyIfNewer('downloadQuality', s['downloadQuality'], () {
          _downloadQuality = s['downloadQuality']?.toString() ?? 'lossless';
          _prefs.setString('zen_download_quality', _downloadQuality);
        });

        applyIfNewer('normalizeVolume', s['normalizeVolume'], () {
          _normalizeVolume = s['normalizeVolume'] == true;
          _prefs.setBool('zen_normalize_volume', _normalizeVolume);
        });

        applyIfNewer('explicitFilter', s['explicitFilter'], () {
          _explicitFilter = s['explicitFilter'] == true;
          _prefs.setBool('zen_explicit_filter', _explicitFilter);
        });

        applyIfNewer('gaplessPlayback', s['gaplessPlayback'], () {
          _gaplessPlayback = s['gaplessPlayback'] != false;
          _prefs.setBool('zen_gapless_playback', _gaplessPlayback);
        });

        applyIfNewer('autoplay', s['autoplay'], () {
          _autoplaySimilar = s['autoplay'] != false;
          _prefs.setBool('zen_autoplay_similar', _autoplaySimilar);
        });

        applyIfNewer('autoHideDetails', s['autoHideDetails'], () {
          _autoHideDetails = s['autoHideDetails'] != false;
          _prefs.setBool('zen_auto_hide_details', _autoHideDetails);
        });

        applyIfNewer('lyricsDefaultScript', s['lyricsDefaultScript'], () {
          _lyricsDefaultScript = s['lyricsDefaultScript']?.toString() ?? 'original';
          _prefs.setString('zen_lyrics_script', _lyricsDefaultScript);
        });

        applyIfNewer('lyricsDisplayMode', s['lyricsDisplayMode'], () {
          _lyricsDisplayMode = _normalizeLyricsDisplayMode(
            s['lyricsDisplayMode']?.toString(),
          );
          _prefs.setString('zen_lyrics_display_mode', _lyricsDisplayMode);
        });

        applyIfNewer('preferredLyricsProvider', s['preferredLyricsProvider'], () {
          final p = s['preferredLyricsProvider']?.toString();
          if (p != null && p.isNotEmpty) {
            _preferredLyricsProvider = p;
            _prefs.setString('zen_lyrics_provider', p);
          }
        });

        applyIfNewer('saveListeningHistory', s['saveListeningHistory'], () {
          _saveListeningHistory = s['saveListeningHistory'] != false;
          _prefs.setBool('zen_save_history', _saveListeningHistory);
        });

        applyIfNewer('listeningActivity', s['listeningActivity'], () {
          _listeningActivityOnProfile = s['listeningActivity'] != false;
          _prefs.setBool('zen_listening_activity', _listeningActivityOnProfile);
        });

        applyIfNewer('profileVisibility', s['profileVisibility'], () {
          _profileVisibility = s['profileVisibility']?.toString() ?? 'public';
          _prefs.setString('zen_profile_visibility', _profileVisibility);
        });

        applyIfNewer('showTopArtists', s['showTopArtists'], () {
          _showTopArtists = s['showTopArtists'] != false;
          _prefs.setBool('zen_show_top_artists', _showTopArtists);
        });

        applyIfNewer('defaultRoomMode', s['defaultRoomMode'], () {
          _defaultRoomMode = s['defaultRoomMode']?.toString() ?? 'dj';
          _prefs.setString('zen_default_room_mode', _defaultRoomMode);
        });

        applyIfNewer('whoCanInvite', s['whoCanInvite'], () {
          _whoCanInvite = s['whoCanInvite']?.toString() ?? 'everyone';
          _prefs.setString('zen_who_can_invite', _whoCanInvite);
        });

        applyIfNewer('selectedCountryCode', s['selectedCountryCode'], () {
          _musicCountry = s['selectedCountryCode']?.toString() ?? 'IN';
          _prefs.setString('zen_music_country', _musicCountry);
        });

        if (s['languages'] is List) {
          applyIfNewer('languages', s['languages'], () {
            _preferredLanguages = List<String>.from(s['languages']);
            _prefs.setStringList('zen_preferred_langs', _preferredLanguages);
          });
        }

        applyIfNewer('streamAudioQuality', s['streamAudioQuality'], () {
          final q = s['streamAudioQuality']?.toString();
          if (q != null && q.isNotEmpty) {
            _audioQuality = q;
            _prefs.setString('zen_audio_quality', q);
            AudioPlayer.setGlobalAudioQuality(q);
          }
        });

        applyIfNewer('videoQuality', s['videoQuality'], () {
          final q = s['videoQuality']?.toString();
          if (q != null && q.isNotEmpty) {
            _videoQuality = q;
            _prefs.setString('zen_video_quality', q);
            AudioPlayer.setGlobalVideoQuality(q);
          }
        });

        applyIfNewer('imageQuality', s['imageQuality'], () {
          final q = s['imageQuality']?.toString();
          if (q != null && q.isNotEmpty) {
            _imageQuality = q;
            _prefs.setString('zen_image_quality', q);
          }
        });

        applyIfNewer('downloadAudioQuality', s['downloadAudioQuality'], () {
          final q = s['downloadAudioQuality']?.toString();
          if (q != null && q.isNotEmpty) {
            _downloadAudioQuality = q;
            _prefs.setString('zen_download_audio_quality', q);
          }
        });

        applyIfNewer('downloadVideoQuality', s['downloadVideoQuality'], () {
          final q = s['downloadVideoQuality']?.toString();
          if (q != null && q.isNotEmpty) {
            _downloadVideoQuality = q;
            _prefs.setString('zen_download_video_quality', q);
          }
        });

        applyIfNewer('downloadImageQuality', s['downloadImageQuality'], () {
          final q = s['downloadImageQuality']?.toString();
          if (q != null && q.isNotEmpty) {
            _downloadImageQuality = q;
            _prefs.setString('zen_download_image_quality', q);
          }
        });

        applyIfNewer('monoAudio', s['monoAudio'], () {
          _monoAudio = s['monoAudio'] == true;
          _prefs.setBool('zen_mono_audio', _monoAudio);
          ZenPlayer.instance.setMono(_monoAudio);
        });

        if (s['crossfadeSeconds'] != null) {
          applyIfNewer('crossfadeSeconds', s['crossfadeSeconds'], () {
            final sec = (s['crossfadeSeconds'] as num).toInt().clamp(0, 12);
            _crossfadeSeconds = sec;
            _prefs.setInt('zen_crossfade_sec', sec);
            _pushCrossfade();
          });
        } else if (s['crossfade'] == false) {
          applyIfNewer('crossfade', s['crossfade'], () {
            _crossfadeSeconds = 0;
            _prefs.setInt('zen_crossfade_sec', 0);
            _pushCrossfade();
          });
        }

        applyIfNewer('crossfadeStyle', s['crossfadeStyle'], () {
          final style = s['crossfadeStyle']?.toString();
          if (style != null && style.isNotEmpty) {
            _crossfadeStyle = style;
            _prefs.setString('zen_crossfade_style', style);
            _prefs.setString('crossfadeStyle', style);
            _pushCrossfade();
          }
        });

        applyIfNewer('crossfadeAutoFx', s['crossfadeAutoFx'], () {
          _crossfadeAutoFx = s['crossfadeAutoFx'] != false;
          _prefs.setBool('zen_crossfade_auto_fx', _crossfadeAutoFx);
        });

        if (s['disabledAutoCrossfadeStyles'] is List) {
          applyIfNewer('disabledAutoCrossfadeStyles', s['disabledAutoCrossfadeStyles'], () {
            final list = List<String>.from(s['disabledAutoCrossfadeStyles']);
            _disabledAutoCrossfadeStyles = Set.unmodifiable(list);
            _prefs.setStringList('zen_crossfade_disabled_auto_styles', list);
          });
        }

        applyIfNewer('accentColor', s['accentColor'], () {
          final c = s['accentColor']?.toString();
          if (c != null && c.isNotEmpty) {
            _accentColor = c;
            _prefs.setString('zen_accent_color', c);
          }
        });

        applyIfNewer('dynamicAlbumColors', s['dynamicAlbumColors'], () {
          _dynamicAlbumColors = s['dynamicAlbumColors'] != false;
          _prefs.setBool('zen_dynamic_album_colors', _dynamicAlbumColors);
        });

        applyIfNewer('classicAlbumPlaylistCards', s['classicAlbumPlaylistCards'], () {
          _classicAlbumPlaylistCards = s['classicAlbumPlaylistCards'] == true;
          _prefs.setBool(_classicCardsKey, _classicAlbumPlaylistCards);
        });

        applyIfNewer('fluidMeshBg', s['fluidMeshBg'], () {
          _fluidMeshBg = s['fluidMeshBg'] != false;
          _prefs.setBool('zen_fluid_mesh_bg', _fluidMeshBg);
        });

        applyIfNewer('fullBleedArtworkPlayer', s['fullBleedArtworkPlayer'], () {
          _fullBleedArtworkPlayer = s['fullBleedArtworkPlayer'] != false;
          _prefs.setBool('zen_full_bleed_artwork_player', _fullBleedArtworkPlayer);
        });

        applyIfNewer('albumBackdropMode', s['albumBackdropMode'], () {
          _albumBackdropMode = _normalizeBackdropMode(s['albumBackdropMode']?.toString());
          _prefs.setString('zen_album_backdrop_mode', _albumBackdropMode);
        });

        applyIfNewer('artistBackdropMode', s['artistBackdropMode'], () {
          _artistBackdropMode = _normalizeBackdropMode(s['artistBackdropMode']?.toString());
          _prefs.setString('zen_artist_backdrop_mode', _artistBackdropMode);
        });

        applyIfNewer('playlistBackdropMode', s['playlistBackdropMode'], () {
          _playlistBackdropMode = _normalizeBackdropMode(s['playlistBackdropMode']?.toString());
          _prefs.setString('zen_playlist_backdrop_mode', _playlistBackdropMode);
        });

        applyIfNewer('beatReactiveBleed', s['beatReactiveBleed'], () {
          _beatReactiveBleed = s['beatReactiveBleed'] != false;
          _prefs.setBool('zen_beat_reactive_bleed', _beatReactiveBleed);
        });

        applyIfNewer('reduceMotion', s['reduceMotion'], () {
          _reduceMotion = s['reduceMotion'] == true;
          _prefs.setBool('zen_reduce_motion', _reduceMotion);
        });

        applyIfNewer('dockSliderPill', s['dockSliderPill'], () {
          _dockSliderPill = s['dockSliderPill'] == true;
          _prefs.setBool('zen_dock_slider_pill', _dockSliderPill);
        });

        applyIfNewer('themeMode', s['themeMode'], () {
          final m = s['themeMode']?.toString();
          if (m != null && m.isNotEmpty) {
            _themeMode = m;
            _prefs.setString('zen_theme_mode', m);
          }
        });

        applyIfNewer('glassEffects', s['glassEffects'], () {
          _glassEffects = s['glassEffects'] != false;
          _prefs.setBool('zen_glass_effects', _glassEffects);
        });

        applyIfNewer('glassFluidity', s['glassFluidity'], () {
          if (s['glassFluidity'] is num) {
            _glassFluidity = (s['glassFluidity'] as num).toDouble().clamp(0.0, 1.0);
            _prefs.setDouble('zen_glass_fluidity', _glassFluidity);
          }
        });

        applyIfNewer('glassStyle', s['glassStyle'], () {
          final st = s['glassStyle']?.toString();
          if (st != null && st.isNotEmpty) {
            _glassStyle = st;
            _prefs.setString('zen_glass_style', st);
          }
        });

        applyIfNewer('glassBaseColor', s['glassBaseColor'], () {
          final bc = s['glassBaseColor']?.toString();
          if (bc != null && bc.isNotEmpty) {
            _glassBaseColor = bc;
            _prefs.setString('zen_glass_base_color', bc);
          }
        });

        applyIfNewer('glassBlur', s['glassBlur'], () {
          if (s['glassBlur'] is num) {
            _glassBlur = (s['glassBlur'] as num).toDouble().clamp(0.0, 28.0);
            _prefs.setDouble('zen_glass_blur', _glassBlur);
          }
        });

        applyIfNewer('glassSpecularRim', s['glassSpecularRim'], () {
          _glassSpecularRim = s['glassSpecularRim'] == true;
          _prefs.setBool('zen_glass_specular_rim', _glassSpecularRim);
        });

        applyIfNewer('hapticsEnabled', s['hapticsEnabled'], () {
          _hapticsEnabled = s['hapticsEnabled'] != false;
          _prefs.setBool('zen_haptics_enabled', _hapticsEnabled);
        });

        if (onExternalSettingsLoaded != null) {
          final external = <String, dynamic>{};
          for (final key in const [
            'liquidGlassConfig',
            'dockForegroundId',
            'miniPlayerForegroundId',
            'headerForegroundId',
            'dropdownForegroundId',
            'dropdownTintId',
            'dropdownMaterialId',
            'menuPresentation',
            'musicDockAccent',
          ]) {
            if (s[key] != null) {
              applyIfNewer(key, s[key], () {
                external[key] = s[key];
              });
            }
          }
          if (external.isNotEmpty) {
            onExternalSettingsLoaded!(external);
          }
        }

        if (changed) {
          _prefs.setString('zen_sync_timestamps', jsonEncode(_syncTimestamps));
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  // ==================== SETTERS WITH OPTIMISTIC SYNC ====================

  void setAudioQuality(String q) {
    if (_audioQuality == q) return;
    _audioQuality = q;
    _prefs.setString('zen_audio_quality', q);
    StreamResolverService.instance.clearCache();
    AudioPlayer.setGlobalAudioQuality(q);
    _recordChange('streamAudioQuality', q);
    notifyListeners();
  }

  void setVideoQuality(String q) {
    if (_videoQuality == q) return;
    _videoQuality = q;
    _prefs.setString('zen_video_quality', q);
    StreamResolverService.instance.clearCache();
    AudioPlayer.setGlobalVideoQuality(q);
    _recordChange('videoQuality', q);
    notifyListeners();
  }

  void setImageQuality(String q) {
    if (_imageQuality == q) return;
    _imageQuality = q;
    _prefs.setString('zen_image_quality', q);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    DefaultCacheManager().emptyCache();
    PaintingBinding.instance.imageCache.maximumSizeBytes = switch (q) {
      'high' => 24 * 1024 * 1024,
      'low' => 8 * 1024 * 1024,
      _ => 12 * 1024 * 1024,
    };
    _recordChange('imageQuality', q);
    notifyListeners();
  }

  void setWifiQuality(String q) {
    if (_wifiQuality == q) return;
    _wifiQuality = q;
    _prefs.setString('zen_wifi_quality', q);
    _recordChange('audioQuality', q);
    notifyListeners();
  }

  void setCellularQuality(String q) {
    if (_cellularQuality == q) return;
    _cellularQuality = q;
    _prefs.setString('zen_cellular_quality', q);
    _recordChange('cellularQuality', q);
    notifyListeners();
  }

  void setDownloadQuality(String q) {
    if (_downloadQuality == q) return;
    _downloadQuality = q;
    _prefs.setString('zen_download_quality', q);
    _recordChange('downloadQuality', q);
    notifyListeners();
  }

  void setDownloadAudioQuality(String q) {
    if (_downloadAudioQuality == q) return;
    _downloadAudioQuality = q;
    _prefs.setString('zen_download_audio_quality', q);
    _recordChange('downloadAudioQuality', q);
    notifyListeners();
  }

  void setDownloadVideoQuality(String q) {
    if (_downloadVideoQuality == q) return;
    _downloadVideoQuality = q;
    _prefs.setString('zen_download_video_quality', q);
    _recordChange('downloadVideoQuality', q);
    notifyListeners();
  }

  void setDownloadImageQuality(String q) {
    if (_downloadImageQuality == q) return;
    _downloadImageQuality = q;
    _prefs.setString('zen_download_image_quality', q);
    _recordChange('downloadImageQuality', q);
    notifyListeners();
  }

  void setNormalizeVolume(bool val) {
    if (_normalizeVolume == val) return;
    _normalizeVolume = val;
    _prefs.setBool('zen_normalize_volume', val);
    _recordChange('normalizeVolume', val);
    ZenPlayer.instance.setNormalizeVolume(val);
    notifyListeners();
  }

  void setExplicitFilter(bool val) {
    if (_explicitFilter == val) return;
    _explicitFilter = val;
    _prefs.setBool('zen_explicit_filter', val);
    _recordChange('explicitFilter', val);
    notifyListeners();
  }

  void setMonoAudio(bool val) {
    if (_monoAudio == val) return;
    _monoAudio = val;
    _prefs.setBool('zen_mono_audio', val);
    _recordChange('monoAudio', val);
    ZenPlayer.instance.setMono(val);
    notifyListeners();
  }

  void setGaplessPlayback(bool val) {
    if (_gaplessPlayback == val) return;
    _gaplessPlayback = val;
    _prefs.setBool('zen_gapless_playback', val);
    _recordChange('gaplessPlayback', val);
    notifyListeners();
  }

  void setCrossfadeSeconds(int sec) {
    sec = sec.clamp(0, 12);
    if (_crossfadeSeconds == sec) return;
    _crossfadeSeconds = sec;
    _prefs.setInt('zen_crossfade_sec', sec);
    _recordChange('crossfade', sec > 0);
    _recordChange('crossfadeSeconds', sec);
    _pushCrossfade();
    notifyListeners();
  }

  Future<void> setCrossfadeStyle(String id) async {
    if (_crossfadeStyle == id) return;
    _crossfadeStyle = id;
    notifyListeners();
    _prefs.setString('zen_crossfade_style', id);
    _prefs.setString('crossfadeStyle', id);
    _recordChange('crossfadeStyle', id);
    _pushCrossfade();
  }

  void setCrossfadeAutoFx(bool val) {
    if (_crossfadeAutoFx == val) return;
    _crossfadeAutoFx = val;
    _prefs.setBool('zen_crossfade_auto_fx', val);
    _recordChange('crossfadeAutoFx', val);
    notifyListeners();
  }

  void toggleAutoCrossfadeStyle(String id) {
    final next = Set<String>.from(_disabledAutoCrossfadeStyles);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    _disabledAutoCrossfadeStyles = Set.unmodifiable(next);
    final list = next.toList();
    _prefs.setStringList('zen_crossfade_disabled_auto_styles', list);
    _recordChange('disabledAutoCrossfadeStyles', list);
    notifyListeners();
  }

  void resetAutoCrossfadeStyles() {
    if (_disabledAutoCrossfadeStyles.isEmpty) return;
    _disabledAutoCrossfadeStyles = const {};
    _prefs.remove('zen_crossfade_disabled_auto_styles');
    _recordChange('disabledAutoCrossfadeStyles', const <String>[]);
    notifyListeners();
  }

  void _pushCrossfade() => AudioPlayer.setGlobalCrossfade(crossfadeSeconds * 1000, _crossfadeStyle);

  void setAutoplaySimilar(bool val) {
    if (_autoplaySimilar == val) return;
    _autoplaySimilar = val;
    _prefs.setBool('zen_autoplay_similar', val);
    _recordChange('autoplay', val);
    notifyListeners();
  }

  void setAutoHideDetails(bool val) {
    if (_autoHideDetails == val) return;
    _autoHideDetails = val;
    _prefs.setBool('zen_auto_hide_details', val);
    _recordChange('autoHideDetails', val);
    notifyListeners();
  }

  void setSleepTimer(int minutes) {
    _sleepTimerMinutes = minutes;
    notifyListeners();
  }

  void setSleepFadeOut(bool val) {
    if (_sleepFadeOut == val) return;
    _sleepFadeOut = val;
    _prefs.setBool('zen_sleep_fade_out', val);
    notifyListeners();
  }

  void setPauseOnDisconnect(bool val) {
    if (_pauseOnDisconnect == val) return;
    _pauseOnDisconnect = val;
    _prefs.setBool('zen_pause_on_disconnect', val);
    notifyListeners();
  }

  void setResumeWhereLeftOff(bool val) {
    if (_resumeWhereLeftOff == val) return;
    _resumeWhereLeftOff = val;
    _prefs.setBool('zen_resume_where_left_off', val);
    notifyListeners();
  }

  void setPreferredLyricsProvider(String id) {
    if (_preferredLyricsProvider == id) return;
    _preferredLyricsProvider = id;
    _prefs.setString('zen_lyrics_provider', id);
    _recordChange('preferredLyricsProvider', id);
    notifyListeners();
  }

  void setTrackLyricsProvider(String trackId, String id) {
    final key = _normTrackLyricsKey(trackId);
    if (key.isEmpty) return;
    if (id == 'auto') {
      if (!_trackLyricsProviders.containsKey(key)) return;
      _trackLyricsProviders.remove(key);
    } else {
      if (_trackLyricsProviders[key] == id) return;
      _trackLyricsProviders[key] = id;
    }
    _prefs.setString(_trackLyricsProvidersKey, jsonEncode(_trackLyricsProviders));
    notifyListeners();
  }

  void setLyricsDefaultScript(String s) {
    if (_lyricsDefaultScript == s) return;
    _lyricsDefaultScript = s;
    _prefs.setString('zen_lyrics_script', s);
    _recordChange('lyricsDefaultScript', s);
    notifyListeners();
  }

  void setLyricsDisplayMode(String mode) {
    final normalized = _normalizeLyricsDisplayMode(mode);
    if (_lyricsDisplayMode == normalized) return;
    _lyricsDisplayMode = normalized;
    _prefs.setString('zen_lyrics_display_mode', normalized);
    _recordChange('lyricsDisplayMode', normalized);
    notifyListeners();
  }

  void setLyricsScale(double scale) {
    if (_lyricsScale == scale) return;
    _lyricsScale = scale;
    _prefs.setDouble('zen_lyrics_scale', scale);
    notifyListeners();
  }

  void setAccentColor(String color) {
    if (_accentColor == color) return;
    _accentColor = color;
    _prefs.setString('zen_accent_color', color);
    _recordChange('accentColor', color);
    notifyListeners();
  }

  void setDynamicAlbumColors(bool val) {
    if (_dynamicAlbumColors == val) return;
    _dynamicAlbumColors = val;
    _prefs.setBool('zen_dynamic_album_colors', val);
    _recordChange('dynamicAlbumColors', val);
    notifyListeners();
  }

  void setClassicAlbumPlaylistCards(bool enabled) {
    if (_classicAlbumPlaylistCards == enabled) return;
    _classicAlbumPlaylistCards = enabled;
    _prefs.setBool(_classicCardsKey, enabled);
    _recordChange('classicAlbumPlaylistCards', enabled);
    notifyListeners();
  }

  void setFluidMeshBg(bool val) {
    if (_fluidMeshBg == val) return;
    _fluidMeshBg = val;
    _prefs.setBool('zen_fluid_mesh_bg', val);
    _recordChange('fluidMeshBg', val);
    notifyListeners();
  }

  void setFullBleedArtworkPlayer(bool val) {
    if (_fullBleedArtworkPlayer == val) return;
    _fullBleedArtworkPlayer = val;
    _prefs.setBool('zen_full_bleed_artwork_player', val);
    _recordChange('fullBleedArtworkPlayer', val);
    notifyListeners();
  }

  static String _normalizeBackdropMode(String? raw) {
    switch (raw) {
      case 'color':
      case 'black':
      case 'art_mesh':
        return raw!;
      default:
        return 'color';
    }
  }

  void setAlbumBackdropMode(String mode) {
    final next = _normalizeBackdropMode(mode);
    if (_albumBackdropMode == next) return;
    _albumBackdropMode = next;
    _prefs.setString('zen_album_backdrop_mode', next);
    _recordChange('albumBackdropMode', next);
    notifyListeners();
  }

  void setArtistBackdropMode(String mode) {
    final next = _normalizeBackdropMode(mode);
    if (_artistBackdropMode == next) return;
    _artistBackdropMode = next;
    _prefs.setString('zen_artist_backdrop_mode', next);
    _recordChange('artistBackdropMode', next);
    notifyListeners();
  }

  void setPlaylistBackdropMode(String mode) {
    final next = _normalizeBackdropMode(mode);
    if (_playlistBackdropMode == next) return;
    _playlistBackdropMode = next;
    _prefs.setString('zen_playlist_backdrop_mode', next);
    _recordChange('playlistBackdropMode', next);
    notifyListeners();
  }

  void setAllBackdropModes(String mode) {
    final next = _normalizeBackdropMode(mode);
    if (_albumBackdropMode == next &&
        _artistBackdropMode == next &&
        _playlistBackdropMode == next) {
      return;
    }
    _albumBackdropMode = next;
    _artistBackdropMode = next;
    _playlistBackdropMode = next;
    _prefs.setString('zen_album_backdrop_mode', next);
    _prefs.setString('zen_artist_backdrop_mode', next);
    _prefs.setString('zen_playlist_backdrop_mode', next);
    _recordChange('albumBackdropMode', next);
    _recordChange('artistBackdropMode', next);
    _recordChange('playlistBackdropMode', next);
    notifyListeners();
  }

  void setBeatReactiveBleed(bool val) {
    if (_beatReactiveBleed == val) return;
    _beatReactiveBleed = val;
    _prefs.setBool('zen_beat_reactive_bleed', val);
    _recordChange('beatReactiveBleed', val);
    notifyListeners();
  }

  void setReduceMotion(bool val) {
    if (_reduceMotion == val) return;
    _reduceMotion = val;
    _prefs.setBool('zen_reduce_motion', val);
    _recordChange('reduceMotion', val);
    notifyListeners();
  }

  void setDockSliderPill(bool val) {
    if (_dockSliderPill == val) return;
    _dockSliderPill = val;
    _prefs.setBool('zen_dock_slider_pill', val);
    _recordChange('dockSliderPill', val);
    notifyListeners();
  }

  void setThemeMode(String mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _prefs.setString('zen_theme_mode', mode);
    _recordChange('themeMode', mode);
    notifyListeners();
  }

  void setGlassEffects(bool val) {
    if (_glassEffects == val) return;
    _glassEffects = val;
    _prefs.setBool('zen_glass_effects', val);
    _recordChange('glassEffects', val);
    if (!val) {
      _glassFluidity = 0.0;
      _prefs.setDouble('zen_glass_fluidity', 0.0);
      _recordChange('glassFluidity', 0.0);
    }
    notifyListeners();
  }

  void setGlassFluidity(double val) {
    final clamped = val.clamp(0.0, 1.0);
    if ((_glassFluidity - clamped).abs() < 0.001) return;
    _glassFluidity = clamped;
    _prefs.setDouble('zen_glass_fluidity', _glassFluidity);
    if (_glassFluidity >= 0.95 && _glassBaseColor == 'default') {
      _glassStyle = 'fluid';
    } else if (_glassFluidity <= 0.05 && _glassBaseColor == 'black') {
      _glassStyle = 'black';
    } else if (_glassFluidity <= 0.05 && _glassBaseColor == 'grey') {
      _glassStyle = 'grey';
    } else if (_glassFluidity >= 0.40 && _glassFluidity <= 0.65) {
      _glassStyle = 'frosted';
    } else {
      _glassStyle = 'custom';
    }
    _prefs.setString('zen_glass_style', _glassStyle);
    _recordChange('glassFluidity', _glassFluidity);
    _recordChange('glassStyle', _glassStyle);
    notifyListeners();
  }

  void setGlassStyle(String style) {
    _glassStyle = style;
    _prefs.setString('zen_glass_style', _glassStyle);
    if (style == 'fluid') {
      _glassFluidity = 1.0;
      _glassBaseColor = 'default';
      _glassBlur = 5.0;
      _glassSpecularRim = true;
    } else if (style == 'frosted') {
      _glassFluidity = 0.50;
      _glassBaseColor = 'default';
      _glassBlur = 12.0;
      _glassSpecularRim = true;
    } else if (style == 'grey') {
      _glassFluidity = 0.0;
      _glassBaseColor = 'grey';
      _glassBlur = 0.0;
      _glassSpecularRim = false;
    } else if (style == 'black') {
      _glassFluidity = 0.0;
      _glassBaseColor = 'black';
      _glassBlur = 0.0;
      _glassSpecularRim = false;
    }
    _prefs.setDouble('zen_glass_fluidity', _glassFluidity);
    _prefs.setString('zen_glass_base_color', _glassBaseColor);
    _prefs.setDouble('zen_glass_blur', _glassBlur);
    _prefs.setBool('zen_glass_specular_rim', _glassSpecularRim);
    _recordChange('glassStyle', _glassStyle);
    _recordChange('glassFluidity', _glassFluidity);
    _recordChange('glassBaseColor', _glassBaseColor);
    _recordChange('glassBlur', _glassBlur);
    _recordChange('glassSpecularRim', _glassSpecularRim);
    notifyListeners();
  }

  void setGlassBaseColor(String color) {
    if (_glassBaseColor == color) return;
    _glassBaseColor = color;
    _prefs.setString('zen_glass_base_color', color);
    _recordChange('glassBaseColor', color);
    notifyListeners();
  }

  void setGlassBlur(double val) {
    final clamped = val.clamp(0.0, 28.0);
    if ((_glassBlur - clamped).abs() < 0.1) return;
    _glassBlur = clamped;
    _prefs.setDouble('zen_glass_blur', _glassBlur);
    _recordChange('glassBlur', _glassBlur);
    notifyListeners();
  }

  void setGlassSpecularRim(bool val) {
    if (_glassSpecularRim == val) return;
    _glassSpecularRim = val;
    _prefs.setBool('zen_glass_specular_rim', val);
    _recordChange('glassSpecularRim', val);
    notifyListeners();
  }

  void resetGlassToDefault() {
    _glassStyle = 'custom';
    _glassFluidity = 0.715;
    _glassBaseColor = 'default';
    _glassBlur = 28.0;
    _glassSpecularRim = false;
    _prefs.setString('zen_glass_style', _glassStyle);
    _prefs.setDouble('zen_glass_fluidity', _glassFluidity);
    _prefs.setString('zen_glass_base_color', _glassBaseColor);
    _prefs.setDouble('zen_glass_blur', _glassBlur);
    _prefs.setBool('zen_glass_specular_rim', _glassSpecularRim);
    _recordChange('glassStyle', _glassStyle);
    _recordChange('glassFluidity', _glassFluidity);
    _recordChange('glassBaseColor', _glassBaseColor);
    _recordChange('glassBlur', _glassBlur);
    _recordChange('glassSpecularRim', _glassSpecularRim);
    notifyListeners();
  }

  void setHapticsEnabled(bool val) {
    if (_hapticsEnabled == val) return;
    _hapticsEnabled = val;
    _prefs.setBool('zen_haptics_enabled', val);
    _recordChange('hapticsEnabled', val);
    notifyListeners();
  }

  void setEmailNotifications(bool val) {
    if (_emailNotifications == val) return;
    _emailNotifications = val;
    _prefs.setBool('zen_email_notif', val);
    _recordChange('emailNotifications', val);
    notifyListeners();
  }

  void setWeeklySummaryEmail(bool val) {
    if (_weeklySummaryEmail == val) return;
    _weeklySummaryEmail = val;
    _prefs.setBool('zen_weekly_summary', val);
    _recordChange('weeklySummaryEmail', val);
    notifyListeners();
  }

  void setNewReleaseAlerts(bool val) {
    if (_newReleaseAlerts == val) return;
    _newReleaseAlerts = val;
    _prefs.setBool('zen_new_releases', val);
    _recordChange('newReleaseAlerts', val);
    notifyListeners();
  }

  void setPlaylistUpdates(bool val) {
    if (_playlistUpdates == val) return;
    _playlistUpdates = val;
    _prefs.setBool('zen_playlist_updates', val);
    _recordChange('playlistUpdates', val);
    notifyListeners();
  }

  void setNotifyBlendUpdates(bool val) {
    if (_notifyBlendUpdates == val) return;
    _notifyBlendUpdates = val;
    _prefs.setBool('zen_notify_blend', val);
    _recordChange('notifyBlendUpdates', val);
    notifyListeners();
  }

  void setNotifyTogetherInvites(bool val) {
    if (_notifyTogetherInvites == val) return;
    _notifyTogetherInvites = val;
    _prefs.setBool('zen_notify_together', val);
    _recordChange('notifyTogetherInvites', val);
    notifyListeners();
  }

  void setNotifyProductNews(bool val) {
    if (_notifyProductNews == val) return;
    _notifyProductNews = val;
    _prefs.setBool('zen_notify_product', val);
    _recordChange('notifyProductNews', val);
    notifyListeners();
  }

  void setNotifyUpdates(bool val) {
    if (_notifyUpdates == val) return;
    _notifyUpdates = val;
    _prefs.setBool('zen_notify_updates', val);
    _recordChange('notifyUpdates', val);
    notifyListeners();
  }

  void setNotifyDiscovery(bool val) {
    if (_notifyDiscovery == val) return;
    _notifyDiscovery = val;
    _prefs.setBool('zen_notify_discovery', val);
    _recordChange('notifyDiscovery', val);
    notifyListeners();
  }

  void setNotifyWeeklyDigest(bool val) {
    if (_notifyWeeklyDigest == val) return;
    _notifyWeeklyDigest = val;
    _prefs.setBool('zen_notify_weekly_digest', val);
    _recordChange('notifyWeeklyDigest', val);
    notifyListeners();
  }

  void setNotifyDownloads(bool val) {
    if (_notifyDownloads == val) return;
    _notifyDownloads = val;
    _prefs.setBool('zen_notify_downloads', val);
    _recordChange('notifyDownloads', val);
    notifyListeners();
  }

  void setPersonalizationEnabled(bool val) {
    if (_personalizationEnabled == val) return;
    _personalizationEnabled = val;
    _prefs.setBool('zen_personalization', val);
    _recordChange('personalizationEnabled', val);
    notifyListeners();
  }

  void setListeningActivityOnProfile(bool val) {
    if (_listeningActivityOnProfile == val) return;
    _listeningActivityOnProfile = val;
    _prefs.setBool('zen_listening_activity', val);
    _recordChange('listeningActivity', val);
    notifyListeners();
  }

  void setSaveListeningHistory(bool val) {
    if (_saveListeningHistory == val) return;
    _saveListeningHistory = val;
    _prefs.setBool('zen_save_history', val);
    _recordChange('saveListeningHistory', val);
    notifyListeners();
  }

  void setPrivateSession(bool val) {
    if (_privateSession == val) return;
    _privateSession = val;
    notifyListeners();
  }

  void setProfileVisibility(String v) {
    if (_profileVisibility == v) return;
    _profileVisibility = v;
    _prefs.setString('zen_profile_visibility', v);
    _recordChange('profileVisibility', v);
    notifyListeners();
  }

  void setShowTopArtists(bool val) {
    if (_showTopArtists == val) return;
    _showTopArtists = val;
    _prefs.setBool('zen_show_top_artists', val);
    _recordChange('showTopArtists', val);
    notifyListeners();
  }

  void setShareAnonymousErrors(bool val) {
    if (_shareAnonymousErrors == val) return;
    _shareAnonymousErrors = val;
    _prefs.setBool('zen_share_errors', val);
    notifyListeners();
  }

  void setDownloadWifiOnly(bool val) {
    if (_downloadWifiOnly == val) return;
    _downloadWifiOnly = val;
    _prefs.setBool('zen_download_wifi_only', val);
    notifyListeners();
  }

  void setMaxCacheGb(double val) {
    if (_maxCacheGb == val) return;
    _maxCacheGb = val;
    _prefs.setDouble('zen_max_cache_gb', val);
    const MethodChannel('zenify/audio').invokeMethod('setMaxCacheSize', {
      'bytes': (val * 1024 * 1024 * 1024).round(),
    }).catchError((_) {});
    notifyListeners();
  }

  void setMusicCountry(String code) {
    if (_musicCountry == code) return;
    _musicCountry = code;
    _prefs.setString('zen_music_country', code);
    _recordChange('selectedCountryCode', code);
    notifyListeners();
  }

  void setPreferredLanguages(List<String> langs) {
    _preferredLanguages = List.from(langs);
    _prefs.setStringList('zen_preferred_langs', _preferredLanguages);
    _recordChange('languages', _preferredLanguages);
    notifyListeners();
  }

  void setDefaultRoomMode(String mode) {
    if (_defaultRoomMode == mode) return;
    _defaultRoomMode = mode;
    _prefs.setString('zen_default_room_mode', mode);
    _recordChange('defaultRoomMode', mode);
    notifyListeners();
  }

  void setWhoCanInvite(String who) {
    if (_whoCanInvite == who) return;
    _whoCanInvite = who;
    _prefs.setString('zen_who_can_invite', who);
    _recordChange('whoCanInvite', who);
    notifyListeners();
  }

  // ==================== SYNC ENGINE ====================
  void Function(Map<String, dynamic> settings)? onExternalSettingsLoaded;

  void recordExternalSetting(String key, dynamic val) =>
      _recordChange(key, val);

  final Map<String, dynamic> _pendingSync = {};

  void _recordChange(String key, dynamic val) {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    _syncTimestamps[key] = nowIso;
    _pendingSync[key] = val;
    _prefs.setString('zen_sync_timestamps', jsonEncode(_syncTimestamps));

    // Debounce batch upload (800ms)
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 800), _pushPendingSync);
  }

  Future<void> _pushPendingSync() async {
    if (_pendingSync.isEmpty) return;

    final token = await AuthService.instance.getAccessToken();
    if (token == null) return;

    final payload = Map<String, dynamic>.from(_pendingSync);
    final timestamps = Map<String, String>.from(_syncTimestamps);
    _pendingSync.clear();

    try {
      await http.put(
        Uri.parse('${ApiService.baseUrl}/api/me/settings'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'settings': payload,
          'timestamps': timestamps,
        }),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Re-queue failed items for next sync attempt
      payload.forEach((k, v) => _pendingSync[k] = v);
    }
  }

  // Clear all listening history on backend
  Future<bool> clearListeningHistory() async {
    final token = await AuthService.instance.getAccessToken();
    if (token == null) return false;

    try {
      final res = await http.delete(
        Uri.parse('${ApiService.baseUrl}/api/activity/history'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));

      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
