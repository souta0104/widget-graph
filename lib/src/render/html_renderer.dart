import 'dart:convert';

import 'package:path/path.dart' as p;

import '../models/widget_node.dart';
import 'github_source.dart';

String renderHtml(
  List<WidgetNode> roots, {
  String? projectRoot,
  GitHubSource? githubSource,
  String projectPackageName = 'widget_graph',
}) {
  // typeDisplayなどに `</script>` が含まれていてもscriptタグを閉じてしまわ
  // ないようエスケープする。
  final data = jsonEncode(
    roots
        .map(
          (node) =>
              _nodeToJson(node, projectRoot, projectPackageName, githubSource),
        )
        .toList(),
  ).replaceAll('</', r'<\/');

  return '''
<!DOCTYPE html>
<html lang="ja">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Widget Dependency Graph</title>
<style>
  :root { color-scheme: light dark; --line: #d0d7de; --muted: #656d76; --accent: #0969da; --surface: #fff; --canvas: #f6f8fa; }
  @media (prefers-color-scheme: dark) { :root { --line: #30363d; --muted: #8b949e; --accent: #58a6ff; --surface: #161b22; --canvas: #0d1117; } }
  * { box-sizing: border-box; }
  body { font-family: system-ui, sans-serif; margin: 0; color: CanvasText; background: var(--surface); }
  header { display: flex; align-items: center; gap: 8px; padding: 12px 16px; border-bottom: 1px solid var(--line); }
  header h1 { font-size: 16px; margin: 0 auto 0 0; }
  button { font: inherit; color: inherit; }
  .toolbar button { border: 1px solid var(--line); border-radius: 5px; background: var(--surface); padding: 5px 9px; cursor: pointer; }
  #layout { display: grid; grid-template-columns: minmax(260px, 42%) 1fr; height: calc(100vh - 49px); }
  #tree-pane { overflow: auto; padding: 12px; background: var(--canvas); border-right: 1px solid var(--line); }
  #detail-pane { overflow: auto; padding: 24px; }
  .tree-node { min-width: max-content; }
  .tree-row { min-height: 32px; display: flex; align-items: center; gap: 4px; }
  .toggle { flex: 0 0 30px; width: 30px; height: 30px; padding: 0; border: 0; background: transparent; cursor: pointer; color: var(--muted); font-size: 18px; }
  .toggle:disabled { cursor: default; }
  .select-node { border: 0; border-radius: 4px; padding: 4px 7px; background: transparent; cursor: pointer; text-align: left; }
  .select-node:hover, .select-node[aria-selected="true"] { background: color-mix(in srgb, var(--accent) 16%, transparent); }
  .condition { color: #8250df; font-size: 12px; margin-left: 4px; }
  .tree-children { margin-left: 14px; padding-left: 12px; border-left: 1px solid var(--line); }
  .tree-children > .tree-node { position: relative; }
  .tree-children > .tree-node::before { content: ''; position: absolute; top: 16px; left: -12px; width: 12px; border-top: 1px solid var(--line); }
  .tree-children > .tree-node:last-child::after { content: ''; position: absolute; top: 17px; bottom: 0; left: -13px; border-left: 1px solid var(--canvas); }
  .tree-children[hidden] { display: none; }
  .empty { color: var(--muted); }
  h2 { margin: 0 0 4px; font-size: 22px; }
  h3 { margin: 24px 0 8px; font-size: 15px; }
  .file-path, .meta { color: var(--muted); font-size: 13px; overflow-wrap: anywhere; }
  .path-line { display: flex; align-items: center; flex-wrap: wrap; gap: 8px; }
  .copy-path { border: 1px solid var(--line); border-radius: 5px; background: var(--surface); padding: 3px 8px; cursor: pointer; font-size: 12px; }
  .params { list-style: none; padding: 0; margin: 0; }
  .params li { padding: 8px 10px; border-bottom: 1px solid var(--line); font-family: ui-monospace, monospace; }
  .required { color: #cf222e; font-size: 12px; font-family: system-ui, sans-serif; }
  .optional { color: var(--muted); font-size: 12px; font-family: system-ui, sans-serif; }
  .type-name { color: #0550ae; } .type-primitive { color: #8250df; } .type-function { color: #cf222e; }
  .type-punctuation { color: var(--muted); } .type-nullable { color: #bf8700; }
  .provider-list { display: flex; flex-wrap: wrap; gap: 6px; padding: 0; list-style: none; }
  .provider-list a { color: inherit; text-decoration: underline; }
  .provider-access { border: 1px solid currentColor; border-radius: 4px; padding: 1px 4px; font-size: 11px; cursor: help; }
  .provider-access.watch { color: #0969da; }
  .provider-access.read { color: #8250df; }
  .provider-list li { border: 1px solid var(--line); border-radius: 12px; padding: 3px 9px; color: var(--accent); font-family: ui-monospace, monospace; }
  .circular { color: #cf222e; }
  @media (prefers-color-scheme: dark) { .type-name { color: #79c0ff; } .type-primitive { color: #d2a8ff; } .type-function { color: #ff7b72; } .type-nullable { color: #e3b341; } .condition { color: #d2a8ff; } }
  @media (max-width: 700px) { #layout { grid-template-columns: 1fr; grid-template-rows: minmax(35vh, 1fr) minmax(45vh, 1.5fr); height: auto; min-height: calc(100vh - 49px); } #tree-pane { border-right: 0; border-bottom: 1px solid var(--line); } #detail-pane { padding: 18px; } }
</style>
</head>
<body>
<header><h1>Widget Dependency Graph</h1><div class="toolbar"><button id="expand-all" type="button">全展開</button> <button id="collapse-all" type="button">全折りたたみ</button></div></header>
<main id="layout"><nav id="tree-pane" aria-label="Widget tree"></nav><section id="detail-pane" aria-live="polite"><p class="empty">Widgetを選択してください</p></section></main>
<script>
const roots = $data;
const treePane = document.getElementById('tree-pane');
const detailPane = document.getElementById('detail-pane');
const rows = [];
let selectedButton = null;

function appendText(parent, tag, text, className) {
  const element = document.createElement(tag);
  element.textContent = text;
  if (className) element.className = className;
  parent.appendChild(element);
  return element;
}

function renderType(target, type) {
  const tokens = type.match(/[A-Za-z_\$][\\w\$]*|[?<>(),.\\[\\]]|[^A-Za-z_\$?<>(),.\\[\\]]+/g) || [];
  for (const token of tokens) {
    let className = '';
    if (token === '?') className = 'type-nullable';
    else if (token === 'Function') className = 'type-function';
    else if (/^(int|String|bool|double|num|void|Object|dynamic|Never|Null)\$/.test(token)) className = 'type-primitive';
    else if (/^[A-Za-z_\$]/.test(token)) className = 'type-name';
    else if (token.length === 1 && '<>(),.[]'.includes(token)) className = 'type-punctuation';
    appendText(target, 'span', token, className);
  }
}

function providersIn(node, providers) {
  for (const provider of node.providers) providers.set(provider.permalink || provider.filePath + '#' + provider.name, provider);
  for (const edge of node.children) providersIn(edge.node, providers);
}

function showDetails(node, referencedFromFile) {
  detailPane.replaceChildren();
  appendText(detailPane, 'h2', node.className);
  const pathLine = document.createElement('div');
  pathLine.className = 'path-line';
  appendText(pathLine, 'div', node.rootRelativePath, 'file-path');
  const copyPath = appendText(pathLine, 'button', 'パスをコピー', 'copy-path');
  copyPath.type = 'button';
  copyPath.addEventListener('click', async () => {
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(node.rootRelativePath);
      } else {
        const input = document.createElement('textarea');
        input.value = node.rootRelativePath;
        input.style.position = 'fixed';
        input.style.opacity = '0';
        document.body.appendChild(input);
        input.select();
        const copied = document.execCommand('copy');
        input.remove();
        if (!copied) throw new Error('Clipboard copy failed');
      }
      copyPath.textContent = 'コピーしました';
      setTimeout(() => { copyPath.textContent = 'パスをコピー'; }, 1500);
    } catch (_) {
      copyPath.textContent = 'コピーできません';
    }
  });
  detailPane.appendChild(pathLine);
  appendText(detailPane, 'h3', 'インスタンス化元');
  appendText(detailPane, 'p', referencedFromFile || '解析対象のroot Widgetです', referencedFromFile ? 'file-path' : 'empty');
  if (node.isCircular) appendText(detailPane, 'p', '循環参照ノードです', 'circular');

  appendText(detailPane, 'h3', '引数');
  if (node.parameters.length) {
    const list = document.createElement('ul');
    list.className = 'params';
    for (const parameter of node.parameters) {
      const item = document.createElement('li');
      if (parameter.isRequired) appendText(item, 'span', 'required ', 'required');
      appendText(item, 'span', parameter.name + ': ');
      renderType(item, parameter.typeDisplay);
      if (!parameter.isRequired) appendText(item, 'span', ' (optional)', 'optional');
      list.appendChild(item);
    }
    detailPane.appendChild(list);
  } else appendText(detailPane, 'p', '引数はありません', 'empty');

  const providers = new Map();
  providersIn(node, providers);
  appendText(detailPane, 'h3', '配下のProvider');
  if (providers.size) {
    const list = document.createElement('ul');
    list.className = 'provider-list';
    for (const provider of [...providers.values()].sort((a, b) => a.name.localeCompare(b.name))) {
      const item = document.createElement('li');
      if (provider.permalink) {
        const link = appendText(item, 'a', provider.name);
        link.href = provider.permalink;
        link.target = '_blank';
        link.rel = 'noopener noreferrer';
      } else appendText(item, 'span', provider.name);
      list.appendChild(item);
    }
    detailPane.appendChild(list);
  } else appendText(detailPane, 'p', 'Providerはありません', 'empty');
}

function renderNode(edge, depth, referencedFromFile) {
  const node = edge.node;
  const wrapper = document.createElement('div');
  wrapper.className = 'tree-node';
  const row = document.createElement('div');
  row.className = 'tree-row';
  const children = document.createElement('div');
  children.className = 'tree-children';
  const hasChildren = node.children.length > 0;
  const toggle = document.createElement('button');
  toggle.type = 'button'; toggle.className = 'toggle';
  toggle.textContent = hasChildren ? (depth === 0 ? '▾' : '▸') : '';
  toggle.disabled = !hasChildren;
  toggle.setAttribute('aria-label', depth === 0 ? '折りたたむ' : '展開する');
  toggle.addEventListener('click', () => {
    children.hidden = !children.hidden;
    toggle.textContent = children.hidden ? '▸' : '▾';
    toggle.setAttribute('aria-label', children.hidden ? '展開する' : '折りたたむ');
  });
  const select = document.createElement('button');
  select.type = 'button'; select.className = 'select-node';
  select.textContent = node.className + (node.isCircular ? ' (circular reference)' : '');
  select.setAttribute('aria-selected', 'false');
  select.addEventListener('click', () => {
    if (selectedButton) selectedButton.setAttribute('aria-selected', 'false');
    selectedButton = select;
    select.setAttribute('aria-selected', 'true');
    showDetails(node, referencedFromFile);
  });
  row.append(toggle, select);
  for (const [kind, label] of [['watch', 'W'], ['read', 'R']]) {
    const names = node.providers.filter(p => p.accessKinds.includes(kind)).map(p => p.name);
    if (!names.length) continue;
    const badge = appendText(row, 'span', label, 'provider-access ' + kind);
    badge.title = kind + ':\\n' + names.join('\\n');
    badge.setAttribute('aria-label', kind + ': ' + names.join(', '));
    badge.tabIndex = 0;
  }
  if (edge.condition) appendText(row, 'span', '[if: ' + edge.condition + ']', 'condition');
  wrapper.appendChild(row);
  if (hasChildren) {
    children.hidden = depth !== 0;
    for (const child of node.children) children.appendChild(renderNode(child, depth + 1, child.instantiatedFrom));
    wrapper.appendChild(children);
  }
  rows.push({toggle, children});
  return wrapper;
}

for (const root of roots) treePane.appendChild(renderNode({node: root, condition: null}, 0, null));
document.getElementById('expand-all').addEventListener('click', () => {
  for (const {toggle, children} of rows) if (children) { children.hidden = false; toggle.textContent = '▾'; toggle.setAttribute('aria-label', '折りたたむ'); }
});
document.getElementById('collapse-all').addEventListener('click', () => {
  for (const {toggle, children} of rows) if (children) { children.hidden = true; toggle.textContent = '▸'; toggle.setAttribute('aria-label', '展開する'); }
});
</script>
</body>
</html>
''';
}

