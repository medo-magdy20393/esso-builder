import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/data/downloads/staging.dart';
import 'package:esso_builder/data/verify/build_info.dart';
import 'package:esso_builder/data/verify/output_verifier.dart';
import 'package:esso_builder/domain/approved_targets.dart';
import 'package:esso_builder/ui/run_detail_screen.dart';

const _cert =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

const _registry = ApprovedTargetsRegistry([
  ApprovedTarget(
    repoId: 111,
    owner: 'o',
    repoName: 'stepshot',
    workflowPath: '.github/workflows/build-windows.yml',
    approvedRef: 'main',
    supportsPublishRelease: true,
    outputKind: OutputKind.windowsZip,
  ),
  ApprovedTarget(
    repoId: 222,
    owner: 'o',
    repoName: 'apk-gallery',
    workflowPath: '.github/workflows/build-android-release.yml',
    approvedRef: 'main',
    supportsPublishRelease: true,
    outputKind: OutputKind.androidApk,
    expectedPackageId: 'com.eslam.apkgallery',
    expectedCertSha256: _cert,
  ),
]);

VerifiedOutput makeOutput({
  bool installEligible = true,
  int accountId = 42,
  int generation = 3,
  int repoId = 222,
}) {
  return VerifiedOutput(
    origin: StagedFile(
      sourceKind: StagingSourceKind.artifact,
      serverId: 1,
      digest: 'sha256:x',
      accountId: accountId,
      sessionGeneration: generation,
      repoId: repoId,
      runId: 55,
      runAttempt: 1,
      commit: 'abc',
      ref: 'main',
      releaseTag: null,
      releaseId: null,
      fileName: 'wrapper.zip',
      sizeBytes: 10,
      localPath: '/tmp/wrapper.zip',
    ),
    localPath: '/tmp/verified/app.apk',
    manifest: BuildInfo(
      repo: 'o/apk-gallery',
      commit: 'abcdef1234567890abcdef1234567890abcdef12',
      ref: 'refs/heads/main',
      runId: 55,
      runNumber: 3,
      runAttempt: 1,
      builtAt: DateTime.utc(2026),
      tools: const {},
      files: const [],
    ),
    sha256: 'a' * 64,
    sizeBytes: 10,
    installEligible: installEligible,
    exportEligible: !installEligible,
  );
}

void main() {
  const binding = (accountId: 42, generation: 3);

  test('eligible + current session + apk target -> visible', () {
    expect(
      installButtonVisible(
          output: makeOutput(), binding: binding, registry: _registry),
      isTrue,
    );
  });

  test('not install-eligible -> hidden', () {
    expect(
      installButtonVisible(
          output: makeOutput(installEligible: false),
          binding: binding,
          registry: _registry),
      isFalse,
    );
  });

  test('stale session generation -> hidden', () {
    expect(
      installButtonVisible(
          output: makeOutput(generation: 2),
          binding: binding,
          registry: _registry),
      isFalse,
    );
  });

  test('different account -> hidden', () {
    expect(
      installButtonVisible(
          output: makeOutput(accountId: 7),
          binding: binding,
          registry: _registry),
      isFalse,
    );
  });

  test('signed out -> hidden', () {
    expect(
      installButtonVisible(
          output: makeOutput(), binding: null, registry: _registry),
      isFalse,
    );
  });

  test('windows target -> hidden even if flagged eligible', () {
    expect(
      installButtonVisible(
          output: makeOutput(repoId: 111),
          binding: binding,
          registry: _registry),
      isFalse,
    );
  });
}
