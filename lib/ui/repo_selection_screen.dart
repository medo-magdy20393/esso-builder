import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/data/session/account_session.dart';
import 'package:esso_builder/domain/approved_targets_provider.dart';
import 'package:esso_builder/l10n/generated/app_localizations.dart';

/// The repository the user picked from their owned repos. Only repos present
/// in the approved-targets registry can ever be selected (T07).
final selectedRepoProvider = StateProvider<GitHubRepo?>((ref) => null);

final ownedReposProvider = FutureProvider<List<GitHubRepo>>((ref) async {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return const [];
  return client.listOwnedRepos();
});

class RepoSelectionScreen extends ConsumerWidget {
  const RepoSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final repos = ref.watch(ownedReposProvider);
    final registry = ref.watch(approvedTargetsProvider);
    final selected = ref.watch(selectedRepoProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.selectRepoTitle)),
      body: repos.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(l10n.errorNetwork)),
        data: (list) {
          if (list.isEmpty) {
            return Center(child: Text(l10n.noRepos));
          }
          return ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, index) {
              final repo = list[index];
              final approved = registry.findByFullName(repo.fullName) != null;
              return RadioListTile<int>(
                value: repo.id,
                groupValue: selected?.id,
                onChanged: approved
                    ? (_) =>
                        ref.read(selectedRepoProvider.notifier).state = repo
                    : null,
                title: Text(repo.fullName),
                subtitle: Text(approved
                    ? repo.defaultBranch
                    : l10n.repoNotApproved),
              );
            },
          );
        },
      ),
    );
  }
}
