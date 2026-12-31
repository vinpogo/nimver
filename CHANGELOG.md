# Changelog

## [5.8.0] - 2026-12-31

### bump
- `nimver bump --json` prints the releases it cut as JSON on stdout, and everything else on stderr, so scripts and CI can read the version, tag and changelog entry without scraping.
- `nimver bump --dry-run` warns when a tag it would create already exists, which the real run refuses.

### action
- `vinpogo/nimver/setup` installs nimver on a GitHub Actions runner, and `vinpogo/nimver/bump` cuts the release, pushes it and creates the GitHub release.

### Commits
- chore: remove the .agents/prepare checkout script
- feat(bump): add --json for scripts
- feat(action): add setup and bump GitHub Actions
- ci(release): move the major tag the actions are pinned by
- ci: provide unzip on Windows runners for setup-nim-action
- fix(bump): warn on a dry run when the tag is already taken

## [5.7.2] - 2026-12-15

### nix
- Installing nimver through the Nix flake no longer runs its test suites, so the build takes seconds instead of minutes.

### Commits
- perf(nix): skip the test suites when building the package

## [5.7.1] - 2026-12-07

### bump
- `bump` refuses while a merge, rebase, cherry-pick or revert is in progress, while anything is staged, or while a manifest or changelog it writes has uncommitted edits. `--dry-run` warns about the same.

### Commits
- fix(git): run git without a shell, keeping stderr out of what is parsed
- fix(history): read paths git would quote as they are
- perf(history): read each commit's setup once per run
- fix(hooks): accept merge commits whatever their message
- fix(bump): refuse a release commit that would take along more than the release
- docs(todo): add machine-readable output
- docs(todo): add revert pairing
- docs(todo): add lockfile versions
- docs(todo): add shallow-clone detection
- docs(todo): add changelog links
- fix(history): keep filenames out of how commits are split apart

## [5.7.0] - 2026-12-03

- `nimver status` shows each package's version, track and what the next bump would cut; `nimver list` is deprecated in its favour.
- `nimver releases [<package>]` lists the versions released in the current branch's history, newest first; `--verbose` includes prereleases.

### history
- Commits on a branch merged after a release are no longer dropped from the next bump and its changelog.

### Commits
- fix(history): count unreleased commits by ancestry, not by date
- fix(history): warn about an unknown commit type once, for the packages it touched
- feat: add status command, deprecate list
- feat: add releases command
- chore: unpin nim bc of weird error

## [5.6.0] - 2026-11-27

### Commits
- feat: add list command

## [5.5.1] - 2026-11-27

### Commits
- fix(zon): skip trivia when parsing field names after dots

## [5.5.0] - 2026-11-26

- auto-detected manifest files in repository root now include tree-sitter.json, Cargo.toml, extension.toml, package.json and *.nimble files.
- nimver now versions `build.zig.zon` files.

### Commits
- feat: auto-detect tree-sitter.json, Cargo.toml and extension.toml
- feat: add support for zig build.zig.zon manifests

## [5.4.0] - 2026-11-24

- A package with multiple manifest files can version all of them at once by listing all files under [package.<package-name>.manifest] = "path-to-file-1, path-to-file-2".

### Commits
- docs: update README
- build: add flake packaging
- feat: support multiple manifests per package

## [5.3.1] - 2026-10-22

### Commits
- ref(npm): ship prebuilt native binaries
- fix: preserve legacy hook entry point
- fix(manifests): release manifests linked to files
- ci(release): smoke test npm packages on all platforms
- fix: stage linked release files safely
- ci: test npm packages across platforms on main
- ref: remove support for symlinked manifests
- ci: smoke test npm packages on build runners
- ref: add declarative command parsing
- fix(ci): fix npm publish job
- ref(config): change commit types

## [5.3.1-beta.6] - 2026-10-22

### Commits
- fix(ci): fix npm publish job

## [5.3.1-beta.5] - 2026-10-22

### Commits
- ci: smoke test npm packages on build runners
- ref: add declarative command parsing

## [5.3.1-beta.4] - 2026-10-21

### Commits
- ref: remove support for symlinked manifests

## [5.3.1-beta.3] - 2026-10-21

### Commits
- fix(manifests): release manifests linked to files
- ci(release): smoke test npm packages on all platforms
- fix: stage linked release files safely
- ci: test npm packages across platforms on main

## [5.3.1-beta.2] - 2026-10-21

### Commits
- fix: preserve legacy hook entry point

## [5.3.1-beta.1] - 2026-10-21

### Commits
- ref(npm): ship prebuilt native binaries

## [5.3.0] - 2026-10-21

- A new `nimver changelog [<package>] <version>` command prints the changelog entry `bump` wrote for a released version, ready to use as release notes.

### Commits
- feat: add changelog command
- ci: generate release notes from the shipped binary
- conf: add new commit types
- ref: rewrite everything to use results and defer executrion to top-level

## [5.2.0] - 2026-10-19

- Release tags are now annotated, so `git push --follow-tags` pushes them along with the release commit.

### Commits
- feat: create annotated release tags

## [5.1.2] - 2026-10-12

### Commits
- fix: skip merged-in history whose tree holds no project manifest
- chore: add more tags to npm package

