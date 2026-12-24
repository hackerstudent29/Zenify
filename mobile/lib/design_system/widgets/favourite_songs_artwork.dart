import 'package:flutter/cupertino.dart';

/// Shared Library and Home favourite collection artwork.
class FavouriteSongsArtwork extends StatelessWidget {
  const FavouriteSongsArtwork({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) => ColoredBox(
      color: const Color(0xFFEFEFF1),
      child: Center(
        child: Icon(
          CupertinoIcons.star_fill,
          color: const Color(0xFFFA2D48),
          size: constraints.maxWidth * .54,
        ),
      ),
    ),
  );
}
