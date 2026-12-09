import std/[options, strutils, sequtils, tables]
import ./sysio
import results
import ./effects
import config
import changes
import adapters/manifest
import changelog
import semver
import track
import workspace
import history
import gitutils

const ChangelogName = "CHANGELOG.md"

type PackageRelease* = object
  ## One planned release: what it moves to, the changes that say so, and every
  ## manifest that carries the new version. Planning every release before
  ## writing anything keeps a release of several packages a single commit.
  name*: string
    ## The package being released, empty when the release covers the repository
    ## as a whole.
  manifests*: seq[ProjectManifest]
    ## Plural because a fixed workspace moves every manifest to one version.
  entries*: seq[ChangeEntry]
    ## What the changelog section lists: the changes since the last release,
    ## or on a track since the last prerelease cut on it for a version not yet
    ## released.
  skipped*: seq[SkippedCommit]
    ## The commits over the same stretch as `entries` that touched the package
    ## under a type the config does not know, and so count for nothing.
  current*, next*: SemVer
  level*: BumpLevel
    ## Across every commit since the last release, so it decides the core -
    ## a track's second prerelease is still `minor` over the same range, not a
    ## second minor on top of the first.
  trackLevel*: BumpLevel
    ## Across `entries` alone, so it decides whether there is anything to cut.
    ## The two differ only on a track: at `1.2.0-alpha.1`, a lone `docs:` is
    ## `none` here while `level` stays `minor`, and nothing should go out.
  cutLevel*: BumpLevel
    ## The level actually applied to the base: `level` held a notch down while
    ## the package is below 1.0.0. The two differ only there, and a progress
    ## line saying `0.4.2 -> 0.5.0 (major)` would describe a bump that did not
    ## happen.
  cutsFirstStable*: bool
    ## This release is the package's first stable one, or a prerelease of it,
    ## so the version is exactly 1.0.0 whatever `level` adds up to.
  section*: string
  changelogPath*: string
  tag*: string
  refusal*: string
    ## Why the package cannot be released from here, empty when nothing stands
    ## in the way: HEAD holds no release of it to build on. `bump` refuses with
    ## it; `status` lists the package all the same.
  advisedCommand*: string
    ## What would give it one, set along with `refusal`: the tag to create, or
    ## in a shallow clone the fetch that brings the tags in.

type StableIntent* = enum
  ## Why a release might cut 1.0.0 rather than bump. The two that are set differ
  ## only in what happens once the package is stable already - which is the
  ## whole question, since a promotion releases with nothing pending and a run
  ## that quietly did nothing would be repeated forever.
  siNone
  siRequested ## `--stable` on this run. Refused once the package is stable.
  siRecorded ## `track enter <name> --stable`. Spent once the package is stable.

func stableIntent*(requested: bool, track: Track): StableIntent =
  ## `--stable` on the run outranks the one recorded with the track, because it
  ## is the one that has to speak up when there is nothing left to promote.
  if requested:
    siRequested
  elif track.promotesToStable:
    siRecorded
  else:
    siNone

type ChangelogWrite* = object
  ## One changelog file and everything this run prepends to it. Packages that
  ## share a file are folded into a single write: prepending once per release
  ## would push each section above the one written a moment earlier, so the
  ## file would end up in reverse order.
  path*: string
  text*: string

func releasesPackagesApart(projectWorkspace: Workspace): bool =
  ## Only then does a release have to name its package - in its tag, in the
  ## commit subject, and in the progress line.
  projectWorkspace.strategy == wsIndependent and projectWorkspace.packages.len > 1

func highestBumpLevel*(entries: seq[ChangeEntry]): BumpLevel =
  entries.foldl(if b.bumpLevel > a: b.bumpLevel else: a, blNone)

func hasPendingChanges*(release: PackageRelease): bool =
  release.entries.len > 0

func isRefused*(release: PackageRelease): bool =
  release.refusal.len > 0

func isReleasable*(release: PackageRelease): bool =
  ## A promotion is releasable on its own: cutting 1.0.0 *is* the release, and
  ## a section with no entries under it is what a ceremonial one should read
  ## like.
  not release.isRefused() and (
    release.cutsFirstStable or
    (release.hasPendingChanges() and release.trackLevel != blNone)
  )

