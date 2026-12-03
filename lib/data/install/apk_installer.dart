import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/core/errors/failures.dart';

/// Terminal/pending states of a PackageInstaller session (T12). Success is
/// ONLY the installer's own STATUS_SUCCESS — a pending user action is not
/// success and is never presented as such.
sealed class InstallOutcome {
  const InstallOutcome();

  static InstallOutcome fromStatusString(String status) {
    return switch (status) {
      'success' => const InstallSuccess(),
      'pending_user_action' => const InstallPendingUserAction(),
      'failure_aborted' => const InstallFailureAborted(),
      'failure_blocked' => const InstallFailureBlocked(),
      'failure_conflict' => const InstallFailureConflict(),
      'failure_incompatible' => const InstallFailureIncompatible(),
      'failure_invalid' => const InstallFailureInvalid(),
      'failure_storage' => const InstallFailureStorage(),
      _ => const InstallFailureUnknown(),
    };
  }

  bool get isTerminal => this is! InstallPendingUserAction;
}

class InstallSuccess extends InstallOutcome {
  const InstallSuccess();
}

class InstallPendingUserAction extends InstallOutcome {
  const InstallPendingUserAction();
}

class InstallFailureAborted extends InstallOutcome {
  const InstallFailureAborted();
}

class InstallFailureBlocked extends InstallOutcome {
  const InstallFailureBlocked();
}

class InstallFailureConflict extends InstallOutcome {
  const InstallFailureConflict();
}

class InstallFailureIncompatible extends InstallOutcome {
  const InstallFailureIncompatible();
}

class InstallFailureInvalid extends InstallOutcome {
  const InstallFailureInvalid();
}

class InstallFailureStorage extends InstallOutcome {
  const InstallFailureStorage();
}

class InstallFailureUnknown extends InstallOutcome {
  const InstallFailureUnknown();
}

abstract interface class ApkInstaller {
  Future<bool> canRequestInstalls();
  Future<void> openInstallSettings();

  /// Emits [InstallPendingUserAction] first (when the system installer needs
  /// the user), then exactly one terminal outcome.
  Stream<InstallOutcome> install(String apkPath);
}

final apkInstallerProvider = Provider<ApkInstaller>((ref) {
  return MethodChannelApkInstaller();
});

class MethodChannelApkInstaller implements ApkInstaller {
  static const MethodChannel _method =
      MethodChannel('esso_builder/apk_installer');
  static const EventChannel _events =
      EventChannel('esso_builder/apk_installer_events');

  @override
  Future<bool> canRequestInstalls() async {
    try {
      return await _method.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
    } on MissingPluginException {
      throw const ServerFailure();
    }
  }

  @override
  Future<void> openInstallSettings() async {
    try {
      await _method.invokeMethod<void>('openInstallSettings');
    } on MissingPluginException {
      throw const ServerFailure();
    }
  }

  @override
  Stream<InstallOutcome> install(String apkPath) async* {
    final String initial;
    try {
      initial = await _method.invokeMethod<String>('installApk', {
            'path': apkPath,
          }) ??
          'failure_unknown';
    } on MissingPluginException {
      throw const ServerFailure();
    } on PlatformException {
      yield const InstallFailureUnknown();
      return;
    }
    final first = InstallOutcome.fromStatusString(initial);
    yield first;
    if (first.isTerminal) return;
    // Wait for the terminal status broadcast from the installer session.
    await for (final event in _events.receiveBroadcastStream()) {
      if (event is String) {
        final outcome = InstallOutcome.fromStatusString(event);
        yield outcome;
        if (outcome.isTerminal) return;
      }
    }
  }
}
