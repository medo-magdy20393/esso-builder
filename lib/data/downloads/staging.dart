import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/data/github/host_allowlist.dart';
import 'package:esso_builder/data/github/streaming_downloader.dart';
import 'package:esso_builder/data/session/account_session.dart';

class DownloadCancelledFailure extends Failure {
  const DownloadCancelledFailure();
  @override
  String get localizationKey => 'downloadCancelled';
}

enum StagingSourceKind { artifact, release }

/// A downloaded-but-UNVERIFIED output (T10). Staging moves bytes only: the
/// file is never extracted, listed, or inspected here — verification is T11.
class StagedFile {
  final StagingSourceKind sourceKind;
  final int serverId; // artifactId or release assetId
  final String? digest;
  final int accountId;
  final int sessionGeneration;
  final int repoId;
  final int? runId;
  final int? runAttempt;
  final String commit;
  final String ref;
  final String? releaseTag;
  final int? releaseId;
  final String fileName;
  final int sizeBytes;
  final String localPath;

  const StagedFile({
    required this.sourceKind,
    required this.serverId,
    required this.digest,
    required this.accountId,
    required this.sessionGeneration,
    required this.repoId,
    required this.runId,
    required this.runAttempt,
    required this.commit,
    required this.ref,
    required this.releaseTag,
    required this.releaseId,
    required this.fileName,
    required this.sizeBytes,
    required this.localPath,
  });
}

final stagingBaseDirProvider = Provider<Directory>((ref) {
  return Directory('${Directory.systemTemp.path}/esso_builder_staging');
});

final streamingDownloaderProvider = Provider<StreamingDownloader>((ref) {
  return StreamingDownloader(allowlist: HostAllowlist.defaultAllowlist());
});

final stagingServiceProvider = Provider<StagingService?>((ref) {
  final client = ref.watch(activeGitHubClientProvider);
  if (client == null) return null;
  return StagingService(
    client: client,
    downloader: ref.watch(streamingDownloaderProvider),
    baseDir: ref.watch(stagingBaseDirProvider),
  );
});

class StagedFilesNotifier extends StateNotifier<List<StagedFile>> {
  final StagingService service;
  StagedFilesNotifier(this.service) : super(const []);

  void add(StagedFile file) => state = [...state, file];

  Future<void> discard(StagedFile file) async {
    await service.discard(file);
    state = state.where((f) => f.localPath != file.localPath).toList();
  }

  Future<void> discardSession(int accountId, int generation) async {
    final doomed = state
        .where((f) =>
            f.accountId == accountId && f.sessionGeneration == generation)
        .toList();
    for (final file in doomed) {
      await service.discard(file);
    }
    state = state
        .where((f) =>
            !(f.accountId == accountId && f.sessionGeneration == generation))
        .toList();
  }
}

final stagedFilesProvider =
    StateNotifierProvider<StagedFilesNotifier, List<StagedFile>>((ref) {
  final service = ref.watch(stagingServiceProvider);
  // If there is no session there can be no staging; the notifier is only
  // meaningfully used while signed in.
  final notifier = StagedFilesNotifier(
      service ?? _unavailableService(ref));
  ref.listen<SessionState>(sessionControllerProvider, (previous, next) {
    final prev = previous is SessionSignedIn
        ? (previous.user.id, previous.generation)
        : null;
    final now = next is SessionSignedIn
        ? (next.user.id, next.generation)
        : null;
    if (prev != null && prev != now) {
      notifier.discardSession(prev.$1, prev.$2);
    }
  });
  return notifier;
});

StagingService _unavailableService(Ref ref) {
  return StagingService(
    client: GitHubClient(
      tokenResolver: (_) async => null,
      context: const GitHubTokenContext(accountId: 0, sessionGeneration: 0),
    ),
    downloader: StreamingDownloader(
        allowlist: HostAllowlist.defaultAllowlist()),
    baseDir: Directory.systemTemp,
  );
}

class StagingService {
  static const int defaultMaxBytes = 300 * 1024 * 1024;

  final GitHubClient client;
  final StreamingDownloader downloader;
  final Directory baseDir;

  StagingService({
    required this.client,
    required this.downloader,
    required this.baseDir,
  });

