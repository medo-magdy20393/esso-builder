import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/dispatch/dispatch_service.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/data/downloads/staging.dart';
import 'package:esso_builder/data/install/apk_installer.dart';
import 'package:esso_builder/data/verify/output_verifier.dart';
import 'package:esso_builder/data/verify/windows_export.dart';
import 'package:esso_builder/domain/approved_targets.dart';
import 'package:esso_builder/domain/approved_targets_provider.dart';
import 'package:esso_builder/data/runs/run_monitor.dart';
import 'package:esso_builder/data/session/account_session.dart';
import 'package:esso_builder/l10n/generated/app_localizations.dart';

/// Run detail (T09): live status, jobs/steps, failure summary, bounded log
/// tails, waiting-approval banner, and re-run for terminal runs.
class RunDetailScreen extends ConsumerWidget {
  final ApprovedTarget target;
  final int runId;

  const RunDetailScreen({super.key, required this.target, required this.runId});

  RunRef get _ref =>
      (owner: target.owner, repo: target.repoName, runId: runId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final runAsync = ref.watch(runPollProvider(_ref));
    final jobsAsync = ref.watch(runJobsProvider(_ref));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.runDetails)),
      body: runAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(l10n.errorGeneric)),
        data: (run) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _RunHeader(run: run),
            if (run.isWaitingApproval) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.waitingApproval,
                          style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 4),
                      Text(l10n.waitingApprovalBody),
                      const SizedBox(height: 4),
                      SelectableText(run.htmlUrl),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(l10n.jobsTitle,
                style: Theme.of(context).textTheme.titleMedium),
            jobsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text(l10n.errorGeneric),
              data: (jobs) => Column(
                children: [
                  for (final job in jobs)
                    _JobTile(target: target, job: job),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _OutputsSection(target: target, run: run),
            if (run.isTerminal) ...[
              const SizedBox(height: 12),
              _RerunButton(target: target, run: run),
            ],
          ],
        ),
      ),
    );
  }
}

