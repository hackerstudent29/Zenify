import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../design_system/apple/apple_music_kit.dart' show AM;
import '../../design_system/widgets/media_action_surface.dart';
import '../../design_system/widgets/monogram_avatar.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../design_system/zen.dart';
import '../../models/track.dart';
import '../../services/api_service.dart';
import '../../services/auth_state.dart';
import '../../services/dock_visibility.dart';
import '../../services/player_state.dart';
import '../../services/settings_service.dart';
import '../../services/studio_fx_state.dart';
import '../../services/suggest_less_service.dart';
import '../../utils/media_normalizer.dart';

const int kMaxReportScreenshots = 5;
const _rose = AM.rose;

bool _reduced(BuildContext context) =>
    SettingsState.instance.reduceMotion ||
    MediaQuery.disableAnimationsOf(context);

TextStyle _sf(
  Color color,
  double size, {
  FontWeight weight = FontWeight.w400,
  double? height,
  double? letterSpacing = -0.2,
}) => TextStyle(
  fontFamily: 'SF Pro',
  color: color,
  fontSize: size,
  fontWeight: weight,
  height: height,
  letterSpacing: letterSpacing,
);

/// Configuration for a track/playback complaint category inside [ReportIssueSheet].
class ReportIssueCategory {
  const ReportIssueCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.subIssues,
    required this.solutionPresets,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<String> subIssues;
  final List<String> solutionPresets;
}

const List<ReportIssueCategory> kReportIssueCategories = [
  ReportIssueCategory(
    id: 'playback_error',
    title: 'Audio / Video Not Playing',
    subtitle: 'Infinite loading, silent playback, or stops midway',
    icon: CupertinoIcons.play_circle_fill,
    subIssues: [
      'Won\'t start playing',
      'Buffering forever',
      'Audio cuts out midway',
      'Video freezes or out of sync',
      'Stops in background',
    ],
    solutionPresets: [
      'Switch to working 320kbps stream source',
      'Re-resolve track stream & cache',
      'Fix video audio-sync alignment',
      'Replace unplayable track source',
    ],
  ),
  ReportIssueCategory(
    id: 'wrong_audio_or_version',
    title: 'Wrong Song / Version / Cover',
    subtitle: 'Plays wrong track, remix, slowed/lofi, or preview clip',
    icon: CupertinoIcons.arrow_swap,
    subIssues: [
      'Plays completely wrong song',
      'Slowed / Lofi / Remix instead of original',
      'Short clip or teaser instead of full song',
      'Wrong album cover or video',
      'Live / cover upload by mistake',
    ],
    solutionPresets: [
      'Replace with official studio version',
      'Match original soundtrack release',
      'Remove low-quality fan upload',
      'Link correct 16:9 music video',
    ],
  ),
  ReportIssueCategory(
    id: 'lyrics_issue',
    title: 'Lyrics Missing or Out of Sync',
    subtitle: 'Wrong language script, bad timing, or no word-sync',
    icon: CupertinoIcons.quote_bubble_fill,
    subIssues: [
      'Lyrics belong to a different song',
      'Timing is early or delayed',
      'Wrong language or romanization',
      'Missing synced / word-by-word lines',
      'Wrong verses or typos',
    ],
    solutionPresets: [
      'Fetch synced lyrics from better source',
      'Re-align lyric timestamps to audio',
      'Fix native / romanized script match',
      'Add missing official lyrics',
    ],
  ),
  ReportIssueCategory(
    id: 'metadata_error',
    title: 'Wrong Title, Artist, or Album',
    subtitle: 'Wrong artist credits, messy title, or wrong movie/album link',
    icon: CupertinoIcons.tag_fill,
    subIssues: [
      'Miscredited or missing artist',
      'Links to wrong album or movie',
      'Cluttered / noisy song title',
      'Wrong release year or credits',
    ],
    solutionPresets: [
      'Fix primary artist & composer tags',
      'Link correct parent movie / album',
      'Clean display title formatting',
      'Merge duplicate catalog entry',
    ],
  ),
  ReportIssueCategory(
    id: 'audio_quality',
    title: 'Poor Audio Quality / Volume',
    subtitle: 'Low bitrate, distortion, crackling, or loudness mismatch',
    icon: CupertinoIcons.waveform,
    subIssues: [
      'Muffled or low bitrate sound',
      'Static crackling or clipping',
      'Extremely quiet compared to others',
      'Channels / FX sound broken',
    ],
    solutionPresets: [
      'Upgrade stream to clean 320kbps source',
      'Normalize track loudness levels',
      'Replace distorted audio encode',
    ],
  ),
  ReportIssueCategory(
    id: 'download_offline',
    title: 'Download / Offline Issue',
    subtitle: 'Download failed, corrupted offline file, or won\'t play offline',
    icon: CupertinoIcons.arrow_down_circle_fill,
    subIssues: [
      'Download stuck or fails',
      'Downloaded song won\'t play offline',
      'Downloaded video has no sound',
      'Missing offline lyrics or cover',
    ],
    solutionPresets: [
      'Fix offline muxer / audio container',
      'Allow retry from fallback stream',
      'Bundle artwork & lyrics with download',
    ],
  ),
  ReportIssueCategory(
    id: 'explicit_or_content',
    title: 'Inappropriate / Spam / Copyright',
    subtitle: 'Spam upload, misleading audio, or policy concern',
    icon: CupertinoIcons.exclamationmark_shield_fill,
    subIssues: [
      'Spam or fake clickbait upload',
      'Offensive or mislabeled content',
      'Unwanted podcast / talk audio',
      'Rights or takedown concern',
    ],
    solutionPresets: [
      'Remove spam / misleading upload',
      'Hide from recommendations',
      'Review and verify track source',
    ],
  ),
  ReportIssueCategory(
    id: 'other_bug',
    title: 'Other Issue / Suggestion',
    subtitle: 'UI glitch, unexpected behavior, or general feedback',
    icon: CupertinoIcons.wrench_fill,
    subIssues: [
      'UI overlap or freeze',
      'Wrong navigation destination',
      'Queue or MiniPlayer glitch',
      'Other issue',
    ],
    solutionPresets: [
      'Fix layout or screen behavior',
      'Improve detection for this track',
      'Custom fix (described below)',
    ],
  ),
];

