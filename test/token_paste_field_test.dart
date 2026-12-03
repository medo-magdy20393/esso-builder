import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/ui/token_paste_field.dart';

import 'widget_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? clipboardContent;
  var clipboardWrites = <String>[];

  setUp(() {
    clipboardContent = null;
    clipboardWrites = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': clipboardContent};
      }
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map;
        clipboardWrites.add(args['text'] as String);
        clipboardContent = args['text'] as String;
        return null;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('paste submits the token and clears the clipboard',
      (tester) async {
    clipboardContent = 'ghp_secretvalue';
    String? received;
    await tester.pumpWidget(harness(TokenPasteField(
      onToken: (t) => received = t,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paste'));
    await tester.pumpAndSettle();

    expect(received, 'ghp_secretvalue');
    expect(clipboardWrites, contains(''));
    // The token never entered the text field.
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
  });

  testWidgets('empty clipboard shows a hint and submits nothing',
      (tester) async {
    clipboardContent = '';
    var calls = 0;
    await tester.pumpWidget(harness(TokenPasteField(onToken: (_) => calls++)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paste'));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(find.textContaining('Clipboard is empty'), findsOneWidget);
  });

  testWidgets('manual entry submits via the Use button and clears the field',
      (tester) async {
    String? received;
    await tester.pumpWidget(harness(TokenPasteField(
      onToken: (t) => received = t,
    )));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '  manual-token  ');
    await tester.pumpAndSettle();
    expect(find.text('Use token'), findsOneWidget);

    await tester.tap(find.text('Use token'));
    await tester.pumpAndSettle();

    expect(received, 'manual-token');
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
  });
}
