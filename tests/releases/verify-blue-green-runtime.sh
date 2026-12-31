#!/usr/bin/env bash
# Run in a disposable Linux environment with Podman, jq, openssl and curl.
# Starts real containers and uses an isolated local registry and Traefik listener.
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
registry=127.0.0.1:15000
network=uncover-runtime-test
router=pr80
domain=pr80.example.test
listener=18080
runtime_prefix=uncover-runtime
health_worker=''
podman_service=''
cleanup() {
  if [[ -n "$health_worker" ]]; then
    kill "$health_worker" 2>/dev/null || true
    wait "$health_worker" 2>/dev/null || true
  fi
  podman ps -a --format '{{.Names}}' |
    awk '/^uncover-runtime-/ || $0 == "traefik"' |
    while IFS= read -r name; do podman rm -f "$name" >/dev/null 2>&1 || true; done
  if [[ -n "$podman_service" ]]; then
    kill "$podman_service" 2>/dev/null || true
    wait "$podman_service" 2>/dev/null || true
  fi
  podman network rm "$network" >/dev/null 2>&1 || true
  chmod -R u+w "$work"
  rm -rf -- "$work"
}
# The proxy name is part of the production contract. Fail before registering
# cleanup when the runner is not isolated.
if podman container exists traefik || podman network exists "$network" ||
   podman ps -a --format '{{.Names}}' | grep -q '^uncover-runtime-'; then
  echo 'Run the runtime checks in an isolated Podman store' >&2
  exit 1
fi
trap cleanup EXIT

mkdir -p "$work/dynamic" "$work/environment" "$work/bin"
# The fixture starts the Podman socket directly instead of using systemd.
cat > "$work/bin/sudo" <<'MOCK'
#!/usr/bin/env bash
[[ "$*" == 'systemctl enable --now podman.socket' ]]
MOCK
chmod +x "$work/bin/sudo"
export PATH="$work/bin:$PATH"

podman network create "$network" >/dev/null
podman run -d --name "$runtime_prefix-registry" --network host -e REGISTRY_HTTP_ADDR="$registry" docker.io/library/registry:2 >/dev/null
podman system service --time 0 "unix://$work/podman.sock" &
podman_service=$!
for ((attempt=0; attempt<50; attempt++)); do
  [[ ! -S "$work/podman.sock" ]] || break
  sleep 0.1
done
test -S "$work/podman.sock"
podman run -d --name traefik --network "$network" -p "127.0.0.1:$listener:80" \
  --security-opt label=disable -v "$work/podman.sock:/var/run/docker.sock:ro" \
  -v "$work/dynamic:/etc/traefik/dynamic:ro" docker.io/library/traefik:v3.6 \
  --entrypoints.web.address=:80 --providers.file.directory=/etc/traefik/dynamic \
  --providers.docker=true --providers.docker.exposedbydefault=false >/dev/null

publish() {
  local release="$1" version="$2" context startup_delay=0
  context="$work/build-$release"
  mkdir -p "$context/site"
  printf 'live' > "$context/site/live"
  if [[ "$release" != blocked ]]; then printf '%s' "$release" > "$context/site/ready"; fi
  if [[ "$release" == green ]]; then startup_delay=5; fi
  cat > "$context/Containerfile" <<CONTAINER
FROM docker.io/library/python:3.13-alpine
COPY site/ /srv/
STOPSIGNAL SIGINT
HEALTHCHECK --interval=1s --timeout=2s CMD wget -q -O- http://127.0.0.1:8080/live
CMD ["sh", "-c", "sleep $startup_delay; exec python -m http.server 8080 --directory /srv"]
CONTAINER
  podman build --format docker -q -t "$runtime_prefix:$release" "$context" >&2 || return
  podman push --quiet --tls-verify=false --format v2s2 --digestfile "$work/$release.digest" \
    "$runtime_prefix:$release" "$registry/fixture/app:$version" >&2 || return
  cat "$work/$release.digest"
}
blue_digest=$(publish blue v1.2.3)
green_digest=$(publish green v1.2.4)
blocked_digest=$(publish blocked v1.2.5)
# Repoint the registry tag before deploying the pinned blue image.
podman push --quiet --tls-verify=false --format v2s2 "$runtime_prefix:green" "$registry/fixture/app:v1.2.3"
for digest in "$blue_digest" "$green_digest" "$blocked_digest"; do
  podman pull --quiet --tls-verify=false "$registry/fixture/app@$digest" >&2
