#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT

# Extract the run block from a named step in these composite manifests.
action_step() {
  awk -v id="$2" '
    /^    - / {
      if (in_run) exit
      selected = 0
    }
    $0 == "      id: " id { selected = 1 }
    selected && /^      run: \|$/ { in_run = 1; next }
    in_run && /^[[:space:]]*$/ { print ""; next }
    in_run && /^        / { print substr($0, 9); next }
    in_run { exit }
    END { if (!in_run) exit 1 }
  ' "$root/.github/actions/build/$1/action.yml"
}

action_step build-and-push paths > "$fixture/resolve.sh"
action_step select-deploy-targets select > "$fixture/select.sh"
export GITHUB_OUTPUT="$fixture/output"
mkdir -p "$fixture/repo/app"
cd "$fixture/repo"
touch Dockerfile app/Dockerfile app/container.Dockerfile

assert_paths() {
  local context=$1 dockerfile=$2 expected=$3
  : > "$GITHUB_OUTPUT"
  BUILD_CONTEXT="$context" DOCKERFILE="$dockerfile" IMAGE=example/storefront bash "$fixture/resolve.sh"
  grep -Fxq "dockerfile=$(pwd -P)/$expected" "$GITHUB_OUTPUT"
  if [[ -n "$context" || -n "$dockerfile" ]]; then
    grep -q '^cache_scope=' "$GITHUB_OUTPUT"
  elif grep -q '^cache_scope=' "$GITHUB_OUTPUT"; then
    echo 'The default build should keep the existing cache scope' >&2
    exit 1
  fi
}

assert_paths '' '' Dockerfile
assert_paths app '' app/Dockerfile
assert_paths . app/container.Dockerfile app/container.Dockerfile

params='{"app":"all","environment":"production","apps":[{"id":"storefront","context":"apps/storefront"}]}'
: > "$GITHUB_OUTPUT"
PARAMS_JSON="$params" bash "$fixture/select.sh"
test "$(cat "$GITHUB_OUTPUT")" = 'apps=[{"id":"storefront","context":"apps/storefront"}]'

for invalid in '' "$params"$'\n'"$params" '[]'; do
  : > "$GITHUB_OUTPUT"
  if PARAMS_JSON="$invalid" bash "$fixture/select.sh" 2>"$fixture/error"; then
    echo 'The selector accepted an input that was not a single JSON object' >&2
    exit 1
  fi
  test ! -s "$GITHUB_OUTPUT"
  grep -Fq 'Expected exactly one JSON object' "$fixture/error"
done

echo 'Monorepo Dockerfile discovery and selector input checks passed'
