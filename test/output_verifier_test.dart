import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/downloads/staging.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/data/verify/apk_verifier_bridge.dart';
import 'package:esso_builder/data/verify/output_verifier.dart';
import 'package:esso_builder/domain/approved_targets.dart';

const _cert =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

final _windowsTarget = ApprovedTarget(
  repoId: 111,
  owner: 'o',
  repoName: 'stepshot',
  workflowPath: '.github/workflows/build-windows.yml',
  approvedRef: 'main',
  supportsPublishRelease: true,
  outputKind: OutputKind.windowsZip,
);

final _apkTarget = ApprovedTarget(
  repoId: 222,
  owner: 'o',
  repoName: 'apk-gallery',
  workflowPath: '.github/workflows/build-android-release.yml',
  approvedRef: 'main',
  supportsPublishRelease: true,
  outputKind: OutputKind.androidApk,
  expectedPackageId: 'com.eslam.apkgallery',
  expectedCertSha256: _cert,
);

class FakeBridge implements ApkVerifierBridge {
  FakeBridge(this.info);
  ApkCertInfo info;
  @override
  Future<ApkCertInfo> verifyApk(String path) async => info;
}

WorkflowRun makeRun() => WorkflowRun(
      id: 55,
      name: 'Build',
      workflowId: 9,
      status: 'completed',
      conclusion: 'success',
      headSha: 'abcdef1234567890abcdef1234567890abcdef12',
      headBranch: 'main',
      runNumber: 3,
      runAttempt: 1,
      event: 'workflow_dispatch',
      createdAt: DateTime.utc(2026, 12, 1, 10),
      updatedAt: DateTime.utc(2026, 12, 1, 10, 5),
      htmlUrl: 'https://github.com/o/r/actions/runs/55',
      actorLogin: 'o',
    );

List<int> zipOf(Map<String, List<int>> entries,
    {Map<String, int> modes = const {}}) {
  final archive = Archive();
  entries.forEach((name, bytes) {
    final file = ArchiveFile(name, bytes.length, bytes);
    if (modes.containsKey(name)) file.mode = modes[name]!;
    archive.addFile(file);
  });
  return ZipEncoder().encode(archive)!;
}

String manifestJson({
  required String repo,
  String commit = 'abcdef1234567890abcdef1234567890abcdef12',
  int runId = 55,
  required Map<String, List<int>> files,
}) {
  return jsonEncode({
    'repo': repo,
    'commit': commit,
    'ref': 'refs/heads/main',
    'runId': runId,
    'runNumber': 3,
    'runAttempt': 1,
    'builtAt': '2026-12-01T10:05:00Z',
    'tools': {'runnerOs': 'windows-2022'},
    'files': [
      for (final e in files.entries)
        {
          'name': e.key,
          'sizeBytes': e.value.length,
          'sha256': sha256.convert(e.value).toString(),
        },
    ],
  });
}

Future<StagedFile> stageBytes(
  Directory dir,
  List<int> bytes, {
  int accountId = 42,
  int generation = 3,
  int repoId = 111,
  String? digest = 'sha256:feedface',
}) async {
  final file = File('${dir.path}/wrapper.zip');
  await file.writeAsBytes(bytes);
  return StagedFile(
    sourceKind: StagingSourceKind.artifact,
    serverId: 900,
    digest: digest,
    accountId: accountId,
    sessionGeneration: generation,
    repoId: repoId,
    runId: 55,
    runAttempt: 1,
    commit: 'abcdef1234567890abcdef1234567890abcdef12',
    ref: 'main',
    releaseTag: null,
    releaseId: null,
    fileName: 'wrapper.zip',
    sizeBytes: bytes.length,
    localPath: file.path,
  );
}

List<int> validWindowsZip() {
  final output = utf8.encode('fake-stepshot-zip-content');
  final manifest = manifestJson(
    repo: 'o/stepshot',
    files: {'StepShot-windows.zip': output},
  );
  return zipOf({
    'StepShot-windows.zip': output,
    'build-info.json': utf8.encode(manifest),
  });
}

