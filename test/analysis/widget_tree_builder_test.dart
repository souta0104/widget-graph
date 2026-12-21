import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/analysis/analysis_context.dart';
import 'package:widget_graph/src/analysis/widget_tree_builder.dart';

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

  dynamic elementFor(String className) {
    final decl = result.unit.declarations
        .whereType<ClassDeclaration>()
        .firstWhere((d) => d.namePart.typeName.lexeme == className);
    return decl.declaredFragment!.element;
  }

  test('captures exact when code and follows the receiver to local values and getters', () async {
    final tree = await WidgetTreeBuilder(projectPackageName: 'widget_graph')
        .build(elementFor('SampleWhenWidget'));
    final branch = tree.branches.firstWhere(
      (branch) => branch.source.code.startsWith('result.when('),
    );

    expect(branch.source.code, contains("\n      loading:"));
    expect(
      branch.dependencies.map((snippet) => snippet.code),
      containsAll([
        'final result = ready ? AsyncData(value) : const AsyncLoading<int>();',
        'final ready = hasValue && value > 0;',
        'bool get hasValue => true;',
        'final value = ref.read(fooProvider);',
      ]),
    );
    final loading = tree.children.singleWhere(
      (edge) => edge.condition == 'when.loading',
    );
    expect(loading.branches.single, same(branch));
    expect(loading.node.definitionLine, isPositive);
    expect(loading.instantiationLine, greaterThan(branch.source.line));
  });

  test(
    'builds a syntax-nested tree: a widget constructed inside another '
    'widget\'s constructor arguments becomes ITS child, not a flat sibling',
    () async {
      final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
      final tree = await builder.build(elementFor('SampleConsumerWidget'));

      expect(tree.className, 'SampleConsumerWidget');
      expect(
        tree.parameters.map((p) => p.name),
        containsAll(['title', 'count', 'rank']),
      );
      expect(tree.providerNames, containsAll(['fooProvider', 'barProvider']));

      // Column is the sole widget returned by build(); Text/SampleLeafWidget
      // are nested inside Column's own `children:` argument, not flat siblings.
      expect(tree.children, hasLength(1));
      final column = tree.children.single.node;
      expect(column.className, 'Column');
      expect(
        column.children.map((c) => c.node.className),
        containsAll(['Text', 'SampleLeafWidget']),
      );
      expect(
        column.children.map((c) => c.node.className),
        isNot(contains('NotAWidget')),
      );

      final leaf = column.children
          .firstWhere((c) => c.node.className == 'SampleLeafWidget')
          .node;
      expect(leaf.parameters.single.name, 'value');
      expect(tree.children.single.isConstructorArgument, isFalse);
      expect(
        column.children.every((edge) => edge.isConstructorArgument),
        isTrue,
      );
      expect(column.children.first.instantiatedFrom, fixturePath);
      expect(leaf.filePath, fixturePath);
    },
  );

  test('stops expanding external (Flutter SDK) widgets\' own build() — '
      'a syntax-leaf SDK widget has no children', () async {
    final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
    final tree = await builder.build(elementFor('SampleConsumerWidget'));

    final column = tree.children.single.node;
    final text = column.children
        .firstWhere((c) => c.node.className == 'Text')
        .node;

    // Text('$title') is a syntax leaf here and Text is external (package:flutter).
    // Its own (deep) SDK build() must NOT be expanded.
    expect(text.children, isEmpty);
  });

  test(
    'memoizes an external (Flutter SDK) leaf widget class reached from two '
    'call sites (perf: avoids re-extracting params for every occurrence)',
    () async {
      final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
      final tree = await builder.build(
        elementFor('SampleTwoExternalLeavesWidget'),
      );

      final column = tree.children.single.node;
      final text1 = column.children[0].node;
      final text2 = column.children[1].node;

      expect(text1.className, 'Text');
      expect(identical(text1, text2), isTrue);
    },
  );

  test('still expands a project widget\'s own build() when it is a syntax leaf', () async {
    final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
    final tree = await builder.build(elementFor('SampleConsumerWidget'));

    final column = tree.children.single.node;
    final leaf = column.children
        .firstWhere((c) => c.node.className == 'SampleLeafWidget')
        .node;

    // SampleLeafWidget(value: ...) is a syntax leaf here, but it's a
    // project class, so its own build() (`return Text('$value')`) IS expanded.
    expect(leaf.children.map((c) => c.node.className), ['Text']);
    expect(leaf.children.single.node.children, isEmpty);
  });

  test('detects circular references without infinite looping', () async {
    final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
    final tree = await builder.build(elementFor('SampleRecursiveA'));

    final child = tree.children.single.node;
    expect(child.className, 'SampleRecursiveB');

    final grandchild = child.children.single.node;
    expect(grandchild.className, 'SampleRecursiveA');
    expect(grandchild.isCircular, isTrue);
    expect(grandchild.children, isEmpty);
  });

  test('memoizes a project widget class reached as a syntax leaf from two call sites', () async {
    final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
    final tree = await builder.build(elementFor('SampleTwoCallSitesWidget'));

    final column = tree.children.single.node;
    final leaf1 = column.children[0].node;
    final leaf2 = column.children[1].node;

    expect(leaf1.className, 'SampleLeafWidget');
    expect(identical(leaf1, leaf2), isTrue);
  });

  test('finds build() on the State class for a StatefulWidget', () async {
    final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
    final tree = await builder.build(elementFor('SampleStatefulWidget'));

    expect(tree.className, 'SampleStatefulWidget');
    expect(tree.parameters.single.name, 'label');

    final childNames = tree.children.map((c) => c.node.className).toList();
    expect(childNames, contains('Text'));
  });

  test('resolves widgets with dot shorthand parameter defaults', () async {
    final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
    final tree = await builder.build(
      elementFor('SampleDotShorthandDefaultsWidget'),
    );

    expect(tree.className, 'SampleDotShorthandDefaultsWidget');
    expect(tree.parameters.single.name, 'alignment');
    expect(tree.parameters.single.typeDisplay, 'MainAxisAlignment');
    final column = tree.children.single.node;
    expect(column.className, 'Column');
    expect(column.children.single.node.className, 'Text');
  });

  test(
    'attaches branch conditions to child edges across Dart control flow',
    () async {
      final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
      final tree = await builder.build(
        elementFor('SampleConditionalChildrenWidget'),
      );
      final column = tree.children
          .firstWhere((edge) => edge.node.className == 'Column')
          .node;

      expect(
        tree.children.map((edge) => edge.condition),
        containsAll(['context.mounted', 'else', '0', 'default', null]),
      );
      expect(
        column.children.map((edge) => edge.condition),
        containsAll([
          'context.mounted',
          'else',
          'context.mounted && statementChildren.isEmpty',
          'context.mounted && else',
        ]),
      );
    },
  );

  test(
    'includes constructor child widgets and project Widget build branches',
    () async {
      final builder = WidgetTreeBuilder(projectPackageName: 'irrelevant');
      final tree = await builder.build(
        elementFor('SampleCallerOfWidgetWithPassedChild'),
      );
      final widget = tree.children.single.node;

      expect(widget.children.map((edge) => edge.node.className), [
        'Column',
        'Row',
        'Text',
      ]);
      expect(widget.children.first.condition, 'context.mounted');
      expect(widget.children.first.node.children.single.node.className, 'Text');
      expect(widget.children[1].node.children.single.node.className, 'Text');
    },
  );
}
