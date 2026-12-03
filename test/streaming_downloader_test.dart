import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/host_allowlist.dart';
import 'package:esso_builder/data/github/streaming_downloader.dart';

import 'fake_adapter.dart';

StreamingDownloader _downloader(FakeAdapter adapter) {
  final dio = Dio();
  dio.httpClientAdapter = adapter;
  return StreamingDownloader(
      allowlist: HostAllowlist.defaultAllowlist(), dio: dio);
}

ResponseBody redirectTo(String location) =>
    ResponseBody.fromString('', 302, headers: {
      'location': [location]
    });

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('dl_test');
  });
  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  test('multi-hop redirect across allowlisted hosts writes the file',
      () async {
    final adapter = FakeAdapter((options) async {
      switch (options.uri.host) {
        case 'github.com':
          return redirectTo(
              'https://release-assets.githubusercontent.com/file.zip');
        case 'release-assets.githubusercontent.com':
          return ResponseBody.fromBytes([1, 2, 3, 4, 5], 200, headers: {
            'content-length': ['5']
          });
        default:
          return ResponseBody.fromString('', 404);
      }
    });
    final dest = File('${tmp.path}/out.bin');
    final progress = await _downloader(adapter)
        .download(Uri.parse('https://github.com/x/y'), dest, maxBytes: 100)
        .toList();
    expect(await dest.readAsBytes(), [1, 2, 3, 4, 5]);
    expect(progress.last.receivedBytes, 5);
    // No credentials on any hop.
    for (final req in adapter.requests) {
      expect(req.headers.containsKey('Authorization'), isFalse);
    }
  });

  test('unknown host mid-chain fails closed and deletes the partial file',
      () async {
    final adapter = FakeAdapter((options) async {
      if (options.uri.host == 'github.com') {
        return redirectTo('https://evil.example.com/file.zip');
      }
      return ResponseBody.fromBytes([9, 9, 9], 200);
    });
    final dest = File('${tmp.path}/out.bin');
    await expectLater(
      _downloader(adapter)
          .download(Uri.parse('https://github.com/x'), dest, maxBytes: 100)
          .toList(),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await dest.exists(), isFalse);
  });

  test('byte cap enforced without Content-Length; partial file deleted',
      () async {
    final adapter = FakeAdapter((options) async {
      return ResponseBody(
        Stream.fromIterable([
          Uint8List.fromList(List<int>.filled(10, 1)),
          Uint8List.fromList(List<int>.filled(10, 2)),
          Uint8List.fromList(List<int>.filled(10, 3)),
        ]),
        200,
      );
    });
    final dest = File('${tmp.path}/out.bin');
    await expectLater(
      _downloader(adapter)
          .download(
              Uri.parse('https://objects.githubusercontent.com/f'), dest,
              maxBytes: 25)
          .toList(),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await dest.exists(), isFalse);
  });

  test('non-allowlisted start URL fails before any request', () async {
    final adapter =
        FakeAdapter((options) async => ResponseBody.fromBytes([1], 200));
    final dest = File('${tmp.path}/out.bin');
    await expectLater(
      _downloader(adapter)
          .download(Uri.parse('https://evil.example.com/f'), dest,
              maxBytes: 10)
          .toList(),
      throwsA(isA<ValidationFailure>()),
    );
    expect(adapter.requests, isEmpty);
  });
}
