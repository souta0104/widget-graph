import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/line_info.dart';

import '../models/widget_node.dart';
import '../models/provider_usage.dart';
import 'build_method_visitor.dart';
import 'param_extractor.dart';
import 'widget_type_checker.dart';

class WidgetTreeBuilder {
  WidgetTreeBuilder({required this.projectPackageName});

  /// このプロジェクト自身のpubspec.yamlの`name`。build()の展開(このクラス
  /// 自身のbuild()を辿ってさらに子を探す)は、このパッケージ配下で定義
  /// されたWidgetクラスに対してのみ行う。Flutter SDKやpubパッケージ側の
  /// Widget(Column, Text, Materialなど)は、build()内で直接ネストされて
  /// 見えている子(コンストラクタ引数として渡されたWidget)はそのまま
  /// 反映するが、そのWidget自身のSDK側build()実装までは展開しない。
  final String projectPackageName;
  final providerScanner = ProviderScanner();
  final _fileContents = <String, String>{};
  final _lineInfo = <String, LineInfo>{};
  final _branches = <(String, int, int), WidgetBranch>{};

  final Map<String, WidgetNode> _cache = {};
  final Set<String> _inProgress = {};

  Future<WidgetNode> build(InterfaceElement element) async {
    final key = _cacheKey(element);

    final cached = _cache[key];
    if (cached != null) return cached;

    if (_inProgress.contains(key)) {
      return WidgetNode(
        className: element.name ?? '(unknown)',
        filePath: _filePath(element),
        definitionLine: _definitionLine(element),
        parameters: extractParams(element),
        children: const [],
        providers: const [],
        isCircular: true,
      );
    }

    _inProgress.add(key);

    try {
      final parameters = extractParams(element);
      final buildMethod = await _findBuildMethod(element);

      var children = const <WidgetChildEdge>[];
      var providers = const <ProviderUsage>[];
      var branches = const <WidgetBranch>[];

      if (buildMethod != null) {
        providers = await providerScanner.scan(buildMethod.body);
        final visitor = _scanChildren(buildMethod.body);
        branches = [
          for (final branch in visitor.branches) await _describeBranch(branch),
        ];
        children = [for (final child in visitor.found) await _buildEdge(child)];
      }

      final node = WidgetNode(
        className: element.name ?? '(unknown)',
        filePath: _filePath(element),
        definitionLine: _definitionLine(element),
        parameters: parameters,
        children: children,
        providers: providers,
        branches: branches,
      );

      _cache[key] = node;
      return node;
    } finally {
      _inProgress.remove(key);
    }
  }

  /// `creation`(あるbuild()メソッド内で見つかったWidget生成式)を1つの
  /// ツリーノードに変換する。`creation`自身のコンストラクタ引数の中に、
  /// さらにネストされたWidget生成式が構文上見つかった場合は、それらを
  /// そのまま子として採用する(そのクラス自身のbuild()は辿らない)。
  /// ネストされたWidget生成が無い場合(構文上の葉)は、そのクラスが
  /// このプロジェクト配下で定義されていれば`build()`を辿って展開し、
  /// そうでなければ(Flutter SDK/pubパッケージ)展開せず葉ノードとする。
  Future<WidgetNode> _buildFromCreation(
    InstanceCreationExpression creation,
  ) async {
    final element = (creation.staticType as InterfaceType).element;
    final directChildren = _scanChildren(
      creation,
      includeNestedBranches: false,
    ).found;
    final isProjectElement = _isProjectElement(element);

    // Project Widgetでは、コンストラクタ引数にWidgetが渡されていても
    // 自身のbuild()を展開する。引数側だけを採用すると、_TabContentのように
    // 引数のWidget以外をbuild()内で生成するWidgetが欠落する。
    final builtNode = isProjectElement ? await build(element) : null;

    // Widget引数を持たないproject Widgetはbuild()の結果をそのまま返す。
    // これにより循環参照フラグと、同じWidget classのキャッシュ共有を保つ。
    if (directChildren.isEmpty && builtNode != null) return builtNode;

    if (directChildren.isNotEmpty || builtNode != null) {
      final passedChildren = [
        for (final child in directChildren)
          await _buildEdge(child, isConstructorArgument: true),
      ];
      return WidgetNode(
        className: element.name ?? '(unknown)',
        filePath: _filePath(element),
        definitionLine: _definitionLine(element),
        parameters: extractParams(element),
        children: [...?builtNode?.children, ...passedChildren],
        providers: builtNode?.providers ?? const [],
        branches: builtNode?.branches ?? const [],
        isCircular: builtNode?.isCircular ?? false,
      );
    }

    // 外部(Flutter SDK/pubパッケージ)の葉ノードはbuild()を展開しない
    // ため循環の心配がなく、クラス単位でそのまま使い回せる。`--all`実行
    // 時にはTextやSizedBoxのような共通Widgetがアプリ全体で大量に出現
    // するため、ここでもキャッシュしないと`extractParams`の再計算だけで
    // 実行時間が大きく悪化する。
    final key = _cacheKey(element);
    final cached = _cache[key];
    if (cached != null) return cached;

    final node = WidgetNode(
      className: element.name ?? '(unknown)',
      filePath: _filePath(element),
      definitionLine: _definitionLine(element),
      parameters: extractParams(element),
      children: const [],
      providers: const [],
    );
    _cache[key] = node;
    return node;
  }

