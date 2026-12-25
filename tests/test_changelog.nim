## Unit tests for rendering a `CHANGELOG.md` section: which groups appear and in
## what order, how a bullet is worded, and when a heading names its package.

import std/[unittest, strutils, times, options]
import changelog
import changes
import semver
import results

proc entry(
    commitType, message: string,
    breaking = false,
    level = blPatch,
    releaseNote = "",
    breakingNote = "",
    scope = "",
    hash = "0123456789abcdef0123456789abcdef01234567",
): ChangeEntry =
  ChangeEntry(
    hash: hash,
    commitType: commitType,
    scope: scope,
    bumpLevel: level,
    breaking: breaking,
    message: message,
    releaseNote: releaseNote,
    breakingNote: breakingNote,
  )

let today = now().format("yyyy-MM-dd")

suite "section heading":
  test "the heading carries the version and today's date":
    let section = buildSection(parseSemVer("1.2.0").value, @[])
    check section == "## [1.2.0] - " & today & "\n"

  test "a package name prefixes the version":
    let section = buildSection(parseSemVer("0.2.0").value, @[], packageName = "web")
    check section.startsWith("## [web 0.2.0] - " & today)

  test "a prerelease names its track in the heading":
    let section =
      buildSection(parseSemVer("1.2.0-alpha.1").value, @[entry("feat", "feat: a")])
    check section.startsWith("## [1.2.0-alpha.1] - ")

  test "a shared changelog names the package alongside the track":
    let section = buildSection(
      parseSemVer("1.2.0-alpha.1").value, @[entry("feat", "feat: a")], "web"
    )
    check section.startsWith("## [web 1.2.0-alpha.1] - ")

suite "the commit list":
  test "a release without notes is a heading and its commits":
    let section = buildSection(
      parseSemVer("1.1.0").value,
      @[
        entry("feat", "feat: add a thing", level = blMinor),
        entry("fix", "fix(parser): mend a thing"),
      ],
    )
    check section ==
      [
        "## [1.1.0] - " & today, "", "### Commits", "- feat: add a thing (0123456)",
        "- fix(parser): mend a thing (0123456)", "",
      ].join("\n")

  test "headers are listed verbatim, prefix and marker and all":
    let section = buildSection(
      parseSemVer("2.0.0").value,
      @[
        entry("feat", "feat(parser)!: rework a thing", breaking = true, level = blMajor)
      ],
    )
    check "- feat(parser)!: rework a thing" in section

  test "commits are not grouped by type":
    let section = buildSection(
      parseSemVer("1.1.0").value,
      @[
        entry("fix", "fix: first", hash = "1111111aaaa"),
        entry("feat", "feat: middle", level = blMinor, hash = "2222222bbbb"),
        entry("fix", "fix: last", hash = "3333333cccc"),
      ],
    )
    check section.count("### Commits") == 1
    check "- fix: first (1111111)\n- feat: middle (2222222)\n- fix: last (3333333)" in
      section
    check "### Features" notin section
    check "### Fixes" notin section
    check "### Other Changes" notin section

  test "each commit carries its short hash":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[
        entry(
          "fix", "fix: mend a thing", hash = "87104e6f7ecd219a742429e03c2de169cc998d4b"
        )
      ],
    )
    check "- fix: mend a thing (87104e6)\n" in section
    check "87104e6f" notin section

  test "only the first line of a message is kept":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[entry("fix", "fix: mend a thing\n\nThe body explains why.")],
    )
    check "- fix: mend a thing" in section
    check "body explains" notin section

  test "a message without a header prefix is taken as written":
    let section =
      buildSection(parseSemVer("1.0.1").value, @[entry("fix", "mend a thing")])
    check "- mend a thing" in section

suite "release notes":
  test "an unscoped note leads, as a bullet of its own":
    let section = buildSection(
      parseSemVer("1.1.0").value,
      @[
        entry(
          "feat",
          "feat: widen the parser",
          level = blMinor,
          releaseNote = "Types now accept uppercase letters.",
        )
      ],
    )
    check section ==
      [
        "## [1.1.0] - " & today, "", "- Types now accept uppercase letters.", "",
        "### Commits", "- feat: widen the parser (0123456)", "",
      ].join("\n")

  test "a scope gives the note a section of its own":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[
        entry(
          "fix",
          "fix(parser): tighten it",
          scope = "parser",
          releaseNote = "Scopes may now contain digits.",
        )
      ],
    )
    check "### parser\n- Scopes may now contain digits." in section

  test "notes sharing a scope share its section":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[
        entry("fix", "fix(parser): a", scope = "parser", releaseNote = "First."),
        entry("fix", "fix(cli): b", scope = "cli", releaseNote = "Unrelated."),
        entry("fix", "fix(parser): c", scope = "parser", releaseNote = "Second."),
      ],
    )
    check section.count("### parser") == 1
    check "### parser\n- First.\n- Second." in section

  test "scopes appear in the order they were first seen":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[
        entry("fix", "fix(cli): a", scope = "cli", releaseNote = "First."),
        entry("fix", "fix(parser): b", scope = "parser", releaseNote = "Second."),
      ],
    )
    check section.find("### cli") < section.find("### parser")

  test "the scope is rendered as it was written":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[entry("fix", "fix(net/http): a", scope = "net/http", releaseNote = "A note.")],
    )
    check "### net/http" in section

  test "unscoped notes lead, and scoped sections follow":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[
        entry("fix", "fix(cli): a", scope = "cli", releaseNote = "Scoped."),
        entry("fix", "fix: b", releaseNote = "Unscoped."),
      ],
    )
    check section.find("- Unscoped.") < section.find("### cli")

  test "a commit without a note contributes only to the commit list":
    let section = buildSection(
      parseSemVer("1.0.1").value,
      @[entry("fix", "fix(parser): tighten it", scope = "parser")],
    )
    check "### parser" notin section
    check "- fix(parser): tighten it" in section

