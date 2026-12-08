import 'dart:io';

import 'package:path/path.dart' as p;

class GitHubSource {
  GitHubSource({
    required this.root,
    required this.repositoryUrl,
    required this.commit,
  });

  final String root;
  final String repositoryUrl;
  final String commit;

  static GitHubSource? discover(String directory) {
    String? git(List<String> args) {
      final result = Process.runSync('git', ['-C', directory, ...args]);
      return result.exitCode == 0 ? (result.stdout as String).trim() : null;
    }

    final root = git(['rev-parse', '--show-toplevel']);
    final commit = git(['rev-parse', 'HEAD']);
    final remote = git(['remote', 'get-url', 'origin']);
    if (root == null || commit == null || remote == null) return null;
    final match = RegExp(
      r'^(?:git@github\.com:|https://github\.com/|ssh://git@github\.com/)([^/]+/[^/]+?)(?:\.git)?$',
    ).firstMatch(remote);
    if (match == null) return null;
    return GitHubSource(
      root: root,
      repositoryUrl: 'https://github.com/${match[1]}',
      commit: commit,
    );
  }

  final _paths = <String, bool>{};

  String? permalink(String? filePath, int? line) {
    if (filePath == null || line == null || !p.isWithin(root, filePath)) {
      return null;
    }
    final relative = p.relative(filePath, from: root);
    final trackedAndClean = _paths.putIfAbsent(relative, () {
      final tracked = Process.runSync('git', [
        '-C',
        root,
        'ls-files',
        '--error-unmatch',
        '--',
        relative,
      ]);
      final diff = Process.runSync('git', [
        '-C',
        root,
        'diff',
        '--quiet',
        commit,
        '--',
        relative,
      ]);
      return tracked.exitCode == 0 && diff.exitCode == 0;
    });
    if (!trackedAndClean) return null;
    final encoded = p.split(relative).map(Uri.encodeComponent).join('/');
    return '$repositoryUrl/blob/$commit/$encoded#L$line';
  }
}