  /// `scanRoot`の直接の子孫を辿り、Widgetの生成式を集める。あるWidget生成
  /// 式に到達したら、その内部(コンストラクタ引数)へはここでは潜らず
  /// (呼び出し元が`_buildFromCreation`で個別に潜る)、それ以外の式は
  /// 通常通り再帰的に探索を続ける。
  _DirectWidgetChildVisitor _scanChildren(
    AstNode scanRoot, {
    bool includeNestedBranches = true,
  }) {
    final visitor = _DirectWidgetChildVisitor(includeNestedBranches);
    scanRoot.visitChildren(visitor);
    return visitor;
  }

  Future<WidgetChildEdge> _buildEdge(
    _ChildCreation child, {
    bool isConstructorArgument = false,
  }) async {
    final unit = child.creation.thisOrAncestorOfType<CompilationUnit>()!;
    return WidgetChildEdge(
      node: await _buildFromCreation(child.creation),
      condition: child.condition,
      instantiatedFrom: unit.declaredFragment?.source.fullName,
      instantiationLine: unit.lineInfo
          .getLocation(child.creation.offset)
          .lineNumber,
      isConstructorArgument: isConstructorArgument,
      branches: [
        for (final branch in child.branches) await _describeBranch(branch),
      ],
    );
  }

  String _readSource(String path) =>
      _fileContents.putIfAbsent(path, () => File(path).readAsStringSync());

  SourceCode _snippet(AstNode node) {
    final unit = node.thisOrAncestorOfType<CompilationUnit>()!;
    final path = unit.declaredFragment!.source.fullName;
    return (
      path: path,
      line: unit.lineInfo.getLocation(node.offset).lineNumber,
      code: _readSource(path).substring(node.offset, node.end),
    );
  }

  int? _definitionLine(InterfaceElement element) {
    final offset = element.firstFragment.nameOffset;
    if (offset == null) return null;
    final path = _filePath(element);
    final lines = _lineInfo.putIfAbsent(
      path,
      () => LineInfo.fromContent(_readSource(path)),
    );
    return lines.getLocation(offset).lineNumber;
  }

