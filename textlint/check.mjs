// A failure stops Node, and lib/lib.sh shows it.
import { createRequire } from "node:module";
import fs from "node:fs";
import path from "node:path";
import { englishSettings, japaneseSettings } from "./config.mjs";
import { englishMessage } from "./english-messages.mjs";

const [modules, work, language, ...files] = process.argv.slice(2);
const require = createRequire(path.join(path.resolve(modules), "x.js"));
const { loadConfig } = require("@textlint/config-loader");
const { builtInPlugins, loadBuiltinPlugins } = require("textlint/lib/src/loader/TextlintrcLoader.js");
const { createLinter } = require("textlint");

// textlint finds a rule only in node_modules, so the checks load their own
// rules themselves, with the options of the settings.
const own = {
  "ja-no-unneeded-comma": "./unneeded-comma.mjs",
  "ja-no-space-around-brackets": "./no-space-around-brackets.mjs",
};
const frontMatterTitle = (await import(new URL("./front-matter-title.mjs", import.meta.url))).default;
const builtIn = builtInPlugins.map((p) => (p.pluginId === "@textlint/textlint-plugin-markdown" ? { ...p, plugin: frontMatterTitle(require, p.plugin) } : p));

async function load(config, n) {
  const settingsRules = { ...config.rules };
  const ownRules = [];
  for (const [ruleId, file] of Object.entries(own)) {
    const options = settingsRules[ruleId];
    delete settingsRules[ruleId];
    if (options === undefined || options === false) continue;
    const rule = (await import(new URL(file, import.meta.url))).default(require);
    ownRules.push({ ruleId, rule, options: options === true ? {} : options });
  }
  const configFilePath = path.join(work, `textlintrc-${n}.json`);
  fs.writeFileSync(configFilePath, JSON.stringify({ ...config, rules: settingsRules }, null, 2));
  const loaded = await loadConfig({ configFilePath, node_modulesDir: modules });
  if (!loaded.ok) throw new Error([loaded.error.message, ...loaded.error.errors.map((error) => error.message)].join(": "));
  const { plugins, filterRules } = loaded.config;
  const rules = [...loaded.config.rules, ...ownRules];
  // textlint drops the level that the settings give a rule from a finding
  // that the rule reports as a plain object, not as a RuleError, as
  // ai-tech-writing-guideline of preset-ai-writing does, so the checks give
  // the finding this level.
  const levels = Object.fromEntries(rules.filter((rule) => typeof rule.options?.severity === "string").map((rule) => [rule.ruleId, rule.options.severity]));
  // The descriptor that loadTextlintrc of textlint builds from the same
  // settings, with the plugins that textlint always has first.
  const descriptor = (await loadBuiltinPlugins()).shallowMerge({ rules, filterRules, plugins: [...builtIn, ...plugins], configBaseDir: work });
  return { levels, descriptor, linter: createLinter({ descriptor }) };
}

const settingsOf = language === "english" ? englishSettings : (file) => japaneseSettings(modules, path.dirname(path.resolve(file)), process.cwd());

const messageOf = language === "english" ? englishMessage : (message) => message;

const linters = new Map();
const report = { files: [] };
for (const file of files) {
  const { config, source } = settingsOf(file);
  if (!linters.has(source)) linters.set(source, await load(config, linters.size));
  const { levels, descriptor, linter } = linters.get(source);
  if (!descriptor.findPluginDescriptorWithExt(path.extname(file))) continue;
  // textlint reads a path as a glob, so the checks lint each file by its
  // text: the name [x].md would match only x.md.
  const result = await linter.lintText(fs.readFileSync(file, "utf8"), path.resolve(file));
  const findings = result.messages.map((message) => ({
    line: message.line,
    check: message.ruleId,
    level: levels[message.ruleId] || { 1: "warning", 2: "error", 3: "info" }[message.severity] || "error",
    message: messageOf(message.message),
  }));
  report.files.push({ file, findings });
}
// A rule can print to stdout, so the report goes to a file of its own.
fs.writeFileSync(path.join(work, "textlint.json"), JSON.stringify(report));
