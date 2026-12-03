import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:esso_builder/core/storage/secret_store.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden in main.dart');
});

final localeProvider = StateNotifierProvider<LocaleNotifier, Locale>((ref) {
  return LocaleNotifier(ref.read(sharedPreferencesProvider));
});

final secretStoreProvider = Provider<SecretStore>((ref) {
  return FlutterSecureStorageSecretStore();
});

class LocaleNotifier extends StateNotifier<Locale> {
  static const String _languageCodeKey = 'language_code';
  final SharedPreferences _prefs;

  LocaleNotifier(this._prefs) : super(_loadLocale(_prefs));

  static Locale _loadLocale(SharedPreferences prefs) {
    final code = prefs.getString(_languageCodeKey);
    return code != null ? Locale(code) : const Locale('ar');
  }

  Future<void> setLocale(Locale locale) async {
    state = locale;
    await _prefs.setString(_languageCodeKey, locale.languageCode);
  }
}