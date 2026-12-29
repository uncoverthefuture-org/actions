#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# podman.sh - Podman helpers for container port resolution and run orchestration
# -----------------------------------------------------------------------------

# Requires: validate_port_number, port_in_use, find_available_port

# Resolve the same registry reference for pull, run, persistence, and pruning.
podman_deployment_image_ref() {
  local registry="$1" image="$2" tag="$3" digest="${4:-}"
  if [[ -n "$digest" ]]; then
    if [[ ! "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]; then
      echo '::error::Invalid deployment image digest' >&2
      return 1
    fi
    printf '%s/%s@%s\n' "$registry" "$image" "$digest"
  else
    printf '%s/%s:%s\n' "$registry" "$image" "$tag"
  fi
}

podman_running_image_digest() {
  local state
  state=$(podman container inspect --format '{{.State.Running}} {{.ImageDigest}}' "$1" 2>/dev/null) || return 1
  [[ "$state" =~ ^true[[:space:]](sha256:[a-f0-9]{64})$ ]] || return 1
  printf '%s\n' "${BASH_REMATCH[1]}"
}

# Resolve container port from input, Traefik label, or env fallback.
# Resolution order:
#   1. CONTAINER_PORT_IN (explicit workflow input) — always wins
#   2. Traefik label on the existing container (reuse on redeploy)
#   3. WEB_CONTAINER_PORT / TARGET_PORT / PORT env vars
#   4. Hard default: 8080
#
# IMPORTANT: This default (8080) suits backend APIs. If you are deploying
# a web server container (nginx, Apache, static site) that listens on
# port 80, set container_port: 80 explicitly in your workflow params_json.
podman_resolve_container_port() {
  local in_port="$1" traefik_enabled="$2" router_name="$3" container_name="$4" debug="${5:-false}"
  local port="$in_port"

  if [[ -z "$port" && "$traefik_enabled" == "true" && -n "$router_name" && -n "$container_name" ]]; then
    local runner="run_podman"; command -v run_podman >/dev/null || runner="podman"
    port=$($runner inspect -f "{{ index .Config.Labels \"traefik.http.services.${router_name}.loadbalancer.server.port\" }}" "$container_name" 2>/dev/null || true)
  fi

  port="${port:-${WEB_CONTAINER_PORT:-${TARGET_PORT:-${PORT:-8080}}}}"

  if ! validate_port_number "$port"; then
    echo "::error::Invalid container port '$port'" >&2
    return 1
  fi

  [[ "$debug" == "true" ]] && echo "🌐 Resolved container port: $port" >&2
  printf '%s' "$port"
}

# Resolve host port from input, container mapping, file, or fallback
podman_resolve_host_port() {
  local in_port="$1" container_name="$2" container_port="$3" host_port_file="$4" debug="${5:-false}"
  local host_port="$in_port" source="input" auto_assigned=false existing_port=""

  if [[ -z "$host_port" && -n "$container_name" && -n "$container_port" ]]; then
    local runner="run_podman"; command -v run_podman >/dev/null || runner="podman"
    local port_line=$($runner port "$container_name" "${container_port}/tcp" 2>/dev/null || true)
    if [[ "$port_line" =~ :([0-9]+)$ ]]; then
      host_port="${BASH_REMATCH[1]}"
      source="existing"
      existing_port="$host_port"
    fi
  fi

  if [[ -z "$host_port" && -f "$host_port_file" ]]; then
    local stored
    stored=$(<"$host_port_file")
    if validate_port_number "$stored"; then
      host_port="$stored"; source="file"
    else
      echo "::warning::Invalid stored port '$stored' in $host_port_file" >&2
    fi
  fi

  host_port="${host_port:-${WEB_HOST_PORT:-${PORT:-8080}}}"
  [[ -z "$source" ]] && source="default"

  if ! validate_port_number "$host_port"; then
    echo "::warning::Invalid host port '$host_port'; defaulting to 8080" >&2
    host_port=8080; source="default"
  fi

  if port_in_use "$host_port" && [[ "$host_port" != "$existing_port" ]]; then
    echo "⚠️  Port $host_port in use; finding next available..." >&2
    host_port=$(find_available_port "$host_port" 500) || return 1
    auto_assigned=true; source="auto"
    echo "🔁 Auto-selected host port $host_port" >&2
  fi

  [[ "$source" != "input" ]] && echo "$host_port" > "$host_port_file" 2>/dev/null || true
  printf '%s %s %s' "$host_port" "$source" "$auto_assigned"
}

# Build DNS args for podman run
# Supports custom DNS servers via DNS_SERVERS env var (comma/space-separated)
# Falls back to host resolv.conf mount ONLY if it has real DNS servers
# Otherwise uses public DNS to ensure containers never get stranded
podman_build_dns_args() {
  local debug="${1:-false}"
  local dns_servers="${DNS_SERVERS:-}"
  
  # If custom DNS servers are specified, use them
  if [[ -n "$dns_servers" ]]; then
    [[ "$debug" == "true" ]] && echo "🧭 DNS: using custom servers: $dns_servers" >&2
    # Convert comma or space separated to --dns args
    local IFS=', '
    for server in $dns_servers; do
      [[ -n "$server" ]] && echo "--dns=$server"
    done
    return 0
  fi
  
  # Check host's resolv.conf for real (non-localhost) DNS servers
  local src="/run/systemd/resolve/resolv.conf"
  local has_real_dns=false
  
  if [[ -s "$src" ]]; then
    # Count nameservers that are NOT localhost (127.x.x.x) or internal docker (192.168.49.x)
    local real_dns_count
    real_dns_count=$(grep -cE '^nameserver\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)' "$src" 2>/dev/null | grep -vE '^(127\.|192\.168\.49\.|10\.|172\.(1[6-9]|2[0-9]|3[01])\.|0\.0\.0\.0)' || true)
    
    # If we have at least one real external DNS server, use it
    if [[ "$real_dns_count" -gt 0 ]] 2>/dev/null; then
      has_real_dns=true
    fi
  fi
  
  # Mount resolv.conf only if it has real DNS servers
  if [[ "$has_real_dns" == "true" ]]; then
    [[ "$debug" == "true" ]] && echo "🧭 DNS: mounting $src (has real DNS servers)" >&2
    echo "-v=$src:/etc/resolv.conf:ro"
  else
    # Always use public DNS as safe fallback - never get stranded
    [[ "$debug" == "true" ]] && echo "🧭 DNS: using public resolvers (1.1.1.1, 8.8.8.8)" >&2
    printf '%s\n' --dns=1.1.1.1 --dns=8.8.8.8
  fi
}

podman_cpu_cgroup_available() {
  if ! command -v podman >/dev/null 2>&1; then
    return 1
  fi
  local controllers
  controllers=$(podman info --format '{{ .Host.CgroupControllers }}' 2>/dev/null || true)
  if [[ -z "$controllers" ]]; then
    return 1
  fi
  if echo "$controllers" | grep -qw "cpu"; then
    return 0
  fi
  return 1
}

# Run podman container with preview
podman_run_with_preview() {
  local name="$1" env_file="$2" restart_policy="$3" memory_limit="$4" image_ref="$5"
  local extra_run_args="${6:-}" debug="${7:-}" 
  local port_ref_name="${8:-}" dns_ref_name="${9:-}" net_ref_name="${10:-}" 
  local label_ref_name="${11:-}" volume_ref_name="${12:-}"

  local -a port_args dns_args network_args label_args volume_args extra_args
  local -a cmd

  # Helper: safely expand array ref if name provided
  _expand_ref() {
    local ref_name="$1"
    if [[ -n "$ref_name" && -v "$ref_name" ]]; then
      local -n src="$ref_name"
      printf '%s\n' "${src[@]}"
    fi
  }

  # Expand all optional arrays
  readarray -t port_args    < <(_expand_ref "$port_ref_name")
  readarray -t dns_args     < <(_expand_ref "$dns_ref_name")
  readarray -t network_args < <(_expand_ref "$net_ref_name")
  readarray -t label_args   < <(_expand_ref "$label_ref_name")
  readarray -t volume_args  < <(_expand_ref "$volume_ref_name")

  # Parse extra args safely
  if [[ -n "$extra_run_args" ]]; then
    readarray -t extra_args < <(printf '%s\n' "$extra_run_args" | xargs -n1 printf '%s\n')
  fi

  # Build command
  cmd=(podman run -d --name "$name")

  [[ -s "$env_file" ]] && cmd+=(--env-file "$env_file")
  cmd+=("${port_args[@]}" --restart="$restart_policy")
  cmd+=("--memory=$memory_limit" "--memory-swap=$memory_limit")
  cmd+=("${dns_args[@]}" "${network_args[@]}" "${volume_args[@]}" "${extra_args[@]}" "${label_args[@]}")
  cmd+=("$image_ref")

  if [[ "${RELEASE_SNAPSHOTS:-false}" == true ]]; then
    local release_root="${RELEASE_ROOT:?Managed releases require RELEASE_ROOT}"
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../app" && pwd)/release-manager.sh"
    release_deploy "$release_root" "$env_file" "${cmd[@]}"
    return $?
  fi

  # Preview
  echo "podman run command (preview):"
  printf '  %q' "${cmd[@]}"; echo

  local status
  if "${cmd[@]}"; then
    status=0
  else
    status=$?
    if [[ $status -eq 125 ]] && podman container exists "$name" >/dev/null 2>&1; then
      echo "::warning::Container '$name' already exists; attempting force removal and retry" >&2
      podman rm -f "$name" >/dev/null 2>&1 || true
      if "${cmd[@]}"; then
        status=0
      else
        status=$?
      fi
    fi
  fi

  return "$status"
}
# Login to registry if credentials are provided
podman_login_if_credentials() {
  local registry="$1" username="$2" token="$3"
  if [[ -n "$username" && -n "$token" ]]; then
    echo "🔐 Logging into $registry..."
    if printf '%s' "$token" | podman login "$registry" -u "$username" --password-stdin; then
      PODMAN_LOGIN_STATUS="logged_in"
    else
      PODMAN_LOGIN_STATUS="login_failed"; return 1
    fi
  else
    echo "ℹ️  No credentials provided; skipping login"
    PODMAN_LOGIN_STATUS="skipped"
  fi
  export PODMAN_LOGIN_STATUS
}

# Pull image and report status
podman_pull_image() {
  local image_ref="$1"
  echo "📥 Pulling image: $image_ref"
  if podman pull "$image_ref"; then
    PODMAN_PULL_STATUS="pulled"
  else
    PODMAN_PULL_STATUS="pull_failed"; return 1
  fi
  export PODMAN_PULL_STATUS
}

# Wrapper for podman (can be overridden)
run_podman() {
  podman "$@"
}

# Detect Traefik availability using systemd and podman checks
podman_detect_traefik() {
  local present=false
  if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet traefik; then
    present=true
  elif command -v podman >/dev/null 2>&1 && podman ps -a --format '{{.Names}}' | grep -Fxq traefik; then
    present=true
  elif command -v podman >/dev/null 2>&1 && command -v sudo >/dev/null 2>&1 && sudo -n podman ps -a --format '{{.Names}}' 2>/dev/null | grep -Fxq traefik; then
    present=true
  fi

  if [[ "$present" == "true" ]]; then
    echo "✅ Traefik endpoint detected"
  else
    echo "⚠️  Traefik service not detected; deployment will rely on host port mapping unless ensured elsewhere"
  fi

  [[ "$present" == "true" ]]
}
