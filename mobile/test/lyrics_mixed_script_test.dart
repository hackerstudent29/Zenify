import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/views/lyrics/lyrics_sheet.dart';

void main() {
  const base = TextStyle(fontSize: 33.5, fontWeight: FontWeight.w800,
      letterSpacing: -.55, color: Colors.white);

  test('mixed-line masks preserve Tamil graphemes, Latin runs and offsets', () {
    const line = 'Light மீசை, தமிழ் glow';
    for (final colour in [Colors.white, Colors.white24]) {
      final span = lyricScriptSpan(line, base.copyWith(color: colour));
      expect(span.toPlainText(), line);
      final runs = span.children!.cast<TextSpan>();
      expect(runs.map((s) => s.text), ['Light ', 'மீசை', ', ', 'தமிழ்', ' glow']);
      for (var i = 0; i < runs.length; i++) {
        final style = runs[i].style!;
        expect(style.fontFamily, i.isOdd ? 'Tamil Sangam MN' : 'SF Pro');
        expect(style.color, colour);
        expect(style.fontWeight, i.isOdd ? FontWeight.w700 : FontWeight.w800);
        expect(style.letterSpacing, i.isOdd ? 0.0 : -.55);
      }
    }
  });

  test('Tamil backing vocals retain the smaller backing size', () {
    final span = lyricScriptSpan('நிலா', base.copyWith(fontSize: 18), backing: true);
    final tamil = span.children!.single as TextSpan;
    expect(tamil.style!.fontSize, 18);
    expect(tamil.style!.fontFamily, 'Tamil Sangam MN');
    expect(lyricScriptSpan('Moon', base).style!.fontFamily, 'SF Pro');
  });

  test('normal arrival is nearly settled before vocal onset', () {
    expect(lyricsScrollTravelCurveAt(405 / kLyricTravelMs),
        inInclusiveRange(.965, .99));
  });

  testWidgets('a mixed label survives system text scaling and wrapping', (tester) async {
    const text = 'தமிழ் and English பாடல்';
    await tester.pumpWidget(MaterialApp(home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
      child: Align(child: SizedBox(width: 240, child: lyricLabel(text, style: base))),
    )));
    expect(find.text(text, findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
