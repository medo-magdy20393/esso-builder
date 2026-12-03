import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A Dio [HttpClientAdapter] driven by a handler closure. Records every
/// request so tests can assert on headers, URLs and request counts.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonBody(String body, int status,
    {Map<String, List<String>> headers = const {}}) {
  return ResponseBody.fromString(body, status, headers: {
    'content-type': ['application/json'],
    ...headers,
  });
}
