import 'package:esso_builder/domain/approved_targets.dart';

/// Production target wiring (T12) — wired 2026-12-06 from recorded evidence
/// (see TARGETS-WIRING.md at the repo root):
/// - owner + repoIds come from the GitHub API for the hosting account
///   medo-magdy20393 (account id 364006789; repos created 2026-12-02),
/// - cert fingerprints are the PUBLIC SHA-256 values from G0.3, each proven
///   by its release sign job: apk-gallery run 47085528217 (2026-12-03),
///   esso-builder run 47407012437 (2026-12-04).
///
/// stepshot is NOT wired here: it lives on eslammagdy2020, which the app
/// account's fine-grained PAT cannot reach. It stays a PC/web build until
/// the repos are migrated to one account.
const bool productionTargetsWired = true;

const int _apkGalleryRepoId = 1480896482;
const int _essoBuilderRepoId = 1480896810;
const String _owner = 'medo-magdy20393';
const String _apkGalleryCertSha256 =
    'D5:CE:4F:1D:EC:DE:D3:43:AA:72:0A:F5:68:7F:FE:80:77:F9:0F:C2:AE:2C:F0:9B:61:00:38:DA:1C:78:AE:56';
const String _essoBuilderCertSha256 =
    'CD:F6:3B:47:E0:B4:C2:53:3A:E3:74:55:C3:38:91:B2:30:69:03:8C:90:59:8A:60:4D:01:13:0E:6C:B5:D8:68';

ApprovedTargetsRegistry buildProductionRegistry() {
  if (!productionTargetsWired) {
    return ApprovedTargetsRegistry(const []);
  }
  return ApprovedTargetsRegistry(List.unmodifiable([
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
    ApprovedTarget(
      repoId: _essoBuilderRepoId,
      owner: _owner,
      repoName: 'esso-builder',
      workflowPath: '.github/workflows/build-android-release.yml',
      approvedRef: 'main',
      supportsPublishRelease: true,
      outputKind: OutputKind.androidApk,
      expectedPackageId: 'com.eslam.ghbuilder',
      expectedCertSha256: _essoBuilderCertSha256,
    ),
  ]));
}
