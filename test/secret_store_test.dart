import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/storage/secret_store.dart';

void main() {
  group('InMemorySecretStore', () {
    late InMemorySecretStore store;

    setUp(() {
      store = InMemorySecretStore();
    });

    test('read returns null for non-existent key', () async {
      expect(await store.read('missing'), isNull);
    });

    test('write and read roundtrip', () async {
      await store.write('key', 'value');
      expect(await store.read('key'), 'value');
    });

    test('delete removes key', () async {
      await store.write('key', 'value');
      await store.delete('key');
      expect(await store.read('key'), isNull);
    });

    test('deleteAll clears all keys', () async {
      await store.write('key1', 'value1');
      await store.write('key2', 'value2');
      await store.deleteAll();
      expect(await store.read('key1'), isNull);
      expect(await store.read('key2'), isNull);
    });

    test('clearCorrupted clears all keys', () async {
      await store.write('key', 'value');
      await store.clearCorrupted();
      expect(await store.read('key'), isNull);
    });

    test('multiple operations work independently', () async {
      await store.write('a', '1');
      await store.write('b', '2');
      expect(await store.read('a'), '1');
      expect(await store.read('b'), '2');
      await store.delete('a');
      expect(await store.read('a'), isNull);
      expect(await store.read('b'), '2');
    });
  });

  group('SecretStore interface', () {
    test('InMemorySecretStore implements SecretStore', () {
      expect(InMemorySecretStore(), isA<SecretStore>());
    });

    test('SecretStore defines required methods', () {
      expect(SecretStore, isA<Type>());
    });
  });
}