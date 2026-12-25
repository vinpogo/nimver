import std/[algorithm, options, sequtils, sets, strutils, tables]
import ./changes
import ./commitparser
import ./config
import ./effects
import ./gitutils
import ./adapters/manifest
import results
import ./semver
import ./track
import ./workspace

type
  ReleaseNaming* = object
    ## How releases of one package are named, which is also how they are
    ## recognised when reading back: `bump` writes these tags and subjects.
    tagPrefix*: string
      ## `v` on its own, or `<package>-v` when several packages are released apart.
    packageName*: string ## Empty when releases are not namespaced by package.
    legacyPrefix*: string
      ## The alternative prefix accepted alongside `tagPrefix` to survive a
      ## workspace shape change:
      ## - namespaced package: set to `v` so flat-era tags are still found
      ##   after the workspace gains a second package.
      ## - flat package: set to `<name>-v` so namespaced-era tags are still
      ##   found after the workspace drops back to a single package.
      ## Empty when no shape change has occurred.
    track*: Track
      ## The track the version being cut is on, which decides what bounds its
      ## changelog. Empty for a release.

  VersionBoundary* = enum
    ## Which versions end a range. Known before the range is read, so reading
    ## it never has to keep two answers at once.
    vbRelease ## Only releases; prerelease tags are passed over.
    vbTrackIteration
      ## The prereleases cut on the naming's track for a version not released
      ## yet, so a prerelease lists what is new on its own track since the one
      ## before it. The releases when there are none.

  SkippedCommit* = object
    ## A commit that touched a package but carries a type the config it was
    ## made under does not know, so no release counts it.
    hash*: string
    commitType*: string
    affectedPackages*: seq[string]

  Snapshot* = object
    ## How the repository was set up at some commit: what the types map to, and
    ## which packages a changed file can belong to.
    config: NimverConfig
    workspace: Workspace
    foreign: bool
      ## The commit's tree holds none of the project's manifests: it came in
      ## through a merge from another repository's history, a `git subtree`
      ## mirror's say, and is none of the project's changes.

  SnapshotCache* = object
    ## How the repository stood at each commit a run has read. A run walks the
    ## same commits once for every package it plans, and twice on a track.
    byCommit: Table[string, ref Snapshot]

proc newSnapshot*(config: NimverConfig, workspace: Workspace): Snapshot =
  Snapshot(config: config, workspace: workspace)

proc newReleaseNaming*(
    packageName: string, namespaced: bool, track = noTrack()
): ReleaseNaming =
  if namespaced:
    ReleaseNaming(
      tagPrefix: packageName & "-v",
      packageName: packageName,
      legacyPrefix: "v",
      track: track,
    )
  else:
    ReleaseNaming(
      tagPrefix: "v",
      packageName: "",
      legacyPrefix:
        if packageName.len > 0:
          packageName & "-v"
        else:
          "",
      track: track,
    )

func carriesPrefix(tagName, prefix: string): bool =
  ## `v1.2.0` and `web-v1.2.0` carry theirs; `verify-fix` and `webhooks` do
  ## not, hence the digit.
  prefix.len > 0 and tagName.len > prefix.len and tagName.startsWith(prefix) and
    tagName[prefix.len].isDigit()

func versionPart(naming: ReleaseNaming, tagName: string): Option[string] =
  ## What follows this package's tag prefix, when the tag carries one.
  for prefix in [naming.tagPrefix, naming.legacyPrefix]:
    if tagName.carriesPrefix(prefix):
      return some(tagName[prefix.len .. ^1])
  none(string)

func tagVersion(naming: ReleaseNaming, tagName: string): Option[SemVer] =
  ## The version a tag names, when it names one at all. `v1.0`, `v2` and
  ## `v20240101` carry this package's prefix and a digit and still yield
  ## nothing: nimver did not write them, and it cannot say which
  ## `major.minor.patch` they stand for.
  let written = naming.versionPart(tagName)
  if written.isNone():
    return none(SemVer)
  let version = parseSemVer(written.get)
  if version.isErr:
    return none(SemVer)
  some(version.value)

