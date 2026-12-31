#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP_DIR=$(mktemp -d)
trap 'chmod -R u+w "$TMP_DIR"; rm -rf "$TMP_DIR"' EXIT
mkdir -p "$TMP_DIR/bin" "$TMP_DIR/home"
export MOCK_ROOT="$TMP_DIR/mock"
mkdir -p "$MOCK_ROOT"
cat > "$TMP_DIR/bin/podman" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$MOCK_ROOT/calls"
case "$1 $2" in
  'inspect traefik')
    [[ "${MOCK_NO_PROXY:-false}" != true ]] || exit 1
    jq -n --arg dynamic "$TRAEFIK_DYNAMIC_DIR" '[{State:{Running:true},Mounts:[{Source:$dynamic,Destination:"/etc/traefik/dynamic"}],NetworkSettings:{Ports:{"80/tcp":[{HostPort:"18080"}]},Networks:{"traefik-network":{}}}}]';;
  'inspect legacy-app')
    jq -n '[{Config:{Labels:{"traefik.enable":"true","traefik.http.routers.bg-router.rule":"Host(\"example.com\")"}}}]';;
  'image inspect')
    if [[ "$*" == *Healthcheck* ]]; then
      if [[ "${MOCK_NO_HEALTH:-false}" == true ]]; then echo null; else echo '{"Test":["CMD","true"]}'; fi
    elif [[ "${@: -1}" == sha256:* ]]; then
      printf '%s\n' "${@: -1}"
    else
      printf '%064d\n' "${MOCK_IMAGE:-1}"
    fi;;
  'image exists') [[ -f "$MOCK_ROOT/image-${3#sha256:}" ]];;
  'container exists') [[ -f "$MOCK_ROOT/$3" ]];;
  'container inspect')
    image=$(cat "$MOCK_ROOT/${@: -1}")
    case "$4" in
      '{{.Image}}') printf '%s\n' "${image#sha256:}" ;;
      '{{.State.Running}} {{.ImageDigest}}') printf 'true %s\n' "$image" ;;
      *) exit 1 ;;
    esac;;
  'save --format')
    archive="$5"
    config="${@: -1}"
    if [[ "${MOCK_ARCHIVE_CONVERT:-false}" == true ]]; then printf -v config 'sha256:%064d' 14; fi
    stage=$(mktemp -d)
    config_file="${config#sha256:}.json"
    jq -n --arg config "$config_file" '[{Config:$config}]' > "$stage/manifest.json"
    printf '%s\n' '{"config":{"Healthcheck":{"Test":["CMD","true"]}}}' > "$stage/$config_file"
    tar -cf "$archive" -C "$stage" manifest.json "$config_file"
    rm -rf "$stage";;
  'load --input')
    config=$(tar -xOf "$3" manifest.json | jq -r '.[0].Config')
    touch "$MOCK_ROOT/image-${config%.json}";;
  'info --format') echo false;;
  'inspect --format')
    image=$(cat "$MOCK_ROOT/${@: -1}")
    if [[ "$3" == '{{json .NetworkSettings.Networks}}' ]]; then
      jq -n --arg ip "10.90.0.$((10#${image: -2} + 10))" '{"traefik-network": {IPAddress:$ip}}'
    elif [[ "${MOCK_UNHEALTHY:-false}" == true && "$image" == *0002 ]]; then
      echo '{"Status":"exited"}'
    else
      echo '{"Status":"running","Health":{"Status":"healthy"}}'
    fi;;
  'run -d')
    name=''; previous=''
    for arg in "$@"; do [[ "$previous" != --name ]] || name="$arg"; previous="$arg"; done
    printf '%s' "${@: -1}" > "$MOCK_ROOT/$name";;
  'stop --time') touch "$MOCK_ROOT/${@: -1}.stopped";;
  'rm legacy-app') rm -f "$MOCK_ROOT/$2";;
  'rm --force') rm -f "$MOCK_ROOT/${@: -1}";;
  *) echo "unexpected podman call: $*" >&2; exit 1;;
