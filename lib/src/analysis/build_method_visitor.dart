import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

import '../models/provider_usage.dart';

class BuildMethodScanResult {
  const BuildMethodScanResult({required this.providers});

  final List<ProviderUsage> providers;
  List<String> get providerNames => providers.map((p) => p.name).toList();
}

const _refMethodNames = {'watch', 'read', 'listen'};

Future<BuildMethodScanResult> scanBuildMethod(
  MethodDeclaration buildMethod,
) async => BuildMethodScanResult(
  providers: await ProviderScanner().scan(buildMethod.body),
);

class ProviderScanner {
  final _resolver = _ProviderResolver();

  Future<List<ProviderUsage>> scan(AstNode node) async {
    final visitor = _ProviderVisitor();
    node.accept(visitor);
    final providers = <String, ProviderUsage>{};
    for (final access in visitor.accesses) {
      final provider = await _resolver.resolve(access.expression, {});
      if (provider == null) continue;
      final previous = providers[provider.key];
      providers[provider.key] = ProviderUsage(
        name: provider.name,
        filePath: provider.filePath,
        line: provider.line,
        sourcePath: provider.sourcePath,
        sourceLine: provider.sourceLine,
        accessKinds: {...?previous?.accessKinds, access.kind},
      );
    }
    return providers.values.toList();
  }

  Future<List<ProviderUsage>> dependencies(ProviderUsage provider) async {
    final element = _resolver.elements[provider.key];
    if (element == null) return [];
    final node = (await _resolver._declaration(element))?.node;
    if (node is! VariableDeclaration) return [];
    final origin = await _resolver._providerOrigin(node);
    if (origin != null) return scan(origin.node);
    final initializer = node.initializer;
    if (initializer is InstanceCreationExpression &&
        initializer.argumentList.arguments.isNotEmpty) {
      final callback = initializer.argumentList.arguments.first;
      final target = switch (callback) {
        Identifier() => callback.element,
        ConstructorReference() =>
          callback.constructorName.element?.enclosingElement,
        _ => null,
      };
      final origin = target == null
          ? null
          : (await _resolver._declaration(target))?.node;
      return scan(origin ?? callback);
    }
    return [];
  }

  Future<List<ProviderUsage>> declaredIn(CompilationUnit unit) async {
    final providers = <ProviderUsage>[];
    final declarations = unit.declarations
        .whereType<TopLevelVariableDeclaration>();
    for (final declaration in declarations) {
      for (final variable in declaration.variables.variables) {
        final element = variable.declaredFragment?.element;
        if (element is! VariableElement) continue;
        final type = element.type;
        if (type is! InterfaceType ||
            ![type, ...type.allSupertypes].any(
              (type) =>
                  const {
                    'ProviderBase',
                    'Family',
                  }.contains(type.element.name) &&
                  type.element.library.uri.pathSegments.firstOrNull ==
                      'riverpod',
            )) {
          continue;
        }
        final provider = await _resolver._resolveElement(element, {});
        if (provider != null) providers.add(provider);
      }
    }
    return providers;
  }
}

class _ProviderVisitor extends RecursiveAstVisitor<void> {
  final accesses = <({Expression expression, String kind})>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_refMethodNames.contains(node.methodName.name)) {
      final type = node.target?.staticType;
      if (type is InterfaceType &&
          [type, ...type.allSupertypes].any(
            (ref) =>
                ref.element.name == 'WidgetRef' || ref.element.name == 'Ref',
          ) &&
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
  final elements = <String, Element>{};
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

  Future<FragmentDeclarationResult?> _providerOrigin(
    VariableDeclaration node,
  ) async {
    final declaration = node.parent?.parent;
    if (declaration is! TopLevelVariableDeclaration) return null;
    for (final annotation in declaration.metadata) {
      final arguments = annotation.arguments?.arguments;
      if (annotation.name.name != 'ProviderFor' ||
          arguments == null ||
          arguments.length != 1) {
        continue;
      }
      final target = arguments.single;
      if (target is Identifier && target.element != null) {
        return _declaration(target.element!);
      }
    }
    return null;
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
    final origin = node is VariableDeclaration
        ? await _providerOrigin(node)
        : null;
    final unit = declaration?.resolvedUnit;
    final offset = element.firstFragment.nameOffset;
    final provider = ProviderUsage(
      name: element.name ?? '(unknown)',
      filePath: unit?.path,
      sourcePath: origin?.resolvedUnit?.path,
      sourceLine: origin?.resolvedUnit?.lineInfo
          .getLocation(origin.node.offset)
          .lineNumber,
      line: unit == null || offset == null
          ? null
          : unit.lineInfo.getLocation(offset).lineNumber,
    );
    elements[provider.key] = element;
    return provider;
  }
}
