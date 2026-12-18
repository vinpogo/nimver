# Shallow-clone detection

In a shallow clone, the release tag is missing, or the commit it points to is
cut off from the history. Either way, `--merged HEAD` does not find it, and
nimver refuses with advice that is wrong there: "Tag the version it is already
on (`git tag v1.2.0`)", although that tag exists on the remote.

`actions/checkout` clones one commit deep by default. The `bump` action
unshallows before it runs nimver, but a workflow that runs `nimver` itself
after `setup`, or any other CI, still runs into this.

## Sketch

- Only on the refusal path: where `boundaryVersion.isNone()` leads to
  `noReleaseToBuildOn` (`planVersion` and `planFixedRelease` in
  `src/release.nim`), ask `git rev-parse --is-shallow-repository`. Ordinary
  runs make no extra git call.
- When the clone is shallow, advise fetching the full history instead:
  `git fetch --unshallow --tags`, or `fetch-depth: 0` in `actions/checkout`.
- `status` shows the same advice in its row instead of `(git tag …)`, so the
  release carries a flag for it next to `advisedTag`.

## Open questions

- A deep enough shallow clone can still hold the latest release. Is it worth
  a warning even when the release goes through?
