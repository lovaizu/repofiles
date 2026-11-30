// The textlint rule ja-no-space-around-brackets, which finds a space next
// to a full-width character around a bracket in all the text of a file, in
// any part of it, such as a paragraph, a list item, a heading, the text of
// a link, a cell of a table, a quote, emphasis, strong, strikethrough and
// the alt text of an image, and around a bracket, code and a link in the
// title of the front matter.
// ja-no-space-around-parentheses of textlint-rule-preset-ja-spacing reads
// only the plain text of a paragraph and a list item, so the checks turn
// it off, and each space gets one finding of this rule. Issue #39 holds the
// problem.
//
// check.mjs loads the rule with the modules of textlint: the default
// export takes the function require of those modules, and returns the rule.
// The rule reads the title and the alt text of an image as Markdown with
// @textlint/markdown-to-ast of those modules, as front-matter-title.mjs
// gives the title as plain text, and the alt text has no node of its own.

// The brackets, and the spaces that the rule finds next to them.
const brackets = "()[]（）［］「」『』【】〈〉《》“”";
const spaces = " \u3000";
// A full-width character is one of Japanese, such as あ, ア or 字, or of
// the full-width punctuation and forms, such as 、, （, 「 or Ａ. A space
// between a half-width bracket, or “ and ”, and a half-width character, as
// in read [1] first, belongs to English, so it gets no finding.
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

// The index of the ] that ends the alt text of the source $raw of an image,
// such as ![図は [1] を見る](x.png), whose alt text starts at index $start:
// the first ] that no [ before it opens, as Markdown reads it.
function altEnd(raw, start) {
  let depth = 0;
  for (let i = start; i < raw.length; i++) {
    if (raw[i] === "[") depth++;
    else if (raw[i] === "]" && depth-- === 0) return i;
  }
  return raw.length;
}

// The messages of the preset for a space around a bracket, and for a space
// before and after code and a link.
const bracketMessage = "かっこの外側、内側ともにスペースを入れません。";
const codeMessages = { before: "インラインコードの前にスペースを入れません。", after: "インラインコードの後にスペースを入れません。" };
const linkMessages = { before: "リンクの前にスペースを入れません。", after: "リンクの後にスペースを入れません。" };

export default (require) => (context) => {
  const { parse } = require("@textlint/markdown-to-ast");
  const { Syntax, RuleError, report, locator, getSource } = context;
  // The text of $node, inside emphasis, strong and strikethrough too, as a
  // writer reads them as text of the same place, so a space just outside
  // emphasis gets a finding by the bracket inside it. Any other node, such
  // as code or a link, ends the text with "\0": a link is a node of its
  // own, which the rule reads by itself, so each space gets one finding.
  // $offsets holds, for each character of $text, its index in $source, the
  // string whose indexes the ranges of $node and its children give, or null
  // where "\0" stands for a node.
  function textOf(node, source) {
    let text = "";
    const offsets = [];
    (function gather(parent) {
      for (const child of parent.children) {
        if (child.type === Syntax.Emphasis || child.type === Syntax.Strong || child.type === Syntax.Delete) {
          gather(child);
        } else if (child.type === Syntax.Str) {
          // The source, not the value, so that each index is one in $source.
          const [start, end] = child.range;
          for (let i = start; i < end; i++) offsets.push(i);
          text += source.slice(start, end);
        } else {
          offsets.push(null);
          text += "\0";
        }
      }
    })(node);
    return { text, offsets };
  }
  // The index in $source of each space next to a full-width character
  // around a bracket in the text of $node, whose ranges index $source.
  function bracketSpaces(node, source) {
    const { text, offsets } = textOf(node, source);
    return spacesAroundBrackets(text).map((i) => offsets[i]);
  }
  // Reports a finding with $message on the character at index $at of the
  // file, which $node holds.
  function reportAt(node, at, message) {
    const padding = at - node.range[0];
    report(node, new RuleError(message, { padding: locator.range([padding, padding + 1]) }));
  }
  // Reports each space next to a full-width character around a bracket in
  // the text of $node.
  function checkText(node) {
    for (const at of bracketSpaces(node, getSource())) reportAt(node, at, bracketMessage);
  }
  // Reports each space next to a full-width character around a bracket in
  // the alt text of image $image, inline or by reference, such as
  // ![画像は 「ファイル」 に書く](x.png). The rule reads the source of the
  // alt text as Markdown, as it reads a paragraph, so that each index is
  // one in the source of the file.
  function checkAlt(image) {
    const raw = getSource(image);
    const start = "![".length;
    const alt = raw.slice(start, altEnd(raw, start));
    // An image with no alt text, such as ![](x.png), has no block.
    const [block] = parse(alt).children;
    if (!block?.children) return;
    const altOffset = image.range[0] + start;
    for (const at of bracketSpaces(block, alt)) reportAt(image, altOffset + at, bracketMessage);
  }
  // Reports each space next to a full-width character around a bracket,
  // code and a link in title $title, the Str of the heading that
  // front-matter-title.mjs gives, such as `setup.sh` を流す, once. A
  // bracket of the syntax of a link, such as [ of [README](README.md), is
  // part of the link, as in a paragraph.
  function checkTitle(title) {
    const value = title.value;
    const edgeMessages = { [Syntax.Code]: codeMessages, [Syntax.Link]: linkMessages };
    // The message of each space by its index in $value. The walk reads a
    // paragraph or a link before the code and the links in it, so a space
    // between a bracket and code or a link keeps the message of the bracket.
    const found = new Map();
    (function walk(node) {
      if (node.type === Syntax.Paragraph || node.type === Syntax.Link) {
        for (const index of bracketSpaces(node, value)) found.set(index, bracketMessage);
      }
      const messages = edgeMessages[node.type];
      if (messages) {
        const [start, end] = node.range;
        if (isSpaceNextToFullWidth(value, start - 1, start - 2) && !found.has(start - 1)) found.set(start - 1, messages.before);
        if (isSpaceNextToFullWidth(value, end, end + 1) && !found.has(end)) found.set(end, messages.after);
      }
      for (const child of node.children ?? []) walk(child);
    })(parse(value));
    for (const [index, message] of found) reportAt(title, title.range[0] + index, message);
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
      else checkText(node);
    },
    [Syntax.Paragraph]: checkText,
    [Syntax.Link]: checkText,
    [Syntax.LinkReference]: checkText,
    [Syntax.TableCell]: checkText,
    [Syntax.Image]: checkAlt,
    [Syntax.ImageReference]: checkAlt,
  };
};
