import 'dart:convert';

import 'package:path/path.dart' as p;

import '../analysis/widget_references.dart';
import '../models/widget_node.dart';
import '../models/provider_usage.dart';
import 'github_source.dart';
import 'source_highlight.dart';
import 'viewer_styles.dart';

String renderHtml(
  List<WidgetNode> roots, {
  String? projectRoot,
  GitHubSource? githubSource,
  WidgetSourceLinks? widgetSourceLinks,
  String projectPackageName = 'widget_graph',
  Map<ProviderUsage, List<ProviderUsage>> providerGraph = const {},
  Set<String> changedFiles = const {},
  Set<String> declaredProviderKeys = const {},
  String? pullRequest,
  Map<WidgetNode, List<WidgetReference>> references = const {},
}) {
  // typeDisplayなどに `</script>` が含まれていてもscriptタグを閉じてしまわ
  // ないようエスケープする。
  final data = jsonEncode(
    roots
        .map(
          (node) => _nodeToJson(
            node,
            projectRoot,
            projectPackageName,
            githubSource,
            widgetSourceLinks,
          ),
        )
        .toList(),
  ).replaceAll('</', r'<\/');

  final providerData = jsonEncode([
    for (final entry in providerGraph.entries)
      {
        ..._providerToJson(entry.key, githubSource),
        'dependencies': [
          for (final dependency in entry.value)
            _providerToJson(dependency, githubSource),
        ],
      },
  ]).replaceAll('</', r'<\/');
  final referenceData = jsonEncode([
    for (final entry in references.entries)
      {
        'key': jsonEncode([entry.key.filePath, entry.key.className]),
        'sites': [
          for (final site in entry.value)
            {
              'label': site.label,
              'path': _rootRelativePath(
                site.path,
                projectRoot,
                projectPackageName,
              ),
              'line': site.line,
              'url': githubSource?.permalink(site.path, site.line),
            },
        ],
      },
  ]).replaceAll('</', r'<\/');
  final changedData = jsonEncode(changedFiles.toList())
      .replaceAll('</', r'<\/');

  final providerScope = jsonEncode({
    'declaredKeys': declaredProviderKeys.toList(),
    'pullRequest': pullRequest,
  }).replaceAll('</', r'<\/');

  return '''
<!DOCTYPE html>
<html lang="ja">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Widget Graph</title>
<style>
$viewerStyles
</style>
</head>
<body>
<header class="app-bar">
  <h1>Widget Graph</h1>
  <nav class="mode-switch" aria-label="探索対象">
    <button id="widget-mode" type="button" aria-pressed="true">Widgetツリー</button>
    <button id="provider-mode" type="button" aria-pressed="false">Provider一覧</button>
  </nav>
</header>
<main id="layout">
  <aside class="sidebar" aria-label="探索パネル">
    <div class="tree-tools">
      <div id="widget-tools">
      <label for="tree-search">Widgetを探す <kbd aria-hidden="true">/</kbd></label>
      <input id="tree-search" type="search" placeholder="Widget名または使用するProvider名" autocomplete="off" spellcheck="false" aria-controls="tree-pane">
      <div class="toolbar">
        <button id="expand-all" type="button">すべて開く</button>
        <button id="collapse-all" type="button">すべて閉じる</button>
        <span id="search-status" role="status"></span>
      </div>
      </div>
      <div id="provider-tools" hidden>
        <label for="provider-search">Providerを探す <kbd aria-hidden="true">/</kbd></label>
        <input id="provider-search" type="search" autocomplete="off" spellcheck="false">
        <details class="provider-coverage">
          <summary id="provider-scope-summary"></summary>
          <div class="scope-note">
            <p>一覧には、対象のDartライブラリで見つけたProviderと、解析したWidgetが直接参照するProviderが含まれる。さらに、それらが参照するProviderも順にたどる。</p>
            <p>利用元は、このHTMLに含まれるWidgetとProviderから集計する。静的解析で解決できた参照が対象。</p>
            <ul id="provider-file-scope"></ul>
          </div>
        </details>
      </div>
    </div>
    <nav id="provider-pane" aria-label="Provider一覧" hidden></nav>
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
const providerGraph = $providerData;
const changedFiles = new Set($changedData);
const providerScope = $providerScope;
const declaredProviderKeys = new Set(providerScope.declaredKeys);
const widgetReferences = new Map($referenceData.map(entry => [entry.key, entry.sites]));
const providerPane = document.getElementById('provider-pane');
const providerSearch = document.getElementById('provider-search');
const providers = new Map();
const providerConsumers = new Map();
const widgetConsumers = new Map();
let currentProvider = null;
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

$sourceHighlight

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

function providersIn(node, collected) {
  for (const provider of node.providers) {
    const previous = collected.get(provider.key);
    collected.set(provider.key, {
      ...provider,
      accessKinds: [...new Set([...(previous?.accessKinds ?? []), ...provider.accessKinds])],
    });
  }
  for (const edge of node.children) providersIn(edge.node, collected);
}

function detailGroup(title, parent = detailPane) {
  const group = appendText(parent, 'section', '', 'detail-group');
  appendText(group, 'h3', title);
  return group;
}

function showProviders(group, usages) {
  const list = appendText(group, 'ul', '', 'provider-list');
  for (const provider of [...usages].sort((a, b) => a.name.localeCompare(b.name))) {
    const item = appendText(list, 'li', '');
    const name = appendText(item, 'span', '', 'provider-name');
    if (provider.permalink) {
      const link = appendText(name, 'a', provider.name);
      link.href = provider.permalink;
      link.target = '_blank';
      link.rel = 'noopener noreferrer';
    } else appendText(name, 'span', provider.name);
    for (const kind of provider.accessKinds) appendText(item, 'span', kind, 'provider-access ' + kind);
    const inspect = appendText(item, 'button', '依存関係を見る', 'copy-path');
    inspect.setAttribute('aria-label', provider.name + 'の依存関係を見る');
    inspect.addEventListener('click', () => openProvider(providers.get(provider.key)));
    const findUsers = appendText(item, 'button', '利用Widgetを検索', 'copy-path');
    findUsers.setAttribute('aria-label', provider.name + 'を使うWidgetを検索');
    findUsers.addEventListener('click', () => {
      setMode(false);
      search.value = provider.name;
      search.dispatchEvent(new Event('input'));
      search.focus();
    });
  }
}

function setMode(providerMode) {
  document.getElementById('widget-mode').setAttribute('aria-pressed', !providerMode);
  document.getElementById('provider-mode').setAttribute('aria-pressed', providerMode);
  document.getElementById('widget-tools').hidden = providerMode;
  document.getElementById('provider-tools').hidden = !providerMode;
  treePane.hidden = providerMode;
  providerPane.hidden = !providerMode;
}

function providerOrigins(provider) {
  const origins = [];
  if (changedFiles.has(provider.path) || changedFiles.has(provider.generatedPath)) origins.push('PRの変更ファイルで定義');
  else if (declaredProviderKeys.has(provider.key)) origins.push('解析対象のライブラリで定義');
  if (widgetConsumers.has(provider.key)) origins.push('Widgetが直接参照');
  return origins.length ? origins.join(' · ') : 'Provider経由で参照';
}

function listProviders() {
  const term = providerSearch.value.trim().toLowerCase();
  providerPane.replaceChildren();
  for (const provider of orderedProviders) {
    if (!provider.name.toLowerCase().includes(term)) continue;
    const button = appendText(providerPane, 'button', '', 'select-node provider-row');
    appendText(button, 'span', provider.name);
    appendText(button, 'span', providerOrigins(provider), 'scope-note provider-origin');
    button.title = provider.path || '';
    if (currentProvider === provider.key) button.setAttribute('aria-current', 'true');
    button.addEventListener('click', () => openProvider(provider));
  }
  if (!providerPane.childElementCount) appendText(providerPane, 'p', '一致するProviderがありません。', 'empty');
}

function showProviderRelations(title, parent, relations) {
  const group = detailGroup(title, parent);
  if (!relations?.length) {
    appendText(group, 'p', '解析した範囲に参照はありません。', 'empty');
    return;
  }
  const list = appendText(group, 'ul', '', 'provider-list');
  for (const {provider, accessKinds} of relations) {
    const row = appendText(list, 'li', '');
    const button = appendText(row, 'button', provider.name, 'copy-path');
    button.title = provider.path || '';
    button.addEventListener('click', () => openProvider(provider));
    for (const kind of accessKinds) appendText(row, 'span', kind, 'provider-access ' + kind);
  }
}

function openProvider(provider) {
  setMode(true);
  currentProvider = provider.key;
  if (!provider.name.toLowerCase().includes(providerSearch.value.trim().toLowerCase())) {
    providerSearch.value = '';
  }
  listProviders();
  detailPane.replaceChildren();
  const heading = appendText(detailPane, 'header', '', 'inspector-head');
  appendText(heading, 'h2', provider.name);
  const body = appendText(detailPane, 'div', '', 'inspector-body');
  if (provider.permalink) {
    const link = appendText(body, 'a', provider.path);
    link.href = provider.permalink;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
  } else if (provider.path) appendText(body, 'p', provider.path, 'file-path');
  appendText(body, 'p', providerOrigins(provider) + '。利用元はこのHTMLに含まれる範囲で集計。', 'scope-note');
  showProviderRelations('このProviderが参照するProvider',
    body, provider.dependencies?.map(reference => ({provider: providers.get(reference.key), accessKinds: reference.accessKinds})));
  showProviderRelations('このProviderを参照するProvider', body, providerConsumers.get(provider.key));
  const diagram = new DependencyDiagram('Provider', provider);
  for (const reference of provider.dependencies ?? []) {
    diagram.edge('Provider', provider, 'Provider', reference, reference.accessKinds.join(' / '));
  }
  const directWidgets = widgetConsumers.get(provider.key);
  for (const widget of directWidgets?.values() ?? []) {
    diagram.edge('Widget', widget, 'Provider', provider, widgetAccessLabel(widget, provider.key));
  }
  showRelations('このProviderを直接参照するWidget', directWidgets, '解析した範囲に利用Widgetはありません。', body);
  const indirectWidgets = new Map();
  const seen = new Set([provider.key]);
  const pending = [{key: provider.key, via: []}];
  for (const {key, via} of pending) {
    for (const {provider: consumer, accessKinds} of providerConsumers.get(key) ?? []) {
      diagram.edge('Provider', consumer, 'Provider', providers.get(key), accessKinds.join(' / '));
      if (seen.has(consumer.key)) continue;
      seen.add(consumer.key);
      const path = [...via, consumer.name];
      pending.push({key: consumer.key, via: path});
      for (const widget of widgetConsumers.get(consumer.key)?.values() ?? []) {
        diagram.edge('Widget', widget, 'Provider', consumer, widgetAccessLabel(widget, consumer.key));
        if (!indirectWidgets.has(widget.key)) {
          indirectWidgets.set(widget.key, {...widget, summary: path.join(' → ') + ' → ' + widget.name});
        }
      }
    }
  }
  if (indirectWidgets.size) {
    showRelations('別のProviderを経由して参照するWidget', indirectWidgets, '', body);
  }
  showDiagram(diagram, body);
  detailPane.scrollTop = 0;
}

function revealWidget(entry) {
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
}

function showRelations(title, related, emptyText, parent) {
  const group = detailGroup(title, parent);
  if (!related?.size) {
    appendText(group, 'p', emptyText, 'empty');
    return;
  }
  for (const entry of related.values()) {
    const button = appendText(group, 'button', entry.summary ?? entry.name, 'copy-path');
    button.title = entry.path;
    button.addEventListener('click', () => revealWidget(entry));
  }
}

$_mermaidScript

function sourceLink(parent, url) {
  if (!url) return;
  const link = appendText(parent, 'a', 'GitHubで開く', 'source-link');
  link.href = url;
  link.target = '_blank';
  link.rel = 'noopener noreferrer';
}

function sourcePath(parent, path, line, url) {
  appendText(parent, 'code', path + (line ? ':' + line : ''), 'file-path');
  sourceLink(parent, url);
  const copyPath = appendText(parent, 'button', 'パスをコピー', 'copy-path');
  copyPath.type = 'button';
  copyPath.addEventListener('click', async () => {
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(path);
      } else {
        const input = document.createElement('textarea');
        input.value = path;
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
}

function showBranches(parent, title, branches) {
  if (!branches.length) return;
  const group = detailGroup(title, parent);
  for (const branch of branches) {
    const item = appendText(group, 'article', '', 'branch-item');
    showCode(item, branch.source);
    if (!branch.dependencies.length) continue;
    const dependencies = appendText(item, 'details', '');
    appendText(dependencies, 'summary', '条件が参照する宣言 · ' + branch.dependencies.length);
    for (const snippet of branch.dependencies) showCode(dependencies, snippet);
  }
}

function showCode(parent, snippet) {
  const location = appendText(parent, 'div', '', 'path-line');
  appendText(location, 'code', snippet.path + ':' + snippet.line, 'file-path');
  sourceLink(location, snippet.url);
  const code = appendText(appendText(parent, 'pre', '', 'code-block'), 'code', '');
  highlightCode(code, snippet.code);
}

function showWidgetProviders(body, title, usages, emptyText) {
  const group = detailGroup(title, body);
  if (usages.length) showProviders(group, usages);
  else appendText(group, 'p', emptyText, 'empty');
}

function showDetails(node, edge, entry, selectedView) {
  detailPane.replaceChildren();
  detailPane.scrollTop = 0;
  const heading = appendText(detailPane, 'header', '', 'inspector-head');
  if (entry.parent) {
    const trail = appendText(heading, 'nav', '', 'breadcrumbs');
    trail.setAttribute('aria-label', 'ツリー上の親Widget');
    const parents = [];
    for (let parent = entry.parent; parent && parents.length < 3; parent = parent.parent) {
      parents.unshift(parent);
    }
    for (const parent of parents) {
      const button = appendText(trail, 'button', parent.name);
      button.addEventListener('click', () => revealWidget(parent));
      appendText(trail, 'span', '/');
    }
  }
  appendText(heading, 'h2', node.className);
  if (node.isCircular) appendText(heading, 'p', '循環参照のため、この先の構成は省略しています。', 'circular');

  const tabs = appendText(heading, 'nav', '', 'detail-tabs');
  tabs.setAttribute('aria-label', 'Widget詳細の表示');
  const body = appendText(detailPane, 'div', '', 'inspector-body');
  body.id = 'widget-view';
  const incoming = edge.branches ?? [];
  const sites = widgetReferences.get(entry.key);
  const views = [
    ['概要', () => {
      const source = detailGroup('ソース', body);
      const paths = appendText(source, 'dl', '', 'source-paths');
      appendText(paths, 'dt', '定義ファイル');
      sourcePath(appendText(paths, 'dd', '', 'path-line'), node.rootRelativePath, node.definitionLine, node.definitionUrl);
      if (edge.instantiatedFrom) {
        appendText(paths, 'dt', 'インスタンス化元');
        sourcePath(appendText(paths, 'dd', '', 'path-line'), edge.instantiatedFrom, edge.instantiationLine, edge.instantiationUrl);
      }
      showWidgetProviders(body, 'このWidgetが使うProvider', node.providers, '直接使うProviderはありません。');
      showArguments(body, node.parameters);
    }],
    ['Provider', () => {
      const descendants = new Map();
      for (const child of node.children) providersIn(child.node, descendants);
      showWidgetProviders(body, 'このWidgetが使うProvider', node.providers, '直接使うProviderはありません。');
      showWidgetProviders(body, '子孫Widgetが使うProvider', [...descendants.values()], '子孫Widgetが使うProviderはありません。');
    }],
    ['分岐 ' + (incoming.length + node.branches.length), () => {
      if (!incoming.length && !node.branches.length) {
        appendText(body, 'p', '解析した範囲に分岐はありません。', 'empty');
      }
      showBranches(body, 'このインスタンスを生成する分岐', incoming);
      showBranches(body, 'このWidgetの分岐', node.branches);
    }],
    ['呼び出し', () => showWidgetCalls(body, node, entry, sites)],
  ];
  const viewButtons = views.map(([label, render]) => {
    const button = appendText(tabs, 'button', label);
    button.type = 'button';
    button.setAttribute('aria-controls', body.id);
    button.addEventListener('click', () => {
      for (const item of viewButtons) item.setAttribute('aria-pressed', item === button);
      body.replaceChildren();
      detailPane.scrollTop = 0;
      render();
    });
    return button;
  });
  viewButtons[selectedView === 'branches' ? 2 : 0].click();
}

function showArguments(body, parameters) {
  const group = detailGroup('コンストラクタの引数', body);
  if (!parameters.length) {
    appendText(group, 'p', '引数はありません。', 'empty');
    return;
  }
  const list = appendText(group, 'ul', '', 'params');
  for (const parameter of parameters) {
    const item = appendText(list, 'li', '');
    const signature = appendText(item, 'code', parameter.name + ': ', 'parameter-signature');
    renderType(signature, parameter.typeDisplay);
    appendText(item, 'span', parameter.isRequired ? '必須' : '任意', parameter.isRequired ? 'required' : 'optional');
  }
}

function showWidgetCalls(body, node, entry, sites) {
  const creates = dependencies.get(entry.key);
  const createdBy = callers.get(entry.key);
  showRelations('このWidgetが生成するWidget', creates, '解析した範囲に生成箇所はありません。', body);
  showRelations('このWidgetを生成するWidget', createdBy, '解析した範囲に呼び出し元はありません。', body);

  const diagram = new DependencyDiagram('Widget', entry);
  for (const dependency of creates?.values() ?? []) {
    diagram.edge('Widget', entry, 'Widget', dependency, '生成');
  }
  for (const caller of createdBy?.values() ?? []) {
    diagram.edge('Widget', caller, 'Widget', entry, '生成');
  }
  for (const provider of node.providers) {
    diagram.edge('Widget', entry, 'Provider', provider, provider.accessKinds.join(' / '));
  }
  if (sites?.length) {
    const group = detailGroup('プロジェクト内の呼び出し箇所', body);
    const list = appendText(group, 'ul', '', 'provider-list');
    for (const site of sites) {
      const item = appendText(list, 'li', '');
      if (site.label) appendText(item, 'code', site.label, 'syntax-type');
      sourcePath(item, site.path, site.line, site.url);
      const source = {key: site.path + ':' + site.line, name: site.label || site.path};
      diagram.edge('呼び出し箇所', source, 'Widget', entry, '呼び出し経路');
    }
  }
  showDiagram(diagram, body);
}

function showProviderTooltip(badge, names, code = false) {
  providerTooltip.classList.toggle('code-preview', code);
  providerTooltip.replaceChildren();
  const text = names.join('\\n');
  if (code) highlightCode(providerTooltip, text);
  else providerTooltip.textContent = text;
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

function renderNode(edge, expanded) {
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
  select.textContent = node.className + (node.isCircular ? '（循環参照）' : '') +
    (changedFiles.has(node.rootRelativePath) ? ' （PRで変更）' : '');
  function selectWidget(view) {
    if (selectedButton) selectedButton.removeAttribute('aria-current');
    selectedButton = select;
    select.setAttribute('aria-current', 'true');
    setMode(false);
    showDetails(node, edge, entry, view);
  }
  select.addEventListener('click', () => selectWidget());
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
  if (edge.condition || node.branches.length) {
    const snippets = [
      ...(edge.branches ?? []),
      ...node.branches,
    ].map(branch => branch.source.code);
    const label = edge.condition ? '条件: ' + edge.condition : '分岐コード';
    if (snippets.length) {
      const badge = appendText(row, 'button', label, 'condition branch-preview');
      badge.type = 'button';
      badge.setAttribute('aria-label', node.className + 'の分岐を表示');
      const codeLabel = edge.condition ?? '';
      if (codeLabel) {
        badge.replaceChildren();
        highlightCode(badge, codeLabel);
      }
      const code = snippets.join('\\n\\n');
      const excerpt = code.split('\\n').slice(0, 12).join('\\n').slice(0, 650);
      const preview = excerpt.length === code.length ? excerpt : excerpt + '\\n… 詳細で全文を表示';
      const show = () => showProviderTooltip(badge, [preview], true);
      badge.addEventListener('pointerenter', show);
      badge.addEventListener('pointerleave', hideProviderTooltip);
      badge.addEventListener('focus', show);
      badge.addEventListener('blur', hideProviderTooltip);
      badge.addEventListener('click', () => {
        hideProviderTooltip();
        selectWidget('branches');
        detailPane.querySelector('.detail-tabs [aria-pressed="true"]').focus();
      });
      badge.addEventListener('keydown', event => {
        if (event.key === 'Escape') hideProviderTooltip();
      });
    } else appendText(row, 'span', label, 'condition');
  }
  wrapper.appendChild(row);
  const expandChild = expanded && node.children.length === 1;
  const branches = node.children.map(child => {
    if (!child.isConstructorArgument || !edge.branches?.length) {
      return renderNode(child, expandChild);
    }
    return renderNode({
      ...child,
      condition: [edge.condition, child.condition].filter(Boolean).join(' && '),
      branches: [...edge.branches, ...child.branches],
    }, expandChild);
  });
  if (hasChildren) {
    for (const branch of branches) children.appendChild(branch.wrapper);
    wrapper.appendChild(children);
  }
  const entry = {
    wrapper, toggle, select, children, branches,
    name: node.className, path: node.rootRelativePath,
    key: JSON.stringify([node.filePath, node.className]),
    isArgument: edge.isConstructorArgument,
    providers: node.providers,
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

const entries = roots.map(node => renderNode({node}, true));
const dependencies = new Map();
const callers = new Map();
function addRelation(index, from, to) {
  if (!index.has(from.key)) index.set(from.key, new Map());
  index.get(from.key).set(to.key, to);
}
function indexRelations(entry, creator) {
  for (const provider of entry.providers) {
    if (!providers.has(provider.key)) providers.set(provider.key, provider);
    addRelation(widgetConsumers, provider, entry);
  }
  for (const child of entry.branches) {
    const owner = child.isArgument ? creator : entry;
    addRelation(dependencies, owner, child);
    addRelation(callers, child, owner);
    indexRelations(child, owner);
  }
}
for (const provider of providerGraph) {
  providers.set(provider.key, provider);
  for (const dependency of provider.dependencies) {
    if (!providerConsumers.has(dependency.key)) providerConsumers.set(dependency.key, []);
    providerConsumers.get(dependency.key).push({provider, accessKinds: dependency.accessKinds});
  }
}
for (const entry of entries) {
  indexRelations(entry, entry);
  treePane.appendChild(entry.wrapper);
}
const orderedProviders = [...providers.values()].sort((a, b) => a.name.localeCompare(b.name));
const scopeLabel = providerScope.pullRequest ? 'PR #' + providerScope.pullRequest + 'の変更Dartファイルが起点' : 'CLIで指定した範囲が起点';
document.getElementById('provider-scope-summary').textContent =
  (providerScope.pullRequest ? 'PR #' + providerScope.pullRequest : '調査範囲') + ' · ' + orderedProviders.length + '件';
const scopeList = document.getElementById('provider-file-scope');
appendText(scopeList, 'li', scopeLabel);
for (const file of changedFiles) appendText(scopeList, 'li', file);
providerSearch.addEventListener('input', listProviders);
document.getElementById('widget-mode').addEventListener('click', () => {
  if (selectedButton) selectedButton.click();
  else {
    setMode(false);
    detailPane.replaceChildren();
    appendText(detailPane, 'p', '表示するWidgetがありません。', 'empty');
  }
});
document.getElementById('provider-mode').addEventListener('click', () => {
  const provider = providers.get(currentProvider) || orderedProviders[0];
  if (provider) openProvider(provider);
  else {
    setMode(true);
    listProviders();
    detailPane.replaceChildren();
    appendText(detailPane, 'p', '表示するProviderがありません。', 'empty');
  }
});
if (entries.length) entries[0].select.click();
else if (orderedProviders.length) openProvider(orderedProviders[0]);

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
document.addEventListener('keydown', event => {
  if (event.key !== '/' || event.metaKey || event.ctrlKey || event.altKey ||
      (event.target instanceof Element && event.target.closest('input, textarea, [contenteditable]'))) return;
  event.preventDefault();
  (treePane.hidden ? providerSearch : search).focus();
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
  WidgetSourceLinks? widgetSourceLinks,
) {
  return {
    'className': node.className,
    'filePath': node.filePath,
    'definitionLine': node.definitionLine,
    'definitionUrl':
        widgetSourceLinks?.permalink(node.filePath, node.definitionLine) ??
        githubSource?.permalink(node.filePath, node.definitionLine),
    'branches': [
      for (final branch in node.branches)
        _branchToJson(branch, projectRoot, projectPackageName, githubSource),
    ],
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
        _providerToJson(provider, githubSource),
    ],
    'children': [
      for (final edge in node.children)
        {
          'condition': edge.condition,
          'instantiationLine': edge.instantiationLine,
          'instantiationUrl': githubSource?.permalink(
            edge.instantiatedFrom,
            edge.instantiationLine,
          ),
          'branches': [
            for (final branch in edge.branches)
              _branchToJson(
                branch,
                projectRoot,
                projectPackageName,
                githubSource,
              ),
          ],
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
            widgetSourceLinks,
          ),
        },
    ],
  };
}

Map<String, Object?> _branchToJson(
  WidgetBranch branch,
  String? projectRoot,
  String projectPackageName,
  GitHubSource? githubSource,
) {
  Map<String, Object?> snippet(SourceCode source) => {
    'path': _rootRelativePath(source.path, projectRoot, projectPackageName),
    'line': source.line,
    'code': source.code,
    'url': githubSource?.permalink(source.path, source.line),
  };
  return {
    'source': snippet(branch.source),
    'dependencies': branch.dependencies.map(snippet).toList(),
  };
}

Map<String, dynamic> _providerToJson(
  ProviderUsage provider,
  GitHubSource? githubSource,
) => {
  'key': provider.key,
  'name': provider.name,
  'filePath': provider.filePath,
  'path': (provider.sourcePath ?? provider.filePath) == null
      ? null
      : _rootRelativePath(
          (provider.sourcePath ?? provider.filePath)!,
          githubSource?.root,
          '',
        ),
  'generatedPath': provider.filePath == null
      ? null
      : _rootRelativePath(provider.filePath!, githubSource?.root, ''),
  'line': provider.line,
  'accessKinds': provider.accessKinds.toList(),
  'permalink': githubSource?.permalink(
    provider.sourcePath ?? provider.filePath,
    provider.sourceLine ?? provider.line,
  ),
};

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

const _mermaidScript = r'''
function widgetAccessLabel(widget, providerKey) {
  return widget.providers.find(provider => provider.key === providerKey)?.accessKinds.join(' / ') ?? '';
}

class DependencyDiagram {
  constructor(kind, entry) {
    this.nodes = new Map();
    this.edges = new Set();
    this.selected = this.node(kind, entry);
  }

  node(kind, entry) {
    const key = JSON.stringify([kind, entry.key]);
    if (!this.nodes.has(key)) {
      this.nodes.set(key, {id: 'n' + this.nodes.size, label: kind + ' · ' + entry.name, kind});
    }
    return this.nodes.get(key).id;
  }

  edge(fromKind, from, toKind, to, label) {
    const source = this.node(fromKind, from);
    const target = this.node(toKind, to);
    this.edges.add(source + ' -->' + (label ? '|' + mermaidLabel(label) + '|' : '') + ' ' + target);
  }

  source() {
    const nodes = [...this.nodes.values()].map(({id, label, kind}) =>
      id + '["' + mermaidLabel(label) + '"]' +
      (kind === 'Provider' ? ':::provider' : ''));
    return [
      'flowchart LR',
      ...nodes,
      ...this.edges,
      'classDef provider fill:#fff4da,stroke:#966300,color:#30230e',
      'classDef selected stroke:#0969da,stroke-width:3px',
      'class ' + this.selected + ' selected',
    ].join('\n');
  }
}

function mermaidLabel(text) {
  return text.replace(/["#&<>|\r\n]/g, character => '#' + character.charCodeAt(0) + ';');
}

let mermaidReady;
let diagramNumber = 0;
function loadMermaid() {
  if (!mermaidReady) {
    mermaidReady = new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = 'https://cdn.jsdelivr.net/npm/mermaid@11.15.0/dist/mermaid.min.js';
      script.crossOrigin = 'anonymous';
      script.integrity = 'sha384-yQ4mmBBT+vhTAwjFH0toJXNYJ6O4usWnt6EPIdWwrRvx2V/n5lXuDZQwQFeSFydF';
      script.onload = () => {
        if (!window.mermaid) {
          reject(new Error('Mermaid is unavailable'));
          return;
        }
        window.mermaid.initialize({startOnLoad: false, securityLevel: 'strict', htmlLabels: false,
          flowchart: {useMaxWidth: false}});
        resolve(window.mermaid);
      };
      script.onerror = reject;
      document.head.appendChild(script);
    });
  }
  return mermaidReady;
}

function showDiagram(diagram, parent) {
  if (!diagram.edges.size) return;
  const panel = appendText(parent, 'details', '', 'detail-group dependency-diagram');
  appendText(panel, 'summary', '依存関係図（Mermaid）');
  appendText(panel, 'p', '矢印は、生成・参照する側から相手に向かう。', 'scope-note');
  const actions = appendText(panel, 'div', '', 'diagram-actions');
  const copy = appendText(actions, 'button', 'Mermaidソースをコピー', 'copy-path');
  const status = appendText(actions, 'span', '', 'scope-note');
  status.setAttribute('role', 'status');
  const output = appendText(panel, 'div', '', 'diagram-output');
  const source = diagram.source();
  const sourcePanel = appendText(panel, 'details', '');
  appendText(sourcePanel, 'summary', 'Mermaidソースを表示');
  const sourceText = appendText(sourcePanel, 'pre', '', 'code-block');
  highlightCode(appendText(sourceText, 'code', ''), source, 'mermaid');
  copy.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(source);
      status.textContent = 'コピーしました。';
    } catch (_) {
      sourcePanel.open = true;
      const range = document.createRange();
      range.selectNodeContents(sourceText);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      status.textContent = '選択したソースをコピーしてください。';
    }
  });
  panel.addEventListener('toggle', async function render() {
    if (!panel.open) return;
    panel.removeEventListener('toggle', render);
    status.textContent = '依存関係図を読み込み中…';
    try {
      const mermaid = await loadMermaid();
      if (!panel.isConnected) return;
      const {svg} = await mermaid.render('dependency-diagram-' + (++diagramNumber), source);
      const parsed = new DOMParser().parseFromString(svg, 'image/svg+xml');
      if (parsed.documentElement.localName !== 'svg') throw new Error('Invalid diagram SVG');
      output.replaceChildren(document.importNode(parsed.documentElement, true));
      status.textContent = '';
    } catch (_) {
      status.textContent = '図を描画できませんでした。Mermaidソースを利用できます。';
      sourcePanel.open = true;
    }
  });
}
''';
