import 'package:mobile/design_system/widgets/icon_press_ripple.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../design_system/zen.dart' hide SpringCurve;
import '../../design_system/widgets/apple_glass.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/widgets/scrubber_slider.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../services/player_state.dart';
import '../../services/queue_state.dart';
import '../../services/settings_service.dart';
import '../../services/zen_player.dart' show AudioPlayer;
import '../lyrics/lyrics_sheet.dart';
import 'bleed_artwork.dart';
import 'player_kit.dart';
import 'player_panel_button.dart';
import 'queue_panel.dart';
import '../../services/studio_fx_state.dart';
import 'studio_fx_sheet.dart';
import 'xfade_layer.dart';
import '../../services/crossfade_controller.dart';
import '../details/artist_screen.dart';
import '../../design_system/widgets/interactive_artists_text.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';
import '../../models/track.dart';
import '../../services/album_resolver.dart';
import '../../services/motion_artwork_service.dart';
import '../../services/library_store.dart';
import '../../services/device_media_service.dart';
import '../device/device_screen.dart';
import '../../services/lyrics_sync_service.dart';
import '../../services/media_router.dart';
import '../../utils/media_normalizer.dart';
import '../shell_screen.dart' show ShellNavigationScope;

const double _kPaused = 0.86; // artwork shrink while paused
// Mini player geometry. [full] = normal pill, [compact] = narrow pill that
// sits beside the dock. Art inset is always (height - art) / 2 = 8, so the
// cover is evenly spaced from the left, top and bottom of the pill.
const double _kMiniH = 54;
const double _kMiniArt = 38;
const double _kMiniSide = 16;
const double _kMiniHCompact = 50;
const double _kMiniArtCompact = 34;
const double _kMiniSideCompact = 76;
const double _kMiniGap = 12; // between cover and text
const double _kMiniBtn = 44; // play / next hit area

/// Single source of truth for the mini pill. The pill AND the flying cover
/// read these numbers, so the cover always lands exactly in the pill's art slot.
class _MiniGeo {
  _MiniGeo(this.dp, this.bottom, {double? musicWidth})
    : side = musicWidth == null
          ? lerpDouble(_kMiniSideCompact, _kMiniSide, dp)!
          : MusicChromeMetrics.side(musicWidth),
      h = musicWidth == null
          ? lerpDouble(_kMiniHCompact, _kMiniH, dp)!
          : MusicChromeMetrics.miniHeight(musicWidth),
      art = musicWidth == null
          ? lerpDouble(_kMiniArtCompact, _kMiniArt, dp)!
          : MusicChromeMetrics.miniHeight(musicWidth) - 12;
  final double dp;
  final double bottom; // distance from screen bottom to the pill bottom
  final double side; // left / right margin of the pill
  final double h;
  final double art;
  double get insetTop => (h - art) / 2;
  double get insetLeft => lerpDouble(10.0, 14.0, dp)!;
  double get inset => insetTop;

  // landscape: wide thumb (capped); portrait / square: square slot, content is cropped
  double artW(double ar) => ar > 1.08 ? math.min(art * ar, art * 1.8) : art;
  Rect artRect(Size size, [double ar = 1.0]) => Rect.fromLTWH(
    side + insetLeft,
    size.height - bottom - h + insetTop,
    artW(ar),
    art,
  );
}

class _WindowClipper extends CustomClipper<RRect> {
  _WindowClipper(this.window, this.radius);
  final Size window; // in the cover's LOCAL (pre-scale) coordinates
  final double radius;
  @override
  RRect getClip(Size box) {
    final w = math.min(box.width, window.width);
    final h = math.min(box.height, window.height);
    final maxR = math.min(w, h) / 2;
    return RRect.fromRectAndRadius(
      Rect.fromCenter(center: box.center(Offset.zero), width: w, height: h),
      Radius.circular(math.min(radius, maxR)),
    );
  }

  @override
  bool shouldReclip(_WindowClipper o) =>
      o.window != window || o.radius != radius;
}

double _clampAr(double ar) => ar.clamp(9 / 22, 22 / 9).toDouble();

/// Rotation morph start: same offset from the screen centre, size unchanged.
Rect _mapRect(Rect r, Size from, Size to) {
  if (from.isEmpty || to.isEmpty) return r;
  return Rect.fromCenter(
    center: to.center(Offset.zero) + (r.center - from.center(Offset.zero)),
    width: r.width,
    height: r.height,
  );
}

enum _Slot { meta, seek, transport, volume, tools, body }

class _SlotPose {
  const _SlotPose(this.u0, this.u1, this.s0);
  final Offset u0; // old centre, relative to the OLD screen centre
  final Offset u1; // new centre, relative to the NEW screen centre
  final double s0; // old size / new size
}

/// Approximate slot rects of the audio layouts (same numbers as
/// `_sheetColumn` / `_landscapeContent`). Only the START pose uses these,
/// so a few px of error never show: the morph always ends on the real layout.
Map<_Slot, Rect> _slotRects(
  Size size,
  EdgeInsets safe,
  bool land, {
  bool fullBleed = false,
}) {
  if (!land && fullBleed) {
    final bi = _blockBottomInset(safe);
    const dh = _kSeekH + _kRowGap + _kTransportH;
    final seekTop = size.height - bi - dh;
    final seekW = math.min(size.width - 48, 420.0);
    final trW = math.min(size.width - 48, 340.0);
    final toolW = math.min(size.width - 48, 260.0);
    return {
      _Slot.meta: Rect.fromLTWH(
        24,
        seekTop - _kMetaGap - _kMetaH,
        size.width - 48,
        _kMetaH,
      ),
      _Slot.seek: Rect.fromLTWH(
        (size.width - seekW) / 2,
        seekTop,
        seekW,
        _kSeekH,
      ),
      _Slot.transport: Rect.fromLTWH(
        (size.width - trW) / 2,
        seekTop + _kSeekH + _kRowGap,
        trW,
        _kTransportH,
      ),
      _Slot.tools: Rect.fromLTWH(
        (size.width - toolW) / 2,
        size.height - safe.bottom - 16 - 44,
        toolW,
        44,
      ),
      _Slot.body: Rect.fromLTRB(0, safe.top + 97, size.width, size.height),
    };
  }
  if (!land) {
    final g = _PortraitAudioGeo(size, safe);
    return {
      _Slot.meta: Rect.fromLTWH(
        g.controlInset,
        g.metaTop,
        g.controlWidth,
        g.metaH,
      ),
      _Slot.seek: Rect.fromLTWH(
        g.controlInset,
        g.seekTop,
        g.controlWidth,
        g.seekH,
      ),
      _Slot.transport: Rect.fromLTWH(
        (size.width - g.transportW) / 2,
        g.transportTop,
        g.transportW,
        g.transportH,
      ),
      _Slot.tools: Rect.fromLTWH(
        (size.width - g.toolsW) / 2,
        size.height - g.toolsBottom - 44,
        g.toolsW,
        44,
      ),
      _Slot.body: Rect.fromLTRB(0, safe.top + 97, size.width, size.height),
    };
  }
  final art = _landscapeArtRect(size, safe);
  final pad = _landscapePad(size);
  final paneLeft = art.right + 40;
  final paneRight = math.max(safe.right + pad, size.width - paneLeft - 560);
  final paneW = size.width - paneLeft - paneRight;
  final top = art.top + 4;
  final ctrlH = math.max(0.0, art.bottom - top - 54);
  const metaH = 50.0;
  const volH = 28.0;
  final trH = (ctrlH * 0.30).clamp(68.0, 92.0).toDouble();
  final gap = math.max(0.0, (ctrlH - (metaH + _kSeekH + trH + volH)) / 3);
  final seekTop = top + metaH + gap;
  final trTop = seekTop + _kSeekH + gap;
  return {
    _Slot.meta: Rect.fromLTWH(paneLeft, top, paneW, metaH),
    _Slot.seek: Rect.fromLTWH(paneLeft, seekTop, paneW, _kSeekH),
    _Slot.transport: Rect.fromLTWH(paneLeft, trTop, paneW, trH),
    _Slot.volume: Rect.fromLTWH(paneLeft, trTop + trH + gap, paneW, volH),
    _Slot.tools: Rect.fromLTWH(
      paneLeft + (paneW - 196) / 2,
      art.bottom - 46,
      196,
      46,
    ),
    _Slot.body: Rect.fromLTRB(
      paneLeft,
      top,
      size.width - paneRight,
      art.bottom,
    ),
  };
}

/// Big card for a video (portrait). Fits inside the art region, centered.
Rect _videoBigRect(Size size, EdgeInsets safe, double ar) {
  final region = Rect.fromLTRB(
    16,
    safe.top + 63, // same top as _bigOrFallback
    size.width - 16,
    _bleedRect(size, safe).bottom, // same bottom as the full-bleed slot
  );
  double w = region.width;
  double h = w / ar;
  if (h > region.height) {
    h = region.height;
    w = h * ar;
  }
  return Rect.fromCenter(center: region.center, width: w, height: h);
}

/// Landscape video: the cover flies out to fill the whole screen (contain).
Rect _videoFullRect(Size size, double ar) {
  double w = size.width;
  double h = w / ar;
  if (h > size.height) {
    h = size.height;
    w = h * ar;
  }
  return Rect.fromCenter(center: size.center(Offset.zero), width: w, height: h);
}

/// Shared side margin in landscape (art's left edge == right pane's right edge).
double _landscapePad(Size size) => math.max(28.0, size.width * 0.06);

/// Landscape: big square artwork on the left, centred vertically (Apple Music).
Rect _landscapeArtRect(Size size, EdgeInsets safe) {
  final vPad = math.max(
    math.max(safe.top, safe.bottom),
    math.max(16.0, size.height * 0.075),
  );
  final side = math
      .min(size.height - vPad * 2, size.width * 0.46)
      .clamp(120.0, 640.0)
      .toDouble();
  final symSafe = math.max(safe.left, safe.right);
  final left = symSafe + _landscapePad(size);
  final top = (size.height - side) / 2;
  return Rect.fromLTWH(left, top, side, side);
}

/// Artwork corner radii (visual points, independent of the morph scale).
const double _kRadiusMini = 6;
const double _kRadiusBig = 9;
const double _kRadiusDocked = 5;

/// Auto-hide bottom controls after 3 seconds of inactivity in lyrics mode.
/// The countdown only starts once the lyrics are fully visible.
const Duration _kIdleHide = Duration(seconds: 3);

/// After the lyrics / queue appear, scroll notifications are ignored for this
/// long so the initial auto-scroll can never hide the controls.
const Duration _kPanelScrollGrace = Duration(milliseconds: 900);

/// Rotation morph: slightly under-damped (ζ≈0.73) so the cover overshoots a
/// hair and settles like a real object.
const SpringDescription _kRotSpring = SpringDescription(
  mass: 1,
  stiffness: 170,
  damping: 19,
);

/// `_dock` during a rotation: critically damped, no bounce.
const SpringDescription _kRotDockSpring = SpringDescription(
  mass: 1,
  stiffness: 190,
  damping: 27.6,
);

/// Landscape video fit <-> fill zoom.
const SpringDescription _kFillSpring = SpringDescription(
  mass: 1,
  stiffness: 260,
  damping: 26,
);

/// ±10s buttons / double-tap flash: lively kick with a bouncy return.
const SpringDescription _kSkipSpring = SpringDescription(
  mass: 0.7,
  stiffness: 300,
  damping: 13,
);

/// Cover docking spring (art <-> header). Silky, responsive spring settle.
const SpringDescription _kDockSpring = SpringDescription(
  mass: 1,
  stiffness: 340,
  damping: 32, // ζ≈0.87 — buttery fluid settle
);

/// Sheet close spring. Smooth, responsive glide back to the mini player.
const SpringDescription _kCloseSpring = SpringDescription(
  mass: 1.0,
  stiffness: 300,
  damping: 33, // ζ≈0.95
);

/// Sheet open spring. Fluid, organic iOS-style spring settle.
const SpringDescription _kOpenSpring = SpringDescription(
  mass: 1.0,
  stiffness: 360,
  damping: 34, // ζ≈0.90
);

/// Button press: fast, no overshoot. Release: lively bounce back.
const SpringDescription _kPressSpring = SpringDescription(
  mass: 1,
  stiffness: 700,
  damping: 40,
);
const SpringDescription _kReleaseSpring = SpringDescription(
  mass: 1,
  stiffness: 420,
  damping: 15,
);

/// LANDSCAPE: controls <-> lyrics / queue swap. Critically damped (ζ≈1,
/// damping = 2·√stiffness): a soft, fast ease with zero overshoot.
const SpringDescription _kPanelSpring = SpringDescription(
  mass: 1,
  stiffness: 300,
  damping: 34.6,
);

/// LANDSCAPE video: controls show / hide. A hair under critical = a tiny
/// natural settle on the scale, none on the opacity (it is clamped).
const SpringDescription _kVideoUiSpring = SpringDescription(
  mass: 1,
  stiffness: 360,
  damping: 30,
);

/// The mini player pill is fully gone once the sheet is this far open.
const double _kMiniFadeSpan = 0.14;

/// Page dim behind the sheet (0..1 black) when fully open.
const double _kScrimMax = 0.6;

/// Where the sheet starts (fraction of screen height from top).
/// 0.70 means the sheet starts from 30% height of the screen from bottom.
const double _kSheetStartY = 0.70;

/// Sheet opacity: exactly 0% until the sheet has travelled _kSheetFadeStart,
/// then an ease-in (quadratic) ramp, reaching 100% only at _kSheetFadeEnd.
const double _kSheetFadeStart = 0.20;
const double _kSheetFadeEnd = 0.95;

/// Tap vs scroll threshold for the controls show / hide logic.
const double _kTapSlop = 18.0;

/// The parent (tab bar / dock) rebuilds on [PlayerShell.sheetProgress]. Every
/// publish = one parent rebuild in the middle of the animation, so only
/// publish in coarse steps (+ the end points).
const double _kPublishStep = 0.2;

/// Sheet progress below which the dock / tab bar is allowed to come back
/// DURING a close. 0.0 = only after the cover has fully landed in the mini
/// player (the dock's blurred glass then can't steal frames from the glide).
/// Raise it (e.g. 0.08) if you want the dock to return slightly earlier.
const double _kDockReturnAt = 0.0;

/// Lyrics / queue body: fades in only AFTER the cover has docked, and fades
/// out quickly. While the cover glides the body is not painted at all, so the
/// glide is just one image moving = buttery smooth.
const Duration _kBodyFadeIn = Duration(milliseconds: 240);
const Duration _kBodyFadeOut = Duration(milliseconds: 110);

double _smooth(double x) {
  final v = x.clamp(0.0, 1.0).toDouble();
  return v * v * (3 - 2 * v);
}

double _sheetAlpha(double t) {
  final x = ((t - _kSheetFadeStart) / (_kSheetFadeEnd - _kSheetFadeStart))
      .clamp(0.0, 1.0)
      .toDouble();
  return x * x;
}

/// The heavy body (lyrics / queue) is gone by the time the sheet is 70% open,
/// so a closing swipe never has to paint it while the cover flies down.
double _bodyAlpha(double t) => _smooth((t - 0.7) / 0.3);

/// Tap open/close have no finger momentum, so they use softer springs and
/// the cover flight stays visible. Drag releases keep the stiff ones.
const SpringDescription _kOpenTapSpring = SpringDescription(
  mass: 1.0,
  stiffness: 360,
  damping: 34,
);

/// Vertical gap used TWICE in the open sheet, so the rhythm is even.
const double _kRowGap = 56.0;

// Fixed heights of the open-sheet blocks.
const double _kSeekH = 52.0;
const double _kTransportH = 90.0; // height of the play / pause button box
const double _kMetaH = 50.0; // title + artist row (incl. its bottom padding)
const double _kMetaGap = 3.0; // gap between the title row and the seekbar

/// Distance from the screen bottom to the bottom of the seekbar / transport
/// block (= top of the last row + _kRowGap).
double _blockBottomInset(EdgeInsets safe) => 44.0 + 16 + safe.bottom + _kRowGap;

/// Classic portrait audio layout, calibrated against the reference player.
/// All positions are logical pixels; safe areas and compact heights are respected.
/// The same rects drive both the steady layout and rotation start poses.
class _PortraitAudioGeo {
  _PortraitAudioGeo(this.size, this.safe);
  final Size size;
  final EdgeInsets safe;

  double get scale => math
      .min(size.width / 424.0, size.height / 932.0)
      .clamp(0.72, 1.25)
      .toDouble();
  double get controlInset => math.max(
    math.max(size.width * 0.076, (size.width - 420.0) / 2),
    math.max(safe.left, safe.right) + 8.0,
  );
  double get controlWidth => math.max(0.0, size.width - 2 * controlInset);
  double get toolsBottom => safe.bottom + 21.0 * scale;
  double get toolsCenter => size.height - toolsBottom - 22.0;
  double get transportH => 90.0 * scale;
  double get transportCenter => toolsCenter - 112.0 * scale;
  double get transportTop => transportCenter - transportH / 2;
  double get blockBottom => size.height - transportCenter - transportH / 2;
  double get transportW => math.min(size.width * 0.75, 340.0);
  // Reference scrubber: 38dp gesture area, 22dp time/badge row.
  double get seekH => 60.0;
  double get seekTop => transportCenter - 123.0 * scale - 25.0;
  double get rowGap => math.max(0.0, transportTop - seekTop - seekH);
  double get metaH => math.max(50.0, 50.0 * scale);
  double get metaCenter =>
      math.min(transportCenter - 175.0 * scale, seekTop - metaH / 2 - 2.0);
  double get metaTop => metaCenter - metaH / 2;
  double get metaBottom => size.height - metaCenter - metaH / 2;
  double get toolsW => math.min(size.width * 0.486 + 44.0, 260.0);

  Rect get artwork {
    final top = math.max(safe.top + 24.0 * scale, size.height * 0.1165);
    final available = math.max(0.0, metaTop - top - 40.0 * scale);
    final side = math.max(
      1.0,
      math.min(
        math.min(size.width * 0.888, 480.0),
        math.min(available, size.width - 2 * math.max(safe.left, safe.right)),
      ),
    );
    return Rect.fromLTWH((size.width - side) / 2, top, side, side);
  }
}

/// Where the full-bleed cover sits.
Rect _bleedRect(Size size, EdgeInsets safe) {
  final dockedBlockH = _kSeekH + _kRowGap + _kTransportH;
  final titleTop =
      size.height -
      _blockBottomInset(safe) -
      dockedBlockH -
      _kMetaGap -
      _kMetaH;
  final bottom = titleTop - 16.0;
  final topLimit = math.max(safe.top, 24.0) + 8.0;
  final maxH = math.max(180.0, bottom - topLimit);
  final side = math.min(size.width, maxH).clamp(180.0, size.width).toDouble();
  final top = bottom - side;
  return Rect.fromLTWH((size.width - side) / 2, top, side, side);
}

/// Top-flush, edge-to-edge hero rect for Apple Music GIF/motion artwork.
Rect _motionHeroRect(Size size, EdgeInsets safe) {
  final dockedBlockH = _kSeekH + _kRowGap + _kTransportH;
  final titleTop =
      size.height -
      _blockBottomInset(safe) -
      dockedBlockH -
      _kMetaGap -
      _kMetaH;
  final bottom = math.max(240.0, titleTop + 10.0);
  return Rect.fromLTWH(0, 0, size.width, bottom);
}

enum _Axis { none, x, y }

/// What fills the middle of the open sheet.
enum _Panel { art, lyrics, queue }

/// Drop this ONCE above your tab bar content:
///
///   Stack(children: [ pages, const Positioned.fill(child: PlayerShell()) ])
///
/// Motion model (all springs):
///  • `_sheet`  0 = docked mini, 1 = fully open. Drives the cover flight.
///  • `_dock`   0 = big artwork, 1 = artwork docked top-left in the header.
///    (PORTRAIT only: in landscape the cover never docks, it stays on the left.)
///  • `_bodyIn` 0 = lyrics / queue hidden, 1 = visible. Portrait: rises only
///    AFTER the cover has docked. Landscape: a spring cross-fade with the
///    controls on the right pane.
///  • `_chrome` 0 = bottom controls shown, 1 = hidden (lyrics idle / scroll).
///  • `_videoUiC` landscape video: 1 = controls shown, 0 = hidden.
///
/// PERFORMANCE RULES used everywhere below:
///  1. The widget tree NEVER changes shape while something animates.
///  2. Heavy bodies are mounted BEFORE the glide starts, invisible and
///     NOT PAINTED (Opacity 0 skips painting entirely).
///  3. While the cover glides / the sheet moves, lyrics tickers are muted and
///     nothing heavy is painted: the GPU only moves one cached image.
class PlayerShell extends StatefulWidget {
  static final ValueNotifier<bool> isPlayerOpenNotifier = ValueNotifier<bool>(
    false,
  );
  static final ValueNotifier<int> openRequestNotifier = ValueNotifier<int>(0);

  /// 0 = mini, 1 = fully open. Drive the dock with it.
  static final ValueNotifier<double> sheetProgress = ValueNotifier<double>(0);

  /// Requests any mounted [PlayerShell] to expand smoothly to the full-screen
  /// Now Playing sheet (e.g., when the user taps a YouTube video card).
  static void requestOpen() {
    openRequestNotifier.value++;
  }

  const PlayerShell({
    super.key,
    this.hideMini = false,
    this.miniBottomOffset = 76,
    this.dockProgress = 1.0,
    this.lyricsBuilder,
    this.onGoToArtist,
    this.onGoToAlbum,
    this.isExplicitTrack,
    this.audioQualityLabel,
  });

  final bool hideMini;
  final double dockProgress;

  /// Distance from screen bottom (excluding safe area) to the mini player.
  final double miniBottomOffset;

  /// Inline lyrics body. Defaults to your existing [LyricsSheet].
  final WidgetBuilder? lyricsBuilder;

  /// Called from the track menus. Receives the track (or artist name).
  final void Function(dynamic track)? onGoToArtist;
  final void Function(dynamic track)? onGoToAlbum;

  /// Optional metadata adapters. The model/service remains the source of truth.
  /// No explicit badge or lossless claim is inferred from a title or cover.
  final bool Function(Track track)? isExplicitTrack;
  final String? Function(Track track)? audioQualityLabel;

  @override
  State<PlayerShell> createState() => PlayerShellState();
}