esac
MOCK
chmod +x "$TMP_DIR/bin/podman"
export PATH="$TMP_DIR/bin:$PATH"
source "$REPO_ROOT/.github/actions/scripts/app/release-manager.sh"
export QUADLET_ENABLED=false
ROOT="$TMP_DIR/home/releases"
ENV_FILE="$TMP_DIR/app.env"
printf 'TOKEN=first\n' > "$ENV_FILE"
release_deploy "$ROOT" "$ENV_FILE" podman run -d --name sample --env-file "$ENV_FILE" -v "$ENV_FILE:/app/.env:ro" --memory 512m image:v1
FIRST=$(jq -r .current "$ROOT/state.json")
test "$(cat "$ROOT/releases/$FIRST/.env")" = TOKEN=first
jq -e --arg env "$ROOT/releases/$FIRST/.env" '.argv | index($env) != null' "$ROOT/releases/$FIRST/release.json" >/dev/null
printf 'TOKEN=second\n' > "$ENV_FILE"
export MOCK_IMAGE=2
release_deploy "$ROOT" "$ENV_FILE" podman run -d --name sample --env-file "$ENV_FILE" --memory 1g image:v2
SECOND=$(jq -r .current "$ROOT/state.json")
test "$FIRST" != "$SECOND"
test "$(cat "$ROOT/releases/$FIRST/.env")" = TOKEN=first
test "$(jq -r .previous "$ROOT/state.json")" = "$FIRST"
release_rollback "$ROOT" previous
test "$(jq -r .current "$ROOT/state.json")" = "$FIRST"
test "$(jq -r .previous "$ROOT/state.json")" = "$SECOND"
export MOCK_UNHEALTHY=true
if release_deploy "$ROOT" "$ENV_FILE" podman run -d --name sample --env-file "$ENV_FILE" image:v2; then echo 'unhealthy release was accepted' >&2; exit 1; fi
test "$(jq -r .current "$ROOT/state.json")" = "$FIRST"
test "$(cat "$MOCK_ROOT/sample")" = "$(jq -r .image "$ROOT/releases/$FIRST/release.json")"
test ! -d "$ROOT/.lock"
mkdir "$ROOT/.lock"
if release_rollback "$ROOT" previous; then echo 'lock was bypassed' >&2; exit 1; fi
rmdir "$ROOT/.lock"
if release_rollback "$ROOT" ../escape; then echo 'unsafe id was accepted' >&2; exit 1; fi
export MOCK_NO_HEALTH=true
if release_deploy "$ROOT" "$ENV_FILE" podman run -d --name sample --env-file "$ENV_FILE" image:v2; then echo 'missing healthcheck accepted' >&2; exit 1; fi
unset MOCK_NO_HEALTH
test "$(jq -r .current "$ROOT/state.json")" = "$FIRST"
test "$(cat "$MOCK_ROOT/sample")" = "$(jq -r .image "$ROOT/releases/$FIRST/release.json")"
# Every user argument is serialized literally, including spaces and shell syntax.
export MOCK_IMAGE=3
printf 'TOKEN=third\n' > "$ENV_FILE"
release_deploy "$ROOT" "$ENV_FILE" podman run -d --name sample --env-file "$ENV_FILE" --label 'literal=$(touch unexpected)' image:v3
THIRD=$(jq -r .current "$ROOT/state.json")
jq -e '.argv | index("literal=$(touch unexpected)") != null' "$ROOT/releases/$THIRD/release.json" >/dev/null
test ! -e unexpected
release_rollback "$ROOT" v1
# An arbitrary/missing image tag must not fall back to the registry.
if release_rollback "$ROOT" missing-tag; then echo 'unknown tag accepted' >&2; exit 1; fi
# A repeated successful image tag selects the newest configuration snapshot.
export MOCK_IMAGE=4
printf 'TOKEN=updated-v1\n' > "$ENV_FILE"
release_deploy "$ROOT" "$ENV_FILE" podman run -d --name sample --env-file "$ENV_FILE" image:v1
NEW_FIRST=$(jq -r .current "$ROOT/state.json")
release_rollback "$ROOT" v3
release_rollback "$ROOT" v1
test "$(jq -r .current "$ROOT/state.json")" = "$NEW_FIRST"
test "$(cat "$ROOT/releases/$NEW_FIRST/.env")" = TOKEN=updated-v1
# A failed redeployment of the same tag must not replace the successful lookup.
export MOCK_IMAGE=2
if release_deploy "$ROOT" "$ENV_FILE" podman run -d --name sample --env-file "$ENV_FILE" image:v1; then echo 'failed duplicate tag activated' >&2; exit 1; fi
release_rollback "$ROOT" v1
test "$(jq -r .current "$ROOT/state.json")" = "$NEW_FIRST"
# Mutating captured configuration invalidates a release before any switch.
chmod u+w "$ROOT/releases/$SECOND/.env"
printf 'TOKEN=tampered\n' > "$ROOT/releases/$SECOND/.env"
if release_rollback "$ROOT" v2; then echo 'tampered release was accepted' >&2; exit 1; fi
test "$(jq -r .current "$ROOT/state.json")" = "$NEW_FIRST"
bash -n "$ROOT/releases/$FIRST/start.sh"
# Exercise actual setup, action output and runner rollback with the default path.
(
  export HOME="$TMP_DIR/path-home" ENV_FILE_PATH_BASE='~/deployments'
  export APP_SLUG=path-app ENV_NAME=production RELEASE_SNAPSHOTS=true
  export DEPLOYMENT_STRATEGY=recreate MOCK_UNHEALTHY=false MOCK_IMAGE=1
  export ENV_B64='' ENV_CONTENT='' DEBUG=false
  unset RELEASE_ROOT REMOTE_DEPLOYMENT_DIR REMOTE_ENV_DIR REMOTE_ENV_FILE
  mkdir -p "$HOME"
  # Avoid using host sudo while exercising the real directory setup script.
  printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP_DIR/bin/sudo"
  chmod +x "$TMP_DIR/bin/sudo"
  source "$REPO_ROOT/.github/actions/scripts/app/setup-env-file.sh"
  expected="$HOME/deployments/production/path-app/managed"
  test "$RELEASE_ROOT" = "$expected"
  test ! -e "$HOME/~"
  release_deploy "$RELEASE_ROOT" "$REMOTE_ENV_FILE" podman run -d --name path-app -p 8081:3000 --env-file "$REMOTE_ENV_FILE" image:path-v1
  first=$(jq -r .current "$RELEASE_ROOT/state.json")
  # Extract the SSH action's real remote port-reader body.
  awk '
    /<<\047EOF_PORT\047/ { selected=1; next }
    selected && /^        EOF_PORT$/ { exit }
    selected { sub(/^        /, ""); print }
  ' "$REPO_ROOT/.github/actions/app/ssh-container-deploy/action.yml" > "$TMP_DIR/port-reader.sh"
  test -s "$TMP_DIR/port-reader.sh"
  read_port() { bash "$TMP_DIR/port-reader.sh" "$ENV_FILE_PATH_BASE" "$ENV_NAME" "$APP_SLUG" true; }
  # Stale legacy metadata must never override committed managed state.
  printf '9999\n' > "$HOME/deployments/production/path-app/.host-port"
  test "$(read_port)" = 8081
  export MOCK_IMAGE=3
  release_deploy "$RELEASE_ROOT" "$REMOTE_ENV_FILE" podman run -d --name path-app -p 8082:3000 --env-file "$REMOTE_ENV_FILE" image:path-v2
  test "$(read_port)" = 8082
  export MOCK_IMAGE=2 MOCK_UNHEALTHY=true
  if release_deploy "$RELEASE_ROOT" "$REMOTE_ENV_FILE" podman run -d --name path-app -p 8083:3000 --env-file "$REMOTE_ENV_FILE" image:path-failed; then
    echo 'unhealthy candidate changed committed port' >&2; exit 1
  fi
  test "$(read_port)" = 8082
  export MOCK_UNHEALTHY=false ROLLBACK_VERSION=path-v1
  unset RELEASE_ROOT
  bash "$REPO_ROOT/.github/actions/scripts/app/run-deployment.sh"
  test "$(jq -r .current "$expected/state.json")" = "$first"
  test "$(read_port)" = 8081
  # Custom bases, including spaces, use the same output reader.
  custom="$HOME/custom releases"
  mkdir -p "$custom/production/path-app/managed"
  cp "$expected/state.json" "$custom/production/path-app/managed/state.json"
  test "$(bash "$TMP_DIR/port-reader.sh" "$custom" production path-app true)" = 8081
  test "$(bash "$TMP_DIR/port-reader.sh" '~/deployments' production path-app false)" = 9999
)

