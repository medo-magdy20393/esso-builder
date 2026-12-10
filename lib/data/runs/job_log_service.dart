import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/host_allowlist.dart';
import 'package:esso_builder/data/runs/log_tail_buffer.dart';

class LogTail {
  final String text;
  final bool truncated;
  final int totalBytes;
  const LogTail(
      {required this.text, required this.truncated, required this.totalBytes});
}

/// Fetches job log tails (T09). The API 302-redirects to a signed URL; the
/// second hop is credential-free. If the job-log endpoint 404s (expired or
/// not yet materialized), falls back to the whole-run logs. Downloads are
/// capped and only the bounded tail is kept — full logs are never held.
class JobLogService {
  static const int maxDownloadBytes = 5 * 1024 * 1024;
  static const int tailBytes = 256 * 1024;

  final GitHubClient client;
  final Dio _anonDio;
  final HostAllowlist _allowlist;

  JobLogService({required this.client, Dio? anonDio, HostAllowlist? allowlist})
      : _anonDio = anonDio ?? Dio(),
        // GitHub serves Actions log downloads from Azure blob storage, so
        // the blob host suffix must be allowed on top of the defaults or
        // every real log URL would be rejected.
        _allowlist = allowlist ??
            HostAllowlist.defaultAllowlist().withAdditionalHosts(
                additionalWildcardSuffixes: const ['.blob.core.windows.net']) {
    _anonDio.options
      ..followRedirects = false
      ..validateStatus = (_) => true;
  }

  Future<LogTail> fetchJobLogTail({
    required String owner,
    required String repo,
    required int runId,
    required int jobId,
  }) async {
    try {
      final url = await client.getJobLogsRedirect(
          owner: owner, repo: repo, jobId: jobId);
      return await _fetchTail(url);
    } on NotFoundFailure {
      final url = await client.getRunLogsRedirect(
          owner: owner, repo: repo, runId: runId);
      return await _fetchTail(url);
    }
  }

  Future<LogTail> _fetchTail(Uri url) async {
    if (!_allowlist.allows(url)) throw const ValidationFailure();
    final Response<ResponseBody> response;
    try {
      response = await _anonDio.getUri<ResponseBody>(
        url,
        options: Options(responseType: ResponseType.stream),
      );
    } on DioException catch (e) {
      throw GitHubClient.mapDioException(e);
    }
    final status = response.statusCode ?? 0;
    if (status != 200) throw GitHubClient.failureForResponse(response);

    final buffer = LogTailBuffer(maxBytes: tailBytes);
    var received = 0;
    // Decode as a stream: converting chunk-by-chunk would corrupt any
    // multi-byte character split across a chunk boundary.
    final Stream<List<int>> byteStream = response.data!.stream.map((chunk) {
      received += chunk.length;
      if (received > maxDownloadBytes) {
        throw const ValidationFailure();
      }
      return chunk;
    });
    await for (final text
        in byteStream.transform(const Utf8Decoder(allowMalformed: true))) {
      buffer.add(text);
    }
    return LogTail(
        text: buffer.text,
        truncated: buffer.truncated,
        totalBytes: received);
  }
}
