import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

import 'source_file_scanner.dart';

typedef WidgetReference = ({String label, String path, int line});

Future<List<WidgetReference>> findWidgetReferences(
  InterfaceElement widget,
  String libRoot,
  AnalysisContext context,
) async {
  final files = {
    for (final path in listDartFiles(libRoot))
      path: File(path).readAsStringSync(),
  };
  final units = <String, ResolvedUnitResult>{};
  final references = <WidgetReference>{};
  final pending = <Element>[widget.baseElement];
  final seen = <Element>{};
  for (var i = 0; i < pending.length; i++) {
    final target = pending[i];
    if (!seen.add(target)) continue;
    final owner = target.enclosingElement;
    final token = target is MethodElement ? owner?.name : target.name;
    if (token == null) continue;
    final pattern = RegExp(r'\b' + RegExp.escape(token) + r'\b');
    for (final file in files.entries) {
      if (!pattern.hasMatch(file.value)) continue;
      var unit = units[file.key];
      if (unit == null) {
        final result = await context.currentSession.getResolvedUnit(file.key);
        if (result is! ResolvedUnitResult) continue;
        unit = units[file.key] = result;
      }
      unit.unit.accept(
        _ReferenceVisitor(target, (node) {
          final method = node.thisOrAncestorOfType<MethodDeclaration>();
          final function = node.thisOrAncestorOfType<FunctionDeclaration>();
          final enclosingClass = node.thisOrAncestorOfType<ClassDeclaration>();
          final member =
              method?.declaredFragment?.element ??
              function?.declaredFragment?.element;
          if (member is TopLevelFunctionElement ||
              (member is MethodElement && member.isStatic)) {
            pending.add(member!.baseElement);
          }
          final label = [
            enclosingClass?.namePart.typeName.lexeme,
            method?.name.lexeme ?? function?.name.lexeme,
          ].nonNulls.join('.');
          references.add((
            label: label,
            path: unit!.path,
            line: unit.lineInfo.getLocation(node.offset).lineNumber,
          ));
        }),
      );
    }
  }
  return references.toList();
}

class _ReferenceVisitor extends RecursiveAstVisitor<void> {
  _ReferenceVisitor(this.target, this.onReference);

  final Element target;
  final void Function(AstNode) onReference;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (node.constructorName.element?.enclosingElement.baseElement == target) {
      onReference(node);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.element?.baseElement == target) onReference(node);
    super.visitMethodInvocation(node);
  }
}
