#!/usr/bin/env bash
# Drives bump/bump.sh the way a runner would, against a local remote and a
# `curl` that stands in for the GitHub API. Needs a built nimver at the
# repository root, and jq.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export GIT_CONFIG_GLOBAL="$work/gitconfig"
git config --global user.name tester
git config --global user.email tester@example.com
git config --global init.defaultBranch main

mkdir "$work/bin"
ln -s "$root/nimver" "$work/bin/nimver"
cat > "$work/bin/curl" <<'FAKE'
#!/usr/bin/env bash
cat > /dev/null
while [ $# -gt 0 ]; do
  case "$1" in
    --data) payload="$2" ;;
    --output) output="$2" ;;
  esac
  shift
done
tag="$(jq -r .tag_name <<< "$payload")"
if grep -qxF "$tag" "$API/broken" 2> /dev/null; then
  printf '{"message":"broken"}' > "$output"
  exit 22
elif grep -qxF "$tag" "$API/releases" 2> /dev/null; then
  printf '{"errors":[{"code":"already_exists"}]}' > "$output"
  exit 22
fi
echo "$tag" >> "$API/releases"
echo "$payload" >> "$API/payloads"
echo '{}' > "$output"
FAKE
chmod +x "$work/bin/curl"
export PATH="$work/bin:$PATH"

check() {
  if [ "$2" != "$3" ]; then
    echo "    $1: expected '$3', got '$2'"
    failed=1
  fi
}

commit() {
  mkdir -p "$(dirname "$1")"
  echo "$2" >> "$1"
  git add -A
  git commit -q -m "$2"
}

# In the current directory: `remote.git`, whose main holds a release to build
# on and a pending feature for each package.
singleRepo() {
  git init -q src
  (
    cd src || exit
    echo 'version = "1.0.0"' > pkg.nimble
    nimver init > /dev/null
    commit pkg.nimble "chore: init" && git checkout -q HEAD -- .
    git tag -a v1.0.0 -m v1.0.0
    commit a.txt "feat: add a"
  )
  git clone -q --bare src remote.git
}

monorepo() {
  git init -q src
  (
    cd src || exit
    mkdir web cli
    echo 'version = "1.0.0"' > web/web.nimble
    echo 'version = "1.0.0"' > cli/cli.nimble
    nimver init > /dev/null
    printf '\n[workspace]\nstrategy = independent\n[package.web]\nmanifest = web/web.nimble\n[package.cli]\nmanifest = cli/cli.nimble\n' >> .nimver/config.ini
    commit a.txt "chore: init"
    git tag -a web-v1.0.0 -m web-v1.0.0
    git tag -a cli-v1.0.0 -m cli-v1.0.0
    commit web/a.txt "feat: web"
    commit cli/a.txt "feat: cli"
  )
  git clone -q --bare src remote.git
}

# Checks main out one commit deep, as actions/checkout does, optionally with
# the branch at an older commit, as it does when a job is re-run.
checkout() {
  rm -rf job
  git init -q job
  git -C job remote add origin "file://$PWD/remote.git"
  git -C remote.git config uploadpack.allowAnySHA1InWant true
  git -C job fetch -q --depth 1 --no-tags origin "$(git -C remote.git rev-parse "${1:-main}")"
  git -C job checkout -q -B main FETCH_HEAD
}

runAction() {
  rm -rf runner && mkdir -p runner api
  (
    cd job || exit
    env INPUT_PACKAGE= INPUT_STABLE=false INPUT_DRY_RUN=false INPUT_GITHUB_RELEASE=true \
      INPUT_TOKEN=token INPUT_GIT_USER_NAME=bot INPUT_GIT_USER_EMAIL=bot@example.com \
      GITHUB_SERVER_URL=https://github.com GITHUB_API_URL=https://api.github.com \
      GITHUB_REPOSITORY=o/r GITHUB_OUTPUT="$PWD/../runner/output" \
      GITHUB_STEP_SUMMARY="$PWD/../runner/summary" RUNNER_TEMP="$PWD/../runner" \
      API="$PWD/../api" "$@" bash "$root/bump/bump.sh"
  ) > log 2>&1
  code=$?
}

output() { sed -n "s/^$1=//p" runner/output 2> /dev/null; }
released() { sort api/releases 2> /dev/null | xargs; }
remoteTags() { git -C remote.git tag | xargs; }

test_releases_and_pushes() {
  singleRepo && checkout && runAction
  check code "$code" 0
  check released "$(output released)" true
  check tag "$(output tag)" v1.1.0
  check "remote tags" "$(remoteTags)" "v1.0.0 v1.1.0"
  check "github releases" "$(released)" v1.1.0
}