class _RunHeader extends StatelessWidget {
  final WorkflowRun run;
  const _RunHeader({required this.run});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final statusText = switch (run.status) {
      'queued' || 'requested' || 'pending' => l10n.statusQueued,
      'in_progress' => l10n.statusInProgress,
      'waiting' => l10n.statusWaiting,
      'completed' => l10n.statusCompleted,
      _ => run.status,
    };
    final conclusionText = switch (run.conclusion) {
      'success' => l10n.conclusionSuccess,
      'failure' => l10n.conclusionFailure,
      'cancelled' => l10n.conclusionCancelled,
      _ => run.conclusion ?? '',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(run.name ?? 'Run #${run.runNumber}',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('$statusText${conclusionText.isEmpty ? '' : ' — $conclusionText'}'),
            Text('${run.headBranch} @ ${run.headSha.substring(0, run.headSha.length < 7 ? run.headSha.length : 7)}'),
            Text('#${run.runNumber} · attempt ${run.runAttempt} · ${run.actorLogin ?? ''}'),
            SelectableText(run.htmlUrl,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _JobTile extends ConsumerStatefulWidget {
  final ApprovedTarget target;
  final WorkflowJob job;
  const _JobTile({required this.target, required this.job});

  @override
  ConsumerState<_JobTile> createState() => _JobTileState();
}

class _JobTileState extends ConsumerState<_JobTile> {
  bool _loadingLog = false;
  String? _logText;
  bool _logTruncated = false;
  String? _logError;

  Future<void> _loadLog() async {
    final service = ref.read(jobLogServiceProvider);
    if (service == null) return;
    setState(() {
      _loadingLog = true;
      _logError = null;
    });
    try {
      final tail = await service.fetchJobLogTail(
        owner: widget.target.owner,
        repo: widget.target.repoName,
        runId: widget.job.runId,
        jobId: widget.job.id,
      );
      if (!mounted) return;
      setState(() {
        _logText = tail.text;
        _logTruncated = tail.truncated;
      });
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() => _logError = f.localizationKey);
    } finally {
      if (mounted) setState(() => _loadingLog = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final job = widget.job;
    final failedStep = job.firstFailedStep;
    return ExpansionTile(
      title: Text(job.name),
      subtitle: Text(
          '${job.status}${job.conclusion == null ? '' : ' — ${job.conclusion}'}'),
      children: [
        for (final step in job.steps)
          ListTile(
            dense: true,
            leading: Icon(
              step.conclusion == 'failure'
                  ? Icons.error_outline
                  : step.status == 'completed'
                      ? Icons.check_circle_outline
                      : Icons.schedule,
              size: 18,
            ),
            title: Text('${step.number}. ${step.name}'),
            subtitle: step.conclusion == null
                ? null
                : Text(step.conclusion!),
          ),
        if (failedStep != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(l10n.failedStep(failedStep.name),
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton(
                onPressed: _loadingLog ? null : _loadLog,
                child: _loadingLog
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(l10n.viewLog),
              ),
              if (_logError != null) Text(l10n.errorGeneric),
              if (_logText != null) ...[
                if (_logTruncated) Text(l10n.logTruncated),
                Container(
                  constraints: const BoxConstraints(maxHeight: 300),
                  padding: const EdgeInsets.all(8),
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _logText!,
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 11),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Outputs (T10): stage run artifacts and release assets as opaque bytes.
/// Staged files are NOT opened or verified here — that is T11.
class _OutputsSection extends ConsumerStatefulWidget {
  final ApprovedTarget target;
  final WorkflowRun run;
  const _OutputsSection({required this.target, required this.run});

  @override
  ConsumerState<_OutputsSection> createState() => _OutputsSectionState();
}

class _OutputsSectionState extends ConsumerState<_OutputsSection> {
  final Set<int> _busyArtifacts = {};
  final Set<int> _busyAssets = {};
  final Set<String> _busyVerify = {};
  String? _error;

  Future<void> _verify(StagedFile file, List<GitHubRelease>? releases) async {
    final verifier = ref.read(outputVerifierProvider);
    final binding = currentBinding(ref.read(sessionControllerProvider));
    if (verifier == null || binding == null) return;
    setState(() {
      _busyVerify.add(file.localPath);
      _error = null;
    });
    try {
      final VerifiedOutput output;
      if (file.sourceKind == StagingSourceKind.artifact) {
        output = await verifier.verifyArtifact(
          staged: file,
          run: widget.run,
          target: widget.target,
          currentAccountId: binding.accountId,
          currentGeneration: binding.generation,
        );
      } else {
        GitHubRelease? release;
        ReleaseAsset? asset;
        if (releases != null) {
          for (final r in releases) {
            if (r.id == file.releaseId) {
              release = r;
              for (final a in r.assets) {
                if (a.id == file.serverId) asset = a;
              }
            }
          }
        }
        if (release == null || asset == null) {
          throw const ValidationFailure();
        }
        final client = ref.read(activeGitHubClientProvider);
        if (client == null) throw const UnauthenticatedFailure();
        final commit = await client.resolveTagCommit(
          owner: widget.target.owner,
          repo: widget.target.repoName,
          tag: release.tagName,
        );
        output = await verifier.verifyRelease(
          staged: file,
          release: release,
          asset: asset,
          resolvedCommit: commit,
          target: widget.target,
          currentAccountId: binding.accountId,
          currentGeneration: binding.generation,
        );
      }
      ref.read(verifiedOutputsProvider.notifier).add(output);
      await ref.read(stagedFilesProvider.notifier).discard(file);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() => _error = f.localizationKey);
    } finally {
      if (mounted) setState(() => _busyVerify.remove(file.localPath));
    }
  }

  RunRef get _ref => (
        owner: widget.target.owner,
        repo: widget.target.repoName,
        runId: widget.run.id
      );

  bool _sessionValid() {
    final client = ref.read(activeGitHubClientProvider);
    final session = ref.read(sessionControllerProvider);
    if (client == null || session is! SessionSignedIn) return false;
    return client.context.accountId == session.user.id &&
        client.context.sessionGeneration == session.generation;
  }

  Future<void> _stageArtifact(RunArtifact artifact) async {
    final service = ref.read(stagingServiceProvider);
    if (service == null) return;
    setState(() {
      _busyArtifacts.add(artifact.id);
      _error = null;
    });
    try {
      final staged = await service.stageArtifact(
        owner: widget.target.owner,
        repo: widget.target.repoName,
        repoId: widget.target.repoId,
        run: widget.run,
        artifact: artifact,
        sessionValid: _sessionValid,
      );
      ref.read(stagedFilesProvider.notifier).add(staged);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() => _error = f.localizationKey);
    } finally {
      if (mounted) setState(() => _busyArtifacts.remove(artifact.id));
    }
  }

  Future<void> _stageAsset(GitHubRelease release, ReleaseAsset asset) async {
    final service = ref.read(stagingServiceProvider);
    final client = ref.read(activeGitHubClientProvider);
    if (service == null || client == null) return;
    setState(() {
      _busyAssets.add(asset.id);
      _error = null;
    });
    try {
      final commit = await client.resolveTagCommit(
        owner: widget.target.owner,
        repo: widget.target.repoName,
        tag: release.tagName,
      );
      final staged = await service.stageReleaseAsset(
        repoId: widget.target.repoId,
        release: release,
        asset: asset,
        resolvedCommit: commit,
        ref: 'refs/tags/${release.tagName}',
      );
      ref.read(stagedFilesProvider.notifier).add(staged);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() => _error = f.localizationKey);
    } finally {
      if (mounted) setState(() => _busyAssets.remove(asset.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final artifacts = ref.watch(runArtifactsProvider(_ref));
    final releases = ref.watch(repoReleasesProvider(
        (owner: widget.target.owner, repo: widget.target.repoName)));
    final staged = ref
        .watch(stagedFilesProvider)
        .where((f) => f.runId == widget.run.id || f.sourceKind == StagingSourceKind.release)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.outputsTitle,
            style: Theme.of(context).textTheme.titleMedium),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(l10n.errorGeneric),
          ),
        const SizedBox(height: 8),
        Text(l10n.artifactsTitle,
            style: Theme.of(context).textTheme.titleSmall),
        artifacts.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(8),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text(l10n.errorGeneric),
          data: (list) => Column(
            children: [
              for (final artifact in list)
                ListTile(
                  dense: true,
                  title: Text(artifact.name),
                  subtitle: Text(
                      '${(artifact.sizeInBytes / 1024).toStringAsFixed(1)} KB${artifact.expired ? ' · ${l10n.expiredBadge}' : ''}'),
                  trailing: artifact.expired
                      ? null
                      : _busyArtifacts.contains(artifact.id)
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2))
                          : IconButton(
                              icon: const Icon(Icons.download_outlined),
                              tooltip: l10n.stageDownload,
                              onPressed: () => _stageArtifact(artifact),
                            ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(l10n.releasesTitle,
            style: Theme.of(context).textTheme.titleSmall),
        releases.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) => const SizedBox.shrink(),
          data: (list) => Column(
            children: [
              for (final release in list)
                for (final asset in release.assets)
                  ListTile(
                    dense: true,
                    title: Text('${release.tagName} · ${asset.name}'),
                    subtitle: Text(
                        '${(asset.size / 1024).toStringAsFixed(1)} KB'),
                    trailing: _busyAssets.contains(asset.id)
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : IconButton(
                            icon: const Icon(Icons.download_outlined),
                            tooltip: l10n.stageDownload,
                            onPressed: () => _stageAsset(release, asset),
                          ),
                  ),
            ],
          ),
        ),
        if (staged.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final file in staged)
            ListTile(
              dense: true,
              leading: const Icon(Icons.inventory_2_outlined, size: 18),
              title: Text(file.fileName),
              subtitle: Text(l10n.stagedNote),
              trailing: _busyVerify.contains(file.localPath)
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : TextButton(
                      onPressed: () => _verify(file, releases.asData?.value),
                      child: Text(l10n.verify),
                    ),
            ),
        ],
        _VerifiedSection(runId: widget.run.id),
      ],
    );
  }
}

/// Verified outputs (T11): promoted only after every check passed. The
/// install action arrives in T12; Windows outputs can be exported here.
class _VerifiedSection extends ConsumerWidget {
  final int runId;
  const _VerifiedSection({required this.runId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final verified = ref
        .watch(verifiedOutputsProvider)
        .where((o) =>
            o.origin.runId == runId ||
            o.origin.sourceKind == StagingSourceKind.release)
        .toList();
    if (verified.isEmpty) return const SizedBox.shrink();
    final binding = currentBinding(ref.watch(sessionControllerProvider));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(l10n.verifiedTitle,
            style: Theme.of(context).textTheme.titleSmall),
        for (final output in verified)
          ListTile(
            dense: true,
            leading: Icon(
              output.installEligible
                  ? Icons.verified_outlined
                  : Icons.archive_outlined,
              size: 18,
            ),
            title: Text(output.origin.fileName),
            subtitle: Text(output.installEligible
                ? l10n.installEligible
                : l10n.windowsExportNote),
            trailing: exportButtonVisible(output: output, binding: binding)
                ? IconButton(
                    icon: const Icon(Icons.ios_share_outlined),
                    tooltip: l10n.exportZip,
                    onPressed: () async {
                      try {
                        await WindowsExporter().exportViaSaf(
                          sourcePath: output.localPath,
                          fileName: output.origin.fileName,
                        );
                      } on Failure {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l10n.errorGeneric)),
                          );
                        }
                      }
                    },
                  )
                : null,
          ),
        for (final output in verified)
          if (installButtonVisible(
            output: output,
            binding: currentBinding(ref.watch(sessionControllerProvider)),
            registry: ref.watch(approvedTargetsProvider),
          ))
            _InstallButton(output: output),
      ],
    );
  }
}

/// The install action exists ONLY for a verified, install-eligible output
/// bound to the CURRENT session and an androidApk registry target (T12).
bool installButtonVisible({
  required VerifiedOutput output,
  required SessionBinding? binding,
  required ApprovedTargetsRegistry registry,
}) {
  if (!output.installEligible) return false;
  if (binding == null) return false;
  if (output.origin.accountId != binding.accountId ||
      output.origin.sessionGeneration != binding.generation) {
    return false;
  }
  final target = registry.findByRepoId(output.origin.repoId);
  return target != null && target.outputKind == OutputKind.androidApk;
}

/// The export action exists ONLY for an export-eligible output bound to
/// the CURRENT session (same binding rule as install, T12).
bool exportButtonVisible({
  required VerifiedOutput output,
  required SessionBinding? binding,
}) {
  return output.exportEligible &&
      binding != null &&
      output.origin.accountId == binding.accountId &&
      output.origin.sessionGeneration == binding.generation;
}

class _InstallButton extends ConsumerStatefulWidget {
  final VerifiedOutput output;
  const _InstallButton({required this.output});

  @override
  ConsumerState<_InstallButton> createState() => _InstallButtonState();
}

class _InstallButtonState extends ConsumerState<_InstallButton> {
  bool _busy = false;
  bool _needsPermission = false;
  String? _message;

  Future<void> _install() async {
    final l10n = AppLocalizations.of(context);
    final installer = ref.read(apkInstallerProvider);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final allowed = await installer.canRequestInstalls();
      if (!allowed) {
        if (!mounted) return;
        setState(() {
          _needsPermission = true;
          _message = l10n.installPermissionBody;
        });
        return;
      }
      setState(() => _needsPermission = false);
      await for (final outcome
          in installer.install(widget.output.localPath)) {
        if (!mounted) return;
        setState(() {
          _message = switch (outcome) {
            InstallSuccess() => l10n.installSuccess,
            InstallPendingUserAction() => l10n.installWaiting,
            InstallFailureAborted() => l10n.installAborted,
            InstallFailureBlocked() => l10n.installBlocked,
            InstallFailureConflict() => l10n.installConflict,
            InstallFailureIncompatible() => l10n.installIncompatible,
            InstallFailureInvalid() => l10n.installInvalid,
            InstallFailureStorage() => l10n.installStorage,
            _ => l10n.installUnknown,
          };
        });
        if (outcome.isTerminal) break;
      }
    } on Failure {
      if (!mounted) return;
      setState(() => _message = l10n.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final installer = ref.read(apkInstallerProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: _busy ? null : _install,
            icon: const Icon(Icons.install_mobile_outlined),
            label: Text(l10n.install),
          ),
          if (_needsPermission) ...[
            const SizedBox(height: 4),
            Text(l10n.installPermissionTitle),
            TextButton(
              onPressed: () => installer.openInstallSettings(),
              child: Text(l10n.openSettings),
            ),
            TextButton(
              onPressed: _busy ? null : _install,
              child: Text(l10n.retryInstall),
            ),
          ],
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_message!),
            ),
        ],
      ),
    );
  }
}

class _RerunButton extends ConsumerStatefulWidget {
  final ApprovedTarget target;
  final WorkflowRun run;
  const _RerunButton({required this.target, required this.run});

  @override
  ConsumerState<_RerunButton> createState() => _RerunButtonState();
}

class _RerunButtonState extends ConsumerState<_RerunButton> {
  bool _busy = false;
  String? _message;

  Future<void> _rerun() async {
    final service = ref.read(dispatchServiceProvider);
    if (service == null) return;
    setState(() => _busy = true);
    try {
      await service.rerun(widget.target, widget.run.id);
      if (!mounted) return;
      setState(
          () => _message = AppLocalizations.of(context).rerunStarted);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() => _message = f.localizationKey);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          onPressed: _busy ? null : _rerun,
          child: Text(l10n.rerun),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_message == 'errorForbiddenMissingActionsWrite'
                ? l10n.errorForbiddenMissingActionsWrite
                : _message!),
          ),
      ],
    );
  }
}
