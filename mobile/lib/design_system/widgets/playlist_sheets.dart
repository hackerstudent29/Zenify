import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/track.dart';
import '../../services/dock_visibility.dart';
import '../../services/library_store.dart';
import '../../services/settings_service.dart';
import '../../utils/media_normalizer.dart';
import '../apple/apple_music_kit.dart' show AM;
import 'media_action_surface.dart';

const _rose = AM.rose;

bool _reduced(BuildContext context) =>
    SettingsState.instance.reduceMotion ||
    MediaQuery.disableAnimationsOf(context);

Duration _dur(BuildContext c, int ms) =>
    _reduced(c) ? Duration.zero : Duration(milliseconds: ms);

Color _fg(BuildContext c) => MediaActionSurface.foregroundOf(c);

TextStyle _text(
  Color color,
  double size, {
  FontWeight weight = FontWeight.w400,
}) =>
    TextStyle(
      fontFamily: 'SF Pro',
      color: color,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: -.2,
    );

/// Glass playlist sheets matching SleepTimerSheet & StudioFxSheet.
abstract final class PlaylistSheets {
  static Future<T?> _show<T>(
    BuildContext context,
    Widget child,
  ) async {
    if (SettingsState.instance.hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
    if (!context.mounted) return null;
    return DockVisibility.runModal<T?>(
      () => showModalBottomSheet<T>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.27),
        enableDrag: true,
        sheetAnimationStyle: AnimationStyle(
          duration: _dur(context, 260),
          reverseDuration: _dur(context, 200),
        ),
        builder: (_) => child,
      ),
    );
  }

  /// Returns a validated name. The existing library screen creates the
  /// playlist and opens its page after the sheet has been dismissed.
  static Future<String?> showCreate(BuildContext context) => _show<String>(
    context,
    const _PlaylistNameSheet(title: 'New Playlist', action: 'Create'),
  );

  /// Renames an existing playlist with the same lightweight glass sheet.
  static Future<String?> showRename(
    BuildContext context, {
    required String initialName,
  }) => _show<String>(
    context,
    _PlaylistNameSheet(
      title: 'Rename Playlist',
      action: 'Save',
      initialName: initialName,
    ),
  );

  /// Retains the existing track-action entry point and single destination.
  static Future<void> showAdd(
    BuildContext context,
    Track track, {
    BuildContext? modalContext,
  }) async {
    final host = modalContext ?? context;
    final result = await _show<_PlaylistDestination>(
      context,
      _AddToPlaylistSheet(track: track),
    );
    if (result == null || !host.mounted) return;

    final store = LibraryStore.instance;
    if (result.name != null) {
      store.createPlaylist(result.name!, first: track);
    } else if (result.id != null &&
        store.playlistById(result.id!) != null) {
      store.addToPlaylist(result.id!, track);
    } else {
      ScaffoldMessenger.maybeOf(host)?.showSnackBar(
        const SnackBar(content: Text('Playlist no longer available.')),
      );
    }
  }
}

class _PlaylistDestination {
  const _PlaylistDestination.existing(this.id) : name = null;
  const _PlaylistDestination.create(this.name) : id = null;
  final String? id;
  final String? name;
}

Widget _press(
  BuildContext c, {
  required Widget child,
  required VoidCallback? onTap,
  String? label,
  bool? selected,
  bool lightweight = false,
}) {
  final enabled = onTap != null;
  return Semantics(
    button: true,
    enabled: enabled,
    selected: selected,
    label: label,
    child: enabled
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: child,
          )
        : child,
  );
}

Widget _pill(
  BuildContext c,
  String label,
  VoidCallback? tap, {
  bool primary = false,
}) {
  final fg = _fg(c);
  final enabled = tap != null;
  return _press(
    c,
    label: label,
    onTap: tap,
    child: Opacity(
      opacity: enabled ? 1 : .38,
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fg.withValues(alpha: primary ? .10 : .075),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: _text(primary ? _rose : fg, 15, weight: FontWeight.w600),
        ),
      ),
    ),
  );
}

Widget _footer(BuildContext c, String action, VoidCallback? confirm) => Row(
  children: [
    Expanded(child: _pill(c, 'Cancel', () => Navigator.of(c).pop())),
    const SizedBox(width: 9),
    Expanded(flex: 2, child: _pill(c, action, confirm, primary: true)),
  ],
);

