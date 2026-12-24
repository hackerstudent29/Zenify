import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';

import '../../models/artist_ref.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/library_store.dart';
import '../../services/media_router.dart';
import '../../services/settings_service.dart';
import '../../utils/media_normalizer.dart';
import '../../views/details/artist_screen.dart';
import '../../views/device/device_screen.dart';
import '../../views/shell_screen.dart' show ShellNavigationScope;
import '../zen.dart';
import 'monogram_avatar.dart';
import 'media_action_surface.dart';
import 'zen_menu_route.dart';

/// Apple Music-style navigation sheet displaying "Go to Artist" (one row per artist)
/// and validated "Go to Album" with high-res artwork, overriding the miniplayer, bottom dock,
/// and dynamic island as Layer 1 of the app.
class MediaNavigationSheet extends StatefulWidget {
  const MediaNavigationSheet({
    super.key,
    required this.artists,
    this.albumTitle,
    this.albumArtist,
    this.albumCoverUrl,
    this.albumBrowseId,
    this.initialTracks,
    required this.onOpenArtist,
    this.onOpenAlbum,
    this.onOpenValidatedAlbum,
    this.trackForResolution,
    this.excludeAlbumBrowseId,
    this.isVideo = false,
    this.isLandscape = false,
  });

  final List<ArtistRef> artists;
  final String? albumTitle;
  final String? albumArtist;
  final String? albumCoverUrl;
  final String? albumBrowseId;
  final List<Track>? initialTracks;
  final ValueChanged<ArtistRef> onOpenArtist;
  final VoidCallback? onOpenAlbum;
  final void Function(ValidatedAlbumResult album)? onOpenValidatedAlbum;
  final Track? trackForResolution;
  final String? excludeAlbumBrowseId;
  final bool isVideo;
  final bool isLandscape;

