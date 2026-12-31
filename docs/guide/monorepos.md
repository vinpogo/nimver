---
description: Declaring packages, the independent and fixed strategies, change attribution, shared changes and changelogs.
---

# Monorepos

Repositories with multiple packages must list them explicitly in `.nimver/config.ini`:

```ini
[workspace]
strategy = independent
sharedChanges = all

[package.web]
manifest = packages/web/package.json

[package.cli]
manifest = packages/cli/cli.nimble
sourceFiles = "src/cli/src/**"
```

`sourceFiles` is optional per package, see [Change attribution](#change-attribution).

`nimver status` shows the packages nimver releases, with their version, their track and what is pending (see [Seeing what is pending](./status-and-history#seeing-what-is-pending)).

## Strategy

The strategy controls how versioning is handled for the packages:

- `independent`: each package keeps its own version (default)
- `fixed`: all packages share the same version

With the `independent` strategy, you can bump the version of a single package without affecting the others using `nimver bump <package>`. Each package is released under a tag of its own, such as `web-v1.2.0`, and needs a baseline tag before its first bump.

If you don't declare any packages, nimver picks up the manifests directly in the repository root. Finding more than one there, it assumes `fixed`, since nothing says how they relate.

## Multiple manifests per package

A package can keep its version in more than one manifest. List them comma-separated, in quotes:

```ini
[package.cli]
manifest = "packages/cli/cli.nimble, packages/cli/Cargo.toml"
```

- The first manifest is the main one: its directory is the package's directory for [Change attribution](#change-attribution) and [Changelogs](#changelogs).
- A change to any listed manifest belongs to the package.
- `bump` updates all of them in the same release commit.
- All manifests must be on the same version; otherwise `bump` fails without changing anything.

## Change attribution

A committed file is attributed to the package whose manifest is its _nearest ancestor_, so no per-package file patterns are needed:

```text
packages/web/src/button.ts   -> web
packages/cli/src/main.nim    -> cli
```

When `sourceFiles` is set, it wins over the nearest-ancestor rule. The patterns of two packages must not overlap. Glob patterns must be quoted.

If two manifests share a directory, any file within that directory belongs to neither package and follows [Shared changes](#shared-changes). Set `sourceFiles` to attribute it to one of them.

## Shared changes

Shared changes are changes to files that belong to no package on their own. There are two options for handling them:

- `all`: all packages are affected (default)
- `none`: no packages are affected

## Changelogs

A changelog lives next to its manifest, so where you put manifests decides how many changelogs you get:

- **Each manifest in its own directory**: one `CHANGELOG.md` per package, written beside the manifest, with plain `## [1.2.0]` headings.
- **Several manifests in the same directory** (including the repository root): those packages share the one `CHANGELOG.md` in that directory, and each section names its package: `## [web 1.2.0]`, or `## [@acme/widgets 1.2.0]` for a scoped one.

## Tracks

Each package of an independent workspace can be on a release track of its own. See [Tracks in a monorepo](./tracks#tracks-in-a-monorepo).
