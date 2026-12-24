import 'dart:async';
import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoIcons,
        CupertinoPageRoute,
        CupertinoSliverRefreshControl;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:provider/provider.dart';

import '../../design_system/widgets/album_playlist_cards.dart';
import '../../design_system/widgets/favourite_songs_artwork.dart';
import '../../data/datasources/catalog_datasource.dart';
import '../../design_system/tokens/app_typography.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/playlist_sheets.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/zen_search_field.dart';
import '../../design_system/zen.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/auth_state.dart';
import '../../services/dock_visibility.dart';
import '../../services/download_service.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../../services/youtube_link_importer.dart';
import '../../utils/media_normalizer.dart';
import '../details/album_screen.dart';
import '../../services/artist_service.dart';
import '../details/artist_screen.dart';
import '../details/release_page_motion.dart';
import '../insights/insights_screen.dart';
import '../profile/profile_screen.dart';

/* ═══════════════════════════════════════════════════════════════════
 *  Tokens (Apple Music look: pure black, rose accent, hairlines)
 * ═══════════════════════════════════════════════════════════════════ */
const _rose = Color(0xFFFA2D48);
const _fill = Color(0x1FFFFFFF); // white 12%
const _hair = Color(0x26FFFFFF); // separators
const _sub = Color(0x99EBEBF5); // secondary label

/// Slightly under-damped spring: settles fast with a tiny, natural overshoot.
const _springD = SpringDescription(mass: 1, stiffness: 380, damping: 26);

void _spring(AnimationController c, double to, {double v = 0}) {
  c.animateWith(SpringSimulation(_springD, c.value, to, v));
}

TextStyle _t(
  double size, {
  FontWeight w = FontWeight.w400,
  Color c = Colors.white,
  double? ls,
}) => AppTypography.headline.copyWith(
  fontSize: size,
  fontWeight: w,
  color: c,
  letterSpacing: ls,
);

String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

double _collectionGridInset(BuildContext context) =>
    AlbumPlaylistCards.classic(context)
    ? AlbumPlaylistCards.grid(MediaQuery.sizeOf(context).width).inset
    : 20;

SliverGridDelegateWithFixedCrossAxisCount _gridDelegate(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final textHeight = MediaQuery.textScalerOf(context).scale(42) + 16;
  if (AlbumPlaylistCards.classic(context)) {
    final grid = AlbumPlaylistCards.grid(width);
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: grid.columns,
      crossAxisSpacing: AlbumPlaylistCards.gap,
      mainAxisSpacing: AlbumPlaylistCards.gap,
      mainAxisExtent: grid.width + textHeight,
    );
  }
  final inset = _collectionGridInset(context);
  final tileWidth = math.max(0.0, (width - inset * 2 - 16) / 2);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    crossAxisSpacing: 16,
    mainAxisSpacing: 16,
    mainAxisExtent: tileWidth + textHeight,
  );
}

bool _looksLikeLink(String text) {
  final q = text.toLowerCase().trim();
  return q.startsWith('http://') ||
      q.startsWith('https://') ||
      q.contains('youtube.com') ||
      q.contains('youtu.be') ||
      q.contains('spotify.com') ||
      q.contains('apple.com') ||
      q.contains('jiosaavn.com');
}

enum _Sort {
  recent('Recently Added'),
  title('Title'),
  artist('Artist');

  const _Sort(this.label);
  final String label;
}

enum _Cat {
  liked('Favourite Songs', CupertinoIcons.star_fill),
  albums('Albums', Icons.album_rounded),
  artists('Artists', Icons.mic_external_on_rounded),
  playlists('Playlists', Icons.queue_music_rounded),
  downloaded('Downloaded', CupertinoIcons.arrow_down_circle_fill),
  replay('Replay', CupertinoIcons.sparkles);

  const _Cat(this.label, this.icon);
  final String label;
  final IconData icon;
}

/* ═══════════════════════════════════════════════════════════════════
 *  Spring primitives
 * ═══════════════════════════════════════════════════════════════════ */

/// Pulses its child with a spring whenever [trigger] changes
/// (like heart, follow pill, add/check toggles).
class _Bump extends StatefulWidget {
  const _Bump({required this.trigger, required this.child});
  final Object? trigger;
  final Widget child;

  @override
  State<_Bump> createState() => _BumpState();
}

class _BumpState extends State<_Bump> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  @override
  void didUpdateWidget(covariant _Bump old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) {
      _c.value = 0.78;
      _spring(_c, 1, v: 5);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (_, ch) => Transform.scale(scale: _c.value, child: ch),
  );
}

/// One-shot staggered spring entrance (rise + fade + scale).
class _SpringAppear extends StatefulWidget {
  const _SpringAppear({required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  State<_SpringAppear> createState() => _SpringAppearState();
}

class _SpringAppearState extends State<_SpringAppear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.index >= 10) {
      _c.value = 1;
    } else {
      _timer = Timer(Duration(milliseconds: 35 * widget.index), () {
        if (mounted) _spring(_c, 1);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, ch) {
        final v = _c.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0).toDouble(),
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 18),
            child: Transform.scale(scale: 0.94 + 0.06 * v, child: ch),
          ),
        );
      },
    );
  }
}

/* ═══════════════════════════════════════════════════════════════════
 *  Shared actions
 * ═══════════════════════════════════════════════════════════════════ */
void _play(BuildContext c, List<Track> l, int i) {
  if (l.isEmpty) return;
  HapticFeedback.lightImpact();
  final startIdx = i.clamp(0, l.length - 1);
  final ctx = PlaybackContext(
    type: PlaybackContextType.library,
    id: 'library',
    tracks: l,
    startTrack: l[startIdx],
  );
  c.read<PlayerState>().setQueue(
    l,
    startIndex: startIdx,
    collectionLocked: true,
    context: ctx,
  );
}

void _shuffle(BuildContext c, List<Track> l) {
  if (l.isEmpty) return;
  HapticFeedback.lightImpact();
  final ctx = PlaybackContext(
    type: PlaybackContextType.library,
    id: 'library',
    tracks: l,
    startTrack: l.first,
  );
  c.read<PlayerState>().setQueue(
    l,
    startIndex: 0,
    shuffle: true,
    collectionLocked: true,
    context: ctx,
  );
}

Future<T?> _push<T>(BuildContext c, Widget page, {bool modal = false}) {
  HapticFeedback.selectionClick();
  return Navigator.of(
    c,
  ).push(ZenPageRoute<T>(builder: (_) => page, fullscreenDialog: modal));
}

void _openArtist(BuildContext c, String name) =>
    _push(c, ArtistScreen(artistName: MediaNormalizer.stripIdNoise(name)));

void _openAlbum(BuildContext c, String title, String artist, String cover) {
  final isSing = AlbumResolver.isSingleReleaseTitle(title);
  _push(
    c,
    AlbumScreen(
      albumTitle: MediaNormalizer.stripIdNoise(title),
      artistName: MediaNormalizer.stripIdNoise(artist),
      coverUrl: cover,
      isSingle: isSing,
    ),
  );
}

Future<bool> _confirm(
  BuildContext c, {
  required String title,
  required String message,
  required String action,
}) => ZenDropdown.showConfirmSheet(
  context: c,
  title: title,
  message: message,
  confirmLabel: action,
);

Future<void> _playlistCreateMenu(BuildContext context, {Offset? anchor}) async {
  final action = await ZenDropdown.showCompact<String>(
    context: context,
    anchor: anchor,
    options: const [
      (value: 'new', label: 'New Playlist'),
      (value: 'import', label: 'Import Link'),
    ],
  );
  if (!context.mounted) return;
  switch (action) {
    case 'new':
      await _createPlaylist(context);
      break;
    case 'import':
      await _importPlaylist(context);
      break;
  }
}

class _PlaylistCreateButton extends StatelessWidget {
  const _PlaylistCreateButton();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Create playlist',
      child: DynamicIslandActionButton(
        icon: SFIcons.sf_plus,
        size: rootPageUnit(context, 32),
        iconSize: rootPageUnit(context, 17),
        onTap: () =>
            _playlistCreateMenu(context, anchor: ZenDropdown.anchorOf(context)),
      ),
    );
  }
}

Future<UserPlaylist?> _createPlaylist(BuildContext c, {Track? first}) async {
  final n = await PlaylistSheets.showCreate(c);
  if (n == null || n.isEmpty || !c.mounted) return null;
  final store = LibraryStore.instance;
  final p = store.createPlaylist(n, first: first);
  HapticFeedback.mediumImpact();
  _push(c, _PlaylistPage(p));
  return p;
}

Future<void> _importPlaylist(
  BuildContext context, {
  UserPlaylist? targetPlaylist,
}) async {
  HapticFeedback.lightImpact();

  final reduceMotion = MediaQuery.disableAnimationsOf(context);

  final imported = await DockVisibility.runModal<UserPlaylist?>(
    () => showModalBottomSheet<UserPlaylist>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.27),
      sheetAnimationStyle: AnimationStyle(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 260),
        reverseDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
      ),
      builder: (_) => _ImportLinkBottomSheetContent(
        targetPlaylist: targetPlaylist,
      ),
    ),
  );

  if (imported != null &&
      context.mounted &&
      targetPlaylist == null) {
    _push(context, _PlaylistPage(imported));
  }
}

class _ImportLinkBottomSheetContent extends StatefulWidget {
  const _ImportLinkBottomSheetContent({
    this.targetPlaylist,
  });

  final UserPlaylist? targetPlaylist;

  @override
  State<_ImportLinkBottomSheetContent> createState() =>
      _ImportLinkBottomSheetContentState();
}

