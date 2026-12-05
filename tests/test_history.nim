## Reading pending changes back out of the history: which commits a release
## counts, what their messages are taken to mean, and where the range ends.

import std/[unittest, os, strutils]
import ./support

suite "history":
  test "a change follows its commit message, however the commit is rewritten":
    # The property the whole design rests on: nothing is recorded while
    # committing, so there is nothing that can fall out of step with a message.
    let dir = freshRepo("history-follows-message")
    check commitFile(dir, "a.txt", "hi", "fix: a").code == 0
    check "1.0.0 -> 1.0.1 (patch)" in pending(dir)

    check run("git commit --amend -q -m \"feat: a\"", dir).code == 0
    check "1.0.0 -> 1.1.0 (minor)" in pending(dir)

    check run("git commit --amend -q -m \"feat!: a\"", dir).code == 0
    check "1.0.0 -> 2.0.0 (major)" in pending(dir)

    # Amending the *content* leaves the message, and so the change, alone.
    writeFile(dir / "a.txt", "more")
    discard run("git add -A", dir)
    check run("git commit --amend -q --no-edit", dir).code == 0
    check "1.0.0 -> 2.0.0 (major)" in pending(dir)

  test "unknownType is read from each commit's own tree, like every other mapping":
    # Turning the fallback on today does not retroactively make yesterday's
    # unlisted types count, and turning it off does not un-count them.
    let dir = freshRepo("history-unknown-types")
    let configFile = dir / ".nimver" / "config.ini"

    writeFile(dir / "a.txt", "hi")
    discard run("git add -A", dir)
    check run("git commit -q --no-verify -m \"net/http: slipped past the hook\"", dir).code ==
      0

    let strict = pending(dir)
    check "unknown commit type 'net/http'" in strict
    check "slipped past the hook" notin strict.split("---")[^1]

    writeFile(configFile, "[commits]\nunknownType = minor\n" & readFile(configFile))
    discard run("git add -A", dir)
    discard run("git commit -q -m \"chore: accept other conventions\"", dir)
    check commitFile(dir, "b.txt", "hi", "net/http: rework the dialer").code == 0

    let permissive = pending(dir)
    check "1.0.0 -> 1.1.0 (minor)" in permissive
    check "rework the dialer" in permissive
    # The earlier commit was made under a config that rejected it, and still is.
    check "unknown commit type 'net/http'" in permissive
    check "slipped past the hook" notin permissive.split("---")[^1]

  test "a commit of unknown type is reported once, and only for packages it touched":
    let dir = freshWorkspaceRepo("history-unknown-once", strategy = "independent")
    writeFile(dir / "packages" / "web" / "a.js", "hi")
    writeFile(dir / "packages" / "cli" / "a.nim", "hi")
    discard run("git add -A", dir)
    check run("git commit -q --no-verify -m \"hotfix: both\"", dir).code == 0
    writeFile(dir / "packages" / "cli" / "b.nim", "hi")
    discard run("git add -A", dir)
    check run("git commit -q --no-verify -m \"bugfix: cli alone\"", dir).code == 0

    let everything = pending(dir)
    check everything.count("unknown commit type 'hotfix'") == 1
    check everything.count("unknown commit type 'bugfix'") == 1

    let web = pending(dir, "web")
    check web.count("unknown commit type 'hotfix'") == 1
    check "unknown commit type 'bugfix'" notin web

  test "rewording during a rebase is picked up without touching the rebase":
    let dir = freshRepo("history-reword")
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    discard commitFile(dir, "b.txt", "hi", "fix: b")
    discard commitFile(dir, "c.txt", "hi", "fix: c")
    check "1.0.0 -> 1.0.1 (patch)" in pending(dir)

    let (rebaseOutput, rebaseCode) = rebaseInteractive(
      dir,
      run("git rev-parse HEAD~3", dir).output.strip(),
      "/^pick \\S* .*fix: b$/s/^pick/reword/",
      "s/^fix: b$/feat: b is bigger than thought/",
    )
    check rebaseCode == 0
    check "Successfully rebased" in rebaseOutput
    # Every commit still replayed, and nothing was left behind in the tree.
    check run("git rev-list --count HEAD", dir).output.strip() == "4"
    check run("git status --porcelain", dir).output.strip().len == 0

    let dryRun = pending(dir)
    check "1.0.0 -> 1.1.0 (minor)" in dryRun
    check "- feat: b is bigger than thought" in dryRun
    check "- fix: a" in dryRun

  test "reordering commits changes nothing about the release":
    let dir = freshRepo("history-reorder")
    discard commitFile(dir, "a.txt", "hi", "feat: a")
    discard commitFile(dir, "b.txt", "hi", "fix: b")

    let (_, rebaseCode) = rebaseInteractive(
      dir, run("git rev-parse HEAD~2", dir).output.strip(), "1{h;d};2{G}"
    )
    check rebaseCode == 0
    check "fix: b" in run("git log --oneline -2", dir).output.splitLines()[1]

    # Same changes, so the same release - only the order the changelog lists
    # them in follows the history.
    let dryRun = pending(dir)
    check "1.0.0 -> 1.1.0 (minor)" in dryRun
    check "- feat: a" in dryRun
    check "- fix: b" in dryRun

  test "squashed commits count once, under the message they end up with":
    let dir = freshRepo("history-squash")
    discard commitFile(dir, "a.txt", "hi", "fix: a")
    discard commitFile(dir, "b.txt", "hi", "fix: b")

    let (_, rebaseCode) = rebaseInteractive(
      dir,
      run("git rev-parse HEAD~2", dir).output.strip(),
      "/^pick \\S* .*fix: b$/s/^pick/squash/",
      "1s/.*/feat: a and b together/",
    )
    check rebaseCode == 0

    let dryRun = pending(dir)
    check "1.0.0 -> 1.1.0 (minor)" in dryRun
    check "- feat: a and b together" in dryRun
    # The two commits it was made of are gone, so neither is listed on its own.
    check "\n- feat: a\n" notin dryRun
    check "\n- fix: b\n" notin dryRun

  test "ignored types contribute nothing":
    let dir = freshRepo("history-ignored")
    check commitFile(dir, "a.txt", "hi", "wip: not done").code == 0
    check "Nothing to bump" in pending(dir)

    check commitFile(dir, "b.txt", "hi", "fix: real").code == 0
    let dryRun = pending(dir)
    check "1.0.0 -> 1.0.1 (patch)" in dryRun
    check "not done" notin dryRun

  test "a released commit is not counted again":
    let dir = freshRepo("history-boundary-tag")
    discard commitFile(dir, "a.txt", "hi", "feat: a")
    check run("nimver bump", dir).code == 0
    check "v1.1.0" in run("git tag", dir).output
    check "Nothing to bump" in pending(dir)

    discard commitFile(dir, "b.txt", "hi", "fix: b")
    let dryRun = pending(dir)
    check "1.1.0 -> 1.1.1 (patch)" in dryRun
    check "- a" notin dryRun # already released

  test "a repository adopting nimver is refused until it says where its past ends":
    # Without a release to stop at there is nothing to bump from: the manifest
    # version already accounts for that past, so counting it again would charge
    # for the same changes twice. Saying where it ends is a tag and nothing
    # else - anything cleverer can be reordered out from under itself.
    let dir = TestRepoRoot / "history-pre-nimver"
    removeDir(dir)
    createDir(dir)
    discard run("git init -q", dir)
    discard run("git config user.email test@example.com", dir)
    discard run("git config user.name Test", dir)
    writeFile(dir / "pkg.nimble", "version = \"1.0.0\"\n")
    discard run("git add -A", dir)
    discard run("git commit -q -m \"feat: from another life\"", dir)

    check run("nimver init", dir).code == 0
    check run("nimver install-hooks", dir).code == 0

    let refused = run("nimver bump", dir)
    check refused.code != 0
    check "no release tag" in refused.output
    check "git tag v1.0.0" in refused.output

    discard run("git tag v1.0.0 HEAD", dir)
    check commitFile(dir, "a.txt", "hi", "fix: the first with nimver").code == 0

    let dryRun = pending(dir)
    check "1.0.0 -> 1.0.1 (patch)" in dryRun
    check "- fix: the first with nimver" in dryRun
    check "another life" notin dryRun

  test "a commit is read under the configuration it was made with":
    # The snapshot a change note used to freeze, derived instead: retyping the
    # mapping today must not rewrite what last week's commits meant.
    let dir = freshRepo("history-config-snapshot")
    check commitFile(dir, "a.txt", "hi", "fix: a").code == 0
    check "1.0.0 -> 1.0.1 (patch)" in pending(dir)

    let configFile = dir / ".nimver" / "config.ini"
    writeFile(configFile, readFile(configFile).replace("fix = patch", "fix = major"))
    discard run("git add -A", dir)
    discard run("git commit -q -m \"chore: fixes are major from now on\"", dir)

    # The earlier commit keeps the meaning it was made with...
    check "1.0.0 -> 1.0.1 (patch)" in pending(dir)
    # ...while a new one takes the mapping as it now stands.
    check commitFile(dir, "b.txt", "hi", "fix: b").code == 0
    check "1.0.0 -> 2.0.0 (major)" in pending(dir)

  test "a path git would quote is attributed as it is":
    let dir = freshWorkspaceRepo(
      "history-unquoted-paths", sharedChanges = "none", strategy = "independent"
    )
    check commitFile(dir, "packages/web/größe \"1\".js", "hi", "feat: web").code == 0

    let dryRun = pending(dir)
    check "web: 1.0.0 -> 1.1.0 (minor)" in dryRun
    check "cli:" notin dryRun

  test "a path holding a separator byte leaves the paths beside it alone":
    let dir = freshWorkspaceRepo(
      "history-separator-paths", sharedChanges = "none", strategy = "independent"
    )
    writeFile(dir / "a\x1eb.txt", "hi")
    writeFile(dir / "a\x1fb.txt", "hi")
    check commitFile(dir, "packages/web/x.js", "hi", "feat: web").code == 0

    check "web: 1.0.0 -> 1.1.0 (minor)" in pending(dir)

  test "a package added mid-cycle does not claim changes made before it":
    # The layout is read from each commit's own tree, so `cli` cannot pick up a
    # change committed when only `web` was configured.
    let dir = freshWorkspaceRepo(
      "history-package-added", sharedChanges = "none", strategy = "independent"
    )
    createDir(dir / "packages" / "extra")
    writeFile(dir / "packages" / "extra" / "extra.nimble", "version = \"1.0.0\"\n")
    check commitFile(
      dir, "packages/web/index.js", "export {}\n", "feat: web only, for now"
    ).code == 0

    let configFile = dir / ".nimver" / "config.ini"
    writeFile(
      configFile,
      readFile(configFile) &
        "\n[package.extra]\nmanifest = packages/extra/extra.nimble\n",
    )
    discard run("git add -A", dir)
    discard run("git commit -q --no-verify -m \"chore: declare extra\"", dir)

    let dryRun = pending(dir)
    check "Bumping web: 1.0.0 -> 1.1.0 (minor)" in dryRun
    check "extra" notin dryRun

  test "flat release tag remains the boundary after the workspace gains a second package":
    # A single-package repo released as v1.2.3 (flat tag) later grows a second
    # package. The history scan for the original package must still stop at
    # v1.2.3 - not walk past it - and commits made in the single-package era
    # after that tag must be attributed to the surviving package.
    let dir = TestRepoRoot / "history-workspace-gained-package"
    removeDir(dir)
    createDir(dir / "src")
    discard run("git init -q", dir)
    discard run("git config user.email test@example.com", dir)
    discard run("git config user.name Test", dir)
    writeFile(dir / "cli.nimble", "version = \"1.2.3\"\n")
    writeFile(dir / "src" / "main.nim", "v1\n")
    discard run("git add -A", dir)
    discard run("git commit -q -m \"chore: pre-release history\"", dir)
    check run("nimver init", dir).code == 0
    check run("nimver install-hooks", dir).code == 0
    discard run("git add -A", dir)
    discard run("git commit -q --no-verify -m \"chore: nimver setup\"", dir)
    discard run("git tag v1.2.3", dir)

    check commitFile(dir, "src/main.nim", "v2\n", "feat: unreleased change").code == 0

    # Restructure: move cli source to a subdirectory and introduce web.
    createDir(dir / "cli" / "src")
    createDir(dir / "web" / "src")
    writeFile(dir / "cli" / "src" / "main.nim", "v2\n")
    removeFile(dir / "src" / "main.nim")
    removeDir(dir / "src")
    writeFile(dir / "web" / "web.nimble", "version = \"0.0.0\"\n")
    writeFile(dir / "web" / "src" / "server.nim", "server\n")
    let configPath1 = dir / ".nimver" / "config.ini"
    writeFile(
      configPath1,
      readFile(configPath1) &
        "\n[workspace]\nstrategy = independent\nsharedChanges = none\n" &
        "\n[package.cli]\nmanifest = cli.nimble\nsourceFiles = \"cli/**\"\n" &
        "\n[package.web]\nmanifest = web/web.nimble\nsourceFiles = \"web/**\"\n",
    )
    discard run("git add -A", dir)
    discard run("git commit -q --no-verify -m \"chore: split into workspace\"", dir)

    let dryRun1 = pending(dir)
    # Version starts from v1.2.3 - the flat tag is recognised as the boundary.
    check "Bumping cli: 1.2.3 ->" in dryRun1
    # The post-release single-package-era commit is attributed to cli.
    check "unreleased change" in dryRun1
    # The pre-release commit must not resurface.
    check "pre-release history" notin dryRun1

  test "namespaced release tag remains the boundary after a package is removed":
    # A two-package workspace released independently. After one package is
    # removed the surviving package must still stop its history scan at its own
    # last namespaced tag - not drift back to a flat-era tag or the beginning.
    let dir = TestRepoRoot / "history-workspace-lost-package"
    removeDir(dir)
    createDir(dir / "cli" / "src")
    createDir(dir / "web" / "src")
    discard run("git init -q", dir)
    discard run("git config user.email test@example.com", dir)
    discard run("git config user.name Test", dir)
    writeFile(dir / "cli.nimble", "version = \"1.0.0\"\n")
    writeFile(dir / "cli" / "src" / "main.nim", "v1\n")
    writeFile(dir / "web" / "web.nimble", "version = \"1.0.0\"\n")
    writeFile(dir / "web" / "src" / "server.nim", "v1\n")
    discard run("git add -A", dir)
    discard run("git commit -q -m \"feat: pre-release feature\"", dir)
    check run("nimver init", dir).code == 0
    let configPath2 = dir / ".nimver" / "config.ini"
    writeFile(
      configPath2,
      readFile(configPath2) &
        "\n[workspace]\nstrategy = independent\nsharedChanges = none\n" &
        "\n[package.cli]\nmanifest = cli.nimble\nsourceFiles = \"cli/**\"\n" &
        "\n[package.web]\nmanifest = web/web.nimble\nsourceFiles = \"web/**\"\n",
    )
    discard run("git add -A", dir)
    discard run("git commit -q --no-verify -m \"chore: configure workspace\"", dir)
    check run("nimver install-hooks", dir).code == 0
    discard run("git tag cli-v1.0.0", dir)
    discard run("git tag web-v1.0.0", dir)

    check commitFile(dir, "cli/src/main.nim", "v2\n", "feat: cli-only change").code == 0
    check commitFile(dir, "web/src/server.nim", "v2\n", "fix: web-only change").code == 0

    # Remove web: delete its files and drop its config section.
    removeDir(dir / "web")
    writeFile(
      configPath2,
      readFile(configPath2).replace(
        "\n[package.web]\nmanifest = web/web.nimble\nsourceFiles = \"web/**\"\n", ""
      ),
    )
    discard run("git add -A", dir)
    discard run("git commit -q --no-verify -m \"chore: remove web\"", dir)

    let dryRun2 = pending(dir)
    # Version starts from cli-v1.0.0 - the namespaced tag is recognised.
    check "Bumping version: 1.0.0 ->" in dryRun2
    # Post-release cli commit is included.
    check "cli-only change" in dryRun2
    # Pre-release commit must not resurface.
    check "pre-release feature" notin dryRun2
    # Web-only commit is not attributed to cli.
    check "web-only change" notin dryRun2

