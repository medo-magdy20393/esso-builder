import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/github/host_allowlist.dart';
import 'package:esso_builder/data/github/redirect_reader.dart';

import 'fake_adapter.dart';

RedirectTargetReader _reader(FakeAdapter adapter) {
  final dio = Dio();
  dio.httpClientAdapter = adapter;
  return RedirectTargetReader(
      allowlist: HostAllowlist.defaultAllowlist(), dio: dio);
}

void main() {
  test('returns the allowlisted Location without following it', () async {
    final adapter = FakeAdapter((options) async =>
        ResponseBody.fromString('', 302, headers: {
          'location': [
            'https://release-assets.githubusercontent.com/file.zip?sig=x'
          ]
        }));
    final target = await _reader(adapter).resolveRedirect(
        Uri.parse('https://api.github.com/repos/o/r/actions/artifacts/1/zip'));
    expect(target.host, 'release-assets.githubusercontent.com');
    expect(adapter.requests.length, 1);
    // HEAD request: no body is downloaded.
    expect(adapter.requests.single.method, 'HEAD');
  });

  test('non-allowlisted Location throws ValidationFailure', () async {
    final adapter = FakeAdapter((options) async =>
        ResponseBody.fromString('', 302, headers: {
          'location': ['https://evil.example.com/file.zip']
        }));
    await expectLater(
      _reader(adapter)
          .resolveRedirect(Uri.parse('https://api.github.com/x')),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('wildcard storage subdomain is accepted', () async {
    final adapter = FakeAdapter((options) async =>
        ResponseBody.fromString('', 302, headers: {
          'location': [
            'https://productionresultssa1.actions.githubusercontent.com/f'
          ]
        }));
    final target = await _reader(adapter)
        .resolveRedirect(Uri.parse('https://api.github.com/x'));
    expect(target.host,
        'productionresultssa1.actions.githubusercontent.com');
  });
}
