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
  body { font-family: system-ui, sans-serif; margin: 0; color: CanvasText; background: var(--surface); display: grid; grid-template-rows: auto minmax(0, 1fr); height: 100dvh; }
  header { padding: 14px 20px; border-bottom: 1px solid var(--line); }
  h1 { font-size: 16px; margin: 0; }
  button, input { font: inherit; color: inherit; }
  :focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  #layout { display: grid; grid-template-columns: minmax(280px, 42%) minmax(0, 1fr); min-height: 0; }
  .sidebar { min-width: 0; min-height: 0; display: grid; grid-template-rows: auto minmax(0, 1fr); background: var(--canvas); border-right: 1px solid var(--line); }
  .tree-tools { padding: 16px; border-bottom: 1px solid var(--line); }
  .tree-tools label { display: block; font-size: 13px; font-weight: 600; margin-bottom: 6px; }
  #tree-search { width: 100%; padding: 8px 10px; border: 1px solid var(--line); border-radius: 6px; background: var(--surface); }
  #tree-search::placeholder { color: var(--muted); }
  .toolbar { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; margin-top: 10px; }
  .toolbar button, .copy-path { border: 1px solid var(--line); border-radius: 5px; background: var(--surface); padding: 4px 8px; cursor: pointer; font-size: 12px; }
  #search-status { color: var(--muted); font-size: 12px; margin-left: auto; }
  #tree-pane { overflow: auto; padding: 10px 12px; }
  #detail-pane { overflow: auto; padding: 28px; }
  .tree-node { min-width: max-content; }
  .tree-row { min-height: 32px; display: flex; align-items: center; gap: 4px; }
  .tree-row.leaf { padding-left: 34px; }
  .toggle { flex: 0 0 30px; width: 30px; height: 30px; padding: 0; border: 0; background: transparent; cursor: pointer; color: var(--muted); font-size: 18px; }
  .toggle:disabled { cursor: default; }
  .select-node { border: 0; border-radius: 4px; padding: 4px 7px; background: transparent; cursor: pointer; text-align: left; font-family: ui-monospace, monospace; font-size: 13px; }
  .select-node:hover, .select-node[aria-current="true"] { background: color-mix(in srgb, var(--accent) 16%, transparent); }
  .select-node.search-match { color: var(--accent); font-weight: 700; }
  .condition { color: #8250df; font-size: 12px; margin-left: 4px; }
  .tree-children { margin-left: 14px; padding-left: 12px; border-left: 1px solid var(--line); }
  .tree-children > .tree-node { position: relative; }
  .tree-children > .tree-node::before { content: ''; position: absolute; top: 16px; left: -12px; width: 12px; border-top: 1px solid var(--line); }
  .tree-children > .tree-node:last-child::after { content: ''; position: absolute; top: 17px; bottom: 0; left: -13px; border-left: 1px solid var(--canvas); }
  .empty { color: var(--muted); }
  h2 { margin: 0 0 16px; font-size: 22px; overflow-wrap: anywhere; }
  h3 { margin: 0 0 10px; font-size: 15px; }
  .detail-group { border-top: 1px solid var(--line); padding-top: 18px; margin-top: 20px; }
  .detail-group p { margin: 0; font-size: 13px; }
  .source-paths { margin: 0; display: grid; grid-template-columns: auto minmax(0, 1fr); gap: 8px 12px; align-items: baseline; font-size: 13px; }
  .source-paths dd { margin: 0; }
  .file-path { color: var(--muted); font-family: ui-monospace, monospace; overflow-wrap: anywhere; }
  .path-line { display: flex; align-items: baseline; flex-wrap: wrap; gap: 6px 8px; }
  .params { list-style: none; padding: 0; margin: 0; }
  .params li { padding: 8px 10px; border-bottom: 1px solid var(--line); font-family: ui-monospace, monospace; }
  .required { color: #cf222e; font-size: 12px; font-family: system-ui, sans-serif; }
  .optional { color: var(--muted); font-size: 12px; font-family: system-ui, sans-serif; }
  .type-name { color: #0550ae; } .type-primitive { color: #8250df; } .type-function { color: #cf222e; }
  .type-punctuation { color: var(--muted); } .type-nullable { color: #bf8700; }
  .provider-list { display: flex; flex-wrap: wrap; gap: 6px; padding: 0; margin: 0; list-style: none; }
  .provider-list a { color: var(--accent); text-decoration: underline; }
  .provider-access { border: 1px solid currentColor; border-radius: 4px; padding: 1px 5px; font-family: ui-monospace, monospace; font-size: 11px; }
  .tree-row .provider-access { cursor: help; }
  .provider-access.watch { color: var(--accent); }
  .provider-access.read { color: #8250df; }
  .provider-access.listen { color: var(--muted); }
  .provider-list li { display: inline-flex; flex-wrap: wrap; align-items: center; gap: 5px; min-width: 0; border: 1px solid var(--line); border-radius: 6px; padding: 4px 7px; font: 12px ui-monospace, monospace; overflow-wrap: anywhere; }
  #provider-tooltip { position: fixed; z-index: 1; width: max-content; max-width: min(28rem, calc(100vw - 16px)); padding: 8px 10px; border: 1px solid var(--line); border-radius: 6px; background: var(--surface); box-shadow: 0 4px 16px #0003; font: 12px/1.5 ui-monospace, monospace; white-space: pre-line; overflow-wrap: anywhere; pointer-events: none; }
  .circular { color: #cf222e; }
  @media (prefers-color-scheme: dark) { .type-name { color: #79c0ff; } .type-primitive, .provider-access.read, .condition { color: #d2a8ff; } .type-function, .required, .circular { color: #ff7b72; } .type-nullable { color: #e3b341; } }
  @media (max-width: 700px) { body { height: auto; min-height: 100dvh; } #layout { grid-template-columns: minmax(0, 1fr); grid-template-rows: auto 1fr; } .sidebar { max-height: 52dvh; border-right: 0; border-bottom: 1px solid var(--line); } #detail-pane { padding: 18px; } }
</style>
</head>
<body>
<header><h1>Widget Dependency Graph</h1></header>
<main id="layout">
  <aside class="sidebar" aria-label="Widget一覧">
    <div class="tree-tools">
      <label for="tree-search">Widgetを探す</label>
      <input id="tree-search" type="search" placeholder="Widget名または使用するProvider名" autocomplete="off" spellcheck="false" aria-controls="tree-pane">
      <div class="toolbar">
        <button id="expand-all" type="button">すべて開く</button>
        <button id="collapse-all" type="button">すべて閉じる</button>
        <span id="search-status" role="status"></span>
      </div>
    </div>
    <nav id="tree-pane" aria-label="Widgetの構成"></nav>
  </aside>
  <section id="detail-pane" aria-label="選んだWidgetの詳細"><p class="empty">表示するWidgetがありません。</p></section>
</main>
<div id="provider-tooltip" aria-hidden="true" hidden></div>
<script>
const roots = $data;
const treePane = document.getElementById('tree-pane');
const detailPane = document.getElementById('detail-pane');
const search = document.getElementById('tree-search');
const searchStatus = document.getElementById('search-status');
const providerTooltip = document.getElementById('provider-tooltip');
const providerKinds = ['watch', 'read', 'listen'];
let query = '';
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

function detailGroup(title) {
  const group = appendText(detailPane, 'section', '', 'detail-group');
  appendText(group, 'h3', title);
  return group;
}

function showProviders(group, providers, showAccess) {
  const list = appendText(group, 'ul', '', 'provider-list');
  for (const provider of [...providers].sort((a, b) => a.name.localeCompare(b.name))) {
    const item = appendText(list, 'li', '');
    if (provider.permalink) {
      const link = appendText(item, 'a', provider.name);
      link.href = provider.permalink;
      link.target = '_blank';
      link.rel = 'noopener noreferrer';
    } else appendText(item, 'span', provider.name);
    const findUsers = appendText(item, 'button', '利用Widgetを検索', 'copy-path');
    findUsers.setAttribute('aria-label', provider.name + 'を使うWidgetを検索');
    findUsers.addEventListener('click', () => {
      search.value = provider.name;
      search.dispatchEvent(new Event('input'));
      search.focus();
    });
    if (showAccess) {
      for (const kind of provider.accessKinds) appendText(item, 'span', kind, 'provider-access ' + kind);
    }
  }
}

function showRelations(title, related, emptyText) {
  const group = detailGroup(title);
  if (!related?.size) {
    appendText(group, 'p', emptyText, 'empty');
    return;
  }
  for (const entry of related.values()) {
    const button = appendText(group, 'button', entry.name, 'copy-path');
    button.title = entry.path;
    button.addEventListener('click', () => {
      if (query) {
        search.value = '';
        search.dispatchEvent(new Event('input'));
      }
      for (let parent = entry.parent; parent; parent = parent.parent) {
        parent.expanded = true;
        setExpanded(parent, true);
      }
      entry.select.click();
      entry.select.focus({preventScroll: true});
      entry.select.scrollIntoView({block: 'nearest'});
    });
  }
}

function showDetails(node, referencedFromFile, entry) {
  detailPane.replaceChildren();
  appendText(detailPane, 'h2', node.className);
  const paths = appendText(detailPane, 'dl', '', 'source-paths');
  appendText(paths, 'dt', '定義ファイル');
  const definition = appendText(paths, 'dd', '', 'path-line');
  appendText(definition, 'code', node.rootRelativePath, 'file-path');
  const copyPath = appendText(definition, 'button', 'パスをコピー', 'copy-path');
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
  if (referencedFromFile) {
    appendText(paths, 'dt', '呼び出し元');
    appendText(paths, 'dd', referencedFromFile, 'file-path');
  }
  if (node.isCircular) appendText(detailPane, 'p', '循環参照のため、この先の構成は省略しています。', 'circular');

  const direct = detailGroup('このWidgetが使うProvider');
  if (node.providers.length) showProviders(direct, node.providers, true);
  else appendText(direct, 'p', '直接使うProviderはありません。', 'empty');

  showRelations('このWidgetが生成するWidget', dependencies.get(entry.key), '解析した範囲に生成箇所はありません。');
  showRelations('このWidgetを生成するWidget', callers.get(entry.key), '解析した範囲に呼び出し元はありません。');

  const argumentsGroup = detailGroup('コンストラクタの引数');
  if (node.parameters.length) {
    const list = document.createElement('ul');
    list.className = 'params';
    for (const parameter of node.parameters) {
      const item = document.createElement('li');
      appendText(item, 'span', parameter.name + ': ');
      renderType(item, parameter.typeDisplay);
      appendText(item, 'span', parameter.isRequired ? ' 必須' : ' 任意', parameter.isRequired ? 'required' : 'optional');
      list.appendChild(item);
    }
    argumentsGroup.appendChild(list);
  } else appendText(argumentsGroup, 'p', '引数はありません。', 'empty');

  const providers = new Map();
  for (const edge of node.children) providersIn(edge.node, providers);
  if (providers.size) {
    showProviders(detailGroup('子孫Widgetが使うProvider'), providers.values(), false);
  }
}

function showProviderTooltip(badge, names) {
  providerTooltip.textContent = names.join('\\n');
  providerTooltip.hidden = false;
  const bounds = badge.getBoundingClientRect();
  const left = Math.min(bounds.left, window.innerWidth - providerTooltip.offsetWidth - 8);
  const below = bounds.bottom + 6;
  const above = bounds.top - providerTooltip.offsetHeight - 6;
  providerTooltip.style.left = Math.max(8, left) + 'px';
  providerTooltip.style.top = (below + providerTooltip.offsetHeight <= window.innerHeight ? below : Math.max(8, above)) + 'px';
}

function hideProviderTooltip() {
  providerTooltip.hidden = true;
}

function setExpanded(entry, expanded) {
  if (!entry.branches.length) return;
  entry.children.hidden = !expanded;
  entry.toggle.textContent = expanded ? '▾' : '▸';
  entry.toggle.setAttribute('aria-expanded', expanded);
  entry.toggle.setAttribute('aria-label', entry.name + (expanded ? 'を閉じる' : 'を開く'));
}

function renderNode(edge, expanded, referencedFromFile) {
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
  toggle.disabled = !hasChildren;
  toggle.hidden = !hasChildren;
  if (!hasChildren) row.classList.add('leaf');
  const select = document.createElement('button');
  select.type = 'button'; select.className = 'select-node';
  select.textContent = node.className + (node.isCircular ? '（循環参照）' : '');
  select.addEventListener('click', () => {
    if (selectedButton) selectedButton.removeAttribute('aria-current');
    selectedButton = select;
    select.setAttribute('aria-current', 'true');
    showDetails(node, referencedFromFile, entry);
  });
  row.append(toggle, select);
  for (const kind of providerKinds) {
    const names = [...new Set(node.providers.filter(p => p.accessKinds.includes(kind)).map(p => p.name))];
    if (!names.length) continue;
    const badge = appendText(row, 'span', kind, 'provider-access ' + kind);
    badge.setAttribute('aria-label', kind + ': ' + names.join(', '));
    badge.tabIndex = 0;
    badge.addEventListener('pointerenter', () => showProviderTooltip(badge, names));
    badge.addEventListener('pointerleave', hideProviderTooltip);
    badge.addEventListener('focus', () => showProviderTooltip(badge, names));
    badge.addEventListener('blur', hideProviderTooltip);
    badge.addEventListener('keydown', event => {
      if (event.key === 'Escape') hideProviderTooltip();
    });
  }
  if (edge.condition) appendText(row, 'span', '条件: ' + edge.condition, 'condition');
  wrapper.appendChild(row);
  const expandChild = expanded && node.children.length === 1;
  const branches = node.children.map(child => renderNode(child, expandChild, child.instantiatedFrom));
  if (hasChildren) {
    for (const branch of branches) children.appendChild(branch.wrapper);
    wrapper.appendChild(children);
  }
  const entry = {
    wrapper, toggle, select, children, branches,
    name: node.className, path: node.rootRelativePath,
    key: JSON.stringify([node.filePath, node.className]),
    isArgument: edge.isConstructorArgument,
    searchTerms: [node.className, ...node.providers.map(p => p.name)].map(term => term.toLowerCase()),
    expanded,
  };
  for (const branch of branches) branch.parent = entry;
  setExpanded(entry, entry.expanded);
  toggle.addEventListener('click', () => {
    const expanded = children.hidden;
    if (!query) entry.expanded = expanded;
    setExpanded(entry, expanded);
  });
  return entry;
}

const entries = roots.map(node => renderNode({node, condition: null}, true, null));
const dependencies = new Map();
const callers = new Map();
function addRelation(index, from, to) {
  if (!index.has(from.key)) index.set(from.key, new Map());
  index.get(from.key).set(to.key, to);
}
function indexRelations(entry, creator) {
  for (const child of entry.branches) {
    const owner = child.isArgument ? creator : entry;
    addRelation(dependencies, owner, child);
    addRelation(callers, child, owner);
    indexRelations(child, owner);
  }
}
for (const entry of entries) {
  indexRelations(entry, entry);
  treePane.appendChild(entry.wrapper);
}
if (entries.length) entries[0].select.click();

function filterTree(entry) {
  const matches = !!query && entry.searchTerms.some(term => term.includes(query));
  const descendantMatches = entry.branches.reduce((count, child) => count + filterTree(child), 0);
  entry.wrapper.hidden = !!query && !matches && !descendantMatches;
  entry.select.classList.toggle('search-match', matches);
  setExpanded(entry, query ? descendantMatches > 0 : entry.expanded);
  return Number(matches) + descendantMatches;
}

search.addEventListener('input', () => {
  hideProviderTooltip();
  query = search.value.trim().toLowerCase();
  const count = entries.reduce((total, entry) => total + filterTree(entry), 0);
  searchStatus.textContent = query ? (count ? count + '件一致' : '一致するWidgetがありません') : '';
});

function expandTree(entry, expanded) {
  if (!query) entry.expanded = expanded;
  setExpanded(entry, expanded);
  for (const branch of entry.branches) expandTree(branch, expanded);
}

document.getElementById('expand-all').addEventListener('click', () => {
  for (const entry of entries) expandTree(entry, true);
});
document.getElementById('collapse-all').addEventListener('click', () => {
  for (const entry of entries) expandTree(entry, false);
});
treePane.addEventListener('scroll', hideProviderTooltip);
window.addEventListener('resize', hideProviderTooltip);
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
          'isConstructorArgument': edge.isConstructorArgument,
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