## [5.1.1] - 2026-09-24

### Commits
- fix(ci): fetch full history in tests workflow
- chore(ci): update release runner versions

## [5.1.0] - 2026-09-24

- Setting up nimver now requires a git tag to detect commit ranges. This also includes setup for new packages in an independently versioned monorepo.
- Transitioning from 0.x to 1.0.0 is now a dedicated decision using a `--stable` flag. This works for a plain `bump` and via tracks. See README to learn more.

### tracks
- Nimver now supports release tracks via the `nimver track` command and it's sub command. Refer to the README to learn more.

### Commits
- chore(ci): link changelog in releases
- feat(tracks): support prerelease release tracks
- fix: require a baseline release tag before bumping
- feat: support stable releases below 1.0.0

## [5.0.0] - 2026-09-18

### Breaking Changes
- a package name containing a space or a backslash was accepted before and is now refused when the config is read. Such a name only ever worked in a `fixed` workspace or as a lone package, where it never reached a tag; rename the package and re-tag its last release under the new name.
- a configuration with an unknown section or setting, a setting written before any section, or a line that does not parse is now refused instead of quietly ignored. A `[package.<name>]` section with no settings at all is likewise an error - a package missing its manifest - rather than a package silently dropped.

### Commits
- build(ci): drop macos amd64 release target
- feat(config): accept scoped package names
- fix(config)!: reject package names a release cannot use
- fix(config)!: check a configuration before reading meaning into it
- fix(config): keep the checker working on the Node bundle

## [4.1.0] - 2026-09-04

- UPPERCASE, /, -, _ and numbers characters are now supported for commit types, scopes can additionally contain . and , .
- Allow mapping a commit type to unknown commit types. A new config entry `[commits.unknownType] = reject | ignore | none | minor | major | patch` controls the behavior.
- All `Release-Note` footers will now be used for the changelog entry of a commit if present.

### changelog-entry
- The changelog entry now puts `Release-Note` footers in it's own section. Commit subjects are now not grouped by type anymore, but the plain commit header is added to a new Commits section. This should make the CHANGELOG more readable and valuable for consumers to read.

### Commits
- feat: allow more characters in commitparser
- feat: allow unknown types if wanted
- feat: allow `Release-Note` footer to override the changelog entry
- refactor(commitparser): unify footer handling
- refactor(changelog-entry): restructure changelog entry

## [4.0.0] - 2026-09-04

### Breaking Changes
- use commits as source of truth instead of change files
- remove --no-commit and --no-tag options from `bump` command

### Fixes
- ignore wip commits
- introducing packages correctly bounds the history for all packages
- removing packages correctly bounds the history for the remaining package
- empty strategy incorrectly parsed as value error

### Refactoring
- humanize the implementation
- humanize parseCommitMessage
- exract bump command
- make entrypoint more readable
- cleanup gitutils
- cleanup checkCommitMsg
- cleanup config.nim
- make checkCommitMsg more readable
- config.nim once again
- split logic out from bump.nim
- separate the history range from what a walk makes of it

### Chores
- fix mise.toml
- remove leftovers from --no-commit and --no-tag removal
- remove useless comments
- hopefully make zed setup more stable
- add lock file
- trim AGENTS.md
- now really better editor setup
- drop mise
- remove last traces of mise
- pin actions

### Tests
- add tests for package addition/removal
- add more test coverage
- fix tests

### Features
- add test job
- add npm package

## [3.0.0] - 2026-08-21

### Breaking Changes
- remove ability to attribute shared changes to a package via config

### Documentation
- de-slop README

## [2.2.0] - 2026-08-21

### Documentation
- curate readme a bit
- add note abou quoting config values

### Features
- allow `bump` to bump all independent packages at once

### Fixes
- independently bumped packages with sibling manifests share the same changelog

## [2.1.0] - 2026-08-20

### Features
- add manifest adapters
- add fixed workspace versioning
- add independent workspace versioning
- version sibling manifests together

### Tests
- split the end-to-end suite into focused files

### Chores
- add .agents/prepare checkout script

### Fixes
- resolve Git directory paths through git rev-parse
- only replace git hooks that carry a generated-by marker
- re-record change notes after a rebase

### Documentation
- record how breaking changes are assessed

### Refactoring
- tag releases by package only when several exist

## [2.0.0] - 2026-08-12

### Breaking Changes
- rename tool to nimver

## [1.2.0] - 2026-08-12

### Fixes
- print only the version number

### Features
- commit and tag by default on bump

## [1.1.0] - 2026-08-12

### Features
- add version command

## [1.0.0] - 2026-08-12

### Breaking Changes
- declare v1.0.0

### Chores
- add MIT license

## [0.3.0] - 2026-08-11

### Documentation
- add readme

### Features
- skip release commits via ignore bump level

### Fixes
- dedupe change notes across commit amends

### Tests
- add end-to-end test suite

### Refactoring
- dedupe change notes via commit diff, not parent hash

## [0.2.1] - 2026-08-11

### Fixes
- correct commit-msg tree-snapshot timing bug

## [0.2.0] - 2026-08-11

### Features
- implement conventional commit versioning
