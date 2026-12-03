enum OutputKind {
  windowsZip,
  androidApk,
}

class ApprovedTarget {
  final int repoId;
  final String owner;
  final String repoName;
  final String workflowPath;
  final String approvedRef;
  final bool supportsPublishRelease;
  final OutputKind outputKind;
  final String? expectedPackageId;
  final String? expectedCertSha256;

  // Non-const: the validation asserts below evaluate method calls and
  // closures, which are not allowed in a const constructor.
  ApprovedTarget({
    required this.repoId,
    required this.owner,
    required this.repoName,
    required this.workflowPath,
    required this.approvedRef,
    required this.supportsPublishRelease,
    required this.outputKind,
    this.expectedPackageId,
    this.expectedCertSha256,
  })  : assert(repoId > 0, 'repoId must be greater than 0'),
        assert(
          workflowPath.endsWith('.yml') || workflowPath.endsWith('.yaml'),
          'workflowPath must end with .yml or .yaml',
        ),
        assert(() {
          if (expectedCertSha256 != null) {
            final normalized = expectedCertSha256.replaceAll(':', '').replaceAll(' ', '').toLowerCase();
            if (normalized.length != 64 || !RegExp(r'^[0-9a-f]{64}$').hasMatch(normalized)) {
              return false;
            }
          }
          return true;
        }(), 'expectedCertSha256 must be 64 hex characters when provided'),
        assert(() {
          if (outputKind == OutputKind.androidApk) {
            return expectedPackageId != null && expectedCertSha256 != null;
          }
          return true;
        }(), 'androidApk requires expectedPackageId and expectedCertSha256'),
        assert(() {
          if (outputKind == OutputKind.windowsZip) {
            return expectedPackageId == null && expectedCertSha256 == null;
          }
          return true;
        }(), 'windowsZip must not have expectedPackageId or expectedCertSha256');

  String get fullName => '$owner/$repoName';

  String? get normalizedCert {
    if (expectedCertSha256 == null) return null;
    return expectedCertSha256!.replaceAll(':', '').replaceAll(' ', '').toLowerCase();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ApprovedTarget &&
          runtimeType == other.runtimeType &&
          repoId == other.repoId &&
          owner == other.owner &&
          repoName == other.repoName &&
          workflowPath == other.workflowPath &&
          approvedRef == other.approvedRef &&
          supportsPublishRelease == other.supportsPublishRelease &&
          outputKind == other.outputKind &&
          expectedPackageId == other.expectedPackageId &&
          normalizedCert == other.normalizedCert;

  @override
  int get hashCode => Object.hash(
        repoId,
        owner,
        repoName,
        workflowPath,
        approvedRef,
        supportsPublishRelease,
        outputKind,
        expectedPackageId,
        normalizedCert,
      );
}

class ApprovedTargetsRegistry {
  final List<ApprovedTarget> targets;

  // Non-const: List.unmodifiable(...) is not a constant expression. The
  // registry defensively copies into an unmodifiable list, so the stored
  // list is unmodifiable by construction whatever callers pass in. (An
  // identity assert against a fresh List.unmodifiable(...) could never
  // hold: List == is identity and the factory always returns a new list.)
  ApprovedTargetsRegistry(List<ApprovedTarget> targets)
      : targets = List.unmodifiable(targets);

  ApprovedTarget? findByRepoId(int repoId) {
    try {
      return targets.firstWhere((t) => t.repoId == repoId);
    } catch (_) {
      return null;
    }
  }

  ApprovedTarget? findByFullName(String fullName) {
    try {
      return targets.firstWhere((t) => t.fullName == fullName);
    } catch (_) {
      return null;
    }
  }
}