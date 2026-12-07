import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Full app flow: add mantra, validate, count, complete mala, verify monthly stats',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MantraJapCounterApp());
      await tester.pumpAndSettle();

      expect(find.text('Om Namah Shivaya'), findsOneWidget);
      expect(
        find.widgetWithText(FloatingActionButton, 'Add Mantra'),
        findsOneWidget,
      );

      // Open Add Mantra dialog and verify empty validation
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add Mantra'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter a mantra'), findsOneWidget);

      // Add a new custom mantra with target 2
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mantra'),
        'Radha Radha',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Target count'),
        '2',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      expect(find.text('Radha Radha'), findsOneWidget);

      // Open CounterScreen for Radha Radha
      await tester.tap(find.text('Radha Radha'));
      await tester.pumpAndSettle();

      // Tap +1 twice to complete target 2
      await tester.tap(find.text('+1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+1'));
      await tester.pumpAndSettle();

      // Completion dialog appears -> Start next mala
      expect(find.text('Start next mala'), findsOneWidget);
      await tester.tap(find.text('Start next mala'));
      await tester.pumpAndSettle();

      // Navigate back to Mantras list
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Switch to Monthly Stats tab
      await tester.tap(find.text('Monthly Stats'));
      await tester.pumpAndSettle();

      expect(find.text('Mantra-Wise Breakdown'), findsOneWidget);
      expect(find.text('Radha Radha'), findsAtLeastNWidgets(1));

      await tester.scrollUntilVisible(
        find.text('All Months History'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('All Months History'), findsOneWidget);

      // Scroll back up to Log Past Jap
      await tester.scrollUntilVisible(
        find.text('Log Past Jap'),
        -300,
        scrollable: find.byType(Scrollable).last,
      );

      // Open Log Past Jap dialog and save a session
      await tester.tap(find.text('Log Past Jap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Entry'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Dynamic Custom Mantra dialog: category, variant alias, live match tester & Add & Chant',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MantraJapCounterApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Custom Mantra'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mantra'),
        'Radha Radha',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Radha Naam'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Spoken variant'),
        'Radhe Radhe',
      );
      await tester.tap(find.text('Add Variant'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Radhe Radhe'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Test a sample spoken phrase'),
        'radhe radhe',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('✓ Matches 1×'), findsOneWidget);

      await tester.tap(find.text('Add & Chant'));
      await tester.pumpAndSettle();

      expect(find.text('Chant & Count'), findsOneWidget);
      expect(find.text('Radha Radha'), findsOneWidget);
      expect(find.text('Rapid Mode'), findsOneWidget);

      await tester.tap(find.text('Rapid Mode'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rapid Mode ('), findsOneWidget);
    },
  );

  for (final size in const [
    Size(375, 812), // Mobile
    Size(768, 1024), // Tablet
    Size(1440, 900), // Desktop
  ]) {
    testWidgets(
      'Responsive layout renders without overflow on ${size.width.toInt()}x${size.height.toInt()}',
      (WidgetTester tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MantraJapCounterApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Monthly Stats'));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.brightness_auto));
        await tester.pumpAndSettle();
      },
    );
  }
}
