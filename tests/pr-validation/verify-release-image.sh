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
  'api repos/team/sample/branches/team%2Fdevelop')
    printf '%s\n' "${MOCK_BRANCH_HEAD:?}" ;;
  'api repos/team/sample/git/ref/tags/v1.2.3')
    printf '{"type":"tag","sha":"%s"}\n' "$TAG_SHA" ;;
  'api --paginate')
    printf '%s\n' "${MATCHING_TAGS:-[]}" ;;
  'api repos/team/sample/releases/1')
    assets='[]'
    for file in "$RELEASE_FIXTURE/"*.json; do
      [[ -f "$file" ]] || continue
      assets=$(jq -c --arg name "${file##*/}" '. + [{name: $name}]' <<< "$assets")
    done
    draft=true
    [[ ! -e "$RELEASE_FIXTURE/published" ]] || draft=false
    jq -cn --argjson assets "$assets" --arg sha "$RELEASE_SHA" --argjson draft "$draft" \
      '{tag_name: "v1.2.3", target_commitish: $sha, draft: $draft, assets: $assets}' ;;
  'api --method')
    [[ "$3 $4 $5 $6" == 'PATCH repos/team/sample/releases/1 -F draft=false' ]]
    [[ -e "$RELEASE_FIXTURE/publish-uploaded" ]]
    printf 'published\n' >> "$RELEASE_FIXTURE/published" ;;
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
    [[ "${UPLOAD_FAIL:-false}" == false ]] || exit 1
    target="$RELEASE_FIXTURE/${4##*/}"
    [[ ! -e "$target" ]]
    cp -- "$4" "$target"
    touch "$RELEASE_FIXTURE/publish-uploaded" ;;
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

draft_image=ghcr.io/team/draft
rm -f "$fixture/publish-uploaded"
reject bash "$helper" publish "$version" "$draft_image" "$NEW_SHA" "$FIRST_DIGEST" 1
reject env MATCHING_TAGS='[{"ref":"refs/tags/v1.2.3","object":{"sha":"abc"}}]' \
  bash "$helper" publish "$version" "$draft_image" "$RELEASE_SHA" "$FIRST_DIGEST" 1
reject env UPLOAD_FAIL=true bash "$helper" publish "$version" "$draft_image" "$RELEASE_SHA" "$FIRST_DIGEST" 1
test ! -e "$fixture/published"
bash "$helper" publish "$version" "$draft_image" "$RELEASE_SHA" "$FIRST_DIGEST" 1
test -f "$fixture/published"
bash "$helper" publish "$version" "$draft_image" "$RELEASE_SHA" "$FIRST_DIGEST" 1
test "$(cat "$fixture/published")" = published
test "$(bash "$helper" resolve "$version" "$draft_image")" = "$FIRST_DIGEST"

echo 'Release image records passed for annotated tags, multiple images, safe retries and mismatches'

# Run the actual action steps against the same mocked GitHub API.
extract_step() {
  awk -v name="$2" '
    $0 == "    - name: " name { step=1; next }
    step && /^    - name:/ { exit }
    step && /^      run: \|$/ { body=1; next }
    body { sub(/^        /, ""); print }
  ' "$1" > "$3"
  test -s "$3"
}

ssh_action="$root/.github/actions/app/ssh-container-deploy/action.yml"
build_action="$root/.github/actions/build/build-and-push/action.yml"
record_action="$root/.github/actions/build/register-release-image"
extract_step "$record_action/action.yml" 'Register release image digest' "$fixture/record-image.sh"
record_image=ghcr.io/team/recorded
export VERSION="$version" SOURCE_REVISION="$RELEASE_SHA"
export GITHUB_ACTION_PATH="$record_action" IMAGE_REF="$record_image@$FIRST_DIGEST"
bash -e "$fixture/record-image.sh"
bash -e "$fixture/record-image.sh"
test "$(bash "$helper" resolve "$version" "$record_image")" = "$FIRST_DIGEST"
reject env IMAGE_REF="$record_image:latest" bash -e "$fixture/record-image.sh"
reject env SOURCE_REVISION="$NEW_SHA" bash -e "$fixture/record-image.sh"
unset VERSION SOURCE_REVISION GITHUB_ACTION_PATH IMAGE_REF

