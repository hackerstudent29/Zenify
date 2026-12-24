import 'package:flutter/material.dart';

/// Screenshot order, independent of storefront reordering and personalisation.
class SearchCategorySpec {
  const SearchCategorySpec(
    this.title,
    this.slug,
    this.query,
    this.tint, {
    this.captured = false,
    this.replay = false,
  });

  final String title;
  final String slug;
  final String query;
  final Color tint;
  // The two seasonal tiles include their original caption.
  final bool captured;
  final bool replay;

  String get artwork => 'assets/search/$slug.${captured ? 'png' : 'webp'}';
  List<Color> get colors => [tint, Color.lerp(tint, Colors.black, .48)!];
  IconData get icon => Icons.music_note_rounded;
}

const searchCategories = <SearchCategorySpec>[
  SearchCategorySpec(
    'Shaadi Mubarak',
    'shaadi-mubarak',
    'Indian shaadi sangeet wedding songs',
    Color(0xFFCF8064),
  ),
  SearchCategorySpec('Tamil', 'tamil', 'Tamil hits', Color(0xFF804797)),
  SearchCategorySpec(
    'Bollywood',
    'bollywood',
    'Bollywood Hindi hits',
    Color(0xFF8056AE),
  ),
  SearchCategorySpec('Punjabi', 'punjabi', 'Punjabi hits', Color(0xFF5A3269)),
  SearchCategorySpec('Pop', 'pop', 'Pop hits', Color(0xFFCA4B70)),
  SearchCategorySpec('Telugu', 'telugu', 'Telugu hits', Color(0xFF9463CA)),
  SearchCategorySpec(
    'Apple Music Radio',
    'apple-music-radio',
    'Radio hits playlist',
    Color(0xFFD70235),
  ),
  SearchCategorySpec(
    'Charts',
    'charts',
    'Top 100 India hits',
    Color(0xFF585811),
  ),
  SearchCategorySpec(
    'NYE 2027',
    'nye-2027',
    'New Year party hits',
    Color(0xFF95A3AD),
  ),
  SearchCategorySpec(
    'Sing',
    'sing',
    'Sing along karaoke hits',
    Color(0xFFFB677A),
  ),
  SearchCategorySpec(
    'Spatial Audio',
    'spatial-audio',
    'Spatial audio hits',
    Color(0xFFDB0236),
  ),
  SearchCategorySpec(
    'Indian Independent',
    'indian-independent',
    'Indian independent indie hits',
    Color(0xFF027C66),
  ),
  SearchCategorySpec(
    'DJ Mixes',
    'dj-mixes',
    'DJ mixes dance hits',
    Color(0xFF01AA6B),
  ),
  SearchCategorySpec(
    'Malayalam',
    'malayalam',
    'Malayalam hits',
    Color(0xFF74398B),
  ),
  SearchCategorySpec('Rock', 'rock', 'Rock hits', Color(0xFFAF452B)),
  SearchCategorySpec('Metal', 'metal', 'Metal essentials', Color(0xFF812528)),
  SearchCategorySpec(
    'Live Music',
    'live-music',
    'Live acoustic performances',
    Color(0xFF5B3B02),
  ),
  SearchCategorySpec('Love', 'love', 'Romantic love songs', Color(0xFFE5C8BE)),
  SearchCategorySpec('Hits', 'hits', 'Today’s biggest hits', Color(0xFFCAA001)),
  SearchCategorySpec(
    'Decades',
    'decades',
    '80s 90s 2000s hits',
    Color(0xFF724C14),
  ),
  SearchCategorySpec(
    'Fitness',
    'fitness',
    'Workout gym music',
    Color(0xFF808B09),
  ),
  SearchCategorySpec('Kannada', 'kannada', 'Kannada hits', Color(0xFF67337B)),
  SearchCategorySpec(
    'Sleep',
    'sleep',
    'Ambient sleep sounds',
    Color(0xFF542171),
  ),
  SearchCategorySpec(
    'Focus',
    'focus',
    'Instrumental focus music',
    Color(0xFF713F01),
  ),
  SearchCategorySpec(
    'Dance',
    'dance',
    'Dance electronic hits',
    Color(0xFF028E5A),
  ),
  SearchCategorySpec('K-Pop', 'k-pop', 'K-Pop hits', Color(0xFFC0486A)),
  SearchCategorySpec('Pride', 'pride', 'Pride anthems', Color(0xFFC160A2)),
  SearchCategorySpec('Party', 'party', 'Party hits', Color(0xFFA02A6D)),
  SearchCategorySpec('Chill', 'chill', 'Chill hits', Color(0xFF185357)),
  SearchCategorySpec(
    'Heartbreak',
    'heartbreak',
    'Heartbreak songs',
    Color(0xFF4D1E88),
  ),
  SearchCategorySpec('Jazz', 'jazz', 'Jazz essentials', Color(0xFF01819C)),
  SearchCategorySpec(
    'Feel Good',
    'feel-good',
    'Feel good hits',
    Color(0xFFA76323),
  ),
  SearchCategorySpec(
    'Wellbeing',
    'wellbeing',
    'Mindfulness meditation music',
    Color(0xFF06A58C),
  ),
  SearchCategorySpec(
    'Motivation',
    'motivation',
    'Motivational workout songs',
    Color(0xFF7C022A),
  ),
  SearchCategorySpec(
    'Family',
    'family',
    'Family friendly songs',
    Color(0xFF197E31),
  ),
  SearchCategorySpec(
    'Commuting',
    'commuting',
    'Road trip driving songs',
    Color(0xFF0D3C27),
  ),
  SearchCategorySpec('Indie', 'indie', 'Indie hits', Color(0xFF01AA8C)),
  SearchCategorySpec('Blues', 'blues', 'Blues classics', Color(0xFF176A98)),
  SearchCategorySpec('Work', 'work', 'Work music playlist', Color(0xFF176F54)),
  SearchCategorySpec(
    'Weekend',
    'weekend',
    'Weekend party music',
    Color(0xFF832768),
  ),
  SearchCategorySpec(
    'Concerts',
    'concerts',
    'Live concert performances',
    Color(0xFF702E3B),
  ),
  SearchCategorySpec(
    'Replay 2026',
    'replay-2026',
    'Replay 2026',
    Color(0xFFC19DA3),
    captured: true,
    replay: true,
  ),
  SearchCategorySpec(
    'Halloween',
    'halloween',
    'Halloween party songs',
    Color(0xFF2D3725),
    captured: true,
  ),
];
