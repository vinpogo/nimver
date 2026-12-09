## End-to-end tests for release tracks, driving real repositories.
##
## Four rules decide every version a track produces, and each is easy to
## confuse with its neighbours, so each gets a test of its own before the long
## story that exercises them together.

import std/[os, strutils, unittest]
import ./support

suite "the rules a track's version follows":
  test "entering a track is not itself a bump":
    # The version is re-derived from the commits every time, so a lone `fix`
    # after a release is a patch, whatever track it goes out on.
    let dir = freshReleasedRepo("track-entering-is-no-bump")
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "a.txt", "hi", "fix: a")

    check run("nimver bump", dir).code == 0
    check "v1.1.1-alpha.1" in tags(dir)
    check manifestVersion(dir, "pkg.nimble") == "1.1.1-alpha.1"

  test "levels do not accumulate: a second feat moves the iteration, not the core":
    # The range since the last release is [feat, feat], whose highest level is
    # still minor. A core of 1.3.0 would mean levels adding up, which they do
    # not.
    let dir = freshReleasedRepo("track-levels-do-not-stack")
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "a.txt", "hi", "feat: a")
    check run("nimver bump", dir).code == 0
    check "v1.2.0-alpha.1" in tags(dir)

    discard commitFile(dir, "b.txt", "hi", "feat: b")
    check run("nimver bump", dir).code == 0
    check "v1.2.0-alpha.2" in tags(dir)
    check "v1.3.0-alpha.1" notin tags(dir)

  test "changing track keeps the core and restarts the iteration":
    let dir = freshReleasedRepo("track-change-restarts")
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check run("nimver bump", dir).code == 0
    discard commitFile(dir, "b.txt", "hi", "fix: b")
    check run("nimver bump", dir).code == 0
    check "v1.1.1-alpha.2" in tags(dir)

    check setTrack(dir, "enter beta").code == 0
    discard commitFile(dir, "c.txt", "hi", "fix: c")
    check run("nimver bump", dir).code == 0
    check "v1.1.1-beta.1" in tags(dir)

    # The first beta is what is new on beta: everything since the release,
    # whatever alpha shipped first.
    let changelog = readFile(dir / "CHANGELOG.md")
    let betaSection = changelog.split("## [1.1.1-beta.1]")[1].split("## [")[0]
    for subject in ["fix: a", "fix: b", "fix: c"]:
      check subject in betaSection

    discard commitFile(dir, "d.txt", "hi", "fix: d")
    check run("nimver bump", dir).code == 0
    let secondBeta =
      readFile(dir / "CHANGELOG.md").split("## [1.1.1-beta.2]")[1].split("## [")[0]
    check "fix: d" in secondBeta
    check "fix: c" notin secondBeta

  test "the base is the last release, not the manifest":
    # At 1.1.1-alpha.1 the manifest's core is already the result of bumping
    # 1.1.0. Bumping it again would pay for the same patch twice.
    let dir = freshReleasedRepo("track-base-is-the-tag")
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check run("nimver bump", dir).code == 0
    discard commitFile(dir, "b.txt", "hi", "fix: b")
    check run("nimver bump", dir).code == 0

    check "v1.1.1-alpha.2" in tags(dir)
    check "v1.1.2-alpha.1" notin tags(dir)

