import 'param_info.dart';
import 'provider_usage.dart';

class WidgetChildEdge {
  const WidgetChildEdge({
    required this.node,
    this.condition,
    this.instantiatedFrom,
  });

  final WidgetNode node;
  final String? condition;
  final String? instantiatedFrom;
}

class WidgetNode {
  const WidgetNode({
    required this.className,
    required this.filePath,
    required this.parameters,
    required this.children,
    required this.providers,
    this.isCircular = false,
  });

  final String className;
  final String filePath;
  final List<ParamInfo> parameters;
  final List<WidgetChildEdge> children;
  final List<ProviderUsage> providers;
  List<String> get providerNames => providers.map((p) => p.name).toList();
  final bool isCircular;
}
