import std/strutils
import results
import ../columns
import ../config
import ../effects
import ../semver
import ../track
import ../workspace

proc cmdList*(repoRoot: string, effects: var Effects): Result[void, string] =
  effects.add(
    warn(
      "nimver: `nimver list` is deprecated and goes away in the next major release. Use `nimver status`."
    )
  )
  let config = ?loadUserConfig(repoRoot)
  let projectWorkspace = ?loadWorkspace(repoRoot, config, effects)
  let tracks = ?readTracks(repoRoot)
  var rows: seq[seq[string]]
  for package in projectWorkspace.packages:
    let track = tracks.trackFor(package.name)
    rows.add(
      @[
        package.name,
        $(?currentVersion(package)),
        package.manifestRelativePaths.join(", "),
        (if track.hasTrack(): "track '" & track.name & "'" else: ""),
      ]
    )
  effects.add(say(aligned(rows).join("\n")))
  ok()