  Future<WidgetBranch> _describeBranch(_BranchSyntax branch) async {
    final source = _snippet(branch.node);
    final key = (source.path, branch.node.offset, branch.node.end);
    final cached = _branches[key];
    if (cached != null) return cached;

    final references = _ConditionReferences();
    for (final expression in branch.inputs) {
      expression.accept(references);
    }
    final dependencies = <SourceCode>{};
    for (var index = 0; index < references.elements.length; index++) {
      final element = references.elements[index];
      final library = element.library;
      if (library == null || !_isProjectLibrary(library)) continue;
      final result = await element.session?.getResolvedLibraryByElement(
        library,
      );
      if (result is! ResolvedLibraryResult) continue;
      final node = result.getFragmentDeclaration(element.firstFragment)?.node;
      if (node == null) continue;
      final snippet = node is VariableDeclaration
          ? node.thisOrAncestorMatching<AstNode>(
                  (ancestor) =>
                      ancestor is VariableDeclarationStatement ||
                      ancestor is FieldDeclaration ||
                      ancestor is TopLevelVariableDeclaration,
                ) ??
                node
          : node;
      final dependency = _snippet(snippet);
      if (!dependencies.add(dependency)) continue;
      node.accept(references);
    }
    return _branches[key] = WidgetBranch(
      source: source,
      dependencies: dependencies.toList(),
    );
  }

  bool _isProjectLibrary(LibraryElement library) {
    final uri = library.uri;
    return uri.scheme == 'file' ||
        (uri.scheme == 'package' &&
            uri.pathSegments.firstOrNull == projectPackageName);
  }

  bool _isProjectElement(InterfaceElement element) {
    final uri = element.library.uri;
    if (uri.scheme != 'package') {
      // 解析対象の`lib/`外(このパッケージのテストフィクスチャなど)は
      // file:スキームになるため、プロジェクト内として扱う。
      return true;
    }
    return uri.pathSegments.isNotEmpty &&
        uri.pathSegments.first == projectPackageName;
  }

  String _cacheKey(InterfaceElement element) =>
      '${_filePath(element)}#${element.name}';

  String _filePath(InterfaceElement element) {
    return element.firstFragment.libraryFragment.source.fullName;
  }

  Future<ClassDeclaration?> _resolveClassDeclaration(
    InterfaceElement element,
  ) async {
    final session = element.session;
    if (session == null) return null;

    final libResult = await session.getResolvedLibraryByElement(
      element.library,
    );
    if (libResult is! ResolvedLibraryResult) return null;

    final declResult = libResult.getFragmentDeclaration(element.firstFragment);
    final node = declResult?.node;
    return node is ClassDeclaration ? node : null;
  }

  Future<MethodDeclaration?> _findBuildMethod(InterfaceElement element) async {
    final classNode = await _resolveClassDeclaration(element);
    if (classNode == null) return null;

    MethodDeclaration? createState;
    MethodDeclaration? build;
    for (final member in classNode.body.members) {
      if (member is MethodDeclaration) {
        if (member.name.lexeme == 'createState') createState = member;
        if (member.name.lexeme == 'build') build = member;
      }
    }

    if (createState == null) return build;

    final stateElement = _resolveCreatedStateElement(createState);
    if (stateElement == null) return null;

    final stateClassNode = await _resolveClassDeclaration(stateElement);
    if (stateClassNode == null) return null;

    for (final member in stateClassNode.body.members) {
      if (member is MethodDeclaration && member.name.lexeme == 'build') {
        return member;
      }
    }
    return null;
  }

  InterfaceElement? _resolveCreatedStateElement(MethodDeclaration createState) {
    final body = createState.body;
    Expression? returnExpr;
    if (body is ExpressionFunctionBody) {
      returnExpr = body.expression;
    } else if (body is BlockFunctionBody) {
      for (final statement in body.block.statements) {
        if (statement is ReturnStatement && statement.expression != null) {
          returnExpr = statement.expression;
          break;
        }
      }
    }

    final type = returnExpr?.staticType;
    return type is InterfaceType ? type.element : null;
  }
}

typedef _BranchSyntax = ({AstNode node, List<AstNode> inputs});
typedef _ChildCreation = ({
  InstanceCreationExpression creation,
  String? condition,
  List<_BranchSyntax> branches,
});

class _ConditionReferences extends RecursiveAstVisitor<void> {
  final elements = <Element>[];
  final _seen = <Element>{};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final element = node.element?.nonSynthetic;
    if (element is VariableElement || element is ExecutableElement) {
      final target = element!.baseElement;
      if (_seen.add(target)) elements.add(target);
    }
  }
}

