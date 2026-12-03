import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/session/account_session.dart';
import 'package:esso_builder/domain/approved_targets.dart';

/// Dispatch outcome (T08). [DispatchUnknown] is a first-class state: the
/// request may or may not have created a run, and the app must NEVER blindly
/// re-dispatch — it reconciles by listing runs first.
sealed class DispatchOutcome {
  const DispatchOutcome();
}

class DispatchKnown extends DispatchOutcome {
  final int runId;
  const DispatchKnown(this.runId);
}

class DispatchUnknown extends DispatchOutcome {
  final String owner;
  final String repo;
  final int workflowIdHint; // 0 when unknown; matching is by time+branch+event
  final DateTime notBefore;
  final String branch;
  const DispatchUnknown({
    required this.owner,
    required this.repo,
    required this.workflowIdHint,
    required this.notBefore,
    required this.branch,
  });
}

final dispatchServiceProvider = Provider<DispatchService?>((ref) {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return null;
  return DispatchService(client: client);
});

class DispatchService {
  final GitHubClient client;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;

  DispatchService({
    required this.client,
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
  })  : _now = now ?? DateTime.now,
        _delay = delay ?? Future.delayed;

  Future<DispatchOutcome> dispatch({
    required ApprovedTarget target,
    required bool publishRelease,
  }) async {
    if (publishRelease && !target.supportsPublishRelease) {
      throw const ValidationFailure();
    }
    // Clock-skew allowance: runs created slightly before our timestamp still
    // count as reconciliation candidates.
    final notBefore = _now().toUtc().subtract(const Duration(seconds: 30));
    try {
      final result = await client.dispatchWorkflow(
        owner: target.owner,
        repo: target.repoName,
        workflowPath: target.workflowPath,
        ref: target.approvedRef,
        inputs: {'publish_release': publishRelease},
      );
      if (!result.outcomeUnknown && result.workflowRunId != null) {
        return DispatchKnown(result.workflowRunId!);
      }
      return await _reconcile(target, notBefore);
    } on ForbiddenFailure {
      rethrow; // Actionable (permissions) — the UI shows the guidance.
    } on NotFoundFailure {
      rethrow;
    } on ValidationFailure {
      rethrow;
    } on UnauthenticatedFailure {
      rethrow;
    } on Failure {
      // Transport/server ambiguity: the POST may have landed. Do NOT retry.
      return DispatchUnknown(
        owner: target.owner,
        repo: target.repoName,
        workflowIdHint: 0,
        notBefore: notBefore,
        branch: target.approvedRef,
      );
    }
  }

  /// Bounded reconciliation: poll the run list for up to ~60 s looking for a
  /// workflow_dispatch run on the approved branch created at/after
  /// [notBefore]. Returns known when found, unknown otherwise.
  Future<DispatchOutcome> _reconcile(
      ApprovedTarget target, DateTime notBefore) async {
    final unknown = DispatchUnknown(
      owner: target.owner,
      repo: target.repoName,
      workflowIdHint: 0,
      notBefore: notBefore,
      branch: target.approvedRef,
    );
    for (var attempt = 0; attempt < 12; attempt++) {
      final found = await reconcileOnce(unknown);
      if (found != null) return DispatchKnown(found);
      await _delay(const Duration(seconds: 5));
    }
    return unknown;
  }

  /// One reconciliation probe. Safe to call repeatedly from the UI.
  Future<int?> reconcileOnce(DispatchUnknown unknown) async {
    final runs = await client.listWorkflowRuns(
      owner: unknown.owner,
      repo: unknown.repo,
      branch: unknown.branch,
      event: 'workflow_dispatch',
      createdAfter: '>=${unknown.notBefore.toIso8601String()}',
    );
    for (final run in runs) {
      if (!run.createdAt.isBefore(unknown.notBefore)) return run.id;
    }
    return null;
  }

  Future<void> rerun(ApprovedTarget target, int runId) {
    return client.rerunWorkflow(
        owner: target.owner, repo: target.repoName, runId: runId);
  }
}