suite "a track from end to end":
  test "alpha, then beta, then the release that covers the whole cycle":
    let dir = freshReleasedRepo("track-full-story")
    check setTrack(dir, "enter alpha").code == 0

    discard commitFile(dir, "a.txt", "hi", "feat: a")
    check run("nimver bump", dir).code == 0
    check "v1.2.0-alpha.1" in tags(dir)
    check "## [1.2.0-alpha.1]" in readFile(dir / "CHANGELOG.md")

    discard commitFile(dir, "b.txt", "hi", "fix: b")
    check run("nimver bump", dir).code == 0
    check "v1.2.0-alpha.2" in tags(dir)

    discard commitFile(dir, "c.txt", "hi", "feat!: c")
    check run("nimver bump", dir).code == 0
    check "v2.0.0-alpha.1" in tags(dir) # the core moved, so the iteration restarts

    check setTrack(dir, "enter beta").code == 0
    discard commitFile(dir, "d.txt", "hi", "fix: d")
    check run("nimver bump", dir).code == 0
    check "v2.0.0-beta.1" in tags(dir)

    check setTrack(dir, "exit").code == 0
    check run("nimver bump", dir).code == 0
    check "v2.0.0" in tags(dir)
    check manifestVersion(dir, "pkg.nimble") == "2.0.0"

    # The release covers the cycle, not just what came after the last beta.
    let changelog = readFile(dir / "CHANGELOG.md")
    let releaseSection = changelog.split("## [2.0.0]")[1].split("## [")[0]
    for subject in ["feat: a", "fix: b", "feat!: c", "fix: d"]:
      check subject in releaseSection

  test "nothing to bump when the only change on the track moves nothing":
    let dir = freshReleasedRepo("track-nothing-to-bump")
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "a.txt", "hi", "feat: a")
    check run("nimver bump", dir).code == 0

    discard commitFile(dir, "b.txt", "hi", "docs: b")
    let output = run("nimver bump", dir).output
    check "Nothing to bump" in output
    check tags(dir).len == 3

suite "a track needs a release to build on":
  test "a repository with no release tag is warned on entering, and refused on the bump":
    let dir = freshRepo("track-without-a-release")
    discard run("git tag -d v1.0.0", dir)
    let entered = setTrack(dir, "enter alpha")
    check entered.code == 0
    check "no release tag" in entered.output
    check "git tag v1.0.0" in entered.output

    discard commitFile(dir, "a.txt", "hi", "feat: a")
    let refused = run("nimver bump", dir)
    check refused.code != 0
    check "no release tag" in refused.output
    check "git tag v1.0.0" in refused.output
      # not `pkg-v1.0.0`, which is not this repo's shape

  test "a shallow clone is warned to fetch the full history on entering":
    let dir = freshShallowClone("track-shallow")
    let entered = setTrack(dir, "enter alpha")
    check entered.code == 0
    check "shallow clone" in entered.output
    check "git fetch --unshallow --tags" in entered.output
    check "git tag" notin entered.output

  test "what a refused bump said before refusing is still said, and first":
    let dir = freshRepo("track-warning-before-refusal")
    discard run("git tag -d v1.0.0", dir)
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "a.txt", "hi", "feat: a")

    let refused = run("nimver bump", dir)
    check refused.code != 0
    let warned = refused.output.find("releasing on track 'alpha'")
    check warned >= 0
    check warned < refused.output.find("no release tag")

  test "a prerelease manifest leaves no version to advise tagging":
    # Once the first prerelease is written the manifest is no record of
    # anything that went out, so the advice has to fall back to a placeholder.
    let dir = freshRepo("track-prerelease-manifest-no-advice")
    discard run("git tag -d v1.0.0", dir)
    check setTrack(dir, "enter alpha").code == 0
    writeFile(dir / "pkg.nimble", "version = \"1.1.0-alpha.1\"\n")
    discard commitFile(dir, "a.txt", "hi", "fix: b")

    let refused = run("nimver bump", dir)
    check refused.code != 0
    check "track 'alpha'" in refused.output
    check "git tag v<version>" in refused.output

  test "tagging the version it is already on is what fixes it":
    let dir = freshRepo("track-tagging-fixes-it")
    discard run("git tag -d v1.0.0", dir)
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check run("nimver bump", dir).code != 0

    discard run("git tag v1.0.0 HEAD~1", dir)
    check run("nimver bump", dir).code == 0
    check "v1.0.1-alpha.1" in tags(dir)

