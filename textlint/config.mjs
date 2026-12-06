// textlint reads only one settings file, so the checks merge the settings
// of the repository into their defaults and give textlint the merged ones.
import { createRequire } from "node:module";
import fs from "node:fs";
import path from "node:path";

function parse(file, read) {
  try {
    return read(fs.readFileSync(file, "utf8"));
  } catch (error) {
    throw new Error(`textlint couldn't read ${file}: ${error.message}`);
  }
}

// The search stops at the root of the repository, as a settings file
// outside it belongs to another repository. A JavaScript file runs to make
// its settings, so the checks can't merge it. textlint reads .textlintrc as
// JSON or YAML.
function find(require, dir, root) {
  const JSON5 = require("json5");
  const yaml = require("js-yaml");
  for (const name of [".textlintrc.cjs", ".textlintrc.js", ".textlintrc.json", ".textlintrc.yaml", ".textlintrc.yml", ".textlintrc"]) {
    const file = path.join(dir, name);
    if (!fs.existsSync(file)) continue;
    if (name.endsWith("js")) throw new Error(`${file} is JavaScript, which the checks can't merge into their defaults: write it as JSON or YAML`);
    return { file, config: parse(file, name.endsWith(".json") ? JSON5.parse : yaml.load) || {} };
  }
  const pkg = path.join(dir, "package.json");
  if (fs.existsSync(pkg)) {
    const json = parse(pkg, JSON5.parse);
    if (json.textlint) return { file: pkg, config: json.textlint };
  }
  const parent = path.dirname(dir);
  return dir === root || parent === dir ? null : find(require, parent, root);
}

const isObject = (x) => x !== null && typeof x === "object" && !Array.isArray(x);

// A key with no value, null in YAML, is one that the repository doesn't
// write.
function merge(base, over) {
  if (over === undefined || over === null) return base;
  if (isObject(base) && isObject(over)) {
    const out = { ...base };
    for (const [key, value] of Object.entries(over)) out[key] = merge(base[key], value);
    return out;
  }
  if (isObject(base) && over === true) return base;
  if (Array.isArray(base) && Array.isArray(over)) return [...base, ...over.filter((x) => !base.includes(x))];
  return over;
}

// textlint takes the name of a rule, a preset or a filter in short, such as
// prh, or as its package, such as textlint-rule-prh. Each key gets the short
// name, as textlint gives it, so that the two names of a rule merge.
function normalize(require, config) {
  const { normalizeTextlintRuleKey, normalizeTextlintFilterRuleKey } = require("@textlint/utils");
  const keys = (entries, name) => (isObject(entries) ? Object.fromEntries(Object.entries(entries).map(([key, value]) => [name(key), value])) : entries);
  return { ...config, rules: keys(config.rules, normalizeTextlintRuleKey), filters: keys(config.filters, normalizeTextlintFilterRuleKey) };
}

// textlint reads the paths in the options of a rule from the directory of
// its settings file. The merged file lives elsewhere, so each path that
// the repository names becomes absolute.
function resolvePaths(config, dir) {
  const fix = (paths) => (Array.isArray(paths) ? paths.map((p) => (p.startsWith("~") ? p : path.resolve(dir, p))) : paths);
  const prh = config.rules?.prh;
  if (isObject(prh) && prh.rulePaths) prh.rulePaths = fix(prh.rulePaths);
  const allow = config.filters?.allowlist;
  if (isObject(allow) && allow.allowlistConfigPaths) allow.allowlistConfigPaths = fix(allow.allowlistConfigPaths);
  return config;
}

// A key has the short name, such as preset-ja-technical-writing, or
// @textlint-ja/preset-ai-writing.
const isPreset = (key) => /^(@[^/]+\/)?preset-/.test(key);
const loadPreset = (require, key) => {
  const loaded = require(key.replace(/^(@[^/]+\/)?/, "$1textlint-rule-"));
  return loaded.default || loaded;
};

export function japaneseSettings(modules, start, root) {
  const require = createRequire(path.join(path.resolve(modules), "x.js"));
  // A preset that the defaults turn on with `true` gets its own settings of
  // each rule, so that the settings of the repository merge into those.
  const defaults = normalize(require, JSON.parse(fs.readFileSync(new URL(".textlintrc.json", import.meta.url), "utf8")));
  for (const [key, value] of Object.entries(defaults.rules)) {
    if (isPreset(key) && value === true) defaults.rules[key] = { ...(loadPreset(require, key).rulesConfig || {}) };
  }
  const found = find(require, path.resolve(start), path.resolve(root));
  const config = found ? merge(defaults, resolvePaths(normalize(require, found.config), path.dirname(found.file))) : defaults;
  return { config, source: found ? found.file : "" };
}

// The settings of a repository are for the rules of Japanese: merged into
// english.json, they would turn those rules on for English.
export function englishSettings() {
  return { config: JSON.parse(fs.readFileSync(new URL("english.json", import.meta.url), "utf8")), source: "" };
}