/// Screenshot bytes selected by the user (max 5 per report).
@immutable
class ReportScreenshotAttachment {
  const ReportScreenshotAttachment({
    required this.bytes,
    required this.filename,
    required this.sizeBytes,
  });

  final Uint8List bytes;
  final String filename;
  final int sizeBytes;
}

typedef ReportScreenshotPickerFn = Future<List<ReportScreenshotAttachment>>
    Function(int maxCount);

typedef SubmitTrackReportFn = Future<
    ({
      bool ok,
      String? ticketCode,
      String? error,
      Map<String, dynamic>? report,
    })> Function({
  required Map<String, dynamic> payload,
  required List<({List<int> bytes, String filename})> screenshots,
});

/// Lightweight glass report sheet matching SleepTimerSheet / StudioFxSheet.
class ReportIssueSheet extends StatefulWidget {
  const ReportIssueSheet({
    super.key,
    required this.track,
    this.contextSource,
    this.isLandscape = false,
    this.screenshotPicker,
    this.onSubmit,
    this.playbackPosition,
    this.collectDiagnostics,
    this.draftScope,
  });

  final Track track;
  final String? contextSource;
  final bool isLandscape;
  final ReportScreenshotPickerFn? screenshotPicker;
  final SubmitTrackReportFn? onSubmit;

  /// Optional one-shot position reader; must return null for another track.
  final Duration? Function()? playbackPosition;

  /// Optional synchronous snapshot of already-available, non-sensitive diagnostics.
  final Map<String, dynamic> Function(String category)? collectDiagnostics;

  /// Supply the authenticated account ID to enable in-memory draft restoration.
  final String? draftScope;

  static Future<void> show(
    BuildContext context, {
    required Track track,
    String? contextSource,
    bool landscape = false,
    Duration? Function()? playbackPosition,
    Map<String, dynamic> Function(String category)? collectDiagnostics,
    String? draftScope,
  }) {
    HapticFeedback.selectionClick();
    final player = Provider.of<PlayerState?>(context, listen: false);
    final auth = Provider.of<AuthState?>(context, listen: false);
    final fx = Provider.of<StudioFxState?>(context, listen: false);
    final scope =
        draftScope ?? (auth?.isLoggedIn == true ? auth?.user?.id : null);
    _ReportIssueSheetState._useScope(scope);
    Duration? readPosition() =>
        player?.currentTrack?.id == track.id ? player?.positionNotifier.value : null;
    final reduce = _reduced(context);
    return DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.27),
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        useSafeArea: true,
        sheetAnimationStyle: reduce
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 260),
                reverseDuration: Duration(milliseconds: 200),
              ),
        builder: (_) => ReportIssueSheet(
          track: track,
          contextSource: contextSource,
          isLandscape: landscape,
          playbackPosition: playbackPosition ?? readPosition,
          collectDiagnostics: collectDiagnostics ??
              (_) => {
                if (fx != null && player?.currentTrack?.id == track.id)
                  'studioFxEnabled': !fx.isBypassed,
              },
          draftScope: scope,
        ),
      ),
    );
  }

  /// Call on sign-out/account change. Drafts are never persisted to disk.
  static void clearDraft() => _ReportIssueSheetState._useScope(null);

  @override
  State<ReportIssueSheet> createState() => _ReportIssueSheetState();
}