class PlayerShellState extends State<PlayerShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  bool get isOpen => _open || _sheet.value > 0.05;
  bool get isPanelOpen => _panel != _Panel.art;
  void closePanel() => _setPanel(_Panel.art);
  void closeSheet({bool artistHandoff = false}) {
    if (!_closing) _close(artistHandoff: artistHandoff);
  }

  void openSheet({double velocity = 0}) => _openSheet(velocity: velocity);

  late final AnimationController _sheet;
  late final AnimationController _pause;
  late final AnimationController _dock;
  late final AnimationController _bodyIn;
  late final AnimationController _chrome;
  late final AnimationController _artX;
  late final AnimationController _vidX;
  late final AnimationController _miniX;
  late final AnimationController _press;
  late final AnimationController _videoUiC; // landscape video controls
  late final AnimationController _rot; // rotation morph 0 -> 1
  late final AnimationController _fillC; // landscape video: 0 fit, 1 fill
  Rect? _rotFrom;
  Rect _curRect = Rect.zero; // where the cover REALLY is (after dock / morph)
  bool _rotPending =
      false; // rotation just happened: frame 1 keeps the old rect
  Size _lastSize = Size.zero;
  EdgeInsets _lastSafe = EdgeInsets.zero;
  bool _rotToLand = false; // direction of the running morph
  double _rotA0 = 0; // start angle of the morph (±90°)
  Map<_Slot, _SlotPose> _slotPose = {};
  Set<_Slot> _rotAppear = {}; // hidden before the turn: fade in while rotating
  bool _rotFromVideoLand = false; // leaving the black landscape video page

  /// Unclamped: lets the cover overshoot for a natural settle.
  double get _rotRaw => _rotPending ? 0.0 : _rot.value;

  /// Clamped + snapped to exactly 1.0 when settled (no permanent saveLayer).
  double get _rotV {
    if (_rotPending) return 0.0;
    final v = _rot.value;
    return v >= 0.998 ? 1.0 : v.clamp(0.0, 1.0).toDouble();
  }

  bool _rotInit = false, _landSeen = false;

  _Panel _bodyPanel = _Panel.art; // what is actually mounted in the middle
  Timer? _mountTimer;
  Timer? _closeSafetyTimer;

  // bumped on every skip so the prev / next icons can nudge with a spring
  final ValueNotifier<int> _prevPulse = ValueNotifier<int>(0);
  final ValueNotifier<int> _nextPulse = ValueNotifier<int>(0);

  // landscape video: ±10s buttons, double-tap skip, fit/fill, swipe-down exit
  final ValueNotifier<int> _skipBackPulse = ValueNotifier<int>(0);
  final ValueNotifier<int> _skipFwdPulse = ValueNotifier<int>(0);
  final ValueNotifier<_SkipFlash?> _skipFlash = ValueNotifier<_SkipFlash?>(
    null,
  );
  DateTime _flashAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _vidLastTap = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _vidChainUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _vidTapTimer;
  bool _videoFill = false;
  bool _videoQualityMenuOpen = false;
  bool _changingVideoQuality = false;
  bool _trackMenuOpen = false;
  double _vidScale = 1.0;
  double _vidDrag = 0.0;
  double _vidDragX = 0.0;

  /// true while ANYTHING is moving (sheet, dock glide, body fade, drag,
  /// close). Used to mute the lyrics / queue tickers so the whole frame
  /// budget belongs to the motion.
  final ValueNotifier<bool> _dockGliding = ValueNotifier<bool>(false);

  static _Panel _preferredMode = _Panel.art;
  bool _open = false;
  _Panel _panel = _Panel.art;
  bool _dragging = false;
  bool _startedClosed = true;
  bool? _wasPlaying;
  int _dir = 1;
  double _travel = 700;
  bool _warm = false;
  Timer? _warmTimer;

  bool _landscape = false;
  bool _videoUiShown = true;
  bool _videoLyrics = false;
  int _videoLyricsOffsetMs = 0;
  String? _currentVideoTrackId;
  Timer? _videoUiTimer;

  bool _chromeHidden = false;
  bool _reordering = false;
  double _scrollAcc = 0;
  final ValueNotifier<bool> _lyricsImmersive = ValueNotifier<bool>(false);

  Timer? _idleTimer;
  int _activePointers = 0;
  bool _userScrolling = false; // finger is dragging (or flinging) a list
  Offset? _downPos;
  bool _pointerMoved = false;
  int _closeToken = 0;
  int _panelToken = 0;
  int _bodyToken = 0;
  bool _closing = false;
  bool _bodyShowing = false; // lyrics / queue body is (becoming) visible
  double _lastPublished = 0;
  bool _scrollGraceActive = false;
  Timer? _scrollGraceTimer;

  /// true when the body swap must be instant (art <-> panel). lyrics <-> queue
  /// keeps a short cross-fade.
  bool _instantSwap = true;

  // where (as a fraction of the lyrics region) the lyrics finish fading out
  // above the seekbar / transport block
  double _lyricsFadeEnd = 0.78;
  double _lyricsBottomInset = 180.0;
  double _lyricsControlInset = 24.0;

  bool get _docked => _panel != _Panel.art;

  String? _trackKey;
  String? _shownCover;
  String? _motionUrl;
  String? _motionTrackId;

  // ── full bleed state ──
  BleedArtwork? _bleedArt;
  String _bleedUrl = '';
  String? _bakingUrl;
  bool _bakeFailed = false;
  int _bakeAttempts = 0;
  DateTime? _nextBakeRetryAt;
  Timer? _bakeRetryTimer;
  int _artworkGeneration = 0;

  List<Color> _palette = const [Color(0xFF34343A), Color(0xFF202024)];

  Color get _seekTint =>
      Color.lerp(
        Colors.white,
        _palette.isNotEmpty ? _palette.first : Colors.white,
        0.35,
      ) ??
      Colors.white;

  bool _playing = false;
  bool _isVideo = false;
  bool _lastIsVideo = false;
  dynamic _duration;

  // gesture state
  _Axis _miniAxis = _Axis.none;
  Offset _miniAcc = Offset.zero;
  _Axis _artAxis = _Axis.none;
  Offset _artAcc = Offset.zero;
  bool _artDragging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sheet = AnimationController.unbounded(vsync: this, value: 0);
    _pause = AnimationController.unbounded(vsync: this, value: 1);
    LyricsSyncService.instance.addListener(_onLyricsSyncUpdated);
    _dock = AnimationController.unbounded(vsync: this, value: 0);
    _bodyIn = AnimationController.unbounded(vsync: this, value: 0);
    _chrome = AnimationController.unbounded(vsync: this, value: 0);
    _artX = AnimationController.unbounded(vsync: this, value: 0);
    _vidX = AnimationController.unbounded(vsync: this, value: 0);
    _miniX = AnimationController.unbounded(vsync: this, value: 0);
    _press = AnimationController.unbounded(vsync: this, value: 1);
    _videoUiC = AnimationController.unbounded(vsync: this, value: 1);
    _rot = AnimationController.unbounded(vsync: this, value: 1);
    _fillC = AnimationController.unbounded(vsync: this, value: 0);
    _rot.addStatusListener(_onAnyStatus); // mutes lyrics tickers while morphing
    PlayerShell.openRequestNotifier.addListener(_onOpenRequested);
    _sheet.addListener(_publishProgress);
    _sheet.addListener(_syncDockVisibility);
    _sheet.addListener(_syncGlide);
    _sheet.addStatusListener(_onAnyStatus);
    _dock.addListener(_onDockTick);
    _dock.addStatusListener(_onAnyStatus);
    _bodyIn.addStatusListener(_onAnyStatus);
  }

  void _onAnyStatus(AnimationStatus _) => _syncGlide();

  /// Mutes lyrics / queue tickers while anything moves. NOTE: it must also
  /// listen to the STATUS of the controllers: the last tick of a spring
  /// still reports isAnimating == true, so without the status listener this
  /// would get stuck on "gliding".
  void _syncGlide() {
    final g =
        _dock.isAnimating ||
        _bodyIn.isAnimating ||
        _sheet.isAnimating ||
        _rot.isAnimating ||
        _closing ||
        _dragging;
    if (_dockGliding.value != g) _dockGliding.value = g;
  }

  /// The cover has (almost) docked: only NOW the lyrics / queue fade in.
  /// (Portrait only: in landscape the cover never docks.)
  void _onDockTick() {
    _syncGlide();
    if (_panel != _Panel.art && !_bodyShowing && _open && _dock.value > 0.9) {
      _showBody();
    }
  }

  /// Fades the lyrics / queue body in and starts the idle countdown only when
  /// it is fully visible (a laggy glide can no longer eat the 3 seconds).
  /// Landscape uses a critically damped SPRING (interruptible, carries
  /// velocity); portrait keeps the short timed fade.
  void _startScrollGrace() {
    _scrollGraceTimer?.cancel();
    _scrollGraceActive = true;
    _scrollGraceTimer = Timer(_kPanelScrollGrace, () {
      _scrollGraceActive = false;
    });
  }

  void _showBody() {
    if (_bodyShowing) return;
    _bodyShowing = true;
    _startScrollGrace();
    final token = ++_bodyToken;
    final Future<void> fut = _landscape
        ? _bodyIn.springTo(
            1.0,
            spring: _kPanelSpring,
            velocity: _bodyIn.velocity,
          )
        : _bodyIn.animateTo(1.0, duration: _kBodyFadeIn, curve: Curves.easeOut);
    fut.whenComplete(() {
      if (!mounted || token != _bodyToken || _panel == _Panel.art) return;
      if (_panel == _Panel.lyrics) _scheduleIdle();
    });
  }

  void _syncDockVisibility() {
    if (_closing &&
        _sheet.value < _kDockReturnAt &&
        PlayerShell.isPlayerOpenNotifier.value) {
      PlayerShell.isPlayerOpenNotifier.value = false;
    }
  }

  /// Parent rebuilds on this: only publish coarse steps + the end points.
  void _publishProgress() {
    final v = _sheet.value.clamp(0.0, 1.0).toDouble();
    if ((v - _lastPublished).abs() < _kPublishStep && v != 0.0 && v != 1.0) {
      return;
    }
    _lastPublished = v;
    PlayerShell.sheetProgress.value = v;
  }

  void _onOpenRequested() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !isOpen) {
        _openSheet();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PlayerShell.openRequestNotifier.removeListener(_onOpenRequested);
    LyricsSyncService.instance.removeListener(_onLyricsSyncUpdated);
    _sheet.removeListener(_publishProgress);
    _sheet.removeListener(_syncDockVisibility);
    _sheet.removeListener(_syncGlide);
    _sheet.removeStatusListener(_onAnyStatus);
    _dock.removeListener(_onDockTick);
    _dock.removeStatusListener(_onAnyStatus);
    _bodyIn.removeStatusListener(_onAnyStatus);
    _rot.removeStatusListener(_onAnyStatus);
    _vidTapTimer?.cancel();
    _skipFlash.dispose();
    _skipBackPulse.dispose();
    _skipFwdPulse.dispose();
    _warmTimer?.cancel();
    _bakeRetryTimer?.cancel();
    _mountTimer?.cancel();
    _idleTimer?.cancel();
    _scrollGraceTimer?.cancel();
    _closeSafetyTimer?.cancel();
    _videoUiTimer?.cancel();
    _lyricsImmersive.dispose();
    _dockGliding.dispose();
    _prevPulse.dispose();
    _nextPulse.dispose();
    for (final c in [
      _sheet,
      _pause,
      _dock,
      _bodyIn,
      _chrome,
      _artX,
      _vidX,
      _miniX,
      _press,
      _videoUiC,
      _rot,
      _fillC,
    ]) {
      c.dispose();
    }
    _preferredMode = _Panel.art;
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  bool _immersiveBarsActive = false;

  void _syncSystemUiForOrientation(bool immersive) {
    if (_immersiveBarsActive == immersive) return;
    _immersiveBarsActive = immersive;
    if (immersive) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  bool get _reduceMotion =>
      SettingsState.instance.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final l = s.width > s.height;
    if (_rotInit && l != _landSeen && _open && _curRect != Rect.zero) {
      _planRotation(_lastSize, _lastSafe, _landSeen, s, pad, l);
      _rotFrom = _mapRect(_curRect, _lastSize, s);
      _rotToLand = l;
      _rotFromVideoLand = _isVideo && !l;
      _rotPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _rotPending = false;
        _resetVideoForRotation(l);
        if (_reduceMotion) {
          _rotFrom = null;
          _rot.value = 1;
          return;
        }
        _rot.value = 0;
        final spring = _isVideo
            ? const SpringDescription(mass: 1, stiffness: 360, damping: 37.5)
            : _kRotSpring;
        _rot.springTo(1, spring: spring).whenComplete(() {
          if (!mounted || _rot.isAnimating) return;
          _rotFrom = null;
          _rot.value = 1;
        });
      });
    }
    _landSeen = l;
    _lastSize = s;
    _lastSafe = pad;
    _rotInit = true;
  }

  /// Works out where every component sat in the OLD layout once the whole
  /// screen is turned 90° into the new window.
  void _planRotation(
    Size oldS,
    EdgeInsets oldSafe,
    bool oldLand,
    Size newS,
    EdgeInsets newSafe,
    bool newLand,
  ) {
    final oldC = oldS.center(Offset.zero);
    final newC = newS.center(Offset.zero);
    // Which way the phone was turned: the notch / cutout side is the hint.
    // If the spin looks backwards on your device, flip `leftTurn`.
    final leftTurn = newLand
        ? newSafe.left >= newSafe.right
        : oldSafe.left >= oldSafe.right;
    _rotA0 = (newLand ? 1.0 : -1.0) * (leftTurn ? 1.0 : -1.0) * math.pi / 2;

    _slotPose = {};
    if (!_isVideo) {
      final fullBleed = SettingsState.instance.fullBleedArtworkPlayer;
      final o = _slotRects(oldS, oldSafe, oldLand, fullBleed: fullBleed);
      final n = _slotRects(newS, newSafe, newLand, fullBleed: fullBleed);
      n.forEach((k, b) {
        final a = o[k];
        if (a == null || a.isEmpty || b.isEmpty) return;
        _slotPose[k] = _SlotPose(
          a.center - oldC,
          b.center - newC,
          math
              .sqrt((a.width * a.height) / (b.width * b.height))
              .clamp(0.6, 1.6)
              .toDouble(),
        );
      });
    }
    final inPanel = _panel != _Panel.art;
    _rotAppear = {
      if (!newLand && inPanel) ...[_Slot.seek, _Slot.transport],
      if (newLand && inPanel) _Slot.meta,
    };
  }

  _Slot? _slotOf(double b) {
    if (b == 0.58) return _Slot.meta;
    if (b == 0.64) return _Slot.seek;
    if (b == 0.70) return _Slot.transport;
    if (b == 0.74) return _Slot.volume;
    if (b == 0.76) return _Slot.tools;
    return null;
  }

  /// Turns [child] from its place in the OLD layout (screen rotated 90°)
  /// into its real place. The path is an arc around the screen centre, the
  /// angle follows the (slightly under-damped) spring. Constant tree shape.
  Widget _applyMorph(_Slot? slot, Widget child) {
    final pose = slot == null ? null : _slotPose[slot];
    final t = _rotFrom == null
        ? 0.0
        : 1.0 - _rotRaw; // 1 -> 0 (< 0 = overshoot)
    var m = Matrix4.identity();
    var op = 1.0;
    if (t != 0.0) {
      if (pose != null) {
        final ang = _rotA0 * t;
        final v = pose.u1 + (pose.u0 - pose.u1) * t;
        final cs = math.cos(ang), sn = math.sin(ang);
        final rv = Offset(v.dx * cs - v.dy * sn, v.dx * sn + v.dy * cs);
        final d = rv - pose.u1;
        final sc = 1 + (pose.s0 - 1) * t;
        m =
            Matrix4.translationValues(d.dx, d.dy, 0) *
            Matrix4.rotationZ(ang) *
            Matrix4.diagonal3Values(sc, sc, 1);
      }
      if (pose == null || (slot != null && _rotAppear.contains(slot))) {
        op = _smooth((_rotV - 0.15) / 0.6);
      }
    }
    return Opacity(
      opacity: op,
      child: Transform(
        alignment: Alignment.center,
        transform: m,
        child: RepaintBoundary(child: child),
      ),
    );
  }

  void _resetVideoForRotation(bool toLand) {
    _videoFill = false;
    _fillC.value = 0;
    _vidTapTimer?.cancel();
    _videoUiTimer?.cancel();
    if (toLand && _isVideo) {
      _videoUiShown = false; // controls spring in once the video has landed
      _videoUiC.value = 0;
      _pokeVideoUi();
    }
  }

  /// 0..1 progress of the rotation morph for a block that starts at [begin].
  double _rotStage(double begin) {
    final r = _rotV;
    if (r >= 1.0) return 1.0;
    return Curves.easeOutCubic.transform(
      ((r - begin) / (1 - begin)).clamp(0.0, 1.0).toDouble(),
    );
  }

  /// Controls arrive from the right going to landscape, from below going
  /// to portrait.
  Offset _rotSlide(double stage) =>
      _rotToLand ? Offset(40 * (1 - stage), 0) : Offset(0, 32 * (1 - stage));

  /// Constant tree shape: always Opacity + Transform (state is never lost).
  Widget _rotReveal({
    required double begin,
    bool slide = true,
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: _rot,
      child: child,
      builder: (_, c) {
        final s = _rotStage(begin);
        return Opacity(
          opacity: s,
          child: Transform.translate(
            offset: slide ? _rotSlide(s) : Offset.zero,
            child: c,
          ),
        );
      },
    );
  }

  /* ───────────────────────── sync with player ───────────────────────── */

  // One identity for the displayed cover, foreground bake, mesh and prewarm.
  // Do not replace a valid album image with a video thumbnail.
  String _artworkUrl(String cover, String? trackId) {
    final raw = cover.trim();
    if (trackId?.startsWith('device_') == true)
      return raw.startsWith('file://') ? raw : '';
    return raw.isNotEmpty
        ? raw
        : MediaNormalizer.upgradeArtworkUrl(raw, videoId: trackId);
  }

  void _applyBleed(BleedArtwork art) {
    _bleedArt = art;
    if (art.colors.isNotEmpty) _palette = art.colors;
    _bakeFailed = false;
    _bakeAttempts = 0;
    _nextBakeRetryAt = null;
    _bakeRetryTimer?.cancel();
    _bakeRetryTimer = null;
  }

  void _resolveTrackMotion(dynamic track) {
    if (track is! Track || track.id.isEmpty || track.isVideo || track.isLocal)
      return;
    final trackId = track.id;
    if (_motionTrackId == trackId) return;
    _motionTrackId = trackId;
    unawaited(
      MotionArtworkService.instance.resolveTrack(track).then((url) {
        if (!mounted ||
            _motionTrackId != trackId ||
            url == null ||
            _motionUrl == url)
          return;
        setState(() => _motionUrl = url);
      }),
    );
  }

  bool get _visualsActive =>
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
      AppLifecycleState.resumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _ensureBleed();
    } else {
      _bakeRetryTimer?.cancel();
    }
  }

  void _ensureBleed() {
    if (!_visualsActive) return;
    if ((!_open && _sheet.value <= 0.05) ||
        !SettingsState.instance.fluidMeshBg) {
      return;
    }
    final url = _bleedUrl;
    if (url.isEmpty || _bleedArt?.key == url || _bakingUrl == url) return;
    if (_bakeFailed &&
        (_bakeAttempts >= 3 ||
            _nextBakeRetryAt == null ||
            DateTime.now().isBefore(_nextBakeRetryAt!)))
      return;
    final service = BleedArtworkService.instance;
    final cached = service.peek(url);
    if (cached != null) {
      _applyBleed(cached);
      return;
    }
    final provider = BleedArtworkService.providerForUrl(url);
    if (provider == null) {
      _bakeFailed = true;
      _bakeAttempts = 3;
      return;
    }
    final generation = _artworkGeneration;
    bool valid() =>
        mounted && generation == _artworkGeneration && _bleedUrl == url;
    _bakingUrl = url;
    _nextBakeRetryAt = null;
    _bakeFailed = false;
    _bakeAttempts++;
    _bakeRetryTimer?.cancel();
    unawaited(() async {
      BleedArtwork? art;
      try {
        art = await service.load(
          url,
          provider,
          onColorsReady: (colors) {
            if (!valid() || colors.isEmpty) return;
            // The mesh is already cached now; one rebuild updates the background
            // and the UI tint. No independent palette extractor competes with it.
            setState(() => _palette = colors);
          },
        );
      } catch (error) {
        debugPrint('PlayerShell artwork: $error');
      }
      if (!valid()) return;
      _bakingUrl = null;
      setState(() {
        if (art != null) {
          _applyBleed(art);
        } else {
          _bakeFailed = true;
          if (_bakeAttempts < 3) {
            final delay = Duration(seconds: 2 * _bakeAttempts);
            _nextBakeRetryAt = DateTime.now().add(delay);
            _bakeRetryTimer = Timer(delay, () {
              if (valid()) _ensureBleed();
            });
          } else {
            _nextBakeRetryAt = null;
          }
        }
      });
    }());
  }

  void _syncTrack(dynamic track) {
    final key = '${track.id}|${track.title}|${track.artist}|${track.coverUrl}';
    if (key == _trackKey) return;
    _trackKey = key;
    if (_open && (_panel == _Panel.lyrics || (_landscape && _videoLyrics))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open && _trackKey == key) {
          context.read<PlayerState>().requestLyricsNow();
        }
      });
    }
    final trackId = track.id?.toString();
    _currentVideoTrackId = trackId;
    if (_motionTrackId != trackId) {
      _motionTrackId = null;
      _motionUrl = null;
    }
    final isLocalTrack =
        (track.source?.toString() == 'local') ||
        (trackId != null && trackId.startsWith('device_'));
    _videoLyricsOffsetMs = isLocalTrack
        ? 0
        : LyricsSyncService.instance.getOffsetMs(trackId);
    if (!isLocalTrack && trackId != null && trackId.isNotEmpty) {
      unawaited(LyricsSyncService.instance.fetchOffsetForTrack(trackId));
    }
    final url = (track.coverUrl as String?) ?? '';
    final nextArtwork = _artworkUrl(url, trackId);
    // Metadata-only changes do not invalidate a valid artwork request.
    if (_bleedUrl != nextArtwork) {
      _artworkGeneration++;
      _bleedUrl = nextArtwork;
      _shownCover = nextArtwork;
      _bakeFailed = false;
      _bakeAttempts = 0;
      _nextBakeRetryAt = null;
      _bakeRetryTimer?.cancel();
      _bakeRetryTimer = null;
      _bakingUrl = null;
      final service = BleedArtworkService.instance;
      _bleedArt = service.peek(_bleedUrl);
      final early = service.peekMesh(_bleedUrl);
      _palette =
          _bleedArt?.colors ??
          early?.colors ??
          const [Color(0xFF34343A), Color(0xFF202024)];
    }

    final nextIsVideo = track is Track ? track.isVideo : _isVideo;
    if (nextIsVideo != _lastIsVideo) {
      _dir = 0; // Smooth cross-dissolve when morphing Song <-> Video
      _lastIsVideo = nextIsVideo;
      if (nextIsVideo &&
          (_panel == _Panel.lyrics || _bodyPanel == _Panel.lyrics)) {
        _panel = _Panel.art;
        _bodyPanel = _Panel.art;
        _bodyShowing = false;
        _dock.value = 0.0;
        _bodyIn.value = 0.0;
        _setChromeHidden(false);
      }
    }

    _ensureBleed();

    // Follow the user's active player mode (e.g. lyrics mode) for the next song too
    // (only for non-video songs; video songs only display lyrics in landscape mode).
    if (!nextIsVideo &&
        _open &&
        _preferredMode == _Panel.lyrics &&
        _panel != _Panel.lyrics) {
      _panel = _Panel.lyrics;
      _bodyPanel = _Panel.lyrics;
      _bodyShowing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _dock.value = _landscape ? 0.0 : 1.0; // landscape never docks
        _bodyIn.value = 1.0;
      });
    }

    if (_panel == _Panel.lyrics) _scheduleIdle();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _trackKey != key) return;

      if (context.read<PlayerState>().isSwitchingMediaModeNotifier.value)
        return;
      final queue = context.read<QueueState>();
      queue.syncCurrent(track);

      if (!_visualsActive || !isOpen) return;
      // Prewarm using the same exact identity as the visible cover and mesh.
      if (queue.hasNext && SettingsState.instance.fluidMeshBg) {
        final nextTrack = queue.upNext.first.track;
        final nextArtwork = _artworkUrl(nextTrack.coverUrl, nextTrack.id);
        if (nextArtwork.isNotEmpty) {
          unawaited(BleedArtworkService.instance.prewarm(nextArtwork));
        }
      }
    });
  }

  void _syncPlaying(bool playing) {
    if (_wasPlaying == playing) return;
    final first = _wasPlaying == null;
    _wasPlaying = playing;
    final target = playing ? 1.0 : _kPaused;
    if (first) {
      _pause.value = target;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pause.springTo(target, spring: kPauseSpring);
      });
    }
  }

  /* ───────────────────────── navigation helpers ───────────────────────── */

  void _openArtist(String artistName) {
    final t = context.read<PlayerState>().currentTrack;
    if (t != null && t.isLocal) {
      DeviceScreen.showLocalNavigation(
        context,
        t,
        showAlbum: false,
        fromPlayer: true,
      );
      return;
    }
    if (widget.onGoToArtist != null) {
      // AppShell owns the close: mount the artist first and start one artwork flight.
      widget.onGoToArtist!(t ?? artistName);
    } else {
      closeSheet();
      final browseId =
          (t != null && t.artists.isNotEmpty && t.artists.first.id.isNotEmpty)
          ? t.artists.first.id
          : null;
      final page = ArtistScreen(artistName: artistName, browseId: browseId);
      if (!ShellNavigationScope.openPage(context, page)) {
        Navigator.push(context, ZenPageRoute(builder: (_) => page));
      }
    }
  }

  void _openAlbum(dynamic track) {
    final tid = track?.id?.toString() ?? '';
    final tsrc = track is Track ? track.source : null;
    if (track is Track && track.isLocal) {
      final group = DeviceMediaService.instance.albumFor(track);
      if (group != null) {
        DeviceScreen.openLocalCollection(context, group, fromPlayer: true);
      }
      return;
    }
    if (tsrc == 'local' || tid.startsWith('device_')) return;
    if (widget.onGoToAlbum != null) {
      widget.onGoToAlbum!(track);
    } else if (track is Track) {
      _close();
      MediaRouter.openForTrack(context, track, useShellTab: true);
    } else if (track != null) {
      _close();
      final isVid = AlbumResolver.isVideoContext(
        isVideo: false,
        title: track?.title?.toString(),
        album: track?.album?.toString(),
        coverUrl: track?.coverUrl?.toString(),
      );
      MediaRouter.openRelease(
        context,
        albumTitle: isVid
            ? (track?.title?.toString() ?? 'Music Video')
            : ((track?.album as String?)?.isNotEmpty == true
                  ? track!.album!.toString()
                  : (track?.title?.toString() ?? 'Single')),
        artistName: track?.artist?.toString() ?? 'Artist',
        coverUrl: track?.coverUrl?.toString(),
        isVideo: isVid,
        isSingle: isVid,
        useShellTab: true,
      );
    }
  }

  void _showMediaNavigationSheet(dynamic track) {
    final effectiveTrack = track is Track
        ? track
        : (context.read<PlayerState>().currentTrack ??
              Track(
                id: track?.id?.toString() ?? '',
                title: track?.title?.toString() ?? '',
                artist: track?.artist?.toString() ?? '',
                album: track?.album?.toString() ?? '',
                coverUrl: track?.coverUrl?.toString() ?? '',
              ));
    if (effectiveTrack.isLocal) {
      DeviceScreen.showLocalNavigation(
        context,
        effectiveTrack,
        fromPlayer: true,
      );
      return;
    }
    final isVid = AlbumResolver.isVideoTrack(effectiveTrack);

    MediaNavigationSheet.show(
      context: context,
      track: effectiveTrack,
      artists: effectiveTrack.artists.isNotEmpty
          ? effectiveTrack.artists
          : effectiveTrack.resolvedArtists,
      showAlbum: !isVid,
      isVideo: isVid,
      landscape: _landscape,
      onOpenArtist: (a) => widget.onGoToArtist != null
          ? widget.onGoToArtist!(a)
          : _openArtist(a.name),
      onOpenAlbum: isVid ? null : () => _openAlbum(effectiveTrack),
    );
  }

  dynamic _artistsOf(dynamic track) => track is Track
      ? track.resolvedArtists
      : (track?.artist?.toString() ?? '');

  /* ───────────────────────── transport (queue aware) ───────────────────────── */

  void _next() {
    _dir = 1;
    _nextPulse.value++;
    context.read<PlayerState>().next(source: 'manual');
  }

  void _prev() {
    _dir = -1;
    _prevPulse.value++;
    context.read<PlayerState>().previous();
  }

  void _jumpTo(QueueEntry e) {
    _dir = 1;
    context.read<PlayerState>().jumpTo(e);
  }

  void _playHistory(QueueEntry e) {
    _dir = -1;
    context.read<PlayerState>().playFromHistory(e);
  }

  /// Landscape video: seek ±[seconds] (clamped to the track).
  void _skip(int seconds, {bool gesture = false}) {
    final p = context.read<PlayerState>();
    final Duration cur = p.positionNotifier.value;
    final Duration total = (p.duration as Duration?) ?? Duration.zero;
    var t = cur + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (total > Duration.zero && t > total) t = total;
    (seconds < 0 ? _skipBackPulse : _skipFwdPulse).value++;
    HapticFeedback.selectionClick();
    p.seek(t);
    if (gesture) {
      _flashSkip(seconds);
    } else {
      _pokeVideoUi();
    }
  }

  /// "10 seconds" burst on the tapped half; chained taps accumulate.
  void _flashSkip(int seconds) {
    final side = seconds < 0 ? -1 : 1;
    final now = DateTime.now();
    final prev = _skipFlash.value;
    final chain =
        prev != null &&
        prev.side == side &&
        now.difference(_flashAt) < const Duration(milliseconds: 900);
    _flashAt = now;
    _skipFlash.value = _SkipFlash(
      side,
      chain ? prev.secs + seconds.abs() : seconds.abs(),
      (prev?.tick ?? 0) + 1,
    );
  }

  /// Tap = show / hide controls. Double-tap (or keep tapping) on the left /
  /// right third = ∓10s. The hide is delayed ~290ms so a double-tap never
  /// flickers the controls.
  void _onVideoTapUp(Offset pos, Size size) {
    final now = DateTime.now();
    final third = size.width / 3;
    final side = pos.dx < third ? -1 : (pos.dx > size.width - third ? 1 : 0);
    final dbl = now.difference(_vidLastTap) < const Duration(milliseconds: 280);
    final chain = now.isBefore(_vidChainUntil);
    _vidLastTap = now;
    if (side != 0 && (dbl || chain)) {
      _vidTapTimer?.cancel();
      _vidChainUntil = now.add(const Duration(milliseconds: 650));
      _skip(side * 10, gesture: true);
      return;
    }
    if (_videoUiShown) {
      _vidTapTimer?.cancel();
      _vidTapTimer = Timer(const Duration(milliseconds: 290), () {
        if (mounted) _setVideoUi(false);
      });
    } else {
      _pokeVideoUi();
    }
  }

  void _toggleFill() {
    _videoFill = !_videoFill;
    HapticFeedback.selectionClick();
    _fillC.springTo(
      _videoFill ? 1.0 : 0.0,
      spring: _kFillSpring,
      velocity: _fillC.velocity,
    );
    if (_videoUiShown) _pokeVideoUi();
  }

  /* ───────────── landscape video controls (spring show / hide) ───────────── */

  void _setVideoUi(bool show) {
    _videoUiShown = show;
    _videoUiTimer?.cancel();
    _videoUiC.springTo(
      show ? 1.0 : 0.0,
      spring: _kVideoUiSpring,
      velocity: _videoUiC.velocity,
    );
  }

  /// Shows the controls and (re)starts the 3s auto-hide. [toggle] = a tap on
  /// the video: hides them when they are already visible.
  void _pokeVideoUi({bool toggle = false}) {
    if (toggle && _videoUiShown) {
      _setVideoUi(false);
      return;
    }
    if (!_videoUiShown) _setVideoUi(true);
    _videoUiTimer?.cancel();
    _videoUiTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      final isScrubbing = context.read<PlayerState>().scrubbingNotifier.value;
      if (isScrubbing) {
        _pokeVideoUi();
        return;
      }
      if (_playing) _setVideoUi(false);
    });
  }

  void _onLyricsSyncUpdated() {
    final next = LyricsSyncService.instance.getOffsetMs(_currentVideoTrackId);
    if (mounted && next != _videoLyricsOffsetMs) {
      setState(() => _videoLyricsOffsetMs = next);
    }
  }

  void _stepVideoLyricsOffset(int deltaMs) {
    HapticFeedback.selectionClick();
    setState(() {
      _videoLyricsOffsetMs = (_videoLyricsOffsetMs + deltaMs)
          .clamp(-kLyricsSyncMaxOffsetMs, kLyricsSyncMaxOffsetMs)
          .toInt();
    });
    if (_currentVideoTrackId != null && _currentVideoTrackId!.isNotEmpty) {
      unawaited(
        LyricsSyncService.instance.setOffsetMs(
          _currentVideoTrackId,
          _videoLyricsOffsetMs,
        ),
      );
    }
    _pokeVideoUi();
  }

  void _resetVideoLyricsOffset() {
    if (_videoLyricsOffsetMs != 0) {
      HapticFeedback.lightImpact();
      setState(() => _videoLyricsOffsetMs = 0);
      if (_currentVideoTrackId != null && _currentVideoTrackId!.isNotEmpty) {
        unawaited(
          LyricsSyncService.instance.setOffsetMs(_currentVideoTrackId, 0),
        );
      }
    } else {
      HapticFeedback.selectionClick();
    }
    _pokeVideoUi();
  }

  void _expandVideoToLandscape() {
    HapticFeedback.lightImpact();
    _syncSystemUiForOrientation(true);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  void _exitLandscapeToPortrait() {
    HapticFeedback.lightImpact();
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    Future.delayed(const Duration(milliseconds: 380), () {
      if (mounted && _open && !_landscape) {
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    });
  }

  /* ───────────────────────── sheet motion ───────────────────────── */

  void _openSheet({double velocity = 0}) {
    HapticFeedback.lightImpact();
    try {
      context.read<PlayerState>().syncPositionNow();
    } catch (_) {}
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _closeToken++; // cancels any pending close finalizer
    _closeSafetyTimer?.cancel();
    _closing = false;
    if (_bleedArt == null && _bakingUrl == null && _bleedUrl.isNotEmpty) {
      _bakeFailed = false;
      _bakeAttempts = 0;
      _nextBakeRetryAt = null;
      _ensureBleed();
    }
    PlayerShell.isPlayerOpenNotifier.value = true;
    final restoreLyrics = _preferredMode == _Panel.lyrics;
    if (!_open) {
      setState(() {
        _open = true;
        if (restoreLyrics) {
          _panel = _Panel.lyrics;
          _bodyPanel = _Panel.art;
          _dock.value = _landscape ? 0.0 : 1.0; // landscape never docks
        }
      });
    }
    if (_isVideo && _landscape) {
      _videoUiShown = false; // force a fresh reveal
      _videoUiC.value = 0;
      _pokeVideoUi();
    }
    if (_reduceMotion) {
      _sheet.value = 1;
      if (mounted && _panel == _Panel.lyrics) {
        if (_bodyPanel != _Panel.lyrics) {
          setState(() {
            _instantSwap = true;
            _bodyPanel = _Panel.lyrics;
          });
        }
        _showBody();
      }
      return;
    }

    // interruptible: tapping mid-flight carries the current velocity
    final v = velocity != 0 ? velocity : _sheet.velocity;
    _sheet
        .springTo(
          1,
          spring: v.abs() > 0.08 ? _kOpenSpring : _kOpenTapSpring,
          velocity: v,
        )
        .then((_) {
          if (!mounted || _panel != _Panel.lyrics) return;
          if (_bodyPanel != _Panel.lyrics) {
            setState(() {
              _instantSwap = true;
              _bodyPanel = _Panel.lyrics;
            });
          }
          // sheet has landed: now the lyrics fade in (idle timer starts after)
          _showBody();
        });
  }

  void _close({double velocity = 0, bool artistHandoff = false}) {
    if (!_open && _sheet.value <= 0.001) {
      PlayerShell.isPlayerOpenNotifier.value = false;
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      return;
    }
    _closing = true;
    _mountTimer?.cancel();
    _idleTimer?.cancel();
    _scrollGraceTimer?.cancel();
    _closeSafetyTimer?.cancel();
    _videoUiTimer?.cancel();
    _panelToken++; // cancels a pending panel warm-up
    _activePointers = 0;
    _userScrolling = false;
    _scrollAcc = 0;

    _chromeHidden = false;
    _lyricsImmersive.value = false;
    if (_chrome.value != 0) _chrome.springTo(0, spring: kSnappySpring);
    // For artist navigation, keep the current artwork anchor while the sheet
    // closes. A lyrics-header cover should fly straight to the mini artwork,
    // not grow back into the expanded artwork first.
    if (artistHandoff) {
      _dock.stop();
    } else if (_dock.value != 0) {
      _dock.springTo(0, spring: _kCloseSpring);
    }
    _syncGlide();

    final token = ++_closeToken;
    if (_reduceMotion) {
      _sheet.value = 0;
      _finishClose(token);
      return;
    }
    final rawV = velocity != 0 ? velocity : _sheet.velocity;
    // Always carry some downward momentum (so a light flick never creeps),
    // but clamp it so the critically damped spring can't overshoot past 0.
    final v = math.min(rawV, -0.9).clamp(-14.0, -0.9).toDouble();

    late void Function() settleListener;
    settleListener = () {
      if (!_closing || token != _closeToken) {
        _sheet.removeListener(settleListener);
        return;
      }
      // Instant cutoff near bottom: prevents creeping/stalling at the asymptote
      if (_sheet.value <= (artistHandoff ? .004 : .02)) {
        _sheet.removeListener(settleListener);
        _sheet.stop();
        _sheet.value = 0;
        _finishClose(token);
      }
    };
    _sheet.addListener(settleListener);

    _sheet
        .springTo(
          0,
          spring: artistHandoff
              ? const SpringDescription(mass: 1, stiffness: 180, damping: 27)
              : const SpringDescription(mass: 0.9, stiffness: 340, damping: 32),
          velocity: v,
        )
        .then((_) {
          _sheet.removeListener(settleListener);
          _finishClose(token);
        });

    // Safety net: force close after 650ms max so it can NEVER get stuck
    Timer(const Duration(milliseconds: 650), () {
      if (!mounted || token != _closeToken) return;
      if (_open || _sheet.value.abs() > 0.0005) {
        _sheet.removeListener(settleListener);
        _sheet.stop();
        _sheet.value = 0;
        _finishClose(token);
      }
    });
  }

  void _finishClose(int token) {
    if (!mounted || token != _closeToken || !_closing) return;
    _closeSafetyTimer?.cancel();
    _closing = false;
    _bodyToken++;
    _bodyShowing = false;
    _bodyIn.value = 0;
    _dock.value = 0;
    _chrome.value = 0;
    _chromeHidden = false;
    _lyricsImmersive.value = false;
    _artX.value = 0;
    setState(() {
      _open = false;
      _panel = _Panel.art;
      _bodyPanel = _Panel.art;
      _instantSwap = true;
    });
    _syncGlide();
    _syncSystemUiForOrientation(false);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    // Give the dock / tab bar back one frame AFTER the cover has landed, so
    // its glass animation never competes with the close glide.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _closeToken) return;
      PlayerShell.isPlayerOpenNotifier.value = false;
    });
  }

  void _dragStart() {
    _sheet.stop();
    _closeToken++; // a drag takes over from any running close
    _closeSafetyTimer?.cancel();
    _closing = false;
    _dragging = true;
    _startedClosed = !_open;
    if (_startedClosed) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _syncGlide();
    // dock hides the instant a drag-open begins
    if (_startedClosed) PlayerShell.isPlayerOpenNotifier.value = true;
  }

  void _dragUpdate(double dy) {
    _sheet.value = (_sheet.value - dy / _travel).clamp(0.0, 1.0);
    if (_sheet.value > 0.08 && !PlayerShell.isPlayerOpenNotifier.value) {
      PlayerShell.isPlayerOpenNotifier.value = true;
    }
  }

  void _dragEnd(double vy) {
    _dragging = false;
    final vt = -vy / _travel; // t / second, + = opening
    final t = _sheet.value;
    final bool target;
    if (_startedClosed) {
      target = vy < -40 || vt > 0.06 || t > 0.15 || _miniAcc.dy < -18;
    } else {
      // close only on a real downward pull (>28% travelled) or a fast downward flick
      target = vy < -120 || vt > 0.12 || (t > 0.72 && vy < 900);
    }
    target ? _openSheet(velocity: vt) : _close(velocity: vt);
  }

  /* ───────────────────────── panels (art / lyrics / queue) ───────────────────────── */

  void _setPanel(_Panel p) {
    if (_isVideo && p == _Panel.lyrics)
      return; // Completely blocked for video songs
    if (p == _Panel.lyrics || p == _Panel.art) {
      _preferredMode = p;
    }
    if (_panel == p) return;
    HapticFeedback.selectionClick();
    _mountTimer?.cancel();
    final token = ++_panelToken;
    final wasDocked = _docked;
    _scrollGraceTimer?.cancel();
    _scrollGraceActive = p != _Panel.art;

    // Mount the new body NOW. It is invisible AND not painted (_bodyIn == 0),
    // so the expensive build / layout happens BEFORE any motion starts.
    setState(() {
      _panel = p;
      _instantSwap = p == _Panel.art || !wasDocked;
      if (p != _Panel.art) _bodyPanel = p;
    });

    _scrollAcc = 0;
    _userScrolling = false;
    _activePointers = 0;
    _idleTimer?.cancel();
    _showChrome(); // every panel switch starts with the controls visible

    if (p == _Panel.lyrics) context.read<PlayerState>().requestLyricsNow();

    // ── LANDSCAPE: the cover stays on the left, only the right pane swaps.
    // One spring on `_bodyIn` drives the whole cross-fade (controls scale /
    // fade out, body lifts / fades in). Interruptible, velocity-carrying.
    if (_landscape) {
      if (p == _Panel.art) {
        _bodyShowing = false;
        _bodyToken++;
        _bodyIn.springTo(
          0.0,
          spring: _kPanelSpring,
          velocity: _bodyIn.velocity,
        );
        // unmount the old body only after it has fully faded out
        _mountTimer = Timer(const Duration(milliseconds: 600), () {
          if (mounted && _panel == _Panel.art && _bodyPanel != _Panel.art) {
            setState(() => _bodyPanel = _Panel.art);
          }
        });
      } else if (_bodyShowing) {
        // lyrics <-> queue: short cross-fade handled by the AnimatedSwitcher
        _startScrollGrace();
        if (p == _Panel.lyrics) _scheduleIdle();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || token != _panelToken || _panel == _Panel.art) return;
          _showBody();
        });
      }
      return;
    }

    if (p == _Panel.art) {
      // Fade the heavy lyrics/queue body out FIRST so it is completely skipped
      // from painting before the cover springs back to center (prevents
      // frame-drops on dense lyrics from swallowing the dock spring).
      _bodyShowing = false;
      _bodyToken++;
      final wasVisible = _bodyIn.value > 0.05;
      final fadeFut = _bodyIn.animateTo(
        0.0,
        duration: _kBodyFadeOut,
        curve: Curves.easeIn,
      );
      // unmount the old body only after it has fully faded out
      _mountTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted && _panel == _Panel.art && _bodyPanel != _Panel.art) {
          setState(() => _bodyPanel = _Panel.art);
        }
      });
      if (!wasVisible) {
        _dock.springTo(0, spring: _kDockSpring, velocity: _dock.velocity);
      } else {
        fadeFut.whenComplete(() {
          if (!mounted || token != _panelToken || _panel != _Panel.art) return;
          _dock.springTo(0, spring: _kDockSpring, velocity: _dock.velocity);
        });
      }
      return;
    }

    if (wasDocked) {
      // lyrics <-> queue: the cover is already docked, just cross-fade.
      if (!_bodyShowing) {
        _showBody();
      } else {
        _startScrollGrace();
      }
      _dock.springTo(1, spring: _kDockSpring, velocity: _dock.velocity);
      if (p == _Panel.lyrics) _scheduleIdle();
      return;
    }

    // art -> lyrics / queue: let the heavy body build + layout first, then
    // glide. The body itself fades in only after the cover has docked.
    _warmThenGlide(token);
  }

  Future<void> _warmThenGlide(int token) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || token != _panelToken) return;
    _dock.springTo(1, spring: _kDockSpring, velocity: _dock.velocity);
  }

  void _togglePanel(_Panel p) {
    if (_isVideo && p == _Panel.lyrics)
      return; // Completely blocked for video songs
    _setPanel(_panel == p ? _Panel.art : p);
  }

  /* ───────────── controls show / hide: ONE intent model ─────────────
   *
   * 1. A finger touching / moving NEVER shows the controls. Only a real tap
   *    (no movement) while they are hidden reveals them.
   * 2. Scroll direction decides (lyrics AND queue), but ONLY for scrolls
   *    that were started by a finger. Auto-scroll is ignored entirely.
   * 3. The 3s idle timer is lyrics-only. It starts only once the lyrics are
   *    fully visible, and only runs while no finger is down and no user
   *    scroll / fling is in progress.
   */

  bool get _chromeCapable => _panel == _Panel.lyrics || _panel == _Panel.queue;

  void _showChrome() {
    if (!_chromeHidden && _chrome.value <= 0.01) return;
    _chromeHidden = false;
    _lyricsImmersive.value = false;
    _chrome.springTo(0, spring: kSnappySpring, velocity: _chrome.velocity);
  }

  void _setChromeHidden(bool hide) {
    if (!_chromeCapable) return;
    if (!hide) {
      _showChrome();
      return;
    }
    if (_chromeHidden) return;
    _chromeHidden = true;
    _idleTimer?.cancel();
    _lyricsImmersive.value = _panel == _Panel.lyrics;
    _chrome.springTo(1, spring: kSoftSpring, velocity: _chrome.velocity);
  }

  /// (Re)starts the 3s idle countdown. Lyrics only, only while shown, and
  /// only once the lyrics body is actually visible.
  void _scheduleIdle() {
    _idleTimer?.cancel();
    if (_panel != _Panel.lyrics || _chromeHidden || !_bodyShowing) return;
    _idleTimer = Timer(_kIdleHide, _hideChrome);
  }

  void _hideChrome() {
    if (!mounted || _panel != _Panel.lyrics || _chromeHidden || !_playing)
      return;
    if (_dragging ||
        _activePointers > 0 ||
        _userScrolling ||
        _dock.isAnimating ||
        _bodyIn.isAnimating ||
        _sheet.isAnimating) {
      _idleTimer = Timer(const Duration(seconds: 1), _hideChrome);
      return;
    }
    _setChromeHidden(true);
  }

  void _onPointerDown(PointerDownEvent e) {
    _activePointers++;
    if (_activePointers == 1) {
      _downPos = e.position;
      _pointerMoved = false;
    } else {
      _pointerMoved = true; // multi-touch is never a tap
    }
    _idleTimer?.cancel(); // touching = intent to interact, never hide now
  }

  void _onPointerMove(PointerMoveEvent e) {
    final p = _downPos;
    if (!_pointerMoved && p != null && (e.position - p).distance > _kTapSlop) {
      _pointerMoved = true;
    }
  }

  void _onPointerEnd(PointerEvent e, {required bool up}) {
    final wasTap =
        up && !_pointerMoved && _activePointers == 1 && !_userScrolling;
    _activePointers = math.max(0, _activePointers - 1);
    if (wasTap && _chromeHidden) _showChrome(); // tap reveals
    if (_activePointers == 0) {
      _downPos = null;
      _scheduleIdle(); // finger gone: start counting (no-op if hidden / queue)
    }
  }

  /// Shared by lyrics and queue. Only FINGER scrolls count: the lyrics'
  /// automatic follow-scroll (and the initial jump to the current line) has
  /// no dragDetails and can therefore never hide the controls.
  bool _onPanelScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || _reordering || _dragging) {
      return false;
    }
    // while the body is not fully there (glide / fade) or right after it
    // appeared, the list positions itself: ignore all of it
    if (!_bodyShowing ||
        _bodyIn.isAnimating ||
        _dock.isAnimating ||
        _scrollGraceActive) {
      return false;
    }

    if (n is ScrollStartNotification) {
      if (n.dragDetails != null) {
        _userScrolling = true;
        _scrollAcc = 0;
        _idleTimer?.cancel();
      }
    } else if (n is ScrollUpdateNotification) {
      // Only real user finger dragging should hide/show bottom controls;
      // ignore programmatic auto-scrolls (e.g. lyrics jump on load).
      if (n.dragDetails == null) return false;
      if (!_userScrolling) return false; // programmatic scroll
      final dy = n.scrollDelta ?? 0;
      if (dy != 0) {
        if (_scrollAcc.sign != dy.sign) _scrollAcc = 0;
        _scrollAcc += dy;
        // content moving up (user scrolls down): hide bottom controls
        if (_scrollAcc > 12 && n.metrics.pixels > 5) {
          _setChromeHidden(true);
        } else if (_scrollAcc < -10) {
          // content moving down: reveal bottom controls
          _setChromeHidden(false);
        }
      }
    } else if (n is ScrollEndNotification) {
      if (_userScrolling) {
        _userScrolling = false;
        _scrollAcc = 0;
        _scheduleIdle();
      }
    } else if (n is OverscrollNotification &&
        n.overscroll < 0 &&
        _userScrolling) {
      _setChromeHidden(false);
    }
    return false;
  }

  /// Where the big artwork rests in normal mode (classic Apple Music centered card).
  Rect _bigOrFallback(Size size, EdgeInsets safe) {
    return _PortraitAudioGeo(size, safe).artwork;
  }

  /* ───────────────────────── mini gestures ───────────────────────── */

  void _miniStart(DragStartDetails _) {
    _miniAxis = _Axis.none;
    _miniAcc = Offset.zero;
    _miniX.stop();
  }

  void _miniUpdate(DragUpdateDetails d) {
    _miniAcc += d.delta;
    if (_miniAxis == _Axis.none) {
      if (_miniAcc.distance < 4) return;
      _miniAxis = _miniAcc.dx.abs() > _miniAcc.dy.abs() ? _Axis.x : _Axis.y;
      if (_miniAxis == _Axis.y) {
        _dragStart();
        if (!_open) setState(() => _open = true);
        _dragUpdate(_miniAcc.dy);
        return;
      }
    }
    if (_miniAxis == _Axis.x) {
      _miniX.value += d.delta.dx * 0.8;
    } else if (_miniAxis == _Axis.y) {
      if (!_dragging) {
        _dragStart();
        if (!_open) setState(() => _open = true);
      }
      _dragUpdate(d.delta.dy);
    }
  }

  void _miniEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    if (_miniAxis == _Axis.x) {
      if (_miniAcc.dx < -56 || v.dx < -500) {
        _next();
      } else if (_miniAcc.dx > 56 || v.dx > 500) {
        _prev();
      }
      _miniX.springTo(0, spring: kSoftSpring, velocity: v.dx * 0.8);
    } else if (_dragging || _miniAxis == _Axis.y) {
      _dragEnd(v.dy);
    }
    _miniAxis = _Axis.none;
  }

  /* ───────────────────────── artwork gestures (open sheet) ───────────────────────── */

  void _artStart(DragStartDetails _) {
    _artAxis = _Axis.none;
    _artAcc = Offset.zero;
    _artDragging = false;
    _artX.stop();
  }

  void _artUpdate(DragUpdateDetails d) {
    _artAcc += d.delta;
    if (_artAxis == _Axis.none) {
      if (_artAcc.distance < 6) return;
      _artAxis = _artAcc.dx.abs() > _artAcc.dy.abs() ? _Axis.x : _Axis.y;
      if (_artAxis == _Axis.y && _artAcc.dy > 0) {
        _dragStart();
        _artDragging = true;
        _dragUpdate(_artAcc.dy);
      }
      return;
    }
    if (_artAxis == _Axis.x) {
      _artX.value += d.delta.dx * 0.7;
    } else if (_artDragging) {
      _dragUpdate(d.delta.dy);
    }
  }

  void _artEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    if (_artAxis == _Axis.x) {
      if (_artAcc.dx < -60 || v.dx < -400) {
        _next();
      } else if (_artAcc.dx > 60 || v.dx > 400) {
        _prev();
      }
      _artX.springTo(0, spring: kSoftSpring, velocity: v.dx * 0.7);
    } else if (_artAxis == _Axis.y) {
      if (_artDragging) {
        _artDragging = false;
        _dragEnd(v.dy);
      } else if (_artAcc.dy < -35 || v.dy < -250) {
        _setPanel(_Panel.lyrics);
      }
    }
    _artAxis = _Axis.none;
  }

  /* ───────────────────────── actions ───────────────────────── */

  Future<void> _showTrackMenu(dynamic track, {Offset? anchor}) async {
    if (_trackMenuOpen || (track == null && _trackKey == null)) return;
    final Track t = _toTrack(track);
    final player = context.read<PlayerState>();
    _trackMenuOpen = true;
    try {
      final quality = await player.currentPlaybackQuality();
      if (!mounted || player.currentTrack?.id != t.id) return;
      final isLocal = t.source == 'local' || t.id.startsWith('device_');
      await ZenDropdown.showTrackMenu(
        context: context,
        track: t,
        landscape: _landscape,
        anchor: anchor,
        showHeader: !_landscape,
        playbackQuality: quality ?? 'Unavailable',
        onGoToArtist: (!isLocal && t.resolvedArtists.length > 1)
            ? null
            : () => _openArtist(t.artist),
        onGoToAlbum: () => _openAlbum(t),
      );
    } finally {
      _trackMenuOpen = false;
    }
  }

  Future<void> _showVideoQualityMenu(PlayerState player) async {
    if (!_open ||
        !_landscape ||
        !_isVideo ||
        _videoQualityMenuOpen ||
        _changingVideoQuality ||
        !player.canChangeCurrentVideoQuality) {
      return;
    }
    final id = player.currentTrack?.id;
    final selectedHeight = _displayVideoHeight(player.videoSizeNotifier.value);
    _videoQualityMenuOpen = true;
    _setVideoUi(true);
    int? height;
    try {
      height = await ZenDropdown.showCompact<int>(
        context: context,
        selected: selectedHeight,
        options: [
          for (final option in const [360, 480, 720, 1080, 1440, 2160, 4320])
            (value: option, label: '${option}p'),
        ],
      );
    } finally {
      _videoQualityMenuOpen = false;
    }
    if (!mounted) return;
    _pokeVideoUi();
    if (height == null ||
        !_open ||
        !_landscape ||
        id != player.currentTrack?.id ||
        height == selectedHeight) {
      return;
    }

    setState(() => _changingVideoQuality = true);
    try {
      final changed = await player.changeCurrentVideoQuality(height);
      if (!changed && mounted && id == player.currentTrack?.id) {
        IslandNotifier.instance.show(
          IslandNotification(
            id: 'video_quality_unavailable',
            title: 'No compatible stream',
            body: 'Up to ${height}p is unavailable for this video.',
            leading: const Icon(CupertinoIcons.film, color: Colors.white),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _changingVideoQuality = false);
        if (_open && _landscape && _isVideo) _pokeVideoUi();
      }
    }
  }

  int _displayVideoHeight(Size size) =>
      math.min(size.width, size.height).round();

  Widget _landscapeVideoQualityButton(PlayerState player) {
    return ValueListenableBuilder<Size>(
      valueListenable: player.videoSizeNotifier,
      builder: (_, size, _) {
        final height = _displayVideoHeight(size);
        return _SpringButton(
          size: 52,
          label: height > 0 ? 'Video quality, ${height}p' : 'Video quality',
          onTap: () => unawaited(_showVideoQualityMenu(player)),
          child: _vidDisc(
            46,
            _changingVideoQuality
                ? const CupertinoActivityIndicator(
                    color: Colors.white,
                    radius: 9,
                  )
                : height > 0
                ? Text(
                    '${height}p',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : const Icon(
                    CupertinoIcons.film,
                    color: Colors.white,
                    size: 19,
                  ),
          ),
        );
      },
    );
  }

  Track _toTrack(dynamic track) {
    if (track is Track) return track;
    final id = track?.id?.toString() ?? _trackKey ?? '';
    final fromStore = LibraryStore.instance.getTrackById(id);
    if (fromStore != null) return fromStore;
    return Track(
      id: id,
      title: track?.title?.toString() ?? '',
      artist: track?.artist?.toString() ?? '',
      album: track?.album?.toString() ?? '',
      coverUrl: _shownCover ?? (track?.coverUrl as String?) ?? '',
      durationSeconds: (track?.durationSeconds as num?)?.toInt() ?? 0,
    );
  }

  void _toggleLike(dynamic track) {
    final t = _toTrack(track);
    if (t.id.isEmpty) return;
    HapticFeedback.lightImpact();
    if (t.isLocal) {
      unawaited(DeviceMediaService.instance.toggleFavorite(t.id));
      return;
    }
    LibraryStore.instance.toggleLike(t);
  }

  /* ───────────────────────── build ───────────────────────── */

  @override
  Widget build(BuildContext context) {
    final track = context.select<PlayerState, dynamic>((p) => p.currentTrack);
    if (track == null) return const SizedBox.shrink();
    final wasPlaying = _playing;
    _playing = context.select<PlayerState, bool>((p) => p.isPlaying);
    if (wasPlaying && !_playing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _playing) return;
        if (_isVideo) {
          _setVideoUi(true);
        } else if (_panel == _Panel.lyrics) {
          _showChrome();
        }
      });
    } else if (!wasPlaying &&
        _playing &&
        _panel == _Panel.lyrics &&
        !_chromeHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _playing && _panel == _Panel.lyrics && !_chromeHidden) {
          _scheduleIdle();
        }
      });
    }
    _isVideo = context.select<PlayerState, bool>((p) => p.isCurrentVideo);
    _duration = context.select<PlayerState, dynamic>((p) => p.duration);
    bool isFullBleed = false;
    try {
      isFullBleed = context.select<SettingsState, bool>(
        (s) => s.fullBleedArtworkPlayer,
      );
    } catch (_) {
      isFullBleed = SettingsState.instance.fullBleedArtworkPlayer;
    }
    if (!_isVideo && !_reduceMotion && (_motionUrl?.isNotEmpty ?? false)) {
      isFullBleed = true;
    }
    final player = context.read<PlayerState>();

    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);

    // Orientation: set BEFORE _syncTrack / the builders read it. On rotation
    // with a panel open, re-sync dock / body state (portrait docks the cover,
    // landscape never does).
    final land = size.width > size.height;
    if (land != _landscape) {
      _landscape = land;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncSystemUiForOrientation(land && (_open || _sheet.value > 0.05));
        final inPanel = _panel != _Panel.art;
        final dockTarget = (!land && inPanel) ? 1.0 : 0.0;
        // spring the dock instead of jumping: pause-scale, radius and halo
        // all follow it, so nothing pops during the rotation
        if (_open && !_reduceMotion && _dock.value != dockTarget) {
          _dock.springTo(dockTarget, spring: _kRotDockSpring, velocity: 0);
        } else {
          _dock.value = dockTarget;
        }
        if (_open && !_reduceMotion && land && inPanel) {
          _bodyIn.value = 0;
          _bodyIn.springTo(1.0, spring: _kRotDockSpring, velocity: 0);
        } else {
          _bodyIn.value = inPanel ? 1.0 : 0.0;
        }
        _bodyShowing = inPanel && _open;
        if (inPanel) setState(() => _bodyPanel = _panel);
      });
    }

    _syncTrack(track);
    if (_open &&
        _panel == _Panel.art &&
        !_reduceMotion &&
        (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
            AppLifecycleState.resumed) {
      _resolveTrackMotion(track);
    }
    _ensureBleed();
    _syncPlaying(_playing);

    // pre-mount the sheet once, so opening never builds it mid-animation
    _warmTimer ??= Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _warm = true);
    });

    _travel = size.height * _kSheetStartY; // sheet follows the finger 1:1

    final isExpanded = _open || _sheet.value > 0.05 || _docked;

    return PopScope(
      canPop: !isExpanded,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_landscape && _isVideo) {
          _exitLandscapeToPortrait();
          return;
        }
        if (_docked) {
          _setPanel(_Panel.art);
        } else if (_open || _sheet.value > 0.05) {
          _close();
        }
      },
      child: SizedBox.expand(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _buildScrim(),
            _buildMini(player, track, safe),
            _buildSheet(player, track, size, safe, isFullBleed),
            _buildArtOverlay(player, track, size, safe, isFullBleed),
            _buildNotifOverlay(size, safe),
          ],
        ),
      ),
    );
  }

  Widget _buildNotifOverlay(Size size, EdgeInsets safe) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _sheet,
      builder: (_, child) =>
          (_open || _sheet.value > 0.15) ? child! : const SizedBox.shrink(),
      child: IslandNotificationOverlay(
        topOffset: size.width > size.height
            ? math.max(12.0, safe.top + 8.0)
            : math.max(54.0, safe.top + 4.0) + 46.0 + 8.0,
      ),
    ),
  );

  Widget _buildScrim() => Positioned.fill(
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: _sheet,
        builder: (_, _) {
          final t = _sheet.value.clamp(0.0, 1.0);
          if (t <= 0.001) return const SizedBox.shrink();
          return ColoredBox(
            // ease-in: no early dark ramp
            color: Colors.black.withValues(
              alpha: _kScrimMax * Curves.easeIn.transform(t),
            ),
          );
        },
      ),
    ),
  );

  /* ───────────────────────── MINI PLAYER (Apple Music glass pill) ───────────────────────── */

  double _miniOpacity(double t) {
    final x = (t / _kMiniFadeSpan).clamp(0.0, 1.0);
    return 1 - x * x * (3 - 2 * x);
  }

  _MiniGeo _miniGeo(EdgeInsets safe) => _MiniGeo(
    widget.dockProgress.clamp(0.0, 1.0),
    widget.miniBottomOffset + safe.bottom,
    musicWidth: LiquidGlassController.instance.musicDock.value
        ? MediaQuery.sizeOf(context).width
        : null,
  );

  Widget _buildMini(PlayerState player, dynamic track, EdgeInsets safe) {
    final g = _miniGeo(safe);
    final dp = g.dp;
    final glyph = LiquidGlassController.instance.musicDock.value
        ? 24.0
        : lerpDouble(22.0, 24.0, dp)!;

    final pill = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openSheet(),
      onPanStart: _miniStart,
      onPanUpdate: _miniUpdate,
      onPanEnd: _miniEnd,
      onPanCancel: () => _miniEnd(DragEndDetails()),
      child: AppleGlass(
        borderRadius: BorderRadius.circular(g.h / 2),
        rimScale: 0.42,
        child: ListenableBuilder(
          listenable: LiquidGlassController.instance,
          builder: (context, _) {
            final fg = LiquidGlassController.instance.miniPlayerForeground;
            return Padding(
              // Balanced left inset for the capsule curve, perfectly aligned with artRect
              padding: EdgeInsets.only(left: g.insetLeft, right: 10),
              child: Row(
                children: [
                  Expanded(
                    child: AnimatedBuilder(
                      animation: _miniX,
                      builder: (_, _) => Transform.translate(
                        offset: Offset(_miniX.value, 0),
                        child: Row(
                          children: [
                            // The overlay draws the (single) cover while the
                            // sheet is open / opening, so this one hides then.
                            // It keeps its size, so the text never shifts.
                            AnimatedBuilder(
                              animation: _sheet,
                              builder: (_, child) => Opacity(
                                opacity: (_open || _sheet.value > 0.001)
                                    ? 0.0
                                    : 1.0,
                                child: child,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    _kRadiusMini,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.24,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    _kRadiusMini,
                                  ),
                                  child: ValueListenableBuilder<double?>(
                                    valueListenable: player.videoAspectNotifier,
                                    builder: (_, aspect, _) {
                                      final ar = _isVideo
                                          ? _clampAr(aspect ?? (16 / 9))
                                          : 1.0;
                                      final w = g.artW(ar);
                                      return SizedBox(
                                        width: w,
                                        height: g.art,
                                        child: XfadeLayer(
                                          incoming:
                                              (_open || _sheet.value > 0.001)
                                              ? CoverImage(
                                                  (track.coverUrl as String?) ??
                                                      '',
                                                )
                                              : _TrackMediaView(
                                                  player: player,
                                                  coverUrl:
                                                      (track.coverUrl
                                                          as String?) ??
                                                      '',
                                                  isVideo: _isVideo,
                                                  videoFit: BoxFit.cover,
                                                  isMini: true,
                                                ),
                                          outgoing: (s) =>
                                              CoverImage(s.from.coverUrl),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: _kMiniGap),
                            Expanded(
                              child: RightEdgeFade(
                                child: _miniText(track, dp, fg),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  PressableScale(
                    onTap: player.togglePlay,
                    scale: 0.88,
                    child: SizedBox(
                      width: 36,
                      height: _kMiniBtn,
                      child: _PlayGlyph(
                        playing: _playing,
                        size: glyph,
                        color: fg,
                      ),
                    ),
                  ),
                  // next button: collapses to zero width in compact mode
                  ClipRect(
                    child: Align(
                      alignment: Alignment.centerRight,
                      widthFactor: dp,
                      child: Opacity(
                        opacity: dp,
                        child: PressableScale(
                          onTap: _next,
                          scale: 0.88,
                          child: SizedBox(
                            width: 36,
                            height: _kMiniBtn,
                            child: Center(
                              child: SpringPop(
                                pulse: _nextPulse,
                                dx: 8,
                                scale: 0.14,
                                child: Icon(
                                  CupertinoIcons.forward_fill,
                                  color: fg,
                                  size: glyph,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    return Positioned(
      left: g.side,
      right: g.side,
      bottom: g.bottom,
      height: g.h,
      child: AnimatedSlide(
        offset: widget.hideMini ? const Offset(0, 3.5) : Offset.zero,
        duration: _reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 230),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: widget.hideMini ? 0.0 : 1.0,
          duration: _reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedBuilder(
            animation: _sheet,
            child: pill,
            builder: (_, child) {
              final t = _sheet.value.clamp(0.0, 1.0);
              final o = _miniOpacity(t);
              return IgnorePointer(
                ignoring: widget.hideMini || (!_dragging && t > 0.3),
                child: Opacity(
                  opacity: o,
                  child: Transform.translate(
                    offset: Offset(0, 14 * (1 - o)),
                    child: Transform.scale(
                      scale: 1 - 0.04 * (1 - o),
                      child: child,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _miniText(dynamic track, double dp, [Color color = Colors.white]) {
    final titleSize = lerpDouble(13.0, 14.0, dp)!;
    final artistSize = lerpDouble(11.5, 12.0, dp)!;

    final artistString = track is Track
        ? track.artist
        : MediaNormalizer.formatArtists(track?.artist?.toString());

    final titleText = track is Track
        ? track.compactTitle
        : MediaNormalizer.cleanCompactTitle(track?.title?.toString());
    final titleStyle = TextStyle(
      fontFamily: 'SF Pro',
      color: color,
      fontSize: titleSize,
      height: 1.2,
      fontWeight: FontWeight.w500,
      letterSpacing: -0.15,
    );
    final artistStyle = TextStyle(
      fontFamily: 'SF Pro',
      color: color.withValues(alpha: 0.65),
      fontSize: artistSize,
      height: 1.2,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CrossfadeTypewriterText(
          text: titleText,
          outgoingText: (s) => s.from.compactTitle,
          style: titleStyle,
          idleChild: SwapText(titleText, dir: _dir, style: titleStyle),
        ),
        CrossfadeTypewriterText(
          text: artistString,
          outgoingText: (s) => s.from.artist,
          style: artistStyle,
          idleChild: SwapText(artistString, dir: _dir, style: artistStyle),
        ),
      ],
    );
  }

  /* ───────────────────────── ARTWORK OVERLAY (the ONE morphing cover) ───────────────────────── */

  ({double w, double h}) _dockSize(double targetAr) {
    if (!_isVideo) return (w: 58.0, h: 58.0);
    if (targetAr >= 1.0) {
      const h = 46.0;
      return (w: (h * targetAr).clamp(58.0, 84.0), h: h);
    }
    return (w: (58.0 * targetAr).clamp(28.0, 58.0), h: 58.0);
  }

  Widget _buildArtOverlay(
    PlayerState player,
    dynamic track,
    Size size,
    EdgeInsets safe,
    bool isFullBleed,
  ) {
    return ValueListenableBuilder<double?>(
      valueListenable: player.videoAspectNotifier,
      builder: (context, aspect, _) {
        final targetAr = _isVideo ? _clampAr(aspect ?? (16 / 9)) : 1.0;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetAr),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          builder: (context, ar, _) {
            final url =
                ((_shownCover?.isNotEmpty == true
                    ? _shownCover
                    : (track?.coverUrl as String?))) ??
                '';
            final currentKey = ValueKey<String>(
              'cover-$url-${_isVideo ? 'v' : 'a'}',
            );

            final land = size.width > size.height;
            final landVideo = land && _isVideo;
            final hasMotionCover =
                !_isVideo &&
                !_reduceMotion &&
                (_motionUrl?.isNotEmpty ?? false);
            final bleed = isFullBleed && !_isVideo;
            final mini = _miniGeo(safe).artRect(size, ar);
            // Landscape: video flies out to FULL SCREEN, normal songs to the
            // square slot on the left. Portrait is unchanged.
            final rawTargetBig = _isVideo
                ? (land
                      ? _videoFullRect(size, ar)
                      : _videoBigRect(size, safe, ar))
                : land
                ? _landscapeArtRect(size, safe)
                : (hasMotionCover
                      ? _motionHeroRect(size, safe)
                      : (bleed
                            ? _bleedRect(size, safe)
                            : _bigOrFallback(size, safe)));
            return TweenAnimationBuilder<Rect?>(
              tween: RectTween(end: rawTargetBig),
              duration: _isVideo || _reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 340),
              curve: Curves.easeOutCubic,
              builder: (context, animRect, _) {
                final targetBig = animRect ?? rawTargetBig;
                final dockSz = _dockSize(targetAr);
                final dockH = dockSz.h;
                final dockW = dockSz.w;
                final headerInset = !land
                    ? _PortraitAudioGeo(size, safe).controlInset
                    : 24.0;
                final dockTop = safe.top + 28 + (58.0 - dockH) / 2;
                final docked = Rect.fromLTWH(
                  headerInset,
                  dockTop,
                  dockW,
                  dockH,
                );
                final big = targetBig.size;

                final media = _TrackMediaView(
                  player: player,
                  coverUrl: url,
                  isVideo: _isVideo,
                  videoFit: BoxFit.contain,
                  motionActive: _open && _panel == _Panel.art && !_reduceMotion,
                  motionUrl: _motionUrl,
                );

                final cover = RepaintBoundary(
                  child: SizedBox(
                    width: big.width,
                    height: big.height,
                    child: XfadeLayer(
                      motion: true,
                      incoming: AnimatedSwitcher(
                        duration:
                            CrossfadeController.instance.session.value != null
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, anim) {
                          final incoming = child.key == currentKey;
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: Offset(
                                  (incoming ? 0.08 : -0.08) * _dir,
                                  0,
                                ),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          );
                        },
                        child: SizedBox.expand(
                          key: currentKey,
                          child: bleed
                              ? BleedArtworkImage(
                                  art: _isVideo ? null : _bleedArt,
                                  plain: media,
                                  dock: _dock,
                                  sheet: _sheet,
                                  preferPlain: hasMotionCover,
                                  bottomFadeOnly: hasMotionCover,
                                )
                              : media,
                        ),
                      ),
                      outgoing: (s) {
                        final a = bleed
                            ? BleedArtworkService.instance.peek(
                                _artworkUrl(s.from.coverUrl, s.from.id),
                              )
                            : null;
                        return a != null &&
                                _dock.value < 0.05 &&
                                _sheet.value > 0.92
                            ? RawImage(
                                image: a.image,
                                fit: BoxFit.fill,
                                filterQuality: FilterQuality.medium,
                              )
                            : CoverImage(s.from.coverUrl);
                      },
                    ),
                  ),
                );

                final bool fluidMesh = SettingsState.instance.fluidMeshBg;
                final glowColor = fluidMesh
                    ? (_bleedArt?.average ??
                          (_palette.isNotEmpty
                              ? _palette.first
                              : const Color(0xFFB4123A)))
                    : Colors.transparent;
                final glow = RepaintBoundary(
                  child: Center(
                    child: Container(
                      width: big.width * 0.88,
                      height: big.height * 0.88,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(big.width * 0.44),
                        boxShadow: [
                          BoxShadow(
                            color: glowColor.withValues(alpha: 0.5),
                            blurRadius: 60,
                            spreadRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
                final shadow = RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 32,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                  ),
                );

                return Positioned.fill(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      _sheet,
                      _dock,
                      _pause,
                      _artX,
                      _press,
                      _rot,
                    ]),
                    child: cover,
                    builder: (context, child) {
                      final t = _sheet.value.clamp(0.0, 1.0);
                      final d = _dock.value.clamp(0.0, 1.0).toDouble();

                      final dest = Rect.lerp(targetBig, docked, d)!;
                      final tgt = Rect.lerp(_rotFrom ?? dest, dest, _rotRaw)!;
                      _curRect = tgt;
                      final px = Curves.easeOutQuad.transform(t);
                      final sp = (t + px) / 2;
                      var cx = lerpDouble(mini.center.dx, tgt.center.dx, px)!;
                      var cy = lerpDouble(mini.center.dy, tgt.center.dy, t)!;
                      final rotT = _rotFrom == null ? 0.0 : 1.0 - _rotRaw;
                      final rotAng = _rotA0 * rotT;
                      if (rotT != 0.0) {
                        final nc = size.center(Offset.zero);
                        final vx = cx - nc.dx, vy = cy - nc.dy;
                        final cs = math.cos(rotAng), sn = math.sin(rotAng);
                        cx = nc.dx + vx * cs - vy * sn;
                        cy = nc.dy + vx * sn + vy * cs;
                      }

                      // landscape video lands edge to edge: radius melts to 0
                      final movingVideoRadius = _isVideo && _rotFrom != null
                          ? lerpDouble(
                              _rotFromVideoLand ? 0 : 10,
                              landVideo ? 0 : 10,
                              _rotV,
                            )
                          : null;
                      final radius = lerpDouble(
                        _kRadiusMini,
                        movingVideoRadius ??
                            (landVideo
                                ? 0.0
                                : lerpDouble(
                                    _kRadiusBig,
                                    _isVideo ? 6.0 : _kRadiusDocked,
                                    d,
                                  )!),
                        t,
                      )!;

                      final pauseValue = bleed ? 1.0 : _pause.value;
                      final pressValue = bleed ? 1.0 : _press.value;
                      final pauseScale = (landVideo || bleed)
                          ? 1.0
                          : ((1 - (1 - pauseValue) * (1 - d) * t) * pressValue);
                      final dx = _artX.value * t * (1 - d);

                      final ww = lerpDouble(mini.width, tgt.width, sp)!;
                      final hh = lerpDouble(mini.height, tgt.height, sp)!;
                      final geomScale = math.max(
                        ww / big.width,
                        hh / big.height,
                      );
                      final s = geomScale * pauseScale;
                      final m =
                          Matrix4.translationValues(cx + dx, cy, 0) *
                          Matrix4.rotationZ(rotAng) *
                          Matrix4.diagonal3Values(s, s, 1) *
                          Matrix4.translationValues(
                            -big.width / 2,
                            -big.height / 2,
                            0,
                          );

                      final pauseHalo = bleed
                          ? 1.0
                          : _smooth((pauseValue - _kPaused) / (1 - _kPaused));
                      final haloO = landVideo
                          ? 0.0
                          : (_smooth((t - 0.9) / 0.1) *
                                    (1 - _smooth(d / 0.12)) *
                                    pauseHalo *
                                    _smooth((_rotV - 0.55) / 0.45))
                                .clamp(0.0, 1.0)
                                .toDouble();

                      final skipClip = bleed && d < 0.05 && t > 0.9;
                      // Landscape video: keep the rotating video hero fully
                      // opaque during the flight (no full-screen saveLayer
                      // crossfade with a second live video texture), then hand
                      // off cleanly to _landscapeVideo at the exact destination.
                      final coverFade = landVideo
                          ? (t < 0.98
                                ? 1.0 - _smooth((t - 0.78) / 0.20)
                                : (_rotFrom != null && _rotV < 0.98 ? 1.0 : 0.0))
                          : 1.0;
                      final hidden =
                          (!_open && t <= 0.001) ||
                          (landVideo && coverFade <= 0.002);

                      return Offstage(
                        offstage: hidden,
                        child: Opacity(
                          opacity: coverFade,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                key: const ValueKey('halo'),
                                left: targetBig.left,
                                top: targetBig.top,
                                width: big.width,
                                height: big.height,
                                child: Transform.translate(
                                  offset: Offset(
                                    cx + dx - targetBig.center.dx,
                                    cy - targetBig.center.dy,
                                  ),
                                  child: IgnorePointer(
                                    child: Opacity(
                                      opacity: haloO,
                                      child: bleed ? glow : shadow,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                key: const ValueKey('cover'),
                                left: 0,
                                top: 0,
                                width: big.width,
                                height: big.height,
                                child: Transform(
                                  transform: m,
                                  child: IgnorePointer(
                                    ignoring: t < 0.95 || landVideo,
                                    child: Semantics(
                                      button: true,
                                      label: _docked
                                          ? 'Show album art'
                                          : 'Show lyrics',
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapDown: (_) {
                                          if ((!bleed || _docked) &&
                                              !_isVideo) {
                                            _press.springTo(
                                              0.94,
                                              spring: _kPressSpring,
                                            );
                                          }
                                        },
                                        onTapUp: (_) => _press.springTo(
                                          1,
                                          spring: _kReleaseSpring,
                                        ),
                                        onTapCancel: () => _press.springTo(
                                          1,
                                          spring: _kReleaseSpring,
                                        ),
                                        onTap: () {
                                          if (_docked) {
                                            _setPanel(_Panel.art);
                                            return;
                                          }
                                          if (_isVideo)
                                            return; // In art mode, video doesn't flip on tap
                                          _setPanel(_Panel.lyrics);
                                        },
                                        // landscape: the cover never docks, so swipe-to-skip stays on
                                        onPanStart: (_docked && !land)
                                            ? null
                                            : _artStart,
                                        onPanUpdate: (_docked && !land)
                                            ? null
                                            : _artUpdate,
                                        onPanEnd: (_docked && !land)
                                            ? null
                                            : _artEnd,
                                        onPanCancel: (_docked && !land)
                                            ? null
                                            : () => _artEnd(DragEndDetails()),
                                        child: ClipRRect(
                                          clipper: _WindowClipper(
                                            Size(
                                              ww / geomScale,
                                              hh / geomScale,
                                            ),
                                            radius / s,
                                          ),
                                          clipBehavior: skipClip
                                              ? Clip.none
                                              : Clip.antiAlias,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              child!,
                                              if (!_isVideo &&
                                                  !bleed &&
                                                  t > 0.85 &&
                                                  s > 0.001)
                                                IgnorePointer(
                                                  child: Center(
                                                    child: SizedBox(
                                                      width: ww / geomScale,
                                                      height: hh / geomScale,
                                                      child: DecoratedBox(
                                                        decoration: BoxDecoration(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                radius / s,
                                                              ),
                                                          border: Border.all(
                                                            color: Colors.white
                                                                .withValues(
                                                                  alpha: 0.13,
                                                                ),
                                                            width: 0.5 / s,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              if (_isVideo && !land && t > 0.85)
                                                Positioned(
                                                  left: 12,
                                                  top: 12,
                                                  child: Opacity(
                                                    opacity:
                                                        ((((t - 0.85) / 0.15) *
                                                                    (1 -
                                                                        d *
                                                                            2.5)) *
                                                                _smooth(
                                                                  (_rotV -
                                                                          0.7) /
                                                                      0.3,
                                                                ))
                                                            .clamp(0.0, 1.0),
                                                    child: _SpringButton(
                                                      size: 42,
                                                      label:
                                                          'Expand video to landscape',
                                                      onTap:
                                                          _expandVideoToLandscape,
                                                      child: _vidDisc(
                                                        38,
                                                        const _BracketIcon(
                                                          size: 18,
                                                          color: Colors.white,
                                                          collapse: false,
                                                        ),
                                                      ),
                                                    ),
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
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /* ───────────────────────── FULL SHEET ───────────────────────── */

  Widget _buildSheet(
    PlayerState player,
    dynamic track,
    Size size,
    EdgeInsets safe,
    bool isFullBleed,
  ) {
    final bool fluidMesh = SettingsState.instance.fluidMeshBg;
    // Built ONCE per setState; the builders below reuse these instances.
    final backdrop = IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            // One opaque, artwork-derived field behind every player panel.
            // Pause flow animation strictly while the sheet/dock is sliding so
            // the RepaintBoundary stays a cached GPU texture for 60/120fps.
            if (fluidMesh)
              ValueListenableBuilder<bool>(
                valueListenable: _dockGliding,
                builder: (_, gliding, _) => AnimatedBuilder(
                  animation: Listenable.merge([_sheet, _rot]),
                  builder: (_, _) => ClipRect(
                    child: BleedBackdrop(
                      coverUrl: _bleedUrl,
                      trackId: track.id.toString(),
                      art: _bakeFailed ? null : _bleedArt,
                      pending:
                          _bleedArt == null &&
                          _bleedUrl.isNotEmpty &&
                          (!_bakeFailed || _nextBakeRetryAt != null),
                      flowEnabled:
                          !_reduceMotion &&
                          !gliding &&
                          !_sheet.isAnimating &&
                          !_rot.isAnimating &&
                          _sheet.value > 0.99,
                      managedArtwork: true,
                    ),
                  ),
                ),
              ),
            if (fluidMesh)
              AnimatedOpacity(
                opacity: _panel != _Panel.lyrics ? 0.42 : 0.28,
                duration: _reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                child: const ColoredBox(color: Colors.black),
              ),
          ],
        ),
      ),
    );
    final column = RepaintBoundary(
      child: _sheetColumn(player, track, safe, size, isFullBleed),
    );

    // Leaving the black landscape video: fade the black out instead of
    // snapping to the portrait backdrop.
    final veil = IgnorePointer(
      child: AnimatedBuilder(
        animation: _rot,
        builder: (_, _) {
          final a = _rotFromVideoLand ? 1.0 - _smooth(_rotV / 0.55) : 0.0;
          return Opacity(
            opacity: a,
            child: const ColoredBox(color: Colors.black),
          );
        },
      ),
    );

    // CONSTANT tree shape: the Opacity is ALWAYS present.
    final backdropLayer = AnimatedBuilder(
      animation: _sheet,
      child: backdrop,
      builder: (_, c) => Opacity(
        opacity: _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()),
        child: c,
      ),
    );

    // ClipRect: the sheet is exactly ONE rectangle, nothing can peek out of
    // its edges while it moves.
    final sheetBody = ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [backdropLayer, veil, column],
      ),
    );

    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _sheet,
        builder: (context, _) {
          final t = _sheet.value.clamp(0.0, 1.0).toDouble();
          final visible = _open || t > 0.001;
          if (!visible && !_warm) return const SizedBox.shrink();

          final y =
              (1 - t) * _travel; // starts 30% from bottom, 1:1 with the finger

          return TickerMode(
            enabled: visible,
            child: Offstage(
              offstage: !visible,
              child: IgnorePointer(
                ignoring: t < 0.02,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {}, // absorb taps: no click-through
                  child: Transform.translate(
                    offset: Offset(0, y),
                    child: sheetBody,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Top stop is tiny so the first row is never faded out. The child sits in
  /// its own RepaintBoundary so the mask never forces the list to re-raster.
  Widget _edgeFade(
    Widget child, {
    double topStop = 0.012,
    double bottomStop = 0.93,
  }) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [0, topStop, bottomStop, 1],
      ).createShader(r),
      child: RepaintBoundary(child: child),
    );
  }

  /// Scroll-to-dismiss for LYRICS only: pulling down past the top with a
  /// FINGER drags the sheet. (The queue does not dismiss any more.)
  Widget _dismissOnOverscroll(Widget child) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (_reordering || _landscape) return false;
        if (n is OverscrollNotification &&
            n.overscroll < 0 &&
            n.dragDetails != null) {
          if (!_dragging) _dragStart();
          _dragUpdate(-n.overscroll);
          return true;
        }
        if (n is ScrollEndNotification && _dragging) {
          _dragEnd(n.dragDetails?.velocity.pixelsPerSecond.dy ?? 0);
        }
        return false;
      },
      child: child,
    );
  }

  /// Lyrics fade completely out right above the seekbar. When the controls
  /// hide, the fade opens up to the bottom edge again. The lyrics sit in a
  /// RepaintBoundary, so animating the mask never re-rasters the lyrics.
  Widget _lyricsFade(Widget child) {
    return AnimatedBuilder(
      animation: _chrome,
      child: RepaintBoundary(child: child),
      builder: (_, c) {
        final h = _chrome.value.clamp(0.0, 1.0).toDouble();
        final end = lerpDouble(_lyricsFadeEnd, 1.0, h)!;
        final mid = lerpDouble(_lyricsFadeEnd - 0.03, 0.94, h)!;
        final start = lerpDouble(_lyricsFadeEnd - 0.08, 0.86, h)!;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Color(0x73000000),
              Colors.transparent,
            ],
            stops: [0, 0.008, start, mid, end],
          ).createShader(r),
          child: c,
        );
      },
    );
  }

  Widget _panelBody(dynamic track) {
    switch (_bodyPanel) {
      case _Panel.art:
        // empty: the artwork itself is drawn (and animated) by the overlay
        return const SizedBox.expand(key: ValueKey('art'));
      case _Panel.lyrics:
        final lyricsOwnerKey = context.select<PlayerState, String?>(
          (p) => p.lyricsTrackId,
        );
        final resolvedLyricsKey = lyricsOwnerKey ?? _trackKey;
        return RepaintBoundary(
          key: const ValueKey('lyrics-body'),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 460),
            transitionBuilder: (child, anim) {
              final isIncoming =
                  child.key == ValueKey('lyrics-$resolvedLyricsKey');
              if (!isIncoming) {
                final outFade = CurvedAnimation(
                  parent: anim,
                  curve: const Interval(0.55, 1.0, curve: Curves.easeOut),
                );
                return FadeTransition(opacity: outFade, child: child);
              }
              final inFade = CurvedAnimation(
                parent: anim,
                curve: const Interval(0.45, 1.0, curve: Curves.easeOutCubic),
              );
              final inSlide = Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(inFade);
              return FadeTransition(
                opacity: inFade,
                child: SlideTransition(position: inSlide, child: child),
              );
            },
            layoutBuilder: (cur, prev) =>
                Stack(fit: StackFit.expand, children: [...prev, ?cur]),
            child: KeyedSubtree(
              key: ValueKey('lyrics-$resolvedLyricsKey'),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onPanelScroll,
                child: _dismissOnOverscroll(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _dockGliding,
                      child: widget.lyricsBuilder != null
                          ? _lyricsFade(widget.lyricsBuilder!(context))
                          : LyricsSheet(
                              immersiveListenable: _lyricsImmersive,
                              lockTrackId: lyricsOwnerKey,
                              bottomControlsInset: _lyricsBottomInset,
                              horizontalControlsInset: _lyricsControlInset,
                              lyricsFadeBuilder: _lyricsFade,
                            ),
                      builder: (_, gliding, lyrics) => TickerMode(
                        enabled: _open,
                        child: lyrics!,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      case _Panel.queue:
        // NO _dismissOnOverscroll here: pulling the queue down must never
        // close the player.
        return RepaintBoundary(
          key: const ValueKey('queue-body'),
          child: KeyedSubtree(
            key: const ValueKey('queue'),
            child: NotificationListener<ScrollNotification>(
              onNotification: _onPanelScroll,
              child: _edgeFade(
                QueuePanel(
                  onJumpTo: _jumpTo,
                  onPlayHistory: _playHistory,
                  onGoToArtist: widget.onGoToArtist,
                  onReorderingChanged: (v) => _reordering = v,
                ),
              ),
            ),
          ),
        );
    }
  }

  /// Fades [child] with the `_dock` spring. Opacity only: no layout happens
  /// during the glide. CONSTANT TREE SHAPE: the child is ALWAYS mounted
  /// (Opacity 0.0 skips painting but keeps the subtree alive).
  Widget _dockFade({
    bool inverse = false,
    double from = 0.0,
    bool withSheet = false, // also multiply by the sheet's own fade-in
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: withSheet ? Listenable.merge([_dock, _sheet]) : _dock,
      child: child,
      builder: (_, c) {
        final d = _dock.value.clamp(0.0, 1.0).toDouble();
        var f = inverse
            ? (((1 - d) - from) / (1 - from)).clamp(0.0, 1.0)
            : ((d - from) / (1 - from)).clamp(0.0, 1.0);
        if (withSheet) {
          f *= _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble());
        }
        f = f.clamp(0.0, 1.0).toDouble();
        return IgnorePointer(
          ignoring: f < 0.6,
          child: Opacity(opacity: f, child: c),
        );
      },
    );
  }

  /// Fades the heavy lyrics / queue body with `_bodyIn` (rises only after the
  /// cover has docked) and with its own steep sheet curve (gone by 70% open,
  /// so a closing swipe never paints it). Opacity 0 = NOT painted at all.
  Widget _bodyFade({required Widget child}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_bodyIn, _sheet, _rot]),
      child: child,
      builder: (_, c) {
        // the heavy body rotates too, but only fades in once it is mostly there
        final rs = _smooth((_rotV - 0.25) / 0.5);
        final f =
            _bodyIn.value.clamp(0.0, 1.0).toDouble() *
            _bodyAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()) *
            rs;
        return _applyMorph(
          _Slot.body,
          IgnorePointer(
            ignoring: f < 0.6,
            child: Opacity(opacity: f, child: c),
          ),
        );
      },
    );
  }

  /// Glides the bottom controls away (and back) with the `_chrome` spring.
  /// Constant tree shape: controls stay mounted.
  Widget _chromeCollapse({required Widget child}) {
    return AnimatedBuilder(
      animation: _chrome,
      child: child,
      builder: (_, c) {
        final h = _chrome.value.clamp(0.0, 1.0).toDouble();
        return IgnorePointer(
          ignoring: h > 0.35,
          child: RepaintBoundary(
            child: Opacity(
              opacity: (1 - h).clamp(0.0, 1.0),
              child: c,
            ),
          ),
        );
      },
    );
  }

  /// Fades a (small) widget with the sheet's own fade-in. Constant tree shape.
  Widget _sheetFade({required Widget child}) {
    return AnimatedBuilder(
      animation: _sheet,
      child: child,
      builder: (_, c) => Opacity(
        opacity: _sheetAlpha(_sheet.value.clamp(0.0, 1.0).toDouble()),
        child: c,
      ),
    );
  }

  /// Plain fade following `_chrome`.
  Widget _chromeFade({required Widget child}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_chrome, _rot]),
      child: child,
      builder: (_, c) => Opacity(
        opacity: ((1 - _chrome.value) * _rotStage(0.25))
            .clamp(0.0, 1.0)
            .toDouble(),
        child: c,
      ),
    );
  }

  /// Staggered rise-in of the controls as the sheet opens (and the reverse on
  /// close). [begin] is the sheet progress at which this element starts.
  Widget _rise({required double begin, required Widget child}) {
    final slot = _slotOf(begin);
    return AnimatedBuilder(
      animation: Listenable.merge([_sheet, _rot]),
      child: child,
      builder: (_, c) {
        final t = _sheet.value.clamp(0.0, 1.0);
        final v = ((t - begin) / (1 - begin)).clamp(0.0, 1.0);
        final e = Curves.easeOutCubic.transform(v);
        return _applyMorph(
          slot,
          Opacity(
            opacity: e,
            child: Transform.translate(
              offset: Offset(0, (1 - e) * 22),
              child: c,
            ),
          ),
        );
      },
    );
  }

  /// Blocks taps on empty gaps around visible bottom controls from falling
  /// through to underlying lyrics lines.
  Widget _bottomControlsHitShield({
    required Listenable animation,
    required bool Function() isActive,
  }) {
    return AnimatedBuilder(
      animation: animation,
      builder: (_, child) => IgnorePointer(ignoring: !isActive(), child: child),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        onDoubleTap: () {},
        onLongPress: () {},
      ),
    );
  }

  /// Soft shade behind the bottom controls (lyrics mode only).
  Widget _bottomBlur(double height, bool on) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          child: _chromeFade(
            child: const RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x00000000),
                      Color(0x12000000),
                      Color(0x30000000),
                    ],
                    stops: [0.0, 0.6, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheetColumn(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
    bool isFullBleed,
  ) {
    // ── LANDSCAPE: left artwork (drawn by the overlay) + right pane, or a
    // full-screen video. Same pointer Listener so the controls logic is shared.
    if (_landscape) {
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: (e) => _onPointerEnd(e, up: true),
        onPointerCancel: (e) => _onPointerEnd(e, up: false),
        child: _landscapeContent(player, track, safe, size),
      );
    }

    final isLyrics = _panel == _Panel.lyrics;
    final isQueue = _panel == _Panel.queue;
    // layout follows the MOUNTED body, so a fading-out queue never jumps
    // over the controls while it disappears
    final isQueueBody = _bodyPanel == _Panel.queue;

    final blurH = 300.0 + safe.bottom;

    // Vertical rhythm (bottom → top), anchored above the last row:
    //
    //   [ last row: Studio FX · Lyrics · Queue ]
    //        ↕ _kRowGap
    //   [ Previous · Play/Pause · Next ]
    //        ↕ _kRowGap
    //   [ seekbar + times ]
    //        ↕ gMeta
    //   [ title / artist row ]   (art mode only)
    final geo = _PortraitAudioGeo(size, safe);
    // All portrait players (audio & video) share the new reference layout.
    final transportH = geo.transportH;
    final blockBottomInset = geo.blockBottom;
    final rowGap = geo.rowGap;
    final seekH = geo.seekH;
    final dockedBlockH = seekH + rowGap + transportH;
    final queueReserve = blockBottomInset + dockedBlockH + 8;
    final controlInset = geo.controlInset;

    // lyrics finish fading just above the seekbar
    final regionTop = safe.top + 97;
    final regionH = math.max(1.0, size.height - regionTop);
    final dockedControlsTop = size.height - blockBottomInset - dockedBlockH;
    _lyricsFadeEnd = ((dockedControlsTop - 4 - regionTop) / regionH)
        .clamp(0.5, 0.98)
        .toDouble();
    _lyricsBottomInset = blockBottomInset + dockedBlockH + 14;
    _lyricsControlInset = controlInset;

    final middleRegion = Expanded(
      child: AnimatedBuilder(
        animation: _chrome,
        builder: (_, child) {
          final h = _chrome.value.clamp(0.0, 1.0).toDouble();
          return Padding(
            padding: EdgeInsets.only(
              top: isQueueBody ? 4 : 0,
              // controls shown: the list stops above them. Controls hidden:
              // the list grows to the bottom edge. Never content under them.
              bottom: isQueueBody ? lerpDouble(queueReserve, 0, h)! : 0,
            ),
            child: child,
          );
        },
        child: SizedBox.expand(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: isQueueBody ? null : (_) => _dragStart(),
            onVerticalDragUpdate: isQueueBody
                ? null
                : (d) => _dragUpdate(d.delta.dy),
            onVerticalDragEnd: isQueueBody
                ? null
                : (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
            onVerticalDragCancel: isQueueBody ? null : () => _dragEnd(0),
            child: RepaintBoundary(
              // Body appears only AFTER the cover has docked (see _showBody),
              // so the glide itself never paints lyrics / queue.
              child: _bodyFade(
                child: AnimatedSwitcher(
                  // art <-> panel swaps are instant; only lyrics <-> queue
                  // cross-fades.
                  duration: Duration(milliseconds: _instantSwap ? 0 : 200),
                  transitionBuilder: (c, a) =>
                      FadeTransition(opacity: a, child: c),
                  layoutBuilder: (cur, prev) =>
                      Stack(fit: StackFit.expand, children: [...prev, ?cur]),
                  child: _panelBody(track),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final grabber = _sheetFade(
      child: Center(
        child: SizedBox(
          width: 140,
          child: Semantics(
            button: true,
            label: 'Close player',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              onPanStart: (_) => _dragStart(),
              onPanUpdate: (d) => _dragUpdate(d.delta.dy),
              onPanEnd: (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
              child: Padding(
                padding: EdgeInsets.only(top: safe.top + 12, bottom: 12),
                child: const SizedBox(width: 36, height: 5),
              ),
            ),
          ),
        ),
      ),
    );

    // Fixed height ALWAYS (it is never unmounted), so the lyrics region below
    // never gets resized while the cover glides.
    final compactHeader = _dockFade(
      from: 0.55,
      withSheet: true,
      child: _compactHeader(player, track),
    );

    // Title row: fixed spot above the seekbar, fades out when the cover docks
    final meta = Positioned(
      left: 0,
      right: 0,
      bottom: geo.metaBottom,
      child: _chromeCollapse(
        child: _dockFade(
          inverse: true,
          from: 0.55,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: controlInset),
            child: _rise(
              begin: 0.58,
              child: SizedBox(
                height: geo.metaH,
                child: Center(
                  child: _metaRow(track, referencePortrait: true),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Seekbar + transport: one fixed spot, identical in every mode.
    final controls = Positioned(
      left: 0,
      right: 0,
      bottom: blockBottomInset,
      child: _chromeCollapse(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: controlInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _rise(
                begin: 0.64,
                child: SizedBox(
                  height: seekH,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Padding(
                        padding: EdgeInsets.zero,
                        child: XfadeLayer(
                          crossDissolve: true,
                          incoming: ScrubberSlider(
                            key: ValueKey(_trackKey),
                            positionNotifier: player.positionNotifier,
                            duration: _duration,
                            referenceStyle: true,
                            onSeek: (pos) => player.seek(pos),
                            activeColor: _seekTint.withValues(alpha: 0.62),
                            trackColor: _seekTint.withValues(alpha: 0.24),
                            timeColor: Colors.white.withValues(alpha: 0.38),
                            middleWidget: (!isLyrics && !isQueue)
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          CupertinoIcons.waveform,
                                          size: 11,
                                          color: Colors.white.withValues(
                                            alpha: 0.65,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          _qualityLabel(track),
                                          style: TextStyle(
                                            fontFamily: 'SF Pro',
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                            color: Colors.white.withValues(
                                              alpha: 0.75,
                                            ),
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : null,
                          ),
                          outgoing: (s) => ScrubberSlider(
                            positionNotifier:
                                CrossfadeController.instance.outPosition,
                            duration: s.fromDuration,
                            referenceStyle: true,
                            enabled: false,
                            onSeek: (_) {},
                            activeColor: _seekTint.withValues(alpha: 0.62),
                            trackColor: _seekTint.withValues(alpha: 0.24),
                            timeColor: Colors.white.withValues(alpha: 0.38),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: rowGap),
              _rise(
                begin: 0.70,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: SizedBox(
                      height: transportH,
                      child: _transport(
                        player,
                        referenceWidth: geo.transportW,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // Last row: preserve button designs and pin the reference spacing to safe area.
    final tools = Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: _chromeCollapse(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                0,
                24,
                geo.toolsBottom,
              ),
              child: _rise(
                begin: 0.76,
                child: _tools(
                  isLyrics,
                  hasLyrics: player.hasLyrics || player.isLoadingLyrics,
                  maxWidth: geo.toolsW,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final content = Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            _rotReveal(begin: 0.04, slide: false, child: grabber),
            _rotReveal(begin: 0.08, child: compactHeader),
            middleRegion,
          ],
        ),
        _bottomBlur(blurH, isLyrics),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: queueReserve,
          child: _bottomControlsHitShield(
            animation: _chrome,
            isActive: () =>
                (isLyrics || _bodyPanel == _Panel.lyrics) &&
                _chrome.value.clamp(0.0, 1.0) <= 0.35,
          ),
        ),
        meta,
        controls,
        tools,
        Positioned(
          top: safe.top + 8,
          left: 0,
          right: 0,
          child: Center(
            child: _rotReveal(
              begin: 0.04,
              slide: false,
              child: _sheetFade(
                child: _chromeFade(
                  child: (isLyrics || isQueue)
                      ? const SizedBox.shrink()
                      : _buildMediaModeSwitchTopIcon(player),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _onPointerEnd(e, up: true),
      onPointerCancel: (e) => _onPointerEnd(e, up: false),
      child: content,
    );
  }

  /* ───────────────────────── LANDSCAPE ───────────────────────── */

  Widget _landscapeContent(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
  ) {
    if (_isVideo) return _landscapeVideo(player, track, safe, size);

    final art = _landscapeArtRect(size, safe);
    _lyricsFadeEnd = 0.99;
    _lyricsBottomInset = 16.0;
    _lyricsControlInset = 24.0;

    final pad = _landscapePad(size);
    final symSafe = math.max(safe.left, safe.right);
    final paneLeft = art.right + 40;
    final paneRight = math.max(symSafe + pad, size.width - paneLeft - 560);
    final fullRight = math.max(12.0, symSafe + 12.0);

    Widget buildControlsColumn(double w, double h, bool spaceBetween) {
      final transportH = (h * 0.30).clamp(68.0, 92.0).toDouble();
      return SizedBox(
        width: w,
        height: spaceBetween ? h : null,
        child: Column(
          mainAxisSize: spaceBetween ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: spaceBetween
              ? MainAxisAlignment.spaceBetween
              : MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _rise(begin: 0.58, child: _metaRow(track, compact: true)),
            _rise(
              begin: 0.64,
              child: XfadeLayer(
                crossDissolve: true,
                incoming: ScrubberSlider(
                  positionNotifier: player.positionNotifier,
                  duration: _duration,
                  onSeek: (pos) => player.seek(pos),
                  activeColor: _seekTint.withValues(alpha: 0.65),
                  trackColor: _seekTint.withValues(alpha: 0.22),
                  timeColor: Colors.white.withValues(alpha: 0.55),
                  middleWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.waveform,
                        size: 11,
                        color: Colors.white.withValues(alpha: 0.58),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Lossless',
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.58),
                          letterSpacing: -0.2,
                        ),
                      ),
                    ],
                  ),
                ),
                outgoing: (s) => ScrubberSlider(
                  positionNotifier: CrossfadeController.instance.outPosition,
                  duration: s.fromDuration,
                  onSeek: (_) {},
                  activeColor: _seekTint.withValues(alpha: 0.65),
                  trackColor: _seekTint.withValues(alpha: 0.22),
                  timeColor: Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
            _rise(
              begin: 0.70,
              child: SizedBox(
                height: transportH,
                child: _transportLandscape(player, w, transportH),
              ),
            ),
            _rise(
              begin: 0.74,
              child: _LandscapeVolumeSlider(
                player: player,
                activeColor: _seekTint.withValues(alpha: 0.68),
                trackColor: _seekTint.withValues(alpha: 0.22),
              ),
            ),
          ],
        ),
      );
    }

    final controls = AnimatedBuilder(
      animation: _bodyIn,
      builder: (_, c) {
        final b = _smooth(_bodyIn.value);
        return IgnorePointer(
          ignoring: b > 0.1,
          child: Opacity(
            opacity: (1 - b).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 12 * b),
              child: Transform.scale(scale: 1 - 0.05 * b, child: c),
            ),
          ),
        );
      },
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (_, box) {
            final w = box.maxWidth; // == header width == tools width
            final h = box.maxHeight;
            final spaceBetween = h >= 210;
            if (spaceBetween) {
              return buildControlsColumn(w, h, true);
            }
            return Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: buildControlsColumn(w, h, false),
              ),
            );
          },
        ),
      ),
    );

    final body = AnimatedBuilder(
      animation: _bodyIn,
      builder: (_, c) {
        final b = _smooth(_bodyIn.value);
        return IgnorePointer(
          ignoring: b < 0.5,
          child: Opacity(
            opacity: b,
            child: Transform.translate(
              offset: Offset(0, 22 * (1 - b)),
              child: c,
            ),
          ),
        );
      },
      child: RepaintBoundary(
        child: _bodyFade(
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: _instantSwap ? 0 : 200),
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
            layoutBuilder: (cur, prev) =>
                Stack(fit: StackFit.expand, children: [...prev, ?cur]),
            child: _panelBody(track),
          ),
        ),
      ),
    );

    // Default: Lyrics + Queue centered at bottom. When one is open, the other
    // collapses and the active button glides to the full right side so content
    // uses the entire bottom area cleanly for both Lyrics and Queue.
    final tools = Positioned(
      left: paneLeft,
      right: 0,
      bottom: size.height - art.bottom,
      child: AnimatedBuilder(
        animation: Listenable.merge([_bodyIn, _rot]),
        builder: (_, _) {
          final b = _smooth(_bodyIn.value);
          final hf = (1 - b).clamp(0.0, 1.0);
          final inLyrics = _panel == _Panel.lyrics;
          final inQueue = _panel == _Panel.queue;
          final hideLyrics = _bodyPanel == _Panel.queue;
          final hideQueue = _bodyPanel == _Panel.lyrics;
          final anyPanel = _bodyPanel != _Panel.art;
          final rightEdge = lerpDouble(paneRight, fullRight, b)!;

          Widget slot(bool hide, Widget child) => ClipRect(
            child: Align(
              widthFactor: hide ? hf : 1.0,
              child: Opacity(
                opacity: hide ? hf : 1.0,
                child: IgnorePointer(ignoring: hide && b > 0.3, child: child),
              ),
            ),
          );

          final inner = Padding(
            padding: EdgeInsets.only(right: rightEdge),
            child: Align(
              alignment: Alignment(lerpDouble(0.0, 1.0, b)!, 0.0),
              child: ValueListenableBuilder<Track?>(
                valueListenable: player.counterpartTrackNotifier,
                builder: (_, counterpart, _) {
                  final hasCounterpart = counterpart != null;
                  final gap = hasCounterpart
                      ? (anyPanel ? 40.0 * hf : 40.0)
                      : (anyPanel ? 104.0 * hf : 104.0);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      slot(
                        hideLyrics,
                        PlayerPanelButton(
                          icon: PlayerPanelIcon.lyrics,
                          size: 46,
                          active: inLyrics,
                          onTap: () => _togglePanel(_Panel.lyrics),
                        ),
                      ),
                      SizedBox(width: gap),
                      if (hasCounterpart) ...[
                        slot(
                          anyPanel,
                          ValueListenableBuilder<bool>(
                            valueListenable:
                                player.isSwitchingMediaModeNotifier,
                            builder: (_, switching, _) => IconPressRipple(
                              enabled: !switching,
                              child: PlateButton(
                                size: 46,
                                onTap: switching
                                    ? null
                                    : () {
                                        HapticFeedback.lightImpact();
                                        player.toggleSongVideoMode();
                                      },
                                child: switching
                                    ? const CupertinoActivityIndicator(
                                        color: Colors.white,
                                        radius: 9,
                                      )
                                    : const Icon(
                                        CupertinoIcons.videocam_fill,
                                        size: 22,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: gap),
                      ],
                      slot(
                        hideQueue,
                        PlayerPanelButton(
                          icon: PlayerPanelIcon.queue,
                          size: 46,
                          active: inQueue,
                          onTap: () => _togglePanel(_Panel.queue),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          return _applyMorph(_Slot.tools, inner);
        },
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: _bodyPanel == _Panel.queue ? art.right + 28 : paneLeft,
          right: _bodyPanel == _Panel.queue
              ? math.min(paneRight, fullRight + 16)
              : paneRight,
          top: art.top + 4,
          bottom: size.height - art.bottom,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              body,
              Positioned.fill(top: 0, bottom: 54, child: controls),
            ],
          ),
        ),
        Positioned(
          left: paneLeft,
          right: 0,
          bottom: size.height - art.bottom,
          height: 54,
          child: _bottomControlsHitShield(
            animation: Listenable.merge([_chrome, _bodyIn]),
            isActive: () =>
                (_panel == _Panel.lyrics || _bodyPanel == _Panel.lyrics) &&
                _bodyIn.value > 0.1 &&
                _chrome.value.clamp(0.0, 1.0) <= 0.35,
          ),
        ),
        tools,
      ],
    );
  }

  /// Round dark disc behind the video buttons.
  Widget _vidDisc(double size, Widget icon) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Color(0x66000000),
    ),
    child: icon,
  );

  // Instant zero-saveLayer handoff once the single rotating video frame
  // lands at its exact destination rect (matches YouTube's turn-around).
  bool get _videoRotationLanded =>
      _reduceMotion || _rotFrom == null || _rotV >= 0.98;

  /// Full-screen landscape video.
  ///  • video layer fades in at the END of the rotation morph (the flying
  ///    cover dissolves into it), controls spring in after that
  ///  • tap = controls, double-tap L/R = ∓10s, pinch = fit/fill,
  ///    swipe down = exit, prev / next track in the transport row
  Widget _landscapeVideo(
    PlayerState player,
    dynamic track,
    EdgeInsets safe,
    Size size,
  ) {
    final title = track is Track
        ? track.title
        : MediaNormalizer.cleanTitle(track?.title?.toString());
    final artist = track is Track
        ? track.artist
        : MediaNormalizer.formatArtists(track?.artist?.toString());
    // Symmetric horizontal margin clearing camera cutouts evenly on both sides
    final edgeX = math.max(24.0, math.max(safe.left, safe.right) + 12.0);

    double fillOf(double? aspect) {
      final fit = _videoFullRect(size, _clampAr(aspect ?? (16 / 9)));
      return math.max(size.width / fit.width, size.height / fit.height);
    }

    final black = AnimatedBuilder(
      animation: _rot,
      builder: (_, _) => Opacity(
        opacity: _smooth(_rotV / 0.45),
        child: const ColoredBox(color: Colors.black),
      ),
    );

    final videoLayer = RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: player.videoAspectNotifier,
        builder: (_, aspect, _) {
          final fs = fillOf(aspect);
          return AnimatedBuilder(
            animation: Listenable.merge([_fillC, _rot]),
            child: _TrackMediaView(
              player: player,
              coverUrl: _shownCover ?? '',
              isVideo: true,
              videoFit: BoxFit.contain,
            ),
            builder: (_, c) => Offstage(
              offstage: !_videoRotationLanded,
              child: Transform.scale(
                scale: lerpDouble(1.0, fs, _fillC.value)!,
                child: c,
              ),
            ),
          );
        },
      ),
    );

    final ui = RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: player.videoAspectNotifier,
        builder: (_, aspect, _) {
          final canFill = fillOf(aspect) > 1.02;
          return AnimatedBuilder(
            animation: Listenable.merge([_videoUiC, _rot, _fillC]),
            builder: (_, _) {
              final v = _videoUiC.value;
              final o =
                  v.clamp(0.0, 1.0).toDouble() * _smooth((_rotV - 0.7) / 0.3);
              final pop = 0.92 + 0.08 * v.clamp(0.0, 1.06);
              return IgnorePointer(
                ignoring: o < 0.5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: o,
                      child: const ColoredBox(color: Color(0x66000000)),
                    ),
                    // exit (top left)
                    Positioned(
                      top: safe.top + 16,
                      left: edgeX,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, -14 * (1 - o)),
                          child: Transform.scale(
                            scale: pop,
                            child: _SpringButton(
                              size: 52,
                              label: 'Exit full screen',
                              onTap: _exitLandscapeToPortrait,
                              child: _vidDisc(
                                46,
                                const Icon(
                                  CupertinoIcons.xmark,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // lyrics syncer (top center, when lyrics are turned on)
                    Positioned(
                      top: safe.top + 16,
                      left: edgeX + 184,
                      right: edgeX + 184,
                      child:
                          Selector<PlayerState, ({bool synced, bool hasLines})>(
                            selector: (_, p) => (
                              synced: p.lyricsSynced,
                              hasLines: p.lyricsLines.isNotEmpty,
                            ),
                            builder: (_, data, _) {
                              final showSyncer =
                                  _videoLyrics && data.synced && data.hasLines;
                              return Align(
                                alignment: Alignment.topCenter,
                                child: IgnorePointer(
                                  ignoring: !showSyncer,
                                  child: AnimatedOpacity(
                                    opacity: showSyncer ? o : 0.0,
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    child: Transform.translate(
                                      offset: Offset(0, -14 * (1 - o)),
                                      child: Transform.scale(
                                        scale: pop * (showSyncer ? 1.0 : 0.94),
                                        child: SizedBox(
                                          height: 52,
                                          child: Center(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: VideoLyricsSyncBar(
                                                offsetMs: _videoLyricsOffsetMs,
                                                onStep: _stepVideoLyricsOffset,
                                                onReset:
                                                    _resetVideoLyricsOffset,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                    ),
                    // lyrics + switch to song + fit/fill (top right)
                    Positioned(
                      top: safe.top + 16,
                      right: edgeX,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, -14 * (1 - o)),
                          child: Transform.scale(
                            scale: pop,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ValueListenableBuilder<Track?>(
                                  valueListenable:
                                      player.counterpartTrackNotifier,
                                  builder: (_, counterpart, _) {
                                    final hasNextBtn =
                                        counterpart != null || canFill;
                                    return Padding(
                                      padding: EdgeInsets.only(
                                        right: hasNextBtn ? 10 : 0,
                                      ),
                                      child: _SpringButton(
                                        size: 52,
                                        ripple: true,
                                        label: _videoLyrics
                                            ? 'Hide lyrics'
                                            : 'Show lyrics',
                                        onTap: () {
                                          HapticFeedback.lightImpact();
                                          setState(
                                            () => _videoLyrics = !_videoLyrics,
                                          );
                                          if (_videoLyrics) {
                                            player.requestLyricsNow();
                                          }
                                          _pokeVideoUi();
                                        },
                                        child: Container(
                                          width: 46,
                                          height: 46,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: _videoLyrics
                                                ? Colors.white.withValues(
                                                    alpha: 0.28,
                                                  )
                                                : const Color(0x66000000),
                                            border: _videoLyrics
                                                ? Border.all(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.55,
                                                        ),
                                                    width: 1.0,
                                                  )
                                                : null,
                                          ),
                                          child: Icon(
                                            _videoLyrics
                                                ? CupertinoIcons
                                                      .quote_bubble_fill
                                                : CupertinoIcons.quote_bubble,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                ValueListenableBuilder<Track?>(
                                  valueListenable:
                                      player.counterpartTrackNotifier,
                                  builder: (_, counterpart, _) {
                                    if (counterpart == null) {
                                      return const SizedBox.shrink();
                                    }
                                    return ValueListenableBuilder<bool>(
                                      valueListenable:
                                          player.isSwitchingMediaModeNotifier,
                                      builder: (_, switching, _) => Padding(
                                        padding: EdgeInsets.only(
                                          right: canFill ? 10 : 0,
                                        ),
                                        child: _SpringButton(
                                          size: 52,
                                          label: 'Switch to Song',
                                          onTap: switching
                                              ? () {}
                                              : () {
                                                  HapticFeedback.lightImpact();
                                                  player.toggleSongVideoMode();
                                                  _pokeVideoUi();
                                                },
                                          child: _vidDisc(
                                            46,
                                            switching
                                                ? const CupertinoActivityIndicator(
                                                    color: Colors.white,
                                                    radius: 9,
                                                  )
                                                : const Icon(
                                                    CupertinoIcons.music_note_2,
                                                    color: Colors.white,
                                                    size: 20,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                if (canFill)
                                  _SpringButton(
                                    size: 52,
                                    label: _videoFill
                                        ? 'Fit to screen'
                                        : 'Fill screen',
                                    onTap: _toggleFill,
                                    child: _vidDisc(
                                      46,
                                      Icon(
                                        _videoFill
                                            ? CupertinoIcons
                                                  .arrow_down_right_arrow_up_left
                                            : CupertinoIcons
                                                  .arrow_up_left_arrow_down_right,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // -10 · play / pause · +10
                    Center(
                      child: Opacity(
                        opacity: o,
                        child: Transform.scale(
                          scale: pop,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _SkipSpinButton(
                                size: 72,
                                forward: false,
                                pulse: _skipBackPulse,
                                label: 'Back 10 seconds',
                                onTap: () => _skip(-10),
                                child: _vidDisc(
                                  66,
                                  const Icon(
                                    CupertinoIcons.gobackward_10,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 30),
                              _SpringButton(
                                size: 96,
                                ripple: true,
                                label: _playing ? 'Pause' : 'Play',
                                pressedScale: 0.9,
                                onTap: () {
                                  player.togglePlay();
                                  _pokeVideoUi();
                                },
                                child: _vidDisc(
                                  90,
                                  _PlayGlyph(playing: _playing, size: 44),
                                ),
                              ),
                              const SizedBox(width: 30),
                              _SkipSpinButton(
                                size: 72,
                                forward: true,
                                pulse: _skipFwdPulse,
                                label: 'Forward 10 seconds',
                                onTap: () => _skip(10),
                                child: _vidDisc(
                                  66,
                                  const Icon(
                                    CupertinoIcons.goforward_10,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // artist · title · seekbar (bottom)
                    Positioned(
                      left: edgeX,
                      right: edgeX,
                      bottom: safe.bottom + 14,
                      child: Opacity(
                        opacity: o,
                        child: Transform.translate(
                          offset: Offset(0, 22 * (1 - o)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        MarqueeScroll(
                                          resetKey: _trackKey,
                                          animate: _playing,
                                          child: Text(
                                            artist,
                                            style: const TextStyle(
                                              fontFamily: 'SF Pro',
                                              color: Colors.white,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        MarqueeScroll(
                                          resetKey: _trackKey,
                                          animate: _playing,
                                          child: Text(
                                            title,
                                            style: const TextStyle(
                                              fontFamily: 'SF Pro Display',
                                              color: Colors.white,
                                              fontSize: 26,
                                              height: 1.2,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -0.4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (player.canChangeCurrentVideoQuality)
                                    _landscapeVideoQualityButton(player),
                                  Builder(
                                    builder: (anchorContext) => _SpringButton(
                                      size: 52,
                                      ripple: true,
                                      label: 'More options',
                                      onTap: () => unawaited(
                                        _showTrackMenu(
                                          track,
                                          anchor: ZenDropdown.anchorOf(
                                            anchorContext,
                                          ),
                                        ),
                                      ),
                                      child: _vidDisc(
                                        46,
                                        const Icon(
                                          CupertinoIcons.ellipsis,
                                          color: Colors.white,
                                          size: 21,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              XfadeLayer(
                                crossDissolve: true,
                                incoming: ScrubberSlider(
                                  positionNotifier: player.positionNotifier,
                                  duration: _duration,
                                  onSeek: (pos) {
                                    player.seek(pos);
                                    _pokeVideoUi();
                                  },
                                  activeColor: Colors.white,
                                  trackColor: Colors.white.withValues(
                                    alpha: 0.3,
                                  ),
                                  timeColor: Colors.white.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                                outgoing: (s) => ScrubberSlider(
                                  positionNotifier:
                                      CrossfadeController.instance.outPosition,
                                  duration: s.fromDuration,
                                  onSeek: (_) {},
                                  activeColor: Colors.white,
                                  trackColor: Colors.white.withValues(
                                    alpha: 0.3,
                                  ),
                                  timeColor: Colors.white.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _onVideoTapUp(d.localPosition, size),
      onScaleStart: (_) {
        _vidX.stop();
        _vidScale = 1.0;
        _vidDrag = 0.0;
        _vidDragX = 0.0;
      },
      onScaleUpdate: (d) {
        if (d.pointerCount >= 2) {
          _vidScale = d.scale;
        } else {
          _vidDrag += d.focalPointDelta.dy;
          _vidDragX += d.focalPointDelta.dx;
          if (_vidDragX.abs() > _vidDrag.abs()) {
            _vidX.value += d.focalPointDelta.dx * 0.78;
          }
        }
      },
      onScaleEnd: (d) {
        final vx = d.velocity.pixelsPerSecond.dx;
        final vy = d.velocity.pixelsPerSecond.dy;
        if (_vidScale > 1.12 && !_videoFill) {
          _toggleFill();
        } else if (_vidScale < 0.88 && _videoFill) {
          _toggleFill();
        } else if (_vidScale == 1.0 &&
            _vidDragX.abs() > _vidDrag.abs() * 1.2 &&
            (_vidDragX.abs() > 60 ||
                (_vidDragX.abs() > 25 && vx.abs() > 450))) {
          if (_vidDragX < 0) {
            _next();
          } else {
            _prev();
          }
        } else if (_vidScale == 1.0 &&
            (_vidDrag > 90 || (_vidDrag > 30 && vy > 900))) {
          _exitLandscapeToPortrait(); // swipe down
        }
        _vidX.springTo(0, spring: kSoftSpring, velocity: vx * 0.65);
        _vidScale = 1.0;
        _vidDrag = 0.0;
        _vidDragX = 0.0;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          black,
          AnimatedBuilder(
            animation: _vidX,
            child: videoLayer,
            builder: (_, c) {
              final x = _vidX.value;
              if (x == 0.0) return c!;
              final op = (1.0 - (x.abs() / (size.width * 0.75)))
                  .clamp(0.45, 1.0)
                  .toDouble();
              return Opacity(
                opacity: op,
                child: Transform.translate(offset: Offset(x, 0), child: c),
              );
            },
          ),
          Positioned.fill(
            child: IgnorePointer(child: _SkipFlashLayer(flash: _skipFlash)),
          ),
          if (_videoLyrics)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_videoUiC, _rot]),
                  builder: (_, _) {
                    final uiO = _videoUiC.value.clamp(0.0, 1.0).toDouble();
                    final rotO = _smooth((_rotV - 0.65) / 0.35);
                    return Opacity(
                      opacity: rotO,
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: edgeX,
                          right: edgeX,
                          bottom: safe.bottom + 18 + 98 * uiO,
                        ),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child:
                              Selector<
                                PlayerState,
                                ({
                                  List<Map<String, dynamic>> lines,
                                  bool synced,
                                })
                              >(
                                selector: (_, p) => (
                                  lines: p.lyricsLines,
                                  synced: p.lyricsSynced,
                                ),
                                builder: (_, data, _) =>
                                    VideoLyricsGlassCaption(
                                      rawLines: data.lines,
                                      isSynced: data.synced,
                                      position: player.positionNotifier,
                                      isPlaying: _playing,
                                      visible: _videoLyrics,
                                      offsetMs: _videoLyricsOffsetMs,
                                    ),
                              ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ui,
        ],
      ),
    );
  }

  String _qualityLabel(dynamic track) {
    if (track is Track) {
      final label = widget.audioQualityLabel?.call(track)?.trim();
      if (label != null && label.isNotEmpty) return label;
    }
    return 'Audio';
  }

  Widget _metaText(
    dynamic t, {
    bool compact = false,
    bool header = false,
    bool referencePortrait = false,
  }) {
    final titleText = header
        ? (t is Track
              ? t.compactTitle
              : MediaNormalizer.cleanCompactTitle(t?.title?.toString()))
        : (t is Track
              ? t.title
              : MediaNormalizer.cleanTitle(t?.title?.toString()));
    final titleStyle = header
        ? const TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white,
            fontSize: 16,
            height: 20 / 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.25,
          )
        : const TextStyle(
            fontFamily: 'SF Pro Display',
            color: Colors.white,
            fontSize: 19,
            height: 24 / 19,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          );
    final artistStyle = header
        ? TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 16,
            height: 19 / 16,
            fontWeight: FontWeight.w400,
          )
        : TextStyle(
            fontFamily: 'SF Pro',
            color: Colors.white.withValues(
              alpha: referencePortrait ? 0.60 : 0.75,
            ),
            fontSize: referencePortrait ? 18 : 15,
            height: referencePortrait ? 21 / 18 : 20 / 15,
            letterSpacing: 0,
            fontWeight: referencePortrait ? FontWeight.w400 : FontWeight.w500,
          );

    final artistLabel = _artistsOf(t).map((a) => a.name).join(', ');
    final titleIdle =
        referencePortrait &&
            t is Track &&
            (widget.isExplicitTrack?.call(t) ?? false)
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwapText(titleText, dir: _dir, style: titleStyle),
              const SizedBox(width: 6),
              const _ExplicitTrackBadge(),
            ],
          )
        : SwapText(titleText, dir: _dir, style: titleStyle);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _showMediaNavigationSheet(t),
          child: MarqueeScroll(
            resetKey: _trackKey,
            animate: _playing,
            child: CrossfadeTypewriterText(
              text: titleText,
              outgoingText: (s) => header ? s.from.compactTitle : s.from.title,
              style: titleStyle,
              idleChild: titleIdle,
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _showMediaNavigationSheet(t),
          child: MarqueeScroll(
            resetKey: _trackKey,
            animate: _playing,
            child: CrossfadeTypewriterText(
              text: artistLabel,
              outgoingText: (s) => s.from.displayArtists,
              style: artistStyle,
              idleChild: InteractiveArtistsText(
                artists: _artistsOf(t),
                style: artistStyle,
                onTapArtist: (_) => _showMediaNavigationSheet(t),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _compactHeader(PlayerState player, dynamic track) {
    final mqSize = MediaQuery.sizeOf(context);
    final mqSafe = MediaQuery.paddingOf(context);
    final isPortrait = mqSize.width <= mqSize.height;
    final headerInset = isPortrait
        ? _PortraitAudioGeo(mqSize, mqSafe).controlInset
        : 24.0;
    return ValueListenableBuilder<double?>(
      valueListenable: player.videoAspectNotifier,
      builder: (_, aspect, _) {
        final targetAr = _isVideo ? _clampAr(aspect ?? (16 / 9)) : 1.0;
        final dockW = _dockSize(targetAr).w;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _dragStart(),
          onPanUpdate: (d) => _dragUpdate(d.delta.dy),
          onPanEnd: (d) => _dragEnd(d.velocity.pixelsPerSecond.dy),
          child: Padding(
            padding: EdgeInsets.fromLTRB(headerInset, 0, headerInset, 12),
            child: Row(
              children: [
                // placeholder: the overlay artwork docks exactly here
                SizedBox(width: dockW, height: 56),
                const SizedBox(width: 12),
                Expanded(child: _metaText(track, header: true)),
                const SizedBox(width: 8),
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListenableBuilder(
                        listenable: track is Track && track.isLocal
                            ? DeviceMediaService.instance
                            : LibraryStore.instance,
                        builder: (context, _) => PopLikeButton(
                          liked: track is Track && track.isLocal
                              ? DeviceMediaService.instance.isFavorite(track.id)
                              : LibraryStore.instance.isLikedId(
                                  track?.id?.toString() ?? _trackKey,
                                ),
                          onToggle: () => _toggleLike(track),
                          size: 28,
                          hitSize: 44,
                          iconSize: 18,
                        ),
                      ),
                      PlayerMoreButton(
                        onTapAt: (anchor) =>
                            _showTrackMenu(track, anchor: anchor),
                        icon: CupertinoIcons.ellipsis_vertical,
                        size: 26,
                        hitSize: 44,
                        iconSize: 18,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMediaModeSwitchTopIcon(PlayerState player) {
    return ValueListenableBuilder<Track?>(
      valueListenable: player.counterpartTrackNotifier,
      builder: (_, counterpart, _) {
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(anim),
              child: child,
            ),
          ),
          child: counterpart == null
              ? const SizedBox.shrink(key: ValueKey('no_cp'))
              : ValueListenableBuilder<bool>(
                  key: const ValueKey('has_cp'),
                  valueListenable: player.isSwitchingMediaModeNotifier,
                  builder: (_, switching, _) {
                    final toVideo = !_isVideo;
                    return Semantics(
                      button: true,
                      label: toVideo ? 'Switch to Video' : 'Switch to Song',
                      child: PressableScale(
                        scale: 0.94,
                        onTap: switching
                            ? null
                            : () {
                                HapticFeedback.lightImpact();
                                player.toggleSongVideoMode();
                              },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: switching ? 0.16 : 0.10,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: switching
                                ? const SizedBox(
                                    key: ValueKey('switching'),
                                    width: 14,
                                    height: 14,
                                    child: CupertinoActivityIndicator(
                                      color: Colors.white,
                                      radius: 7,
                                    ),
                                  )
                                : Icon(
                                    toVideo
                                        ? CupertinoIcons.play_rectangle_fill
                                        : CupertinoIcons.music_note,
                                    key: ValueKey(toVideo),
                                    color: Colors.white.withValues(alpha: 0.92),
                                    size: 15,
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }

  Widget _metaRow(
    dynamic track, {
    bool compact = false,
    bool referencePortrait = false,
  }) {
    final text = _metaText(
      track,
      compact: compact,
      referencePortrait: referencePortrait,
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: track is Track && track.isLocal
              ? DeviceMediaService.instance
              : LibraryStore.instance,
          builder: (context, _) {
            final liked = track is Track && track.isLocal
                ? DeviceMediaService.instance.isFavorite(track.id)
                : LibraryStore.instance.isLikedId(
                    track?.id?.toString() ?? _trackKey,
                  );
            return PopLikeButton(
              liked: liked,
              onToggle: () => _toggleLike(track),
              size: referencePortrait ? 28 : 36,
              hitSize: referencePortrait ? 44 : null,
              iconSize: 18,
            );
          },
        ),
        if (!referencePortrait) const SizedBox(width: 8),
        PlayerMoreButton(
          onTapAt: (anchor) => _showTrackMenu(track, anchor: anchor),
          icon: CupertinoIcons.ellipsis_vertical,
          size: referencePortrait ? 26 : 36,
          hitSize: referencePortrait ? 44 : null,
          iconSize: 18,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Row(
        children: [
          Expanded(
            child: compact
                ? text
                : GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragStart: (_) => _dragStart(),
                    onVerticalDragUpdate: (d) => _dragUpdate(d.delta.dy),
                    onVerticalDragEnd: (d) =>
                        _dragEnd(d.velocity.pixelsPerSecond.dy),
                    onVerticalDragCancel: () => _dragEnd(0),
                    child: text,
                  ),
          ),
          const SizedBox(width: 12),
          // landscape: refined buttons matching title scale, right edge stays on seekbar end
          compact
              ? Transform.scale(
                  scale: 0.92,
                  alignment: Alignment.centerRight,
                  child: actions,
                )
              : referencePortrait
              ? Transform.translate(offset: const Offset(8, 0), child: actions)
              : actions,
        ],
      ),
    );
  }

  /// Landscape transport: bold Apple Music landscape controls.
  Widget _transportLandscape(PlayerState player, double w, double h) {
    final play = math.min(h, w * 0.32).clamp(68.0, 92.0).toDouble();
    final skip = play * 0.88;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _SpringButton(
          size: skip,
          ripple: true,
          label: 'Previous track',
          onTap: _prev,
          child: SpringPop(
            pulse: _prevPulse,
            dx: -10,
            scale: 0.12,
            child: Icon(
              CupertinoIcons.backward_fill,
              color: Colors.white,
              size: skip * 0.58,
            ),
          ),
        ),
        _SpringButton(
          size: play,
          ripple: true,
          label: _playing ? 'Pause' : 'Play',
          pressedScale: 0.9,
          onTap: player.togglePlay,
          child: _PlayGlyph(playing: _playing, size: play * 0.68),
        ),
        _SpringButton(
          size: skip,
          ripple: true,
          label: 'Next track',
          onTap: _next,
          child: SpringPop(
            pulse: _nextPulse,
            dx: 10,
            scale: 0.12,
            child: Icon(
              CupertinoIcons.forward_fill,
              color: Colors.white,
              size: skip * 0.58,
            ),
          ),
        ),
      ],
    );
  }

  /// Previous · Play/Pause · Next.
  Widget _transport(PlayerState player, {double? referenceWidth}) {
    if (referenceWidth != null) {
      Widget slot(Widget child) => Expanded(
        child: Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: child),
        ),
      );
      return Center(
        child: SizedBox(
          width: referenceWidth,
          child: Row(
            children: [
              slot(
                _SpringButton(
                  size: 78,
                  ripple: true,
                  label: 'Previous track',
                  onTap: _prev,
                  child: SpringPop(
                    pulse: _prevPulse,
                    dx: -10,
                    scale: 0.12,
                    child: const Icon(
                      CupertinoIcons.backward_fill,
                      color: Colors.white,
                      size: 46,
                    ),
                  ),
                ),
              ),
              slot(
                _SpringButton(
                  size: 90,
                  ripple: true,
                  label: _playing ? 'Pause' : 'Play',
                  pressedScale: 0.9,
                  onTap: player.togglePlay,
                  child: _PlayGlyph(playing: _playing, size: 54),
                ),
              ),
              slot(
                _SpringButton(
                  size: 78,
                  ripple: true,
                  label: 'Next track',
                  onTap: _next,
                  child: SpringPop(
                    pulse: _nextPulse,
                    dx: 10,
                    scale: 0.12,
                    child: const Icon(
                      CupertinoIcons.forward_fill,
                      color: Colors.white,
                      size: 46,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 320,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _SpringButton(
              size: 78,
              ripple: true,
              label: 'Previous track',
              onTap: _prev,
              child: SpringPop(
                pulse: _prevPulse,
                dx: -10,
                scale: 0.12,
                child: const Icon(
                  CupertinoIcons.backward_fill,
                  color: Colors.white,
                  size: 44,
                ),
              ),
            ),
            const SizedBox(width: 30),
            _SpringButton(
              size: 90,
              ripple: true,
              label: _playing ? 'Pause' : 'Play',
              pressedScale: 0.9,
              onTap: player.togglePlay,
              child: _PlayGlyph(playing: _playing, size: 60),
            ),
            const SizedBox(width: 30),
            _SpringButton(
              size: 78,
              ripple: true,
              label: 'Next track',
              onTap: _next,
              child: SpringPop(
                pulse: _nextPulse,
                dx: 10,
                scale: 0.12,
                child: const Icon(
                  CupertinoIcons.forward_fill,
                  color: Colors.white,
                  size: 44,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Audio uses Lyrics · Studio FX · Queue. Video keeps its two controls.
  Widget _tools(
    bool lyricsOpen, {
    bool hasLyrics = true,
    double maxWidth = 260,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(
          width: double.infinity,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!_isVideo)
                Align(
                  alignment: Alignment.centerLeft,
                  child: PlayerPanelButton(
                    icon: PlayerPanelIcon.lyrics,
                    active: lyricsOpen,
                    onTap: () => _togglePanel(_Panel.lyrics),
                  ),
                ),
              Align(
                alignment: _isVideo ? Alignment.centerLeft : Alignment.center,
                child: PlayerPanelButton(
                  icon: PlayerPanelIcon.studioFx,
                  active: context.select<StudioFxState?, bool>(
                    (fx) => fx != null && !fx.isBypassed,
                  ),
                  onTap: () => showStudioFxSheet(context),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: PlayerPanelButton(
                  icon: PlayerPanelIcon.queue,
                  active: _panel == _Panel.queue,
                  onTap: () => _togglePanel(_Panel.queue),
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
/*  Spring button: press-down spring, glass halo, bouncy release       */
/* ------------------------------------------------------------------ */
class _SpringButton extends StatefulWidget {
  const _SpringButton({
    required this.onTap,
    required this.child,
    required this.size,
    required this.label,
    this.ripple = false,
    this.pressedScale = 0.84,
  });

  final VoidCallback onTap;
  final Widget child;
  final double size;
  final String label;
  final double pressedScale;
  final bool ripple;

  @override
  State<_SpringButton> createState() => _SpringButtonState();
}

class _SpringButtonState extends State<_SpringButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  bool get _reduceMotion =>
      SettingsState.instance.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) {
    if (_reduceMotion) {
      _c.value = 1;
      return;
    }
    _c.springTo(1, spring: _kPressSpring, velocity: _c.velocity);
  }

  void _release() {
    if (_reduceMotion) {
      _c.value = 0;
      return;
    }
    _c.springTo(0, spring: _kReleaseSpring, velocity: _c.velocity);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: IconPressRipple(
          enabled: widget.ripple,
          radius: math.max(36.0, widget.size * .47),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _down,
            onTapUp: (_) => _release(),
            onTapCancel: _release,
            onTap: () {
              HapticFeedback.lightImpact();
              widget.onTap();
            },
            child: AnimatedBuilder(
              animation: _c,
              child: widget.child,
              builder: (_, child) {
                final v = _c.value;
                final s = 1 - (1 - widget.pressedScale) * v;
                final halo = widget.ripple ? 0.0 : v.clamp(0.0, 1.0) * 0.16;
                return SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        scale: s,
                        child: Container(
                          width: widget.size * 0.9,
                          height: widget.size * 0.9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: halo),
                          ),
                        ),
                      ),
                      Transform.scale(scale: s, child: child),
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

/* ------------------------------------------------------------------ */
/*  Play / pause glyph: cross-morph + spring bounce on every toggle     */
/* ------------------------------------------------------------------ */
class _PlayGlyph extends StatelessWidget {
  const _PlayGlyph({
    required this.playing,
    required this.size,
    this.color = Colors.white,
  });
  final bool playing;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SpringPop(
        trigger: playing,
        scale: 0.16,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (c, a) => ScaleTransition(
            scale: Tween<double>(begin: 0.5, end: 1).animate(a),
            child: FadeTransition(opacity: a, child: c),
          ),
          child: Transform.scale(
            key: ValueKey(playing),
            scaleX: playing ? 1.10 : 1.0,
            child: Icon(
              playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              color: color,
              size: size,
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders either album artwork or, when [isVideo] is true and native ExoPlayer
/// has bound a video [SurfaceTexture], streams the live video frames on top
/// with seamless poster fallback until the first decoded frame arrives.
class _TrackMediaView extends StatelessWidget {
  const _TrackMediaView({
    required this.player,
    required this.coverUrl,
    required this.isVideo,
    this.videoFit = BoxFit.contain,
    this.isMini = false,
    this.motionActive = true,
    this.motionUrl,
  });

  final PlayerState player;
  final String coverUrl;
  final bool isVideo;
  final BoxFit videoFit;
  final bool isMini;
  final bool motionActive;
  final String? motionUrl;

  @override
  Widget build(BuildContext context) {
    if (!isVideo) {
      if (isMini) return CoverImage(coverUrl);
      final track = player.currentTrack;
      if (track == null) return CoverImage(coverUrl);
      return _AppleMotionTrackCover(
        key: ValueKey('motion_${track.id}'),
        coverUrl: coverUrl,
        active: motionActive,
        motionUrl: motionUrl,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: const Color(0xFF000000),
          child: CoverImage(
            coverUrl,
            fit: isMini ? BoxFit.cover : BoxFit.contain,
          ),
        ),
        ValueListenableBuilder<int?>(
          valueListenable: player.videoTextureIdNotifier,
          builder: (_, textureId, _) {
            if (textureId == null) return const SizedBox.shrink();
            return ValueListenableBuilder<Size>(
              valueListenable: player.videoSizeNotifier,
              builder: (_, vSize, _) {
                if (vSize.width <= 0 || vSize.height <= 0) {
                  return const SizedBox.shrink();
                }
                if (isMini) {
                  return FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: vSize.width,
                      height: vSize.height,
                      child: Texture(
                        key: ValueKey('mini_tex_$textureId'),
                        textureId: textureId,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  );
                }
                return ColoredBox(
                  color: const Color(0xFF000000),
                  child: FittedBox(
                    fit: videoFit,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: vSize.width,
                      height: vSize.height,
                      child: Texture(
                        key: ValueKey('full_tex_$textureId'),
                        textureId: textureId,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Apple Music silent looping motion cover for Now Playing audio      */
/* ------------------------------------------------------------------ */

class _AppleMotionTrackCover extends StatefulWidget {
  const _AppleMotionTrackCover({
    super.key,
    required this.coverUrl,
    this.active = true,
    this.motionUrl,
  });

  final String coverUrl;
  final bool active;
  final String? motionUrl;

  @override
  State<_AppleMotionTrackCover> createState() => _AppleMotionTrackCoverState();
}

class _AppleMotionTrackCoverState extends State<_AppleMotionTrackCover>
    with WidgetsBindingObserver {
  VideoPlayerController? _vc;
  bool _ready = false;
  bool _appResumed = true;
  bool _tickerActive = true;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerActive = TickerMode.valuesOf(context).enabled;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncPlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed != resumed) {
      _appResumed = resumed;
      _syncPlayback();
    }
  }

  @override
  void didUpdateWidget(covariant _AppleMotionTrackCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motionUrl != widget.motionUrl) {
      unawaited(_disposeVideo());
    }
    _syncPlayback();
  }

  void _syncPlayback() {
    final url = widget.motionUrl;
    final shouldPlay =
        _appResumed &&
        _tickerActive &&
        !_reduceMotion &&
        widget.active &&
        url != null &&
        url.isNotEmpty;
    if (!shouldPlay) {
      if (_vc != null) {
        setState(() => unawaited(_disposeVideo()));
      }
      return;
    }
    if (_vc == null) unawaited(_resolveMotion(url));
  }

  Future<void> _disposeVideo() async {
    final old = _vc;
    _vc = null;
    _ready = false;
    if (old != null) {
      try {
        await old.dispose();
      } catch (_) {}
    }
  }

  Future<void> _resolveMotion(String url) async {
    if (await AudioPlayer.isMeteredConnection() ||
        !mounted ||
        !_appResumed ||
        !_tickerActive ||
        _reduceMotion ||
        !widget.active ||
        widget.motionUrl != url ||
        _vc != null) {
      return;
    }
    final c = VideoPlayerController.networkUrl(
      Uri.parse(url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _vc = c;
    try {
      await c.initialize();
      if (!mounted || _vc != c) return;
      await c.setLooping(true);
      if (!mounted || _vc != c) return;
      await c.setVolume(0);
      if (!mounted || _vc != c) return;
      await c.play();
      if (!mounted || _vc != c) return;
      setState(() => _ready = true);
    } catch (_) {
      if (mounted && _vc == c) {
        setState(() => unawaited(_disposeVideo()));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeVideo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _vc;
    final hasVideo = _ready && c != null && c.value.isInitialized;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isTallHero =
            constraints.maxWidth > 0 &&
            constraints.maxHeight > constraints.maxWidth * 1.04;
        if (!isTallHero) {
          if (!hasVideo) return CoverImage(widget.coverUrl);
          return Stack(
            fit: StackFit.expand,
            children: [
              CoverImage(widget.coverUrl),
              FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: c.value.size.width > 0 ? c.value.size.width : 1080,
                  height: c.value.size.height > 0 ? c.value.size.height : 1080,
                  child: VideoPlayer(c),
                ),
              ),
            ],
          );
        }

        // Apple Music motion hero: fit full width at topCenter with zero
        // horizontal cropping, and dissolve the bottom edge into the backdrop.
        final videoAr = (hasVideo && c.value.aspectRatio > 0)
            ? c.value.aspectRatio
            : 1.0;
        final media = Align(
          alignment: Alignment.topCenter,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Colors.white, Colors.transparent],
              stops: [0.0, 0.72, 1.0],
            ).createShader(bounds),
            child: AspectRatio(
              aspectRatio: videoAr,
              child: hasVideo
                  ? Stack(
                      fit: StackFit.expand,
                      children: [CoverImage(widget.coverUrl), VideoPlayer(c)],
                    )
                  : CoverImage(widget.coverUrl),
            ),
          ),
        );
        return media;
      },
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Landscape volume bar: Apple Music style + seekbar-matched motion  */
/* ------------------------------------------------------------------ */
class _LandscapeVolumeSlider extends StatefulWidget {
  const _LandscapeVolumeSlider({
    required this.player,
    required this.activeColor,
    required this.trackColor,
  });

  final PlayerState player;
  final Color activeColor;
  final Color trackColor;

  @override
  State<_LandscapeVolumeSlider> createState() => _LandscapeVolumeSliderState();
}

class _LandscapeVolumeSliderState extends State<_LandscapeVolumeSlider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expandC = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    reverseDuration: const Duration(milliseconds: 220),
  );
  bool _isDragging = false;
  double _dragVol = 0.6;

  void _setDrag(bool active, {double? initialVol}) {
    if (active) {
      if (initialVol != null) _dragVol = initialVol;
      if (!_isDragging) {
        setState(() => _isDragging = true);
        _expandC.forward();
        try {
          HapticFeedback.selectionClick();
        } catch (_) {}
      }
    } else if (_isDragging) {
      setState(() => _isDragging = false);
      _expandC.reverse();
    }
  }

  void _stepBy(double delta) {
    final next = (widget.player.systemVolumeNotifier.value + delta).clamp(
      0.0,
      1.0,
    );
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}
    widget.player.setSystemVolume(next);
  }

  @override
  void dispose() {
    _expandC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: widget.player.systemVolumeNotifier,
      builder: (_, sysVol, _) {
        final targetVol = (_isDragging ? _dragVol : sysVol).clamp(0.0, 1.0);
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetVol),
          duration: _isDragging
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          builder: (_, animVol, _) {
            return AnimatedBuilder(
              animation: _expandC,
              builder: (_, _) {
                final e = Curves.easeOutCubic.transform(_expandC.value);
                final trackH = lerpDouble(7.5, 11.5, e)!;
                final iconScale = 1.0 + 0.14 * e;
                final iconAlpha = lerpDouble(0.62, 0.95, e)!;
                final active =
                    Color.lerp(
                      widget.activeColor,
                      Colors.white.withValues(alpha: 0.94),
                      e,
                    ) ??
                    widget.activeColor;
                final track =
                    Color.lerp(
                      widget.trackColor,
                      Colors.white.withValues(alpha: 0.28),
                      e * 0.6,
                    ) ??
                    widget.trackColor;

                return SizedBox(
                  height: 28,
                  child: Row(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _stepBy(-0.10),
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Transform.scale(
                            scale: iconScale,
                            child: Icon(
                              animVol <= 0.01
                                  ? CupertinoIcons.speaker_slash_fill
                                  : CupertinoIcons.speaker_1_fill,
                              size: 16,
                              color: Colors.white.withValues(alpha: iconAlpha),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, constraints) {
                            final trackW = math.max(1.0, constraints.maxWidth);
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                _dragVol = v;
                                _expandC.forward().then((_) {
                                  if (mounted && !_isDragging) {
                                    _expandC.reverse();
                                  }
                                });
                                try {
                                  HapticFeedback.selectionClick();
                                } catch (_) {}
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragStart: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                _setDrag(true, initialVol: v);
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragUpdate: (d) {
                                final v = (d.localPosition.dx / trackW).clamp(
                                  0.0,
                                  1.0,
                                );
                                setState(() => _dragVol = v);
                                widget.player.setSystemVolume(v);
                              },
                              onHorizontalDragEnd: (_) {
                                widget.player.setSystemVolume(_dragVol);
                                _setDrag(false);
                              },
                              onHorizontalDragCancel: () => _setDrag(false),
                              child: Container(
                                height: 28,
                                alignment: Alignment.center,
                                child: Stack(
                                  alignment: Alignment.centerLeft,
                                  clipBehavior: Clip.none,
                                  children: [
                                    CustomPaint(
                                      size: Size(trackW, trackH),
                                      painter: _VolumeTrackPainter(
                                        progress: animVol,
                                        trackColor: track,
                                        activeColor: active,
                                      ),
                                    ),
                                    if (e > 0.05)
                                      Positioned(
                                        left: ((trackW - 14) * animVol).clamp(
                                          0.0,
                                          math.max(0.0, trackW - 14),
                                        ),
                                        child: Opacity(
                                          opacity: e,
                                          child: Container(
                                            width: 14,
                                            height: 14,
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(
                                                alpha: 0.96,
                                              ),
                                              shape: BoxShape.circle,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.35),
                                                  blurRadius: 6,
                                                  offset: const Offset(0, 2),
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
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _stepBy(0.10),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: Transform.scale(
                            scale: iconScale,
                            child: Icon(
                              CupertinoIcons.speaker_3_fill,
                              size: 18,
                              color: Colors.white.withValues(alpha: iconAlpha),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _VolumeTrackPainter extends CustomPainter {
  const _VolumeTrackPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final radius = Radius.circular(size.height / 2);
    final trackRRect = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas.drawRRect(
      trackRRect,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    if (progress > 0) {
      final activeW = (size.width * progress).clamp(0.0, size.width);
      if (activeW > 0) {
        final effectiveW = math.max(activeW, size.height);
        final activeRRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, effectiveW, size.height),
          radius,
        );
        canvas.save();
        canvas.clipRRect(trackRRect);
        canvas.drawRRect(
          activeRRect,
          Paint()
            ..color = activeColor
            ..style = PaintingStyle.fill
            ..isAntiAlias = true,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_VolumeTrackPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}

/* ------------------------------------------------------------------ */
/*  [ ] fullscreen brackets (expand) / inward brackets (collapse)       */
/* ------------------------------------------------------------------ */
class _BracketIcon extends StatelessWidget {
  const _BracketIcon({
    this.size = 18,
    this.color = Colors.white,
    this.collapse = false,
  });
  final double size;
  final Color color;
  final bool collapse;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _BracketPainter(color, collapse)),
  );
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter(this.color, this.collapse);
  final Color color;
  final bool collapse;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final sw = w * 0.11;
    final p = sw / 2;
    final len = w * 0.34;
    final q = w * 0.30;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final path = Path();
    for (final sx in const [1.0, -1.0]) {
      for (final sy in const [1.0, -1.0]) {
        final ox = sx > 0 ? 0.0 : w;
        final oy = sy > 0 ? 0.0 : s.height;
        double x(double v) => ox + sx * v;
        double y(double v) => oy + sy * v;
        if (!collapse) {
          path
            ..moveTo(x(p), y(p + len))
            ..lineTo(x(p), y(p))
            ..lineTo(x(p + len), y(p));
        } else {
          path
            ..moveTo(x(p), y(q))
            ..lineTo(x(q), y(q))
            ..lineTo(x(q), y(p));
        }
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BracketPainter o) =>
      o.color != color || o.collapse != collapse;
}

/* ------------------------------------------------------------------ */
/*  ±10s button: the arrow kicks round with a spring + a ripple ring    */
/* ------------------------------------------------------------------ */
class _SkipSpinButton extends StatefulWidget {
  const _SkipSpinButton({
    required this.forward,
    required this.pulse,
    required this.onTap,
    required this.label,
    required this.child,
    this.size = 72,
  });
  final bool forward;
  final Listenable pulse;
  final VoidCallback onTap;
  final String label;
  final Widget child; // the dark disc + glyph
  final double size;

  @override
  State<_SkipSpinButton> createState() => _SkipSpinButtonState();
}

class _SkipSpinButtonState extends State<_SkipSpinButton>
    with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );

  @override
  void initState() {
    super.initState();
    widget.pulse.addListener(_kick);
  }

  @override
  void didUpdateWidget(covariant _SkipSpinButton old) {
    super.didUpdateWidget(old);
    if (old.pulse != widget.pulse) {
      old.pulse.removeListener(_kick);
      widget.pulse.addListener(_kick);
    }
  }

  @override
  void dispose() {
    widget.pulse.removeListener(_kick);
    _spin.dispose();
    _ring.dispose();
    super.dispose();
  }

  void _kick() {
    if (!mounted) return;
    _spin.value = 0;
    _spin.animateWith(SpringSimulation(_kSkipSpring, 0, 0, 22));
    _ring.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return _SpringButton(
      size: s,
      label: widget.label,
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: Listenable.merge([_spin, _ring]),
        child: widget.child,
        builder: (_, c) {
          final v = _spin.value;
          final ring = Curves.easeOutCubic.transform(_ring.value);
          final ringA = _ring.isAnimating ? (1 - ring) * 0.4 : 0.0;
          final d = s * (0.9 + 0.45 * ring);
          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (ringA > 0.01)
                Container(
                  width: d,
                  height: d,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: ringA),
                      width: 2,
                    ),
                  ),
                ),
              Transform.rotate(
                angle: (widget.forward ? 1 : -1) * 0.9 * v,
                child: Transform.scale(
                  scale: 1 + 0.1 * v.clamp(-0.3, 1.0),
                  child: c,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Double-tap skip flash ("20 seconds" accumulates while tapping)      */
/* ------------------------------------------------------------------ */
class _SkipFlash {
  const _SkipFlash(this.side, this.secs, this.tick);
  final int side; // -1 left, 1 right
  final int secs;
  final int tick;
}

class _SkipFlashLayer extends StatefulWidget {
  const _SkipFlashLayer({required this.flash});
  final ValueListenable<_SkipFlash?> flash;

  @override
  State<_SkipFlashLayer> createState() => _SkipFlashLayerState();
}

class _SkipFlashLayerState extends State<_SkipFlashLayer>
    with TickerProviderStateMixin {
  late final AnimationController _pop;
  late final AnimationController _fade;
  Timer? _hold;
  _SkipFlash? _cur;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController.unbounded(vsync: this);
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1,
    );
    widget.flash.addListener(_on);
  }

  @override
  void dispose() {
    widget.flash.removeListener(_on);
    _hold?.cancel();
    _pop.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _on() {
    final f = widget.flash.value;
    if (f == null || !mounted) return;
    _hold?.cancel();
    setState(() => _cur = f);
    _fade.value = 0; // visible
    _pop.value = 0;
    _pop.animateWith(SpringSimulation(_kSkipSpring, 0, 0, 14));
    _hold = Timer(const Duration(milliseconds: 650), () {
      if (mounted) _fade.forward();
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = _cur;
    if (f == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: Listenable.merge([_pop, _fade]),
      builder: (_, _) {
        final a = (1 - _fade.value).clamp(0.0, 1.0).toDouble();
        if (a < 0.01) return const SizedBox.shrink();
        final k = _pop.value.clamp(-0.3, 1.0).toDouble();
        final disc = Transform.scale(
          scale: 0.9 + 0.22 * k,
          child: Opacity(
            opacity: a,
            child: Container(
              width: 150,
              height: 150,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    f.side < 0
                        ? CupertinoIcons.backward_fill
                        : CupertinoIcons.forward_fill,
                    color: Colors.white,
                    size: 30,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${f.secs} seconds',
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return Row(
          children: [
            Expanded(
              child: Center(child: f.side < 0 ? disc : const SizedBox.shrink()),
            ),
            Expanded(
              child: Center(child: f.side > 0 ? disc : const SizedBox.shrink()),
            ),
          ],
        );
      },
    );
  }
}

class _ExplicitTrackBadge extends StatelessWidget {
  const _ExplicitTrackBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(3),
      ),
      child: const Text(
        'E',
        style: TextStyle(
          fontFamily: 'SF Pro',
          fontSize: 9.5,
          height: 1.0,
          fontWeight: FontWeight.w800,
          color: Colors.black,
        ),
      ),
    );
  }
}
