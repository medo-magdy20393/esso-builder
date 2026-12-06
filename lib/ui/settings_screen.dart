import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/l10n/generated/app_localizations.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/core/settings/settings_provider.dart';
import 'package:esso_builder/data/session/account_session.dart';
import 'package:esso_builder/ui/repo_selection_screen.dart';
import 'package:esso_builder/ui/token_paste_field.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider);
    final notifier = ref.read(localeProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        children: [
          const SessionSection(),
          const Divider(),
          ListTile(
            title: Text(l10n.languageLabel),
            trailing: DropdownButton<Locale>(
              value: locale,
              onChanged: (Locale? newLocale) {
                if (newLocale != null) {
                  notifier.setLocale(newLocale);
                }
              },
              items: [
                DropdownMenuItem(
                  value: const Locale('ar'),
                  child: Text(l10n.languageArabic),
                ),
                DropdownMenuItem(
                  value: const Locale('en'),
                  child: Text(l10n.languageEnglish),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// GitHub session management (T07): sign-in via paste-and-clear token entry,
/// token rotation, sign-out, and navigation to repository selection.
class SessionSection extends ConsumerWidget {
  const SessionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(sessionControllerProvider);
    final controller = ref.read(sessionControllerProvider.notifier);

    Future<void> handleToken(String token, {required bool isUpdate}) async {
      try {
        if (isUpdate) {
          await controller.updateToken(token);
        } else {
          await controller.signIn(token);
        }
      } catch (e) {
        if (context.mounted) {
          // Diagnostic build (2026-12-06): show the REAL failure instead of
          // always blaming authentication — the generic message hid network,
          // storage and server failures behind "sign in again".
          final detail = e is Failure
              ? '${e.runtimeType} [${e.localizationKey}]'
              : '${e.runtimeType}: $e';
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text(l10n.errorGeneric),
              content: SingleChildScrollView(child: Text(detail)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      }
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.signInTitle,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          switch (session) {
            SessionSigningIn() => const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(),
                ),
              ),
            SessionSignedIn(user: final user) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.signedInAs(user.login)),
                  const SizedBox(height: 8),
                  Text(l10n.updateToken,
                      style: Theme.of(context).textTheme.bodySmall),
                  TokenPasteField(
                      onToken: (t) => handleToken(t, isUpdate: true)),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const RepoSelectionScreen()),
                      );
                    },
                    child: Text(l10n.selectRepo),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: controller.logout,
                    child: Text(l10n.signOut),
                  ),
                ],
              ),
            SessionSignedOut() => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.signInHint),
                  const SizedBox(height: 8),
                  TokenPasteField(
                      onToken: (t) => handleToken(t, isUpdate: false)),
                ],
              ),
          },
        ],
      ),
    );
  }
}