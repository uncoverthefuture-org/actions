#!/usr/bin/env bash
# Sourced by release-manager.sh. Owns file-provider routing for managed releases.

bluegreen_ingress() {
  local network="$1" dynamic="$2" inspect
  [[ -d "$dynamic" && -w "$dynamic" ]] || return 1
  inspect=$(podman inspect traefik) || return
  jq -e --arg source "$dynamic" --arg network "$network" '
    .[0] | .State.Running == true and
    (.NetworkSettings.Networks | has($network)) and
    any(.Mounts[]?; .Source == $source and .Destination == "/etc/traefik/dynamic")
  ' <<< "$inspect" >/dev/null || return
  printf '%s\n' "$inspect"
}

bluegreen_can_overlap() {
  local network="$1" dynamic="$2" extra_args="$3" arg
  local -a args=()
  if [[ -n "$extra_args" ]]; then
    readarray -t args < <(printf '%s\n' "$extra_args" | xargs -n1 printf '%s\n')
  fi
  for arg in "${args[@]}"; do
    case "$arg" in
      -p|-p?*|--publish|--publish=*|-P|--publish-all|--publish-all=*|--pod|--pod=*|--pod-id-file|--pod-id-file=*|--ip|--ip=*|--ip6|--ip6=*|--network|--network=*|--net|--net=*|--name|--name=*)
        return 1;;
    esac
  done
  bluegreen_ingress "$network" "$dynamic" >/dev/null 2>&1
}

