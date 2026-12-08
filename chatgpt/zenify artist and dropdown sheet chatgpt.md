# Zenify — Context menus, artist detail pages and favourites

Apply against `zenify_pages_bundle.zip` plus the previous Optical Glass V4 update. No PlayerShell, dock, shader, album or category files are replaced. The header file comes from the earlier uploaded bundle; only optional artist/favourite parameters are added.

Replace the listed existing files and create `media_action_surface.dart`. Flutter SDK is unavailable here; run `dart format`, `flutter analyze` and profile on a real device.

## `mobile/lib/design_system/widgets/dynamic_island_header.dart`

```dart
import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/auth_state.dart';
import '../../utils/media_normalizer.dart';
import '../../views/profile/profile_screen.dart';
import 'apple_glass.dart';
import 'monogram_avatar.dart';
import 'pressable_scale.dart';

/// Notification shown in the second-row island pill.
/// [title] = the action ("Added to Liked"), [body] = name of the item
/// (song name, album name, playlist name, or artist name for artist actions),
/// [leading] = optional artwork (use [trackThumb], omit for bulk actions).
class IslandNotification {
  IslandNotification({
    required this.id,
    required this.title,
    this.body,
    this.leading,
    this.onTap,
  });

  final String id;
  final String title;
  final String? body;
  final Widget? leading;
  final VoidCallback? onTap;

  /// Returns cleaned item title (song, album, or playlist name) with optional fallback.
  static String itemTitle(String? title, {String? fallback}) {
    final raw = (title ?? '').trim();
    if (raw.isNotEmpty) {
      final cleaned = MediaNormalizer.cleanTitle(raw).trim();
      if (cleaned.isNotEmpty && cleaned != 'Unknown Title') return cleaned;
    }
    return (fallback ?? '').trim();
  }

  /// Picks cleaned title when known (song/album/playlist), falling back to artist only if empty.
  static String artistOrTitle({String? artist, String? title}) =>
      itemTitle(title, fallback: MediaNormalizer.formatArtists(artist ?? ''));

  /// Consistent 26x26 artwork thumbnail / icon badge.
  static Widget trackThumb(
    String? coverUrl, {
    IconData fallbackIcon = CupertinoIcons.music_note,
    Color iconColor = const Color(0xFFE11D48),
  }) {
    Widget fallback() => Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(child: Icon(fallbackIcon, color: iconColor, size: 15)),
        );

    if (coverUrl != null && coverUrl.startsWith('http')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CachedNetworkImage(
          imageUrl: coverUrl,
          width: 26,
          height: 26,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => fallback(),
        ),
      );
    }
    return fallback();
  }
}

/// Global queue for the notification pill.
///
/// Lifecycle of one notification (~3s total):
///   spring open (~0.3s) -> hold (2.4s) -> spring close (~0.4s) -> next.
/// Touching the pill pauses the hold timer; swipe-up dismisses instantly.
class IslandNotifier extends ChangeNotifier {
  static final IslandNotifier instance = IslandNotifier._();
  IslandNotifier._();
  factory IslandNotifier() => instance;

  static const Duration _openAndHold = Duration(milliseconds: 2700);
  static const Duration _resumeHold = Duration(milliseconds: 1400);
  static const Duration _closeAnim = Duration(milliseconds: 400);
  static const Duration _gap = Duration(milliseconds: 100);

  final _queue = <IslandNotification>[];
  IslandNotification? _current;
  bool _isClosing = false;
  Timer? _holdTimer;
  Timer? _closeTimer;
  Timer? _nextTimer;

  IslandNotification? get current => _current;
  bool get isClosing => _isClosing;

  static void showNotification(IslandNotification n) => instance.show(n);

  void show(IslandNotification n) {
    _queue.add(n);
    if (_current == null && !_isClosing) _next();
  }

  void _next() {
    if (_queue.isEmpty) return;
    _isClosing = false;
    _current = _queue.removeAt(0);
    _armHold(_openAndHold);
    notifyListeners();
  }

  void _armHold(Duration d) {
    _holdTimer?.cancel();
    final id = _current?.id;
    _holdTimer = Timer(d, () => dismiss(id: id));
  }

  /// Finger is on the pill: keep it open.
  void pause() => _holdTimer?.cancel();

  /// Finger lifted without dismissing: let it linger a little more.
  void resume() {
    if (_current != null && !_isClosing) _armHold(_resumeHold);
  }

  /// Springs the pill closed, then brings in the next queued item.
  void dismiss({String? id}) {
    if (_current == null || _isClosing || (id != null && id != _current!.id)) {
      return;
    }
    _holdTimer?.cancel();
    _isClosing = true;
    notifyListeners();

    _closeTimer?.cancel();
    _nextTimer?.cancel();
    _closeTimer = Timer(_closeAnim, () {
      _isClosing = false;
      _current = null;
      notifyListeners();
      _nextTimer = Timer(_gap, () {
        if (_current == null && !_isClosing) _next();
      });
    });
  }
}

/// The second-row notification pill: [artwork]  Action  Name
///
/// [progress] is a spring value (0 = tucked under the main pill, 1 = open,
/// may overshoot slightly for the Apple-Music style bounce).
class _NotifPill extends StatelessWidget {
  const _NotifPill({
    super.key,
    required this.notif,
    required this.progress,
    required this.height,
    required this.maxWidth,
  });

  final IslandNotification notif;
  final double progress;
  final double height;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final pc = p.clamp(0.0, 1.0);

    // Pill grows out of the main island: slides down from behind it while
    // scaling from a small dot-like capsule to full size.
    final dy = -(1.0 - p) * (height + 14);
    final sx = 0.38 + 0.62 * p;
    final sy = 0.62 + 0.38 * p;
    final shellOpacity = Curves.easeOut.transform((pc / 0.45).clamp(0.0, 1.0));
    final contentOpacity =
        Curves.easeOut.transform(((pc - 0.4) / 0.5).clamp(0.0, 1.0));

    final hasBody = notif.body != null && notif.body!.trim().isNotEmpty;
    final notifier = IslandNotifier.instance;

    return Opacity(
      opacity: shellOpacity,
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Transform(
          alignment: Alignment.topCenter,
          transform: Matrix4.diagonal3Values(sx, sy, 1.0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => notifier.pause(),
            onTapCancel: notifier.resume,
            onTap: () {
              HapticFeedback.lightImpact();
              notif.onTap?.call();
              notifier.dismiss(id: notif.id);
            },
            onVerticalDragStart: (_) => notifier.pause(),
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) < -120) {
                notifier.dismiss(id: notif.id);
              } else {
                notifier.resume();
              }
            },
            child: AppleGlass(
              borderRadius: BorderRadius.circular(height / 2),
              child: Container(
                height: height,
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: const EdgeInsets.fromLTRB(7, 0, 18, 0),
                child: Opacity(
                  opacity: contentOpacity,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (notif.leading != null) ...[
                        SizedBox(
                          width: 26,
                          height: 26,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: notif.leading,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ] else
                        const SizedBox(width: 11),
                      Flexible(
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(
                              text: notif.title,
                              style: const TextStyle(
                                fontFamily: 'SF Pro Display',
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: Colors.white,
                                letterSpacing: -0.2,
                              ),
                            ),
                            if (hasBody)
                              TextSpan(
                                text: '  ${notif.body!.trim()}',
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontWeight: FontWeight.w500,
                                  fontSize: 13,
                                  color: Colors.white70,
                                  letterSpacing: -0.1,
                                ),
                              ),
                          ]),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders ONLY the drop-down [IslandNotifier] pill (no top Dynamic Island chrome).
/// Used over full-screen surfaces like [PlayerShell] so in-app notifications appear
/// cleanly on top while reusing the exact same spring and dismiss gestures.
class IslandNotificationOverlay extends StatelessWidget {
  const IslandNotificationOverlay({
    super.key,
    this.topOffset,
    this.horizontalMargin = 16.0,
  });

  final double? topOffset;
  final double horizontalMargin;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final top =
        topOffset ??
        (isLandscape
            ? math.max(12.0, mq.padding.top + 8.0)
            : math.max(54.0, mq.padding.top + 4.0) + 46.0 + 8.0);
    final maxWidth = math.max(120.0, mq.size.width - horizontalMargin * 2 - 8);

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(horizontalMargin, top, horizontalMargin, 0),
        child: _IslandNotifRunner(maxWidth: maxWidth),
      ),
    );
  }
}

class _IslandNotifRunner extends StatefulWidget {
  const _IslandNotifRunner({required this.maxWidth});

  final double maxWidth;

  @override
  State<_IslandNotifRunner> createState() => _IslandNotifRunnerState();
}

class _IslandNotifRunnerState extends State<_IslandNotifRunner>
    with SingleTickerProviderStateMixin {
  static const _openSpring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 23,
  );
  static const _closeSpring = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 34,
  );
  static const double _notifHeight = 40.0;

  late final AnimationController _n = AnimationController.unbounded(
    vsync: this,
    value: IslandNotifier.instance.current == null ? 0.0 : 1.0,
  );

  @override
  void initState() {
    super.initState();
    IslandNotifier.instance.addListener(_onNotifChanged);
  }

  @override
  void dispose() {
    IslandNotifier.instance.removeListener(_onNotifChanged);
    _n.dispose();
    super.dispose();
  }

  void _onNotifChanged() {
    if (!mounted) return;
    final notifier = IslandNotifier.instance;
    final open = notifier.current != null && !notifier.isClosing;
    final to = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _n.value = to;
    } else {
      _n.animateWith(
        SpringSimulation(
          open ? _openSpring : _closeSpring,
          _n.value,
          to,
          _n.velocity,
        ),
      );
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _n,
      builder: (context, _) {
        final cur = IslandNotifier.instance.current;
        final p = _n.value;
        if (cur == null || p < 0.002) return const SizedBox.shrink();
        return SizedBox(
          height: _notifHeight,
          child: Align(
            alignment: Alignment.topCenter,
            child: _NotifPill(
              key: ValueKey(cur.id),
              notif: cur,
              progress: p,
              height: _notifHeight,
              maxWidth: widget.maxWidth,
            ),
          ),
        );
      },
    );
  }
}

/// Apple Dynamic Island-style floating header.
///
/// Row 1 (main pill): left dock (back / logo) · centre title · right dock.
///   At rest the docks are two separate glass circles. When the title is
///   revealed they spring toward each other and merge into one capsule.
/// Row 2 (notification pill): independent glass pill below row 1 that springs
///   open, shows artwork + action + name for ~3s, then springs closed.
///   The main pill is never touched by notifications.
///
/// NOTE: this widget now reserves vertical room for row 2
/// (top + height + 8 + 40). Use it as an overlay (Stack/Positioned) as before.
class DynamicIslandHeader extends StatefulWidget {
  const DynamicIslandHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack,
    this.onBack,
    this.showProfile = true,
    this.showCenter = true,
    this.onProfileTap,
    this.leading,
    this.centerWidget,
    this.trailing,
    this.onMore,
    this.height = 46.0,
    this.topPadding,
    this.horizontalMargin = 16.0,
    this.scrollController,
    this.revealOffset = 120,
    this.isDockPage,
    this.onCenterTap,
    this.alwaysShowTitle = false,
    this.scrollBackdropTint,
    this.trailingWidth,
  });

  final String title;
  final String? subtitle;
  final bool? showBack;
  final VoidCallback? onBack;
  final bool showProfile;
  final bool showCenter;
  final VoidCallback? onProfileTap;
  final Widget? leading;
  final Widget? centerWidget;
  final Widget? trailing;
  final VoidCallback? onMore;
  final double height;
  final double? topPadding;
  final double horizontalMargin;

  /// Page scroll controller that drives the centre title (optional).
  final ScrollController? scrollController;

  /// Scroll offset at which the centre title spawns.
  final double revealOffset;
  final Color? scrollBackdropTint;
  final double? trailingWidth;

  /// Root page in the persistent navbar dock (shows the Zenify logo on left).
  final bool? isDockPage;

  /// Optional tap handler for the centre title.
  final VoidCallback? onCenterTap;

  /// Permanently display and center title in the island capsule (no scroll required).
  final bool alwaysShowTitle;

  @override
  State<DynamicIslandHeader> createState() => _DynamicIslandHeaderState();
}

class _DynamicIslandHeaderState extends State<DynamicIslandHeader>
    with SingleTickerProviderStateMixin {
  // Main pill merge: ~critically damped so circles glide together with just
  // a hint of softness (no visible rubber-banding on the glass).
  static const _mergeSpring =
      SpringDescription(mass: 1, stiffness: 380, damping: 32);

  static const double _notifGap = 8.0;
  static const double _notifHeight = 40.0;

  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: (widget.alwaysShowTitle || (widget.isDockPage == true && widget.scrollController == null))
        ? 1.0
        : 0.0,
  );
  bool _shown = false;
  ScrollController? _activeSc;
  double _scrollOffset = 0.0;

  bool get _isSubpage {
    if (widget.isDockPage == true) return false;
    if (widget.isDockPage == false) return true;
    if (widget.showBack != null) return widget.showBack!;
    return mounted && Navigator.canPop(context);
  }

  void _syncScrollOffset() {
    final sc = _findController();
    if (sc != null && sc.hasClients) {
      final off = sc.offset;
      if ((off - _scrollOffset).abs() > 0.5 && mounted) {
        setState(() => _scrollOffset = off);
      }
    }
  }

  void _listener() {
    _syncScrollOffset();
    _check(false);
  }

  ScrollController? _findController() {
    if (widget.scrollController != null) return widget.scrollController;
    if (mounted) return PrimaryScrollController.maybeOf(context);
    return null;
  }

  void _check(bool jump) {
    if (widget.alwaysShowTitle) {
      if (_c.value != 1.0) _c.value = 1.0;
      _shown = true;
      return;
    }
    final sc = _findController();
    final isSub = _isSubpage;

    if (sc == null || !mounted || !sc.hasClients) {
      if (isSub && _c.value > 0.0 && !_shown) _c.value = 0.0;
      return;
    }
    final show = isSub ? (sc.offset > widget.revealOffset) : true;
    if (show == _shown) return;
    _shown = show;
    final to = show ? 1.0 : 0.0;
    if (jump || MediaQuery.disableAnimationsOf(context)) {
      _c.value = to;
    } else {
      // Carry current velocity so reversing mid-flight stays fluid.
      _c.animateWith(SpringSimulation(_mergeSpring, _c.value, to, _c.velocity));
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.alwaysShowTitle) {
      _c.value = 1.0;
      _shown = true;
    }
    widget.scrollController?.addListener(_listener);
    _activeSc = widget.scrollController;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScrollOffset();
      _check(true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.alwaysShowTitle) {
      if (_c.value != 1.0) _c.value = 1.0;
      _shown = true;
      return;
    }
    if (_isSubpage && !_shown) _c.value = 0.0;
    final newSc = _findController();
    if (newSc != _activeSc) {
      _activeSc?.removeListener(_listener);
      _activeSc = newSc;
      _activeSc?.addListener(_listener);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncScrollOffset();
        _check(true);
      });
    }
  }

  @override
  void didUpdateWidget(covariant DynamicIslandHeader old) {
    super.didUpdateWidget(old);
    if (widget.alwaysShowTitle) {
      if (_c.value != 1.0) _c.value = 1.0;
      _shown = true;
      return;
    }
    if (old.scrollController != widget.scrollController) {
      _activeSc?.removeListener(_listener);
      _activeSc = widget.scrollController ?? PrimaryScrollController.maybeOf(context);
      _activeSc?.addListener(_listener);
      _syncScrollOffset();
      if (!_isSubpage && widget.scrollController == null) {
        _c.value = 1;
      } else {
        _shown = false;
        _c.value = 0;
        WidgetsBinding.instance.addPostFrameCallback((_) => _check(true));
      }
    } else if (old.revealOffset != widget.revealOffset) {
      _check(false);
    }
  }

  @override
  void dispose() {
    _activeSc?.removeListener(_listener);
    widget.scrollController?.removeListener(_listener);
    _c.dispose();
    super.dispose();
  }

  void _scrollToTop(int ms) {
    final sc = widget.scrollController;
    if (sc != null && sc.hasClients && sc.offset > 0) {
      HapticFeedback.lightImpact();
      sc.animateTo(0,
          duration: Duration(milliseconds: ms), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mqTop = MediaQuery.paddingOf(context).top;
    final top = widget.topPadding ?? math.max(54.0, mqTop + 4.0);
    final canPop = widget.showBack ?? Navigator.canPop(context);
    final isDock = widget.isDockPage ?? (!canPop && widget.showBack != true);
    final hasContent = widget.showCenter &&
        (widget.title.trim().isNotEmpty || widget.centerWidget != null);

    final h = widget.height;
    final scrollProgress = (_scrollOffset / 50.0).clamp(0.0, 1.0);
    final screenW = MediaQuery.sizeOf(context).width;

    return SizedBox(
      height: top + h + _notifGap + _notifHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Top-edge black vignette so status bar + island stay legible.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + h + 24,
            child: IgnorePointer(
              child: Opacity(
                opacity: scrollProgress,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        widget.scrollBackdropTint?.withValues(alpha: .48) ?? Colors.black,
                        widget.scrollBackdropTint?.withValues(alpha: .26) ?? const Color(0xD9000000),
                        widget.scrollBackdropTint?.withValues(alpha: .08) ?? const Color(0x66000000),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.42, 0.78, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ───────── Row 1: main pill ─────────
          Positioned(
            top: top,
            left: widget.horizontalMargin,
            right: widget.horizontalMargin,
            height: h,
            child: AnimatedBuilder(
              animation: Listenable.merge([_c, LiquidGlassController.instance]),
              builder: (context, _) {
                final f = hasContent ? _c.value.clamp(0.0, 1.0) : 0.0;
                return LayoutBuilder(
                  builder: (context, constraints) => _buildMainPill(
                    context,
                    constraints.maxWidth,
                    f,
                    canPop,
                    isDock,
                    hasContent,
                  ),
                );
              },
            ),
          ),

          // ───────── Row 2: notification pill ─────────
          Positioned(
            top: top + h + _notifGap,
            left: widget.horizontalMargin,
            right: widget.horizontalMargin,
            height: _notifHeight,
            child: _IslandNotifRunner(
              maxWidth: screenW - widget.horizontalMargin * 2 - 8,
            ),
          ),
        ],
      ),
    );
  }

  /// Layered so nothing ever cross-fades:
  ///  1. glass layer  – two capsules that grow toward each other, swapped for
  ///                    one identical full-width capsule once they touch
  ///  2. title layer  – fades/scales in as the glass closes
  ///  3. dock content – back/logo + right button, ALWAYS at the same spot, so
  ///                    they never jump between the "separate" and "merged" states
  Widget _buildMainPill(
    BuildContext context,
    double totalWidth,
    double f,
    bool canPop,
    bool isDock,
    bool hasContent,
  ) {
    final h = widget.height;
    final half = totalWidth / 2;
    final lw = (isDock && widget.leading == null) ? 98.0 : h;
    final rw = (widget.trailingWidth ?? h).clamp(h, math.max(h, half)).toDouble();
    final leftW = lw + (half - lw) * f;
    final rightW = rw + (half - rw) * f;
    final merged = hasContent && f >= 0.995;

    final rightVisible =
        widget.trailing != null || widget.onMore != null || widget.showProfile;
    // Custom docks bring their own glass at rest: only draw ours as it merges.
    final leftGlassOpacity = widget.leading != null ? f : 1.0;
    final rightGlassOpacity =
        widget.trailingWidth != null && widget.trailing != null ? 0.0 :
        (widget.trailing != null || !rightVisible) ? f : 1.0;

    final side = math.max(lw, rw) + 4; // symmetric => title strictly centred

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 1. glass
        if (merged)
          Positioned.fill(
            child: IgnorePointer(
              child: AppleGlass(
                borderRadius: BorderRadius.circular(h / 2),
                child: const SizedBox.expand(),
              ),
            ),
          )
        else ...[
          Positioned(
            left: 0,
            top: 0,
            width: leftW,
            height: h,
            child: IgnorePointer(
              child: Opacity(
                opacity: leftGlassOpacity,
                child: AppleGlass(
                  borderRadius: BorderRadius.circular(h / 2),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            width: rightW,
            height: h,
            child: IgnorePointer(
              child: Opacity(
                opacity: rightGlassOpacity,
                child: AppleGlass(
                  borderRadius: BorderRadius.circular(h / 2),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ],

        // 2. title
        if (hasContent && f > 0.001)
          Positioned(
            left: side,
            right: side,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: f < 0.5,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (widget.onCenterTap != null) {
                    HapticFeedback.lightImpact();
                    widget.onCenterTap!();
                  } else {
                    _scrollToTop(500);
                  }
                },
                child: Center(child: _titleContent(f)),
              ),
            ),
          ),

        // 3. dock content (fixed positions)
        Positioned(
          left: 0,
          top: 0,
          width: lw,
          height: h,
          child: Center(child: _buildLeft(context, canPop, isDock, lw)),
        ),
        Positioned(
          right: 0,
          top: 0,
          width: rw,
          height: h,
          child: Center(child: _buildRight(context)),
        ),
      ],
    );
  }

  Widget _buildLeft(BuildContext context, bool canPop, bool isDock, double lw) {
    if (widget.leading != null) return widget.leading!;
    final h = widget.height;

    if (isDock) {
      return PressableScale(
        scale: 0.94,
        onTap: () {
          HapticFeedback.lightImpact();
          _scrollToTop(400);
        },
        child: SizedBox(
          width: lw,
          height: h,
          child: Center(
            child: Image.asset(
              'assets/images/zenify_logo.png',
              height: 28,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              errorBuilder: (_, _, _) => Image.asset(
                'assets/images/z_logo.png',
                height: 24,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      );
    }

    return PressableScale(
      scale: 0.88,
      onTap: () {
        HapticFeedback.lightImpact();
        if (widget.onBack != null) {
          widget.onBack!();
        } else if (canPop) {
          Navigator.maybePop(context);
        }
      },
      child: SizedBox(
        width: lw,
        height: h,
        child: Center(
          child: Icon(
            CupertinoIcons.chevron_back,
            color: LiquidGlassController.instance.c.foreground,
            size: 20,
          ),
        ),
      ),
    );
  }

  Widget _buildRight(BuildContext context) {
    if (widget.trailing != null) return widget.trailing!;
    final h = widget.height;

    if (widget.onMore != null) {
      return PressableScale(
        scale: 0.88,
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onMore!();
        },
        child: SizedBox(
          width: h,
          height: h,
          child: Center(
            child: Icon(
              CupertinoIcons.ellipsis_vertical,
              color: LiquidGlassController.instance.c.foreground,
              size: 20,
            ),
          ),
        ),
      );
    }

    if (!widget.showProfile) return SizedBox(width: h);

    const av = 28.0;
    return PressableScale(
      scale: 0.88,
      onTap: () {
        HapticFeedback.lightImpact();
        if (widget.onProfileTap != null) {
          widget.onProfileTap!();
        } else {
          Navigator.of(context, rootNavigator: true).push(
            CupertinoPageRoute<void>(
              builder: (_) => const ProfileScreen(),
            ),
          );
        }
      },
      child: SizedBox(
        width: h,
        height: h,
        child: Center(
          child: SizedBox(
            width: av,
            height: av,
            child: Consumer<AuthState>(
              builder: (context, auth, _) {
                final avatar = auth.user?.avatarUrl;
                if (avatar != null && avatar.startsWith('http')) {
                  return ClipOval(
                    child: CachedNetworkImage(
                      imageUrl: avatar,
                      fit: BoxFit.cover,
                      placeholder: (_, _) =>
                          MonogramAvatar(name: auth.user?.name ?? 'Z', size: av),
                      errorWidget: (_, _, _) =>
                          MonogramAvatar(name: auth.user?.name ?? 'Z', size: av),
                    ),
                  );
                }
                return MonogramAvatar(name: auth.user?.name ?? 'Zenify', size: av);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _titleContent(double f) {
    final fg = LiquidGlassController.instance.c.foreground;
    // Title appears only once the glass is ~25% merged, so text never floats
    // over a half-formed capsule.
    final alpha =
        Curves.easeOutCubic.transform(((f - 0.25) / 0.75).clamp(0.0, 1.0));
    final scale = 0.9 + 0.1 * f;

    final child = widget.centerWidget ??
        Text(
          widget.title,
          key: ValueKey('title-${widget.title}'),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'SF Pro Display',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: fg,
            letterSpacing: -0.3,
          ),
        );

    if (f >= 0.999) return child;
    return Opacity(
      opacity: alpha,
      child: Transform.scale(scale: scale, child: child),
    );
  }
}

/// Standalone Apple-Glass circular action button.
class DynamicIslandActionButton extends StatelessWidget {
  const DynamicIslandActionButton({
    super.key,
    this.icon = CupertinoIcons.ellipsis_vertical,
    required this.onTap,
    this.size = 46.0,
    this.iconSize = 20.0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      scale: 0.88,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: AppleGlass(
        borderRadius: BorderRadius.circular(size / 2),
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: Icon(
              icon,
              color: LiquidGlassController.instance.c.foreground,
              size: iconSize,
            ),
          ),
        ),
      ),
    );
  }
}

/// Wrap the big in-page title (hero name) with this. As you scroll, it is
/// "vacuumed" up and toward the centre while scaling down into the island.
class IslandTitleFade extends StatelessWidget {
  const IslandTitleFade({
    super.key,
    required this.controller,
    required this.revealOffset,
    required this.child,
    this.span = 140,
  });

  final ScrollController controller;
  final double revealOffset;
  final double span;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        child: child,
        builder: (context, child) {
          final o = controller.hasClients ? controller.offset : 0.0;
          final start = revealOffset - span;
          final t = ((o - start) / span).clamp(0.0, 1.0).toDouble();
          if (t <= 0) return child!;

          final curved = Curves.easeInOutCubic.transform(t);
          final screenWidth = MediaQuery.sizeOf(context).width;
          final double targetX = (screenWidth / 2) - 40;

          final dx = targetX * curved;
          final dy = -curved * 64.0;
          final scale = 1.0 - (0.58 * curved);
          final opacity = t > 0.82 ? (((1.0 - t) / 0.18)).clamp(0.0, 1.0) : 1.0;

          return IgnorePointer(
            ignoring: t >= 0.9,
            child: Opacity(
              opacity: opacity,
              child: Transform.translate(
                offset: Offset(dx, dy),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.centerLeft,
                  child: child,
                ),
              ),
            ),
          );
        },
      );
}

```

