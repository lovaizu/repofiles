// ja-no-space-around-parentheses of textlint-rule-preset-ja-spacing reads
// only the plain text of a paragraph and a list item, so the checks turn
// it off, and each space gets one finding of this rule. Issue #39 holds the
// problem.
//
// The rule reads the title and the alt text of an image as Markdown with
// @textlint/markdown-to-ast of those modules, as front-matter-title.mjs
// gives the title as plain text, and the alt text has no node of its own.

const brackets = "()[]（）［］「」『』【】〈〉《》“”";
const spaces = " \u3000";
// A space between a half-width bracket, or “ and ”, and a half-width
// character, as in read [1] first, belongs to English, so it gets no
// finding.
const fullWidth = /[\p{Script_Extensions=Hiragana}\p{Script_Extensions=Katakana}\p{Script_Extensions=Han}\u3000-\u303F\uFF01-\uFF60\uFFE0-\uFFE6]/u;

function isSpaceAroundBracket(bracket, other) {
  if (bracket === undefined || !brackets.includes(bracket)) return false;
  return fullWidth.test(bracket) || (other !== undefined && fullWidth.test(other));
}

// The indentation of a line after the first, such as that of a list item
// or the space after > in a quote, is no space of the sentence.
function isIndentation(text, i) {
  const start = text.lastIndexOf("\n", i - 1);
  return start !== -1 && /^[ \t\u3000>]*$/.test(text.slice(start + 1, i + 1));
}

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

function isSpaceNextToFullWidth(text, i, other) {
  return spaces.includes(text[i]) && text[other] !== undefined && fullWidth.test(text[other]);
}

// Markdown ends the alt text of an image, such as ![図は [1] を見る](x.png),
// at the first ] that no [ before it opens.
function altEnd(raw, start) {
  let depth = 0;
  for (let i = start; i < raw.length; i++) {
    if (raw[i] === "[") depth++;
    else if (raw[i] === "]" && depth-- === 0) return i;
  }
  return raw.length;
}

// The messages are those of textlint-rule-preset-ja-spacing.
const bracketMessage = "かっこの外側、内側ともにスペースを入れません。";
const codeMessages = { before: "インラインコードの前にスペースを入れません。", after: "インラインコードの後にスペースを入れません。" };
const linkMessages = { before: "リンクの前にスペースを入れません。", after: "リンクの後にスペースを入れません。" };

export default (require) => (context) => {
  const { parse } = require("@textlint/markdown-to-ast");
  const { Syntax, RuleError, report, locator, getSource } = context;
  // The text goes on inside emphasis, strong and strikethrough, as a writer
  // reads them as text of the same place, so a space just outside emphasis
  // gets a finding by the bracket inside it. Any other node, such as code or
  // a link, ends the text with "\0": a link is a node of its own, which the
  // rule reads by itself, so each space gets one finding.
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
  function bracketSpaces(node, source) {
    const { text, offsets } = textOf(node, source);
    return spacesAroundBrackets(text).map((i) => offsets[i]);
  }
  function reportAt(node, at, message) {
    const padding = at - node.range[0];
    report(node, new RuleError(message, { padding: locator.range([padding, padding + 1]) }));
  }
  function checkText(node) {
    for (const at of bracketSpaces(node, getSource())) reportAt(node, at, bracketMessage);
  }
  // The rule reads the source of the alt text as Markdown, as it reads a
  // paragraph, so that each index is one in the source of the file.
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
  // A bracket of the syntax of a link, such as [ of [README](README.md), is
  // part of the link, as in a paragraph.
  function checkTitle(title) {
    const value = title.value;
    const edgeMessages = { [Syntax.Code]: codeMessages, [Syntax.Link]: linkMessages };
    // The walk reads a paragraph or a link before the code and the links in
    // it, so a space between a bracket and code or a link keeps the message
    // of the bracket.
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