suite "which tags bound a range":
  ## Bounding a range and naming the version it ends at is one question, not
  ## two. A tag nimver can read a `major.minor.patch` out of does both; anything
  ## else is not a version tag of this package at all, and a repository marked
  ## with nothing else is refused rather than released from the beginning of
  ## time.

  test "a prerelease tag does not end a release's range":
    # The central regression: off a track, the release covers the whole cycle,
    # so the alphas behind it must not cut it short.
    let dir = freshRepo("history-prerelease-not-a-boundary")
    discard commitFile(dir, "a.txt", "hi", "feat: before the alpha")
    discard run("git tag v1.1.0-alpha.1", dir)
    discard commitFile(dir, "b.txt", "hi", "fix: after the alpha")

    let dryRun = pending(dir)
    check "feat: before the alpha" in dryRun
    check "fix: after the alpha" in dryRun

  test "a prerelease tag does end another prerelease's range":
    let dir = freshRepo("history-prerelease-is-a-boundary")
    discard commitFile(dir, "a.txt", "hi", "feat: before the alpha")
    check run("nimver track enter alpha", dir).code == 0
    check run("nimver bump", dir).code == 0
    discard commitFile(dir, "b.txt", "hi", "fix: after the alpha")

    let dryRun = pending(dir)
    check "fix: after the alpha" in dryRun
    check "feat: before the alpha" notin dryRun

  test "a suffix nimver did not write still bounds a range":
    # `v1.1.0-rc1` has no iteration and `v1.1.0-hotfix` no shape at all, so
    # neither is a track of ours - and both went on bounding ranges long before
    # tracks existed.
    for tagName in ["v1.1.0-rc1", "v1.1.0-hotfix", "v1.1.0-SNAPSHOT"]:
      let dir = freshRepo("history-foreign-suffix-" & tagName.replace(".", ""))
      discard commitFile(dir, "a.txt", "hi", "feat: behind the tag")
      discard run("git tag " & tagName, dir)
      discard commitFile(dir, "b.txt", "hi", "fix: in front of it")

      let dryRun = pending(dir)
      check "fix: in front of it" in dryRun
      check "behind the tag" notin dryRun

  test "a version tag nobody can read bounds nothing, and the release is refused":
    # These carry the prefix and a digit, so they look like ours - but nimver
    # did not write them and cannot say which version they stand for. Bounding
    # a range on one would only leave a base to be guessed at.
    for tagName in ["v1.0", "v2", "v20240101"]:
      let dir = freshRepo("history-unreadable-" & tagName)
      discard run("git tag -d v1.0.0", dir)
      discard commitFile(dir, "a.txt", "hi", "feat: behind the tag")
      discard run("git tag " & tagName, dir)
      discard commitFile(dir, "b.txt", "hi", "fix: in front of it")

      let refused = run("nimver bump", dir)
      check refused.code != 0
      check "no release tag" in refused.output
      check "git tag v1.0.0" in refused.output

  test "a tag in nobody's scheme bounds nothing":
    let dir = freshRepo("history-unrecognised-tag")
    discard commitFile(dir, "a.txt", "hi", "feat: behind the tag")
    discard run("git tag release-2024-01", dir)
    discard commitFile(dir, "b.txt", "hi", "fix: in front of it")

    check "behind the tag" in pending(dir)

  test "a readable tag alongside an unreadable one is the one that counts":
    # A commit may carry several tags, and only the readable one is a tag at
    # all now - so the range still ends here rather than running past it.
    let dir = freshRepo("history-unreadable-sibling")
    discard commitFile(dir, "a.txt", "hi", "feat: behind the tags")
    discard run("git tag v1.0", dir)
    discard run("git tag v1.1.0", dir)
    discard commitFile(dir, "b.txt", "hi", "fix: in front of them")

    let dryRun = pending(dir)
    check "fix: in front of them" in dryRun
    check "behind the tags" notin dryRun

