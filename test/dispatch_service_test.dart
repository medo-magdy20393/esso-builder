import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/dispatch/dispatch_service.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/domain/approved_targets.dart';

import 'fake_adapter.dart';

final _target = ApprovedTarget(
  repoId: 111,
  owner: 'o',
  repoName: 'stepshot',
  workflowPath: '.github/workflows/build-windows.yml',
  approvedRef: 'main',
  supportsPublishRelease: true,
  outputKind: OutputKind.windowsZip,
);

DispatchService _service(FakeAdapter adapter, {DateTime? fixedNow}) {
  final dio = Dio();
  dio.httpClientAdapter = adapter;
  final client = GitHubClient(
    tokenResolver: (_) async => 'tok',
    context: const GitHubTokenContext(accountId: 1, sessionGeneration: 1),
    dio: dio,
  );
  return DispatchService(
    client: client,
    now: () => fixedNow ?? DateTime.utc(2026, 12, 1, 10, 0, 0),
    delay: (_) async {},
  );
}

String _runJson(int id, String createdAt) =>
    '{"id": $id, "name": "Build", "workflow_id": 9, "status": "queued", "conclusion": null, "head_sha": "abc", "head_branch": "main", "run_number": 3, "run_attempt": 1, "event": "workflow_dispatch", "created_at": "$createdAt", "updated_at": "$createdAt", "html_url": "https://github.com/o/stepshot/actions/runs/$id", "actor": {"login": "o"}}';

void main() {
  test('201 with workflow_run_id -> DispatchKnown, exactly one POST',
      () async {
    final adapter = FakeAdapter((options) async {
      expect(options.method, 'POST');
      expect(options.uri.path, contains('/actions/workflows/build-windows.yml/dispatches'));
      final data = options.data as Map;
      expect(data['ref'], 'main');
      expect((data['inputs'] as Map)['publish_release'], true);
      return jsonBody('{"workflow_run_id": 555}', 201);
    });
    final outcome =
        await _service(adapter).dispatch(target: _target, publishRelease: true);
    expect(outcome, isA<DispatchKnown>());
    expect((outcome as DispatchKnown).runId, 555);
    expect(adapter.requests.length, 1);
  });

  test('204 -> reconciles via run list and finds the run', () async {
    var posts = 0;
    final adapter = FakeAdapter((options) async {
      if (options.method == 'POST') {
        posts++;
        return jsonBody('', 204);
      }
      return jsonBody(
          '{"total_count": 1, "workflow_runs": [${_runJson(777, '2026-12-01T10:00:05.000Z')}]}',
          200);
    });
    final outcome =
        await _service(adapter).dispatch(target: _target, publishRelease: false);
    expect(outcome, isA<DispatchKnown>());
    expect((outcome as DispatchKnown).runId, 777);
    expect(posts, 1);
  });

  test('transport failure on POST -> DispatchUnknown, never retried',
      () async {
    var posts = 0;
    final adapter = FakeAdapter((options) async {
      posts++;
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    });
    final outcome =
        await _service(adapter).dispatch(target: _target, publishRelease: false);
    expect(outcome, isA<DispatchUnknown>());
    expect(posts, 1, reason: 'a dispatch POST is never auto-retried');
  });

  test('403 with actions guidance -> ForbiddenFailure with hint', () async {
    final adapter = FakeAdapter((options) async => jsonBody(
        '{"message": "Resource not accessible: actions write permission required"}',
        403));
    try {
      await _service(adapter).dispatch(target: _target, publishRelease: false);
      fail('expected ForbiddenFailure');
    } on ForbiddenFailure catch (e) {
      expect(e.missingActionsWriteHint, isTrue);
    }
  });

  test('publish on a non-publish target is rejected locally', () async {
    final noPublish = ApprovedTarget(
      repoId: 222,
      owner: 'o',
      repoName: 'x',
      workflowPath: '.github/workflows/ci.yml',
      approvedRef: 'main',
      supportsPublishRelease: false,
      outputKind: OutputKind.windowsZip,
    );
    final adapter = FakeAdapter((o) async => jsonBody('{}', 201));
    await expectLater(
      _service(adapter).dispatch(target: noPublish, publishRelease: true),
      throwsA(isA<ValidationFailure>()),
    );
    expect(adapter.requests, isEmpty);
  });

  test('reconcileOnce ignores runs created before the window', () async {
    final adapter = FakeAdapter((options) async => jsonBody(
        '{"total_count": 1, "workflow_runs": [${_runJson(888, '2026-12-01T09:00:00.000Z')}]}',
        200));
    final service = _service(adapter);
    final unknown = DispatchUnknown(
      owner: 'o',
      repo: 'stepshot',
      workflowIdHint: 0,
      notBefore: DateTime.utc(2026, 12, 1, 9, 59, 30),
      branch: 'main',
    );
    expect(await service.reconcileOnce(unknown), isNull);
  });
}
