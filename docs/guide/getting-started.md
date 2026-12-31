---
description: Set up a repository with nimver, write Conventional Commits and cut the first release.
---

# Getting started

nimver uses your Git commit history to determine the next version, and writes your changelog along the way. All you need to do is write [Conventional Commits](https://www.conventionalcommits.org).

This page assumes nimver is [installed](./installation).

## Set up a repository

From the root of the Git repository you want to version:

```sh
nimver init
nimver install-hooks
git tag v0.1.0   # whatever version your manifest is already on
```

- `init` creates `.nimver/config.ini`, pre-populated with sensible defaults. Commit `.nimver/` to Git.
- `install-hooks` writes a `commit-msg` hook into `.git/hooks/` that delegates to the nimver binary, rejecting messages a bump would not be able to read.
- The tag tells nimver which version your manifest is already on. Releases are counted from there.

::: tip Monorepos
In an [independent monorepo](./monorepos) every declared package needs its own baseline tag (`git tag web-v1.2.0`), including packages you add later.
:::

## Commit

Just commit normally, using [Conventional Commits syntax](https://www.conventionalcommits.org/):

```
type(scope)!: subject

optional body

optional footer, e.g.:
BREAKING CHANGE: describe the break
```

The type decides how far a commit moves the version: by default a `feat` is a minor bump and a `fix` a patch. A commit marked as breaking, with `!` or a `BREAKING CHANGE:` footer, is always a major bump. See [Commit types](./commit-types) for the full mapping and how to change it.

## Cut a release

When you're ready:

```sh
nimver bump            # updates the manifest + CHANGELOG.md, commits, and tags
nimver bump --dry-run  # what it would do, and the changelog entry it would write
git push --follow-tags # pushes the release commit together with its tags
```

`bump` never pushes: the release commit and its tag stay local until you do.

## Where to go next

- [Status and history](./status-and-history): see what the next bump would cut, and read past releases.
- [Below 1.0.0](./below-one): how versions move while a project is still on `0.x`.
- [Monorepos](./monorepos): several packages in one repository.
- [Release tracks](./tracks): prereleases such as `1.2.0-rc.1`.
- [Scripts and CI](./automation): `bump --json` and the GitHub Actions.
