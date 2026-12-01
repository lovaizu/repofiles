#!/bin/bash
# Puts the files of files/ into the repository at the path given, or updates
# them there, as the working tree of files/ holds them, tracked by Git or
# not, so the list of files and their content never disagree. The files
# name the main branch of lovaizu/repofiles, not a version, so setup.sh runs
# from a checkout of any commit, and the repository runs the newest checks.
# setup.sh replaces only a file that starts with the same first line as its
# own, so it never overwrites a file of the repository.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "$#" -ne 1 ]; then
  echo "Usage: $0 <path>" >&2
  echo "Puts the files that lovaizu repositories share into the repository at <path>, as $here/files holds them." >&2
  exit 2
fi
target="$1"
if ! root="$(cd "$target" 2>/dev/null && pwd -P)" || [ "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" != "$root" ]; then
  echo "setup.sh: $target isn't the root of a Git repository, so setup.sh put nothing. Fix: give the path of the directory that holds its .git." >&2
  exit 1
fi
# A loop, not mapfile: README runs setup.sh by its path, so the shebang
# picks /bin/bash, which on macOS is bash 3.2.
names=()
while IFS= read -r name; do
  names+=("$name")
done < <(cd "$here/files" && find . -type f | sed 's|^\./||')
blocked=()
# The first line comes from the whole text, not from cat piped to head: head
# exits after one line, and cat can then write to a closed pipe.
for name in "${names[@]}"; do
  [ -e "$target/$name" ] || continue
  text="$(cat "$here/files/$name")"
  [ "$(head -n 1 "$target/$name")" = "${text%%$'\n'*}" ] || blocked+=("$name")
done
if [ "${#blocked[@]}" -gt 0 ]; then
  echo "setup.sh: these files are the repository's own, so setup.sh put nothing: ${blocked[*]}. Fix: move their settings out, the lefthook settings to lefthook-repo.yml, delete the files, and run setup.sh again." >&2
  exit 1
fi
for name in "${names[@]}"; do
  text="$(cat "$here/files/$name")"
  [ "$(cat "$target/$name" 2>/dev/null)" != "$text" ] || continue
  mkdir -p "$(dirname "$target/$name")"
  printf '%s\n' "$text" >"$target/$name"
  echo "setup.sh: put $name."
done
