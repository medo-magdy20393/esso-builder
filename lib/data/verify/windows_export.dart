import 'package:flutter/services.dart';
import 'package:esso_builder/core/errors/failures.dart';

/// Exports a verified Windows ZIP via the system document picker (SAF),
/// streaming on the native side — the file is never loaded into memory.
/// The ZIP is for the owner's Windows PC; it is never installed on Android.
class WindowsExporter {
  static const MethodChannel _channel = MethodChannel('esso_builder/saf_export');

  Future<void> exportViaSaf({
    required String sourcePath,
    required String fileName,
  }) async {
    final bool ok;
    try {
      ok = await _channel.invokeMethod<bool>('exportFile', {
            'sourcePath': sourcePath,
            'fileName': fileName,
          }) ??
          false;
    } on MissingPluginException {
      throw const ServerFailure();
    } on PlatformException {
      throw const ServerFailure();
    }
    if (!ok) throw const ValidationFailure();
  }
}
