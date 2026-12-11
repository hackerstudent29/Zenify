import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../features/story_sharing/story_sharing.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/dock_visibility.dart';
import '../../services/download_service.dart';
import '../../services/library_store.dart';
import '../../services/lyrics_service.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../../services/suggest_less_service.dart';
import '../../services/together_service.dart';
import '../../utils/media_normalizer.dart';
import '../../views/details/album_screen.dart';
import '../../views/details/artist_popup.dart';
import '../../views/details/artist_screen.dart';
import '../../views/details/song_credits_screen.dart';
import '../../views/device/device_screen.dart';
import '../../views/lyrics/full_lyrics_screen.dart';
import '../../views/shell_screen.dart' show ShellNavigationScope;
import '../../views/support/report_issue_sheet.dart';
import '../tokens/app_colors.dart';
import '../zen.dart';
import 'media_action_surface.dart';
import 'adaptive_menu_backdrop.dart';
import 'zen_menu_route.dart';
import 'pressable_scale.dart';
import 'sleep_timer_sheet.dart';

/// Single item within a ZenDropdown action menu.
class ZenDropdownItem {
  const ZenDropdownItem({
    required this.title,
    required this.icon,
    this.subtitle,
    this.isDestructive = false,
    this.isSelected = false,
    this.enabled = true,
    this.iconColor,
    this.onTap,
  });

  final String title;
  final IconData icon;
  final String? subtitle;
  final bool isDestructive;
  final bool isSelected;
  final bool enabled;
  final Color? iconColor;
  final VoidCallback? onTap;
}

/// Glass action menus and modal sheets used across Zenify.
class ZenDropdown {
  ZenDropdown._();

  /// Position a popup at the center of the control that opened it.
  static Offset? anchorOf(BuildContext context) => ZenMenuRoute.anchorOf(context);

