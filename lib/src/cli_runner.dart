import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'analysis/analysis_context.dart';
import 'analysis/entry_point_resolver.dart';
import 'analysis/source_file_scanner.dart';
import 'analysis/widget_tree_builder.dart';
import 'analysis/widget_references.dart';
import 'analysis/widget_type_checker.dart';
import 'models/widget_node.dart';
import 'models/provider_usage.dart';
import 'render/html_renderer.dart';
import 'render/github_source.dart';
import 'render/text_renderer.dart';

Future<int> runCli(
  List<String> arguments, {
  required void Function(String) stdoutWriter,
  required void Function(String) stderrWriter,
}) async {
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false)
    ..addFlag('all', negatable: false)
    ..addOption('widget')
    ..addOption('pr')
    ..addOption('html');

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    stderrWriter('引数の解析に失敗しました: ${e.message}');
    return 64;
  }

  if (arguments.isEmpty || args.flag('help')) {
    stdoutWriter(_help);
    return 0;
  }

  final all = args.flag('all');
  final className = args.option('widget');
  final pr = args.option('pr');
  if (pr != null &&
      (!RegExp(r'^[1-9][0-9]*$').hasMatch(pr) ||
          all ||
          className != null ||
          args.rest.isNotEmpty)) {
    stderrWriter('--pr にはPR番号を1つ指定してください。--all、--widget、パス指定とは併用できません');
    return 64;
  }
  final htmlPath =
      args.option('html') ?? (pr == null ? null : 'widget-graph-pr-$pr.html');
  if (pr == null && (all ? args.rest.isNotEmpty : args.rest.length != 1)) {
    stderrWriter('対象を1つ指定するか、--all を指定してください。使い方は --help で確認できます');
    return 64;
  }
  if (htmlPath != null && htmlPath.trim().isEmpty) {
    stderrWriter('--html には出力ファイルのパスを指定してください');
    return 64;
  }

  final projectRoot = Directory.current.path;
  final libRoot = p.join(projectRoot, 'lib');
  final changedFiles = <String>{};
  if (pr != null) {
    try {
      changedFiles.addAll(await _changedPrFiles(pr));
    } on ProcessException catch (e) {
      stderrWriter('PRの変更ファイルを取得できません: ${e.message}');
      return 1;
    } on StateError catch (e) {
      stderrWriter(e.message.toString());
      return 1;
    }
    if (changedFiles.isEmpty) {
      stderrWriter('PRに解析できる lib/ のDartファイルがありません');
      return 1;
    }
  }
  final target = all || pr != null ? null : args.rest.single;
  final targetPath = target != null && _isPath(target)
      ? p.normalize(p.join(projectRoot, target))
      : null;
  final pathType = targetPath == null
      ? null
      : FileSystemEntity.typeSync(targetPath);
  if (pathType == FileSystemEntityType.notFound) {
    stderrWriter('指定されたパスが見つかりません: $target');
    return 1;
  }
  final isDartFile =
      pathType == FileSystemEntityType.file &&
      p.extension(targetPath!) == '.dart';
  if (className != null && (!isDartFile || className.trim().isEmpty)) {
    stderrWriter('--widget は Dart ファイルの指定と一緒に使い、クラス名を指定してください');
    return 64;
  }
  if (targetPath != null &&
      !isDartFile &&
      pathType != FileSystemEntityType.directory) {
    stderrWriter('Dart ファイルまたはディレクトリを指定してください: $target');
    return 1;
  }

  final String projectPackageName;
  try {
    projectPackageName = _readProjectPackageName(projectRoot);
  } on FileSystemException {
    stderrWriter('pubspec.yaml を読み込めません。解析対象のプロジェクトルートで実行してください: $projectRoot');
    return 1;
  } on StateError catch (e) {
    stderrWriter(e.message.toString());
    return 1;
  }

  final providerFiles = htmlPath == null
      ? const <String>[]
      : pr != null
      ? changedFiles.toList()
      : all || pathType == FileSystemEntityType.directory
      ? listDartFiles(targetPath ?? libRoot)
      : isDartFile && className == null
      ? [targetPath]
      : const <String>[];
  final isSingleWidgetTarget =
      className != null || (target != null && targetPath == null);
  final EntryPointResolution resolution;
  try {
    if (pr != null) {
      resolution = ResolvedRoots([
        for (final file in changedFiles)
          ...(resolveFile(file) as ResolvedRoots).roots,
      ]);
    } else if (all) {
      resolution = resolveAll(libRoot);
    } else if (targetPath == null) {
      resolution = resolveWidget(libRoot, target!);
    } else if (isDartFile) {
      resolution = resolveFile(targetPath, className: className);
    } else {
      resolution = resolveDir(targetPath);
    }
  } on FileSystemException catch (e) {
    stderrWriter('解析対象を読み込めません: ${e.message} (${e.path ?? target ?? libRoot})');
    return 1;
  }

  switch (resolution) {
    case WidgetNotFound(:final className):
      stderrWriter('Widgetクラスが見つかりませんでした: $className');
      return 1;
    case AmbiguousWidgetName(:final className, :final candidateFilePaths):
      stderrWriter('クラス名 "$className" が複数のファイルに存在します:');
      for (final path in candidateFilePaths) {
        final relativePath = p.relative(path, from: projectRoot);
        stderrWriter(
          '  widget_graph ${_shellArgument(relativePath)} --widget ${_shellArgument(className)}',
        );
      }
      return 1;
    case ResolvedRoots(:final roots):
      if (roots.isEmpty && providerFiles.isEmpty) {
        stderrWriter('対象範囲にpublicなWidgetクラスが見つかりませんでした');
        return 1;
      }

      final collection = createAnalysisContextCollection(
        includedPaths: {
          ...roots.map((r) => r.filePath),
          ...providerFiles,
        }.toList(),
      );
      final builder = WidgetTreeBuilder(projectPackageName: projectPackageName);
      final trees = <WidgetNode>[];
      final references = <WidgetNode, List<WidgetReference>>{};

      for (final root in roots) {
        final context = collection.contextFor(root.filePath);
        final unitResult = await context.currentSession.getResolvedUnit(
          root.filePath,
        );
        if (unitResult is! ResolvedUnitResult) {
          stderrWriter('解析に失敗しました: ${root.filePath}');
          continue;
        }

        final matches = unitResult.unit.declarations
            .whereType<ClassDeclaration>()
            .where((d) => d.namePart.typeName.lexeme == root.className)
            .toList();
        if (matches.isEmpty) continue;

        final element =
            matches.first.declaredFragment!.element as InterfaceElement;
        if (!isWidgetElement(element)) {
          if (isSingleWidgetTarget) {
            stderrWriter('指定されたクラスはWidgetではありません: ${root.className}');
            return 1;
          }
          continue;
        }

        final tree = await builder.build(element);
        trees.add(tree);
        if (htmlPath != null && isSingleWidgetTarget) {
          references[tree] = await findWidgetReferences(
            element,
            libRoot,
            context,
          );
        }
      }

      final providerSeeds = <ProviderUsage>[];
      final scannedLibraries = <String>{};
      for (final file in providerFiles) {
        final session = collection.contextFor(file).currentSession;
        final unit = await session.getResolvedUnit(file);
        if (unit is! ResolvedUnitResult ||
            !scannedLibraries.add(unit.libraryElement.uri.toString())) {
          continue;
        }
        final library = await session.getResolvedLibraryByElement(
          unit.libraryElement,
        );
        if (library is! ResolvedLibraryResult) continue;
        for (final part in library.units) {
          providerSeeds.addAll(
            await builder.providerScanner.declaredIn(part.unit),
          );
        }
      }
      if (trees.isEmpty && providerSeeds.isEmpty) {
        stderrWriter('対象範囲にpublicなWidgetクラスが見つかりませんでした');
        return 1;
      }

      if (htmlPath == null) {
        stdoutWriter(trees.map(renderText).join('\n\n'));
      } else {
        final graph = <ProviderUsage, List<ProviderUsage>>{};
        final seen = <String>{};
        final pending = [
          ...providerSeeds,
          for (final tree in trees) ..._widgetProviders(tree),
        ];
        for (var i = 0; i < pending.length; i++) {
          final provider = pending[i];
          if (!seen.add(provider.key)) continue;
          final references = await builder.providerScanner.dependencies(
            provider,
          );
          graph[provider] = references;
          pending.addAll(references);
        }
        final githubSource = GitHubSource.discover(projectRoot);
        final sourceLinks = WidgetSourceLinks(githubSource, projectRoot);
        await sourceLinks.prepare(trees.expand(_widgetSourcePaths));
        final file = File(htmlPath);
        final absoluteExportPath = file.absolute.path;
        try {
          file.parent.createSync(recursive: true);
          file.writeAsStringSync(
            renderHtml(
              trees,
              projectRoot: projectRoot,
              githubSource: githubSource,
              widgetSourceLinks: sourceLinks,
              projectPackageName: projectPackageName,
              providerGraph: graph,
              declaredProviderKeys: providerSeeds
                  .map((provider) => provider.key)
                  .toSet(),
              pullRequest: pr,
              references: references,
              changedFiles: changedFiles
                  .map((file) => p.relative(file, from: projectRoot))
                  .toSet(),
            ),
          );
          stdoutWriter('HTMLを書き出しました: $absoluteExportPath');
        } on FileSystemException catch (e) {
          stderrWriter('HTMLの書き出しに失敗しました: ${e.message} ($absoluteExportPath)');
          return 1;
        }
      }

      return 0;
  }
}

