#!/bin/bash
# The cases named fail-* are there as a check must fail where it should, or
# it passes everything.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
failed=0
for file in "$here"/cases/english/* "$here"/cases/japanese/* "$here"/cases/links/*; do
  name="${file##*/}"
  language="$(basename "$(dirname "$file")")"
  out="$(cd "$(dirname "$file")" && "$here/../prose.sh" "$language" "$name" 2>&1)"
  status=$?
  want="$(grep -m 1 -oE 'expect: [^,>]+[^ ,>-]' "$file" | sed 's/^expect: //')"
  case "$name" in
    pass-*)
      if [ "$status" -ne 0 ] || [ -n "$out" ]; then
        echo "Failed: $language/$name should pass with no finding, but the check exited $status with:"; echo "$out"; failed=1
      fi
      ;;
    show-* | fail-*)
      code=1
      case "$name" in show-*) code=0 ;; esac
      if [ "$status" -ne "$code" ] || [ -z "$want" ] || ! grep -qF -- "$want" <<<"$out"; then
        echo "Failed: $language/$name should exit $code with ${want:-the finding that its line expect: names}, but the check exited $status with:"; echo "$out"; failed=1
      fi
      ;;
  esac
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
run_in() {
  local dir="$1"
  shift
  out="$(cd "$dir" && "$here/../prose.sh" "$@" 2>&1)"
  status=$?
}
want() {
  local name="$1" code="$2" text ok=1
  shift 2
  [ "$status" -eq "$code" ] || ok=0
  for text in "$@"; do grep -qF -- "$text" <<<"$out" || ok=0; done
  if [ "$ok" -eq 0 ]; then
    echo "Failed: $name should exit $code with $*, but the check exited $status with:"; echo "$out"; failed=1
  fi
}
finding() {
  awk -v heading="$1 on $2:" '$0 == heading { on = 1; next } on && /^$/ { exit } on' <<<"$out" | grep -qF -- "$3" ||
    { echo "Failed: $2 should get $3 of $1, but the check printed:"; echo "$out"; failed=1; }
}
findings() {
  local name="$1" got wanted
  shift
  got="$(grep -E '^- Line ' <<<"$out")"
  wanted="$(printf '%s\n' "$@")"
  [ "$got" = "$wanted" ] || { echo "Failed: $name should get the findings:"; echo "$wanted"; echo "but the check printed:"; echo "$out"; failed=1; }
}

run_in "$here/cases/english" english fail-english.md
want "the report" 1 "The checks found text that its reader may not understand." "Rewrite each part for its reader."

# The search for settings ends at the root of the repository: the settings
# above it, and those of VALE_CONFIG_PATH, which Vale would read in place
# of those of the repository, would turn off the rules.
mkdir -p "$tmp/above/repo/docs/deep"
printf '[*]\nGoogle.Latin = NO\n' | tee "$tmp/above/off.ini" >"$tmp/above/.vale.ini"
printf '{"rules": {"preset-ja-technical-writing": false}}\n' >"$tmp/above/.textlintrc.json"
printf '[*]\nGoogle.Latin = suggestion\n' >"$tmp/above/repo/docs/.vale.ini"
printf '{"rules": {"preset-ja-technical-writing": {"no-mix-dearu-desumasu": {"severity": "info"}}}}\n' >"$tmp/above/repo/docs/.textlintrc.json"
for dir in . docs/deep; do
  cp "$here/cases/english/fail-english.md" "$here/cases/japanese/fail-japanese.md" "$tmp/above/repo/$dir/"
