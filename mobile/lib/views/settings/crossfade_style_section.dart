
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_music_kit.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/widgets/zen_menu_route.dart';
import '../../models/track.dart';
import '../../services/auto_crossfade.dart';
import '../../services/crossfade_controller.dart';
import '../../services/listening_history_service.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';

class CrossfadePreviewPair {
  const CrossfadePreviewPair({
    required this.tag,
    required this.from,
    required this.to,
  });

  final String tag;
  final Track from, to;
}

class CrossfadeStyleSection extends StatefulWidget {
  const CrossfadeStyleSection({super.key});

  @override
  State<CrossfadeStyleSection> createState() => _CrossfadeStyleSectionState();
}

class _CrossfadeStyleSectionState extends State<CrossfadeStyleSection> {
  String? _pairKey;
  bool _previewBusy = false;

  String _key(CrossfadePreviewPair pair) => '${pair.from.id}:${pair.to.id}';

  List<CrossfadePreviewPair> _pairs(PlayerState player) {
    final songs = <Track>[];
    final seen = <String>{};
    for (final track in [
      ...player.history,
      ...ListeningHistoryService.instance.recentTracks,
    ]) {
      if (songs.length == 15) break;
      if (track.isVideo ||
          track.durationSeconds <= 0 ||
          track.source == 'local' ||
          track.id.startsWith('device_') ||
          !seen.add(track.id)) {
        continue;
      }
      songs.add(track);
    }
    final current = player.currentTrack;
    final queued = player.upNext;
    final next = queued.isEmpty ? null : queued.first;
    final currentEligible =
        current != null &&
        next != null &&
        current.id != next.id &&
        !current.isVideo &&
        !next.isVideo &&
        current.source != 'local' &&
        !current.id.startsWith('device_') &&
        next.source != 'local' &&
        !next.id.startsWith('device_') &&
        current.durationSeconds > 0;
    return [
      if (currentEligible)
        CrossfadePreviewPair(tag: 'Up Next', from: current, to: next),
      for (var i = 1; i < songs.length; i++)
        CrossfadePreviewPair(
          tag: 'Recently Played',
          from: songs[i],
          to: songs[i - 1],
        ),
    ];
  }

  Future<void> _showStylesSheet(
    SettingsState settings, {
    required bool autoPool,
    Offset? anchor,
  }) async {
    if (!autoPool) {
      final choice = await ZenDropdown.showCompact<String>(
        context: context,
        anchor: anchor,
        autoFloating: false,
        title: 'Transition Style',
        options: [
          for (final style in CrossfadeStyle.values) (value: style.id, label: style.label),
        ],
        selected: settings.crossfadeStyle,
        iconFor: (id) => CrossfadeStyle.fromId(id).icon,
      );
      if (choice != null && mounted) settings.setCrossfadeStyle(choice);
      return;
    }
    await ZenMenuRoute.dropdown<void>(
      context: context, anchor: anchor,
      builder: (ctx) => AnimatedBuilder(
        animation: settings,
        builder: (_, _) => ZenDropdown.actionList(title: 'Auto Effects', groups: [
          [
            if (settings.disabledAutoCrossfadeStyles.isNotEmpty)
              ZenDropdownItem(title: 'Enable All', icon: CupertinoIcons.checkmark_circle,
                onTap: settings.resetAutoCrossfadeStyles),
            for (final style in CrossfadeStyle.values)
              if (style != CrossfadeStyle.auto)
                ZenDropdownItem(
                  title: style.label, subtitle: style.blurb, icon: style.icon,
                  enabled: settings.crossfadeAutoFx || style.group == XfGroup.classic,
                  isSelected: !settings.disabledAutoCrossfadeStyles.contains(style.id) &&
                      (settings.crossfadeAutoFx || style.group == XfGroup.classic),
                  onTap: () => settings.toggleAutoCrossfadeStyle(style.id),
                ),
          ],
          [ZenDropdownItem(title: 'Done', icon: CupertinoIcons.checkmark,
            onTap: () => Navigator.of(ctx).pop())],
        ]),
      ),
    );
  }

  Future<void> _showPreviewPairsSheet(
    List<CrossfadePreviewPair> pairs, {Offset? anchor}
  ) async {
    final choice = await ZenDropdown.showPicker<CrossfadePreviewPair>(
      context: context,
      title: 'Preview Songs',
      anchor: anchor,
      options: [
        for (final pair in pairs)
          (
            value: pair,
            title: '${pair.from.title} → ${pair.to.title}',
            subtitle: '${pair.tag} · ${pair.from.artist}',
            coverUrl: pair.from.coverUrl,
            icon: CupertinoIcons.waveform,
          ),
      ],
    );
    if (mounted && choice != null) setState(() => _pairKey = _key(choice));
  }

