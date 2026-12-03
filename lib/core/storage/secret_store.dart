import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:esso_builder/core/errors/failures.dart';

abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
  Future<void> clearCorrupted();
}

class FlutterSecureStorageSecretStore implements SecretStore {
  static const AndroidOptions _androidOptions = AndroidOptions(
    encryptedSharedPreferences: true,
  );

  final FlutterSecureStorage _storage;

  FlutterSecureStorageSecretStore()
      : _storage = const FlutterSecureStorage(aOptions: _androidOptions);

  static bool isKeystoreCorruption(Object error) {
    if (error is PlatformException) {
      final message = error.message?.toLowerCase() ?? '';
      return message.contains('badpaddingexception') ||
          message.contains('aeadbadtagexception');
    }
    return false;
  }

  Future<void> _handleCorruption(Object error, String operation) async {
    if (isKeystoreCorruption(error)) {
      await clearCorrupted();
      throw StorageCorruptedFailure();
    }
    // Non-corruption errors fall through: each caller's catch block
    // rethrows the original error after this returns.
  }

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      await _handleCorruption(e, 'read');
      rethrow;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      await _handleCorruption(e, 'write');
      rethrow;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (e) {
      await _handleCorruption(e, 'delete');
      rethrow;
    }
  }

  @override
  Future<void> deleteAll() async {
    try {
      await _storage.deleteAll();
    } catch (e) {
      await _handleCorruption(e, 'deleteAll');
      rethrow;
    }
  }

  @override
  Future<void> clearCorrupted() async {
    await _storage.deleteAll();
  }
}

class InMemorySecretStore implements SecretStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _data.clear();
  }

  @override
  Future<void> clearCorrupted() async {
    _data.clear();
  }
}