Widget _group(BuildContext c, List<Widget> children) => Container(
  clipBehavior: Clip.antiAlias,
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(15),
    color: _fg(c).withValues(alpha: .065),
    border: Border.all(color: _fg(c).withValues(alpha: .07), width: .7),
  ),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (int i = 0; i < children.length; i++) ...[
        if (i > 0)
          Divider(
            height: 1,
            thickness: .5,
            indent: 13,
            endIndent: 13,
            color: _fg(c).withValues(alpha: .09),
          ),
        children[i],
      ],
    ],
  ),
);

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.body});
  final String title;
  final Widget Function(BuildContext) body;

  @override
  Widget build(BuildContext context) {
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxHeight = math.min(
            constraints.maxHeight,
            screenHeight * .88,
          );
          return SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Align(
              heightFactor: 1,
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: RepaintBoundary(
                  child: MediaActionSurface(
                    allowAdaptive: false,
                    maxHeight: maxHeight,
                    radius: BorderRadius.circular(29),
                    child: Builder(
                      builder: (c) {
                        final fg = _fg(c);
                        return SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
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
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      title,
                                      style: _text(
                                        fg,
                                        20,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  _press(
                                    c,
                                    label: 'Close',
                                    onTap: () => Navigator.of(c).pop(),
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: fg.withValues(alpha: .08),
                                      ),
                                      child: Icon(
                                        CupertinoIcons.xmark,
                                        size: 14,
                                        color: fg.withValues(alpha: .75),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                                _reduced(c)
                                    ? body(c)
                                    : TweenAnimationBuilder<double>(
                                        tween: Tween(begin: 0, end: 1),
                                        duration: const Duration(
                                          milliseconds: 220,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        builder: (_, t, child) => Opacity(
                                          opacity: t,
                                          child: Transform.translate(
                                            offset: Offset(0, (1 - t) * 8),
                                            child: child,
                                          ),
                                        ),
                                        child: body(c),
                                      ),
                              ],
                            ),
                          );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

void _focusAfterRoute(
  BuildContext context,
  FocusNode node,
  bool Function() shouldFocus,
) {
  final anim = ModalRoute.of(context)?.animation;
  if (anim == null || anim.status == AnimationStatus.completed) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (shouldFocus()) node.requestFocus();
    });
    return;
  }
  void onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      anim.removeStatusListener(onStatus);
      if (shouldFocus()) node.requestFocus();
    }
  }
  anim.addStatusListener(onStatus);
}

Widget _nameField(
  BuildContext c,
  TextEditingController controller, {
  FocusNode? focusNode,
  String hint = 'Enter a name',
  VoidCallback? onSubmit,
}) =>
    TextField(
      controller: controller,
      focusNode: focusNode,
      maxLength: 80,
      cursorColor: _rose,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      style: _text(_fg(c), 15),
      onSubmitted: (_) => onSubmit?.call(),
      decoration: InputDecoration(
        counterText: '',
        hintText: hint,
        hintStyle: _text(_fg(c).withValues(alpha: .45), 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 14,
        ),
        isDense: true,
        border: InputBorder.none,
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (_, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear name',
                  onPressed: controller.clear,
                  icon: Icon(
                    CupertinoIcons.xmark_circle_fill,
                    size: 18,
                    color: _fg(c).withValues(alpha: .53),
                  ),
                ),
        ),
      ),
    );

class _PlaylistNameSheet extends StatefulWidget {
  const _PlaylistNameSheet({
    required this.title,
    required this.action,
    this.initialName = '',
  });

  final String title;
  final String action;
  final String initialName;

  @override
  State<_PlaylistNameSheet> createState() => _PlaylistNameSheetState();
}

class _PlaylistNameSheetState extends State<_PlaylistNameSheet> {
  late final TextEditingController _name;
  final _focus = FocusNode();
  bool _autoFocused = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_autoFocused) return;
    _autoFocused = true;
    _focusAfterRoute(context, _focus, () {
      if (!mounted) return false;
      if (widget.initialName.isNotEmpty) {
        _name.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _name.text.length,
        );
      }
      return true;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
    title: widget.title,
    body: (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 9, bottom: 7),
          child: Text(
            'Playlist name',
            style: _text(_fg(c).withValues(alpha: .60), 12),
          ),
        ),
        _group(c, [_nameField(c, _name, focusNode: _focus, onSubmit: _submit)]),
        const SizedBox(height: 16),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _name,
          builder: (_, value, _) => _footer(
            c,
            widget.action,
            value.text.trim().isEmpty ? null : _submit,
          ),
        ),
      ],
    ),
  );
}

