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

// The brackets and the spaces that ja-no-space-around-parentheses of the
// preset reads in a paragraph.
const brackets = "[]（）［］「」『』";
const spaces = " \u3000";
// A full-width character is one of Japanese, such as あ, ア or 字, or of
// the full-width punctuation and forms, such as 、, （ or Ａ. A space
// between a half-width bracket and a half-width character, as in
// read [1] first, belongs to English, so it gets no finding.
const fullWidth = /[\p{Script_Extensions=Hiragana}\p{Script_Extensions=Katakana}\p{Script_Extensions=Han}\u3000-\u303F\uFF01-\uFF60\uFFE0-\uFFE6]/u;

// Whether a space with $bracket on one side and $other on the other gets
// a finding: $bracket is a bracket, and it or $other is full-width. Either
// is undefined at an end of the text.
function isSpaceAroundBracket(bracket, other) {
  if (bracket === undefined || !brackets.includes(bracket)) return false;
  return fullWidth.test(bracket) || (other !== undefined && fullWidth.test(other));
}

// The index of each space in text $text that gets a finding.
function spacesAroundBrackets(text) {
  const found = [];
  for (let i = 0; i < text.length; i++) {
    if (!spaces.includes(text[i])) continue;
    const before = text[i - 1];
    const after = text[i + 1];
    if (isSpaceAroundBracket(after, before) || isSpaceAroundBracket(before, after)) found.push(i);
  }
  return found;
}

export default () => (context) => {
  const { Syntax, RuleError, report, locator, getSource } = context;
  // The text of $node, inside emphasis and strong too, as a writer reads
  // them as text of the same place, so a space just outside emphasis or
  // strong gets a finding by the bracket inside it. Any other node, such
  // as a link, ends the text with "\0": a link in a heading or a cell is a
  // node of its own, which the rule reads by itself, so each space gets
  // one finding. $places holds, for each character of $text, the Str node
  // it comes from and its index in the source of that node, or null for
  // "\0".
  function textOf(node) {
    let text = "";
    const places = [];
    (function gather(parent) {
      for (const child of parent.children) {
        if (child.type === Syntax.Emphasis || child.type === Syntax.Strong) {
          gather(child);
        } else if (child.type === Syntax.Str) {
          // The source, not the value, so that each index is one that the
          // padding of a finding on the node points at.
          const source = getSource(child);
          for (let i = 0; i < source.length; i++) places.push([child, i]);
          text += source;
        } else {
          places.push(null);
          text += "\0";
        }
      }
    })(node);
    return { text, places };
  }
  // Reports each space next to a full-width character around a bracket in
  // the text of $node.
  function check(node) {
    const { text, places } = textOf(node);
    for (const i of spacesAroundBrackets(text)) {
      const [str, index] = places[i];
      report(str, new RuleError("かっこの外側、内側ともにスペースを入れません。", { padding: locator.range([index, index + 1]) }));
    }
  }
  // TODO: Find a space next to a full-width character around a bracket,
  // code and a link in the title of the front matter, which
  // front-matter-title.mjs gives as a heading, such as `setup.sh` を流す.
  return {
    [Syntax.Header]: check,
    [Syntax.Link]: check,
    [Syntax.LinkReference]: check,
    [Syntax.TableCell]: check,
  };
};
