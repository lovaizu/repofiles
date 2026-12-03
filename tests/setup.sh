#!/bin/bash
# Runs setup.sh from a clone of this repository with no tag, on a new
# repository, which gets git hooks too, again with the same files and with
# changed ones, on a repository with a lefthook.yml of its own, and on one
# that keeps a lock of mise. The steps of the workflows that
# it puts run on the new repository with the checks of main. Then a clone
# and a worktree of a repository that setup.sh set up commit in turn, and
# each commit must run the whole checks of main, as lefthook in each one
# keeps one copy of them.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
failed=0
# The commits of the test need an identity, which a runner of CI lacks.
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
# Fails the test unless the command after $1 and $2 exits $1 and prints $2.
expect() {
  local code="$1" want="$2" out status
  shift 2
  out="$("$@" 2>&1)"
  status=$?
  [ "$status" -eq "$code" ] && grep -qF -- "$want" <<<"$out" ||
    { echo "Failed: $* should exit $code with $want, but it exited $status with:"; echo "$out"; failed=1; }
}

# The files that setup.sh puts name main, so this commit is main in a copy
# of this repository, with no tag, as setup.sh needs none. Git fetches the
# URL that setup.sh writes from that copy.
git clone -q "$here" "$dir/repofiles"
git -C "$dir/repofiles" checkout -q -B main "$(git -C "$here" rev-parse HEAD)"
git -C "$dir/repofiles" tag -l | xargs -r git -C "$dir/repofiles" tag -d >/dev/null
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$dir/repofiles.insteadOf" GIT_CONFIG_VALUE_0=https://github.com/lovaizu/repofiles
setup="$dir/repofiles/setup.sh"
git init -q "$dir/repo"

expect 2 "Usage: $setup <path>" "$setup"
expect 1 "isn't the root of a Git repository" "$setup" "$dir/repo/typo"
[ ! -e "$dir/repo/typo" ] || { echo "Failed: setup.sh should write nothing at a wrong path."; failed=1; }

# Each file of files/ goes in as it stands, and lefthook.yml names main.
expect 0 "put .claude/settings.json." "$setup" "$dir/repo"
for name in $(cd "$dir/repofiles/files" && find . -type f | sed 's|^\./||'); do
  cmp -s "$dir/repofiles/files/$name" "$dir/repo/$name" ||
    { echo "Failed: setup.sh should put $name as files/ holds it."; failed=1; }
done
# The git hooks run lefthook by mise, as a hook that finds no lefthook
# skips the checks with no error.
grep -qF "mise exec lefthook -- lefthook" "$dir/repo/.git/hooks/pre-commit" ||
  { echo "Failed: setup.sh should turn on git hooks that run lefthook by mise."; failed=1; }
grep -q "ref: main" "$dir/repo/lefthook.yml" ||
  { echo "Failed: the lefthook.yml that setup.sh puts should name main."; failed=1; }
# The lefthook that mise installs in the repository is the one that the
# checks pin.
[ "$(grep '^lefthook = ' "$dir/repo/.config/mise/conf.d/repofiles.toml")" = "$(grep '^lefthook = ' "$here/mise.toml")" ] ||
  { echo "Failed: .config/mise/conf.d/repofiles.toml should name the lefthook of mise.toml."; failed=1; }

# Each action that a workflow uses is pinned to a full-length commit SHA,
# as GitHub refuses a run of lovaizu otherwise.
unpinned="$(grep -hE '^ *(- )?uses:' "$dir/repo/.github/workflows/lint.yml" "$dir/repo/.github/workflows/daily.yml" | grep -vE 'uses: [^@ ]+@[0-9a-f]{40}( |$)')"
[ -z "$unpinned" ] || { echo "Failed: each action should be pinned to a full-length commit SHA, but these aren't:"; echo "$unpinned"; failed=1; }

# Fails the test unless the run: steps of the workflow $1, run in turn in
# the repository as its job runs them once mise-action has put the tools,
# clone the commit of main and pass with the output $2.
workflow() {
  local name="$1" want="$2" temp out status
  temp="$(mktemp -d "$dir/runner.XXXXXX")"
  out="$(cd "$dir/repo" && sed -n 's/^ *- run: //p' ".github/workflows/$name" | RUNNER_TEMP="$temp" NO_COLOR=1 bash -e 2>&1)"
  status=$?
  [ "$status" -eq 0 ] && grep -qF -- "$want" <<<"$out" &&
    [ "$(git -C "$temp/repofiles" rev-parse HEAD 2>/dev/null)" = "$(git -C "$dir/repofiles" rev-parse main)" ] ||
    { echo "Failed: the steps of $name should clone main and pass with $want, but they exited $status with:"; echo "$out"; failed=1; }
}
# A README, as each repository holds one, gives each check a file to read.
printf '# Tools\n' >"$dir/repo/README.md"
git -C "$dir/repo" add README.md
workflow lint.yml "english ❯"
workflow daily.yml "links ❯"

# Fails the test unless a second run of setup.sh prints nothing and changes
# nothing. The run ignores SIGPIPE, as a step of GitHub Actions does. There,
# a write to a closed pipe prints an error instead of ending the writer.
again() {
  local out
  git -C "$dir/repo" add -A
  out="$(trap '' PIPE && exec "$setup" "$dir/repo" 2>&1)"
  [ -z "$out" ] && git -C "$dir/repo" diff --quiet ||
    { echo "Failed: a second run of setup.sh should change nothing, but it printed:"; echo "$out"; echo "and git diff shows:"; git -C "$dir/repo" diff; failed=1; }
}

# A second run changes nothing.
again

