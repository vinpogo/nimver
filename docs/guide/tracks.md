---
description: Cutting prereleases such as 1.2.0-rc.1 on a named track, the 1.0.0 cycle, and tracks per package.
---

# Release tracks

A **track** is a named channel for versions: `alpha`, `rc`, `nightly`, whatever you call it. On one, `bump` cuts prereleases you can iterate on before committing to the number:

```sh
nimver track enter rc   # from here on, bump cuts prereleases
nimver bump             # v1.2.0-rc.1
nimver bump             # v1.2.0-rc.2, after a few more fixes
nimver track exit       # back to releases
nimver bump             # v1.2.0
```

`nimver track` on its own says which track you are on.

A track name may only contain letters. The track is kept in `.nimver/track`: commit that file so CI releases on the same track.

For how the changelog of a prerelease is put together, see [What counts as pending](./status-and-history#what-counts-as-pending).

## The 1.0.0 cycle

A track is the natural way to approach a first stable release, so `track enter` takes `--stable` too:

```sh
nimver track enter rc --stable   # this cycle is the 1.0.0 cycle
nimver bump                      # v1.0.0-rc.1
nimver bump                      # v1.0.0-rc.2, breaking changes included
nimver track exit
nimver bump                      # v1.0.0
```

See [Below 1.0.0](./below-one) for how versions move before that.

## Tracks in a monorepo

With `strategy = independent` each package can be on a track of its own:

```sh
nimver track enter alpha --package web   # web only
nimver track enter beta                  # everyone else
nimver track exit --package web          # web comes off, the rest stay on
```

A bare `nimver track enter` puts every package on the track, so the `nimver bump` that follows prereleases all of them; `--package`, or `nimver bump <package>`, narrows it. A `fixed` workspace has one version and therefore one track, and refuses `--package`.
