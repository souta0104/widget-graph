import 'dart:io';

import 'package:widget_graph/src/cli_runner.dart';

Future<void> main(List<String> arguments) async {
  final exitCode = await runCli(
    arguments,
    stdoutWriter: (line) => stdout.writeln(line),
    stderrWriter: (line) => stderr.writeln(line),
  );
  exit(exitCode);
}
