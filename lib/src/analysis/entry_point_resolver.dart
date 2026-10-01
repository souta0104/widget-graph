import 'source_file_scanner.dart';

sealed class EntryPointResolution {}

class ResolvedRoots extends EntryPointResolution {
  ResolvedRoots(this.roots);
  final List<ClassLocation> roots;
}

class AmbiguousWidgetName extends EntryPointResolution {
  AmbiguousWidgetName(this.className, this.candidateFilePaths);
  final String className;
  final List<String> candidateFilePaths;
}

class WidgetNotFound extends EntryPointResolution {
  WidgetNotFound(this.className);
  final String className;
}

bool _isPublic(String className) => !className.startsWith('_');

List<ClassLocation> _allClassLocations(String rootDir) {
  final locations = <ClassLocation>[];
  for (final file in listDartFiles(rootDir)) {
    locations.addAll(findClassDeclarations(file));
  }
  return locations;
}

EntryPointResolution resolveAll(String libRootDir) {
  final publicRoots = _allClassLocations(libRootDir)
      .where((loc) => _isPublic(loc.className))
      .toList();
  return ResolvedRoots(publicRoots);
}

EntryPointResolution resolveDir(String targetDir) {
  return resolveAll(targetDir);
}

EntryPointResolution resolveWidget(
  String libRootDir,
  String className, {
  String? filePath,
}) {
  var candidates = _allClassLocations(libRootDir)
      .where((loc) => loc.className == className)
      .toList();

  if (filePath != null) {
    candidates = candidates.where((loc) => loc.filePath == filePath).toList();
  }

  if (candidates.isEmpty) return WidgetNotFound(className);
  if (candidates.length > 1) {
    return AmbiguousWidgetName(
      className,
      candidates.map((c) => c.filePath).toList(),
    );
  }
  return ResolvedRoots(candidates);
}
