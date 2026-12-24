import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../services/crossfade_controller.dart';

/// Keeps the outgoing widget mounted for the native crossfade's duration.
class XfadeLayer extends StatelessWidget {
  const XfadeLayer({
    super.key,
    required this.incoming,
    required this.outgoing,
    this.crossDissolve = false,
    this.motion = false,
  });

  final Widget incoming;
  final Widget Function(XfadeSession session) outgoing;
  final bool crossDissolve;
  final bool motion;

  @override
  Widget build(BuildContext context) {
    final controller = CrossfadeController.instance;
    final move = motion && !MediaQuery.disableAnimationsOf(context);
    return ValueListenableBuilder<XfadeSession?>(
      valueListenable: controller.session,
      child: incoming,
      builder: (_, session, base) {
        final previous = session == null
            ? null
            : ExcludeSemantics(child: IgnorePointer(child: outgoing(session)));
        return ValueListenableBuilder<double>(
          valueListenable: controller.progress,
          child: base,
          builder: (_, progress, next) {
            final (out, into) = session == null
                ? (0.0, 1.0)
                : CrossfadeCurves.visual(session.style, progress);
            final oldAlpha = out.clamp(0.0, 1.0).toDouble();
            final newAlpha = into.clamp(0.0, 1.0).toDouble();
            final travel = switch (session?.style.group) {
              XfGroup.dj => 10.0,
              XfGroup.production => 7.0,
              _ => 4.0,
            };
            Widget incomingLayer = next!;
            Widget? outgoingLayer = previous;
            if (move) {
              incomingLayer = Transform.translate(
                offset: Offset(0, travel * (1 - newAlpha)),
                child: Transform.scale(
                  scale: 1 + 0.025 * (1 - newAlpha),
                  child: incomingLayer,
                ),
              );
              if (outgoingLayer != null) {
                outgoingLayer = Transform.translate(
                  offset: Offset(0, -travel * (1 - oldAlpha)),
                  child: outgoingLayer,
                );
              }
            }
            if (crossDissolve) {
              incomingLayer = IgnorePointer(
                ignoring: newAlpha < 0.5,
                child: Opacity(opacity: newAlpha, child: incomingLayer),
              );
            }
            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                incomingLayer,
                if (outgoingLayer != null)
                  Positioned.fill(
                    child: Opacity(opacity: oldAlpha, child: outgoingLayer),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Erases the outgoing track's title/artist backwards and writes the incoming
/// track's letters forward during an active crossfade, starting slowly and
/// gradually accelerating until the crossfade completes.
///
/// Outside of an active crossfade, renders [idleChild] (or a plain [Text] if
/// [idleChild] is omitted) so existing widgets such as `SwapText` and
/// `InteractiveArtistsText` preserve their normal behavior.
class CrossfadeTypewriterText extends StatelessWidget {
  const CrossfadeTypewriterText({
    super.key,
    required this.text,
    required this.outgoingText,
    required this.style,
    this.idleChild,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  final String text;
  final String Function(XfadeSession session) outgoingText;
  final TextStyle style;
  final Widget? idleChild;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  static String _computeDisplayText({
    required String oldText,
    required String newText,
    required int sessionMs,
    required double progress,
  }) {
    final p = progress.clamp(0.0, 1.0).toDouble();
    final totalMs = sessionMs > 0 ? sessionMs.toDouble() : 6000.0;
    final windowMs = math.min(6000.0, totalMs);
    final remainingMs = totalMs * (1.0 - p);

    // Hold the current/outgoing name until the last 6 seconds of the song.
    if (remainingMs > windowMs) {
      return oldText;
    }

    final localP = (1.0 - remainingMs / windowMs).clamp(0.0, 1.0).toDouble();
    // Gentle, fluid acceleration: starts slow and gradually speeds up to completion.
    final eased = math.pow(localP, 1.45).toDouble();

    const eraseEnd = 0.48;
    const writeStart = 0.52;

    if (eased < eraseEnd) {
      final oldChars = oldText.characters.toList(growable: false);
      if (oldChars.isEmpty) return '';
      final u = (eased / eraseEnd).clamp(0.0, 1.0);
      final keep = ((1.0 - u) * oldChars.length).ceil().clamp(
        0,
        oldChars.length,
      );
      return oldChars.take(keep).join();
    }

    if (eased < writeStart) {
      return '';
    }

    final newChars = newText.characters.toList(growable: false);
    if (newChars.isEmpty) return '';
    final u = ((eased - writeStart) / (1.0 - writeStart)).clamp(0.0, 1.0);
    final write = (u * newChars.length).floor().clamp(0, newChars.length);
    return newChars.take(write).join();
  }

  @override
  Widget build(BuildContext context) {
    final controller = CrossfadeController.instance;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final fallback =
        idleChild ??
        Text(
          text,
          style: style,
          maxLines: maxLines,
          overflow: overflow,
          textAlign: textAlign,
        );

    return ValueListenableBuilder<XfadeSession?>(
      valueListenable: controller.session,
      child: fallback,
      builder: (_, session, base) {
        if (session == null || reduce) return base!;
        final oldText = outgoingText(session);
        return ValueListenableBuilder<double>(
          valueListenable: controller.progress,
          builder: (_, progress, _) {
            final shown = _computeDisplayText(
              oldText: oldText,
              newText: text,
              sessionMs: session.ms,
              progress: progress,
            );
            return Text(
              shown,
              style: style,
              maxLines: maxLines,
              overflow: overflow,
              textAlign: textAlign,
            );
          },
        );
      },
    );
  }
}
