// The textlint rule ja-no-space-around-brackets, which finds a space next
// to a full-width character around a bracket, code and a link in the places
// that textlint-rule-preset-ja-spacing doesn't read. The preset finds such
// a space in the plain text of a paragraph and a list item, so the rule
// reads only the other places, and each space gets one finding: around a
// bracket in a heading, the text of a link, a cell of a table, a quote, and
// emphasis and strong in a paragraph and a list item, and around a bracket,
// code and a link in the title of the front matter. Issue #39 holds the
// problem.
//
// check.mjs loads the rule with the modules of textlint: the default
// export takes the function require of those modules, and returns the rule.
// The rule reads the title as Markdown with @textlint/markdown-to-ast of
// those modules, as front-matter-title.mjs gives the title as plain text.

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

// Whether the space at index $i of text $text stands in the indentation of
// a line after the first, before any text, such as the indentation of a
// list item or the space after > in a quote, which is no space of the
// sentence.
function isIndentation(text, i) {
  const start = text.lastIndexOf("\n", i - 1);
  return start !== -1 && /^[ \t\u3000>]*$/.test(text.slice(start + 1, i + 1));
}

// The index of each space in text $text that gets a finding.
function spacesAroundBrackets(text) {
  const found = [];
  for (let i = 0; i < text.length; i++) {
    if (!spaces.includes(text[i]) || isIndentation(text, i)) continue;
    const before = text[i - 1];
    const after = text[i + 1];
    if (isSpaceAroundBracket(after, before) || isSpaceAroundBracket(before, after)) found.push(i);
  }
  return found;
}

// Whether text $text has a space at index $i with a full-width character
// at index $other, the index on the other side of the space.
function isSpaceNextToFullWidth(text, i, other) {
  return spaces.includes(text[i]) && text[other] !== undefined && fullWidth.test(text[other]);
}

// The messages of the preset for a space around a bracket, and for a space
// before and after code and a link.
const bracketMessage = "かっこの外側、内側ともにスペースを入れません。";
const codeMessages = { before: "インラインコードの前にスペースを入れません。", after: "インラインコードの後にスペースを入れません。" };
const linkMessages = { before: "リンクの前にスペースを入れません。", after: "リンクの後にスペースを入れません。" };

export default (require) => (context) => {
  const { parse } = require("@textlint/markdown-to-ast");
  const { Syntax, RuleError, report, locator, getSource } = context;
  // The text of $node, inside emphasis and strong too, as a writer reads
  // them as text of the same place, so a space just outside emphasis or
  // strong gets a finding by the bracket inside it. Any other node, such
  // as a link, ends the text with "\0": a link in a heading, a cell or a
  // paragraph is a node of its own, which the rule reads by itself, so
  // each space gets one finding. $places holds, for each character of
  // $text, the Str node it comes from and its index in the source of that
  // node, or null where "\0" stands for a node. $source gives the source
  // of a node, as getSource does for a node of the file.
  function textOf(node, source = getSource) {
    let text = "";
    const places = [];
    (function gather(parent) {
      for (const child of parent.children) {
        if (child.type === Syntax.Emphasis || child.type === Syntax.Strong) {
          gather(child);
        } else if (child.type === Syntax.Str) {
          // The source, not the value, so that each index is one that the
          // padding of a finding on the node points at.
          const raw = source(child);
          for (let i = 0; i < raw.length; i++) places.push([child, i]);
          text += raw;
        } else {
          places.push(null);
          text += "\0";
        }
      }
    })(node);
    return { text, places };
  }
  // Whether ja-no-space-around-parentheses of the preset reads Str $str:
  // one right inside a paragraph that no quote holds.
  function isReadByPreset(str) {
    if (str.parent?.type !== Syntax.Paragraph) return false;
    for (let parent = str.parent; parent; parent = parent.parent) {
      if (parent.type === Syntax.BlockQuote) return false;
    }
    return true;
  }
  // Whether the preset finds the space at index $i of $text, the text of
  // textOf with its $places: one with a bracket next to it in the same Str,
  // which the preset reads.
  function isFoundByPreset(text, places, i) {
    const [str] = places[i];
    const bracketInSameStr = (j) => places[j]?.[0] === str && brackets.includes(text[j]);
    return (bracketInSameStr(i - 1) || bracketInSameStr(i + 1)) && isReadByPreset(str);
  }
  // Reports each space next to a full-width character around a bracket in
  // the text of $node, but a space that the preset finds.
  function check(node) {
    const { text, places } = textOf(node);
    for (const i of spacesAroundBrackets(text)) {
      if (isFoundByPreset(text, places, i)) continue;
      const [str, index] = places[i];
      report(str, new RuleError(bracketMessage, { padding: locator.range([index, index + 1]) }));
    }
  }
  // Reports each space next to a full-width character around a bracket,
  // code and a link in title $title, the Str of the heading that
  // front-matter-title.mjs gives, such as `setup.sh` を流す, once. A
  // bracket of the syntax of a link, such as [ of [README](README.md), is
  // part of the link, as in a paragraph.
  function checkTitle(title) {
    const value = title.value;
    const source = (node) => value.slice(node.range[0], node.range[1]);
    const edgeMessages = { [Syntax.Code]: codeMessages, [Syntax.Link]: linkMessages };
    // The message of each space by its index in $value. The walk reads a
    // paragraph or a link before the code and the links in it, so a space
    // between a bracket and code or a link keeps the message of the bracket.
    const found = new Map();
    (function walk(node) {
      if (node.type === Syntax.Paragraph || node.type === Syntax.Link) {
        const { text, places } = textOf(node, source);
        for (const i of spacesAroundBrackets(text)) {
          const [str, index] = places[i];
          found.set(str.range[0] + index, bracketMessage);
        }
      }
      const messages = edgeMessages[node.type];
      if (messages) {
        const [start, end] = node.range;
        if (isSpaceNextToFullWidth(value, start - 1, start - 2) && !found.has(start - 1)) found.set(start - 1, messages.before);
        if (isSpaceNextToFullWidth(value, end, end + 1) && !found.has(end)) found.set(end, messages.after);
      }
      for (const child of node.children ?? []) walk(child);
    })(parse(value));
    for (const [index, message] of found) report(title, new RuleError(message, { padding: locator.range([index, index + 1]) }));
  }
  // The front matter of the file, which holds the title that
  // front-matter-title.mjs gives as a heading, or undefined.
  let frontMatter;
  return {
    [Syntax.Document](node) {
      frontMatter = node.children[0]?.type === "Yaml" ? node.children[0] : undefined;
    },
    [Syntax.Header](node) {
      // The heading of the title is the only one inside the front matter.
      if (frontMatter && node.range[0] < frontMatter.range[1]) checkTitle(node.children[0]);
      else check(node);
    },
    [Syntax.Paragraph]: check,
    [Syntax.Link]: check,
    [Syntax.LinkReference]: check,
    [Syntax.TableCell]: check,
  };
};
