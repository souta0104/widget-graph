import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/analysis/entry_point_resolver.dart';

void main() {
  final scanTargetDir = p.normalize(
    p.join(Directory.current.path, 'test/fixtures/scan_target'),
  );

  test('resolveAll returns only public top-level classes', () {
    final resolution = resolveAll(scanTargetDir);

    expect(resolution, isA<ResolvedRoots>());
    final roots = (resolution as ResolvedRoots).roots;
    final classNames = roots.map((r) => r.className).toList();

    expect(classNames, contains('PublicWidgetA'));
    expect(classNames, contains('NestedPublicWidget'));
    expect(classNames, isNot(contains('_SharedName')));
    expect(classNames, isNot(contains('ShouldBeExcluded')));
  });

  test('resolveDir restricts roots to the given directory', () {
    final nestedDir = p.join(scanTargetDir, 'nested');
    final resolution = resolveDir(nestedDir);

    expect(resolution, isA<ResolvedRoots>());
    final roots = (resolution as ResolvedRoots).roots;
    expect(roots.map((r) => r.className), ['NestedPublicWidget']);
  });

  test('resolveWidget finds a unique public class by name', () {
    final resolution = resolveWidget(scanTargetDir, 'PublicWidgetA');

    expect(resolution, isA<ResolvedRoots>());
    final roots = (resolution as ResolvedRoots).roots;
    expect(roots, hasLength(1));
    expect(roots.single.className, 'PublicWidgetA');
  });

  test('resolveWidget reports ambiguity for duplicate private class names', () {
    final resolution = resolveWidget(scanTargetDir, '_SharedName');

    expect(resolution, isA<AmbiguousWidgetName>());
    final ambiguous = resolution as AmbiguousWidgetName;
    expect(ambiguous.candidateFilePaths, hasLength(2));
  });

  test('resolveFile limits name lookup to the given file', () {
    final targetFile = p.join(scanTargetDir, 'private_widget_b.dart');
    final resolution = resolveFile(targetFile, className: '_SharedName');

    expect(resolution, isA<ResolvedRoots>());
    final roots = (resolution as ResolvedRoots).roots;
    expect(roots.single.filePath, targetFile);
  });

  test('resolveFile without a class name lists only public classes', () {
    final targetFile = p.join(scanTargetDir, 'private_widget_b.dart');

    final resolution = resolveFile(targetFile) as ResolvedRoots;

    expect(resolution.roots, isEmpty);
  });

  test('resolveWidget reports not found for unknown class name', () {
    final resolution = resolveWidget(scanTargetDir, 'NoSuchWidget');

    expect(resolution, isA<WidgetNotFound>());
  });
}
