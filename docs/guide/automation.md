---
description: Reading a release from scripts with nimver bump --json, and releasing from CI with the setup and bump GitHub Actions.
---

# Scripts and CI

## JSON output

`nimver bump --json` (with or without `--dry-run`) prints the releases as JSON on stdout and everything else on stderr:

```json
{
  "dryRun": false,
  "releases": [
    {
      "package": "web",
      "previousVersion": "1.2.0",
      "version": "1.3.0",
      "tag": "web-v1.3.0",
      "prerelease": false,
      "changelog": "### Commits\n- feat: add search"
    }
  ]
}
```

`releases` is empty when there is nothing to bump, and `package` is `null` in a fixed workspace.

## GitHub Actions

- `vinpogo/nimver/setup@v5` puts `nimver` on the `PATH`.
- `vinpogo/nimver/bump@v5` releases the branch it runs on: it pushes the release commit and tags, and creates a GitHub release for each tag.

```yaml
on: workflow_dispatch
permissions:
  contents: write
jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: vinpogo/nimver/bump@v5
```

If a run fails after pushing, re-run it: it creates only the GitHub releases that are missing.

What the default `GITHUB_TOKEN` pushes does not trigger other workflows, and it cannot push past branch protection. If you need either, pass a GitHub App token (from `actions/create-github-app-token`) as `token`.

### `bump` inputs

| Input            | Default                    | Description                                                                              |
| ---------------- | -------------------------- | ---------------------------------------------------------------------------------------- |
| `package`        |                            | release only this package, in an independent workspace                                   |
| `stable`         | `false`                    | cut `1.0.0` rather than another `0.x`                                                    |
| `dry-run`        | `false`                    | work out the release and write it to the job summary, without committing, tagging or pushing |
| `github-release` | `true`                     | create a GitHub release for each tag, with its changelog entry as the notes              |
| `token`          | the workflow's token       | pushes the release and creates the GitHub release; needs `contents: write`               |
| `git-user-name`  | `github-actions[bot]`      | author and committer of the release commit and tags                                      |
| `git-user-email` | the bot's noreply address  | email of the release commit's author and committer                                       |
| `nimver-version` | the action's own version   | the nimver version to run                                                                |

### `bump` outputs

| Output     | Description                                                                                              |
| ---------- | -------------------------------------------------------------------------------------------------------- |
| `released` | `true` when a release was pushed, or a retry picked up one that already was; `false` when there was nothing to release, and on a dry run |
| `releases` | the releases cut (or, on a dry run, the ones that would be), as the JSON array `nimver bump --json` reports |
| `version`  | the version cut, when exactly one release was                                                            |
| `tag`      | the tag created, when exactly one release was                                                            |

### `setup`

`setup` takes one input, `version`: the nimver version to install, e.g. `5.8.0`. It defaults to the version of the release the action is pinned to. Its `version` output is the version installed.
