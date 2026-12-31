---
description: Install nimver from npm, Nimble or Nix, or download a prebuilt binary.
---

# Installation

nimver is a single binary. Its only runtime dependency is `git`.

::: code-group

```sh [npm]
npm install --save-dev @vingy/nimver   # or: npm install -g @vingy/nimver
```

```sh [Nimble]
nimble install nimver
```

```sh [Nix]
nix profile add github:vinpogo/nimver   # or try it first: nix run github:vinpogo/nimver -- --version
```

:::

## npm

The npm package needs Node 18 or later. It ships the prebuilt binaries and starts the one for your platform.

## Nix

The flake supports Linux and Apple silicon macOS. It also exposes `overlays.default`, for adding `nimver` to a NixOS or home-manager configuration.

::: warning Install persistently before installing hooks
The hook written by `nimver install-hooks` falls back to the binary's store path, which garbage collection removes after a one-off `nix run`.
:::

## Prebuilt binaries

Grab a binary for your platform from the [releases page](https://github.com/vinpogo/nimver/releases) and put it on your `PATH`.

## Check the installation

```sh
nimver --version
```

Next: [set up a repository](./getting-started).
