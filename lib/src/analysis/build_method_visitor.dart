import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

import '../models/provider_usage.dart';

class BuildMethodScanResult {
  const BuildMethodScanResult({required this.providers});

  final List<ProviderUsage> providers;
  List<String> get providerNames => providers.map((p) => p.name).toList();
}

const _refMethodNames = {'watch', 'read', 'listen'};

Future<BuildMethodScanResult> scanBuildMethod(
  MethodDeclaration buildMethod,
) async {
  final visitor = _ProviderVisitor();
  buildMethod.body.accept(visitor);
  final providers = <String, ProviderUsage>{};
  final resolver = _ProviderResolver();
  for (final access in visitor.accesses) {
    final provider = await resolver.resolve(access.expression, {});
    if (provider == null) continue;
    final key = '${provider.filePath}#${provider.name}';
    final previous = providers[key];
    providers[key] = ProviderUsage(
      name: provider.name,
      filePath: provider.filePath,
      line: provider.line,
      accessKinds: {...?previous?.accessKinds, access.kind},
    );
  }
  return BuildMethodScanResult(providers: providers.values.toList());
}

class _ProviderVisitor extends RecursiveAstVisitor<void> {
  final accesses = <({Expression expression, String kind})>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_refMethodNames.contains(node.methodName.name)) {
      final targetType = node.target?.staticType?.getDisplayString();
      if ((targetType == 'WidgetRef' || targetType == 'Ref') &&
          node.argumentList.arguments.isNotEmpty) {
        accesses.add((
          expression: node.argumentList.arguments.first.argumentExpression,
          kind: node.methodName.name,
        ));
      }
    }
    super.visitMethodInvocation(node);
  }
}

class _ProviderResolver {
  final _declarations = <Element, FragmentDeclarationResult?>{};

  Future<FragmentDeclarationResult?> _declaration(Element element) async {
    if (_declarations.containsKey(element)) return _declarations[element];
    final session = element.session;
    final library = element.library;
    if (session == null || library == null) return null;
    final result = await session.getResolvedLibraryByElement(library);
    final declaration = result is ResolvedLibraryResult
        ? result.getFragmentDeclaration(element.firstFragment)
        : null;
    _declarations[element] = declaration;
    return declaration;
  }

  Future<ProviderUsage?> resolve(
    Expression expression,
    Set<Element> seen,
  ) async {
    if (expression is ParenthesizedExpression) {
      return resolve(expression.expression, seen);
    }
    if (expression is PrefixedIdentifier) {
      if (expression.prefix.element is InterfaceElement) return null;
      if (expression.prefix.element is PrefixElement) {
        return _resolveElement(expression.identifier.element, seen);
      }
      // A field accessed through `this` or another object has its own element.
      if (expression.identifier.element is PropertyAccessorElement &&
          !{'notifier', 'future'}.contains(expression.identifier.name)) {
        return _resolveElement(expression.identifier.element, seen);
      }
      return resolve(expression.prefix, seen);
    }
    if (expression is Identifier) {
      return _resolveElement(expression.element, seen);
    }
    if (expression is PropertyAccess) {
      if (!{'notifier', 'future'}.contains(expression.propertyName.name)) {
        return _resolveElement(expression.propertyName.element, seen);
      }
      final target = expression.target;
      return target == null ? null : resolve(target, seen);
    }
    if (expression is MethodInvocation) {
      final target = expression.target;
      return target == null
          ? _resolveElement(expression.methodName.element, seen)
          : resolve(target, seen);
    }
    if (expression is FunctionExpressionInvocation) {
      return resolve(expression.function, seen);
    }
    return null;
  }

  Future<ProviderUsage?> _resolveElement(
    Element? element,
    Set<Element> seen,
  ) async {
    if (element is PropertyAccessorElement) element = element.variable;
    if (element is! VariableElement) return null;
    element = element.baseElement as VariableElement;
    if (!seen.add(element)) return null;
    final declaration = await _declaration(element);
    final node = declaration?.node;
    if (node is VariableDeclaration && node.initializer != null) {
      final original = await resolve(node.initializer!, seen);
      if (original != null) return original;
    }
    final unit = declaration?.resolvedUnit;
    final offset = element.firstFragment.nameOffset;
    return ProviderUsage(
      name: element.name ?? '(unknown)',
      filePath: unit?.path,
      line: unit == null || offset == null
          ? null
          : unit.lineInfo.getLocation(offset).lineNumber,
    );
  }
}