  static String sanitizeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return cleaned.isEmpty ? 'download' : cleaned;
  }

  Directory _scopeDir({
    required int accountId,
    required int generation,
    required int repoId,
    required int runId,
  }) {
    return Directory(
        '${baseDir.path}/$accountId/$generation/$repoId/$runId');
  }

  Future<StagedFile> stageArtifact({
    required String owner,
    required String repo,
    required int repoId,
    required WorkflowRun run,
    required RunArtifact artifact,
    required bool Function() sessionValid,
    bool Function()? shouldCancel,
    void Function(DownloadProgress)? onProgress,
    int maxBytes = defaultMaxBytes,
  }) async {
    if (artifact.expired) throw const ValidationFailure();
    final binding = client.context;
    final dir = _scopeDir(
      accountId: binding.accountId,
      generation: binding.sessionGeneration,
      repoId: repoId,
      runId: run.id,
    );
    await dir.create(recursive: true);
    final fileName =
        'artifact_${artifact.id}_${sanitizeFileName(artifact.name)}.zip';
    final file = File('${dir.path}/$fileName');

    var refreshed = false;
    while (true) {
      final Uri redirect;
      try {
        redirect = await client.getArtifactZipRedirect(
            owner: owner, repo: repo, artifactId: artifact.id);
      } on Failure catch (f) {
        final isExpiredUrl =
            f is NotFoundFailure || (f is ServerFailure && f.statusCode == 410);
        if (isExpiredUrl && !refreshed && sessionValid()) {
          refreshed = true;
          continue;
        }
        rethrow;
      }
      await _downloadChecked(redirect, file,
          maxBytes: maxBytes,
          shouldCancel: shouldCancel,
          onProgress: onProgress);
      break;
    }

    final actualSize = await file.length();
    if (actualSize != artifact.sizeInBytes) {
      await _deleteQuietly(file);
      throw const ValidationFailure();
    }
    return StagedFile(
      sourceKind: StagingSourceKind.artifact,
      serverId: artifact.id,
      digest: artifact.digest,
      accountId: binding.accountId,
      sessionGeneration: binding.sessionGeneration,
      repoId: repoId,
      runId: run.id,
      runAttempt: run.runAttempt,
      commit: run.headSha,
      ref: run.headBranch,
      releaseTag: null,
      releaseId: null,
      fileName: fileName,
      sizeBytes: actualSize,
      localPath: file.path,
    );
  }

  Future<StagedFile> stageReleaseAsset({
    required int repoId,
    required GitHubRelease release,
    required ReleaseAsset asset,
    required String resolvedCommit,
    required String ref,
    bool Function()? shouldCancel,
    void Function(DownloadProgress)? onProgress,
    int maxBytes = defaultMaxBytes,
  }) async {
    final binding = client.context;
    final dir = Directory(
        '${baseDir.path}/${binding.accountId}/${binding.sessionGeneration}/$repoId/release_${release.id}');
    await dir.create(recursive: true);
    final fileName =
        'asset_${asset.id}_${sanitizeFileName(asset.name)}';
    final file = File('${dir.path}/$fileName');
    await _downloadChecked(Uri.parse(asset.browserDownloadUrl), file,
        maxBytes: maxBytes,
        shouldCancel: shouldCancel,
        onProgress: onProgress);
    final actualSize = await file.length();
    if (actualSize != asset.size) {
      await _deleteQuietly(file);
      throw const ValidationFailure();
    }
    return StagedFile(
      sourceKind: StagingSourceKind.release,
      serverId: asset.id,
      digest: asset.digest,
      accountId: binding.accountId,
      sessionGeneration: binding.sessionGeneration,
      repoId: repoId,
      runId: null,
      runAttempt: null,
      commit: resolvedCommit,
      ref: ref,
      releaseTag: release.tagName,
      releaseId: release.id,
      fileName: fileName,
      sizeBytes: actualSize,
      localPath: file.path,
    );
  }

  Future<void> _downloadChecked(
    Uri start,
    File file, {
    required int maxBytes,
    bool Function()? shouldCancel,
    void Function(DownloadProgress)? onProgress,
  }) async {
    try {
      await for (final progress
          in downloader.download(start, file, maxBytes: maxBytes)) {
        onProgress?.call(progress);
        if (shouldCancel != null && shouldCancel()) {
          await _deleteQuietly(file);
          throw const DownloadCancelledFailure();
        }
      }
    } on Failure {
      await _deleteQuietly(file);
      rethrow;
    }
  }

  Future<void> discard(StagedFile file) async {
    await _deleteQuietly(File(file.localPath));
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
