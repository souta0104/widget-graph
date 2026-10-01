import 'param_info.dart';

class WidgetChildEdge {
  const WidgetChildEdge({required this.node, this.condition});

  final WidgetNode node;
  final String? condition;
}

class WidgetNode {
  const WidgetNode({
    required this.className,
    required this.filePath,
    required this.parameters,
    required this.children,
    required this.providerNames,
    this.isCircular = false,
  });

  final String className;
  final String filePath;
  final List<ParamInfo> parameters;
  final List<WidgetChildEdge> children;
  final List<String> providerNames;
  final bool isCircular;
}
