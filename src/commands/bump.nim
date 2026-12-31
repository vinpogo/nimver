import std/[algorithm, json, options, sequtils, sets, strutils]
import results
import ../config
import ../sysio
import ../effects
import ../adapters/manifest
import ../changelog
import ../semver
import ../track
import ../workspace
import ../gitutils
import ../history
import ../release

proc warnAboutSkipped(
    release: PackageRelease, warned: var HashSet[string], effects: var Effects
) =
  ## Once per commit, however many of the packages it touched are planned.
  for skipped in release.skipped:
    if not warned.containsOrIncl(skipped.hash):
      effects.add(
        warn(
          "nimver: skipping " & skipped.hash[0 ..< 8] & ": unknown commit type '" &
            skipped.commitType & "'"
        )
      )

proc plannedReleases(
    repoRoot: string,
    projectWorkspace: Workspace,
    currentConfig: NimverConfig,
    requestedPackageName: Option[string],
    tracks: TrackSelection,
    promoteToStable: bool,
    effects: var Effects,
): Result[seq[PackageRelease], string] =
  ## Every release the strategy would consider, releasable or not, so that
  ## having nothing to bump can still be reported in the caller's terms.
  case projectWorkspace.strategy
  of wsFixed:
    if requestedPackageName.isSome:
      return err(
        "workspace strategy is 'fixed', so `nimver bump` releases every package at once. Drop the package argument, or set strategy = independent."
      )
    # One version across every manifest, so one track: the repository-wide one.
    var snapshots: SnapshotCache
    let release = ?planFixedRelease(
      repoRoot, projectWorkspace, currentConfig, snapshots, effects, tracks.default,
      promoteToStable,
    )
    var warned: HashSet[string]
    release.warnAboutSkipped(warned, effects)
    if release.isRefused():
      return err(release.refusal)
    ok(@[release])
  of wsIndependent:
    # A bare `bump` releases everything that has pending changes; naming a
    # package narrows the release to that one.
    let candidates =
      if requestedPackageName.isSome:
        @[?projectWorkspace.findPackage(requestedPackageName.get)]
      else:
        projectWorkspace.packages
    var planned: seq[PackageRelease] = @[]
    var warned: HashSet[string]
    var snapshots: SnapshotCache
    for candidate in candidates:
      let release = ?planRelease(
        repoRoot,
        projectWorkspace,
        currentConfig,
        candidate,
        snapshots,
        effects,
        tracks.trackFor(candidate.name),
        promoteToStable,
      )
      release.warnAboutSkipped(warned, effects)
      if release.isRefused():
        return err(release.refusal)
      planned.add(release)
    ok(planned)

proc nothingToBumpReason(planned: seq[PackageRelease]): string =
  if planned.anyIt(it.hasPendingChanges()):
    "All pending changes are non-version-impacting (bump=none)."
  elif planned.len != 1:
    "No pending changes for any configured package."
  elif planned[0].name.len > 0:
    "No pending changes for package '" & planned[0].name & "'."
  else:
    "No changes since the last release."

type Progress = proc(message: string): Effect {.nimcall.}

proc reportPlanned(
    projectWorkspace: Workspace, releases: seq[PackageRelease], progress: Progress
): Effects =
  for release in releases:
    result.add(
      progress(
        "Bumping " & releaseLabelFor(projectWorkspace, release) & ": " & $release.current &
          " -> " & $release.next & " (" & release.bumpReason() & ")"
      )
    )

proc reportDryRun(releases: seq[PackageRelease]): Effects =
  for release in releases:
    let releaseLabel =
      if releases.len > 1:
        " for " & release.name
      else:
        ""
    result.add(say("\nWould tag " & release.tag))
    result.add(
      say("--- CHANGELOG entry" & releaseLabel & " (dry run, nothing written) ---")
    )
    result.add(say(release.section))

