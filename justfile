# List the recipes.
default:
    @just --list

# Fetch the Nim dependencies and write nimble.paths. Run once after cloning.
setup:
    nimble setup -y

# Compile the nimver binary into the repository root.
build:
    nimble build -y

# Run every test suite, or only the named ones: `just test bump cli`.
test *suites: build
    #!/usr/bin/env bash
    set -uo pipefail
    files=(tests/test_*.nim)
    if [ -n "{{ suites }}" ]; then
      files=()
      for suite in {{ suites }}; do
        files+=("tests/test_$suite.nim")
      done
    fi
    failed=()
    for file in "${files[@]}"; do
      nim c -r --hints:off --verbosity:0 --path:src "$file" || failed+=("$file")
    done
    if [ ${#failed[@]} -ne 0 ]; then
      printf 'failed: %s\n' "${failed[@]}"
      exit 1
    fi
    echo "All suites passed."

# Format the Nim sources with nph.
fmt:
    nph src tests

# Install the docs site's dependencies.
docs-install:
    pnpm --dir docs install

# Serve the docs locally, reloading on every change.
docs: docs-install
    pnpm --dir docs dev

# Build the docs site into docs/.vitepress/dist.
docs-build: docs-install
    pnpm --dir docs build

# Serve the built docs site, as GitHub Pages would.
docs-preview: docs-build
    pnpm --dir docs preview
