import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/data/verify/build_info.dart';

String manifest({
  String repo = 'o/stepshot',
  String commit = 'abcdef1234567890abcdef1234567890abcdef12',
  String ref = 'refs/heads/main',
  Object runId = 55,
  List<Map<String, Object>> files = const [
    {
      'name': 'StepShot-windows.zip',
      'sizeBytes': 100,
      'sha256':
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    },
  ],
}) {
  return jsonEncode({
    'repo': repo,
    'commit': commit,
    'ref': ref,
    'runId': runId,
    'runNumber': 3,
    'runAttempt': 1,
    'builtAt': '2026-12-01T10:05:00Z',
    'tools': {'runnerOs': 'windows-2022', 'python': 'Python 3.13'},
    'files': files,
  });
}

void main() {
  group('BuildInfo.parse', () {
    test('accepts a valid manifest and normalizes hashes', () {
      final info = BuildInfo.parse(manifest(
        commit: 'ABCDEF1234567890ABCDEF1234567890ABCDEF12',
        files: const [
          {
            'name': 'x.zip',
            'sizeBytes': 1,
            'sha256':
                'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
          },
        ],
      ));
      expect(info.repo, 'o/stepshot');
      expect(info.commit, 'abcdef1234567890abcdef1234567890abcdef12');
      expect(info.files.single.sha256, 'a' * 64);
      expect(info.builtAt.isUtc, isTrue);
    });

    test('rejects malformed JSON', () {
      expect(() => BuildInfo.parse('{not json'),
          throwsA(isA<ValidationFailure>()));
    });

    test('rejects a bad repo shape', () {
      expect(() => BuildInfo.parse(manifest(repo: 'noslash')),
          throwsA(isA<ValidationFailure>()));
      expect(() => BuildInfo.parse(manifest(repo: 'a/b/c')),
          throwsA(isA<ValidationFailure>()));
    });

    test('rejects a short commit', () {
      expect(() => BuildInfo.parse(manifest(commit: 'abc123')),
          throwsA(isA<ValidationFailure>()));
    });

    test('rejects non-int runId', () {
      expect(() => BuildInfo.parse(manifest(runId: '55')),
          throwsA(isA<ValidationFailure>()));
    });

    test('rejects a manifest listing build-info.json as a file', () {
      expect(
        () => BuildInfo.parse(manifest(files: const [
          {
            'name': 'build-info.json',
            'sizeBytes': 10,
            'sha256':
                'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          },
        ])),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('rejects bad sha256 and negative sizes', () {
      expect(
        () => BuildInfo.parse(manifest(files: const [
          {'name': 'x.zip', 'sizeBytes': 1, 'sha256': 'xyz'},
        ])),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => BuildInfo.parse(manifest(files: const [
          {
            'name': 'x.zip',
            'sizeBytes': -1,
            'sha256':
                'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          },
        ])),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('rejects empty files list', () {
      expect(() => BuildInfo.parse(manifest(files: const [])),
          throwsA(isA<ValidationFailure>()));
    });
  });
}
