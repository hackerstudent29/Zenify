part of 'home_screen.dart';

enum _HeroKind {
  release,
  station,
  artist,
  favorites,
  mood,
  mix,
  playlist,
  replay,
}

class _HeroItem {
  const _HeroItem(
    this.kind,
    this.tag,
    this.title,
    this.onTap, {
    this.subtitle = '',
    this.art = '',
    this.people = const [],
    this.tint = const Color(0xff191919),
  });
  final _HeroKind kind;
  final String tag, title, subtitle, art;
  final List<_Portrait> people;
  final Color tint;
  final VoidCallback onTap;
}

class _Hero extends StatelessWidget {
  const _Hero({
    super.key,
    required this.items,
    this.heading = 'Top Picks for You',
  });
  final List<_HeroItem> items;
  final String heading;
  @override
  Widget build(BuildContext context) {
    final width = rootPageUnit(context, 224);
    final unit = width / 224;
    final scale = MediaQuery.textScalerOf(context);
    final height = math.max(
      width * 4 / 3,
      width - 8 * unit + scale.scale(13 * unit) * 4.95 + 16 * unit,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SecHeader(title: heading),
        _Shelf(
          height: height,
          itemExtent: width + rootPageUnit(context, 10),
          count: items.length,
          portrait: true,
          builder: (_, i) => _HeroFace(item: items[i], width: width),
        ),
      ],
    );
  }
}

class _HeroFace extends StatelessWidget {
  const _HeroFace({required this.item, required this.width});
  final _HeroItem item;
  final double width;
  @override
  Widget build(BuildContext context) {
    final u = width / 224;
    final inset = u * 13.5;
    final radius = BorderRadius.circular(12 * u);
    final lettered =
        item.kind == _HeroKind.mix || item.kind == _HeroKind.replay;
    final wideTitle = TextStyle(
      fontFamily: 'SF Pro Display',
      color: Colors.white,
      fontSize: u * (item.kind == _HeroKind.replay ? 31 : 42),
      height: 1.02,
      letterSpacing: -1.25,
      fontWeight: FontWeight.w600,
      shadows: _kHeroTextShadows,
    );
    Widget image() {
      switch (item.kind) {
        case _HeroKind.release:
          return _ReleaseGlass(item.art);
        case _HeroKind.station:
          return const _LivingArt('station');
        case _HeroKind.artist:
          return _ArtistDiscs(item.people);
        case _HeroKind.mood:
          if (item.art == 'relax') return const _LivingArt('relax');
          return Align(
            alignment: Alignment.topCenter,
            child: SizedBox.square(
              dimension: width,
              child: _CatalogueArt(item.art),
            ),
          );
        case _HeroKind.favorites:
        case _HeroKind.playlist:
          return Positioned(
            left: inset,
            top: inset,
            right: inset,
            height: width - 2 * inset,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6 * u),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x35000000),
                    blurRadius: 5,
                    offset: Offset(0, 1.5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6 * u),
                child: item.kind == _HeroKind.favorites
                    ? const FavouriteSongsArtwork()
                    : _CatalogueArt(item.art),
              ),
            ),
          );
        case _HeroKind.mix:
          return item.art == 'new'
              ? const _LivingArt('new')
              : const _LivingArt('station');
        case _HeroKind.replay:
          return const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xffffbb16),
                  Color(0xfff47543),
                  Color(0xff832522),
                ],
              ),
            ),
          );
      }
    }

    Widget caption(
      String text,
      double size,
      int lines,
      Color color, {
      bool bold = false,
    }) => Text(
      text,
      overflow: TextOverflow.ellipsis,
      maxLines: lines,
      style: TextStyle(
        fontSize: size * u,
        height: bold ? 1.17 : 1.14,
        fontFamily: 'SF Pro',
        fontWeight: bold ? FontWeight.w500 : FontWeight.w400,
        letterSpacing: -.18 * u,
        color: color,
        shadows: _kHeroTextShadows,
      ),
    );
    return RepaintBoundary(
      child: SpringPress(
        scale: .973,
        onTap: item.onTap,
        child: ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white12, width: .5),
              borderRadius: radius,
            ),
            child: ColoredBox(
              color: item.tint,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  image(),
                  if (lettered)
                    Align(
                      alignment: const Alignment(0, -.10),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: inset),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.title,
                            style: wideTitle,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  if (item.kind == _HeroKind.mix ||
                      item.kind == _HeroKind.station ||
                      item.kind == _HeroKind.artist ||
                      (item.kind == _HeroKind.mood && item.art == 'relax'))
                    Positioned(
                      right: 11 * u,
                      top: 9 * u,
                      child: Image.asset(
                        'assets/images/zenify_logo.png',
                        width: 55 * u,
                        height: 13 * u,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerRight,
                        color: Colors.white,
                      ),
                    ),
                  Positioned(
                    bottom: 12.5 * u,
                    left: 14 * u,
                    right: 14 * u,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.tag.isNotEmpty)
                          caption(item.tag, 11, 1, const Color(0xbfffffff)),
                        if (!lettered) ...[
                          SizedBox(height: 2 * u),
                          caption(item.title, 13, 2, Colors.white, bold: true),
                        ],
                        if (item.subtitle.isNotEmpty) ...[
                          SizedBox(height: 1 * u),
                          caption(
                            item.subtitle,
                            11.5,
                            !lettered && item.title.length > 22 ? 1 : 2,
                            const Color(0xd9ffffff),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _ShelfEntry = ({
  String name,
  String subtitle,
  Widget art,
  VoidCallback open,
});

class _DiscoveryShelf extends StatelessWidget {
  const _DiscoveryShelf(this.title, this.entries);
  final String title;
  final List<_ShelfEntry> entries;
  @override
  Widget build(BuildContext context) {
    final w = rootPageUnit(context, 146), u = w / 146;
    final radius = BorderRadius.circular(6 * u);
    final scale = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SecHeader(title: title),
        _Shelf(
          height:
              w +
              10 * u +
              scale.scale(13 * u) * 1.24 +
              scale.scale(12 * u) * 1.24,
          itemExtent: w + 10 * u,
          count: entries.length,
          builder: (_, i) {
            final e = entries[i];
            return RepaintBoundary(
              child: SpringPress(
                onTap: e.open,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: radius,
                      child: SizedBox.square(
                        dimension: w,
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            border: Border.all(
                              width: .5,
                              color: Colors.white12,
                            ),
                            borderRadius: radius,
                          ),
                          child: e.art,
                        ),
                      ),
                    ),
                    SizedBox(height: 7 * u),
                    Text(
                      e.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13 * u,
                        fontFamily: 'SF Pro',
                        fontWeight: FontWeight.w400,
                        letterSpacing: -.22,
                        height: 1.22,
                      ),
                    ),
                    Text(
                      e.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xff96969b),
                        fontSize: 12 * u,
                        fontFamily: 'SF Pro',
                        fontWeight: FontWeight.w400,
                        letterSpacing: -.20,
                        height: 1.22,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
