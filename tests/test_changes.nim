## Unit tests for what a commit stands for: which commits count as a pending
## change, and what that change records. `test_history` asks the same of real
## repositories, where every case needs a commit to exist first.

import std/[unittest, options, strutils]
import history
import config
import semver
import gitutils
import results
import changes
import ./builders

let typeConfig = parseConfig(
  """
[types]
feat = minor
fix = patch
chore = none
wip = ignore
""", "config.ini",
).value

proc commit(message: string, changedPaths = @["src/main.nim"]): CommitRecord =
  CommitRecord(hash: "0123456789abcdef", message: message, changedPaths: changedPaths)

proc changeFor(snapshot: Snapshot, record: CommitRecord): Option[ChangeEntry] =
  var skipped: seq[SkippedCommit]
  history.changeFor(snapshot, record, skipped).value

proc skippedFor(snapshot: Snapshot, record: CommitRecord): seq[SkippedCommit] =
  discard history.changeFor(snapshot, record, result).value

let lonePackage =
  newSnapshot(typeConfig, testWorkspace(@[testPackage("cli", "cli.nimble")]))

let nestedPackages = newSnapshot(
  typeConfig,
  testWorkspace(
    @[
      testPackage("web", "packages/web/package.json"),
      testPackage("cli", "packages/cli/cli.nimble"),
    ],
    sharedChanges = scNone,
  ),
)

suite "commits that stand for a change":
  test "the type decides the level":
    let change = lonePackage.changeFor(commit("feat: add a thing"))
    check change.isSome
    check change.get.commitType == "feat"
    check change.get.bumpLevel == blMinor
    check change.get.breaking == false

  test "the change keeps the commit's hash":
    check lonePackage.changeFor(commit("fix: mend a thing")).get.hash ==
      "0123456789abcdef"

  test "the change records the package it affects":
    check lonePackage.changeFor(commit("fix: mend a thing")).get.affectedPackages ==
      @["cli"]

  test "a commit is recorded for every package it touches":
    let change = nestedPackages.changeFor(
      commit("fix: mend both", @["packages/web/index.js", "packages/cli/src/main.nim"])
    )
    check change.get.affectedPackages == @["web", "cli"]

  test "a none-level type is a pending change that moves nothing":
    let change = lonePackage.changeFor(commit("chore: tidy up"))
    check change.isSome
    check change.get.bumpLevel == blNone

  test "the body is kept, not just the header":
    let change =
      lonePackage.changeFor(commit("fix: mend a thing\n\nThe body explains why.\n"))
    check "fix: mend a thing" in change.get.message
    check "The body explains why." in change.get.message

  test "a breaking marker overrides the type's level":
    let change = lonePackage.changeFor(commit("chore!: rework a thing"))
    check change.get.bumpLevel == blMajor
    check change.get.breaking

  test "a breaking footer overrides the type's level":
    let change = lonePackage.changeFor(
      commit("chore: rework a thing\n\nBREAKING CHANGE: it moved")
    )
    check change.get.bumpLevel == blMajor
    check change.get.breaking

suite "commits that stand for nothing":
  test "a message that is not a Conventional Commit is skipped":
    check lonePackage.changeFor(commit("just fixing stuff")).isNone

  test "a type no configuration maps is skipped, and reported for what it touched":
    let record =
      commit("style: reindent", @["packages/web/index.js", "packages/cli/main.nim"])
    check nestedPackages.changeFor(record).isNone
    let skipped = nestedPackages.skippedFor(record)
    check skipped.len == 1
    check skipped[0].hash == record.hash
    check skipped[0].commitType == "style"
    check skipped[0].affectedPackages == @["web", "cli"]

  test "a type no configuration maps goes unreported when it touches no package":
    check nestedPackages.skippedFor(commit("style: reindent", @["README.md"])).len == 0

  test "only a type no configuration maps is reported as skipped":
    check lonePackage.skippedFor(commit("wip: halfway there")).len == 0
    check lonePackage.skippedFor(commit("just fixing stuff")).len == 0
    check lonePackage.skippedFor(commit("feat: add a thing")).len == 0

  test "an ignored type is skipped":
    check lonePackage.changeFor(commit("wip: halfway there")).isNone

  test "a commit touching no package's files is skipped":
    check nestedPackages.changeFor(commit("fix: mend the readme", @["README.md"])).isNone

  test "a commit touching only the old bookkeeping directory is skipped":
    check lonePackage.changeFor(
      commit("feat: record a change", @[".nimver/changes/abc123.txt"])
    ).isNone
