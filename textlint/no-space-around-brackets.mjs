// The textlint rule ja-no-space-around-brackets, which finds a space next
// to a full-width character around a bracket, code and a link in the places
// that textlint-rule-preset-ja-spacing doesn't read. The preset finds such
// a space in a paragraph and a list item, so the rule reads only the other
// places, and each space gets one finding: around a bracket in a heading,
// the text of a link and a cell of a table, and around a bracket, code and
// a link in the title of the front matter. Issue #39 holds the problem.
//
// check.mjs loads the rule with the modules of textlint: the default
// export takes the function require of those modules, and returns the rule.

export default () => () => {
  // TODO: Find a space next to a full-width character around a bracket in
  // a heading, the text of a link and a cell of a table, such as
  // 設定は （ファイル） に書く.
  // TODO: Find a space next to a full-width character around a bracket,
  // code and a link in the title of the front matter, which
  // front-matter-title.mjs gives as a heading, such as `setup.sh` を流す.
  return {};
};