done
out="$(cd "$tmp/above/repo" && VALE_CONFIG_PATH="$tmp/above/off.ini" "$here/../prose.sh" english fail-english.md docs/deep/fail-english.md 2>&1)"
status=$?
want "the settings of Vale" 1
finding Vale fail-english.md "Google.Latin (error)"
finding Vale docs/deep/fail-english.md "Google.Latin (suggestion)"
run_in "$tmp/above/repo" japanese fail-japanese.md docs/deep/fail-japanese.md
want "the settings of textlint" 1
finding textlint fail-japanese.md "no-mix-dearu-desumasu (error)"
finding textlint docs/deep/fail-japanese.md "no-mix-dearu-desumasu (info)"
mkdir -p "$tmp/english-textlint"
cp "$here/cases/english/pass-english.md" "$tmp/english-textlint/"
printf '{"rules": {"preset-ja-technical-writing": {"sentence-length": {"max": 5}}}}\n' >"$tmp/english-textlint/.textlintrc.json"
run_in "$tmp/english-textlint" english pass-english.md
[ "$status" -eq 0 ] && [ -z "$out" ] || { echo "Failed: the settings of textlint of the repository should turn on no rule for English, but the check exited $status with:"; echo "$out"; failed=1; }

# A new version of @textlint-ja/textlint-rule-preset-ai-writing that
# changes a message fails one of these tests.
list_rule="@textlint-ja/ai-writing/no-ai-list-formatting (error)"
emphasis_rule="@textlint-ja/ai-writing/no-ai-emphasis-patterns (error)"
natural="can seem mechanical. Consider a more natural phrasing."
run_in "$here/cases/english" english fail-english-ai-list-bold.md
findings "fail-english-ai-list-bold.md" \
  "- Line 3, $list_rule: The combination of bold (**) and a colon (:) in a list item $natural"
run_in "$here/cases/english" english fail-english-ai-list-hyphen.md
findings "fail-english-ai-list-hyphen.md" \
  "- Line 3, $list_rule: The combination of bold (**) and a hyphen (-) in a list item $natural"
run_in "$here/cases/english" english fail-english-ai-list-dash.md
findings "fail-english-ai-list-dash.md" \
  "- Line 3, Google.EmDash (error): Don't put a space before or after a dash." \
  "- Line 3, $list_rule: The combination of bold (**) and a dash (—) in a list item $natural"
run_in "$here/cases/english" english fail-english-ai-list-emoji.md
findings "fail-english-ai-list-emoji.md" \
  "- Line 3, $list_rule: The emoji \"✅\" in a list item can seem mechanical to some readers. Consider writing it as text too."
run_in "$here/cases/english" english fail-english-ai-emphasis-emoji.md
findings "fail-english-ai-emphasis-emoji.md" \
  "- Line 3, $emphasis_rule: The combination of an emoji and bold text $natural"
run_in "$here/cases/english" english fail-english-ai-emphasis-list-emoji.md
findings "fail-english-ai-emphasis-list-emoji.md" \
  "- Line 3, $emphasis_rule: The combination of an emoji and bold text in a list item $natural"
run_in "$here/cases/english" english fail-english-ai-emphasis-prefix.md
findings "fail-english-ai-emphasis-prefix.md" \
  "- Line 3, $emphasis_rule: A bold info prefix such as \"**注意**\" $natural"
run_in "$here/cases/english" english fail-english-ai-emphasis-list-prefix.md
findings "fail-english-ai-emphasis-list-prefix.md" \
  "- Line 3, $emphasis_rule: A bold info prefix such as \"**注意**\" in a list item $natural"
run_in "$here/cases/english" english fail-english-ai-emphasis-heading.md
findings "fail-english-ai-emphasis-heading.md" \
  "- Line 3, $emphasis_rule: Bold text in a heading isn't needed. A heading is already emphasis, so bold text in it is redundant."
