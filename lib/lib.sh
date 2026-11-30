# The checks of prose.sh. Vale and textlint check the English, with the
# rules that the README names, textlint checks the Japanese, and lychee
# checks the links. Each check adds its findings to $fails or $shows, by
# the level that the tool gives them, and a note for each file that it
# didn't check to $notes. Run install.sh first, as prose.sh does.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$root/lib/paths.sh"
# The tools of mise.toml.
eval "$(mise -C "$root" env -s bash)"
fails=""
shows=""
notes=()
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Vale looks for a style in one directory beside the StylesPath of its
# settings, VALE_STYLES_PATH, so this directory links there the Google style
# and ai-tells, which mise installs apart.
mkdir "$work/styles"
ln -s "$(mise -C "$root" where http:vale-google)/Google" "$work/styles/Google"
ln -s "$(mise -C "$root" where http:vale-ai-tells)/styles/ai-tells" "$work/styles/ai-tells"
export VALE_STYLES_PATH="$work/styles"

# Vale reads vale/.vale.ini as its user-level file, through
# XDG_CONFIG_HOME, and lays the settings of the repository over it. The
# copy names the StylesPath of this repository, as Vale reads a relative
# path from the directory of the file. A file with no settings of the
# repository gets an empty file.
mkdir -p "$work/vale-home/vale"
{
  echo "StylesPath = $root/vale/styles"
  grep -v '^StylesPath' "$root/vale/.vale.ini"
} >"$work/vale-home/vale/.vale.ini"
: >"$work/vale-empty.ini"

# Adds a note that tool $1 didn't check the files after $2, for reason $2,
# with all that the tool printed, in $work/out and $work/err. The checks
# can't tell where the cause is, so the note gives both fixes.
fail_run() {
  local tool="$1" reason="$2" files
  shift 2
  files="$(printf '%s, ' "$@")"
  notes+=("$tool didn't check ${files%, }: $reason. Fix: if the output names a file of the repository, correct it. Otherwise, run $root/install.sh again, and if the check still fails, report it with this message in an issue of $issues."$'\n'"  stdout:"$'\n'"$(sed 's/^/    /' "$work/out")"$'\n'"  stderr:"$'\n'"$(sed 's/^/    /' "$work/err")")
}

# Succeeds where file $1 holds text for the tools. A file that isn't
# there, such as one that the commit deletes, and a file with a NUL byte,
# such as an image, hold none. The tools read UTF-8 alone, and read other
# bytes as text that the file doesn't hold, so another file fails.
is_text() {
  [ -f "$1" ] || return 1
  : >"$work/out"
  tr -d '\000' <"$1" 2>"$work/err" | cmp -s - "$1" 2>>"$work/err"
  case $? in
    0) ;;
    1) return 1 ;;
    *) fail_run "The checks" "they couldn't read it" "$1"; return 1 ;;
  esac
  iconv -f UTF-8 -t UTF-8 "$1" >/dev/null 2>&1 && return
  notes+=("The checks didn't check $1: it isn't text in UTF-8, the only encoding that they read. Fix: write it in UTF-8, or leave it out of the job, with exclude in lefthook-repo.yml.")
  return 1
}

# Adds the findings of report $2 of tool $1, {files: [{file, findings:
# [{line, check, level, message}]}]}. A finding at the level warning or
# error goes to $fails, and one at a lower level, suggestion in Vale and
# info in textlint, to $shows. Fails where jq can't read the report.
add_findings() {
  local stops part
  for stops in true false; do
    part="$(jq -er --arg tool "$1" --argjson stops "$stops" '[.files[]
      | (.findings | map(select((.level == "warning" or .level == "error") == $stops))) as $found
      | select($found | length > 0)
      | "\($tool) on \(.file):\n" + ($found | map("- Line \(.line), \(.check) (\(.level)): \(.message | sub("\\s+$"; "") | gsub("\n"; "\n  "))") | join("\n"))]
      | join("\n\n")' <<<"$2" 2>"$work/err")" || return 1
    [ -n "$part" ] || continue
    if [ "$stops" = true ]; then fails+="$part"$'\n\n'; else shows+="$part"$'\n\n'; fi
  done
}

