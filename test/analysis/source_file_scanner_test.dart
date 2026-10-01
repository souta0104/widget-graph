import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/analysis/source_file_scanner.dart';

void main() {
  final scanTargetDir = p.normalize(
    p.join(Directory.current.path, 'test/fixtures/scan_target'),
  );

  test('listDartFiles excludes generated files', () {
    final files = listDartFiles(scanTargetDir);

    expect(files, isNot(contains(contains('generated.g.dart'))));
    expect(files.where((f) => f.endsWith('public_widget.dart')), hasLength(1));
    expect(files.where((f) => f.endsWith('private_widget_a.dart')), hasLength(1));
    expect(files.where((f) => f.endsWith('private_widget_b.dart')), hasLength(1));
  });

  test('findClassDeclarations finds top-level class name and file path', () {
    final filePath = p.join(scanTargetDir, 'public_widget.dart');
    final locations = findClassDeclarations(filePath);

    expect(locations, hasLength(1));
    expect(locations.single.className, 'PublicWidgetA');
    expect(locations.single.filePath, filePath);
  });

  test('same private class name across two files are both discoverable', () {
    final fileA = p.join(scanTargetDir, 'private_widget_a.dart');
    final fileB = p.join(scanTargetDir, 'private_widget_b.dart');

    final locationsA = findClassDeclarations(fileA);
    final locationsB = findClassDeclarations(fileB);

    expect(locationsA.single.className, '_SharedName');
    expect(locationsB.single.className, '_SharedName');
    expect(locationsA.single.filePath, isNot(locationsB.single.filePath));
  });
}
