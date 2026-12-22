const viewerStyles = '''
  :root {
    color-scheme: light dark;
    --paper: #fff; --rail: #f4f6fa; --ink: #171f32; --muted: #546079;
    --line: #d9dfeb; --focus: #304bcc; --active: #e6ebff;
    --purple: #7743a3; --green: #08745b; --orange: #9a4e1b; --red: #b32d49;
    --mono: ui-monospace, 'SFMono-Regular', Consolas, monospace;
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --paper: #151a26; --rail: #111521; --ink: #e6eafa; --muted: #a6b1cb;
      --line: #343d54; --focus: #a1b1ff; --active: #252f55;
      --purple: #ddb1fc; --green: #7de3bc; --orange: #ffc58e; --red: #ff9ab0;
    }
  }
  * { box-sizing: border-box; }
  [hidden] { display: none !important; }
  body { margin: 0; color: var(--ink); background: var(--paper); font: 14px/1.5 system-ui, sans-serif; display: grid; grid-template-rows: auto minmax(0, 1fr); height: 100dvh; }
  button, input { font: inherit; color: inherit; }
  button { cursor: pointer; }
  a { color: var(--focus); }
  :focus-visible { outline: 2px solid var(--focus); outline-offset: 2px; }
  h1, h2, h3, p { margin: 0; }
  code, pre { font-family: var(--mono); }
  .app-bar { display: flex; align-items: center; gap: 24px; padding: 12px 24px; border-bottom: 1px solid var(--line); }
  h1 { font-size: 15px; font-weight: 750; white-space: nowrap; }
  .mode-switch, .detail-tabs { display: flex; gap: 4px; }
  .mode-switch button, .detail-tabs button { padding: 7px 12px; border: 0; border-radius: 7px; background: transparent; white-space: nowrap; }
  .mode-switch [aria-pressed="true"], .detail-tabs [aria-pressed="true"] { background: var(--active); color: var(--focus); font-weight: 650; }
  #layout { min-height: 0; display: grid; grid-template-columns: clamp(285px, 34%, 460px) minmax(0, 1fr); }
  .sidebar { min-width: 0; min-height: 0; display: grid; grid-template-rows: auto minmax(0, 1fr); background: var(--rail); border-right: 1px solid var(--line); }
  .tree-tools { padding: 14px; border-bottom: 1px solid var(--line); }
  .tree-tools label { display: flex; justify-content: space-between; margin-bottom: 6px; font-weight: 650; font-size: 12px; }
  kbd { font: 11px var(--mono); color: var(--muted); border: 1px solid var(--line); border-radius: 4px; padding: 1px 5px; }
  input[type="search"] { width: 100%; border: 1px solid var(--line); border-radius: 7px; padding: 8px 10px; background: var(--paper); font-size: 13px; }
  input::placeholder { color: var(--muted); }
  .toolbar { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; margin-top: 9px; }
  .toolbar button, .copy-path, .source-link { padding: 4px 8px; border: 1px solid var(--line); border-radius: 6px; background: var(--paper); font-size: 12px; }
  .source-link { text-decoration: none; white-space: nowrap; }
  .toolbar button:hover, .copy-path:hover, .source-link:hover { border-color: var(--focus); color: var(--focus); }
  #search-status { font-size: 12px; color: var(--muted); }
  #provider-pane, #tree-pane { overflow: auto; padding: 8px 10px; }
  .tree-node { min-width: max-content; }
  .tree-row { min-height: 34px; display: flex; align-items: center; gap: 5px; border-radius: 6px; }
  .tree-row:has(.select-node[aria-current="true"]) { background: var(--active); }
  .tree-row.leaf { padding-left: 26px; }
  .toggle { flex: 0 0 26px; border: 0; background: transparent; color: var(--muted); font-size: 17px; }
  .select-node { border: 0; border-radius: 5px; padding: 5px 7px; background: transparent; text-align: left; font: 12px/1.5 var(--mono); }
  .select-node:hover, .select-node[aria-current="true"] { color: var(--focus); background: var(--active); }
  .select-node.search-match { text-decoration: underline; color: var(--focus); font-weight: 700; }
  .tree-children { margin-left: 12px; padding-left: 10px; border-left: 1px solid var(--line); }
  .provider-row { display: block; width: 100%; overflow-wrap: anywhere; padding: 10px; }
  .provider-origin { display: block; margin-top: 2px; }
  .scope-note, .empty { color: var(--muted); font-size: 12px; }
  .provider-coverage { margin-top: 8px; font-size: 12px; }
  .provider-coverage summary, details summary { cursor: pointer; }
  #provider-file-scope { overflow-wrap: anywhere; }
  #detail-pane { overflow: auto; min-width: 0; }
  .inspector-head { padding: 24px clamp(16px, 4vw, 46px) 0; border-bottom: 1px solid var(--line); }
  .inspector-body { padding: 22px clamp(16px, 4vw, 46px) 36px; }
  .breadcrumbs { display: flex; align-items: baseline; flex-wrap: wrap; gap: 6px; color: var(--muted); font: 12px var(--mono); margin-bottom: 8px; }
  .breadcrumbs button { border: 0; background: transparent; color: var(--focus); padding: 2px; }
  h2 { font: 750 clamp(18px, 3vw, 28px)/1.25 var(--mono); overflow-wrap: anywhere; margin-bottom: 12px; }
  h3 { font-size: 14px; margin-bottom: 10px; }
  .detail-tabs { overflow-x: auto; padding: 4px 3px 10px; }
  .detail-group { margin: 0 0 18px; border: 1px solid var(--line); border-radius: 10px; padding: 14px; min-width: 0; }
  .detail-group > .copy-path { margin: 0 5px 5px 0; }
  .source-paths { margin: 0; display: grid; grid-template-columns: max-content minmax(0, 1fr); gap: 10px 14px; font-size: 12px; }
  .source-paths dt { font-weight: 650; }
  .source-paths dd { margin: 0; }
  .file-path { color: var(--muted); font: 12px/1.5 var(--mono); overflow-wrap: anywhere; }
  .path-line { display: flex; align-items: baseline; flex-wrap: wrap; gap: 4px 8px; }
  .params, .provider-list { list-style: none; padding: 0; margin: 0; }
  .params li, .provider-list li { padding: 8px 0; display: flex; flex-wrap: wrap; align-items: baseline; gap: 4px 8px; border-bottom: 1px solid var(--line); font: 12px/1.5 var(--mono); overflow-wrap: anywhere; }
  .params li:last-child, .provider-list li:last-child { border-bottom: 0; }
  .parameter-signature, .provider-name { min-width: 0; }
  .provider-name { margin-right: auto; font-weight: 650; }
  .required, .optional { font: 11px system-ui, sans-serif; color: var(--muted); }
  .required, .circular { color: var(--red); }
  .provider-access { padding: 1px 5px; background: var(--rail); border-radius: 4px; font: 11px/1.5 var(--mono); }
  .provider-access.watch { color: var(--focus); }
  .provider-access.read { color: var(--purple); }
  .provider-access.listen { color: var(--green); }
  .condition { font: 11px/1.5 var(--mono); color: var(--purple); }
  .branch-preview { background: var(--paper); border: 1px solid var(--line); border-radius: 5px; padding: 2px 5px; max-width: 20ch; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
  .code-block { margin: 8px 0 12px; padding: 12px; background: var(--rail); border: 1px solid var(--line); border-radius: 7px; overflow: auto; font: 12px/1.65 var(--mono); tab-size: 2; }
  .branch-item + .branch-item { margin-top: 16px; }
  .branch-item details { font-size: 12px; }
  #provider-tooltip { position: fixed; z-index: 2; width: max-content; max-width: min(28rem, calc(100vw - 16px)); max-height: calc(100dvh - 16px); overflow: hidden; padding: 9px 11px; border: 1px solid var(--line); border-radius: 8px; background: var(--paper); box-shadow: 0 6px 24px #0003; font: 12px/1.5 var(--mono); white-space: pre-line; overflow-wrap: anywhere; pointer-events: none; }
  #provider-tooltip.code-preview { max-width: min(46rem, calc(100vw - 16px)); white-space: pre-wrap; background: var(--rail); }
  .syntax-keyword, .type-primitive { color: var(--purple); }
  .syntax-type, .type-name { color: var(--focus); }
  .syntax-string { color: var(--green); }
  .syntax-number, .type-nullable { color: var(--orange); }
  .syntax-comment, .syntax-punctuation, .type-punctuation { color: var(--muted); }
  .syntax-annotation, .type-function { color: var(--red); }
  .diagram-output { overflow: auto; margin: 8px 0; }
  .diagram-output svg { display: block; max-width: none !important; }
  .diagram-actions { display: flex; gap: 8px; margin: 8px 0; }
  @media (max-width: 660px) {
    .app-bar { padding: 8px 12px; gap: 8px; justify-content: space-between; }
    .mode-switch button { padding: 5px 7px; font-size: 12px; }
    #layout { grid-template-columns: minmax(0, 1fr); grid-template-rows: minmax(140px, 36%) minmax(0, 1fr); }
    .sidebar { border-right: 0; border-bottom: 1px solid var(--line); }
    .tree-tools { padding: 8px 12px; }
    .inspector-head { padding-top: 14px; }
    .source-paths { display: block; }
    .source-paths dd + dt { margin-top: 8px; }
  }
''';