# Prints the settings of Vale for file $1: the nearest .vale.ini, _vale.ini
# or vale.ini from its directory up to the root of the repository, the
# current directory, or the empty file.
vale_config() {
  local dir="$PWD/$1" name
  while [[ "$dir" == "$PWD"/* ]]; do
    dir="${dir%/*}"
    for name in .vale.ini _vale.ini vale.ini; do
      [ ! -f "$dir/$name" ] || { echo "$dir/$name"; return; }
    done
  done
  echo "$work/vale-empty.ini"
}

# The files whose prose Vale reads apart from their code, by the extension:
# the markup, code and plain text of FormatByExtension in
# internal/core/format.go of Vale, and YAML and TOML, whose comments the
# Views of vale/.vale.ini read. Vale reads any other file, such as JSON, a
# shell script, or a file with no extension, as one block of text, its code
# too, so the English check leaves it out.
vale_reads='\.(md|mdown|markdown|markdn|[Rr]md|mdx|myst|qmd|adoc|asciidoc|asc|rst|rest|typ|html|htm|shtml|xhtml|xml|xsd|dita|org|qdoc|qdocinc|ipynb|txt|py|py3|pyw|rpy|cpy|clj|cljs|cljc|cljd|cpp|cc|c|cp|cxx|c\+\+|h|hpp|h\+\+|css|cs|csx|ex|exs|go|hs|java|bsh|jl|kt|kts|js|jsx|mjs|cjs|lua|php|pl|pm|pod|proto|ps1|psm1|psd1|qml|rb|gemspec|rs|r|R|sass|scss|less|scala|sbt|swift|ts|tsx|mts|cts|yml|yaml|toml)$'

# Runs Vale on each file given that it reads, one at a time, with its
# settings, by --config: without it, Vale would read VALE_CONFIG_PATH or
# the .vale.ini of the home directory in place of the settings of the
# repository. Vale runs in the directory of its settings, where it reads a
# relative path of them from.
# Vale reads the title of the front matter as plain text, so no heading rule
# reads it. For a Markdown file whose title textlint/title-line.mjs finds,
# Vale reads the title again, as a heading at its line, from stdin with the
# path of the file, so that the same settings apply. That run's findings
# take the place of those of the first run on that line.
# Then textlint checks the same files, with the settings of English.
check_english() {
  local file config status title line texts=()
  for file in "$@"; do
    [[ "$file" =~ $vale_reads ]] || continue
    is_text "$file" || continue
    texts+=("$file")
    config="$(vale_config "$file")"
    (path="$PWD/$file" && cd "${config%/*}" && XDG_CONFIG_HOME="$work/vale-home" vale --config="$config" --no-exit --output=JSON "$path") >"$work/out" 2>"$work/err"
    status=$?
    [ "$status" -eq 0 ] || { fail_run Vale "Vale exited $status" "$file"; continue; }
    mv "$work/out" "$work/vale.json"
    echo '{}' >"$work/vale-title.json"
    title=""
    line=0
    if [[ "$file" =~ \.(md|mdown|markdown|markdn)$ ]]; then
      : >"$work/out"
      title="$(node "$root/textlint/title-line.mjs" "$textlint_dir/node_modules" "$file" 2>"$work/err")" ||
        { fail_run Vale "Node couldn't find the title of the front matter" "$file"; continue; }
    fi
    if [ -n "$title" ]; then
      jq -j '[range(.line - 1) | "\n"] + ["# \(.value)\n"] | add' <<<"$title" |
        (path="$PWD/$file" && cd "${config%/*}" && XDG_CONFIG_HOME="$work/vale-home" vale --config="$config" --no-exit --output=JSON --path="$path") >"$work/out" 2>"$work/err"
      status=$?
      [ "$status" -eq 0 ] || { fail_run Vale "Vale exited $status on the title of the front matter" "$file"; continue; }
      mv "$work/out" "$work/vale-title.json"
      line="$(jq .line <<<"$title")"
    fi
    : >"$work/out"
    if ! add_findings Vale "$(jq -s --arg file "$file" --argjson line "$line" '{files: [{file: $file,
        findings: ([.[0][][] | select(.Line != $line)] + [.[1][][]] | sort_by(.Line) | map({line: .Line, check: .Check, level: .Severity, message: .Message}))}]}' \
        "$work/vale.json" "$work/vale-title.json" 2>"$work/err")"; then
      fail_run Vale "jq couldn't read its report" "$file"
    fi
  done
  run_textlint english ${texts[@]+"${texts[@]}"}
}

# Runs textlint once on all the files given, with the settings of
# language $1, english or japanese, by textlint/check.mjs, which says how
# it checks each file and writes its report to $work/textlint.json. Each
# file has passed is_text.
run_textlint() {
  local language="$1" status
  shift
  [ "$#" -gt 0 ] || return 0
  node "$root/textlint/check.mjs" "$textlint_dir/node_modules" "$work" "$language" "$@" >"$work/out" 2>"$work/err"
  status=$?
  if [ "$status" -ne 0 ]; then
    fail_run textlint "Node exited $status" "$@"
  elif ! add_findings textlint "$(cat "$work/textlint.json")"; then
    fail_run textlint "jq couldn't read its report" "$@"
  fi
}

# Runs textlint with the settings of Japanese on each file given that
# holds text.
check_japanese() {
  local file texts=()
  for file in "$@"; do is_text "$file" && texts+=("$file"); done
  run_textlint japanese ${texts[@]+"${texts[@]}"}
}

# The files whose links lychee reads apart from their code: Markdown, HTML
# and plain text. lychee reads any other file as plain text, so it would
# take a URL in its code for a link.
lychee_reads='\.(md|markdown|html|htm|txt)$'

# Runs lychee once on each file given that it reads, with the settings of
# lychee/lychee.toml, and the lychee.toml of the repository over them.
# lychee reads an absolute path, such as /docs/setup.md, from the root of
# the repository. It exits 2 where it found a link that leads nowhere, and
# a link that timed out leads nowhere too, for the reader.
# It checks only the links within the repository, for the reason that the
# README gives, and --offline wins over the lychee.toml of the repository.
# Where daily.sh sets REPOFILES_LINKS_DAILY, it leaves out --offline, so
# it checks all the links, as the lychee.toml of the repository says.
check_links() {
  local file texts=() options=(--config "$root/lychee/lychee.toml") status
  for file in "$@"; do
    [[ "$file" =~ $lychee_reads ]] || continue
    is_text "$file" && texts+=("$file")
  done
  [ "${#texts[@]}" -gt 0 ] || return 0
  [ ! -f lychee.toml ] || options+=(--config lychee.toml)
  [ -n "${REPOFILES_LINKS_DAILY:-}" ] || options+=(--offline)
  lychee "${options[@]}" --root-dir "$PWD" --no-progress --format json --output "$work/lychee.json" -- "${texts[@]}" >"$work/out" 2>"$work/err"
  status=$?
  if [ "$status" -ne 0 ] && [ "$status" -ne 2 ]; then
    fail_run lychee "lychee exited $status" "${texts[@]}"
  elif ! add_findings lychee "$(jq --arg dir "file://$PWD/" '{files: [(.error_map, .timeout_map) // {} | to_entries[]
      | {file: .key, findings: [.value[] | {line: (.span.line // 1), check: "dead-link", level: "error",
          message: "\(.url | ltrimstr($dir)): \(.status.text)"}]}]}' "$work/lychee.json" 2>"$work/err")"; then
    fail_run lychee "jq couldn't read its report" "${texts[@]}"
  fi
}
