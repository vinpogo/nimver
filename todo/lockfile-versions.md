# Lockfile versions

Some package managers copy the package's own version into the lockfile, and
`bump` leaves that copy behind.

- npm: `package-lock.json` repeats `version` at the top and under
  `packages[""]`. The next `npm install` rewrites both, leaving an unrelated
  diff.
- Cargo: `Cargo.lock` has a `[[package]]` entry with the `version` of every
  crate in the workspace, the project's own included. `cargo build` updates it,
  and `cargo build --locked` probably fails until it is updated (not verified).
- pnpm does not do this, which shows it is not needed.

Listing `package-lock.json` as a second manifest updates only its top-level
`version`.

## Sketch

- When `bump` moves a manifest, also update the lockfile next to it: only the
  entries for the package's own name, nothing else in the file.
- Stage it in the same release commit.

## Open questions

- Found automatically next to the manifest, or declared in the config?
- In a Cargo workspace, one `Cargo.lock` at the root holds every member: each
  package's release would rewrite its own entry in the shared file.
- Which other lockfiles do this (yarn berry, bun)?
