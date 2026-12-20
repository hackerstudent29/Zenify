import 'package:flutter/material.dart';
import '../../models/artist_ref.dart';
import '../../design_system/widgets/media_navigation_sheet.dart';

/// Compatibility entry point. All artist navigation now uses one picker.
Future<void> showArtistPopup(BuildContext context, {
  List<ArtistRef>? artists,
  String? currentArtistName,
  Offset? anchor,
}) => MediaNavigationSheet.show(context: context, artists: artists,
    artistName: currentArtistName, showAlbum: false, anchor: anchor);