extract_step "$ssh_action" 'Check branch freshness' "$fixture/freshness.sh"
extract_step "$ssh_action" 'Validate immutable image selection' "$fixture/deploy-mode.sh"
extract_step "$ssh_action" 'Validate rollout configuration' "$fixture/rollout-config.sh"
extract_step "$build_action" 'Resolve release image record' "$fixture/build-mode.sh"

export GITHUB_OUTPUT="$fixture/output" GITHUB_STEP_SUMMARY="$fixture/summary" RUNNER_TEMP="$fixture"
export VERSION="$version" IMAGE="$image" IMAGE_DIGEST='' USE_COMPOSE=false
export ROLLBACK_VERSION='' LEGACY_RELEASE_IMAGES='' RELEASE_IMAGE=true REQUIRE_IMAGE_DIGEST=false
export REQUIRE_RUNTIME_CONFIG=false VALIDATE_NETWORK_INPUTS=false ENV_B64='' ENV_CONTENT='' DOMAIN='' CONTAINER_PORT=''

deploy_mode() {
  : > "$GITHUB_OUTPUT"
  GITHUB_ACTION_PATH="$(dirname "$ssh_action")" bash -e -o pipefail "$fixture/deploy-mode.sh"
}
deploy_mode
grep -Fxq "digest=$FIRST_DIGEST" "$GITHUB_OUTPUT"
reject env GITHUB_ACTION_PATH="$(dirname "$ssh_action")" IMAGE_DIGEST="$OTHER_DIGEST" bash -e -o pipefail "$fixture/deploy-mode.sh"
grep -q 'does not match the recorded release image' "$fixture/rejected.log"
reject env GITHUB_ACTION_PATH="$(dirname "$ssh_action")" VERSION='' bash -e -o pipefail "$fixture/deploy-mode.sh"
reject env GITHUB_ACTION_PATH="$(dirname "$ssh_action")" USE_COMPOSE=true bash -e -o pipefail "$fixture/deploy-mode.sh"
reject env GITHUB_ACTION_PATH="$(dirname "$ssh_action")" IMAGE=ghcr.io/team/missing bash -e -o pipefail "$fixture/deploy-mode.sh"
grep -q 'No image digest is recorded' "$fixture/rejected.log"
RELEASE_IMAGE=false LEGACY_RELEASE_IMAGES=true deploy_mode
grep -Fxq 'digest=' "$GITHUB_OUTPUT"
RELEASE_IMAGE='' LEGACY_RELEASE_IMAGES=true deploy_mode
grep -Fxq "digest=$FIRST_DIGEST" "$GITHUB_OUTPUT"
RELEASE_IMAGE='' LEGACY_RELEASE_IMAGES=true IMAGE_DIGEST="$OTHER_DIGEST" deploy_mode
grep -Fxq "digest=$OTHER_DIGEST" "$GITHUB_OUTPUT"
ROLLBACK_VERSION=previous VERSION='' deploy_mode
grep -Fxq 'digest=' "$GITHUB_OUTPUT"

REQUIRE_IMAGE_DIGEST=true deploy_mode
grep -Fxq "digest=$FIRST_DIGEST" "$GITHUB_OUTPUT"
REQUIRE_IMAGE_DIGEST=true RELEASE_IMAGE=false IMAGE_DIGEST="$FIRST_DIGEST" deploy_mode
reject env GITHUB_ACTION_PATH="$(dirname "$ssh_action")" REQUIRE_IMAGE_DIGEST=true RELEASE_IMAGE=false bash -e -o pipefail "$fixture/deploy-mode.sh"
grep -q 'requires a digest-pinned single-container rollout' "$fixture/rejected.log"
REQUIRE_IMAGE_DIGEST=true ROLLBACK_VERSION=previous VERSION='' deploy_mode
grep -Fxq 'digest=' "$GITHUB_OUTPUT"

