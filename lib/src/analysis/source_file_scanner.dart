import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

class ClassLocation {
  const ClassLocation({required this.className, required this.filePath});

  final String className;
  final String filePath;
}

List<String> listDartFiles(String rootDir) {
  final dir = Directory(rootDir);
  if (!dir.existsSync()) return const [];

  final files = dir
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => f.path)
      .where((path) => path.endsWith('.dart'))
      .where((path) => !path.endsWith('.g.dart'))
      .where((path) => !path.endsWith('.freezed.dart'))
      .toList();

  files.sort();
  return files;
}

List<ClassLocation> findClassDeclarations(String filePath) {
  final content = File(filePath).readAsStringSync();
  final parseResult = parseString(
    content: content,
    featureSet: FeatureSet.latestLanguageVersion(),
    path: filePath,
  );

  return [
    for (final decl in parseResult.unit.declarations)
      if (decl is ClassDeclaration)
        ClassLocation(
          className: decl.namePart.typeName.lexeme,
          filePath: filePath,
        ),
  ];
}