suite "saying which track you are on":
  test "a fresh repository is on none":
    let dir = freshRepo("track-report-none")
    let output = setTrack(dir, "").output
    check "Not on a track" in output

  test "entering and leaving is visible, and leaves no file behind":
    let dir = freshRepo("track-report-roundtrip")
    check setTrack(dir, "enter alpha").code == 0
    check "On track 'alpha'" in setTrack(dir, "").output
    check fileExists(dir / ".nimver" / "track")

    check setTrack(dir, "exit").code == 0
    check "Not on a track" in setTrack(dir, "").output
    check not fileExists(dir / ".nimver" / "track")

  test "leaving twice is harmless":
    let dir = freshRepo("track-exit-twice")
    check setTrack(dir, "exit").code == 0
    check setTrack(dir, "exit").code == 0

  test "a name that could not be a tag is refused, and nothing is written":
    let dir = freshRepo("track-bad-name")
    for name in ["rc.2", "rc1", "2", "a-b"]:
      let refused = setTrack(dir, "enter " & name)
      check refused.code != 0
      check "may only contain letters" in refused.output
    check not fileExists(dir / ".nimver" / "track")

  test "enter needs a name, and an unknown subcommand is refused":
    let dir = freshRepo("track-usage")
    check setTrack(dir, "enter").code != 0
    check "unknown command 'sideways' for `nimver track`" in
      setTrack(dir, "sideways").output

  test "-p names the package a track is for":
    let dir = freshWorkspaceRepo("track-short-package", strategy = "independent")
    check setTrack(dir, "enter alpha -p web").code == 0
    check "web: track 'alpha'" in setTrack(dir, "").output

  test "--package without a name is refused, and puts nobody on the track":
    let dir = freshWorkspaceRepo("track-empty-package", strategy = "independent")
    let (output, code) = setTrack(dir, "enter alpha --package")
    check code == 1
    check "`--package` needs a <package>" in output
    check not fileExists(dir / ".nimver" / "track")

  test "entering a track does not by itself make anything releasable":
    # The track file is nimver's own bookkeeping. Counted as a change it would
    # land in every changelog under the default sharedChanges.
    let dir = freshReleasedRepo("track-file-is-not-a-change")
    check setTrack(dir, "enter alpha").code == 0
    discard run("git add -A", dir)
    discard run("git commit -q -m \"chore: enter the alpha track\"", dir)
    check "Nothing to bump" in run("nimver bump", dir).output

suite "a track warns while it is on":
  test "bump says so on stderr, dry run included, and stays quiet off the track":
    let dir = freshReleasedRepo("track-warns")
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check "releasing on track" notin pending(dir)

    check setTrack(dir, "enter alpha").code == 0
    let warned = pending(dir)
    check "releasing on track 'alpha'" in warned
    check "nimver track exit" in warned
    check "Would tag v1.1.1-alpha.1" in warned

