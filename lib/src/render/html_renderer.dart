import 'dart:convert';

import '../models/widget_node.dart';

String renderHtml(List<WidgetNode> roots) {
  // typeDisplayなどに `</script>` が含まれていてもscriptタグを閉じてしまわ
  // ないようエスケープする。
  final data = jsonEncode(
    roots.map(_nodeToJson).toList(),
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
  .tree-row { min-height: 30px; display: flex; align-items: center; gap: 4px; }
  .toggle { width: 24px; height: 24px; padding: 0; border: 0; background: transparent; cursor: pointer; color: var(--muted); }
  .toggle:disabled { cursor: default; }
  .select-node { border: 0; border-radius: 4px; padding: 4px 7px; background: transparent; cursor: pointer; text-align: left; }
  .select-node:hover, .select-node[aria-selected="true"] { background: color-mix(in srgb, var(--accent) 16%, transparent); }
  .condition { color: #8250df; font-size: 12px; margin-left: 4px; }
  .tree-children { margin-left: 14px; padding-left: 8px; border-left: 1px solid var(--line); }
  .tree-children[hidden] { display: none; }
  .empty { color: var(--muted); }
  h2 { margin: 0 0 4px; font-size: 22px; }
  h3 { margin: 24px 0 8px; font-size: 15px; }
  .file-path, .meta { color: var(--muted); font-size: 13px; overflow-wrap: anywhere; }
  .params { list-style: none; padding: 0; margin: 0; }
  .params li { padding: 8px 10px; border-bottom: 1px solid var(--line); font-family: ui-monospace, monospace; }
  .required { color: #cf222e; font-size: 12px; font-family: system-ui, sans-serif; }
  .optional { color: var(--muted); font-size: 12px; font-family: system-ui, sans-serif; }
  .type-name { color: #0550ae; } .type-primitive { color: #8250df; } .type-function { color: #cf222e; }
  .type-punctuation { color: var(--muted); } .type-nullable { color: #bf8700; }
  .provider-list { display: flex; flex-wrap: wrap; gap: 6px; padding: 0; list-style: none; }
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
  for (const provider of node.providerNames) providers.add(provider);
  for (const edge of node.children) providersIn(edge.node, providers);
}

function showDetails(node) {
  detailPane.replaceChildren();
  appendText(detailPane, 'h2', node.className);
  appendText(detailPane, 'div', node.filePath, 'file-path');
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

  const providers = new Set();
  providersIn(node, providers);
  appendText(detailPane, 'h3', '配下のProvider');
  if (providers.size) {
    const list = document.createElement('ul');
    list.className = 'provider-list';
    for (const provider of [...providers].sort()) appendText(list, 'li', provider);
    detailPane.appendChild(list);
  } else appendText(detailPane, 'p', 'Providerはありません', 'empty');
}

function renderNode(edge, depth) {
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
    showDetails(node);
  });
  row.append(toggle, select);
  if (edge.condition) appendText(row, 'span', '[if: ' + edge.condition + ']', 'condition');
  wrapper.appendChild(row);
  if (hasChildren) {
    children.hidden = depth !== 0;
    for (const child of node.children) children.appendChild(renderNode(child, depth + 1));
    wrapper.appendChild(children);
  }
  rows.push({toggle, children});
  return wrapper;
}

for (const root of roots) treePane.appendChild(renderNode({node: root, condition: null}, 0));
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

Map<String, dynamic> _nodeToJson(WidgetNode node) {
  return {
    'className': node.className,
    'filePath': node.filePath,
    'isCircular': node.isCircular,
    'parameters': [
      for (final p in node.parameters)
        {
          'name': p.name,
          'typeDisplay': p.typeDisplay,
          'isRequired': p.isRequired,
        },
    ],
    'providerNames': node.providerNames,
    'children': [
      for (final edge in node.children)
        {'condition': edge.condition, 'node': _nodeToJson(edge.node)},
    ],
  };
}