class _DirectWidgetChildVisitor extends RecursiveAstVisitor<void> {
  _DirectWidgetChildVisitor(this.includeNestedBranches);

  final bool includeNestedBranches;
  final found = <_ChildCreation>[];
  final branches = <_BranchSyntax>[];
  final _active = <({String label, _BranchSyntax branch})>[];
  int _widgetDepth = 0;

  _BranchSyntax _branch(AstNode node, List<AstNode> inputs) {
    final branch = (node: node, inputs: inputs);
    branches.add(branch);
    return branch;
  }

  void _visitBranch(String label, AstNode node, _BranchSyntax branch) {
    _active.add((label: label, branch: branch));
    node.accept(this);
    _active.removeLast();
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final staticType = node.staticType;
    if (staticType is! InterfaceType || !isWidgetElement(staticType.element)) {
      super.visitInstanceCreationExpression(node);
      return;
    }
    if (_widgetDepth == 0) {
      found.add((
        creation: node,
        condition: _active.isEmpty
            ? null
            : _active.map((entry) => entry.label).join(' && '),
        branches: _active.map((entry) => entry.branch).toList(),
      ));
    }
    if (!includeNestedBranches) return;
    _widgetDepth++;
    super.visitInstanceCreationExpression(node);
    _widgetDepth--;
  }

  @override
  void visitIfStatement(IfStatement node) {
    node.expression.accept(this);
    final clause = node.caseClause;
    final branch = _branch(node, [node.expression, if (clause != null) clause]);
    final label = [
      node.expression.toSource(),
      if (clause != null) clause.toSource(),
    ].join(' ');
    _visitBranch(label, node.thenStatement, branch);
    final otherwise = node.elseStatement;
    if (otherwise != null) _visitBranch('else', otherwise, branch);
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    node.condition.accept(this);
    final branch = _branch(node, [node.condition]);
    _visitBranch(node.condition.toSource(), node.thenExpression, branch);
    _visitBranch('else', node.elseExpression, branch);
  }

  @override
  void visitIfElement(IfElement node) {
    node.expression.accept(this);
    final clause = node.caseClause;
    final branch = _branch(node, [node.expression, if (clause != null) clause]);
    final label = [
      node.expression.toSource(),
      if (clause != null) clause.toSource(),
    ].join(' ');
    _visitBranch(label, node.thenElement, branch);
    final otherwise = node.elseElement;
    if (otherwise != null) _visitBranch('else', otherwise, branch);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    node.expression.accept(this);
    final branch = _branch(node, [
      node.expression,
      for (final member in node.members)
        if (member is SwitchPatternCase)
          member.guardedPattern
        else if (member is SwitchCase)
          member.expression,
    ]);
    for (final member in node.members) {
      final label = switch (member) {
        SwitchCase() => member.expression.toSource(),
        SwitchPatternCase() => _switchPatternLabel(member.guardedPattern),
        SwitchDefault() => 'default',
      };
      _visitBranch(label, member, branch);
    }
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    node.expression.accept(this);
    final branch = _branch(node, [
      node.expression,
      for (final item in node.cases) item.guardedPattern,
    ]);
    for (final item in node.cases) {
      _visitBranch(
        _switchPatternLabel(item.guardedPattern),
        item.expression,
        branch,
      );
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (!const {'when', 'maybeWhen', 'whenOrNull'}.contains(name)) {
      super.visitMethodInvocation(node);
      return;
    }
    final target = node.target;
    final branch = _branch(node, [if (target != null) target]);
    target?.accept(this);
    for (final argument in node.argumentList.arguments) {
      if (argument is NamedArgument) {
        _visitBranch(
          '$name.${argument.name.lexeme}',
          argument.argumentExpression,
          branch,
        );
      } else {
        argument.accept(this);
      }
    }
  }

  String _switchPatternLabel(GuardedPattern guardedPattern) {
    final label = guardedPattern.toSource();
    return label == '_' ? 'default' : label;
  }
}