Iterable<String> _widgetSourcePaths(WidgetNode node) sync* {
  yield node.filePath;
  for (final child in node.children) {
    yield* _widgetSourcePaths(child.node);
  }
}

Iterable<ProviderUsage> _widgetProviders(WidgetNode node) sync* {
  yield* node.providers;
  for (final edge in node.children) {
    yield* _widgetProviders(edge.node);
  }
}

Future<Set<String>> _changedPrFiles(String pr) async {
  final request = await Process.run('gh', [
    'pr',
    'view',
    pr,
    '--json',
    'headRefOid,files',
  ]);
  if (request.exitCode != 0) {
    throw StateError('PR #$pr を取得できません: ${request.stderr}');
  }
  final data = jsonDecode(request.stdout as String) as Map<String, dynamic>;
  final head = await Process.run('git', ['rev-parse', 'HEAD']);
  if (head.exitCode != 0 ||
      (head.stdout as String).trim() != data['headRefOid']) {
    throw StateError('PR #$pr の先頭コミットをチェックアウトして実行してください（gh pr checkout $pr）');
  }
  final status = await Process.run('git', ['diff', '--quiet', 'HEAD']);
  if (status.exitCode != 0) {
    throw StateError('PRのコミットを解析するため、追跡済みファイルの作業中の変更を保存してから実行してください');
  }
  final lib = p.absolute('lib');
  return {
    for (final file in data['files'] as List)
      if (p.isWithin(lib, p.normalize(p.absolute(file['path'] as String))) &&
          (file['path'] as String).endsWith('.dart') &&
          File(file['path'] as String).existsSync())
        p.normalize(p.absolute(file['path'] as String)),
  };
}