suite "tracks in an independent workspace":
  test "one package can be on a track while its sibling releases plainly":
    let dir = freshWorkspaceRepo("track-workspace-one", strategy = "independent")
    discard commitFile(dir, "packages/web/a.txt", "hi", "feat: web")
    discard commitFile(dir, "packages/cli/a.txt", "hi", "feat: cli")
    check run("nimver bump", dir).code == 0

    check setTrack(dir, "enter alpha --package web").code == 0
    discard commitFile(dir, "packages/web/b.txt", "hi", "fix: web again")
    discard commitFile(dir, "packages/cli/b.txt", "hi", "fix: cli again")
    check run("nimver bump", dir).code == 0

    check "web-v1.1.1-alpha.1" in tags(dir)
    check "cli-v1.1.1" in tags(dir)

  test "a repo-wide track applies to whoever has no say of their own":
    let dir = freshWorkspaceRepo("track-workspace-default", strategy = "independent")
    discard commitFile(dir, "packages/web/a.txt", "hi", "feat: web")
    discard commitFile(dir, "packages/cli/a.txt", "hi", "feat: cli")
    check run("nimver bump", dir).code == 0

    check setTrack(dir, "enter alpha --package web").code == 0
    check setTrack(dir, "enter beta").code == 0
    discard commitFile(dir, "packages/web/b.txt", "hi", "fix: web again")
    discard commitFile(dir, "packages/cli/b.txt", "hi", "fix: cli again")
    check run("nimver bump", dir).code == 0

    check "web-v1.1.1-alpha.1" in tags(dir) # its own override stands
    check "cli-v1.1.1-beta.1" in tags(dir) # the default reaches the rest

  test "a package can come off the track while the rest stay on":
    let dir = freshWorkspaceRepo("track-workspace-exit-one", strategy = "independent")
    discard commitFile(dir, "packages/web/a.txt", "hi", "feat: web")
    discard commitFile(dir, "packages/cli/a.txt", "hi", "feat: cli")
    check run("nimver bump", dir).code == 0

    check setTrack(dir, "enter beta").code == 0
    check setTrack(dir, "exit --package web").code == 0
    discard commitFile(dir, "packages/web/b.txt", "hi", "fix: web again")
    discard commitFile(dir, "packages/cli/b.txt", "hi", "fix: cli again")
    check run("nimver bump", dir).code == 0

    check "web-v1.1.1" in tags(dir)
    check "cli-v1.1.1-beta.1" in tags(dir)

  test "a fixed workspace has one version, so it refuses a per-package track":
    let dir = freshWorkspaceRepo("track-workspace-fixed", strategy = "fixed")
    let refused = setTrack(dir, "enter alpha --package web")
    check refused.code != 0
    check "strategy is 'fixed'" in refused.output

  test "a package nobody declared is refused, with the ones that were":
    let dir = freshWorkspaceRepo("track-workspace-unknown", strategy = "independent")
    let refused = setTrack(dir, "enter alpha --package nope")
    check refused.code != 0
    check "Unknown package 'nope'" in refused.output

suite "tracks on parallel lines of development":
  test "a maintenance branch does not see the other line's tags":
    # Tags are read off HEAD's ancestry, so a 2.0.0 cut on another branch is
    # neither a boundary nor a base for the 1.x line.
    let dir = TestRepoRoot / "track-parallel-lines"
    removeDir(dir)
    createDir(dir)
    discard run("git init -q -b main .", dir)
    discard run("git config user.email test@example.com", dir)
    discard run("git config user.name Test", dir)
    writeFile(dir / "pkg.nimble", "version = \"1.1.0\"\n")
    discard run("git add -A", dir)
    discard run("git commit -q -m \"chore: init\"", dir)
    discard run("nimver init", dir)
    discard run("nimver install-hooks", dir)
    discard run("git add -A", dir)
    discard run("git commit -q --no-verify -m \"chore: adopt nimver\"", dir)
    discard run("git tag v1.1.0", dir)

    discard run("git checkout -q -b twox", dir)
    discard commitFile(dir, "big.txt", "hi", "feat!: the next major")
    check run("nimver bump", dir).code == 0
    check "v2.0.0" in tags(dir)

    discard run("git checkout -q main", dir)
    check setTrack(dir, "enter alpha").code == 0
    discard commitFile(dir, "f.txt", "hi", "fix: on the 1.x line")
    check run("nimver bump", dir).code == 0

    check "v1.1.1-alpha.1" in tags(dir)

proc featureOnTrack(dir, trackName, message: string): string =
  ## Branches `feature` off the current one and cuts a prerelease on it, then
  ## goes back. Returns the branch it went back to.
  result = run("git branch --show-current", dir).output.strip()
  check run("git checkout -q -b feature", dir).code == 0
  check setTrack(dir, "enter " & trackName).code == 0
  check commitFile(dir, "feature.txt", "hi", message).code == 0
  check run("nimver bump", dir).code == 0
  sleep(1100)
  check run("git checkout -q " & result, dir).code == 0

proc mergeIntoFeature(dir, mainBranch: string) =
  ## The manifest and the changelog conflict, both moved on both sides. Which
  ## side wins does not matter to the version: a prerelease manifest is never a
  ## base, and neither is a release one the tags have moved past.
  sleep(1100)
  check run("git checkout -q feature", dir).code == 0
  discard run("git merge -q " & mainBranch & " -m \"chore: merge main\"", dir)
  discard run("git checkout -q --theirs pkg.nimble CHANGELOG.md", dir)
  discard run("git add -A", dir)
  check run("git commit -q --no-edit", dir).code == 0

