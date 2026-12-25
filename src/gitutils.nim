import std/[options, strutils, sequtils, tables]
import ./sysio
import results

type CommitRecord* = object
  hash*: string
  parentHash*: string ## Empty for a root commit; merges are never read.
  message*: string
  changedPaths*: seq[string]

type TreeChange* = object
  path*: string
  staged*: bool
  edited*: bool ## Changed in the working tree and not staged.

const FieldSeparator = "\x1f"

proc tryRunGit(args: seq[string]): Result[CommandResult, string] =
  runCommand("git", args)

proc failed(args: seq[string], message: string): string =
  "git " & args.join(" ") & " failed: " & message.strip()

proc runGit*(args: seq[string]): Result[string, string] =
  ## A `git` command that reads: what it prints on stdout, and nothing of what
  ## it says on stderr unless it fails.
  let ran = ?tryRunGit(args)
  if ran.exitCode != 0:
    return err(failed(args, ran.errorOutput))
  ok(ran.output)

proc runMutatingGit*(args: seq[string]): Result[void, string] =
  ## A `git` command that changes the repository, and may run hooks that say
  ## anything at any length: kept only to explain a failure.
  let ran = ?runCommand("git", args, mergeErrors = true)
  if ran.exitCode != 0:
    return err(failed(args, ran.output))
  ok()

proc findRepoRoot*(): Result[string, string] =
  ok((?runGit(@["rev-parse", "--show-toplevel"])).strip())

proc gitPath*(repoRoot: string, relative: string): Result[string, string] =
  let resolved =
    (?runGit(@["-C", repoRoot, "rev-parse", "--git-path", relative])).strip()
  if isAbsolute(resolved):
    ok(resolved)
  else:
    ok(repoRoot / resolved)

func nulSeparated(listing: string): seq[string] =
  ## `-z` output: names exactly as they are, never quoted, each ending in a NUL.
  listing.split('\0').filterIt(it.len > 0)

func commitRecordIn(entry: string): Option[CommitRecord] =
  ## One commit of `git log -z`: its formatted header up to the first NUL, then
  ## a newline and its paths when it has any.
  var entry = entry
  entry.removePrefix("\0")
  let headerEnd = entry.find('\0')
  let header =
    if headerEnd == -1:
      entry
    else:
      entry[0 ..< headerEnd]
  let fields = header.split(FieldSeparator)
  if fields.len < 3:
    return none(CommitRecord)
  var paths =
    if headerEnd == -1:
      ""
    else:
      entry[headerEnd + 1 .. ^1]
  paths.removePrefix("\n")
  some(
    CommitRecord(
      hash: fields[0].strip(),
      parentHash: fields[1].strip(),
      message: fields[2 .. ^1].join(FieldSeparator).strip(),
      changedPaths: nulSeparated(paths),
    )
  )

proc gitCommitsIn*(
    repoRoot: string, revision: string, excluding: seq[string] = @[]
): Result[seq[CommitRecord], string] =
  ## Every commit `revision` contains and none of `excluding` does, newest
  ## first by date.
  let log = ?runGit(
    @[
      "-C",
      repoRoot,
      "log",
      "--no-merges",
      "--name-only",
      "-z",
      "--format=%x00%H" & FieldSeparator & "%P" & FieldSeparator & "%B",
      revision,
    ] & (if excluding.len > 0: @["--not"] & excluding else: @[])
  )
  # Every commit opens with a NUL, right after the one that closed the commit
  # before it. A path list holds no empty entry, so nowhere else do two meet.
  var records: seq[CommitRecord] = @[]
  for entry in log.split("\0\0"):
    let record = commitRecordIn(entry)
    if record.isSome():
      records.add(record.get)
  ok(records)

func tagCommit(parts: seq[string]): string =
  if parts.len >= 3:
    parts[1]
  else:
    parts[0]

func groupByCommit(
    pairs: seq[tuple[commit: string, tagName: string]]
): Table[string, seq[string]] =
  for (commit, tagName) in pairs:
    result.mgetOrPut(commit, @[]).add(tagName)

proc gitTagsByCommit*(
    repoRoot: string, mergedInto = ""
): Result[Table[string, seq[string]], string] =
  ## Every tag, or with `mergedInto` only those that revision contains.
  let refs = ?runGit(
    @[
      "-C", repoRoot, "for-each-ref",
      "--format=%(objectname) %(*objectname) %(refname:strip=2)",
    ] & (if mergedInto.len > 0: @["--merged", mergedInto] else: @[]) & @["refs/tags"]
  )
  ok(
    refs
      .splitLines()
      .filterIt(it.strip().len > 0)
      .mapIt(it.splitWhitespace())
      .filterIt(it.len >= 2)
      .mapIt((commit: tagCommit(it), tagName: it[^1]))
      .groupByCommit()
  )

proc gitFileAtRevision*(
    repoRoot, revision, path: string
): Result[Option[string], string] =
  let shown = ?tryRunGit(@["-C", repoRoot, "show", revision & ":" & path])
  if shown.exitCode != 0:
    return ok(none(string))
  ok(some(shown.output))

func listedNames(listing: string): seq[string] =
  listing.splitLines().filterIt(it.strip().len > 0).mapIt(it.strip())

proc gitRootEntryNames*(repoRoot, revision: string): Result[seq[string], string] =
  ok(
    nulSeparated(
      ?runGit(@["-C", repoRoot, "ls-tree", "-z", "--name-only", revision & ":"])
    )
  )

proc gitIndependentCommits*(
    repoRoot: string, commits: seq[string]
): Result[seq[string], string] =
  ## Those of `commits` that none of the others contains.
  if commits.len <= 1:
    return ok(commits)
  ok(listedNames(?runGit(@["-C", repoRoot, "merge-base", "--independent"] & commits)))

proc gitPathsAtRevision*(
    repoRoot, revision: string, paths: seq[string]
): Result[seq[string], string] =
  ## Those of `paths` that exist in the revision's tree.
  ok(
    nulSeparated(
      ?runGit(@["-C", repoRoot, "ls-tree", "-z", "--name-only", revision, "--"] & paths)
    )
  )

proc gitTreeChanges*(repoRoot: string): Result[seq[TreeChange], string] =
  ## The tracked files that differ from HEAD, staged or not. Asked without the
  ## index refresh `git status` would otherwise write back.
  let entries = nulSeparated(
    ?runGit(
      @[
        "--no-optional-locks", "-C", repoRoot, "status", "--porcelain", "-z",
        "--untracked-files=no",
      ]
    )
  )
  var changes: seq[TreeChange] = @[]
  var index = 0
  while index < entries.len:
    let entry = entries[index]
    if entry.len > 3:
      changes.add(
        TreeChange(
          path: entry[3 .. ^1], staged: entry[0] != ' ', edited: entry[1] != ' '
        )
      )
    # A rename or a copy names the path it came from in an entry of its own.
    index += (if entry[0] in {'R', 'C'}: 2 else: 1)
  ok(changes)

proc tagExists*(repoRoot: string, tag: string): Result[bool, string] =
  ## Asked before a release writes anything: `git tag` refusing a name it
  ## already knows would otherwise fail after the manifests had moved.
  let lookup = ?tryRunGit(
    @["-C", repoRoot, "rev-parse", "--verify", "--quiet", "refs/tags/" & tag]
  )
  ok(lookup.exitCode == 0)

proc gitIsShallow*(repoRoot: string): Result[bool, string] =
  ok(
    (?runGit(@["-C", repoRoot, "rev-parse", "--is-shallow-repository"])).strip() ==
      "true"
  )