other_shape="リストアイテムで強調（**）と区切り文字（~）の組み合わせは機械的な印象を与える可能性があります。より自然な表現を検討してください。"
kept="$(node --input-type=module -e 'const { englishMessage } = await import(process.argv[1]); process.stdout.write(englishMessage(process.argv[2]));' "$here/../textlint/english-messages.mjs" "$other_shape")"
[ "$kept" = "$other_shape" ] || { echo "Failed: a message of another shape should keep its Japanese, $other_shape, but became: $kept"; failed=1; }
mkdir -p "$tmp/japanese-ai-writing"
printf -- '- **速度**: チェックは速く終わる。\n' >"$tmp/japanese-ai-writing/list.md"
run_in "$tmp/japanese-ai-writing" japanese list.md
findings "the Japanese list.md" \
  "- Line 1, $list_rule: リストアイテムで強調（**）とコロン（:）の組み合わせは機械的な印象を与える可能性があります。より自然な表現を検討してください。"

fix="Otherwise, run $(cd "$here/.." && pwd)/install.sh again, and if the check still fails, report it with this message in an issue of https://github.com/lovaizu/repofiles/issues."
mkdir -p "$tmp/broken"
cp "$here/cases/english/pass-english.md" "$here/cases/japanese/pass-japanese.md" "$tmp/broken/"
printf '[*]\nBasedOnStyles = NoSuchStyle\n' >"$tmp/broken/.vale.ini"
printf '{"rules": \n' >"$tmp/broken/.textlintrc.json"
run_in "$tmp/broken" english pass-english.md
want "a Vale that fails" 1 "Vale didn't check pass-english.md: Vale exited " "$fix" "NoSuchStyle"
run_in "$tmp/broken" japanese pass-japanese.md
want "a textlint that fails" 1 "textlint didn't check pass-japanese.md: Node exited 1. " "$fix" "JSON5: invalid end of input"

mkdir -p "$tmp/format"
printf '{"note": "Use e.g. this."}\n' >"$tmp/format/config.json"
printf 'echo "Use e.g. this".\n' >"$tmp/format/run.sh"
printf 'Use e.g. this.\n' >"$tmp/format/NOTES"
printf '# Use e.g. this.\nrun: echo "$x".\n' >"$tmp/format/config.yml"
printf '# Use e.g. this.\nkey = "a.b"\n' >"$tmp/format/config.toml"
run_in "$tmp/format" english config.json run.sh NOTES config.yml config.toml
want "formats that Vale reads" 1 "Vale on config.yml:" "Vale on config.toml:"
finding Vale config.yml "Line 1, Google.Latin (error)"
finding Vale config.toml "Line 1, Google.Latin (error)"
grep -qE "Vale on (config.json|run.sh|NOTES)|Google.Quotes" <<<"$out" && { echo "Failed: the English check should leave out the code, but printed:"; echo "$out"; failed=1; }
run_in "$tmp/format" japanese config.yml
[ "$status" -eq 0 ] && [ -z "$out" ] || { echo "Failed: the Japanese check should leave out config.yml, but it exited $status with:"; echo "$out"; failed=1; }

# pass-binary.png is the case of a file with a NUL byte.
mkdir -p "$tmp/encoding"
printf 'A caf\xe9 sentence.\n' >"$tmp/encoding/latin1.md"
run_in "$tmp/encoding" english latin1.md
want "a file in Latin-1" 1 "The checks didn't check latin1.md: it isn't text in UTF-8"

mkdir -p "$tmp/shared"
printf '# Use e.g. this.\n' | tee "$tmp/shared/lefthook.yml" >"$tmp/shared/config.yml"
run_in "$tmp/shared" english lefthook.yml config.yml
want "a file that setup.sh puts" 1 "Vale on config.yml:"
grep -qF "Vale on lefthook.yml" <<<"$out" && { echo "Failed: the checks should leave out lefthook.yml, but printed:"; echo "$out"; failed=1; }

# With ja-no-unneeded-comma off, a comma after a short topic, such as
# 設定は、, gets no finding, as textlint-rule-preset-ai-words-ja turns its
# no-short-topic-comma off by default.
mkdir -p "$tmp/comma"
cp "$here/cases/japanese/fail-japanese-comma.md" "$tmp/comma/"
run_in "$tmp/comma" japanese fail-japanese-comma.md
[ "$(grep -c 'ja-no-unneeded-comma (error)' <<<"$out")" -eq 17 ] || { echo "Failed: each sentence of fail-japanese-comma.md should get ja-no-unneeded-comma (error), but got:"; echo "$out"; failed=1; }
for line in 2 7 11; do
  finding textlint fail-japanese-comma.md "Line $line, ja-no-unneeded-comma (error)"