proc snapshotAt(
    repoRoot, revision: string, currentConfig: NimverConfig, effects: var Effects
): Result[Snapshot, string] =
  ## How the repository stood at a commit, read from that commit's own tree.
  ##
  ## Commits made before nimver was set up - or carrying a config that no
  ## longer parses, which a release is not the place to give up over - are read
  ## under the configuration as it is now.
  var snapshot = Snapshot(config: currentConfig)
  let contents = ?gitFileAtRevision(repoRoot, revision, ConfigRelPath)
  if contents.isSome():
    let config = parseConfig(contents.get, revision & ":" & ConfigRelPath)
    if config.isOk:
      snapshot.config = config.value
    else:
      effects.add(
        warn(
          "nimver: keeping the current configuration for " & revision[0 ..< 8] & ": " &
            config.error
        )
      )

  var detectedManifestNames: seq[string] = @[]
  if snapshot.config.packages.len == 0:
    detectedManifestNames = rootManifestNames(?gitRootEntryNames(repoRoot, revision))
  snapshot.workspace = workspaceLayout(repoRoot, snapshot.config, detectedManifestNames)
  snapshot.foreign =
    if snapshot.config.packages.len == 0:
      detectedManifestNames.len == 0
    else:
      (
        ?gitPathsAtRevision(
          repoRoot,
          revision,
          snapshot.workspace.packages.mapIt(it.manifestRelativePaths).concat(),
        )
      ).len == 0
  ok(snapshot)

proc changesTheSetup(snapshot: Snapshot, record: CommitRecord): bool =
  ## Whether a commit is one the snapshot has to be re-read after. Reading it
  ## per commit would mean a couple of `git` calls each, which is most of the
  ## time a release spends; the config and the manifests change rarely, and a
  ## commit that changes none of them cannot have changed how its parent is
  ## read.
  for path in record.changedPaths:
    if path == ConfigRelPath:
      return true
    if snapshot.config.packages.len == 0:
      # Only a root entry can be part of the root listing.
      if '/' notin path and rootManifestNames(@[path]).len > 0:
        return true
    elif snapshot.workspace.packages.anyIt(path in it.manifestRelativePaths):
      return true
  false

proc at(
    snapshots: var SnapshotCache,
    repoRoot, revision: string,
    currentConfig: NimverConfig,
    effects: var Effects,
): Result[ref Snapshot, string] =
  if revision notin snapshots.byCommit:
    let snapshot = new Snapshot
    snapshot[] = ?snapshotAt(repoRoot, revision, currentConfig, effects)
    snapshots.byCommit[revision] = snapshot
  ok(snapshots.byCommit[revision])

proc carryOver(
    snapshots: var SnapshotCache, record: CommitRecord, snapshot: ref Snapshot
) =
  ## A commit that left the setup alone is read the way its parent is. Kept
  ## for every line of history at once: the walk goes by date, so the parent
  ## may come up only after commits of other branches.
  if record.parentHash.len > 0 and not snapshot[].changesTheSetup(record):
    discard snapshots.byCommit.hasKeyOrPut(record.parentHash, snapshot)

proc changeFor*(
    snapshot: Snapshot, record: CommitRecord, skipped: var seq[SkippedCommit]
): Result[Option[ChangeEntry], string] =
  ## The change a commit stands for, or nothing when it is not one: an
  ## `ignore`d type, a message that is not a Conventional Commit, or a commit
  ## touching no package's files. A type the config does not know is added to
  ## `skipped` instead, so whoever reads the change for one package can say so
  ## for that package alone.
  let parsed = parseCommitMessage(record.message)
  if parsed.isErr:
    # Silent on purpose. Merges are already left out, and what is left is
    # history from before the hook was installed or from around it - not
    # something a release can do anything about.
    return ok(none(ChangeEntry))

  let maybeLevel = validateAndLookup(snapshot.config, parsed.value)
  if maybeLevel == some(blIgnore):
    return ok(none(ChangeEntry))

  let affected = ?affectedPackageNames(snapshot.workspace, record.changedPaths)
  if affected.len == 0:
    return ok(none(ChangeEntry))
  if isNone(maybeLevel):
    skipped.add(
      SkippedCommit(
        hash: record.hash,
        commitType: parsed.value.commitType,
        affectedPackages: affected,
      )
    )
    return ok(none(ChangeEntry))

  ok(
    some(
      ChangeEntry(
        hash: record.hash,
        commitType: parsed.value.commitType,
        scope: parsed.value.scope,
        bumpLevel: maybeLevel.get,
        breaking: parsed.value.breaking,
        affectedPackages: affected,
        message: parsed.value.rawMessage,
        releaseNote: parsed.value.releaseNote,
        breakingNote: parsed.value.breakingNote,
      )
    )
  )

