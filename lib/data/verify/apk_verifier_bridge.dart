import 'package:flutter/services.dart';
import 'package:esso_builder/core/errors/failures.dart';

class ApkCertInfo {
  final String packageName;
  final String certSha256; // normalized: lowercase hex, no separators
  final bool singleSigner;
  final int versionCode;

  const ApkCertInfo({
    required this.packageName,
    required this.certSha256,
    required this.singleSigner,
    required this.versionCode,
  });
}

/// Reads an APK's package id + signer certificate via the platform
/// (PackageManager on the ARCHIVE file — never installs anything).
abstract interface class ApkVerifierBridge {
  Future<ApkCertInfo> verifyApk(String path);
}

class MethodChannelApkVerifierBridge implements ApkVerifierBridge {
  static const MethodChannel _channel =
      MethodChannel('esso_builder/apk_verifier');

  @override
  Future<ApkCertInfo> verifyApk(String path) async {
    final Map<dynamic, dynamic> result;
    try {
      result = await _channel.invokeMethod('verifyApk', {'path': path});
    } on MissingPluginException {
      throw const ServerFailure();
    } on PlatformException {
      throw const ValidationFailure();
    }
    return ApkCertInfo(
      packageName: result['packageName'] as String,
      certSha256: (result['certSha256'] as String).toLowerCase(),
      singleSigner: result['singleSigner'] as bool,
      versionCode: (result['versionCode'] as num).toInt(),
    );
  }
}