Map<String, dynamic> _nodeToJson(
  WidgetNode node,
  String? projectRoot,
  String projectPackageName,
  GitHubSource? githubSource,
) {
  return {
    'className': node.className,
    'filePath': node.filePath,
    'rootRelativePath': _rootRelativePath(
      node.filePath,
      projectRoot,
      projectPackageName,
    ),
    'isCircular': node.isCircular,
    'parameters': [
      for (final p in node.parameters)
        {
          'name': p.name,
          'typeDisplay': p.typeDisplay,
          'isRequired': p.isRequired,
        },
    ],
    'providers': [
      for (final provider in node.providers)
        {
          'name': provider.name,
          'filePath': provider.filePath,
          'line': provider.line,
          'accessKinds': provider.accessKinds.toList(),
          'permalink': githubSource?.permalink(
            provider.filePath,
            provider.line,
          ),
        },
    ],
    'children': [
      for (final edge in node.children)
        {
          'condition': edge.condition,
          'instantiatedFrom': edge.instantiatedFrom == null
              ? null
              : _rootRelativePath(
                  edge.instantiatedFrom!,
                  projectRoot,
                  projectPackageName,
                ),
          'node': _nodeToJson(
            edge.node,
            projectRoot,
            projectPackageName,
            githubSource,
          ),
        },
    ],
  };
}

String _rootRelativePath(
  String filePath,
  String? projectRoot,
  String projectPackageName,
) {
  if (projectRoot != null &&
      p.isAbsolute(filePath) &&
      p.isWithin(projectRoot, filePath)) {
    return p.relative(filePath, from: projectRoot);
  }
  final uri = Uri.tryParse(filePath);
  if (uri != null && uri.scheme == 'package') {
    final segments = uri.pathSegments;
    if (segments.isNotEmpty && segments.first == projectPackageName) {
      return p.posix.joinAll(['lib', ...segments.skip(1)]);
    }
  }
  if (uri != null && uri.scheme == 'file' && projectRoot != null) {
    final absolutePath = uri.toFilePath();
    if (p.isWithin(projectRoot, absolutePath)) {
      return p.relative(absolutePath, from: projectRoot);
    }
  }
  return filePath;
}
