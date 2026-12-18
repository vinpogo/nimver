import std/[json, os, strutils, unittest]
import ./support

proc stdoutOf(cmd, dir: string): tuple[output: string, code: int] =
  run(cmd & " 2>/dev/null", dir)

proc bumpJson(dir: string, arguments = ""): JsonNode =
  let (output, code) = stdoutOf("nimver bump --json " & arguments, dir)
  doAssert code == 0,
    "bump --json failed: " & run("nimver bump --json " & arguments, dir).output
  parseJson(output)

suite "bump --json":
  test "a release is reported as the one document on stdout":
    let dir = freshRepo("json-release")
    discard commitFile(dir, "a.txt", "hi", "feat: add a")

    let document = bumpJson(dir)
    check document["dryRun"].getBool() == false
    check document["releases"].len == 1
    let release = document["releases"][0]
    check release["package"].getStr() == "pkg"
    check release["previousVersion"].getStr() == "1.0.0"
    check release["version"].getStr() == "1.1.0"
    check release["tag"].getStr() == "v1.1.0"
    check release["prerelease"].getBool() == false
    check "v1.1.0" in tags(dir)

  test "what is said for people goes to stderr":
    let dir = freshRepo("json-progress")
    discard commitFile(dir, "a.txt", "hi", "feat: add a")

    let output = run("nimver bump --json 2>&1 >/dev/null", dir).output
    check "1.0.0 -> 1.1.0" in output
    check "Created tag v1.1.0" in output
    check "{" notin output

  test "the changelog is the entry `nimver changelog` prints":
    let dir = freshRepo("json-changelog")
    discard commitFile(dir, "a.txt", "hi", "feat: add a\n\nRelease-Note: A is here.")

    let changelog = bumpJson(dir)["releases"][0]["changelog"].getStr()
    check "A is here." in changelog
    check "## [" notin changelog
    check changelog == run("nimver changelog 1.1.0", dir).output.strip()

  test "nothing to bump is an empty list":
    let dir = freshRepo("json-nothing")
    let document = bumpJson(dir)
    check document["releases"].len == 0
    check "Nothing to bump" in run("nimver bump --json", dir).output

  test "a dry run reports the release without cutting it":
    let dir = freshRepo("json-dry-run")
    discard commitFile(dir, "a.txt", "hi", "fix: a")

    let document = bumpJson(dir, "--dry-run")
    check document["dryRun"].getBool() == true
    check document["releases"][0]["tag"].getStr() == "v1.0.1"
    check "## [" notin document["releases"][0]["changelog"].getStr()
    check tags(dir) == @["v1.0.0"]

  test "a prerelease says so":
    let dir = freshReleasedRepo("json-prerelease")
    check setTrack(dir, "enter rc").code == 0
    discard commitFile(dir, "a.txt", "hi", "fix: a")

    let release = bumpJson(dir)["releases"][0]
    check release["version"].getStr() == "1.1.1-rc.1"
    check release["prerelease"].getBool() == true

  test "packages released apart are listed one by one":
    let dir = freshWorkspaceRepo("json-independent", strategy = "independent")
    discard commitFile(dir, "packages/web/a.txt", "hi", "feat: web")
    discard commitFile(dir, "packages/cli/a.txt", "hi", "fix: cli")

    let releases = bumpJson(dir)["releases"]
    check releases.len == 2
    check releases[0]["package"].getStr() == "cli"
    check releases[0]["tag"].getStr() == "cli-v1.0.1"
    check releases[1]["package"].getStr() == "web"
    check releases[1]["tag"].getStr() == "web-v1.1.0"

  test "a fixed workspace's release belongs to no one package":
    let dir = freshWorkspaceRepo("json-fixed")
    discard commitFile(dir, "packages/web/a.txt", "hi", "feat: web")

    let release = bumpJson(dir)["releases"][0]
    check release["package"].kind == JNull
    check release["tag"].getStr() == "v1.1.0"

  test "a refused release prints nothing on stdout":
    let dir = freshRepo("json-refused")
    discard commitFile(dir, "a.txt", "hi", "feat: add a")
    writeFile(dir / "b.txt", "staged")
    discard run("git add b.txt", dir)

    let (output, code) = stdoutOf("nimver bump --json", dir)
    check code != 0
    check output.len == 0