suite "history merged in from elsewhere":
  ## A commit is the project's only when its own tree holds one of the project's
  ## manifests. What a merge brings in from another repository - a `git subtree`
  ## mirror's commits, and its copies of ours - is none of the project's changes.

  test "a subtree pull leaving a foreign commit newest does not stop a release":
    let dir = subtreeMirroredRepo("history-subtree-pull")
    let dryRun = pending(dir)
    check "No supported project manifest" notin dryRun
    check "1.0.0 -> 1.1.0 (minor)" in dryRun
    check dryRun.count("- feat: add b together with docs") == 1
    check "feat: initial" notin dryRun

  test "a subtree's copies of our commits are not counted again":
    let dir = subtreeMirroredRepo("history-subtree-copies")
    sleep(1100)
    check commitFile(dir, "x.nim", "x\n", "fix: x").code == 0

    let dryRun = pending(dir)
    check "1.0.0 -> 1.1.0 (minor)" in dryRun
    check dryRun.count("- feat: add b together with docs") == 1
    check dryRun.count("- fix: x") == 1
    check "feat: initial" notin dryRun

  test "a merged-in history with no manifest at its root is skipped":
    let dir = freshRepo("history-foreign-root")
    check commitFile(dir, "a.txt", "hi", "chore: set up nimver").code == 0
    mergeUnrelated(
      dir, foreignHistory("history-foreign-root-other", "README.md", "feat: foreign")
    )

    let dryRun = pending(dir)
    check "No supported project manifest" notin dryRun
    check "Nothing to bump" in dryRun
    check "foreign" notin dryRun
    check run("nimver track enter alpha", dir).code == 0

  test "declared packages are held to the same rule":
    # Under `sharedChanges = all` a file no package claims is everyone's, so
    # without the rule the foreign commit would be released by every package.
    let dir = freshWorkspaceRepo("history-foreign-workspace", sharedChanges = "all")
    check commitFile(dir, "packages/web/index.js", "export {}\n", "fix: web").code == 0
    mergeUnrelated(
      dir,
      foreignHistory("history-foreign-workspace-other", "index.js", "feat: foreign"),
    )

    let dryRun = pending(dir)
    check "1.0.0 -> 1.0.1 (patch)" in dryRun
    check "- fix: web" in dryRun
    check "foreign" notin dryRun

  test "a branch merged with a merge commit is counted in full":
    # Its commits sit on a line of history of their own, interleaved by date
    # with the ones on main - and every one of them is the project's.
    let dir = freshRepo("history-merged-branch")
    check commitFile(dir, "setup.txt", "hi", "chore: set up nimver").code == 0
    let mainBranch = run("git branch --show-current", dir).output.strip()
    check run("git checkout -q -b feature", dir).code == 0
    check commitFile(dir, "a.txt", "hi", "feat: on branch").code == 0
    sleep(1100)
    check run("git checkout -q " & mainBranch, dir).code == 0
    check commitFile(dir, "b.txt", "hi", "fix: on main").code == 0
    sleep(1100)
    check run("git checkout -q feature", dir).code == 0
    check commitFile(dir, "c.txt", "hi", "fix: also on branch").code == 0
    check run("git checkout -q " & mainBranch, dir).code == 0
    check run("git merge -q --no-ff -m \"chore: merge feature\" feature", dir).code == 0

    let dryRun = pending(dir)
    check "1.0.0 -> 1.1.0 (minor)" in dryRun
    check "- feat: on branch" in dryRun
    check "- fix: on main" in dryRun
    check "- fix: also on branch" in dryRun

  test "each line of history is read under its own configuration":
    # Walked by date, the commits of two lines alternate. A configuration
    # changed on one of them must not leak onto the other's commits.
    let dir = freshRepo("history-config-per-line")
    check commitFile(dir, "setup.txt", "hi", "chore: set up nimver").code == 0
    let mainBranch = run("git branch --show-current", dir).output.strip()
    check run("git checkout -q -b feature", dir).code == 0
    let configFile = dir / ".nimver" / "config.ini"
    writeFile(configFile, readFile(configFile).replace("fix = patch", "fix = major"))
    discard run("git add -A", dir)
    check run("git commit -q -m \"chore: fixes are major here\"", dir).code == 0
    sleep(1100)
    check run("git checkout -q " & mainBranch, dir).code == 0
    check commitFile(dir, "a.txt", "hi", "fix: on main").code == 0
    sleep(1100)
    check run("git checkout -q feature", dir).code == 0
    check commitFile(dir, "b.txt", "hi", "docs: on branch").code == 0
    check run("git checkout -q " & mainBranch, dir).code == 0
    check run("git merge -q --no-ff -m \"chore: merge feature\" feature", dir).code == 0

    let dryRun = pending(dir)
    check "1.0.0 -> 1.0.1 (patch)" in dryRun
    check "- fix: on main" in dryRun

