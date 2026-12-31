---
layout: home

hero:
  name: nimver
  text: Versions from your commit history
  tagline: Forget about manual versioning. Write Conventional Commits, and nimver works out the next version and writes your changelog.
  actions:
    - theme: brand
      text: Get started
      link: /guide/getting-started
    - theme: alt
      text: Installation
      link: /guide/installation
    - theme: alt
      text: View on GitHub
      link: https://github.com/vinpogo/nimver

features:
  - title: The version follows the commits
    details: Each commit type maps to a bump level. nimver reads the commits since the last release and cuts the version they add up to.
    link: /guide/commit-types
  - title: A changelog written for you
    details: Every release adds its section to CHANGELOG.md, from commit subjects or a Release-Note footer, ready to reuse as release notes.
    link: /guide/status-and-history
  - title: Monorepos
    details: Version every package on its own or all of them together. Changes are attributed to the package whose manifest is nearest.
    link: /guide/monorepos
  - title: Release tracks
    details: Iterate on alpha, rc or nightly prereleases before committing to the number, per package if you like.
    link: /guide/tracks
  - title: Not tied to one ecosystem
    details: Bumps the version in .nimble, package.json, Cargo.toml, build.zig.zon and other JSON and TOML manifests.
    link: /guide/manifests
  - title: One binary
    details: Install it from npm, Nimble or Nix, or download a prebuilt binary. It has no runtime dependencies beyond git.
    link: /guide/installation
---
