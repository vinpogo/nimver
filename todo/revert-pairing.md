# Revert pairing

A reverted commit still counts. With `feat: a` followed by `git revert`, the
next release lists `feat: a` and bumps minor, although the feature is gone.

## Two message shapes

- git's default: `Revert "feat: a"`. It is not a Conventional Commit, so the
  history walk skips it silently.
- Conventional: `revert: feat: a`. This is the shape the `revert = patch`
  default type matches.

Both carry the line `This reverts commit <hash>.` in the body.

## Sketch

- Recognise a revert by its `This reverts commit <hash>.` line, whatever its
  subject looks like.
- Both the revert and the commit it reverts pending: drop both from the
  release and from the changelog.
- Only the revert pending (it reverts something already released): it is a
  change of its own and should count.

## Open questions

- How should a git-shaped revert of a released commit count? It has no
  Conventional type, so `revert = patch` does not apply to it today.
- Is one `revert` config entry still clear once it covers both shapes?
- Does the commit-msg hook have to accept `Revert "..."`?
- A revert of a revert brings the original back.