suite "breaking changes":
  test "breaking entries are called out above the notes":
    let section = buildSection(
      parseSemVer("2.0.0").value,
      @[
        entry("fix", "fix: b", releaseNote = "A note."),
        entry(
          "feat",
          "feat!: rework a thing",
          breaking = true,
          level = blMajor,
          breakingNote = "The config key moved.",
        ),
      ],
    )
    check section.find("### Breaking Changes") < section.find("- A note.")
    check "### Breaking Changes\n- The config key moved." in section

  test "the breaking footer wins over the release note":
    let section = buildSection(
      parseSemVer("2.0.0").value,
      @[
        entry(
          "feat",
          "feat!: a",
          breaking = true,
          level = blMajor,
          releaseNote = "The feature.",
          breakingNote = "The break.",
        )
      ],
    )
    check "- The break." in section
    check "- The feature." notin section

  test "a release note stands in when there is no breaking footer":
    let section = buildSection(
      parseSemVer("2.0.0").value,
      @[
        entry(
          "feat",
          "feat!: a",
          breaking = true,
          level = blMajor,
          releaseNote = "Everything moved.",
        )
      ],
    )
    check "### Breaking Changes\n- Everything moved." in section

  test "a bare bang falls back to the subject":
    let section = buildSection(
      parseSemVer("2.0.0").value,
      @[entry("feat", "feat(cli)!: rework a thing", breaking = true, level = blMajor)],
    )
    check "### Breaking Changes\n- rework a thing" in section

  test "a breaking entry is not repeated among the notes":
    let section = buildSection(
      parseSemVer("2.0.0").value,
      @[
        entry(
          "feat",
          "feat(cli)!: a",
          breaking = true,
          level = blMajor,
          scope = "cli",
          releaseNote = "Everything moved.",
        )
      ],
    )
    check section.count("- Everything moved.") == 1
    check "### cli" notin section

  test "but it is still listed among the commits":
    let section = buildSection(
      parseSemVer("2.0.0").value,
      @[entry("feat", "feat!: a", breaking = true, level = blMajor)],
    )
    check "### Commits\n- feat!: a" in section

suite "reading a section back":
  let changelog = [
    "# Changelog", "", "## [web 1.2.0] - 2026-10-03", "", "### Commits",
    "- feat: web thing", "", "## [1.2.0-rc.1] - 2026-10-02", "", "### Commits",
    "- feat: rc thing", "", "## [1.2.0] - 2026-10-01", "", "- A note.", "",
    "### Commits", "- feat: released thing", "", "## [1.1.0] - 2026-09-01", "", "",
  ].join("\n")

  test "the body under the heading, without the heading or the next section":
    check sectionBody(changelog, "1.2.0") ==
      some("- A note.\n\n### Commits\n- feat: released thing")

  test "a release does not find its prerelease or another package's section":
    check sectionBody(changelog, "1.2.0").get.contains("released thing")
    check sectionBody(changelog, "1.2.0-rc.1").get.contains("rc thing")
    check sectionBody(changelog, "web 1.2.0").get.contains("web thing")

  test "the last section runs to the end of the file":
    check sectionBody(changelog & "### Commits\n- fix: last\n", "1.1.0") ==
      some("### Commits\n- fix: last")

  test "a section with nothing under it is empty, not missing":
    check sectionBody(changelog, "1.1.0") == some("")

  test "a version with no section is missing":
    check sectionBody(changelog, "1.0.0").isNone
    check sectionBody(changelog, "2.0.0").isNone

  test "a section written by buildSection reads back without its heading":
    let section = buildSection(
      parseSemVer("1.3.0").value,
      @[entry("feat", "feat: a", level = blMinor, releaseNote = "Noted.")],
      "cli",
    )
    check sectionBody("# Changelog\n\n" & section, "cli 1.3.0") ==
      some("- Noted.\n\n### Commits\n- feat: a (0123456)")
