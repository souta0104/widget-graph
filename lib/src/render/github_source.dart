import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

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
    String? git(List<String> args, {String? workDir}) {
      final result = Process.runSync('git', [
        '-C',
        workDir ?? directory,
        ...args,
      ]);
      return result.exitCode == 0 ? (result.stdout as String).trim() : null;
    }

    final root = git(['rev-parse', '--show-toplevel']);
    final commit = git(['rev-parse', 'HEAD']);
    var remote = git(['remote', 'get-url', 'origin']);
    if (remote != null && p.isAbsolute(remote)) {
      // Pub's Git checkouts point to a local mirror that retains the upstream.
      remote = git(['remote', 'get-url', 'origin'], workDir: remote);
    }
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
    if (filePath == null || line == null) return null;
    final url = fileUrl(filePath);
    return url == null ? null : '$url#L$line';
  }

  String? fileUrl(String filePath) {
    if (!p.isWithin(root, filePath)) {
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
    return '$repositoryUrl/blob/$commit/${_encodePath(relative)}';
  }
}

/// Resolves source paths in SDK checkouts, Git dependencies and hosted packages.
class WidgetSourceLinks {
  WidgetSourceLinks(this.project, this.projectRoot);

  final GitHubSource? project;
  final String projectRoot;
  final _checkouts = <String, GitHubSource?>{};
  final _hosted =
      <
        String,
        Future<({String repository, List<String> commits, List<String> roots})?>
      >{};
  final _files = <String, String?>{};

  String? permalink(String? path, int? line) {
    if (path == null || line == null) return null;
    final url = _files[path];
    return url == null ? project?.permalink(path, line) : '$url#L$line';
  }

  Future<void> prepare(Iterable<String> paths) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      for (final path in paths.toSet()) {
        if (!p.isAbsolute(path) || p.isWithin(projectRoot, path)) continue;
        try {
          _files[path] = await _resolve(path, client);
        } on Exception {
          // A package can lack usable GitHub metadata or be unavailable offline.
          _files[path] = null;
        }
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _resolve(String path, HttpClient client) async {
    var directory = p.dirname(path);
    String? packageRoot;
    while (directory != p.dirname(directory)) {
      if (packageRoot == null &&
          File(p.join(directory, 'pubspec.yaml')).existsSync()) {
        packageRoot = directory;
      }
      if (FileSystemEntity.typeSync(p.join(directory, '.git')) !=
          FileSystemEntityType.notFound) {
        final checkout = _checkouts.putIfAbsent(
          directory,
          () => GitHubSource.discover(directory),
        );
        return checkout?.fileUrl(path);
      }
      final flutterVersion = File(
        p.join(directory, 'bin', 'cache', 'flutter.version.json'),
      );
      if (packageRoot != null && flutterVersion.existsSync()) {
        final version = jsonDecode(flutterVersion.readAsStringSync()) as Map;
        final commit = version['frameworkRevision'];
        if (commit is String && _sha.hasMatch(commit)) {
          return _verify(
            client,
            path,
            'https://github.com/flutter/flutter',
            commit,
            p.relative(path, from: directory),
          );
        }
      }
      directory = p.dirname(directory);
    }
    if (packageRoot == null) return null;
    final release = await _hosted.putIfAbsent(
      packageRoot,
      () => _release(packageRoot!),
    );
    if (release == null) return null;
    final relative = p.relative(path, from: packageRoot);
    for (final commit in release.commits) {
      for (final root in release.roots) {
        final url = await _verify(
          client,
          path,
          release.repository,
          commit,
          p.join(root, relative),
        );
        if (url != null) return url;
      }
    }
    return null;
  }

  Future<({String repository, List<String> commits, List<String> roots})?>
  _release(String root) async {
    final metadata = loadYaml(
      File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
    );
    if (metadata is! YamlMap) return null;
    final uri = Uri.tryParse(
      (metadata['repository'] ?? metadata['homepage'] ?? '').toString(),
    );
    final name = metadata['name'];
    final version = metadata['version'];
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'github.com' ||
        uri.pathSegments.length < 2 ||
        name is! String ||
        version is! String) {
      return null;
    }
    final segments = uri.pathSegments;
    final repository =
        'https://github.com/${segments.take(2).join('/').replaceFirst(RegExp(r'\.git$'), '')}';
    final tags = [
      '$name-v$version',
      '$name-$version',
      '$name/$version',
      'v$version',
      version,
    ];
    final refs = [for (final tag in tags) 'refs/tags/$tag'];
    final process = await Process.start(
      'git',
      [
        'ls-remote',
        '--tags',
        repository,
        for (final ref in refs) ...[ref, '$ref^{}'],
      ],
      environment: {'GIT_TERMINAL_PROMPT': '0'},
    );
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.drain<void>();
    try {
      final status = await process.exitCode.timeout(const Duration(seconds: 5));
      await errors;
      if (status != 0) return null;
    } on TimeoutException {
      process.kill();
      return null;
    }
    final revisions = <String, String>{};
    for (final line in (await output).split('\n')) {
      final fields = line.split('\t');
      if (fields.length == 2 && _sha.hasMatch(fields.first)) {
        revisions[fields.last] = fields.first;
      }
    }
    return (
      repository: repository,
      commits: {
        for (final ref in refs) ...[revisions['$ref^{}'] ?? revisions[ref]],
      }.nonNulls.toList(),
      roots: {
        if (segments.length > 4 && segments[2] == 'tree')
          segments.skip(4).join('/'),
        '',
        'packages/$name',
        'packages/$name/$name',
      }.toList(),
    );
  }

  Future<String?> _verify(
    HttpClient client,
    String path,
    String repository,
    String commit,
    String relative,
  ) async {
    final encoded = _encodePath(relative);
    final repo = Uri.parse(repository).path;
    try {
      final request = await client
          .getUrl(
            Uri.parse(
              'https://raw.githubusercontent.com$repo/$commit/$encoded',
            ),
          )
          .timeout(const Duration(seconds: 4));
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().timeout(const Duration(seconds: 4));
        return null;
      }
      final source = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 4));
      if (source == File(path).readAsStringSync()) {
        return '$repository/blob/$commit/$encoded';
      }
    } on Exception {
      return null;
    }
    return null;
  }
}

final _sha = RegExp(r'^[a-f0-9]{40}$');
String _encodePath(String relative) =>
    p.split(relative).map(Uri.encodeComponent).join('/');
