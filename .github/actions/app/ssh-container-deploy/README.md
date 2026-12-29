# SSH Container Deploy

A composite GitHub Action that deploys containerized applications via SSH using Podman. It supports:
- Automated host preparation (Podman, Traefik, UFW, directories)
- Remote environment file management
- Single-container replacement with an optional immutable image digest
- Traefik routing with automatic Let's Encrypt certificates

## Usage

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Deploy app
        uses: uncoverthefuture-org/actions/.github/actions/app/ssh-container-deploy@master
        with:
          # Connection
          ssh_host: ${{ secrets.SSH_HOST }}
          ssh_key: ${{ secrets.SSH_KEY }}
          ssh_user: deploy

          # App
          image_name: my-org/my-app
          version: v1.2.3  # Optional: pin a specific version (overrides image_tag)
          
          # Environment
          env_b64: ${{ secrets.PROD_ENV_B64 }}
          
          # Routing
          domain: api.example.com
```

## Inputs

| Input | Description | Required | Default |
|-------|-------------|----------|---------|
| `ssh_host` | Remote host address (IP or DNS) | Yes | |
| `ssh_user` | SSH username | Yes | |
| `ssh_key` | SSH private key | Yes | |
| `version` | Explicit version/tag to deploy. Prioritized over `image_tag`. | No | |
| `image_tag` | Image tag to deploy (e.g. `latest`, `v1.0`). Used if `version` is unset. | No | |
| `image_digest` | Immutable `sha256:…` manifest digest. Takes precedence over `version` and `image_tag` in single-container mode. | No | |
| `image_name` | Registry repository and image path (e.g. `org/app`) | No | Derived from repo |
| `domain` | Domain for Traefik routing | No | |

*(See `action.yml` for the full list of inputs)*

## Promote a published image

Pass the digest recorded by the build or release workflow to the aggregator.
Use the same registry and image name as the build.

```yaml
- name: Deploy published image
  id: deploy
  uses: uncoverthefuture-org/actions@v1
  with:
    subaction: ssh-container-deploy
    params_json: |
      {
        "ssh_host": ${{ toJSON(secrets.SSH_HOST) }},
        "ssh_user": ${{ toJSON(secrets.SSH_USER) }},
        "ssh_key": ${{ toJSON(secrets.SSH_KEY) }},
        "image_name": "my-org/my-app",
        "image_digest": ${{ toJSON(needs.build.outputs.image_digest) }},
        "domain": "api.example.com"
      }
```

The action pulls and runs the digest-pinned reference and verifies the
running container uses the pulled image. It exposes these rollout outputs:

| Output | Description |
|--------|-------------|
| `active_image_digest` | Digest reported by Podman for the running container. |
| `previous_image_digest` | Digest reported by Podman for the previously running container, when available. |

Podman may report a platform-specific manifest digest even when the build
published a multi-platform manifest list. Use the recorded build digest for
promotion. The rollout outputs describe the observed container images. Use an
application readiness or smoke check to verify service behavior.

### Deploy with just the release version

When `UNCOVER_RELEASE_IMAGES=true`, pass `version` to the deploy step and use
the same registry and image name as the build.

```yaml
subaction: ssh-container-deploy
params_json: |
  {
    "version": "v1.2.3"
  }
```

Include your usual SSH and environment inputs in the same parameters. Uncover
looks up the published GitHub release, verifies the image record matches the
current tagged commit, and pulls the recorded digest. A missing or mismatched
record fails before SSH, with no fallback to the mutable registry tag. For the
lookup, the deploy job's `GITHUB_TOKEN` needs `contents: read`. Private images
also need registry pull access (for GHCR, `packages: read`).

An explicit `image_digest` still takes precedence. Tag-only deployments and
repositories without the variable keep their existing behavior. Release
digest lookup applies to single-container SSH deployment.
