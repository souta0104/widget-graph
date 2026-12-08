class ProviderUsage {
  const ProviderUsage({
    required this.name,
    this.filePath,
    this.line,
    this.sourcePath,
    this.sourceLine,
    this.accessKinds = const {},
  });

  String get key => '$filePath#$name';

  final String name;
  final String? filePath;
  final int? line;
  final String? sourcePath;
  final int? sourceLine;
  final Set<String> accessKinds;
}
