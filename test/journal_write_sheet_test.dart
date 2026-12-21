import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/couple_journal.dart';

void main() {
  testWidgets('landscape Write sheet scrolls to its last type', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(780, 360);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => createJournalEntry(context),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    final last = find.byIcon(journalIcon(journalWritableTypes.last));
    expect(last, findsWidgets);
    await tester.scrollUntilVisible(
      last.first,
      80,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.getRect(last.first).bottom, lessThanOrEqualTo(360));
  });
}
