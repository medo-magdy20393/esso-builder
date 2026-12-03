import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esso_builder/main.dart';
import 'package:esso_builder/core/settings/settings_provider.dart';
import 'package:esso_builder/core/storage/secret_store.dart';

void main() {
  group('EssoBuilderApp widget test', () {
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    testWidgets('renders in Arabic (RTL) with Arabic title by default', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            secretStoreProvider.overrideWithValue(InMemorySecretStore()),
          ],
          child: const EssoBuilderApp(),
        ),
      );

      await tester.pumpAndSettle();

      final appTitle = find.text('إيسو بيلدر');
      expect(appTitle, findsOneWidget);

      final directionality = tester.widget<Directionality>(find.byType(Directionality));
      expect(directionality.textDirection, TextDirection.rtl);
    });

    testWidgets('switches to English (LTR) with English title', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            secretStoreProvider.overrideWithValue(InMemorySecretStore()),
          ],
          child: const EssoBuilderApp(),
        ),
      );

      await tester.pumpAndSettle();

      final settingsButton = find.text('الإعدادات');
      expect(settingsButton, findsOneWidget);
      await tester.tap(settingsButton);
      await tester.pumpAndSettle();

      final languageDropdown = find.byType(DropdownButton<Locale>);
      expect(languageDropdown, findsOneWidget);
      await tester.tap(languageDropdown);
      await tester.pumpAndSettle();

      final englishOption = find.text('English').last;
      expect(englishOption, findsOneWidget);
      await tester.tap(englishOption);
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      final appTitle = find.text('Esso Builder');
      expect(appTitle, findsOneWidget);

      final directionality = tester.widget<Directionality>(find.byType(Directionality));
      expect(directionality.textDirection, TextDirection.ltr);
    });
  });
}