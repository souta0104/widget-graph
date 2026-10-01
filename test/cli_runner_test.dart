import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/cli_runner.dart';

void main() {
  test('rejects when no scope option is given', () async {
    final errors = <String>[];
    final code = await runCli(
      [],
      stdoutWriter: (_) {},
      stderrWriter: errors.add,
    );

    expect(code, isNot(0));
    expect(errors.join(), contains('--all'));
  });

  test('rejects when multiple scope options are given', () async {
    final errors = <String>[];
    final code = await runCli(
      ['--all', '--widget', 'Foo'],
      stdoutWriter: (_) {},
      stderrWriter: errors.add,
    );

    expect(code, isNot(0));
  });

  test('rejects --widget without a value', () async {
    final errors = <String>[];
    final code = await runCli(
      ['--widget'],
      stdoutWriter: (_) {},
      stderrWriter: errors.add,
    );

    expect(code, isNot(0));
  });
}