func bumpReason*(release: PackageRelease): string =
  ## What moved the version, said so the line cannot be read as a lie. Below
  ## 1.0.0 a breaking change is cut as a minor, and naming only the level the
  ## commits added up to would describe a bump that did not happen.
  if release.cutsFirstStable:
    "stable"
  elif release.cutLevel != release.level:
    $release.cutLevel & ", " & $release.level & " held below 1.0.0"
  else:
    $release.cutLevel

func releaseLabelFor*(projectWorkspace: Workspace, release: PackageRelease): string =
  if projectWorkspace.releasesPackagesApart(): release.name else: "version"

func releaseTagFor(
    projectWorkspace: Workspace, packageName: string, version: SemVer
): string =
  if projectWorkspace.releasesPackagesApart():
    packageName & "-v" & $version
  else:
    "v" & $version

proc changelogPathFor(repoRoot: string, package: WorkspacePackage): string =
  ## An independently versioned package keeps its changelog next to its
  ## manifest, since its version moves on its own schedule. Sibling manifests
  ## resolve to the same path and therefore share one changelog.
  if package.rootDirectory.len == 0:
    repoRoot / ChangelogName
  else:
    repoRoot / package.rootDirectory / ChangelogName

proc changelogPackageLabelFor(
    repoRoot: string, projectWorkspace: Workspace, package: WorkspacePackage
): string =
  ## Packages sharing a changelog have to name themselves in it: a bare version
  ## would not say which of them moved. A package with a changelog of its own
  ## keeps the plain `## [1.2.0]` heading.
  let changelogPath = changelogPathFor(repoRoot, package)
  for other in projectWorkspace.packages:
    if other.name != package.name and changelogPathFor(repoRoot, other) == changelogPath:
      return package.name
  ""

proc releasedChangelogFor*(
    repoRoot: string, projectWorkspace: Workspace, requestedPackageName: Option[string]
): Result[tuple[path, packageLabel: string], string] =
  ## Where a package's released sections were written, and the name their
  ## headings carry: the same file and label `bump` used for them.
  case projectWorkspace.strategy
  of wsFixed:
    if requestedPackageName.isSome:
      return err(
        "workspace strategy is 'fixed', so every package shares the one changelog at the repository root. Drop the package argument, or set strategy = independent."
      )
    ok((repoRoot / ChangelogName, ""))
  of wsIndependent:
    let package =
      if requestedPackageName.isSome:
        ?projectWorkspace.findPackage(requestedPackageName.get)
      elif projectWorkspace.packages.len == 1:
        projectWorkspace.packages[0]
      else:
        return err(
          "packages are versioned independently, so name the one whose changelog to read: " &
            projectWorkspace.packageNames().join(", ")
        )
    ok(
      (
        changelogPathFor(repoRoot, package),
        changelogPackageLabelFor(repoRoot, projectWorkspace, package),
      )
    )

func claimedBy[T: ChangeEntry | SkippedCommit](
    entries: seq[T], package: WorkspacePackage
): seq[T] =
  entries.filterIt(
    package.name in it.affectedPackages or
    # Before a workspace gains a second package, a lone auto-detected
    # manifest is named `root` (package.json has no name in its filename).
    # Accept those historical changes for whichever package now sits at the
    # repo root so the boundary is not lost on transition.
    (package.rootDirectory.len == 0 and "root" in it.affectedPackages)
  )

proc taggableVersion(manifests: seq[ProjectManifest]): Option[SemVer] =
  ## The version to advise tagging, and nothing at all when there is none worth
  ## advising. A prerelease is no record of a release that happened, and a
  ## manifest nobody can read a version out of is the next complaint `bump`
  ## makes on its own - neither is a reason for a refusal to fail instead of
  ## being printed.
  for manifest in manifests:
    let version = readVersion(manifest)
    if version.isOk and not version.value.isPrerelease():
      return some(version.value)
  none(SemVer)

func advisedTagFor(naming: ReleaseNaming, advisedVersion: Option[SemVer]): string =
  ## The tag prefix comes from the naming rather than the package name: a lone
  ## package is released as `v1.2.3`, and advising `pkg-v1.2.3` would hand back
  ## a tag nothing recognises.
  naming.tagPrefix & (
    if advisedVersion.isSome():
      $advisedVersion.get
    else:
      "<version>"
  )

type MissingReleaseAdvice* = object
  ## What gives a package with no release tag in HEAD's history one. In a
  ## shallow clone the tag is far more likely cut off than never made:
  ## `actions/checkout` fetches one commit and no tags.
  shallowClone*: bool
  command*: string

