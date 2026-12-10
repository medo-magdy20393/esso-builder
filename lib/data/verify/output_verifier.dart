import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/downloads/staging.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/data/session/account_session.dart';
import 'package:esso_builder/data/verify/apk_verifier_bridge.dart';
import 'package:esso_builder/data/verify/build_info.dart';
import 'package:esso_builder/domain/approved_targets.dart';

class VerifiedOutput {
  final StagedFile origin;
  final String localPath;
  final BuildInfo manifest;
  final String sha256;
  final int sizeBytes;
  final bool installEligible;
  final bool exportEligible;

  const VerifiedOutput({
    required this.origin,
    required this.localPath,
    required this.manifest,
    required this.sha256,
    required this.sizeBytes,
    required this.installEligible,
    required this.exportEligible,
  });
}

final apkVerifierBridgeProvider = Provider<ApkVerifierBridge>((ref) {
  return MethodChannelApkVerifierBridge();
});

final outputVerifierProvider = Provider<OutputVerifier?>((ref) {
  final staging = ref.watch(stagingServiceProvider);
  if (staging == null) return null;
  return OutputVerifier(
    baseDir: ref.watch(stagingBaseDirProvider),
    bridge: ref.watch(apkVerifierBridgeProvider),
  );
});

class VerifiedOutputsNotifier extends StateNotifier<List<VerifiedOutput>> {
  VerifiedOutputsNotifier() : super(const []);
  void add(VerifiedOutput output) => state = [...state, output];
  void remove(VerifiedOutput output) =>
      state = state.where((o) => o.localPath != output.localPath).toList();

