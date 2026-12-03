import std/[unittest, strutils]
import ./support

suite "releases":
  test "the versions released are listed newest first":
    let dir = freshReleasedRepo("releases-single")
    check run("nimver releases", dir) == ("1.1.0\n1.0.0\n", 0)

  test "prereleases are listed only with --verbose":
    let dir = freshReleasedRepo("releases-prereleases")
    check setTrack(dir, "enter alpha").code == 0
    check commitFile(dir, "a.txt", "hi", "feat: a").code == 0
    check run("nimver bump", dir).code == 0
    check run("nimver releases", dir) == ("1.1.0\n1.0.0\n", 0)
    check run("nimver releases --verbose", dir) == ("1.2.0-alpha.1\n1.1.0\n1.0.0\n", 0)

  test "a release on another branch is not listed":
    let dir = freshReleasedRepo("releases-other-branch")
    check run("git checkout -q -b elsewhere", dir).code == 0
    check commitFile(dir, "a.txt", "hi", "feat: a").code == 0
    check run("nimver bump", dir).code == 0
    check run("git checkout -q -", dir).code == 0
    check run("nimver releases", dir) == ("1.1.0\n1.0.0\n", 0)

  test "an independent workspace lists every package's releases, or one package's":
    let dir = freshWorkspaceRepo("releases-independent", strategy = "independent")
    check commitFile(dir, "packages/web/a.js", "hi", "feat: a").code == 0
    check run("nimver bump web", dir).code == 0
    check run("nimver releases", dir) ==
      ("web  1.1.0\n" & "web  1.0.0\n" & "cli  1.0.0\n", 0)
    check run("nimver releases web", dir) == ("1.1.0\n1.0.0\n", 0)

  test "a fixed workspace refuses a package argument":
    let dir = freshWorkspaceRepo("releases-fixed")
    check run("nimver releases", dir) == ("1.0.0\n", 0)
    let (output, code) = run("nimver releases web", dir)
    check code != 0
    check "strategy is 'fixed'" in output

  test "an unknown package is refused":
    let dir = freshWorkspaceRepo("releases-unknown", strategy = "independent")
    check run("nimver releases nope", dir).code != 0

  test "a repository without a release says so":
    let dir = freshRepo("releases-none")
    check run("git tag -d v1.0.0", dir).code == 0
    check run("nimver releases", dir) ==
      ("nimver: no releases in this branch's history.\n", 0)
