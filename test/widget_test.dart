import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mantra_jap_counter/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('HomeScreen seeds default mantras and renders Add Mantra FAB', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const MantraJapCounterApp());
    await tester.pumpAndSettle();

    expect(find.text('Om Namah Shivaya'), findsOneWidget);
    expect(
      find.widgetWithText(FloatingActionButton, 'Add Mantra'),
      findsOneWidget,
    );
  });
}
