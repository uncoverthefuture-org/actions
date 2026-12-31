#!/usr/bin/env bash
# Read and write Uncover's version-to-digest record and publish draft releases.
set -euo pipefail

mode="$1"
version="$2"
image=$(printf '%s' "$3" | LC_ALL=C tr '[:upper:]' '[:lower:]')
repo="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"

if [[ ! "$version" =~ ^[a-zA-Z0-9_][a-zA-Z0-9._-]{0,127}$ ]]; then
  echo '::error::The release version must be a valid container tag' >&2
  exit 1
fi

# Scope the asset to the complete registry/image path. A single release can
# publish more than one image without sharing or overwriting an image record.
asset_key=$(printf '%s' "$image" | openssl dgst -sha256 -r | awk '{print $1}')
asset="uncover-image-${asset_key}.json"

tag_commit() {
  local object type sha
  object=$(gh api "repos/$repo/git/ref/tags/$version" --jq .object) || return 1
  # Peel annotated tags as well as lightweight tags.
  for depth in {1..8}; do
    type=$(jq -er .type <<< "$object") || return 1
    sha=$(jq -er '.sha | select(test("^[a-f0-9]{40}$"))' <<< "$object") || return 1
    case "$type" in
      commit) printf '%s\n' "$sha"; return 0 ;;
      tag) object=$(gh api "repos/$repo/git/tags/$sha" --jq .object) || return 1 ;;
      *) break ;;
    esac
  done
  echo '::error::The release tag does not resolve to a commit' >&2
  return 1
}

draft=false
if [[ "$mode" == publish ]]; then
  release_id="${6:-}"
  if [[ ! "$release_id" =~ ^[0-9]+$ ]]; then
    echo '::error::Expected a numeric GitHub release ID' >&2
    exit 1
  fi
  endpoint="repos/$repo/releases/$release_id"
  release=$(gh api "$endpoint")
  jq -e --arg version "$version" '.tag_name == $version' <<< "$release" >/dev/null
  draft=$(jq -r .draft <<< "$release")
else
  release=$(gh release view "$version" --repo "$repo" --json tagName,isDraft,assets)
  if ! jq -e --arg version "$version" '.tagName == $version and .isDraft == false' <<< "$release" >/dev/null; then
    echo "::error::Expected a published GitHub release for $version" >&2
    exit 1
  fi
fi

if [[ "$draft" == true ]]; then
  revision=$(jq -er '.target_commitish | select(test("^[a-f0-9]{40}$"))' <<< "$release")
  existing_tag=$(gh api --paginate "repos/$repo/git/matching-refs/tags/$version" |
    jq -rs --arg ref "refs/tags/$version" 'add[] | select(.ref == $ref) | .object.sha')
  if [[ -n "$existing_tag" ]]; then
    echo "::error::Git tag $version already exists for this draft" >&2
    exit 1
  fi
else
  revision=$(tag_commit)
fi

recorded_digest() {
  gh release download "$version" --repo "$repo" --pattern "$asset" --output - |
    jq -er --arg version "$version" --arg image "$image" --arg revision "$revision" '
      select(.version == $version and .image == $image and .source_revision == $revision)
      | .digest | select(test("^sha256:[a-f0-9]{64}$"))
    '
}

digest=''
if jq -e --arg asset "$asset" 'any(.assets[]; .name == $asset)' <<< "$release" >/dev/null; then
  if ! digest=$(recorded_digest); then
    echo "::error::Release image record does not match $version, $image, and its tagged commit" >&2
    exit 1
  fi
fi

case "$mode" in
  inspect)
    jq -cn --arg revision "$revision" --arg digest "$digest" --arg image "$image" \
      '{source_revision: $revision, digest: $digest, image: $image}'
    ;;
  resolve)
    if [[ -z "$digest" ]]; then
      echo "::error::No image digest is recorded for $version and $image. Publish the release image first." >&2
      exit 1
    fi
    printf '%s\n' "$digest"
    ;;
  save|publish)
    if [[ "$4" != "$revision" || ! "$5" =~ ^sha256:[a-f0-9]{64}$ ]]; then
      echo '::error::Published image must match the release commit and have a valid digest' >&2
      exit 1
    fi
    if [[ -n "$digest" && "$digest" != "$5" ]]; then
      echo "::error::$version already records a different image digest" >&2
      exit 1
    fi
    if [[ "$mode" == publish && "$draft" == false ]]; then
      if [[ "$digest" != "$5" ]]; then
        echo "::error::Published release $version is missing the expected image record" >&2
        exit 1
      fi
      exit 0
    fi
    if [[ -z "$digest" ]]; then
      directory=$(mktemp -d)
      trap 'rm -rf -- "$directory"' EXIT
      jq -n --arg version "$version" --arg image "$image" --arg revision "$revision" --arg digest "$5" \
        '{version: $version, image: $image, source_revision: $revision, digest: $digest}' > "$directory/$asset"
      if ! gh release upload "$version" "$directory/$asset" --repo "$repo"; then
        # Another build can win the upload race. An identical record is safe to reuse.
        [[ "$(recorded_digest)" == "$5" ]] || exit 1
      fi
    fi
    if [[ "$mode" == publish ]]; then
      gh api --method PATCH "$endpoint" -F draft=false --jq .html_url
    fi
    ;;
  *) exit 2 ;;
esac
