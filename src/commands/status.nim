import std/[algorithm, sequtils, strutils, tables]
import results
import ../changes
import ../columns
import ../config
import ../effects
import ../history
import ../release
import ../semver
import ../track
import ../workspace

func breakdown(release: PackageRelease): string =
  ## What is pending, counted by type: `1 chore, 2 feat, 1 fix`. A breaking
  ## change carries its `!`.
  var counts: Table[string, int]
  for entry in release.entries:
    counts.mgetOrPut(entry.commitType & (if entry.breaking: "!" else: ""), 0).inc
  var parts = counts.keys.toSeq.sorted().mapIt($counts[it] & " " & it)
  if release.skipped.len > 0:
    parts.add($release.skipped.len & " skipped")
  parts.join(", ")

func outcome(release: PackageRelease): seq[string] =
  ## Where the package goes on the next `bump`, and what says so.
  if release.isRefused():
    @["no release tag", "(git tag " & release.advisedTag & ")"]
  elif release.isReleasable():
    @[
      "-> " & $release.next,
      (if release.entries.len > 0: release.breakdown()
      else: "stable"),
    ]
  elif release.entries.len > 0 or release.skipped.len > 0:
    @["nothing to release", release.breakdown()]
  else:
    @["up to date", ""]

func skippedReport(releases: seq[PackageRelease]): seq[string] =
  ## Every skipped commit once, whichever packages' rows counted it.
  var hashes: seq[string]
  var byHash: Table[string, SkippedCommit]
  for release in releases:
    for skipped in release.skipped:
      if skipped.hash notin byHash:
        hashes.add(skipped.hash)
        byHash[skipped.hash] = skipped
  if hashes.len == 0:
    return
  let rows = hashes.mapIt(
    @[
      byHash[it].hash[0 ..< 8],
      byHash[it].commitType,
      byHash[it].affectedPackages.join(", "),
    ]
  )
  @["", "Skipped, of a type the config does not know:"] & aligned(rows).mapIt("  " & it)

proc plannedFor(
    repoRoot: string,
    projectWorkspace: Workspace,
    config: NimverConfig,
    tracks: TrackSelection,
    effects: var Effects,
): Result[seq[PackageRelease], string] =
  ## One release per package, in config order. A fixed workspace has one
  ## release, which every package's row shows.
  var snapshots: SnapshotCache
  case projectWorkspace.strategy
  of wsFixed:
    let release = ?planFixedRelease(
      repoRoot, projectWorkspace, config, snapshots, effects, tracks.default
    )
    ok(projectWorkspace.packages.mapIt(release))
  of wsIndependent:
    var planned: seq[PackageRelease]
    for package in projectWorkspace.packages:
      planned.add(
        ?planRelease(
          repoRoot,
          projectWorkspace,
          config,
          package,
          snapshots,
          effects,
          tracks.trackFor(package.name),
        )
      )
    ok(planned)

proc cmdStatus*(
    repoRoot: string, verbose: bool, effects: var Effects
): Result[void, string] =
  let config = ?loadUserConfig(repoRoot)
  let projectWorkspace = ?loadWorkspace(repoRoot, config, effects)
  let tracks = ?readTracks(repoRoot)
  var currentVersions: seq[SemVer]
  for package in projectWorkspace.packages:
    currentVersions.add(?currentVersion(package))
  let planned = ?plannedFor(repoRoot, projectWorkspace, config, tracks, effects)

  var rows: seq[seq[string]]
  for index, package in projectWorkspace.packages:
    let track = tracks.trackFor(package.name)
    var row = @[package.name, $currentVersions[index]]
    if verbose:
      row.add(package.manifestRelativePaths.join(", "))
    row.add(
      if track.hasTrack():
        "track '" & track.name & "'"
      else:
        ""
    )
    rows.add(row & planned[index].outcome())

  var lines = aligned(rows)
  if verbose:
    lines.add(skippedReport(planned))
  effects.add(say(lines.join("\n")))
  ok()
