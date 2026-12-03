import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/downloads/staging.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/data/github/host_allowlist.dart';
import 'package:esso_builder/data/github/streaming_downloader.dart';

import 'fake_adapter.dart';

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

RunArtifact makeArtifact({int size = 5, bool expired = false}) => RunArtifact(
      id: 900,
      name: 'stepshot-windows',
      sizeInBytes: size,
      expired: expired,
      digest: 'sha256:deadbeef',
      createdAt: DateTime.utc(2026, 12, 1, 10, 5),
    );

({StagingService service, Directory base}) makeService(
  FakeAdapter apiAdapter,
  FakeAdapter downloadAdapter, {
  required Directory base,
}) {
  final apiDio = Dio();
  apiDio.httpClientAdapter = apiAdapter;
  final client = GitHubClient(
    tokenResolver: (_) async => 'tok',
    context: const GitHubTokenContext(accountId: 42, sessionGeneration: 3),
    dio: apiDio,
  );
  final dlDio = Dio();
  dlDio.httpClientAdapter = downloadAdapter;
  final downloader = StreamingDownloader(
      allowlist: HostAllowlist.defaultAllowlist(), dio: dlDio);
  return (
    service:
        StagingService(client: client, downloader: downloader, baseDir: base),
    base: base
  );
}

FakeAdapter redirectAdapter() => FakeAdapter((options) async {
      return ResponseBody.fromString('', 302, headers: {
        'location': ['https://objects.githubusercontent.com/file.zip']
      });
    });

