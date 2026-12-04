import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../design_system/widgets/monogram_avatar.dart';
import '../../design_system/widgets/pressable_scale.dart';
import '../../design_system/zen.dart';
import '../../models/track.dart';
import '../../services/api_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';
import '../../services/suggest_less_service.dart';
import '../../utils/media_normalizer.dart';

const int kMaxReportScreenshots = 5;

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

typedef ReportScreenshotPickerFn = Future<List<ReportScreenshotAttachment>> Function(
  int maxCount,
);

typedef SubmitTrackReportFn = Future<
    ({bool ok, String? ticketCode, String? error, Map<String, dynamic>? report})> Function({
  required Map<String, dynamic> payload,
  required List<({List<int> bytes, String filename})> screenshots,
});

/// Interactive liquid-glass Track Report & Issue Composer sheet.
/// Supports selecting exact issue categories, sub-tags, severity, user-suggested
/// solution presets/text, and attaching up to 5 screenshots per report.
class ReportIssueSheet extends StatefulWidget {
  const ReportIssueSheet({
    super.key,
    required this.track,
    this.contextSource,
    this.isLandscape = false,
    this.screenshotPicker,
    this.onSubmit,
  });

  final Track track;
  final String? contextSource;
  final bool isLandscape;
  final ReportScreenshotPickerFn? screenshotPicker;
  final SubmitTrackReportFn? onSubmit;

  static Future<void> show(
    BuildContext context, {
    required Track track,
    String? contextSource,
    bool landscape = false,
  }) {
    HapticFeedback.mediumImpact();
    Widget builder(BuildContext ctx) => ReportIssueSheet(
          track: track,
          contextSource: contextSource,
          isLandscape: landscape,
        );

    return DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.58),
        isScrollControlled: true,
        enableDrag: true,
        builder: builder,
      ),
    );
  }

  @override
  State<ReportIssueSheet> createState() => _ReportIssueSheetState();
}

class _ReportIssueSheetState extends State<ReportIssueSheet> {
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _solutionCtrl = TextEditingController();

  String? _selectedCategoryId;
  final Set<String> _selectedSubIssues = <String>{};
  final Set<String> _selectedSolutions = <String>{};
  String _severity = 'medium';
  final List<ReportScreenshotAttachment> _screenshots = [];

  bool _submitting = false;
  bool _pickingImages = false;
  String? _errorMsg;
  String? _submittedTicketCode;

  ReportIssueCategory? get _activeCategory {
    if (_selectedCategoryId == null) return null;
    for (final c in kReportIssueCategories) {
      if (c.id == _selectedCategoryId) return c;
    }
    return null;
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _solutionCtrl.dispose();
    super.dispose();
  }

