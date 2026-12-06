import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/app.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

void main() {
  testWidgets('Mobile flow: splash reveals Journal Homepage and Yearly Calendar',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: const TradingJournalApp(),
      ),
    );

    // Splash renders centered Trading Journal title.
    expect(find.text(AppConstants.productName), findsOneWidget);

    // Advance past splash animation (~1.7s).
    await tester.pump(const Duration(milliseconds: 1850));
    await tester.pump(const Duration(milliseconds: 250));

    // Mobile Journal Homepage is visible with Write Today's Journal CTA & bottom nav.
    expect(find.text("Write Today's Journal"), findsOneWidget);
    expect(find.text('Recent Journal Entries'), findsOneWidget);
    expect(find.text('Journal'), findsOneWidget);
    expect(find.text('Calendar'), findsOneWidget);

    // Navigate to Mobile Calendar tab -> opens Yearly Calendar (12 months).
    await tester.tap(find.text('Calendar'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('January'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -800));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('December'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets(
      'Desktop/Web layout: Monthly Dashboard, Editor Save, Entries, Tags & Insights',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: const TradingJournalApp(),
      ),
    );

    await tester.pump(const Duration(milliseconds: 1850));
    await tester.pump(const Duration(milliseconds: 300));

    // Website desktop sidebar + Monthly Calendar Dashboard.
    expect(find.text('Entries'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('Tags'), findsOneWidget);
    expect(find.text('Insights'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Recent Entries'), findsOneWidget);

    // Open Today's Journal Editor.
    await tester.tap(find.text("Write Today's Journal").first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Insert Screenshot'), findsOneWidget);
    expect(find.text('Sections'), findsOneWidget);
    expect(find.text('Save Entry'), findsOneWidget);

    // Enter a title and save entry.
    await tester.enterText(
      find.widgetWithText(TextField, 'Entry title (optional)…'),
      'London Session Reflection',
    );
    await tester.tap(find.text('Save Entry'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // Navigate back to Calendar Dashboard and confirm entry shows in Recent Entries.
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('London Session Reflection'), findsWidgets);

    // Navigate to Tags screen and create a custom tag.
    await tester.tap(find.text('Tags'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Patience');
    await tester.tap(find.text('Create Tag'));
    await tester.pumpAndSettle();
    expect(find.text('Patience'), findsOneWidget);

    // Navigate to Insights screen.
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    expect(find.text('Writing Insights'), findsOneWidget);
    expect(find.text('Total Entries'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });
}