  Widget _hairline() => const Divider(height: .5, indent: 20, color: AM.sep);

  Future<void> _togglePreview(
    PlayerState player,
    CrossfadePreviewPair? pair,
  ) async {
    if (_previewBusy) return;
    setState(() => _previewBusy = true);
    try {
      if (player.previewNotifier.value != null) {
        await player.stopCrossfadePreview();
      } else if (pair != null) {
        await player.startCrossfadePreview(pair.from, pair.to);
      }
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsState>();
    final player = context.watch<PlayerState>();
    final style = CrossfadeStyle.fromId(settings.crossfadeStyle);
    final enabled = settings.crossfadeSeconds > 0;
    final pairs = enabled ? _pairs(player) : const <CrossfadePreviewPair>[];
    CrossfadePreviewPair? pair;
    for (final candidate in pairs) {
      if (pair == null || _key(candidate) == _pairKey) pair = candidate;
      if (_key(candidate) == _pairKey) break;
    }
    final selected = pair;
    final plan = selected == null
        ? null
        : AutoCrossfade.resolve(
            from: selected.from,
            to: selected.to,
            setting: style.id,
            seconds: settings.crossfadeSeconds,
            allowFx: settings.crossfadeAutoFx,
            disabledStyles: settings.disabledAutoCrossfadeStyles,
          );

    return ValueListenableBuilder<XfPreview?>(
      valueListenable: player.previewNotifier,
      builder: (context, preview, _) {
        final running = preview != null;
        final editable = !_previewBusy && !running;
        final activeStyle = preview?.style ?? plan?.style ?? style;
        final activeReason = preview?.reason ?? plan?.reason ?? style.blurb;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _hairline(),
            AMRow(
              title: 'Transition Style',
              value: style.label,
              chevron: true,
              onMenuTap: editable
                  ? (anchor) => _showStylesSheet(settings, autoPool: false, anchor: anchor)
                  : null,
            ),
            if (enabled && style == CrossfadeStyle.auto) ...[
              _hairline(),
              AMSwitchRow(
                title: 'DJ and Production Effects',
                subtitle: 'Allow filters, risers, vinyl brake & reverb washes',
                value: settings.crossfadeAutoFx,
                onChanged: editable ? settings.setCrossfadeAutoFx : null,
              ),
              _hairline(),
              AMRow(
                title: 'Auto Effects',
                value: settings.disabledAutoCrossfadeStyles.isEmpty
                    ? 'All'
                    : '${CrossfadeStyle.values.length - 1 - settings.disabledAutoCrossfadeStyles.length} active',
                chevron: true,
                onMenuTap: editable
                    ? (anchor) => _showStylesSheet(settings, autoPool: true, anchor: anchor)
                    : null,
              ),
            ],
            if (enabled || running) ...[
              _hairline(),
              _CrossfadeVisualPreview(
                style: activeStyle,
                reason: activeReason,
                seconds: preview?.xf ?? settings.crossfadeSeconds,
                running: running,
                pairLabel: preview != null
                    ? '${preview.from.title} → ${preview.to.title}'
                    : selected != null
                    ? '${selected.from.title} → ${selected.to.title}'
                    : null,
              ),
              _hairline(),
              AMRow(
                title: running ? 'Stop Preview' : 'Preview Transition',
                titleColor: AM.rose,
                subtitle: preview != null
                    ? '${preview.from.title} → ${preview.to.title}'
                    : selected != null
                    ? '${selected.from.title} → ${selected.to.title}'
                    : 'Play two songs to preview a transition',
                trailing: _previewBusy
                    ? const CupertinoActivityIndicator(radius: 9)
                    : Icon(
                        running
                            ? CupertinoIcons.stop_circle_fill
                            : CupertinoIcons.play_circle_fill,
                        color: (selected == null && !running)
                            ? AM.label3
                            : AM.rose,
                        size: 22,
                      ),
                onTap: (_previewBusy || (!running && selected == null))
                    ? null
                    : () => _togglePreview(player, selected),
              ),
            ],
            if (enabled && pairs.length > 1 && editable) ...[
              _hairline(),
              AMRow(
                title: 'Preview Songs',
                value: selected?.from.title,
                chevron: true,
                onMenuTap: (anchor) => _showPreviewPairsSheet(pairs, anchor: anchor),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CrossfadeVisualPreview extends StatefulWidget {
  const _CrossfadeVisualPreview({
    required this.style,
    required this.reason,
    required this.seconds,
    required this.running,
    this.pairLabel,
  });

  final CrossfadeStyle style;
  final String reason;
  final int seconds;
  final bool running;
  final String? pairLabel;

  @override
  State<_CrossfadeVisualPreview> createState() =>
      _CrossfadeVisualPreviewState();
}

class _CrossfadeVisualPreviewState extends State<_CrossfadeVisualPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  )..repeat();

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: widget.running
                ? AM.rose.withValues(alpha: 0.40)
                : Colors.white.withValues(alpha: 0.08),
            width: 0.6,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(style.icon, size: 15, color: AM.rose),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    style.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AM.rose.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    widget.running ? 'LIVE · ${widget.seconds}s' : '${widget.seconds}s',
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AM.rose,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 56,
              child: widget.running
                  ? ValueListenableBuilder<double>(
                      valueListenable: CrossfadeController.instance.progress,
                      builder: (_, p, _) => CustomPaint(
                        painter: _CrossfadeCurvePainter(
                          style: style,
                          progress: p.clamp(0.0, 1.0),
                        ),
                      ),
                    )
                  : AnimatedBuilder(
                      animation: _loop,
                      builder: (_, _) => CustomPaint(
                        painter: _CrossfadeCurvePainter(
                          style: style,
                          progress: _loop.value,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Out: ${style.fxOut}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 11,
                      color: Color(0xFFA1A1A6),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'In: ${style.fxIn}',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 11,
                      color: AM.rose,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              widget.reason,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'SF Pro',
                fontSize: 11.5,
                color: Color(0xFF8E8E93),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CrossfadeCurvePainter extends CustomPainter {
  const _CrossfadeCurvePainter({
    required this.style,
    required this.progress,
  });

  final CrossfadeStyle style;
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const padY = 5.0;
    final usableH = h - padY * 2;
    const steps = 64;

    final gridPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.07)
        ..strokeWidth = 0.7;
      canvas.drawLine(
        Offset(0, h / 2),
        Offset(w, h / 2),
        gridPaint,
      );
      canvas.drawLine(
        Offset(w / 2, 0),
        Offset(w / 2, h),
        gridPaint,
      );

    final outPath = Path();
    final inPath = Path();
    final inFill = Path();

    for (var i = 0; i <= steps; i++) {
      final f = i / steps;
      final (outGain, inGain) = CrossfadeCurves.visual(style, f);
      final x = f * w;
      final yOut = padY + (1 - outGain.clamp(0.0, 1.0)) * usableH;
      final yIn = padY + (1 - inGain.clamp(0.0, 1.0)) * usableH;
      if (i == 0) {
        outPath.moveTo(x, yOut);
        inPath.moveTo(x, yIn);
        inFill.moveTo(x, h);
        inFill.lineTo(x, yIn);
      } else {
        outPath.lineTo(x, yOut);
        inPath.lineTo(x, yIn);
        inFill.lineTo(x, yIn);
      }
    }
    inFill.lineTo(w, h);
    inFill.close();

    canvas.drawPath(
        inFill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AM.rose.withValues(alpha: 0.22),
              AM.rose.withValues(alpha: 0.01),
            ],
          ).createShader(Rect.fromLTWH(0, 0, w, h)),
      );

    canvas.drawPath(
      outPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawPath(
      inPath,
      Paint()
        ..color = AM.rose
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    final p = progress;
    if (p != null) {
      final px = p.clamp(0.0, 1.0) * w;
      canvas.drawLine(
        Offset(px, 0),
        Offset(px, h),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.55)
          ..strokeWidth = 1.1,
      );
      final (outG, inG) = CrossfadeCurves.visual(style, p);
      final yIn = padY + (1 - inG.clamp(0.0, 1.0)) * usableH;
      final yOut = padY + (1 - outG.clamp(0.0, 1.0)) * usableH;
      canvas.drawCircle(
        Offset(px, yOut),
        3.0,
        Paint()..color = Colors.white.withValues(alpha: 0.85),
      );
      canvas.drawCircle(
        Offset(px, yIn),
        3.6,
        Paint()..color = AM.rose,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CrossfadeCurvePainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.progress != progress;
}
