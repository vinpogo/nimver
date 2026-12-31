---
description: How commit types map to bump levels, the default mapping, unknown types, Release-Note footers, and which commits a release leaves out, such as merge, fixup and revert commits.
---

# Commit types

Every commit type maps to a bump level in `.nimver/config.ini`:

```ini
[types]
foo = major # bumps a major version e.g. 1.1.0 -> 2.0.0
bar = minor # bumps a minor version e.g. 0.1.1 -> 0.2.0
baz = patch # bumps a patch version e.g. 0.1.0 -> 0.1.1
qux = none # shows in changelog but doesn't bump version
quux = ignore # won't show up in changelog
```

A breaking change will always be treated as a major bump, whatever its type is mapped to.

Add your own types and adjust the bump levels as needed. Any commit type not listed is rejected by the `commit-msg` hook, unless you [allow unknown types](#allowing-unknown-types).

## The defaults

`nimver init` writes these:

```ini
[types]
feat = minor
fix = patch
perf = patch
revert = patch
ref = none
refactor = none
docs = none
style = none
chore = none
test = none
build = none
ci = none
version = ignore
wip = ignore
```

`version` is the type `bump` uses for its own release commits, which is why it is ignored.

## Changing the mapping later

Each commit is read under the configuration _it_ was made with, taken from its own tree. Changing a mapping today does not rewrite what last week's commits meant, and a package added mid-cycle cannot claim changes made before it existed.

The same holds for a type the config did not know yet: adding it later does not bring back the commits already skipped for it.

## Allowing unknown types

By default any type not listed under `[types]` is refused by the `commit-msg` hook, and skipped with a warning when a release reads the history back. You can instead have unknown types counted at a level of your choice:

```ini
[commits]
unknownType = patch   ; or reject (the default) | ignore | none | minor | major
```

## Release notes

By default, the commit message's subject is used for the changelog, but a `Release-Note:` footer can override it:

```
fix(parser): tighten the scope regex

Release-Note: Scopes may now contain digits, slashes and dots.
```

## What a release leaves out

These commits move no version and get no changelog line:

| Commit                                    | `commit-msg` hook  | Release                                    |
| ----------------------------------------- | ------------------ | ------------------------------------------ |
| of a type mapped to `ignore`              | accepted           | left out                                   |
| of an unknown type                        | refused by default | skipped: `bump` warns, `status` counts it  |
| not a Conventional Commit                 | refused            | left out                                   |
| a merge commit                            | accepted           | never read; the commits it brings in count |
| `fixup!`, `squash!` or `amend!`           | accepted           | left out                                   |
| `Revert "..."`, as `git revert` writes it | not run by git     | left out                                   |

A commit gets past the hook with `git commit --no-verify`, or in a clone where `nimver install-hooks` was never run.

To have a revert counted, write its subject as `revert: feat: add the export button`, a patch bump by default. Either way the reverted commit still counts: with a `feat` and its revert both pending, the next release lists the `feat` and bumps minor.
