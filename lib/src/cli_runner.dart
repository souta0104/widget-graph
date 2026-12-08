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
    ..addFlag('all', negatable: false)
    ..addOption('dir')
    ..addOption('widget')
    ..addOption('file')
    ..addOption('export');

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    stderrWriter('引数の解析に失敗しました: ${e.message}');
    return 64;
  }

  final scopeOptionsGiven = [
    args['all'] == true,
    args['dir'] != null,
    args['widget'] != null,
  ].where((given) => given).length;

  if (scopeOptionsGiven == 0) {
    stderrWriter('--all, --dir, --widget のいずれか1つを指定してください');
    return 64;
  }
  if (scopeOptionsGiven > 1) {
    stderrWriter('--all, --dir, --widget は同時に指定できません');
    return 64;
  }

  final projectRoot = Directory.current.path;
  final libRoot = p.join(projectRoot, 'lib');
  final projectPackageName = _readProjectPackageName(projectRoot);

  final EntryPointResolution resolution;
  if (args['all'] == true) {
    resolution = resolveAll(libRoot);
  } else if (args['dir'] != null) {
    resolution = resolveDir(p.join(projectRoot, args['dir'] as String));
  } else {
    final filePathArg = args['file'] as String?;
    resolution = resolveWidget(
      libRoot,
      args['widget'] as String,
      filePath: filePathArg == null ? null : p.join(projectRoot, filePathArg),
    );
  }

  switch (resolution) {
    case WidgetNotFound(:final className):
      stderrWriter('Widgetクラスが見つかりませんでした: $className');
      return 1;
    case AmbiguousWidgetName(:final className, :final candidateFilePaths):
      stderrWriter('クラス名 "$className" が複数のファイルに存在します:');
      for (final path in candidateFilePaths) {
        stderrWriter('  $path');
      }
      stderrWriter('--file <path> で絞り込んでください');
      return 1;
    case ResolvedRoots(:final roots):
      if (roots.isEmpty) {
        stderrWriter('対象範囲にpublicなWidgetクラスが見つかりませんでした');
        return 1;
      }

      final collection = createAnalysisContextCollection(
        includedPaths: roots.map((r) => r.filePath).toList(),
      );
      final builder = WidgetTreeBuilder(projectPackageName: projectPackageName);
      final outputs = <String>[];
      final trees = <WidgetNode>[];
      final isSingleWidgetTarget = args['widget'] != null;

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
        outputs.add(renderText(tree));
      }

      if (outputs.isEmpty) {
        stderrWriter('対象範囲にpublicなWidgetクラスが見つかりませんでした');
        return 1;
      }

      stdoutWriter(outputs.join('\n\n'));

      final requestedExportPath = args['export'] as String?;
      if (requestedExportPath != null) {
        final exportPath = _resolveExportPath(requestedExportPath, args);
        final file = File(exportPath);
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

String _resolveExportPath(String requestedPath, ArgResults args) {
  if (p.extension(requestedPath).isNotEmpty) {
    return requestedPath;
  }

  final now = DateTime.now();
  final timestamp =
      '${now.year}${_twoDigits(now.month)}${_twoDigits(now.day)}-'
      '${_twoDigits(now.hour)}${_twoDigits(now.minute)}${_twoDigits(now.second)}'
      '${now.millisecond.toString().padLeft(3, '0')}'
      '${now.microsecond.toString().padLeft(3, '0')}';
  final prefix = _safeFileNamePart(p.basename(requestedPath));
  final fileNamePrefix = prefix.isEmpty ? 'widget_graph' : prefix;
  final target = _exportTargetName(args);
  final fileName = '${fileNamePrefix}_${timestamp}_$target.html';
  final directory = p.dirname(requestedPath);

  return directory == '.' ? fileName : p.join(directory, fileName);
}

String _exportTargetName(ArgResults args) {
  if (args['all'] == true) return 'all';

  final directory = args['dir'] as String?;
  if (directory != null) {
    final segments = p
        .split(p.normalize(directory))
        .where(
          (segment) => segment.isNotEmpty && segment != '.' && segment != '..',
        )
        .toList();
    final relevantSegments = segments.length > 3
        ? segments.sublist(segments.length - 3)
        : segments;
    final target = _safeFileNamePart(relevantSegments.join('-'));
    return target.isEmpty ? 'dir' : 'dir-$target';
  }

  final widget = _safeFileNamePart(args['widget'] as String? ?? 'widget');
  final file = args['file'] as String?;
  if (file == null) return 'widget-$widget';

  final fileName = _safeFileNamePart(p.withoutExtension(p.basename(file)));
  return fileName.isEmpty ? 'widget-$widget' : 'widget-$widget-$fileName';
}

String _safeFileNamePart(String value) => value
    .replaceAll(RegExp(r'[\\/\s]+'), '-')
    .replaceAll(RegExp(r'[^A-Za-z0-9._\-\u0080-\uFFFF]+'), '-')
    .replaceAll(RegExp(r'-+'), '-')
    .replaceAll(RegExp(r'^[-_.]+|[-_.]+$'), '');

String _twoDigits(int value) => value.toString().padLeft(2, '0');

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
