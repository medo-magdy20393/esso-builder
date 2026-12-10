import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/runs/job_log_service.dart';
import 'package:esso_builder/data/runs/log_tail_buffer.dart';
import 'package:esso_builder/data/runs/run_monitor.dart';

import 'fake_adapter.dart';

String _runJson(String status, String? conclusion) =>
    '{"id": 5, "name": "Build", "workflow_id": 9, "status": "$status", "conclusion": ${conclusion == null ? 'null' : '"$conclusion"'}, "head_sha": "abcdef1234567890", "head_branch": "main", "run_number": 3, "run_attempt": 1, "event": "workflow_dispatch", "created_at": "2026-12-01T10:00:00Z", "updated_at": "2026-12-01T10:01:00Z", "html_url": "https://github.com/o/r/actions/runs/5", "actor": {"login": "o"}}';

GitHubClient _client(FakeAdapter adapter) {
  final dio = Dio();
  dio.httpClientAdapter = adapter;
  return GitHubClient(
    tokenResolver: (_) async => 'tok',
    context: const GitHubTokenContext(accountId: 1, sessionGeneration: 1),
    dio: dio,
  );
}

void main() {
  group('LogTailBuffer', () {
    test('keeps only the tail, trimmed at a line boundary', () {
      final buffer = LogTailBuffer(maxBytes: 20);
      buffer.add('line one\nline two\nline three\n');
      expect(buffer.text.length, lessThanOrEqualTo(20));
      expect(buffer.text, startsWith('line'));
      expect(buffer.truncated, isTrue);
      expect(buffer.totalBytesSeen, 29);
    });

    test('no truncation under the cap', () {
      final buffer = LogTailBuffer(maxBytes: 100);
      buffer.add('short');
      expect(buffer.truncated, isFalse);
      expect(buffer.text, 'short');
    });
  });

  group('pollRun', () {
    test('polls until terminal and then completes', () async {
      final statuses = <(String, String?)>[
        ('queued', null),
        ('in_progress', null),
        ('completed', 'success'),
      ];
      var calls = 0;
      final adapter = FakeAdapter((options) async {
        final (status, conclusion) = statuses[calls++];
        return jsonBody(_runJson(status, conclusion), 200);
      });
      final seen = await pollRun(
        _client(adapter),
        (owner: 'o', repo: 'r', runId: 5),
        delay: (_) async {},
      ).toList();
      expect(seen.map((r) => r.status),
          ['queued', 'in_progress', 'completed']);
      expect(seen.last.conclusion, 'success');
      expect(calls, 3);
    });
  });

  group('JobLogService fallback', () {
    test('job-log 404 falls back to run logs', () async {
      final apiAdapter = FakeAdapter((options) async {
        if (options.uri.path.contains('/jobs/')) {
          return jsonBody('{"message": "Not Found"}', 404);
        }
        if (options.uri.path.contains('/runs/5/logs')) {
          return ResponseBody.fromString('', 302, headers: {
            'location': ['https://productionresultssa7.blob.core.windows.net/run-logs']
          });
        }
        return jsonBody('{}', 500);
      });
      final anonAdapter = FakeAdapter((options) async {
        expect(options.headers.containsKey('Authorization'), isFalse);
        return ResponseBody.fromString('run log content', 200);
      });
      final anonDio = Dio();
      anonDio.httpClientAdapter = anonAdapter;
      final service =
          JobLogService(client: _client(apiAdapter), anonDio: anonDio);
      final tail = await service.fetchJobLogTail(
          owner: 'o', repo: 'r', runId: 5, jobId: 99);
      expect(tail.text, contains('run log content'));
    });

    test('job logs are used when present (no fallback call)', () async {
      var runLogsCalled = false;
      final apiAdapter = FakeAdapter((options) async {
        if (options.uri.path.contains('/jobs/')) {
          return ResponseBody.fromString('', 302, headers: {
            'location': ['https://productionresultssa7.blob.core.windows.net/job-logs']
          });
        }
        runLogsCalled = true;
        return jsonBody('{}', 500);
      });
      final anonAdapter = FakeAdapter(
          (options) async => ResponseBody.fromString('job log', 200));
      final anonDio = Dio();
      anonDio.httpClientAdapter = anonAdapter;
      final service =
          JobLogService(client: _client(apiAdapter), anonDio: anonDio);
      final tail = await service.fetchJobLogTail(
          owner: 'o', repo: 'r', runId: 5, jobId: 99);
      expect(tail.text, contains('job log'));
      expect(runLogsCalled, isFalse);
    });
  });
}

// Re-trigger note (2026-12-10): comment-only change to re-run the Release
// workflow after the previous run failed on a Maven Central 429.
// Re-trigger #2 (2026-12-10): the previous Release test job failed at
// Gradle plugin resolution with Maven Central 429s. Comment-only again.
