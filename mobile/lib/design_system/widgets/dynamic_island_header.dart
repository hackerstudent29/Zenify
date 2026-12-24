import 'dart:async';
import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:provider/provider.dart';

import '../../atlas/services/passport_store.dart';
import '../../atlas/views/atlas_screen.dart';
import '../../services/auth_state.dart';
import '../../utils/media_normalizer.dart';
import '../../views/profile/profile_screen.dart';
import '../../views/room_together/room_together_screen.dart';
import '../../views/settings/settings_screen.dart';
import '../motion/zen_page_route.dart';
import 'zen_dropdown.dart';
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
          memCacheWidth: 84,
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
    final contentOpacity = Curves.easeOut.transform(
      ((pc - 0.4) / 0.5).clamp(0.0, 1.0),
    );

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
                          TextSpan(
                            children: [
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
                            ],
                          ),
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
        padding: EdgeInsets.fromLTRB(
          horizontalMargin,
          top,
          horizontalMargin,
          0,
        ),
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
/// Reference proportions for Home and Library only. Avoid resizing tablet UI
/// indefinitely and let accessibility text scaling remain independent.
double rootPageUnit(BuildContext context, double value) =>
    value *
    (MediaQuery.sizeOf(context).width / 360).clamp(.85, 1.25).toDouble();

double brandedRootHeaderTop(BuildContext context) =>
    MediaQuery.paddingOf(context).top + rootPageUnit(context, 4);

double brandedRootHeaderExtent(BuildContext context) =>
    brandedRootHeaderTop(context) + rootPageUnit(context, 38);

/// The large title scrolls naturally underneath the fixed brand row.
class BrandedPageTitle extends StatelessWidget {
  const BrandedPageTitle({super.key, required this.title, this.actions});
  final String title;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      rootPageUnit(context, 17),
      rootPageUnit(context, 5),
      rootPageUnit(context, 17),
      rootPageUnit(context, 6),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Display',
              color: Colors.white,
              fontSize: rootPageUnit(context, 30),
              fontWeight: FontWeight.w700,
              height: 1.12,
              letterSpacing: -.65,
            ),
          ),
        ),
        if (actions != null) ...[
          SizedBox(width: rootPageUnit(context, 8)),
          actions!,
        ],
      ],
    ),
  );
}

class DynamicIslandHeader extends StatefulWidget {
  const DynamicIslandHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack,
    this.onBack,
    this.showProfile = true,
    this.profileGlass = true,
    this.logoWidth,
    this.logoHeight,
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
    this.backIcon = CupertinoIcons.chevron_back,
    this.backIconSize = 20,
    this.brandedRoot = false,
    this.showRootMenu = false,
  });

  final String title;
  final String? subtitle;
  final bool? showBack;
  final VoidCallback? onBack;
  final bool showProfile;
  final bool profileGlass;
  final double? logoWidth;
  final double? logoHeight;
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
  final IconData backIcon;
  final double backIconSize;
  final bool brandedRoot;
  final bool showRootMenu;

  /// Root page in the persistent navbar dock (shows the Zenify logo on left).
  final bool? isDockPage;

  /// Optional tap handler for the centre title.
  final VoidCallback? onCenterTap;

  /// Permanently display and center title in the island capsule (no scroll required).
  final bool alwaysShowTitle;

  @override
  State<DynamicIslandHeader> createState() => _DynamicIslandHeaderState();
}

class _DynamicIslandHeaderState extends State<DynamicIslandHeader> {
  static const double _notifGap = 8.0;
  static const double _notifHeight = 40.0;

