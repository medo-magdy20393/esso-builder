import 'package:flutter_test/flutter_test.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/core/storage/secret_store.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/github_models.dart';
import 'package:esso_builder/data/session/account_session.dart';

SessionController _controller(
  InMemorySecretStore store,
  AccountCache cache, {
  required Map<String, GitHubUser> tokens,
}) {
  return SessionController(
    store: store,
    cache: cache,
    candidateValidator: (token) async {
      final user = tokens[token];
      if (user == null) throw const UnauthenticatedFailure();
      return user;
    },
  );
}

const _userA = GitHubUser(id: 42, login: 'octo-a');
const _userB = GitHubUser(id: 77, login: 'octo-b');

void main() {
  group('AccountCache binding', () {
    test('token resolves only for the exact (accountId, generation)', () {
      final cache = AccountCache();
      cache.bind(accountId: 42, token: 'tok');
      expect(
          cache.tokenFor(
              const GitHubTokenContext(accountId: 42, sessionGeneration: 0)),
          'tok');
      expect(
          cache.tokenFor(
              const GitHubTokenContext(accountId: 43, sessionGeneration: 0)),
          isNull);
      expect(
          cache.tokenFor(
              const GitHubTokenContext(accountId: 42, sessionGeneration: 1)),
          isNull);
    });

    test('advanceGeneration invalidates the old binding', () {
      final cache = AccountCache();
      cache.bind(accountId: 42, token: 'tok');
      final gen = cache.advanceGeneration();
      expect(gen, 1);
      expect(
          cache.tokenFor(
              const GitHubTokenContext(accountId: 42, sessionGeneration: 0)),
          isNull);
    });
  });

  group('SessionController', () {
    test('signIn validates, persists, and signs in', () async {
      final store = InMemorySecretStore();
      final cache = AccountCache();
      final c = _controller(store, cache, tokens: {'good': _userA});
      await c.signIn('good');
      expect(c.state, isA<SessionSignedIn>());
      expect((c.state as SessionSignedIn).user.login, 'octo-a');
      expect(await store.read(SessionController.tokenKey), 'good');
      expect(c.activeClient, isNotNull);
      // The active client's resolver context must resolve the token.
      expect(
          cache.tokenFor(GitHubTokenContext(
              accountId: 42,
              sessionGeneration: (c.state as SessionSignedIn).generation)),
          'good');
    });

    test('signIn with a bad token persists nothing', () async {
      final store = InMemorySecretStore();
      final c = _controller(store, AccountCache(), tokens: {'good': _userA});
      await expectLater(
          c.signIn('bad'), throwsA(isA<UnauthenticatedFailure>()));
      expect(c.state, isA<SessionSignedOut>());
      expect(await store.read(SessionController.tokenKey), isNull);
    });

    test('logout invalidates in-flight binding before wiping storage',
        () async {
      final store = InMemorySecretStore();
      final cache = AccountCache();
      final c = _controller(store, cache, tokens: {'good': _userA});
      await c.signIn('good');
      final gen = (c.state as SessionSignedIn).generation;
      await c.logout();
      expect(c.state, isA<SessionSignedOut>());
      expect(await store.read(SessionController.tokenKey), isNull);
      expect(
          cache.tokenFor(
              GitHubTokenContext(accountId: 42, sessionGeneration: gen)),
          isNull);
      expect(cache.generation, greaterThan(gen));
    });

    test('restore signs in with a valid stored token', () async {
      final store = InMemorySecretStore();
      await store.write(SessionController.tokenKey, 'good');
      final c = _controller(store, AccountCache(), tokens: {'good': _userA});
      await c.restore();
      expect(c.state, isA<SessionSignedIn>());
    });

    test('restore with a revoked token deletes it and signs out', () async {
      final store = InMemorySecretStore();
      await store.write(SessionController.tokenKey, 'revoked');
      final c = _controller(store, AccountCache(), tokens: {'good': _userA});
      await c.restore();
      expect(c.state, isA<SessionSignedOut>());
      expect(await store.read(SessionController.tokenKey), isNull);
    });

    test('updateToken rotates for the same account only', () async {
      final store = InMemorySecretStore();
      final cache = AccountCache();
      final c = _controller(store, cache,
          tokens: {'good': _userA, 'good2': _userA, 'other': _userB});
      await c.signIn('good');
      final genBefore = (c.state as SessionSignedIn).generation;
      await c.updateToken('good2');
      expect((c.state as SessionSignedIn).generation,
          greaterThan(genBefore));
      expect(await store.read(SessionController.tokenKey), 'good2');
      await expectLater(
          c.updateToken('other'), throwsA(isA<ValidationFailure>()));
    });
  });
}