  /// Drops every verified output and best-effort deletes its promoted
  /// file. Verified outputs are bound to the session that produced them;
  /// when that session ends or changes they must not survive into the
  /// next one (mirrors StagedFilesNotifier.discardSession).
  Future<void> clearAndDeleteFiles() async {
    final doomed = state;
    state = const [];
    for (final output in doomed) {
      try {
        final file = File(output.localPath);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}

final verifiedOutputsProvider =
    StateNotifierProvider<VerifiedOutputsNotifier, List<VerifiedOutput>>((ref) {
  final notifier = VerifiedOutputsNotifier();
  ref.listen<SessionState>(sessionControllerProvider, (previous, next) {
    final prev = previous is SessionSignedIn
        ? (previous.user.id, previous.generation)
        : null;
    final now = next is SessionSignedIn
        ? (next.user.id, next.generation)
        : null;
    if (prev != null && prev != now) {
      notifier.clearAndDeleteFiles();
    }
  });
  return notifier;
});

/// Verifies staged outputs (T11): server binding, bounded safe extraction,
/// manifest schema + cross-checks, per-file hashes, and (for APKs) the
/// native signer-certificate check. Only fully-verified outputs are promoted
/// to the verified store; every failure deletes temp data AND the staged
/// wrapper, and nothing is ever promoted on a failed check.
class OutputVerifier {
  // Binding extraction caps (T11 graft).
  static const int maxEntries = 10;
  static const int maxTotalUncompressedBytes = 250 * 1024 * 1024;
  static const int maxSingleFileBytes = 200 * 1024 * 1024;
  static const int maxCompressionRatio = 100;
  static const int maxManifestBytes = 256 * 1024;

  final Directory baseDir;
  final ApkVerifierBridge bridge;

  OutputVerifier({required this.baseDir, required this.bridge});

  Future<VerifiedOutput> verifyArtifact({
    required StagedFile staged,
    required WorkflowRun run,
    required ApprovedTarget target,
    required int currentAccountId,
    required int currentGeneration,
  }) async {
    await _checkSession(staged, currentAccountId, currentGeneration);
    if (staged.digest == null) {
      await _deleteFile(staged.localPath);
      throw const ValidationFailure();
    }
    return _verify(
      staged: staged,
      target: target,
      expectedRepo: target.fullName,
      checkManifest: (manifest) {
        if (manifest.commit != run.headSha.toLowerCase()) {
          throw const ValidationFailure();
        }
        if (manifest.ref != 'refs/heads/${run.headBranch}') {
          throw const ValidationFailure();
        }
        if (manifest.runId != run.id ||
            manifest.runNumber != run.runNumber ||
            manifest.runAttempt != run.runAttempt) {
          throw const ValidationFailure();
        }
      },
    );
  }

  Future<VerifiedOutput> verifyRelease({
    required StagedFile staged,
    required GitHubRelease release,
    required ReleaseAsset asset,
    required String resolvedCommit,
    required ApprovedTarget target,
    required int currentAccountId,
    required int currentGeneration,
  }) async {
    await _checkSession(staged, currentAccountId, currentGeneration);
    // Server binding for releases is the ASSET digest recorded by GitHub.
    if (staged.digest == null ||
        asset.digest == null ||
        staged.digest != asset.digest) {
      await _deleteFile(staged.localPath);
      throw const ValidationFailure();
    }
    return _verify(
      staged: staged,
      target: target,
      expectedRepo: target.fullName,
      checkManifest: (manifest) {
        if (manifest.commit != resolvedCommit.toLowerCase()) {
          throw const ValidationFailure();
        }
      },
    );
  }

  Future<void> _checkSession(
      StagedFile staged, int accountId, int generation) async {
    if (staged.accountId != accountId ||
        staged.sessionGeneration != generation) {
      // Stale binding: the bytes belong to a dead session — destroy them.
      // Awaited: destruction must be complete before the failure surfaces,
      // not left as a fire-and-forget race.
      await _deleteFile(staged.localPath);
      throw const ValidationFailure();
    }
  }

  Future<VerifiedOutput> _verify({
    required StagedFile staged,
    required ApprovedTarget target,
    required String expectedRepo,
    required void Function(BuildInfo manifest) checkManifest,
  }) async {
    final stagedFile = File(staged.localPath);
    if (!await stagedFile.exists() ||
        await stagedFile.length() != staged.sizeBytes) {
      await _deleteFile(staged.localPath);
      throw const ValidationFailure();
    }

    final extractDir = Directory(p.join(
      baseDir.path,
      'extract',
      '${staged.accountId}',
      '${staged.sessionGeneration}',
      '${DateTime.now().microsecondsSinceEpoch}',
    ));
    try {
      final extracted = await _extractBounded(stagedFile, extractDir);

      final manifestFile = extracted['build-info.json'];
      if (manifestFile == null) throw const ValidationFailure();
      if (await manifestFile.length() > maxManifestBytes) {
        throw const ValidationFailure();
      }
      final manifest =
          BuildInfo.parse(await manifestFile.readAsString());
      if (manifest.repo != expectedRepo) throw const ValidationFailure();
      checkManifest(manifest);

      // Every manifest file must exist with matching size + hash.
      for (final entry in manifest.files) {
        final file = extracted[entry.name];
        if (file == null) throw const ValidationFailure();
        if (await file.length() != entry.sizeBytes) {
          throw const ValidationFailure();
        }
        final digest = await sha256.bind(file.openRead()).first;
        if (digest.toString() != entry.sha256) {
          throw const ValidationFailure();
        }
      }

      // The expected output for the target kind.
      final BuildInfoFile outputEntry;
      if (target.outputKind == OutputKind.windowsZip) {
        outputEntry = manifest.files.firstWhere(
          (f) => f.name == 'StepShot-windows.zip',
          orElse: () => throw const ValidationFailure(),
        );
      } else {
        final apks =
            manifest.files.where((f) => f.name.endsWith('.apk')).toList();
        if (apks.length != 1) throw const ValidationFailure();
        outputEntry = apks.single;
      }
      final outputFile = extracted[outputEntry.name]!;

      var installEligible = false;
      if (target.outputKind == OutputKind.androidApk) {
        final info = await bridge.verifyApk(outputFile.path);
        final expectedCert = target.expectedCertSha256!
            .replaceAll(':', '')
            .replaceAll(' ', '')
            .toLowerCase();
        if (!info.singleSigner ||
            info.packageName != target.expectedPackageId ||
            info.certSha256 != expectedCert) {
          throw const ValidationFailure();
        }
        installEligible = true;
      }

      // Promote the verified inner output (never the wrapper ZIP).
      final verifiedDir = Directory(p.join(
        baseDir.path,
        'verified',
        '${staged.accountId}',
        '${staged.repoId}',
        '${staged.runId ?? staged.releaseId ?? 0}',
      ));
      await verifiedDir.create(recursive: true);
      final promotedPath = p.join(verifiedDir.path, outputEntry.name);
      await outputFile.copy(promotedPath);
      final promotedSize = await File(promotedPath).length();

      // Success: wrapper + extraction are destroyed.
      await _deleteFile(staged.localPath);
      await _deleteDir(extractDir);

      return VerifiedOutput(
        origin: staged,
        localPath: promotedPath,
        manifest: manifest,
        sha256: outputEntry.sha256,
        sizeBytes: promotedSize,
        installEligible: installEligible,
        exportEligible: target.outputKind == OutputKind.windowsZip,
      );
    } on Failure {
      await _deleteDir(extractDir);
      await _deleteFile(staged.localPath);
      rethrow;
    } catch (_) {
      await _deleteDir(extractDir);
      await _deleteFile(staged.localPath);
      throw const ValidationFailure();
    }
  }

  /// Bounded, traversal-proof extraction. Returns root-level files by name.
  /// The decode + extraction runs in a separate isolate (archives can be
  /// large — see the caps in [_extractBoundedToPaths] — and decoding on
  /// the UI isolate would jank the interface).
  Future<Map<String, File>> _extractBounded(
      File zipFile, Directory destDir) async {
    // Only plain strings may cross into the isolate (File/Directory are
    // not sendable), so resolve both paths here.
    final zipPath = zipFile.path;
    final destDirPath = destDir.path;
    final paths =
        await Isolate.run(() => _extractBoundedToPaths(zipPath, destDirPath));
    return paths.map((name, path) => MapEntry(name, File(path)));
  }

  static Future<void> _deleteFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static Future<void> _deleteDir(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}

/// The bounded, traversal-proof extraction behind
/// [OutputVerifier._extractBounded], written against plain paths so it
/// can run inside [Isolate.run]. Returns root-level files by name, mapped
/// to their extracted paths. All caps and rejection rules are the T11
/// graft's, unchanged.
Future<Map<String, String>> _extractBoundedToPaths(
    String zipPath, String destDirPath) async {
  final destDir = Directory(destDirPath);
  await destDir.create(recursive: true);
  final input = InputFileStream(zipPath);
  try {
    final archive = ZipDecoder().decodeBuffer(input);
    if (archive.length > OutputVerifier.maxEntries) {
      throw const ValidationFailure();
    }

    final seen = <String>{};
    final seenLower = <String>{};
    var totalWritten = 0;
    final rootFiles = <String, String>{};

    for (final entry in archive) {
      final normalized = entry.name.replaceAll('\\', '/');
      if (normalized.isEmpty || normalized.endsWith('/')) {
        continue; // directory entries carry no bytes
      }
      // archive's ZipDecoder only sets isSymbolicLink when the zip's
      // creator byte is Unix; the unix file-type bits are always carried
      // in entry.mode, so check them directly as well (0xA000 = symlink).
      if (entry.isSymbolicLink || (entry.mode & 0xF000) == 0xA000) {
        throw const ValidationFailure();
      }
      if (normalized.startsWith('/') ||
          normalized.split('/').contains('..') ||
          RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
        throw const ValidationFailure();
      }
      if (!seen.add(normalized) || !seenLower.add(normalized.toLowerCase())) {
        throw const ValidationFailure();
      }
      if (entry.size > OutputVerifier.maxSingleFileBytes) {
        throw const ValidationFailure();
      }
      // archive 3.6.1 exposes no compressed-size property on ArchiveFile;
      // the raw content stream's length is the entry's compressed size.
      final compressedSize = entry.rawContent?.length ?? 0;
      if (compressedSize > 0 &&
          entry.size / compressedSize > OutputVerifier.maxCompressionRatio) {
        throw const ValidationFailure();
      }

      final destPath = p.join(destDir.path, normalized);
      final destCanonical = p.normalize(p.absolute(destPath));
      final rootCanonical = p.normalize(p.absolute(destDir.path));
      if (!destCanonical.startsWith('$rootCanonical${p.separator}')) {
        throw const ValidationFailure();
      }
      final outFile = File(destPath);
      await outFile.parent.create(recursive: true);
      final output = OutputFileStream(outFile.path);
      try {
        entry.writeContent(output);
      } finally {
        await output.close();
      }
      final written = await outFile.length();
      if (written != entry.size) throw const ValidationFailure();
      totalWritten += written;
      if (totalWritten > OutputVerifier.maxTotalUncompressedBytes) {
        throw const ValidationFailure();
      }
      if (!normalized.contains('/')) {
        rootFiles[normalized] = destPath;
      }
    }
    return rootFiles;
  } finally {
    await input.close();
  }
}

// Re-export so UI/tests can resolve the current session binding uniformly.
typedef SessionBinding = ({int accountId, int generation});

SessionBinding? currentBinding(SessionState state) {
  if (state is SessionSignedIn) {
    return (accountId: state.user.id, generation: state.generation);
  }
  return null;
}
