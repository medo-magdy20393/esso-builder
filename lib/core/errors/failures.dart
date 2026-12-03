sealed class Failure {
  const Failure();
  String get localizationKey;
}

class UnauthenticatedFailure extends Failure {
  const UnauthenticatedFailure();
  @override
  String get localizationKey => 'errorUnauthenticated';
}

class ForbiddenFailure extends Failure {
  final bool missingActionsWriteHint;
  const ForbiddenFailure({this.missingActionsWriteHint = false});
  @override
  String get localizationKey => missingActionsWriteHint ? 'errorForbiddenMissingActionsWrite' : 'errorForbidden';
}

class NotFoundFailure extends Failure {
  const NotFoundFailure();
  @override
  String get localizationKey => 'errorNotFound';
}

class RateLimitFailure extends Failure {
  final Duration? retryAfter;
  const RateLimitFailure({this.retryAfter});
  @override
  String get localizationKey => retryAfter != null ? 'errorRateLimitRetryAfter' : 'errorRateLimit';
}

class ValidationFailure extends Failure {
  const ValidationFailure();
  @override
  String get localizationKey => 'errorValidation';
}

class ConflictFailure extends Failure {
  const ConflictFailure();
  @override
  String get localizationKey => 'errorConflict';
}

class NetworkFailure extends Failure {
  final bool isTimeout;
  const NetworkFailure({this.isTimeout = false});
  @override
  String get localizationKey => isTimeout ? 'errorNetworkTimeout' : 'errorNetwork';
}

class ServerFailure extends Failure {
  final int? statusCode;
  const ServerFailure({this.statusCode});
  @override
  String get localizationKey => 'errorServer';
}

class StorageFailure extends Failure {
  const StorageFailure();
  @override
  String get localizationKey => 'errorStorage';
}

class StorageCorruptedFailure extends Failure {
  const StorageCorruptedFailure();
  @override
  String get localizationKey => 'errorStorageCorrupted';
}

class DownloadCancelledFailure extends Failure {
  const DownloadCancelledFailure();
  @override
  String get localizationKey => 'downloadCancelled';
}