  /// Primary entrypoint to show the media navigation sheet across the entire application.
  static Future<void> show({
    required BuildContext context,
    Track? track,
    List<ArtistRef>? artists,
    String? artistName,
    String? albumTitle,
    String? albumArtist,
    String? albumCoverUrl,
    String? albumBrowseId,
    List<Track>? initialTracks,
    bool showAlbum = true,
    bool isVideo = false,
    String? excludeAlbumBrowseId,
    void Function(ArtistRef artist)? onOpenArtist,
    VoidCallback? onOpenAlbum,
    VoidCallback? onBeforeNavigate,
    bool landscape = false,
    Offset? anchor,
  }) async {
    final local = track ?? initialTracks?.firstOrNull;
    if (local != null && local.isLocal) {
      await DeviceScreen.showLocalNavigation(context, local, showAlbum: showAlbum, beforeOpen: onBeforeNavigate, fromPlayer: onBeforeNavigate != null);
      return;
    }
    HapticFeedback.lightImpact();
    // Dismiss any active dynamic island notification so it does not distract
    IslandNotifier.instance.dismiss();

    final callerNav = Navigator.of(context, rootNavigator: false);
    final rootNav = Navigator.of(context, rootNavigator: true);

    // Resolve artists cleanly
    List<ArtistRef> effectiveArtists = [];
    if (artists != null && artists.isNotEmpty) {
      for (final a in artists) {
        if (MediaNormalizer.splitArtistNames(a.name).length > 1) {
          effectiveArtists.addAll(ArtistRef.splitFromName(a.name, defaultImageUrl: a.imageUrl));
        } else {
          effectiveArtists.add(a);
        }
      }
    } else if (track != null && track.resolvedArtists.isNotEmpty) {
      for (final a in track.resolvedArtists) {
        if (MediaNormalizer.splitArtistNames(a.name).length > 1) {
          effectiveArtists.addAll(ArtistRef.splitFromName(a.name, defaultImageUrl: a.imageUrl));
        } else {
          effectiveArtists.add(a);
        }
      }
    } else if (artistName != null && artistName.trim().isNotEmpty) {
      effectiveArtists = ArtistRef.splitFromName(artistName);
    } else if (track != null && track.artist.trim().isNotEmpty) {
      effectiveArtists = ArtistRef.splitFromName(track.artist);
    }

    // Deduplicate by name
    final seen = <String>{};
    effectiveArtists = effectiveArtists.where((a) => seen.add(a.name.toLowerCase().trim())).toList();

    if (effectiveArtists.isEmpty) {
      effectiveArtists = [ArtistRef.fromName('Unknown Artist')];
    }

    // Video songs NEVER redirect to an album.
    final isVidTrack =
        isVideo ||
        (track != null && AlbumResolver.isVideoTrack(track));

    String? effectiveAlbum;
    if (showAlbum && !isVidTrack) {
      if (albumTitle != null &&
          albumTitle.trim().isNotEmpty &&
          AlbumResolver.isValidAlbumTitle(albumTitle)) {
        effectiveAlbum = albumTitle;
      } else if (track != null &&
          AlbumResolver.isValidAlbumTitle(track.album) &&
          !AlbumResolver.isSingleReleaseTitle(track.album)) {
        effectiveAlbum = track.album;
      }
    }

    final effectiveCover = albumCoverUrl ?? track?.coverUrl;
    final effectiveBrowseId =
        AlbumResolver.sanitizeAlbumBrowseId(albumBrowseId ?? track?.albumBrowseId);
    final effectiveAlbumArtist = albumArtist ??
        (track?.artist ?? (effectiveArtists.isNotEmpty ? effectiveArtists.first.name : ''));

    final isLandscape = landscape;

    Widget buildSheet(BuildContext sheetContext) => MediaNavigationSheet(
      artists: effectiveArtists,
      albumTitle: effectiveAlbum,
      albumArtist: effectiveAlbumArtist,
      albumCoverUrl: effectiveCover,
      albumBrowseId: effectiveBrowseId,
      initialTracks: initialTracks ?? (track != null ? [track] : null),
      trackForResolution: (!isVidTrack && showAlbum && effectiveAlbum == null)
          ? (track ??
                (initialTracks != null && initialTracks.isNotEmpty
                    ? initialTracks.first
                    : null))
          : null,
      excludeAlbumBrowseId: excludeAlbumBrowseId,
      isVideo: isVidTrack,
      isLandscape: isLandscape,
      onOpenArtist: (a) {
        Navigator.of(sheetContext).pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          onBeforeNavigate?.call();
          if (onOpenArtist != null) {
            onOpenArtist(a);
            return;
          }
          if (!context.mounted) return;
          final page = ArtistScreen(
            artistName: a.name,
            browseId: a.id.isNotEmpty && !a.id.contains('_') ? a.id : null,
            imageUrl: a.imageUrl,
          );
          if (!ShellNavigationScope.openPage(context, page)) {
            final nav = callerNav.mounted ? callerNav : rootNav;
            nav.push(
              ZenPageRoute(
                builder: (_) => page,
              ),
            );
          }
        });
      },
      onOpenValidatedAlbum: (showAlbum && !isVidTrack)
          ? (validated) {
              Navigator.of(sheetContext).pop();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                onBeforeNavigate?.call();
                if (!context.mounted) return;
                MediaRouter.openRelease(
                  context,
                  albumTitle: validated.title,
                  artistName: validated.artist,
                  coverUrl: validated.coverUrl,
                  browseId: validated.browseId,
                  initialTracks: validated.tracks,
                  isSingle: false,
                  useShellTab: true,
                );
              });
            }
          : null,
      onOpenAlbum: effectiveAlbum != null && !isVidTrack
          ? () {
              Navigator.of(sheetContext).pop();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                onBeforeNavigate?.call();
                if (onOpenAlbum != null) {
                  onOpenAlbum();
                  return;
                }
                if (!context.mounted) return;
                MediaRouter.openRelease(
                  context,
                  albumTitle: effectiveAlbum!,
                  artistName: effectiveAlbumArtist,
                  coverUrl: effectiveCover,
                  browseId: effectiveBrowseId,
                  initialTracks:
                      initialTracks ?? (track != null ? [track] : null),
                  isSingle: false,
                  isVideo: false,
                  useShellTab: true,
                );
              });
            }
          : null,
    );

    if (landscape) {
      await ZenMenuRoute.show<void>(
        context: context,
        anchor: anchor,
        autoFloating: true,
        maxHeightFraction: .75,
        builder: buildSheet,
      );
      return;
    }

    final reduceMotion =
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);

    await DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.27),
        isScrollControlled: true,
        enableDrag: true,
        sheetAnimationStyle: AnimationStyle(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 380),
          reverseDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 260),
        ),
        builder: buildSheet,
      ),
    );
  }

  @override
  State<MediaNavigationSheet> createState() => _MediaNavigationSheetState();
}

class _MediaNavigationSheetState extends State<MediaNavigationSheet> {
  final Map<String, String> _photos = {};
  final Map<String, String> _browseIds = {};
  final Map<String, String> _audience = {};
  ValidatedAlbumResult? _resolvedParentAlbum;

  @override
  void initState() {
    super.initState();
    for (final a in widget.artists) {
      if (a.imageUrl != null && a.imageUrl!.isNotEmpty) {
        _photos[a.name.toLowerCase()] = a.imageUrl!;
      }
      if (a.id.isNotEmpty && !a.id.contains('_')) {
        _browseIds[a.name.toLowerCase()] = a.id;
      }
    }
    _resolveMissingArtistImages();
    _resolveParentAlbumIfNeeded();
  }

  void _resolveParentAlbumIfNeeded() {
    if (widget.isVideo) return;
    if (widget.albumTitle != null && widget.albumTitle!.trim().isNotEmpty) {
      return;
    }
    final tr = widget.trackForResolution;
    if (tr == null) return;
    AlbumResolver.resolveValidatedParentAlbumForTrack(
      tr,
      excludeBrowseId: widget.excludeAlbumBrowseId,
    ).then((res) {
      if (mounted && res != null) {
        setState(() => _resolvedParentAlbum = res);
      }
    }).catchError((_) {});
  }

