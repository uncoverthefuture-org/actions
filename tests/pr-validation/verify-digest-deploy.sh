#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture/bin" "$fixture/home" "$fixture/environment"

export ACTIVE_DIGEST PREVIOUS_DIGEST REGISTRY_DIGEST IMAGE_ID
printf -v REGISTRY_DIGEST 'sha256:%064d' 1
printf -v PREVIOUS_DIGEST 'sha256:%064d' 2
printf -v ACTIVE_DIGEST 'sha256:%064d' 3
printf -v IMAGE_ID '%064x' 4
export PODMAN_LOG="$fixture/podman.log"
export PODMAN_STARTED="$fixture/podman-started"
export PATH="$fixture/bin:$PATH"
cat > "$fixture/bin/podman" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$1 ${2:-}" in
  'container inspect')
    if [[ "$4" == '{{.Image}}' ]]; then
      printf 'sha256:%s\n' "${PODMAN_WRONG_ID:-$IMAGE_ID}"
    elif [[ -f "$PODMAN_STARTED" ]]; then
      printf 'true %s\n' "$ACTIVE_DIGEST"
    elif [[ "${PODMAN_NO_PREVIOUS:-false}" == true ]]; then
      exit 1
    else
      printf 'true %s\n' "$PREVIOUS_DIGEST"
    fi ;;
  'image inspect') printf '%s\n' "$IMAGE_ID" ;;
  'container exists') exit 1 ;;
  'network exists') : ;;
  'ps --filter') : ;;
  'info ') : ;;
  '--version ') printf 'podman version 5.0.0\n' ;;
  *)
    if [[ "$1" == pull || "$1" == run ]]; then
      printf '%s %s\n' "$1" "${@: -1}" >> "$PODMAN_LOG"
      if [[ "$1" == run ]]; then touch "$PODMAN_STARTED"; fi
      if [[ "$1" == pull && "${PODMAN_PULL_FAIL:-false}" == true ]]; then exit 1; fi
    else
      exit 1
    fi ;;
esac
MOCK
cat > "$fixture/bin/sudo" <<'MOCK'
#!/usr/bin/env bash
[[ "$*" == 'systemctl enable --now podman.socket' ]]
MOCK
cat > "$fixture/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
exit 1
MOCK
chmod +x "$fixture/bin/"*
export HOME="$fixture/home"
export REMOTE_ENV_DIR="$fixture/environment"
export REMOTE_ENV_FILE="$REMOTE_ENV_DIR/.env"
printf 'IMAGE_TAG=other\nIMAGE_DIGEST=other\n' > "$REMOTE_ENV_FILE"
export APP_SLUG=sample ENV_NAME=development
export IMAGE_REGISTRY=registry.example:5000 IMAGE_NAME=team/sample IMAGE_TAG=v2
export HOST_PORT_IN=18080 CONTAINER_PORT_IN=8080 TRAEFIK_ENABLED=false
export REGISTRY_LOGIN=false CPU_LIMIT= ENV_FILE_MOUNT_ENABLED=false
export UACTIONS_ROLLOUT_FILE="$fixture/rollout"

deploy="$root/.github/actions/scripts/app/deploy-container.sh"
run_deploy() {
  if ! bash "$deploy" > "$fixture/deploy.log" 2>&1; then
    cat "$fixture/deploy.log" >&2
    return 1
  fi
}

IMAGE_DIGEST="$REGISTRY_DIGEST" run_deploy
expected="registry.example:5000/team/sample@$REGISTRY_DIGEST"
grep -Fx "pull $expected" "$PODMAN_LOG"
grep -Fx "run $expected" "$PODMAN_LOG"
grep -Fx "active_image_digest=$ACTIVE_DIGEST" "$UACTIONS_ROLLOUT_FILE"
grep -Fx "previous_image_digest=$PREVIOUS_DIGEST" "$UACTIONS_ROLLOUT_FILE"

rm -f -- "$PODMAN_STARTED"
PODMAN_NO_PREVIOUS=true run_deploy
grep -Fx 'run registry.example:5000/team/sample:v2' "$PODMAN_LOG"
grep -Fx 'previous_image_digest=' "$UACTIONS_ROLLOUT_FILE"

rm -f -- "$UACTIONS_ROLLOUT_FILE"
if IMAGE_DIGEST="$REGISTRY_DIGEST" PODMAN_WRONG_ID=wrong bash "$deploy" > "$fixture/deploy.log" 2>&1; then
  echo 'Accepted the wrong running image' >&2
  exit 1
fi
grep -Fq 'did not match the pulled image' "$fixture/deploy.log"
test ! -e "$UACTIONS_ROLLOUT_FILE"

if IMAGE_DIGEST=invalid bash "$deploy" > "$fixture/deploy.log" 2>&1; then
  echo 'Accepted an invalid digest' >&2
  exit 1
fi
grep -Fq 'Invalid deployment image digest' "$fixture/deploy.log"

if IMAGE_DIGEST="$REGISTRY_DIGEST" USE_COMPOSE=true bash "$deploy" > "$fixture/deploy.log" 2>&1; then
  echo 'Accepted a digest in Compose mode' >&2
  exit 1
fi
grep -Fq 'only supported for single-container deployment' "$fixture/deploy.log"

: > "$PODMAN_LOG"
if IMAGE_DIGEST="$REGISTRY_DIGEST" PODMAN_PULL_FAIL=true bash "$deploy" > "$fixture/deploy.log" 2>&1; then
  echo 'Continued after an image pull failed' >&2
  exit 1
fi
test "$(cat "$PODMAN_LOG")" = "pull $expected"
test ! -e "$UACTIONS_ROLLOUT_FILE"

echo 'Digest deployment, rollout outputs, and legacy tags passed'

# Standalone Traefik on older hosts can still deploy via recreate when its
# file provider is unavailable, with strategy and snapshots left at defaults.
TRAEFIK_ENABLED=true DOMAIN_INPUT=example.com run_deploy
grep -Fq 'Overlapping containers are unavailable; using the existing recreate deployment' "$fixture/deploy.log"

# An app with a committed file route must keep its current container if the
# shared proxy loses file-routing support after a successful rollout.
release_root="$fixture/routed"
mkdir -p "$release_root/releases/active"
printf '%s\n' '{"current":"active"}' > "$release_root/state.json"
printf '%s\n' '{"strategy":"blue-green"}' > "$release_root/releases/active/release.json"
: > "$PODMAN_LOG"
if TRAEFIK_ENABLED=true DOMAIN_INPUT=example.com RELEASE_ROOT="$release_root" \
  bash "$deploy" > "$fixture/deploy.log" 2>&1; then
  echo 'A routed app was allowed to fall back to recreate' >&2
  exit 1
fi
grep -Fq 'The active release requires Traefik file routing' "$fixture/deploy.log"
test ! -s "$PODMAN_LOG"
