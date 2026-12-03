import std/[options, strutils]
import results
import ../columns
import ../config
import ../effects
import ../history
import ../release
import ../semver
import ../workspace

proc cmdReleases*(
    repoRoot: string,
    requestedPackageName: Option[string],
    verbose: bool,
    effects: var Effects,
): Result[void, string] =
  let config = ?loadUserConfig(repoRoot)
  let projectWorkspace = ?loadWorkspace(repoRoot, config, effects)
  let namings = ?releaseNamingsFor(projectWorkspace, requestedPackageName)

  var rows: seq[seq[string]]
  for (packageName, naming) in namings:
    for version in ?releasedVersions(repoRoot, naming):
      if verbose or not version.isPrerelease():
        rows.add(
          if namings.len > 1:
            @[packageName, $version]
          else:
            @[$version]
        )

  if rows.len == 0:
    effects.add(warn("nimver: no releases in this branch's history."))
    return ok()
  effects.add(say(aligned(rows).join("\n")))
  ok()
