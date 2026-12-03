import 'dart:convert';

class Redactor {
  static const String _redacted = '[REDACTED]';

  static String redact(String input) {
    if (input.isEmpty) return input;

    String result = input;

    result = _redactGitHubTokens(result);
    result = _redactAuthorizationHeaders(result);
    result = _redactPemKeys(result);
    result = _redactSignedUrlParams(result);
    result = _redactLongBase64(result);
    result = _redactLongHex(result);

    return result;
  }

  static String _redactGitHubTokens(String input) {
    final patterns = [
      RegExp(r'ghp_[A-Za-z0-9]{36,}'),
      RegExp(r'github_pat_[A-Za-z0-9_]{82,}'),
      RegExp(r'gho_[A-Za-z0-9]{36,}'),
      RegExp(r'ghu_[A-Za-z0-9]{36,}'),
      RegExp(r'ghs_[A-Za-z0-9]{36,}'),
      RegExp(r'ghr_[A-Za-z0-9]{36,}'),
    ];

    var result = input;
    for (final pattern in patterns) {
      result = result.replaceAllMapped(pattern, (match) => _redacted);
    }
    return result;
  }

  static String _redactAuthorizationHeaders(String input) {
    return input.replaceAllMapped(
      RegExp(r'Authorization:\s*Bearer\s+[^\s]+', caseSensitive: false),
      (match) => 'Authorization: Bearer $_redacted',
    );
  }

  static String _redactPemKeys(String input) {
    return input.replaceAllMapped(
      RegExp(r'-----BEGIN [A-Z ]+PRIVATE KEY-----.*?-----END [A-Z ]+PRIVATE KEY-----', dotAll: true),
      (match) => _redacted,
    );
  }

  static String _redactSignedUrlParams(String input) {
    final paramNames = [
      'X-Amz-Signature',
      'X-Amz-Credential',
      'sig',
      'signature',
      'token',
      'se',
      'st',
      'sv',
      'sp',
      'expires',
    ];

    var result = input;
    for (final param in paramNames) {
      result = result.replaceAllMapped(
        RegExp(r'([?&])' + RegExp.escape(param) + r'=([^&]+)'),
        (match) => '${match.group(1)}$param=$_redacted',
      );
    }
    return result;
  }

  static String _redactLongBase64(String input) {
    return input.replaceAllMapped(
      RegExp(r'[A-Za-z0-9+/]{40,}={0,2}'),
      (match) {
        try {
          base64Decode(match.group(0)!);
          return _redacted;
        } catch (_) {
          return match.group(0)!;
        }
      },
    );
  }

  static String _redactLongHex(String input) {
    return input.replaceAllMapped(
      RegExp(r'[0-9a-fA-F]{64,}'),
      (match) => _redacted,
    );
  }

  static Object? redactObject(Object? object) {
    if (object == null) return null;
    if (object is String) return redact(object);
    if (object is Map) {
      final redactedMap = <Object, Object?>{};
      object.forEach((key, value) {
        redactedMap[key] = redactObject(value);
      });
      return redactedMap;
    }
    if (object is List) {
      return object.map(redactObject).toList();
    }
    if (object is Set) {
      return object.map(redactObject).toSet();
    }
    return object;
  }
}