  /// Compact option list: no duplicated header, artwork or unnecessary icons.
  static Future<T?> showCompact<T>({
    required BuildContext context,
    required List<({T value, String label})> options,
    T? selected,
    String? title,
    String? subtitle,
    Offset? anchor,
    bool autoFloating = true,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    var width = 104.0;
    for (final opt in options) {
      final painter = TextPainter(
        text: TextSpan(
          text: opt.label,
          style: const TextStyle(fontFamily: 'SF Pro', fontSize: 15),
        ),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      width = math.max(width, painter.width + (selected == null ? 34 : 60));
      painter.dispose();
    }
    if (title?.trim().isNotEmpty == true) {
      final painter = TextPainter(
        text: TextSpan(text: title, style: const TextStyle(
          fontFamily: 'SF Pro', fontSize: 16, fontWeight: FontWeight.w600)),
        textDirection: Directionality.of(context), textScaler: scaler,
      )..layout();
      width = math.max(width, painter.width + 32);
      painter.dispose();
      if (subtitle?.isNotEmpty == true) width = math.max(width, 240);
    }
    return ZenMenuRoute.show<T>(
      context: context,
      anchor: anchor,
      autoFloating: autoFloating,
      width: width.clamp(104.0, 310.0).toDouble(),
      builder: (ctx) => _CompactMenu<T>(options: options, selected: selected,
          title: title, subtitle: subtitle),
    );
  }

  /// Media actions; the caller determines whether identifying artwork is needed.
  static Future<T?> show<T>({
    required BuildContext context,
    String? title,
    String? subtitle,
    String? coverUrl,
    bool isCircularCover = false,
    bool isVideoCover = false,
    bool? showHeader,
    bool compact = false,
    bool? autoFloating,
    String? shareText,
    String? shareUrl,
    Widget? header,
    Offset? anchor,
    required List<ZenDropdownItem> items,
  }) async {
    HapticFeedback.selectionClick();
    if (compact && shareText == null && shareUrl == null && header == null) {
      final enabled = items.where((item) => item.enabled).toList();
      final selected = await showCompact<int>(
        context: context,
        anchor: anchor,
        title: showHeader == false ? null : title,
        subtitle: showHeader == false ? null : subtitle,
        autoFloating: autoFloating ?? true,
        options: [
          for (var i = 0; i < enabled.length; i++)
            (value: i, label: enabled[i].title),
        ],
        selected: enabled.indexWhere((item) => item.isSelected) < 0
            ? null
            : enabled.indexWhere((item) => item.isSelected),
      );
      if (selected != null && context.mounted) enabled[selected].onTap?.call();
      return null;
    }
    return ZenMenuRoute.show<T>(
      context: context,
      anchor: anchor,
      autoFloating: autoFloating ?? (anchor != null),
      builder: (_) => _GenericActionSheetContent<T>(
        title: title,
        subtitle: subtitle,
        coverUrl: coverUrl,
        isCircularCover: isCircularCover,
        isVideoCover: isVideoCover,
        showHeader:
            showHeader ??
            (header != null ||
                (coverUrl?.isNotEmpty ?? false) ||
                (subtitle?.isNotEmpty ?? false)),
        shareText: shareText,
        shareUrl: shareUrl,
        header: header,
        items: items,
      ),
    );
  }

  /// Displays a unified liquid-glass picker for Lyrics Provider and fetches immediately if a track is playing.
  static Future<void> showLyricsProviderPicker(
    BuildContext context, {
    Offset? anchor,
    Track? track,
    PlayerState? player,
  }) async {
    String? chosen;
    final current = SettingsState.instance.preferredLyricsProvider;
    await show<void>(
      context: context,
      anchor: anchor,
      title: 'Lyrics Provider',
      subtitle: track != null ? 'Fetch & switch lyrics for "${track.title}"' : 'Preferred lyrics source',
      items: [
        for (final entry in LyricsService.providerLabels.entries)
          ZenDropdownItem(
            title: entry.value,
            icon: entry.key == 'auto' ? CupertinoIcons.wand_stars : CupertinoIcons.quote_bubble,
            isSelected: entry.key == current,
            onTap: () => chosen = entry.key,
          ),
      ],
    );
    if (chosen == null) return;
    SettingsState.instance.setPreferredLyricsProvider(chosen!);
    final label = LyricsService.providerLabels[chosen!] ?? chosen!;
    if (track != null && player != null) {
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'lyrics_provider_fetching',
          title: 'Fetching Lyrics',
          body: label,
        ),
      );
      final ok = await player.reloadLyricsWithProvider(chosen!);
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'lyrics_provider_done',
          title: ok ? 'Lyrics Updated' : 'No Lyrics Found',
          body: ok ? 'Loaded from $label' : '$label has no matching lyrics for this track',
        ),
      );
    }
  }

  /// Displays a unified liquid-glass input bottom sheet (e.g. Create / Rename Playlist).
  static Future<String?> showInputSheet({
    required BuildContext context,
    required String title,
    String? subtitle,
    String initialValue = '',
    String hintText = 'Playlist Name',
    String confirmLabel = 'Create',
    IconData icon = CupertinoIcons.music_note_list,
    int maxLength = 40,
  }) async {
    HapticFeedback.lightImpact();
    final sample = await AdaptiveMenuBackdrop.capture();
    if (!context.mounted) return null;
    return DockVisibility.runModal(
      () => showModalBottomSheet<String>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.55),
        isScrollControlled: true,
        enableDrag: true,
        builder: (ctx) => AdaptiveMenuBackdrop(sample: sample, child: _InputBottomSheetContent(
          title: title,
          subtitle: subtitle,
          initialValue: initialValue,
          hintText: hintText,
          confirmLabel: confirmLabel,
          icon: icon,
          maxLength: maxLength,
        )),
      ),
    );
  }

  /// Displays a unified liquid-glass confirmation bottom sheet.
  static Future<bool> showConfirmSheet({
    required BuildContext context,
    required String title,
    required String message,
    required String confirmLabel,
    bool isDestructive = true,
    Offset? anchor,
    IconData icon = CupertinoIcons.trash,
  }) async {
    var confirmed = false;
    await show<void>(
      context: context,
      title: title,
      subtitle: message,
      anchor: anchor,
      autoFloating: false,
      showHeader: true,
      items: [
        ZenDropdownItem(
          title: confirmLabel,
          icon: icon,
          isDestructive: isDestructive,
          onTap: () => confirmed = true,
        ),
      ],
    );
    return confirmed;
  }

  /// Landscape: right-side glass panel (slides in), instead of a bottom sheet.
  static Future<T?> showLandscapePanel<T>(
    BuildContext context, {
    required WidgetBuilder builder,
  }) {
    return showGeneralDialog<T>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (ctx, _, _) {
        final mq = MediaQuery.of(ctx);
        final w = math.min(380.0, mq.size.width * 0.46);
        return SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: w,
                child: MediaActionSurface(
                  allowAdaptive: false,
                  radius: BorderRadius.circular(22),
                  maxHeight: mq.size.height - mq.padding.vertical - 24,
                  child: Builder(builder: builder),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, a, _, child) {
        final c = CurvedAnimation(
          parent: a,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: c,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.12, 0),
              end: Offset.zero,
            ).animate(c),
            child: child,
          ),
        );
      },
    );
  }

  /// Flagship: Apple Music Contextual Song Action Sheet.
  /// Features:
  /// - Liquid glass sheet background (#1C1C1E with 25px blur and top 30px corner radius)
  /// - Song information header with artwork, title, artist, duration and animated heart
  /// - Quick sharing actions row (Copy Link, Message, Instagram Stories, Facebook Stories)
  /// - Action menu rows with Zenify rose icons and dividers between adjacent items
  static Future<void> showTrackMenu({
    required BuildContext context,
    Track? track,
    String? trackTitle,
    String? artistName,
    String? albumName,
    String? coverUrl,
    int? durationSeconds,
    VoidCallback? onPlayNext,
    VoidCallback? onPlayLater,
    VoidCallback? onAddToPlaylist,
    VoidCallback? onGoToArtist,
    VoidCallback? onGoToAlbum,
    VoidCallback? onStartMix,
    VoidCallback? onReport,
    VoidCallback? onToggleLike,
    bool? isLiked,
    List<ZenDropdownItem>? extraItems,
    bool landscape = false,
    Offset? anchor,
    String? playbackQuality,
    bool showHeader = true,
    bool? autoFloating,
  }) {
    if (track != null &&
        (track.source == 'local' || track.id.startsWith('device_'))) {
      return DeviceScreen.showOfflineTrackMenu(
        context,
        track,
        playbackQuality: playbackQuality,
        anchor: anchor,
        showHeader: showHeader,
      );
    }
    HapticFeedback.mediumImpact();

    final resolvedTitle = track != null
        ? MediaNormalizer.cleanTitle(track.title)
        : (trackTitle?.isNotEmpty == true
              ? MediaNormalizer.cleanTitle(trackTitle!)
              : 'Song');
    final resolvedArtist = track != null
        ? MediaNormalizer.formatArtists(track.artist)
        : (artistName?.isNotEmpty == true
              ? MediaNormalizer.formatArtists(artistName!)
              : 'Unknown Artist');
    final resolvedAlbum =
        (track != null && track.album.isNotEmpty && track.album != 'Single')
        ? MediaNormalizer.cleanAlbumTitle(track.album)
        : (albumName ?? '');
    final resolvedCover = (track != null && track.coverUrl.isNotEmpty)
        ? track.coverUrl
        : (coverUrl ?? '');
    final resolvedDur = track != null
        ? track.durationSeconds
        : (durationSeconds ?? 0);

    final callerNav = Navigator.of(context);
    final isLandscape = landscape;

    Widget buildSheetContent() => _TrackActionSheetContent(
      track: track,
      callerContext: context,
      callerNav: callerNav,
      title: resolvedTitle,
      artist: resolvedArtist,
      album: resolvedAlbum,
      coverUrl: resolvedCover,
      durationSeconds: resolvedDur,
      onPlayNext: onPlayNext,
      onPlayLater: onPlayLater,
      onAddToPlaylist: onAddToPlaylist,
      onGoToArtist: onGoToArtist,
      onGoToAlbum: onGoToAlbum,
      onStartMix: onStartMix,
      onReport: onReport,
      onToggleLike: onToggleLike,
      initialLiked: isLiked,
      extraItems: extraItems,
      playbackQuality: playbackQuality,
      isLandscape: isLandscape,
      showHeader: showHeader,
    );

    return ZenMenuRoute.show<void>(
      context: context,
      anchor: anchor,
      autoFloating: autoFloating ?? (anchor != null || isLandscape),
      builder: (_) => buildSheetContent(),
    );
  }

  static void showSortMenu<T>({
    required BuildContext context,
    required String title,
    required List<({T value, String label, IconData icon})> options,
    required T selected,
    required ValueChanged<T> onSelected,
    Offset? anchor,
  }) async {
    HapticFeedback.selectionClick();
    final value = await showCompact<T>(
      context: context,
      anchor: anchor,
      selected: selected,
      title: title,
      options: [
        for (final opt in options) (value: opt.value, label: opt.label),
      ],
    );
    if (value != null && context.mounted) onSelected(value);
  }

  /// Navigation/picker rows shared by online and device-only collections.
  static Future<T?> showPicker<T>({
    required BuildContext context,
    required List<
      ({
        T value,
        String title,
        String? subtitle,
        String? coverUrl,
        IconData icon,
      })
    >
    options,
    Offset? anchor,
    String? title,
  }) => ZenMenuRoute.show<T>(
    context: context,
    anchor: anchor,
    maxHeightFraction: .70,
    autoFloating: false,
    builder: (ctx) => ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: options.length + (title == null ? 0 : 1),
      itemBuilder: (_, i) {
        if (title != null && i == 0) {
          return Column(mainAxisSize: MainAxisSize.min, children: [
            _MenuMediaHeader(title: title),
            const Divider(height: .5, thickness: .5),
          ]);
        }
        final opt = options[i - (title == null ? 0 : 1)];
        return _PickerRow(
          title: opt.title,
          subtitle: opt.subtitle,
          coverUrl: opt.coverUrl,
          icon: opt.icon,
          onTap: () => Navigator.of(ctx).pop(opt.value),
        );
      },
    ),
  );

  /// Shows the Apple Music-styled playlist picker sheet.
  static Future<void> showPlaylistPicker(
    BuildContext context,
    Track track,
  ) async {
    HapticFeedback.lightImpact();
    final store = LibraryStore.instance;

    final playlists = store.playlists.toList();
    final result = await showPicker<int>(
      context: context,
      options: [
        (
          value: -1,
          title: 'New Playlist…',
          subtitle: null,
          coverUrl: null,
          icon: CupertinoIcons.add,
        ),
        for (var i = 0; i < playlists.length; i++)
          (
            value: i,
            title: playlists[i].name,
            subtitle: '${playlists[i].trackIds.length} songs',
            coverUrl: (() {
              final tracks = store.playlistTracks(playlists[i]);
              return tracks.isEmpty ? null : tracks.first.coverUrl;
            })(),
            icon: CupertinoIcons.music_albums,
          ),
      ],
    );
    if (result == null || !context.mounted) return;
    if (result == -1) {
      final name = await showInputSheet(
        context: context,
        title: 'New Playlist',
        subtitle: 'Add “${MediaNormalizer.cleanTitle(track.title)}”',
      );
      if (name != null && name.isNotEmpty)
        store.createPlaylist(name, first: track);
    } else if (result >= 0 && result < playlists.length) {
      store.addToPlaylist(playlists[result].id, track);
    }
  }
}

