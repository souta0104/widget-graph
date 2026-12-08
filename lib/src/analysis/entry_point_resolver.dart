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

EntryPointResolution resolveFile(String filePath, {String? className}) {
  final locations = findClassDeclarations(filePath);
  if (className != null) return _resolveClassName(locations, className);
  return ResolvedRoots(
    locations.where((loc) => _isPublic(loc.className)).toList(),
  );
}

EntryPointResolution resolveWidget(String libRootDir, String className) =>
    _resolveClassName(_allClassLocations(libRootDir), className);

EntryPointResolution _resolveClassName(
  List<ClassLocation> locations,
  String className,
) {
  final candidates = locations
      .where((loc) => loc.className == className)
      .toList();

  if (candidates.isEmpty) return WidgetNotFound(className);
  if (candidates.length > 1) {
    return AmbiguousWidgetName(
      className,
      candidates.map((c) => c.filePath).toList(),
    );
  }
  return ResolvedRoots(candidates);
}