## `mobile/lib/design_system/widgets/media_action_surface.dart`

```dart
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'apple_glass.dart';

/// One clipped optical backdrop per sheet, not one per action row.
/// The neutral inner coating keeps white menu labels readable over bright art.
class MediaActionSurface extends StatelessWidget {
  const MediaActionSurface({super.key, required this.child,
    this.maxHeight, this.radius = const BorderRadius.vertical(top: Radius.circular(20))});
  final Widget child;
  final double? maxHeight;
  final BorderRadius radius;
  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight ?? MediaQuery.sizeOf(context).height * .85),
      child: ClipRRect(
        borderRadius: radius,
        child: AppleGlass(
          borderRadius: radius,
          shadow: false,
          child: ColoredBox(
            color: const Color(0xB81C1C1E),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

/// Paired share and menu buttons keep their positions as the island expands.
class MediaHeaderActions extends StatelessWidget {
  const MediaHeaderActions({super.key, required this.onShare, required this.onMore,
    required this.scroll, required this.revealOffset});
  final VoidCallback onShare, onMore;
  final ScrollController scroll;
  final double revealOffset;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([scroll, LiquidGlassController.instance]),
    builder: (context, _) {
      final merged = scroll.hasClients && scroll.offset >= revealOffset;
      Widget button(IconData icon, String label, VoidCallback tap) {
        final fg = LiquidGlassController.instance.c.foreground;
        final body = SizedBox(width: 36, height: 36,
          child: Center(child: Icon(icon, size: 17, color: fg)));
        return Semantics(button: true, label: label,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap,
            child: merged ? body : AppleGlass(borderRadius: BorderRadius.circular(18), shadow: false, child: body)));
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        button(CupertinoIcons.share, 'Share', onShare), const SizedBox(width: 7),
        button(CupertinoIcons.ellipsis, 'More', onMore),
      ]);
    },
  );
}

```

## `mobile/lib/design_system/widgets/media_navigation_sheet.dart`

```dart
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/artist_ref.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/media_router.dart';
import '../../utils/media_normalizer.dart';
import '../../views/details/artist_screen.dart';
import '../../views/shell_screen.dart' show ShellNavigationScope;
import '../zen.dart';
import 'monogram_avatar.dart';
import 'media_action_surface.dart';
import 'pressable_scale.dart';
import 'zen_dropdown.dart';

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
  }) async {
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

    final token = DockVisibility.acquire(hideNav: true, hideMini: true);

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
        DockVisibility.release(token);
        Navigator.of(sheetContext).pop();
        onBeforeNavigate?.call();
        if (onOpenArtist != null) {
          onOpenArtist(a);
          return;
        }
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
      },
      onOpenValidatedAlbum: (showAlbum && !isVidTrack)
          ? (validated) {
              DockVisibility.release(token);
              Navigator.of(sheetContext).pop();
              onBeforeNavigate?.call();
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
            }
          : null,
      onOpenAlbum: effectiveAlbum != null && !isVidTrack
          ? () {
              DockVisibility.release(token);
              Navigator.of(sheetContext).pop();
              onBeforeNavigate?.call();
              if (onOpenAlbum != null) {
                onOpenAlbum();
                return;
              }
              MediaRouter.openRelease(
                context,
                albumTitle: effectiveAlbum!,
                artistName: effectiveAlbumArtist,
                coverUrl: effectiveCover,
                browseId: effectiveBrowseId,
                initialTracks: initialTracks ?? (track != null ? [track] : null),
                isSingle: false,
                isVideo: false,
                useShellTab: true,
              );
            }
          : null,
    );

    try {
      if (isLandscape) {
        await ZenDropdown.showLandscapePanel<void>(
          context,
          builder: buildSheet,
        );
      } else {
        await showModalBottomSheet<void>(
          context: context,
          useRootNavigator: true,
          backgroundColor: Colors.transparent,
          barrierColor: Colors.black.withValues(alpha: 0.65),
          isScrollControlled: true,
          enableDrag: true,
          builder: buildSheet,
        );
      }
    } finally {
      DockVisibility.release(token);
    }
  }

  @override
  State<MediaNavigationSheet> createState() => _MediaNavigationSheetState();
}

class _MediaNavigationSheetState extends State<MediaNavigationSheet> {
  final Map<String, String> _photos = {};
  final Map<String, String> _browseIds = {};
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
      if (_photos[key] == null || _photos[key]!.isEmpty) {
        final browseId = a.id.isNotEmpty && !a.id.contains('_') ? a.id : null;
        ArtistService.instance.getArtist(a.name, browseId: browseId).then((profile) {
          if (mounted && profile != null) {
            setState(() {
              if (profile.imageUrl.isNotEmpty) {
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
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final hasExplicitAlbum =
        !widget.isVideo &&
        widget.albumTitle != null &&
        widget.albumTitle!.trim().isNotEmpty &&
        widget.onOpenAlbum != null;
    final validatedAlbum = !widget.isVideo ? _resolvedParentAlbum : null;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Artists rows (one row per artist, list style)
        for (final artist in widget.artists) ...[
          _buildArtistRow(artist),
          const SizedBox(height: 10),
        ],

        // Validated Album row (if available and not a video song)
        if (hasExplicitAlbum) ...[
          _buildAlbumRow(
            title: widget.albumTitle!,
            coverUrl: widget.albumCoverUrl ?? '',
            onTap: widget.onOpenAlbum!,
          ),
        ] else if (validatedAlbum != null &&
            widget.onOpenValidatedAlbum != null) ...[
          _buildAlbumRow(
            title: validatedAlbum.title,
            coverUrl: validatedAlbum.coverUrl,
            onTap: () => widget.onOpenValidatedAlbum!(validatedAlbum),
          ),
        ],
      ],
    );

    if (widget.isLandscape) {
      return SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: content,
        ),
      );
    }

    return MediaActionSurface(
      maxHeight: MediaQuery.sizeOf(context).height * .8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 6, 18, 14 + bottomPad),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Grabber Handle
                Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    margin: const EdgeInsets.only(top: 8, bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                content,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArtistRow(ArtistRef artist) {
    final key = artist.name.toLowerCase();
    final photo = _photos[key] ?? artist.imageUrl ?? '';
    final browseId = _browseIds[key] ?? artist.id;
    final resolvedRef = ArtistRef(
      id: browseId,
      name: artist.name,
      imageUrl: photo,
    );

    return PressableScale(
      scale: 0.98,
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onOpenArtist(resolvedRef);
      },
      child: Container(
        color: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            // Circular Avatar (48x48)
            SizedBox(
              width: 48,
              height: 48,
              child: ClipOval(
                child: photo.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: photo,
                        fit: BoxFit.cover,
                        fadeInDuration: const Duration(milliseconds: 200),
                        placeholder: (_, _) => MonogramAvatar(
                          name: artist.name,
                          size: 48,
                          isCircle: true,
                        ),
                        errorWidget: (_, _, _) => MonogramAvatar(
                          name: artist.name,
                          size: 48,
                          isCircle: true,
                        ),
                      )
                    : MonogramAvatar(
                        name: artist.name,
                        size: 48,
                        isCircle: true,
                      ),
              ),
            ),
            const SizedBox(width: 14),

            // Text column
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Go to Artist',
                    style: TextStyle(
                      fontFamily: 'SF Pro Display',
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: Colors.white,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    artist.name,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: Colors.white.withValues(alpha: 0.60),
                      letterSpacing: -0.1,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlbumRow({
    required String title,
    required String coverUrl,
    required VoidCallback onTap,
  }) {
    return PressableScale(
      scale: 0.98,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        color: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            // Rounded Square Cover (48x48)
            SizedBox(
              width: 48,
              height: 48,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: coverUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        fadeInDuration: const Duration(milliseconds: 200),
                        placeholder: (_, _) => Container(
                          color: const Color(0xFF2C2C2E),
                          child: const Icon(
                            Icons.album_rounded,
                            color: Colors.white30,
                            size: 24,
                          ),
                        ),
                        errorWidget: (_, _, _) => Container(
                          color: const Color(0xFF2C2C2E),
                          child: const Icon(
                            Icons.album_rounded,
                            color: Colors.white30,
                            size: 24,
                          ),
                        ),
                      )
                    : Container(
                        color: const Color(0xFF2C2C2E),
                        child: const Icon(
                          Icons.album_rounded,
                          color: Colors.white30,
                          size: 24,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 14),

            // Text column
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Go to Album',
                    style: TextStyle(
                      fontFamily: 'SF Pro Display',
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: Colors.white,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: Colors.white.withValues(alpha: 0.60),
                      letterSpacing: -0.1,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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

```

## `mobile/lib/design_system/widgets/zen_dropdown.dart`