done
printf '{"rules": {"ja-no-unneeded-comma": {"severity": "info"}}}\n' >"$tmp/comma/.textlintrc.json"
run_in "$tmp/comma" japanese fail-japanese-comma.md
want "ja-no-unneeded-comma at the level info" 0 "ja-no-unneeded-comma (info)"
printf '{"rules": {"ja-no-unneeded-comma": false}}\n' >"$tmp/comma/.textlintrc.json"
run_in "$tmp/comma" japanese fail-japanese-comma.md
[ "$status" -eq 0 ] && [ -z "$out" ] || { echo "Failed: ja-no-unneeded-comma: false should turn off the rule, but the check exited $status with:"; echo "$out"; failed=1; }

# 静かに gets a finding before a verb, at line 101, and before a passive
# verb of a noun, at line 103.
ai_message="はAIが書いた文章で多用される表現です。別の表現に言い換えられないか検討してください。"
pull_message='値を読む意味で "引く" を使うと、"下線を引く" のような本来の意味と混ざります。'
run_in "$here/cases/japanese" japanese fail-japanese-ai-words.md
findings "fail-japanese-ai-words.md" \
  "- Line 3, ai-words-ja/no-ai-words (error): \"効く\" $ai_message" \
  "- Line 5, ai-words-ja/no-ai-words (error): \"壊れる\" $ai_message" \
  "- Line 7, ai-words-ja/no-ai-words (error): \"走る\" $ai_message" \
  "- Line 9, ai-words-ja/no-ai-words (error): \"焼く\" (焼き込む) $ai_message" \
  "- Line 11, ai-words-ja/no-ai-words (error): \"黙って\" $ai_message" \
  "- Line 13, ai-words-ja/no-ai-words (error): \"〜に落ちる\" $ai_message" \
  "- Line 15, ai-words-ja/no-ai-words (error): \"崩す\" $ai_message" \
  "- Line 17, ai-words-ja/no-ai-words (error): \"値を動かす\" $ai_message" \
  "- Line 19, ai-words-ja/no-ai-words (error): \"〜から引く\" $ai_message$pull_message" \
  "- Line 21, ai-words-ja/no-ai-words (error): \"経路\" $ai_message" \
  "- Line 23, ai-words-ja/no-ai-words (error): \"死活\" $ai_message" \
  "- Line 25, ai-words-ja/no-ai-words (error): \"漏れ\" $ai_message" \
  "- Line 27, ai-words-ja/no-ai-words (error): \"帰結\" $ai_message" \
  "- Line 29, ai-words-ja/no-ai-words (error): \"原初\" $ai_message" \
  "- Line 31, ai-words-ja/no-ai-words (error): \"穴\" $ai_message" \
  "- Line 33, ai-words-ja/no-ai-words (error): \"無差別\" $ai_message" \
  "- Line 35, ai-words-ja/no-ai-words (error): \"正本\" $ai_message" \
  "- Line 37, ai-words-ja/no-ai-words (error): \"部品\" $ai_message" \
  "- Line 39, ai-words-ja/no-ai-words (error): \"検査\" $ai_message" \
  "- Line 41, ai-words-ja/no-ai-words (error): \"正典\" $ai_message" \
  "- Line 43, ai-words-ja/no-ai-words (error): \"配線する\" $ai_message" \
  "- Line 45, ai-words-ja/no-ai-words (error): \"太る\" $ai_message" \
  "- Line 47, ai-words-ja/no-ai-words (error): \"見張る\" $ai_message" \
  "- Line 49, ai-words-ja/no-ai-words (error): \"原料\" $ai_message" \
  "- Line 51, ai-words-ja/no-ai-words (error): \"実測\" $ai_message" \
  "- Line 53, ai-words-ja/no-ai-words (error): \"疑う\" $ai_message" \
  "- Line 55, ai-words-ja/no-ai-words (error): \"照合\" $ai_message" \
  "- Line 57, ai-words-ja/no-ai-words (error): \"見落とす\" $ai_message" \
  "- Line 59, ai-words-ja/no-ai-words (error): \"突き合わせる\" $ai_message" \
  "- Line 61, ai-words-ja/no-ai-words (error): \"断定\" $ai_message" \
  "- Line 63, ai-words-ja/no-ai-words (error): \"入口\" $ai_message" \
  "- Line 65, ai-words-ja/no-ai-words (error): \"土台\" $ai_message" \
  "- Line 67, ai-words-ja/no-ai-words (error): \"道具\" $ai_message" \
  "- Line 69, ai-words-ja/no-ai-words (error): \"核心\" $ai_message" \
  "- Line 71, ai-words-ja/no-ai-words (error): \"構図\" $ai_message" \
  "- Line 73, ai-words-ja/no-ai-words (error): \"線引き\" $ai_message" \
  "- Line 75, ai-words-ja/no-ai-words (error): \"事故\" $ai_message" \
  "- Line 77, ai-words-ja/no-ai-words (error): \"混ざる\" $ai_message" \
  "- Line 79, ai-words-ja/no-ai-words (error): \"落とし穴\" $ai_message" \
  "- Line 81, ai-words-ja/no-ai-words (error): \"破綻\" $ai_message" \
  "- Line 83, ai-words-ja/no-ai-words (error): \"素通り\" $ai_message" \
  "- Line 85, ai-words-ja/no-ai-words (error): \"切り分ける\" $ai_message" \
  "- Line 87, ai-words-ja/no-ai-words (error): \"潰す\" $ai_message" \
  "- Line 89, ai-words-ja/no-ai-words (error): \"踏み込む\" $ai_message" \
  "- Line 91, ai-words-ja/no-ai-words (error): \"溶かす\" $ai_message" \
  "- Line 93, ai-words-ja/no-ai-words (error): \"既定では\" $ai_message" \
  "- Line 95, ai-words-ja/no-ai-words (error): \"定番\" $ai_message" \
  "- Line 97, ai-words-ja/no-ai-words (error): \"定石\" $ai_message" \
  "- Line 99, ai-words-ja/no-ai-words (error): \"〜した瞬間\" $ai_message" \
  "- Line 101, ai-words-ja/no-ai-words (error): \"静かに\" $ai_message" \
  "- Line 103, ai-words-ja/no-ai-words (error): \"静かに\" $ai_message" \
  "- Line 105, ai-words-ja/no-ai-words (error): \"無言\" $ai_message" \
  "- Line 107, ai-words-ja/no-ai-words (error): \"門\" $ai_message" \
  "- Line 109, ai-words-ja/no-ai-words (error): \"ゲート\" $ai_message"