rollout_config() {
  GITHUB_ACTION_PATH="$(dirname "$ssh_action")" bash -e -o pipefail "$fixture/rollout-config.sh"
}
rollout_config
DOMAIN=https://api.example.com CONTAINER_PORT=65536 rollout_config
VALIDATE_NETWORK_INPUTS=true REQUIRE_RUNTIME_CONFIG=true ENV_B64=Rk9PPWJhcg== DOMAIN=api.example.com CONTAINER_PORT=5000 rollout_config
REQUIRE_RUNTIME_CONFIG=true ENV_CONTENT=FOO=bar rollout_config
REQUIRE_RUNTIME_CONFIG=true ROLLBACK_VERSION=previous rollout_config
reject env REQUIRE_RUNTIME_CONFIG=true ENV_CONTENT='  ' bash -e -o pipefail "$fixture/rollout-config.sh"
grep -q 'No runtime configuration was supplied' "$fixture/rejected.log"
reject env VALIDATE_NETWORK_INPUTS=true DOMAIN=https://api.example.com bash -e -o pipefail "$fixture/rollout-config.sh"
grep -q 'domain must be a hostname' "$fixture/rejected.log"
reject env VALIDATE_NETWORK_INPUTS=true GITHUB_ACTION_PATH="$(dirname "$ssh_action")" CONTAINER_PORT=65536 bash -e -o pipefail "$fixture/rollout-config.sh"
grep -q 'container_port must be a decimal integer' "$fixture/rejected.log"
reject env VALIDATE_NETWORK_INPUTS=true GITHUB_ACTION_PATH="$(dirname "$ssh_action")" CONTAINER_PORT=0100000 bash -e -o pipefail "$fixture/rollout-config.sh"
grep -q 'container_port must be a decimal integer' "$fixture/rejected.log"

build_mode() {
  : > "$GITHUB_OUTPUT"
  GITHUB_ACTION_PATH="$(dirname "$build_action")" bash -e -o pipefail "$fixture/build-mode.sh"
}
build_mode
grep -Fxq "revision=$RELEASE_SHA" "$GITHUB_OUTPUT"
grep -Fxq "digest=$FIRST_DIGEST" "$GITHUB_OUTPUT"
reject env GITHUB_ACTION_PATH="$(dirname "$build_action")" VERSION='' bash -e -o pipefail "$fixture/build-mode.sh"
RELEASE_IMAGE=false LEGACY_RELEASE_IMAGES=true build_mode
test ! -s "$GITHUB_OUTPUT"
RELEASE_IMAGE='' LEGACY_RELEASE_IMAGES=true build_mode
grep -Fxq "digest=$FIRST_DIGEST" "$GITHUB_OUTPUT"

export GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/team/develop GITHUB_SHA="$RELEASE_SHA"
freshness() {
  : > "$GITHUB_OUTPUT"
  VERSION="${CHECK_VERSION:-}" ROLLBACK_VERSION="${CHECK_ROLLBACK:-}" \
    bash -e -o pipefail "$fixture/freshness.sh"
}
SKIP_SUPERSEDED=true MOCK_BRANCH_HEAD="$GITHUB_SHA" freshness
grep -Fxq superseded=false "$GITHUB_OUTPUT"
SKIP_SUPERSEDED=true MOCK_BRANCH_HEAD="$NEW_SHA" freshness
grep -Fxq superseded=true "$GITHUB_OUTPUT"
grep -Fq "$NEW_SHA" "$GITHUB_STEP_SUMMARY"
reject env SKIP_SUPERSEDED=true VERSION='' bash -e -o pipefail "$fixture/freshness.sh"
reject env SKIP_SUPERSEDED=true VERSION='' MOCK_BRANCH_HEAD=invalid bash -e -o pipefail "$fixture/freshness.sh"
SKIP_SUPERSEDED=false freshness
grep -Fxq superseded=false "$GITHUB_OUTPUT"
SKIP_SUPERSEDED=true GITHUB_EVENT_NAME=workflow_dispatch freshness
grep -Fxq superseded=false "$GITHUB_OUTPUT"
SKIP_SUPERSEDED=true GITHUB_REF=refs/tags/v1.2.3 freshness
grep -Fxq superseded=false "$GITHUB_OUTPUT"
SKIP_SUPERSEDED=true CHECK_VERSION=v1.2.3 freshness
grep -Fxq superseded=false "$GITHUB_OUTPUT"
SKIP_SUPERSEDED=true CHECK_ROLLBACK=previous freshness
grep -Fxq superseded=false "$GITHUB_OUTPUT"

