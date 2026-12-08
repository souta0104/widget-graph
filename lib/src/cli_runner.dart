import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'analysis/analysis_context.dart';
import 'analysis/entry_point_resolver.dart';
import 'analysis/widget_tree_builder.dart';
import 'analysis/widget_type_checker.dart';
import 'models/widget_node.dart';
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
  final htmlPath = args.option('html');
  if (all ? args.rest.isNotEmpty : args.rest.length != 1) {
    stderrWriter('対象を1つ指定するか、--all を指定してください。使い方は --help で確認できます');
    return 64;
  }
  if (htmlPath != null && htmlPath.trim().isEmpty) {
    stderrWriter('--html には出力ファイルのパスを指定してください');
    return 64;
  }

  final projectRoot = Directory.current.path;
  final libRoot = p.join(projectRoot, 'lib');
  final target = all ? null : args.rest.single;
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

  final isSingleWidgetTarget =
      className != null || (target != null && targetPath == null);
  final EntryPointResolution resolution;
  try {
    if (all) {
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
      if (roots.isEmpty) {
        stderrWriter('対象範囲にpublicなWidgetクラスが見つかりませんでした');
        return 1;
      }

      final collection = createAnalysisContextCollection(
        includedPaths: roots.map((r) => r.filePath).toSet().toList(),
      );
      final builder = WidgetTreeBuilder(projectPackageName: projectPackageName);
      final trees = <WidgetNode>[];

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

        trees.add(await builder.build(element));
      }

      if (trees.isEmpty) {
        stderrWriter('対象範囲にpublicなWidgetクラスが見つかりませんでした');
        return 1;
      }

      if (htmlPath == null) {
        stdoutWriter(trees.map(renderText).join('\n\n'));
      } else {
        final file = File(htmlPath);
        final absoluteExportPath = file.absolute.path;
        try {
          file.parent.createSync(recursive: true);
          file.writeAsStringSync(
            renderHtml(
              trees,
              projectRoot: projectRoot,
              githubSource: GitHubSource.discover(projectRoot),
              projectPackageName: projectPackageName,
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

const _help = '''
Widget の子 Widget と Provider を調べる。

使い方:
  widget_graph <Widget名 | Dartファイル | ディレクトリ> [--html <ファイル>]
  widget_graph <Dartファイル> --widget <Widget名> [--html <ファイル>]
  widget_graph --all [--html <ファイル>]
  widget_graph -h | --help

例:
  widget_graph CheckoutPage
  widget_graph lib/checkout/checkout_page.dart
  widget_graph lib/checkout/ --html checkout.html

解析対象のプロジェクトルートで実行する。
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
