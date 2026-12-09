import std/[unittest, os, strutils]
import ./support

proc noVerifyCommit(dir, message: string, files: openArray[string]) =
  for file in files:
    writeFile(dir / file, "hi")
  discard run("git add -A", dir)
  doAssert run("git commit -q --no-verify -m \"" & message & "\"", dir).code == 0

suite "status":
  test "a package with nothing pending is up to date":
    let dir = freshRepo("status-up-to-date")
    check run("nimver status", dir) == ("pkg  1.0.0  up to date\n", 0)

  test "pending changes say what the next bump cuts, counted by type":
    let dir = freshRepo("status-pending")
    check commitFile(dir, "a.txt", "hi", "fix: a").code == 0
    check commitFile(dir, "b.txt", "hi", "feat: b").code == 0
    check commitFile(dir, "c.txt", "hi", "feat: c").code == 0
    check run("nimver status", dir) == ("pkg  1.0.0  -> 1.1.0  2 feat, 1 fix\n", 0)

  test "a breaking change is counted apart, with its marker":
    let dir = freshRepo("status-breaking")
    check commitFile(dir, "a.txt", "hi", "feat: a").code == 0
    check commitFile(dir, "b.txt", "hi", "feat!: b").code == 0
    check run("nimver status", dir) == ("pkg  1.0.0  -> 2.0.0  1 feat, 1 feat!\n", 0)

  test "changes that move nothing are pending, but nothing is released":
    let dir = freshRepo("status-none-level")
    check commitFile(dir, "a.txt", "hi", "chore: a").code == 0
    check run("nimver status", dir) == ("pkg  1.0.0  nothing to release  1 chore\n", 0)

  test "each package of an independent workspace shows its own next version and track":
    let dir = freshWorkspaceRepo("status-independent", strategy = "independent")
    check setTrack(dir, "enter alpha --package web").code == 0
    check commitFile(dir, "packages/web/a.js", "hi", "feat: a").code == 0
    check run("nimver status", dir) == (
      "web  1.0.0  track 'alpha'  -> 1.1.0-alpha.1    1 chore, 1 feat\n" &
        "cli  1.0.0                 nothing to release  1 chore\n",
      0,
    )

  test "every package of a fixed workspace shows the one next version":
    let dir = freshWorkspaceRepo("status-fixed")
    check commitFile(dir, "packages/web/a.js", "hi", "feat: a").code == 0
    check run("nimver status", dir) == (
      "web  1.0.0  -> 1.1.0  1 chore, 1 feat\n" &
        "cli  1.0.0  -> 1.1.0  1 chore, 1 feat\n",
      0,
    )

  test "a commit of unknown type is counted for the packages it touched, not warned about":
    let dir = freshWorkspaceRepo("status-skipped", strategy = "independent")
    check commitFile(dir, "packages/web/a.js", "hi", "fix: a").code == 0
    noVerifyCommit(dir, "hotfix: both", ["packages/web/b.js", "packages/cli/b.nim"])
    noVerifyCommit(dir, "bugfix: cli alone", ["packages/cli/c.nim"])
    let (output, code) = run("nimver status", dir)
    check code == 0
    check output ==
      "web  1.0.0  -> 1.0.1            1 chore, 1 fix, 1 skipped\n" &
      "cli  1.0.0  nothing to release  1 chore, 2 skipped\n"

  test "--verbose adds the manifests and lists each skipped commit once":
    let dir = freshWorkspaceRepo("status-verbose", strategy = "independent")
    noVerifyCommit(dir, "hotfix: both", ["packages/web/b.js", "packages/cli/b.nim"])
    let hash = run("git rev-parse --short=8 HEAD", dir).output.strip()
    check run("nimver status --verbose", dir) == (
      "web  1.0.0  packages/web/package.json  nothing to release  1 chore, 1 skipped\n" &
        "cli  1.0.0  packages/cli/cli.nimble    nothing to release  1 chore, 1 skipped\n" &
        "\n" & "Skipped, of a type the config does not know:\n" & "  " & hash &
        "  hotfix  web, cli\n",
      0,
    )

  test "a package bump would refuse for want of a release tag is listed with the tag to add":
    let dir = freshWorkspaceRepo("status-untagged", strategy = "independent")
    check run("git tag -d v1.0.0", dir).code == 0
    check commitFile(dir, "packages/web/a.js", "hi", "feat: a").code == 0
    check run("nimver status", dir) == (
      "web  1.0.0  no release tag  (git tag web-v1.0.0)\n" &
        "cli  1.0.0  no release tag  (git tag cli-v1.0.0)\n",
      0,
    )
    check run("nimver bump --dry-run", dir).code != 0

  test "a shallow clone is listed with the fetch that brings its tags":
    let dir = freshShallowClone("status-shallow")
    check run("nimver status", dir) ==
      ("pkg  1.0.0  no release tag  (git fetch --unshallow --tags)\n", 0)

  test "manifests that disagree on the version are refused":
    let dir = freshWorkspaceRepo("status-mismatch", strategy = "independent")
    writeFile(dir / "packages" / "cli" / "cli.nimble", "version = \"2.0.0\"\n")
    writeFile(
      dir / "packages" / "cli" / "Cargo.toml",
      "[package]\nname = \"cli\"\nversion = \"1.0.0\"\n",
    )
    let configPath = dir / ".nimver" / "config.ini"
    writeFile(
      configPath,
      readFile(configPath).replace(
        "manifest = packages/cli/cli.nimble",
        "manifest = \"packages/cli/cli.nimble, packages/cli/Cargo.toml\"",
      ),
    )
    let (output, code) = run("nimver status", dir)
    check code != 0
    check "must have the same version" in output

  test "a repository without a config is refused":
    let dir = freshRepo("status-no-config")
    removeDir(dir / ".nimver")
    let (output, code) = run("nimver status", dir)
    check code != 0
    check "Run `nimver init` first" in output
