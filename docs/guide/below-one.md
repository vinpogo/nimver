---
description: How nimver bumps versions while a package is on 0.x, and how to cut 1.0.0.
---

# Below 1.0.0

A package whose major version is `0` makes none of the promises semver makes for a released one: `^0.4.2` lets a consumer take `0.4.3` and no further. The minor is already the breaking axis down there, so nimver holds every bump a notch down until you say the project is ready:

| the level the release takes | at 1.x | at 0.x |
| --------------------------- | ------ | ------ |
| `major`                     | major  | minor  |
| `minor`                     | minor  | patch  |
| `patch`                     | patch  | patch  |

```sh
nimver bump           # 0.4.2 -> 0.5.0 (minor, major held below 1.0.0)
```

## Going stable

Leaving `0.x` is a decision, not something a commit message does to you:

```sh
nimver bump --stable  # 0.4.2 -> 1.0.0, whatever the changes add up to
```

You can also approach `1.0.0` through prereleases on a track. See [The 1.0.0 cycle](./tracks#the-1-0-0-cycle).