/// The rich Apple Music Song Information & Action Sheet.
class _TrackActionSheetContent extends StatefulWidget {
  const _TrackActionSheetContent({
    required this.track,
    required this.callerContext,
    required this.callerNav,
    required this.title,
    required this.artist,
    required this.album,
    required this.coverUrl,
    required this.durationSeconds,
    this.onPlayNext,
    this.onPlayLater,
    this.onAddToPlaylist,
    this.onGoToArtist,
    this.onGoToAlbum,
    this.onStartMix,
    this.onReport,
    this.onToggleLike,
    this.initialLiked,
    this.extraItems,
    this.playbackQuality,
    this.isLandscape = false,
    this.showHeader = true,
  });

  final Track? track;
  final BuildContext callerContext;
  final NavigatorState callerNav;
  final String title;
  final String artist;
  final String album;
  final String coverUrl;
  final int durationSeconds;
  final VoidCallback? onPlayNext;
  final VoidCallback? onPlayLater;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onGoToArtist;
  final VoidCallback? onGoToAlbum;
  final VoidCallback? onStartMix;
  final VoidCallback? onReport;
  final VoidCallback? onToggleLike;
  final bool? initialLiked;
  final List<ZenDropdownItem>? extraItems;
  final String? playbackQuality;
  final bool isLandscape;
  final bool showHeader;

  @override
  State<_TrackActionSheetContent> createState() =>
      _TrackActionSheetContentState();
}

class _TrackActionSheetContentState extends State<_TrackActionSheetContent> {
  late bool _liked;

  @override
  void initState() {
    super.initState();
    if (widget.initialLiked != null) {
      _liked = widget.initialLiked!;
    } else if (widget.track != null) {
      _liked = LibraryStore.instance.isLiked(widget.track!);
    } else {
      _liked = false;
    }
    DownloadService.instance.addListener(_onDownloadChanged);
    SuggestLessService.instance.addListener(_onDownloadChanged);
  }

  @override
  void dispose() {
    DownloadService.instance.removeListener(_onDownloadChanged);
    SuggestLessService.instance.removeListener(_onDownloadChanged);
    super.dispose();
  }

