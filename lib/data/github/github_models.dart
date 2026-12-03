class GitHubUser {
  final int id;
  final String login;
  final String? avatarUrl;

  const GitHubUser({
    required this.id,
    required this.login,
    this.avatarUrl,
  });

  factory GitHubUser.fromJson(Map<String, dynamic> json) {
    return GitHubUser(
      id: json['id'] as int,
      login: json['login'] as String,
      avatarUrl: json['avatar_url'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'login': login,
      'avatar_url': avatarUrl,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GitHubUser &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          login == other.login &&
          avatarUrl == other.avatarUrl;

  @override
  int get hashCode => Object.hash(id, login, avatarUrl);
}

/// Result of a workflow dispatch call. With API version 2026-03-10 GitHub
/// returns 201 + the created run id; older/empty 204 responses leave the
/// outcome unknown and the caller must reconcile by listing runs (T08).
class WorkflowDispatchResult {
  final int? workflowRunId;
  final bool outcomeUnknown;

  const WorkflowDispatchResult({this.workflowRunId, required this.outcomeUnknown});
}

/// A workflow run (subset used by T08 dispatch reconciliation and T09
/// monitoring). Immutable; lists are re-fetched rather than mutated.
class WorkflowRun {
  final int id;
  final String? name;
  final int workflowId;
  final String status; // queued | in_progress | completed | waiting | requested | pending
  final String? conclusion; // success | failure | cancelled | skipped | timed_out | action_required | ...
  final String headSha;
  final String headBranch;
  final int runNumber;
  final int runAttempt;
  final String event;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String htmlUrl;
  final String? actorLogin;

  const WorkflowRun({
    required this.id,
    required this.name,
    required this.workflowId,
    required this.status,
    required this.conclusion,
    required this.headSha,
    required this.headBranch,
    required this.runNumber,
    required this.runAttempt,
    required this.event,
    required this.createdAt,
    required this.updatedAt,
    required this.htmlUrl,
    required this.actorLogin,
  });

  factory WorkflowRun.fromJson(Map<String, dynamic> json) {
    return WorkflowRun(
      id: json['id'] as int,
      name: json['name'] as String?,
      workflowId: json['workflow_id'] as int,
      status: json['status'] as String,
      conclusion: json['conclusion'] as String?,
      headSha: json['head_sha'] as String,
      headBranch: json['head_branch'] as String? ?? '',
      runNumber: json['run_number'] as int,
      runAttempt: json['run_attempt'] as int? ?? 1,
      event: json['event'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      htmlUrl: json['html_url'] as String,
      actorLogin: (json['actor'] as Map<String, dynamic>?)?['login'] as String?,
    );
  }

  bool get isWaitingApproval => status == 'waiting' || conclusion == 'action_required';
  bool get isTerminal => status == 'completed';
}

class JobStep {
  final String name;
  final String status;
  final String? conclusion;
  final int number;
  final DateTime? startedAt;
  final DateTime? completedAt;

  const JobStep({
    required this.name,
    required this.status,
    required this.conclusion,
    required this.number,
    required this.startedAt,
    required this.completedAt,
  });

  factory JobStep.fromJson(Map<String, dynamic> json) {
    return JobStep(
      name: json['name'] as String,
      status: json['status'] as String,
      conclusion: json['conclusion'] as String?,
      number: json['number'] as int,
      startedAt: json['started_at'] == null
          ? null
          : DateTime.parse(json['started_at'] as String),
      completedAt: json['completed_at'] == null
          ? null
          : DateTime.parse(json['completed_at'] as String),
    );
  }
}

class WorkflowJob {
  final int id;
  final int runId;
  final String name;
  final String status;
  final String? conclusion;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String htmlUrl;
  final List<JobStep> steps;

  const WorkflowJob({
    required this.id,
    required this.runId,
    required this.name,
    required this.status,
    required this.conclusion,
    required this.startedAt,
    required this.completedAt,
    required this.htmlUrl,
    required this.steps,
  });

  factory WorkflowJob.fromJson(Map<String, dynamic> json) {
    return WorkflowJob(
      id: json['id'] as int,
      runId: json['run_id'] as int,
      name: json['name'] as String,
      status: json['status'] as String,
      conclusion: json['conclusion'] as String?,
      startedAt: json['started_at'] == null
          ? null
          : DateTime.parse(json['started_at'] as String),
      completedAt: json['completed_at'] == null
          ? null
          : DateTime.parse(json['completed_at'] as String),
      htmlUrl: json['html_url'] as String,
      steps: ((json['steps'] as List<dynamic>?) ?? const [])
          .map((s) => JobStep.fromJson(s as Map<String, dynamic>))
          .toList(),
    );
  }

  JobStep? get firstFailedStep {
    for (final step in steps) {
      if (step.conclusion == 'failure') return step;
    }
    return null;
  }
}

class RunArtifact {
  final int id;
  final String name;
  final int sizeInBytes;
  final bool expired;
  final String? digest;
  final DateTime createdAt;

  const RunArtifact({
    required this.id,
    required this.name,
    required this.sizeInBytes,
    required this.expired,
    required this.digest,
    required this.createdAt,
  });

  factory RunArtifact.fromJson(Map<String, dynamic> json) {
    return RunArtifact(
      id: json['id'] as int,
      name: json['name'] as String,
      sizeInBytes: json['size_in_bytes'] as int,
      expired: json['expired'] as bool? ?? false,
      digest: json['digest'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

class ReleaseAsset {
  final int id;
  final String name;
  final int size;
  final String? digest;
  final String browserDownloadUrl;

  const ReleaseAsset({
    required this.id,
    required this.name,
    required this.size,
    required this.digest,
    required this.browserDownloadUrl,
  });

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    return ReleaseAsset(
      id: json['id'] as int,
      name: json['name'] as String,
      size: json['size'] as int,
      digest: json['digest'] as String?,
      browserDownloadUrl: json['browser_download_url'] as String,
    );
  }
}

class GitHubRelease {
  final int id;
  final String tagName;
  final String name;
  final bool draft;
  final bool prerelease;
  final List<ReleaseAsset> assets;

  const GitHubRelease({
    required this.id,
    required this.tagName,
    required this.name,
    required this.draft,
    required this.prerelease,
    required this.assets,
  });

  factory GitHubRelease.fromJson(Map<String, dynamic> json) {
    return GitHubRelease(
      id: json['id'] as int,
      tagName: json['tag_name'] as String,
      name: json['name'] as String? ?? '',
      draft: json['draft'] as bool? ?? false,
      prerelease: json['prerelease'] as bool? ?? false,
      assets: ((json['assets'] as List<dynamic>?) ?? const [])
          .map((a) => ReleaseAsset.fromJson(a as Map<String, dynamic>))
          .toList(),
    );
  }
}

class GitHubRepo {
  final int id;
  final String name;
  final String ownerLogin;
  final String fullName;
  final String defaultBranch;
  final bool isPrivate;
  final bool? permissionsPush;

  const GitHubRepo({
    required this.id,
    required this.name,
    required this.ownerLogin,
    required this.fullName,
    required this.defaultBranch,
    required this.isPrivate,
    this.permissionsPush,
  });

  factory GitHubRepo.fromJson(Map<String, dynamic> json) {
    final owner = json['owner'] as Map<String, dynamic>?;
    final permissions = json['permissions'] as Map<String, dynamic>?;

    return GitHubRepo(
      id: json['id'] as int,
      name: json['name'] as String,
      ownerLogin: owner?['login'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      defaultBranch: json['default_branch'] as String? ?? 'main',
      isPrivate: json['private'] as bool? ?? false,
      permissionsPush: permissions?['push'] as bool?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'owner': {'login': ownerLogin},
      'full_name': fullName,
      'default_branch': defaultBranch,
      'private': isPrivate,
      if (permissionsPush != null) 'permissions': {'push': permissionsPush},
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GitHubRepo &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          ownerLogin == other.ownerLogin &&
          fullName == other.fullName &&
          defaultBranch == other.defaultBranch &&
          isPrivate == other.isPrivate &&
          permissionsPush == other.permissionsPush;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        ownerLogin,
        fullName,
        defaultBranch,
        isPrivate,
        permissionsPush,
      );
}