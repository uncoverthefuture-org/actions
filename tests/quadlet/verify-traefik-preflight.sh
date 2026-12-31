#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" CALLS="$work/calls"
export PATH="$work/bin:$PATH"
export TRAEFIK_ENABLED=true TRAEFIK_ENABLE_ACME=false
export TRAEFIK_PING_ENABLED=true
mkdir -p "$HOME/.config/systemd/user" "$work/bin"
socket="$HOME/.config/systemd/user/http.socket"
touch "$socket"

cp "$repo/.github/actions/scripts/traefik/ensure-traefik-ready.sh" "$work/"
cat > "$work/probe-traefik.sh" <<'MOCK'
#!/usr/bin/env bash
echo probe >> "$CALLS"
[[ "$PROXY_HEALTHY" == true ]] || grep -q '^repair$' "$CALLS"
MOCK
for name in setup-traefik install-quadlet-sockets; do
  cat > "$work/$name.sh" <<'MOCK'
#!/usr/bin/env bash
echo repair >> "$CALLS"
MOCK
done
cat > "$work/bin/podman" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == --version ]]; then
  echo 'podman version 5.0.0'
else
  echo podman >> "$CALLS"
  exit 1
fi
MOCK
cat > "$work/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
echo systemctl >> "$CALLS"
exit 1
MOCK
cat > "$work/bin/curl" <<'MOCK'
#!/usr/bin/env bash
printf '404'
MOCK
chmod +x "$work/"*.sh "$work/bin/"*

check() {
  : > "$CALLS"
  TRAEFIK_MODE="$1" PROXY_HEALTHY="$2" ENSURE_TRAEFIK="$3" TRAEFIK_FORCE_RESTART="$4" \
    bash "$work/ensure-traefik-ready.sh" > "$work/log" 2>&1 || {
      cat "$work/log" >&2
      return 1
    }
  diff -u <(printf '%s' "$5") "$CALLS"
}

for mode in quadlet container; do
  check "$mode" true true false $'probe\n'
  test -f "$socket"
done
check container false false false ''
test -f "$socket"
check quadlet false true false $'probe\nrepair\nprobe\n'
check quadlet true true true $'repair\nprobe\n'
rm "$socket"
check container false true false $'probe\npodman\nrepair\nprobe\n'
echo 'Traefik preflight reuses healthy ingress and still runs recovery when needed'