# A changed file of files/ goes in, and the files of the repository stay.
printf 'pre-commit: {}\n' >"$dir/repo/lefthook-repo.yml"
printf '# A newer line.\n' >>"$dir/repofiles/files/lefthook.yml"
git -C "$dir/repofiles" commit -q -am "A newer line"
expect 0 "put lefthook.yml." "$setup" "$dir/repo"
[ "$(tail -n 1 "$dir/repo/lefthook.yml")" = "# A newer line." ] && [ "$(cat "$dir/repo/lefthook-repo.yml")" = "pre-commit: {}" ] ||
  { echo "Failed: setup.sh should update lefthook.yml and leave lefthook-repo.yml."; failed=1; }

# A second run changes nothing with a file larger than a pipe holds, which
# makes the write to a closed pipe certain.
seq 100000 >"$dir/repofiles/files/large.txt"
git -C "$dir/repofiles" add files/large.txt
git -C "$dir/repofiles" commit -q -m "A large file"
expect 0 "put large.txt." "$setup" "$dir/repo"
again

# setup.sh never overwrites a file that it didn't put, and names it.
git init -q "$dir/own"
printf 'remotes: []\n' >"$dir/own/lefthook.yml"
expect 1 "these files are the repository's own, so setup.sh put nothing: lefthook.yml." "$setup" "$dir/own"
[ "$(cat "$dir/own/lefthook.yml")" = "remotes: []" ] && [ ! -e "$dir/own/.claude" ] ||
  { echo "Failed: setup.sh should change nothing in a repository with a lefthook.yml of its own."; failed=1; }

# In a repository that keeps a lock of mise, setup.sh writes lefthook into
# the lock, so mise install, as in a clone, changes no file.
git init -q "$dir/locked"
mkdir -p "$dir/locked/.config/mise"
{ echo "[tools]"; grep '^jq = ' "$here/mise.toml"; } >"$dir/locked/.config/mise/config.toml"
(cd "$dir/locked" && mise lock --platform linux-x64,linux-arm64,macos-arm64,macos-x64 >/dev/null 2>&1) ||
  { echo "Failed: mise lock should write the lock of the repository."; failed=1; }
expect 0 "put .config/mise/mise.lock." "$setup" "$dir/locked"
git -C "$dir/locked" add -A
out="$(cd "$dir/locked" && mise install 2>&1)" && git -C "$dir/locked" diff --quiet ||
  { echo "Failed: mise install should change no file after setup.sh, but it printed:"; echo "$out"; echo "and git diff shows:"; git -C "$dir/locked" diff; failed=1; }

# A clone and its worktree commit in turn. In each turn, a commit with a
# finding of each check stops with the findings, so each check ran whole,
# and a clean commit goes in. After each turn, the one copy of the checks
# that the clone and the worktree share is still there and whole, the
# commit of main.
git init -q "$dir/clone"
"$setup" "$dir/clone" >/dev/null || { echo "Failed: setup.sh should set up the clone and fetch the checks of main."; exit 1; }
git -C "$dir/clone" add -A
out="$(git -C "$dir/clone" commit -q -m "Set up the checks" 2>&1)" || { echo "Failed: the commit of the files that setup.sh put should go in, but it printed:"; echo "$out"; exit 1; }
git -C "$dir/clone" worktree add -q -b work "$dir/worktree"
remotes="$dir/clone/.git/info/lefthook-remotes"
# Fails turn $1 in the checkout at $2 unless it runs as the comment above
# says.
turn() {
  local name="$1" tree="$2" out status
  cp "$here/tests/cases/english/fail-english.md" "$tree/en.md"
  cp "$here/tests/cases/japanese/fail-japanese.md" "$tree/ja.md"
  printf '# Links\n\nRead [the steps](moved.md).\n' >"$tree/links.md"
  git -C "$tree" add -A
  out="$(git -C "$tree" commit -q -m "Add texts with findings" 2>&1)"
  status=$?
  [ "$status" -eq 1 ] && grep -qF "Vale on en.md:" <<<"$out" && grep -qF "textlint on ja.md:" <<<"$out" && grep -qF "lychee on links.md:" <<<"$out" ||
    { echo "Failed: a commit in $name should stop with a finding of each check, but it exited $status with:"; echo "$out"; failed=1; }
  cp "$here/tests/cases/english/pass-english.md" "$tree/en.md"
  cp "$here/tests/cases/japanese/pass-japanese.md" "$tree/ja.md"
  printf '# Links\n' >"$tree/links.md"
  git -C "$tree" add -A
  out="$(git -C "$tree" commit -q -m "Add clean texts" 2>&1)" ||
    { echo "Failed: a clean commit in $name should go in, but it printed:"; echo "$out"; failed=1; }
  [ "$(ls "$remotes")" = "repofiles-main" ] && [ -z "$(git -C "$remotes/repofiles-main" status --porcelain)" ] &&
    [ "$(git -C "$remotes/repofiles-main" rev-parse HEAD 2>/dev/null)" = "$(git -C "$dir/repofiles" rev-parse main)" ] ||
    { echo "Failed: after the turn of $name, the copy of the checks should be the whole commit of main, but $remotes holds:"; ls "$remotes"; git -C "$remotes/repofiles-main" status --short 2>/dev/null; failed=1; }
  # The next turn adds the same files again.
  git -C "$tree" rm -q en.md ja.md links.md
  git -C "$tree" commit -q --no-verify -m "Remove the texts"
}
turn "the clone" "$dir/clone"
turn "the worktree" "$dir/worktree"
turn "the clone" "$dir/clone"

[ "$failed" -eq 0 ] && echo "The cases of setup.sh passed."
exit "$failed"
