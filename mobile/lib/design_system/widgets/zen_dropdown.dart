import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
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
import '../../utils/media_normalizer.dart';
import '../../views/details/album_screen.dart';
import '../../views/details/artist_popup.dart';
import '../../views/details/artist_screen.dart';
import '../../views/details/song_credits_screen.dart';
import '../../views/lyrics/full_lyrics_screen.dart';
import '../../views/shell_screen.dart' show ShellNavigationScope;
import '../../views/support/report_issue_sheet.dart';
import '../tokens/app_colors.dart';
import '../zen.dart';
import 'monogram_avatar.dart';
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

/// Apple-style Liquid Glass Modal Bottom Sheet used for all three dots and contextual options in Zenify.
class ZenDropdown {
  ZenDropdown._();

  /// Displays a liquid-glass Apple Music modal bottom sheet as Layer 1 above
  /// the miniplayer and bottom dock.
  static Future<T?> show<T>({
    required BuildContext context,
    String? title,
    String? subtitle,
    String? coverUrl,
    bool isCircularCover = false,
    String? shareText,
    String? shareUrl,
    Widget? header,
    required List<ZenDropdownItem> items,
  }) {
    HapticFeedback.mediumImpact();

    return DockVisibility.runModal(
      () => showModalBottomSheet<T>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        isScrollControlled: true,
        enableDrag: true,
        builder: (ctx) {
          return _GenericActionSheetContent<T>(
            title: title,
            subtitle: subtitle,
            coverUrl: coverUrl,
            isCircularCover: isCircularCover,
            shareText: shareText,
            shareUrl: shareUrl,
            header: header,
            items: items,
          );
        },
      ),
    );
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
  }) {
    HapticFeedback.lightImpact();
    return DockVisibility.runModal(
      () => showModalBottomSheet<String>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.55),
        isScrollControlled: true,
        enableDrag: true,
        builder: (ctx) => _InputBottomSheetContent(
          title: title,
          subtitle: subtitle,
          initialValue: initialValue,
          hintText: hintText,
          confirmLabel: confirmLabel,
          icon: icon,
          maxLength: maxLength,
        ),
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
    IconData icon = CupertinoIcons.trash,
  }) async {
    var confirmed = false;
    await show<void>(
      context: context,
      title: title,
      subtitle: message,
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
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                    child: Material(
                      color: const Color(0xE61C1C1E),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: mq.size.height - mq.padding.vertical - 24,
                        ),
                        child: builder(ctx),
                      ),
                    ),
                  ),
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
  }) {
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

    Widget buildSheetContent(BuildContext ctx) => _TrackActionSheetContent(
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
      isLandscape: isLandscape,
    );

    if (isLandscape) {
      return DockVisibility.runModal(
        () => showLandscapePanel<void>(
          context,
          builder: buildSheetContent,
        ),
      );
    }

    return DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        isScrollControlled: true,
        enableDrag: true,
        builder: buildSheetContent,
      ),
    );
  }

  /// Preset: Sort menu bottom sheet.
  static void showSortMenu<T>({
    required BuildContext context,
    required String title,
    required List<({T value, String label, IconData icon})> options,
    required T selected,
    required ValueChanged<T> onSelected,
  }) {
    show(
      context: context,
      title: title,
      items: [
        for (final opt in options)
          ZenDropdownItem(
            title: opt.label,
            icon: opt.icon,
            isSelected: opt.value == selected,
            onTap: () => onSelected(opt.value),
          ),
      ],
    );
  }

  /// Shows the Apple Music-styled playlist picker sheet.
  static Future<void> showPlaylistPicker(
    BuildContext context,
    Track track,
  ) async {
    HapticFeedback.lightImpact();
    final store = LibraryStore.instance;

    await DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        isScrollControlled: true,
        builder: (ctx) {
          final playlists = store.playlists;
          final safeBottom = MediaQuery.paddingOf(ctx).bottom;

          return BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.70,
              ),
              decoration: BoxDecoration(
                color: const Color(0xF21C1C1E),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(30),
                ),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.6,
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Grabber
                    Center(
                      child: Container(
                        width: 36,
                        height: 4.5,
                        margin: const EdgeInsets.only(top: 10, bottom: 14),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(2.5),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Add to Playlist',
                            style: const TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: Colors.white,
                            ),
                          ),
                          PressableScale(
                            onTap: () => Navigator.pop(ctx),
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const ShapeDecoration(
                                shape: CircleBorder(),
                                color: Color(0x1FFFFFFF),
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: const Color(0xFF38383A),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          16,
                          8,
                          16,
                          math.max(16, safeBottom + 8),
                        ),
                        children: [
                          // New Playlist row
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            leading: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Zen.rose.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                CupertinoIcons.add,
                                color: Zen.rose,
                                size: 22,
                              ),
                            ),
                            title: const Text(
                              'New Playlist…',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: Zen.rose,
                              ),
                            ),
                            onTap: () async {
                              Navigator.pop(ctx);
                              final name = await ZenDropdown.showInputSheet(
                                context: context,
                                title: 'New Playlist',
                                subtitle:
                                    'Add “${MediaNormalizer.cleanTitle(track.title)}”',
                                hintText: 'Playlist name',
                                confirmLabel: 'Create',
                              );
                              if (name != null && name.isNotEmpty) {
                                store.createPlaylist(name, first: track);
                                HapticFeedback.lightImpact();
                              }
                            },
                          ),
                          Divider(
                            height: 0.5,
                            thickness: 0.5,
                            indent: 64,
                            color: const Color(0xFF38383A),
                          ),
                          for (int i = 0; i < playlists.length; i++) ...[
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              leading: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2C2C2E),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  CupertinoIcons.music_albums,
                                  color: Colors.white70,
                                  size: 22,
                                ),
                              ),
                              title: Text(
                                playlists[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                              subtitle: Text(
                                '${playlists[i].trackIds.length} songs',
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFFA1A1A6),
                                ),
                              ),
                              onTap: () {
                                store.addToPlaylist(playlists[i].id, track);
                                HapticFeedback.lightImpact();
                                Navigator.pop(ctx);
                              },
                            ),
                            if (i < playlists.length - 1)
                              Divider(
                                height: 0.5,
                                thickness: 0.5,
                                indent: 64,
                                color: const Color(0xFF38383A),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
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
    this.isLandscape = false,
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
  final bool isLandscape;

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
    final safeBottom = MediaQuery.paddingOf(context).bottom;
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
    final isSuppressed = SuggestLessService.instance.isSuppressed(effectiveTrack);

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
    final bool canViewLyrics =
        !isVideoTrack &&
        (!isActiveTrack || player!.hasLyrics || player.isLoadingLyrics);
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
      if (player != null &&
          (player.hasLyrics || player.currentTrack?.id == effectiveTrack.id))
        ZenDropdownItem(
          title: 'Share Lyrics',
          icon: CupertinoIcons.paperplane_fill,
          onTap: () {
            final p = player;
            final lyricsRes = (p != null && p.hasLyrics)
                ? LyricsResult(
                    lines: p.lyricsLines,
                    synced: p.lyricsSynced,
                    source: 'current',
                  )
                : null;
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
      // 2. Play next
      ZenDropdownItem(
        title: 'Play next',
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
        title: 'Add to playlist',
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
        title: 'Go to artist',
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
          title: 'Go to album',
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
        title: 'Start mix',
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
            final nowSuppressed =
                await SuggestLessService.instance.toggleSuggestLess(
              effectiveTrack,
            );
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

    final headerWidget = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isLandscape ? 16 : 20,
        vertical: 8,
      ),
      child: Row(
        children: [
          // Squircle Artwork
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 50,
              height: 50,
              color: const Color(0xFF2C2C2E),
              child: widget.coverUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: widget.coverUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => MonogramAvatar(
                        name: widget.title,
                        size: 50,
                      ),
                    )
                  : MonogramAvatar(name: widget.title, size: 50),
            ),
          ),
          const SizedBox(width: 14),

          // Title & Artist + Duration
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'SF Pro Display',
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _buildSubtitle(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'SF Pro',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFFA1A1A6),
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Favorite / Star Button
          PressableScale(
            onTap: _handleLikeToggle,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              child: Icon(
                _liked
                    ? CupertinoIcons.star_fill
                    : CupertinoIcons.star,
                color: _liked ? Zen.rose : Colors.white,
                size: 24,
              ),
            ),
          ),
        ],
      ),
    );

    final quickShareRow = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isLandscape ? 12 : 16,
        vertical: 12,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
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
              colors: [
                Color(0xFFF58529),
                Color(0xFFDD2A7B),
                Color(0xFF8134AF),
              ],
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
                Navigator.of(
                  widget.callerContext,
                  rootNavigator: true,
                ).push(
                  CupertinoPageRoute(
                    builder: (_) => StoryPreviewScreen(
                      content: SongStoryContent(
                        track: effectiveTrack,
                      ),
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
                Navigator.of(
                  widget.callerContext,
                  rootNavigator: true,
                ).push(
                  CupertinoPageRoute(
                    builder: (_) => StoryPreviewScreen(
                      content: SongStoryContent(
                        track: effectiveTrack,
                      ),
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

    final menuItemsList = [
      for (int i = 0; i < rows.length; i++) ...[
        _ActionMenuRow(item: rows[i]),
        // Rule: Line under each item except the last item; line above each item except the first item.
        if (i < rows.length - 1)
          const Divider(
            height: 0.5,
            thickness: 0.5,
            indent: 56,
            color: Color(0xFF38383A),
          ),
      ],
    ];

    if (widget.isLandscape) {
      return SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              headerWidget,
              const SizedBox(height: 2),
              quickShareRow,
              const SizedBox(height: 6),
              const Divider(
                height: 0.5,
                thickness: 0.5,
                color: Color(0xFF38383A),
              ),
              ...menuItemsList,
            ],
          ),
        ),
      );
    }

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        decoration: BoxDecoration(
          color: const Color(0xF21C1C1E), // Liquid glass #1C1C1E
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          border: Border(
            top: BorderSide(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.6,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 36,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── A. Grabber Handle ──
              Center(
                child: Container(
                  width: 36,
                  height: 4.5,
                  margin: const EdgeInsets.only(top: 10, bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),

              // ── B. Song Information Header ──
              headerWidget,

              const SizedBox(height: 6),

              // ── C. Quick Sharing Actions ──
              quickShareRow,

              const SizedBox(height: 8),

              // ── D. Song Action Menu Rows (Dividers Between Items Only) ──
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.only(
                    bottom: math.max(16, safeBottom + 8),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: menuItemsList,
                  ),
                ),
              ),
            ],
          ),
        ),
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
              style: const TextStyle(
                fontFamily: 'SF Pro',
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFFA1A1A6),
                letterSpacing: -0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Action Menu Row for Song Options and Dropdowns
class _ActionMenuRow extends StatelessWidget {
  const _ActionMenuRow({required this.item});
  final ZenDropdownItem item;

  @override
  Widget build(BuildContext context) {
    final iconColor =
        item.iconColor ?? (item.isDestructive ? AppColors.danger : Zen.rose);

    final row = Container(
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: Opacity(
        opacity: item.enabled ? 1.0 : 0.35,
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Icon(item.icon, size: 22, color: iconColor),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 15.5,
                      fontWeight: item.isSelected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: item.isDestructive
                          ? AppColors.danger
                          : Colors.white,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (item.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFFA1A1A6),
                        letterSpacing: -0.1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (item.isSelected)
              const Icon(CupertinoIcons.checkmark, size: 18, color: Zen.rose),
          ],
        ),
      ),
    );

    if (!item.enabled) return row;

    return PressableScale(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context, rootNavigator: true).pop();
        item.onTap?.call();
      },
      child: row,
    );
  }
}

