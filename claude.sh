#!/bin/bash
# The Claude Code hook, which lefthook runs as the job claude-code before
# each `gh issue` and `gh pr` command, with the input of Claude Code on
# stdin. It gives the title, body and comment of the command, which never
# go into a commit, to prose.sh with the check of the language of each
# text, english or japanese, and denies the command when a check fails. A
# text that the hook can't read before the command runs fails too, as the
# checks never pass what they didn't check.
set -uo pipefail
here="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
root="$here"
. "$here/lib/paths.sh"
input="$(cat)"
"$here/install.sh" >&2 || exit 1
eval "$(mise -C "$here" env -s bash)"

# A command that shfmt can't read holds texts that the hook can't find.
if ! texts="$(jq -r '.tool_input.command // empty' <<<"$input" | shfmt --to-json 2>/dev/null | jq -c -f "$here/lib/command-texts.jq")"; then
  jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: "The command didn'"'"'t run: the hook couldn'"'"'t read it as Bash, so it couldn'"'"'t check the texts that it would keep on GitHub. Write it as plain Bash, with each text in the command or in a file that exists before it runs."}}'
  exit 0
fi
cwd="$(jq -r '.cwd // empty' <<<"$input")"
# prose.sh reads the settings from the directory of a file up to the root,
# where lefthook runs the job, so the copies go in a directory there.
work="$(mktemp -d "$PWD/.claude-code.XXXXXX")" || exit 1
trap 'rm -rf "$work"' EXIT
files=()
whats=()
reason=""
while IFS= read -r item; do
  what="$(jq -r .what <<<"$item")"
  file="$(jq -r '.file // empty' <<<"$item")"
  # GitHub shows a title as the heading of its page, and reads a body as
  # Markdown. So the checks read a title as a heading, which needs no
  # period, as each heading rule reads it.
  path="${work##*/}/${#files[@]}.md"
  heading=""
  case "$what" in "the title"*) heading="# " ;; esac
  if [ -n "$file" ]; then
    [ "${file#/}" != "$file" ] || file="$cwd/$file"
    cp "$file" "$path" 2>/dev/null || { reason+="The hook can't read $what, as $file isn't there before the command runs. Write the text in the command, or in a file that exists before it runs."$'\n\n'; continue; }
  elif ! jq -je --arg heading "$heading" '$heading + (.text // error)' <<<"$item" >"$path" 2>/dev/null; then
    reason+="The hook can't read $what, as the command makes it when it runs, such as from a variable, the commits of --fill, or a template. Write the text in the command, or in a file that exists before it runs."$'\n\n'
    continue
  fi
  files+=("$path")
  whats+=("$what")
done < <(jq -c '.[]' <<<"$texts")

# Each text gets the check of its main language, by textlint/language.mjs,
# whichever repository the command posts it to, as the language of a
# repository needn't be that of its Issues and pull requests. The settings of
# the jobs, such as skip, are for the files of the repository. GitHub reads a
# relative link of a text from the page of the text, not from the copy that
# the hook checks, so no text gets the links check.
languages=()
if [ "${#files[@]}" -gt 0 ]; then
  # The languages come from stdout alone, one line for each text, as Node
  # writes a warning, such as of a deprecation, to stderr, which would put a
  # text out of step with its language.
  out="$(node "$here/textlint/language.mjs" "$textlint_dir/node_modules" "${files[@]}" 2>"$work/err")"
  status=$?
  mapfile -t languages <<<"$out"
  # A line too many or too few, or a word other than english or japanese,
  # would give a text the check of another language or none, so the hook
  # checks no text.
  if [ "$status" -ne 0 ] || [ "${#languages[@]}" -ne "${#files[@]}" ] || grep -vqxE 'english|japanese' <<<"$out"; then
    languages=()
    reason+="The hook couldn't find the language of the texts, so it didn't check them: textlint/language.mjs should print english or japanese for each of the ${#files[@]} texts, one a line. Node printed this. Fix: run $here/install.sh again, and if the hook still fails, report it with this message in an issue of $issues."$'\n'"  stdout:"$'\n'"$(sed 's/^/    /' <<<"$out")"$'\n'"  stderr:"$'\n'"$(sed 's/^/    /' "$work/err")"$'\n\n'
  fi
fi
# prose.sh runs with the bash on PATH, as the pre-commit jobs run it with
# runner: bash. Its shebang would pick /bin/bash, which on macOS is bash
# 3.2, with no mapfile.
for language in english japanese; do
  picked=()
  for i in "${!languages[@]}"; do [ "${languages[$i]}" != "$language" ] || picked+=("${files[$i]}"); done
  [ "${#picked[@]}" -gt 0 ] || continue
  out="$(bash "$here/prose.sh" "$language" "${picked[@]}" 2>&1)" && continue
  for i in "${!files[@]}"; do out="${out//"${files[$i]}"/"${whats[$i]}"}"; done
  reason+="$out"$'\n\n'
done
[ -z "$reason" ] || jq -n --arg reason "The command didn't run: the checks stopped the text that it would keep on GitHub. The line numbers count from the first line of each text.

$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
