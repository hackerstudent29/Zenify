import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' hide RepeatMode;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/rendering.dart'
    show RenderProxySliver, SliverHitTestResult;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../design_system/widgets/zen_dropdown.dart';
import '../../models/playback_context.dart';
import '../../services/media_router.dart';
import '../../services/player_state.dart';
import '../../services/queue_state.dart';
import 'player_kit.dart';

class QueuePanel extends StatefulWidget {
  const QueuePanel({
    super.key,
    required this.onJumpTo,
    required this.onPlayHistory,
    this.onGoToArtist,
    this.onReorderingChanged,
  });

  final ValueChanged<QueueEntry> onJumpTo;
  final ValueChanged<QueueEntry> onPlayHistory;
  final ValueChanged<dynamic>? onGoToArtist;
  final ValueChanged<bool>? onReorderingChanged;

  @override
  State<QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends State<QueuePanel> {
  final GlobalKey _queueCenterKey = GlobalKey();
  Timer? _timer;

  int _token = -1;

  bool _dragging = false;

  // ------------------------------------------------------------
  // Drag lifecycle
  // ------------------------------------------------------------

  void _drag(bool active) {
    if (_dragging == active) return;

    _dragging = active;

    if (active) {
      HapticFeedback.selectionClick();
    }

    widget.onReorderingChanged?.call(active);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _drag(false);
    super.dispose();
  }

  // ------------------------------------------------------------
  // Queue reordering
  // ------------------------------------------------------------

  void _move(QueueState q, List<QueueEntry?> rows, int from, int to) {
    // Flutter's onReorderItem supplies the destination
    // index AFTER removing the original item.
    //
    // Do not subtract one again.

    final rest = [...rows];

    final song = rest.removeAt(from);

    if (song == null || from == to || q.indexOf(song) < 0) {
      return;
    }

    // A null row represents the Upcoming heading.
    final divider = rest.indexOf(null);

    final pin = divider < 0 ? song.isManualPin : to <= divider;

    final next = to < rest.length ? rest[to] : null;

    final prev = to > 0 ? rest[to - 1] : null;

    // Locate the actual neighbouring queue entry.
    // QueueEntry equality uses UID, so duplicate songs
    // can be reordered independently.

    final after = next == null || (from < to && prev != null);

    final anchor = after ? prev : next;

    if (anchor == null) return;

    final live = q.upNext.toList()..remove(song);

    final at = live.indexOf(anchor);

    if (at < 0) return;

    q.reorderUnified(song, at + (after ? 1 : 0), asManualPin: pin);
  }

  // ------------------------------------------------------------
  // Existing Zenify song actions
  // ------------------------------------------------------------

  void _menu(QueueState q, QueueEntry e) {
    HapticFeedback.mediumImpact();

    final names = e.track.artistNames;

    ZenDropdown.showTrackMenu(
      context: context,
      track: e.track,
      trackTitle: e.title,
      artistName: e.artist,
      albumName: e.track.album,
      coverUrl: e.coverUrl,
      onPlayNext: () => q.moveToTop(e),
      onPlayLater: () => q.moveToBottom(e),
      onGoToArtist: widget.onGoToArtist == null
          ? null
          : () => widget.onGoToArtist!(names.isEmpty ? e.artist : names.first),
      onGoToAlbum: () =>
          MediaRouter.openForTrack(context, e.track, useShellTab: true),
      extraItems: [
        ZenDropdownItem(
          title: 'Remove from Queue',
          icon: CupertinoIcons.trash,
          isDestructive: true,
          onTap: () => q.remove(e),
        ),
      ],
    );
  }

  // ------------------------------------------------------------
  // Main layout
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final q = context.watch<QueueState>();

    // Preserve the existing undo behaviour.
    if (_token != q.undoToken) {
      _token = q.undoToken;

      _timer?.cancel();

      if (q.canUndo) {
        _timer = Timer(const Duration(seconds: 4), q.dismissUndo);
      }
    }

    final history = q.history;
    final currentId = context.select<PlayerState, String?>(
      (p) => p.currentTrack?.id,
    );
    final up = currentId == null || currentId.isEmpty
        ? q.upNext
        : q.upNext.where((e) => e.track.id != currentId).toList();

    final pins = up.where((e) => e.isManualPin).toList();

    // A single reorderable list allows dragging between
    // Queue and Upcoming without including History.

    final rows = <QueueEntry?>[
      ...pins,
      if (pins.isNotEmpty && pins.length < up.length) null,
      ...up.where((e) => !e.isManualPin),
    ];

    return LayoutBuilder(
      builder: (context, box) {
        final size = MediaQuery.sizeOf(context);

        final safe = MediaQuery.paddingOf(context);

        final w = box.maxWidth;

        final portrait = size.width <= size.height;

        // Reference screenshot width: 699 physical pixels.
        // Adapt the reference geometry to the Flutter viewport.

        final u = (portrait ? w : math.min(w, 460.0)).clamp(320.0, 495.0) / 699;

        // Match PlayerShell's existing horizontal alignment.

        final pad = portrait
            ? math.max(
                math.max(w * .076, (w - 420) / 2),
                math.max(safe.left, safe.right) + 8,
              )
            : 24.0;

        final inset = EdgeInsets.symmetric(horizontal: pad);

        // --------------------------------------------------------
        // Typography
        // --------------------------------------------------------

        TextStyle style(double px, {double alpha = 1, bool bold = false}) {
          return TextStyle(
            fontFamily: 'SF Pro',
            fontSize: px * u,
            height: 1.16,
            letterSpacing: -.4 * u,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            color: Colors.white.withValues(alpha: alpha),
          );
        }

        // --------------------------------------------------------
        // Shuffle, repeat and autoplay pills
        // --------------------------------------------------------

        Widget pill(String label, IconData icon, bool on, VoidCallback tap) {
          return Expanded(
            child: Semantics(
              label: label,
              button: true,
              toggled: on,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  tap();
                },
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 62 * u,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? Colors.white : const Color(0x1AFFFFFF),
                      borderRadius: BorderRadius.circular(40 * u),
                    ),
                    child: Icon(
                      icon,
                      size: 35 * u,
                      color: on ? Colors.black87 : Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        // --------------------------------------------------------
        // Section heading
        // --------------------------------------------------------

        Widget header(String text, [VoidCallback? clear]) {
          return Container(
            constraints: BoxConstraints(minHeight: 111 * u),
            padding: inset,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(text, style: style(28, bold: true)),
                  ),
                ),
                if (clear != null)
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: clear,
                    child: Text('Clear', style: style(28, alpha: .56)),
                  ),
              ],
            ),
          );
        }

