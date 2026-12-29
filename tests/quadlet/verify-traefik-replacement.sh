#!/usr/bin/env bash
# Run in a disposable Linux VM with Podman, Quadlet, systemd and curl.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
export APP_SLUG="uncover-quadlet-test-$$" ENV_NAME=review
export CONTAINER_NAME="$APP_SLUG-$ENV_NAME" ROUTER_NAME="$APP_SLUG"
export TRAEFIK_ENABLED=true TRAEFIK_ENABLE_ACME=true TRAEFIK_NETWORK_NAME="$APP_SLUG"
export DOMAIN=quadlet.example.test DOMAIN_INPUT=quadlet.example.test
export DOMAIN_HOSTS=quadlet.example.test,www.quadlet.example.test
export CONTAINER_PORT=80 CONTAINER_PORT_IN=80 QUADLET_ENABLED=true
export REMOTE_ENV_DIR="$work" REMOTE_ENV_FILE="$work/.env"
export REGISTRY_LOGIN=false IMAGE_REGISTRY=docker.io IMAGE_NAME=library/nginx
export ENV_FILE_MOUNT_ENABLED=false DEPLOY_DIR_VOLUME_ENABLED=false CPU_LIMIT=0
old_image=docker.io/library/nginx:1.27-alpine
new_image=docker.io/library/nginx:1.28-alpine
service="$CONTAINER_NAME.service"
proxy="$APP_SLUG-proxy"
unit="$HOME/.config/containers/systemd/$CONTAINER_NAME.container"
override="$HOME/.config/systemd/user/$service.d/fixture.conf"
cleanup() {
  local result=$?
  if ((result != 0)); then
    systemctl --user show "$service" -p LoadState -p ActiveState -p SubState >&2 || true
    podman logs --tail 15 "$proxy" >&2 || true
  fi
  systemctl --user stop "$service" >/dev/null 2>&1 || true
  podman rm -f --ignore "$CONTAINER_NAME" "$proxy" >/dev/null 2>&1 || true
  podman network rm "$TRAEFIK_NETWORK_NAME" >/dev/null 2>&1 || true
  rm -f -- "$unit" "$override"
  rmdir -- "${override%/*}" 2>/dev/null || true
  systemctl --user daemon-reload || true
  if [[ "$(readlink "$HOME/uactions/scripts" 2>/dev/null)" == "$repo/.github/actions/scripts" ]]; then
    rm -- "$HOME/uactions/scripts"
    rmdir -- "$HOME/uactions"
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
# Use the checkout's bundled scripts in the disposable account.
[[ ! -e "$HOME/uactions" ]]
mkdir "$HOME/uactions"
ln -s "$repo/.github/actions/scripts" "$HOME/uactions/scripts"
printf 'FIXTURE=true\n' > "$REMOTE_ENV_FILE"
systemctl --user start podman.socket
# The fixture needs only the already-running user Podman socket.
mkdir "$work/bin"
cat > "$work/bin/sudo" <<'MOCK'
#!/usr/bin/env bash
[[ "$*" == 'systemctl enable --now podman.socket' ]]
MOCK
chmod +x "$work/bin/sudo"
export PATH="$work/bin:$PATH"
podman network create "$TRAEFIK_NETWORK_NAME" >/dev/null
podman pull --quiet "$old_image"
podman pull --quiet "$new_image"
IMAGE_REF="$old_image" bash "$repo/.github/actions/scripts/app/install-app-quadlet.sh"

# Delay automatic restarts enough to observe and test the queued restart state.
mkdir -p "${override%/*}"
printf '[Service]\nRestartSec=3s\n' > "$override"
systemctl --user daemon-reload
systemctl --user start "$service"
test "$(systemctl --user show "$service" -p Restart --value)" = always

expected='Host(`quadlet.example.test`) || Host(`www.quadlet.example.test`)'
for router in "$ROUTER_NAME" "$ROUTER_NAME-http"; do
  actual=$(podman inspect "$CONTAINER_NAME" | jq -r --arg key "traefik.http.routers.$router.rule" '.[0].Config.Labels[$key]')
  test "$actual" = "$expected"
done

podman run -d --name "$proxy" --network "$TRAEFIK_NETWORK_NAME" --security-opt label=disable \
  -p 127.0.0.1::80 -p 127.0.0.1::443 \
  -v "${XDG_RUNTIME_DIR:?}/podman/podman.sock:/var/run/docker.sock" docker.io/library/traefik:v3.6 \
  --entrypoints.web.address=:80 --entrypoints.websecure.address=:443 \
  --providers.docker.exposedbydefault=false \
  --certificatesresolvers.letsencrypt.acme.tlschallenge=true \
  --certificatesresolvers.letsencrypt.acme.email=fixture@example.test \
  --certificatesresolvers.letsencrypt.acme.caserver=http://127.0.0.1:1 \
  --certificatesresolvers.letsencrypt.acme.storage=/tmp/acme.json >/dev/null
https_port=$(podman port "$proxy" 443/tcp)
https_port=${https_port##*:}
http_port=$(podman port "$proxy" 80/tcp)
http_port=${http_port##*:}
for host in quadlet.example.test www.quadlet.example.test; do
  for attempt in {1..20}; do
    http_code=$(curl -sk --noproxy '*' --resolve "$host:$https_port:127.0.0.1" \
      --output /dev/null --write-out '%{http_code}' "https://$host:$https_port/" || true)
    [[ "$http_code" != 200 ]] || break
    sleep 1
  done
  test "$http_code" = 200
  redirect=$(curl -s --noproxy '*' --resolve "$host:$http_port:127.0.0.1" \
    --output /dev/null --write-out '%{redirect_url}' "http://$host:$http_port/")
  [[ "$redirect" == "https://$host/" || "$redirect" == "https://$host:"* ]]
done
echo 'Traefik routed both hostnames and registered both HTTPS redirects from Quadlet labels'

before=$(podman inspect --format '{{.Id}}' "$CONTAINER_NAME")
podman kill "$CONTAINER_NAME" >/dev/null
for attempt in {1..15}; do
  after=$(podman inspect --format '{{.Id}}' "$CONTAINER_NAME" 2>/dev/null || true)
  [[ -z "$after" || "$before" == "$after" ]] || break
  sleep 1
done
test -n "$after"
test "$after" != "$before"
test "$(systemctl --user is-active "$service")" = active
echo 'Restart=always restarted a killed container'

# Deploy while the old unit has a restart queued. The real deployment path
# should cancel the unit before handing the container name to the new image.
rollout_started=$(date --iso-8601=ns)
podman kill "$CONTAINER_NAME" >/dev/null
for attempt in {1..30}; do
  state=$(systemctl --user show "$service" -p SubState --value)
  [[ "$state" != auto-restart ]] || break
  sleep 0.05
done
test "$state" = auto-restart
IMAGE_TAG=1.28-alpine bash "$repo/.github/actions/scripts/app/deploy-container.sh"
sleep 5
test "$(systemctl --user show "$service" -p ActiveState --value)" = inactive
test "$(podman container inspect --format '{{.Image}}' "$CONTAINER_NAME" | sed 's/^sha256://')" = \
  "$(podman image inspect --format '{{.Id}}' "$new_image" | sed 's/^sha256://')"
started=$(podman events --stream=false --since "$rollout_started" \
  --filter "container=$CONTAINER_NAME" --filter event=start --format '{{.Image}}')
test "$started" = "$new_image"
grep -Fx "Image=$new_image" "$unit"
echo 'The deployment cancelled the old unit restart and persisted the replacement image'

podman rm -f "$CONTAINER_NAME" >/dev/null
systemctl --user start "$service"
test "$(podman container inspect --format '{{.ImageName}}' "$CONTAINER_NAME")" = "$new_image"
echo 'A subsequent Quadlet start also used the replacement image'
