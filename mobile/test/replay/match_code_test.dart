import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:mobile/features/replay/domain/match_code.dart';

void check(String n, bool ok, [String d = '']) => expect(ok, isTrue, reason: '$n $d');

void main() {
  test('match code codec', () async {
  final snap = {
    'userId': 'u1', 'displayName': 'Arun', 'periodKey': '2026-11', 'totalMinutes': 1234, 'uniqueSongsCount': 80, 'uniqueArtistsCount': 20,
    'discoveryPct': 0.4, 'topArtists': {'alpha': 0.6, 'beta': 0.4}, 'topTracks': ['a', 'b'], 'daypartDistribution': {'night': 0.7, 'morning': 0.3},
    'topLanguage': 'Tamil',
  };
  final code = MatchCode.encode(snap);
  check('code is compact (<1500 chars)', code.length < 1500, '${code.length}');
  final back = MatchCode.decode(code)!;
  check('round trip', back['displayName'] == 'Arun' && back['totalMinutes'] == 1234 && (back['topArtists'] as Map)['alpha'] == 0.6);
  check('whitespace/newlines in pasted code are tolerated', MatchCode.decode(' ${code.substring(0, 20)}\n${code.substring(20)} ') != null);
  check('garbage rejected', MatchCode.decode('hello') == null && MatchCode.decode('ZM1.@@@') == null && MatchCode.decode('') == null);
  check('oversized rejected', MatchCode.decode('ZM1.${'A' * 7000}') == null);
  final bomb = MatchCode.prefix + base64Url.encode(gzip.encode(List.filled(5000000, 65))).replaceAll('=', '');
  check('gzip bomb rejected (code ${bomb.length} chars)', MatchCode.decode(bomb) == null);
  final evil = MatchCode.encode({
    'displayName': 'X\u202eYZ${'a' * 100}', 'totalMinutes': 1e30, 'discoveryPct': 99, 'topArtists': {for (var i = 0; i < 500; i++) 'a$i': 5},
    'topTracks': List.generate(500, (i) => 't$i'),
  });
  final ev = MatchCode.decode(evil);
  check('oversized-in-content code rejected or clamped', ev == null || ((ev['displayName'] as String).length <= 30 && ev['totalMinutes'] == 10000000 && ev['discoveryPct'] == 1.0 && (ev['topArtists'] as Map).length <= 40 && (ev['topTracks'] as List).length <= 60));
  final mid = MatchCode.decode(MatchCode.encode({'displayName': 'X\u202eYZ${'a' * 100}', 'totalMinutes': 1e30, 'discoveryPct': 99, 'topArtists': {for (var i = 0; i < 60; i++) 'a$i': 5}, 'topTracks': List.generate(80, (i) => 't$i')}))!;
  check('values clamped, names stripped, lists capped', (mid['displayName'] as String).length <= 30 && !(mid['displayName'] as String).contains('\u202e') && mid['totalMinutes'] == 10000000 && mid['discoveryPct'] == 1.0 && (mid['topArtists'] as Map).length <= 40 && (mid['topTracks'] as List).length <= 60 && (mid['topArtists'] as Map).values.every((v) => (v as double) <= 1));
  check('non-object JSON rejected', MatchCode.decode(MatchCode.prefix + base64Url.encode(gzip.encode(utf8.encode('[1,2,3]'))).replaceAll('=', '')) == null);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
