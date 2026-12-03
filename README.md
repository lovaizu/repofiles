# Lovaizu repofiles

Lovaizu repofiles is a set of files that lovaizu repositories share, as dotfiles are for a home directory, so that each repository runs the same checks of its prose.

Lovaizu repofiles is for you when you keep a lovaizu repository and want its prose checked before each commit, in CI, and before Claude Code posts an Issue or a pull request. With it, you rethink for its reader each text that falls short, as the checks stop the text.

## Non-goals

- Lovaizu repofiles doesn't check a language other than English and Japanese.
- The checks don't rewrite a text. They stop it and name each finding, and the writer rewrites it.
- The checks don't check code, such as whether a script runs. They read prose and links alone, as [What the checks check](#what-the-checks-check) says.
- The Claude Code hook doesn't check a text that goes to GitHub in a way other than a `gh issue` or `gh pr` command that Claude Code runs, such as on the GitHub website or by `gh api`.

## Requirements

- Linux or macOS on an x64 or arm64 machine, as `mise.lock` pins the tools of the checks for those machines and for no other: `uname -s` shows `Linux` or `Darwin`.
- [Git](https://git-scm.com/downloads): `git --version` shows it.
- [mise](https://mise.jdx.dev/installing-mise.html): `mise --version` shows it.
- For the Claude Code hook alone, [Claude Code](https://code.claude.com/docs/en/setup) and [`gh`](https://cli.github.com), the command of GitHub, as the hook checks the texts of the `gh` commands that Claude Code runs: `claude --version` and `gh --version` show them.

## Installation

`setup.sh` puts the files into a repository. The files name the `main` branch of this repository, so the repository runs the newest checks, with no version to rewrite:

- Before a commit, lefthook fetches `main` again once an hour has passed since it last fetched it, and `lefthook install` fetches it at once.
- In CI, `lint.yml` and `daily.yml` clone `main` with Git as each run starts, and run its checks with the tools of its `mise.toml`.

The maintainers also release each change of the checks as a version: a tag of this repository, with a Release that lists what the version changes. A repository that wants the checks of one version can name it in place of `main`, as [Use a version](#use-a-version) says.

### Set up a repository

1. Clone this repository, and run `setup.sh` with the path of the repository:

   ```sh
   git clone https://github.com/lovaizu/repofiles.git
   repofiles/setup.sh ~/work/lovaizu/telldes
   ```

   `setup.sh` puts `lefthook.yml`, `.config/mise/conf.d/repofiles.toml`, `.github/workflows/lint.yml`, `.github/workflows/daily.yml`, `.claude/settings.json`, and `.claude/hooks/check-texts.sh`. It names each file as it puts the file. Then it turns on the git hooks of the repository with `lefthook install`, which mise runs at the version of `.config/mise/conf.d/repofiles.toml`, and installs on a machine that has none, such as a new sandbox. The git hooks and the Claude Code hook run lefthook the same way. Where the repository keeps `.config/mise/mise.lock` or sets `lockfile = true` for mise, `setup.sh` writes lefthook into that lock with `mise install lefthook`, and names the lock, so that `mise install` in a clone of the repository changes no file.

1. If `setup.sh` exits with status 1, it puts no file at all, and prints the cause and its fix. It exits with status 1 in these cases:

   - The repository already holds its own copy of one of these files, such as its own `lefthook.yml`. `setup.sh` never overwrites a file that it didn't put, so it names each such file. Move the settings out of each such file, the lefthook settings to `lefthook-repo.yml`. Then delete the file, and run `setup.sh` again.
   - The path isn't the root of a Git repository. Give the path of the directory that holds its `.git`.

   If mise is missing, or `mise install lefthook` or `lefthook install` fails, `setup.sh` exits with status 1 after it puts the files, and prints the cause and its fix.
1. Commit the files.
1. In each other clone of the repository, such as one on another machine, pull the commit, and run `setup.sh` with the path of that clone, which turns on its git hooks.

### See that the checks work

In the repository, commit a Markdown file with a link that leads nowhere, and the `links` check stops the commit. The first check in a clone downloads the tools of the checks, so it takes longer than the next ones:

```sh
cd ~/work/lovaizu/telldes
printf '# Demo\n\nRead [the steps](setup.md).\n' >demo.md
git add demo.md
git commit -m "Add the demo"
```

The commit stops, and the `links` check names the link:

```text
lychee on demo.md:
- Line 3, dead-link (error): setup.md: File not found. Check if file exists and path is correct
```

Then delete the file with `git rm -f demo.md`.

### See that the Claude Code hook works

In the repository, give the hook the input that Claude Code gives it before Claude Code runs a `gh issue create` command whose body breaks a rule of the English check. The hook only reads the command, so nothing goes to GitHub:

```sh
echo '{"tool_name": "Bash", "tool_input": {"command": "gh issue create --title Demo --body \"Use a tool, e.g. Vale.\""}}' |
  CLAUDE_PROJECT_DIR="$PWD" bash .claude/hooks/check-texts.sh
```

The hook denies the command, so Claude Code wouldn't run it:

```text
{
  "hookSpecificOutput": {
    "hookEventName": "PreToolUse",
    "permissionDecision": "deny",
```

The `permissionDecisionReason` that follows names the finding of the `english` check, `Google.Latin (error): Use 'for example' instead of 'e.g.'`, in the body of the command.

### Update a repository

The checks update themselves, as lefthook and CI read `main`. Run `setup.sh` again only when the files that it puts change, such as when a commit of this repository changes `files/`. Pull the clone of this repository, and run `setup.sh`:

```sh
git -C repofiles pull
repofiles/setup.sh ~/work/lovaizu/telldes
```

`setup.sh` puts only each file that differs from its own, and names it. Commit the files that it names. Then pull each other clone of the repository, and run `setup.sh` with its path there too. A git hook that an older `lefthook install` made looks for lefthook on the PATH, and with no lefthook there, it skips the checks with no error, so `setup.sh` makes the git hooks again.

### Use a version

A repository can run the checks of one version, such as while a newer version stops texts that it isn't ready to rewrite. The [Releases](https://github.com/lovaizu/repofiles/releases) list the versions and what each changes. Each version is below 1.0, so a newer version can change what the checks stop and the settings that they read.

1. In the files that `setup.sh` put, name the tag of the version in place of `main`, such as `v0.8.0`. The versions before v0.8.0 put other files, so name v0.8.0 or a later one:

   - In `lefthook.yml`, the value of `ref`
   - In `.github/workflows/lint.yml` and `.github/workflows/daily.yml`, the value of `--branch` of the `git clone` command
1. Commit the files.
1. Run `mise exec lefthook -- lefthook install` in each clone of the repository, so that lefthook fetches the version at once. Name the same version in each clone and worktree, as lefthook deletes the copy of the checks that another of them names.

A later run of `setup.sh` puts `main` again, so name the version again after it.

## What the checks check

A finding at the level warning or error stops the text, and a lower one only shows. Each check reads the Markdown files, the files that people read and the prompts, unless the repository gives it other files with `glob` in its `lefthook-repo.yml`. Of the files that it gets, each check reads only those in which its tool can tell the prose from the code. Vale reads markup, such as Markdown, and the comments of code, of YAML, and of TOML. textlint reads Markdown and plain text. lychee reads Markdown, HTML, and plain text. The checks leave out any other file, such as JSON, a shell script, or a file with no extension, as the tool would read its code as prose.

- `english` checks English by [Vale](https://vale.sh), which reads the title of the front matter as a heading too, by [`textlint/title-line.mjs`](textlint/title-line.mjs), and by [textlint](https://textlint.org), with these rules:
  - The [Google developer documentation style](https://developers.google.com/style)
  - These rules of the Vale style [`ai-tells`](https://github.com/tbhb/vale-ai-tells), which find what AI agents often write in English:
    - `OverusedVocabulary`, `OverusedVocabularyVerbs`, `AICompoundPhrases`, and `AIAdjectiveNounPairs`, which find a word or a phrase, such as `delve`, `leverage` as a verb, `rich tapestry`, or `seamless integration`
    - `AnnouncementHeadings`, `MarketingHeadings`, and `WrapUpHeadings`, which find a heading such as `What You'll Learn`, `The Power of`, or `Final Thoughts`
    - `ListIntroductions` and `StructureAnnouncements`, which find an opener such as `Here's an overview of` or `key takeaway`
    - `ConclusionMarkers`, which finds an ending such as `In conclusion`
    - `PromotionalPuffery`, `UrgencyInflation`, and `AbsoluteAssertions`, which find hype such as `in the heart of`, `more important than ever`, or `the only way to`

    Its other rules don't run, as they find much that a person writes too. They look at metaphor, the shape of a sentence, other puffery, hedges, other headings, punctuation such as a colon, an em dash, or a semicolon, and closing pleasantries. So a colon before a block and a bold label such as `**Note:**` get no finding, as both are usual in English, and the Google style asks for `Note:`
  - `no-ai-list-formatting` and `no-ai-emphasis-patterns` of [`@textlint-ja/textlint-rule-preset-ai-writing`](https://github.com/textlint-ja/textlint-rule-preset-ai-writing), by textlint, which find a list item that starts with a bold label and a colon or a dash, such as `- **Speed**: the check runs fast`, an emoji in a list item, an emoji before bold text, and bold text in a heading. They report in Japanese, so [`textlint/english-messages.mjs`](textlint/english-messages.mjs) gives each of their findings in English, and a finding whose message it doesn't know keeps its Japanese. The other rules of the preset read Japanese alone, so they don't run on English. The settings of textlint of a repository don't change these two rules, as those settings are for the rules of Japanese
- `japanese` checks Japanese by [textlint](https://textlint.org), with these rules:
  - [`textlint-rule-preset-ja-technical-writing`](https://github.com/textlint-ja/textlint-rule-preset-ja-technical-writing)
  - [`textlint-rule-preset-ja-spacing`](https://github.com/textlint-ja/textlint-rule-preset-ja-spacing), which finds a space next to a full-width character around code and a link anywhere in the body of the text, such as `` `setup.sh` を流す ``. Its other rules, such as `ja-no-space-around-slash`, run with their defaults. Its `ja-no-space-around-parentheses` is off, so that a space around a bracket gets one finding, of `ja-no-space-around-brackets`, and its copy of `ja-space-between-half-and-full-width` is off, as the checks run that rule with the options of its own item
  - `ja-no-space-around-brackets` of [`textlint/no-space-around-brackets.mjs`](textlint/no-space-around-brackets.mjs), which finds a space next to a full-width character around a bracket in any part of the text, such as a paragraph, a heading, the text of a link, a table, a quote, emphasis, strikethrough, and the alt text of an image: `（）［］「」『』【】〈〉《》“”` and the half-width `()[]`, such as `# 設定は （ファイル） に書く` and `設定は (ファイル) に書く`. A space between `“`, `”`, or a half-width bracket and a half-width character, as in `Use the (default) value [1].`, gets no finding. In the title of the front matter, it finds such a space around code and a link too, such as ``title: 先に `setup.sh` を流す``
  - [`@textlint-ja/textlint-rule-preset-ai-writing`](https://github.com/textlint-ja/textlint-rule-preset-ai-writing)
  - [`textlint-rule-preset-ai-words-ja`](https://github.com/p1ass/textlint-rule-preset-ai-words-ja), which finds a word or a phrase that AI agents often write in Japanese, such as 効く, 検査, or 土台, in each of its forms, such as 効きます
  - [`@textlint-ja/textlint-rule-no-synonyms`](https://github.com/textlint-ja/textlint-rule-no-synonyms), which finds two spellings of the same word in one text, such as サーバー and サーバ, by the [synonym dictionary of Sudachi](https://github.com/WorksApplications/SudachiDict/blob/develop/docs/synonyms.md)
  - [`textlint-rule-ja-hiragana-keishikimeishi`](https://github.com/lostandfound/textlint-rule-ja-hiragana-keishikimeishi), [`textlint-rule-ja-hiragana-hojodoushi`](https://github.com/lostandfound/textlint-rule-ja-hiragana-hojodoushi), and [`textlint-rule-ja-hiragana-fukushi`](https://github.com/lostandfound/textlint-rule-ja-hiragana-fukushi)
  - [`textlint-rule-ja-space-between-half-and-full-width`](https://github.com/textlint-ja/textlint-rule-preset-ja-spacing/tree/master/packages/textlint-rule-ja-space-between-half-and-full-width), with `space: never` and `lintStyledNode: true`, so that it reads a heading, a link, a table, emphasis, and a quote as it reads a paragraph
  - `ja-no-unneeded-comma` of [`textlint/unneeded-comma.mjs`](textlint/unneeded-comma.mjs), which finds a comma `、` right after a particle, such as `は`, `を`, or `ので`, as such a comma marks no break
  - [`textlint-rule-prh`](https://github.com/textlint-rule/textlint-rule-prh), when the repository names its dictionary
  - The filters [`textlint-filter-rule-allowlist`](https://github.com/textlint/textlint-filter-rule-allowlist) and [`textlint-filter-rule-comments`](https://github.com/textlint/textlint-filter-rule-comments)
  - The plugin of [`textlint/front-matter-title.mjs`](textlint/front-matter-title.mjs), which gives each rule the title of the front matter as a heading
- `links` finds a link that leads nowhere, by [lychee](https://lychee.cli.rs): a path to a file that the repository doesn't hold, and an anchor that no heading of the file gives. Before a commit and on a push, it reads only the links within the repository, so that a site outside the repository never stops a commit, and the result depends on the repository alone.

### Daily check of all links

Each day, the workflow Daily checks all the links of the files of `links`, as the `lychee.toml` of the repository says, with the token of the workflow, so that GitHub answers more of the requests. On a finding, the run fails, and its log lists each link with its file and line. A failed run is the report, as GitHub emails it to the user who created the workflow, last changed its `cron`, or turned it back on, when that user's [notification settings](https://docs.github.com/en/actions/concepts/workflows-and-actions/notifications-for-workflow-runs) send the failures of GitHub Actions.

### Claude Code hook

The Claude Code hook gives the title, body, and comment of each `gh issue` and `gh pr` command to the checks of the languages before the command runs, with the title as a heading, as GitHub shows it, and stops the command on a finding that stops the text.

The hook checks each text with `english` or `japanese`, by the main language of the text outside code blocks and inline code. It weighs the count of Japanese characters against the count of English words. So an English text gets `english`, and a Japanese text gets `japanese`, whichever repository the command posts it to, unless the repository names the language of the file that holds the text, as [Language of a file that the hook checks](#language-of-a-file-that-the-hook-checks) says. An English text with Japanese only in code or in a few quoted words gets `english`, and a Japanese text with English terms, such as README or `setup.sh`, gets `japanese`.

The hook passes at once a command that holds no `gh issue` or `gh pr`, as such a command posts no text. When the checks can't run, it stops the command with their error output.

## Settings of a repository

A repository keeps its own settings in files that `setup.sh` doesn't write.

### Files of each check

`lefthook-repo.yml` holds the lefthook settings of the repository: the files of each check, and the checks that it turns off. For example, to leave out the files of `vendor/` and to turn off the Japanese check:

```yaml
pre-commit:
  jobs:
    - name: english
      exclude:
        - "vendor/**"
    - name: japanese
      skip: true
```

These settings apply to the checks of the files of the repository, not to the Claude Code hook.

### Language of a file that the hook checks

The hook picks the check of each text by its language, as [Claude Code hook](#claude-code-hook) says. Where it picks the wrong check for a file that a command posts with `--body-file` or `-F`, name the language of the file by its path in `args` of the job `claude-code`, as glob=language pairs:

```yaml
claude-code:
  jobs:
    - name: claude-code
      args: docs/ja/**=japanese docs/**=english
```

A glob matches the path of the file from the root of the repository, and `*` in it matches any characters, `/` too. The first pair whose glob matches names the language, `english` or `japanese`. In YAML, quote a value that starts with `*`, such as `args: "*.ja.md=japanese"`. While `args` holds anything other than such pairs, the hook stops each command that posts a text, and names what it can't read.

### Rules of each check

A `.vale.ini` in the repository changes the rules of Vale of the `english` check for its directory and below. A `.textlintrc` changes the rules of the `japanese` check in the same way. The docs of [Vale](https://vale.sh/docs/vale-ini) and [textlint](https://textlint.org/docs/configuring) say how to write each file. A `lychee.toml` at the root of the repository changes what the `links` check checks, as the [lychee docs](https://lychee.cli.rs/guides/config/) say, such as `exclude` to leave out a link that only a reader with access can follow. The checks lay the settings of the file over their own, so write only what you change.

## Documentation

- [Issues of lovaizu/repofiles](https://github.com/lovaizu/repofiles/issues): where you ask for help when a step of this README fails for you or a check stops a text that it shouldn't stop. Report a bug there too.

## License

[MIT](LICENSE)

## Change the checks

A change that the maintainers merge to `main` reaches the checks of every repository at the next run in CI, and before a commit once lefthook fetches `main` again. So merge a change only with the tests of the workflow Tests passing. This repository checks its own texts with the files that `setup.sh` puts, as each other repository does, and the workflow Tests tests the working tree of the checks apart from that.

After a merge that changes what a repository runs, such as a rule, a tool in `mise.toml`, or a file of `files/`, release the merged commit as a version. A merge that changes only the README or the tests changes nothing that a repository runs, so it isn't a version. Tag the commit by [Semantic Versioning](https://semver.org), and create a Release with the notes that GitHub generates from the pull requests since the last version:

```sh
gh release create v0.8.1 --target "$(git rev-parse origin/main)" --generate-notes
```

After a change of a tool in `mise.toml`, run `mise lock --platform linux-x64,linux-arm64,macos-arm64,macos-x64`, so that each platform has its sha256 in `mise.lock`.
