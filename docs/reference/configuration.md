---
description: Every section and key of .nimver/config.ini.
---

# Configuration

nimver is configured in `.nimver/config.ini`, at the root of the repository. `nimver init` creates it, and it should be committed to Git.

```ini
[commits]
unknownType = reject

[types]
feat = minor
fix = patch

[workspace]
strategy = independent
sharedChanges = all

[package.web]
manifest = packages/web/package.json

[package.cli]
manifest = "packages/cli/cli.nimble, packages/cli/Cargo.toml"
sourceFiles = "src/cli/src/**"
```

A section or key nimver does not know is an error, not something it skips over.

## `[types]`

Maps a Conventional Commits type to a bump level. See [Commit types](../guide/commit-types) for the defaults.

| Level    | Effect                                                    |
| -------- | --------------------------------------------------------- |
| `major`  | bumps the major version                                   |
| `minor`  | bumps the minor version                                   |
| `patch`  | bumps the patch version                                   |
| `none`   | shows up in the changelog, but does not bump the version |
| `ignore` | does not show up in the changelog                         |

Regardless of this mapping, a commit marked as breaking (`feat!: ...` or a `BREAKING CHANGE:` footer) always bumps `major`. Below `1.0.0`, every level is held a notch down, see [Below 1.0.0](../guide/below-one).

## `[commits]`

| Key           | Values                                                   | Default  |
| ------------- | -------------------------------------------------------- | -------- |
| `unknownType` | `reject`, `ignore`, `none`, `patch`, `minor`, `major` | `reject` |

`unknownType` says how to treat a commit type that is not listed under `[types]`. `reject` refuses the commit in the `commit-msg` hook; any bump level accepts it and counts it at that level. See [Allowing unknown types](../guide/commit-types#allowing-unknown-types).

## `[workspace]`

| Key             | Values                 | Default       |
| --------------- | ---------------------- | ------------- |
| `strategy`      | `independent`, `fixed` | `independent` |
| `sharedChanges` | `all`, `none`          | `all`         |

- `strategy`: whether each package keeps its own version, or all of them share one. See [Strategy](../guide/monorepos#strategy).
- `sharedChanges`: whether a change that belongs to no package affects all packages or none. See [Shared changes](../guide/monorepos#shared-changes).

When no packages are declared and the repository root holds more than one manifest, nimver assumes `fixed` unless `strategy` says otherwise.

## `[package.<name>]`

Declares a package. Repositories with multiple packages must list each of them.

| Key           | Value                                                                           |
| ------------- | ------------------------------------------------------------------------------- |
| `manifest`    | required: the manifest that carries the version, or several, comma-separated in quotes |
| `sourceFiles` | optional: quoted glob patterns for the files that belong to the package         |

- The first manifest listed is the main one. See [Multiple manifests per package](../guide/monorepos#multiple-manifests-per-package).
- `sourceFiles` wins over the nearest-ancestor rule. See [Change attribution](../guide/monorepos#change-attribution).

The name is what an independent package is released under: the tag `<name>-v1.2.3`, and the scope of its release commit. It may only contain letters, digits and `@ . , - _ /`, so a scoped name such as `[package.@acme/widgets]` works.

## Other files in `.nimver/`

| File            | Purpose                                                                 |
| --------------- | ----------------------------------------------------------------------- |
| `.nimver/track` | the [release track](../guide/tracks) each package is on, written by `nimver track enter` and `exit` |
