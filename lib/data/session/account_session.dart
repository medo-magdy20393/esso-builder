import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/core/errors/failures.dart';
import 'package:esso_builder/core/settings/settings_provider.dart';
import 'package:esso_builder/core/storage/secret_store.dart';
import 'package:esso_builder/data/github/github_client.dart';
import 'package:esso_builder/data/github/github_models.dart';

/// Session lifecycle (T07). The full token exists ONLY in the [SecretStore]
/// (keystore-backed) and in the in-memory [AccountCache]. It is never written
/// to SharedPreferences, logs, or analytics.
sealed class SessionState {
  const SessionState();
}

class SessionSignedOut extends SessionState {
  const SessionSignedOut();
}

class SessionSigningIn extends SessionState {
  const SessionSigningIn();
}

class SessionSignedIn extends SessionState {
  final GitHubUser user;
  final int generation;
  const SessionSignedIn({required this.user, required this.generation});
}

/// In-memory token cache bound to (accountId, sessionGeneration). Advancing
/// the generation instantly invalidates every resolver/client bound to the
/// old one — they receive null and fail as [UnauthenticatedFailure].
class AccountCache {
  String? _token;
  int? _accountId;
  int _generation = 0;

  int get generation => _generation;
  int? get accountId => _accountId;

  void bind({required int accountId, required String token}) {
    _accountId = accountId;
    _token = token;
  }

  String? tokenFor(GitHubTokenContext context) {
    if (context.accountId == _accountId &&
        context.sessionGeneration == _generation) {
      return _token;
    }
    return null;
  }

  /// Advances the generation and drops the cached token. Call this BEFORE
  /// wiping storage on logout so in-flight work fails immediately.
  int advanceGeneration() {
    _generation++;
    _token = null;
    return _generation;
  }

  void clear() {
    _token = null;
    _accountId = null;
  }
}

typedef CandidateValidator = Future<GitHubUser> Function(String token);
typedef GitHubClientFactory = GitHubClient Function(
    TokenResolver resolver, GitHubTokenContext context);

final accountCacheProvider = Provider<AccountCache>((ref) => AccountCache());

final sessionControllerProvider =
    StateNotifierProvider<SessionController, SessionState>((ref) {
  return SessionController(
    store: ref.watch(secretStoreProvider),
    cache: ref.watch(accountCacheProvider),
  );
});

final activeGitHubClientProvider = Provider<GitHubClient?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  if (state is SessionSignedIn) {
    return ref.watch(sessionControllerProvider.notifier).activeClient;
  }
  return null;
});

class SessionController extends StateNotifier<SessionState> {
  static const String tokenKey = 'github_pat';
  static const String accountIdKey = 'github_account_id';
  static const String accountLoginKey = 'github_account_login';

  final SecretStore _store;
  final AccountCache cache;
  final CandidateValidator _validateCandidate;
  final GitHubClientFactory _clientFactory;

  GitHubClient? _activeClient;
  GitHubClient? get activeClient => _activeClient;

  SessionController({
    required SecretStore store,
    required this.cache,
    CandidateValidator? candidateValidator,
    GitHubClientFactory? clientFactory,
  })  : _store = store,
        _clientFactory = clientFactory ??
            ((resolver, context) =>
                GitHubClient(tokenResolver: resolver, context: context)),
        _validateCandidate = candidateValidator ??
            ((token) => GitHubClient(
                  tokenResolver: (_) async => null,
                  context: const GitHubTokenContext(
                      accountId: 0, sessionGeneration: 0),
                ).validateCandidateToken(token)),
        super(const SessionSignedOut());

  TokenResolver get _resolver => (context) async => cache.tokenFor(context);

  /// Cold start: validate any stored token against GET /user before trusting
  /// it. A 401 deletes the stored token; a network failure keeps it for the
  /// next launch but stays signed out.
  Future<void> restore() async {
    final stored = await _store.read(tokenKey);
    if (stored == null || stored.isEmpty) {
      state = const SessionSignedOut();
      return;
    }
    state = const SessionSigningIn();
    try {
      final user = await _validateCandidate(stored);
      _establishSession(user, stored);
    } on UnauthenticatedFailure {
      await _store.delete(tokenKey);
      await _store.delete(accountIdKey);
      await _store.delete(accountLoginKey);
      cache.clear();
      state = const SessionSignedOut();
    } on Failure {
      state = const SessionSignedOut();
    }
  }

  Future<void> signIn(String candidateToken) async {
    final token = candidateToken.trim();
    if (token.isEmpty) throw const ValidationFailure();
    state = const SessionSigningIn();
    try {
      final user = await _validateCandidate(token);
      await _store.write(tokenKey, token);
      await _store.write(accountIdKey, user.id.toString());
      await _store.write(accountLoginKey, user.login);
      _establishSession(user, token);
    } on Failure {
      state = const SessionSignedOut();
      rethrow;
    }
  }

  /// Token rotation for the SAME account (G0.4). A token belonging to a
  /// different account is rejected.
  Future<void> updateToken(String candidateToken) async {
    final current = state;
    if (current is! SessionSignedIn) throw const UnauthenticatedFailure();
    final token = candidateToken.trim();
    if (token.isEmpty) throw const ValidationFailure();
    final user = await _validateCandidate(token);
    if (user.id != current.user.id) throw const ValidationFailure();
    await _store.write(tokenKey, token);
    _establishSession(user, token);
  }

  Future<void> logout() async {
    // Invalidate in-flight work FIRST, then wipe.
    cache.advanceGeneration();
    cache.clear();
    _activeClient = null;
    await _store.delete(tokenKey);
    await _store.delete(accountIdKey);
    await _store.delete(accountLoginKey);
    state = const SessionSignedOut();
  }

  void _establishSession(GitHubUser user, String token) {
    final generation = cache.advanceGeneration();
    cache.bind(accountId: user.id, token: token);
    _activeClient = _clientFactory(
      _resolver,
      GitHubTokenContext(
          accountId: user.id, sessionGeneration: generation),
    );
    state = SessionSignedIn(user: user, generation: generation);
  }
}
