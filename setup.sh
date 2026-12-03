#!/bin/bash
# Puts the files of files/ into the repository at the path given, or updates
# them there, as the commit that this clone has checked out holds them. Both
# the list of files and their content come from that commit, so the two
# never disagree, and no stray file of the working tree, such as a .DS_Store
# of macOS or an edit not committed, goes into the repository. The files
# name the main branch of lovaizu/repofiles, not a version, so setup.sh runs
# from a checkout of any commit, and the repository runs the newest checks.
# setup.sh replaces only a file that starts with the same first line as its
# own, so it never overwrites a file of the repository.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <path>" >&2
  echo "Puts the files that lovaizu repositories share into the repository at <path>, as the commit that $here has checked out holds them." >&2
  exit 2
fi
target="$1"
if ! root="$(cd "$target" 2>/dev/null && pwd -P)" || [ "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" != "$root" ]; then
  echo "setup.sh: $target isn't the root of a Git repository, so setup.sh put nothing. Fix: give the path of the directory that holds its .git." >&2
  exit 1
fi
commit="$(git -C "$here" rev-parse HEAD)"

# Prints file $1 of files/ as the commit holds it.
render() {
  git -C "$here" show "$commit:files/$1"
}

# A loop, not mapfile: README runs setup.sh by its path, so the shebang
# picks /bin/bash, which on macOS is bash 3.2.
names=()
while IFS= read -r name; do
  names+=("$name")
done < <(git -C "$here" ls-tree -r --name-only "$commit" -- files/ | sed 's|^files/||')
blocked=()
# The first line comes from the whole text, not from render piped to head:
# head exits after one line, and git can then write to a closed pipe.
for name in "${names[@]}"; do
  [ -e "$target/$name" ] || continue
  text="$(render "$name")"
  [ "$(head -n 1 "$target/$name")" = "${text%%$'\n'*}" ] || blocked+=("$name")
done
if [ "${#blocked[@]}" -gt 0 ]; then
  echo "setup.sh: these files are the repository's own, so setup.sh put nothing: ${blocked[*]}. Fix: move their settings out, the lefthook settings to lefthook-repo.yml, delete the files, and run setup.sh again." >&2
  exit 1
fi
for name in "${names[@]}"; do
  text="$(render "$name")"
  [ "$(cat "$target/$name" 2>/dev/null)" != "$text" ] || continue
  mkdir -p "$(dirname "$target/$name")"
  printf '%s\n' "$text" >"$target/$name"
  echo "setup.sh: put $name."
done

# A clone whose git hooks an older lefthook install made skips the checks
# with no error once lefthook is gone from the PATH, so each run makes the
# hooks again, and a run in each clone is all that an update needs. lefthook
# prints its own lines only when it fails, so that a run that changes
# nothing prints nothing.
if ! command -v mise >/dev/null; then
  echo "setup.sh: mise isn't installed, so setup.sh put the files but turned on no git hooks. Fix: install mise as https://mise.jdx.dev/installing-mise.html says, then run setup.sh again." >&2
  exit 1
fi
# mise install writes the lefthook of .config/mise/conf.d/repofiles.toml
# into .config/mise/mise.lock, if the repository keeps that lock or sets
# lockfile = true, so setup.sh runs it here, and the repository commits the
# lock with the files. Then mise install in a clone changes no file. mise
# exec, which runs lefthook below, doesn't write the lock.
lock="$root/.config/mise/mise.lock"
before="$(cat "$lock" 2>/dev/null || true)"
if ! out="$(cd "$root" && mise install lefthook 2>&1)"; then
  printf '%s\n' "$out" >&2
  echo "setup.sh: mise install lefthook failed with the output above, so setup.sh put the files but turned on no git hooks. Fix: remove the cause that it names, then run setup.sh again." >&2
  exit 1
fi
[ "$(cat "$lock" 2>/dev/null || true)" = "$before" ] || echo "setup.sh: put .config/mise/mise.lock."
if ! out="$(cd "$root" && mise exec lefthook -- lefthook install 2>&1)"; then
  printf '%s\n' "$out" >&2
  echo "setup.sh: lefthook install failed with the output above, so setup.sh put the files but turned on no git hooks. Fix: remove the cause that it names, then run setup.sh again." >&2
  exit 1
fi