proc missingReleaseAdvice*(
    repoRoot: string, naming: ReleaseNaming, manifests: seq[ProjectManifest]
): Result[MissingReleaseAdvice, string] =
  if ?gitIsShallow(repoRoot):
    ok(
      MissingReleaseAdvice(shallowClone: true, command: "git fetch --unshallow --tags")
    )
  else:
    ok(
      MissingReleaseAdvice(
        command: "git tag " & advisedTagFor(naming, taggableVersion(manifests))
      )
    )

func lacksReleaseTag*(naming: ReleaseNaming): string =
  if naming.packageName.len > 0:
    "package '" & naming.packageName & "' has no release tag in this branch's history"
  else:
    "this repository has no release tag in this branch's history"

func noReleaseToBuildOn(
    naming: ReleaseNaming, track: Track, advice: MissingReleaseAdvice
): string =
  ## One refusal with three faces. A shallow clone may only be missing the tag.
  ## On a track there is no release to measure the prerelease from; off one the
  ## manifest's version is itself the only record of an untagged history, so
  ## bumping it would charge for those changes twice.
  let rest =
    if advice.shallowClone:
      "but this is a shallow clone, so the tag may only be missing from it. Fetch the full history (`" &
        advice.command & "`, or `fetch-depth: 0` in actions/checkout), then bump again."
    elif track.hasTrack:
      "so a prerelease on track '" & track.name &
        "' has nothing to be based on. Tag the release it builds on (`" & advice.command &
        "`), then bump again."
    else:
      "so there is nothing to bump from: the version in the manifest already accounts for that history, and releasing from it would count the same changes twice. Tag the version it is already on (`" &
        advice.command & "`), then bump again."
  naming.lacksReleaseTag() & ", " & rest

func alreadyStable(naming: ReleaseNaming, current: SemVer): string =
  ## `--stable` promotes a package to its first stable release, and one that has
  ## had it has nothing left to promote. Refused rather than ignored: a
  ## promotion releases with nothing pending, so a run that quietly did nothing
  ## would be repeated forever.
  let named =
    if naming.packageName.len > 0:
      "package '" & naming.packageName & "' is"
    else:
      "this repository is"
  named & " already at " & $current &
    ", so there is nothing for `--stable` to promote. Drop it: from 1.0.0 on the commits decide the version."

func cutsFirstStable(intent: StableIntent, current, base: SemVer): bool =
  ## Whether this release is the package's first stable one, or a prerelease of
  ## it.
  ##
  ## Asked of the manifest and of the release behind it at once. Once
  ## `1.0.0-rc.1` is written the promotion has happened, but until 1.0.0 is
  ## *tagged* the base is still the 0.x before it - and bumping that base would
  ## walk the version back down to 0.9.4 halfway through the cycle. So the cut
  ## stays pinned to 1.0.0 for the whole of it: every further iteration of the
  ## track, and the release that ends it. Once 1.0.0 is tagged the base is
  ## stable too and this goes quiet by itself, which is why `--stable` need only
  ## be said once.
  if current.isStable():
    return not base.isStable()
  intent != siNone

func baseVersionFor(sinceRelease: PendingChanges, manifestVersion: SemVer): SemVer =
  ## What to bump from.
  ##
  ## The manifest, as long as it holds a release - which is every case there
  ## was before tracks, and the first prerelease after a release too. Once it
  ## holds a prerelease it cannot serve: `1.2.0-alpha.3` already *is* the
  ## result of bumping the release behind it, so bumping it again would pay for
  ## the same minor twice, and coming off the track would give 1.2.1 where
  ## 1.2.0 was meant.
  ##
  ## That leaves the release the walk stopped at, and nothing else will do.
  ## Taking the prerelease's own core would drift the version upward once per
  ## iteration; taking 0.0.0 would quietly rewrite a 3.4.5 project downwards.
  ##
  ## There is always one to take: a walk that met no version at all is refused
  ## before a version is ever planned.
  if not manifestVersion.isPrerelease():
    return manifestVersion
  sinceRelease.boundaryVersion.get.core