  ScrollController? _activeSc;
  double _scrollOffset = 0.0;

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
  }

  ScrollController? _findController() {
    if (widget.scrollController != null) return widget.scrollController;
    if (mounted) return PrimaryScrollController.maybeOf(context);
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.scrollController?.addListener(_listener);
    _activeSc = widget.scrollController;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScrollOffset();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final newSc = _findController();
    if (newSc != _activeSc) {
      _activeSc?.removeListener(_listener);
      _activeSc = newSc;
      _activeSc?.addListener(_listener);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncScrollOffset();
      });
    }
  }

  @override
  void didUpdateWidget(covariant DynamicIslandHeader old) {
    super.didUpdateWidget(old);
    if (old.scrollController != widget.scrollController) {
      _activeSc?.removeListener(_listener);
      _activeSc =
          widget.scrollController ?? PrimaryScrollController.maybeOf(context);
      _activeSc?.addListener(_listener);
      _syncScrollOffset();
    }
  }

  @override
  void dispose() {
    _activeSc?.removeListener(_listener);
    widget.scrollController?.removeListener(_listener);
    super.dispose();
  }

  void _scrollToTop(int ms) {
    final sc = widget.scrollController;
    if (sc != null && sc.hasClients && sc.offset > 0) {
      HapticFeedback.lightImpact();
      sc.animateTo(
        0,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mqTop = MediaQuery.paddingOf(context).top;
    final top = widget.topPadding ?? math.max(54.0, mqTop + 4.0);
    final canPop = widget.showBack ?? Navigator.canPop(context);
    final isDock = widget.isDockPage ?? (!canPop && widget.showBack != true);

    final h = widget.height;
    final scrollProgress = (_scrollOffset / 50.0).clamp(0.0, 1.0).toDouble();
    final screenW = MediaQuery.sizeOf(context).width;

    return SizedBox(
      height: top + h + _notifGap + _notifHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Top-edge black vignette so status bar + island stay legible on all pages.
          if (widget.scrollBackdropTint != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 18,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x47000000),
                        Color(0x1F000000),
                        Colors.transparent,
                      ],
                      stops: [0.0, 0.52, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + h + 24,
            child: IgnorePointer(
              child: Opacity(
                opacity: widget.scrollBackdropTint != null
                    ? scrollProgress
                    : (0.85 + 0.15 * scrollProgress),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        widget.scrollBackdropTint?.withValues(alpha: .36) ??
                            Colors.black,
                        widget.scrollBackdropTint?.withValues(alpha: .26) ??
                            const Color(0x52000000),
                        widget.scrollBackdropTint?.withValues(alpha: .08) ??
                            const Color(0x1F000000),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.42, 0.78, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ───────── Row 1: separate left & right glass buttons ─────────
          Positioned(
            top: top,
            left: widget.horizontalMargin,
            right: widget.horizontalMargin,
            height: h,
            child: ListenableBuilder(
              listenable: Listenable.merge([
                LiquidGlassController.instance,
                LiquidGlassController.instance.musicDock,
              ]),
              builder: (context, _) => _buildMainPill(
                context,
                math.max(0.0, screenW - widget.horizontalMargin * 2),
                canPop,
                isDock,
              ),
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

  Widget _buildMainPill(
    BuildContext context,
    double totalWidth,
    bool canPop,
    bool isDock,
  ) {
    final h = widget.height;
    if (widget.brandedRoot) {
      final lw = widget.logoWidth ?? rootPageUnit(context, 86);
      final rightContent = widget.trailing != null
          ? widget.trailing!
          : (widget.showProfile || widget.onMore != null)
          ? (widget.profileGlass ||
                (widget.onMore != null && LiquidGlassController.instance.musicDock.value)
                ? SizedBox.square(
                    dimension: h,
                    child: AppleGlass(
                      borderRadius: BorderRadius.circular(h / 2),
                      shadow: false,
                      child: _buildRight(context),
                    ),
                  )
                : SizedBox.square(dimension: h, child: _buildRight(context)))
          : SizedBox(width: h);
      return Row(
        children: [
          // Actual existing brand asset, with its original scroll-to-top action.
          _buildLeft(context, false, true, lw),
          const Expanded(child: SizedBox.shrink()),
          Align(alignment: Alignment.centerRight, child: rightContent),
        ],
      );
    }
    final half = totalWidth / 2;
    final lw = (isDock && widget.leading == null) ? 98.0 : h;
    final rw = (widget.trailingWidth ?? h)
        .clamp(h, math.max(h, half))
        .toDouble();

    final rightVisible =
        widget.trailing != null || widget.onMore != null || widget.showProfile;
    final leftGlassOpacity = widget.leading != null ? 0.0 : 1.0;
    final rightGlassOpacity = widget.trailing != null
        ? 0.0
        : (rightVisible ? 1.0 : 0.0);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (leftGlassOpacity > 0)
          Positioned(
            left: 0,
            top: 0,
            width: lw,
            height: h,
            child: IgnorePointer(
              child: AppleGlass(
                borderRadius: BorderRadius.circular(h / 2),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        if (rightGlassOpacity > 0)
          Positioned(
            right: 0,
            top: 0,
            width: rw,
            height: h,
            child: IgnorePointer(
              child: AppleGlass(
                borderRadius: BorderRadius.circular(h / 2),
                child: const SizedBox.expand(),
              ),
            ),
          ),

        // Dock content (fixed separate positions)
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
      final logoH = widget.brandedRoot
          ? (widget.logoHeight ?? rootPageUnit(context, 23))
          : (widget.logoHeight ?? 30);
      final pillH = widget.brandedRoot
          ? (logoH + rootPageUnit(context, 9))
                .clamp(rootPageUnit(context, 30), h)
                .toDouble()
          : h;
      final logo = Image.asset(
        'assets/images/zenify_logo.png',
        height: logoH,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => Image.asset(
          'assets/images/z_logo.png',
          height: widget.brandedRoot ? rootPageUnit(context, 21) : 26,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Text(
            'zenify',
            style: TextStyle(
              color: Color(0xFFFA2D48),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
      return PressableScale(
        scale: 0.94,
        onTap: () {
          HapticFeedback.lightImpact();
          _scrollToTop(400);
        },
        child: widget.brandedRoot
            ? SizedBox(
                height: pillH,
                child: AppleGlass(
                  borderRadius: BorderRadius.circular(pillH / 2),
                  shadow: false,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: rootPageUnit(context, 9),
                    ),
                    child: Center(widthFactor: 1, child: logo),
                  ),
                ),
              )
            : SizedBox(
                width: lw,
                height: h,
                child: Align(
                  alignment: widget.logoWidth != null
                      ? Alignment.centerLeft
                      : Alignment.center,
                  child: logo,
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
          child: widget.backIcon.fontFamilyFallback?.firstOrNull == 'sf2'
              ? SFIcon(
                  widget.backIcon,
                  color: LiquidGlassController.instance.headerForeground,
                  fontSize: widget.backIconSize,
                )
              : Icon(
                  widget.backIcon,
                  color: LiquidGlassController.instance.headerForeground,
                  size: widget.backIconSize,
                ),
        ),
      ),
    );
  }

  Widget _buildRight(BuildContext context) {
    if (widget.trailing != null) return widget.trailing!;
    final h = widget.height;

    if (widget.onMore != null) {
      return IconPressRipple(
        child: PressableScale(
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
                color: LiquidGlassController.instance.headerForeground,
                size: rootPageUnit(context, 18),
              ),
            ),
          ),
        ),
      );
    }

    if (!widget.showProfile) return SizedBox(width: h);

    if (widget.showRootMenu) {
      PassportStore.instance.load();
      return ListenableBuilder(
        listenable: PassportStore.instance,
        builder: (context, _) {
          final hasBadge = PassportStore.instance.hasNewStamp;
          return Builder(builder: (buttonContext) => IconPressRipple(
            child: PressableScale(
              scale: .88,
              onTap: () async {
                final nav = Navigator.of(context, rootNavigator: true);
                final tabNav = Navigator.of(context);
                final option = await ZenDropdown.showCompact<String>(
                  context: buttonContext,
                  anchor: ZenDropdown.anchorOf(buttonContext),
                  badgeFor: (v) => v == 'atlas' && PassportStore.instance.hasNewStamp,
                  options: const [
                    (value: 'atlas', label: 'Sound Atlas'),
                    (value: 'weplay', label: 'WePlay'),
                    (value: 'settings', label: 'Settings'),
                    (value: 'account', label: 'Account'),
                  ],
                );
                if (!mounted || option == null) return;
                if (option == 'atlas') {
                  tabNav.push(ZenPageRoute<void>(builder: (_) => const AtlasScreen()));
                  return;
                }
                if (option == 'weplay') {
                  nav.push(CupertinoPageRoute<void>(builder: (_) => const RoomTogetherScreen()));
                  return;
                }
                if (option == 'account' && widget.onProfileTap != null) { widget.onProfileTap!(); return; }
                nav.push(CupertinoPageRoute<void>(
                  builder: (_) => option == 'settings' ? const SettingsScreen() : const ProfileScreen()));
              },
              child: SizedBox(
                width: h,
                height: h,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      CupertinoIcons.ellipsis_vertical,
                      size: rootPageUnit(context, 18),
                      color: LiquidGlassController.instance.headerForeground,
                    ),
                    if (hasBadge)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE11D48),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF121214),
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ));
        },
      );
    }

    final av = widget.brandedRoot ? rootPageUnit(context, 26) : 28.0;
    return PressableScale(
      scale: 0.88,
      onTap: () {
        HapticFeedback.lightImpact();
        if (widget.onProfileTap != null) {
          widget.onProfileTap!();
        } else {
          Navigator.of(context, rootNavigator: true).push(
            CupertinoPageRoute<void>(builder: (_) => const ProfileScreen()),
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
                      memCacheWidth: 120,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => MonogramAvatar(
                        name: auth.user?.name ?? 'Z',
                        size: av,
                      ),
                      errorWidget: (_, _, _) => MonogramAvatar(
                        name: auth.user?.name ?? 'Z',
                        size: av,
                      ),
                    ),
                  );
                }
                return MonogramAvatar(
                  name: auth.user?.name ?? 'Zenify',
                  size: av,
                );
              },
            ),
          ),
        ),
      ),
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
    return IconPressRipple(
      enabled: icon == CupertinoIcons.ellipsis_vertical || icon == CupertinoIcons.ellipsis,
      child: PressableScale(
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
            child: ListenableBuilder(
              listenable: LiquidGlassController.instance,
              builder: (_, _) => icon.fontFamilyFallback?.firstOrNull == 'sf2'
                  ? SFIcon(
                      icon,
                      color: LiquidGlassController.instance.headerForeground,
                      fontSize: iconSize,
                    )
                  : Icon(
                      icon,
                      color: LiquidGlassController.instance.headerForeground,
                      size: iconSize,
                    ),
            ),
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
