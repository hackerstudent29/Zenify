import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_music_kit.dart';
import '../../models/track.dart';
import '../../services/auto_crossfade.dart';
import '../../services/crossfade_controller.dart';
import '../../services/dock_visibility.dart';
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

  Widget _hairline() => Container(
    height: 0.5,
    margin: const EdgeInsets.only(left: 16),
    color: AM.sep,
  );

  Future<void> _showStylesSheet(
    SettingsState settings, {
    required bool autoPool,
  }) {
    AM.tick();
    return DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        isScrollControlled: true,
        enableDrag: true,
        builder: (ctx) => AnimatedBuilder(
          animation: settings,
          builder: (ctx, _) {
            final safeBottom = MediaQuery.paddingOf(ctx).bottom;
            final maxH = MediaQuery.sizeOf(ctx).height * 0.74;
            final styles = [
              for (final s in CrossfadeStyle.values)
                if (!autoPool || s != CrossfadeStyle.auto) s,
            ];
            return BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxH),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xF21C1C1E),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(30),
                    ),
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.12),
                        width: 0.6,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.5),
                        blurRadius: 36,
                        offset: const Offset(0, -6),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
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
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 2, 16, 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      autoPool
                                          ? 'Auto Effects'
                                          : 'Transition Style',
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
                                    const SizedBox(height: 2),
                                    Text(
                                      autoPool
                                          ? 'Choose which effects Auto Crossfade can use'
                                          : 'Select how tracks blend between songs',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'SF Pro',
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: Color(0xFFA1A1A6),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (autoPool &&
                                  settings
                                      .disabledAutoCrossfadeStyles
                                      .isNotEmpty)
                                CupertinoButton(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  onPressed: () {
                                    AM.tick();
                                    settings.resetAutoCrossfadeStyles();
                                  },
                                  child: const Text(
                                    'Enable All',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AM.rose,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const Divider(
                          height: 0.5,
                          thickness: 0.5,
                          color: Color(0xFF38383A),
                        ),
                        Flexible(
                          child: ListView.separated(
                            shrinkWrap: true,
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.only(
                              bottom: math.max(16, safeBottom + 8),
                            ),
                            itemCount: styles.length,
                            separatorBuilder: (_, _) => const Divider(
                              height: 0.5,
                              thickness: 0.5,
                              indent: 58,
                              color: Color(0xFF38383A),
                            ),
                            itemBuilder: (_, i) {
                              final style = styles[i];
                              final selected =
                                  !autoPool &&
                                  settings.crossfadeStyle == style.id;
                              final enabledInPool = !settings
                                  .disabledAutoCrossfadeStyles
                                  .contains(style.id);
                              final lockedOff =
                                  autoPool &&
                                  !settings.crossfadeAutoFx &&
                                  style.group != XfGroup.classic;
                              return _StyleSheetRow(
                                style: style,
                                autoPool: autoPool,
                                selected: selected,
                                enabledInPool: enabledInPool,
                                lockedOff: lockedOff,
                                onTogglePool: lockedOff
                                    ? null
                                    : (_) {
                                        AM.tick();
                                        settings.toggleAutoCrossfadeStyle(
                                          style.id,
                                        );
                                      },
                                onSelect: autoPool
                                    ? null
                                    : () {
                                        AM.impact();
                                        settings.setCrossfadeStyle(style.id);
                                        Navigator.of(ctx).pop();
                                      },
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _showPreviewPairsSheet(List<CrossfadePreviewPair> pairs) async {
    AM.tick();
    final choice = await DockVisibility.runModal(
      () => showModalBottomSheet<CrossfadePreviewPair>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.50),
        isScrollControlled: true,
        enableDrag: true,
        builder: (ctx) {
          final safeBottom = MediaQuery.paddingOf(ctx).bottom;
          final maxH = MediaQuery.sizeOf(ctx).height * 0.64;
          return BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xF21C1C1E),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(30),
                  ),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.12),
                      width: 0.6,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: 36,
                      offset: const Offset(0, -6),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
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
                      const Padding(
                        padding: EdgeInsets.fromLTRB(20, 2, 20, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Preview Songs',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Display',
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: -0.3,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Pick two songs to test the transition',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFFA1A1A6),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: Color(0xFF38383A),
                      ),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.only(
                            bottom: math.max(16, safeBottom + 8),
                          ),
                          itemCount: pairs.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 0.5,
                            thickness: 0.5,
                            indent: 20,
                            color: Color(0xFF38383A),
                          ),
                          itemBuilder: (_, i) {
                            final candidate = pairs[i];
                            final selected = _key(candidate) == _pairKey;
                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  AM.impact();
                                  Navigator.of(ctx).pop(candidate);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 13,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${candidate.from.title} → ${candidate.to.title}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: 'SF Pro',
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w600,
                                                color: selected
                                                    ? AM.rose
                                                    : Colors.white,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${candidate.tag} · ${candidate.from.artist}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontFamily: 'SF Pro',
                                                fontSize: 12,
                                                color: Color(0xFFA1A1A6),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (selected) ...[
                                        const SizedBox(width: 10),
                                        const Icon(
                                          CupertinoIcons.checkmark_alt,
                                          size: 18,
                                          color: AM.rose,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted && choice != null) {
      setState(() => _pairKey = _key(choice));
    }
  }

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
              onTap: editable
                  ? () => _showStylesSheet(settings, autoPool: false)
                  : null,
            ),
            if (enabled && style == CrossfadeStyle.auto) ...[
              _hairline(),
              AMSwitchRow(
                title: 'DJ and Production Effects',
                subtitle: 'Allow filters, risers, vinyl brake & reverb washes',
                value: settings.crossfadeAutoFx,
                onChanged: editable ? settings.setCrossfadeAutoFx : (_) {},
              ),
              _hairline(),
              AMRow(
                title: 'Auto Effects',
                value: settings.disabledAutoCrossfadeStyles.isEmpty
                    ? 'All'
                    : '${CrossfadeStyle.values.length - 1 - settings.disabledAutoCrossfadeStyles.length} active',
                chevron: true,
                onTap: editable
                    ? () => _showStylesSheet(settings, autoPool: true)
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
                onTap: () => _showPreviewPairsSheet(pairs),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _StyleSheetRow extends StatelessWidget {
  const _StyleSheetRow({
    required this.style,
    required this.autoPool,
    required this.selected,
    required this.enabledInPool,
    required this.lockedOff,
    this.onTogglePool,
    this.onSelect,
  });

  final CrossfadeStyle style;
  final bool autoPool;
  final bool selected;
  final bool enabledInPool;
  final bool lockedOff;
  final ValueChanged<bool>? onTogglePool;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final active = autoPool ? (enabledInPool && !lockedOff) : selected;
    return Material(
      color: selected
          ? AM.rose.withValues(alpha: 0.12)
          : Colors.transparent,
      child: InkWell(
        onTap: onSelect,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: active
                      ? AM.rose.withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: active
                        ? AM.rose.withValues(alpha: 0.38)
                        : Colors.white.withValues(alpha: 0.08),
                    width: 0.6,
                  ),
                ),
                child: Icon(
                  style.icon,
                  size: 16,
                  color: active ? AM.rose : const Color(0xFFA1A1A6),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            style.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: lockedOff
                                  ? const Color(0xFF636366)
                                  : (selected ? AM.rose : Colors.white),
                            ),
                          ),
                        ),
                        if (style != CrossfadeStyle.auto) ...[
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 42,
                            height: 16,
                            child: CustomPaint(
                              painter: _CrossfadeCurvePainter(
                                style: style,
                                progress: null,
                                mini: true,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      style.blurb,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 12,
                        color: lockedOff
                            ? const Color(0xFF545458)
                            : const Color(0xFFA1A1A6),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (autoPool)
                CupertinoSwitch(
                  value: enabledInPool && !lockedOff,
                  activeTrackColor: AM.rose,
                  onChanged: onTogglePool,
                )
              else if (selected)
                const Icon(
                  CupertinoIcons.checkmark_alt,
                  size: 18,
                  color: AM.rose,
                ),
            ],
          ),
        ),
      ),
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
    this.mini = false,
  });

  final CrossfadeStyle style;
  final double? progress;
  final bool mini;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final padY = mini ? 2.0 : 5.0;
    final usableH = h - padY * 2;
    final steps = mini ? 24 : 64;

    if (!mini) {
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
    }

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

    if (!mini) {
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
    }

    canvas.drawPath(
      outPath,
      Paint()
        ..color = Colors.white.withValues(alpha: mini ? 0.38 : 0.48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = mini ? 1.3 : 1.9
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawPath(
      inPath,
      Paint()
        ..color = AM.rose
        ..style = PaintingStyle.stroke
        ..strokeWidth = mini ? 1.5 : 2.2
        ..strokeCap = StrokeCap.round,
    );

    final p = progress;
    if (p != null && !mini) {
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
      oldDelegate.progress != progress ||
      oldDelegate.mini != mini;
}