proc warnAboutTracks(tracks: TrackSelection, projectWorkspace: Workspace): Effects =
  ## Said before anything is planned, so it is there whether the run goes on to
  ## release, to find nothing to bump, or to refuse for want of a release to
  ## build on.
  if not tracks.anyTrack():
    return

  proc advice(track: Track): string =
    result =
      " These are prereleases: the tag and the manifest version both carry `-" &
      track.name & ".<n>`."
    if track.promotesToStable:
      result.add(
        " The track was entered with `--stable`, so the first version it cuts below 1.0.0 is 1.0.0 itself."
      )
    result.add(" Run `nimver track exit` to come off the track.")

  let onDefault =
    projectWorkspace.packages.allIt(tracks.trackFor(it.name) == tracks.default)
  if onDefault and tracks.default.hasTrack():
    return @[
      warn(
        "nimver: releasing on track '" & tracks.default.name & "'." &
          advice(tracks.default)
      )
    ]

  for package in projectWorkspace.packages:
    let track = tracks.trackFor(package.name)
    if track.hasTrack():
      result.add(
        warn(
          "nimver: releasing " & package.name & " on track '" & track.name & "'." &
            advice(track)
        )
      )

proc checkTagsAreFree(
    repoRoot: string, releases: seq[PackageRelease]
): Result[void, string] =
  ## Before a line of it is written. `releaseEffects` tags last, so a name `git
  ## tag` already knows would fail after the manifests were moved and the
  ## release commit made, leaving the two out of step.
  for release in releases:
    if ?tagExists(repoRoot, release.tag):
      return err(
        "tag " & release.tag &
          " already exists. Delete it, or release from a branch that has not used it."
      )
  ok()

const OperationsInProgress = [
  ("MERGE_HEAD", "a merge"),
  ("CHERRY_PICK_HEAD", "a cherry-pick"),
  ("REVERT_HEAD", "a revert"),
  ("rebase-merge", "a rebase"),
  ("rebase-apply", "a rebase or `git am`"),
]

proc writtenPaths(repoRoot: string, releases: seq[PackageRelease]): HashSet[string] =
  for release in releases:
    for manifest in release.manifests:
      result.incl(normalizeRepoPath(relativePath(manifest.filePath, repoRoot)))
    result.incl(normalizeRepoPath(relativePath(release.changelogPath, repoRoot)))

proc obstaclesToCommitting(
    repoRoot: string, releases: seq[PackageRelease]
): Result[seq[string], string] =
  ## What the release commit would take along besides the release. It commits
  ## whatever is staged, and finishes whatever operation is in progress.
  var obstacles: seq[string] = @[]
  for (fileName, operation) in OperationsInProgress:
    if pathExists(?gitPath(repoRoot, fileName)):
      obstacles.add(operation & " is in progress. Finish or abort it first.")

  let changes = ?gitTreeChanges(repoRoot)
  let staged = changes.filterIt(it.staged).mapIt(it.path)
  if staged.len > 0:
    obstacles.add(
      "staged changes would go into the release commit: " & staged.join(", ") &
        ". Commit or unstage them first."
    )
  let written = writtenPaths(repoRoot, releases)
  let edited = changes.filterIt(it.edited and it.path in written).mapIt(it.path)
  if edited.len > 0:
    obstacles.add(
      "uncommitted edits would go into the release commit: " & edited.join(", ") &
        ". Commit or discard them first."
    )
  ok(obstacles)

func notReadyToCommit(obstacles: seq[string]): string =
  "the working tree is not ready for a release commit:\n  - " & obstacles.join("\n  - ")