proc section(dir, version: string): string =
  readFile(dir / "CHANGELOG.md").split("## [" & version & "]")[1].split("## [")[0]

suite "a track whose release went out on another line":
  ## Two features on tracks of their own, branched from the same release. The
  ## first lands and is released; the second merges it in.

  test "the prerelease is recut on the next version, with what it shipped":
    let dir = freshReleasedRepo("track-recut-after-release")
    let mainBranch = featureOnTrack(dir, "b", "feat: b")
    check "v1.2.0-b.1" in tags(dir)
    check commitFile(dir, "a.txt", "hi", "feat: a").code == 0
    check run("nimver bump", dir).code == 0
    check "v1.2.0" in tags(dir)

    mergeIntoFeature(dir, mainBranch)
    check run("nimver bump", dir).code == 0
    check "v1.3.0-b.1" in tags(dir)
    check "- feat: b" in section(dir, "1.3.0-b.1")
    check "feat: a" notin section(dir, "1.3.0-b.1")

  test "a patch released at the prerelease's own core makes it stale too":
    let dir = freshReleasedRepo("track-recut-after-patch")
    let mainBranch = featureOnTrack(dir, "b", "fix: b")
    check "v1.1.1-b.1" in tags(dir)
    check commitFile(dir, "a.txt", "hi", "fix: a").code == 0
    check run("nimver bump", dir).code == 0
    check "v1.1.1" in tags(dir)

    mergeIntoFeature(dir, mainBranch)
    check run("nimver bump", dir).code == 0
    check "v1.1.2-b.1" in tags(dir)
    check "- fix: b" in section(dir, "1.1.2-b.1")

  test "a patch below the prerelease's core leaves it standing, and is new on the track":
    let dir = freshReleasedRepo("track-patch-below")
    let mainBranch = featureOnTrack(dir, "b", "feat: b")
    check "v1.2.0-b.1" in tags(dir)
    check commitFile(dir, "a.txt", "hi", "fix: a").code == 0
    check run("nimver bump", dir).code == 0
    check "v1.1.1" in tags(dir)

    mergeIntoFeature(dir, mainBranch)
    check run("nimver bump", dir).code == 0
    check "v1.2.0-b.2" in tags(dir)
    check "- fix: a" in section(dir, "1.2.0-b.2")
    check "feat: b" notin section(dir, "1.2.0-b.2")