class _AddToPlaylistSheet extends StatefulWidget {
  const _AddToPlaylistSheet({required this.track});
  final Track track;
  @override
  State<_AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends State<_AddToPlaylistSheet> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  late final Map<String, String> _coverUrls;
  String? _selectedId;
  bool _new = false;
  bool _autoFocused = false;

  @override
  void initState() {
    super.initState();
    final store = LibraryStore.instance;
    _new = store.playlists.isEmpty;
    _coverUrls = {
      for (final p in store.playlists)
        p.id: (() {
          final tracks = store.playlistTracks(p);
          return tracks.isEmpty ? '' : tracks.first.coverUrl;
        })(),
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_autoFocused) return;
    _autoFocused = true;
    if (_new) {
      _focusAfterRoute(context, _focus, () => mounted && _new);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    if (_new) {
      final name = _name.text.trim();
      if (name.isNotEmpty) {
        Navigator.of(context).pop(_PlaylistDestination.create(name));
      }
    } else if (_selectedId != null) {
      Navigator.of(context).pop(_PlaylistDestination.existing(_selectedId));
    }
  }

  Widget _art(BuildContext c, String url, {double size = 40}) {
    Widget placeholder() => Container(
      color: _fg(c).withValues(alpha: .08),
      alignment: Alignment.center,
      child: Icon(
        CupertinoIcons.music_note,
        color: _fg(c).withValues(alpha: .65),
        size: 18,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: url.trim().isEmpty
            ? placeholder()
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: 160,
                memCacheHeight: 160,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (_, _) => placeholder(),
                errorWidget: (_, _, _) => placeholder(),
              ),
      ),
    );
  }

  Widget _newRow(BuildContext c) => _press(
    c,
    label: 'New Playlist',
    lightweight: true,
    onTap: () {
      HapticFeedback.selectionClick();
      final expanding = !_new;
      setState(() {
        _new = expanding;
        if (_new) _selectedId = null;
      });
      if (expanding) {
        final delay = _dur(c, 220);
        if (delay == Duration.zero) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _new) _focus.requestFocus();
          });
        } else {
          Future.delayed(delay, () {
            if (mounted && _new) _focus.requestFocus();
          });
        }
      } else {
        _focus.unfocus();
      }
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _fg(c).withValues(alpha: .08),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: const Icon(CupertinoIcons.add, color: _rose, size: 22),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              'New Playlist',
              style: _text(_rose, 14, weight: FontWeight.w600),
            ),
          ),
          AnimatedRotation(
            turns: _new ? .25 : 0,
            duration: _dur(c, 220),
            curve: Curves.easeOutCubic,
            child: Icon(
              CupertinoIcons.chevron_right,
              size: 13,
              color: _fg(c).withValues(alpha: .58),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _playlistRow(BuildContext c, UserPlaylist p) {
    final selected = !_new && _selectedId == p.id;
    return _press(
      c,
      label: p.name,
      selected: selected,
      lightweight: true,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _new = false;
          _selectedId = p.id;
        });
      },
      child: Container(
        color: selected
            ? _fg(c).withValues(alpha: .075)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            _art(c, _coverUrls[p.id] ?? ''),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _text(
                      selected ? _rose : _fg(c),
                      14,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${p.trackIds.length} songs',
                    style: _text(_fg(c).withValues(alpha: .60), 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? _rose : Colors.transparent,
                border: Border.all(
                  color: selected ? _rose : _fg(c).withValues(alpha: .25),
                  width: 1.2,
                ),
              ),
              child: AnimatedScale(
                duration: _dur(c, 220),
                curve: Curves.easeOutBack,
                scale: selected ? 1 : 0,
                child: const Icon(
                  CupertinoIcons.checkmark_alt,
                  size: 13,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    return _SheetFrame(
      title: 'Add to Playlist',
      body: (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _art(c, widget.track.coverUrl, size: 46),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MediaNormalizer.cleanTitle(widget.track.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(_fg(c), 15, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(_fg(c).withValues(alpha: .65), 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _group(c, [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _newRow(c),
                AnimatedSize(
                  duration: _dur(c, 250),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _new
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                          child: _group(c, [
                            _nameField(
                              c,
                              _name,
                              focusNode: _focus,
                              hint: 'Playlist name',
                              onSubmit: _submit,
                            ),
                          ]),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
            for (final p in store.playlists) _playlistRow(c, p),
          ]),
          const SizedBox(height: 16),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _name,
            builder: (_, value, _) => _footer(
              c,
              _new ? 'Create & Add' : 'Add',
              (_new ? value.text.trim().isNotEmpty : _selectedId != null)
                  ? _submit
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
