import 'package:esso_builder/domain/approved_targets.dart';

/// Production target wiring (T12).
///
/// The values below are PLACEHOLDERS until the coordinator/owner fills them
/// from recorded evidence (see TARGETS-WIRING.md at the repo root):
/// - repoIds come from the GitHub API responses for the two repos (T01/T02
///   handoffs),
/// - apkGalleryCertSha256 is the PUBLIC SHA-256 fingerprint from G0.3.
///
/// Until [productionTargetsWired] is true, the app runs with the empty
/// registry (tests override the provider as before). No fingerprint is
/// invented here — inventing one would silently break every verification.
const bool productionTargetsWired = false;

const int _stepshotRepoId = 0; // TODO(evidence): stepshot repo id (GitHub API)
const int _apkGalleryRepoId = 0; // TODO(evidence): apk-gallery repo id
const String _owner = ''; // TODO(evidence): hosting account owner login
const String _apkGalleryCertSha256 = ''; // TODO(evidence): G0.3 fingerprint

ApprovedTargetsRegistry buildProductionRegistry() {
  if (!productionTargetsWired) {
    return const ApprovedTargetsRegistry([]);
  }
  return ApprovedTargetsRegistry(List.unmodifiable([
    ApprovedTarget(
      repoId: _stepshotRepoId,
      owner: _owner,
      repoName: 'stepshot',
      workflowPath: '.github/workflows/build-windows.yml',
      approvedRef: 'main',
      supportsPublishRelease: true,
      outputKind: OutputKind.windowsZip,
    ),
    ApprovedTarget(
      repoId: _apkGalleryRepoId,
      owner: _owner,
      repoName: 'apk-gallery',
      workflowPath: '.github/workflows/build-android-release.yml',
      approvedRef: 'main',
      supportsPublishRelease: true,
      outputKind: OutputKind.androidApk,
      expectedPackageId: 'com.eslam.apkgallery',
      expectedCertSha256: _apkGalleryCertSha256,
    ),
  ]));
}
