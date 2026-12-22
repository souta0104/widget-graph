import 'param_info.dart';
import 'provider_usage.dart';

typedef SourceCode = ({String path, int line, String code});

class WidgetBranch {
  const WidgetBranch({required this.source, required this.dependencies});

  final SourceCode source;
  final List<SourceCode> dependencies;
}

class WidgetChildEdge {
  const WidgetChildEdge({
    required this.node,
    this.condition,
    this.instantiatedFrom,
    this.instantiationLine,
    this.branches = const [],
    this.isConstructorArgument = false,
  });

  final WidgetNode node;
  final String? condition;
  final String? instantiatedFrom;
  final int? instantiationLine;
  final List<WidgetBranch> branches;
  final bool isConstructorArgument;
}

class WidgetNode {
  const WidgetNode({
    required this.className,
    required this.filePath,
    required this.parameters,
    required this.children,
    required this.providers,
    this.isCircular = false,
    this.definitionLine,
    this.branches = const [],
  });

  final String className;
  final String filePath;
  final int? definitionLine;
  final List<WidgetBranch> branches;
  final List<ParamInfo> parameters;
  final List<WidgetChildEdge> children;
  final List<ProviderUsage> providers;
  List<String> get providerNames => providers.map((p) => p.name).toList();
  final bool isCircular;
}
