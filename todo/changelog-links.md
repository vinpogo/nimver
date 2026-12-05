# Changelog links

Changelog sections carry no commit hashes and no links. A reader cannot get
from an entry to the commit behind it.

```md
## [1.2.0](https://github.com/o/r/compare/v1.1.0...v1.2.0) - 2026-12-05
- fix: thing ([a1b2c3d](https://github.com/o/r/commit/a1b2c3d…))
```

The links are clickable wherever `CHANGELOG.md` is rendered: on GitHub or
GitLab, on npm and crates.io pages, and in a GitHub release body filled from
`nimver changelog`.

## Sketch

- Step one, no config: write the short hash after each commit line. GitHub
  already turns bare short hashes in release bodies into links.
- Step two, optional: a `[changelog] url = …` setting that turns hashes into
  commit links and section headings into compare links.

## Open questions

- `ChangeEntry` does not keep the commit hash yet.
- Is the URL configured, or read from the `origin` remote? A remote has
  several URL forms (SSH, HTTPS), and the hosts' URL shapes differ.
- Does `nimver changelog` print the links too, or plain hashes?
- Is a hash in the changelog a change to release output that existing users
  depend on?