/// Generic liquid glass bottom sheet content used by `ZenDropdown.show`.
class _GenericActionSheetContent<T> extends StatelessWidget {
  const _GenericActionSheetContent({
    this.title,
    this.subtitle,
    this.coverUrl,
    this.isCircularCover = false,
    this.shareText,
    this.shareUrl,
    this.header,
    required this.items,
  });

  final String? title;
  final String? subtitle;
  final String? coverUrl;
  final bool isCircularCover;
  final String? shareText;
  final String? shareUrl;
  final Widget? header;
  final List<ZenDropdownItem> items;

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final hasRichHeader =
        coverUrl != null || shareUrl != null || shareText != null;
    final effectiveShareUrl = shareUrl ?? 'https://listenzenify.com';
    final effectiveShareMsg =
        shareText ??
        (title != null
            ? 'Check out "$title" on Zenify: $effectiveShareUrl'
            : effectiveShareUrl);

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.80,
        ),
        decoration: BoxDecoration(
          color: const Color(0xF21C1C1E),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          border: Border(
            top: BorderSide(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.6,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 36,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Grabber Handle
              Center(
                child: Container(
                  width: 36,
                  height: 4.5,
                  margin: const EdgeInsets.only(top: 10, bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),

              // Header
              if (header != null)
                header!
              else if (hasRichHeader && title != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          isCircularCover ? 25 : 12,
                        ),
                        child: Container(
                          width: 50,
                          height: 50,
                          color: const Color(0xFF2C2C2E),
                          child: (coverUrl != null && coverUrl!.isNotEmpty)
                              ? CachedNetworkImage(
                                  imageUrl: coverUrl!,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, _, _) =>
                                      MonogramAvatar(name: title!, size: 50),
                                )
                              : MonogramAvatar(name: title!, size: 50),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'SF Pro Display',
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: -0.3,
                              ),
                            ),
                            if (subtitle != null && subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFFA1A1A6),
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (shareUrl != null || shareText != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _QuickShareBtn(
                          icon: CupertinoIcons.link,
                          label: 'Copy Link',
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: effectiveShareMsg),
                            );
                            HapticFeedback.lightImpact();
                            Navigator.of(context, rootNavigator: true).pop();
                            IslandNotifier.instance.show(
                              IslandNotification(
                                id: 'copy_link_${DateTime.now().millisecondsSinceEpoch}',
                                title: 'Copied',
                                body: title ?? subtitle,
                                leading: const Icon(
                                  CupertinoIcons.link,
                                  color: Color(0xFFE11D48),
                                  size: 18,
                                ),
                              ),
                            );
                          },
                        ),
                        _QuickShareBtn(
                          icon: CupertinoIcons.paperplane,
                          label: 'Message',
                          onTap: () {
                            Navigator.of(context, rootNavigator: true).pop();
                            SharePlus.instance.share(
                              ShareParams(text: effectiveShareMsg),
                            );
                          },
                        ),
                        _QuickShareBtn(
                          icon: CupertinoIcons.paperplane_fill,
                          label: 'Stories',
                          gradient: const LinearGradient(
                            begin: Alignment.bottomLeft,
                            end: Alignment.topRight,
                            colors: [
                              Color(0xFFF58529),
                              Color(0xFFDD2A7B),
                              Color(0xFF8134AF),
                            ],
                          ),
                          onTap: () {
                            Navigator.of(context, rootNavigator: true).pop();
                            SharePlus.instance.share(
                              ShareParams(text: effectiveShareMsg),
                            );
                          },
                        ),
                        _QuickShareBtn(
                          icon: CupertinoIcons.paperplane_fill,
                          label: 'Share',
                          color: const Color(0xFF1877F2),
                          onTap: () {
                            Navigator.of(context, rootNavigator: true).pop();
                            SharePlus.instance.share(
                              ShareParams(text: effectiveShareMsg),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                const Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: Color(0xFF38383A),
                ),
              ] else if (title != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'SF Pro Display',
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFA1A1A6),
                            letterSpacing: -0.1,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: Color(0xFF38383A),
                ),
              ],

              // Items List with Dividers between items only
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.only(
                    bottom: math.max(16, safeBottom + 8),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < items.length; i++) ...[
                        _ActionMenuRow(item: items[i]),
                        if (i < items.length - 1)
                          const Divider(
                            height: 0.5,
                            thickness: 0.5,
                            indent: 56,
                            color: Color(0xFF38383A),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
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
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: viewInsets),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xF21C1C1E),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.12),
                width: 0.6,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 36,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                math.max(18, safeBottom + 10),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4.5,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Zen.rose.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(widget.icon, color: Zen.rose, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'SF Pro Display',
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: -0.3,
                              ),
                            ),
                            if (widget.subtitle != null &&
                                widget.subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFFA1A1A6),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      PressableScale(
                        onTap: () =>
                            Navigator.of(context, rootNavigator: true).pop(),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const ShapeDecoration(
                            shape: CircleBorder(),
                            color: Color(0x1FFFFFFF),
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  CupertinoTextField(
                    controller: _ctrl,
                    autofocus: true,
                    maxLength: widget.maxLength,
                    placeholder: widget.hintText,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                    placeholderStyle: TextStyle(
                      fontFamily: 'SF Pro',
                      color: Colors.white.withValues(alpha: 0.35),
                      fontSize: 16,
                    ),
                    cursorColor: Zen.rose,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2C2C2E),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: PressableScale(
                          onTap: () =>
                              Navigator.of(context, rootNavigator: true).pop(),
                          child: Container(
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2C2C2E),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              'Cancel',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                color: Colors.white,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _ctrl,
                          builder: (_, val, _) {
                            final canSubmit = val.text.trim().isNotEmpty;
                            return PressableScale(
                              onTap: canSubmit ? _submit : null,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                height: 48,
                                decoration: BoxDecoration(
                                  color: canSubmit
                                      ? Zen.rose
                                      : Zen.rose.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  widget.confirmLabel,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro',
                                    color: Colors.white.withValues(
                                      alpha: canSubmit ? 1.0 : 0.6,
                                    ),
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
