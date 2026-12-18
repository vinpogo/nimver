# Machine-readable output

`bump --json` exists (see README, "In scripts"). `status` and `releases` still
only print text meant for people, so anything that drives them from a script
has to scrape their columns.

## Sketch

- The same `--json` flag on `status` and `releases`, in the shape `bump`
  started: camelCase keys, `package` null for a repository-wide release.
- `status` per package: name, current version, track, next version, tag,
  pending counts, and the refusal and advised tag when there is one.
- Only the JSON goes to stdout. Everything else goes to stderr.

## Open questions

- The `bump --json` shape is public now: a field it carries keeps its name and
  meaning, or the change is breaking.
