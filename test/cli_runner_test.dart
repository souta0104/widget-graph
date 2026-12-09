import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:widget_graph/src/cli_runner.dart';

Future<({int code, List<String> output, List<String> errors})> _run(
  List<String> arguments,
) async {
  final output = <String>[];
  final errors = <String>[];
  final code = await runCli(
    arguments,
    stdoutWriter: output.add,
    stderrWriter: errors.add,
  );
  return (code: code, output: output, errors: errors);
}

void main() {
  const fixture = 'test/fixtures/simple_widgets.dart';

  test('shows usage without arguments or with either help flag', () async {
    for (final args in <List<String>>[
      [],
      ['--help'],
      ['-h'],
    ]) {
      final result = await _run(args);

      expect(result.code, 0);
      expect(result.output.single, contains('widget_graph CheckoutPage'));
      expect(result.errors, isEmpty);
    }
  });

  test('rejects conflicting scope options and extra targets', () async {
    for (final args in [
      ['--all', 'Foo'],
      ['--pr', '1', '--all'],
      ['--pr', '1', 'Foo'],
      ['--pr', 'not-a-number'],
      ['--all', '--widget', 'Foo'],
      ['Foo', 'Bar'],
      ['Foo', '--widget', 'Bar'],
      ['test/fixtures/', '--widget', 'Foo'],
      ['--widget', 'Foo'],
      ['--widget'],
    ]) {
      final result = await _run(args);

      expect(result.code, 64, reason: args.join(' '));
      expect(result.errors, isNotEmpty);
    }
  });

  test('reports a missing path as a path error', () async {
    final result = await _run(['lib/misspelled/']);

    expect(result.code, 1);
    expect(result.errors.single, contains('指定されたパスが見つかりません: lib/misspelled/'));
  });

  test('uses public Widgets from a Dart file as roots', () async {
    final result = await _run([fixture]);

    expect(result.code, 0);
    expect(result.errors, isEmpty);
    expect(result.output.single, contains('SampleConsumerWidget('));
    expect(result.output.single, contains('\n\nSampleLeafWidget('));
    expect(result.output.single, isNot(contains('\n\nNotAWidget(')));
    expect(
      result.output.single,
      isNot(contains('\n\n_SampleStatefulWidgetState(')),
    );
  });

  test('writes HTML to the exact requested path with no text tree', () async {
    final temp = await Directory.systemTemp.createTemp('widget_graph_cli_');
    addTearDown(() => temp.delete(recursive: true));
    final path = p.join(temp.path, 'nested', 'summary');

    final result = await _run([
      fixture,
      '--widget',
      'SampleLeafWidget',
      '--html',
      path,
    ]);

    expect(result.code, 0);
    expect(result.errors, isEmpty);
    expect(result.output, ['HTMLを書き出しました: $path']);
    final html = await File(path).readAsString();
    expect(html, contains('SampleLeafWidget'));
    expect(html, isNot(contains('SampleConsumerWidget')));
  });
}