```dart
import 'dart:async';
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
import 'monogram_avatar.dart';
import 'media_action_surface.dart';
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
        barrierColor: Colors.black.withValues(alpha: 0.38),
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
                  radius: BorderRadius.circular(22),
                  maxHeight: mq.size.height - mq.padding.vertical - 24,
                  child: builder(ctx),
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
    if (track != null &&
        (track.source == 'local' || track.id.startsWith('device_'))) {
      return DeviceScreen.showOfflineTrackMenu(context, track);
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
        barrierColor: Colors.black.withValues(alpha: 0.38),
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
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    final box = overlay?.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final top = MediaQuery.paddingOf(context).top + 52;
    HapticFeedback.selectionClick();
    showMenu<T>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromLTRB(box.size.width - 22, top, 18, 0),
      color: const Color(0xFF232325),
      surfaceTintColor: Colors.transparent,
      elevation: 5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        for (final opt in options)
          PopupMenuItem<T>(
            value: opt.value,
            height: 42,
            child: Row(children: [
              SizedBox(width: 22, child: opt.value == selected
                ? const Icon(CupertinoIcons.checkmark, size: 15, color: Colors.white)
                : null),
              Expanded(child: Text(opt.label, style: const TextStyle(color: Colors.white, fontSize: 14))),
            ]),
          ),
      ],
    ).then((value) {
      if (value != null && context.mounted) onSelected(value);
    });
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
        barrierColor: Colors.black.withValues(alpha: 0.38),
        isScrollControlled: true,
        builder: (ctx) {
          final playlists = store.playlists;
          final safeBottom = MediaQuery.paddingOf(ctx).bottom;

          return MediaActionSurface(
      maxHeight: MediaQuery.sizeOf(ctx).height * .70,
      child: SizedBox(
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
      if (!isVideoTrack) ZenDropdownItem(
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
      // 2. Play next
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

    rows.addAll([
      ZenDropdownItem(title: 'Share ${isVideoTrack ? "Video" : "Song"}',
        icon: CupertinoIcons.share,
        onTap: () => SharePlus.instance.share(ShareParams(text: '${widget.title} — ${widget.artist}\n$_shareUrl'))),
      ZenDropdownItem(title: _liked ? 'Remove from Favourites' : 'Favourite',
        icon: _liked ? CupertinoIcons.star_fill : CupertinoIcons.star,
        isSelected: _liked, onTap: _handleLikeToggle),
    ]);
    int priority(ZenDropdownItem item) {
      final t = item.title.toLowerCase();
      if (t.startsWith('download') || t.startsWith('remove from downloads')) return 0;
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
    final orderedRows = rows.asMap().entries.toList()..sort((a, b) {
      final order = priority(a.value).compareTo(priority(b.value));
      return order == 0 ? a.key.compareTo(b.key) : order;
    });
    rows..clear()..addAll(orderedRows.map((e) => e.value));

    final headerWidget = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isLandscape ? 16 : 20,
        vertical: 8,
      ),
      child: Row(
        children: [
          // Squircle Artwork
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Container(
              width: 58,
              height: 58,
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

    final shareOptions = ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 18),
      childrenPadding: EdgeInsets.zero,
      shape: const Border(), collapsedShape: const Border(),
      iconColor: Colors.white70, collapsedIconColor: Colors.white70,
      leading: const Icon(CupertinoIcons.share, size: 20, color: Colors.white),
      title: const Text('More sharing options', style: TextStyle(color: Colors.white, fontSize: 15)),
      children: [quickShareRow],
    );
    final menuItemsList = <Widget>[
      for (int i = 0; i < rows.length; i++) ...[
        if (i > 0 && priority(rows[i]) != priority(rows[i - 1]) &&
            const [4, 7, 9, 12].contains(priority(rows[i])))
          const Divider(height: 8, thickness: .5, color: Color(0x33FFFFFF)),
        _ActionMenuRow(item: rows[i]),
      ],
      shareOptions,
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

    return MediaActionSurface(
      maxHeight: MediaQuery.sizeOf(context).height * .85,
      child: SizedBox(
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
        item.isDestructive ? AppColors.danger : (item.isSelected ? Zen.rose : Colors.white);

    final row = Container(
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Opacity(
        opacity: item.enabled ? 1.0 : 0.35,
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Icon(item.icon, size: 20, color: iconColor),
            ),
            const SizedBox(width: 12),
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
                      fontSize: 15,
                      fontWeight: item.isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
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
        (shareText != null && shareUrl != null && !shareText!.contains(shareUrl!))
            ? '$shareText\n$shareUrl' : shareText ??
        (title != null
            ? 'Check out "$title" on Zenify: $effectiveShareUrl'
            : effectiveShareUrl);

    return MediaActionSurface(
      maxHeight: MediaQuery.sizeOf(context).height * .80,
      child: SizedBox(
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
                              maxLines: 2,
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
                  _ActionMenuRow(item: ZenDropdownItem(
                    title: 'Share', icon: CupertinoIcons.share,
                    onTap: () => SharePlus.instance.share(ShareParams(text: effectiveShareMsg)),
                  )),
                if (shareUrl != null)
                  _ActionMenuRow(item: ZenDropdownItem(
                    title: 'Copy Link', icon: CupertinoIcons.link,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: effectiveShareUrl));
                      IslandNotifier.instance.show(IslandNotification(
                        id: 'copy_link_${DateTime.now().millisecondsSinceEpoch}',
                        title: 'Copied', body: title,
                      ));
                    },
                  )),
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
                        if (items[i].isDestructive && i < items.length - 1)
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
    final safeTop = MediaQuery.paddingOf(context).top;
    final maxH = math.max(
      180.0,
      MediaQuery.sizeOf(context).height - viewInsets - safeTop - 24,
    );

    return AnimatedPadding(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: viewInsets),
      child: MediaActionSurface(
        maxHeight: maxH,
        child: SizedBox(
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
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

```

## `mobile/lib/views/details/artist_popup.dart`

```dart
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design_system/widgets/monogram_avatar.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/zen.dart';
import '../../models/artist_ref.dart';
import '../../services/artist_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/library_store.dart';
import '../shell_screen.dart' show ShellNavigationScope;
import 'artist_screen.dart';

/// Shows an Apple Music-style context popover or bottom sheet for single or multiple artists.
Future<void> showArtistPopup(
  BuildContext context, {
  List<ArtistRef>? artists,
  String? currentArtistName,
}) async {
  HapticFeedback.lightImpact();

  List<ArtistRef> effectiveList = [];
  if (artists != null && artists.isNotEmpty) {
    for (final a in artists) {
      effectiveList.addAll(ArtistRef.splitFromName(a.name, defaultImageUrl: a.imageUrl));
    }
  } else if (currentArtistName != null && currentArtistName.trim().isNotEmpty) {
    effectiveList = ArtistRef.splitFromName(currentArtistName);
  }

  // Deduplicate
  final seen = <String>{};
  effectiveList = effectiveList.where((a) => seen.add(a.name.toLowerCase())).toList();

  if (effectiveList.isEmpty) {
    effectiveList = [ArtistRef.fromName('Unknown Artist')];
  }

  final callerNav = Navigator.of(context);

  await DockVisibility.runModal(
    () => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.50),
      isScrollControlled: true,
      enableDrag: true,
      builder: (ctx) => _ArtistPopupSheet(
        artists: effectiveList,
        onOpenArtist: (artist) {
          Navigator.of(ctx).pop();
          final page = ArtistScreen(
            artistName: artist.name,
            browseId: artist.id.isNotEmpty && !artist.id.contains('_')
                ? artist.id
                : null,
            imageUrl: artist.imageUrl,
          );
          if (!ShellNavigationScope.openPage(context, page) &&
              callerNav.mounted) {
            callerNav.push(ZenPageRoute(builder: (_) => page));
          }
        },
      ),
    ),
  );
}

class _ArtistPopupSheet extends StatefulWidget {
  const _ArtistPopupSheet({
    required this.artists,
    required this.onOpenArtist,
  });

  final List<ArtistRef> artists;
  final ValueChanged<ArtistRef> onOpenArtist;

  @override
  State<_ArtistPopupSheet> createState() => _ArtistPopupSheetState();
}

class _ArtistPopupSheetState extends State<_ArtistPopupSheet> {
  final Set<String> _following = {};
  final Map<String, String> _stats = {};
  final Map<String, String> _photos = {};

  @override
  void initState() {
    super.initState();
    for (final a in widget.artists) {
      if (LibraryStore.instance.isFollowing(a.name)) {
        _following.add(a.id);
      }
      if (a.imageUrl != null && a.imageUrl!.isNotEmpty) {
        _photos[a.id] = a.imageUrl!;
      }
    }
    _loadStats();
  }

  Future<void> _loadStats() async {
    for (final a in widget.artists) {
      if (a.name.trim().isEmpty || a.name == 'Unknown Artist') continue;
      try {
        final profile = await ArtistService.instance.getArtist(a.name);
        if (mounted && profile != null) {
          setState(() {
            _stats[a.id] = profile.monthlyAudience ?? profile.subscriberCount;
            if (profile.imageUrl.isNotEmpty && (_photos[a.id] == null || _photos[a.id]!.isEmpty)) {
              _photos[a.id] = profile.imageUrl;
            }
          });
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return MediaActionSurface(
      maxHeight: MediaQuery.sizeOf(context).height * .75,
      child: SizedBox(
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
                  margin: const EdgeInsets.only(top: 10, bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),

              // Title Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      widget.artists.length > 1 ? 'Featured Artists' : 'Artist',
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    PressableScale(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const ShapeDecoration(
                          shape: CircleBorder(),
                          color: Color(0x1FFFFFFF),
                        ),
                        child: const Icon(Icons.close_rounded, size: 18, color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(height: 0.5, thickness: 0.5, color: Color(0xFF38383A)),

              // Artists Open Editorial List with Dividers between items only
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.only(bottom: math.max(16, bottomInset + 8)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < widget.artists.length; i++) ...[
                        _buildArtistRow(widget.artists[i]),
                        if (i < widget.artists.length - 1)
                          const Divider(
                            height: 0.5,
                            thickness: 0.5,
                            indent: 86,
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

  Widget _buildArtistRow(ArtistRef artist) {
    final statLine = _stats[artist.id] ?? 'Artist';
    final photoUrl = _photos[artist.id] ?? artist.imageUrl;
    final isFollowed = _following.contains(artist.id);

    return Container(
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          // Circular Profile Picture (Matching Profile Page)
          GestureDetector(
            onTap: () => widget.onOpenArtist(artist),
            child: ClipOval(
              child: SizedBox(
                width: 58,
                height: 58,
                child: photoUrl != null && photoUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: photoUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, url, error) => MonogramAvatar(
                          name: artist.name,
                          size: 58,
                          isCircle: true,
                        ),
                      )
                    : MonogramAvatar(
                        name: artist.name,
                        size: 58,
                        isCircle: true,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 14),

          // Name and Listeners / Subscribers
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onOpenArtist(artist),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    statLine,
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
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Apple Music Style Actions: Follow Pill & View >
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Follow Pill
              PressableScale(
                onTap: () {
                  HapticFeedback.selectionClick();
                  LibraryStore.instance.toggleFollow(artist.name, photoUrl ?? '');
                  setState(() {
                    if (isFollowed) {
                      _following.remove(artist.id);
                    } else {
                      _following.add(artist.id);
                    }
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: isFollowed
                        ? Zen.rose.withValues(alpha: 0.22)
                        : Colors.white.withValues(alpha: 0.12),
                  ),
                  child: Text(
                    isFollowed ? 'Following' : 'Follow',
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isFollowed ? Zen.rose : Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // View Button
              PressableScale(
                onTap: () => widget.onOpenArtist(artist),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'View',
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFA1A1A6),
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(CupertinoIcons.chevron_right, size: 12, color: Color(0xFFA1A1A6)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

```

## `mobile/lib/views/details/artist_screen.dart`

```dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/tokens/app_colors.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
import '../../models/playback_context.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/artist_service.dart';
import '../../services/innertube_service.dart';
import '../../services/library_store.dart';
import '../../services/player_state.dart';
import '../../utils/media_normalizer.dart';
import 'album_screen.dart';

/* ------------------------------------------------------------------ */
/*  Shared sizes & colours                                              */
/* ------------------------------------------------------------------ */
const double _kGap = 14;
const double _kRowH = 54;
const int _kStackSongs = 5;
const int _kSheetSongs = 50;

/// Apple Music rose.
const Color _kRose = Color(0xFFFF375F);

/// Apple-style continuous (squircle) corners.
ShapeBorder _sq(double r, {BorderSide side = BorderSide.none}) =>
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(r * 2),
      side: side,
    );

/* ------------------------------------------------------------------ */
/*  Motion primitives                                                   */
/* ------------------------------------------------------------------ */
const _kPress = SpringDescription(mass: 1, stiffness: 430, damping: 21);
const _kReveal = SpringDescription(mass: 1, stiffness: 170, damping: 26);

class _SpringCurve extends Curve {
  const _SpringCurve();
  static final _sim = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 200, damping: 17),
    0,
    1,
    0,
  );
  @override
  double transformInternal(double t) => _sim.x(t * 0.9);
}

const _spring = _SpringCurve();

/// Squishy press feedback.
class _Press extends StatefulWidget {
  const _Press({required this.child, this.onTap, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  void _to(double v) =>
      _c.animateWith(SpringSimulation(_kPress, _c.value, v, 0));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => _to(widget.scale),
    onTapUp: (_) => _to(1),
    onTapCancel: () => _to(1),
    onTap: widget.onTap,
    child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _c.value, child: child),
    ),
  );
}

/// One soft fade + small rise on page open.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    void go() => _c.animateWith(SpringSimulation(_kReveal, 0, 1, 0));
    if (widget.delay == Duration.zero) {
      go();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) go();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? widget.child
      : AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (_, child) => Opacity(
            opacity: _c.value.clamp(0.0, 1.0).toDouble(),
            child: Transform.translate(
              offset: Offset(0, (1 - _c.value) * 14),
              child: child,
            ),
          ),
        );
}

/// Horizontal shelf settles on a card with a spring.
class _SnapPhysics extends ScrollPhysics {
  const _SnapPhysics({super.parent, required this.itemExtent});
  final double itemExtent;

  @override
  _SnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _SnapPhysics(parent: buildParent(ancestor), itemExtent: itemExtent);

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 120,
    ratio: 1.05,
  );

  @override
  Simulation? createBallisticSimulation(ScrollMetrics m, double velocity) {
    if ((velocity <= 0 && m.pixels <= m.minScrollExtent) ||
        (velocity >= 0 && m.pixels >= m.maxScrollExtent)) {
      return super.createBallisticSimulation(m, velocity);
    }
    final page = m.pixels / itemExtent;
    final tol = toleranceFor(m).velocity;
    final t = velocity < -tol
        ? page.floorToDouble()
        : velocity > tol
        ? page.ceilToDouble()
        : page.roundToDouble();
    final target = (t * itemExtent)
        .clamp(m.minScrollExtent, m.maxScrollExtent)
        .toDouble();
    if ((target - m.pixels).abs() < 0.5) return null;
    return ScrollSpringSimulation(
      spring,
      m.pixels,
      target,
      velocity,
      tolerance: toleranceFor(m),
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/* ------------------------------------------------------------------ */
/*  Small widgets                                                       */
/* ------------------------------------------------------------------ */
class _Img extends StatelessWidget {
  const _Img(
    this.url, {
    this.radius = 6.0,
    this.circular = false,
    this.fallbackVideoId,
    this.targetSize = 400,
  });
  final String url;
  final double radius;
  final bool circular;
  final String? fallbackVideoId;
  final int targetSize;

  @override
  Widget build(BuildContext context) {
    final img = ZenCachedArtwork(
      url: url,
      fallbackVideoId: fallbackVideoId,
      targetSize: targetSize,
      isArtistAvatar: circular,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: Container(color: AppColors.surface2),
      errorWidget: Container(
        color: AppColors.surface2,
        child: Icon(
          circular ? CupertinoIcons.person_fill : CupertinoIcons.music_note,
          color: AppColors.textTertiary,
        ),
      ),
    );
    if (circular) return ClipOval(child: img);
    return ClipPath(
      clipper: ShapeBorderClipper(shape: _sq(radius)),
      child: img,
    );
  }
}

typedef _Eq = EqualizerBars;

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) =>
        Opacity(opacity: 0.35 + 0.35 * _c.value, child: child),
    child: Column(
      children: List.generate(
        4,
        (i) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: ShapeDecoration(
                  color: Colors.white24,
                  shape: _sq(8),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 12,
                      width: 150 + (i % 3) * 30.0,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 10,
                      width: 90,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ArtistSheetEntry {
  const _ArtistSheetEntry({
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    required this.onTap,
    this.circular = false,
    this.isVideo = false,
  });
  final String title;
  final String subtitle;
  final String coverUrl;
  final VoidCallback onTap;
  final bool circular;
  final bool isVideo;
}

class _SecHeader extends StatelessWidget {
  const _SecHeader(this.title, {this.onSeeAll});
  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 10),
      child: Row(
        children: [
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(
                      CupertinoIcons.chevron_right,
                      size: 15,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    if (onSeeAll != null) {
      return _Press(scale: 0.985, onTap: onSeeAll, child: row);
    }
    return row;
  }
}

/// Round translucent button used in the action row.
class _ActionCircle extends StatelessWidget {
  const _ActionCircle({
    required this.icon,
    required this.onTap,
  });
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.95,
    onTap: onTap,
    child: AppleGlass(
      borderRadius: BorderRadius.circular(22),
      shadow: false,
      child: SizedBox(width: 44, height: 44, child: Center(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(
          icon,
          key: ValueKey(icon),
          size: 20,
          color: Colors.white,
        ),
      ),
      )),
    ),
  );
}

/// Star presentation for the existing follow/unfollow action.
class _FollowCircle extends StatelessWidget {
  const _FollowCircle({required this.following, required this.onTap});
  final bool following;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.95,
    onTap: onTap,
    child: AppleGlass(
      borderRadius: BorderRadius.circular(22),
      shadow: false,
      child: SizedBox(width: 44, height: 44, child: Center(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: _spring,
        transitionBuilder: (c, a) => ScaleTransition(
          scale: a,
          child: FadeTransition(opacity: a, child: c),
        ),
        child: Icon(
          following ? CupertinoIcons.star_fill : CupertinoIcons.star,
          key: ValueKey(following),
          size: 21,
          color: Colors.white,
        ),
      ),
      )),
    ),
  );
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({
    required this.isPlaying,
    required this.onTap,
    this.enabled = true,
  });
  final bool isPlaying, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: isPlaying ? 'Pause artist' : 'Play artist',
    enabled: enabled,
    child: _Press(
      scale: .95,
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : .35,
        duration: const Duration(milliseconds: 180),
        child: Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(
              isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              key: ValueKey(isPlaying),
              color: Colors.black,
              size: 29,
            ),
          ),
        ),
      ),
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.url,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.circular = false,
  });
  final String url, title, subtitle;
  final VoidCallback onTap;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.16),
        blurRadius: 6,
        offset: const Offset(0, 4),
      ),
    ];
    final align = circular ? TextAlign.center : TextAlign.start;
    return _Press(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: circular
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: circular
                  ? BoxDecoration(shape: BoxShape.circle, boxShadow: shadow)
                  : ShapeDecoration(shape: _sq(6.0), shadows: shadow),
              child: _Img(url, circular: circular, radius: 6.0),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.15,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ext = ((w - 28) / 2.06).clamp(115.0, 220.0).toDouble();
    final cw = ext - 14;
    final shelfH = cw + 60;
    return SizedBox(
      height: shelfH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(right: _kGap),
          child: builder(i),
        ),
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.track,
    required this.onTap,
    this.fallbackYear,
  });
  final Track track;
  final VoidCallback onTap;
  final String? fallbackYear;

  @override
  Widget build(BuildContext context) {
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.18),
        blurRadius: 8,
        offset: const Offset(0, 5),
      ),
    ];
    var displayYear = (track.year != null && track.year!.isNotEmpty)
        ? track.year!
        : '';
    if (displayYear.isEmpty &&
        fallbackYear != null &&
        fallbackYear!.isNotEmpty) {
      displayYear = fallbackYear!;
    }
    final yearMatch = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(displayYear);
    if (yearMatch != null) {
      displayYear = yearMatch.group(0)!;
    } else {
      displayYear = '';
    }

    final cleanTitle = MediaNormalizer.cleanVideoTitle(
      track.title,
      knownArtists: track.artist,
    );

    return _Press(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: DecoratedBox(
              decoration: ShapeDecoration(shape: _sq(8.0), shadows: shadow),
              child: _Img(
                track.coverUrl,
                radius: 8.0,
                fallbackVideoId: track.id,
                targetSize: 400,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            cleanTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14.0,
              height: 1.25,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.15,
            ),
          ),
          if (displayYear.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              displayYear,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
                height: 1.25,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _VideoShelf extends StatelessWidget {
  const _VideoShelf({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ext = (w * 0.82).clamp(220.0, 360.0).toDouble();
    final cw = ext - 14;
    final shelfH = (cw * 9 / 16) + 52;
    return SizedBox(
      height: shelfH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        physics: _SnapPhysics(
          parent: const BouncingScrollPhysics(),
          itemExtent: ext,
        ),
        itemExtent: ext,
        itemCount: count,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(right: _kGap),
          child: builder(i),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Songs: row, paged "stack", and the See All sheet                    */
/* ------------------------------------------------------------------ */
class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.track,
    required this.current,
    required this.playing,
    required this.onTap,
    this.leftPad = 20,
    this.rightPad = 8,
  });
  final Track track;
  final bool current, playing;
  final VoidCallback onTap;
  final double leftPad, rightPad;

  @override
  Widget build(BuildContext context) {
    final metadata = [
      if (track.album.trim().isNotEmpty &&
          !MediaNormalizer.isMetadataNoise(track.album))
        track.album,
      if (track.year?.trim().isNotEmpty ?? false) track.year!,
    ].join(' · ');
    return _Press(
      scale: 0.98,
      onTap: onTap,
      child: SizedBox(
        height: _kRowH,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(left: leftPad, right: rightPad),
              child: Row(
                children: [
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Img(track.coverUrl, radius: 7),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: current ? 1 : 0,
                          child: Container(
                            decoration: ShapeDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: _sq(7),
                            ),
                            alignment: Alignment.center,
                            child: _Eq(playing: playing),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            color: current ? _kRose : Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w400,
                            letterSpacing: -0.2,
                          ),
                          child: Text(
                            MediaNormalizer.cleanCompactTitle(track.title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (metadata.isNotEmpty) ...[
                          const SizedBox(height: 1),
                          Text(
                            metadata,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'SF Pro',
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _Press(
                    scale: 0.8,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ZenDropdown.showTrackMenu(context: context, track: track);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        CupertinoIcons.ellipsis,
                        color: Colors.white.withValues(alpha: 0.6),
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: leftPad + 54,
              right: rightPad,
              bottom: 0,
              child: Container(
                height: 0.5,
                color: Colors.white.withValues(alpha: .12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Top five tracks in a vertical list; See All retains the existing full queue.
class _TopSongsStack extends StatelessWidget {
  const _TopSongsStack({
    required this.songs,
    required this.curId,
    required this.isPlaying,
    required this.onPlay,
  });
  final List<Track> songs;
  final String? curId;
  final bool isPlaying;
  final void Function(int) onPlay;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < songs.length; i++)
        _SongRow(
          track: songs[i],
          current: curId == songs[i].id,
          playing: curId == songs[i].id && isPlaying,
          leftPad: 18,
          rightPad: 12,
          onTap: () => onPlay(i),
        ),
    ],
  );
}

/// Featured release card using the existing glass renderer.
class _LatestRelease extends StatelessWidget {
  const _LatestRelease({
    required this.release,
    required this.subtitle,
    required this.onTap,
  });
  final _Release release;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.98,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
      child: AppleGlass(
        borderRadius: BorderRadius.circular(22),
        shadow: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 76,
                height: 76,
                child: _Img(release.cover, radius: 6.0),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Featured Release',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      release.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                CupertinoIcons.chevron_right,
                size: 14,
                color: AppColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/* ------------------------------------------------------------------ */
/*  About                                                               */
/* ------------------------------------------------------------------ */
class _Link {
  const _Link(this.label, this.url);
  final String label, url;
}

class _ParsedBio {
  const _ParsedBio(this.text, this.links);
  final String text;
  final List<_Link> links;
}

/// Splits raw bio text into clean prose + real, tappable source links
/// (so "From Wikipedia (https://…)" never shows up as dead text).
_ParsedBio _parseBio(String raw, String name) {
  if (raw.trim().isEmpty) return const _ParsedBio('', []);
  final urlRe = RegExp(r'https?://[^\s\)\]>"]+');
  final urls = urlRe
      .allMatches(raw)
      .map((m) => m.group(0)!.replaceAll(RegExp(r'[.,;]+$'), ''))
      .toList();
  final mentionsWiki = RegExp('wikipedia', caseSensitive: false).hasMatch(raw);

  var text = raw.replaceAll(
    RegExp(r'\s*From Wikipedia[\s\S]*$', caseSensitive: false),
    '',
  );
  text = text
      .replaceAll(urlRe, '')
      .replaceAll(RegExp(r'\(\s*\)'), '')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .trim();

  String? wiki, cc;
  for (final u in urls) {
    if (wiki == null && u.contains('wikipedia.org')) wiki = u;
    if (cc == null && u.contains('creativecommons.org')) cc = u;
  }
  if (wiki == null && mentionsWiki) {
    wiki =
        'https://en.wikipedia.org/w/index.php?search=${Uri.encodeQueryComponent(name)}';
  }
  return _ParsedBio(text, [
    if (wiki != null) _Link('Wikipedia', wiki),
    if (cc != null) _Link('CC BY-SA 3.0', cc),
  ]);
}

Future<void> _openUrl(String url) async {
  HapticFeedback.selectionClick();
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.link});
  final _Link link;

  @override
  Widget build(BuildContext context) => _Press(
    scale: 0.94,
    onTap: () => _openUrl(link.url),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.link, size: 14, color: _kRose),
          const SizedBox(width: 6),
          Text(
            link.label,
            style: const TextStyle(
              color: _kRose,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Clean, vertical About card: photo → one audience figure → bio → sources.
/// Every block is its own row, so nothing can overlap, whatever the length
/// of the number ("12.4M", "1.2 Cr", "3,48,00,000"…).
class _AboutCard extends StatefulWidget {
  const _AboutCard({
    required this.imageUrl,
    required this.statValue,
    required this.statLabel,
    required this.bio,
  });
  final String imageUrl, statValue, statLabel;
  final _ParsedBio bio;

  @override
  State<_AboutCard> createState() => _AboutCardState();
}

class _AboutCardState extends State<_AboutCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.bio.text;
    final canExpand = text.length > 170;
    final hasStat = widget.statValue.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: _sq(18)),
        child: ColoredBox(
          color: Colors.white.withValues(alpha: .07),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1.55,
                child: widget.imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: widget.imageUrl,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        placeholder: (_, _) =>
                            Container(color: AppColors.surface2),
                        errorWidget: (_, _, _) => Container(
                          color: AppColors.surface2,
                          child: const Icon(
                            CupertinoIcons.person_fill,
                            color: AppColors.textTertiary,
                            size: 36,
                          ),
                        ),
                      )
                    : Container(
                        color: AppColors.surface2,
                        child: const Icon(
                          CupertinoIcons.person_fill,
                          color: AppColors.textTertiary,
                          size: 36,
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasStat) ...[
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          widget.statValue,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.statLabel,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (text.isNotEmpty) ...[
                      if (hasStat) ...[
                        const SizedBox(height: 14),
                        Container(height: 0.5, color: AppColors.hairline),
                        const SizedBox(height: 14),
                      ],
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: canExpand
                            ? () {
                                HapticFeedback.selectionClick();
                                setState(() => _open = !_open);
                              }
                            : null,
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                text,
                                maxLines: _open ? null : 4,
                                overflow: _open
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.86),
                                  fontSize: 15,
                                  height: 1.4,
                                ),
                              ),
                              if (canExpand) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _open ? 'Less' : 'More',
                                  style: const TextStyle(
                                    color: _kRose,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (widget.bio.links.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(height: 0.5, color: AppColors.hairline),
                      const SizedBox(height: 12),
                      const Text(
                        'Source',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final l in widget.bio.links) _LinkChip(link: l),
                        ],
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
  }
}

/* ------------------------------------------------------------------ */
/*  Screen                                                              */
/* ------------------------------------------------------------------ */
class _Release {
  _Release(
    this.title,
    this.cover, {
    this.browseId,
    this.year = '',
    this.type = 'Album',
  });
  final String title, cover;
  final String? browseId;
  final String year;
  final String type;
  final List<Track> tracks = [];
}

class ArtistScreen extends StatefulWidget {
  const ArtistScreen({
    super.key,
    required this.artistName,
    this.imageUrl,
    this.bio,
    this.browseId,
  });

  final String artistName;
  final String? imageUrl;
  final String? bio;
  final String? browseId;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _sc = ScrollController();
  List<Track> _tracks = [];
  ArtistProfile? _artistProfile;
  bool _loading = true;
  String? _resolvedImage;
  String? _resolvedBanner;
  String? _resolvedBio;
  final Map<String, String> _resolvedVideoTitles = {};
  final Map<String, String> _resolvedVideoYears = {};
  final Map<String, String> _resolvedVideoArtists = {};
  final Set<String> _resolvingVideoIds = {};
  final Set<String> _attemptedVideoIds = {};

  void _resolveVideosMetadata(List<Track> videos) {
    if (videos.isEmpty) return;
    final candidates = <Track>[];
    for (final vt in videos) {
      final cleanId = vt.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      if (cleanId.isEmpty) continue;

      if (vt.year != null &&
          RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
        _resolvedVideoYears[cleanId] ??= RegExp(
          r'\b(19\d{2}|20\d{2})\b',
        ).firstMatch(vt.year!)!.group(0)!;
      }
      if (vt.artist.isNotEmpty &&
          vt.artist.toLowerCase() != 'unknown artist' &&
          !MediaNormalizer.isDistributorOrLabel(vt.artist) &&
          !MediaNormalizer.isNonArtistCreditSegment(vt.artist)) {
        _resolvedVideoArtists[cleanId] ??= vt.artist;
      }

      // Immediately hydrate from shared InnerTube cache if already resolved elsewhere
      final cached = InnerTubeService.instance.getCachedVideoDetails(cleanId);
      if (cached != null) {
        if (cached.cleanTitle.isNotEmpty) {
          _resolvedVideoTitles[cleanId] = cached.cleanTitle;
        }
        if (cached.year != null && cached.year!.isNotEmpty) {
          _resolvedVideoYears[cleanId] ??= cached.year!;
        }
        if (cached.artists.isNotEmpty) {
          _resolvedVideoArtists[cleanId] = cached.artists;
        }
        _attemptedVideoIds.add(cleanId);
        continue;
      }

      if (_resolvingVideoIds.contains(cleanId) ||
          _attemptedVideoIds.contains(cleanId)) {
        continue;
      }
      final needsYear = !_resolvedVideoYears.containsKey(cleanId);
      final needsTitleOrArtist =
          !_resolvedVideoTitles.containsKey(cleanId) ||
          InnerTubeService.needsVideoEnrichment(vt, requireYear: needsYear);
      if (!needsYear && !needsTitleOrArtist) continue;

      _resolvingVideoIds.add(cleanId);
      _attemptedVideoIds.add(cleanId);
      candidates.add(vt);
    }
    if (candidates.isEmpty) return;

    final artistFallback = _artistProfile?.name ?? widget.artistName;
    InnerTubeService.instance
        .enrichVideoTracks(
          candidates,
          knownArtist: artistFallback,
          requireYear: true,
          maxConcurrent: 3,
          onBatchProgress: (updatedBatch) {
            if (!mounted || updatedBatch.isEmpty) return;
            var changed = false;
            for (final u in updatedBatch) {
              final cid = u.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
              if (cid.isEmpty) continue;
              if (u.title.isNotEmpty && _resolvedVideoTitles[cid] != u.title) {
                _resolvedVideoTitles[cid] = u.title;
                changed = true;
              }
              if (u.year != null &&
                  u.year!.isNotEmpty &&
                  _resolvedVideoYears[cid] != u.year) {
                _resolvedVideoYears[cid] = u.year!;
                changed = true;
              }
              if (u.artist.isNotEmpty &&
                  !MediaNormalizer.isDistributorOrLabel(u.artist) &&
                  _resolvedVideoArtists[cid] != u.artist) {
                _resolvedVideoArtists[cid] = u.artist;
                changed = true;
              }
            }
            if (changed) setState(() {});
          },
        )
        .whenComplete(() {
          for (final c in candidates) {
            _resolvingVideoIds.remove(
              c.id.replaceFirst(RegExp(r'^(yt-|yt:)'), ''),
            );
          }
        });
  }

  // ---- Living cover (same behaviour as the album page) ----
  /// Flip to -1 if the tilt parallax feels inverted on your device.
  static const double _kTiltSign = 1;
  late final AnimationController _live = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  final ValueNotifier<Offset> _tilt = ValueNotifier(Offset.zero);
  StreamSubscription<AccelerometerEvent>? _accel;
  Offset? _neutral;
  Color _tint = const Color(0xFF3A3A3C);
  String? _coverKey;
  bool _animatedCover = false;
  bool _reduceMotion = false;
  bool _routeActive = true;
  bool _appResumed = true;
  bool _scrolling = false;
  bool _heroVisible = true;
  double _heroH = 460;

  /// Resolves a sharp yet fast-loading artist hero picture without forced cropping.
  static String resolveFullArtistHeroUrl(String? url) {
    if (url == null || url.trim().isEmpty) return '';
    var u = url.trim();
    if (u.contains('googleusercontent.com') || u.contains('ggpht.com')) {
      final base = u.replaceAll(
        RegExp(
          r'=(?:w\d+-h\d+|s\d+|w\d+)(?:-[a-z0-9_-]+)*$',
          caseSensitive: false,
        ),
        '',
      );
      return '$base=w720-l85-rj';
    }
    return MediaNormalizer.upgradeBannerUrl(u);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final cachedProfile = ArtistService.instance.getCached(
      widget.artistName,
      browseId: widget.browseId,
    );
    if (cachedProfile != null &&
        (cachedProfile.topSongs.isNotEmpty ||
            cachedProfile.albums.isNotEmpty ||
            cachedProfile.singles.isNotEmpty ||
            cachedProfile.musicVideos.isNotEmpty ||
            cachedProfile.featuredPlaylists.isNotEmpty ||
            cachedProfile.relatedArtists.isNotEmpty ||
            cachedProfile.bio.isNotEmpty ||
            cachedProfile.imageUrl.isNotEmpty ||
            cachedProfile.coverUrl.isNotEmpty ||
            cachedProfile.subscriberCount.isNotEmpty ||
            (cachedProfile.monthlyAudience?.isNotEmpty ?? false))) {
      _artistProfile = cachedProfile;
      _tracks = List.of(cachedProfile.topSongs);
      if (cachedProfile.imageUrl.isNotEmpty) {
        _resolvedImage = cachedProfile.imageUrl;
      }
      if (cachedProfile.coverUrl.isNotEmpty) {
        _resolvedBanner = cachedProfile.coverUrl;
      }
      if (cachedProfile.bio.isNotEmpty) {
        _resolvedBio = cachedProfile.bio;
      }
      _loading = false;
    } else {
      final cachedAvatar = ArtistService.getCachedAvatar(widget.artistName);
      if (cachedAvatar != null && cachedAvatar.isNotEmpty) {
        _resolvedImage = cachedAvatar;
      }
    }

    final seedUrl = _resolvedBanner ?? _resolvedImage ?? widget.imageUrl ?? '';
    if (seedUrl.isEmpty) {
      // Resolve the artist's hero avatar fast (~200-400ms) in parallel without waiting for full discography
      ArtistService.resolveArtistAvatar(widget.artistName).then((url) {
        if (mounted &&
            url.isNotEmpty &&
            (_resolvedImage == null || _resolvedImage!.isEmpty)) {
          setState(() {
            _resolvedImage = url;
          });
        }
      });
    }

    _load();
    LibraryStore.instance.ensureLoaded();
    LibraryStore.instance.addListener(_onLibrary);
    _sc.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LibraryStore.instance.removeListener(_onLibrary);
    _sc.removeListener(_onScroll);
    _accel?.cancel();
    _live.dispose();
    _tilt.dispose();
    _sc.dispose();
    super.dispose();
  }

  /* ------------------------- living cover ------------------------ */
  double get _offset => _sc.hasClients ? _sc.offset : 0.0;

  void _onScroll() {
    final vis = _offset < _heroH * .94;
    if (vis != _heroVisible) {
      _heroVisible = vis;
      _syncMotion();
    }
  }

  bool _onScrollNote(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification && !_scrolling) {
      _scrolling = true;
      _syncMotion();
    } else if (n is ScrollEndNotification && _scrolling) {
      _scrolling = false;
      _syncMotion();
    }
    return false;
  }

  /// Nothing moves when reduce-motion is on, the screen is covered or the
  /// hero is off-screen; drift/breathing also rest while scrolling or app is backgrounded.
  void _syncMotion() {
    if (!mounted) return;
    // Still portraits remain still; scrolling is the sole motion driver.
    _live.stop();
    _stopTilt();
    _tilt.value = Offset.zero;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    if (_appResumed != isResumed) {
      _appResumed = isResumed;
      _syncMotion();
    }
  }

  void _startTilt() {
    if (_accel != null) return;
    try {
      _accel =
          accelerometerEventStream(
            samplingPeriod: SensorInterval.gameInterval,
          ).listen((e) {
            final n = _neutral ??= Offset(e.x, e.y);
            _neutral = Offset(
              n.dx + (e.x - n.dx) * 0.004,
              n.dy + (e.y - n.dy) * 0.004,
            );
            final tx = ((e.x - n.dx) / 4.5 * _kTiltSign)
                .clamp(-1.0, 1.0)
                .toDouble();
            final ty = ((e.y - n.dy) / 4.5 * _kTiltSign)
                .clamp(-1.0, 1.0)
                .toDouble();
            final c = _tilt.value;
            _tilt.value = Offset(
              c.dx + (tx - c.dx) * 0.12,
              c.dy + (ty - c.dy) * 0.12,
            );
          }, onError: (_) {});
    } catch (_) {}
  }

  void _stopTilt() {
    _accel?.cancel();
    _accel = null;
  }

  Future<ui.Image?> _loadImage(ImageProvider provider) async {
    try {
      final stream = provider.resolve(ImageConfiguration.empty);
      final done = Completer<ui.Image>();
      late ImageStreamListener l;
      l = ImageStreamListener(
        (info, _) {
          if (!done.isCompleted) done.complete(info.image.clone());
          stream.removeListener(l);
        },
        onError: (e, _) {
          if (!done.isCompleted) done.completeError(e);
          stream.removeListener(l);
        },
      );
      stream.addListener(l);
      return await done.future.timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Averages the image into one colour for the hero tint.
  Future<void> _extractTint(String url) async {
    try {
      final img = await _loadImage(
        ResizeImage(CachedNetworkImageProvider(url), width: 16, height: 16),
      );
      if (img == null) return;
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      if (bd == null) return;
      double r = 0, g = 0, b = 0, w = 0;
      for (var i = 0; i + 3 < bd.lengthInBytes; i += 4) {
        final pr = bd.getUint8(i).toDouble(),
            pg = bd.getUint8(i + 1).toDouble(),
            pb = bd.getUint8(i + 2).toDouble();
        final mx = math.max(pr, math.max(pg, pb)),
            mn = math.min(pr, math.min(pg, pb));
        final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
        final row = (i ~/ 4) ~/ 16;
        final lowerWeight = row >= 8 ? 1.8 : .8;
        final weight = (0.3 + sat * 1.2) * lowerWeight;
        r += pr * weight;
        g += pg * weight;
        b += pb * weight;
        w += weight;
      }
      if (w == 0) return;
      final hsl = HSLColor.fromColor(
        Color.fromARGB(255, (r / w).round(), (g / w).round(), (b / w).round()),
      );
      final tuned = hsl
          .withSaturation(hsl.saturation.clamp(0.16, 0.58).toDouble())
          .withLightness(hsl.lightness.clamp(0.27, 0.40).toDouble())
          .toColor();
      if (mounted && _coverKey == url) setState(() => _tint = tuned);
    } catch (_) {}
  }

  /// If the image is already an animated GIF / WebP, skip the fake drift.
  Future<void> _detectAnimated(String url) async {
    final lower = url.toLowerCase();
    // Google CDN `-rj` URLs always return static JPEGs; skip duplicate file download
    if (lower.contains('-rj') ||
        (!lower.contains('.gif') && !lower.contains('.webp'))) {
      return;
    }
    var animated = false;
    try {
      final file = await DefaultCacheManager().getSingleFile(url);
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      animated = codec.frameCount > 1;
      codec.dispose();
    } catch (_) {}
    if (!mounted || _coverKey != url) return;
    if (animated != _animatedCover) setState(() => _animatedCover = animated);
  }

  /* ---------------------------- data ---------------------------- */
  Future<void> _load() async {
    try {
      final info = await ArtistService.instance.getArtist(
        widget.artistName,
        browseId: widget.browseId,
      );
      if (info != null) {
        if (mounted) {
          setState(() {
            _artistProfile = info;
            _tracks = List.of(info.topSongs);
            if (info.imageUrl.isNotEmpty) _resolvedImage = info.imageUrl;
            if (info.coverUrl.isNotEmpty) _resolvedBanner = info.coverUrl;
            if (info.bio.isNotEmpty) _resolvedBio = info.bio;
            _loading = false;
          });
        }
        _resolveVideosMetadata(info.musicVideos);
        _fillSongs();
        return;
      }

      final r = await InnerTubeService.instance.search(widget.artistName);
      if (mounted) {
        setState(() {
          _tracks = r;
          _loading = false;
        });
      }
      _fillSongs();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Tops the list up (in the background) so the See All sheet can reach 50.
  Future<void> _fillSongs() async {
    if (_tracks.length >= _kSheetSongs) return;
    final lower = widget.artistName.toLowerCase();
    final songs = List<Track>.of(_tracks);
    final seen = songs.map((s) => s.id).toSet();
    for (final q in [widget.artistName, '${widget.artistName} songs']) {
      if (songs.length >= _kSheetSongs) break;
      try {
        final r = await InnerTubeService.instance
            .search(q)
            .timeout(const Duration(seconds: 5));
        for (final s in r) {
          if (songs.length >= _kSheetSongs) break;
          if ((s.artist.toLowerCase() == lower ||
                  s.resolvedArtists.any(
                    (a) => a.name.toLowerCase() == lower,
                  )) &&
              seen.add(s.id))
            songs.add(s);
        }
      } catch (_) {}
    }
    if (mounted && songs.length > _tracks.length)
      setState(() => _tracks = songs);
  }

  /* --------------------------- actions -------------------------- */
  void _play(List<Track> list, int i, {bool shuffle = false}) {
    if (list.isEmpty) return;
    HapticFeedback.mediumImpact();
    final startIdx = i.clamp(0, list.length - 1);
    final ctx = PlaybackContext(
      type: PlaybackContextType.artist,
      id: widget.artistName,
      tracks: list,
      startTrack: list[startIdx],
      title: widget.artistName,
    );
    context.read<PlayerState>().setQueue(
      list,
      startIndex: startIdx,
      shuffle: shuffle,
      collectionLocked: true,
      context: ctx,
    );
  }

  void _openAlbum(_Release r) {
    final lowerType = r.type.toLowerCase();
    final isSingleRelease =
        lowerType == 'single' || AlbumResolver.isSingleReleaseTitle(r.title);
    Navigator.push(
      context,
      ZenPageRoute(
        builder: (_) => AlbumScreen(
          albumTitle: isSingleRelease
              ? MediaNormalizer.cleanTitle(r.title)
              : MediaNormalizer.cleanAlbumTitle(r.title),
          artistName: MediaNormalizer.stripIdNoise(widget.artistName),
          coverUrl: r.cover,
          browseId: AlbumResolver.sanitizeAlbumBrowseId(r.browseId),
          isSingle: isSingleRelease,
        ),
      ),
    );
  }

  void _share(String name) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: 'https://zenify.app/artist/${Uri.encodeComponent(name)}'));
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'copy_artist_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Copied',
        body: name,
        leading: const Icon(
          CupertinoIcons.link,
          color: Color(0xFFE11D48),
          size: 18,
        ),
      ),
    );
  }

  /// Full navigation destinations, not modal sheets: the existing AppShell
  /// mini-player, dock and notification island stay alive.
  void _showAllSongs(List<Track> list, String name) {
    if (list.isEmpty) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(ZenPageRoute(builder: (_) => _ArtistSectionPage(
      title: 'Top Songs',
      slivers: [
        SliverList.builder(itemCount: list.length, itemBuilder: (ctx, i) =>
          Selector<PlayerState, ({String? id, bool playing})>(
            selector: (_, p) => (id: p.currentTrack?.id, playing: p.isPlaying),
            builder: (_, p, __) => _SongRow(track: list[i],
              current: p.id == list[i].id, playing: p.id == list[i].id && p.playing,
              onTap: () => _play(list, i)),
          ),
        ),
      ],
    )));
  }

  void _showAllSection({required String title, required String subtitle,
    required List<_ArtistSheetEntry> entries}) {
    if (entries.isEmpty) return;
    HapticFeedback.selectionClick();
    final people = entries.every((e) => e.circular);
    final videos = entries.every((e) => e.isVideo);
    Navigator.of(context).push(ZenPageRoute(builder: (_) => _ArtistSectionPage(
      title: title,
      slivers: [
        if (people)
          SliverList.builder(itemCount: entries.length, itemBuilder: (_, i) {
            final e = entries[i];
            return _Press(scale: .98, onTap: e.onTap, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                SizedBox(width: 43, height: 43, child: _Img(e.coverUrl, radius: 22, circular: true)),
                const SizedBox(width: 12),
                Expanded(child: Container(height: 56,
                  alignment: Alignment.centerLeft,
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white12, width: .5))),
                  child: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, color: Colors.white)))),
              ]),
            ));
          })
        else
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 14,
                childAspectRatio: videos ? 1.12 : .76),
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final e = entries[i];
                return _Press(scale: .98, onTap: e.onTap, child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AspectRatio(aspectRatio: e.isVideo ? 16/9 : 1,
                      child: _Img(e.coverUrl, radius: 6)),
                    const SizedBox(height: 7),
                    Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.white)),
                    if (e.subtitle.isNotEmpty)
                      Text(e.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  ],
                ));
              },
            ),
          ),
      ],
    )));
  }

  void _menu(String name, List<Track> songs, String img) {
    HapticFeedback.selectionClick();
    final following = LibraryStore.instance.isFollowing(name);
    final audience = _audienceLine;
    ZenDropdown.show<void>(
      context: context,
      title: name,
      subtitle: audience.isNotEmpty ? audience : 'Artist',
      coverUrl: img,
      isCircularCover: true,
      shareText: '$name on Zenify',
      shareUrl: 'https://zenify.app/artist/${Uri.encodeComponent(name)}',
      items: [
        if (songs.isNotEmpty)
          ZenDropdownItem(
            title: 'Play Top Songs',
            icon: CupertinoIcons.play_fill,
            onTap: () => _play(songs, 0),
          ),
        if (songs.isNotEmpty)
          ZenDropdownItem(
            title: 'Shuffle Artist',
            icon: CupertinoIcons.shuffle,
            onTap: () => _play(songs, 0, shuffle: true),
          ),
        ZenDropdownItem(
          title: following ? 'Remove from Favourites' : 'Favourite',
          icon: following
              ? CupertinoIcons.star_fill
              : CupertinoIcons.star,
          onTap: () => LibraryStore.instance.toggleFollow(name, img),
        ),
        ZenDropdownItem(
          title: 'Add to Story',
          icon: CupertinoIcons.paperplane_fill,
          onTap: () {
            Navigator.of(context, rootNavigator: true).push(
              CupertinoPageRoute(
                builder: (_) => StoryPreviewScreen(
                  content: ArtistStoryContent(
                    artistName: name,
                    coverUrl: img,
                    audience: audience.isNotEmpty ? audience : null,
                    topTracks: songs,
                    albumCovers:
                        _artistProfile?.albums
                            .map((a) => a.coverUrl)
                            .where((u) => u.isNotEmpty)
                            .toList() ??
                        const [],
                  ),
                ),
              ),
            );
          },
        ),
        ZenDropdownItem(
          title: 'Copy Artist Link',
          icon: CupertinoIcons.link,
          onTap: () => _share(name),
        ),
      ],
    );
  }

  void _showArtistInfo(String name, String image, _ParsedBio bio) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(ZenPageRoute(builder: (_) => _ArtistInfoPage(
      name: name, image: image, bio: bio,
      tint: Color.lerp(_tint, const Color(0xFF101014), .15)!,
      statValue: _statValue, statLabel: _statLabel,
    )));
  }

  /* -------------------------- derived data ----------------------- */
  static String _stripUnit(String s) => s
      .replaceAll(
        RegExp(r'\s*monthly\s*(listeners|audience)?', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'\s*(listeners|audience)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*subscribers?', caseSensitive: false), '')
      .trim();

  String get _monthly => _artistProfile?.monthlyAudience ?? '';
  String get _subs {
    final s = _artistProfile?.subscriberCount ?? '';
    return s == 'Top Artist' ? '' : s;
  }

  /// Listeners when available; subscribers only if there are no listeners.
  /// Strictly prevents duplicate words like "monthly audience monthly listeners".
  String get _audienceLine {
    if (_monthly.isNotEmpty) {
      final clean = _stripUnit(_monthly);
      return clean.isNotEmpty ? '$clean monthly listeners' : '';
    }
    if (_subs.isNotEmpty) {
      final clean = _stripUnit(_subs);
      return clean.isNotEmpty ? '$clean subscribers' : '';
    }
    return '';
  }

  String get _statValue => _stripUnit(_monthly.isNotEmpty ? _monthly : _subs);
  String get _statLabel =>
      _monthly.isNotEmpty ? 'Monthly Listeners' : 'Subscribers';

  double _nameSize(String n) {
    final len = n.length;
    if (len <= 12) return 36;
    if (len <= 20) return 32;
    if (len <= 32) return 28;
    return 24;
  }

  /* ----------------------------- build ---------------------------- */
  @override
  Widget build(BuildContext context) {
    // Playback position updates should not rebuild the artist's shelves.
    context.select<PlayerState, (String?, String?, bool)>(
      (p) => (p.currentTrack?.id, p.currentTrack?.artist, p.isPlaying),
    );
    final player = context.read<PlayerState>();
    final width = MediaQuery.sizeOf(context).width;
    final screenH = MediaQuery.sizeOf(context).height;
    final textScaler = MediaQuery.textScalerOf(context);

    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = TickerMode.valuesOf(context).enabled;
    if (reduce != _reduceMotion || active != _routeActive) {
      _reduceMotion = reduce;
      _routeActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
    }

    final rawCleaned = MediaNormalizer.stripIdNoise(
      MediaNormalizer.formatArtists(widget.artistName),
    );
    final name = (rawCleaned.isNotEmpty && !rawCleaned.startsWith('UC'))
        ? rawCleaned
        : (_artistProfile?.name.isNotEmpty == true
              ? _artistProfile!.name
              : 'Artist');
    final namePainter = TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          fontSize: _nameSize(name),
          height: 1.06,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.0,
        ),
      ),
      maxLines: 2,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: math.max(120.0, width - 40));
    // Stable geometry: artwork resolution must not move the controls under a finger.
    const playAreaH = 14.0 + 64.0 + 14.0;
    final footerH = namePainter.height + playAreaH;
    namePainter.dispose();
    final heroSpace = math.max(
      MediaQuery.paddingOf(context).top + 110,
      math.min(width * .93, screenH * .47),
    );
    final heroH = heroSpace + footerH;
    final heroImgH = heroH;
    _heroH = heroH;
    final following = LibraryStore.instance.isFollowing(name);
    final curTrack = player.currentTrack;
    final curIsArtist =
        curTrack != null &&
        (curTrack.artist.toLowerCase() == name.toLowerCase() ||
            curTrack.resolvedArtists.any(
              (a) => a.name.toLowerCase() == name.toLowerCase(),
            ));
    final isArtistPlaying = player.isPlaying && curIsArtist;

    final lower = name.toLowerCase();
    final own = _tracks
        .where(
          (t) =>
              t.artist.toLowerCase() == lower ||
              t.resolvedArtists.any((a) => a.name.toLowerCase() == lower),
        )
        .toList();
    // Provider's artist-specific topSongs are authoritative. Generic search is not.
    final allSongs = _artistProfile != null ? _tracks : own;
    final audioSongs = allSongs
        .where(
          (t) =>
              !t.isVideo &&
              !Track.detectIsVideo(t.title, t.album) &&
              t.album.toLowerCase() != 'music video',
        )
        .toList();
    final songs = audioSongs.take(_kSheetSongs).toList(); // sheet + queue
    final stackSongs = songs.take(_kStackSongs).toList(); // first section

    final rawAlbums = _artistProfile?.albums ?? const <ArtistReleaseItem>[];
    final rawSingles = _artistProfile?.singles ?? const <ArtistReleaseItem>[];
    final albums = rawAlbums
        .where(
          (a) =>
              a.type.toLowerCase() == 'album' &&
              !AlbumResolver.isSingleReleaseTitle(a.title),
        )
        .map(
          (a) => _Release(
            a.title,
            a.coverUrl,
            browseId: a.browseId,
            year: a.year,
            type: 'Album',
          ),
        )
        .toList();
    final seenSingleKeys = <String>{};
    final singles = <_Release>[];
    for (final s in [
      ...rawSingles.where((s) => s.type.toLowerCase() != 'album'),
      ...rawAlbums.where(
        (a) =>
            a.type.toLowerCase() != 'album' ||
            AlbumResolver.isSingleReleaseTitle(a.title),
      ),
    ]) {
      final key = (s.browseId != null && s.browseId!.isNotEmpty)
          ? s.browseId!
          : MediaNormalizer.cleanCompactTitle(s.title).toLowerCase();
      if (key.isEmpty || !seenSingleKeys.add(key)) continue;
      singles.add(
        _Release(
          s.title,
          s.coverUrl,
          browseId: s.browseId,
          year: s.year,
          type: s.type.toLowerCase() == 'ep' ? 'EP' : 'Single',
        ),
      );
    }
    final releases = [...albums, ...singles];
    int releaseYear(_Release r) =>
        int.tryParse(
          RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(r.year)?.group(0) ?? '',
        ) ??
        0;
    _Release? latest;
    for (final release in releases) {
      if (latest == null || releaseYear(release) > releaseYear(latest))
        latest = release;
    }
    final featuredRelease = latest;
    final profileVideos = _artistProfile?.musicVideos ?? const <Track>[];
    final extraVideos = _tracks
        .where(
          (t) =>
              t.isVideo ||
              Track.detectIsVideo(t.title, t.album) ||
              t.album.toLowerCase() == 'music video',
        )
        .toList();
    final seenVidIds = <String>{};
    final musicVideos = <Track>[];
    for (final v in [...profileVideos, ...extraVideos]) {
      if (seenVidIds.add(v.id)) musicVideos.add(v);
    }
    final videoTracks = musicVideos.map((v) {
      final cleanId = v.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      var art = _resolvedVideoArtists[cleanId] ?? v.artist;
      if (art.isEmpty ||
          art.toLowerCase() == 'unknown artist' ||
          MediaNormalizer.isDistributorOrLabel(art) ||
          MediaNormalizer.isNonArtistCreditSegment(art)) {
        art = MediaNormalizer.extractArtistsFromVideoTitle(
          v.title,
          defaultArtist: name,
        );
      }
      if (art.isEmpty) art = name;
      final resolvedTitle = _resolvedVideoTitles[cleanId];
      final cleanTitle = (resolvedTitle != null && resolvedTitle.isNotEmpty)
          ? resolvedTitle
          : MediaNormalizer.cleanVideoTitle(v.title, knownArtists: art);
      final resolvedYr = _resolvedVideoYears[cleanId] ?? v.year;
      return v.copyWith(
        isVideo: true,
        title: cleanTitle,
        artist: art,
        year: resolvedYr,
      );
    }).toList();
    final featuredPlaylists = _artistProfile?.featuredPlaylists ?? const [];

    String resolveVideoYear(Track vt) {
      final cleanId = vt.id.replaceFirst(RegExp(r'^(yt-|yt:)'), '');
      if (_resolvedVideoYears.containsKey(cleanId) &&
          _resolvedVideoYears[cleanId]!.isNotEmpty) {
        return _resolvedVideoYears[cleanId]!;
      }
      if (vt.year != null &&
          RegExp(r'\b(19\d{2}|20\d{2})\b').hasMatch(vt.year!)) {
        return RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(vt.year!)!.group(0)!;
      }
      // Schedule background resolution once if not already attempted for this videoId
      if (cleanId.isNotEmpty &&
          !_attemptedVideoIds.contains(cleanId) &&
          !_resolvingVideoIds.contains(cleanId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _resolveVideosMetadata([vt]);
        });
      }
      return '';
    }

    final related =
        _artistProfile != null && _artistProfile!.relatedArtists.isNotEmpty
        ? _artistProfile!.relatedArtists
        : const <RelatedArtistItem>[];

    final rawImg = _resolvedImage ?? widget.imageUrl ?? '';
    final img = rawImg.isNotEmpty
        ? MediaNormalizer.upgradeArtworkUrl(rawImg, isArtistAvatar: true)
        : '';
    final rawBanner =
        _resolvedBanner ??
        _resolvedImage ??
        widget.imageUrl ??
        (img.isNotEmpty ? img : '');
    final bannerImg = rawBanner.isNotEmpty
        ? resolveFullArtistHeroUrl(rawBanner)
        : '';

    if (_coverKey != bannerImg && bannerImg.isNotEmpty) {
      _coverKey = bannerImg;
      _extractTint(bannerImg);
      _detectAnimated(bannerImg);
    }

    final bio = _parseBio((_resolvedBio ?? widget.bio ?? '').trim(), name);

    return Scaffold(
      backgroundColor: const Color(0xFF101014),
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: _tint),
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (_, color, _) {
                  final base = Color.lerp(
                    color ?? _tint,
                    const Color(0xFF101014),
                    .15,
                  )!;
                  return Stack(
                    children: [
                      _backdrop(base, heroH),
                      _heroArt(base, heroH, heroImgH, bannerImg, img, footerH),
                    ],
                  );
                },
              ),
            ),
          ),
          NotificationListener<ScrollNotification>(
            onNotification: _onScrollNote,
            child: CustomScrollView(
              controller: _sc,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                // ───────── Hero text + actions ─────────
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(height: heroSpace),
                      _Reveal(
                        delay: const Duration(milliseconds: 120),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                name,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: _nameSize(name),
                                  height: 1.06,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.0,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.48,
                                      ),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Shuffle · Play · Follow
                      _Reveal(
                        delay: const Duration(milliseconds: 220),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (bio.text.isNotEmpty || _statValue.isNotEmpty)
                                _ActionCircle(
                                  icon: CupertinoIcons.info_circle,
                                  onTap: () => _showArtistInfo(
                                    name,
                                    bannerImg.isNotEmpty ? bannerImg : img,
                                    bio,
                                  ),
                                )
                              else if (songs.isNotEmpty)
                                _ActionCircle(
                                  icon: CupertinoIcons.shuffle,
                                  onTap: () => _play(songs, 0, shuffle: true),
                                )
                              else
                                const SizedBox(width: 44),
                              const SizedBox(width: 24),
                              _PlayPill(
                                enabled: songs.isNotEmpty || curIsArtist,
                                isPlaying: isArtistPlaying,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  if (isArtistPlaying) {
                                    player.pause();
                                  } else if (curIsArtist) {
                                    player.resume();
                                  } else {
                                    _play(songs, 0);
                                  }
                                },
                              ),
                              const SizedBox(width: 24),
                              _FollowCircle(
                                following: following,
                                onTap: () {
                                  HapticFeedback.mediumImpact();
                                  LibraryStore.instance.toggleFollow(name, img);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),

                // ───────── Body: independent lazy sliver children ─────────
                SliverList(
                  delegate: SliverChildListDelegate([
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 28),
                        child: _Skeleton(),
                      )
                    else ...[
                      if (songs.isEmpty &&
                          featuredRelease == null &&
                          musicVideos.isEmpty &&
                          featuredPlaylists.isEmpty &&
                          related.isEmpty &&
                          bio.text.isEmpty &&
                          _statValue.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(
                            child: Text(
                              'No artist content available.',
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        ),
                      if (featuredRelease != null) ...[
                        _LatestRelease(
                          release: featuredRelease,
                          subtitle: featuredRelease.year.isNotEmpty
                              ? '${featuredRelease.type} · ${featuredRelease.year}'
                              : featuredRelease.type,
                          onTap: () => _openAlbum(featuredRelease),
                        ),
                      ],

                      if (stackSongs.isNotEmpty) ...[
                        _SecHeader(
                          'Top Songs',
                          onSeeAll: () => _showAllSongs(songs, name),
                        ),
                        _TopSongsStack(
                          songs: stackSongs,
                          curId: curTrack?.id,
                          isPlaying: player.isPlaying,
                          onPlay: (i) => _play(songs, i),
                        ),
                      ],

                      if (albums.isNotEmpty) ...[
                        _SecHeader(
                          'Albums',
                          onSeeAll: () => _showAllSection(
                            title: 'Albums',
                            subtitle:
                                '$name · ${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
                            entries: [
                              for (final a in albums)
                                _ArtistSheetEntry(
                                  title: MediaNormalizer.cleanAlbumTitle(
                                    a.title,
                                  ),
                                  subtitle: a.year.isNotEmpty
                                      ? a.year
                                      : 'Album',
                                  coverUrl: a.cover,
                                  onTap: () => _openAlbum(a),
                                ),
                            ],
                          ),
                        ),
                        _Shelf(
                          key: const PageStorageKey('artist-albums'),
                          count: albums.length,
                          builder: (i) => _Cover(
                            url: albums[i].cover,
                            title: MediaNormalizer.cleanAlbumTitle(
                              albums[i].title,
                            ),
                            subtitle: albums[i].year.isNotEmpty
                                ? albums[i].year
                                : 'Album',
                            onTap: () => _openAlbum(albums[i]),
                          ),
                        ),
                      ],

                      if (singles.isNotEmpty) ...[
                        _SecHeader(
                          'Singles & EPs',
                          onSeeAll: () => _showAllSection(
                            title: 'Singles & EPs',
                            subtitle:
                                '$name · ${singles.length} ${singles.length == 1 ? 'release' : 'releases'}',
                            entries: [
                              for (final s in singles)
                                _ArtistSheetEntry(
                                  title: MediaNormalizer.cleanCompactTitle(
                                    s.title,
                                  ),
                                  subtitle: s.year.isNotEmpty
                                      ? '${s.type} · ${s.year}'
                                      : (s.tracks.length == 1
                                            ? 'Single'
                                            : 'EP'),
                                  coverUrl: s.cover,
                                  onTap: () => _openAlbum(s),
                                ),
                            ],
                          ),
                        ),
                        _Shelf(
                          key: const PageStorageKey('artist-singles'),
                          count: singles.length,
                          builder: (i) => _Cover(
                            url: singles[i].cover,
                            title: MediaNormalizer.cleanCompactTitle(
                              singles[i].title,
                            ),
                            subtitle: singles[i].year.isNotEmpty
                                ? '${singles[i].type} · ${singles[i].year}'
                                : (singles[i].tracks.length == 1
                                      ? 'Single'
                                      : 'EP'),
                            onTap: () => _openAlbum(singles[i]),
                          ),
                        ),
                      ],

                      if (musicVideos.isNotEmpty) ...[
                        _SecHeader(
                          'Music Videos',
                          onSeeAll: musicVideos.length > 2
                              ? () => _showAllSection(
                                  title: 'Music Videos',
                                  subtitle:
                                      '$name · ${musicVideos.length} ${musicVideos.length == 1 ? 'video' : 'videos'}',
                                  entries: [
                                    for (
                                      var idx = 0;
                                      idx < videoTracks.length;
                                      idx++
                                    )
                                      _ArtistSheetEntry(
                                        title: MediaNormalizer.cleanVideoTitle(
                                          videoTracks[idx].title,
                                          knownArtists: videoTracks[idx].artist,
                                        ),
                                        subtitle: resolveVideoYear(
                                          videoTracks[idx],
                                        ),
                                        coverUrl: videoTracks[idx].coverUrl,
                                        isVideo: true,
                                        onTap: () => _play(videoTracks, idx),
                                      ),
                                  ],
                                )
                              : null,
                        ),
                        _VideoShelf(
                          key: const PageStorageKey('artist-videos'),
                          count: videoTracks.length,
                          builder: (i) => _VideoCard(
                            track: videoTracks[i],
                            fallbackYear: resolveVideoYear(videoTracks[i]),
                            onTap: () => _play(videoTracks, i),
                          ),
                        ),
                      ],

                      if (featuredPlaylists.isNotEmpty) ...[
                        _SecHeader(
                          'Featured On',
                          onSeeAll: () => _showAllSection(
                            title: 'Featured On',
                            subtitle: 'Playlists featuring $name',
                            entries: [
                              for (final p in featuredPlaylists)
                                _ArtistSheetEntry(
                                  title: p.title,
                                  subtitle: p.subtitle ?? 'Playlist',
                                  coverUrl: p.coverUrl,
                                  onTap: () => Navigator.push(
                                    context,
                                    ZenPageRoute(
                                      builder: (_) => AlbumScreen(
                                        albumTitle: p.title,
                                        artistName: name,
                                        coverUrl: p.coverUrl,
                                        browseId: p.browseId,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _Shelf(
                          key: const PageStorageKey('artist-featuredPlaylists'),
                          count: featuredPlaylists.length,
                          builder: (i) => _Cover(
                            url: featuredPlaylists[i].coverUrl,
                            title: featuredPlaylists[i].title,
                            subtitle:
                                featuredPlaylists[i].subtitle ?? 'Playlist',
                            onTap: () => Navigator.push(
                              context,
                              ZenPageRoute(
                                builder: (_) => AlbumScreen(
                                  albumTitle: featuredPlaylists[i].title,
                                  artistName: name,
                                  coverUrl: featuredPlaylists[i].coverUrl,
                                  browseId: featuredPlaylists[i].browseId,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],

                      if (related.isNotEmpty) ...[
                        _SecHeader(
                          'Similar Artists',
                          onSeeAll: () => _showAllSection(
                            title: 'Similar Artists',
                            subtitle: 'Similar to $name',
                            entries: [
                              for (final r in related)
                                _ArtistSheetEntry(
                                  title: r.name,
                                  subtitle: 'Artist',
                                  coverUrl: r.imageUrl,
                                  circular: true,
                                  onTap: () => Navigator.push(
                                    context,
                                    ZenPageRoute(
                                      builder: (_) => ArtistScreen(
                                        artistName: r.name,
                                        browseId:
                                            (r.browseId != null &&
                                                r.browseId!.isNotEmpty)
                                            ? r.browseId
                                            : null,
                                        imageUrl: r.imageUrl.isNotEmpty
                                            ? r.imageUrl
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _Shelf(
                          key: const PageStorageKey('artist-related'),
                          count: related.length,
                          builder: (i) => _Cover(
                            url: related[i].imageUrl,
                            title: related[i].name,
                            subtitle: 'Artist',
                            circular: true,
                            onTap: () => Navigator.push(
                              context,
                              ZenPageRoute(
                                builder: (_) => ArtistScreen(
                                  artistName: related[i].name,
                                  browseId:
                                      (related[i].browseId != null &&
                                          related[i].browseId!.isNotEmpty)
                                      ? related[i].browseId
                                      : null,
                                  imageUrl: related[i].imageUrl.isNotEmpty
                                      ? related[i].imageUrl
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],

                      if (bio.text.isNotEmpty || _statValue.isNotEmpty) ...[
                        const _SecHeader('About'),
                        _AboutCard(
                          imageUrl: bannerImg.isNotEmpty
                              ? bannerImg
                              : (img.isNotEmpty ? img : ''),
                          statValue: _statValue,
                          statLabel: _statLabel,
                          bio: bio,
                        ),
                      ],
                    ],
                    SizedBox(
                      height: 180 + MediaQuery.paddingOf(context).bottom,
                    ),
                  ]),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DynamicIslandHeader(
              title: name,
              showBack: true,
              scrollController: _sc,
              revealOffset: heroSpace - 40,
              height: 36,
              scrollBackdropTint: Color.lerp(_tint, const Color(0xFF101014), .15),
              showProfile: false,
              onBack: () => Navigator.pop(context),
              trailingWidth: 79,
              trailing: MediaHeaderActions(scroll: _sc, revealOffset: heroSpace - 40,
                onShare: () => SharePlus.instance.share(ShareParams(text: '$name on Zenify\nhttps://zenify.app/artist/${Uri.encodeComponent(name)}')),
                onMore: () => _menu(name, songs, img)),
            ),
          ),
        ],
      ),
    );
  }

  /* ------------------------- hero layers ------------------------- */

  /// Fixed artist-derived surface: darkens with scroll without a black seam.
  Widget _backdrop(Color base, double heroH) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _sc,
      builder: (_, _) {
        final progress = (_offset / math.max(1.0, heroH))
            .clamp(0.0, 1.0)
            .toDouble();
        final top = Color.lerp(base, const Color(0xFF101014), progress * .12)!;
        final bottom = Color.lerp(
          base,
          const Color(0xFF101014),
          .24 + progress * .18,
        )!;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [top, Color.lerp(top, bottom, .42)!, bottom],
              stops: const [0, .53, 1],
            ),
          ),
        );
      },
    ),
  );

  /// Full-bleed image: slow drift + tilt parallax, liquid edge into the tint.
  Widget _fullArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH,
  ) {
    final quickPreviewUrl =
        (widget.imageUrl != null &&
            widget.imageUrl!.isNotEmpty &&
            widget.imageUrl != banner)
        ? widget.imageUrl!
        : ((avatar.isNotEmpty && avatar != banner) ? avatar : '');

    final Widget imageWidget;
    if (banner.isEmpty) {
      imageWidget = quickPreviewUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: quickPreviewUrl,
              fit: BoxFit.cover,
              width: double.infinity,
              height: heroImgH,
              alignment: Alignment.topCenter,
              fadeInDuration: Duration.zero,
              placeholder: (c, u) => ColoredBox(color: base),
              errorWidget: (c, u, e) => ColoredBox(color: base),
            )
          : ColoredBox(color: base);
    } else {
      imageWidget = Stack(
        fit: StackFit.expand,
        children: [
          if (quickPreviewUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: quickPreviewUrl,
              fit: BoxFit.cover,
              width: double.infinity,
              height: heroImgH,
              alignment: Alignment.topCenter,
              fadeInDuration: Duration.zero,
              placeholder: (c, u) => ColoredBox(color: base),
              errorWidget: (c, u, e) => ColoredBox(color: base),
            ),
          CachedNetworkImage(
            imageUrl: banner,
            fit: BoxFit.cover,
            width: double.infinity,
            height: heroImgH,
            alignment: Alignment.topCenter,
            useOldImageOnUrlChange: true,
            fadeInDuration: const Duration(milliseconds: 180),
            placeholder: (c, u) => quickPreviewUrl.isNotEmpty
                ? const SizedBox.shrink()
                : ColoredBox(color: base),
            errorWidget: (c, u, e) => banner != avatar && avatar.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: avatar,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: heroImgH,
                    alignment: Alignment.topCenter,
                    errorWidget: (_, _, _) => ColoredBox(color: base),
                  )
                : (quickPreviewUrl.isNotEmpty
                      ? const SizedBox.shrink()
                      : ColoredBox(color: base)),
          ),
        ],
      );
    }

    final media = RepaintBoundary(
      child: Transform.scale(
        scaleX: 1.0, // strictly 1.0: zero horizontal zoom or side-crop
        scaleY: 1.0, // strictly 1.0: zero top/bottom cut
        alignment: Alignment.center,
        child: imageWidget,
      ),
    );

    return SizedBox(
      height: heroH,
      width: double.infinity,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0, .73, 1],
        ).createShader(bounds),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: -5,
              left: -5,
              right: -5,
              height: heroImgH + 10,
              child: media,
            ),
            // status-bar scrim
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 80,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 1.0],
                  ),
                ),
              ),
            ),
            // Tint the lower portrait; the mask dissolves it into the page surface.
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: footerH + 44.0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      base.withValues(alpha: 0.30),
                      base.withValues(alpha: 0.62),
                      base.withValues(alpha: 0.90),
                      base,
                    ],
                    stops: const [0.0, 0.26, 0.54, 0.80, 1.0],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Scrolling gradually blurs the image, pushes it back (parallax + soft
  /// zoom) and dissolves it into the backdrop. Pulling down stretches it.
  Widget _heroArt(
    Color base,
    double heroH,
    double heroImgH,
    String banner,
    String avatar,
    double footerH,
  ) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: heroH,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _sc,
          child: RepaintBoundary(
            child: _fullArt(base, heroH, heroImgH, banner, avatar, footerH),
          ),
          builder: (_, child) {
            final o = _offset;
            final p = (o / (heroImgH * 0.94)).clamp(0.0, 1.0).toDouble();
            if (p >= 1) return const SizedBox.shrink();
            final e = Curves.easeOutCubic.transform(p);
            final sigma = _reduceMotion ? 0.0 : e * 23;
            final over = o < 0 ? -o : 0.0;
            final scale =
                1.0 +
                (_reduceMotion
                    ? 0.0
                    : (over / (heroImgH * 1.8)).clamp(0.0, .22).toDouble());

            Widget w = child!;
            if (sigma > 0.4) {
              w = ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: sigma,
                  sigmaY: sigma,
                  tileMode: TileMode.clamp,
                ),
                child: w,
              );
            }
            w = Transform.scale(
              scale: scale,
              alignment: Alignment.topCenter,
              child: w,
            );
            w = Transform.translate(
              offset: Offset(0, o > 0 ? -o * 0.55 : 0),
              child: w,
            );

            final fade = ((p - .16) / .84).clamp(0.0, 1.0).toDouble();
            return Opacity(opacity: 1 - Curves.easeInOut.transform(fade), child: w);
          },
        ),
      ),
    );
  }
}

/// Nested pages keep the original AppShell and Dynamic Island.
class _ArtistSectionPage extends StatefulWidget {
  const _ArtistSectionPage({required this.title, required this.slivers});
  final String title;
  final List<Widget> slivers;
  @override
  State<_ArtistSectionPage> createState() => _ArtistSectionPageState();
}
class _ArtistSectionPageState extends State<_ArtistSectionPage> {
  final _scroll = ScrollController();
  @override
  void dispose() { _scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.black,
    body: Stack(children: [
      CustomScrollView(controller: _scroll,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top + 56)),
          ...widget.slivers,
          SliverToBoxAdapter(child: SizedBox(height: 180 + MediaQuery.paddingOf(context).bottom)),
        ]),
      Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
        title: widget.title, showBack: true, showProfile: false, height: 36,
        alwaysShowTitle: true, scrollController: _scroll, onBack: () => Navigator.maybePop(context))),
    ]),
  );
}

class _ArtistInfoPage extends StatefulWidget {
  const _ArtistInfoPage({required this.name, required this.image, required this.bio,
    required this.tint, required this.statValue, required this.statLabel});
  final String name, image, statValue, statLabel;
  final _ParsedBio bio;
  final Color tint;
  @override
  State<_ArtistInfoPage> createState() => _ArtistInfoPageState();
}
class _ArtistInfoPageState extends State<_ArtistInfoPage> {
  final _scroll = ScrollController();
  @override
  void dispose() { _scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final hero = math.min(w * .94, MediaQuery.sizeOf(context).height * .5);
    return Scaffold(backgroundColor: widget.tint, body: Stack(children: [
      if (widget.image.isNotEmpty)
        Positioned(top: 0, left: 0, right: 0, height: hero + 24,
          child: AnimatedBuilder(animation: _scroll,
            child: Stack(fit: StackFit.expand, children: [
              CachedNetworkImage(imageUrl: widget.image, fit: BoxFit.cover, alignment: Alignment.topCenter,
                errorWidget: (_, __, ___) => ColoredBox(color: widget.tint)),
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
                end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.transparent, widget.tint], stops: const [0, .48, 1]))),
            ]),
            builder: (_, child) {
              final offset = _scroll.hasClients ? _scroll.offset : 0.0;
              final p = (offset / hero).clamp(0.0, 1.0).toDouble();
              if (p >= .999) return const SizedBox.shrink();
              final blur = MediaQuery.disableAnimationsOf(context) ? 0.0 : Curves.easeOutCubic.transform(p) * 20;
              return ClipRect(child: Opacity(opacity: 1 - p,
                child: Transform.translate(offset: Offset(0, -offset.clamp(0.0, hero).toDouble() * .48),
                  child: blur < .5 ? child! : ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: child))));
            },
          )),
      CustomScrollView(controller: _scroll,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: widget.image.isEmpty ? MediaQuery.paddingOf(context).top + 64 : hero - 14)),
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 20), sliver: SliverList.list(children: [
            Text(widget.name, style: const TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w700, letterSpacing: -.7)),
            if (widget.statValue.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(widget.statLabel, style: const TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 3),
              Text(widget.statValue, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500)),
            ],
            if (widget.bio.text.isNotEmpty) ...[
              const SizedBox(height: 28),
              const Text('About', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              SelectableText(widget.bio.text, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.42)),
            ],
            if (widget.bio.links.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final link in widget.bio.links) _LinkChip(link: link)]),
            ],
            SizedBox(height: 180 + MediaQuery.paddingOf(context).bottom),
          ])),
        ]),
      Positioned(top: 0, left: 0, right: 0, child: DynamicIslandHeader(
        title: widget.name, showBack: true, showProfile: false, height: 36,
        scrollController: _scroll, revealOffset: hero - 40, scrollBackdropTint: widget.tint,
        onBack: () => Navigator.maybePop(context))),
    ]));
  }
}

```

