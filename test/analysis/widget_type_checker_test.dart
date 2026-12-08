import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/analysis/analysis_context.dart';
import 'package:widget_graph/src/analysis/widget_type_checker.dart';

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

  test('ConsumerWidget subclass is recognized as a widget', () {
    final element = findClass('SampleConsumerWidget').declaredFragment!.element;
    expect(isWidgetElement(element), isTrue);
  });

  test('StatelessWidget subclass is recognized as a widget', () {
    final element = findClass('SampleLeafWidget').declaredFragment!.element;
    expect(isWidgetElement(element), isTrue);
  });

  test('plain class is not recognized as a widget', () {
    final element = findClass('NotAWidget').declaredFragment!.element;
    expect(isWidgetElement(element), isFalse);
  });
}
