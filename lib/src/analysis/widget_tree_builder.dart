import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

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

      if (buildMethod != null) {
        providers = await providerScanner.scan(buildMethod.body);
        final directRoots = _directWidgetChildCreations(buildMethod.body);
        children = [
          for (final child in directRoots)
            WidgetChildEdge(
              node: await _buildFromCreation(child.creation),
              condition: child.condition,
              instantiatedFrom: child.creation
                  .thisOrAncestorOfType<CompilationUnit>()
                  ?.declaredFragment
                  ?.source
                  .fullName,
            ),
        ];
      }

      final node = WidgetNode(
        className: element.name ?? '(unknown)',
        filePath: _filePath(element),
        parameters: parameters,
        children: children,
        providers: providers,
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
    final directChildren = _directWidgetChildCreations(creation);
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
          WidgetChildEdge(
            isConstructorArgument: true,
            node: await _buildFromCreation(child.creation),
            condition: child.condition,
            instantiatedFrom: child.creation
                .thisOrAncestorOfType<CompilationUnit>()
                ?.declaredFragment
                ?.source
                .fullName,
          ),
      ];
      return WidgetNode(
        className: element.name ?? '(unknown)',
        filePath: _filePath(element),
        parameters: extractParams(element),
        children: [...?builtNode?.children, ...passedChildren],
        providers: builtNode?.providers ?? const [],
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
  List<({InstanceCreationExpression creation, String? condition})>
  _directWidgetChildCreations(AstNode scanRoot) {
    final visitor = _DirectWidgetChildVisitor();
    scanRoot.visitChildren(visitor);
    return visitor.found;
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

class _DirectWidgetChildVisitor extends RecursiveAstVisitor<void> {
  final List<({InstanceCreationExpression creation, String? condition})> found =
      [];
  final List<String> _conditions = [];

  void _visitWithCondition(String condition, AstNode node) {
    _conditions.add(condition);
    node.accept(this);
    _conditions.removeLast();
  }

  String? get _condition =>
      _conditions.isEmpty ? null : _conditions.join(' && ');

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final staticType = node.staticType;
    if (staticType is InterfaceType && isWidgetElement(staticType.element)) {
      found.add((creation: node, condition: _condition));
      return;
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    node.expression.accept(this);
    final caseClause = node.caseClause;
    final condition = [
      node.expression.toSource(),
      if (caseClause != null) caseClause.toSource(),
    ].join(' ');
    _visitWithCondition(condition, node.thenStatement);
    final elseStatement = node.elseStatement;
    if (elseStatement != null) _visitWithCondition('else', elseStatement);
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    node.condition.accept(this);
    _visitWithCondition(node.condition.toSource(), node.thenExpression);
    _visitWithCondition('else', node.elseExpression);
  }

  @override
  void visitIfElement(IfElement node) {
    node.expression.accept(this);
    _visitWithCondition(node.expression.toSource(), node.thenElement);
    final elseElement = node.elseElement;
    if (elseElement != null) _visitWithCondition('else', elseElement);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    node.expression.accept(this);
    for (final member in node.members) {
      final condition = switch (member) {
        SwitchCase() => member.expression.toSource(),
        SwitchPatternCase() => _switchPatternLabel(member.guardedPattern),
        SwitchDefault() => 'default',
      };
      _conditions.add(condition);
      member.visitChildren(this);
      _conditions.removeLast();
    }
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    node.expression.accept(this);
    for (final switchCase in node.cases) {
      final label = _switchPatternLabel(switchCase.guardedPattern);
      _visitWithCondition(
        label == '_' ? 'default' : label,
        switchCase.expression,
      );
    }
  }

  String _switchPatternLabel(GuardedPattern guardedPattern) {
    final whenClause = guardedPattern.whenClause;
    final label = [
      guardedPattern.pattern.toSource(),
      if (whenClause != null) whenClause.toSource(),
    ].join(' ');
    return label == '_' ? 'default' : label;
  }
}
