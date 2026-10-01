import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/models/param_info.dart';
import 'package:widget_graph/src/models/widget_node.dart';
import 'package:widget_graph/src/render/html_renderer.dart';

void main() {
  test('embeds class name, params, and provider names in the output', () {
    const node = WidgetNode(
      className: 'SampleLeafWidget',
      filePath: 'lib/sample_leaf_widget.dart',
      parameters: [
        ParamInfo(name: 'value', typeDisplay: 'int', isRequired: true),
      ],
      children: [],
      providerNames: ['fooProvider'],
    );

    final html = renderHtml([node]);

    expect(html, contains('<!DOCTYPE html>'));
    expect(html, contains('SampleLeafWidget'));
    expect(html, contains('value'));
    expect(html, contains('fooProvider'));
  });

  test('renders multiple roots', () {
    const nodeA = WidgetNode(
      className: 'WidgetA',
      filePath: 'lib/a.dart',
      parameters: [],
      children: [],
      providerNames: [],
    );
    const nodeB = WidgetNode(
      className: 'WidgetB',
      filePath: 'lib/b.dart',
      parameters: [],
      children: [],
      providerNames: [],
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
        providerNames: [],
      );
      const root = WidgetNode(
        className: 'Root',
        filePath: 'lib/root.dart',
        parameters: [],
        children: [WidgetChildEdge(node: child, condition: 'isLoggedIn')],
        providerNames: [],
      );

      final html = renderHtml([root]);

      expect(html, contains('"condition":"isLoggedIn","node":'));
      expect(html, contains('expand-all'));
      expect(html, contains('collapse-all'));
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
      providerNames: [],
    );

    final html = renderHtml([node]);

    expect(html, isNot(contains('.innerHTML')));
  });

  test('renders required/optional as readable text, not "?required=false"', () {
    const node = WidgetNode(
      className: 'SampleLeafWidget',
      filePath: 'lib/sample_leaf_widget.dart',
      parameters: [],
      children: [],
      providerNames: [],
    );

    final html = renderHtml([node]);

    expect(html, isNot(contains('?required=false')));
    expect(html, contains('optional'));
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
      providerNames: [],
    );

    final html = renderHtml([node]);

    // The one legitimate closing </script> is the page's own script tag.
    expect('</script>'.allMatches(html).length, 1);
  });
}