class _ReportShot {
  const _ReportShot({required this.name, this.file, this.bytes});
  final String name;
  final XFile? file;
  final Uint8List? bytes;

  Future<Uint8List> read() async => bytes ?? await file!.readAsBytes();
  Future<int> size() async => bytes?.length ?? await file!.length();

  Widget thumbnail() {
    if (file != null) {
      return Image.file(
        File(file!.path),
        width: 48,
        height: 48,
        cacheWidth: 112,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(CupertinoIcons.photo),
      );
    }
    return Image.memory(
      bytes!,
      width: 48,
      height: 48,
      cacheWidth: 112,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const Icon(CupertinoIcons.photo),
    );
  }
}

class _ReportDraft {
  const _ReportDraft({
    required this.scope,
    required this.trackId,
    required this.category,
    required this.issues,
    required this.solutions,
    required this.severity,
    required this.frequency,
    required this.description,
    required this.solution,
    required this.link,
    required this.diagnostics,
    required this.position,
    required this.shots,
  });
  final String scope, trackId, severity, frequency, description, solution, link;
  final String? category;
  final Set<String> issues, solutions;
  final bool diagnostics;
  final Duration? position;
  final List<_ReportShot> shots;
}

class _ReportIssueSheetState extends State<ReportIssueSheet> {
  static const _maxBytes = 8 * 1024 * 1024;
  static _ReportDraft? _draft;
  static String? _scope;
  static String? _lastSignature, _lastTicket;
  static DateTime? _lastSentAt;

  static void _useScope(String? scope) {
    if (scope == null || _scope != scope) {
      _draft = null;
      _lastSignature = null;
      _lastTicket = null;
      _lastSentAt = null;
      _scope = scope;
    }
  }

  final _note = TextEditingController();
  final _solution = TextEditingController();
  final _link = TextEditingController();
  final _issues = <String>{};
  final _solutions = <String>{};
  final _shots = <_ReportShot>[];
  final _expanded = <String>{};

  String? _categoryId, _error, _ticket;
  String _severity = 'medium', _frequency = 'sometimes';
  bool _diagnostics = false, _busy = false, _picking = false;
  bool _received = false, _closing = false, _duplicate = false, _confirming = false;
  Duration? _position;

  ReportIssueCategory? get _category {
    for (final category in kReportIssueCategories) {
      if (category.id == _categoryId) return category;
    }
    return null;
  }

  bool get _dirty =>
      _categoryId != null ||
      _note.text.isNotEmpty ||
      _solution.text.isNotEmpty ||
      _link.text.isNotEmpty ||
      _shots.isNotEmpty ||
      _diagnostics ||
      _position != null ||
      _severity != 'medium' ||
      _frequency != 'sometimes';

