#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
export RELEASE_FIXTURE="$fixture"
export GITHUB_REPOSITORY=team/sample
export RELEASE_SHA TAG_SHA NEW_SHA FIRST_DIGEST OTHER_DIGEST
printf -v RELEASE_SHA '%040d' 1
printf -v TAG_SHA '%040d' 2
printf -v NEW_SHA '%040d' 3
printf -v FIRST_DIGEST 'sha256:%064d' 4
printf -v OTHER_DIGEST 'sha256:%064d' 5
cat > "$fixture/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "$1 $2" in
  'api repos/team/sample/git/ref/tags/v1.2.3')
    printf '{"type":"tag","sha":"%s"}\n' "$TAG_SHA" ;;
  "api repos/team/sample/git/tags/$TAG_SHA")
    printf '{"type":"commit","sha":"%s"}\n' "${TAG_COMMIT:-$RELEASE_SHA}" ;;
  'release view')
    assets='[]'
    for file in "$RELEASE_FIXTURE/"*.json; do
      [[ -f "$file" ]] || continue
      assets=$(jq -c --arg name "${file##*/}" '. + [{name: $name}]' <<< "$assets")
    done
    jq -cn --argjson assets "$assets" --argjson draft "${RELEASE_DRAFT:-false}" \
      '{tagName: "v1.2.3", isDraft: $draft, assets: $assets}' ;;
  'release download')
    while [[ "$1" != --pattern ]]; do shift; done
    cat "$RELEASE_FIXTURE/$2" ;;
  'release upload')
    target="$RELEASE_FIXTURE/${4##*/}"
    [[ ! -e "$target" ]]
    cp -- "$4" "$target" ;;
  *) exit 2 ;;
esac
MOCK
chmod +x "$fixture/gh"
export PATH="$fixture:$PATH"
helper="$root/.github/actions/scripts/util/release-image.sh"
version=v1.2.3
image=ghcr.io/team/sample

result=$(bash "$helper" inspect "$version" "$image")
jq -e --arg sha "$RELEASE_SHA" '.source_revision == $sha and .digest == ""' <<< "$result" >/dev/null

reject() {
  if "$@" > "$fixture/rejected.log" 2>&1; then
    echo "Unexpected success: $*" >&2
    exit 1
  fi
}

reject bash "$helper" resolve "$version" "$image"
reject bash "$helper" save "$version" "$image" "$NEW_SHA" "$FIRST_DIGEST"
bash "$helper" save "$version" "$image" "$RELEASE_SHA" "$FIRST_DIGEST"
bash "$helper" save "$version" "$image" "$RELEASE_SHA" "$FIRST_DIGEST"
test "$(bash "$helper" resolve "$version" "$image")" = "$FIRST_DIGEST"
reject bash "$helper" save "$version" "$image" "$RELEASE_SHA" "$OTHER_DIGEST"
test "$(bash "$helper" resolve "$version" "$image")" = "$FIRST_DIGEST"

other_image=ghcr.io/team/worker
bash "$helper" save "$version" "$other_image" "$RELEASE_SHA" "$OTHER_DIGEST"
test "$(bash "$helper" resolve "$version" "$other_image")" = "$OTHER_DIGEST"
test "$(bash "$helper" resolve "$version" "$image")" = "$FIRST_DIGEST"
reject env TAG_COMMIT="$NEW_SHA" bash "$helper" resolve "$version" "$image"
reject env RELEASE_DRAFT=true bash "$helper" resolve "$version" "$image"

echo 'Release image records passed for annotated tags, multiple images, safe retries and mismatches'
