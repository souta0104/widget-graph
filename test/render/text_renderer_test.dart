import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/models/param_info.dart';
import 'package:widget_graph/src/models/widget_node.dart';
import 'package:widget_graph/src/render/text_renderer.dart';

void main() {
  test('renders a single leaf node with params', () {
    const node = WidgetNode(
      className: 'SampleLeafWidget',
      filePath: 'lib/sample_leaf_widget.dart',
      parameters: [
        ParamInfo(name: 'value', typeDisplay: 'int', isRequired: true),
      ],
      children: [],
      providerNames: [],
    );

    final output = renderText(node);

    expect(output, 'SampleLeafWidget(required value: int)');
  });

  test('marks required vs optional parameters', () {
    const node = WidgetNode(
      className: 'SampleConsumerWidget',
      filePath: 'lib/sample_consumer_widget.dart',
      parameters: [
        ParamInfo(name: 'title', typeDisplay: 'String', isRequired: true),
        ParamInfo(name: 'count', typeDisplay: 'int', isRequired: false),
        ParamInfo(name: 'rank', typeDisplay: 'int?', isRequired: false),
      ],
      children: [],
      providerNames: [],
    );

    final output = renderText(node);

    expect(
      output,
      'SampleConsumerWidget(required title: String, count: int (optional), '
      'rank: int? (optional))',
    );
  });

  test('renders nested children with tree branch characters', () {
    const leaf = WidgetNode(
      className: 'Text',
      filePath: 'package:flutter/src/widgets/text.dart',
      parameters: [
        ParamInfo(name: 'data', typeDisplay: 'String', isRequired: true),
      ],
      children: [],
      providerNames: [],
    );
    const root = WidgetNode(
      className: 'MyWidget',
      filePath: 'lib/my_widget.dart',
      parameters: [],
      children: [WidgetChildEdge(node: leaf)],
      providerNames: ['fooProvider'],
    );

    final output = renderText(root);

    expect(
      output,
      'MyWidget()\n'
      '├─ Text(required data: String)\n'
      '└─ [providers: fooProvider]',
    );
  });

  test('marks circular nodes', () {
    const circular = WidgetNode(
      className: 'MyWidget',
      filePath: 'lib/my_widget.dart',
      parameters: [],
      children: [],
      providerNames: [],
      isCircular: true,
    );
    const root = WidgetNode(
      className: 'MyWidget',
      filePath: 'lib/my_widget.dart',
      parameters: [],
      children: [WidgetChildEdge(node: circular)],
      providerNames: [],
    );

    final output = renderText(root);

    expect(
      output,
      'MyWidget()\n'
      '└─ ⟳ MyWidget (circular reference)',
    );
  });

  test(
    'propagates the continuation bar through a non-last sibling with its own children',
    () {
      const grandchild = WidgetNode(
        className: 'C',
        filePath: 'lib/c.dart',
        parameters: [],
        children: [],
        providerNames: [],
      );
      const nodeA = WidgetNode(
        className: 'A',
        filePath: 'lib/a.dart',
        parameters: [],
        children: [],
        providerNames: [],
      );
      const nodeB = WidgetNode(
        className: 'B',
        filePath: 'lib/b.dart',
        parameters: [],
        children: [WidgetChildEdge(node: grandchild)],
        providerNames: ['q1'],
      );
      const root = WidgetNode(
        className: 'R',
        filePath: 'lib/r.dart',
        parameters: [],
        children: [
          WidgetChildEdge(node: nodeA),
          WidgetChildEdge(node: nodeB),
        ],
        providerNames: ['p1'],
      );

      final output = renderText(root);

      expect(
        output,
        'R()\n'
        '├─ A()\n'
        '├─ B()\n'
        '│  ├─ C()\n'
        '│  └─ [providers: q1]\n'
        '└─ [providers: p1]',
      );
    },
  );
}
