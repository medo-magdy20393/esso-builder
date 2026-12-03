import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_client.dart';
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

  JobLogService({required this.client, Dio? anonDio})
      : _anonDio = anonDio ?? Dio() {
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
    if (url.scheme != 'https') throw const ValidationFailure();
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
    final decoder = Utf8Decoder(allowMalformed: true);
    await for (final chunk in response.data!.stream) {
      received += chunk.length;
      if (received > maxDownloadBytes) {
        throw const ValidationFailure();
      }
      buffer.add(decoder.convert(chunk));
    }
    return LogTail(
        text: buffer.text,
        truncated: buffer.truncated,
        totalBytes: received);
  }
}