echo 'Release image selection, rollout validation, and superseded push checks passed'

smoke_check="$root/.github/actions/scripts/util/smoke-check.sh"
grep -A1 '^    - name: Run public HTTPS smoke check$' "$ssh_action" |
  grep -Fq "steps.freshness.outputs.superseded == 'false' && inputs.smoke_url != ''"

export SMOKE_URL=https://api.example.test/status SMOKE_EXPECTED_STATUS=200 SMOKE_AUTH_HEADER=''
bash -e "$smoke_check" validate
SMOKE_URL=https://api.example.test:8443/status bash -e "$smoke_check" validate
SMOKE_URL='https://[2001:db8::1]:8443/status' bash -e "$smoke_check" validate
reject env SMOKE_URL= bash -e "$smoke_check"
reject env SMOKE_URL=https://: bash -e "$smoke_check" validate
reject env SMOKE_URL=https://api.example.test:65536/status bash -e "$smoke_check" validate
reject env SMOKE_URL=http://api.example.test/status bash -e "$smoke_check" validate
reject env SMOKE_URL=https://user:pass@api.example.test/status bash -e "$smoke_check" validate
reject env SMOKE_EXPECTED_STATUS=999 bash -e "$smoke_check" validate
reject env SMOKE_AUTH_HEADER=$'Authorization: Bearer fixture\nX-Extra: value' bash -e "$smoke_check" validate

cat > "$fixture/curl" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$1" == --disable ]]
args=("$@")
[[ " ${args[*]} " == *" --proto =https "* ]]
[[ " ${args[*]} " != *" --location "* ]]
[[ " ${args[*]} " == *" --url $SMOKE_URL "* ]]
if [[ -n "$SMOKE_AUTH_HEADER" ]]; then
  [[ " ${args[*]} " == *" --header @- "* ]]
  [[ " ${args[*]} " != *"$SMOKE_AUTH_HEADER"* ]]
  IFS= read -r header
  [[ "$header" == "$SMOKE_AUTH_HEADER" ]]
else
  [[ " ${args[*]} " != *" --header "* ]]
fi
printf '%s' "${MOCK_HTTP_STATUS:-200}"
exit "${MOCK_CURL_EXIT:-0}"
MOCK
chmod +x "$fixture/curl"

bash -e "$smoke_check"
SMOKE_AUTH_HEADER='Authorization: Bearer fixture' bash -e "$smoke_check" validate
SMOKE_AUTH_HEADER='Authorization: Bearer fixture' SMOKE_EXPECTED_STATUS=204 MOCK_HTTP_STATUS=204 bash -e "$smoke_check"
reject env SMOKE_AUTH_HEADER='Authorization: Bearer fixture' MOCK_HTTP_STATUS=302 bash -e "$smoke_check"
grep -q 'expected HTTP 200 and received HTTP 302' "$fixture/rejected.log"
if grep -q 'Bearer fixture' "$fixture/rejected.log"; then
  exit 1
fi
reject env MOCK_CURL_EXIT=28 bash -e "$smoke_check"
grep -q 'could not complete the request' "$fixture/rejected.log"

echo 'Public HTTPS smoke checks passed'