void main() {
  late Directory tmp;
  late OutputVerifier verifier;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('verify_test');
    verifier = OutputVerifier(
      baseDir: tmp,
      bridge: FakeBridge(const ApkCertInfo(
        packageName: 'com.eslam.apkgallery',
        certSha256: _cert,
        singleSigner: true,
        versionCode: 1001,
      )),
    );
  });
  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Future<StagedFile> stage(List<int> bytes) => stageBytes(tmp, bytes);

  test('valid Windows artifact verifies, promotes inner ZIP, deletes wrapper',
      () async {
    final staged = await stage(validWindowsZip());
    final verified = await verifier.verifyArtifact(
      staged: staged,
      run: makeRun(),
      target: _windowsTarget,
      currentAccountId: 42,
      currentGeneration: 3,
    );
    expect(verified.exportEligible, isTrue);
    expect(verified.installEligible, isFalse);
    expect(await File(verified.localPath).readAsString(),
        'fake-stepshot-zip-content');
    expect(await File(staged.localPath).exists(), isFalse);
  });

  test('wrong manifest commit is rejected and wrapper deleted', () async {
    final output = utf8.encode('data');
    final manifest = manifestJson(
      repo: 'o/stepshot',
      commit: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      files: {'StepShot-windows.zip': output},
    );
    final staged = await stage(zipOf({
      'StepShot-windows.zip': output,
      'build-info.json': utf8.encode(manifest),
    }));
    await expectLater(
      verifier.verifyArtifact(
          staged: staged,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 3),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await File(staged.localPath).exists(), isFalse);
  });

  test('hash mismatch is rejected', () async {
    final output = utf8.encode('real content');
    var manifest = manifestJson(
      repo: 'o/stepshot',
      files: {'StepShot-windows.zip': output},
    );
    manifest = manifest.replaceAll(
        sha256.convert(output).toString(), 'f' * 64);
    final staged = await stage(zipOf({
      'StepShot-windows.zip': output,
      'build-info.json': utf8.encode(manifest),
    }));
    await expectLater(
      verifier.verifyArtifact(
          staged: staged,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 3),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('traversal entry is rejected', () async {
    final output = utf8.encode('x');
    final manifest = manifestJson(
      repo: 'o/stepshot',
      files: {'StepShot-windows.zip': output},
    );
    final staged = await stage(zipOf({
      'StepShot-windows.zip': output,
      'build-info.json': utf8.encode(manifest),
      '../evil.txt': utf8.encode('evil'),
    }));
    await expectLater(
      verifier.verifyArtifact(
          staged: staged,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 3),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await File('${tmp.path}/evil.txt').exists(), isFalse);
  });

  test('duplicate and case-colliding entries are rejected', () async {
    final output = utf8.encode('x');
    final manifest = manifestJson(
      repo: 'o/stepshot',
      files: {'StepShot-windows.zip': output},
    );
    final dup = await stage(zipOf({
      'StepShot-windows.zip': output,
      'build-info.json': utf8.encode(manifest),
      'BUILD-INFO.JSON': utf8.encode(manifest),
    }));
    await expectLater(
      verifier.verifyArtifact(
          staged: dup,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 3),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('symlink entries are rejected', () async {
    final output = utf8.encode('x');
    final manifest = manifestJson(
      repo: 'o/stepshot',
      files: {'StepShot-windows.zip': output},
    );
    final staged = await stage(zipOf(
      {
        'StepShot-windows.zip': output,
        'build-info.json': utf8.encode(manifest),
        'link': utf8.encode('/etc/passwd'),
      },
      modes: {'link': 0xA1FF}, // 0120777: symlink
    ));
    await expectLater(
      verifier.verifyArtifact(
          staged: staged,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 3),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('zip-bomb ratio is rejected', () async {
    final zeros = List<int>.filled(2 * 1024 * 1024, 0);
    final manifest = manifestJson(
      repo: 'o/stepshot',
      files: {'StepShot-windows.zip': zeros},
    );
    final staged = await stage(zipOf({
      'StepShot-windows.zip': zeros,
      'build-info.json': utf8.encode(manifest),
    }));
    await expectLater(
      verifier.verifyArtifact(
          staged: staged,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 3),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('stale session binding is rejected and bytes destroyed', () async {
    final staged = await stage(validWindowsZip());
    await expectLater(
      verifier.verifyArtifact(
          staged: staged,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 99),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await File(staged.localPath).exists(), isFalse);
  });

  test('missing server digest is rejected', () async {
    final staged = await stageBytes(tmp, validWindowsZip(), digest: null);
    await expectLater(
      verifier.verifyArtifact(
          staged: staged,
          run: makeRun(),
          target: _windowsTarget,
          currentAccountId: 42,
          currentGeneration: 3),
      throwsA(isA<ValidationFailure>()),
    );
  });

  group('android APK verification', () {
    List<int> apkZip() {
      final apk = utf8.encode('fake-apk-bytes');
      final manifest = manifestJson(
        repo: 'o/apk-gallery',
        files: {'app-release-signed.apk': apk},
      );
      return zipOf({
        'app-release-signed.apk': apk,
        'build-info.json': utf8.encode(manifest),
      });
    }

    Future<StagedFile> stageApk() => stageBytes(tmp, apkZip(), repoId: 222);

    test('matching cert + package -> install eligible', () async {
      final staged = await stageApk();
      final verified = await verifier.verifyArtifact(
        staged: staged,
        run: makeRun(),
        target: _apkTarget,
        currentAccountId: 42,
        currentGeneration: 3,
      );
      expect(verified.installEligible, isTrue);
    });

    test('wrong cert -> rejected', () async {
      verifier = OutputVerifier(
        baseDir: tmp,
        bridge: FakeBridge(const ApkCertInfo(
          packageName: 'com.eslam.apkgallery',
          certSha256:
              'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
          singleSigner: true,
          versionCode: 1001,
        )),
      );
      final staged = await stageApk();
      await expectLater(
        verifier.verifyArtifact(
            staged: staged,
            run: makeRun(),
            target: _apkTarget,
            currentAccountId: 42,
            currentGeneration: 3),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('multi-signer -> rejected', () async {
      verifier = OutputVerifier(
        baseDir: tmp,
        bridge: FakeBridge(const ApkCertInfo(
          packageName: 'com.eslam.apkgallery',
          certSha256: _cert,
          singleSigner: false,
          versionCode: 1001,
        )),
      );
      final staged = await stageApk();
      await expectLater(
        verifier.verifyArtifact(
            staged: staged,
            run: makeRun(),
            target: _apkTarget,
            currentAccountId: 42,
            currentGeneration: 3),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
