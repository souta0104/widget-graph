const sourceHighlight = r'''
const dartKeywords = new Set(
  ('abstract as assert async await base break case catch class const continue covariant default deferred do dynamic else enum export extends extension external factory false final finally for Function get hide if implements import in interface is late library mixin new null of on operator part required rethrow return sealed set show static super switch sync this throw true try typedef var void when while with yield').split(' ')
);
const dartTokens = /\/\/[^\n]*|\/\*[\s\S]*?(?:\*\/|$)|r?(?:"{3}[\s\S]*?(?:"{3}|$)|'{3}[\s\S]*?(?:'{3}|$)|"(?:\\[\s\S]|[^"\\\n])*"?|'(?:\\[\s\S]|[^'\\\n])*'?)|@[A-Za-z_$][\w$]*|[A-Za-z_$][\w$]*|0[xX][0-9a-fA-F_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d[\d_]*)?|[{}()[\];.,?:!<>=+*/%&|^-]/g;
const mermaidTokens = /%%[^\n]*|"(?:\\.|[^"\\])*"|-->|:::|\b(?:flowchart|classDef|direction|subgraph|end|LR|TD)\b|#[a-fA-F0-9]{3,8}\b/g;

function highlightCode(target, source, language = 'dart') {
  let end = 0;
  for (const match of source.matchAll(language === 'dart' ? dartTokens : mermaidTokens)) {
    const token = match[0];
    target.append(source.slice(end, match.index));
    let kind = '';
    if (language === 'mermaid') {
      kind = token.startsWith('%%') ? 'comment' :
        token.startsWith('"') ? 'string' :
        token.startsWith('#') ? 'number' :
        token === '-->' || token === ':::' ? 'punctuation' : 'keyword';
    } else if (token.startsWith('//') || token.startsWith('/*')) kind = 'comment';
    else if (/^r?['"]/.test(token)) kind = 'string';
    else if (dartKeywords.has(token)) kind = 'keyword';
    else if (/^\d/.test(token)) kind = 'number';
    else if (token.startsWith('@')) kind = 'annotation';
    else if (/^[A-Z]/.test(token)) kind = 'type';
    else if (/^[^\w$]/.test(token)) kind = 'punctuation';
    if (kind) appendText(target, 'span', token, 'syntax-' + kind);
    else target.append(token);
    end = match.index + token.length;
  }
  target.append(source.slice(end));
}
''';
