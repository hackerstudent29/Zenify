import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../services/artwork_color_service.dart';
import '../../services/artwork_memory.dart';
import '../../services/settings_service.dart';
import '../../utils/media_normalizer.dart';
import 'zen_artwork.dart';

/// Shared high-speed cached artwork widget with automatic resolution downgrade
/// (`maxresdefault -> sddefault -> hqdefault -> mqdefault -> default`) and
/// session-level negative caching for 404 URLs so cards never stall or render
/// "no image" placeholders unnecessarily.
class ZenCachedArtwork extends StatefulWidget {
  const ZenCachedArtwork({
    super.key,
    required this.url,
    this.fallbackVideoId,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.targetSize,
    this.memCacheWidth,
    this.memCacheHeight,
    this.artworkBgColor,
    this.radius = 6,
    this.circular = false,
    this.showBorder = false,
    this.isArtistAvatar = false,
    this.isBanner = false,
    this.fadeInDuration = const Duration(milliseconds: 200),
    this.placeholder,
    this.errorWidget,
  });

  final String? url;
  final String? fallbackVideoId;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;
  final int? targetSize;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final String? artworkBgColor;
  final double radius;
  final bool circular;
  final bool showBorder;
  final bool isArtistAvatar;
  final bool isBanner;
  final Duration fadeInDuration;
  final Widget? placeholder;
  final Widget? errorWidget;

  static final Set<String> _failedUrls = <String>{};
  static final RegExp _ytVideoIdRe = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static void markFailed(String url) {
    if (url.isEmpty) return;
    if (_failedUrls.length >= 400) {
      _failedUrls.remove(_failedUrls.first);
    }
    _failedUrls.add(url);
  }

  static String? _cleanYoutubeId(String? raw) {
    if (raw == null) return null;
    final clean = raw.replaceFirst('yt-', '').trim();
    return _ytVideoIdRe.hasMatch(clean) ? clean : null;
  }

  /// Builds ordered, deduplicated artwork URL candidates from fastest/highest
  /// requested quality down through reliable CDN & YouTube fallbacks.
  static List<String> buildCandidates(
    String? rawUrl, {
    String? fallbackVideoId,
    int? targetSize,
    bool isArtistAvatar = false,
    bool isBanner = false,
  }) {
    final out = <String>[];
    final seen = <String>{};

    void add(String? candidate) {
      final t = candidate?.trim() ?? '';
      if (t.isEmpty || _failedUrls.contains(t)) return;
      if (seen.add(t)) out.add(t);
    }

    final ytId = _cleanYoutubeId(fallbackVideoId);
    final raw = (rawUrl ?? '').trim();

    if (raw.isNotEmpty) {
      if (raw.startsWith('/') || raw.startsWith('file://')) {
        add(raw);
        return out;
      }

      final upgraded = MediaNormalizer.upgradeArtworkUrl(
        raw,
        videoId: ytId,
        targetSize: targetSize,
        isArtistAvatar: isArtistAvatar,
        isBanner: isBanner,
      );
      add(upgraded);
      if (raw.startsWith('http://') || raw.startsWith('https://')) {
        add(raw);
      }

      final snapshot = List<String>.from(out);
      for (final u in snapshot) {
        if (u.contains('ytimg.com') || u.contains('img.youtube.com')) {
          if (u.contains('maxresdefault.jpg')) {
            add(u.replaceAll('maxresdefault.jpg', 'sddefault.jpg'));
            add(u.replaceAll('maxresdefault.jpg', 'hqdefault.jpg'));
            add(u.replaceAll('maxresdefault.jpg', 'mqdefault.jpg'));
            add(u.replaceAll('maxresdefault.jpg', 'default.jpg'));
          } else if (u.contains('sddefault.jpg')) {
            add(u.replaceAll('sddefault.jpg', 'hqdefault.jpg'));
            add(u.replaceAll('sddefault.jpg', 'mqdefault.jpg'));
            add(u.replaceAll('sddefault.jpg', 'default.jpg'));
          } else if (u.contains('hqdefault.jpg')) {
            add(u.replaceAll('hqdefault.jpg', 'mqdefault.jpg'));
            add(u.replaceAll('hqdefault.jpg', 'default.jpg'));
          } else if (u.contains('mqdefault.jpg')) {
            add(u.replaceAll('mqdefault.jpg', 'hqdefault.jpg'));
          }
        } else if (u.contains('googleusercontent.com') ||
            u.contains('ggpht.com')) {
          final fallbackGoogle = u.replaceFirst(
            RegExp(r'=w\d+-h\d+[^?#]*'),
            '=w400-h400-l75-rj',
          );
          add(fallbackGoogle);
        } else if (u.contains('saavncdn.com')) {
          if (u.contains('500x500')) {
            add(u.replaceAll('500x500', '250x250'));
            add(u.replaceAll('500x500', '150x150'));
          } else if (u.contains('250x250')) {
            add(u.replaceAll('250x250', '150x150'));
          }
        }
      }
    }

    if (ytId != null) {
      add('https://i.ytimg.com/vi/$ytId/hqdefault.jpg');
      add('https://i.ytimg.com/vi/$ytId/mqdefault.jpg');
      add('https://i.ytimg.com/vi/$ytId/default.jpg');
    }

    return out;
  }

  @override
  State<ZenCachedArtwork> createState() => _ZenCachedArtworkState();
}

class _ZenCachedArtworkState extends State<ZenCachedArtwork> {
  late List<String> _candidates;
  int _idx = 0;
  int _generation = 0;
  String? _queuedFallback;

