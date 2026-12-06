#!/bin/bash
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
failed=0
# The commits of the test need an identity, which a runner of CI lacks.
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
run() {
  jq -n --arg cwd "$PWD" --arg command "$1" '{cwd: $cwd, tool_name: "Bash", tool_input: {command: $command}}' | sh -c "$hook" 2>&1
}
expect() {
  local out
  out="$(run "$1")"
  if [ -z "${2:-}" ]; then
    [ -z "$out" ] || { echo "Failed: the hook should pass $1, but it printed:"; echo "$out"; failed=1; }
  elif [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$out" 2>/dev/null)" != deny ] || ! grep -qF -- "$2" <<<"$out"; then
    echo "Failed: the hook should deny $1 with $2, but it printed:"; echo "$out"; failed=1
  fi
}

git clone -q "$here" "$dir/repofiles"
git -C "$dir/repofiles" checkout -q -B main "$(git -C "$here" rev-parse HEAD)"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$dir/repofiles.insteadOf" GIT_CONFIG_VALUE_0=https://github.com/lovaizu/repofiles
git init -q "$dir/repo"
cd "$dir/repo" || exit 1
# Claude Code gives each hook the root of the project.
export CLAUDE_PROJECT_DIR="$dir/repo"
"$dir/repofiles/setup.sh" . >/dev/null
hook="$(jq -r '.hooks.PreToolUse[0].hooks[0].command' .claude/settings.json)"
posts=(
  "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'"
  "git push && gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'"
  "echo 1 | GH_REPO=a/b gh issue comment 1 --body 'Use a tool, e.g. Vale.'"
  "url=\$(gh pr create -R a/b --title 'Add it' --body 'Use a tool, e.g. Vale.')"
  "gh -R a/b pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'"
  "'g'h \"pr\" create --title 'Add it' --body 'Use a tool, e.g. Vale.'"
  "g\$'h' issue create --title 'Add it' --body 'Use a tool, e.g. Vale.'"
)
# With no way to fetch the checks, as Git fetches main of the URL that
# setup.sh writes from a path that doesn't exist, lefthook can't run the
# job, even with main on GitHub. The copy that lefthook install of setup.sh
# fetched goes first, as lefthook would run the job from it.
rm -rf "$dir/repo/.git/info/lefthook-remotes"
# The hook still passes a command that holds
# no gh issue or gh pr, as it posts no text, even one that isn't Bash.
for command in 'R=/path/to/repofiles; $R/ci.sh 2>&1 | tail -60' 'S=/path/to/scratchpad; mkdir -p $S; git diff > $S/d1' 'gh run list' "echo 'a' )"; do
  out="$(GIT_CONFIG_KEY_0="url.$dir/none.insteadOf" run "$command")"
  status=$?
  [ "$status" -eq 0 ] && [ -z "$out" ] || { echo "Failed: the hook should pass $command at once, but it exited $status with:"; echo "$out"; failed=1; }
done
# A command that may post a text and isn't Bash stops too. Claude Code
# reads exit 2 as a denial.
for command in "${posts[@]}" "gh pr create --title 'Add it' --body 'B' )" "g\\
h pr create --title 'Add it' --body 'B'"; do
  out="$(GIT_CONFIG_KEY_0="url.$dir/none.insteadOf" run "$command")"
  status=$?
  [ "$status" -eq 2 ] && grep -qF "lefthook run claude-code failed" <<<"$out" && grep -qF "Error: hook claude-code doesn't exist in the config" <<<"$out" ||
    { echo "Failed: the hook should stop $command with exit 2 and the error output of lefthook, but it exited $status with:"; echo "$out"; failed=1; }
done
lefthook install >/dev/null

for command in "${posts[@]}"; do
  expect "$command" "Google.Latin (error)"
done

expect "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'" "Vale on the body of gh pr create:"
expect "gh issue create --title 'Add it' --body \"\$(cat <<'EOF'
この設定はすべてのファイルに適用されます。この設定はルートに置くものである。
EOF
)\"" "no-mix-dearu-desumasu (error)"
expect "gh pr edit 1 --title 'Use e.g. this'" "Vale on the title of gh pr edit:"
expect "gh issue create --title '結果を画面で見れるようにしたい' --body '結果を画面で確認できます。'" "no-dropping-the-ra (error)"
expect "gh pr edit 1 --title 'Add Title Case Support Here'" "Google.Headings (warning)"
expect "gh issue create --title '結果を画面で確認したい' --body '結果を画面で確認できます。'"
expect "gh pr create --title 'Check a title as a heading' --body 'Use a tool, such as Vale.'"
expect "gh pr create -t 'Add it' -b 'Use a tool, e.g. Vale.'" "Vale on the body of gh pr create:"
expect "gh pr create -t 'Use e.g. this' --fill" "the commits of --fill"
expect "gh pr create --title 'Add it' --body 'B' )" "couldn't read it as Bash"
printf 'Use a tool, such as Vale.\n' >notes.md
expect "gh pr create --title 'Add it' --body 'Use a tool, such as Vale.'"
expect "gh issue comment 1 -F notes.md"
expect 'today=$(date); echo "$today"'
expect 'body=$(cat notes.md); gh pr list'
expect 'gh issue comment 1 --body "$text"' "The hook can't read the body of gh issue comment, as the command makes it when it runs"
expect "gh issue comment 1 --body-file missing.md" "missing.md isn't there before the command runs"
# GitHub reads a relative link of a text from the page of the text, so the
# hook doesn't give the texts to the links check.
expect "gh pr create --title 'Add it' --body 'Read [the steps](setup.md).'"
[ -z "$(find . -maxdepth 1 -name '.claude-code.*')" ] || { echo "Failed: the hook should delete the copies of the texts."; failed=1; }