type
  VersionTag = object
    commit: string
    version: SemVer
    ownPrefix: bool
      ## Carries the naming's own prefix rather than its legacy one. A workspace
      ## shape change can leave both kinds standing side by side.

  VersionRange = object
    records: seq[CommitRecord] ## Newest first by date.
    boundaryVersion: Option[SemVer]

  PendingChanges* = object
    entries*: seq[ChangeEntry] ## Oldest first - the order a changelog reads in.
    skipped*: seq[SkippedCommit] ## Oldest first, like `entries`.
    boundaryVersion*: Option[SemVer]
      ## The release the changes are measured from, and the only thing a base
      ## may be taken from - whichever `boundary` ended the range. None means
      ## HEAD contains no release of this package at all, and there is nothing
      ## to guess one from.

proc versionTagsIn(
    repoRoot: string, naming: ReleaseNaming, revision: string
): Result[seq[VersionTag], string] =
  ## This package's version tags that `revision` contains. A tag nimver cannot
  ## read a `major.minor.patch` out of is none of them: bounding a range on it
  ## would only leave a base to be guessed at, and a repository marked with
  ## nothing else is refused rather than released from the beginning of time.
  var versionTags: seq[VersionTag] = @[]
  for commit, tagNames in ?gitTagsByCommit(repoRoot, mergedInto = revision):
    for tagName in tagNames:
      let version = naming.tagVersion(tagName)
      if version.isSome():
        versionTags.add(
          VersionTag(
            commit: commit,
            version: version.get,
            ownPrefix: tagName.carriesPrefix(naming.tagPrefix),
          )
        )
  ok(versionTags)

proc newestOf(
    repoRoot: string, versionTags: seq[VersionTag]
): Result[seq[VersionTag], string] =
  ## Those of `versionTags` no other of them contains: the last one on each line
  ## of history. Everything the rest contain, these contain too.
  let newestCommits = (
    ?gitIndependentCommits(repoRoot, versionTags.mapIt(it.commit).deduplicate())
  ).toHashSet()
  ok(versionTags.filterIt(it.commit in newestCommits))

func outranks(candidate, incumbent: VersionTag): bool =
  if candidate.ownPrefix != incumbent.ownPrefix:
    candidate.ownPrefix
  else:
    cmpCore(candidate.version, incumbent.version) > 0

func baseAmong(newestReleases: seq[VersionTag]): Option[SemVer] =
  ## Usually there is one to choose from. Two lines that each released - a
  ## maintenance branch's hotfix merged back - leave the higher version, and a
  ## tag under the naming's own prefix wins over a legacy one.
  var maybeBase: Option[VersionTag]
  for release in newestReleases:
    if maybeBase.isNone() or release.outranks(maybeBase.get):
      maybeBase = some(release)
  maybeBase.map(
    proc(release: VersionTag): SemVer =
      release.version
  )

