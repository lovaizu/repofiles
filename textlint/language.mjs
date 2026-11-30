// Decides the main language of a Markdown text, by which claude.sh picks
// the check of each text of a `gh issue` or `gh pr` command: japanese
// where the text holds more Japanese characters than English words, and
// english otherwise, an empty text too. It counts only the prose, the text
// that the Markdown parser of textlint reads outside code blocks, inline
// code and markup, such as the URL of a link, so that code doesn't sway the
// language.
//
// Usage: node language.mjs <node_modules> <files>, with one file or more.
// It writes a line for each file given, in their order: english or
// japanese. A file that it can't read stops Node with its error.
import { createRequire } from "node:module";
import fs from "node:fs";
import path from "node:path";

const [modules, ...files] = process.argv.slice(2);
const require = createRequire(path.join(path.resolve(modules), "x.js"));
const { builtInPlugins } = require("textlint/lib/src/loader/TextlintrcLoader.js");
const markdown = builtInPlugins.find((p) => p.pluginId === "@textlint/textlint-plugin-markdown").plugin;

// A Japanese character is a letter of hiragana, katakana or kanji, such as
// あ, ア, ー or 字. An English word is a run of Latin letters, such as
// README, so setup.sh counts as two.
const japanese = /[\p{L}&&[\p{Script_Extensions=Hiragana}\p{Script_Extensions=Katakana}\p{Script_Extensions=Han}]]/gv;
const english = /[A-Za-z]+/g;

// The prose under $node, a node of the tree that the parser makes: the
// values of the Str nodes, as a CodeBlock or Code node holds none.
function prose(node) {
  if (node.type === "Str") return [node.value];
  return (node.children ?? []).flatMap(prose);
}

for (const file of files) {
  const text = fs.readFileSync(file, "utf8");
  const ast = new markdown.Processor({}).processor(".md").preProcess(text, path.resolve(file));
  const proseText = prose(ast).join("\n");
  const count = (re) => (proseText.match(re) ?? []).length;
  process.stdout.write(count(japanese) > count(english) ? "japanese\n" : "english\n");
}
