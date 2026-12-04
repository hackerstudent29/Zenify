// Run: dart run test/phase5_profile_test.dart
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:mobile/features/achievements/domain/achievement_engine.dart';
import 'package:mobile/features/achievements/domain/achievement_ledger.dart';
import 'package:mobile/features/achievements/domain/metrics.dart';
import 'package:mobile/features/profile/domain/public_profile.dart';
import 'package:mobile/features/profile/domain/user_profile.dart';

void check(String n, bool ok, [String d = '']) => expect(ok, isTrue, reason: '$n $d');

void main() {
  test('profile validation, privacy, store', () async {
  stdout.writeln('Validation');
  check('good username', ProfileRules.validateUsername('arun_kumar.07') == null);
  check('too short / bad chars / reserved / trailing dot', ProfileRules.validateUsername('ab') != null && ProfileRules.validateUsername('Arun Kumar') != null && ProfileRules.validateUsername('admin') != null && ProfileRules.validateUsername('abc.') != null);
  check('age bounds', ProfileRules.validateAge(12) != null && ProfileRules.validateAge(13) == null && ProfileRules.validateAge(121) != null && ProfileRules.validateAge(null) == null);
  final nasty = 'Hi\u202e evil\u200b \u0000 bio${'x' * 300}';
  final p = UserProfile(username: 'Arun_K', realName: '  Arun   Kumar  ', age: 25, gender: Gender.male, country: 'in', bio: nasty, languages: ['Tamil', 'tamil', 'Hindi', ' '], genres: ['Rock'])..sanitize();
  check('username lowercased, name collapsed', p.username == 'arun_k' && p.realName == 'Arun Kumar');
  check('bio: control/bidi/zero-width stripped, max 160', p.bio.length <= 160 && !p.bio.contains('\u202e') && !p.bio.contains('\u200b') && !p.bio.contains('\u0000'));
  check('country uppercased; preferences de-duplicated', p.country == 'IN' && p.languages.length == 2);
  check('invalid country dropped', (UserProfile(username: 'abc', country: 'India')..sanitize()).country == null);

  stdout.writeln('Privacy / public view');
  final snap = AchievementEngine.evaluate(const LifetimeStats(plays: 500, totalMs: 100 * 3600000, distinctArtists: 60, distinctTracks: 200, streakBest: 12, firstPlayUtc: null));
  final ledger = AchievementLedger();
  ledger.record(ledger.newlyUnlocked(snap), DateTime.utc(2026, 11, 23));
  ledger.toggleShowcase('plays-100');
  p.bio = 'Night owl';
  final pub = PublicProfile.from(p, snap, ledger, topArtistNames: ['A', 'B', 'C', 'D']);
  final j = pub.toJson();
  check('defaults hide real name, age, gender, top artists', !j.containsKey('realName') && !j.containsKey('age') && !j.containsKey('gender') && !j.containsKey('topArtists'));
  check('defaults show username, bio, country, stats, badges', j['username'] == 'arun_k' && j['country'] == 'IN' && j['hours'] == 100 && j.containsKey('badgeCount'));
  check('showcase only includes pinned + unlocked', (j['showcase'] as List).length == 1 && (j['showcase'] as List).first == 'plays-100');
  p.privacy = const ProfilePrivacy(showRealName: true, showAge: true, showGender: true, showTopArtists: true);
  final j2 = PublicProfile.from(p, snap, ledger, topArtistNames: ['A', 'B', 'C', 'D']).toJson();
  check('opt-in reveals them (top artists capped at 3)', j2['realName'] == 'Arun Kumar' && j2['age'] == 25 && j2['gender'] == 'Male' && (j2['topArtists'] as List).length == 3);
  p.privacy = const ProfilePrivacy(showCountry: false, showPreferences: false, showStats: false, showBadges: false);
  final j3 = PublicProfile.from(p, snap, ledger).toJson();
  check('all off => only username, bio (and title)', j3.keys.toSet().difference({'username', 'bio', 'titleId'}).isEmpty, j3.keys.toString());
  const allowed = {'username', 'bio', 'titleId', 'realName', 'age', 'gender', 'country', 'languages', 'genres', 'hours', 'artists', 'songs', 'streakBest', 'memberSince', 'topArtists', 'showcase', 'badgeCount', 'titleCount'};
  check('public JSON keys always within the allowlist', j2.keys.every(allowed.contains) && j.keys.every(allowed.contains));
  check('never contains created time or raw history', !jsonEncode(j2).contains('createdAtMs'));

  stdout.writeln('Store');
  final dir = Directory.systemTemp.createTempSync('prof');
  final store = ProfileStore(File('${dir.path}/p.json'));
  check('no file -> null', await store.load() == null);
  await store.save(p..privacy = const ProfilePrivacy());
  final back = await store.load();
  check('round trip', back != null && back.username == 'arun_k' && back.country == 'IN' && back.age == 25);
  var threw = false;
  try {
    await store.save(UserProfile(username: 'x'));
  } on FormatException {
    threw = true;
  }
  check('invalid profile refuses to save', threw);
  File('${dir.path}/p.json').writeAsStringSync('nope');
  check('corrupt file recovers to null', await store.load() == null && File('${dir.path}/p.json.corrupt').existsSync());
  check('completeness requires bio, country, preference', p.isComplete && !UserProfile(username: 'abcd').isComplete);
  dir.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
