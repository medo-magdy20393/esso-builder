import 'package:dio/dio.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_models.dart';

/// Identifies which account + login session a token belongs to. The resolver
/// must only ever return the token bound to this exact context.
class GitHubTokenContext {
  final int accountId;
  final int sessionGeneration;

  const GitHubTokenContext({
    required this.accountId,
    required this.sessionGeneration,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GitHubTokenContext &&
          accountId == other.accountId &&
          sessionGeneration == other.sessionGeneration;

  @override
  int get hashCode => Object.hash(accountId, sessionGeneration);
}

typedef TokenResolver = Future<String?> Function(GitHubTokenContext context);

/// Authenticated GitHub API client (T06).
///
/// Security invariants:
/// - The ONLY origin ever contacted is https://api.github.com. Every path goes
///   through [apiUri], which rejects absolute/scheme-relative URLs.
/// - Redirects are never followed automatically; pagination follows only
///   Link-header URLs whose origin is exactly the API origin.
/// - The token is resolved per request from the injected [TokenResolver]
///   bound to this client's [GitHubTokenContext]; a null token fails with
///   [UnauthenticatedFailure] before anything is sent.
/// - Tokens are never logged.
class GitHubClient {
  static const String apiOrigin = 'https://api.github.com';
  static const String _apiHost = 'api.github.com';

  final Dio _dio;
  final TokenResolver _tokenResolver;
  final GitHubTokenContext context;

  GitHubClient({
    required TokenResolver tokenResolver,
    required this.context,
    Dio? dio,
  })  : _tokenResolver = tokenResolver,
        _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = apiOrigin
      ..followRedirects = false
      ..validateStatus = (_) => true;
  }

  /// Builds an API URI from a relative path. Throws [ArgumentError] for
  /// anything that is not a plain relative path (absolute URLs, `//host`
  /// scheme-relative URLs, other schemes).
  static Uri apiUri(String path, [Map<String, String>? query]) {
    if (!path.startsWith('/') || path.startsWith('//')) {
      throw ArgumentError.value(
          path, 'path', 'must be a relative API path starting with /');
    }
    final parsed = Uri.parse(path);
    if (parsed.hasScheme || parsed.hasAuthority) {
      throw ArgumentError.value(path, 'path', 'must not carry scheme/authority');
    }
    final mergedQuery = <String, String>{
      if (parsed.hasQuery) ...parsed.queryParameters,
      if (query != null) ...query,
    };
    return Uri.https(
        _apiHost, parsed.path, mergedQuery.isEmpty ? null : mergedQuery);
  }

  static Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2026-03-10',
        'User-Agent': 'EssoBuilder/0.1.0',
      };

  /// Maps an HTTP response to the typed [Failure] hierarchy. Shared with the
  /// redirect reader / downloader so statuses mean the same thing everywhere.
  static Failure failureForResponse(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    switch (status) {
      case 401:
        return const UnauthenticatedFailure();
      case 403:
        if (_isRateLimited(response)) {
          return RateLimitFailure(retryAfter: _retryAfter(response));
        }
        return ForbiddenFailure(
            missingActionsWriteHint: _mentionsActionsScope(response));
      case 404:
        return const NotFoundFailure();
      case 409:
        return const ConflictFailure();
      case 422:
        return const ValidationFailure();
      case 429:
        return RateLimitFailure(retryAfter: _retryAfter(response));
      default:
        return ServerFailure(statusCode: status);
    }
  }

