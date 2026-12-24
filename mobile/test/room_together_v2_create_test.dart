import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/room_models.dart';
import 'package:mobile/design_system/apple/apple_kit.dart';
import 'package:mobile/views/room_together/room_config_sheet.dart';

void main() {
  testWidgets('create page defaults to 1 hour and returns Jam configuration', (
    tester,
  ) async {
    RoomConfig? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showRoomConfigPage(
                  context,
                  mode: 'dj',
                  hostName: 'Ram',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Your room. Your music.'), findsOneWidget);
    await tester.tap(find.text('Jam'));
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(PillButton, 'Create Room');
    await tester.scrollUntilVisible(
      submit,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(result?.mode, 'collab');
    expect(result?.durationMinutes, 60);
    expect(result?.maxParticipants, 12);
  });
}
