import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/github_models.dart';
// RunArtifact / GitHubRelease live in github_models.dart (T10).
import 'package:esso_builder/data/runs/job_log_service.dart';
import 'package:esso_builder/data/session/account_session.dart';

typedef RunRef = ({String owner, String repo, int runId});

final jobLogServiceProvider = Provider<JobLogService?>((ref) {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return null;
  return JobLogService(client: client);
});

/// Polls a run until it reaches a terminal state (T09): every 8 s while
/// active, every 25 s while queued/waiting. The stream completes on the
/// terminal snapshot.
Stream<WorkflowRun> pollRun(
  GitHubClient client,
  RunRef ref, {
  Future<void> Function(Duration)? delay,
}) async* {
  final wait = delay ?? Future.delayed;
  while (true) {
    final run = await client.getWorkflowRun(
        owner: ref.owner, repo: ref.repo, runId: ref.runId);
    yield run;
    if (run.isTerminal) return;
    final interval = (run.status == 'queued' ||
            run.status == 'waiting' ||
            run.status == 'requested' ||
            run.status == 'pending')
        ? const Duration(seconds: 25)
        : const Duration(seconds: 8);
    await wait(interval);
  }
}

final runPollProvider =
    StreamProvider.autoDispose.family<WorkflowRun, RunRef>((ref, runRef) {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return const Stream.empty();
  return pollRun(client, runRef);
});

final runJobsProvider =
    FutureProvider.family<List<WorkflowJob>, RunRef>((ref, runRef) async {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return const [];
  return client.listRunJobs(
      owner: runRef.owner, repo: runRef.repo, runId: runRef.runId);
});

final runArtifactsProvider =
    FutureProvider.family<List<RunArtifact>, RunRef>((ref, runRef) async {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return const [];
  return client.listRunArtifacts(
      owner: runRef.owner, repo: runRef.repo, runId: runRef.runId);
});

typedef RepoRef = ({String owner, String repo});

final repoReleasesProvider =
    FutureProvider.family<List<GitHubRelease>, RepoRef>((ref, repoRef) async {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return const [];
  return client.listReleases(owner: repoRef.owner, repo: repoRef.repo);
});
