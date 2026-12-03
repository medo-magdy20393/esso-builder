import 'dart:io';

import 'package:dio/dio.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/host_allowlist.dart';

class DownloadProgress {
  final int receivedBytes;
  final int? totalBytes;

  const DownloadProgress({required this.receivedBytes, this.totalBytes});
}

/// Credential-free streaming downloader (T06).
///
/// Invariants:
/// - NEVER sends an Authorization header (or any credentials) on any hop.
/// - Follows at most 5 redirects manually; EVERY hop (including the start
///   URL) is validated against the [HostAllowlist] and fails closed.
/// - Enforces [maxBytes] on actually-received bytes, even when the server
///   sends no Content-Length. Any failure deletes the partial file.
class StreamingDownloader {
  static const int maxRedirects = 5;

  final Dio _dio;
  final HostAllowlist _allowlist;

  StreamingDownloader({required HostAllowlist allowlist, Dio? dio})
      : _allowlist = allowlist,
        _dio = dio ?? Dio() {
    _dio.options
      ..followRedirects = false
      ..validateStatus = (_) => true;
  }

  Stream<DownloadProgress> download(Uri start, File destination,
      {required int maxBytes}) async* {
    var current = start;
    var hops = 0;
    while (true) {
      if (!_allowlist.allows(current)) {
        await _deleteQuietly(destination);
        throw const ValidationFailure();
      }
      final Response<ResponseBody> response;
      try {
        response = await _dio.getUri<ResponseBody>(
          current,
          options: Options(responseType: ResponseType.stream),
        );
      } on DioException catch (e) {
        await _deleteQuietly(destination);
        throw GitHubClient.mapDioException(e);
      }

      final status = response.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = response.headers.value('location');
        if (location == null) {
          await _deleteQuietly(destination);
          throw const ServerFailure();
        }
        hops++;
        if (hops > maxRedirects) {
          await _deleteQuietly(destination);
          throw const ValidationFailure();
        }
        current = Uri.parse(location);
        continue;
      }
      if (status != 200) {
        await _deleteQuietly(destination);
        throw GitHubClient.failureForResponse(response);
      }

      final total =
          int.tryParse(response.headers.value('content-length') ?? '');
      final sink = destination.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.data!.stream) {
          received += chunk.length;
          if (received > maxBytes) {
            await sink.close();
            await _deleteQuietly(destination);
            throw const ValidationFailure();
          }
          sink.add(chunk);
          yield DownloadProgress(
              receivedBytes: received, totalBytes: total);
        }
        await sink.flush();
        await sink.close();
      } on Failure {
        rethrow;
      } catch (_) {
        try {
          await sink.close();
        } catch (_) {}
        await _deleteQuietly(destination);
        throw const NetworkFailure();
      }
      yield DownloadProgress(receivedBytes: received, totalBytes: total);
      return;
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
