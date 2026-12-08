import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/analysis/analysis_context.dart';
import 'package:widget_graph/src/analysis/param_extractor.dart';

void main() {
  final fixturePath = p.normalize(
    p.join(Directory.current.path, 'test/fixtures/simple_widgets.dart'),
  );

  late ResolvedUnitResult result;

  setUpAll(() async {
    final collection = createAnalysisContextCollection(
      includedPaths: [fixturePath],
    );
    final context = collection.contextFor(fixturePath);
    final unitResult = await context.currentSession.getResolvedUnit(
      fixturePath,
    );
    result = unitResult as ResolvedUnitResult;
  });

  ClassDeclaration findClass(String name) {
    return result.unit.declarations.whereType<ClassDeclaration>().firstWhere(
      (d) => d.namePart.typeName.lexeme == name,
    );
  }

  test('extracts required, optional, and nullable named params', () {
    final element = findClass('SampleConsumerWidget').declaredFragment!.element;
    final params = extractParams(element);

    final byName = {for (final p in params) p.name: p};

    expect(byName['title']!.isRequired, isTrue);
    expect(byName['title']!.typeDisplay, 'String');

    expect(byName['count']!.isRequired, isFalse);
    expect(byName['count']!.typeDisplay, 'int');

    expect(byName['rank']!.isRequired, isFalse);
    expect(byName['rank']!.typeDisplay, 'int?');
  });

  test('extracts params from a plain class with an unnamed constructor', () {
    final element = findClass('NotAWidget').declaredFragment!.element;
    final params = extractParams(element);

    expect(params, hasLength(1));
    expect(params.single.name, 'value');
    expect(params.single.isRequired, isTrue);
  });

  test('returns empty list when there is no unnamed constructor', () {
    final element = findClass('OnlyNamedConstructor').declaredFragment!.element;
    final params = extractParams(element);

    expect(params, isEmpty);
  });
}
