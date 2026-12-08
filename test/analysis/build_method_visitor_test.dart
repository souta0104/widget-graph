import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/analysis/analysis_context.dart';
import 'package:widget_graph/src/analysis/build_method_visitor.dart';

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

  MethodDeclaration findBuildMethod(String className) {
    final classDecl = result.unit.declarations
        .whereType<ClassDeclaration>()
        .firstWhere((d) => d.namePart.typeName.lexeme == className);
    return classDecl.body.members.whereType<MethodDeclaration>().firstWhere(
      (m) => m.name.lexeme == 'build',
    );
  }

  test(
    'collects ref.watch/read/listen provider names including family calls',
    () {
      final build = findBuildMethod('SampleConsumerWidget');
      final scan = scanBuildMethod(build);

      expect(scan.providerNames, containsAll(['fooProvider', 'barProvider']));
    },
  );

  test('leaf widget with no ref usage has empty provider list', () {
    final build = findBuildMethod('SampleLeafWidget');
    final scan = scanBuildMethod(build);

    expect(scan.providerNames, isEmpty);
  });

  test('resolves the base provider identifier for .notifier/.future property '
      'access and family+.notifier chains, and dedupes repeated reads', () {
    final build = findBuildMethod('SampleProviderAccessWidget');
    final scan = scanBuildMethod(build);

    expect(scan.providerNames, [
      'fooProvider',
      'fooNotifierProvider',
      'fooFutureProvider',
      'barFamilyNotifierProvider',
    ]);
  });
}
