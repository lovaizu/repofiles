#!/bin/bash
# Runs the Claude Code hook, by the command of the .claude/settings.json that
# setup.sh puts, in a repository that setup.sh sets up from a clone of this
# repository whose main is this commit.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
failed=0
# The commits of the test need an identity, which a runner of CI lacks.
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
# Runs the hook on the Bash command $1, as Claude Code does, and prints what
# it printed.
run() {
  jq -n --arg cwd "$PWD" --arg command "$1" '{cwd: $cwd, tool_name: "Bash", tool_input: {command: $command}}' | sh -c "$hook" 2>&1
}
# Runs the hook on the Bash command $1, as Claude Code does, and fails the
# test unless it denies the command with text $2, or, with no $2, prints
# nothing.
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
# Each form of a command that posts a text, which the checks read as they
# read the plain one.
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
rm -rf "$dir/repo/.git/info/lefthook-remotes" The hook still passes a command that holds
# no gh issue or gh pr, as it posts no text, even one that isn't Bash.
for command in 'R=/path/to/repofiles; $R/ci.sh 2>&1 | tail -60' 'S=/path/to/scratchpad; mkdir -p $S; git diff > $S/d1' 'gh run list' "echo 'a' )"; do
  out="$(GIT_CONFIG_KEY_0="url.$dir/none.insteadOf" run "$command")"
  status=$?
  [ "$status" -eq 0 ] && [ -z "$out" ] || { echo "Failed: the hook should pass $command at once, but it exited $status with:"; echo "$out"; failed=1; }
done
# It stops each command that posts a text, and one that may and isn't Bash,
# with exit 2, which Claude Code reads as a denial, and with the error
# output of lefthook.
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
# The checks read a title as a heading: it gets the findings of a heading,
# and needs no period.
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
# A command that only sets a variable holds no text to check, and the hook
# passes it, gh or not.
expect 'today=$(date); echo "$today"'
expect 'body=$(cat notes.md); gh pr list'
expect 'gh issue comment 1 --body "$text"' "The hook can't read the body of gh issue comment, as the command makes it when it runs"
expect "gh issue comment 1 --body-file missing.md" "missing.md isn't there before the command runs"
# GitHub reads a relative link of a text from the page of the text, so the
# hook doesn't give the texts to the links check.
expect "gh pr create --title 'Add it' --body 'Read [the steps](setup.md).'"
[ -z "$(find . -maxdepth 1 -name '.claude-code.*')" ] || { echo "Failed: the hook should delete the copies of the texts."; failed=1; }

# A machine with no lefthook on PATH, such as a new sandbox, still checks
# the texts, as the hook runs the lefthook of .config/mise/conf.d/ by mise,
# even under a shim of mise, such as herdr, which sets __MISE_SHIM.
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

# A warning that Node prints, such as of a deprecation, goes to stderr, and
# the hook still checks each text with the check of its language. The
# warning never shows, in a denial or in a command that the hook passes.
# warn.cjs logs each warning that Node emits, with the script that Node
# runs, so that each run shows that the Node of language.mjs printed it.
cat >"$dir/warn.cjs" <<EOF
process.on("warning", (warning) => require("fs").appendFileSync("$dir/warn.log", process.argv[1] + ": " + warning.message + "\n"));
process.emitWarning("A warning of the test");
EOF
# Fails the test unless the run before printed the warning from language.mjs.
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

# Runs the hook on the Bash command $1, with the bash on PATH that logs each
# run of prose.sh, and fails the test unless the hook passes the command
# and checks its texts with the check $2 alone, english or japanese.
checked() {
  local other=english
  [ "$2" != english ] || other=japanese
  : >"$dir/bash.log"
  PATH="$dir/bin:$PATH" expect "$1"
  grep -q "prose.sh $2 " "$dir/bash.log" && ! grep -q "prose.sh $other " "$dir/bash.log" ||
    { echo "Failed: the hook should check $1 with the check $2 alone, but bash ran:"; cat "$dir/bash.log"; failed=1; }
}
# Each text gets the check of its main language: outside code, the count of
# Japanese characters against the count of English words. The code of the
# third case holds more Japanese characters than its prose holds English
# words, and the fourth case holds the English terms of the README.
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

# A repository names glob=language pairs in args of the job claude-code in
# its lefthook-repo.yml. A --body-file text whose path from the root of the
# repository matches a glob gets the check of the first pair that matches,
# though its main language is the other one. The English text of
# docs/ja/notes.md matches both pairs.
mkdir -p docs/ja
printf 'Use a tool, such as Vale.\n' >docs/ja/notes.md
printf '結果を画面で確認できます。\n' >docs/notes.md
printf 'Use a tool, such as Vale.\n' >notes.md
printf 'claude-code:\n  jobs:\n    - name: claude-code\n      args: docs/ja/**=japanese docs/**=english\n' >lefthook-repo.yml
checked "gh issue comment 1 -F docs/ja/notes.md" japanese
checked "gh issue comment 1 --body-file docs/notes.md" english
# A text that no glob names gets the check of its main language beside a
# text that a glob names: the body, the first text, gets japanese, and the
# English title gets english, which finds e.g.
: >"$dir/bash.log"
PATH="$dir/bin:$PATH" expect "gh pr create --body-file docs/ja/notes.md --title 'Use e.g. this'" "Vale on the title of gh pr create:"
grep -qE "prose.sh japanese [^ ]+/0\.md$" "$dir/bash.log" && grep -qE "prose.sh english [^ ]+/1\.md$" "$dir/bash.log" ||
  { echo "Failed: the hook should check the body with japanese and the title with english, but bash ran:"; cat "$dir/bash.log"; failed=1; }
# The path of the file is from the directory that Claude Code runs the
# command in, and the glob from the root of the repository.
cd docs || exit 1
checked "gh issue comment 1 -F ja/notes.md" japanese
cd .. || exit 1
# A text whose path matches no glob gets the check of its main language.
checked "gh issue comment 1 -F notes.md" english
# Each glob reads the paths within the repository alone, with * that
# matches / too, and a text of --body or --title has no path.
printf 'Use a tool, such as Vale.\n' >"$dir/outside.md"
printf 'claude-code:\n  jobs:\n    - name: claude-code\n      args: "*=japanese"\n' >lefthook-repo.yml
checked "gh issue comment 1 -F docs/ja/notes.md" japanese
checked "gh issue comment 1 -F $dir/outside.md" english
checked "gh pr create --title 'Add a check' --body 'Use a tool, such as Vale.'" english
# Runs the hook with the args $1 of the job claude-code, and fails the test
# unless the hook checks no text and denies the command, naming the pair $2
# that it can't read.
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

# Where Node can't give the language of each text, the hook checks no text
# and denies the command with what Node printed: when it fails, when it
# prints a line too many, and when it prints a word other than english or
# japanese. Each fault leaves the rest of what Node prints as it should be,
# so that each case meets one fault alone.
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
# Runs the hook with Node gone wrong by the fault $1 of fault.cjs, and fails
# the test unless the hook checks no text and denies the command with the
# lines $2 of what Node printed.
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

# With no copy of the checks, lefthook fetches main first, and the hook
# still prints only its JSON.
rm -rf "$(git rev-parse --git-path info/lefthook-remotes)"
expect "gh pr create --title 'Add it' --body 'Use a tool, e.g. Vale.'" "Google.Latin (error)"
[ -d "$(git rev-parse --git-path info/lefthook-remotes/repofiles-main)" ] || { echo "Failed: the hook should fetch main."; failed=1; }

[ "$failed" -eq 0 ] && echo "The cases of the hook passed."
exit "$failed"
