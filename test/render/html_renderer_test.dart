import 'dart:io';
import 'dart:convert';

import 'package:widget_graph/src/render/github_source.dart';
import 'package:widget_graph/src/models/provider_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/models/param_info.dart';
import 'package:widget_graph/src/models/widget_node.dart';
import 'package:widget_graph/src/render/html_renderer.dart';

void main() {
  test(
    'embeds access kinds, definition permalinks and actual call-site paths',
    () {
      final source = GitHubSource.discover(Directory.current.path)!;
      final sourcePath = '${Directory.current.path}/bin/widget_graph.dart';
      final html = renderHtml(
        [
          WidgetNode(
            className: 'Root',
            filePath: sourcePath,
            definitionLine: 1,
            parameters: [],
            providers: [
              ProviderUsage(
                name: 'fooProvider',
                filePath: '${Directory.current.path}/bin/widget_graph.dart',
                line: 1,
                accessKinds: {'watch', 'read'},
              ),
            ],
            children: [
              WidgetChildEdge(
                node: const WidgetNode(
                  className: 'Child',
                  filePath: 'lib/child.dart',
                  parameters: [],
                  children: [],
                  providers: [],
                ),
                instantiatedFrom: sourcePath,
                instantiationLine: 2,
              ),
            ],
          ),
        ],
        githubSource: source,
        projectRoot: Directory.current.path,
      );
      final data = jsonDecode(
        html.split('const roots = ')[1].split(';\nconst treePane')[0],
      ) as List;
      final root = data.single;
      expect(root['providers'][0]['accessKinds'], ['watch', 'read']);
      expect(
        root['providers'][0]['permalink'],
        endsWith('/bin/widget_graph.dart#L1'),
      );
      expect(root['definitionUrl'], endsWith('/bin/widget_graph.dart#L1'));
      expect(root['children'][0]['instantiatedFrom'], 'bin/widget_graph.dart');
      expect(
        root['children'][0]['instantiationUrl'],
        endsWith('/bin/widget_graph.dart#L2'),
      );
      expect(html, contains('id="provider-tooltip"'));
      expect(html, contains("badge.addEventListener('pointerenter'"));
      expect(html, contains("link.target = '_blank'"));
    },
  );

  test('embeds class name, params, and provider names in the output', () {
    const node = WidgetNode(
      className: 'SampleLeafWidget',
      filePath: 'lib/sample_leaf_widget.dart',
      parameters: [
        ParamInfo(name: 'value', typeDisplay: 'int', isRequired: true),
      ],
      children: [],
      providers: [ProviderUsage(name: 'fooProvider')],
    );

    final html = renderHtml([node]);

    expect(html, contains('<!DOCTYPE html>'));
    expect(html, contains('SampleLeafWidget'));
    expect(html, contains('value'));
    expect(html, contains('fooProvider'));
  });

  test('identifies PR scope and the Providers seeded from analyzed files', () {
    const provider = ProviderUsage(
      name: 'fooProvider',
      filePath: 'lib/foo.dart',
    );
    final html = renderHtml(
      [],
      pullRequest: '42',
      changedFiles: {'lib/foo.dart'},
      declaredProviderKeys: {provider.key},
      providerGraph: {provider: []},
    );

    expect(html, contains('"pullRequest":"42"'));
    expect(html, contains('"declaredKeys":["lib/foo.dart#fooProvider"]'));
    expect(html, contains('const changedFiles = new Set(["lib/foo.dart"]);'));
    expect(html, contains('依存関係図（Mermaid）'));
    expect(html, contains('Mermaidソースをコピー'));
  });

  test('renders multiple roots', () {
    const nodeA = WidgetNode(
      className: 'WidgetA',
      filePath: 'lib/a.dart',
      parameters: [],
      children: [],
      providers: [],
    );
    const nodeB = WidgetNode(
      className: 'WidgetB',
      filePath: 'lib/b.dart',
      parameters: [],
      children: [],
      providers: [],
    );

    final html = renderHtml([nodeA, nodeB]);

    expect(html, contains('WidgetA'));
    expect(html, contains('WidgetB'));
  });

  test(
    'serializes conditional child edges and includes the interactive viewer',
    () {
      const child = WidgetNode(
        className: 'Text',
        filePath: 'package:flutter/widgets.dart',
        parameters: [],
        children: [],
        providers: [],
      );
      const root = WidgetNode(
        className: 'Root',
        filePath: 'lib/root.dart',
        parameters: [],
        children: [WidgetChildEdge(node: child, condition: 'isLoggedIn')],
        providers: [],
      );

      final html = renderHtml([root]);

      expect(html, contains('"condition":"isLoggedIn"'));
      expect(html, contains('expand-all'));
      expect(html, contains('collapse-all'));
      expect(html, contains('type="search"'));
      expect(html, contains('Widget名または使用するProvider名'));
      expect(html, contains('function providersIn'));
      expect(html, contains('function renderType'));
      expect(html, contains('type-primitive'));
    },
  );

  test('does not build the detail pane via innerHTML (avoids generic types '
      'like List<Widget> being parsed as HTML tags)', () {
    const node = WidgetNode(
      className: 'SampleLeafWidget',
      filePath: 'lib/sample_leaf_widget.dart',
      parameters: [
        ParamInfo(name: 'value', typeDisplay: 'int', isRequired: true),
      ],
      children: [],
      providers: [],
    );

    final html = renderHtml([node]);

    expect(html, isNot(contains('.innerHTML')));
  });

  test('uses Japanese labels for constructor arguments and Provider scope', () {
    const node = WidgetNode(
      className: 'SampleLeafWidget',
      filePath: 'lib/sample_leaf_widget.dart',
      parameters: [],
      children: [],
      providers: [],
    );

    final html = renderHtml([node]);

    expect(html, isNot(contains('?required=false')));
    expect(html, contains('コンストラクタの引数'));
    expect(html, contains('必須'));
    expect(html, contains('任意'));
    expect(html, contains('このWidgetが使うProvider'));
    expect(html, contains('子孫Widgetが使うProvider'));
  });

  test('escapes </script> sequences inside embedded JSON data', () {
    const node = WidgetNode(
      className: 'SampleLeafWidget',
      filePath: 'lib/sample_leaf_widget.dart',
      parameters: [
        ParamInfo(
          name: 'value',
          typeDisplay: 'Map<String, String></script><script>alert(1)',
          isRequired: true,
        ),
      ],
      children: [],
      providers: [],
    );

    final html = renderHtml([node]);

    // The one legitimate closing </script> is the page's own script tag.
    expect('</script>'.allMatches(html).length, 1);
  });
}
