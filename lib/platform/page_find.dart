import 'dart:convert';

/// Recherche dans la page affichée : la vue web n'en offre pas.
///
/// Ignore la casse et les accents, surligne tous les résultats et fait défiler
/// jusqu'au courant. Rend « rang/total ». Rien n'est envoyé hors de la page.
String findScript(String query, {int step = 0}) =>
    '($_find)(${jsonEncode(query)},$step)';

const _find = r'''
function (query, step) {
  var fold = function (s) {
    var out = '';
    for (var i = 0; i < s.length; i++) {
      var c = s[i].normalize('NFD')[0].toLowerCase();
      if (c.length !== 1) c = s[i];
      out += /\s/.test(c) ? ' ' : c === '\u2019' ? "'" : c;
    }
    return out;
  };
  var state = window.__allureFind || (window.__allureFind = {query: '', at: 0});
  var wanted = fold(query.trim());
  var all = typeof Highlight !== 'undefined' && window.CSS && CSS.highlights;
  if (all) {
    CSS.highlights.delete('allure-all');
    CSS.highlights.delete('allure-now');
  }
  window.getSelection().removeAllRanges();
  if (!wanted || !document.body) { state.query = ''; return '0/0'; }
  var hits = [];
  var walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (var node = walk.nextNode(); node; node = walk.nextNode()) {
    var box = node.parentElement;
    if (!box || /^(SCRIPT|STYLE|NOSCRIPT)$/.test(box.tagName)) continue;
    var text = fold(node.data), i = text.indexOf(wanted);
    if (i < 0 || !box.getClientRects().length) continue;
    for (; i >= 0; i = text.indexOf(wanted, i + wanted.length)) {
      var range = document.createRange();
      range.setStart(node, i);
      range.setEnd(node, i + wanted.length);
      hits.push(range);
    }
  }
  if (state.query !== wanted) { state.query = wanted; state.at = 0; }
  else state.at += step;
  if (!hits.length) return '0/0';
  state.at = ((state.at % hits.length) + hits.length) % hits.length;
  var now = hits[state.at];
  if (all) {
    if (!state.sheet) {
      state.sheet = new CSSStyleSheet();
      state.sheet.replaceSync(
        '::highlight(allure-all){background:#ffe08a;color:#000}' +
        '::highlight(allure-now){background:#ff8a00;color:#000}');
      document.adoptedStyleSheets =
        Array.from(document.adoptedStyleSheets).concat(state.sheet);
    }
    var many = new Highlight();
    hits.forEach(function (r) { many.add(r); });
    var one = new Highlight(now);
    one.priority = 1;
    CSS.highlights.set('allure-all', many);
    CSS.highlights.set('allure-now', one);
  } else {
    window.getSelection().addRange(now);
  }
  now.startContainer.parentElement.scrollIntoView({block: 'center'});
  return (state.at + 1) + '/' + hits.length;
}
''';