void main() {
  group('StagingService.stageArtifact', () {
    late Directory tmp;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('staging_test');
    });
    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    test('stages bytes and binds full metadata', () async {
      final dl = FakeAdapter((options) async =>
          ResponseBody.fromBytes([1, 2, 3, 4, 5], 200));
      final ctx = makeService(redirectAdapter(), dl, base: tmp);
      final staged = await ctx.service.stageArtifact(
        owner: 'o',
        repo: 'r',
        repoId: 111,
        run: makeRun(),
        artifact: makeArtifact(),
        sessionValid: () => true,
      );
      expect(staged.sourceKind, StagingSourceKind.artifact);
      expect(staged.serverId, 900);
      expect(staged.digest, 'sha256:deadbeef');
      expect(staged.accountId, 42);
      expect(staged.sessionGeneration, 3);
      expect(staged.runId, 55);
      expect(staged.commit, makeRun().headSha);
      expect(await File(staged.localPath).readAsBytes(), [1, 2, 3, 4, 5]);
      expect(staged.localPath, contains('/42/3/111/55/'));
    });

    test('size mismatch deletes the file and fails', () async {
      final dl = FakeAdapter((options) async =>
          ResponseBody.fromBytes([1, 2, 3], 200)); // 3 != 5
      final ctx = makeService(redirectAdapter(), dl, base: tmp);
      await expectLater(
        ctx.service.stageArtifact(
          owner: 'o',
          repo: 'r',
          repoId: 111,
          run: makeRun(),
          artifact: makeArtifact(),
          sessionValid: () => true,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      final leftovers = await tmp.list(recursive: true).toList();
      expect(leftovers.whereType<File>(), isEmpty);
    });

    test('expired artifact is rejected before any request', () async {
      final api = redirectAdapter();
      final dl = FakeAdapter((o) async => ResponseBody.fromBytes([], 200));
      final ctx = makeService(api, dl, base: tmp);
      await expectLater(
        ctx.service.stageArtifact(
          owner: 'o',
          repo: 'r',
          repoId: 111,
          run: makeRun(),
          artifact: makeArtifact(expired: true),
          sessionValid: () => true,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(api.requests, isEmpty);
    });

    test('410 on the redirect fetch triggers ONE refresh while session valid',
        () async {
      var apiCalls = 0;
      final api = FakeAdapter((options) async {
        apiCalls++;
        if (apiCalls == 1) return jsonBody('{"message":"gone"}', 410);
        return ResponseBody.fromString('', 302, headers: {
          'location': ['https://objects.githubusercontent.com/file.zip']
        });
      });
      final dl = FakeAdapter((options) async =>
          ResponseBody.fromBytes([1, 2, 3, 4, 5], 200));
      final ctx = makeService(api, dl, base: tmp);
      final staged = await ctx.service.stageArtifact(
        owner: 'o',
        repo: 'r',
        repoId: 111,
        run: makeRun(),
        artifact: makeArtifact(),
        sessionValid: () => true,
      );
      expect(staged.sizeBytes, 5);
      expect(apiCalls, 2);
    });

    test('410 with an invalid session does NOT refresh', () async {
      var apiCalls = 0;
      final api = FakeAdapter((options) async {
        apiCalls++;
        return jsonBody('{"message":"gone"}', 410);
      });
      final dl = FakeAdapter((o) async => ResponseBody.fromBytes([], 200));
      final ctx = makeService(api, dl, base: tmp);
      await expectLater(
        ctx.service.stageArtifact(
          owner: 'o',
          repo: 'r',
          repoId: 111,
          run: makeRun(),
          artifact: makeArtifact(),
          sessionValid: () => false,
        ),
        throwsA(isA<ServerFailure>()),
      );
      expect(apiCalls, 1);
    });

    test('a ZIP with traversal entry names stages as opaque bytes (graft)',
        () async {
      // Bytes are never inspected in T10: even a hostile archive is just data.
      final hostile = [0x50, 0x4B, 0x03, 0x04, 0x2E, 0x2E, 0x2F, 0x65];
      final dl = FakeAdapter((options) async =>
          ResponseBody.fromBytes(hostile, 200));
      final ctx = makeService(redirectAdapter(), dl, base: tmp);
      final staged = await ctx.service.stageArtifact(
        owner: 'o',
        repo: 'r',
        repoId: 111,
        run: makeRun(),
        artifact: makeArtifact(size: hostile.length),
        sessionValid: () => true,
      );
      expect(await File(staged.localPath).readAsBytes(), hostile);
    });

    test('cancellation deletes the partial file', () async {
      final dl = FakeAdapter((options) async => ResponseBody(
            Stream.fromIterable([
              Uint8List.fromList([1, 2]),
              Uint8List.fromList([3, 4]),
              Uint8List.fromList([5]),
            ]),
            200,
          ));
      final ctx = makeService(redirectAdapter(), dl, base: tmp);
      var progressCalls = 0;
      await expectLater(
        ctx.service.stageArtifact(
          owner: 'o',
          repo: 'r',
          repoId: 111,
          run: makeRun(),
          artifact: makeArtifact(),
          sessionValid: () => true,
          shouldCancel: () => progressCalls > 0,
          onProgress: (_) => progressCalls++,
        ),
        throwsA(isA<DownloadCancelledFailure>()),
      );
      final leftovers = await tmp.list(recursive: true).toList();
      expect(leftovers.whereType<File>(), isEmpty);
    });
  });

  group('resolveTagCommit', () {
    GitHubClient clientWith(FakeAdapter adapter) {
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      return GitHubClient(
        tokenResolver: (_) async => 'tok',
        context: const GitHubTokenContext(accountId: 1, sessionGeneration: 1),
        dio: dio,
      );
    }

    test('annotated tag dereferences tag object -> commit', () async {
      final adapter = FakeAdapter((options) async {
        if (options.uri.path.contains('/git/ref/tags/')) {
          return jsonBody(
              '{"object": {"type": "tag", "sha": "tagobj1"}}', 200);
        }
        return jsonBody(
            '{"object": {"type": "commit", "sha": "commitsha1"}}', 200);
      });
      final sha = await clientWith(adapter)
          .resolveTagCommit(owner: 'o', repo: 'r', tag: 'v1');
      expect(sha, 'commitsha1');
      expect(adapter.requests.length, 2);
    });

    test('lightweight tag resolves directly', () async {
      final adapter = FakeAdapter((options) async => jsonBody(
          '{"object": {"type": "commit", "sha": "c0ffee"}}', 200));
      final sha = await clientWith(adapter)
          .resolveTagCommit(owner: 'o', repo: 'r', tag: 'v2');
      expect(sha, 'c0ffee');
      expect(adapter.requests.length, 1);
    });

    test('depth cap: endlessly nested tags fail', () async {
      final adapter = FakeAdapter((options) async => jsonBody(
          '{"object": {"type": "tag", "sha": "t"}}', 200));
      await expectLater(
        clientWith(adapter).resolveTagCommit(owner: 'o', repo: 'r', tag: 'v3'),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