done

export RELEASE_ROOT="$work/managed" REMOTE_ENV_DIR="$work/environment"
export REMOTE_DEPLOYMENT_DIR="$REMOTE_ENV_DIR" REMOTE_ENV_FILE="$REMOTE_ENV_DIR/.env"
export UACTIONS_ROLLOUT_FILE="$work/rollout"
printf 'APP_CONFIG=fixture\n' > "$REMOTE_ENV_FILE"
export APP_SLUG="$runtime_prefix-app" ENV_NAME=test RELEASE_SNAPSHOTS=true
export DEPLOYMENT_STRATEGY=blue-green TRAEFIK_ENABLED=true TRAEFIK_ENABLE_ACME=false
export TRAEFIK_DYNAMIC_DIR="$work/dynamic" DOMAIN_INPUT="$domain" ROUTER_NAME="$router"
export TRAEFIK_NETWORK_NAME="$network" CONTAINER_PORT_IN=8080 READINESS_PATH=/ready
export QUADLET_ENABLED=false REGISTRY_LOGIN=false CPU_LIMIT=0
export IMAGE_REGISTRY="$registry" IMAGE_NAME=fixture/app
# The isolated registry is HTTP. The fixture preloads pinned images above, and
# this shim only forwards registry pulls with the corresponding TLS setting.
real_podman=$(command -v podman)
export real_podman
cat > "$work/bin/podman" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == pull && "${2:-}" == 127.0.0.1:15000/* ]]; then
  shift
  exec "$real_podman" pull --tls-verify=false "$@"
fi
exec "$real_podman" "$@"
MOCK
chmod +x "$work/bin/podman"

# A nested Podman store may have no systemd timer. Run the actual health
# command explicitly in that fixture so Podman still records its status.
if [[ ! -d /run/systemd/system ]]; then
  (
    while true; do
      while IFS= read -r name; do
        [[ "$name" == "$runtime_prefix-app-"* || "$name" == "$runtime_prefix-default-"* ]] || continue
        podman healthcheck run "$name" </dev/null >/dev/null 2>&1 || true
      done < <(podman ps --format '{{.Names}}')
      sleep 1
    done
  ) &
  health_worker=$!
fi

deploy() {
  IMAGE_TAG="$1" IMAGE_DIGEST="$2" bash "$repo/.github/actions/scripts/app/deploy-container.sh" > "$work/deploy.log" 2>&1
}
public_body() {
  curl --silent --show-error --fail --noproxy '*' --resolve "$domain:$listener:127.0.0.1" "http://$domain:$listener/ready"
}
current_release() {
  jq -er .current "$RELEASE_ROOT/state.json"
}
deploy v1.2.3 "$blue_digest" || { cat "$work/deploy.log" >&2; exit 1; }
blue=$(current_release)
test "$(public_body)" = blue
grep -Eq '^active_image_digest=sha256:[a-f0-9]{64}$' "$UACTIONS_ROLLOUT_FILE"
jq -e --arg reference "$registry/fixture/app@$blue_digest" \
  '.requested_image == $reference and .tag == "v1.2.3" and (.argv | last) == .image' \
  "$RELEASE_ROOT/releases/$blue/release.json" >/dev/null

deploy v1.2.4 "$green_digest" || { cat "$work/deploy.log" >&2; exit 1; }
green=$(current_release)
test "$(public_body)" = green
grep -Eq '^previous_image_digest=sha256:[a-f0-9]{64}$' "$UACTIONS_ROLLOUT_FILE"

# The normal path adopts an existing Docker-provider route. Requests must
# keep reaching either the original container or its healthy replacement.
(
  export RELEASE_ROOT="$work/default" APP_SLUG="$runtime_prefix-default"
  export RELEASE_SNAPSHOTS=false DEPLOYMENT_STRATEGY=recreate
  domain=default.example.test
  export DOMAIN_INPUT="$domain" ROUTER_NAME=default-update
  legacy="$APP_SLUG-$ENV_NAME"
  podman run -d --name "$legacy" --network "$network" --no-healthcheck \
    --label traefik.enable=true \
    --label "traefik.http.routers.default-update.rule=Host(\`$domain\`)" \
    --label traefik.http.routers.default-update.entrypoints=web \
    --label traefik.http.services.default-update.loadbalancer.server.port=8080 \
    "$registry/fixture/app@$blue_digest" >/dev/null
  for ((attempt=0; attempt<50; attempt++)); do
    [[ "$(public_body 2>/dev/null || true)" != blue ]] || break
    sleep 0.2
  done
  if [[ "$(public_body)" != blue ]]; then podman logs traefik >&2; exit 1; fi

  update_without_interruptions() {
    local tag="$1" digest="$2" old_body="$3" new_body="$4" update_pid response
    local saw_old=false samples=0
    deploy "$tag" "$digest" &
    update_pid=$!
    while kill -0 "$update_pid" 2>/dev/null; do
      response=$(public_body) || { cat "$work/deploy.log" >&2; return 1; }
      case "$response" in
        "$old_body") saw_old=true ;;
        "$new_body") ;;
        *) echo "Unexpected response during update: $response" >&2; return 1 ;;
      esac
      samples=$((samples + 1))
      sleep 0.2
    done
    wait "$update_pid" || { cat "$work/deploy.log" >&2; return 1; }
    test "$saw_old" = true
    test "$(public_body)" = "$new_body"
    printf 'All %s requests succeeded with release_snapshots=%s\n' "$samples" "$RELEASE_SNAPSHOTS"
  }
  unset DEPLOYMENT_STRATEGY
  update_without_interruptions v1.2.4 "$green_digest" blue green
  if podman container exists "$legacy"; then echo "Legacy container was not retired" >&2; exit 1; fi

  export RELEASE_SNAPSHOTS=true DEPLOYMENT_STRATEGY=recreate
  update_without_interruptions v1.2.3 "$blue_digest" green blue
  test -f "$RELEASE_ROOT/releases/$(current_release)/image.tar"

  if deploy v1.2.5 "$blocked_digest"; then
    echo 'Unready candidate was accepted by the normal deployment' >&2
    exit 1
  fi
  test "$(public_body)" = blue
)
echo 'Normal deployment kept the original route online until its replacement was ready'

# Continuously request the active service while the candidate's readiness fails.
route="$TRAEFIK_DYNAMIC_DIR/uactions-$router.yaml"
cp "$route" "$work/green-route.yaml"
deploy v1.2.5 "$blocked_digest" &
candidate_pid=$!
samples=0
bad_samples=0
while kill -0 "$candidate_pid" 2>/dev/null; do
  if [[ "$(public_body || true)" != green ]]; then bad_samples=$((bad_samples + 1)); fi
  samples=$((samples + 1))
  sleep 0.2
done
if wait "$candidate_pid"; then echo 'Unready candidate was accepted' >&2; exit 1; fi
grep -q 'Candidate readiness failed before switching' "$work/deploy.log"
test "$samples" -gt 0
test "$bad_samples" -eq 0
cmp "$route" "$work/green-route.yaml"
test "$(current_release)" = "$green"
printf 'All %s requests stayed on green during failed readiness\n' "$samples"

# Remove the standby and its cached snapshot image, then take the registry
# offline. Rollback must restore the saved archive and replay the exact image.
blue_snapshot="$RELEASE_ROOT/releases/$blue/release.json"
blue_name=$(jq -er .container "$blue_snapshot")
blue_image=$(jq -er .image "$blue_snapshot")
podman rm -f "$blue_name" >/dev/null
podman rmi --force "$blue_image" >/dev/null
if podman image exists "$blue_image"; then exit 1; fi
podman rm -f "$runtime_prefix-registry" >/dev/null
ROLLBACK_VERSION=v1.2.3 bash "$repo/.github/actions/scripts/app/run-deployment.sh"
test "$(public_body)" = blue
test "$(current_release)" = "$blue"
ROLLBACK_VERSION=previous bash "$repo/.github/actions/scripts/app/run-deployment.sh"
test "$(public_body)" = green
test "$(current_release)" = "$green"
echo 'Real Podman and Traefik runtime passed digest pinning, readiness, and offline rollback'