# Exercise the real action's validation without connecting to any remote host.
awk '
  /^    - name: Validate release options$/ { selected=1; next }
  selected && /^    - name:/ { exit }
  selected && /^      run: \|$/ { body=1; next }
  body { sub(/^        /, ""); print }
' "$REPO_ROOT/.github/actions/app/common/release-options/action.yml" > "$TMP_DIR/options.sh"
for enabled in true false; do
  env RELEASE_SNAPSHOTS="$enabled" ROLLBACK_VERSION='' GITHUB_OUTPUT="$TMP_DIR/options-output" bash "$TMP_DIR/options.sh"
done
if env RELEASE_SNAPSHOTS=false ROLLBACK_VERSION=previous GITHUB_OUTPUT="$TMP_DIR/options-output" bash "$TMP_DIR/options.sh"; then echo 'unmanaged rollback accepted' >&2; exit 1; fi
if env RELEASE_SNAPSHOTS=true ROLLBACK_VERSION='../escape' GITHUB_OUTPUT="$TMP_DIR/options-output" bash "$TMP_DIR/options.sh"; then echo 'invalid action release id accepted' >&2; exit 1; fi
# Mock only infrastructure. Promotion/recovery use the real route writer and
# verification loop, and inspect its emitted routing configuration.
cat > "$TMP_DIR/bin/curl" <<'CURL'
#!/usr/bin/env bash
set -euo pipefail
headers=''
url="${@: -1}"
while (($#)); do
  if [[ "$1" == --dump-header ]]; then headers="$2"; shift; fi
  shift
done
if [[ -z "$headers" ]]; then
  printf 'candidate %s\n' "$url" >> "$MOCK_ROOT/calls"
  if [[ "${MOCK_CANDIDATE_FAIL:-false}" == true && "$url" == *'10.90.0.17:'* ]]; then
    printf 503
  else
    printf 200
  fi
  exit 0
fi
if [[ "$url" == http:* && "$url" != *:18080/* ]]; then exit 1; fi
route="$TRAEFIK_DYNAMIC_DIR/uactions-bg-router.yaml"
if [[ ! -f "$route" && -f "$MOCK_ROOT/legacy-app" ]]; then
  printf 'HTTP/1.1 200 OK\r\n' > "$headers"
  printf 200
  exit 0
fi
name=$(jq -r '.http.services["bg-router"].loadBalancer.servers[0].url' "$route")
name=${name#http://}; name=${name%:*}
printf 'route %s\n' "$name" >> "$MOCK_ROOT/calls"
if [[ "${MOCK_ROUTE_FAIL:-false}" == true && "$(cat "$MOCK_ROOT/$name")" == *0005 ]]; then printf 503; exit 0; fi
id=$(jq -r '.http.middlewares["bg-router-release"].headers.customResponseHeaders["X-UActions-Release"]' "$route")
printf 'HTTP/1.1 200 OK\r\nX-UActions-Release: %s\r\n' "$id" > "$headers"
printf 200
CURL
cat > "$TMP_DIR/bin/sleep" <<'SLEEP'
#!/usr/bin/env bash
exit 0
SLEEP
chmod +x "$TMP_DIR/bin/curl" "$TMP_DIR/bin/sleep"
export TRAEFIK_DYNAMIC_DIR="$TMP_DIR/dynamic"
mkdir "$TRAEFIK_DYNAMIC_DIR"
export DEPLOYMENT_STRATEGY=blue-green TRAEFIK_ENABLED=true ROUTER_NAME=bg-router
export DOMAIN=example.com CONTAINER_PORT=3000 TRAEFIK_ENABLE_ACME=false READINESS_PATH=/health
BG_ROOT="$TMP_DIR/bg"
export MOCK_IMAGE=3
release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' --label traefik.enable=true image:blue
BLUE=$(jq -r .current "$BG_ROOT/state.json")
BLUE_NAME=$(jq -r .container "$BG_ROOT/releases/$BLUE/release.json")
jq -e '.strategy == "blue-green" and ([.argv[] | select(startswith("traefik."))] == ["traefik.enable=false"])' "$BG_ROOT/releases/$BLUE/release.json" >/dev/null
export MOCK_IMAGE=4
release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:green
GREEN=$(jq -r .current "$BG_ROOT/state.json")
GREEN_NAME=$(jq -r .container "$BG_ROOT/releases/$GREEN/release.json")
test "$BLUE_NAME" != "$GREEN_NAME"
test -f "$MOCK_ROOT/$BLUE_NAME"
test ! -f "$MOCK_ROOT/$BLUE_NAME.stopped"
test "$(jq -r '.http.middlewares["bg-router-release"].headers.customResponseHeaders["X-UActions-Release"]' "$TRAEFIK_DYNAMIC_DIR/uactions-bg-router.yaml")" = "$GREEN"
release_rollback "$BG_ROOT" blue
test "$(jq -r .current "$BG_ROOT/state.json")" = "$BLUE"
test -f "$MOCK_ROOT/$GREEN_NAME"
# A healthy container with a failing public readiness route must restore traffic
# and leave the committed active release unchanged.
export MOCK_IMAGE=5 MOCK_ROUTE_FAIL=true
if release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:broken-route; then echo 'broken public route accepted' >&2; exit 1; fi
test "$(jq -r .current "$BG_ROOT/state.json")" = "$BLUE"
test "$(jq -r '.http.middlewares["bg-router-release"].headers.customResponseHeaders["X-UActions-Release"]' "$TRAEFIK_DYNAMIC_DIR/uactions-bg-router.yaml")" = "$BLUE"
if release_rollback "$BG_ROOT" broken-route; then echo 'failed blue-green release indexed' >&2; exit 1; fi
# Published ports would collide with the live release and must be rejected.
if release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app -p 3000:3000 --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:invalid; then echo 'published port accepted' >&2; exit 1; fi
# Candidate startup failure must not touch the stable route or live container.
export MOCK_IMAGE=2
if release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:unhealthy; then echo 'unhealthy candidate accepted' >&2; exit 1; fi
test "$(jq -r .current "$BG_ROOT/state.json")" = "$BLUE"
test ! -f "$MOCK_ROOT/$BLUE_NAME.stopped"
export MOCK_IMAGE=6
release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:third
THIRD_BG=$(jq -r .current "$BG_ROOT/state.json")
test "$(jq -r .previous "$BG_ROOT/state.json")" = "$BLUE"
test -f "$MOCK_ROOT/$GREEN_NAME.stopped"
test ! -f "$MOCK_ROOT/$BLUE_NAME.stopped"
export MOCK_NO_PROXY=true
if release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:no-proxy; then echo 'missing proxy accepted' >&2; exit 1; fi
unset MOCK_NO_PROXY
test "$(jq -r .current "$BG_ROOT/state.json")" = "$THIRD_BG"
# Replay a TLS snapshot's route settings, including host aliases and redirects.
export TRAEFIK_ENABLE_ACME=true
release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com") || Host("www.example.com")' image:tls
jq -e '.http.routers["bg-router"].tls.certResolver == "letsencrypt" and .http.middlewares["bg-router-redirect"].redirectScheme.scheme == "https"' "$TRAEFIK_DYNAMIC_DIR/uactions-bg-router.yaml" >/dev/null
release_rollback "$BG_ROOT" blue
jq -e '.http.routers["bg-router"].tls == null and .http.routers["bg-router"].entryPoints == ["web"]' "$TRAEFIK_DYNAMIC_DIR/uactions-bg-router.yaml" >/dev/null
# A candidate can pass its image HEALTHCHECK while its application endpoint
# returns 503. Such a candidate must never reach the public router.
export MOCK_IMAGE=7 MOCK_CANDIDATE_FAIL=true
: > "$MOCK_ROOT/calls"
if release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:unready; then echo 'unready candidate accepted' >&2; exit 1; fi
grep -Fq 'candidate http://10.90.0.17:3000/health' "$MOCK_ROOT/calls"
! grep -q '^route ' "$MOCK_ROOT/calls"
test "$(jq -r .current "$BG_ROOT/state.json")" = "$BLUE"
unset MOCK_CANDIDATE_FAIL

# An explicitly pinned registry image can get an archive-specific config ID.
# Preserve that ID and the human-readable tag for a cold, offline rollback.
export MOCK_IMAGE=8 MOCK_ARCHIVE_CONVERT=true
printf -v registry_digest 'sha256:%064d' 99
export UACTIONS_ROLLOUT_FILE="$TMP_DIR/rollout"
MANAGED_RELEASE_TAG=v8 release_deploy "$BG_ROOT" "$ENV_FILE" podman run -d --name bg-app --env-file "$ENV_FILE" --network traefik-network \
  --label 'traefik.http.routers.bg-router.rule=Host("example.com")' "image@$registry_digest"
PINNED=$(jq -r .current "$BG_ROOT/state.json")
pinned_snapshot="$BG_ROOT/releases/$PINNED/release.json"
jq -e --arg ref "image@$registry_digest" '.requested_image == $ref and .tag == "v8" and .image != .source_image and (.argv | last) == .image' "$pinned_snapshot" >/dev/null
pinned_image=$(jq -r .image "$pinned_snapshot")
grep -Fx "active_image_digest=$pinned_image" "$UACTIONS_ROLLOUT_FILE"
release_rollback "$BG_ROOT" blue
rm "$MOCK_ROOT/image-${pinned_image#sha256:}"
release_rollback "$BG_ROOT" v8
test "$(jq -r .current "$BG_ROOT/state.json")" = "$PINNED"
test -f "$MOCK_ROOT/image-${pinned_image#sha256:}"
release_rollback "$BG_ROOT" blue
unset MOCK_ARCHIVE_CONVERT UACTIONS_ROLLOUT_FILE
if env DEPLOYMENT_STRATEGY=canary RELEASE_SNAPSHOTS=false ROLLBACK_VERSION='' GITHUB_OUTPUT="$TMP_DIR/options-output" bash "$TMP_DIR/options.sh"; then echo 'unsupported strategy accepted' >&2; exit 1; fi
env DEPLOYMENT_STRATEGY=blue-green RELEASE_SNAPSHOTS=false ROLLBACK_VERSION='' GITHUB_OUTPUT="$TMP_DIR/options-output" bash "$TMP_DIR/options.sh"
grep -Fxq enabled=true "$TMP_DIR/options-output"

# Normal deployment uses HTTP readiness even for images without HEALTHCHECK.
export TRAEFIK_DYNAMIC_DIR="$TMP_DIR/default-dynamic" TRAEFIK_ENABLE_ACME=false
mkdir "$TRAEFIK_DYNAMIC_DIR"
export DEFAULT_ROUTED_UPDATE=true MOCK_IMAGE=5 MOCK_NO_HEALTH=true MOCK_ROUTE_FAIL=true
export HOME="$TMP_DIR/home" APP_SLUG=legacy ENV_NAME=app
unit_dir="$HOME/.config/containers/systemd"
mkdir -p "$unit_dir"
touch "$unit_dir/legacy-app.container"
cat > "$TMP_DIR/bin/systemctl" <<'SYSTEMCTL'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >> "$MOCK_ROOT/calls"
if [[ "$2" == show ]]; then echo loaded; fi
SYSTEMCTL
chmod +x "$TMP_DIR/bin/systemctl"
printf -v legacy_image 'sha256:%064d' 3
printf -v new_image 'sha256:%064d' 5
printf '%s' "$legacy_image" > "$MOCK_ROOT/legacy-app"
touch "$MOCK_ROOT/image-${new_image#sha256:}"
default_root="$TMP_DIR/default"
default_deploy() {
  release_deploy "$default_root" "$ENV_FILE" podman run -d --name legacy-app --env-file "$ENV_FILE" \
    --network traefik-network --label 'traefik.http.routers.bg-router.rule=Host("example.com")' image:next
}
if default_deploy; then echo 'failed default promotion accepted' >&2; exit 1; fi
test ! -f "$default_root/state.json"
test -f "$MOCK_ROOT/legacy-app"
test ! -f "$MOCK_ROOT/legacy-app.stopped"
test -f "$unit_dir/legacy-app.container"
test ! -f "$TRAEFIK_DYNAMIC_DIR/uactions-bg-router.yaml"

unset MOCK_ROUTE_FAIL
: > "$MOCK_ROOT/calls"
default_deploy
active=$(jq -r .current "$default_root/state.json")
active_dir="$default_root/releases/$active"
test ! -f "$active_dir/image.tar"
test ! -f "$MOCK_ROOT/legacy-app"
test -f "$unit_dir/legacy-app.container.retired"
test ! -f "$unit_dir/legacy-app.container"
jq -e '.http.routers["bg-router"].priority == 10000' "$active_dir/route.json" >/dev/null
awk '/^candidate / { ready=NR } /^route / { if (!promoted) promoted=NR } /systemctl --user stop legacy-app.service/ { stopped=NR }
     END { exit !(ready && promoted > ready && stopped > promoted) }' "$MOCK_ROOT/calls"

# The next normal update uses the committed route directly and retires only its
# prior backend after the new route has been verified.
export MOCK_IMAGE=6
printf -v next_image 'sha256:%064d' 6
touch "$MOCK_ROOT/image-${next_image#sha256:}"
prior_name=$(jq -r .container "$active_dir/release.json")
default_deploy
test "$(jq -r .previous "$default_root/state.json")" = "$active"
test -f "$MOCK_ROOT/$prior_name.stopped"
# Enabling snapshots on the next routed update keeps the current route and
# records an offline archive for the newly activated version.
unset MOCK_NO_HEALTH
ARCHIVE_ROUTED_RELEASE=true default_deploy
snapshot_id=$(jq -r .current "$default_root/state.json")
test -f "$default_root/releases/$snapshot_id/image.tar"

# Migrate an app that already has recreate snapshots, then roll back to
# the archived pre-migration version through the same traffic handoff.
export TRAEFIK_DYNAMIC_DIR="$TMP_DIR/migrate-dynamic"
mkdir "$TRAEFIK_DYNAMIC_DIR"
migration_root="$TMP_DIR/migrate"
migration_deploy() {
  release_deploy "$migration_root" "$ENV_FILE" podman run -d --name legacy-app --env-file "$ENV_FILE" \
    --network traefik-network --label 'traefik.http.routers.bg-router.rule=Host("example.com")' \
    --label traefik.http.services.bg-router.loadbalancer.server.port=3000 "image:$1"
}
MOCK_IMAGE=3 DEFAULT_ROUTED_UPDATE=false DEPLOYMENT_STRATEGY=recreate migration_deploy before-migration
before_id=$(jq -r .current "$migration_root/state.json")
MOCK_IMAGE=4 ARCHIVE_ROUTED_RELEASE=true migration_deploy after-migration
after_id=$(jq -r .current "$migration_root/state.json")
test "$(jq -r .previous "$migration_root/state.json")" = "$before_id"
test -f "$migration_root/releases/$after_id/image.tar"
test -f "$MOCK_ROOT/legacy-app.stopped"
archived_image=$(jq -r .image "$migration_root/releases/$before_id/release.json")
rm -f "$MOCK_ROOT/image-${archived_image#sha256:}"
release_rollback "$migration_root" previous
rebuilt=$(jq -r .current "$migration_root/state.json")
jq -e '.strategy == "blue-green" and .tag == "before-migration"' "$migration_root/releases/$rebuilt/release.json" >/dev/null
test "$(jq -r .image "$migration_root/releases/$rebuilt/release.json")" = "$archived_image"
unset DEPLOYMENT_STRATEGY
echo 'Release snapshot, rollback, failed promotion recovery, lock and integrity and blue-green checks passed'
