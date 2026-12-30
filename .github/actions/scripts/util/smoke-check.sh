#!/usr/bin/env bash
set -euo pipefail

SMOKE_URL="${SMOKE_URL:-}"
SMOKE_EXPECTED_STATUS="${SMOKE_EXPECTED_STATUS:-200}"
SMOKE_AUTH_HEADER="${SMOKE_AUTH_HEADER:-}"

hostname='[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?'
authority="($hostname(\.$hostname)*\.?|\[[0-9A-Fa-f:.]+\])"
url_pattern='^https://'"$authority"'(:[0-9]{1,5})?([/?][^#[:space:][:cntrl:]]*)?$'
if [[ ! "$SMOKE_URL" =~ $url_pattern || "$SMOKE_URL" == *'\'* ]]; then
  echo '::error::Smoke check URL must be an HTTPS URL with a hostname and without embedded credentials or a fragment' >&2
  exit 1
fi
host_and_port="${SMOKE_URL#https://}"
host_and_port="${host_and_port%%[/?]*}"
if [[ "$host_and_port" =~ :([0-9]{1,5})$ ]]; then
  port="${BASH_REMATCH[1]}"
  if (( 10#$port < 1 || 10#$port > 65535 )); then
    echo '::error::Smoke check URL contains an invalid port' >&2
    exit 1
  fi
fi
if [[ ! "$SMOKE_EXPECTED_STATUS" =~ ^[1-5][0-9]{2}$ ]]; then
  echo '::error::Smoke check expected status must be an HTTP status code from 100 to 599' >&2
  exit 1
fi
header_pattern='^[A-Za-z0-9-]+:[[:blank:]]*[^[:space:][:cntrl:]]'
if [[ -n "$SMOKE_AUTH_HEADER" ]] &&
   [[ "$SMOKE_AUTH_HEADER" =~ [[:cntrl:]] || ! "$SMOKE_AUTH_HEADER" =~ $header_pattern ]]; then
  echo '::error::Smoke check auth header must be a single header with a value' >&2
  exit 1
fi

if [[ "${1:-}" == validate ]]; then
  exit 0
fi

curl_args=(--disable --silent --globoff --proto '=https'
  --connect-timeout 5 --max-time 15 --output /dev/null --write-out '%{http_code}'
  --url "$SMOKE_URL")
if [[ -n "$SMOKE_AUTH_HEADER" ]]; then
  curl_args+=(--header @-)
fi
if ! status=$(curl "${curl_args[@]}" <<< "$SMOKE_AUTH_HEADER"); then
  echo '::error::Public HTTPS smoke check could not complete the request' >&2
  exit 1
fi
if [[ "$status" != "$SMOKE_EXPECTED_STATUS" ]]; then
  echo "::error::Public HTTPS smoke check expected HTTP $SMOKE_EXPECTED_STATUS and received HTTP $status" >&2
  exit 1
fi
echo "Public HTTPS smoke check passed with HTTP $status."
