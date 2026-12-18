#!/usr/bin/env bash
# Cuts the release with `nimver bump`, pushes its commit and tags in one atomic
# push, and creates a GitHub release for each tag. A retry picks up a release
# that is already pushed and creates what is missing. Inputs arrive as INPUT_*
# variables, set by action.yml.
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

# jq ends its lines with CRLF on Windows.
jq() {
  command jq "$@" | tr -d '\r'
}

requireBoolean() {
  case "$2" in
    true | false) ;;
    *) fail "The $1 input is '$2'. Expected true or false." ;;
  esac
}
requireBoolean stable "$INPUT_STABLE"
requireBoolean dry-run "$INPUT_DRY_RUN"
requireBoolean github-release "$INPUT_GITHUB_RELEASE"

branch="$(git symbolic-ref --quiet --short HEAD)" ||
  fail "HEAD is not on a branch. Run the workflow on the branch to release, not on a tag or a pull request."

# The token authenticates every request to the server, whatever
# actions/checkout left configured: an empty value first drops the header it
# set. Passed through the environment so it never shows up in a command line.
basicCredential="$(printf 'x-access-token:%s' "$INPUT_TOKEN" | base64 | tr -d '\n')"
echo "::add-mask::$basicCredential"
export GIT_CONFIG_COUNT=2
export GIT_CONFIG_KEY_0="http.$GITHUB_SERVER_URL/.extraheader"
export GIT_CONFIG_VALUE_0=""
export GIT_CONFIG_KEY_1="http.$GITHUB_SERVER_URL/.extraheader"
export GIT_CONFIG_VALUE_1="AUTHORIZATION: basic $basicCredential"

if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
  echo "The clone is shallow; fetching the full history and tags nimver measures from."
  git fetch --quiet --unshallow --tags origin
fi

arguments=(bump --json)
if [ -n "$INPUT_PACKAGE" ]; then
  arguments+=("$INPUT_PACKAGE")
fi
if [ "$INPUT_STABLE" = true ]; then
  arguments+=(--stable)
fi

report="$RUNNER_TEMP/nimver-bump.json"

releaseCount() {
  jq '.releases | length' "$report"
}

# Writes the report `nimver bump` gave when it made this release commit: the
# same bump, from the commit before it and without the tags it created. Fails
# when the commit is not a release these inputs would have cut.
replayRelease() {
  local commit="$1" replay="$RUNNER_TEMP/nimver-replay" tags tag
  case "$(git log -1 --format=%s "$commit")" in
    "version: "* | "version("*) ;;
    *) return 1 ;;
  esac
  tags="$(git tag --points-at "$commit")"
  [ -n "$tags" ] || return 1

  rm -rf "$replay"
  git clone --quiet --shared --no-checkout "$(git rev-parse --show-toplevel)" "$replay" || return 1
  while IFS= read -r tag; do
    git -C "$replay" tag --delete "$tag" > /dev/null || return 1
  done <<< "$tags"
  GIT_LFS_SKIP_SMUDGE=1 git -C "$replay" checkout --quiet --detach "$commit^" || return 1
  (cd "$replay" && nimver "${arguments[@]}" --dry-run) > "$report.replay" 2> /dev/null || return 1
  jq --arg tags "$tags" \
    '.dryRun = false | .releases |= map(select(.tag as $tag | $tags | split("\n") | index($tag)))' \
    "$report.replay" > "$report" || return 1
  [ "$(releaseCount)" -gt 0 ]
}

# Re-running a job checks out the commit the first attempt started from, so
# the release that attempt pushed is the next commit on the branch.
pickUpPushedRelease() {
  local next
  git fetch --quiet --tags origin "refs/heads/$branch" || return 1
  next="$(git rev-list --first-parent --ancestry-path HEAD..FETCH_HEAD | tail -n 1)"
  [ -n "$next" ] && [ "$(git rev-parse "$next^")" = "$(git rev-parse HEAD)" ] || return 1
  replayRelease "$next" || return 1
  git merge --quiet --ff-only "$next"
}