proc planVersion(
    repoRoot: string,
    naming: ReleaseNaming,
    currentConfig: NimverConfig,
    track: Track,
    package: WorkspacePackage,
    intent: StableIntent,
    release: var PackageRelease,
    snapshots: var SnapshotCache,
    effects: var Effects,
): Result[void, string] =
  ## The two walks a version needs, and what each answers. Off a track they are
  ## the same walk: the boundaries coincide, so there is nothing to ask twice.
  let notesBoundary = if track.hasTrack: vbTrackIteration else: vbRelease
  let notes =
    ?pendingChanges(repoRoot, currentConfig, naming, snapshots, effects, notesBoundary)
  release.entries = notes.entries.claimedBy(package)
  release.skipped = notes.skipped.claimedBy(package)
  release.trackLevel = highestBumpLevel(release.entries)

  let sinceRelease =
    if track.hasTrack:
      ?pendingChanges(repoRoot, currentConfig, naming, snapshots, effects, vbRelease)
    else:
      notes
  # Before releasability: having a release behind you is a property of the
  # repository, not of what happens to be pending. Asked the other way round, a
  # repository of nothing but `chore:` commits would report nothing to bump and
  # then refuse the moment a `feat:` landed.
  if sinceRelease.boundaryVersion.isNone():
    let advice = ?missingReleaseAdvice(repoRoot, naming, package.manifests)
    release.advisedCommand = advice.command
    release.refusal = noReleaseToBuildOn(naming, track, advice)
    return ok()
  release.level = highestBumpLevel(sinceRelease.entries.claimedBy(package))

  # Read before releasability for the same reason as the boundary above:
  # `--stable` releases with nothing pending, and a package that is already
  # stable has to be refused whether or not anything is waiting.
  release.current = ?currentVersion(package)
  let base = baseVersionFor(sinceRelease, release.current)
  if intent == siRequested and release.current.isStable():
    return err(alreadyStable(naming, release.current))
  release.cutsFirstStable = cutsFirstStable(intent, release.current, base)
  release.cutLevel =
    if release.cutsFirstStable:
      blMajor
    else:
      heldBelowStable(release.level, release.current)
  if not release.isReleasable():
    return ok()

  let core =
    if release.cutsFirstStable:
      FirstStableVersion
    else:
      bump(base, release.cutLevel)
  release.next =
    if track.hasTrack:
      core.onTrack(track.name, ?nextIteration(repoRoot, naming, core))
    else:
      core
  ok()

proc planRelease*(
    repoRoot: string,
    projectWorkspace: Workspace,
    currentConfig: NimverConfig,
    package: WorkspacePackage,
    snapshots: var SnapshotCache,
    effects: var Effects,
    track = noTrack(),
    promoteToStable = false,
): Result[PackageRelease, string] =
  ## Every package reads its own stretch of history, ending at its own last
  ## release. A change touching two packages is therefore counted once for
  ## each, however far apart the two last went out - which is the whole point
  ## of releasing them independently.
  var release = PackageRelease(name: package.name, manifests: package.manifests)
  let naming =
    newReleaseNaming(package.name, projectWorkspace.releasesPackagesApart(), track)
  ?planVersion(
    repoRoot,
    naming,
    currentConfig,
    track,
    package,
    stableIntent(promoteToStable, track),
    release,
    snapshots,
    effects,
  )
  if not release.isReleasable():
    return ok(release)

  release.section = buildSection(
    release.next,
    release.entries,
    changelogPackageLabelFor(repoRoot, projectWorkspace, package),
  )
  release.changelogPath = changelogPathFor(repoRoot, package)
  release.tag = releaseTagFor(projectWorkspace, package.name, release.next)
  ok(release)

proc fixedReleaseNaming(projectWorkspace: Workspace, track: Track): ReleaseNaming =
  ## One version for the whole repository, so one stretch of history behind it.
  ## A lone package's name is still worth knowing: the namespaced tags it wrote
  ## while the workspace had siblings end the range too.
  let survivingName =
    if projectWorkspace.packages.len == 1:
      projectWorkspace.packages[0].name
    else:
      ""
  newReleaseNaming(survivingName, namespaced = false, track = track)

proc sharedCurrentVersion(packages: seq[WorkspacePackage]): Result[SemVer, string] =
  ## The one version a fixed workspace is on. Manifests that disagree have to be
  ## reconciled by hand: picking one of them would silently move the others.
  let shared = ?currentVersion(packages[0])
  for package in packages[1 .. ^1]:
    let packageVersion = ?currentVersion(package)
    if packageVersion != shared:
      return err(
        "Fixed workspace manifests must have the same version: package '" &
          packages[0].name & "' is " & $shared & ", package '" & package.name & "' is " &
          $packageVersion
      )
  ok(shared)