# A shim of mise, such as herdr, sets __MISE_SHIM, and the hook must still
# run lefthook by mise under it.
nolefthook=""
IFS=: read -ra parts <<<"$PATH"
for part in "${parts[@]}"; do
  [ -x "$part/lefthook" ] || nolefthook="$nolefthook${nolefthook:+:}$part"
done
if PATH="$nolefthook" command -v lefthook >/dev/null; then
  echo "Failed: the test should run the hook with no lefthook on PATH, but PATH still has one."; failed=1
else
  out="$(jq -n --arg command "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'" '{tool_name: "Bash", tool_input: {command: $command}}' | PATH="$nolefthook" __MISE_SHIM=1 sh -c "$hook" 2>&1)"
  grep -qF "Google.Latin (error)" <<<"$out" ||
    { echo "Failed: the hook should check the texts with no lefthook on PATH, but it printed:"; echo "$out"; failed=1; }
fi

# The hook runs prose.sh with the bash on PATH, as the pre-commit jobs do
# with runner: bash. /bin/bash of macOS is bash 3.2, which has no mapfile.
mkdir "$dir/bin"
printf '#!/bin/sh\necho "$*" >>"%s"\nexec "%s" "$@"\n' "$dir/bash.log" "$(command -v bash)" >"$dir/bin/bash"
chmod +x "$dir/bin/bash"
PATH="$dir/bin:$PATH" expect "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'" "Google.Latin (error)"
grep -q "prose.sh english " "$dir/bash.log" || { echo "Failed: the hook should run prose.sh with the bash on PATH, but that bash ran only:"; cat "$dir/bash.log"; failed=1; }

# Node prints a warning, such as of a deprecation, to stderr. warn.cjs logs
# each warning that Node emits, with the script that Node runs, so that
# each run shows that the Node of language.mjs printed it.
cat >"$dir/warn.cjs" <<EOF
process.on("warning", (warning) => require("fs").appendFileSync("$dir/warn.log", process.argv[1] + ": " + warning.message + "\n"));
process.emitWarning("A warning of the test");
EOF
warned() {
  grep -q "language.mjs: A warning of the test$" "$dir/warn.log" 2>/dev/null ||
    { echo "Failed: Node should print the warning of the test for language.mjs in $1, but it logged:"; cat "$dir/warn.log" 2>/dev/null; failed=1; }
  rm -f "$dir/warn.log"
}
NODE_OPTIONS="--require $dir/warn.cjs" expect "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'" "Google.Latin (error)"
warned "the denial"
NODE_OPTIONS="--require $dir/warn.cjs" expect "gh pr create --title 'Add it' --body 'Use a tool, such as Vale.'"
warned "the command that the hook passes"
out="$(NODE_OPTIONS="--require $dir/warn.cjs" run "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'")"
warned "the run whose output leaves out the warning"
! grep -qF "A warning of the test" <<<"$out" || { echo "Failed: the hook should leave out the warning of Node, but it printed:"; echo "$out"; failed=1; }