  void _selectCategory(ReportIssueCategory cat) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedCategoryId != cat.id) {
        _selectedCategoryId = cat.id;
        _selectedSubIssues.clear();
        _selectedSolutions.clear();
      }
      _errorMsg = null;
    });
  }

  Future<void> _pickScreenshots() async {
    if (_pickingImages || _screenshots.length >= kMaxReportScreenshots) {
      _showToast('Maximum $kMaxReportScreenshots screenshots per report');
      return;
    }
    final remaining = kMaxReportScreenshots - _screenshots.length;
    setState(() {
      _pickingImages = true;
      _errorMsg = null;
    });

    try {
      final pickerFn = widget.screenshotPicker ?? _defaultPickScreenshots;
      final picked = await pickerFn(remaining);
      if (!mounted) return;
      if (picked.isEmpty) {
        setState(() => _pickingImages = false);
        return;
      }

      var added = 0;
      var capped = false;
      for (final item in picked) {
        if (_screenshots.length >= kMaxReportScreenshots) {
          capped = true;
          break;
        }
        if (item.sizeBytes > 8 * 1024 * 1024) {
          _errorMsg = '${item.filename} is larger than 8 MB and was skipped.';
          continue;
        }
        _screenshots.add(item);
        added++;
      }

      if (capped) {
        _showToast('Only the first $kMaxReportScreenshots screenshots were kept');
      } else if (added > 0) {
        HapticFeedback.lightImpact();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = 'Could not open photos: $e');
      }
    } finally {
      if (mounted) setState(() => _pickingImages = false);
    }
  }

  static Future<List<ReportScreenshotAttachment>> _defaultPickScreenshots(
    int remaining,
  ) async {
    final picker = ImagePicker();
    final List<XFile> files;
    if (remaining <= 1) {
      final single = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      files = single != null ? [single] : const [];
    } else {
      files = await picker.pickMultiImage(
        limit: remaining,
        imageQuality: 85,
        maxWidth: 1600,
      );
    }
    final out = <ReportScreenshotAttachment>[];
    for (final xf in files.take(remaining)) {
      final bytes = await xf.readAsBytes();
      if (bytes.isEmpty) continue;
      final name = xf.name.trim().isNotEmpty
          ? xf.name.trim()
          : 'screenshot_${out.length + 1}.jpg';
      out.add(
        ReportScreenshotAttachment(
          bytes: bytes,
          filename: name,
          sizeBytes: bytes.length,
        ),
      );
    }
    return out;
  }

  void _showToast(String title) {
    IslandNotifier.instance.show(
      IslandNotification(
        id: 'report_toast_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        leading: const Icon(
          CupertinoIcons.exclamationmark_circle_fill,
          color: Zen.rose,
          size: 18,
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final cat = _activeCategory;
    if (cat == null) {
      setState(() => _errorMsg = 'Please choose what type of issue you faced.');
      HapticFeedback.heavyImpact();
      return;
    }

    final userSol = _solutionCtrl.text.trim();
    if (_selectedSolutions.isEmpty && userSol.isEmpty) {
      setState(
        () => _errorMsg =
            'Please pick or write your suggested solution so we know how you\'d like it fixed.',
      );
      HapticFeedback.heavyImpact();
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
    });

    String appVer = '1.11.23';
    try {
      final info = await PackageInfo.fromPlatform().timeout(
        const Duration(milliseconds: 250),
      );
      if (info.version.isNotEmpty) {
        appVer = '${info.version}+${info.buildNumber}';
      }
    } catch (_) {}

    try {
      final payload = <String, dynamic>{
        'trackId': widget.track.id,
        'trackTitle': MediaNormalizer.cleanTitle(widget.track.title),
        'artistName': MediaNormalizer.formatArtists(widget.track.artist),
        if (widget.track.album.trim().isNotEmpty)
          'albumName': MediaNormalizer.cleanAlbumTitle(widget.track.album),
        if (widget.track.coverUrl.trim().isNotEmpty)
          'coverUrl': widget.track.coverUrl.trim(),
        'isVideo': widget.track.isVideo,
        'category': cat.id,
        'subIssues': _selectedSubIssues.toList(),
        'severity': _severity,
        if (_descCtrl.text.trim().isNotEmpty)
          'description': _descCtrl.text.trim(),
        'suggestedSolutions': _selectedSolutions.toList(),
        if (userSol.isNotEmpty) 'userSolution': userSol,
        'appVersion': appVer,
        'platform': Platform.operatingSystem,
        'audioQuality': SettingsState.instance.audioQuality,
        if (widget.contextSource != null) 'contextSource': widget.contextSource,
      };

      final submitFn = widget.onSubmit ?? ApiService.submitSongReport;
      final res = await submitFn(
        payload: payload,
        screenshots: [
          for (final s in _screenshots)
            (bytes: s.bytes, filename: s.filename),
        ],
      );

      if (!mounted) return;
      if (res.ok) {
        HapticFeedback.mediumImpact();
        final code = res.ticketCode ?? 'ZNF-RPT-SENT';
        setState(() {
          _submitting = false;
          _submittedTicketCode = code;
        });
        IslandNotifier.instance.show(
          IslandNotification(
            id: 'report_ok_$code',
            title: 'Report Submitted',
            body: '${MediaNormalizer.cleanTitle(widget.track.title)} · $code',
            leading: const Icon(
              CupertinoIcons.checkmark_shield_fill,
              color: Zen.rose,
              size: 18,
            ),
          ),
        );
      } else {
        HapticFeedback.heavyImpact();
        setState(() {
          _submitting = false;
          _errorMsg = res.error ?? 'Failed to submit report. Please try again.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _submitting = false;
        _errorMsg = 'Failed to submit report. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom;
    final safeBottom = mq.padding.bottom;
    final title = MediaNormalizer.cleanTitle(widget.track.title);
    final artist = MediaNormalizer.formatArtists(widget.track.artist);
    final cat = _activeCategory;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
          child: Container(
            constraints: BoxConstraints(maxHeight: mq.size.height * 0.90),
            decoration: BoxDecoration(
              color: const Color(0xF51C1C1E),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.6,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4.5,
                    margin: const EdgeInsets.only(top: 10, bottom: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                // Top Header Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 14, 10),
                  child: Row(
                    children: [
                      const Icon(
                        CupertinoIcons.flag_fill,
                        color: Zen.rose,
                        size: 19,
                      ),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Text(
                          'Report Track Issue',
                          style: TextStyle(
                            fontFamily: 'SF Pro Display',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          color: Colors.white.withValues(alpha: 0.35),
                          size: 24,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),

                if (_submittedTicketCode != null)
                  Flexible(
                    child: _SubmittedView(
                      ticketCode: _submittedTicketCode!,
                      trackTitle: title,
                      categoryTitle: cat?.title ?? _selectedCategoryId ?? 'Issue',
                      screenshotCount: _screenshots.length,
                      onClose: () => Navigator.of(context).pop(),
                    ),
                  )
                else ...[
                  Flexible(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Track summary banner
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.055),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: widget.track.coverUrl.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: widget.track.coverUrl,
                                            fit: BoxFit.cover,
                                            errorWidget: (_, _, _) =>
                                                MonogramAvatar(name: title, size: 44),
                                          )
                                        : MonogramAvatar(name: title, size: 44),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'SF Pro',
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$artist${widget.track.isVideo ? ' • Music Video' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'SF Pro',
                                          fontSize: 12.5,
                                          color: Color(0xFFA1A1A6),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),

                          // 1. Issue Category (Required)
                          const _SectionLabel(
                            title: '1. What type of issue did you face?',
                            requiredTag: 'Required',
                          ),
                          const SizedBox(height: 10),
                          for (final c in kReportIssueCategories)
                            _CategoryOptionTile(
                              category: c,
                              selected: _selectedCategoryId == c.id,
                              onTap: () => _selectCategory(c),
                            ),

                          if (cat != null) ...[
                            const SizedBox(height: 16),
                            // 2. Specific Sub-issues & Severity
                            const _SectionLabel(title: '2. Issue details & severity'),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final sub in cat.subIssues)
                                  _SelectableChip(
                                    label: sub,
                                    selected: _selectedSubIssues.contains(sub),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        if (!_selectedSubIssues.remove(sub)) {
                                          _selectedSubIssues.add(sub);
                                        }
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                for (final sev in const [
                                  ('low', 'Minor'),
                                  ('medium', 'Annoying'),
                                  ('high', 'Unusable'),
                                ])
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        right: sev.$1 == 'high' ? 0 : 8,
                                      ),
                                      child: PressableScale(
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          setState(() => _severity = sev.$1);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 9,
                                          ),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: _severity == sev.$1
                                                ? Zen.rose.withValues(alpha: 0.22)
                                                : Colors.white.withValues(alpha: 0.05),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: _severity == sev.$1
                                                  ? Zen.rose
                                                  : Colors.white.withValues(alpha: 0.1),
                                            ),
                                          ),
                                          child: Text(
                                            sev.$2,
                                            style: TextStyle(
                                              fontFamily: 'SF Pro',
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: _severity == sev.$1
                                                  ? Colors.white
                                                  : const Color(0xFFA1A1A6),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            _GlassTextField(
                              controller: _descCtrl,
                              hintText: 'Add more context about what happened (optional)...',
                              maxLines: 3,
                            ),
                          ],

                          const SizedBox(height: 18),

                          // 3. User-Suggested Solution
                          const _SectionLabel(
                            title: '3. Your suggested solution',
                            requiredTag: 'Pick or write',
                          ),
                          const SizedBox(height: 8),
                          if (cat != null) ...[
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final sol in cat.solutionPresets)
                                  _SelectableChip(
                                    label: sol,
                                    selected: _selectedSolutions.contains(sol),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _errorMsg = null;
                                        if (!_selectedSolutions.remove(sol)) {
                                          _selectedSolutions.add(sol);
                                        }
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],
                          _GlassTextField(
                            controller: _solutionCtrl,
                            hintText: 'How would you like Zenify to solve this?',
                            maxLines: 3,
                            onChanged: (_) {
                              if (_errorMsg != null) {
                                setState(() => _errorMsg = null);
                              }
                            },
                          ),

                          const SizedBox(height: 18),

                          // 4. Screenshots (Optional, up to 5)
                          Row(
                            children: [
                              const Expanded(
                                child: _SectionLabel(
                                  title: '4. Screenshots (if available)',
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${_screenshots.length} / $kMaxReportScreenshots max',
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFA1A1A6),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (var i = 0; i < _screenshots.length; i++)
                                _ScreenshotPreviewTile(
                                  attachment: _screenshots[i],
                                  onRemove: () {
                                    HapticFeedback.lightImpact();
                                    setState(() => _screenshots.removeAt(i));
                                  },
                                ),
                              if (_screenshots.length < kMaxReportScreenshots)
                                PressableScale(
                                  onTap: _pickingImages ? null : _pickScreenshots,
                                  child: Container(
                                    width: 78,
                                    height: 98,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: Zen.rose.withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: _pickingImages
                                        ? const Center(
                                            child: CupertinoActivityIndicator(
                                              color: Colors.white70,
                                            ),
                                          )
                                        : Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                CupertinoIcons.photo_on_rectangle,
                                                color: Zen.rose,
                                                size: 22,
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                _screenshots.isEmpty
                                                    ? 'Add Photos'
                                                    : 'Add (${kMaxReportScreenshots - _screenshots.length})',
                                                style: const TextStyle(
                                                  fontFamily: 'SF Pro',
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                            ],
                          ),

                          if (_errorMsg != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Zen.rose.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Zen.rose.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    CupertinoIcons.exclamationmark_triangle_fill,
                                    color: Zen.rose,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _errorMsg!,
                                      style: const TextStyle(
                                        fontFamily: 'SF Pro',
                                        fontSize: 12.5,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Bottom Submit Bar
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      20,
                      math.max(18, safeBottom + 10),
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1C1E),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _submitting ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Zen.rose,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: Zen.rose.withValues(alpha: 0.45),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: _submitting
                            ? const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CupertinoActivityIndicator(color: Colors.white),
                                  SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      'Submitting Report...',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'SF Pro',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : const Text(
                                'Submit Report',
                                style: TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, this.requiredTag});
  final String title;
  final String? requiredTag;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontFamily: 'SF Pro',
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
        if (requiredTag != null)
          Text(
            requiredTag!,
            style: const TextStyle(
              fontFamily: 'SF Pro',
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Zen.rose,
            ),
          ),
      ],
    );
  }
}

class _CategoryOptionTile extends StatelessWidget {
  const _CategoryOptionTile({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final ReportIssueCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: PressableScale(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? Zen.rose.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.045),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? Zen.rose.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.07),
            ),
          ),
          child: Row(
            children: [
              Icon(
                category.icon,
                color: selected ? Zen.rose : const Color(0xFFA1A1A6),
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.title,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      category.subtitle,
                      style: const TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 11.5,
                        color: Color(0xFF98989D),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.circle,
                color: selected ? Zen.rose : Colors.white.withValues(alpha: 0.25),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectableChip extends StatelessWidget {
  const _SelectableChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? Zen.rose.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected
                ? Zen.rose
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'SF Pro',
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? Colors.white : const Color(0xFFD1D1D6),
          ),
        ),
      ),
    );
  }
}

class _GlassTextField extends StatelessWidget {
  const _GlassTextField({
    required this.controller,
    required this.hintText,
    this.maxLines = 3,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final int maxLines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      minLines: 2,
      onChanged: onChanged,
      style: const TextStyle(
        fontFamily: 'SF Pro',
        fontSize: 13.5,
        color: Colors.white,
      ),
      cursorColor: Zen.rose,
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: const TextStyle(
          fontFamily: 'SF Pro',
          fontSize: 13,
          color: Color(0xFF8E8E93),
        ),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.055),
        contentPadding: const EdgeInsets.all(12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Zen.rose),
        ),
      ),
    );
  }
}

class _ScreenshotPreviewTile extends StatelessWidget {
  const _ScreenshotPreviewTile({
    required this.attachment,
    required this.onRemove,
  });

  final ReportScreenshotAttachment attachment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 78,
            height: 98,
            color: const Color(0xFF2C2C2E),
            child: Image.memory(
              attachment.bytes,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const Icon(
                CupertinoIcons.photo,
                color: Colors.white54,
              ),
            ),
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: PressableScale(
            onTap: onRemove,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: const Color(0xFF2C2C2E),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24),
              ),
              child: const Icon(
                CupertinoIcons.xmark,
                color: Colors.white,
                size: 12,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SubmittedView extends StatelessWidget {
  const _SubmittedView({
    required this.ticketCode,
    required this.trackTitle,
    required this.categoryTitle,
    required this.screenshotCount,
    required this.onClose,
  });

  final String ticketCode;
  final String trackTitle;
  final String categoryTitle;
  final int screenshotCount;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 18, 24, math.max(24, safeBottom + 12)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: Zen.rose.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              CupertinoIcons.checkmark_shield_fill,
              color: Zen.rose,
              size: 30,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Thank you! Report Received',
            style: TextStyle(
              fontFamily: 'SF Pro Display',
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$trackTitle • $categoryTitle'
            '${screenshotCount > 0 ? ' • $screenshotCount screenshot(s)' : ''}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'SF Pro',
              fontSize: 13.5,
              color: Color(0xFFA1A1A6),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: SelectableText(
              'Ticket: $ticketCode',
              style: const TextStyle(
                fontFamily: 'SF Pro',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Zen.rose,
              ),
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              onPressed: onClose,
              style: ElevatedButton.styleFrom(
                backgroundColor: Zen.rose,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              child: const Text(
                'Done',
                style: TextStyle(
                  fontFamily: 'SF Pro',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a liquid-glass modal listing every song marked "Suggest less",
/// letting the user click Restore anytime to undo.
Future<void> showSuggestLessManagerSheet(BuildContext context) {
  return DockVisibility.runModal(
    () => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      isScrollControlled: true,
      builder: (_) => const _SuggestLessManagerSheet(),
    ),
  );
}

class _SuggestLessManagerSheet extends StatelessWidget {
  const _SuggestLessManagerSheet();

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
        child: Container(
          constraints: BoxConstraints(maxHeight: mq.size.height * 0.78),
          color: const Color(0xF51C1C1E),
          child: SafeArea(
            top: false,
            child: AnimatedBuilder(
              animation: SuggestLessService.instance,
              builder: (context, _) {
                final items = SuggestLessService.instance.entries;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4.5,
                        margin: const EdgeInsets.only(top: 10, bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.24),
                          borderRadius: BorderRadius.circular(2.5),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 2, 16, 10),
                      child: Row(
                        children: [
                          const Icon(
                            CupertinoIcons.hand_thumbsdown_fill,
                            color: Zen.rose,
                            size: 19,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Suggested Less Songs',
                              style: TextStyle(
                                fontFamily: 'SF Pro Display',
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              CupertinoIcons.xmark_circle_fill,
                              color: Colors.white.withValues(alpha: 0.35),
                              size: 24,
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                    if (items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(28, 26, 28, 36),
                        child: Text(
                          'Songs you mark as "Suggest less" are hidden across Mixes, Autoplay, Quick Picks, and Discovery — even across updates and reinstalls.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 13.5,
                            color: Color(0xFFA1A1A6),
                            height: 1.45,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            color: Color(0xFF2C2C2E),
                          ),
                          itemBuilder: (_, i) {
                            final item = items[i];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: (item.coverUrl != null &&
                                          item.coverUrl!.isNotEmpty)
                                      ? CachedNetworkImage(
                                          imageUrl: item.coverUrl!,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, _, _) =>
                                              MonogramAvatar(
                                            name: item.title,
                                            size: 44,
                                          ),
                                        )
                                      : MonogramAvatar(name: item.title, size: 44),
                                ),
                              ),
                              title: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                              subtitle: Text(
                                item.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'SF Pro',
                                  fontSize: 12.5,
                                  color: Color(0xFFA1A1A6),
                                ),
                              ),
                              trailing: TextButton(
                                onPressed: () async {
                                  HapticFeedback.lightImpact();
                                  await SuggestLessService.instance
                                      .revokeByEntry(item);
                                },
                                child: const Text(
                                  'Restore',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro',
                                    fontWeight: FontWeight.w600,
                                    color: Zen.rose,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows user's submitted track reports & ticket statuses.
Future<void> showMyReportsSheet(BuildContext context) {
  return DockVisibility.runModal(
    () => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      isScrollControlled: true,
      builder: (_) => const _MyReportsSheet(),
    ),
  );
}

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
    final mq = MediaQuery.of(context);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
        child: Container(
          constraints: BoxConstraints(maxHeight: mq.size.height * 0.78),
          color: const Color(0xF51C1C1E),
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
                      color: Colors.white.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 16, 10),
                  child: Row(
                    children: [
                      const Icon(
                        CupertinoIcons.doc_text_fill,
                        color: Zen.rose,
                        size: 19,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'My Submitted Reports',
                          style: TextStyle(
                            fontFamily: 'SF Pro Display',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          color: Colors.white.withValues(alpha: 0.35),
                          size: 24,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: _future,
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.all(36),
                          child: CupertinoActivityIndicator(
                            color: Colors.white70,
                          ),
                        );
                      }
                      final list = snap.data ?? const [];
                      if (list.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.fromLTRB(28, 24, 28, 36),
                          child: Text(
                            'No reports submitted yet. Tap ••• on any song and choose Report to tell us about audio, video, lyrics, or metadata issues.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 13.5,
                              color: Color(0xFFA1A1A6),
                              height: 1.45,
                            ),
                          ),
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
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
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08),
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
                                        style: const TextStyle(
                                          fontFamily: 'SF Pro',
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Zen.rose.withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        (r['status'] ?? 'OPEN').toString(),
                                        style: const TextStyle(
                                          fontFamily: 'SF Pro',
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: Zen.rose,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$ticket • $catTitle'
                                  '${shots > 0 ? ' • $shots screenshot(s)' : ''}',
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro',
                                    fontSize: 12,
                                    color: Color(0xFFA1A1A6),
                                  ),
                                ),
                                if ((r['userSolution'] ?? '').toString().isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    'Suggested fix: ${r['userSolution']}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'SF Pro',
                                      fontSize: 12,
                                      color: Color(0xFFD1D1D6),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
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
  }
}
