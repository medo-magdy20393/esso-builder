import 'dart:convert';

import 'package:esso_builder/core/errors/failures.dart';

class BuildInfoFile {
  final String name;
  final int sizeBytes;
  final String sha256;

  const BuildInfoFile({
    required this.name,
    required this.sizeBytes,
    required this.sha256,
  });
}

/// Strict parser for the plan's build-info.json schema (T11). Anything that
/// does not match the schema exactly is a [ValidationFailure] — a manifest
/// is evidence, and loose evidence is no evidence.
class BuildInfo {
  final String repo;
  final String commit;
  final String ref;
  final int runId;
  final int runNumber;
  final int runAttempt;
  final DateTime builtAt;
  final Map<String, String> tools;
  final List<BuildInfoFile> files;

  const BuildInfo({
    required this.repo,
    required this.commit,
    required this.ref,
    required this.runId,
    required this.runNumber,
    required this.runAttempt,
    required this.builtAt,
    required this.tools,
    required this.files,
  });

  static final RegExp _repoPattern = RegExp(r'^[^/\s]+/[^/\s]+$');
  static final RegExp _commitPattern = RegExp(r'^[0-9a-fA-F]{40}$');
  static final RegExp _sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');

  factory BuildInfo.parse(String jsonText) {
    final Object? decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (_) {
      throw const ValidationFailure();
    }
    if (decoded is! Map<String, dynamic>) throw const ValidationFailure();
    final json = decoded;

    final repo = json['repo'];
    if (repo is! String || !_repoPattern.hasMatch(repo)) {
      throw const ValidationFailure();
    }
    final commit = json['commit'];
    if (commit is! String || !_commitPattern.hasMatch(commit)) {
      throw const ValidationFailure();
    }
    final ref = json['ref'];
    if (ref is! String || ref.isEmpty) throw const ValidationFailure();

    int requireInt(String key) {
      final value = json[key];
      if (value is! int) throw const ValidationFailure();
      return value;
    }

    final builtAtRaw = json['builtAt'];
    if (builtAtRaw is! String) throw const ValidationFailure();
    final builtAt = DateTime.tryParse(builtAtRaw);
    if (builtAt == null) throw const ValidationFailure();

    final toolsRaw = json['tools'];
    if (toolsRaw is! Map<String, dynamic>) throw const ValidationFailure();
    final tools = <String, String>{};
    for (final entry in toolsRaw.entries) {
      if (entry.value is! String) throw const ValidationFailure();
      tools[entry.key] = entry.value as String;
    }

    final filesRaw = json['files'];
    if (filesRaw is! List || filesRaw.isEmpty) {
      throw const ValidationFailure();
    }
    final files = <BuildInfoFile>[];
    for (final raw in filesRaw) {
      if (raw is! Map<String, dynamic>) throw const ValidationFailure();
      final name = raw['name'];
      final size = raw['sizeBytes'];
      final sha = raw['sha256'];
      if (name is! String || name.isEmpty) throw const ValidationFailure();
      if (name == 'build-info.json') throw const ValidationFailure();
      if (size is! int || size < 0) throw const ValidationFailure();
      if (sha is! String || !_sha256Pattern.hasMatch(sha)) {
        throw const ValidationFailure();
      }
      files.add(BuildInfoFile(
          name: name, sizeBytes: size, sha256: sha.toLowerCase()));
    }

    return BuildInfo(
      repo: repo,
      commit: commit.toLowerCase(),
      ref: ref,
      runId: requireInt('runId'),
      runNumber: requireInt('runNumber'),
      runAttempt: requireInt('runAttempt'),
      builtAt: builtAt.toUtc(),
      tools: tools,
      files: files,
    );
  }
}
