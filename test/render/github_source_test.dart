import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:widget_graph/src/render/github_source.dart';

void main() {
  test('links tracked clean files at HEAD and omits uncommitted sources', () {
    final directory = Directory(
      Directory.systemTemp
          .createTempSync('widget_graph_git_')
          .resolveSymbolicLinksSync(),
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    void git(List<String> args) {
      final result = Process.runSync('git', ['-C', directory.path, ...args]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    git(['init', '-q']);
    git(['remote', 'add', 'origin', 'git@github.com:example/widgets.git']);
    final file = File(p.join(directory.path, 'provider file.dart'))
      ..writeAsStringSync('final fooProvider = 1;\n');
    git(['add', '.']);
    git([
      '-c',
      'user.name=Test',
      '-c',
      'user.email=test@example.com',
      '-c',
      'commit.gpgsign=false',
      'commit',
      '-qm',
      'fixture',
    ]);
    final source = GitHubSource.discover(directory.path)!;
    expect(
      source.permalink(file.path, 1),
      'https://github.com/example/widgets/blob/${source.commit}/provider%20file.dart#L1',
    );
    expect(
      source.permalink(p.join(directory.path, 'untracked.dart'), 1),
      isNull,
    );
    expect(source.permalink('/outside/provider.dart', 1), isNull);
    file.writeAsStringSync('changed\n');
    expect(
      GitHubSource.discover(directory.path)!.permalink(file.path, 1),
      isNull,
    );
  });
}