proc planFixedRelease*(
    repoRoot: string,
    projectWorkspace: Workspace,
    currentConfig: NimverConfig,
    snapshots: var SnapshotCache,
    effects: var Effects,
    track = noTrack(),
    promoteToStable = false,
): Result[PackageRelease, string] =
  ## The whole repository moving at once: one version across every manifest, one
  ## changelog section at the repository root, one tag - and therefore one
  ## track, whatever any package might have asked for.
  var release =
    PackageRelease(manifests: projectWorkspace.packages.mapIt(it.manifests).concat())
  let naming = fixedReleaseNaming(projectWorkspace, track)
  let notesBoundary = if track.hasTrack: vbTrackIteration else: vbRelease
  let notes =
    ?pendingChanges(repoRoot, currentConfig, naming, snapshots, effects, notesBoundary)
  release.entries = notes.entries
  release.skipped = notes.skipped
  release.trackLevel = highestBumpLevel(release.entries)

  let sinceRelease =
    if track.hasTrack:
      ?pendingChanges(repoRoot, currentConfig, naming, snapshots, effects, vbRelease)
    else:
      notes
  if sinceRelease.boundaryVersion.isNone():
    let advice = ?missingReleaseAdvice(repoRoot, naming, release.manifests)
    release.advisedCommand = advice.command
    release.refusal = noReleaseToBuildOn(naming, track, advice)
    return ok(release)
  release.level = highestBumpLevel(sinceRelease.entries)

  let intent = stableIntent(promoteToStable, track)
  release.current = ?sharedCurrentVersion(projectWorkspace.packages)
  let base = baseVersionFor(sinceRelease, release.current)
  if intent == siRequested and release.current.isStable():
    return err(alreadyStable(naming, release.current))
  release.cutsFirstStable = cutsFirstStable(intent, release.current, base)
  release.cutLevel =
    if release.cutsFirstStable:
      blMajor
    else:
      heldBelowStable(release.level, release.current)
  if not release.isReleasable():
    return ok(release)

  let core =
    if release.cutsFirstStable:
      FirstStableVersion
    else:
      bump(base, release.cutLevel)
  release.next =
    if track.hasTrack:
      core.onTrack(track.name, ?nextIteration(repoRoot, naming, core))
    else:
      core
  release.section = buildSection(release.next, release.entries)
  release.changelogPath = repoRoot / ChangelogName
  release.tag = releaseTagFor(projectWorkspace, release.name, release.next)
  ok(release)

proc releaseNamingsFor*(
    projectWorkspace: Workspace, requestedPackageName: Option[string]
): Result[seq[tuple[packageName: string, naming: ReleaseNaming]], string] =
  ## How the releases of each package asked about are named, the way `bump`
  ## named them: every package when none is asked for.
  case projectWorkspace.strategy
  of wsFixed:
    if requestedPackageName.isSome:
      return err(
        "workspace strategy is 'fixed', so every package shares one version. Drop the package argument, or set strategy = independent."
      )
    ok(@[("", fixedReleaseNaming(projectWorkspace, noTrack()))])
  of wsIndependent:
    let packages =
      if requestedPackageName.isSome:
        @[?projectWorkspace.findPackage(requestedPackageName.get)]
      else:
        projectWorkspace.packages
    let apart = projectWorkspace.releasesPackagesApart()
    ok(packages.mapIt((it.name, newReleaseNaming(it.name, apart))))

proc changelogWrites*(releases: seq[PackageRelease]): seq[ChangelogWrite] =
  var writeIndexByPath = initTable[string, int]()
  for release in releases:
    if writeIndexByPath.hasKey(release.changelogPath):
      result[writeIndexByPath[release.changelogPath]].text.add("\n" & release.section)
    else:
      writeIndexByPath[release.changelogPath] = result.len
      result.add(ChangelogWrite(path: release.changelogPath, text: release.section))

proc releaseCommitSubject*(
    projectWorkspace: Workspace, releases: seq[PackageRelease]
): string =
  ## Releasing several independently versioned packages has no single version
  ## to name, so the subject lists the tags the commit is about to carry.
  if releases.len != 1:
    "version: " & releases.mapIt(it.tag).join(", ")
  elif projectWorkspace.releasesPackagesApart():
    "version(" & releases[0].name & "): v" & $releases[0].next
  else:
    "version: v" & $releases[0].next