  static Failure mapDioException(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const NetworkFailure(isTimeout: true);
      case DioExceptionType.connectionError:
        return const NetworkFailure(isTimeout: false);
      case DioExceptionType.badResponse:
        if (e.response != null) return failureForResponse(e.response!);
        return const ServerFailure();
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return const ServerFailure();
    }
  }

  static bool _isRateLimited(Response<dynamic> response) {
    final remaining = response.headers.value('x-ratelimit-remaining');
    if (remaining == '0') return true;
    final body = response.data?.toString().toLowerCase() ?? '';
    return body.contains('rate limit');
  }

  static bool _mentionsActionsScope(Response<dynamic> response) {
    final body = response.data?.toString().toLowerCase() ?? '';
    return body.contains('actions') &&
        (body.contains('write') || body.contains('permission'));
  }

  static Duration? _retryAfter(Response<dynamic> response) {
    final retryAfter = response.headers.value('retry-after');
    if (retryAfter != null) {
      final seconds = int.tryParse(retryAfter.trim());
      if (seconds != null) return Duration(seconds: seconds);
    }
    final reset = response.headers.value('x-ratelimit-reset');
    if (reset != null) {
      final epoch = int.tryParse(reset.trim());
      if (epoch != null) {
        final when = DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
        final diff = when.difference(DateTime.now());
        return diff.isNegative ? Duration.zero : diff;
      }
    }
    return null;
  }

  void _throwForStatus(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) return;
    throw failureForResponse(response);
  }

  /// Runs a JSON parsing closure over a response body. A malformed body
  /// (wrong shape, wrong field types) makes the casts/decoders inside
  /// throw TypeError / FormatException; convert those into the typed
  /// [Failure] hierarchy so callers only ever handle Failure.
  T _parseJson<T>(T Function() parse) {
    try {
      return parse();
    } on TypeError {
      throw const ServerFailure();
    } on FormatException {
      throw const ServerFailure();
    }
  }

  Future<Response<dynamic>> _request(String method, Uri uri,
      {Object? data}) async {
    final token = await _tokenResolver(context);
    if (token == null || token.isEmpty) {
      throw const UnauthenticatedFailure();
    }
    try {
      final response = await _dio.requestUri<dynamic>(
        uri,
        data: data,
        options: Options(method: method, headers: _headers(token)),
      );
      _throwForStatus(response);
      return response;
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  Future<GitHubUser> getCurrentUser() async {
    final response = await _request('GET', apiUri('/user'));
    return _parseJson(
        () => GitHubUser.fromJson(response.data as Map<String, dynamic>));
  }

  Future<GitHubRepo> getRepo(String owner, String name) async {
    final response = await _request(
        'GET',
        apiUri(
            '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(name)}'));
    return _parseJson(
        () => GitHubRepo.fromJson(response.data as Map<String, dynamic>));
  }

  /// Lists repos owned by the authenticated user, following Link-header
  /// pagination. Next-page URLs are accepted only when their origin is
  /// exactly the API origin, and are re-issued as relative paths.
  Future<List<GitHubRepo>> listOwnedRepos() async {
    final repos = <GitHubRepo>[];
    Uri? next = apiUri('/user/repos', const {
      'affiliation': 'owner',
      'per_page': '100',
    });
    while (next != null) {
      final response = await _request('GET', next);
      repos.addAll(_parseJson(() {
        final items = response.data as List<dynamic>;
        return items
            .map((item) => GitHubRepo.fromJson(item as Map<String, dynamic>))
            .toList();
      }));
      next = _nextPageUri(response.headers.value('link'));
    }
    return repos;
  }

  static Uri? _nextPageUri(String? linkHeader) {
    if (linkHeader == null) return null;
    for (final part in linkHeader.split(',')) {
      final match =
          RegExp(r'<([^>]+)>\s*;\s*rel="next"').firstMatch(part.trim());
      if (match != null) {
        final candidate = Uri.parse(match.group(1)!);
        if (candidate.scheme != 'https' || candidate.host != _apiHost) {
          // A next link pointing anywhere else is a hard stop, not a detour.
          throw const ValidationFailure();
        }
        return apiUri(candidate.path,
            candidate.hasQuery ? candidate.queryParameters : null);
      }
    }
    return null;
  }

  /// Dispatches a workflow. API version 2026-03-10 returns 201 with the new
  /// run id; a 204 (or a body without the id) leaves the outcome unknown.
  Future<WorkflowDispatchResult> dispatchWorkflow({
    required String owner,
    required String repo,
    required String workflowPath,
    required String ref,
    required Map<String, Object> inputs,
  }) async {
    final fileName = workflowPath.split('/').last;
    final response = await _request(
      'POST',
      apiUri(
          '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/workflows/${Uri.encodeComponent(fileName)}/dispatches'),
      data: {'ref': ref, 'inputs': inputs},
    );
    final data = response.data;
    if (data is Map<String, dynamic> && data['workflow_run_id'] is int) {
      return WorkflowDispatchResult(
          workflowRunId: data['workflow_run_id'] as int,
          outcomeUnknown: false);
    }
    return const WorkflowDispatchResult(outcomeUnknown: true);
  }

  /// Re-runs a whole workflow run (201 on success). Failures map to the
  /// typed hierarchy — a 403 here usually means the environment approval or
  /// permissions changed; the UI surfaces it, nothing is retried blindly.
  Future<void> rerunWorkflow({
    required String owner,
    required String repo,
    required int runId,
  }) async {
    await _request(
      'POST',
      apiUri(
          '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/runs/$runId/rerun'),
    );
  }

  Future<List<WorkflowRun>> listWorkflowRuns({
    required String owner,
    required String repo,
    String? branch,
    String? event,
    String? createdAfter,
    int perPage = 30,
  }) async {
    final response = await _request(
      'GET',
      apiUri(
        '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/runs',
        {
          'per_page': '$perPage',
          if (branch != null) 'branch': branch,
          if (event != null) 'event': event,
          if (createdAfter != null) 'created': createdAfter,
        },
      ),
    );
    return _parseJson(() {
      final data = response.data as Map<String, dynamic>;
      final runs = data['workflow_runs'] as List<dynamic>;
      return runs
          .map((r) => WorkflowRun.fromJson(r as Map<String, dynamic>))
          .toList();
    });
  }

  Future<WorkflowRun> getWorkflowRun({
    required String owner,
    required String repo,
    required int runId,
  }) async {
    final response = await _request(
      'GET',
      apiUri(
          '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/runs/$runId'),
    );
    return _parseJson(
        () => WorkflowRun.fromJson(response.data as Map<String, dynamic>));
  }

  Future<List<WorkflowJob>> listRunJobs({
    required String owner,
    required String repo,
    required int runId,
  }) async {
    final response = await _request(
      'GET',
      apiUri(
          '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/runs/$runId/jobs',
          const {'per_page': '100'}),
    );
    return _parseJson(() {
      final data = response.data as Map<String, dynamic>;
      final jobs = data['jobs'] as List<dynamic>;
      return jobs
          .map((j) => WorkflowJob.fromJson(j as Map<String, dynamic>))
          .toList();
    });
  }

  /// Returns the redirect Location of a logs endpoint without following it
  /// and without exposing credentials to the target. Used for job/run logs,
  /// which GitHub serves from short-lived signed URLs.
  Future<Uri> _logsRedirect(Uri apiPath) async {
    final token = await _tokenResolver(context);
    if (token == null || token.isEmpty) {
      throw const UnauthenticatedFailure();
    }
    try {
      final response = await _dio.requestUri<dynamic>(
        apiPath,
        options: Options(method: 'GET', headers: _headers(token)),
      );
      final status = response.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = response.headers.value('location');
        if (location == null) throw const ServerFailure();
        return Uri.parse(location);
      }
      _throwForStatus(response);
      // Some configurations answer 200 directly; signal "no redirect" with
      // the original URL so the caller can fetch it credential-free is NOT
      // safe (it needs auth) — treat as server failure instead.
      throw const ServerFailure();
    } on DioException catch (e) {
      throw mapDioException(e);
    }
  }

  Future<Uri> getJobLogsRedirect({
    required String owner,
    required String repo,
    required int jobId,
  }) {
    return _logsRedirect(apiUri(
        '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/jobs/$jobId/logs'));
  }

  Future<Uri> getRunLogsRedirect({
    required String owner,
    required String repo,
    required int runId,
  }) {
    return _logsRedirect(apiUri(
        '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/runs/$runId/logs'));
  }

  Future<List<RunArtifact>> listRunArtifacts({
    required String owner,
    required String repo,
    required int runId,
  }) async {
    final artifacts = <RunArtifact>[];
    var page = 1;
    while (true) {
      final response = await _request(
        'GET',
        apiUri(
            '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/runs/$runId/artifacts',
            {'per_page': '100', 'page': '$page'}),
      );
      final parsed = _parseJson(() {
        final data = response.data as Map<String, dynamic>;
        final batch = (data['artifacts'] as List<dynamic>)
            .map((a) => RunArtifact.fromJson(a as Map<String, dynamic>))
            .toList();
        return (batch: batch, totalCount: data['total_count'] as int?);
      });
      artifacts.addAll(parsed.batch);
      final total = parsed.totalCount ?? artifacts.length;
      if (artifacts.length >= total || parsed.batch.isEmpty) break;
      page++;
    }
    return artifacts;
  }

  /// Authenticated redirect lookup for an artifact ZIP download. Returns the
  /// signed URL; downloading it must happen credential-free (T10 staging).
  Future<Uri> getArtifactZipRedirect({
    required String owner,
    required String repo,
    required int artifactId,
  }) {
    return _logsRedirect(apiUri(
        '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/actions/artifacts/$artifactId/zip'));
  }

  Future<List<GitHubRelease>> listReleases({
    required String owner,
    required String repo,
  }) async {
    final releases = <GitHubRelease>[];
    var page = 1;
    while (true) {
      final response = await _request(
        'GET',
        apiUri(
            '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/releases',
            {'per_page': '100', 'page': '$page'}),
      );
      final batch = _parseJson(() => (response.data as List<dynamic>)
          .map((r) => GitHubRelease.fromJson(r as Map<String, dynamic>))
          .toList());
      releases.addAll(batch);
      if (batch.length < 100) break;
      page++;
    }
    return releases;
  }

  /// Resolves a tag to the COMMIT it points at, dereferencing annotated tag
  /// objects (max depth 5). A release's `target_commitish` is never proof —
  /// only this Git-object walk is (T10/T11 binding).
  Future<String> resolveTagCommit({
    required String owner,
    required String repo,
    required String tag,
  }) async {
    final refResponse = await _request(
      'GET',
      apiUri(
          '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/git/ref/tags/${Uri.encodeComponent(tag)}'),
    );
    var object = _parseJson(() =>
        (refResponse.data as Map<String, dynamic>)['object']
            as Map<String, dynamic>);
    var depth = 0;
    while (object['type'] == 'tag') {
      depth++;
      if (depth > 5) throw const ValidationFailure();
      final tagResponse = await _request(
        'GET',
        apiUri(
            '/repos/${Uri.encodeComponent(owner)}/${Uri.encodeComponent(repo)}/git/tags/${object['sha']}'),
      );
      object = _parseJson(() =>
          (tagResponse.data as Map<String, dynamic>)['object']
              as Map<String, dynamic>);
    }
    if (object['type'] != 'commit') throw const ValidationFailure();
    return _parseJson(() => object['sha'] as String);
  }

  /// Validates a candidate token with GET /user on a throwaway client. The
  /// active client's resolver and state are never touched (T07 session flow).
  Future<GitHubUser> validateCandidateToken(String candidateToken,
      {Dio? probeDio}) async {
    final probe = probeDio ??
        Dio(BaseOptions(
          baseUrl: apiOrigin,
          followRedirects: false,
          validateStatus: (_) => true,
        ));
    probe.options
      ..baseUrl = apiOrigin
      ..followRedirects = false
      ..validateStatus = (_) => true;
    try {
      final response = await probe.get<dynamic>(
        '/user',
        options: Options(headers: _headers(candidateToken)),
      );
      _throwForStatus(response);
      return _parseJson(
          () => GitHubUser.fromJson(response.data as Map<String, dynamic>));
    } on DioException catch (e) {
      throw mapDioException(e);
    } finally {
      probe.close(force: true);
    }
  }
}