class _ImportLinkBottomSheetContentState
    extends State<_ImportLinkBottomSheetContent> {

  final _linkController = TextEditingController();
  final _nameController = TextEditingController();
  final _linkFocus = FocusNode();

  static const _accent = _rose;

  bool _existing = false;
  bool _loading = false;

  String? _selectedId;
  String? _error;

  UserPlaylist? _imported;
  int _importedCount = 0;
  int _requestGeneration = 0;
  bool _autoFocused = false;

  bool get _locked => widget.targetPlaylist != null;

  @override
  void initState() {
    super.initState();

    final playlists = LibraryStore.instance.playlists;

    _existing = _locked;

    _selectedId = widget.targetPlaylist?.id ??
        (playlists.isNotEmpty ? playlists.first.id : null);

    _linkController.addListener(_refresh);
    _nameController.addListener(_refresh);
  }

  void _refresh() {
    if (mounted && _error != null) {
      setState(() => _error = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_autoFocused) return;
    _autoFocused = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_loading && _imported == null) {
          _linkFocus.requestFocus();
        }
      });
    } else {
      void onStatus(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          anim.removeStatusListener(onStatus);
          if (mounted && !_loading && _imported == null) {
            _linkFocus.requestFocus();
          }
        }
      }
      anim.addStatusListener(onStatus);
    }
  }

  @override
  void dispose() {
    _requestGeneration++;
    _linkController.dispose();
    _nameController.dispose();
    _linkFocus.dispose();
    super.dispose();
  }

  Duration _duration(BuildContext context, int milliseconds) {
    return MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Duration(milliseconds: milliseconds);
  }

  String? get _platform {
    final text = _linkController.text.trim().toLowerCase();

    if (text.contains('music.youtube.com')) {
      return 'YouTube Music';
    }

    if (text.contains('youtube.com') ||
        text.contains('youtu.be')) {
      return 'YouTube';
    }

    if (text.contains('spotify.com') ||
        text.startsWith('spotify:')) {
      return 'Spotify';
    }

    if (text.contains('music.apple.com')) {
      return 'Apple Music';
    }

    if (text.contains('jiosaavn.com')) {
      return 'JioSaavn';
    }

    final raw = _linkController.text.trim();

    if (RegExp(r'^(PL|VLPL|RD|VLRD|OLAK|MPREb_|LM|LL)')
        .hasMatch(raw)) {
      return 'YouTube Music';
    }

    return null;
  }

  bool get _canImport {
    return !_loading &&
        _linkController.text.trim().isNotEmpty &&
        (!_existing || _selectedId != null);
  }

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData(
        Clipboard.kTextPlain,
      );

      if (!mounted || _loading) return;

      final text = data?.text?.trim() ?? '';

      if (text.isEmpty) {
        setState(() => _error = 'Clipboard is empty.');
        return;
      }

      _linkController.text = text;
      HapticFeedback.selectionClick();

    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to access clipboard.');
      }
    }
  }

  void _cancel() {
    _requestGeneration++;

    if (_loading) {
      setState(() => _loading = false);
      return;
    }

    Navigator.of(context, rootNavigator: true).pop(_imported);
  }

  Future<void> _submit() async {
    if (!_canImport) return;

    final store = LibraryStore.instance;

    if (_existing &&
        store.playlistById(_selectedId!) == null) {
      setState(() {
        _error = 'Please select an available playlist.';
      });
      return;
    }

    FocusScope.of(context).unfocus();

    final generation = ++_requestGeneration;
    final link = _linkController.text.trim();
    final customName = _nameController.text.trim();
    final existing = _existing;
    final targetId = _selectedId;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await YouTubeLinkImporter.instance.resolve(link);

      if (!mounted || generation != _requestGeneration) {
        return;
      }

      if (result == null || result.tracks.isEmpty) {
        setState(() {
          _loading = false;
          _error =
              'Could not fetch tracks. Check whether the playlist is public.';
        });
        return;
      }

      UserPlaylist? playlist;

      if (existing && targetId != null) {
        if (store.playlistById(targetId) == null) {
          setState(() {
            _loading = false;
            _error = 'The selected playlist is no longer available.';
          });
          return;
        }

        store.addTracksToPlaylist(targetId, result.tracks);
        playlist = store.playlistById(targetId);
      } else {
        playlist = store.importPlaylist(
          customName.isEmpty ? result.title : customName,
          result.tracks,
        );
      }

      HapticFeedback.mediumImpact();

      setState(() {
        _imported = playlist;
        _importedCount = result.tracks.length;
        _loading = false;
      });

    } catch (_) {
      if (!mounted || generation != _requestGeneration) {
        return;
      }

      setState(() {
        _loading = false;
        _error = 'Unable to import playlist. Please try again.';
      });
    }
  }

  TextStyle _text(
    Color color,
    double size, {
    FontWeight weight = FontWeight.w400,
  }) {
    return TextStyle(
      fontFamily: 'SF Pro',
      color: color,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: -.2,
    );
  }

  Widget _group(Color fg, List<Widget> children) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: fg.withValues(alpha: .065),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: fg.withValues(alpha: .08),
          width: .7,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _divider(Color fg) {
    return Divider(
      height: 1,
      thickness: .6,
      color: fg.withValues(alpha: .10),
      indent: 13,
    );
  }

  Widget _label(Color fg, String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 9, bottom: 7),
      child: Text(
        label,
        style: _text(fg.withValues(alpha: .60), 12),
      ),
    );
  }

  Widget _press(
    BuildContext context, {
    required Widget child,
    required VoidCallback? onTap,
  }) {
    if (onTap == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: child,
    );
  }

  Widget _choice(
    BuildContext context,
    Color fg, {
    required String label,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      child: _press(
        context,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 11,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: _text(
                    selected ? _accent : fg,
                    14,
                    weight: selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),

              AnimatedContainer(
                duration: _duration(context, 240),
                curve: Curves.easeOutCubic,
                width: 21,
                height: 21,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? _accent
                      : Colors.transparent,
                  border: Border.all(
                    color: selected
                        ? _accent
                        : fg.withValues(alpha: .25),
                    width: 1.2,
                  ),
                ),
                child: AnimatedScale(
                  scale: selected ? 1 : 0,
                  duration: _duration(context, 250),
                  curve: Curves.easeOutBack,
                  child: const Icon(
                    CupertinoIcons.checkmark_alt,
                    color: Colors.white,
                    size: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(
    BuildContext context,
    Color fg,
    String label, {
    required VoidCallback? onTap,
    bool primary = false,
  }) {
    final enabled = onTap != null;

    return Semantics(
      button: true,
      enabled: enabled,
      child: _press(
        context,
        onTap: onTap,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : .38,
          duration: _duration(context, 180),
          child: Container(
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fg.withValues(
                alpha: primary ? .10 : .075,
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              label,
              style: _text(
                primary ? _accent : fg,
                15,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _linkField(BuildContext context, Color fg) {
    return _group(fg, [
      Padding(
        padding: const EdgeInsets.fromLTRB(13, 4, 7, 4),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _linkController,
                focusNode: _linkFocus,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                cursorColor: _accent,
                style: _text(fg, 14),
                decoration: InputDecoration(
                  hintText: 'Paste playlist URL',
                  hintStyle: _text(
                    fg.withValues(alpha: .43),
                    14,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 15,
                  ),
                ),
                onSubmitted: (_) {
                  if (_canImport) _submit();
                },
              ),
            ),

            const SizedBox(width: 8),

            _press(
              context,
              onTap: _paste,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: .09),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Paste',
                  style: _text(
                    _accent,
                    13,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  Widget _platformStatus(
    BuildContext context,
    Color fg,
  ) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _linkController,
      builder: (context, _, _) {
        final platform = _platform;

        return Padding(
          padding: const EdgeInsets.fromLTRB(9, 8, 9, 17),
          child: AnimatedSwitcher(
            duration: _duration(context, 180),
            child: Row(
              key: ValueKey(platform),
              children: [
                if (platform != null) ...[
                  Container(
                    width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: _accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
            ],

            Expanded(
              child: Text(
                platform != null
                    ? '$platform · Link detected'
                    : 'YouTube, Spotify, Apple Music or JioSaavn',
                style: _text(
                  fg.withValues(alpha: .57),
                  11.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
      },
    );
  }

  Future<void> _choosePlaylist(BuildContext context) async {
    final playlists = LibraryStore.instance.playlists;

    if (playlists.isEmpty) return;

    final selected = await ZenDropdown.showCompact<String>(
      context: context,
      anchor: ZenDropdown.anchorOf(context),
      contentNames: true,
      selected: _selectedId,
      options: [
        for (final p in playlists)
          (value: p.id, label: p.name),
      ],
    );

    if (!mounted || selected == null) return;

    setState(() => _selectedId = selected);
  }

  Widget _destination(BuildContext context, Color fg) {
    final playlists = LibraryStore.instance.playlists;

    final selected = _selectedId == null
        ? null
        : LibraryStore.instance.playlistById(_selectedId!);

    return _group(fg, [
      if (!_locked) ...[
        _choice(
          context,
          fg,
          label: 'New playlist',
          selected: !_existing,
          onTap: () {
            setState(() {
              _existing = false;
              _error = null;
            });
          },
        ),

        _divider(fg),

        _choice(
          context,
          fg,
          label: 'Existing playlist',
          selected: _existing,
          onTap: playlists.isEmpty
              ? null
              : () {
                  setState(() {
                    _existing = true;
                    _selectedId ??= playlists.first.id;
                    _error = null;
                  });
                },
        ),

        _divider(fg),
      ],

      AnimatedSize(
        duration: _duration(context, 280),
        curve: Curves.easeOutCubic,
        child: AnimatedSwitcher(
          duration: _duration(context, 200),
          child: !_existing
              ? Padding(
                  key: const ValueKey('new'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                  ),
                  child: Row(
                    children: [
                      Text('Name', style: _text(fg, 14)),

                      const SizedBox(width: 12),

                      Expanded(
                        child: TextField(
                          controller: _nameController,
                          textAlign: TextAlign.end,
                          cursorColor: _accent,
                          textCapitalization:
                              TextCapitalization.words,
                          style: _text(fg, 14),
                          decoration: InputDecoration(
                            hintText: 'Original playlist name',
                            hintStyle: _text(
                              fg.withValues(alpha: .45),
                              13,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(
                              vertical: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : Builder(
                  key: const ValueKey('existing'),
                  builder: (anchorContext) => _press(
                    anchorContext,
                    onTap: _locked
                        ? null
                        : () => _choosePlaylist(anchorContext),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 15,
                      ),
                      child: Row(
                        children: [
                          Text(
                            'Playlist',
                            style: _text(fg, 14),
                          ),

                          const SizedBox(width: 12),

                          Expanded(
                            child: Text(
                              selected?.name ??
                                  'Choose playlist',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: _text(
                                fg.withValues(alpha: .75),
                                14,
                              ),
                            ),
                          ),

                          if (!_locked) ...[
                            const SizedBox(width: 8),
                            Icon(
                              CupertinoIcons.chevron_down,
                              size: 12,
                              color: fg.withValues(alpha: .55),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    ]);
  }

  Widget _progress(Color fg) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 25),
      child: Column(
        children: [
          Text(
            'Importing playlist…',
            style: _text(
              fg,
              19,
              weight: FontWeight.w600,
            ),
          ),

          const SizedBox(height: 7),

          Text(
            'Fetching playlist and tracks',
            style: _text(
              fg.withValues(alpha: .60),
              13,
            ),
          ),

          const SizedBox(height: 22),

          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              minHeight: 5,
              backgroundColor: fg.withValues(alpha: .10),
              valueColor: const AlwaysStoppedAnimation(_accent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _success(Color fg) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 25),
      child: Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: .7, end: 1),
            duration: _duration(context, 380),
            curve: Curves.easeOutBack,
            builder: (_, scale, child) => Transform.scale(
              scale: scale,
              child: child,
            ),
            child: const Icon(
              CupertinoIcons.checkmark_circle_fill,
              color: _accent,
              size: 42,
            ),
          ),

          const SizedBox(height: 14),

          Text(
            'Playlist imported',
            style: _text(
              fg,
              20,
              weight: FontWeight.w600,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            '${_imported?.name ?? 'Playlist'} · '
            '$_importedCount tracks fetched',
            textAlign: TextAlign.center,
            style: _text(
              fg.withValues(alpha: .65),
              13,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: RepaintBoundary(
          child: MediaActionSurface(
            allowAdaptive: false,
            radius: BorderRadius.circular(29),
            maxHeight: MediaQuery.sizeOf(context).height * 0.90,
            child: Builder(
            builder: (surfaceContext) {
              final fg = MediaActionSurface.foregroundOf(
                surfaceContext,
              );

              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  14, 10, 14, 14,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [

                    Center(
                      child: Container(
                        width: 34,
                        height: 4,
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: .28),
                          borderRadius:
                              BorderRadius.circular(4),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _locked
                                ? 'Add from Link'
                                : 'Import Playlist',
                            style: _text(
                              fg,
                              20,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),

                        _press(
                          surfaceContext,
                          onTap: () {
                            _requestGeneration++;

                            Navigator.of(
                              context,
                              rootNavigator: true,
                            ).pop(_imported);
                          },
                          child: Container(
                            height: 34,
                            width: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: fg.withValues(alpha: .08),
                            ),
                            child: Icon(
                              CupertinoIcons.xmark,
                              color: fg.withValues(alpha: .75),
                              size: 14,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: _duration(surfaceContext, 220),
                      curve: Curves.easeOutCubic,
                      builder: (_, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(0, (1 - t) * 8),
                          child: child,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          RepaintBoundary(
                            child: AnimatedSize(
                        duration: _duration(context, 280),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: AnimatedSwitcher(
                          duration: _duration(context, 200),
                          transitionBuilder: (child, animation) {
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, .03),
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            );
                          },
                          child: _imported != null
                              ? KeyedSubtree(
                                  key: const ValueKey('success'),
                                  child: _success(fg),
                                )
                              : _loading
                                  ? KeyedSubtree(
                                      key: const ValueKey('loading'),
                                      child: _progress(fg),
                                    )
                                  : Column(
                                      key: const ValueKey('form'),
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _label(fg, 'Playlist link'),

                                        _linkField(
                                          surfaceContext,
                                          fg,
                                        ),

                                        _platformStatus(
                                          surfaceContext,
                                          fg,
                                        ),

                                        _label(fg, 'Import to'),

                                        _destination(
                                          surfaceContext,
                                          fg,
                                        ),

                                        if (_error != null)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(
                                              top: 12,
                                              left: 8,
                                            ),
                                            child: Text(
                                              _error!,
                                              style: _text(
                                                _accent,
                                                12,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    Row(
                      children: [
                        if (_imported == null) ...[
                          Expanded(
                            child: _pill(
                              surfaceContext,
                              fg,
                              'Cancel',
                              onTap: _cancel,
                            ),
                          ),

                          const SizedBox(width: 9),
                        ],

                        Expanded(
                          flex: 2,
                          child: ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _linkController,
                            builder: (_, _, _) => _pill(
                              surfaceContext,
                              fg,
                              _imported != null
                                  ? 'Done'
                                  : _loading
                                      ? 'Importing…'
                                      : 'Import',
                              primary: true,
                              onTap: _imported != null
                                  ? () => Navigator.of(
                                        context,
                                        rootNavigator: true,
                                      ).pop(_imported)
                                  : _canImport
                                      ? _submit
                                      : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        ),
      ),
    );
  }
}

/// Long-press / ellipsis menu for any song.
Future<void> _trackActions(
  BuildContext c,
  Track t, {
  Offset? anchor,
  List<ZenDropdownItem>? extraItems,
}) => ZenDropdown.showTrackMenu(
  context: c,
  track: t,
  anchor: anchor,
  extraItems: extraItems,
);

Future<void> _playlistMenu(
  BuildContext c,
  UserPlaylist p, {
  bool inDetail = false,
  VoidCallback? onEdit,
  Offset? anchor,
}) async {
  HapticFeedback.mediumImpact();
  final store = LibraryStore.instance;
  final tracks = store.playlistTracks(p);
  final firstCover = tracks.isNotEmpty ? tracks.first.coverUrl : null;
  await ZenDropdown.show<void>(
    context: c,
    title: p.name,
    showHeader: !inDetail,
    autoFloating: inDetail,
    anchor: anchor,
    subtitle: _n(tracks.length, 'Song', 'Songs'),
    coverUrl: firstCover,
    shareText: '${p.name} playlist on Zenify',
    shareUrl: 'https://zenify.app/playlist/${Uri.encodeComponent(p.name)}',
    items: [
      if (tracks.isNotEmpty)
        ZenDropdownItem(
          title: 'Play',
          icon: CupertinoIcons.play_fill,
          onTap: () => _play(c, tracks, 0),
        ),
      if (tracks.isNotEmpty)
        ZenDropdownItem(
          title: 'Shuffle',
          icon: CupertinoIcons.shuffle,
          onTap: () => _shuffle(c, tracks),
        ),
      if (tracks.isNotEmpty) ...[
        () {
          final dl = DownloadService.instance;
          final allDl = tracks.every((t) => dl.isDownloaded(t.id));
          final someDownloading = tracks.any((t) => dl.isDownloading(t.id));
          if (allDl) {
            return ZenDropdownItem(
              title: 'Remove Downloads',
              subtitle: '${tracks.length} songs stored offline',
              icon: CupertinoIcons.arrow_down_circle_fill,
              isDestructive: true,
              onTap: () async {
                for (final t in tracks) {
                  await dl.deleteDownload(t.id);
                }
                HapticFeedback.lightImpact();
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'del_playlist_dl_${DateTime.now().millisecondsSinceEpoch}',
                    title: 'Downloads Removed',
                    body: '${p.name} removed from offline storage',
                    leading: const Icon(
                      CupertinoIcons.trash,
                      color: Colors.white70,
                      size: 18,
                    ),
                  ),
                );
              },
            );
          } else if (someDownloading) {
            return ZenDropdownItem(
              title: 'Downloading Playlist…',
              subtitle: 'Saving tracks for offline playback',
              icon: CupertinoIcons.arrow_down_circle,
              iconColor: const Color(0xFFE11D48),
              onTap: () {},
            );
          } else {
            return ZenDropdownItem(
              title: 'Download Playlist',
              subtitle: '~${(tracks.length * 3.8).toStringAsFixed(0)} MB',
              icon: CupertinoIcons.arrow_down_circle,
              iconColor: const Color(0xFFE11D48),
              onTap: () {
                HapticFeedback.mediumImpact();
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'dl_playlist_${DateTime.now().millisecondsSinceEpoch}',
                    title: 'Downloading Playlist',
                    body:
                        'Downloading ${tracks.length} songs for offline listening',
                    leading: const Icon(
                      CupertinoIcons.arrow_down_circle,
                      color: Color(0xFFE11D48),
                      size: 18,
                    ),
                  ),
                );
                dl.downloadBulk(tracks).then((count) {
                  IslandNotifier.instance.show(
                    IslandNotification(
                      id: 'dl_playlist_done_${DateTime.now().millisecondsSinceEpoch}',
                      title: 'Playlist Downloaded',
                      body: '$count songs from ${p.name} saved offline',
                      leading: const Icon(
                        CupertinoIcons.checkmark_circle_fill,
                        color: Color(0xFFE11D48),
                        size: 18,
                      ),
                    ),
                  );
                });
              },
            );
          }
        }(),
      ],
      if (inDetail) ...[
        if (tracks.isNotEmpty && onEdit != null)
          ZenDropdownItem(
            title: 'Edit Songs',
            icon: CupertinoIcons.checkmark_circle,
            onTap: onEdit,
          ),
        ZenDropdownItem(
          title: 'Add Songs…',
          icon: CupertinoIcons.plus_circle,
          onTap: () => _push(c, _AddSongsPage(p), modal: true),
        ),
        ZenDropdownItem(
          title: 'Add from Link…',
          icon: CupertinoIcons.link,
          onTap: () => _importPlaylist(c, targetPlaylist: p),
        ),
      ],
      ZenDropdownItem(
        title: 'Rename',
        icon: CupertinoIcons.pencil,
        onTap: () async {
          if (!c.mounted) return;
          final n = await PlaylistSheets.showRename(
            c,
            initialName: p.name,
          );
          if (n != null && n.isNotEmpty) store.renamePlaylist(p.id, n);
        },
      ),
      ZenDropdownItem(
        title: 'Delete Playlist',
        icon: CupertinoIcons.trash,
        isDestructive: true,
        onTap: () async {
          if (!c.mounted) return;
          final ok = await _confirm(
            c,
            title: 'Delete “${p.name}”?',
            message: 'This playlist will be removed from your library.',
            action: 'Delete',
          );
          if (!ok || !c.mounted) return;
          HapticFeedback.mediumImpact();
          if (inDetail) Navigator.of(c).pop();
          store.deletePlaylist(p.id);
        },
      ),
    ],
  );
}

Future<void> _sortSheet(
  BuildContext c,
  _Sort cur,
  ValueChanged<_Sort> onPick,
) async {
  ZenDropdown.showSortMenu<_Sort>(
    context: c,
    title: 'Sort By',
    selected: cur,
    options: const [
      (
        value: _Sort.recent,
        label: 'Recently Added',
        icon: CupertinoIcons.clock,
      ),
      (value: _Sort.title, label: 'Title', icon: CupertinoIcons.textformat_abc),
      (value: _Sort.artist, label: 'Artist', icon: CupertinoIcons.person),
    ],
    onSelected: (s) {
      if (s != cur) {
        HapticFeedback.selectionClick();
        onPick(s);
      }
    },
  );
}

List<Track> _filterTracks(List<Track> src, String query, _Sort sort) {
  final q = query.trim().toLowerCase();
  final list = q.isEmpty
      ? List<Track>.of(src)
      : src
            .where(
              (t) =>
                  t.title.toLowerCase().contains(q) ||
                  t.artist.toLowerCase().contains(q),
            )
            .toList();
  switch (sort) {
    case _Sort.recent:
      break;
    case _Sort.title:
      list.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    case _Sort.artist:
      list.sort(
        (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
      );
  }
  return list;
}

/* ═══════════════════════════════════════════════════════════════════
 *  Page shell: native-feeling large title + back swipe
 * ═══════════════════════════════════════════════════════════════════ */
Widget _page({
  required String title,
  String? previous,
  Widget? trailing,
  bool root = false,
  double revealOffset = 50,
  VoidCallback? onOpenProfile,
  Widget Function(ScrollController)? headerActions,
  Widget? stickyHeader,
  required List<Widget> slivers,
}) => _LibraryPageShell(
  title: title,
  previous: previous,
  trailing: trailing,
  root: root,
  revealOffset: revealOffset,
  headerActions: headerActions,
  onOpenProfile: onOpenProfile,
  stickyHeader: stickyHeader,
  slivers: slivers,
);

class _LibraryPageShell extends StatefulWidget {
  const _LibraryPageShell({
    required this.title,
    this.previous,
    this.trailing,
    this.root = false,
    this.revealOffset = 50,
    this.headerActions,
    this.onOpenProfile,
    this.stickyHeader,
    required this.slivers,
  });

  final String title;
  final String? previous;
  final Widget? trailing;
  final bool root;
  final double revealOffset;
  final Widget Function(ScrollController)? headerActions;
  final VoidCallback? onOpenProfile;
  final Widget? stickyHeader;
  final List<Widget> slivers;

  @override
  State<_LibraryPageShell> createState() => _LibraryPageShellState();
}

class _LibraryPageShellState extends State<_LibraryPageShell> {
  late final ScrollController _sc = ScrollController();

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Builder(
        builder: (context) {
          final top = MediaQuery.paddingOf(context).top;
          final headerBottom = widget.root
              ? brandedRootHeaderExtent(context)
              : math.max(top + 4, releaseUnit(context, 51)) +
                  releaseUnit(context, 32) +
                  6;
          final fullBleedRoot = widget.root && widget.stickyHeader == null;
          return Stack(
            children: [
              Positioned.fill(
                top: (widget.headerActions != null || fullBleedRoot)
                    ? 0
                    : headerBottom,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.stickyHeader != null) widget.stickyHeader!,
                    Expanded(
                      child: CustomScrollView(
                        controller: _sc,
                        // ignore: deprecated_member_use
                        cacheExtent: 0,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const ClampingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        slivers: [
                          if (fullBleedRoot)
                            SliverToBoxAdapter(
                              child: SizedBox(height: headerBottom),
                            ),
                          ...widget.slivers,
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 180 + MediaQuery.paddingOf(context).bottom,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: DynamicIslandHeader(
                  title: widget.title,
                  showBack: !widget.root,
                  isDockPage: widget.root,
                  brandedRoot: widget.root,
                  topPadding: widget.root
                      ? brandedRootHeaderTop(context)
                      : math.max(top + 4, releaseUnit(context, 51)),
                  horizontalMargin: widget.root
                      ? rootPageUnit(context, 17)
                      : releaseUnit(context, 8.5),
                  scrollController: _sc,
                  revealOffset: widget.revealOffset,
                  onBack: () => Navigator.maybePop(context),
                  showProfile: false,
                  onProfileTap: widget.onOpenProfile,
                  trailing: widget.headerActions?.call(_sc) ?? widget.trailing,
                  trailingWidth: widget.headerActions == null
                      ? (widget.trailing != null ? 72.0 : null)
                      : releaseUnit(context, 32),
                  height: widget.root
                      ? rootPageUnit(context, 32)
                      : releaseUnit(context, 32),
                  backIcon: Icons.arrow_back_rounded,
                  backIconSize: widget.root
                      ? rootPageUnit(context, 17)
                      : releaseUnit(context, 17),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  LIBRARY (root)
 * ═══════════════════════════════════════════════════════════════════ */
class _Item {
  const _Item({
    required this.title,
    required this.sub,
    required this.cover,
    required this.onTap,
    this.onLong,
    this.artistTile = false,
    this.videoTile = false,
  });
  final String title, sub;
  final bool artistTile, videoTile;
  final Widget cover;
  final VoidCallback onTap;
  final VoidCallback? onLong;
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.onOpenProfile, this.onRefresh});

  final VoidCallback? onOpenProfile;
  final Future<void> Function()? onRefresh;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _libraryQuery = TextEditingController();

  @override
  void initState() {
    super.initState();
    LibraryStore.instance.ensureLoaded();
  }

  @override
  void dispose() {
    _libraryQuery.dispose();
    super.dispose();
  }

  void _open(_Cat c) {
    switch (c) {
      case _Cat.liked:
        _push(context, const _LikedPage());
      case _Cat.albums:
        _push(context, const _AlbumsPage());
      case _Cat.artists:
        _push(context, const _ArtistsPage());
      case _Cat.playlists:
        _push(context, const _PlaylistsPage());
      case _Cat.downloaded:
        _push(context, const _DownloadedPage());
      case _Cat.replay:
        _push(context, const InsightsScreen());
    }
  }

  Future<void> _rootLibraryMenu(BuildContext context) async {
    var action = '';
    await ZenDropdown.show<void>(
      context: context,
      title: 'Library',
      compact: true,
      items: [
        ZenDropdownItem(
          icon: CupertinoIcons.person_crop_circle,
          title: 'Profile',
          onTap: () => action = 'profile',
        ),
        ZenDropdownItem(
          icon: CupertinoIcons.link,
          title: 'Import Link',
          onTap: () => action = 'import',
        ),
      ],
    );
    if (!context.mounted) return;
    if (action == 'profile') {
      if (widget.onOpenProfile != null) {
        widget.onOpenProfile!();
      } else {
        await Navigator.of(
          context,
          rootNavigator: true,
        ).push(CupertinoPageRoute<void>(builder: (_) => const ProfileScreen()));
      }
    } else if (action == 'import') {
      await _importPlaylist(context);
    }
  }

  List<_Item> _recent(LibraryStore s) {
    final videos = s.allLibraryTracks
        .where((t) => t.isVideo || Track.detectIsVideo(t.title, t.album))
        .toList();
    final items = <_Item>[
      _Item(
        title: 'Favourite Songs',
        sub: _n(s.likedCount, 'song', 'songs'),
        cover: const _LikedCover(),
        onTap: () => _push(context, const _LikedPage()),
      ),
      for (final p in s.playlists)
        _Item(
          title: p.name,
          sub: _n(p.trackIds.length, 'song', 'songs'),
          cover: _Collage(
            s.playlistTracks(p).take(4).map((t) => t.coverUrl).toList(),
            radius: 0,
          ),
          onTap: () => _push(context, _PlaylistPage(p)),
          onLong: () => _playlistMenu(context, p),
        ),
      for (final a in s.savedAlbums)
        if (!Track.detectIsVideo(a.title, a.title) &&
            a.title.toLowerCase() != 'music video' &&
            a.title.toLowerCase() != 'video' &&
            !CatalogDataSource.allTracks.any(
              (t) =>
                  (t.title.toLowerCase() == a.title.toLowerCase() ||
                      t.album.toLowerCase() == a.title.toLowerCase()) &&
                  (t.isVideo || Track.detectIsVideo(t.title, t.album)),
            ))
          _Item(
            title: a.title,
            sub: a.artist,
            cover: _Cover(a.cover, radius: 0),
            onTap: () => _openAlbum(context, a.title, a.artist, a.cover),
          ),
      for (final t in videos)
        _Item(
          title: MediaNormalizer.cleanCompactTitle(t.title),
          sub: t.artist,
          videoTile: true,
          cover: _Cover(t.coverUrl, radius: 0),
          onTap: () => _play(context, videos, videos.indexOf(t)),
        ),
      for (final art in s.followedArtists)
        _Item(
          title: art.name,
          sub: 'Artist',
          artistTile: true,
          cover: _Avatar(
            ArtistService.instance.getCachedImage(art.name) ?? art.cover,
            160,
            artistName: art.name,
          ),
          onTap: () => _openArtist(context, art.name),
        ),
    ];
    return items;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        LibraryStore.instance,
        CatalogDataSource.tracksNotifier,
      ]),
      builder: (context, _) {
        final store = LibraryStore.instance;
        if (!store.isLoaded) {
          return ColoredBox(
            color: Colors.black,
            child: Stack(
              children: [
                const Center(
                  child: CupertinoActivityIndicator(radius: 14, color: _rose),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: DynamicIslandHeader(
                    title: 'Library',
                    brandedRoot: true,
                    showBack: false,
                    isDockPage: true,
                    height: rootPageUnit(context, 32),
                    topPadding: brandedRootHeaderTop(context),
                    horizontalMargin: rootPageUnit(context, 17),
                    showProfile: false,
                    onProfileTap: widget.onOpenProfile,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _PlaylistCreateButton(),
                        SizedBox(width: rootPageUnit(context, 10)),
                        Tooltip(
                          message: 'Library options',
                          child: DynamicIslandActionButton(
                            icon: CupertinoIcons.ellipsis_vertical,
                            size: rootPageUnit(context, 32),
                            iconSize: rootPageUnit(context, 18),
                            onTap: () => _rootLibraryMenu(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        final query = _libraryQuery.text.trim().toLowerCase();
        final items = _recent(store).where((item) {
          if (query.isEmpty) return true;
          return item.title.toLowerCase().contains(query) ||
              item.sub.toLowerCase().contains(query);
        }).toList();
        final matchingTracks = query.isEmpty
            ? <Track>[]
            : store.allLibraryTracks.where((track) {
                return track.title.toLowerCase().contains(query) ||
                    track.artist.toLowerCase().contains(query) ||
                    track.album.toLowerCase().contains(query);
              }).toList();
        final margin = rootPageUnit(context, 17);
        final classic = AlbumPlaylistCards.classic(context);
        final viewport = MediaQuery.sizeOf(context).width;
        final grid = AlbumPlaylistCards.grid(viewport);
        final gap = classic
            ? AlbumPlaylistCards.gap
            : rootPageUnit(context, 10.5);
        final w = classic ? grid.width : (viewport - margin * 2 - gap) / 2;

        return _page(
          title: 'Library',
          root: true,
          onOpenProfile: widget.onOpenProfile,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _PlaylistCreateButton(),
              SizedBox(width: rootPageUnit(context, 10)),
              Tooltip(
                message: 'Library options',
                child: DynamicIslandActionButton(
                  icon: CupertinoIcons.ellipsis_vertical,
                  size: rootPageUnit(context, 32),
                  iconSize: rootPageUnit(context, 18),
                  onTap: () => _rootLibraryMenu(context),
                ),
              ),
            ],
          ),
          slivers: [
            CupertinoSliverRefreshControl(
              onRefresh: () async {
                HapticFeedback.lightImpact();
                await (widget.onRefresh?.call() ??
                    CatalogDataSource.initialize());
              },
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: rootPageUnit(context, 4)),
                child: Column(
                  children: [
                    for (final c in const [
                      _Cat.playlists,
                      _Cat.artists,
                      _Cat.albums,
                      _Cat.liked,
                      _Cat.downloaded,
                      _Cat.replay,
                    ])
                      _CategoryRow(cat: c, onTap: () => _open(c)),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  margin,
                  rootPageUnit(context, 30),
                  margin,
                  rootPageUnit(context, 12),
                ),
                child: Text(
                  query.isEmpty ? 'Recently Added' : 'Collections',
                  style: const TextStyle(
                    fontFamily: 'SF Pro',
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.26,
                  ),
                ),
              ),
            ),
            if (items.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: classic ? grid.inset : margin,
                ),
                sliver: SliverList.builder(
                  itemCount: (items.length / (classic ? grid.columns : 2))
                      .ceil(),
                  itemBuilder: (_, row) {
                    final columns = classic ? grid.columns : 2;
                    final start = row * columns;
                    final end = math.min(start + columns, items.length);
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: classic
                            ? AlbumPlaylistCards.gap
                            : math.max(0.0, rootPageUnit(context, 18) - 3.5),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = start; i < end; i++) ...[
                            if (i > start) SizedBox(width: gap),
                            SizedBox(
                              width: w,
                              child: _Tile(
                                item: items[i],
                                index: i,
                                rootGrid: true,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              )
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
                  child: Text(
                    query.isEmpty
                        ? 'Playlists, albums, and artists you add to your library will appear here.'
                        : 'No matching collections.',
                    style: _t(14, c: _sub),
                  ),
                ),
              ),
            if (query.isNotEmpty && matchingTracks.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 24, 18, 10),
                  child: Text(
                    'Songs and Videos',
                    style: _t(22, w: FontWeight.w700),
                  ),
                ),
              ),
              SliverList.builder(
                itemCount: matchingTracks.length,
                itemBuilder: (ctx, index) {
                  final track = matchingTracks[index];
                  return _SongRow(
                    track: track,
                    onTap: () => _play(ctx, matchingTracks, index),
                    onLong: () => _trackActions(ctx, track),
                    trailing: _MoreBtn(
                      (anchor) => _trackActions(ctx, track, anchor: anchor),
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.cat, required this.onTap});
  final _Cat cat;
  final VoidCallback onTap;

  IconData get _symbol => switch (cat) {
    _Cat.playlists => SFIcons.sf_music_note_list,
    _Cat.artists => SFIcons.sf_microphone_dynamic_on_stand,
    _Cat.albums => SFIcons.sf_square_stack,
    _Cat.liked => SFIcons.sf_star,
    _Cat.downloaded => SFIcons.sf_arrow_down_circle,
    _Cat.replay => SFIcons.sf_sparkles,
  };

  @override
  Widget build(BuildContext context) {
    final u = rootPageUnit(context, 1);
    final rowHeight = math.max(
      35 * u,
      MediaQuery.textScalerOf(context).scale(17.5) * 1.3 + 12 * u,
    );
    return Semantics(
      button: true,
      child: PressableScale(
        scale: .985,
        onTap: onTap,
        child: Container(
          color: Colors.transparent,
          padding: EdgeInsets.only(left: 29, right: 17 * u),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: Center(
                  child: SFIcon(
                    _symbol,
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  height: rowHeight,
                  alignment: Alignment.centerLeft,
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: _hair, width: .5)),
                  ),
                  child: Text(
                    cat.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      color: Colors.white,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w400,
                      letterSpacing: -0.41,
                    ),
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

class _Tile extends StatelessWidget {
  const _Tile({required this.item, required this.index, this.rootGrid = false});
  final _Item item;
  final int index;
  final bool rootGrid;

  @override
  Widget build(BuildContext context) {
    final u = rootPageUnit(context, 1);
    final tile = PressableScale(
      onTap: item.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: item.onLong,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: item.videoTile ? 16 / 9 : 1,
              child: item.artistTile
                  ? ClipOval(child: item.cover)
                  : _Frame(
                      radius: AlbumPlaylistCards.classic(context)
                          ? AlbumPlaylistCards.radius
                          : (rootGrid ? 6 * u : 6),
                      child: item.cover,
                    ),
            ),
            SizedBox(height: rootGrid ? 5.5 : 8),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'SF Pro',
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w400,
                letterSpacing: -0.32,
                height: 1.2,
              ),
            ),
            Text(
              item.sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'SF Pro',
                color: Color(0xFF8E8E93),
                fontSize: 15.5,
                fontWeight: FontWeight.w400,
                letterSpacing: -0.23,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
    return rootGrid ? tile : _SpringAppear(index: index, child: tile);
  }
}

/* ═══════════════════════════════════════════════════════════════════
 *  PLAYLISTS
 * ═══════════════════════════════════════════════════════════════════ */
class _PlaylistsPage extends StatefulWidget {
  const _PlaylistsPage();

  @override
  State<_PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<_PlaylistsPage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LibraryStore.instance,
      builder: (ctx, _) {
        final store = LibraryStore.instance;
        final query = _q.text.trim().toLowerCase();
        final lists = store.playlists.where((p) {
          return query.isEmpty || p.name.toLowerCase().contains(query);
        }).toList();

        return _page(
          title: 'Playlists',
          previous: 'Library',
          trailing: const _PlaylistCreateButton(),
          stickyHeader: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(17, 8, 17, 6),
                child: Text(
                  'Playlists',
                  style: _t(34, w: FontWeight.w700, ls: -.6),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
                child: ZenSearchField(
                  controller: _q,
                  placeholder: 'Find in Playlists',
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          slivers: [
            if (lists.isEmpty)
              SliverToBoxAdapter(
                child: _Empty(
                  icon: CupertinoIcons.music_note_list,
                  title: query.isEmpty ? 'No Playlists Yet' : 'No Results',
                  message: query.isEmpty
                      ? 'Create or import a playlist.'
                      : 'No matching playlists.',
                  action: query.isEmpty
                      ? TextButton(
                          onPressed: () => _createPlaylist(ctx),
                          child: const Text('New Playlist'),
                        )
                      : null,
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  _collectionGridInset(ctx),
                  14,
                  _collectionGridInset(ctx),
                  0,
                ),
                sliver: SliverGrid(
                  gridDelegate: _gridDelegate(ctx),
                  delegate: SliverChildBuilderDelegate(
                    (c, i) {
                      final playlist = lists[i];
                      final tracks = store.playlistTracks(playlist);
                      return _Tile(
                        index: i,
                        item: _Item(
                          title: playlist.name,
                          sub: _n(playlist.trackIds.length, 'song', 'songs'),
                          cover: _Collage(
                            tracks.take(4).map((t) => t.coverUrl).toList(),
                            radius: 0,
                          ),
                          onTap: () => _push(c, _PlaylistPage(playlist)),
                          onLong: () => _playlistMenu(c, playlist),
                        ),
                      );
                    },
                    childCount: lists.length,
                    addAutomaticKeepAlives: false,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PlaylistPage extends StatefulWidget {
  const _PlaylistPage(this.initial);
  final UserPlaylist initial;

  @override
  State<_PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<_PlaylistPage> {
  final _q = TextEditingController();
  bool _editing = false;
  final Set<String> _selectedIds = <String>{};

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _enterEditMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _editing = true;
      _selectedIds.clear();
    });
  }

  void _exitEditMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _editing = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelected(Track track) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedIds.add(track.id)) {
        _selectedIds.remove(track.id);
      }
    });
  }

  void _removeSelected(UserPlaylist playlist, List<Track> allTracks) {
    final toRemove = allTracks
        .where((t) => _selectedIds.contains(t.id))
        .toList();
    if (toRemove.isEmpty) return;
    HapticFeedback.mediumImpact();
    LibraryStore.instance.removeTracksFromPlaylist(playlist.id, toRemove);
    setState(() {
      _editing = false;
      _selectedIds.clear();
    });
  }

  Future<void> _addMenu(
    BuildContext context,
    UserPlaylist playlist,
    Offset? anchor,
  ) async {
    final action = await ZenDropdown.showCompact<String>(
      context: context,
      anchor: anchor,
      options: const [
        (value: 'songs', label: 'Add Songs'),
        (value: 'link', label: 'Add from Link'),
      ],
    );
    if (!context.mounted) return;
    if (action == 'songs') {
      await _push(context, _AddSongsPage(playlist), modal: true);
    } else if (action == 'link') {
      await _importPlaylist(context, targetPlaylist: playlist);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final p = s.playlistById(widget.initial.id);
      if (p == null) return const ColoredBox(color: Colors.black);
      final allTracks = s.playlistTracks(p);
      final query = _q.text.trim().toLowerCase();
      final tracks = allTracks.where((track) {
        return query.isEmpty ||
            track.title.toLowerCase().contains(query) ||
            track.artist.toLowerCase().contains(query) ||
            track.album.toLowerCase().contains(query);
      }).toList();
      final coverSize = math.min(
        releaseUnit(ctx, 244),
        MediaQuery.sizeOf(ctx).width - 34,
      );

      final activeEditing = _editing && allTracks.isNotEmpty;
      final selectedCount = allTracks
          .where((t) => _selectedIds.contains(t.id))
          .length;
      final allVisibleSelected =
          tracks.isNotEmpty &&
          tracks.every((t) => _selectedIds.contains(t.id));

      return _page(
        title: p.name,
        previous: 'Playlists',
        revealOffset: coverSize + 40,
        trailing: activeEditing
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _exitEditMode,
                child: Container(
                  height: releaseUnit(ctx, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _rose,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Done',
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              )
            : null,
        headerActions: activeEditing
            ? null
            : (scroll) => MediaHeaderActions(
                scroll: scroll,
                revealOffset: coverSize + 40,
                diameter: releaseUnit(ctx, 32),
                gap: releaseUnit(ctx, 10),
                glyphSize: releaseUnit(ctx, 17),
                verticalMenu: true,
                onMoreAt: (anchor) => _playlistMenu(
                  ctx,
                  p,
                  inDetail: true,
                  onEdit: _enterEditMode,
                  anchor: anchor,
                ),
              ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                releaseUnit(ctx, 17),
                math.max(
                      MediaQuery.paddingOf(ctx).top + 4,
                      releaseUnit(ctx, 51),
                    ) +
                    releaseUnit(ctx, 32) +
                    releaseUnit(ctx, 14),
                releaseUnit(ctx, 17),
                releaseUnit(ctx, 14),
              ),
              child: Column(
                children: [
                  SizedBox.square(
                    dimension: coverSize,
                    child: _Collage(
                      allTracks.take(4).map((t) => t.coverUrl).toList(),
                      radius: releaseUnit(ctx, 4),
                    ),
                  ),
                  SizedBox(height: releaseUnit(ctx, 18)),
                  Text(
                    p.name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'SF Pro Display',
                      fontSize: releaseUnit(ctx, 19),
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -.35,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _n(allTracks.length, 'song', 'songs'),
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: releaseUnit(ctx, 13),
                      color: Colors.white60,
                    ),
                  ),
                  SizedBox(height: releaseUnit(ctx, 16)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _FavouriteCircle(
                        icon: CupertinoIcons.shuffle,
                        onTap: allTracks.isEmpty
                            ? null
                            : () => _shuffle(ctx, allTracks),
                      ),
                      SizedBox(width: releaseUnit(ctx, 10.5)),
                      Opacity(
                        opacity: allTracks.isEmpty ? .45 : 1,
                        child: IgnorePointer(
                          ignoring: allTracks.isEmpty,
                          child: SizedBox(
                            width: releaseUnit(ctx, 136),
                            child: ZenPlayButton(
                              height: releaseUnit(ctx, 41),
                              iconSize: releaseUnit(ctx, 14),
                              fontSize: releaseUnit(ctx, 14),
                              label: 'Play',
                              onTap: () => _play(ctx, allTracks, 0),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: releaseUnit(ctx, 10.5)),
                      Builder(
                        builder: (buttonContext) => _FavouriteCircle(
                          icon: CupertinoIcons.plus,
                          onTap: () => _addMenu(
                            ctx,
                            p,
                            ZenDropdown.anchorOf(buttonContext),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          ZenSearchSliver(
            controller: _q,
            hint: 'Find in Playlist',
            onChanged: (_) => setState(() {}),
          ),
          if (activeEditing)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  releaseUnit(ctx, 17),
                  4,
                  releaseUnit(ctx, 17),
                  10,
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (allVisibleSelected) {
                            for (final t in tracks) {
                              _selectedIds.remove(t.id);
                            }
                          } else {
                            for (final t in tracks) {
                              _selectedIds.add(t.id);
                            }
                          }
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          allVisibleSelected ? 'Clear' : 'Select All',
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: _rose,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      selectedCount == 0
                          ? 'Select songs'
                          : '$selectedCount selected',
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 13,
                        color: Colors.white60,
                      ),
                    ),
                    const SizedBox(width: 12),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: selectedCount == 0
                          ? null
                          : () => _removeSelected(p, allTracks),
                      child: AnimatedOpacity(
                        opacity: selectedCount == 0 ? 0.4 : 1.0,
                        duration: const Duration(milliseconds: 160),
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF3B30),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            selectedCount == 0
                                ? 'Remove'
                                : 'Remove ($selectedCount)',
                            style: const TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (tracks.isEmpty)
            SliverToBoxAdapter(
              child: _Empty(
                icon: CupertinoIcons.music_note,
                title: query.isEmpty ? 'Empty Playlist' : 'No Results',
                message: query.isEmpty
                    ? 'Add songs or import a playlist link.'
                    : 'No songs match your search.',
                action: query.isEmpty
                    ? TextButton(
                        onPressed: () =>
                            _push(ctx, _AddSongsPage(p), modal: true),
                        child: const Text('Add Songs'),
                      )
                    : null,
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((c, i) {
                final t = tracks[i];
                final isSelected = _selectedIds.contains(t.id);
                List<ZenDropdownItem> removeItem() => [
                  ZenDropdownItem(
                    title: 'Remove from Playlist',
                    icon: CupertinoIcons.minus_circle,
                    isDestructive: true,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      s.removeFromPlaylist(p.id, t);
                    },
                  ),
                ];

                if (activeEditing) {
                  return InkWell(
                    onTap: () => _toggleSelected(t),
                    child: Padding(
                      padding: EdgeInsets.only(left: releaseUnit(c, 12)),
                      child: Row(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected ? _rose : Colors.transparent,
                              border: Border.all(
                                color: isSelected ? _rose : Colors.white38,
                                width: 1.5,
                              ),
                            ),
                            child: isSelected
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                          Expanded(
                            child: IgnorePointer(
                              child: _SongRow(
                                track: t,
                                onTap: () {},
                                onLong: () {},
                                trailing: const SizedBox(width: 8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Dismissible(
                  key: ValueKey('pl-${p.id}-${t.id}'),
                  direction: DismissDirection.horizontal,
                  background: Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 20),
                    color: const Color(0xFF007AFF),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.text_badge_plus,
                          color: Colors.white,
                          size: 22,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Play Next',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  secondaryBackground: Container(
                    color: const Color(0xFFFF3B30),
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'Remove',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(
                          Icons.remove_circle_outline_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                  confirmDismiss: (direction) async {
                    if (direction == DismissDirection.startToEnd) {
                      final player = Provider.of<PlayerState>(c, listen: false);
                      player.enqueuePlayNextSequential(t);
                      return false;
                    }
                    return true;
                  },
                  onDismissed: (_) {
                    HapticFeedback.mediumImpact();
                    s.removeFromPlaylist(p.id, t);
                  },
                  child: _SongRow(
                    track: t,
                    onTap: () {
                      final index = allTracks.indexWhere(
                        (item) => item.id == t.id,
                      );
                      if (index >= 0) {
                        _play(c, allTracks, index);
                      }
                    },
                    onLong: () =>
                        _trackActions(c, t, extraItems: removeItem()),
                    trailing: _MoreBtn(
                      (anchor) => _trackActions(
                        c,
                        t,
                        anchor: anchor,
                        extraItems: removeItem(),
                      ),
                    ),
                  ),
                );
              }, childCount: tracks.length),
            ),
        ],
      );
    },
  );
}

class _AddPill extends StatelessWidget {
  const _AddPill({required this.added, required this.onTap});
  final bool added;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Bump(
    trigger: added,
    child: PressableScale(
      scale: 0.9,
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: added ? _rose : _fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: added ? _rose : _hair),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              added ? Icons.check_rounded : Icons.add_rounded,
              size: 16,
              color: Colors.white,
            ),
            const SizedBox(width: 4),
            Text(
              added ? 'Added' : 'Add',
              style: _t(13, w: FontWeight.w600, c: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Multi-add picker (modal) with live YouTube Music online search.
class _AddSongsPage extends StatefulWidget {
  const _AddSongsPage(this.initial);
  final UserPlaylist initial;

  @override
  State<_AddSongsPage> createState() => _AddSongsPageState();
}

class _AddSongsPageState extends State<_AddSongsPage> {
  final _q = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  List<Track> _onlineResults = [];
  int _searchGeneration = 0;

  @override
  void initState() {
    super.initState();
    LibraryStore.instance.ensureLoaded();
  }

  @override
  void dispose() {
    _searchGeneration++;
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    final generation = ++_searchGeneration;
    final query = text.trim();
    if (query.isEmpty) {
      _debounce?.cancel();
      setState(() {
        _searching = false;
        _onlineResults = [];
      });
      return;
    }

    final isLink = _looksLikeLink(query);

    if (isLink) {
      _debounce?.cancel();
      setState(() {
        _searching = false;
        _onlineResults = [];
      });
      return;
    }

    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 320),
      () => _searchOnline(query, generation),
    );
  }

  Future<void> _searchOnline(String query, int generation) async {
    if (!mounted || query.isEmpty || generation != _searchGeneration) return;
    setState(() {
      _searching = true;
    });

    try {
      final results = await InnerTubeService.instance.search(query);
      if (!mounted ||
          generation != _searchGeneration ||
          _q.text.trim() != query) {
        return;
      }

      final store = LibraryStore.instance;
      for (final t in results) {
        store.registerTrack(t);
      }

      setState(() {
        _onlineResults = results;
        _searching = false;
      });
    } catch (_) {
      if (mounted && generation == _searchGeneration) {
        setState(() => _searching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final p = s.playlistById(widget.initial.id);
      if (p == null) return const ColoredBox(color: Colors.black);
      final inPlaylist = s.playlistTracks(p).map((t) => t.id).toSet();
      final q = _q.text.trim();
      final isQueryEmpty = q.isEmpty;

      Widget sectionHeader(String title, [Widget? trailing]) =>
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: _t(17, w: FontWeight.w700, ls: -0.2),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          );

      Widget songRow(Track t) {
        final on = inPlaylist.contains(t.id);
        void toggle() {
          HapticFeedback.selectionClick();
          if (on) {
            s.removeFromPlaylist(p.id, t);
          } else {
            s.addToPlaylist(p.id, t);
          }
        }

        return _SongRow(
          track: t,
          onTap: toggle,
          onLong: toggle,
          trailing: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _AddPill(added: on, onTap: toggle),
          ),
        );
      }

      final isLink = _looksLikeLink(q);

      final slivers = <Widget>[
        ZenSearchSliver(
          controller: _q,
          hint: 'Search songs online (song, artist)…',
          onChanged: _onSearchChanged,
        ),
        if (isLink)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: PressableScale(
                scale: 0.98,
                onTap: () async {
                  HapticFeedback.mediumImpact();
                  await _importPlaylist(ctx, targetPlaylist: p);
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _rose.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _rose.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: _rose,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          CupertinoIcons.link,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Import all songs from link',
                              style: _t(
                                14,
                                w: FontWeight.w700,
                                c: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'YouTube Music, Spotify, Apple Music, or JioSaavn',
                              style: _t(11, c: _sub),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        CupertinoIcons.chevron_right,
                        color: _rose,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ];

      if (isQueryEmpty) {
        final liked = s.likedTracks;

        if (liked.isNotEmpty) {
          slivers.add(sectionHeader('From Favourite Songs'));
          slivers.add(
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (c, i) => songRow(liked[i]),
                childCount: liked.length,
              ),
            ),
          );
        } else {
          slivers.add(
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 36),
                child: Text(
                  'Search online or through your library to add songs.',
                  style: TextStyle(color: _sub, fontSize: 14),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
      } else {
        final seenIds = <String>{};
        final combined = <Track>[];
        for (final t in _onlineResults) {
          if (seenIds.add(t.id)) combined.add(t);
        }
        final localMatches = _filterTracks(s.allLibraryTracks, q, _Sort.recent);
        for (final t in localMatches) {
          if (seenIds.add(t.id)) combined.add(t);
        }

        if (_searching && combined.isEmpty) {
          slivers.add(
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: CupertinoActivityIndicator(radius: 14, color: _rose),
                ),
              ),
            ),
          );
        } else if (!_searching && combined.isEmpty) {
          slivers.add(
            SliverToBoxAdapter(
              child: _Empty(
                icon: Icons.search_off_rounded,
                title: 'No Songs Found',
                message: 'No songs matched “$q”. Try another search.',
              ),
            ),
          );
        } else {
          slivers.add(
            sectionHeader(
              'Results (${combined.length})',
              _searching
                  ? const CupertinoActivityIndicator(radius: 8, color: _rose)
                  : null,
            ),
          );
          slivers.add(
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (c, i) => songRow(combined[i]),
                childCount: combined.length,
              ),
            ),
          );
        }
      }

      return _page(
        title: 'Add Songs',
        trailing: _TextBtn('Done', onTap: () => Navigator.of(ctx).pop()),
        slivers: slivers,
      );
    },
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  ARTISTS (follow / unfollow)
 * ═══════════════════════════════════════════════════════════════════ */
class _ArtistsPage extends StatefulWidget {
  const _ArtistsPage();

  @override
  State<_ArtistsPage> createState() => _ArtistsPageState();
}

class _ArtistsPageState extends State<_ArtistsPage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final q = _q.text.trim().toLowerCase();
      bool match(String n) => q.isEmpty || n.toLowerCase().contains(q);

      final followed = s.followedArtists.where((a) => match(a.name)).toList();

      return _page(
        title: 'Artists',
        previous: 'Library',
        stickyHeader: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 8, 17, 6),
              child: Text(
                'Artists',
                style: _t(34, w: FontWeight.w700, ls: -.6),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
              child: ZenSearchField(
                controller: _q,
                placeholder: 'Find in Artists',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        slivers: [
          if (followed.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  s.followedArtists.isEmpty
                      ? 'You aren’t following anyone yet. Follow artists and they’ll show up here.'
                      : 'No followed artist matches “${_q.text.trim()}”.',
                  style: _t(14, c: _sub),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (c, i) => _ArtistRow(
                  name: followed[i].name,
                  cover: followed[i].cover,
                  sub: 'Following',
                ),
                childCount: followed.length,
              ),
            ),
        ],
      );
    },
  );
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({
    required this.name,
    required this.cover,
    required this.sub,
  });
  final String name, cover, sub;

  @override
  Widget build(BuildContext context) => _ListRow(
    leading: _Avatar(
      ArtistService.instance.getCachedImage(name) ?? cover,
      56,
      artistName: name,
    ),
    title: name,
    subtitle: sub,
    thumb: 56,
    trailing: _FollowPill(name: name, cover: cover),
    onTap: () => _openArtist(context, name),
  );
}

class _FollowPill extends StatelessWidget {
  const _FollowPill({required this.name, required this.cover});
  final String name, cover;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LibraryStore.instance,
    builder: (context, _) {
      final on = LibraryStore.instance.isFollowing(name);
      return _Bump(
        trigger: on,
        child: PressableScale(
          scale: 0.92,
          onTap: () {
            HapticFeedback.mediumImpact();
            LibraryStore.instance.toggleFollow(name, cover);
          },
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? _fill : _rose.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  on ? Icons.check_rounded : Icons.add_rounded,
                  size: 16,
                  color: on ? Colors.white : _rose,
                ),
                const SizedBox(width: 4),
                Text(
                  on ? 'Following' : 'Follow',
                  style: _t(
                    13,
                    w: FontWeight.w600,
                    c: on ? Colors.white : _rose,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  ALBUMS (save / remove)
 * ═══════════════════════════════════════════════════════════════════ */
class _AlbumsPage extends StatefulWidget {
  const _AlbumsPage();

  @override
  State<_AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends State<_AlbumsPage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final q = _q.text.trim().toLowerCase();
      bool match(String a, String b) =>
          q.isEmpty ||
          a.toLowerCase().contains(q) ||
          b.toLowerCase().contains(q);

      final saved = s.savedAlbums
          .where((a) => match(a.title, a.artist))
          .toList();

      return _page(
        title: 'Albums',
        previous: 'Library',
        stickyHeader: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 8, 17, 6),
              child: Text(
                'Albums',
                style: _t(34, w: FontWeight.w700, ls: -.6),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
              child: ZenSearchField(
                controller: _q,
                placeholder: 'Find in Albums',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        slivers: [
          if (saved.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  s.savedAlbums.isEmpty
                      ? 'No saved albums yet. Save albums to your library to see them here.'
                      : 'No saved album matches “${_q.text.trim()}”.',
                  style: _t(14, c: _sub),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.symmetric(
                horizontal: _collectionGridInset(ctx),
              ),
              sliver: SliverGrid(
                gridDelegate: _gridDelegate(ctx),
                delegate: SliverChildBuilderDelegate(
                  (c, i) => _AlbumCard(
                    title: saved[i].title,
                    artist: saved[i].artist,
                    cover: saved[i].cover,
                    index: i,
                  ),
                  childCount: saved.length,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.title,
    required this.artist,
    required this.cover,
    this.index = 0,
  });
  final String title, artist, cover;
  final int index;

  @override
  Widget build(BuildContext context) => _SpringAppear(
    index: index,
    child: PressableScale(
      onTap: () => _openAlbum(context, title, artist, cover),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: _Frame(
              radius: AlbumPlaylistCards.classic(context)
                  ? AlbumPlaylistCards.radius
                  : 6,
              child: _Cover(cover, radius: 0),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _t(13, w: FontWeight.w500),
          ),
          Text(
            artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _t(12, c: _sub),
          ),
        ],
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  SONGS + LIKED
 * ═══════════════════════════════════════════════════════════════════ */
List<Widget> _songSlivers(
  BuildContext c,
  List<Track> songs, {
  required _Sort sort,
  required VoidCallback onSort,
  required Widget empty,
  void Function(Track track)? onRemoveTrack,
  String removeLabel = 'Remove',
  bool showControls = true,
  bool compact = false,
}) {
  if (songs.isEmpty) return [SliverToBoxAdapter(child: empty)];
  return [
    if (showControls)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Column(
            children: [
              _PlayShuffle(
                onPlay: () => _play(c, songs, 0),
                onShuffle: () => _shuffle(c, songs),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: PressableScale(
                  onTap: onSort,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sort.label,
                          style: _t(15, w: FontWeight.w600, c: _rose),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          CupertinoIcons.arrow_up_arrow_down,
                          size: 18,
                          color: _rose,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    SliverList(
      delegate: SliverChildBuilderDelegate(
        (ctx, i) {
          final t = songs[i];
          final canDelete = onRemoveTrack != null;
          return Dismissible(
            key: ValueKey('song_${t.id}'),
            direction: canDelete
                ? DismissDirection.horizontal
                : DismissDirection.startToEnd,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 20),
              color: const Color(0xFF007AFF),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.text_badge_plus,
                    color: Colors.white,
                    size: 22,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Play Next',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            secondaryBackground: canDelete
                ? Container(
                    color: const Color(0xFFFF3B30),
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          removeLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          CupertinoIcons.trash,
                          color: Colors.white,
                          size: 20,
                        ),
                      ],
                    ),
                  )
                : null,
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.startToEnd) {
                final player = Provider.of<PlayerState>(ctx, listen: false);
                player.enqueuePlayNextSequential(t);
                return false;
              }
              return true;
            },
            onDismissed: (_) {
              if (onRemoveTrack != null) {
                HapticFeedback.mediumImpact();
                onRemoveTrack(t);
              }
            },
            child: _SongRow(
              track: t,
              compact: compact,
              onTap: () => _play(ctx, songs, i),
              onLong: () => _trackActions(ctx, t),
              trailing: _MoreBtn(
                (anchor) => _trackActions(ctx, t, anchor: anchor),
              ),
            ),
          );
        },
        childCount: songs.length,
        addAutomaticKeepAlives: false,
      ),
    ),
  ];
}

class _MediaTabSwitch extends StatelessWidget {
  const _MediaTabSwitch({
    required this.selectedIndex,
    required this.onChanged,
    this.songsCount,
    this.videosCount,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final int? songsCount;
  final int? videosCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 10),
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          Expanded(
            child: _TabButton(
              title: songsCount != null ? 'Songs ($songsCount)' : 'Songs',
              selected: selectedIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabButton(
              title: videosCount != null ? 'Videos ($videosCount)' : 'Videos',
              selected: selectedIndex == 1,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Text(
          title,
          style: TextStyle(
            color: selected ? Colors.white : _sub,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
      ),
    );
  }
}

class _LikedPage extends StatefulWidget {
  const _LikedPage();

  @override
  State<_LikedPage> createState() => _LikedPageState();
}

class _LikedPageState extends State<_LikedPage> {
  final _sc = ScrollController();
  final _q = TextEditingController();
  _Sort _sort = _Sort.recent;
  int _tabIndex = 0;
  @override
  void dispose() {
    _sc.dispose();
    _q.dispose();
    super.dispose();
  }

  void _download(List<Track> tracks) {
    if (tracks.isEmpty) return;
    final dl = DownloadService.instance;
    final missing = tracks
        .where((t) => !dl.isDownloaded(t.id) && !dl.isDownloading(t.id))
        .toList();
    if (missing.isEmpty) return;
    HapticFeedback.lightImpact();
    dl.downloadBulk(missing).then((count) {
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'fav_download_${DateTime.now().millisecondsSinceEpoch}',
          title: 'Downloads',
          body: '$count tracks saved offline',
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final liked = LibraryStore.instance.likedTracks;
      final audio = liked
          .where((t) => !t.isVideo && !Track.detectIsVideo(t.title, t.album))
          .toList();
      final videos = liked
          .where((t) => t.isVideo || Track.detectIsVideo(t.title, t.album))
          .map((t) => t.copyWith(isVideo: true))
          .toList();
      final tab = videos.isEmpty ? 0 : _tabIndex;
      final current = tab == 0 ? audio : videos;
      final title = tab == 0 ? 'Favourite Songs' : 'Favourite Videos';
      final tracks = _filterTracks(current, _q.text, _sort);
      final name = Provider.of<AuthState?>(ctx)?.user?.effectiveName ?? '';
      final top = MediaQuery.paddingOf(ctx).top;
      final searchHeaderBottom =
          math.max(top + 4, releaseUnit(ctx, 51)) + releaseUnit(ctx, 32) + 6;
      final coverSize = releaseUnit(ctx, 244);
      final artTop = math.max(
        top + releaseUnit(ctx, 66),
        releaseUnit(ctx, 106),
      );
      final heroH = artTop + coverSize + releaseUnit(ctx, 22);
      final heroSpace = artTop + coverSize + releaseUnit(ctx, 18);
      const favHalo = Color(0xFFE11D48);
      final duration = current.fold<int>(
        0,
        (sum, t) => sum + math.max(0, t.durationSeconds).toInt(),
      );
      final completeDuration =
          current.isNotEmpty && current.every((t) => t.durationSeconds > 0);
      final dl = DownloadService.instance;
      final summary = [
        _n(
          current.length,
          tab == 0 ? 'song' : 'video',
          tab == 0 ? 'songs' : 'videos',
        ),
        if (completeDuration) '${(duration / 60).round()} minutes',
      ].join(', ');
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Colors.black)),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: heroH,
                child: IgnorePointer(
                  child: ClipRect(
                    child: ReleaseScrollArt(
                      scroll: _sc,
                      distance: heroH,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.only(top: artTop),
                          child: SizedBox(
                            width: coverSize,
                            height: coverSize,
                            child: ReleaseArtworkHalo(
                              color: favHalo,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  releaseUnit(ctx, 11),
                                ),
                                child: const _LikedCover(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                top: searchHeaderBottom,
                child: CustomScrollView(
                  controller: _sc,
                  // ignore: deprecated_member_use
                  cacheExtent: 0,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const ClampingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: releaseUnit(ctx, 17),
                        ),
                        child: Column(
                          children: [
                            SizedBox(
                              height: math.max(
                                0.0,
                                heroSpace - searchHeaderBottom,
                              ),
                            ),
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: releaseUnit(ctx, 19),
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.35,
                                height: 1.23,
                              ),
                            ),
                            if (name.isNotEmpty) ...[
                              SizedBox(height: releaseUnit(ctx, 3)),
                              Text(
                                name,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: releaseUnit(ctx, 16),
                                  height: 1.25,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ],
                            SizedBox(height: releaseUnit(ctx, 3)),
                            Text(
                              summary,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: releaseUnit(ctx, 10.5),
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.6),
                              ),
                            ),
                            SizedBox(height: releaseUnit(ctx, 12)),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _FavouriteCircle(
                                  icon: CupertinoIcons.shuffle,
                                  onTap: tracks.isEmpty
                                      ? null
                                      : () => _shuffle(ctx, tracks),
                                ),
                                SizedBox(width: releaseUnit(ctx, 10.5)),
                                Selector<PlayerState, bool>(
                                  selector: (_, p) =>
                                      p.isPlaying &&
                                      tracks.any(
                                        (t) => t.id == p.currentTrack?.id,
                                      ),
                                  builder: (_, playing, _) => PressableScale(
                                    onTap: () {
                                      if (tracks.isEmpty) return;
                                      if (playing) {
                                        ctx.read<PlayerState>().pause();
                                      } else {
                                        _play(ctx, tracks, 0);
                                      }
                                    },
                                    child: Opacity(
                                      opacity: tracks.isEmpty ? .4 : 1,
                                      child: AppleGlass(
                                        borderRadius: BorderRadius.circular(
                                          releaseUnit(ctx, 21),
                                        ),
                                        shadow: false,
                                        overrideBaseColor: 'white',
                                        child: Container(
                                          width: releaseUnit(ctx, 136),
                                          height: releaseUnit(ctx, 41),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(
                                              alpha: .9,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              releaseUnit(ctx, 21),
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                playing
                                                    ? CupertinoIcons.pause_fill
                                                    : CupertinoIcons.play_fill,
                                                size: releaseUnit(ctx, 14),
                                                color: Colors.black,
                                              ),
                                              const SizedBox(width: 7),
                                              Text(
                                                playing ? 'Pause' : 'Play',
                                                style: TextStyle(
                                                  color: Colors.black,
                                                  fontSize: releaseUnit(
                                                    ctx,
                                                    14,
                                                  ),
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(width: releaseUnit(ctx, 10.5)),
                                ListenableBuilder(
                                  listenable: dl,
                                  builder: (_, _) {
                                    final allDownloaded =
                                        current.isNotEmpty &&
                                        current.every(
                                          (t) => dl.isDownloaded(t.id),
                                        );
                                    final downloading = current.any(
                                      (t) => dl.isDownloading(t.id),
                                    );
                                    return _FavouriteCircle(
                                      icon: allDownloaded
                                          ? CupertinoIcons
                                                .checkmark_alt_circle_fill
                                          : CupertinoIcons.arrow_down,
                                      busy: downloading,
                                      onTap:
                                          current.isEmpty ||
                                              allDownloaded ||
                                              downloading
                                          ? null
                                          : () => _download(current),
                                    );
                                  },
                                ),
                              ],
                            ),
                            SizedBox(height: releaseUnit(ctx, 14)),
                          ],
                        ),
                      ),
                    ),
                    if (videos.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _MediaTabSwitch(
                          selectedIndex: tab,
                          onChanged: (i) => setState(() {
                            _tabIndex = i;
                            _q.clear();
                          }),
                          songsCount: audio.length,
                          videosCount: videos.length,
                        ),
                      ),
                    ZenSearchSliver(
                      controller: _q,
                      hint: 'Find in $title',
                      onChanged: (_) => setState(() {}),
                    ),
                    ..._songSlivers(
                      ctx,
                      tracks,
                      sort: _sort,
                      showControls: false,
                      compact: true,
                      onSort: () => _sortSheet(
                        ctx,
                        _sort,
                        (v) => setState(() => _sort = v),
                      ),
                      onRemoveTrack: (t) => LibraryStore.instance.toggleLove(t),
                      removeLabel: 'Unlike',
                      empty: _Empty(
                        icon: CupertinoIcons.star,
                        title: current.isEmpty ? 'No $title Yet' : 'No Results',
                        message: current.isEmpty
                            ? 'Add music to your favourites to find it here.'
                            : 'Try another search.',
                      ),
                    ),
                    if (current.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            releaseUnit(ctx, 20),
                            releaseUnit(ctx, 16),
                            releaseUnit(ctx, 20),
                            8,
                          ),
                          child: Text(
                            summary,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              color: Colors.white60,
                              fontSize: releaseUnit(ctx, 12.5),
                              fontWeight: FontWeight.w400,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 180 + MediaQuery.paddingOf(ctx).bottom,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: DynamicIslandHeader(
                  title: title,
                  showBack: true,
                  scrollController: _sc,
                  revealOffset: heroSpace - 44,
                  height: releaseUnit(ctx, 32),
                  horizontalMargin: releaseUnit(ctx, 8.5),
                  topPadding: math.max(top + 4, releaseUnit(ctx, 51)),
                  backIcon: Icons.arrow_back_rounded,
                  backIconSize: releaseUnit(ctx, 17),
                  scrollBackdropTint: Colors.black,
                  showProfile: false,
                  onBack: () => Navigator.maybePop(ctx),
                  trailingWidth: releaseUnit(ctx, 32),
                  trailing: MediaHeaderActions(
                    scroll: _sc,
                    revealOffset: heroSpace - 44,
                    diameter: releaseUnit(ctx, 32),
                    gap: releaseUnit(ctx, 10),
                    glyphSize: releaseUnit(ctx, 17),
                    verticalMenu: true,
                    onMore: () => ZenDropdown.show<void>(
                      context: ctx,
                      title: title,
                      showHeader: false,
                      autoFloating: true,
                      subtitle: summary,
                      items: [
                        ZenDropdownItem(
                          title: 'Sort By',
                          icon: CupertinoIcons.arrow_up_arrow_down,
                          onTap: () => _sortSheet(
                            ctx,
                            _sort,
                            (v) => setState(() => _sort = v),
                          ),
                        ),
                        if (current.isNotEmpty &&
                            current.any((t) => !dl.isDownloaded(t.id)))
                          ZenDropdownItem(
                            title: 'Download',
                            icon: CupertinoIcons.arrow_down_circle,
                            enabled: current.any(
                              (t) =>
                                  !dl.isDownloaded(t.id) &&
                                  !dl.isDownloading(t.id),
                            ),
                            onTap: () => _download(current),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _FavouriteCircle extends StatelessWidget {
  const _FavouriteCircle({required this.icon, this.onTap, this.busy = false});
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final d = releaseUnit(context, 41);
    return Opacity(
      opacity: onTap == null && !busy ? .45 : 1,
      child: SizedBox.square(
        dimension: math.max(44.0, d),
        child: Center(
          child: IgnorePointer(
            ignoring: onTap == null,
            child: PressableScale(
              scale: .95,
              onTap: onTap ?? () {},
              child: ReleaseHeroGlassCircle(
                diameter: d,
                child: busy
                    ? const CupertinoActivityIndicator(radius: 8)
                    : Icon(
                        icon,
                        size: releaseUnit(context, 17),
                        color: Colors.white,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DownloadedPage extends StatefulWidget {
  const _DownloadedPage();

  @override
  State<_DownloadedPage> createState() => _DownloadedPageState();
}

class _DownloadedPageState extends State<_DownloadedPage> {
  final _q = TextEditingController();
  _Sort _sort = _Sort.recent;
  int _tabIndex = 0; // 0 = Songs (left), 1 = Videos (right)

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _showDownloadedOptions(BuildContext ctx) {
    HapticFeedback.selectionClick();
    final dl = DownloadService.instance;
    ZenDropdown.show<void>(
      context: ctx,
      title: 'Downloaded Music',
      showHeader: false,
      autoFloating: true,
      subtitle: '${dl.downloadedCount} songs · ${dl.formattedTotalSize} total',
      items: [
        if (dl.downloadedCount > 0)
          ZenDropdownItem(
            title: 'Delete All Downloads',
            subtitle: 'Free up ${dl.formattedTotalSize} of storage',
            icon: CupertinoIcons.trash,
            isDestructive: true,
            onTap: () async {
              final ok = await _confirm(
                ctx,
                title: 'Delete All Downloads?',
                message:
                    'This will remove all ${dl.downloadedCount} downloaded songs from offline storage.',
                action: 'Delete All',
              );
              if (ok) {
                await dl.deleteAllDownloads();
                HapticFeedback.mediumImpact();
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'delete_all_dl_${DateTime.now().millisecondsSinceEpoch}',
                    title: 'All Downloads Removed',
                    body: 'Storage freed up',
                    leading: const Icon(
                      CupertinoIcons.trash,
                      color: Colors.white70,
                      size: 18,
                    ),
                  ),
                );
              }
            },
          ),
      ],
    );
  }

  List<DownloadedSong> _filterAndSort(
    List<DownloadedSong> items,
    String query,
    _Sort sort,
  ) {
    var list = items;
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where(
            (s) =>
                s.title.toLowerCase().contains(q) ||
                s.artist.toLowerCase().contains(q) ||
                s.album.toLowerCase().contains(q),
          )
          .toList();
    }
    switch (sort) {
      case _Sort.recent:
        list.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
      case _Sort.title:
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case _Sort.artist:
        list.sort(
          (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
        );
    }
    return list;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: DownloadService.instance,
    builder: (ctx, _) {
      final dl = DownloadService.instance;
      final allDl = dl.downloadedSongs;
      final audioDl = allDl
          .where(
            (s) =>
                !s.isVideo &&
                s.videoPath == null &&
                !s.toTrack().isVideo &&
                !Track.detectIsVideo(s.title, s.album),
          )
          .toList();
      final videoDl = allDl
          .where(
            (s) =>
                s.isVideo ||
                s.videoPath != null ||
                s.toTrack().isVideo ||
                Track.detectIsVideo(s.title, s.album),
          )
          .toList();

      final currentDl = _tabIndex == 0 ? audioDl : videoDl;
      final empty = currentDl.isEmpty;
      final downloadedSongs = _filterAndSort(currentDl, _q.text, _sort);
      final tracks = downloadedSongs
          .map(
            (s) => s.toTrack().copyWith(isVideo: _tabIndex == 1 ? true : null),
          )
          .toList();

      return _page(
        title: 'Downloaded',
        previous: 'Library',
        trailing: IconPressRipple(
          child: _CircleBtn(
            CupertinoIcons.ellipsis_vertical,
            () => _showDownloadedOptions(ctx),
          ),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: _MediaTabSwitch(
              selectedIndex: _tabIndex,
              onChanged: (idx) => setState(() => _tabIndex = idx),
              songsCount: audioDl.length,
              videosCount: videoDl.length,
            ),
          ),
          if (dl.activeDownloads.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Downloading',
                              style: _t(13, w: FontWeight.w600, c: _sub),
                            ),
                          ),
                          if (dl.activeDownloads.length > 1)
                            PressableScale(
                              scale: 0.94,
                              onTap: () {
                                HapticFeedback.mediumImpact();
                                dl.cancelAllDownloads();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _fill,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Stop All',
                                  style: _t(12, w: FontWeight.w600, c: _rose),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    for (final item in dl.activeDownloads)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: _Cover(item.track.coverUrl, radius: 6),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(15, w: FontWeight.w500),
                                      ),
                                      Text(
                                        '${item.track.artist} · ${(item.progress * 100).toInt()}%',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(12.5, c: _sub),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                PressableScale(
                                  scale: 0.92,
                                  onTap: () {
                                    HapticFeedback.mediumImpact();
                                    dl.cancelDownload(item.track.id);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _fill,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          CupertinoIcons.stop_fill,
                                          size: 11,
                                          color: _rose,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Stop',
                                          style: _t(
                                            12,
                                            w: FontWeight.w600,
                                            c: _rose,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: SizedBox(
                                height: 4,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    const ColoredBox(color: Color(0xFF18181B)),
                                    TweenAnimationBuilder<double>(
                                      tween: Tween(
                                        end: item.progress.clamp(0.0, 1.0),
                                      ),
                                      duration: const Duration(milliseconds: 260),
                                      curve: Curves.easeOutCubic,
                                      builder: (_, val, _) => FractionallySizedBox(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: val,
                                        child: Container(
                                          decoration: const BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                Color(0xFF27272A),
                                                _rose,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (!empty)
            ZenSearchSliver(
              controller: _q,
              hint: _tabIndex == 0
                  ? 'Find in Downloads'
                  : 'Find in Downloaded Videos',
              onChanged: (_) => setState(() {}),
            ),
          ..._downloadedSongSlivers(
            ctx,
            downloadedSongs,
            tracks,
            sort: _sort,
            onSort: () =>
                _sortSheet(ctx, _sort, (v) => setState(() => _sort = v)),
            empty: _Empty(
              icon: empty
                  ? (_tabIndex == 0
                        ? CupertinoIcons.arrow_down_circle
                        : CupertinoIcons.play_rectangle)
                  : Icons.search_off_rounded,
              title: empty
                  ? (_tabIndex == 0
                        ? 'No Downloaded Songs'
                        : 'No Downloaded Videos')
                  : 'No Results',
              message: empty
                  ? (_tabIndex == 0
                        ? 'Tap the three dots on any song, album, or playlist and choose “Download” for 100% offline playback.'
                        : 'Download official music videos for offline playback.')
                  : 'Nothing in Downloaded ${_tabIndex == 0 ? "Songs" : "Videos"} matches “${_q.text.trim()}”.',
            ),
          ),
        ],
      );
    },
  );
}

List<Widget> _downloadedSongSlivers(
  BuildContext c,
  List<DownloadedSong> downloadedSongs,
  List<Track> songs, {
  required _Sort sort,
  required VoidCallback onSort,
  required Widget empty,
}) {
  if (downloadedSongs.isEmpty) return [SliverToBoxAdapter(child: empty)];
  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
        child: Column(
          children: [
            _PlayShuffle(
              onPlay: () => _play(c, songs, 0),
              onShuffle: () => _shuffle(c, songs),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: PressableScale(
                onTap: onSort,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        sort.label,
                        style: _t(15, w: FontWeight.w600, c: _rose),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        CupertinoIcons.arrow_up_arrow_down,
                        size: 18,
                        color: _rose,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    SliverList(
      delegate: SliverChildBuilderDelegate(
        (ctx, i) {
          final s = downloadedSongs[i];
          final t = songs[i];
          return Dismissible(
            key: ValueKey('dl_${s.id}'),
            direction: DismissDirection.horizontal,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 20),
              color: const Color(0xFF007AFF),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.text_badge_plus,
                    color: Colors.white,
                    size: 22,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Play Next',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            secondaryBackground: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              color: const Color(0xFFFF3B30),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    'Delete',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(CupertinoIcons.trash, color: Colors.white, size: 20),
                ],
              ),
            ),
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.startToEnd) {
                final player = Provider.of<PlayerState>(ctx, listen: false);
                player.enqueuePlayNextSequential(t);
                return false; // Keep in downloaded list
              }
              return true;
            },
            onDismissed: (direction) async {
              if (direction == DismissDirection.endToStart) {
                HapticFeedback.mediumImpact();
                await DownloadService.instance.deleteDownload(s.id);
                IslandNotifier.instance.show(
                  IslandNotification(
                    id: 'dismiss_dl_${s.id}',
                    title: 'Removed from Downloads',
                    body: t.title,
                    leading: const Icon(
                      CupertinoIcons.trash,
                      color: Colors.white70,
                      size: 18,
                    ),
                  ),
                );
              }
            },
            child: _DownloadedSongRow(
              downloadedSong: s,
              track: t,
              onTap: () => _play(ctx, songs, i),
              onLong: () => _trackActions(ctx, t),
              trailing: _MoreBtn(
                (anchor) => _trackActions(ctx, t, anchor: anchor),
              ),
            ),
          );
        },
        childCount: downloadedSongs.length,
        addAutomaticKeepAlives: false,
      ),
    ),
  ];
}

class _DownloadedSongRow extends StatelessWidget {
  const _DownloadedSongRow({
    required this.downloadedSong,
    required this.track,
    required this.onTap,
    required this.onLong,
    required this.trailing,
  });

  final DownloadedSong downloadedSong;
  final Track track;
  final VoidCallback onTap, onLong;
  final Widget trailing;

  @override
  Widget build(
    BuildContext context,
  ) => Selector<PlayerState, ({Object? id, bool playing})>(
    selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
    builder: (context, s, child) {
      final active = s.id == track.id;
      final isVid =
          track.isVideo || Track.detectIsVideo(track.title, track.album);
      final artW = isVid ? 48.0 * 16 / 9 : 48.0;
      return RepaintBoundary(
        child: PressableScale(
          scale: 0.985,
          onTap: onTap,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPress: onLong,
            child: Padding(
              padding: const EdgeInsets.only(left: 20, right: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: artW,
                    height: 48,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Frame(
                          radius: 6,
                          child: _Cover(track.coverUrl, radius: 0),
                        ),
                        if (active)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              color: Colors.black.withValues(alpha: 0.50),
                              alignment: Alignment.center,
                              child: _EqBars(
                                playing: s.playing,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      height: 62,
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: _hair, width: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  MediaNormalizer.cleanCompactTitle(
                                    track.title,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _t(
                                    15,
                                    w: FontWeight.w600,
                                    c: active ? _rose : Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    const Icon(
                                      CupertinoIcons.arrow_down_circle_fill,
                                      color: _rose,
                                      size: 12,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        '${track.artist} • ${downloadedSong.formattedSize}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(12.5, c: _sub),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          trailing,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  Rows & small widgets
 * ═══════════════════════════════════════════════════════════════════ */
class _ListRow extends StatelessWidget {
  const _ListRow({
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.thumb = 52,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final double thumb;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.985,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.only(left: 20, right: 14),
      child: Row(
        children: [
          SizedBox(width: thumb, height: thumb, child: leading),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              constraints: BoxConstraints(minHeight: thumb + 16),
              alignment: Alignment.centerLeft,
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _hair, width: 0.5)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(15, c: Colors.white),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(12.5, c: _sub),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.track,
    required this.onTap,
    required this.onLong,
    required this.trailing,
    this.compact = false,
  });
  final Track track;
  final VoidCallback onTap, onLong;
  final Widget trailing;
  final bool compact;

  @override
  Widget build(BuildContext context) =>
      Selector<PlayerState, ({Object? id, bool playing})>(
        selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
        builder: (context, s, child) {
          final active = s.id == track.id;
          final isVid =
              track.isVideo || Track.detectIsVideo(track.title, track.album);
          final artW = isVid
              ? (compact ? releaseUnit(context, 40) * 16 / 9 : 48.0 * 16 / 9)
              : (compact ? releaseUnit(context, 40) : 48.0);
          final artH = compact ? releaseUnit(context, 40) : 48.0;
          final rowH = compact
              ? math.max(
                  releaseUnit(context, 52),
                  releaseTextRoom(context, 14, 1) +
                      releaseTextRoom(context, 11.5, 1) +
                      8,
                )
              : 62.0;
          return RepaintBoundary(
            child: PressableScale(
              scale: 0.985,
              onTap: onTap,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPress: onLong,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: compact ? releaseUnit(context, 17) : 20,
                    right: compact ? releaseUnit(context, 8) : 8,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: artW,
                        height: artH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _Frame(
                              radius: compact ? releaseUnit(context, 4) : 6,
                              child: _Cover(track.coverUrl, radius: 0),
                            ),
                            if (active)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  compact ? releaseUnit(context, 4) : 6,
                                ),
                                child: Container(
                                  color: Colors.black.withValues(alpha: 0.50),
                                  alignment: Alignment.center,
                                  child: _EqBars(
                                    playing: s.playing,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: compact ? releaseUnit(context, 10.5) : 12,
                      ),
                      Expanded(
                        child: Container(
                          height: rowH,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: compact
                                    ? Colors.white.withValues(alpha: .13)
                                    : _hair,
                                width: 0.5,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      MediaNormalizer.cleanCompactTitle(
                                        track.title,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _t(
                                        compact ? releaseUnit(context, 14) : 15,
                                        w: FontWeight.w600,
                                        c: active ? _rose : Colors.white,
                                      ),
                                    ),
                                    Text(
                                      track.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _t(
                                        compact
                                            ? releaseUnit(context, 11.5)
                                            : 12.5,
                                        c: compact ? Colors.white70 : _sub,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              trailing,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _MoreBtn extends StatelessWidget {
  const _MoreBtn(this.onTap);
  final ValueChanged<Offset?> onTap;

  @override
  Widget build(BuildContext context) => IconPressRipple(
    child: PressableScale(
      scale: 0.85,
      onTap: () => onTap(ZenDropdown.anchorOf(context)),
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(height: 2.6),
                Container(
                  width: 3.5,
                  height: 3.5,
                  decoration: const BoxDecoration(
                    color: Color(0xFFC4C4CA),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _CircleBtn extends StatelessWidget {
  const _CircleBtn(this.icon, this.onTap);
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.88,
    onTap: () {
      HapticFeedback.lightImpact();
      onTap();
    },
    child: AppleGlass(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 32,
        height: 32,
        child: Center(child: Icon(icon, size: 18, color: Colors.white)),
      ),
    ),
  );
}

class _TextBtn extends StatelessWidget {
  const _TextBtn(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.92,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Text(
        label,
        style: _t(16, w: FontWeight.w600, c: _rose),
      ),
    ),
  );
}

class _PlayShuffle extends StatelessWidget {
  const _PlayShuffle({required this.onPlay, required this.onShuffle});
  final VoidCallback onPlay, onShuffle;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ZenPlayButton(height: 48, onTap: onPlay, label: 'Play'),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: ZenShuffleButton(height: 48, onTap: onShuffle, label: 'Shuffle'),
      ),
    ],
  );
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => _SpringAppear(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(40, 48, 40, 24),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0x0FFFFFFF),
            ),
            child: Icon(icon, size: 28, color: _rose),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: _t(17, w: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: _t(13, c: _sub),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  Images
 * ═══════════════════════════════════════════════════════════════════ */
class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.radius = 6.0});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    foregroundDecoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white12, width: 0.5),
    ),
    child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
  );
}

class _LikedCover extends StatelessWidget {
  const _LikedCover();

  @override
  Widget build(BuildContext context) => const FavouriteSongsArtwork();
}

class _Cover extends StatelessWidget {
  const _Cover(this.url, {this.radius = 6.0});
  final String url;
  final double radius;

  Widget get _ph => Container(
    color: Colors.white.withValues(alpha: 0.06),
    child: const Icon(Icons.music_note_rounded, color: Colors.white24),
  );

  @override
  Widget build(BuildContext context) {
    Widget content;
    final isLocal = url.startsWith('file://') || url.startsWith('/');
    if (url.isEmpty) {
      content = _ph;
    } else if (isLocal) {
      final f = File(url.replaceFirst('file://', ''));
      content = f.existsSync()
          ? Image.file(
              f,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => _ph,
            )
          : _ph;
    } else {
      content = ZenCachedArtwork(
        url: url,
        targetSize: 400,
        memCacheWidth: 400,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        fadeInDuration: const Duration(milliseconds: 160),
        errorWidget: _ph,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: content,
    );
  }
}

class _Avatar extends StatefulWidget {
  const _Avatar(this.url, this.size, {this.artistName});
  final String url;
  final double size;
  final String? artistName;

  @override
  State<_Avatar> createState() => _AvatarState();
}

class _AvatarState extends State<_Avatar> {
  String? _resolved;

  @override
  void initState() {
    super.initState();
    _lookup();
  }

  @override
  void didUpdateWidget(covariant _Avatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistName != widget.artistName ||
        oldWidget.url != widget.url) {
      _resolved = null;
      _lookup();
    }
  }

  void _lookup() {
    final name = widget.artistName?.trim() ?? '';
    if (name.isEmpty) return;
    final cached = ArtistService.instance.getCachedImage(name);
    if (cached != null && cached.isNotEmpty) {
      _resolved = cached;
      return;
    }
    ArtistService.instance.resolveArtistImage(name).then((img) {
      if (!mounted || img == null || img.isEmpty) return;
      if (_resolved != img) setState(() => _resolved = img);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final displayUrl = (_resolved != null && _resolved!.isNotEmpty)
        ? _resolved!
        : widget.url;
    return ClipOval(
      child: Container(
        width: widget.size,
        height: widget.size,
        color: Colors.white.withValues(alpha: 0.08),
        child: ZenCachedArtwork(
          url: displayUrl,
          targetSize: (widget.size * 2).toInt(),
          memCacheWidth: (widget.size * 2).toInt(),
          isArtistAvatar: true,
          fit: BoxFit.cover,
          errorWidget: Icon(
            Icons.person_rounded,
            size: widget.size * 0.5,
            color: Colors.white38,
          ),
        ),
      ),
    );
  }
}

/// 2×2 collage for playlists with 4+ songs, a single cover for fewer.
class _Collage extends StatelessWidget {
  const _Collage(this.urls, {this.radius = 12});
  final List<String> urls;
  final double radius;

  Widget _img(String u) => SizedBox.expand(
    child: ZenCachedArtwork(
      url: u,
      targetSize: 300,
      memCacheWidth: 300,
      fit: BoxFit.cover,
      errorWidget: Container(color: Colors.white.withValues(alpha: 0.06)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (urls.isEmpty) {
      child = const Center(
        child: Icon(Icons.queue_music_rounded, size: 34, color: _rose),
      );
    } else if (urls.length < 4) {
      child = _img(urls.first);
    } else {
      child = Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: _img(urls[0])),
                Expanded(child: _img(urls[1])),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(child: _img(urls[2])),
                Expanded(child: _img(urls[3])),
              ],
            ),
          ),
        ],
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: Colors.white.withValues(alpha: 0.06),
        child: child,
      ),
    );
  }
}

/* ═══════════════════════════════════════════════════════════════════
 *  Now-playing equalizer
 * ═══════════════════════════════════════════════════════════════════ */
typedef _EqBars = EqualizerBars;
