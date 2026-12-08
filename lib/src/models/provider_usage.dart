class ProviderUsage {
  const ProviderUsage({
    required this.name,
    this.filePath,
    this.line,
    this.accessKinds = const {},
  });

  final String name;
  final String? filePath;
  final int? line;
  final Set<String> accessKinds;
}
