part of 'search_screen.dart';

const double _kLandingTitleTop = 10;
const double _kLandingTitleExtent = 58;
const double _kLandingFieldGap = 14;
const double _kPinnedFieldGap = 8;

double _landingFieldTop(double safeTop, double offset) =>
    math.max(safeTop + _kPinnedFieldGap,
        safeTop + _kLandingTitleTop + _kLandingTitleExtent - offset);

/// A single launcher stays mounted across the complete browse scroll. Only
/// its position (not the grid or search state) listens to the scroll offset.
class _LandingSearchOverlay extends StatelessWidget {
  const _LandingSearchOverlay({
    required this.controller,
    required this.topPad,
    required this.field,
  });

  final ScrollController controller;
  final double topPad;
  final Widget field;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: _DiscoverySearchSurface(child: field),
      builder: (context, child) {
        final offset = controller.hasClients && controller.positions.length == 1
            ? controller.offset
            : 0.0;
        final top = _landingFieldTop(topPad, math.max(0.0, offset));
        return SizedBox(
          height: top + _kSearchFieldHeight,
          child: Stack(
            children: [
              _statusScrim(topPad),
              Positioned(
                top: top,
                left: _kEdge,
                right: _kEdge,
                child: child!,
              ),
            ],
          ),
        );
      },
    );
  }
}

Widget _statusScrim(double topPad) => Positioned(
  top: 0,
  left: 0,
  right: 0,
  height: topPad + 8,
  child: const IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x66000000), Colors.transparent],
          stops: [0.0, 0.65, 1.0],
        ),
      ),
    ),
  ),
);

class _DiscoverySearchSurface extends StatelessWidget {
  const _DiscoverySearchSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AppleGlass(
    borderRadius: BorderRadius.circular(12),
    shadow: false,
    overrideBaseColor: 'black',
    overrideSpecularRim: false,
    musicChrome: true,
    child: child,
  );
}

class _ActiveSearchOverlay extends StatelessWidget {
  const _ActiveSearchOverlay({required this.topPad, required this.field});
  final double topPad;
  final Widget field;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: topPad + _kPinnedFieldGap + _kSearchFieldHeight + 6,
    child: Stack(
      children: [
        _statusScrim(topPad),
        Positioned(
          top: topPad + _kPinnedFieldGap,
          left: _kEdge,
          right: _kEdge,
          child: _DiscoverySearchSurface(child: field),
        ),
      ],
    ),
  );
}

/// Reserve space for the bottom chrome actually displayed by the shell.
/// When the keyboard is visible the nested Scaffold already resizes.
class _SearchBottomClearance extends StatelessWidget {
  const _SearchBottomClearance({required this.safeBottom, required this.keyboardVisible});
  final double safeBottom;
  final bool keyboardVisible;

  @override
  Widget build(BuildContext context) {
    final hasTrack = context.select<PlayerState, bool>(
      (state) => state.currentTrack != null,
    );
    final width = MediaQuery.sizeOf(context).width;
    return ListenableBuilder(
      listenable: Listenable.merge([
        DockVisibility.hideNavDockNotifier,
        DockVisibility.hideMiniPlayerNotifier,
        LiquidGlassController.instance.musicDock,
      ]),
      builder: (context, _) {
        if (keyboardVisible) return const SizedBox(height: 12);
        final music = LiquidGlassController.instance.musicDock.value;
        final dock = !DockVisibility.isNavDockHidden;
        final mini = hasTrack && !DockVisibility.isMiniPlayerHidden;
        final dockHeight = music ? MusicChromeMetrics.dockHeight(width) : 54.0;
        final miniHeight = music ? MusicChromeMetrics.miniHeight(width) : 54.0;
        final gap = music ? MusicChromeMetrics.stackGap(width) : 6.0;
        final base = music ? MusicChromeMetrics.bottomGap : 8.0;
        // Reserve the expanded geometry for the classic collapsible dock to
        // prevent the list from changing extent during a scroll gesture.
        return SizedBox(
          height: safeBottom + 12 + (dock || mini ? base : 0)
              + (dock ? dockHeight : 0) + (mini ? miniHeight : 0)
              + (dock && mini ? gap : 0),
        );
      },
    );
  }
}
