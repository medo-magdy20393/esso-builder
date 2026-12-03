import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_client.dart';

import 'fake_adapter.dart';

GitHubClient _client(FakeAdapter adapter, {String? token = 'tok-secret'}) {
  final dio = Dio();
  dio.httpClientAdapter = adapter;
  return GitHubClient(
    tokenResolver: (_) async => token,
    context: const GitHubTokenContext(accountId: 1, sessionGeneration: 1),
    dio: dio,
  );
}

void main() {
  group('apiUri origin enforcement', () {
    test('accepts relative paths', () {
      expect(GitHubClient.apiUri('/user').toString(),
          'https://api.github.com/user');
      expect(
          GitHubClient.apiUri('/user/repos', {'per_page': '100'}).toString(),
          'https://api.github.com/user/repos?per_page=100');
    });

    test('rejects absolute and scheme-relative URLs', () {
      expect(() => GitHubClient.apiUri('https://evil.com/x'),
          throwsArgumentError);
      expect(() => GitHubClient.apiUri('//evil.com/x'), throwsArgumentError);
      expect(() => GitHubClient.apiUri('http://api.github.com/x'),
          throwsArgumentError);
      expect(() => GitHubClient.apiUri('user'), throwsArgumentError);
    });
  });

  group('request behavior', () {
    test('sends auth + API headers, parses user', () async {
      final adapter = FakeAdapter((options) async =>
          jsonBody('{"id": 7, "login": "octo", "avatar_url": null}', 200));
      final user = await _client(adapter).getCurrentUser();
      expect(user.id, 7);
      expect(user.login, 'octo');
      final sent = adapter.requests.single;
      expect(sent.headers['Authorization'], 'Bearer tok-secret');
      expect(sent.headers['Accept'], 'application/vnd.github+json');
      expect(sent.headers['X-GitHub-Api-Version'], '2026-03-10');
      expect(sent.uri.host, 'api.github.com');
    });

    test('null token fails before any request is sent', () async {
      final adapter =
          FakeAdapter((options) async => jsonBody('{}', 200));
      await expectLater(_client(adapter, token: null).getCurrentUser(),
          throwsA(isA<UnauthenticatedFailure>()));
      expect(adapter.requests, isEmpty);
    });

    test('redirects are not auto-followed', () async {
      final adapter = FakeAdapter((options) async => jsonBody('', 302,
          headers: {
            'location': ['https://api.github.com/elsewhere']
          }));
      await expectLater(_client(adapter).getCurrentUser(),
          throwsA(isA<ServerFailure>()));
      expect(adapter.requests.length, 1);
    });
  });

  group('status mapping', () {
    Future<void> expectStatus(int status, Type failureType,
        {String body = '{}', Map<String, List<String>> headers = const {}}) async {
      final adapter =
          FakeAdapter((options) async => jsonBody(body, status, headers: headers));
      await expectLater(_client(adapter).getCurrentUser(),
          throwsA(predicate((e) => e.runtimeType == failureType)));
    }

    test('401 -> UnauthenticatedFailure', () async {
      await expectStatus(401, UnauthenticatedFailure);
    });
    test('403 plain -> ForbiddenFailure', () async {
      await expectStatus(403, ForbiddenFailure);
    });
    test('403 rate-limited by header -> RateLimitFailure with retryAfter',
        () async {
      final adapter = FakeAdapter((options) async => jsonBody(
          '{"message":"API rate limit exceeded"}', 403,
          headers: {
            'x-ratelimit-remaining': ['0'],
            'retry-after': ['120'],
          }));
      try {
        await _client(adapter).getCurrentUser();
        fail('expected RateLimitFailure');
      } on RateLimitFailure catch (e) {
        expect(e.retryAfter, const Duration(seconds: 120));
      }
    });
    test('404 -> NotFoundFailure', () async {
      await expectStatus(404, NotFoundFailure);
    });
    test('409 -> ConflictFailure', () async {
      await expectStatus(409, ConflictFailure);
    });
    test('422 -> ValidationFailure', () async {
      await expectStatus(422, ValidationFailure);
    });
    test('429 -> RateLimitFailure', () async {
      await expectStatus(429, RateLimitFailure);
    });
    test('500 -> ServerFailure', () async {
      await expectStatus(500, ServerFailure);
    });
  });

  group('pagination', () {
    test('follows Link rel=next within the API origin only', () async {
      var calls = 0;
      final adapter = FakeAdapter((options) async {
        calls++;
        if (calls == 1) {
          return jsonBody(
              '[{"id": 1, "name": "a", "owner": {"login": "o"}, "full_name": "o/a", "default_branch": "main", "private": false}]',
              200,
              headers: {
                'link': [
                  '<https://api.github.com/user/repos?affiliation=owner&per_page=100&page=2>; rel="next"'
                ]
              });
        }
        return jsonBody(
            '[{"id": 2, "name": "b", "owner": {"login": "o"}, "full_name": "o/b", "default_branch": "main", "private": true}]',
            200);
      });
      final repos = await _client(adapter).listOwnedRepos();
      expect(repos.map((r) => r.name), ['a', 'b']);
      expect(adapter.requests.length, 2);
      expect(adapter.requests[1].uri.queryParameters['page'], '2');
    });

    test('a next link to another origin is a hard ValidationFailure',
        () async {
      final adapter = FakeAdapter((options) async => jsonBody('[]', 200,
          headers: {
            'link': ['<https://evil.example.com/user/repos?page=2>; rel="next"']
          }));
      await expectLater(_client(adapter).listOwnedRepos(),
          throwsA(isA<ValidationFailure>()));
    });
  });

  group('validateCandidateToken', () {
    test('probes with the candidate token and leaves the active client intact',
        () async {
      final probeAdapter = FakeAdapter((options) async =>
          jsonBody('{"id": 9, "login": "candidate"}', 200));
      final probeDio = Dio();
      probeDio.httpClientAdapter = probeAdapter;

      final activeAdapter = FakeAdapter(
          (options) async => jsonBody('{"id": 1, "login": "active"}', 200));
      final client = _client(activeAdapter);

      final probed =
          await client.validateCandidateToken('candidate-tok', probeDio: probeDio);
      expect(probed.login, 'candidate');
      expect(probeAdapter.requests.single.headers['Authorization'],
          'Bearer candidate-tok');
      expect(activeAdapter.requests, isEmpty,
          reason: 'probe must not use the active client');

      final active = await client.getCurrentUser();
      expect(active.login, 'active');
      expect(activeAdapter.requests.single.headers['Authorization'],
          'Bearer tok-secret');
    });

    test('bad candidate token maps to UnauthenticatedFailure', () async {
      final probeAdapter =
          FakeAdapter((options) async => jsonBody('{}', 401));
      final probeDio = Dio();
      probeDio.httpClientAdapter = probeAdapter;
      final client = _client(FakeAdapter((o) async => jsonBody('{}', 200)));
      await expectLater(
        client.validateCandidateToken('bad', probeDio: probeDio),
        throwsA(isA<UnauthenticatedFailure>()),
      );
    });
  });
}
