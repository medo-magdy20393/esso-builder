class HostAllowlist {
  final Set<String> exactHosts;
  final List<String> wildcardSuffixes;

  const HostAllowlist({
    required this.exactHosts,
    required this.wildcardSuffixes,
  });

  factory HostAllowlist.defaultAllowlist() {
    return const HostAllowlist(
      exactHosts: {
        'github.com',
        'objects.githubusercontent.com',
        'release-assets.githubusercontent.com',
      },
      wildcardSuffixes: ['.actions.githubusercontent.com'],
    );
  }

  bool allows(Uri uri) {
    if (uri.scheme != 'https') {
      return false;
    }
    if (uri.hasPort && uri.port != 443) {
      return false;
    }

    final host = uri.host.toLowerCase();

    if (exactHosts.contains(host)) {
      return true;
    }

    for (final suffix in wildcardSuffixes) {
      if (host.endsWith(suffix)) {
        final prefix = host.substring(0, host.length - suffix.length);
        if (prefix.isNotEmpty) {
          return true;
        }
      }
    }

    return false;
  }

  HostAllowlist withAdditionalHosts({
    Set<String> additionalExactHosts = const {},
    List<String> additionalWildcardSuffixes = const [],
  }) {
    return HostAllowlist(
      exactHosts: {...exactHosts, ...additionalExactHosts},
      wildcardSuffixes: [...wildcardSuffixes, ...additionalWildcardSuffixes],
    );
  }
}

final downloadHostAllowlistProvider = HostAllowlist.defaultAllowlist();