  @override
  void initState() {
    super.initState();
    _useScope(widget.draftScope);
    final d = _draft;
    if (d != null &&
        widget.draftScope != null &&
        d.scope == widget.draftScope &&
        d.trackId == widget.track.id) {
      _categoryId = d.category;
      _issues.addAll(d.issues);
      _solutions.addAll(d.solutions);
      _severity = d.severity;
      _frequency = d.frequency;
      _note.text = d.description;
      _solution.text = d.solution;
      _link.text = d.link;
      _diagnostics = d.diagnostics;
      _position = d.position;
      _shots.addAll(d.shots);
      _draft = null;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    _solution.dispose();
    _link.dispose();
    super.dispose();
  }

  void _saveDraft() {
    final scope = widget.draftScope;
    if (scope == null) return;
    _draft = _ReportDraft(
      scope: scope,
      trackId: widget.track.id,
      category: _categoryId,
      issues: Set.of(_issues),
      solutions: Set.of(_solutions),
      severity: _severity,
      frequency: _frequency,
      description: _note.text,
      solution: _solution.text,
      link: _link.text,
      diagnostics: _diagnostics,
      position: _position,
      shots: List.of(_shots),
    );
  }

  Future<void> _close() async {
    if (_busy || _picking || _closing || _confirming) return;
    if (!_received && _dirty) {
      _confirming = true;
      final result = await _showSupportGlassSheet<String>(
        context,
        title: 'Keep your report?',
        body: (sheetContext, fg) => Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.draftScope == null
                    ? 'Your unsent report will be discarded.'
                    : 'You can finish it later in this app session.',
                style: _sf(fg.withValues(alpha: .65), 13.5, height: 1.45),
              ),
              const SizedBox(height: 16),
              if (widget.draftScope != null) ...[
                _pillButton(
                  fg,
                  'Save Draft',
                  () => Navigator.of(sheetContext).pop('save'),
                ),
                const SizedBox(height: 9),
              ],
              Row(
                children: [
                  Expanded(
                    child: _pillButton(
                      fg,
                      'Discard',
                      () => Navigator.of(sheetContext).pop('discard'),
                      primary: false,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    flex: 2,
                    child: _pillButton(
                      fg,
                      'Continue Editing',
                      () => Navigator.of(sheetContext).pop('keep'),
                      primary: widget.draftScope == null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      _confirming = false;
      if (!mounted || result == null || result == 'keep') return;
      if (result == 'save') _saveDraft();
    }
    if (!mounted) return;
    setState(() => _closing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _pick() async {
    if (_picking || _busy || _shots.length >= kMaxReportScreenshots) return;
    final remaining = kMaxReportScreenshots - _shots.length;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final candidates = <_ReportShot>[];
      if (widget.screenshotPicker != null) {
        final result = await widget.screenshotPicker!(remaining);
        for (final item in result.take(remaining)) {
          if (item.sizeBytes <= _maxBytes && item.bytes.length <= _maxBytes) {
            candidates.add(_ReportShot(name: item.filename, bytes: item.bytes));
          }
        }
      } else {
        final picker = ImagePicker();
        final List<XFile> files;
        if (remaining == 1) {
          final image = await picker.pickImage(source: ImageSource.gallery);
          files = image == null ? [] : [image];
        } else {
          files = await picker.pickMultiImage(limit: remaining);
        }
        for (final file in files.take(remaining)) {
          candidates.add(_ReportShot(name: file.name, file: file));
        }
      }
      final accepted = <_ReportShot>[];
      var rejected = false;
      for (final item in candidates) {
        final size = await item.size();
        if (size > 0 && size <= _maxBytes) {
          accepted.add(item);
        } else {
          rejected = true;
        }
      }
      if (mounted) {
        setState(() {
          _shots.addAll(accepted);
          if (rejected) _error = 'Screenshots must be 8 MB or smaller.';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open screenshots.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || _picking || _received) return;
    final category = _category;
    if (category == null || _issues.isEmpty) {
      setState(() => _error = 'Choose what type of issue you faced.');
      return;
    }

    final link = _link.text.trim();
    final uri = Uri.tryParse(link);
    if (link.isNotEmpty &&
        (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty)) {
      setState(() {
        _expanded.add('details');
        _error = 'Enter a valid source link or leave it blank.';
      });
      return;
    }

    final sortedIssues = _issues.toList()..sort();
    final signature = <String>[
      widget.track.id,
      category.id,
      ...sortedIssues,
    ].join('|');
    if (widget.draftScope != null &&
        _scope == widget.draftScope &&
        _lastSignature == signature &&
        _lastSentAt != null &&
        DateTime.now().difference(_lastSentAt!) < const Duration(minutes: 10)) {
      setState(() {
        _duplicate = true;
        _received = true;
        _ticket = _lastTicket;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      String? version;
      try {
        final info = await PackageInfo.fromPlatform().timeout(
          const Duration(milliseconds: 350),
        );
        version = '${info.version}+${info.buildNumber}';
      } catch (_) {}

      final diagnostics = <String, dynamic>{};
      if (_diagnostics) {
        diagnostics.addAll({
          'source': widget.track.source,
          'durationSeconds': widget.track.durationSeconds,
          'hasLyrics': widget.track.hasLyrics,
          'language': widget.track.language,
          'audioQuality': SettingsState.instance.audioQuality,
        });
        final extra = widget.collectDiagnostics?.call(category.id);
        const allowed = {
          'actualBitrateKbps',
          'studioFxEnabled',
          'lyricsProvider',
          'lyricsSyncFormat',
          'downloadStatus',
          'errorCode',
        };
        if (extra != null) {
          for (final entry in extra.entries) {
            final v = entry.value;
            if (allowed.contains(entry.key) &&
                (v is num || v is bool || (v is String && v.length <= 100))) {
              diagnostics[entry.key] = v;
            }
          }
        }
      }

      final note = _note.text.trim();
      final customSolution = _solution.text.trim();
      final payload = <String, dynamic>{
        'trackId': widget.track.id,
        'trackTitle': MediaNormalizer.cleanTitle(widget.track.title),
        'artistName': MediaNormalizer.formatArtists(widget.track.artist),
        if (widget.track.album.trim().isNotEmpty)
          'albumName': MediaNormalizer.cleanAlbumTitle(widget.track.album),
        if (widget.track.coverUrl.trim().isNotEmpty)
          'coverUrl': widget.track.coverUrl.trim(),
        'isVideo': widget.track.isVideo,
        'category': category.id,
        'subIssues': _issues.toList(growable: false),
        'severity': _severity,
        'frequency': _frequency,
        if (note.isNotEmpty) 'description': note,
        'suggestedSolutions': _solutions.toList(growable: false),
        if (customSolution.isNotEmpty) 'userSolution': customSolution,
        if (link.isNotEmpty) 'correctSourceUrl': link,
        if (_position != null) 'playbackPositionMs': _position!.inMilliseconds,
        if (version != null) 'appVersion': version,
        'platform': Platform.operatingSystem,
        if (_diagnostics) 'audioQuality': SettingsState.instance.audioQuality,
        if (diagnostics.isNotEmpty) 'diagnostics': diagnostics,
        if (widget.contextSource != null) 'contextSource': widget.contextSource,
      };

      final attachments = <({List<int> bytes, String filename})>[];
      for (final shot in _shots) {
        if (await shot.size() > _maxBytes) {
          throw StateError('Screenshot exceeds upload limit');
        }
        final bytes = await shot.read();
        if (bytes.isEmpty || bytes.length > _maxBytes) {
          throw StateError('Invalid screenshot size');
        }
        attachments.add((bytes: bytes, filename: shot.name));
      }
      final submit = widget.onSubmit ?? ApiService.submitSongReport;
      final result = await submit(payload: payload, screenshots: attachments);
      if (!mounted) return;
      if (result.ok) {
        HapticFeedback.selectionClick();
        setState(() {
          _received = true;
          _ticket =
              result.ticketCode ?? result.report?['ticketCode']?.toString();
          _shots.clear();
          if (widget.draftScope != null && _scope == widget.draftScope) {
            _lastSignature = signature;
            _lastTicket = _ticket;
            _lastSentAt = DateTime.now();
          }
        });
      } else {
        setState(
          () => _error = result.error ?? 'Could not submit. Please try again.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not submit. Check your connection or screenshots and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(Color fg, String text) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 7),
    child: Text(
      text,
      style: _sf(fg.withValues(alpha: .60), 12, weight: FontWeight.w500),
    ),
  );

  Widget _pillButton(
    Color fg,
    String text,
    VoidCallback? onPressed, {
    bool primary = true,
  }) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Opacity(
          opacity: enabled ? 1 : .38,
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fg.withValues(alpha: primary ? .10 : .075),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              text,
              style: _sf(
                primary ? _rose : fg,
                15,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(Color fg, String label, Set<String> set) {
    final selected = set.contains(label);
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            selected ? set.remove(label) : set.add(label);
            _error = null;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: fg.withValues(alpha: selected ? .13 : .07),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? _rose.withValues(alpha: .45)
                  : fg.withValues(alpha: .07),
              width: .7,
            ),
          ),
          child: Text(
            '${selected ? '✓  ' : ''}$label',
            style: _sf(
              selected ? _rose : fg,
              12.5,
              weight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }

  Widget _segment(
    Color fg,
    String title,
    String current,
    Map<String, String> options,
    ValueChanged<String> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label(fg, title),
      SizedBox(
        width: double.infinity,
        child: CupertinoSlidingSegmentedControl<String>(
          groupValue: current,
          backgroundColor: fg.withValues(alpha: .065),
          thumbColor: fg.withValues(alpha: .13),
          children: {
            for (final entry in options.entries)
              entry.key: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
                child: Text(
                  entry.value,
                  textAlign: TextAlign.center,
                  style: _sf(
                    entry.key == current ? _rose : fg.withValues(alpha: .65),
                    12,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
          },
          onValueChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ),
    ],
  );

  Widget _optional(
    Color fg,
    String id,
    String title,
    String value,
    WidgetBuilder builder,
  ) {
    final open = _expanded.contains(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            FocusScope.of(context).unfocus();
            setState(() {
              open ? _expanded.remove(id) : _expanded.add(id);
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(title, style: _sf(fg, 14, weight: FontWeight.w500)),
                ),
                Text(
                  value,
                  style: _sf(fg.withValues(alpha: .55), 12),
                ),
                const SizedBox(width: 8),
                Icon(
                  open
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  color: fg.withValues(alpha: .55),
                  size: 12,
                ),
              ],
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Builder(builder: builder),
          ),
      ],
    );
  }

  Widget _field(
    Color fg,
    TextEditingController controller,
    String hint, {
    bool url = false,
  }) => Container(
    decoration: BoxDecoration(
      color: fg.withValues(alpha: .065),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: fg.withValues(alpha: .07), width: .7),
    ),
    child: TextField(
      controller: controller,
      maxLines: url ? 1 : 2,
      maxLength: url ? 2048 : 500,
      keyboardType: url ? TextInputType.text : TextInputType.multiline,
      autocorrect: !url,
      cursorColor: _rose,
      style: _sf(fg, 14.5),
      decoration: InputDecoration(
        counterText: '',
        hintText: hint,
        hintStyle: _sf(fg.withValues(alpha: .45), 13.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        isDense: true,
        border: InputBorder.none,
      ),
    ),
  );

  Widget _toggle(
    Color fg,
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool>? onChanged,
  ) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: _sf(fg, 14, weight: FontWeight.w500)),
            Text(subtitle, style: _sf(fg.withValues(alpha: .58), 12)),
          ],
        ),
      ),
      const SizedBox(width: 8),
      CupertinoSwitch(
        value: value,
        activeTrackColor: Zen.roseDeep,
        onChanged: onChanged,
      ),
    ],
  );

  Widget _content(Color fg) {
    final category = _category;
    final hairline = fg.withValues(alpha: .09);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          MediaNormalizer.cleanTitle(widget.track.title),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _sf(fg, 14.5, weight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          MediaNormalizer.formatArtists(widget.track.artist),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _sf(fg.withValues(alpha: .60), 12),
        ),
        const SizedBox(height: 12),
        Divider(color: hairline, height: 1, thickness: .5),
        const SizedBox(height: 14),
        _label(fg, 'What went wrong?'),
        Builder(
          builder: (anchorContext) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              FocusScope.of(context).unfocus();
              final value = await ZenDropdown.showCompact<String>(
                context: anchorContext,
                anchor: ZenDropdown.anchorOf(anchorContext),
                selected: _categoryId,
                options: [
                  for (final item in kReportIssueCategories)
                    (value: item.id, label: item.title),
                ],
              );
              if (!mounted || value == null) return;
              setState(() {
                if (_categoryId != value) {
                  _categoryId = value;
                  _issues.clear();
                  _solutions.clear();
                }
                _error = null;
              });
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
              decoration: BoxDecoration(
                color: fg.withValues(alpha: .065),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: fg.withValues(alpha: .07),
                  width: .7,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      category?.title ?? 'Select an issue',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _sf(
                        category == null ? fg.withValues(alpha: .55) : fg,
                        14,
                        weight: category == null
                            ? FontWeight.w400
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    CupertinoIcons.chevron_down,
                    color: _rose,
                    size: 13,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (category != null) ...[
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final issue in category.subIssues)
                _chip(fg, issue, _issues),
            ],
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (_, constraints) {
            final severity = _segment(
              fg,
              'Severity',
              _severity,
              const {'low': 'Minor', 'medium': 'Annoying', 'high': 'Unusable'},
              (v) => setState(() => _severity = v),
            );
            final frequency = _segment(
              fg,
              'Frequency',
              _frequency,
              const {'once': 'Once', 'sometimes': 'Sometimes', 'always': 'Always'},
              (v) => setState(() => _frequency = v),
            );
            return constraints.maxWidth >= 440
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: severity),
                      const SizedBox(width: 10),
                      Expanded(child: frequency),
                    ],
                  )
                : Column(
                    children: [
                      severity,
                      const SizedBox(height: 10),
                      frequency,
                    ],
                  );
          },
        ),
        const SizedBox(height: 14),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: fg.withValues(alpha: .065),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: fg.withValues(alpha: .07), width: .7),
          ),
          child: Column(
            children: [
              _optional(
                fg,
                'fix',
                'Suggested fix',
                _solutions.isEmpty
                    ? 'Optional'
                    : '${_solutions.length} selected',
                (_) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (category == null)
                      Text(
                        'Choose an issue first.',
                        style: _sf(fg.withValues(alpha: .58), 12.5),
                      ),
                    if (category != null)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final fix in category.solutionPresets)
                            _chip(fg, fix, _solutions),
                        ],
                      ),
                    const SizedBox(height: 8),
                    _field(fg, _solution, 'Another suggested fix (optional)'),
                  ],
                ),
              ),
              Divider(color: hairline, height: 1, thickness: .5, indent: 13),
              _optional(
                fg,
                'details',
                'Additional details',
                _note.text.isEmpty && _link.text.isEmpty ? 'Optional' : 'Added',
                (_) => Column(
                  children: [
                    _field(fg, _note, 'Anything else?'),
                    const SizedBox(height: 8),
                    _field(
                      fg,
                      _link,
                      'Correct song or source link',
                      url: true,
                    ),
                  ],
                ),
              ),
              Divider(color: hairline, height: 1, thickness: .5, indent: 13),
              _optional(
                fg,
                'photos',
                'Screenshots',
                _shots.isEmpty ? 'None' : '${_shots.length}/5',
                (_) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_shots.isNotEmpty)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (var i = 0; i < _shots.length; i++)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: _shots[i].thumbnail(),
                                ),
                                IconButton(
                                  tooltip: 'Remove screenshot ${i + 1}',
                                  icon: Icon(
                                    CupertinoIcons.xmark_circle,
                                    color: fg.withValues(alpha: .6),
                                    size: 19,
                                  ),
                                  onPressed: () =>
                                      setState(() => _shots.removeAt(i)),
                                ),
                              ],
                            ),
                        ],
                      ),
                    if (_shots.length < kMaxReportScreenshots)
                      _pillButton(
                        fg,
                        _picking ? 'Opening photos…' : 'Add Screenshots',
                        _picking ? null : _pick,
                      ),
                    const SizedBox(height: 6),
                    Text(
                      'Up to 5 images · 8 MB each',
                      style: _sf(fg.withValues(alpha: .55), 12),
                    ),
                  ],
                ),
              ),
              Divider(color: hairline, height: 1, thickness: .5, indent: 13),
              _optional(
                fg,
                'diag',
                'Include diagnostics',
                _diagnostics || _position != null ? 'On' : 'Off',
                (_) {
                  final available = widget.playbackPosition?.call();
                  return Column(
                    children: [
                      _toggle(
                        fg,
                        'Share technical details',
                        'Track source, quality and available error details.',
                        _diagnostics,
                        (v) => setState(() => _diagnostics = v),
                      ),
                      const SizedBox(height: 8),
                      _toggle(
                        fg,
                        'Include playback position',
                        _position != null
                            ? 'Captured at ${_position!.inMinutes}:${(_position!.inSeconds % 60).toString().padLeft(2, '0')}'
                            : available == null
                                ? 'This track is not playing'
                                : 'Capture the current position once.',
                        _position != null,
                        available == null && _position == null
                            ? null
                            : (v) => setState(
                                () => _position =
                                    v ? widget.playbackPosition?.call() : null,
                              ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Track details, app version and platform are included automatically.',
          textAlign: TextAlign.center,
          style: _sf(fg.withValues(alpha: .52), 11),
        ),
      ],
    );
  }

  Widget _success(Color fg) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(CupertinoIcons.checkmark_circle, size: 48, color: _rose),
      const SizedBox(height: 12),
      Text(
        _duplicate ? 'Already reported' : 'Report received',
        style: _sf(fg, 20, weight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      Text(
        _duplicate
            ? 'You sent a matching report recently.'
            : 'Thanks for helping improve Zenify.',
        textAlign: TextAlign.center,
        style: _sf(fg.withValues(alpha: .65), 13.5),
      ),
      if (_ticket != null) ...[
        const SizedBox(height: 12),
        SelectableText(
          'Report ID: $_ticket',
          style: _sf(_rose, 14, weight: FontWeight.w600),
        ),
      ],
      const SizedBox(height: 16),
      _pillButton(fg, 'Done', _close),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final reduce = _reduced(context);
    final maxHeight = math.max(240.0, math.min(height * .88, height - inset - 16));

    return PopScope<void>(
      canPop: _closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: RepaintBoundary(
                child: MediaActionSurface(
                  allowAdaptive: false,
                  maxHeight: maxHeight,
                  radius: BorderRadius.circular(29),
                  child: Builder(
                    builder: (surfaceContext) {
                      final fg =
                          MediaActionSurface.foregroundOf(surfaceContext);
                      final inner = Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 34,
                            height: 4,
                            margin: const EdgeInsets.only(top: 10, bottom: 8),
                            decoration: BoxDecoration(
                              color: fg.withValues(alpha: .28),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Report an Issue',
                                    style: _sf(fg, 20, weight: FontWeight.w600),
                                  ),
                                ),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _busy || _picking ? null : _close,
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
                          ),
                          Flexible(
                            child: SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: _received
                                  ? Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 20,
                                      ),
                                      child: _success(fg),
                                    )
                                  : IgnorePointer(
                                      ignoring: _busy || _picking,
                                      child: _content(fg),
                                    ),
                            ),
                          ),
                          if (!_received)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_error != null)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          _error!,
                                          textAlign: TextAlign.center,
                                          style: _sf(_rose, 12),
                                        ),
                                      ),
                                    ),
                                  _pillButton(
                                    fg,
                                    _busy ? 'Submitting…' : 'Submit Report',
                                    _busy || _picking ? null : _submit,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      );

                      return reduce
                          ? inner
                          : TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              builder: (_, t, child) => Opacity(
                                opacity: t,
                                child: Transform.translate(
                                  offset: Offset(0, (1 - t) * 8),
                                  child: child,
                                ),
                              ),
                              child: inner,
                            );
                    },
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