# The line after a hard break in a list item gets the finding of
# ja-no-unneeded-comma, as in a paragraph.
run_in "$here/cases/japanese" japanese fail-japanese-comma-breaks.md
for line in 4 7; do
  finding textlint fail-japanese-comma-breaks.md "Line $line, ja-no-unneeded-comma (error)"
done

half_full_message="原則として、全角文字と半角文字の間にスペースを入れません。"
run_in "$here/cases/japanese" japanese fail-japanese-spacing.md
findings "fail-japanese-spacing.md" \
  "- Line 3, ja-space-between-half-and-full-width (error): $half_full_message" \
  "- Line 5, ja-space-between-half-and-full-width (error): $half_full_message" \
  "- Line 5, ja-space-between-half-and-full-width (error): $half_full_message" \
  "- Line 9, ja-space-between-half-and-full-width (error): $half_full_message" \
  "- Line 9, ja-space-between-half-and-full-width (error): $half_full_message" \
  "- Line 11, ja-space-between-half-and-full-width (error): $half_full_message" \
  "- Line 11, ja-space-between-half-and-full-width (error): $half_full_message"

# The case holds the example of Issue #39 in a paragraph.
run_in "$here/cases/japanese" japanese fail-japanese-spacing-around.md
findings "fail-japanese-spacing-around.md" \
  "- Line 3, ja-no-space-around-brackets (error): かっこの外側、内側ともにスペースを入れません。" \
  "- Line 3, ja-no-space-around-brackets (error): かっこの外側、内側ともにスペースを入れません。" \
  "- Line 5, ja-spacing/ja-space-around-code (error): インラインコードの後にスペースを入れません。" \
  "- Line 7, ja-spacing/ja-space-around-link (error): リンクの前にスペースを入れません。" \
  "- Line 7, ja-spacing/ja-space-around-link (error): リンクの後にスペースを入れません。"
