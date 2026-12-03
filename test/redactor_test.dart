import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/security/redactor.dart';

void main() {
  group('Redactor', () {
    test('scrubs each GitHub token family', () {
      expect(Redactor.redact('ghp_abcdefghijklmnopqrstuvwxyz0123456789'), '[REDACTED]');
      expect(Redactor.redact('github_pat_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrst'), '[REDACTED]');
      expect(Redactor.redact('gho_abcdefghijklmnopqrstuvwxyz0123456789'), '[REDACTED]');
      expect(Redactor.redact('ghu_abcdefghijklmnopqrstuvwxyz0123456789'), '[REDACTED]');
      expect(Redactor.redact('ghs_abcdefghijklmnopqrstuvwxyz0123456789'), '[REDACTED]');
      expect(Redactor.redact('ghr_abcdefghijklmnopqrstuvwxyz0123456789'), '[REDACTED]');
    });

    test('scrubs Authorization Bearer header', () {
      const input = 'Authorization: Bearer secret_token_123';
      const expected = 'Authorization: Bearer [REDACTED]';
      expect(Redactor.redact(input), expected);
    });

    test('scrubs PEM private key block', () {
      const input = '''-----BEGIN RSA PRIVATE KEY-----
MIIEpAIBAAKCAQEA...
-----END RSA PRIVATE KEY-----''';
      expect(Redactor.redact(input), '[REDACTED]');
    });

    test('scrubs signed URL parameters', () {
      const input = 'https://example.com?X-Amz-Signature=abc123&X-Amz-Credential=cred&sig=signature&signature=abc123&token=xyz&se=123&st=456&sv=789&sp=rwd&expires=999';
      final result = Redactor.redact(input);
      expect(result, contains('X-Amz-Signature=[REDACTED]'));
      expect(result, contains('X-Amz-Credential=[REDACTED]'));
      expect(result, contains('sig=[REDACTED]'));
      expect(result, contains('signature=[REDACTED]'));
      expect(result, contains('token=[REDACTED]'));
      expect(result, contains('se=[REDACTED]'));
      expect(result, contains('st=[REDACTED]'));
      expect(result, contains('sv=[REDACTED]'));
      expect(result, contains('sp=[REDACTED]'));
      expect(result, contains('expires=[REDACTED]'));
    });

    test('scrubs long valid base64 strings', () {
      final longBase64 = 'SGVsbG8gV29ybGQgVGhpcyBpcyBhIHZlcnkgbG9uZyBiYXNlNjQgZW5jb2RlZCBzdHJpbmcgdGhhdCBzaG91bGQgYmUgcmVkYWN0ZWQ=';
      expect(Redactor.redact(longBase64), '[REDACTED]');
    });

    test('scrubs long hex strings (64+ chars)', () {
      final longHex = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      expect(Redactor.redact(longHex), '[REDACTED]');
    });

    test('leaves benign sentence untouched', () {
      const input = 'This is a normal sentence with no secrets.';
      expect(Redactor.redact(input), input);
    });

    test('redactObject handles nested structures', () {
      final input = {
        'token': 'ghp_abcdefghijklmnopqrstuvwxyz0123456789',
        'nested': ['Authorization: Bearer secret', 'plain text'],
        'set': {'gho_abcdefghijklmnopqrstuvwxyz0123456789', 'safe'},
      };
      final result = Redactor.redactObject(input) as Map;
      expect(result['token'], '[REDACTED]');
      expect(result['nested'], ['Authorization: Bearer [REDACTED]', 'plain text']);
      expect(result['set'], contains('[REDACTED]'));
      expect(result['set'], contains('safe'));
    });
  });
}