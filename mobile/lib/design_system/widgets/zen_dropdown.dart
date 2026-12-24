import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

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
import '../../views/details/artist_screen.dart';
import '../../views/details/song_credits_screen.dart';
import '../../views/device/device_screen.dart';
import '../../views/lyrics/full_lyrics_screen.dart';
import '../../views/shell_screen.dart' show ShellNavigationScope;
import '../../views/support/report_issue_sheet.dart';
import '../zen.dart';
import 'media_action_surface.dart';
import 'adaptive_menu_backdrop.dart';
import 'zen_menu_route.dart';
import 'light_glass_menu.dart';
import 'playlist_sheets.dart';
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
    this.onInfo,
    this.contentName = false,
    this.stayOpen = false,
    this.progress,
    this.onTap,
  });

  final String title;
  final IconData icon;
  final String? subtitle;
  final bool isDestructive;
  final bool isSelected;
  final bool enabled;
  final Color? iconColor;
  final ValueChanged<BuildContext>? onInfo;
  final bool contentName;
  final bool stayOpen;
  final double? progress;
  final VoidCallback? onTap;
}

/// Glass action menus and modal sheets used across Zenify.
class ZenDropdown {
  ZenDropdown._();

  /// Position a popup at the center of the control that opened it.
  static Offset? anchorOf(BuildContext context) =>
      ZenMenuRoute.anchorOf(context);