  void _requestColor(String stableKey, String source, {bool local = false}) {
    final service = ArtworkColorService.instance;
    if (stableKey.isEmpty || service.get(stableKey) != null) return;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      unawaited(
        local
            ? service.resolveFromFile(stableKey, source)
            : service.resolveFromCachedUrl(stableKey, source),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _rebuildCandidates();
  }

  @override
  void didUpdateWidget(covariant ZenCachedArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.fallbackVideoId != widget.fallbackVideoId ||
        oldWidget.targetSize != widget.targetSize ||
        oldWidget.isArtistAvatar != widget.isArtistAvatar ||
        oldWidget.isBanner != widget.isBanner) {
      _rebuildCandidates();
    }
  }

  void _rebuildCandidates() {
    _generation++;
    _queuedFallback = null;
    _candidates = ZenCachedArtwork.buildCandidates(
      widget.url,
      fallbackVideoId: widget.fallbackVideoId,
      targetSize: widget.targetSize,
      isArtistAvatar: widget.isArtistAvatar,
      isBanner: widget.isBanner,
    );
    _idx = 0;
  }

  void _advanceOnError(String failedUrl) {
    ZenCachedArtwork.markFailed(failedUrl);
    if (!mounted) return;
    if (_queuedFallback == failedUrl || _idx + 1 >= _candidates.length) return;
    final generation = _generation;
    _queuedFallback = failedUrl;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      _queuedFallback = null;
      if (_candidates[_idx] == failedUrl && _idx + 1 < _candidates.length) {
        setState(() => _idx++);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final fallback =
        widget.errorWidget ??
        widget.placeholder ??
        const ColoredBox(color: Color(0xFF1C1C1E));

    if (_candidates.isEmpty || _idx >= _candidates.length) {
      return fallback;
    }

    final width = widget.width;
    final pixels = width != null && width.isFinite && width > 0
        ? (width * MediaQuery.devicePixelRatioOf(context)).ceil()
        : ArtworkMemory.coverWidth;
    final w = widget.memCacheWidth;
    final h = widget.memCacheHeight;
    // Keep explicit width/height requests proportional when limiting a banner.
    final ratio = w == null || h == null
        ? 1.0
        : (ArtworkMemory.coverWidth / (w > h ? w : h)).clamp(0.0, 1.0);
    final effectiveMemW = h != null && w == null
        ? null
        : ((w ?? widget.targetSize ?? pixels) * ratio).round().clamp(
            1,
            ArtworkMemory.coverWidth,
          );
    final effectiveMemH = h == null
        ? null
        : (h * ratio).round().clamp(1, ArtworkMemory.coverWidth);
    final currentUrl = _candidates[_idx];
    final colorService = ArtworkColorService.instance;
    final stableKey = ArtworkColorService.stableKey(
      (widget.url ?? '').trim().isNotEmpty ? widget.url! : currentUrl,
    );
    final metadataColor = colorService.parseMetadata(widget.artworkBgColor);
    if (metadataColor != null && stableKey.isNotEmpty) {
      colorService.put(stableKey, metadataColor);
    }
    final reduceMotion =
        SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final effectiveFade = reduceMotion ? Duration.zero : widget.fadeInDuration;

    Widget buildPlaceholder() {
      if (widget.placeholder != null) return widget.placeholder!;
      if (metadataColor != null) return ColoredBox(color: metadataColor);
      return ValueListenableBuilder<Color?>(
        valueListenable: colorService.listenableFor(stableKey),
        builder: (_, resolved, _) => ColoredBox(
          color: resolved ?? ArtworkColorService.defaultPlaceholder,
        ),
      );
    }

    if (currentUrl.startsWith('/') || currentUrl.startsWith('file://')) {
      final path = currentUrl.startsWith('file://')
          ? currentUrl.substring(7)
          : currentUrl;
      final file = File(path);
      final provider = ResizeImage.resizeIfNeeded(
        effectiveMemW,
        effectiveMemH,
        FileImage(file),
      );
      return ValueListenableBuilder<Color?>(
        valueListenable: colorService.listenableFor(stableKey),
        builder: (_, resolved, _) => ZenArtwork(
          key: ValueKey<String>(stableKey),
          imageProvider: provider,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          alignment: widget.alignment,
          radius: widget.radius,
          circular: widget.circular,
          showBorder: widget.showBorder,
          fadeDuration: effectiveFade,
          placeholderColor:
              metadataColor ??
              resolved ??
              ArtworkColorService.defaultPlaceholder,
          errorFallback: fallback,
          onFirstFrame: () => _requestColor(stableKey, path, local: true),
        ),
      );
    }

    return CachedNetworkImage(
      key: ValueKey<String>(currentUrl),
      imageUrl: currentUrl,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      memCacheWidth: effectiveMemW,
      memCacheHeight: effectiveMemH,
      fadeInDuration: effectiveFade,
      fadeInCurve: Curves.easeOutCubic,
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => buildPlaceholder(),
      imageBuilder: (context, imageProvider) {
        _requestColor(stableKey, currentUrl);
        // The builder gets the raw provider. Use the same ResizeImage key
        // as the loader so the visible image reuses its decoded thumbnail.
        return Image(
          image: ResizeImage.resizeIfNeeded(
            effectiveMemW,
            effectiveMemH,
            imageProvider,
          ),
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          alignment: widget.alignment,
          gaplessPlayback: false,
          filterQuality: FilterQuality.medium,
        );
      },
      errorWidget: (_, failedUrl, _) {
        if (_idx + 1 < _candidates.length) {
          _advanceOnError(failedUrl);
          return buildPlaceholder();
        }
        return fallback;
      },
    );
  }
}