const _help = '''
Widget と Provider の依存先・利用元を調べる。

使い方:
  widget_graph --pr <PR番号> [--html <ファイル>]
  widget_graph <Widget名 | Dartファイル | ディレクトリ> [--html <ファイル>]
  widget_graph <Dartファイル> --widget <Widget名> [--html <ファイル>]
  widget_graph --all [--html <ファイル>]
  widget_graph -h | --help

例:
  widget_graph CheckoutPage
  widget_graph lib/checkout/checkout_page.dart
  widget_graph lib/checkout/ --html checkout.html

解析対象のプロジェクトルートで実行する。
--pr は GitHub CLI を使用し、チェックアウトしたPRの変更Dartファイルを起点とする。
--html を省略すると widget-graph-pr-<PR番号>.html に出力する。
パスは .、..、/ を含む指定、または .dart で終わるファイル名で指定する。
''';

bool _isPath(String target) =>
    target.contains('/') ||
    target.contains(p.separator) ||
    target == '.' ||
    target == '..' ||
    target.endsWith('.dart');

String _shellArgument(String argument) {
  if (RegExp(r'^[A-Za-z0-9_./-]+$').hasMatch(argument)) return argument;
  return "'${argument.replaceAll("'", "'\\''")}'";
}

final _pubspecNamePattern = RegExp(r'^name:\s*(\S+)', multiLine: true);

/// 解析対象プロジェクトのpubspec.yamlから`name`を読み取る。フル機能の
/// YAMLパースは不要な単純な`key: value`行のため、正規表現で十分。
String _readProjectPackageName(String projectRoot) {
  final pubspecFile = File(p.join(projectRoot, 'pubspec.yaml'));
  final content = pubspecFile.readAsStringSync();
  final match = _pubspecNamePattern.firstMatch(content);
  if (match == null) {
    throw StateError('pubspec.yamlにnameフィールドが見つかりませんでした: ${pubspecFile.path}');
  }
  return match.group(1)!;
}