  void _resolveMissingArtistImages() {
    for (final a in widget.artists) {
      final key = a.name.toLowerCase();
      if (_photos[key] == null || _photos[key]!.isEmpty || _audience[key] == null) {
        final browseId = a.id.isNotEmpty && !a.id.contains('_') ? a.id : null;
        ArtistService.instance.getArtist(a.name, browseId: browseId).then((profile) {
          if (mounted && profile != null) {
            setState(() {
              _audience[key] = profile.monthlyAudience ?? profile.subscriberCount;
              if (profile.imageUrl.isNotEmpty && (_photos[key]?.isNotEmpty != true)) {
                _photos[key] = profile.imageUrl;
              }
            });
          }
        }).catchError((_) {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final explicit = !widget.isVideo && widget.albumTitle?.trim().isNotEmpty == true && widget.onOpenAlbum != null;
    final validated = !widget.isVideo ? _resolvedParentAlbum : null;
    final fg = MediaActionSurface.foregroundOf(context);
    final content = SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(0, widget.isLandscape ? 4 : 8, 0, widget.isLandscape ? 4 : 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.isLandscape)
            Center(
              child: Container(
                width: 34,
                height: 4,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          for (final artist in widget.artists) _buildArtistRow(artist),
          if (explicit || (validated != null && widget.onOpenValidatedAlbum != null))
            Divider(
              height: 1,
              thickness: 0.5,
              indent: 16,
              endIndent: 16,
              color: fg.withValues(alpha: 0.09),
            ),
          if (explicit)
            _buildAlbumRow(
              title: widget.albumTitle!,
              coverUrl: widget.albumCoverUrl ?? '',
              onTap: widget.onOpenAlbum!,
            )
          else if (validated != null && widget.onOpenValidatedAlbum != null)
            _buildAlbumRow(
              title: validated.title,
              coverUrl: validated.coverUrl,
              onTap: () => widget.onOpenValidatedAlbum!(validated),
            ),
        ],
      ),
    );

    if (widget.isLandscape) return content;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: MediaActionSurface(
        allowAdaptive: false,
        radius: BorderRadius.circular(29),
        maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        child: content,
      ),
    );
  }

  Widget _buildArtistRow(ArtistRef artist) {
    final key = artist.name.toLowerCase();
    final photo = _photos[key] ?? artist.imageUrl ?? '';
    final resolved = ArtistRef(id: _browseIds[key] ?? artist.id, name: artist.name, imageUrl: photo);
    final followed = LibraryStore.instance.isFollowing(artist.name);
    final fg = MediaActionSurface.foregroundOf(context);
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        Expanded(child: InkWell(onTap: () => widget.onOpenArtist(resolved),
          child: Row(children: [
            _art(artist.name, photo, circular: true), const SizedBox(width: 12),
            Expanded(child: _labels(artist.name, _audience[key]?.isNotEmpty == true ? _audience[key]! : 'Artist')),
          ]))),
        const SizedBox(width: 8),
        Semantics(button: true, selected: followed, child: IconPressRipple(
          child: InkWell(splashFactory: NoSplash.splashFactory, highlightColor: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            onTap: () { HapticFeedback.selectionClick(); LibraryStore.instance.toggleFollow(artist.name, photo); setState(() {}); },
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: (followed ? Zen.rose : fg).withValues(alpha: .14)),
              child: Icon(followed ? CupertinoIcons.star_fill : CupertinoIcons.star, semanticLabel: followed ? 'Unfollow' : 'Follow', size: 17, color: followed ? Zen.rose : fg)),
          ),
        )),
        const SizedBox(width: 4),
        InkWell(onTap: () => widget.onOpenArtist(resolved), child: Padding(padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3), child: Icon(CupertinoIcons.chevron_forward, size: 18, color: fg.withValues(alpha: .6)))),
      ]));
  }

  Widget _art(String title, String url, {bool circular = false}) {
    final fg = MediaActionSurface.foregroundOf(context);
    final fallback = circular ? MonogramAvatar(name: title, size: 48, isCircle: true)
      : ColoredBox(color: fg.withValues(alpha: .10), child: Icon(CupertinoIcons.music_albums, color: fg.withValues(alpha: .6)));
    return ClipRRect(borderRadius: BorderRadius.circular(circular ? 24 : 6), child: SizedBox(width: 48, height: 48,
      child: url.isEmpty ? fallback : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover,
        memCacheWidth: (48 * MediaQuery.devicePixelRatioOf(context)).ceil(),
        fadeInDuration: const Duration(milliseconds: 100), placeholder: (_, _) => fallback, errorWidget: (_, _, _) => fallback)));
  }

  Widget _labels(String title, String sub) {
    final fg = MediaActionSurface.foregroundOf(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'SF Pro', fontSize: 15, fontWeight: FontWeight.w600, color: fg)),
      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'SF Pro', fontSize: 12.5, color: fg.withValues(alpha: .65))),
    ]);
  }

  Widget _buildAlbumRow({required String title, required String coverUrl, required VoidCallback onTap}) =>
      InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(children: [
        _art(title, coverUrl), const SizedBox(width: 12), Expanded(child: _labels(title, 'Album')),
        Icon(CupertinoIcons.chevron_forward, size: 18, color: MediaActionSurface.foregroundOf(context).withValues(alpha: .65)),
      ])));
}