test_nothing_to_release() {
  singleRepo && checkout && runAction && checkout && runAction
  check code "$code" 0
  check released "$(output released)" false
  check releases "$(output releases)" "[]"
  check "remote tags" "$(remoteTags)" "v1.0.0 v1.1.0"
}

test_dry_run_changes_nothing() {
  singleRepo && checkout && runAction INPUT_DRY_RUN=true
  check code "$code" 0
  check released "$(output released)" false
  check tag "$(output tag)" v1.1.0
  check "remote tags" "$(remoteTags)" v1.0.0
  check "github releases" "$(released)" ""
}

test_misspelled_boolean_is_refused() {
  singleRepo && checkout && runAction INPUT_DRY_RUN=True
  check code "$code" 1
  check "remote tags" "$(remoteTags)" v1.0.0
}

test_rejected_push_reports_nothing() {
  singleRepo && checkout
  (cd src && commit b.txt "fix: b" && git push -q ../remote.git main)
  runAction
  check code "$code" 1
  check outputs "$(cat runner/output 2> /dev/null)" ""
  check "remote tags" "$(remoteTags)" v1.0.0
}

# Leaves cli without its GitHub release, web with it.
halfFinished() {
  monorepo && checkout
  before="$(git -C remote.git rev-parse main)"
  mkdir -p api && echo cli-v1.1.0 > api/broken
  runAction
  check "first code" "$code" 1
  check "first releases" "$(released)" web-v1.1.0
  check "first annotation" "$(grep -c '^::error::Pushed, but without a GitHub release: cli-v1.1.0\.' log)" 1
  rm api/broken
}

test_rerun_creates_only_what_is_missing() {
  halfFinished && checkout "$before" && runAction GITHUB_RUN_ATTEMPT=2
  check code "$code" 0
  check "github releases" "$(released)" "cli-v1.1.0 web-v1.1.0"
  check released "$(output released)" true
  check releases "$(output releases | jq -r '[.[] | "\(.package) \(.previousVersion) \(.version)"] | join(", ")')" "cli 1.0.0 1.1.0, web 1.0.0 1.1.0"
  check notes "$(tail -n 1 api/payloads | jq -r .body | xargs)" "### Commits - feat: cli"
  check "checked out" "$(git -C job rev-parse HEAD)" "$(git -C remote.git rev-parse main)"
}

test_new_run_creates_only_what_is_missing() {
  halfFinished && checkout && runAction
  check code "$code" 0
  check "github releases" "$(released)" "cli-v1.1.0 web-v1.1.0"
  check released "$(output released)" true
}

test_rerun_repeats_the_outputs_of_a_finished_release() {
  singleRepo && before="$(git -C remote.git rev-parse main)" && checkout && runAction
  checkout "$before" && runAction GITHUB_RUN_ATTEMPT=2
  check code "$code" 0
  check released "$(output released)" true
  check tag "$(output tag)" v1.1.0
  check "remote tags" "$(remoteTags)" "v1.0.0 v1.1.0"
}

test_rerun_keeps_the_prerelease_number() {
  singleRepo
  (cd src && nimver track enter rc > /dev/null && commit b.txt "chore: enter rc" && git push -q ../remote.git main)
  before="$(git -C remote.git rev-parse main)"
  checkout && runAction
  checkout "$before" && runAction GITHUB_RUN_ATTEMPT=2
  check code "$code" 0
  check tag "$(output tag)" v1.1.0-rc.1
  check prerelease "$(jq -r .prerelease api/payloads)" true
}

test_rerun_after_a_failure_before_the_push_releases() {
  singleRepo && checkout && runAction GITHUB_RUN_ATTEMPT=2
  check code "$code" 0
  check tag "$(output tag)" v1.1.0
  check "github releases" "$(released)" v1.1.0
}

test_rerun_leaves_another_packages_release_alone() {
  monorepo && checkout && runAction INPUT_PACKAGE=cli
  checkout && runAction INPUT_PACKAGE=web GITHUB_RUN_ATTEMPT=2
  check code "$code" 0
  check tag "$(output tag)" web-v1.1.0
  check "github releases" "$(released)" "cli-v1.1.0 web-v1.1.0"
}

tests="$(declare -F | sed -n 's/^declare -f \(test_.*\)/\1/p')"
for name in $tests; do
  mkdir "$work/$name"
  (
    cd "$work/$name" || exit 1
    failed=0
    "$name"
    if [ "$failed" -ne 0 ]; then
      sed 's/^/    | /' log
    fi
    exit "$failed"
  ) > "$work/$name.result" 2>&1 &
  echo "$!" > "$work/$name.pid"
done

status=0
for name in $tests; do
  if wait "$(cat "$work/$name.pid")"; then
    echo "[OK] $name"
  else
    echo "[FAILED] $name"
    status=1
  fi
  cat "$work/$name.result"
done
exit "$status"
