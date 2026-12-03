import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/l10n/generated/app_localizations.dart';
import 'package:esso_builder/data/session/account_session.dart';
import 'package:esso_builder/domain/approved_targets_provider.dart';
import 'package:esso_builder/ui/dispatch_panel.dart';
import 'package:esso_builder/ui/repo_selection_screen.dart';
import 'package:esso_builder/ui/settings_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final session = ref.watch(sessionControllerProvider);
    final selectedRepo = ref.watch(selectedRepoProvider);
    final registry = ref.watch(approvedTargetsProvider);
    final target = selectedRepo == null
        ? null
        : registry.findByFullName(selectedRepo.fullName);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.appTitle)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(l10n.homePlaceholder),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const SettingsScreen()),
                    );
                  },
                  child: Text(l10n.settingsTitle),
                ),
              ],
            ),
          ),
          if (session is SessionSignedIn &&
              selectedRepo != null &&
              target != null)
            DispatchPanel(target: target, repo: selectedRepo),
        ],
      ),
    );
  }
}