        // --------------------------------------------------------
        // Individual song row
        // --------------------------------------------------------

        Widget row(QueueEntry e, [int? index]) {
          final past = index == null;

          final art = 79 * u;

          final wide =
              e.track.isVideo ||
              e.id.startsWith('vid-') ||
              e.id.startsWith('video-');

          Widget line(String text, TextStyle font) {
            return Text(
              text,
              style: font,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            );
          }

          return Container(
            // Full-width translucent History background.
            color: past ? const Color(0x26000000) : Colors.transparent,
            padding: inset,
            constraints: BoxConstraints(minHeight: (past ? 96 : 100) * u),
            child: Row(
              children: [
                // -----------------------------------------------
                // Tap and long-press region
                // -----------------------------------------------
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () =>
                        (past ? widget.onPlayHistory : widget.onJumpTo)(e),
                    onLongPress: past ? null : () => _menu(q, e),
                    child: Row(
                      children: [
                        // Album artwork
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8 * u),
                          child: SizedBox(
                            width: wide ? art * 16 / 9 : art,
                            height: art,
                            child: CoverImage(e.coverUrl),
                          ),
                        ),
                        SizedBox(width: 27 * u),
                        // Title and artist
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              line(e.title, style(28)),
                              SizedBox(height: 2 * u),
                              line(
                                e.track.displayArtists,
                                style(22, alpha: .55),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // -----------------------------------------------
                // Dedicated reorder handle
                // -----------------------------------------------
                if (index != null)
                  ReorderableDragStartListener(
                    index: index,
                    child: Container(
                      // This transparent colour is intentional.
                      // It makes the complete 48px area
                      // participate in hit testing.
                      color: Colors.transparent,
                      width: 48,
                      height: math.max(44, 96 * u),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: EdgeInsets.only(right: 6 * u),
                          child: Icon(
                            CupertinoIcons.line_horizontal_3,
                            size: 34 * u,
                            color: Colors.white30,
                            semanticLabel: 'Move ${e.title}',
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }

        // --------------------------------------------------------
        // Main panel
        // --------------------------------------------------------

        return Column(
          children: [
            // ----------------------------------------------------
            // Fixed controls
            // ----------------------------------------------------
            Padding(
              padding: inset,
              child: SizedBox(
                height: 80 * u,
                child: Row(
                  children: [
                    pill(
                      'Shuffle',
                      CupertinoIcons.shuffle,
                      q.shuffle,
                      q.toggleShuffle,
                    ),
                    SizedBox(width: 20 * u),
                    pill(
                      'Repeat',
                      q.repeatMode == RepeatMode.one
                          ? CupertinoIcons.repeat_1
                          : CupertinoIcons.repeat,
                      q.repeatMode != RepeatMode.off,
                      q.cycleRepeat,
                    ),
                    SizedBox(width: 20 * u),
                    pill(
                      'Autoplay',
                      CupertinoIcons.infinite,
                      q.autoplay,
                      () => q.toggleAutoplay(refreshIfOn: true),
                    ),
                  ],
                ),
              ),
            ),

            // ----------------------------------------------------
            // Scrollable content
            // ----------------------------------------------------
            Expanded(
              child: Stack(
                children: [
                  Listener(
                    onPointerCancel: (_) => _drag(false),
                    onPointerUp: (_) => _drag(false),
                    child: CustomScrollView(
                      primary: false,
                      center: _queueCenterKey,
                      physics: const ClampingScrollPhysics(),
                      slivers: [
                        // ----------------------------------------
                        // History (hidden above offset 0; revealed on scroll down)
                        // ----------------------------------------
                        if (history.isNotEmpty) ...[
                          SliverToBoxAdapter(
                            child: header('History', q.clearHistory),
                          ),
                          _HistoryClip(
                            child: SliverList.builder(
                              itemCount: history.length,
                              itemBuilder: (_, i) =>
                                  row(history[history.length - 1 - i]),
                            ),
                          ),
                        ],

                        // ----------------------------------------
                        // Queue heading (center anchor at offset 0)
                        // ----------------------------------------
                        if (pins.isNotEmpty)
                          SliverToBoxAdapter(
                            key: _queueCenterKey,
                            child: header('Queue', () {
                              if (pins.length == up.length) {
                                q.clear();
                              } else {
                                q.dismissUndo();
                                for (final e in pins) {
                                  q.removeSilently(e);
                                }
                              }
                            }),
                          )
                        else if (up.isNotEmpty)
                          SliverToBoxAdapter(
                            key: _queueCenterKey,
                            child: header('Upcoming'),
                          )
                        else
                          SliverToBoxAdapter(
                            key: _queueCenterKey,
                            child: const SizedBox.shrink(),
                          ),

                        // ----------------------------------------
                        // Queue and Upcoming
                        // ----------------------------------------
                        SliverReorderableList(
                          itemCount: rows.length,
                          onReorderStart: (_) => _drag(true),
                          onReorderEnd: (_) => _drag(false),
                          onReorderItem: (from, to) {
                            _move(q, rows, from, to);
                          },
                          // Floating row while dragging.
                          proxyDecorator: (child, _, animation) {
                            return Material(
                              color: const Color(0xE6353535),
                              borderRadius: BorderRadius.circular(12),
                              child: child,
                            );
                          },
                          itemBuilder: (_, i) {
                            final e = rows[i];

                            // Upcoming section divider.
                            // It has no drag listener.
                            if (e == null) {
                              return KeyedSubtree(
                                key: const ValueKey('upcoming'),
                                child: header('Upcoming'),
                              );
                            }

                            // Swipe-to-remove remains available
                            // for Queue and Upcoming.
                            return Dismissible(
                              key: ValueKey(e.uid),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                color: const Color(0xFFFF453A),
                                alignment: Alignment.centerRight,
                                padding: inset,
                                child: const Icon(
                                  CupertinoIcons.trash_fill,
                                  color: Colors.white,
                                ),
                              ),
                              onDismissed: (_) {
                                q.remove(e);
                              },
                              child: row(e, i),
                            );
                          },
                        ),

                        // ----------------------------------------
                        // Empty queue
                        // ----------------------------------------
                        if (up.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                q.autoplayLoading
                                    ? 'Loading…'
                                    : 'Queue is empty',
                                textAlign: TextAlign.center,
                                style: style(26, alpha: .6),
                              ),
                            ),
                          ),

                        const SliverToBoxAdapter(child: SizedBox(height: 72)),
                      ],
                    ),
                  ),

                  // ------------------------------------------------
                  // Undo notification
                  // ------------------------------------------------
                  if (q.canUndo)
                    Positioned(
                      left: pad,
                      right: pad,
                      bottom: 8,
                      child: Material(
                        color: const Color(0xF0222222),
                        borderRadius: BorderRadius.circular(18),
                        child: Row(
                          children: [
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                q.undoLabel ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style(24),
                              ),
                            ),
                            TextButton(
                              onPressed: q.undo,
                              child: const Text('Undo'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------
// History clipping
//
// Keeps the history songs from appearing through the
// transparent pinned History heading.
//
// Compatible with the Flutter 3.44 project structure.
// ------------------------------------------------------------

class _HistoryClip extends SingleChildRenderObjectWidget {
  const _HistoryClip({required super.child});

  @override
  _HistoryRender createRenderObject(BuildContext context) {
    return _HistoryRender();
  }
}

class _HistoryRender extends RenderProxySliver {
  @override
  void paint(PaintingContext context, Offset offset) {
    final top = constraints.overlap;

    if (top <= 0) {
      return super.paint(context, offset);
    }

    if (top >= geometry!.paintExtent) {
      return;
    }

    final rect = Rect.fromLTRB(
      0,
      top,
      constraints.crossAxisExtent,
      geometry!.paintExtent,
    );

    context.pushClipRect(needsCompositing, offset, rect, super.paint);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    return mainAxisPosition >= constraints.overlap &&
        super.hitTestChildren(
          result,
          mainAxisPosition: mainAxisPosition,
          crossAxisPosition: crossAxisPosition,
        );
  }
}