bluegreen_prepare() {
  local root="$1" id="$2" base="$3"; shift 3
  local -a original=("$@")
  local i arg label rule='' network="${TRAEFIK_NETWORK_NAME:-traefik-network}" network_seen=false
  local router="${ROUTER_NAME:-}" domain="${DOMAIN:-${DOMAIN_INPUT:-${DOMAIN_DEFAULT:-}}}" port="${CONTAINER_PORT:-}"
  local dynamic="${TRAEFIK_DYNAMIC_DIR:-$HOME/.config/traefik/dynamic}" inspect ingress_port internal_port tls legacy='' legacy_unit='' default_update="${DEFAULT_ROUTED_UPDATE:-false}"
  if [[ "$default_update" == true && -n "${DOMAIN_HOSTS:-}" ]]; then
    read -r domain _ <<< "${DOMAIN_HOSTS//,/ }"
  fi
  [[ "$router" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ && "$domain" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ && "$port" =~ ^[0-9]+$ ]] || {
    release_error 'Blue-green requires a router name, domain and numeric container port'; return 1;
  }
  (( port > 0 && port < 65536 )) || return 1
  [[ "${TRAEFIK_ENABLED:-false}" == true ]] || { release_error 'Blue-green requires Traefik'; return 1; }
  [[ "${READINESS_PATH:-/}" =~ ^/[a-zA-Z0-9/._~-]*$ ]] || return 1
  inspect=$(bluegreen_ingress "$network" "$dynamic") || {
    release_error 'Traefik must be running on the shared network with a writable dynamic configuration mount'
    return 1
  }
  BG_ARGV=()
  for ((i=0; i<${#original[@]}; i++)); do
    arg="${original[$i]}"
    case "$arg" in
      -p|--publish|--publish=*|-p?*|-P|--publish-all|--publish-all=*|--pod|--pod=*|--pod-id-file|--pod-id-file=*|--ip|--ip=*|--ip6|--ip6=*)
        release_error 'Blue-green does not support published ports, pods or fixed container IPs'; return 1;;
      --name)
        BG_ARGV+=(--name "${base:0:55}-$id"); i=$((i+1));;
      --network)
        [[ "${original[$((i+1))]}" == "$network" ]] || { release_error 'Candidate must use the Traefik network'; return 1; }
        network_seen=true; BG_ARGV+=("$arg" "${original[$((i+1))]}"); i=$((i+1));;
      --network=*)
        [[ "${arg#*=}" == "$network" ]] || return 1
        network_seen=true; BG_ARGV+=("$arg");;
      --label|-l)
        label="${original[$((i+1))]}"; i=$((i+1))
        if [[ "$label" == "traefik.http.routers.$router.rule="* ]]; then rule="${label#*=}"; fi
        case "$label" in traefik.*) ;; *) BG_ARGV+=("$arg" "$label");; esac;;
      --label=*)
        label="${arg#*=}"
        if [[ "$label" == "traefik.http.routers.$router.rule="* ]]; then rule="${label#*=}"; fi
        case "$label" in traefik.*) ;; *) BG_ARGV+=("$arg");; esac;;
      *) BG_ARGV+=("$arg");;
    esac
  done
  [[ "$network_seen" == true && -n "$rule" ]] || { release_error 'Blue-green requires the shared Traefik network and a generated host rule'; return 1; }
  # Override image-embedded Traefik labels too: candidate discovery must remain
  # disabled even if the image itself sets traefik.enable=true.
  BG_ARGV=("${BG_ARGV[@]:0:${#BG_ARGV[@]}-1}" --label traefik.enable=false "${BG_ARGV[${#BG_ARGV[@]}-1]}")
  BG_NAME="${base:0:55}-$id"
  tls="${TRAEFIK_ENABLE_ACME:-true}"
  internal_port=80
  [[ "$tls" != true ]] || internal_port=443
  ingress_port=$(jq -r --arg port "$internal_port/tcp" '.[0].NetworkSettings.Ports[$port][0].HostPort // empty' <<< "$inspect") || return
  ingress_port="${ingress_port:-$internal_port}"
  [[ "$ingress_port" =~ ^[0-9]{1,5}$ ]] && (( 10#$ingress_port > 0 && 10#$ingress_port < 65536 )) || return 1
  if [[ ! -f "$root/state.json" ]] &&
     [[ -e "$dynamic/uactions-$router.yaml" || -e "$dynamic/uactions-$router.json" ]]; then
    release_error 'An unmanaged route already exists for this router'; return 1
  fi
  if podman container exists "$base" >/dev/null 2>&1; then
    if [[ "$default_update" == true ]]; then
      # Adopt only the container that already owns the generated Traefik router.
      if ! podman inspect "$base" | jq -e --arg label "traefik.http.routers.$router.rule" '
        .[0].Config.Labels | .["traefik.enable"] != "false" and has($label)
      ' >/dev/null; then
        release_error 'Existing container does not own this Traefik router'; return 1
      fi
      legacy="$base"
      if [[ -n "${APP_SLUG:-}" && -n "${ENV_NAME:-}" ]]; then
        legacy_unit="$APP_SLUG-$ENV_NAME"
        release_valid_id "$legacy_unit" || return 1
      fi
    elif [[ ! -f "$root/state.json" ]]; then
      release_error 'An unmanaged container already exists; migrate it explicitly before blue-green deployment'; return 1
    fi
  fi
  BG_ROUTING=$(jq -n --arg key "$router" --arg dir "$dynamic" --arg domain "$domain" --arg path "${READINESS_PATH:-/}" \
    --arg network "$network" --arg port "$port" --arg ingress_port "$ingress_port" --arg legacy "$legacy" --arg legacy_unit "$legacy_unit" --argjson default_update "$default_update" --argjson tls "$tls" \
    '{key:$key,directory:$dir,domain:$domain,path:$path,network:$network,port:$port,ingress_port:$ingress_port,tls:$tls,legacy_container:$legacy,legacy_unit:$legacy_unit,default_update:$default_update}') || return
  BG_ROUTE=$(jq -n --arg key "$router" --arg rule "$rule" --arg name "$BG_NAME" --arg port "$port" --arg id "$id" \
    --argjson default_update "$default_update" --argjson tls "${TRAEFIK_ENABLE_ACME:-true}" '
    {http:{routers:{($key):{rule:$rule,service:$key,entryPoints:[if $tls then "websecure" else "web" end],middlewares:[($key+"-release")]}},
      services:{($key):{loadBalancer:{servers:[{url:("http://"+$name+":"+$port)}]}}},
      middlewares:{($key+"-release"):{headers:{customResponseHeaders:{"X-UActions-Release":$id}}}}}}
    | if $tls then
      .http.routers[$key].tls={certResolver:"letsencrypt"}
      | .http.routers[$key+"-http"]={rule:$rule,service:$key,entryPoints:["web"],middlewares:[($key+"-redirect")]}
      | .http.middlewares[$key+"-redirect"]={redirectScheme:{scheme:"https"}}
      else . end
    | if $default_update then .http.routers[] |= . + {priority:10000} else . end') || return
}

bluegreen_publish() {
  local dir="$1" destination key temporary
  destination=$(jq -er '.routing.directory' "$dir/release.json") || return
  key=$(jq -er '.routing.key' "$dir/release.json") || return
  temporary=$(mktemp "$destination/.uactions-$key-XXXXXXXX") || return
  if ! cp "$dir/route.json" "$temporary" || ! chmod 600 "$temporary" || ! mv "$temporary" "$destination/uactions-$key.yaml"; then
    rm -f "$temporary"; return 1
  fi
}

bluegreen_ready_status() {
  local code="$1" path="$2" default_update="$3"
  [[ "$code" =~ ^2[0-9]{2}$ ]] ||
    [[ "$default_update" == true && "$path" == / && "$code" =~ ^(3[0-9]{2}|401|403|404|405)$ ]]
}

# Bypass the public router until the candidate answers on its private network.
# Rootless Podman exposes bridge IPs inside the user's network namespace.
bluegreen_candidate_ready() {
  local dir="$1" name network domain path port address code attempt rootless default_update
  local -a probe=(curl)
  name=$(jq -er '.container' "$dir/release.json") || return
  network=$(jq -er '.routing.network' "$dir/release.json") || return
  domain=$(jq -er '.routing.domain' "$dir/release.json") || return
  path=$(jq -er '.routing.path' "$dir/release.json") || return
  port=$(jq -er '.routing.port' "$dir/release.json") || return
  default_update=$(jq -r '.routing.default_update // false' "$dir/release.json") || return
  rootless=$(podman info --format '{{.Host.Security.Rootless}}') || return
  if [[ "$rootless" == true ]]; then probe=(podman unshare --rootless-netns curl); fi
  for ((attempt=0; attempt<30; attempt++)); do
    address=$(podman inspect --format '{{json .NetworkSettings.Networks}}' "$name" |
      jq -r --arg network "$network" '.[$network] | if (.IPAddress // "") != "" then .IPAddress else .GlobalIPv6Address // empty end') || return
    if [[ "$address" == *:* ]]; then address="[$address]"; fi
    if [[ -n "$address" ]] &&
      code=$("${probe[@]}" --noproxy '*' --silent --max-time 3 --output /dev/null --write-out '%{http_code}' \
        --header "Host: $domain" "http://$address:$port$path") &&
      bluegreen_ready_status "$code" "$path" "$default_update"; then
      return 0
    fi
    sleep 2
  done
  release_error 'Candidate readiness failed before switching Traefik traffic'
}

bluegreen_verify() {
  local dir="$1" expect_release="${2:-true}" domain path id scheme port attempt headers code default_update
  domain=$(jq -er '.routing.domain' "$dir/release.json") || return
  path=$(jq -r '.routing.path' "$dir/release.json") || return
  id=$(jq -er '.id' "$dir/release.json") || return
  default_update=$(jq -r '.routing.default_update // false' "$dir/release.json") || return
  scheme=http; port=80
  if [[ "$(jq -r '.routing.tls' "$dir/release.json")" == true ]]; then scheme=https; port=443; fi
  port=$(jq -er --arg default "$port" '.routing.ingress_port // $default' "$dir/release.json") || return
  headers=$(mktemp) || return
  for ((attempt=0; attempt<30; attempt++)); do
    # Resolve directly to this host, preserve Host/SNI, validate TLS, and require
    # the release marker. A cached DNS response or the previous router cannot pass.
    if code=$(curl --noproxy '*' --silent --show-error --max-time 5 --write-out '%{http_code}' \
      --resolve "$domain:$port:127.0.0.1" --dump-header "$headers" --output /dev/null \
      "$scheme://$domain:$port$path" 2>/dev/null) &&
      bluegreen_ready_status "$code" "$path" "$default_update"; then
      if tr -d '\r' < "$headers" | grep -Eiq "^X-UActions-Release: $id$"; then
        if [[ "$expect_release" == true ]]; then rm -f "$headers"; return 0; fi
      elif [[ "$expect_release" == false ]]; then
        rm -f "$headers"; return 0
      fi
    fi
    sleep 2
  done
  rm -f "$headers"
  release_error 'Traefik did not serve the expected healthy release'
}

bluegreen_retire_legacy() {
  local name="$1" unit="$2" unit_dir="$HOME/.config/containers/systemd" load_state
  if [[ -n "$unit" && -f "$unit_dir/$unit.container" ]]; then
    load_state=$(systemctl --user show --property=LoadState --value "$unit.service" 2>/dev/null) || return
    if [[ "$load_state" == loaded ]]; then systemctl --user stop "$unit.service" || return; fi
    mv "$unit_dir/$unit.container" "$unit_dir/$unit.container.retired" || return
    systemctl --user daemon-reload || return
  fi
  if podman container exists "$name" >/dev/null 2>&1; then
    podman stop --time 30 "$name" >/dev/null || return
    podman rm "$name" >/dev/null || return
  fi
}

bluegreen_transition() {
  local root="$1" target="$2" current='' old='' obsolete='' target_dir name routing legacy legacy_unit default_update old_routed=false last_switch=0 remaining=0
  target_dir="$root/releases/$target"
  release_check "$target_dir" || return
  default_update=$(jq -r '.routing.default_update // false' "$target_dir/release.json") || return
  legacy=$(jq -r '.routing.legacy_container // empty' "$target_dir/release.json") || return
  legacy_unit=$(jq -r '.routing.legacy_unit // empty' "$target_dir/release.json") || return
  if [[ -f "$root/state.json" ]]; then
    current=$(jq -er '.current' "$root/state.json") || return
    release_valid_id "$current" || return 1
    if [[ "$current" == "$target" ]]; then
      bluegreen_candidate_ready "$target_dir" && bluegreen_verify "$target_dir"
      return $?
    fi
    old="$root/releases/$current"
    release_check "$old" || return
    if [[ "$(jq -r '.strategy // "recreate"' "$old/release.json")" == blue-green ]]; then
      old_routed=true
      [[ "$(jq -c '.routing | {key,directory}' "$old/release.json")" == "$(jq -c '.routing | {key,directory}' "$target_dir/release.json")" ]] || {
        release_error 'Blue-green rollback/promotion requires unchanged router identity and dynamic directory'; return 1;
      }
    elif [[ "$default_update" != true || -z "$legacy" || "$legacy" != "$(jq -r '.container' "$old/release.json")" ]]; then
      release_error 'Switching between recreate and blue-green requires an explicit migration'; return 1
    fi
    obsolete=$(jq -r '.previous // empty' "$root/state.json") || return
    last_switch=$(jq -r '.activated_at // 0 | floor' "$root/state.json") || return
  fi
  name=$(jq -er '.container' "$target_dir/release.json") || return
  if ! release_start "$target_dir" || ! bluegreen_candidate_ready "$target_dir" || ! release_persist "$target_dir"; then
    release_service_stop "$target_dir" || true
    podman rm --force "$name" >/dev/null 2>&1 || true
    return 1
  fi
  if bluegreen_publish "$target_dir" && bluegreen_verify "$target_dir" && release_commit "$root" "$target" "$current"; then
    # Keep the previous active release running. Retire only the older standby;
    # it has already been off traffic since the preceding successful promotion.
    if [[ -n "$obsolete" && "$obsolete" != "$target" && "$obsolete" != "$current" ]]; then
      remaining=$((30 - ($(date +%s) - last_switch)))
      if (( remaining > 0 && remaining <= 30 )); then sleep "$remaining"; fi
      if release_valid_id "$obsolete" && release_check "$root/releases/$obsolete"; then
        release_service_stop "$root/releases/$obsolete" || echo '::warning::Could not disable obsolete standby service' >&2
        podman stop --time 30 "$(jq -r '.container' "$root/releases/$obsolete/release.json")" >/dev/null || echo '::warning::Could not stop obsolete standby container' >&2
      fi
    fi
    if [[ "$default_update" == true && ( -n "$legacy" || -n "$old" ) ]]; then
      # Keep the old backend alive while requests already sent to it drain.
      sleep 30
      if [[ -n "$old" ]]; then
        release_service_stop "$old" || echo '::warning::Could not disable the previous release service' >&2
        podman stop --time 30 "$(jq -r '.container' "$old/release.json")" >/dev/null || echo '::warning::Could not stop the previous release' >&2
      fi
    fi
    if [[ -n "$legacy" && ( -z "$old" || "$old_routed" == true ) ]]; then
      bluegreen_retire_legacy "$legacy" "$legacy_unit" || echo '::warning::Could not retire the previous container or Quadlet unit' >&2
    fi
    if [[ "$default_update" == true ]]; then
      printf 'Active routed release: %s\n' "$target"
    else
      printf 'Active blue-green release: %s\n' "$target"
    fi
    return 0
  fi
  if [[ "$old_routed" == true ]]; then
    if ! bluegreen_publish "$old" || ! bluegreen_verify "$old"; then
      release_error 'Traffic recovery could not be verified; both releases are retained for investigation'
      return 1
    fi
  else
    routing=$(jq -r '.routing.directory + "/uactions-" + .routing.key + ".yaml"' "$target_dir/release.json") || return
    rm -f "$routing" || return
    if [[ -n "$legacy" ]] && ! bluegreen_verify "$target_dir" false; then
      release_error 'Could not verify the original route; both containers are retained for investigation'
      return 1
    fi
  fi
  release_service_stop "$target_dir" || true
  podman rm --force "$name" >/dev/null 2>&1 || true
  release_error 'Blue-green promotion failed; active state was not changed'
}
