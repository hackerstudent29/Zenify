import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/apple_glass.dart';
import 'package:mobile/design_system/widgets/dynamic_island_header.dart';
import 'package:mobile/views/player/player_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Full-View Player Buttons (Queue-Consistent Non-Glass Styling)', () {
    testWidgets('PopLikeButton renders circular non-glass button and toggles state', (tester) async {
      bool liked = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Center(
                  child: PopLikeButton(
                    liked: liked,
                    onToggle: () {
                      setState(() => liked = !liked);
                    },
                  ),
                );
              },
            ),
          ),
        ),
      );

      // Verify NO AppleGlass is present
      expect(find.byType(AppleGlass), findsNothing);
      expect(find.byType(PopLikeButton), findsOneWidget);
      final disc = find.byKey(const ValueKey('player.favourite.disc'));
      expect(tester.getSize(disc), const Size.square(36));
      expect(disc, paints..path()..path());
      expect(find.bySemanticsLabel('Add to favourites'), findsOneWidget);

      // Tap to like
      await tester.tap(find.byType(PopLikeButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(liked, isTrue);
      expect(find.bySemanticsLabel('Remove from favourites'), findsOneWidget);
      expect(disc, paints..path());
      expect(find.byType(AppleGlass), findsNothing);
    });

    testWidgets('PlayerMoreButton renders circular non-glass button', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PlayerMoreButton(
                onTap: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.byType(AppleGlass), findsNothing);
      expect(find.byType(PlayerMoreButton), findsOneWidget);
      final dots = find.byKey(const ValueKey('player.more.dots'));
      expect(tester.widget<Column>(dots).children, hasLength(3));
      expect(find.bySemanticsLabel('More options'), findsOneWidget);

      await tester.tap(find.byType(PlayerMoreButton));
      await tester.pump();
      expect(tapped, isTrue);
    });
  });

  group('Dynamic Island Header Action Buttons (Glass-Applied)', () {
    testWidgets('DynamicIslandActionButton wraps icon in AppleGlass', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: DynamicIslandActionButton(
                icon: CupertinoIcons.ellipsis_vertical,
                onTap: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.byType(AppleGlass), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.ellipsis_vertical), findsOneWidget);

      await tester.tap(find.byType(DynamicIslandActionButton));
      await tester.pump();
      expect(tapped, isTrue);
    });

    testWidgets('DynamicIslandHeader onMore renders a tappable menu icon', (tester) async {
      bool moreTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DynamicIslandHeader(
              title: '',
              centerWidget: const SizedBox(),
              showBack: true,
              showProfile: false,
              onMore: () => moreTapped = true,
            ),
          ),
        ),
      );

      final menu = find.byIcon(CupertinoIcons.ellipsis_vertical);
      expect(menu, findsOneWidget);
      await tester.tap(menu);
      await tester.pump();
      expect(moreTapped, isTrue);
    });
  });
}
