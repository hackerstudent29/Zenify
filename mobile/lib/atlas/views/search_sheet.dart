import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../data/atlas_repository.dart';
import '../models/atlas_models.dart';
import '../widgets/atlas_art.dart';
import '../widgets/atlas_components.dart';
import '../../design_system/widgets/media_action_surface.dart';
import '../../services/dock_visibility.dart';
import '../../services/settings_service.dart';

typedef AtlasSearchResult = ({
  AtlasCity? city,
  AtlasCountry? country,
  AtlasJourney? journey,
});

Future<AtlasSearchResult?> showAtlasSearch(
  BuildContext context,
  AtlasData data,
) {
  final reduce = SettingsState.instance.reduceMotion ||
      MediaQuery.disableAnimationsOf(context);
  return DockVisibility.runModal(
    () => showModalBottomSheet<AtlasSearchResult>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.27),
      sheetAnimationStyle: AnimationStyle(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
        reverseDuration:
            reduce ? Duration.zero : const Duration(milliseconds: 200),
      ),
      builder: (_) => _SearchSheet(data: data),
    ),
  );
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.data});
  final AtlasData data;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  String _category = 'all';
  String _region = 'All';
  bool _autoFocused = false;
  late List<AtlasHit> _hits = _query();

  static const _categories = [
    ('all', 'All'),
    ('country', 'Countries'),
    ('city', 'Cities'),
    ('artist', 'Artists'),
    ('journey', 'Journeys'),
  ];
  static const _regions = [
    'All',
    'Asia',
    'Europe',
    'North America',
    'South America',
    'Africa',
    'Oceania',
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_autoFocused) return;
    _autoFocused = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    } else {
      void onStatus(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          anim.removeStatusListener(onStatus);
          if (mounted) _focus.requestFocus();
        }
      }
      anim.addStatusListener(onStatus);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<AtlasHit> _query() => widget.data.search(
    _text.text,
    categoryFilter: _category,
    regionFilter: _region,
  );

  void _refresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _hits = _query());
    });
  }

  void _pick(AtlasHit h) {
    H.select();
    FocusScope.of(context).unfocus();
    Navigator.of(
      context,
    ).pop((city: h.city, country: h.country, journey: h.journey));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final height = math.min(size.height * 0.88, size.height - inset - 24);
    final reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Align(
          heightFactor: 1,
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: RepaintBoundary(
              child: MediaActionSurface(
                allowAdaptive: false,
                maxHeight: height,
                radius: BorderRadius.circular(29),
                child: Builder(
                  builder: (surfaceContext) {
                    final fg = MediaActionSurface.foregroundOf(surfaceContext);
                    final body = Column(
                      children: [
                        const SizedBox(height: 10),
                        Container(
                          width: 34,
                          height: 4,
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                          child: CupertinoSearchTextField(
                            controller: _text,
                            focusNode: _focus,
                            placeholder: 'Countries, cities, artists, journeys',
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 15,
                              color: fg,
                              letterSpacing: -0.2,
                            ),
                            placeholderStyle: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 15,
                              color: fg.withValues(alpha: 0.45),
                              letterSpacing: -0.2,
                            ),
                            backgroundColor: fg.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14),
                            itemColor: fg.withValues(alpha: 0.6),
                            onChanged: (_) => _refresh(),
                          ),
                        ),
                        SizedBox(
                          height: 36,
                          child: ListView.separated(
      // ignore: deprecated_member_use
      cacheExtent: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: _categories.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final (key, label) = _categories[i];
                              return AtlasChip(
                                label,
                                selected: _category == key,
                                onTap: () {
                                  _category = key;
                                  _refresh();
                                },
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 30,
                          child: ListView.separated(
      // ignore: deprecated_member_use
      cacheExtent: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: _regions.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final r = _regions[i];
                              final on = _region == r;
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  H.select();
                                  _region = r;
                                  _refresh();
                                },
                                child: AnimatedContainer(
                                  duration: reduce
                                      ? Duration.zero
                                      : const Duration(milliseconds: 200),
                                  curve: Curves.easeOutCubic,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: on
                                        ? fg.withValues(alpha: 0.14)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  child: Text(
                                    r,
                                    style: TextStyle(
                                      fontFamily: 'SF Pro',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: on
                                          ? fg
                                          : fg.withValues(alpha: 0.55),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: _hits.isEmpty
                              ? Center(
                                  child: Text(
                                    'No Results',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro',
                                      fontSize: 15,
                                      color: fg.withValues(alpha: 0.55),
                                    ),
                                  ),
                                )
                              : ListView.builder(
      // ignore: deprecated_member_use
      cacheExtent: 0,
                                  keyboardDismissBehavior:
                                      ScrollViewKeyboardDismissBehavior.onDrag,
                                  physics: const BouncingScrollPhysics(),
                                  padding: const EdgeInsets.only(bottom: 16),
                                  itemExtent: 60,
                                  itemCount: _hits.length,
                                  itemBuilder: (_, i) => _HitRow(
                                    hit: _hits[i],
                                    fg: fg,
                                    onTap: () => _pick(_hits[i]),
                                  ),
                                ),
                        ),
                      ],
                    );

                    return SizedBox(
                      height: height,
                      child: body,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HitRow extends StatelessWidget {
  const _HitRow({
    required this.hit,
    required this.fg,
    required this.onTap,
  });
  final AtlasHit hit;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    var emoji = '📍';
    String? badge;
    if (hit.country != null) {
      emoji = hit.country!.flag;
      if (hit.country!.hasCharts) badge = 'Charts';
    } else if (hit.city != null && hit.artist == null) {
      emoji = hit.city!.flag;
    } else if (hit.artist != null) {
      emoji = '🎤';
    } else if (hit.journey != null) {
      emoji = hit.journey!.heroEmoji;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: hit.artist == null &&
                          (hit.city != null || hit.country != null)
                      ? AtlasArt(hit.city ?? hit.country!, radius: 8)
                      : Text(emoji, style: const TextStyle(fontSize: 20)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hit.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: fg,
                        ),
                      ),
                      Text(
                        hit.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 12.5,
                          color: fg.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
                if (badge != null) ...[
                  AtlasBadge(badge, accent: true),
                  const SizedBox(width: 8),
                ],
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: 14,
                  color: fg.withValues(alpha: 0.45),
                ),
              ],
            ),
          ),
          Positioned(
            left: 66,
            right: 14,
            bottom: 0,
            child: SizedBox(
              height: 0.5,
              child: ColoredBox(color: fg.withValues(alpha: 0.09)),
            ),
          ),
        ],
      ),
    );
  }
}