writeOutputs() {
  {
    echo "released=$1"
    echo "releases=$(jq -c '.releases' "$report")"
    if [ "$(releaseCount)" -eq 1 ]; then
      echo "version=$(jq -r '.releases[0].version' "$report")"
      echo "tag=$(jq -r '.releases[0].tag' "$report")"
    else
      echo "version="
      echo "tag="
    fi
  } >> "$GITHUB_OUTPUT"
}

summarize() {
  jq -r --arg verb "$1" '.releases[] | "## \($verb) \(.tag)\n\n\(.changelog)\n"' "$report" >> "$GITHUB_STEP_SUMMARY"
}

finishWithNothingToRelease() {
  echo '{"releases": []}' > "$report"
  writeOutputs false
  echo "Nothing to release." >> "$GITHUB_STEP_SUMMARY"
  exit 0
}

createdReleases=0
failedReleases=""
createGithubReleases() {
  local index tag payload response="$RUNNER_TEMP/nimver-release.json"
  for index in $(seq 0 $(($(releaseCount) - 1))); do
    tag="$(jq -r ".releases[$index].tag" "$report")"
    payload="$(jq -c ".releases[$index] | {tag_name: .tag, name: .tag, body: .changelog, prerelease: .prerelease}" "$report")"
    rm -f "$response"
    if printf 'Authorization: Bearer %s\n' "$INPUT_TOKEN" |
      curl --fail-with-body --silent --show-error --retry 3 --output "$response" \
        --request POST \
        --header @- \
        --header "Accept: application/vnd.github+json" \
        --header "X-GitHub-Api-Version: 2022-11-28" \
        --data "$payload" \
        "$GITHUB_API_URL/repos/$GITHUB_REPOSITORY/releases"; then
      echo "Created GitHub release $tag"
      createdReleases=$((createdReleases + 1))
    elif jq -e 'any(.errors[]?; .code == "already_exists")' "$response" > /dev/null 2>&1; then
      echo "GitHub release $tag already exists"
    else
      cat "$response" 2> /dev/null || true
      echo
      failedReleases="$failedReleases $tag"
    fi
  done
}

failOnMissingReleases() {
  if [ -n "$failedReleases" ]; then
    fail "Pushed, but without a GitHub release:$failedReleases. Re-run this job to create what is missing."
  fi
}

if [ "$INPUT_DRY_RUN" = true ]; then
  nimver "${arguments[@]}" --dry-run > "$report"
  if [ "$(releaseCount)" -eq 0 ]; then
    finishWithNothingToRelease
  fi
  writeOutputs false
  summarize "Would release"
  exit 0
fi

if [ "${GITHUB_RUN_ATTEMPT:-1}" -gt 1 ] && pickUpPushedRelease; then
  echo "An earlier attempt already pushed this release; picking up from there."
else
  GIT_AUTHOR_NAME="$INPUT_GIT_USER_NAME" GIT_AUTHOR_EMAIL="$INPUT_GIT_USER_EMAIL" \
    GIT_COMMITTER_NAME="$INPUT_GIT_USER_NAME" GIT_COMMITTER_EMAIL="$INPUT_GIT_USER_EMAIL" \
    nimver "${arguments[@]}" > "$report"

  if [ "$(releaseCount)" -eq 0 ]; then
    # The branch may end in a release an earlier run pushed but did not finish.
    if [ "$INPUT_GITHUB_RELEASE" = false ] || ! replayRelease HEAD; then
      finishWithNothingToRelease
    fi
    createGithubReleases
    failOnMissingReleases
    if [ "$createdReleases" -eq 0 ]; then
      finishWithNothingToRelease
    fi
    writeOutputs true
    summarize "Released"
    exit 0
  fi

  refspecs=("HEAD:refs/heads/$branch")
  while IFS= read -r tag; do
    refspecs+=("refs/tags/$tag:refs/tags/$tag")
  done < <(jq -r '.releases[].tag' "$report")
  git push --atomic origin "${refspecs[@]}"
fi

writeOutputs true
if [ "$INPUT_GITHUB_RELEASE" = true ]; then
  createGithubReleases
fi
summarize "Released"
failOnMissingReleases