checked() {
  local other=english
  [ "$2" != english ] || other=japanese
  : >"$dir/bash.log"
  PATH="$dir/bin:$PATH" expect "$1"
  grep -q "prose.sh $2 " "$dir/bash.log" && ! grep -q "prose.sh $other " "$dir/bash.log" ||
    { echo "Failed: the hook should check $1 with the check $2 alone, but bash ran:"; cat "$dir/bash.log"; failed=1; }
}
# The code of the third case holds more Japanese characters than its prose
# holds English words, and the fourth case holds the English terms of the
# README.
checked "gh pr create --title 'Add a check' --body 'Use a tool, such as Vale.'" english
checked "gh issue create --title '結果を画面で確認したい' --body '結果を画面で確認できます。'" japanese
checked "gh issue create --title 'Check a text by its language' --body \"\$(cat <<'EOF'
The hook reads \`この設定はすべてのファイルに効きます。\` as code, and the quoted word \"設定\" as a part of the prose.

\`\`\`text
この設定はすべてのファイルに効きます。この設定はルートに置くものである。
\`\`\`
EOF
)\"" english
checked "gh issue create --title 'READMEの手順を直したい' --body 'READMEの手順でsetup.shを実行し、lefthook-repo.ymlに設定を書きます。'" japanese

# The English text of docs/ja/notes.md matches both pairs.
mkdir -p docs/ja
printf 'Use a tool, such as Vale.\n' >docs/ja/notes.md
printf '結果を画面で確認できます。\n' >docs/notes.md
printf 'Use a tool, such as Vale.\n' >notes.md
printf 'claude-code:\n  jobs:\n    - name: claude-code\n      args: docs/ja/**=japanese docs/**=english\n' >lefthook-repo.yml
checked "gh issue comment 1 -F docs/ja/notes.md" japanese
checked "gh issue comment 1 --body-file docs/notes.md" english
# A text that no glob names gets the check of its main language beside a
# text that a glob names. The body is the first text.
: >"$dir/bash.log"
PATH="$dir/bin:$PATH" expect "gh pr create --body-file docs/ja/notes.md --title 'Use e.g. this'" "Vale on the title of gh pr create:"
grep -qE "prose.sh japanese [^ ]+/0\.md$" "$dir/bash.log" && grep -qE "prose.sh english [^ ]+/1\.md$" "$dir/bash.log" ||
  { echo "Failed: the hook should check the body with japanese and the title with english, but bash ran:"; cat "$dir/bash.log"; failed=1; }
# The path of the file is from the directory that Claude Code runs the
# command in, and the glob from the root of the repository.
cd docs || exit 1
checked "gh issue comment 1 -F ja/notes.md" japanese
cd .. || exit 1
checked "gh issue comment 1 -F notes.md" english
# A file outside the repository, and a text of --body or --title, have no
# path that a glob can match.
printf 'Use a tool, such as Vale.\n' >"$dir/outside.md"
printf 'claude-code:\n  jobs:\n    - name: claude-code\n      args: "*=japanese"\n' >lefthook-repo.yml
checked "gh issue comment 1 -F docs/ja/notes.md" japanese
checked "gh issue comment 1 -F $dir/outside.md" english
checked "gh pr create --title 'Add a check' --body 'Use a tool, such as Vale.'" english
refused() {
  printf 'claude-code:\n  jobs:\n    - name: claude-code\n      args: %s\n' "$1" >lefthook-repo.yml
  : >"$dir/bash.log"
  PATH="$dir/bin:$PATH" expect "gh issue comment 1 -F notes.md" "The command didn't run: the hook can't read args of the job claude-code in lefthook-repo.yml, as $2 isn't a glob=language pair. Write each pair as the glob of the paths of the --body-file texts from the root of the repository, =, and english or japanese, such as docs/ja/**=japanese."
  ! grep -q "prose.sh " "$dir/bash.log" || { echo "Failed: the hook should check no text with the args $1, but bash ran:"; cat "$dir/bash.log"; failed=1; }
}
# The form of args before glob=language pairs named a check alone.
refused "docs/ja/**=japanese english" english
refused "=japanese" =japanese
refused "docs/fr/**=french" "docs/fr/**=french"
rm lefthook-repo.yml

# Each fault of fault.cjs leaves the rest of what Node prints as it should
# be, so that each case meets one fault alone.
cat >"$dir/fault.cjs" <<'EOF'
if (process.argv[1]?.endsWith("language.mjs")) {
  const write = process.stdout.write.bind(process.stdout);
  if (process.env.FAULT === "fail") {
    process.on("exit", () => {
      process.stderr.write("A failure of the test\n");
      process.exitCode = 3;
    });
  } else if (process.env.FAULT === "line") {
    write("english\n");
  } else if (process.env.FAULT === "word") {
    process.stdout.write = (text, ...rest) => write(String(text).replace("english", "French"), ...rest);
  }
}
EOF
faulted() {
  local out reason
  out="$(FAULT="$1" NODE_OPTIONS="--require $dir/fault.cjs" run "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'")"
  reason="$(jq -r 'select(.hookSpecificOutput.permissionDecision == "deny") | .hookSpecificOutput.permissionDecisionReason' <<<"$out" 2>/dev/null)"
  grep -qF "The hook couldn't find the language of the texts, so it didn't check them" <<<"$reason" &&
    [[ "$reason" == *"$2"* ]] && ! grep -qF "Google.Latin" <<<"$reason" ||
    { echo "Failed: when Node goes wrong by $1, the hook should check no text and deny the command with what Node printed, but it printed:"; echo "$out"; failed=1; }
}
faulted fail "    A failure of the test"
# The three lines of stdout for the two texts.
faulted line "    english
    english
    english"
faulted word "    French"

# While lefthook fetches main, the hook still prints only its JSON.
rm -rf "$(git rev-parse --git-path info/lefthook-remotes)"
expect "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'" "Google.Latin (error)"
[ -d "$(git rev-parse --git-path info/lefthook-remotes/repofiles-main)" ] || { echo "Failed: the hook should fetch main."; failed=1; }

[ "$failed" -eq 0 ] && echo "The cases of the hook passed."
exit "$failed"
