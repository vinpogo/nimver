# Machine-readable output

`status`, `releases` and `bump` only print text meant for people. Anything that
drives nimver from a script has to scrape lines like `Created tag v1.2.3`.

## Why

- The planned GitHub Action needs the next version, the tag and the changelog
  section `bump` cut.
- CI cannot tell "nothing to bump" from a release: both exit 0.

## Sketch

- A `--json` flag on `status`, `releases` and `bump` (including `--dry-run`).
- Per package: name, current version, track, next version, tag, bump level,
  changelog section, and the refusal and advised tag when there is one.
- Only the JSON goes to stdout. Warnings stay on stderr.

## Open questions

- Is the JSON shape a public interface from day one? Once it is released,
  changing it is a breaking change.
- One flag for every command, or a dedicated command for scripts?
