import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

class BuildMethodScanResult {
  const BuildMethodScanResult({required this.providerNames});

  final List<String> providerNames;
}

const _refMethodNames = {'watch', 'read', 'listen'};

BuildMethodScanResult scanBuildMethod(MethodDeclaration buildMethod) {
  final visitor = _ProviderVisitor();
  buildMethod.body.accept(visitor);
  return BuildMethodScanResult(providerNames: visitor.providerNames);
}

class _ProviderVisitor extends RecursiveAstVisitor<void> {
  final List<String> providerNames = [];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_refMethodNames.contains(node.methodName.name)) {
      final targetType = node.target?.staticType;
      if (targetType != null &&
          (targetType.getDisplayString() == 'WidgetRef' ||
              targetType.getDisplayString() == 'Ref')) {
        final providerName = _resolveProviderName(
          node.argumentList.arguments.first.argumentExpression,
        );
        if (providerName != null && !providerNames.contains(providerName)) {
          providerNames.add(providerName);
        }
      }
    }
    super.visitMethodInvocation(node);
  }

  String? _resolveProviderName(Expression expression) {
    if (expression is PrefixedIdentifier) {
      // import prefix (e.g. `some_lib.fooProvider`) と、providerの`.notifier`/
      // `.future`のようなプロパティアクセス(構文上は同じPrefixedIdentifier
      // の形になる)を区別する。前者だけ`identifier`側(実際のprovider名)を
      // 採用し、後者は`prefix`側(provider変数自体)を再帰的に解決する。
      final prefixElement = expression.prefix.element;
      if (prefixElement is PrefixElement) {
        return expression.identifier.name;
      }
      return _resolveProviderName(expression.prefix);
    }
    if (expression is Identifier) {
      return expression.name;
    }
    if (expression is PropertyAccess) {
      // family呼び出し+プロパティアクセス: fooProvider(id).notifier
      final target = expression.target;
      return target == null ? null : _resolveProviderName(target);
    }
    if (expression is MethodInvocation) {
      // family provider call: fooProvider(id) や select チェーン: fooProvider.select(...)
      if (expression.target != null) {
        return _resolveProviderName(expression.target!);
      }
      return expression.methodName.name;
    }
    if (expression is FunctionExpressionInvocation) {
      return _resolveProviderName(expression.function);
    }
    return null;
  }
}