# By the line of the case:
# - 13: the spaces are full-width.
# - 23: a link in a heading, whose space gets one finding, not two.
# - 25: a space between a half-width word and a full-width bracket, which
#   gets one finding, not a second of ja-space-between-half-and-full-width.
# - 37: the text of a link in a quote, whose space gets one finding, not
#   two.
# - 59: a space between code and a full-width bracket, which gets one
#   finding of the rule, while the space before the code gets the finding
#   of the preset.
# A space between a half-width bracket, or “ and ”, and a half-width
# character, in a quote, emphasis and the alt text of an image too, and the
# space after > at the start of a line of a quote, get none, as
# pass-japanese-spacing-brackets.md shows.
brackets_message="かっこの外側、内側ともにスペースを入れません。"
run_in "$here/cases/japanese" japanese fail-japanese-spacing-brackets.md
findings "fail-japanese-spacing-brackets.md" \
  "- Line 3, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 3, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 5, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 5, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 9, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 9, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 11, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 11, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 13, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 13, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 15, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 15, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 19, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 19, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 21, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 21, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 23, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 25, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 27, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 27, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 31, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 31, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 33, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 33, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 35, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 35, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 37, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 37, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 39, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 39, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 41, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 41, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 43, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 43, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 45, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 45, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 47, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 47, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 49, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 49, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 51, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 51, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 53, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 53, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 55, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 55, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 57, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 57, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 59, ja-spacing/ja-space-around-code (error): インラインコードの前にスペースを入れません。" \
  "- Line 59, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 61, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 61, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 63, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 63, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 65, ja-no-space-around-brackets (error): $brackets_message" \
  "- Line 65, ja-no-space-around-brackets (error): $brackets_message"
# The title holds the example of Issue #39.
mkdir -p "$tmp/title-spacing"
issue_title='設定は （ファイル） に書く、先に `setup.sh` を流す、詳しくは [README](README.md) を読む'
for title in "$issue_title" "'$issue_title'" "\"$issue_title\""; do
  printf -- '---\nlayout: post\ntitle: %s\n---\n\nAPIの設定を読みます。\n' "$title" >"$tmp/title-spacing/title.md"
  run_in "$tmp/title-spacing" japanese title.md
  findings "the title $title" \
    "- Line 3, ja-no-space-around-brackets (error): $brackets_message" \
    "- Line 3, ja-no-space-around-brackets (error): $brackets_message" \
    "- Line 3, ja-no-space-around-brackets (error): インラインコードの前にスペースを入れません。" \
    "- Line 3, ja-no-space-around-brackets (error): インラインコードの後にスペースを入れません。" \
    "- Line 3, ja-no-space-around-brackets (error): リンクの前にスペースを入れません。" \
    "- Line 3, ja-no-space-around-brackets (error): リンクの後にスペースを入れません。"
