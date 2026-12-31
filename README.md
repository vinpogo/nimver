# nimver

Forget about manual versioning — `nimver` handles it for you.

It uses your Git commit history to determine the next version, and even writes your changelog for you. All you need to do is write nice [Conventional Commits](https://www.conventionalcommits.org).

**[Read the documentation](https://vinpogo.github.io/nimver/)**

## Install

From npm (needs Node 18+):

```sh
npm install --save-dev @vingy/nimver   # or: npm install -g @vingy/nimver
```

From Nimble:

```sh
nimble install nimver
```

From Nix (flakes, Linux and Apple silicon macOS):

```sh
nix profile add github:vinpogo/nimver   # or try it first: nix run github:vinpogo/nimver -- --version
```

Or grab a prebuilt binary for your platform from the [releases page](https://github.com/vinpogo/nimver/releases) and put it on your `PATH`. The binary has no runtime dependencies beyond `git`.

More in [Installation](https://vinpogo.github.io/nimver/guide/installation).

## Quick start

From the root of the Git repository you want to version:

```sh
nimver init
nimver install-hooks
git tag v0.1.0   # whatever version your manifest is already on
```

Then commit normally, using [Conventional Commits](https://www.conventionalcommits.org/), and cut a release when you're ready:

```sh
nimver status          # what the next bump would cut
nimver bump            # updates the manifest + CHANGELOG.md, commits, and tags
git push --follow-tags # pushes the release commit together with its tags
```

[Getting started](https://vinpogo.github.io/nimver/guide/getting-started) walks through each step.

## Documentation

- [Status and history](https://vinpogo.github.io/nimver/guide/status-and-history): what is pending, past releases, changelog entries
- [Commit types](https://vinpogo.github.io/nimver/guide/commit-types): which type bumps what, and how to change it
- [Below 1.0.0](https://vinpogo.github.io/nimver/guide/below-one): how versions move on `0.x`, and cutting `1.0.0`
- [Project manifests](https://vinpogo.github.io/nimver/guide/manifests): `.nimble`, `package.json`, `Cargo.toml`, `build.zig.zon` and more
- [Monorepos](https://vinpogo.github.io/nimver/guide/monorepos): independent or fixed versions, change attribution, changelogs
- [Release tracks](https://vinpogo.github.io/nimver/guide/tracks): prereleases such as `1.2.0-rc.1`
- [Scripts and CI](https://vinpogo.github.io/nimver/guide/automation): `bump --json`, and the `setup` and `bump` GitHub Actions
- [CLI reference](https://vinpogo.github.io/nimver/reference/cli) and [Configuration](https://vinpogo.github.io/nimver/reference/configuration)

The site is built from [`docs/`](docs); `just docs` serves it locally.

## License

[MIT](LICENSE)