Future<T?> _showSupportGlassSheet<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext context, Color fg) body,
}) {
  final reduce = _reduced(context);
  return DockVisibility.runModal<T?>(
    () => showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.27),
      sheetAnimationStyle: reduce
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 260),
              reverseDuration: Duration(milliseconds: 200),
            ),
      builder: (_) {
        final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: RepaintBoundary(
                child: MediaActionSurface(
                  allowAdaptive: false,
                  maxHeight: maxHeight,
                  radius: BorderRadius.circular(29),
                  child: Builder(
                    builder: (c) {
                      final fg = MediaActionSurface.foregroundOf(c);
                      final content = Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 34,
                            height: 4,
                            margin: const EdgeInsets.only(top: 10, bottom: 8),
                            decoration: BoxDecoration(
                              color: fg.withValues(alpha: .28),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    style: _sf(fg, 20, weight: FontWeight.w600),
                                  ),
                                ),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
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
                          ),
                          Flexible(child: body(c, fg)),
                        ],
                      );
                      return reduce
                          ? content
                          : TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              builder: (_, t, child) => Opacity(
                                opacity: t,
                                child: Transform.translate(
                                  offset: Offset(0, (1 - t) * 8),
                                  child: child,
                                ),
                              ),
                              child: content,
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

/// Shows a liquid-glass modal listing every song marked "Suggest less",
/// letting the user click Restore anytime to undo.
Future<void> showSuggestLessManagerSheet(
  BuildContext context, {
  Offset? anchor,
}) => _showSupportGlassSheet(
  context,
  title: 'Suggested Less Songs',
  body: (_, fg) => const _SuggestLessManagerSheet(),
);

class _SuggestLessManagerSheet extends StatelessWidget {
  const _SuggestLessManagerSheet();

  @override
  Widget build(BuildContext context) {
    final fg = MediaActionSurface.foregroundOf(context);
    return AnimatedBuilder(
      animation: SuggestLessService.instance,
      builder: (context, _) {
        final items = SuggestLessService.instance.entries;
        if (items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
            child: Text(
              'Songs you mark as "Suggest less" are hidden across Mixes, Autoplay, Quick Picks, and Discovery — even across updates and reinstalls.',
              textAlign: TextAlign.center,
              style: _sf(fg.withValues(alpha: .65), 13.5, height: 1.45),
            ),
          );
        }
        return ListView.separated(
          shrinkWrap: true,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          itemCount: items.length,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            thickness: .5,
            color: fg.withValues(alpha: .09),
          ),
          itemBuilder: (_, i) {
            final item = items[i];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: (item.coverUrl != null && item.coverUrl!.isNotEmpty)
                          ? CachedNetworkImage(
                              imageUrl: item.coverUrl!,
                              fit: BoxFit.cover,
                              memCacheWidth: 160,
                              memCacheHeight: 160,
                              fadeInDuration: Duration.zero,
                              fadeOutDuration: Duration.zero,
                              errorWidget: (_, _, _) => MonogramAvatar(
                                name: item.title,
                                size: 44,
                              ),
                            )
                          : MonogramAvatar(name: item.title, size: 44),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _sf(fg, 14.5, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _sf(fg.withValues(alpha: .65), 12.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      await SuggestLessService.instance.revokeByEntry(item);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: fg.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Restore',
                        style: _sf(_rose, 13, weight: FontWeight.w600),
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
  }
}

/// Shows user's submitted track reports & ticket statuses.
Future<void> showMyReportsSheet(BuildContext context, {Offset? anchor}) =>
    _showSupportGlassSheet(
      context,
      title: 'My Submitted Reports',
      body: (_, _) => const _MyReportsSheet(),
    );

class _MyReportsSheet extends StatefulWidget {
  const _MyReportsSheet();

  @override
  State<_MyReportsSheet> createState() => _MyReportsSheetState();
}

class _MyReportsSheetState extends State<_MyReportsSheet> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = ApiService.fetchMySongReports();
  }

  @override
  Widget build(BuildContext context) {
    final fg = MediaActionSurface.foregroundOf(context);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Padding(
            padding: const EdgeInsets.all(36),
            child: CupertinoActivityIndicator(
              color: fg.withValues(alpha: .70),
            ),
          );
        }
        final list = snap.data ?? const [];
        if (list.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Text(
              'No reports submitted yet. Tap ••• on any song and choose Report to tell us about audio, video, lyrics, or metadata issues.',
              textAlign: TextAlign.center,
              style: _sf(fg.withValues(alpha: .65), 13.5, height: 1.45),
            ),
          );
        }
        return ListView.separated(
          shrinkWrap: true,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final r = list[i];
            final shots = (r['screenshots'] as List?)?.length ?? 0;
            final ticket = (r['ticketCode'] ?? '').toString();
            final catId = (r['category'] ?? '').toString();
            final catTitle = kReportIssueCategories
                    .where((c) => c.id == catId)
                    .firstOrNull
                    ?.title ??
                catId;
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: fg.withValues(alpha: .065),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: fg.withValues(alpha: .07),
                  width: .7,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          (r['trackTitle'] ?? 'Track').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _sf(fg, 14.5, weight: FontWeight.w600),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _rose.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          (r['status'] ?? 'OPEN').toString(),
                          style: _sf(_rose, 10.5, weight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$ticket • $catTitle'
                    '${shots > 0 ? ' • $shots screenshot(s)' : ''}',
                    style: _sf(fg.withValues(alpha: .65), 12),
                  ),
                  if ((r['userSolution'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      'Suggested fix: ${r['userSolution']}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _sf(fg.withValues(alpha: .85), 12),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}