  /// A live list for a menu that stays open while its data changes.
  /// Callbacks control dismissal, so child pickers can return to the same row.
  static Widget actionList({
    required String title,
    String? subtitle,
    required List<List<ZenDropdownItem>> groups,
  }) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MenuMediaHeader(title: title, subtitle: subtitle),
          for (final (i, group)
              in groups.where((g) => g.isNotEmpty).indexed) ...[
            GlassMenuDivider(group: i > 0),
            for (final (j, item) in group.indexed) ...[
              if (j > 0) const GlassMenuDivider(),
              _ActionMenuRow(item: item, dismiss: false),
            ],
          ],
        ],
      ),
    );
  }

  /// Compact option list: no duplicated header, artwork or unnecessary icons.
  static Future<T?> showCompact<T>({
    required BuildContext context,
    required List<({T value, String label})> options,
    T? selected,
    String? title,
    String? subtitle,
    Offset? anchor,
    bool autoFloating = true,
    IconData? Function(T)? iconFor,
    bool Function(T)? badgeFor,
    bool contentNames = false,
  }) {
    return ZenMenuRoute.dropdown<T>(
      context: context,
      anchor: anchor,
      compactWidth: options.length <= 4 &&
          (title == null || title.trim().isEmpty) &&
          !contentNames,
      autoFloating: autoFloating,

      builder: (ctx) => _CompactMenu<T>(
        iconFor: iconFor,
        badgeFor: badgeFor,
        contentNames: contentNames,
        options: options,
        selected: selected,
        title: title,
        subtitle: subtitle,
      ),
    );
  }

  /// Media actions; the caller determines whether identifying artwork is needed.
  static Future<T?> show<T>({
    required BuildContext context,
    String? title,
    String? subtitle,
    String? coverUrl,
    String? previewDetail,
    VoidCallback? onPreviewTap,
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
    final sub = DropdownSubMenuScope.maybeOf(context);
    if (sub != null) {
      final done = Completer<T?>();
      sub.push(
        title: title ?? 'Options',
        builder: (_) => _GenericActionSheetContent<T>(
          title: title,
          subtitle: subtitle,
          coverUrl: coverUrl,
          isCircularCover: isCircularCover,
          isVideoCover: isVideoCover,
          showHeader: false,
          shareText: shareText,
          shareUrl: shareUrl,
          header: header,
          items: [
            for (final item in items)
              ZenDropdownItem(
                title: item.title,
                icon: item.icon,
                subtitle: item.subtitle,
                isDestructive: item.isDestructive,
                isSelected: item.isSelected,
                enabled: item.enabled,
                iconColor: item.iconColor,
                onInfo: item.onInfo,
                contentName: item.contentName,
                stayOpen: item.stayOpen,
                onTap: item.onTap == null
                    ? null
                    : () {
                        item.onTap!();
                        if (!done.isCompleted) done.complete(null);
                      },
              ),
          ],
        ),
      );
      return done.future;
    }
    return ZenMenuRoute.dropdown<T>(
      context: context,
      anchor: anchor,
      compactWidth: items.length <= 2 && header == null,
      autoFloating: autoFloating ?? (compact || anchor != null),
      builder: (_) => _GenericActionSheetContent<T>(
        title: title,
        subtitle: subtitle,
        coverUrl: coverUrl,
        isCircularCover: isCircularCover,
        isVideoCover: isVideoCover,
        showHeader: showHeader == true && (coverUrl == null || coverUrl.isEmpty),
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
    final current = track != null
        ? SettingsState.instance.effectiveLyricsProviderForTrack(track.id)
        : SettingsState.instance.preferredLyricsProvider;
    await show<void>(
      context: context,
      anchor: anchor,
      title: 'Lyrics Provider',
      subtitle: track != null
          ? 'Fetch & switch lyrics for "${track.title}"'
          : 'Preferred lyrics source',
      items: [
        for (final entry in LyricsService.providerLabels.entries)
          ZenDropdownItem(
            title: switch (entry.key) {
              'auto' => 'Auto',
              'youlyplus' => 'YouLy+',
              'lrc_red' => 'LRC.red',
              'lrclib' => 'LRCLIB',
              'simpmusic' => 'SimpMusic',
              _ => entry.value,
            },
            subtitle: switch (entry.key) {
              'auto' => 'Best sync',
              'youlyplus' => 'Apple · Word sync',
              'lrc_red' => 'Word sync',
              'lrclib' => 'Community',
              'simpmusic' => 'YouTube',
              _ => null,
            },
            icon: entry.key == 'auto'
                ? CupertinoIcons.wand_stars
                : CupertinoIcons.quote_bubble,
            isSelected: entry.key == current,
            onTap: () => chosen = entry.key,
          ),
      ],
    );
    if (chosen == null) return;
    if (track != null) {
      SettingsState.instance.setTrackLyricsProvider(track.id, chosen!);
    } else {
      SettingsState.instance.setPreferredLyricsProvider(chosen!);
    }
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
          body: ok
              ? 'Loaded from $label'
              : '$label has no matching lyrics for this track',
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
        builder: (ctx) => AdaptiveMenuBackdrop(
          sample: sample,
          child: _InputBottomSheetContent(
            title: title,
            subtitle: subtitle,
            initialValue: initialValue,
            hintText: hintText,
            confirmLabel: confirmLabel,
            icon: icon,
            maxLength: maxLength,
          ),
        ),
      ),
    );
  }

  /// Optional child menu for a row with an independent info button.
  static Future<void> showInfo(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<String> points,
    required IconData icon,
  }) {
    Widget buildInfoBody(BuildContext ctx, {required bool inSubMenu}) {
      final fg = Theme.of(ctx).colorScheme.onSurface;
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!inSubMenu) ...[
              _MenuMediaHeader(title: title, subtitle: subtitle),
              const GlassMenuDivider(),
            ] else if (subtitle.trim().isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13,
                      color: fg.withValues(alpha: .65),
                    ),
                  ),
                ),
              ),
            ],
            for (final point in points)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 9, 16, 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 16, color: fg.withValues(alpha: .65)),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        point,
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 14,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            if (!inSubMenu) ...[
              const GlassMenuDivider(),
              GlassMenuAction(
                label: 'Done',
                icon: CupertinoIcons.checkmark,
                onTap: () => Navigator.of(ctx).pop(),
              ),
            ],
          ],
        ),
      );
    }

    final sub = DropdownSubMenuScope.maybeOf(context);
    if (sub != null) {
      sub.push(
        title: title,
        builder: (ctx) => buildInfoBody(ctx, inSubMenu: true),
      );
      return Future<void>.value();
    }

    return ZenMenuRoute.dropdown<void>(
      context: context,
      autoFloating: true,
      builder: (ctx) => buildInfoBody(ctx, inSubMenu: false),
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

  /// Song actions and optional preview, shared by the player and library.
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
    bool showHeader = false,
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
    );

    return ZenMenuRoute.dropdown<void>(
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
      iconFor: (value) => options.firstWhere((o) => o.value == value).icon,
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
  }) {
    final sub = DropdownSubMenuScope.maybeOf(context);
    if (sub != null) {
      final done = Completer<T?>();
      sub.push(
        title: title ?? 'Select',
        builder: (ctx) => SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < options.length; i++) ...[
                if (i > 0) const GlassMenuDivider(),
                _PickerRow(
                  title: options[i].title,
                  subtitle: options[i].subtitle,
                  coverUrl: options[i].coverUrl,
                  icon: options[i].icon,
                  onTap: () {
                    Navigator.of(ctx, rootNavigator: true).pop();
                    if (!done.isCompleted) done.complete(options[i].value);
                  },
                ),
              ],
            ],
          ),
        ),
      );
      return done.future;
    }
    return ZenMenuRoute.dropdown<T>(
      context: context,
      anchor: anchor,
      maxHeightFraction: .70,
      autoFloating: false,
      builder: (ctx) => SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              _MenuMediaHeader(title: title),
              const Divider(height: .5, thickness: .5),
            ],
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const GlassMenuDivider(),
              _PickerRow(
                title: options[i].title,
                subtitle: options[i].subtitle,
                coverUrl: options[i].coverUrl,
                icon: options[i].icon,
                onTap: () => Navigator.of(ctx).pop(options[i].value),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Shows the Apple Music-styled playlist picker sheet.
  static Future<void> showPlaylistPicker(
    BuildContext context,
    Track track, {
    BuildContext? modalContext,
  }) => PlaylistSheets.showAdd(context, track, modalContext: modalContext);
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

    // Group by action, independent of translated or dynamic labels.
    final groups = <List<ZenDropdownItem>>[
      [
        ZenDropdownItem(
          title: 'Add to Playlist…',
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
      ],
      [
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
            icon: CupertinoIcons.text_insert,
            onTap: widget.onPlayNext ?? () => player?.playNext(effectiveTrack),
          ),
        if (!isVideoTrack)
          ZenDropdownItem(
            title: 'View Full Lyrics',
            icon: CupertinoIcons.text_quote,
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
        if (AlbumResolver.isVideoTrack(effectiveTrack))
          ZenDropdownItem(
            title: 'Show Music Video',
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
            title: 'Show Album',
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
      ],
      [
        ZenDropdownItem(
          title: _liked ? 'Unfavourite' : 'Favourite',
          icon: _liked ? CupertinoIcons.star_fill : CupertinoIcons.star,
          onTap: _handleLikeToggle,
        ),
        ZenDropdownItem(
          title: isSuppressed ? 'Undo Suggest Less' : 'Suggest Less Like This',
          subtitle: isSuppressed
              ? 'Hidden from suggestions · Tap to restore'
              : null,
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
      ],
      [
        ZenDropdownItem(
          title: 'Go to Artist',
          icon: CupertinoIcons.person,
          stayOpen:
              widget.onGoToArtist == null &&
              effectiveTrack.resolvedArtists.length > 1,
          onTap:
              widget.onGoToArtist ??
              () {
                final resolved = effectiveTrack.resolvedArtists;
                if (resolved.length > 1) {
                  ZenDropdown.show<void>(
                    context: context,
                    title: 'Artists',
                    items: [
                      for (final a in resolved)
                        ZenDropdownItem(
                          title: a.name,
                          icon: CupertinoIcons.person,
                          onTap: () => pushTabPage(
                            ArtistScreen(
                              artistName: a.name,
                              browseId: a.id.isNotEmpty ? a.id : null,
                            ),
                          ),
                        ),
                    ],
                  );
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
        if (isDownloaded)
          ZenDropdownItem(
            title: 'Downloaded',
            subtitle: downloadedItem?.formattedSize ?? '3.8 MB',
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
                ? 'Downloading Video'
                : 'Downloading',
            subtitle: '${(dl.getDownloadProgress(effectiveTrack.id) * 100).toInt()}%',
            progress: dl.getDownloadProgress(effectiveTrack.id),
            icon: effectiveTrack.isVideo
                ? CupertinoIcons.videocam_circle
                : CupertinoIcons.arrow_down_circle,
            iconColor: const Color(0xFFE11D48),
            onTap: () {},
          )
        else
          ZenDropdownItem(
            title: effectiveTrack.isVideo ? 'Download Video' : 'Download Song',
            subtitle: effectiveTrack.isVideo ? '~15.0 MB' : '~3.8 MB',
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
        if (!isVideoTrack)
          ZenDropdownItem(
            title: 'Lyrics Provider',
            subtitle: () {
              final eff = SettingsState.instance
                  .effectiveLyricsProviderForTrack(effectiveTrack.id);
              if (eff == 'auto') {
                final resolved = LyricsService.instance
                    .resolvedProviderLabelForTrack(effectiveTrack.id);
                return resolved != null ? 'Auto ($resolved)' : 'Auto';
              }
              return LyricsService.providerLabels[eff] ?? 'Auto';
            }(),
            icon: CupertinoIcons.wand_stars,
            stayOpen: true,
            onTap: () {
              ZenDropdown.showLyricsProviderPicker(
                context,
                track: effectiveTrack,
                player: player,
              );
            },
          ),
        ZenDropdownItem(
          title: 'Sleep Timer',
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
        if (widget.extraItems != null) ...widget.extraItems!,
        ZenDropdownItem(
          title: 'Report',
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
      ],
    ];

    final fg = MediaActionSurface.foregroundOf(context);
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.playbackQuality != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Text(
                'Playback quality · ${widget.playbackQuality}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'SF Pro',
                  fontSize: 12,
                  color: fg.withValues(alpha: .65),
                ),
              ),
            ),
          for (final (index, group) in groups.indexed) ...[
            if (index > 0) const GlassMenuDivider(group: true),
            for (final (i, item) in group.indexed) ...[
              if (i > 0) const GlassMenuDivider(),
              _ActionMenuRow(item: item),
            ],
          ],
        ],
      ),
    );
  }
}

class _ActionMenuRow extends StatelessWidget {
  const _ActionMenuRow({required this.item, this.dismiss = true});
  final bool dismiss;
  final ZenDropdownItem item;
  @override
  Widget build(BuildContext context) {
    return GlassMenuAction(
      label: item.title,
      subtitle: item.subtitle,
      selected: item.isSelected,
      destructive: item.isDestructive,
      icon: item.icon,
      onInfo: item.onInfo,
      contentName: item.contentName,
      progress: item.progress,
      onTap: !item.enabled || item.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              if (dismiss && !item.stayOpen) {
                Navigator.of(context, rootNavigator: true).pop();
              }
              item.onTap?.call();
            },
    );
  }
}

class _CompactMenu<T> extends StatelessWidget {
  const _CompactMenu({
    required this.options,
    this.iconFor,
    this.badgeFor,
    required this.contentNames,
    this.selected,
    this.title,
    this.subtitle,
  });
  final IconData? Function(T)? iconFor;
  final bool Function(T)? badgeFor;
  final bool contentNames;
  final String? title, subtitle;
  final List<({T value, String label})> options;
  final T? selected;
  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title?.trim().isNotEmpty == true) ...[
            _MenuMediaHeader(title: title!, subtitle: subtitle),
            const GlassMenuDivider(),
          ],
          for (final (i, opt) in options.indexed) ...[
            if (i > 0) const GlassMenuDivider(),
            GlassMenuAction(
              label: opt.label,
              icon: iconFor?.call(opt.value),
              badge: badgeFor?.call(opt.value) ?? false,
              contentName: contentNames,
              selected: selected != null && opt.value == selected,
              onTap: () => Navigator.of(context).pop(opt.value),
            ),
          ],
        ],
      ),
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
  });
  final String title;
  final String? url;
  final double size;
  final bool circular, video;
  @override
  Widget build(BuildContext context) {
    final width = video ? size * 16 / 9 : size;
    final fg = MediaActionSurface.foregroundOf(context);
    final fallback = ColoredBox(
      color: fg.withValues(alpha: .10),
      child: Center(
        child: Icon(
          (circular ? CupertinoIcons.person_fill : CupertinoIcons.music_note),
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
        placeholder: (_, _) => fallback,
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
        frameBuilder: (_, child, frame, _) => frame == null ? fallback : child,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(circular ? size / 2 : size * .117),
      child: SizedBox(width: width, height: size, child: image),
    );
  }
}

class _MenuMediaHeader extends StatelessWidget {
  const _MenuMediaHeader({
    required this.title,
    this.subtitle,
    this.coverUrl,
    this.circular = false,
    this.video = false,
  });
  final String title;
  final String? subtitle, coverUrl;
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
                  maxLines: 1,
                  softWrap: false,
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
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13,
                      color: fg.withValues(alpha: .85),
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
    final hasImage = coverUrl?.trim().isNotEmpty == true;
    return GlassMenuAction(
      label: title,
      subtitle: subtitle,
      onTap: onTap,
      contentName: true,
      leading: hasImage
          ? _MenuArtwork(title: title, url: coverUrl, size: 34)
          : null,
      icon: hasImage ? CupertinoIcons.chevron_forward : icon,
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
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.zero,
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
          for (final (i, item) in items.indexed) ...[
            if (i > 0)
              GlassMenuDivider(
                group: item.isDestructive != items[i - 1].isDestructive,
              ),
            _ActionMenuRow(item: item),
          ],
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
                          icon: Icon(CupertinoIcons.xmark, color: fg, size: 18),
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