  void _onDownloadChanged() {
    if (mounted) setState(() {});
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _buildSubtitle() {
    final dur = _formatDuration(widget.durationSeconds);
    final dl = DownloadService.instance;
    final trackId = widget.track?.id ?? '';
    final downloadedItem = trackId.isNotEmpty
        ? dl.getDownloaded(trackId)
        : null;
    final sizeSuffix = downloadedItem != null
        ? ' • ${downloadedItem.formattedSize}'
        : '';
    if (dur.isNotEmpty) {
      return '${widget.artist} • $dur$sizeSuffix';
    }
    if (widget.album.isNotEmpty) {
      return '${widget.artist} • ${widget.album}$sizeSuffix';
    }
    return '${widget.artist}$sizeSuffix';
  }

  String get _shareUrl {
    final id = widget.track?.id ?? '';
    return id.isNotEmpty
        ? 'https://listenzenify.com/track/$id'
        : 'https://listenzenify.com';
  }

  void _handleLikeToggle() {
    HapticFeedback.lightImpact();
    setState(() => _liked = !_liked);
    if (widget.onToggleLike != null) {
      widget.onToggleLike!();
    } else if (widget.track != null) {
      LibraryStore.instance.toggleLove(widget.track!);
    }
  }

  @override
  Widget build(BuildContext context) {
    PlayerState? player;
    try {
      player = Provider.of<PlayerState>(context, listen: false);
    } catch (_) {
      player = null;
    }

    final effectiveTrack =
        widget.track ??
        Track(
          id: 'trk_${widget.title.hashCode}_${widget.artist.hashCode}',
          title: widget.title,
          artist: widget.artist,
          album: widget.album,
          coverUrl: widget.coverUrl,
          durationSeconds: widget.durationSeconds,
        );

    final dl = DownloadService.instance;
    final isDownloaded = dl.isDownloaded(effectiveTrack.id);
    final isDownloading = dl.isDownloading(effectiveTrack.id);
    final downloadedItem = dl.getDownloaded(effectiveTrack.id);
    final isSuppressed = SuggestLessService.instance.isSuppressed(
      effectiveTrack,
    );

    final isVideoTrack =
        effectiveTrack.isVideo || AlbumResolver.isVideoTrack(effectiveTrack);
    final normEffId = effectiveTrack.id.replaceFirst('yt-', '').trim();
    final normCurId = player?.currentTrack?.id.replaceFirst('yt-', '').trim();
    final isActiveTrack =
        player?.currentTrack != null &&
        normEffId.isNotEmpty &&
        normEffId == normCurId;
    final LyricsResult? knownLyrics = (isActiveTrack && player!.hasLyrics)
        ? LyricsResult(
            lines: player.lyricsLines,
            synced: player.lyricsSynced,
            source: 'current',
          )
        : LyricsService.instance.getCachedSync(effectiveTrack.id);
    final bool canViewLyrics = !isVideoTrack;
    final bool lyricsCheckedKnown =
        isVideoTrack || (isActiveTrack && !player!.isLoadingLyrics);

    void pushTabPage(Widget page) {
      if (!widget.callerContext.mounted) return;
      if (!ShellNavigationScope.openPage(widget.callerContext, page)) {
        widget.callerNav.push(CupertinoPageRoute(builder: (_) => page));
      }
    }

    // Build Action Menu Rows
    final List<ZenDropdownItem> rows = [
      // 1. View Credits
      ZenDropdownItem(
        title: 'View Credits',
        icon: CupertinoIcons.info_circle,
        onTap: () {
          pushTabPage(
            SongCreditsScreen(
              track: effectiveTrack,
              initialLyrics: knownLyrics,
              lyricsAlreadyChecked: lyricsCheckedKnown,
            ),
          );
        },
      ),
      // 2. View Lyrics (dimmed & non-clickable when unavailable)
      if (!isVideoTrack)
        ZenDropdownItem(
          title: 'View Lyrics',
          icon: CupertinoIcons.quote_bubble,
          enabled: canViewLyrics,
          onTap: canViewLyrics
              ? () {
                  pushTabPage(
                    FullLyricsScreen(
                      track: effectiveTrack,
                      initialLyrics: knownLyrics,
                    ),
                  );
                }
              : null,
        ),
      // 3. Share Lyrics (when lyrics are available for the song)
      if (!isVideoTrack && knownLyrics != null)
        ZenDropdownItem(
          title: 'Share Lyrics',
          icon: CupertinoIcons.paperplane_fill,
          onTap: () {
            final lyricsRes = knownLyrics;
            if (widget.callerContext.mounted) {
              Navigator.of(widget.callerContext).push(
                CupertinoPageRoute(
                  builder: (_) => LyricsSelectionScreen(
                    track: effectiveTrack,
                    lyrics: lyricsRes,
                  ),
                ),
              );
            }
          },
        ),
      // 3b. Switch Lyrics Provider & fetch immediately
      if (!isVideoTrack)
        ZenDropdownItem(
          title: 'Lyrics Provider',
          subtitle: LyricsService.providerLabels[SettingsState.instance.preferredLyricsProvider] ?? 'Auto',
          icon: CupertinoIcons.wand_stars,
          onTap: () {
            if (widget.callerContext.mounted) {
              ZenDropdown.showLyricsProviderPicker(
                widget.callerContext,
                track: effectiveTrack,
                player: player,
              );
            }
          },
        ),
      // 2. Room Together queue OR personal Play Next
      if (player?.roomPlaybackLocked == true)
        ZenDropdownItem(
          title: 'Add to Room Queue',
          icon: CupertinoIcons.plus_circle,
          iconColor: const Color(0xFFE11D48),
          onTap: () {
            try {
              final t = widget.callerContext.read<TogetherService>();
              if (t.inRoom) {
                t.addToQueue(effectiveTrack);
              }
            } catch (_) {}
          },
        )
      else
        ZenDropdownItem(
          title: 'Play Next',
          icon: CupertinoIcons.arrow_turn_right_up,
          onTap: widget.onPlayNext ?? () => player?.playNext(effectiveTrack),
        ),
      // Sleep Timer (10 min - 6 hrs / End of song)
      ZenDropdownItem(
        title: 'Sleep Timer',
        subtitle: (player?.sleepTimerActive == true)
            ? (player!.sleepAtEndOfTrack
                  ? 'Ends after current ${isVideoTrack ? "video" : "song"}'
                  : 'Stops in ${SleepTimerSheet.formatCountdown(player.sleepRemaining ?? Duration.zero)}')
            : '10 min – 6 hrs',
        icon: (player?.sleepTimerActive == true)
            ? CupertinoIcons.moon_zzz_fill
            : CupertinoIcons.moon_zzz,
        iconColor: (player?.sleepTimerActive == true)
            ? const Color(0xFFE11D48)
            : null,
        onTap: () {
          if (widget.callerContext.mounted) {
            SleepTimerSheet.show(
              widget.callerContext,
              landscape: widget.isLandscape,
            );
          }
        },
      ),
      // 3. Add to playlist
      ZenDropdownItem(
        title: 'Add to Playlist',
        icon: CupertinoIcons.text_badge_plus,
        onTap:
            widget.onAddToPlaylist ??
            () {
              if (widget.callerContext.mounted) {
                ZenDropdown.showPlaylistPicker(
                  widget.callerContext,
                  effectiveTrack,
                );
              }
            },
      ),
      // 4. Download / Remove Offline
      if (isDownloaded)
        ZenDropdownItem(
          title: 'Remove from Downloads',
          subtitle: downloadedItem != null
              ? '${downloadedItem.formattedSize} · Stored Offline'
              : 'Stored Offline',
          icon: CupertinoIcons.arrow_down_circle_fill,
          isDestructive: true,
          onTap: () async {
            await dl.deleteDownload(effectiveTrack.id);
            HapticFeedback.lightImpact();
            IslandNotifier.instance.show(
              IslandNotification(
                id: 'del_dl_${effectiveTrack.id}',
                title: 'Removed from Downloads',
                body: effectiveTrack.title,
                leading: const Icon(
                  CupertinoIcons.trash,
                  color: Colors.white70,
                  size: 18,
                ),
              ),
            );
          },
        )
      else if (isDownloading)
        ZenDropdownItem(
          title: effectiveTrack.isVideo
              ? 'Downloading Video...'
              : 'Downloading...',
          subtitle:
              '${(dl.getDownloadProgress(effectiveTrack.id) * 100).toInt()}% • Saving ${effectiveTrack.isVideo ? "Video & Audio" : "Audio & Lyrics"}',
          icon: effectiveTrack.isVideo
              ? CupertinoIcons.videocam_circle
              : CupertinoIcons.arrow_down_circle,
          iconColor: const Color(0xFFE11D48),
          onTap: () {},
        )
      else
        ZenDropdownItem(
          title: effectiveTrack.isVideo ? 'Download Video' : 'Download Song',
          subtitle: effectiveTrack.isVideo
              ? 'Video (${SettingsState.instance.downloadVideoQuality}) · Audio · Artwork'
              : 'Audio · Lyrics · Artwork (< 5 MB)',
          icon: effectiveTrack.isVideo
              ? CupertinoIcons.videocam_circle
              : CupertinoIcons.arrow_down_circle,
          iconColor: const Color(0xFFE11D48),
          onTap: () async {
            HapticFeedback.lightImpact();
            IslandNotifier.instance.show(
              IslandNotification(
                id: 'start_dl_${effectiveTrack.id}',
                title: effectiveTrack.isVideo
                    ? 'Downloading Video'
                    : 'Downloading',
                body: effectiveTrack.title,
                leading: Icon(
                  effectiveTrack.isVideo
                      ? CupertinoIcons.videocam_circle
                      : CupertinoIcons.arrow_down_circle,
                  color: const Color(0xFFE11D48),
                  size: 18,
                ),
              ),
            );
            final ok = await dl.downloadTrack(effectiveTrack);
            if (ok) {
              final sz =
                  dl.getDownloaded(effectiveTrack.id)?.formattedSize ??
                  (effectiveTrack.isVideo ? '15.0 MB' : '3.5 MB');
              IslandNotifier.instance.show(
                IslandNotification(
                  id: 'done_dl_${effectiveTrack.id}',
                  title: effectiveTrack.isVideo
                      ? 'Video Downloaded'
                      : 'Downloaded Offline',
                  body: '${effectiveTrack.title} · $sz',
                  leading: const Icon(
                    CupertinoIcons.checkmark_circle_fill,
                    color: Color(0xFFE11D48),
                    size: 18,
                  ),
                ),
              );
            } else {
              IslandNotifier.instance.show(
                IslandNotification(
                  id: 'fail_dl_${effectiveTrack.id}',
                  title: effectiveTrack.isVideo
                      ? 'Video Download Failed'
                      : 'Download Failed',
                  body: effectiveTrack.title,
                  leading: const Icon(
                    CupertinoIcons.exclamationmark_circle,
                    color: Colors.white70,
                    size: 18,
                  ),
                ),
              );
            }
          },
        ),
      // 3. Go to artist
      ZenDropdownItem(
        title: 'Go to Artist',
        icon: CupertinoIcons.person,
        onTap:
            widget.onGoToArtist ??
            () {
              final resolved = effectiveTrack.resolvedArtists;
              if (resolved.length > 1 && widget.callerContext.mounted) {
                showArtistPopup(widget.callerContext, artists: resolved);
              } else if (resolved.isNotEmpty) {
                pushTabPage(
                  ArtistScreen(
                    artistName: resolved.first.name,
                    browseId: resolved.first.id.isNotEmpty
                        ? resolved.first.id
                        : null,
                  ),
                );
              } else {
                pushTabPage(ArtistScreen(artistName: widget.artist));
              }
            },
      ),
      // 4. Go to album (Audio tracks only; Video songs go to Video Singles page)
      if (AlbumResolver.isVideoTrack(effectiveTrack))
        ZenDropdownItem(
          title: 'Go to Music Video',
          icon: CupertinoIcons.play_rectangle_fill,
          onTap: () {
            pushTabPage(
              AlbumScreen(
                albumTitle: MediaNormalizer.cleanTitle(effectiveTrack.title),
                artistName: MediaNormalizer.formatArtists(
                  effectiveTrack.artist,
                ),
                coverUrl: widget.coverUrl,
                initialTracks: [effectiveTrack.copyWith(isVideo: true)],
                isVideo: true,
                isSingle: true,
              ),
            );
          },
        )
      else if (widget.album.isNotEmpty)
        ZenDropdownItem(
          title: 'Go to Album',
          icon: CupertinoIcons.music_albums,
          onTap:
              widget.onGoToAlbum ??
              () {
                final validBrowseId = AlbumResolver.sanitizeAlbumBrowseId(
                  widget.track?.albumBrowseId,
                );
                final isSing =
                    validBrowseId == null &&
                    AlbumResolver.isSingleReleaseTitle(widget.album);
                pushTabPage(
                  AlbumScreen(
                    albumTitle: widget.album,
                    artistName: widget.artist,
                    coverUrl: widget.coverUrl,
                    browseId: validBrowseId,
                    initialTracks: widget.track != null
                        ? [widget.track!]
                        : [effectiveTrack],
                    isSingle: isSing,
                  ),
                );
              },
        ),
      // 5. Start mix
      ZenDropdownItem(
        title: 'Create Station',
        icon: CupertinoIcons.antenna_radiowaves_left_right,
        onTap:
            widget.onStartMix ??
            () {
              if (player != null) {
                unawaited(player.startMix(effectiveTrack));
              }
            },
      ),
      // 6. Suggest less / Undo Suggest Less (Persisted per user + survives updates/reinstalls)
      ZenDropdownItem(
        title: isSuppressed ? 'Undo Suggest Less' : 'Suggest less',
        subtitle: isSuppressed
            ? 'Hidden from suggestions · Tap to restore'
            : 'Stop suggesting this song',
        icon: isSuppressed
            ? CupertinoIcons.hand_thumbsdown_fill
            : CupertinoIcons.hand_thumbsdown,
        iconColor: isSuppressed ? Zen.rose : null,
        isSelected: isSuppressed,
        onTap: () {
          unawaited(() async {
            final nowSuppressed = await SuggestLessService.instance
                .toggleSuggestLess(effectiveTrack);
            HapticFeedback.lightImpact();
            IslandNotifier.instance.show(
              IslandNotification(
                id: 'suggest_less_${effectiveTrack.id}_${DateTime.now().millisecondsSinceEpoch}',
                title: nowSuppressed
                    ? 'Suggesting Ultra Less'
                    : 'Suggestions Restored',
                body: nowSuppressed
                    ? '${IslandNotification.itemTitle(effectiveTrack.title, fallback: widget.title)} · Tap again to undo'
                    : IslandNotification.itemTitle(
                        effectiveTrack.title,
                        fallback: widget.title,
                      ),
                leading: Icon(
                  nowSuppressed
                      ? CupertinoIcons.hand_thumbsdown_fill
                      : CupertinoIcons.hand_thumbsup_fill,
                  color: nowSuppressed ? Zen.rose : Colors.white70,
                  size: 18,
                ),
              ),
            );
          }());
        },
      ),
      // 7. Report (Opens structured issue reporter with self-suggested solutions & up to 5 screenshots)
      ZenDropdownItem(
        title: 'Report',
        subtitle: 'Issue type, solution & up to 5 screenshots',
        icon: CupertinoIcons.flag,
        onTap:
            widget.onReport ??
            () {
              final targetCtx = widget.callerContext.mounted
                  ? widget.callerContext
                  : widget.callerNav.context;
              if (targetCtx.mounted) {
                ReportIssueSheet.show(
                  targetCtx,
                  track: effectiveTrack,
                  landscape: widget.isLandscape,
                );
              }
            },
      ),
      // Extra items if supplied
      if (widget.extraItems != null) ...widget.extraItems!,
    ];

    rows.addAll([
      ZenDropdownItem(
        title: 'Share ${isVideoTrack ? "Video" : "Song"}',
        icon: CupertinoIcons.share,
        onTap: () => SharePlus.instance.share(
          ShareParams(text: '${widget.title} — ${widget.artist}\n$_shareUrl'),
        ),
      ),
      ZenDropdownItem(
        title: _liked ? 'Remove from Favourites' : 'Favourite',
        icon: _liked ? CupertinoIcons.star_fill : CupertinoIcons.star,
        isSelected: _liked,
        onTap: _handleLikeToggle,
      ),
    ]);
    int priority(ZenDropdownItem item) {
      final t = item.title.toLowerCase();
      if (t.startsWith('download') || t.startsWith('remove from downloads'))
        return 0;
      if (t.startsWith('add to playlist')) return 1;
      if (t.startsWith('share song') || t.startsWith('share video')) return 2;
      if (t == 'share lyrics') return 3;
      if (t == 'view credits') return 4;
      if (t.startsWith('go to')) return 5;
      if (t == 'start mix' || t == 'create station') return 6;
      if (t == 'play next' || t == 'play later') return 7;
      if (t == 'sleep timer') return 8;
      if (t.contains('favourite')) return 9;
      if (t.contains('suggest less')) return 10;
      if (t == 'view lyrics') return 11;
      return 12;
    }

    final orderedRows = rows.asMap().entries.toList()
      ..sort((a, b) {
        final order = priority(a.value).compareTo(priority(b.value));
        return order == 0 ? a.key.compareTo(b.key) : order;
      });
    rows
      ..clear()
      ..addAll(orderedRows.map((e) => e.value));

    final fg = MediaActionSurface.foregroundOf(context);
    final headerWidget = _MenuMediaHeader(
      title: widget.title,
      subtitle: _buildSubtitle(),
      detail: [
        if (widget.album.isNotEmpty) widget.album,
        if (widget.playbackQuality != null)
          'Playback quality · ${widget.playbackQuality}',
      ].join(' · '),
      coverUrl: widget.coverUrl,
      video: isVideoTrack,
    );

    final quickShareRow = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isLandscape ? 12 : 16,
        vertical: 8,
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceAround,
        children: [
          // Copy Link
          _QuickShareBtn(
            icon: CupertinoIcons.link,
            label: 'Copy Link',
            onTap: () {
              Clipboard.setData(ClipboardData(text: _shareUrl));
              HapticFeedback.lightImpact();
              Navigator.of(context).pop();
              IslandNotifier.instance.show(
                IslandNotification(
                  id: 'copy_link_${DateTime.now().millisecondsSinceEpoch}',
                  title: 'Copied',
                  body: IslandNotification.itemTitle(
                    effectiveTrack.title,
                    fallback: widget.title,
                  ),
                  leading: const Icon(
                    CupertinoIcons.link,
                    color: Color(0xFFE11D48),
                    size: 18,
                  ),
                ),
              );
            },
          ),
          // Stories (Instagram / Social Story)
          _QuickShareBtn(
            icon: CupertinoIcons.paperplane_fill,
            label: 'Stories',
            gradient: const LinearGradient(
              begin: Alignment.bottomLeft,
              end: Alignment.topRight,
              colors: [Color(0xFFF58529), Color(0xFFDD2A7B), Color(0xFF8134AF)],
            ),
            onTap: () {
              Navigator.of(context).pop();
              if (widget.callerContext.mounted) {
                StoryOptionsSheet.show(
                  context: widget.callerContext,
                  track: effectiveTrack,
                );
              }
            },
          ),
          // WhatsApp
          _QuickShareBtn(
            icon: CupertinoIcons.chat_bubble_fill,
            label: 'WhatsApp',
            color: const Color(0xFF25D366),
            onTap: () {
              Navigator.of(context).pop();
              if (widget.callerContext.mounted) {
                Navigator.of(widget.callerContext, rootNavigator: true).push(
                  CupertinoPageRoute(
                    builder: (_) => StoryPreviewScreen(
                      content: SongStoryContent(track: effectiveTrack),
                      initialShareTarget: StoryShareTarget.whatsapp,
                    ),
                  ),
                );
              }
            },
          ),
          // Facebook Stories
          _QuickShareBtn(
            icon: CupertinoIcons.paperplane_fill,
            label: 'Facebook',
            color: const Color(0xFF1877F2),
            onTap: () {
              Navigator.of(context).pop();
              if (widget.callerContext.mounted) {
                Navigator.of(widget.callerContext, rootNavigator: true).push(
                  CupertinoPageRoute(
                    builder: (_) => StoryPreviewScreen(
                      content: SongStoryContent(track: effectiveTrack),
                      initialShareTarget: StoryShareTarget.facebook,
                    ),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );

    final shareOptions = ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: fg,
      collapsedIconColor: fg.withValues(alpha: .7),
      leading: Icon(CupertinoIcons.share, size: 20, color: fg),
      title: Text(
        'More sharing options',
        style: TextStyle(color: fg, fontSize: 15, fontFamily: 'SF Pro'),
      ),
      children: [quickShareRow],
    );
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showHeader) ...[
            headerWidget,
            const Divider(height: .5, thickness: .5),
          ],
          if (!widget.showHeader && widget.playbackQuality != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Text(
                'Playback quality · ${widget.playbackQuality}',
                style: TextStyle(
                  fontFamily: 'SF Pro',
                  fontSize: 12,
                  color: fg.withValues(alpha: .65),
                ),
              ),
            ),
          for (final item in rows) _ActionMenuRow(item: item),
          shareOptions,
        ],
      ),
    );
  }
}

/// Circular Quick Sharing Action Button
class _QuickShareBtn extends StatelessWidget {
  const _QuickShareBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.gradient,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: gradient == null
                  ? (color ?? const Color(0xFF2C2C2E))
                  : null,
              gradient: gradient,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'SF Pro',
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: MediaActionSurface.foregroundOf(
                  context,
                ).withValues(alpha: .65),
                letterSpacing: -0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Single dense row, left-aligned action glyphs; one optical surface per menu.
class _ActionMenuRow extends StatelessWidget {
  const _ActionMenuRow({required this.item});
  final ZenDropdownItem item;
  @override
  Widget build(BuildContext context) {
    final fg = MediaActionSurface.foregroundOf(context);
    final color = item.isDestructive ? AppColors.danger : fg;
    return InkWell(
      onTap: !item.enabled || item.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              Navigator.of(context, rootNavigator: true).pop();
              item.onTap?.call();
            },
      child: Opacity(
        opacity: item.enabled ? 1 : .38,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Icon(
                    item.icon,
                    size: 20,
                    color: item.isDestructive
                        ? color
                        : item.iconColor ?? (item.isSelected ? Zen.rose : fg),
                  ),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title,
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 15.5,
                          color: color,
                        ),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (item.subtitle != null)
                        Text(
                          item.subtitle!,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 12,
                            color: fg.withValues(alpha: .65),
                          ),
                        ),
                    ],
                  ),
                ),
                if (item.isSelected)
                  const Icon(
                    CupertinoIcons.checkmark,
                    size: 16,
                    color: Zen.rose,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactMenu<T> extends StatelessWidget {
  const _CompactMenu({required this.options, this.selected, this.title, this.subtitle});
  final String? title, subtitle;
  final List<({T value, String label})> options;
  final T? selected;
  @override
  Widget build(BuildContext context) {
    final fg = MediaActionSurface.foregroundOf(context);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 4),
      children: [
        if (title?.trim().isNotEmpty == true) ...[
          _MenuMediaHeader(title: title!, subtitle: subtitle),
          const Divider(height: .5, thickness: .5),
        ],
        for (final opt in options)
          InkWell(
            onTap: () => Navigator.of(context).pop(opt.value),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        opt.label,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 15,
                          color: fg,
                        ),
                      ),
                    ),
                    if (selected != null) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 18,
                        child: opt.value == selected
                            ? Icon(
                                CupertinoIcons.checkmark,
                                size: 16,
                                color: fg,
                              )
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MenuArtwork extends StatelessWidget {
  const _MenuArtwork({
    required this.title,
    this.url,
    this.size = 68,
    this.circular = false,
    this.video = false,
    this.icon,
  });
  final String title;
  final String? url;
  final double size;
  final bool circular, video;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final width = video ? size * 16 / 9 : size;
    final fg = MediaActionSurface.foregroundOf(context);
    final fallback = ColoredBox(
      color: fg.withValues(alpha: .10),
      child: Center(
        child: Icon(
          icon ??
              (circular
                  ? CupertinoIcons.person_fill
                  : CupertinoIcons.music_note),
          color: fg.withValues(alpha: .65),
          size: 24,
        ),
      ),
    );
    final path = url?.trim() ?? '';
    final uri = Uri.tryParse(path);
    Widget image = fallback;
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      image = CachedNetworkImage(
        imageUrl: path,
        fit: BoxFit.cover,
        memCacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
        fadeInDuration: const Duration(milliseconds: 100),
        errorWidget: (_, _, _) => fallback,
      );
    } else if (path.startsWith('/') || uri?.scheme == 'file') {
      image = Image.file(
        File(uri?.scheme == 'file' ? uri!.toFilePath() : path),
        fit: BoxFit.cover,
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(circular ? size / 2 : 6),
      child: SizedBox(width: width, height: size, child: image),
    );
  }
}

