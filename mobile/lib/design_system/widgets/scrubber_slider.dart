import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../tokens/app_typography.dart';

/// Custom seekbar with position-only updates, animated drag expansion,
/// elapsed/remaining labels, and an optional centred quality widget.
/// Legacy geometry is the default; referenceStyle is opt-in for Now Playing.
class ScrubberSlider extends StatefulWidget {
  const ScrubberSlider({
    super.key,
    required this.positionNotifier,
    required this.duration,
    required this.onSeek,
    this.activeColor,
    this.trackColor,
    this.timeColor,
    this.middleWidget,
    this.referenceStyle = false,
    this.compact = false,
    this.enabled = true,
  });

  final ValueNotifier<Duration> positionNotifier;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final Color? activeColor;
  final Color? trackColor;
  final Color? timeColor;
  final Widget? middleWidget;
  final bool referenceStyle;
  final bool compact;

  /// False for the outgoing visual during a crossfade.
  final bool enabled;

  @override
  State<ScrubberSlider> createState() => _ScrubberSliderState();
}

class _ScrubberSliderState extends State<ScrubberSlider> {
  bool _isDragging = false;
  double _dragPositionMs = 0;

  bool get _canSeek => widget.enabled && widget.duration > Duration.zero;
  double get _totalMs =>
      math.max(1.0, widget.duration.inMilliseconds.toDouble());

  @override
  void didUpdateWidget(covariant ScrubberSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A replaced track must never receive an in-progress gesture from the old one.
    if (oldWidget.positionNotifier != widget.positionNotifier ||
        oldWidget.duration != widget.duration ||
        !_canSeek) {
      _isDragging = false;
      _dragPositionMs = 0;
    }
  }

