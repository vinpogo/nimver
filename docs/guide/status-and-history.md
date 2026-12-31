---
description: See what the next bump would cut, which commits count as pending, and read past releases and changelog entries.
---

# Status and history

## Seeing what is pending

`nimver status` shows every package nimver releases, the version it is on, its track, and what the next `bump` would cut:

```text
web     1.2.0  track 'alpha'  -> 1.3.0-alpha.1    1 chore, 2 feat, 1 fix
cli     0.4.2                 -> 0.4.3            1 chore, 1 fix, 1 skipped
api     2.0.0                 nothing to release  1 chore
docs    1.0.1                 up to date
shared  0.1.0                 no release tag      (git tag shared-v0.1.0)
```

The pending commits are counted by type; a breaking change shows as `feat!`. A commit whose type the config does not know is counted as `skipped`: no release counts it.

`nimver status --verbose` adds each package's manifests and lists the skipped commits.

## What counts as pending

A commit is pending when `HEAD` contains it and none of the package's release tags do. That is decided by the commit graph, not by dates: a branch merged after a release still has every one of its commits counted, however old they are. The pending commits decide the bump by their types, measured from the last release `HEAD` contains.

On a [track](./tracks), the changelog section lists only what is new on that track since its last prerelease. A prerelease stops counting once its version, or a later one, is released: if `1.2.0` goes out while a branch is at `1.2.0-beta.1`, the branch's next bump cuts `1.3.0-beta.1` and lists everything that was in the `1.2.0-beta.*` prereleases again.

## Listing past releases

`releases` lists the versions released in the current branch's history, newest first. Prereleases are left out unless you pass `--verbose`:

```sh
nimver releases              # every package's, in an independent monorepo
nimver releases web          # one package's
nimver releases --verbose    # prereleases too
```

## Printing a changelog entry

`changelog` prints the entry `bump` wrote for a version, ready to use as release notes:

```sh
nimver changelog 1.2.0       # or v1.2.0, or a prerelease: 1.3.0-rc.1
nimver changelog 1.2.0 web   # in an independent monorepo, name the package
```

For example, a CI job that runs on a release tag can turn the entry into the body of a GitHub release:

```sh
nimver changelog "$GITHUB_REF_NAME" > release-notes.md
```
