import '../../achievements/domain/achievement_engine.dart';
import '../../achievements/domain/achievement_ledger.dart';
import '../../achievements/domain/milestone_catalog.dart';
import '../../achievements/domain/title_catalog.dart';
import 'user_profile.dart';

/// The ONLY shape that may leave the device. It is built field-by-field from an
/// allowlist, so adding a private field to [UserProfile] can never leak by accident.
class PublicProfile {
  const PublicProfile({
    required this.username,
    required this.bio,
    this.titleId,
    this.realName,
    this.age,
    this.gender,
    this.country,
    this.languages = const [],
    this.genres = const [],
    this.hours,
    this.artists,
    this.songs,
    this.streakBest,
    this.memberSinceYm,
    this.topArtists = const [],
    this.showcase = const [],
    this.badgeCount,
    this.titleCount,
  });

  final String username;
  final String bio;
  final String? titleId;
  final String? realName;
  final int? age;
  final String? gender;
  final String? country;
  final List<String> languages;
  final List<String> genres;
  final int? hours;
  final int? artists;
  final int? songs;
  final int? streakBest;

  /// "2026-03": month only, never an exact date.
  final String? memberSinceYm;
  final List<String> topArtists;
  final List<String> showcase; // milestone ids
  final int? badgeCount;
  final int? titleCount;

  Map<String, dynamic> toJson() => {
        'username': username,
        'bio': bio,
        if (titleId != null) 'titleId': titleId,
        if (realName != null) 'realName': realName,
        if (age != null) 'age': age,
        if (gender != null) 'gender': gender,
        if (country != null) 'country': country,
        if (languages.isNotEmpty) 'languages': languages,
        if (genres.isNotEmpty) 'genres': genres,
        if (hours != null) 'hours': hours,
        if (artists != null) 'artists': artists,
        if (songs != null) 'songs': songs,
        if (streakBest != null) 'streakBest': streakBest,
        if (memberSinceYm != null) 'memberSince': memberSinceYm,
        if (topArtists.isNotEmpty) 'topArtists': topArtists,
        if (showcase.isNotEmpty) 'showcase': showcase,
        if (badgeCount != null) 'badgeCount': badgeCount,
        if (titleCount != null) 'titleCount': titleCount,
      };

  /// Builds the public view honoring every privacy toggle.
  static PublicProfile from(UserProfile p, AchievementSnapshot snap, AchievementLedger ledger, {List<String> topArtistNames = const []}) {
    final pr = p.privacy;
    final s = snap.stats;
    final first = s.firstPlayUtc;
    String? ym;
    if (pr.showStats && first != null) {
      ym = '${first.year.toString().padLeft(4, '0')}-${first.month.toString().padLeft(2, '0')}';
    }
    final equipped = ledger.equippedTitleId != null && ledger.unlocked(tKey(ledger.equippedTitleId!))
        ? ledger.equippedTitleId
        : AchievementEngine.suggestTitle(snap)?.id;
    final showcase = pr.showBadges
        ? [for (final id in ledger.showcase) if (kMilestoneById.containsKey(id) && ledger.unlocked(mKey(id))) id]
        : <String>[];
    return PublicProfile(
      username: p.username,
      bio: p.bio,
      titleId: equipped != null && kTitleById.containsKey(equipped) ? equipped : null,
      realName: pr.showRealName && p.realName.isNotEmpty ? p.realName : null,
      age: pr.showAge ? p.age : null,
      gender: pr.showGender ? p.gender?.label : null,
      country: pr.showCountry ? p.country : null,
      languages: pr.showPreferences ? p.languages : const [],
      genres: pr.showPreferences ? p.genres : const [],
      hours: pr.showStats ? s.hours.floor() : null,
      artists: pr.showStats ? s.distinctArtists : null,
      songs: pr.showStats ? s.distinctTracks : null,
      streakBest: pr.showStats ? s.streakBest : null,
      memberSinceYm: ym,
      topArtists: pr.showTopArtists ? topArtistNames.take(3).toList() : const [],
      showcase: showcase,
      badgeCount: pr.showBadges ? snap.unlockedCount : null,
      titleCount: pr.showBadges ? snap.earnedTitles.length : null,
    );
  }
}
