import { createRequire } from "node:module";
import fs from "node:fs";
import path from "node:path";

const [modules, ...files] = process.argv.slice(2);
const require = createRequire(path.join(path.resolve(modules), "x.js"));
const { builtInPlugins } = require("textlint/lib/src/loader/TextlintrcLoader.js");
const markdown = builtInPlugins.find((p) => p.pluginId === "@textlint/textlint-plugin-markdown").plugin;

const japanese = /[\p{L}&&[\p{Script_Extensions=Hiragana}\p{Script_Extensions=Katakana}\p{Script_Extensions=Han}]]/gv;
const english = /[A-Za-z]+/g;

// A CodeBlock or Code node holds no Str node.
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