suite "lines of history merged together":
  ## A range is every commit HEAD contains and no release does, read off the
  ## graph. Dates only order what is in it.

  test "a branch merged after a release keeps commits older than it":
    # The release commit is newer than everything on the branch, so a walk
    # back by date would meet its tag first and stop there.
    let dir = freshRepo("history-merged-after-release")
    check commitFile(dir, "setup.txt", "hi", "chore: set up nimver").code == 0
    let mainBranch = run("git branch --show-current", dir).output.strip()
    check run("git checkout -q -b feature", dir).code == 0
    check commitFile(dir, "a.txt", "hi", "feat: on branch").code == 0
    sleep(1100)
    check run("git checkout -q " & mainBranch, dir).code == 0
    check commitFile(dir, "b.txt", "hi", "fix: on main").code == 0
    check run("nimver bump", dir).code == 0
    sleep(1100)
    check run("git merge -q --no-ff -m \"chore: merge feature\" feature", dir).code == 0

    let dryRun = pending(dir)
    check "1.0.1 -> 1.1.0 (minor)" in dryRun
    check "- feat: on branch" in dryRun
    check "fix: on main" notin dryRun

  test "a hotfix line merged back is not counted again, and the higher release is the base":
    let dir = freshRepo("history-hotfix-merged-back")
    check commitFile(dir, "setup.txt", "hi", "chore: set up nimver").code == 0
    let mainBranch = run("git branch --show-current", dir).output.strip()
    check run("git checkout -q -b hotfix", dir).code == 0
    check commitFile(dir, "h.txt", "hi", "fix: the hotfix").code == 0
    check run("nimver bump", dir).code == 0
    check run("git checkout -q " & mainBranch, dir).code == 0
    check commitFile(dir, "a.txt", "hi", "feat: on main").code == 0
    check run("nimver bump", dir).code == 0
    check "v1.0.1" in tags(dir)
    check "v1.1.0" in tags(dir)

    check run("git merge -q --no-ff -X ours -m \"chore: merge hotfix\" hotfix", dir).code ==
      0
    check commitFile(dir, "b.txt", "hi", "fix: after both").code == 0

    let dryRun = pending(dir)
    check "1.1.0 -> 1.1.1 (patch)" in dryRun
    check "- fix: after both" in dryRun
    check "the hotfix" notin dryRun
    check "on main" notin dryRun

  test "each package of an independent workspace measures from its own release":
    let dir = freshWorkspaceRepo("history-merged-independent", strategy = "independent")
    let mainBranch = run("git branch --show-current", dir).output.strip()
    check run("git checkout -q -b feature", dir).code == 0
    check commitFile(dir, "packages/web/a.js", "hi", "feat: web on branch").code == 0
    sleep(1100)
    check run("git checkout -q " & mainBranch, dir).code == 0
    check commitFile(dir, "packages/web/b.js", "hi", "fix: web on main").code == 0
    check commitFile(dir, "packages/cli/b.txt", "hi", "fix: cli on main").code == 0
    check run("nimver bump", dir).code == 0
    check "web-v1.0.1" in tags(dir)
    check "cli-v1.0.1" in tags(dir)
    sleep(1100)
    check run("git merge -q --no-ff -m \"chore: merge feature\" feature", dir).code == 0

    let dryRun = pending(dir)
    check "web: 1.0.1 -> 1.1.0 (minor)" in dryRun
    check "- feat: web on branch" in dryRun
    check "on main" notin dryRun

  test "a package's own tag is its base, even below a legacy flat one it contains":
    # A package that joins a workspace once versioned as a whole starts its own
    # numbering. The flat tags of the old era are still recognised, so the
    # highest version would be the wrong one to measure from.
    let dir = freshWorkspaceRepo(
      "history-own-tag-over-legacy", strategy = "independent", version = "2.0.0"
    )
    writeFile(
      dir / "packages" / "web" / "package.json",
      "{\n  \"name\": \"web\",\n  \"version\": \"0.1.0\"\n}\n",
    )
    discard run("git add -A", dir)
    check run("git commit -q --no-verify -m \"chore: web starts over\"", dir).code == 0
    check run("git tag web-v0.1.0", dir).code == 0
    check commitFile(dir, "packages/web/a.js", "hi", "fix: web").code == 0

    let dryRun = pending(dir, "web")
    check "0.1.0 -> 0.1.1 (patch)" in dryRun
