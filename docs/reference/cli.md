---
description: Every nimver command with its arguments and options.
---

# CLI reference

```text
nimver init
nimver install-hooks [--force]
nimver bump [<package>] [--dry-run] [--stable] [--json]
nimver changelog <version> [<package>]
nimver releases [<package>] [--verbose]
nimver status [--verbose]
nimver track
nimver track enter <name> [--package <package>] [--stable]
nimver track exit [--package <package>]
nimver version
nimver help
```

Every command takes `-h`, `--help`. Commands are run from anywhere inside the Git repository they act on.

## `nimver init`

Writes a default config to `.nimver/config.ini`. A config that is already there is left alone.

See [Configuration](./configuration) for what goes into it.

## `nimver install-hooks`

Installs the `commit-msg` hook that checks every commit message.

| Option          | Description                                         |
| --------------- | --------------------------------------------------- |
| `-f`, `--force` | overwrite a `commit-msg` hook that is already there |

The hook runs the `nimver` on your `PATH`, and falls back to the binary that installed it.

## `nimver bump`

Releases what the commits since the last release add up to: updates the manifests and `CHANGELOG.md`, creates the release commit and tags it. Nothing is pushed.

| Argument      | Description                                             |
| ------------- | ------------------------------------------------------- |
| `[<package>]` | release only this package, in an independent workspace |

| Option            | Description                                               |
| ----------------- | --------------------------------------------------------- |
| `-d`, `--dry-run` | show the release without writing, committing or tagging   |
| `-s`, `--stable`  | cut `1.0.0` rather than another `0.x`, see [Below 1.0.0](../guide/below-one) |
| `--json`          | print the releases as JSON on stdout, everything else on stderr, see [Scripts and CI](../guide/automation#json-output) |

`bump` refuses while a merge, rebase, cherry-pick or revert is in progress, while anything is staged, or while a manifest or changelog it writes has uncommitted edits. `--dry-run` warns about the same.

## `nimver changelog`

Prints the changelog entry a release was cut with.

| Argument      | Description                                                   |
| ------------- | ------------------------------------------------------------- |
| `<version>`   | the version released, e.g. `1.2.0`                            |
| `[<package>]` | the package it was released for, in an independent workspace |

## `nimver releases`

Lists the versions released in this branch's history, newest first.

| Argument      | Description                                     |
| ------------- | ----------------------------------------------- |
| `[<package>]` | only this package, in an independent workspace |

| Option            | Description           |
| ----------------- | --------------------- |
| `-v`, `--verbose` | also list prereleases |

## `nimver status`

Shows the packages nimver releases, their version and track, and what the next bump cuts. See [Seeing what is pending](../guide/status-and-history#seeing-what-is-pending).

| Option            | Description                                                      |
| ----------------- | ---------------------------------------------------------------- |
| `-v`, `--verbose` | also show manifests, and the commits skipped for an unknown type |

## `nimver track`

Says which track you are on. See [Release tracks](../guide/tracks).

### `nimver track enter`

Cuts prereleases on a track from the next bump on.

| Argument | Description                     |
| -------- | ------------------------------- |
| `<name>` | the track, e.g. `alpha` or `rc` |

| Option                      | Description                                     |
| --------------------------- | ----------------------------------------------- |
| `-p`, `--package <package>` | only this package, in an independent workspace |
| `-s`, `--stable`            | the first version cut below `1.0.0` is `1.0.0`  |

### `nimver track exit`

Cuts releases again from the next bump on.

| Option                      | Description                                     |
| --------------------------- | ----------------------------------------------- |
| `-p`, `--package <package>` | only this package, in an independent workspace |

## `nimver version`

Prints nimver's own version. `--version` and `-v` do the same.

## `nimver check-commit-msg`

```text
nimver check-commit-msg <path-to-message-file>
```

Checks a commit message file. It is run by the installed `commit-msg` hook and not usually by hand. Merge commits and `fixup!`, `squash!` and `amend!` commits are let through.

## Deprecated commands

`nimver list`, which showed the packages with their manifests, still works but is deprecated: it goes away in the next major release. Use [`nimver status`](#nimver-status).