## `mobile/lib/views/library/library_screen.dart`

```dart
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoIcons,
        CupertinoPageRoute,
        CupertinoSearchTextField,
        CupertinoSliverRefreshControl,
        CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/datasources/catalog_datasource.dart';
import '../../design_system/tokens/app_typography.dart';
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/equalizer_bars.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../features/story_sharing/story_sharing.dart';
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
import '../details/artist_screen.dart';

/* ═══════════════════════════════════════════════════════════════════
 *  Tokens (Apple Music look: pure black, rose accent, hairlines)
 * ═══════════════════════════════════════════════════════════════════ */
const _rose = Color(0xFFFA2D48);
const _fill = Color(0x1FFFFFFF); // white 12%
const _hair = Color(0x26FFFFFF); // separators
const _sub = Color(0x99EBEBF5); // secondary label
const _tile = Color(0xFFEFEFF1); // light tile (liked cover)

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

SliverGridDelegateWithFixedCrossAxisCount _gridDelegate(BuildContext context) {
  return const SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    crossAxisSpacing: 16,
    mainAxisSpacing: 16,
    childAspectRatio: 0.70,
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
  downloaded('Downloaded', CupertinoIcons.arrow_down_circle_fill);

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

Future<String?> _promptName(
  BuildContext c, {
  required String title,
  String initial = '',
  required String confirm,
}) => ZenDropdown.showInputSheet(
  context: c,
  title: title,
  initialValue: initial,
  hintText: 'Playlist Name',
  confirmLabel: confirm,
);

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

Future<UserPlaylist?> _createPlaylist(BuildContext c, {Track? first}) async {
  final n = await _promptName(c, title: 'New Playlist', confirm: 'Create');
  if (n == null || n.isEmpty || !c.mounted) return null;
  final store = LibraryStore.instance;
  final p = store.createPlaylist(n, first: first);
  HapticFeedback.mediumImpact();
  _push(c, _PlaylistPage(p));
  return p;
}

Future<void> _importPlaylist(
  BuildContext c, {
  UserPlaylist? targetPlaylist,
}) async {
  HapticFeedback.lightImpact();
  final imported = await DockVisibility.runModal<UserPlaylist?>(
    () => showModalBottomSheet<UserPlaylist>(
      context: c,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      isScrollControlled: true,
      enableDrag: true,
      builder: (ctx) =>
          _ImportLinkBottomSheetContent(targetPlaylist: targetPlaylist),
    ),
  );
  if (imported != null && c.mounted) {
    _push(c, _PlaylistPage(imported));
  }
}

class _ImportLinkBottomSheetContent extends StatefulWidget {
  const _ImportLinkBottomSheetContent({this.targetPlaylist});
  final UserPlaylist? targetPlaylist;

  @override
  State<_ImportLinkBottomSheetContent> createState() =>
      _ImportLinkBottomSheetContentState();
}

class _ImportLinkBottomSheetContentState
    extends State<_ImportLinkBottomSheetContent> {
  final TextEditingController _ctrl = TextEditingController();
  bool _loading = false;
  String? _statusText;
  String? _error;
  String? _clipboardCandidate;
  String _targetMode = 'new';
  String? _selectedExistingId;

  @override
  void initState() {
    super.initState();
    if (widget.targetPlaylist != null) {
      _targetMode = 'existing';
      _selectedExistingId = widget.targetPlaylist!.id;
    } else {
      final playlists = LibraryStore.instance.playlists;
      if (playlists.isNotEmpty) {
        _selectedExistingId = playlists.first.id;
      }
    }
    _checkClipboard();
  }

  Future<void> _checkClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.contains('youtube.com') ||
          text.contains('youtu.be') ||
          text.contains('spotify.com') ||
          text.contains('jiosaavn.com') ||
          text.contains('apple.com') ||
          text.startsWith('PL') ||
          text.startsWith('OLAK') ||
          text.startsWith('MPREb_')) {
        if (mounted) {
          setState(() => _clipboardCandidate = text);
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      setState(
        () => _error =
            'Please paste a valid YouTube, Spotify, Apple Music, or JioSaavn link.',
      );
      return;
    }

    setState(() {
      _loading = true;
      _statusText = 'Fetching playlist & tracks…';
      _error = null;
    });

    try {
      final result = await YouTubeLinkImporter.instance.resolve(text);
      if (!mounted) return;

      if (result == null || result.tracks.isEmpty) {
        setState(() {
          _loading = false;
          _statusText = null;
          _error =
              'Could not fetch tracks. Ensure the link is public or unlisted.';
        });
        return;
      }

      final store = LibraryStore.instance;
      UserPlaylist? targetP;
      if (_targetMode == 'existing' && _selectedExistingId != null) {
        store.addTracksToPlaylist(_selectedExistingId!, result.tracks);
        targetP = store.playlistById(_selectedExistingId!);
      } else {
        targetP = store.importPlaylist(result.title, result.tracks);
      }

      HapticFeedback.mediumImpact();
      IslandNotifier.instance.show(
        IslandNotification(
          id: 'imported_${DateTime.now().millisecondsSinceEpoch}',
          title: 'Imported ${result.tracks.length} Songs',
          body: result.title,
          leading: const Icon(
            CupertinoIcons.checkmark_alt_circle_fill,
            color: Color(0xFFE11D48),
            size: 18,
          ),
        ),
      );

      Navigator.of(context, rootNavigator: true).pop(targetP);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _statusText = null;
          _error = 'Error resolving link: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    final playlists = store.playlists;
    final mq = MediaQuery.of(context);
    final isTargetLocked = widget.targetPlaylist != null;

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: AppleGlass(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        blur: 32,
        tint: const Color(0xF0121214),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(
                200.0,
                mq.size.height - mq.viewInsets.bottom - mq.padding.top - 24,
              ),
            ),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                math.max(18, mq.padding.bottom + 10),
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
                        color: _rose.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        CupertinoIcons.link,
                        color: _rose,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isTargetLocked
                                ? 'Add Link to ${widget.targetPlaylist!.name}'
                                : 'Import Playlist from Link',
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
                          const SizedBox(height: 2),
                          const Text(
                            'YouTube Music, Spotify, Apple Music, or JioSaavn',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFA1A1A6),
                            ),
                          ),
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
                if (_clipboardCandidate != null && _ctrl.text.isEmpty) ...[
                  const SizedBox(height: 12),
                  PressableScale(
                    scale: 0.98,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _ctrl.text = _clipboardCandidate!;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _rose.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _rose.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            CupertinoIcons.doc_on_clipboard,
                            color: _rose,
                            size: 15,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Paste from clipboard: ${_clipboardCandidate!}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _rose,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                CupertinoTextField(
                  controller: _ctrl,
                  autofocus: true,
                  placeholder: 'https://music.youtube.com/playlist?list=…',
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  style: const TextStyle(
                    fontFamily: 'SF Pro',
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  placeholderStyle: TextStyle(
                    fontFamily: 'SF Pro',
                    color: Colors.white.withValues(alpha: 0.35),
                    fontSize: 14,
                  ),
                  cursorColor: _rose,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E22),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  suffix: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _ctrl,
                    builder: (_, val, _) {
                      if (val.text.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: PressableScale(
                            onTap: () async {
                              final d = await Clipboard.getData(
                                Clipboard.kTextPlain,
                              );
                              if (d?.text != null &&
                                  d!.text!.trim().isNotEmpty) {
                                setState(() => _ctrl.text = d.text!.trim());
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Paste',
                                style: TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: Colors.white54,
                          ),
                          onPressed: () => setState(() => _ctrl.clear()),
                        ),
                      );
                    },
                  ),
                ),
                if (!isTargetLocked && playlists.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: PressableScale(
                          onTap: () => setState(() => _targetMode = 'new'),
                          child: Container(
                            height: 38,
                            decoration: BoxDecoration(
                              color: _targetMode == 'new'
                                  ? _rose.withValues(alpha: 0.22)
                                  : const Color(0xFF1E1E22),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _targetMode == 'new'
                                    ? _rose.withValues(alpha: 0.6)
                                    : Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'New Playlist',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _targetMode == 'new'
                                    ? _rose
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: PressableScale(
                          onTap: () => setState(() => _targetMode = 'existing'),
                          child: Container(
                            height: 38,
                            decoration: BoxDecoration(
                              color: _targetMode == 'existing'
                                  ? _rose.withValues(alpha: 0.22)
                                  : const Color(0xFF1E1E22),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _targetMode == 'existing'
                                    ? _rose.withValues(alpha: 0.6)
                                    : Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'Existing Playlist',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _targetMode == 'existing'
                                    ? _rose
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_targetMode == 'existing') ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E22),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedExistingId,
                          isExpanded: true,
                          dropdownColor: const Color(0xFF1E1E22),
                          style: const TextStyle(
                            fontFamily: 'SF Pro',
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                          items: playlists
                              .map(
                                (p) => DropdownMenuItem<String>(
                                  value: p.id,
                                  child: Text(
                                    '${p.name} (${store.playlistTracks(p).length} songs)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            if (id != null) {
                              setState(() => _selectedExistingId = id);
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFF453A),
                    ),
                  ),
                ],
                if (_statusText != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const CupertinoActivityIndicator(radius: 7, color: _rose),
                      const SizedBox(width: 8),
                      Text(
                        _statusText!,
                        style: const TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: _rose,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: PressableScale(
                        onTap: () =>
                            Navigator.of(context, rootNavigator: true).pop(),
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E1E22),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'Cancel',
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              color: Colors.white,
                              fontSize: 15,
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
                          final canSubmit =
                              val.text.trim().isNotEmpty && !_loading;
                          return PressableScale(
                            scale: 0.96,
                            onTap: canSubmit ? _submit : null,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFF18181B),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: canSubmit
                                      ? _rose.withValues(alpha: 0.5)
                                      : Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_loading) ...[
                                    const CupertinoActivityIndicator(
                                      color: _rose,
                                      radius: 8,
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Text(
                                    _loading ? 'IMPORTING…' : 'FETCH & IMPORT',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.2,
                                      color: canSubmit ? _rose : Colors.white38,
                                    ),
                                  ),
                                ],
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

/// Long-press / ellipsis menu for any song.
Future<void> _trackActions(BuildContext c, Track t) =>
    ZenDropdown.showTrackMenu(context: c, track: t);

Future<void> _playlistMenu(
  BuildContext c,
  UserPlaylist p, {
  bool inDetail = false,
}) async {
  HapticFeedback.mediumImpact();
  final store = LibraryStore.instance;
  final tracks = store.playlistTracks(p);
  final firstCover = tracks.isNotEmpty ? tracks.first.coverUrl : null;
  await ZenDropdown.show<void>(
    context: c,
    title: p.name,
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
              title: 'Remove Playlist from Downloads',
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
              subtitle:
                  '${tracks.length} songs · Under ~${(tracks.length * 3.8).toStringAsFixed(0)} MB',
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
        title: 'Add to Story',
        icon: CupertinoIcons.sparkles,
        onTap: () {
          final distinctCovers = tracks
              .map((t) => t.coverUrl)
              .where((u) => u.isNotEmpty)
              .toSet()
              .toList();
          Navigator.of(c, rootNavigator: true).push(
            CupertinoPageRoute(
              builder: (_) => StoryPreviewScreen(
                content: PlaylistStoryContent(
                  playlistTitle: p.name,
                  covers: distinctCovers,
                  owner: 'Your Playlist',
                  tracks: tracks,
                ),
              ),
            ),
          );
        },
      ),
      ZenDropdownItem(
        title: 'Rename',
        icon: CupertinoIcons.pencil,
        onTap: () async {
          if (!c.mounted) return;
          final n = await _promptName(
            c,
            title: 'Rename Playlist',
            initial: p.name,
            confirm: 'Save',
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
  required List<Widget> slivers,
}) => _LibraryPageShell(
  title: title,
  previous: previous,
  trailing: trailing,
  root: root,
  revealOffset: revealOffset,
  headerActions: headerActions,
  onOpenProfile: onOpenProfile,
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
    required this.slivers,
  });

  final String title;
  final String? previous;
  final Widget? trailing;
  final bool root;
  final double revealOffset;
  final Widget Function(ScrollController)? headerActions;
  final VoidCallback? onOpenProfile;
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
          return Stack(
            children: [
              CustomScrollView(
                controller: _sc,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: top + 56)),
                  ...widget.slivers,
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 180 + MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
                ],
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: DynamicIslandHeader(
                  title: widget.title,
                  showBack: !widget.root,
                  isDockPage: widget.root,
                  scrollController: _sc,
                  revealOffset: widget.revealOffset,
                  onBack: () => Navigator.maybePop(context),
                  showProfile: widget.root,
                  onProfileTap: widget.onOpenProfile,
                  trailing: widget.headerActions?.call(_sc) ?? widget.trailing,
                  trailingWidth: widget.headerActions == null ? null : 79,
                  height: widget.headerActions == null ? 46 : 36,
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
  });
  final String title, sub;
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
  @override
  void initState() {
    super.initState();
    LibraryStore.instance.ensureLoaded();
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
    }
  }

  List<_Item> _recent(LibraryStore s) {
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
      for (final art in s.followedArtists)
        _Item(
          title: art.name,
          sub: 'Artist',
          cover: _Avatar(art.cover, 160),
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
          return const ColoredBox(
            color: Colors.black,
            child: Center(
              child: CupertinoActivityIndicator(radius: 14, color: _rose),
            ),
          );
        }
        final items = _recent(store);
        final w = (MediaQuery.sizeOf(context).width - 40 - 16) / 2;

        return _page(
          title: 'Library',
          root: true,
          onOpenProfile: widget.onOpenProfile,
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
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  children: [
                    for (final c in _Cat.values)
                      _CategoryRow(cat: c, onTap: () => _open(c)),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 30, 20, 14),
                child: Text(
                  'Recently Added',
                  style: _t(22, w: FontWeight.w700, ls: -0.3),
                ),
              ),
            ),
            if (items.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 18,
                    crossAxisSpacing: 16,
                    mainAxisExtent: w + 64,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => _Tile(item: items[i], index: i),
                    childCount: items.length,
                  ),
                ),
              )
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
                  child: Text(
                    'Playlists, albums, and artists you add to your library will appear here.',
                    style: _t(14, c: _sub),
                  ),
                ),
              ),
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

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.985,
    onTap: onTap,
    child: Container(
      color: Colors.transparent,
      padding: const EdgeInsets.only(left: 20),
      child: Row(
        children: [
          SizedBox(width: 30, child: Icon(cat.icon, color: _rose, size: 22)),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 44,
              alignment: Alignment.centerLeft,
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _hair, width: 0.5)),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(cat.label, style: _t(17))),
                  const Padding(
                    padding: EdgeInsets.only(right: 16),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0x4DEBEBF5),
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.item, required this.index});
  final _Item item;
  final int index;

  @override
  Widget build(BuildContext context) => _SpringAppear(
    index: index,
    child: PressableScale(
      onTap: item.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: item.onLong,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(aspectRatio: 1, child: _Frame(child: item.cover)),
            const SizedBox(height: 8),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(13, w: FontWeight.w500),
            ),
            Text(
              item.sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(12, c: _sub),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.97,
    onTap: onTap,
    child: Container(
      height: 44,
      decoration: BoxDecoration(
        color: _fill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _hair, width: 0.5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 17, color: _rose),
          const SizedBox(width: 8),
          Text(
            label,
            style: _t(14, w: FontWeight.w600, c: accent ? _rose : Colors.white),
          ),
        ],
      ),
    ),
  );
}

/* ═══════════════════════════════════════════════════════════════════
 *  PLAYLISTS
 * ═══════════════════════════════════════════════════════════════════ */
class _PlaylistsPage extends StatelessWidget {
  const _PlaylistsPage();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LibraryStore.instance,
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final lists = s.playlists.toList();
      return _page(
        title: 'Playlists',
        previous: 'Library',
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
              child: Row(
                children: [
                  Expanded(
                    child: _ActionPill(
                      icon: Icons.add_rounded,
                      label: 'New Playlist',
                      accent: true,
                      onTap: () => _createPlaylist(ctx),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionPill(
                      icon: CupertinoIcons.link,
                      label: 'Import Link',
                      onTap: () => _importPlaylist(ctx),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (lists.isEmpty)
            SliverToBoxAdapter(
              child: _Empty(
                icon: Icons.queue_music_rounded,
                title: 'No Playlists Yet',
                message:
                    'Create playlists for workouts, road trips, or favorite vibes.',
                action: PressableScale(
                  scale: 0.95,
                  onTap: () => _createPlaylist(ctx),
                  child: Container(
                    margin: const EdgeInsets.only(top: 6),
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    decoration: BoxDecoration(
                      color: _rose,
                      borderRadius: BorderRadius.circular(21),
                      boxShadow: [
                        BoxShadow(
                          color: _rose.withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.add_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Create Playlist',
                          style: _t(14, w: FontWeight.w700, c: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid(
                gridDelegate: _gridDelegate(ctx),
                delegate: SliverChildBuilderDelegate((c, i) {
                  final p = lists[i];
                  return _Tile(
                    index: i,
                    item: _Item(
                      title: p.name,
                      sub: _n(p.trackIds.length, 'song', 'songs'),
                      cover: _Collage(
                        s
                            .playlistTracks(p)
                            .take(4)
                            .map((t) => t.coverUrl)
                            .toList(),
                        radius: 0,
                      ),
                      onTap: () => _push(c, _PlaylistPage(p)),
                      onLong: () => _playlistMenu(c, p),
                    ),
                  );
                }, childCount: lists.length),
              ),
            ),
        ],
      );
    },
  );
}

class _PlaylistPage extends StatelessWidget {
  const _PlaylistPage(this.initial);
  final UserPlaylist initial;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      LibraryStore.instance,
      CatalogDataSource.tracksNotifier,
    ]),
    builder: (ctx, _) {
      final s = LibraryStore.instance;
      final p = s.playlistById(initial.id);
      if (p == null) return const ColoredBox(color: Colors.black);
      final tracks = s.playlistTracks(p);

      return _page(
        title: p.name,
        previous: 'Playlists',
        trailing: _CircleBtn(
          Icons.more_vert_rounded,
          () => _playlistMenu(ctx, p, inDetail: true),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Column(
                children: [
                  Center(
                    child: SizedBox(
                      width: 220,
                      height: 220,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 24,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: _Frame(
                          radius: 12,
                          child: _Collage(
                            tracks.take(4).map((t) => t.coverUrl).toList(),
                            radius: 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _n(tracks.length, 'song', 'songs'),
                    style: _t(14, c: _sub),
                  ),
                  const SizedBox(height: 16),
                  if (tracks.isNotEmpty) ...[
                    _PlayShuffle(
                      onPlay: () => _play(ctx, tracks, 0),
                      onShuffle: () => _shuffle(ctx, tracks),
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    child: PressableScale(
                      scale: 0.98,
                      onTap: () => _push(ctx, _AddSongsPage(p), modal: true),
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: _fill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _hair),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: _rose.withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.search_rounded,
                                color: _rose,
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Search Songs',
                                style: _t(
                                  13,
                                  w: FontWeight.w600,
                                  c: Colors.white,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PressableScale(
                      scale: 0.98,
                      onTap: () => _importPlaylist(ctx, targetPlaylist: p),
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: _fill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _hair),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: _rose.withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                CupertinoIcons.link,
                                color: _rose,
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Add from Link',
                                style: _t(13, w: FontWeight.w600, c: _rose),
                                overflow: TextOverflow.ellipsis,
                              ),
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
          if (tracks.isEmpty)
            SliverToBoxAdapter(
              child: _Empty(
                icon: Icons.music_note_rounded,
                title: 'Empty Playlist',
                message:
                    'Search songs online or pick from your library to add to this playlist.',
                action: PressableScale(
                  scale: 0.95,
                  onTap: () => _push(ctx, _AddSongsPage(p), modal: true),
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    decoration: BoxDecoration(
                      color: _rose,
                      borderRadius: BorderRadius.circular(21),
                      boxShadow: [
                        BoxShadow(
                          color: _rose.withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.search_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Search & Add Songs',
                          style: _t(14, w: FontWeight.w700, c: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((c, i) {
                final t = tracks[i];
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
                    onTap: () => _play(c, tracks, i),
                    onLong: () => _trackActions(c, t),
                    trailing: _MoreBtn(() => _trackActions(c, t)),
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

  @override
  void initState() {
    super.initState();
    LibraryStore.instance.ensureLoaded();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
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
      () => _searchOnline(query),
    );
  }

  Future<void> _searchOnline(String query) async {
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
    });

    try {
      final results = await InnerTubeService.instance.search(query);
      if (!mounted || _q.text.trim() != query) return;

      final store = LibraryStore.instance;
      for (final t in results) {
        store.registerTrack(t);
      }

      setState(() {
        _onlineResults = results;
        _searching = false;
      });
    } catch (_) {
      if (mounted && _q.text.trim() == query) {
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
        SliverToBoxAdapter(
          child: _Search(
            controller: _q,
            hint: 'Search songs online (song, artist)…',
            onChanged: _onSearchChanged,
          ),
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
        slivers: [
          SliverToBoxAdapter(
            child: _Search(
              controller: _q,
              hint: 'Find in Artists',
              onChanged: (_) => setState(() {}),
            ),
          ),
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
    leading: _Avatar(cover, 56),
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
        slivers: [
          SliverToBoxAdapter(
            child: _Search(
              controller: _q,
              hint: 'Find in Albums',
              onChanged: (_) => setState(() {}),
            ),
          ),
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
              padding: const EdgeInsets.symmetric(horizontal: 20),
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
            child: _Frame(child: _Cover(cover, radius: 0)),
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
    if (showControls) SliverToBoxAdapter(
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
                        Icons.unfold_more_rounded,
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
              trailing: _MoreBtn(() => _trackActions(ctx, t)),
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
  final _q = TextEditingController();
  _Sort _sort = _Sort.recent;
  int _tabIndex = 0;
  bool _searching = false;
  @override
  void dispose() { _q.dispose(); super.dispose(); }

  void _share(List<Track> tracks, String title) {
    SharePlus.instance.share(ShareParams(text: [title,
      for (final t in tracks) '${t.title} — ${t.artist}',
    ].join('\n')));
  }
  void _download(List<Track> tracks) {
    if (tracks.isEmpty) return;
    final dl = DownloadService.instance;
    final missing = tracks.where((t) => !dl.isDownloaded(t.id) && !dl.isDownloading(t.id)).toList();
    if (missing.isEmpty) return;
    HapticFeedback.lightImpact();
    dl.downloadBulk(missing).then((count) {
      IslandNotifier.instance.show(IslandNotification(
        id: 'fav_download_${DateTime.now().millisecondsSinceEpoch}',
        title: 'Downloads', body: '$count tracks saved offline'));
    });
  }
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([LibraryStore.instance, CatalogDataSource.tracksNotifier]),
    builder: (ctx, _) {
      final liked = LibraryStore.instance.likedTracks;
      final audio = liked.where((t) => !t.isVideo && !Track.detectIsVideo(t.title, t.album)).toList();
      final videos = liked.where((t) => t.isVideo || Track.detectIsVideo(t.title, t.album))
          .map((t) => t.copyWith(isVideo: true)).toList();
      final tab = videos.isEmpty ? 0 : _tabIndex;
      final current = tab == 0 ? audio : videos;
      final title = tab == 0 ? 'Favourite Songs' : 'Favourite Videos';
      final tracks = _filterTracks(current, _q.text, _sort);
      final name = Provider.of<AuthState?>(ctx)?.user?.effectiveName ?? '';
      final coverSize = math.min(MediaQuery.sizeOf(ctx).width * .68, 330.0);
      final duration = current.fold<int>(0, (sum, t) => sum + math.max(0, t.durationSeconds).toInt());
      final completeDuration = current.isNotEmpty && current.every((t) => t.durationSeconds > 0);
      final dl = DownloadService.instance;
      final summary = [ _n(current.length, tab == 0 ? 'song' : 'video', tab == 0 ? 'songs' : 'videos'),
        if (completeDuration) '${(duration / 60).round()} minutes',
      ].join(', ');
      return _page(title: title, previous: 'Library', revealOffset: coverSize + 35,
        headerActions: (scroll) => MediaHeaderActions(scroll: scroll, revealOffset: coverSize + 35,
          onShare: () => _share(current, title),
          onMore: () => ZenDropdown.show<void>(
          context: ctx, title: title, subtitle: summary,
          items: [
            if (current.isNotEmpty) ZenDropdownItem(title: 'Share', icon: CupertinoIcons.share, onTap: () => _share(current, title)),
            ZenDropdownItem(title: 'Sort By', icon: Icons.unfold_more_rounded, onTap: () => _sortSheet(ctx, _sort, (v) => setState(() => _sort = v))),
            ZenDropdownItem(title: _searching ? 'Hide Search' : 'Find in $title', icon: CupertinoIcons.search,
              onTap: () => setState(() { _searching = !_searching; if (!_searching) _q.clear(); })),
            if (current.isNotEmpty && current.any((t) => !dl.isDownloaded(t.id))) ZenDropdownItem(title: 'Download', icon: CupertinoIcons.arrow_down_circle,
              enabled: current.any((t) => !dl.isDownloaded(t.id) && !dl.isDownloading(t.id)), onTap: () => _download(current)),
          ],
        )),
        slivers: [
          SliverToBoxAdapter(child: Column(children: [
            const SizedBox(height: 8),
            Center(child: _FavouriteHero(size: coverSize)),
            const SizedBox(height: 13),
            Text(title, style: _t(20, w: FontWeight.w700, ls: -.4)),
            if (name.isNotEmpty) ...[const SizedBox(height: 3), Text(name, style: _t(15))],
            const SizedBox(height: 6),
            Text(summary, style: _t(12, c: _sub)),
            const SizedBox(height: 15),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _FavouriteCircle(icon: CupertinoIcons.shuffle, onTap: tracks.isEmpty ? null : () => _shuffle(ctx, tracks)),
              const SizedBox(width: 13),
              Selector<PlayerState, bool>(selector: (_, p) => p.isPlaying && tracks.any((t) => t.id == p.currentTrack?.id),
                builder: (_, playing, __) => PressableScale(onTap: () {
                  if (tracks.isEmpty) return;
                  if (playing) { ctx.read<PlayerState>().pause(); } else { _play(ctx, tracks, 0); }
                }, child: Opacity(opacity: tracks.isEmpty ? .4 : 1, child: Container(width: 136, height: 41,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill, size: 15, color: Colors.black),
                    const SizedBox(width: 7), Text(playing ? 'Pause' : 'Play', style: _t(15, w: FontWeight.w600, c: Colors.black)),
                  ]),
                )))),
              const SizedBox(width: 13),
              ListenableBuilder(listenable: dl, builder: (_, __) {
                final allDownloaded = current.isNotEmpty && current.every((t) => dl.isDownloaded(t.id));
                final downloading = current.any((t) => dl.isDownloading(t.id));
                return _FavouriteCircle(icon: allDownloaded ? CupertinoIcons.checkmark_alt_circle_fill : CupertinoIcons.arrow_down,
                  busy: downloading, onTap: current.isEmpty || allDownloaded || downloading ? null : () => _download(current));
              }),
            ]),
            const SizedBox(height: 14),
          ])),
          if (videos.isNotEmpty) SliverToBoxAdapter(child: _MediaTabSwitch(selectedIndex: tab,
            onChanged: (i) => setState(() { _tabIndex = i; _q.clear(); }), songsCount: audio.length, videosCount: videos.length)),
          if (_searching) SliverToBoxAdapter(child: _Search(controller: _q, hint: 'Find in $title', onChanged: (_) => setState(() {}))),
          ..._songSlivers(ctx, tracks, sort: _sort, showControls: false, compact: true,
            onSort: () => _sortSheet(ctx, _sort, (v) => setState(() => _sort = v)),
            onRemoveTrack: (t) => LibraryStore.instance.toggleLove(t), removeLabel: 'Unlike',
            empty: _Empty(icon: CupertinoIcons.star, title: current.isEmpty ? 'No $title Yet' : 'No Results',
              message: current.isEmpty ? 'Add music to your favourites to find it here.' : 'Try another search.')),
          if (current.isNotEmpty) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 15, 20, 8),
            child: Text(summary, style: _t(13, c: _sub)))),
        ],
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
  Widget build(BuildContext context) => Opacity(opacity: onTap == null && !busy ? .45 : 1,
    child: AppleGlass(borderRadius: BorderRadius.circular(21), shadow: false,
      interactive: onTap != null, onTap: onTap,
      child: SizedBox(width: 41, height: 41, child: Center(child: busy
        ? const CupertinoActivityIndicator(radius: 8)
        : Icon(icon, size: 18, color: Colors.white)))),
  );
}
class _FavouriteHero extends StatelessWidget {
  const _FavouriteHero({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) {
    final position = Scrollable.maybeOf(context)?.position;
    final art = SizedBox(width: size, height: size, child: ClipRRect(
      borderRadius: BorderRadius.circular(7), child: const _LikedCover()));
    if (position == null) return art;
    return AnimatedBuilder(animation: position, child: art, builder: (_, child) {
      final p = (position.pixels / (size * .95)).clamp(0.0, 1.0).toDouble();
      if (p >= .999) return SizedBox(width: size, height: size);
      final e = Curves.easeInOut.transform(p);
      final blur = MediaQuery.disableAnimationsOf(context) ? 0.0 : e * 12;
      return Opacity(opacity: 1 - e, child: Transform.scale(scale: 1 - .04 * e,
        child: blur < .5 ? child : ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: child)));
    });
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
        trailing: _CircleBtn(
          Icons.more_vert_rounded,
          () => _showDownloadedOptions(ctx),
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
          if (!empty)
            SliverToBoxAdapter(
              child: _Search(
                controller: _q,
                hint: _tabIndex == 0
                    ? 'Find in Downloads'
                    : 'Find in Downloaded Videos',
                onChanged: (_) => setState(() {}),
              ),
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
                        Icons.unfold_more_rounded,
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
              trailing: _MoreBtn(() => _trackActions(ctx, t)),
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
      final artW = isVid ? 74.0 : 48.0;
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
          final artW = isVid ? (compact ? 72.0 : 74.0) : (compact ? 42.0 : 48.0);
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
                          height: compact ? 50 : 62,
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
                                        c: active ? _rose : Colors.white,
                                      ),
                                    ),
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        MediaNavigationSheet.show(
                                          context: context,
                                          track: track,
                                        );
                                      },
                                      child: Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(12.5, c: _sub),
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
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    scale: 0.85,
    onTap: onTap,
    child: const SizedBox(
      width: 44,
      height: 44,
      child: Icon(Icons.more_vert_rounded, color: _sub, size: 22),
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

class _Search extends StatelessWidget {
  const _Search({
    required this.controller,
    required this.hint,
    required this.onChanged,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
    child: CupertinoSearchTextField(
      controller: controller,
      placeholder: hint,
      onChanged: onChanged,
      style: _t(17),
      placeholderStyle: _t(17, c: _sub),
      backgroundColor: _fill,
      itemColor: _sub,
    ),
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
      border: Border.all(color: _hair, width: 0.5),
    ),
    child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
  );
}

class _LikedCover extends StatelessWidget {
  const _LikedCover();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) => Container(
      color: _tile,
      alignment: Alignment.center,
      child: Icon(
        CupertinoIcons.star_fill,
        color: _rose,
        size: c.maxWidth * 0.54,
      ),
    ),
  );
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

class _Avatar extends StatelessWidget {
  const _Avatar(this.url, this.size);
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: Container(
      width: size,
      height: size,
      color: Colors.white.withValues(alpha: 0.08),
      child: ZenCachedArtwork(
        url: url,
        targetSize: (size * 2).toInt(),
        memCacheWidth: (size * 2).toInt(),
        isArtistAvatar: true,
        fit: BoxFit.cover,
        errorWidget: Icon(
          Icons.person_rounded,
          size: size * 0.5,
          color: Colors.white38,
        ),
      ),
    ),
  );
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

```