  String _formatTime(Duration d) {
    final safe = d.isNegative ? Duration.zero : d;
    final mins = safe.inMinutes;
    final secs = (safe.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _formatRemaining(Duration pos, Duration total) =>
      '-${_formatTime(total - pos)}';

  double _msAt(double x, double width) =>
      width <= 0 ? 0.0 : (x / width).clamp(0.0, 1.0).toDouble() * _totalMs;

  void _commit(double ms) {
    if (!_canSeek) return;
    widget.onSeek(Duration(milliseconds: ms.clamp(0.0, _totalMs).round()));
  }

  void _cancel() {
    if (_isDragging && mounted) setState(() => _isDragging = false);
  }

  @override
  Widget build(BuildContext context) {
    final hasDuration = widget.duration > Duration.zero;
    final active = widget.activeColor ?? Colors.white.withValues(alpha: 0.6);
    final track = widget.trackColor ?? Colors.white.withValues(alpha: 0.2);
    final reference = widget.referenceStyle;
    final timeStyle = AppTypography.timer.copyWith(
      color: widget.timeColor ?? Colors.white.withValues(alpha: 0.55),
      fontSize: reference ? 12.0 : AppTypography.timer.fontSize,
      fontWeight: reference ? FontWeight.w400 : AppTypography.timer.fontWeight,
    );

    return ValueListenableBuilder<Duration>(
      valueListenable: widget.positionNotifier,
      builder: (context, position, _) {
        final currentMs = !hasDuration
            ? 0.0
            : (_isDragging
                      ? _dragPositionMs
                      : position.inMilliseconds.toDouble())
                  .clamp(0.0, _totalMs)
                  .toDouble();
        final progress = hasDuration
            ? (currentMs / _totalMs).clamp(0.0, 1.0).toDouble()
            : 0.0;
        final displayed = Duration(milliseconds: currentMs.round());
        final elapsed = Text(
          _formatTime(displayed),
          style: timeStyle,
          maxLines: 1,
        );
        final remaining = Text(
          _formatRemaining(displayed, widget.duration),
          style: timeStyle,
          maxLines: 1,
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              slider: true,
              label: 'Playback position',
              value:
                  '${_formatTime(displayed)} of ${_formatTime(widget.duration)}',
              increasedValue: _canSeek
                  ? '${_formatTime(Duration(milliseconds: (displayed.inMilliseconds + 5000).clamp(0, widget.duration.inMilliseconds)))} of ${_formatTime(widget.duration)}'
                  : null,
              decreasedValue: _canSeek
                  ? '${_formatTime(Duration(milliseconds: (displayed.inMilliseconds - 5000).clamp(0, widget.duration.inMilliseconds)))} of ${_formatTime(widget.duration)}'
                  : null,
              onIncrease: _canSeek ? () => _commit(currentMs + 5000) : null,
              onDecrease: _canSeek ? () => _commit(currentMs - 5000) : null,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  if (!width.isFinite || width <= 0)
                    return const SizedBox(height: 38);
                  final trackHeight = _isDragging
                      ? (reference ? 11.0 : 13.0)
                      : (reference ? 7.0 : 10.0);
                  final thumbSize = reference ? 14.0 : 16.0;
                  final thumbX = math.max(0.0, width - thumbSize) * progress;

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // Tap-up is intentional: a drag never triggers an extra seek on touch-down.
                    onTapUp: !_canSeek
                        ? null
                        : (details) {
                            _commit(_msAt(details.localPosition.dx, width));
                            HapticFeedback.selectionClick();
                          },
                    onHorizontalDragStart: !_canSeek
                        ? null
                        : (details) {
                            setState(() {
                              _isDragging = true;
                              _dragPositionMs = _msAt(
                                details.localPosition.dx,
                                width,
                              );
                            });
                            HapticFeedback.selectionClick();
                          },
                    onHorizontalDragUpdate: !_canSeek
                        ? null
                        : (details) {
                            if (!_isDragging) return;
                            setState(
                              () => _dragPositionMs = _msAt(
                                details.localPosition.dx,
                                width,
                              ),
                            );
                          },
                    onHorizontalDragEnd: !_canSeek
                        ? null
                        : (_) {
                            if (!_isDragging) return;
                            final ms = _dragPositionMs;
                            setState(() => _isDragging = false);
                            _commit(ms);
                            HapticFeedback.lightImpact();
                          },
                    onHorizontalDragCancel: _canSeek ? _cancel : null,
                    child: SizedBox(
                      height: widget.compact ? 22 : 38,
                      width: width,
                      child: Align(
                        // Track centre at 25dp in the reference's 38dp touch area.
                        alignment: Alignment.center,
                        child: Transform.translate(
                          offset: Offset(0, (reference && !widget.compact) ? 6 : 0),
                          child: SizedBox(
                            width: width,
                            height: widget.compact ? 14 : 18,
                            child: Stack(
                              alignment: Alignment.centerLeft,
                              clipBehavior: Clip.none,
                              children: [
                                TweenAnimationBuilder<double>(
                                  tween: Tween<double>(end: trackHeight),
                                  duration: const Duration(milliseconds: 160),
                                  curve: Curves.easeOutCubic,
                                  builder: (_, h, _) => CustomPaint(
                                    size: Size(width, h),
                                    painter: _ScrubberTrackPainter(
                                      progress: progress,
                                      trackColor: track,
                                      activeColor: _isDragging
                                          ? active.withValues(alpha: 0.95)
                                          : active,
                                    ),
                                  ),
                                ),
                                if (_isDragging)
                                  Positioned(
                                    left: thumbX,
                                    child: Container(
                                      width: thumbSize,
                                      height: thumbSize,
                                      decoration: BoxDecoration(
                                        color: active.withValues(alpha: 0.95),
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.4,
                                            ),
                                            blurRadius: 6,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (reference)
              SizedBox(
                height: 22,
                child: LayoutBuilder(
                  builder: (_, constraints) => Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.26,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: elapsed,
                          ),
                        ),
                      ),
                      if (widget.middleWidget != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.46,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: widget.middleWidget!,
                          ),
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.26,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: remaining,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    elapsed,
                    if (widget.middleWidget != null) widget.middleWidget!,
                    remaining,
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ScrubberTrackPainter extends CustomPainter {
  const _ScrubberTrackPainter({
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
        ..isAntiAlias = true,
    );
    if (progress <= 0) return;
    final activeWidth = math.min(
      size.width,
      math.max(size.width * progress, size.height),
    );
    final activeRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, activeWidth, size.height),
      radius,
    );
    canvas.save();
    canvas.clipRRect(trackRRect);
    canvas.drawRRect(
      activeRRect,
      Paint()
        ..color = activeColor
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ScrubberTrackPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}