done
# A space between code or a link and a half-width character in the title,
# and a space inside code, get none, as pass-japanese-spacing-title.md
# shows.
for case in '[設定は 「ファイル」 に書く](README.md)を読む|'"$brackets_message|$brackets_message" \
  '`setup.sh` （必須）を流す|'"$brackets_message"; do
  IFS='|' read -r title messages <<<"$case"
  printf -- '---\ntitle: "%s"\n---\n\nAPIの設定を読みます。\n' "$title" >"$tmp/title-spacing/title.md"
  run_in "$tmp/title-spacing" japanese title.md
  IFS='|' read -ra messages <<<"$messages"
  findings "the title $title" "${messages[@]/#/- Line 2, ja-no-space-around-brackets (error): }"
done

mkdir -p "$tmp/title"
for title in "API の使い方" "'API の使い方'" '"API の使い方"'; do
  printf -- '---\nlayout: post\ntitle: %s\n---\n\nAPIの設定を読みます。\n' "$title" >"$tmp/title/title.md"
  run_in "$tmp/title" japanese title.md
  finding textlint title.md "Line 3, ja-space-between-half-and-full-width (error)"
done
for title in "Use e.g. Title Case" "'Use e.g. Title Case'" '"Use e.g. Title Case"'; do
  printf -- '---\nlayout: post\ntitle: %s\ndescription: Use e.g. this.\n---\n\nUse a tool.\n' "$title" >"$tmp/title/title.md"
  run_in "$tmp/title" english title.md
  finding Vale title.md "Line 3, Google.Headings (warning)"
  finding Vale title.md "Line 4, Google.Latin (error)"
  [ "$(grep -c 'Line 3, Google.Latin (error)' <<<"$out")" -eq 1 ] || { echo "Failed: the title should get Google.Latin once, but the check printed:"; echo "$out"; failed=1; }
done

mkdir -p "$tmp/links"
printf '[A site that is down](http://127.0.0.1:9/away)\n[A file that moved](moved.md)\n' >"$tmp/links/away.md"
printf 'offline = false\n' >"$tmp/links/lychee.toml"
run_in "$tmp/links" links away.md
want "a link within the repository" 1 "Line 2, dead-link (error): moved.md: File not found"
grep -qF "127.0.0.1" <<<"$out" && { echo "Failed: the links check should leave out the links to other sites, but printed:"; echo "$out"; failed=1; }
# The case asks GitHub for a page, so it needs the network, and GitHub can
# answer a runner of CI with a status other than 404.
printf '[A page that went away](https://github.com/lovaizu/repofiles/blob/main/no-such-file.md)\n[A file that moved](moved.md)\n' >"$tmp/links/daily.md"
out="$(cd "$tmp/links" && REPOFILES_LINKS_DAILY=1 "$here/../prose.sh" links daily.md 2>&1)"
status=$?
want "all the links for daily.sh" 1 "Line 1, dead-link (error): https://github.com/lovaizu/repofiles/blob/main/no-such-file.md: " "Line 2, dead-link (error): moved.md: File not found"

# Each script of the root of the repository runs by its path, so Git holds
# it as executable.
while read -r mode _ _ path; do
  [ "$mode" = 100755 ] || { echo "Failed: Git should hold $path as executable, mode 100755, but holds it as $mode."; failed=1; }
done < <(git -C "$here/.." ls-files -s -- ':(glob)*.sh')

# textlint/package.json pins each package that the checks load.
for module in $(grep -ohE 'require\("[^"]+"\)' "$here"/../textlint/*.mjs | sed -E 's/require\("((@[^/"]+\/)?[^/"]+)[^"]*"\)/\1/' | sort -u); do
  jq -e --arg module "$module" '.dependencies | has($module)' "$here/../textlint/package.json" >/dev/null ||
    { echo "Failed: textlint/*.mjs loads $module, which textlint/package.json doesn't name."; failed=1; }
done

[ "$failed" -eq 0 ] && echo "All cases passed."
exit "$failed"
