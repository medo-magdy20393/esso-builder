import 'package:dio/dio.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/host_allowlist.dart';

/// Reads the redirect target of an authenticated API URL WITHOUT sending any
/// credentials to the target (T06). Used by T10 to resolve artifact/asset
/// download URLs: the API answers 302, we validate the Location against the
/// [HostAllowlist] and hand the bare URL to the credential-free downloader.
class RedirectTargetReader {
  final Dio _dio;
  final HostAllowlist _allowlist;

  RedirectTargetReader({required HostAllowlist allowlist, Dio? dio})
      : _allowlist = allowlist,
        _dio = dio ?? Dio() {
    _dio.options
      ..followRedirects = false
      ..validateStatus = (_) => true;
  }

  /// Issues a HEAD request (no body is ever downloaded) with the given
  /// headers (callers pass the Authorization header for api.github.com only).
  /// - 3xx: returns the Location after allowlist validation; never follows.
  /// - 200: returns [start] unchanged.
  /// - anything else: mapped [Failure].
  Future<Uri> resolveRedirect(Uri start,
      {Map<String, String>? headers}) async {
    final Response<dynamic> response;
    try {
      response = await _dio.headUri<dynamic>(
        start,
        options: Options(headers: headers),
      );
    } on DioException catch (e) {
      throw GitHubClient.mapDioException(e);
    }
    final status = response.statusCode ?? 0;
    if (status >= 300 && status < 400) {
      final location = response.headers.value('location');
      if (location == null) throw const ServerFailure();
      final target = Uri.parse(location);
      if (!_allowlist.allows(target)) throw const ValidationFailure();
      return target;
    }
    if (status == 200) return start;
    throw GitHubClient.failureForResponse(response);
  }
}
