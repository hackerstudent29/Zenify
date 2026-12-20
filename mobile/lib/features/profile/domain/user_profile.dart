import 'dart:convert';
import 'dart:io';

enum Gender {
  female('Female'),
  male('Male'),
  nonBinary('Non-binary'),
  other('Other'),
  preferNot('Prefer not to say');

  const Gender(this.label);
  final String label;
}

/// What other people may see. Everything personal defaults to hidden; only the
/// music identity (username, title, badges, bio) is public by default.
class ProfilePrivacy {
  const ProfilePrivacy({
    this.showRealName = false,
    this.showAge = false,
    this.showGender = false,
    this.showCountry = true,
    this.showPreferences = true,
    this.showStats = true,
    this.showTopArtists = false,
    this.showBadges = true,
  });

  final bool showRealName;
  final bool showAge;
  final bool showGender;
  final bool showCountry;
  final bool showPreferences;
  final bool showStats;
  final bool showTopArtists;
  final bool showBadges;

  ProfilePrivacy copyWith({
    bool? showRealName,
    bool? showAge,
    bool? showGender,
    bool? showCountry,
    bool? showPreferences,
    bool? showStats,
    bool? showTopArtists,
    bool? showBadges,
  }) =>
      ProfilePrivacy(
        showRealName: showRealName ?? this.showRealName,
        showAge: showAge ?? this.showAge,
        showGender: showGender ?? this.showGender,
        showCountry: showCountry ?? this.showCountry,
        showPreferences: showPreferences ?? this.showPreferences,
        showStats: showStats ?? this.showStats,
        showTopArtists: showTopArtists ?? this.showTopArtists,
        showBadges: showBadges ?? this.showBadges,
      );

  Map<String, dynamic> toJson() => {
        'showRealName': showRealName,
        'showAge': showAge,
        'showGender': showGender,
        'showCountry': showCountry,
        'showPreferences': showPreferences,
        'showStats': showStats,
        'showTopArtists': showTopArtists,
        'showBadges': showBadges,
      };

  factory ProfilePrivacy.fromJson(Map<String, dynamic> j) => ProfilePrivacy(
        showRealName: j['showRealName'] == true,
        showAge: j['showAge'] == true,
        showGender: j['showGender'] == true,
        showCountry: j['showCountry'] != false,
        showPreferences: j['showPreferences'] != false,
        showStats: j['showStats'] != false,
        showTopArtists: j['showTopArtists'] == true,
        showBadges: j['showBadges'] != false,
      );
}

/// Input validation shared by the editor, the store and (mirrored) the server.
abstract final class ProfileRules {
  static const int bioMax = 160;
  static const int nameMax = 40;
  static const int prefMax = 8;
  static const int prefLenMax = 24;
  static final RegExp usernameRe = RegExp(r'^[a-z0-9][a-z0-9_.]{2,19}$');
  static const Set<String> reserved = {'admin', 'support', 'zenify', 'root', 'moderator', 'system', 'official', 'help', 'null', 'undefined'};

  /// Removes control / zero-width / bidi-override characters and collapses spaces.
  static String clean(String s, int max) {
    final t = s
        .replaceAll(RegExp(r'[\u0000-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]'), '')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    return t.length > max ? t.substring(0, max).trimRight() : t;
  }

  static String? validateUsername(String raw) {
    final u = raw.trim().toLowerCase();
    if (!usernameRe.hasMatch(u)) return '3-20 letters, numbers, _ or .';
    if (u.contains('..') || u.endsWith('.') || u.endsWith('_')) return 'Cannot end with . or _';
    if (reserved.contains(u)) return 'That name is reserved';
    return null;
  }

  static String? validateAge(int? age) => (age == null || (age >= 13 && age <= 120)) ? null : 'Age must be 13-120';

  static List<String> cleanList(Iterable<String> items) {
    final seen = <String>{};
    final out = <String>[];
    for (final i in items) {
      final c = clean(i, prefLenMax);
      if (c.isNotEmpty && seen.add(c.toLowerCase())) out.add(c);
      if (out.length >= prefMax) break;
    }
    return out;
  }

  static String? cleanCountry(String? c) {
    final u = c?.trim().toUpperCase();
    return (u != null && RegExp(r'^[A-Z]{2}$').hasMatch(u)) ? u : null;
  }
}

class UserProfile {
  UserProfile({
    required this.username,
    this.realName = '',
    this.age,
    this.gender,
    this.country,
    this.bio = '',
    List<String>? languages,
    List<String>? genres,
    this.privacy = const ProfilePrivacy(),
    int? createdAtMs,
  })  : languages = languages ?? [],
        genres = genres ?? [],
        createdAtMs = createdAtMs ?? DateTime.now().millisecondsSinceEpoch;

  String username;
  String realName;
  int? age;
  Gender? gender;
  String? country; // ISO 3166-1 alpha-2
  String bio;
  List<String> languages;
  List<String> genres;
  ProfilePrivacy privacy;
  final int createdAtMs;

  /// Public-by-default completeness used by the "ID Card" milestone.
  bool get isComplete => ProfileRules.validateUsername(username) == null && bio.isNotEmpty && country != null && (languages.isNotEmpty || genres.isNotEmpty);

  /// Returns the first validation error, or null when valid.
  String? validate() => ProfileRules.validateUsername(username) ?? ProfileRules.validateAge(age);

  /// Applies cleaning rules; call before saving.
  void sanitize() {
    username = username.trim().toLowerCase();
    realName = ProfileRules.clean(realName, ProfileRules.nameMax);
    bio = ProfileRules.clean(bio, ProfileRules.bioMax);
    country = ProfileRules.cleanCountry(country);
    languages = ProfileRules.cleanList(languages);
    genres = ProfileRules.cleanList(genres);
    if (ProfileRules.validateAge(age) != null) age = null;
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'username': username,
        'realName': realName,
        'age': age,
        'gender': gender?.name,
        'country': country,
        'bio': bio,
        'languages': languages,
        'genres': genres,
        'privacy': privacy.toJson(),
        'createdAtMs': createdAtMs,
      };

  factory UserProfile.fromJson(Map<String, dynamic> j) {
    final p = UserProfile(
      username: j['username']?.toString() ?? '',
      realName: j['realName']?.toString() ?? '',
      age: (j['age'] as num?)?.toInt(),
      gender: Gender.values.asNameMap()[j['gender']?.toString()],
      country: j['country']?.toString(),
      bio: j['bio']?.toString() ?? '',
      languages: [for (final l in (j['languages'] as List? ?? const [])) l.toString()],
      genres: [for (final l in (j['genres'] as List? ?? const [])) l.toString()],
      privacy: j['privacy'] is Map ? ProfilePrivacy.fromJson(Map<String, dynamic>.from(j['privacy'] as Map)) : const ProfilePrivacy(),
      createdAtMs: (j['createdAtMs'] as num?)?.toInt(),
    )..sanitize();
    return p;
  }
}

/// Atomic JSON persistence for the local profile.
class ProfileStore {
  const ProfileStore(this.file);
  final File file;

  Future<UserProfile?> load() async {
    try {
      if (!await file.exists()) return null;
      final d = jsonDecode(await file.readAsString());
      if (d is Map<String, dynamic>) return UserProfile.fromJson(d);
    } catch (_) {
      try {
        await file.rename('${file.path}.corrupt');
      } catch (_) {}
    }
    return null;
  }

  Future<void> save(UserProfile p) async {
    p.sanitize();
    final err = p.validate();
    if (err != null) throw FormatException(err);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(p.toJson()), flush: true);
    await tmp.rename(file.path);
  }
}