class _MenuMediaHeader extends StatelessWidget {
  const _MenuMediaHeader({
    required this.title,
    this.subtitle,
    this.detail,
    this.coverUrl,
    this.circular = false,
    this.video = false,
  });
  final String title;
  final String? subtitle, detail, coverUrl;
  final bool circular, video;
  @override
  Widget build(BuildContext context) {
    final fg = MediaActionSurface.foregroundOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          if (coverUrl != null && coverUrl!.isNotEmpty) ...[
            _MenuArtwork(
              title: title,
              url: coverUrl,
              circular: circular,
              video: video,
            ),
            const SizedBox(width: 13),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro',
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                    color: fg,
                  ),
                ),
                if (subtitle?.isNotEmpty == true)
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13,
                      color: fg.withValues(alpha: .85),
                    ),
                  ),
                if (detail?.isNotEmpty == true)
                  Text(
                    detail!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 12.5,
                      color: fg.withValues(alpha: .65),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.title,
    this.subtitle,
    this.coverUrl,
    required this.icon,
    required this.onTap,
  });
  final String title;
  final String? subtitle, coverUrl;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final fg = MediaActionSurface.foregroundOf(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            _MenuArtwork(title: title, url: coverUrl, size: 48, icon: icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 12.5,
                        color: fg.withValues(alpha: .65),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GenericActionSheetContent<T> extends StatelessWidget {
  const _GenericActionSheetContent({
    this.title,
    this.subtitle,
    this.coverUrl,
    this.isCircularCover = false,
    this.isVideoCover = false,
    required this.showHeader,
    this.shareText,
    this.shareUrl,
    this.header,
    required this.items,
  });
  final String? title, subtitle, coverUrl, shareText, shareUrl;
  final bool isCircularCover, isVideoCover, showHeader;
  final Widget? header;
  final List<ZenDropdownItem> items;
  @override
  Widget build(BuildContext context) {
    final effectiveShareUrl = shareUrl ?? 'https://listenzenify.com';
    final message =
        shareText != null && shareUrl != null && !shareText!.contains(shareUrl!)
        ? '$shareText\n$shareUrl'
        : shareText ??
              'Check out "${title ?? 'Zenify'}" on Zenify: $effectiveShareUrl';
    final hasCopy = items.any(
      (item) =>
          item.title.toLowerCase().startsWith('copy') &&
          item.title.toLowerCase().endsWith('link'),
    );
    final hasShare = items.any(
      (item) =>
          item.title.toLowerCase() == 'share' ||
          item.title.toLowerCase().startsWith('share '),
    );
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            header!
          else if (showHeader && title != null) ...[
            _MenuMediaHeader(
              title: title!,
              subtitle: subtitle,
              coverUrl: coverUrl,
              circular: isCircularCover,
              video: isVideoCover,
            ),
            const Divider(height: .5, thickness: .5),
          ],
          for (final item in items) _ActionMenuRow(item: item),
          if (!hasShare && (shareUrl != null || shareText != null))
            _ActionMenuRow(
              item: ZenDropdownItem(
                title: 'Share',
                icon: CupertinoIcons.share,
                onTap: () =>
                    SharePlus.instance.share(ShareParams(text: message)),
              ),
            ),
          if (!hasCopy && shareUrl != null)
            _ActionMenuRow(
              item: ZenDropdownItem(
                title: 'Copy Link',
                icon: CupertinoIcons.link,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: effectiveShareUrl));
                  IslandNotifier.instance.show(
                    IslandNotification(
                      id: 'copy_link_${DateTime.now().millisecondsSinceEpoch}',
                      title: 'Copied',
                      body: title,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Liquid glass input bottom sheet (used for New Playlist, Rename Playlist, etc.).
class _InputBottomSheetContent extends StatefulWidget {
  const _InputBottomSheetContent({
    required this.title,
    this.subtitle,
    required this.initialValue,
    required this.hintText,
    required this.confirmLabel,
    required this.icon,
    required this.maxLength,
  });

  final String title;
  final String? subtitle;
  final String initialValue;
  final String hintText;
  final String confirmLabel;
  final IconData icon;
  final int maxLength;

  @override
  State<_InputBottomSheetContent> createState() =>
      _InputBottomSheetContentState();
}

class _InputBottomSheetContentState extends State<_InputBottomSheetContent> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) return;
    HapticFeedback.lightImpact();
    Navigator.of(context, rootNavigator: true).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: inset),
      child: MediaActionSurface(
        child: Builder(
          builder: (surfaceContext) {
            final fg = MediaActionSurface.foregroundOf(surfaceContext);

            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(17, 10, 17, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 34,
                        height: 4,
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: .25),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.title,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: fg,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.close_rounded, color: fg, size: 20),
                        ),
                      ],
                    ),
                    if (widget.subtitle?.isNotEmpty ?? false)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          widget.subtitle!,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 13,
                            color: fg.withValues(alpha: .65),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _ctrl,
                      autofocus: true,
                      maxLength: widget.maxLength,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: (_) => _submit(),
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 16,
                        color: fg,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.hintText,
                        counterText: '',
                        filled: true,
                        fillColor: fg.withValues(alpha: .09),
                        hintStyle: TextStyle(
                          fontFamily: 'SF Pro',
                          color: fg.withValues(alpha: .45),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _ctrl,
                      builder: (_, value, _) {
                        final enabled = value.text.trim().isNotEmpty;

                        return PressableScale(
                          scale: .96,
                          onTap: enabled ? _submit : null,
                          child: AnimatedOpacity(
                            opacity: enabled ? 1 : .35,
                            duration: const Duration(milliseconds: 140),
                            child: Container(
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: fg,
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Text(
                                widget.confirmLabel,
                                style: TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: fg.computeLuminance() > .5
                                      ? Colors.black
                                      : Colors.white,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
