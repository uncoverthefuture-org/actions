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

Set `release_image` to `true` and pass `version` to the deploy step. Use
the same registry and image name as the build.

```yaml
subaction: ssh-container-deploy
params_json: |
  {
    "release_image": true,
    "version": "v1.2.3"
  }
```

Include your usual SSH and environment inputs in the same parameters. Uncover
looks up the published GitHub release, verifies the image record matches the
current tagged commit, and pulls the recorded digest. A missing or mismatched
record fails before SSH, with no fallback to the mutable registry tag. For the
lookup, the deploy job's `GITHUB_TOKEN` needs `contents: read`. Private images
also need registry pull access (for GHCR, `packages: read`).

Release digest lookup applies to single-container SSH deployment. If you
also pass `image_digest` with `release_image: true`, it must match the saved
digest. Snapshot rollbacks restore the selected snapshot.

When `release_image` is omitted, the action reads the workflow environment
variable `UNCOVER_RELEASE_IMAGES`. To reuse an existing repository variable,
map it into the calling job or step:

```yaml
env:
  UNCOVER_RELEASE_IMAGES: ${{ vars.UNCOVER_RELEASE_IMAGES }}
```

This enables release digest handling and preserves precedence for an explicit
`image_digest`. Set `release_image: false` to disable release lookup for a
particular deployment.

### Skip superseded branch deployments

Set `skip_superseded: true` in `params_json` to check the branch head before
deploying a push. If the branch has moved, the action succeeds without
connecting to the host and sets `superseded=true`. For a deploy step with
`id: deploy`, use this condition on follow-up steps that require a rollout:

```yaml
if: ${{ steps.deploy.outputs.superseded == 'false' }}
```

Keep the concurrency group and queue on the calling GitHub Actions job. The
freshness check runs when the deploy step starts, including after the job
waits in that queue. It applies to branch pushes without a release version or
rollback version. Manual runs, tag pushes, release deployments, and rollbacks
bypass the check. The job token needs `contents: read`. A failed branch lookup
fails the action before SSH.

### Require a pinned image or runtime configuration

Set `require_image_digest: true` in `params_json` to require a single-container
rollout pinned to `image_digest` or a digest resolved from a release. The action
fails before SSH when the digest is missing.

Set `require_runtime_config: true` to require runtime environment content from
`env_b64`, `env_content`, or Uncover’s environment secret selection. Use the
default when the application can reuse a configuration already on the host.

Set `validate_network_inputs: true` to check an explicit `domain` or
`container_port` before SSH. Use a decimal port from 1 to 65535 without leading
zeros.

All three inputs default to `false`. Snapshot rollbacks use the saved image and
runtime configuration.

### Traefik during application updates

Routine deploys reuse Traefik when ingress preflight passes. Apply changes to
Traefik itself through host setup during maintenance.

A normal single-container update behind Traefik starts the new container,
checks its HTTP readiness, and verifies the traffic switch before stopping
the old container. This applies when `deployment_strategy` is omitted or set to
`recreate`, including with `release_snapshots: true`. Set
`readiness_path` to an endpoint that reports readiness if the default
`/` response is insufficient. The Traefik instance needs the shared Podman
network and Uncover's watched dynamic configuration directory. Hosts without
that setup can still use recreate for deployments that have yet to use file
routing. Those deployments, Compose, and directly published host ports can
have a startup gap.

### Check a public HTTPS endpoint after rollout

Set `smoke_url` in `params_json` to send a GET from the GitHub Actions runner
after a successful rollout or snapshot restore. The action skips the request
when the deployment is superseded. An unmatched status or a request failure
fails the workflow, and the rollout remains active. Blue-green readiness
continues to govern the traffic switch.

```yaml
- uses: uncoverthefuture-org/actions@v1
  with:
    subaction: ssh-container-deploy
    smoke_auth_header: "${{ format('Authorization: Bearer {0}', secrets.SMOKE_BEARER_TOKEN) }}"
    params_json: |
      {
        "smoke_url": "https://api.example.com/api/status",
        "smoke_expected_status": 200
      }
```

Add your normal deployment parameters to the same `params_json` object.
The expected status defaults to `200`. Omit `smoke_auth_header` for a public
endpoint that requires no credentials. Pass the full header through the
dedicated `with.smoke_auth_header` input.
You can also set that input directly from a GitHub secret containing the full
header. Keep credentials out of the URL and `params_json`. The request has a
15-second timeout and checks the response directly without following redirects.