proc releaseEffects(
    repoRoot: string,
    projectWorkspace: Workspace,
    releases: seq[PackageRelease],
    progress: Progress,
): Result[Effects, string] =
  ## Every file's new contents are worked out before anything is queued, so a
  ## manifest that cannot be rewritten fails the run before it changes anything.
  var manifestWrites: seq[(ProjectManifest, string)] = @[]
  for release in releases:
    for manifest in release.manifests:
      manifestWrites.add((manifest, ?versionWritten(manifest, release.next)))
  var changelogContents: seq[(string, string)] = @[]
  for changelog in changelogWrites(releases):
    let existing =
      if fileAt(changelog.path):
        some(?readFileContents(changelog.path))
      else:
        none(string)
    changelogContents.add((changelog.path, withSection(existing, changelog.text)))

  var effects: Effects = @[]
  for (manifest, contents) in manifestWrites:
    effects.add(writeTo(manifest.filePath, contents))
    effects.add(
      progress("Updated " & manifest.filePath & " (" & manifest.displayName() & ")")
    )
  for (path, contents) in changelogContents:
    effects.add(writeTo(path, contents))
    effects.add(progress("Updated " & path))

  for (manifest, _) in manifestWrites:
    effects.add(stage(repoRoot, manifest.filePath))
  for (path, _) in changelogContents:
    effects.add(stage(repoRoot, path))
  effects.add(commit(repoRoot, releaseCommitSubject(projectWorkspace, releases)))
  effects.add(progress("Created release commit."))

  for release in releases:
    effects.add(tag(repoRoot, release.tag))
    effects.add(progress("Created tag " & release.tag))
  ok(effects)

func releasesJson(releases: seq[PackageRelease], dryRun: bool): string =
  ## What `--json` prints, the only thing it prints to stdout. Released
  ## versions depend on its shape, so a field once added keeps its meaning.
  var listed = newJArray()
  for release in releases:
    listed.add(
      %*{
        "package": (if release.name.len > 0: %release.name
        else: newJNull()),
        "previousVersion": $release.current,
        "version": $release.next,
        "tag": release.tag,
        "prerelease": release.next.isPrerelease(),
        "changelog": sectionWithoutHeading(release.section),
      }
    )
  pretty(%*{"dryRun": dryRun, "releases": listed})

proc cmdBump*(
    repoRoot: string,
    requestedPackageName: Option[string],
    dryRun: bool,
    promoteToStable: bool,
    json: bool,
    effects: var Effects,
): Result[void, string] =
  ## With `json`, what is said for people goes to stderr, leaving stdout to the
  ## one document a script reads.
  let progress: Progress = if json: warn else: say
  let config = ?loadUserConfig(repoRoot)
  let tracks = ?readTracks(repoRoot)
  let projectWorkspace = ?loadWorkspace(repoRoot, config, effects)
  effects.add(warnAboutTracks(tracks, projectWorkspace))
  let planned = ?plannedReleases(
    repoRoot, projectWorkspace, config, requestedPackageName, tracks, promoteToStable,
    effects,
  )

  # One order for everything a run emits - changelog sections, progress lines,
  # tags, the commit subject - so releasing the same set of packages reads the
  # same way every time, whatever order the config declares them in.
  let releases = planned.filterIt(it.isReleasable()).sortedByIt(it.name)
  if releases.len == 0:
    effects.add(progress(nothingToBumpReason(planned) & " Nothing to bump."))
    if json:
      effects.add(say(releasesJson(releases, dryRun)))
    return ok()

  effects.add(reportPlanned(projectWorkspace, releases, progress))
  let obstacles = ?obstaclesToCommitting(repoRoot, releases)
  if dryRun:
    if obstacles.len > 0:
      effects.add(warn("nimver: " & notReadyToCommit(obstacles)))
    checkTagsAreFree(repoRoot, releases).isOkOr:
      effects.add(warn("nimver: " & error))
    effects.add(
      if json:
        @[say(releasesJson(releases, dryRun))]
      else:
        reportDryRun(releases)
    )
    return ok()
  if obstacles.len > 0:
    return err(notReadyToCommit(obstacles))
  ?checkTagsAreFree(repoRoot, releases)
  effects.add(?releaseEffects(repoRoot, projectWorkspace, releases, progress))
  if json:
    effects.add(say(releasesJson(releases, dryRun)))
  ok()
