import 'package:widget_graph/src/models/provider_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widget_graph/src/models/param_info.dart';
import 'package:widget_graph/src/models/widget_node.dart';

void main() {
  test('ParamInfo holds name, type display, and required flag', () {
    const param = ParamInfo(
      name: 'title',
      typeDisplay: 'String',
      isRequired: true,
    );

    expect(param.name, 'title');
    expect(param.typeDisplay, 'String');
    expect(param.isRequired, isTrue);
  });

  test('WidgetNode holds class name, params, children, and providers', () {
    const child = WidgetNode(
      className: '_Inner',
      filePath: 'lib/views/widgets/inner.dart',
      parameters: [
        ParamInfo(name: 'value', typeDisplay: 'int', isRequired: true),
      ],
      children: [],
      providers: [],
    );

    const root = WidgetNode(
      className: 'MyWidget',
      filePath: 'lib/views/widgets/my_widget.dart',
      parameters: [
        ParamInfo(name: 'title', typeDisplay: 'String', isRequired: true),
      ],
      children: [WidgetChildEdge(node: child)],
      providers: [ProviderUsage(name: 'fooProvider')],
    );

    expect(root.className, 'MyWidget');
    expect(root.children, hasLength(1));
    expect(root.children.first.node.className, '_Inner');
    expect(root.providerNames, ['fooProvider']);
    expect(root.isCircular, isFalse);
  });

  test('WidgetNode can be marked circular', () {
    const node = WidgetNode(
      className: 'MyWidget',
      filePath: 'lib/views/widgets/my_widget.dart',
      parameters: [],
      children: [],
      providers: [],
      isCircular: true,
    );

    expect(node.isCircular, isTrue);
  });
}