suite "promoting to 1.0.0 on a track":
  ## `--stable` is said once, on the way in, and the whole cycle holds to it:
  ## every iteration, and the release that ends it.

  test "track enter --stable cuts 1.0.0 on the first iteration, and holds it on the next":
    # The regression test for the pin. The base is still 0.4.2 for the whole
    # cycle - the manifest stopped being one the moment the first prerelease
    # was written - so a second `fix:` bumped from that base would cut
    # v0.4.3-rc.1 and walk the version back down off 1.0.0.
    let dir = freshReleasedRepo("stable-track-cycle", version = "0.4.2")
    check setTrack(dir, "enter rc --stable").code == 0

    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check run("nimver bump", dir).code == 0
    check "v1.0.0-rc.1" in tags(dir)

    discard commitFile(dir, "b.txt", "hi", "fix: b")
    check run("nimver bump", dir).code == 0
    check "v1.0.0-rc.2" in tags(dir)
    check "v0.4.4-rc.1" notin tags(dir)

  test "a break inside the cycle moves the iteration, not the core":
    # Once pinned, the level the commits add up to decides nothing: 1.0.0 is
    # the version being cut, and a break can only take the major once it has
    # actually been released.
    let dir = freshReleasedRepo("stable-track-break-inside", version = "0.4.2")
    check setTrack(dir, "enter rc --stable").code == 0
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check run("nimver bump", dir).code == 0

    discard commitFile(dir, "b.txt", "hi", "feat!: a break mid-cycle")
    check run("nimver bump", dir).code == 0
    check "v1.0.0-rc.2" in tags(dir)
    check "v2.0.0-rc.1" notin tags(dir)

  test "the promotion survives coming off the track":
    let dir = freshReleasedRepo("stable-track-exit", version = "0.4.2")
    check setTrack(dir, "enter rc --stable").code == 0
    discard commitFile(dir, "a.txt", "hi", "feat: a")
    check run("nimver bump", dir).code == 0

    check setTrack(dir, "exit").code == 0
    discard commitFile(dir, "b.txt", "hi", "fix: b")
    check run("nimver bump", dir).code == 0
    check "v1.0.0" in tags(dir)
    check manifestVersion(dir, "pkg.nimble") == "1.0.0"

    # The release covers the whole cycle, prereleases included.
    let releaseSection =
      readFile(dir / "CHANGELOG.md").split("## [1.0.0]")[1].split("## [")[0]
    check "feat: a" in releaseSection
    check "fix: b" in releaseSection

  test "the iteration restarts at 1 even though the old core had prereleases":
    # Numbering is per (track, core), and 1.0.0 is not the core those were cut
    # against.
    let dir = freshReleasedRepo("stable-track-iteration", version = "0.4.2")
    check setTrack(dir, "enter rc").code == 0
    discard commitFile(dir, "a.txt", "hi", "feat: a")
    check run("nimver bump", dir).code == 0
    check "v0.4.4-rc.1" in tags(dir)

    check setTrack(dir, "enter rc --stable").code == 0
    discard commitFile(dir, "b.txt", "hi", "fix: b")
    check run("nimver bump", dir).code == 0
    check "v1.0.0-rc.1" in tags(dir)

  test "--stable is not needed twice, and is refused if given":
    let dir = freshReleasedRepo("stable-track-twice", version = "0.4.2")
    check setTrack(dir, "enter rc --stable").code == 0
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check run("nimver bump", dir).code == 0

    discard commitFile(dir, "b.txt", "hi", "fix: b")
    let refused = run("nimver bump --stable", dir)
    check refused.code != 0
    check "already at 1.0.0-rc.1" in refused.output

  test "entering the track again without --stable takes the promise back":
    let dir = freshReleasedRepo("stable-track-retracted", version = "0.4.2")
    check setTrack(dir, "enter rc --stable").code == 0
    check setTrack(dir, "enter rc").code == 0
    check readFile(dir / ".nimver" / "track").strip() == "rc"

    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check run("nimver bump", dir).code == 0
    check "v0.4.4-rc.1" in tags(dir)

  test "a package already past 1.0.0 ignores a recorded --stable":
    # `siRecorded` goes quietly inert where `--stable` on the run would refuse:
    # the marker is a standing instruction, not a request to act now.
    let dir = freshReleasedRepo("stable-track-inert")
    check setTrack(dir, "enter rc --stable").code == 0
    discard commitFile(dir, "a.txt", "hi", "feat: a")

    check run("nimver bump", dir).code == 0
    check "v1.2.0-rc.1" in tags(dir)

  test "track exit --stable is refused":
    let dir = freshReleasedRepo("stable-track-exit-flag", version = "0.4.2")
    check setTrack(dir, "enter rc --stable").code == 0

    let refused = setTrack(dir, "exit --stable")
    check refused.code != 0
    check "unknown option '--stable' for `nimver track exit`" in refused.output
    check readFile(dir / ".nimver" / "track").strip() == "rc!"

  test "the track report and the bump warning both say it is heading for 1.0.0":
    let dir = freshReleasedRepo("stable-track-reported", version = "0.4.2")
    check setTrack(dir, "enter rc --stable").code == 0
    check "entered with --stable" in setTrack(dir, "").output

    discard commitFile(dir, "a.txt", "hi", "fix: a")
    check "entered with `--stable`" in pending(dir)
