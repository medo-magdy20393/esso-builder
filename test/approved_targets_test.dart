import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/domain/approved_targets.dart';

void main() {
  group('ApprovedTarget', () {
    test('valid windowsZip target', () {
      final target = ApprovedTarget(
        repoId: 12345,
        owner: 'owner',
        repoName: 'repo',
        workflowPath: '.github/workflows/build.yml',
        approvedRef: 'main',
        supportsPublishRelease: false,
        outputKind: OutputKind.windowsZip,
      );
      expect(target.repoId, 12345);
      expect(target.outputKind, OutputKind.windowsZip);
      expect(target.expectedPackageId, isNull);
      expect(target.expectedCertSha256, isNull);
      expect(target.fullName, 'owner/repo');
    });

    test('valid androidApk target with colon-separated uppercase cert -> stored normalized lowercase 64-hex', () {
      final target = ApprovedTarget(
        repoId: 54321,
        owner: 'owner',
        repoName: 'app',
        workflowPath: '.github/workflows/android.yml',
        approvedRef: 'release',
        supportsPublishRelease: true,
        outputKind: OutputKind.androidApk,
        expectedPackageId: 'com.example.app',
        expectedCertSha256: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB',
      );
      expect(target.outputKind, OutputKind.androidApk);
      expect(target.expectedPackageId, 'com.example.app');
      expect(target._normalizedCert, 'aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899aabb');
    });

    test('throws ArgumentError for androidApk missing cert', () {
      expect(
        () => ApprovedTarget(
          repoId: 1,
          owner: 'o',
          repoName: 'r',
          workflowPath: '.github/workflows/a.yml',
          approvedRef: 'main',
          supportsPublishRelease: false,
          outputKind: OutputKind.androidApk,
          expectedPackageId: 'com.example.app',
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('throws ArgumentError for windowsZip with cert', () {
      expect(
        () => ApprovedTarget(
          repoId: 1,
          owner: 'o',
          repoName: 'r',
          workflowPath: '.github/workflows/a.yml',
          approvedRef: 'main',
          supportsPublishRelease: false,
          outputKind: OutputKind.windowsZip,
          expectedCertSha256: 'aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899aabb',
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('throws ArgumentError for bad cert length', () {
      expect(
        () => ApprovedTarget(
          repoId: 1,
          owner: 'o',
          repoName: 'r',
          workflowPath: '.github/workflows/a.yml',
          approvedRef: 'main',
          supportsPublishRelease: false,
          outputKind: OutputKind.androidApk,
          expectedPackageId: 'com.example.app',
          expectedCertSha256: 'too_short',
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('throws ArgumentError for repoId 0', () {
      expect(
        () => ApprovedTarget(
          repoId: 0,
          owner: 'o',
          repoName: 'r',
          workflowPath: '.github/workflows/a.yml',
          approvedRef: 'main',
          supportsPublishRelease: false,
          outputKind: OutputKind.windowsZip,
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('ApprovedTargetsRegistry', () {
    late ApprovedTargetsRegistry registry;

    setUp(() {
      registry = ApprovedTargetsRegistry(List.unmodifiable([
        ApprovedTarget(
          repoId: 100,
          owner: 'owner1',
          repoName: 'repo1',
          workflowPath: '.github/workflows/build.yml',
          approvedRef: 'main',
          supportsPublishRelease: false,
          outputKind: OutputKind.windowsZip,
        ),
        ApprovedTarget(
          repoId: 200,
          owner: 'owner2',
          repoName: 'repo2',
          workflowPath: '.github/workflows/android.yml',
          approvedRef: 'release',
          supportsPublishRelease: true,
          outputKind: OutputKind.androidApk,
          expectedPackageId: 'com.example.app',
          expectedCertSha256: 'aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899aabb',
        ),
      ]));
    });

    test('findByRepoId returns target when found', () {
      final target = registry.findByRepoId(100);
      expect(target, isNotNull);
      expect(target!.repoId, 100);
    });

    test('findByRepoId returns null when not found', () {
      expect(registry.findByRepoId(999), isNull);
    });

    test('findByFullName returns target when found', () {
      final target = registry.findByFullName('owner2/repo2');
      expect(target, isNotNull);
      expect(target!.fullName, 'owner2/repo2');
    });

    test('findByFullName returns null when not found', () {
      expect(registry.findByFullName('unknown/repo'), isNull);
    });
  });
}