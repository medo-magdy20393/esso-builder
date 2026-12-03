import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esso_builder/l10n/generated/app_localizations.dart';
import 'package:esso_builder/ui/home_screen.dart';
import 'package:esso_builder/core/settings/settings_provider.dart';
import 'package:esso_builder/data/session/account_session.dart';

class EssoBuilderApp extends ConsumerStatefulWidget {
  const EssoBuilderApp({super.key});

  @override
  ConsumerState<EssoBuilderApp> createState() => _EssoBuilderAppState();
}

class _EssoBuilderAppState extends ConsumerState<EssoBuilderApp> {
  @override
  void initState() {
    super.initState();
    // Cold start: validate any stored token before trusting it (T07).
    ref.read(sessionControllerProvider.notifier).restore();
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    return MaterialApp(
      title: 'Esso Builder',
      locale: locale,
      supportedLocales: const [
        Locale('ar'),
        Locale('en'),
      ],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const HomeScreen(),
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const EssoBuilderApp(),
    ),
  );
}