proc unreleasedSince(
    repoRoot: string, naming: ReleaseNaming, boundary: VersionBoundary
): Result[VersionRange, string] =
  ## Every commit HEAD contains that no version ending the range does.
  ##
  ## Asked of the graph, never of dates. A branch merged after a release
  ## brings commits older than that release's own, and they are no less
  ## unreleased for it.
  ##
  ## On a track, a prerelease ends the range only while the version it heads
  ## for is unreleased. Once a release at or past it is merged in, it is the
  ## prerelease of something that already went out, and the commits it shipped
  ## are listed again under the version that now heads for the next one. Only
  ## the naming's own track counts: a track is a channel, and its notes say
  ## what is new on it, whatever another channel shipped first.
  let versionTags = ?versionTagsIn(repoRoot, naming, "HEAD")
  let newestReleases =
    ?newestOf(repoRoot, versionTags.filterIt(not it.version.isPrerelease()))
  let maybeBase = baseAmong(newestReleases)

  var bounds = newestReleases
  if boundary == vbTrackIteration and maybeBase.isSome():
    let iterations = versionTags.filterIt(
      it.version.isPrerelease() and it.version.track == naming.track.name and
        cmpCore(it.version, maybeBase.get) > 0
    )
    if iterations.len > 0:
      bounds = ?newestOf(repoRoot, iterations)

  ok(
    VersionRange(
      records: ?gitCommitsIn(repoRoot, "HEAD", bounds.mapIt(it.commit).deduplicate()),
      boundaryVersion: maybeBase,
    )
  )

proc pendingChanges*(
    repoRoot: string,
    currentConfig: NimverConfig,
    naming: ReleaseNaming,
    snapshots: var SnapshotCache,
    effects: var Effects,
    boundary = vbRelease,
): Result[PendingChanges, string] =
  ## Every change no version of the package `naming` describes went out with,
  ## oldest first - the order a changelog section reads in.
  ##
  ## With no release in HEAD's history the range is the whole of it and
  ## `boundaryVersion` stays empty, which is no release anyone can plan: the
  ## version in the manifest already accounts for that history, so the planner
  ## refuses rather than counting it a second time. A repository adopting
  ## nimver says where its past ends by tagging the version it is already on.
  ##
  ## Nothing subtler than tags on purpose. Cutting the range at, say, the
  ## commit that introduced `.nimver/config.ini` reads well until a rebase
  ## reorders that commit past its neighbours, at which point the changes
  ## behind it disappear from the release without a word.
  ##
  ## `boundary` is what a track changes: off one, only releases end the range,
  ## so a release covers the whole cycle its prereleases were cut in.
  let versionRange = ?unreleasedSince(repoRoot, naming, boundary)

  var newestFirst: seq[ChangeEntry] = @[]
  var skippedNewestFirst: seq[SkippedCommit] = @[]
  for record in versionRange.records:
    let snapshot = ?snapshots.at(repoRoot, record.hash, currentConfig, effects)
    if not snapshot.foreign:
      let change = ?snapshot[].changeFor(record, skippedNewestFirst)
      if change.isSome():
        newestFirst.add(change.get())
    snapshots.carryOver(record, snapshot)

  ok(
    PendingChanges(
      entries: newestFirst.reversed(),
      skipped: skippedNewestFirst.reversed(),
      boundaryVersion: versionRange.boundaryVersion,
    )
  )

proc releasedVersions*(
    repoRoot: string, naming: ReleaseNaming
): Result[seq[SemVer], string] =
  ## Every version of the package HEAD holds a tag of, newest first: the ones
  ## its history is measured from, so a tag on another branch is not among them.
  var versions: seq[SemVer] = @[]
  for versionTag in ?versionTagsIn(repoRoot, naming, "HEAD"):
    if versionTag.version notin versions:
      versions.add(versionTag.version)
  ok(versions.sorted(cmpVersion, Descending))

proc nextIteration*(
    repoRoot: string, naming: ReleaseNaming, core: SemVer
): Result[int, string] =
  ## One past the highest iteration this package has already cut on this track
  ## at this core version.
  ##
  ## Every tag is scanned, not only those behind HEAD: a tag name is a
  ## repository-wide resource, and `git tag` refusing a name it already knows
  ## would fail after the release commit was made, leaving a moved manifest
  ## behind an untagged commit. Both prefixes count, so numbering stays
  ## continuous across a workspace shape change.
  var iteration = 1
  for _, tagNames in ?gitTagsByCommit(repoRoot):
    for tagName in tagNames:
      let version = naming.tagVersion(tagName)
      if version.isNone():
        continue
      if version.get.track == naming.track.name and version.get.core == core:
        iteration = max(iteration, version.get.iteration + 1)
  ok(iteration)
