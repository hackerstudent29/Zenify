import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/design_system/widgets/zen_search_field.dart';
import 'package:mobile/views/search/search_data_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Discovery launcher omits search icon, remains tappable', (tester) async {
    var activated = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      ZenSearchField.launcher(
        discoveryStyle: true,
        transparent: true,
        onActivate: () => activated = true,
      ),
    )));
    expect(find.byIcon(CupertinoIcons.search), findsNothing);
    expect(find.text(ZenSearchField.defaultPlaceholder), findsOneWidget);
    await tester.tap(find.text(ZenSearchField.defaultPlaceholder));
    expect(activated, isTrue);
  });

  testWidgets('Existing shared launcher retains its icon', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      ZenSearchField.launcher(onActivate: () {}),
    )));
    expect(find.byIcon(CupertinoIcons.search), findsOneWidget);
  });

  testWidgets('Active discovery input has back and clear actions', (tester) async {
    final controller = TextEditingController(text: 'Tamil');
    var wentBack = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      ZenSearchField(
        controller: controller,
        discoveryStyle: true,
        onBack: () => wentBack = true,
      ),
    )));
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    expect(wentBack, isTrue);
    await tester.tap(find.byTooltip('Clear search'));
    expect(controller.text, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test('Recent media IDs preserve case, type and same-title variants', () {
    final a = SearchRecentEntry.mediaKey('song', 'AbC');
    final b = SearchRecentEntry.mediaKey('song', 'abc');
    expect(a, isNot(b));
    expect(a, isNot(SearchRecentEntry.mediaKey('video', 'AbC')));
    final entry = SearchRecentEntry(key: a, label: 'Same title');
    final restored = SearchRecentEntry.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonEncode(entry.toJson())) as Map),
    );
    expect(restored.key, a);
    expect(restored.label, 'Same title');
  });

  test('Migrates legacy recents and persists separate same-title media', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'zenify_recent_search_history_v2': ['Old query'],
    });
    final service = SearchDataService.instance;
    await service.initRecents();
    expect(service.recentEntriesNotifier.value.single.isLegacy, isTrue);
    final first = SearchRecentEntry.mediaKey('song', 'original');
    final second = SearchRecentEntry.mediaKey('song', 'alternate');
    await service.addRecent('Same title', entryKey: first);
    await service.addRecent('Same title', entryKey: second);
    expect(service.recentEntriesNotifier.value.map((e) => e.key),
        containsAll([first, second]));
    expect(service.recentsNotifier.value.where((e) => e == 'Same title'), hasLength(1));
    await service.removeRecentEntry(
      service.recentEntriesNotifier.value.firstWhere((e) => e.key == first),
    );
    expect(service.recentEntriesNotifier.value.map((e) => e.key), isNot(contains(first)));
    expect(service.recentEntriesNotifier.value.map((e) => e.key), contains(second));
    await service.clearRecents();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('zenify_recent_search_entries_v3'), '[]');
  });
}
