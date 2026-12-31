---
description: The manifest formats nimver can bump and which manifests it finds on its own.
---

# Project manifests

A manifest is the file that carries your project's version. `nimver bump` supports:

| Manifest  | Version field                                                                     |
| --------- | --------------------------------------------------------------------------------- |
| `.nimble` | the `version` field                                                               |
| `.json`   | the top-level `version` (`package.json`), or `metadata.version` (`tree-sitter.json`) |
| `.toml`   | a top-level `version` (a Zed `extension.toml`), or the one under `[package]` (`Cargo.toml`) |
| `.zon`    | the top-level `.version` (a Zig `build.zig.zon`)                                  |

## Which manifests nimver finds

nimver looks in the repository root for any `.nimble` file and for `package.json`, `tree-sitter.json`, `Cargo.toml`, `extension.toml` and `build.zig.zon`.

Any other manifest has to be declared as a package in `.nimver/config.ini`, see [Monorepos](./monorepos):

```ini
[package.web]
manifest = packages/web/package.json
```

If nimver finds more than one manifest in the root and no packages are declared, it treats them as one project released under one version (the [`fixed` strategy](./monorepos#strategy)).
