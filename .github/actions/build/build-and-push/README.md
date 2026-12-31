# Build and Push Docker Image

Build a Docker image from a single app or an app directory in a monorepo. Uncover pushes the image to a registry and returns its digest for deployment.

## Build a single app

Call the top-level Uncover action with `subaction: build-and-push`. This example pushes the image to GHCR with the commit SHA as its tag.

```yaml
name: Build container image

on:
  workflow_dispatch:

permissions:
  contents: read
  packages: write

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - name: Build and push
        id: image
        uses: uncoverthefuture-org/actions@v1.16.0
        with:
          subaction: build-and-push
          params_json: |
            {
              "source_ref": ${{ toJSON(github.sha) }},
              "image_tag": ${{ toJSON(github.sha) }}
            }
```

## Inputs

Pass build options through `params_json`. For builds that need credentials, pass `secrets_json` separately under `with`. Uncover exposes the selected build secret through the `app_env` BuildKit mount.

| Input | Description | Required | Default |
|-------|-------------|----------|---------|
| `registry` | Docker registry hostname | No | `ghcr.io` |
| `image_name` | Image name (`org/repo`). Defaults to current repo. | No | |
| `version` | Explicit version/tag to publish (overrides `image_tag`) | No | |
| `release_image` | Save or reuse the digest record on the GitHub release for `version`. | No | Uses `UNCOVER_RELEASE_IMAGES` when omitted. |
| `image_tag` | Tag to publish (e.g. SHA or branch name). Used if `version` unset. | No | |
| `build_context` | Repository-relative Docker build context. Defaults to the repository root. | No | `.` |
| `dockerfile` | Repository-relative Dockerfile path. When omitted, uses `Dockerfile` in the selected context. | No | |
| `build_args` | Public Docker build arguments, one `NAME=value` entry per line. | No | |
| `source_ref` | Git branch, tag, or commit to check out. Defaults to the workflow checkout. | No | |
| `github_token` | Token for registry auth. | No | `github.token` |
| `env_name` | Override environment name | No | |

### Mount individual build secrets

Use the optional `build` section in `secrets_json` to map BuildKit secret IDs to secret values.

```yaml
with:
  subaction: build-and-push
  secrets_json: |
    {
      "build": {
        "registry_token": ${{ toJSON(secrets.REGISTRY_TOKEN) }}
      }
    }
```

The Dockerfile can use `RUN --mount=type=secret,id=registry_token,required=true ...` to read the value from `/run/secrets/registry_token`. Secret values are written to temporary files outside the build context and removed during cleanup. The `app_env` ID remains reserved for the environment file from `secrets_json`.

## Outputs

| Output | Description |
|--------|-------------|
| `image_tag` | The tag that was pushed |
| `env_name` | Resolved environment name |
| `source_revision` | Full checked-out Git commit. Also set on the OCI revision label. |
| `image_digest` | Manifest digest returned by Buildx after the push. |
| `image_ref` | Fully qualified published image reference using `@sha256:…`. |

Pass `image_digest` to the deployment action to deploy the exact image built by this job.

## Record a release image

### Build for an existing published release

Set `release_image: true` and pass the published GitHub release tag as
`version`.
Uncover checks out that tag's commit unless `source_ref` is set. If you pass
`source_ref`, it must resolve to the same commit. After the build, Uncover
attaches a record with the image name, commit and digest to the GitHub release.
The build job's `GITHUB_TOKEN` needs `contents: write` and registry publish
access (for GHCR, `packages: write`).

A retry reuses a matching existing release record before building. Uncover
keeps separate records for each registry and image path and refuses to
overwrite an existing record with a different digest.

When `release_image` is omitted, the action reads the workflow environment
variable `UNCOVER_RELEASE_IMAGES`. To reuse an existing repository variable,
map it into the calling job or step:

```yaml
env:
  UNCOVER_RELEASE_IMAGES: ${{ vars.UNCOVER_RELEASE_IMAGES }}
```

This enables release digest handling for versioned builds. Set
`release_image: false` to disable recording for a particular build.

### Associate an image built before the release

Call `register-release-image` after publishing the GitHub release. Pass the
release tag as `version` and the build's `image_ref` and `source_revision` in
`params_json`. Uncover verifies that the tag points to the built commit before
recording the existing digest. The recording job requires `contents: write`.

## Monorepo builds

Pass `build_context`, `dockerfile`, and `build_args` through `params_json`. For example, set `build_context` to `apps/web` to build `apps/web/Dockerfile` with only `apps/web` as context. To include shared files, set `build_context` to `.` and set `dockerfile` to `apps/web/Dockerfile`. Both paths must stay within the checkout.

Build arguments are public. The existing `app_env` BuildKit secret mount is available for build credentials and is staged outside the Docker context.

Use `select-deploy-targets` when the workflow needs to choose one app or all eligible apps. Each entry requires a unique `id` and an explicit `context`. Set the optional `dockerfile` to override the filename. Set the optional `environments` allowlist to restrict where an app can deploy. The selector returns a JSON array in its `apps` output for the deploy matrix.

### Complete monorepo workflow

This workflow deploys a storefront and a back-office app. Both have a `Dockerfile` at the root of their build context. In **Run workflow**, choose a single app or `*`, then choose the environment. In this example, `*` deploys both apps to staging and only the storefront to production.

Create `storefront-staging`, `storefront-production`, and `back-office-staging` under the repository’s **Settings → Environments**. For each target, set `DOMAIN` and `CONTAINER_PORT` as variables and add `SERVER_HOST`, `SERVER_USER`, and `SERVER_SSH_KEY` as secrets. Add an optional multiline `BUILD_ARGS` variable for public build settings, with one `NAME=value` entry per line. Point each domain at its deployment host and configure Podman and Traefik there.

Save this as `.github/workflows/deploy.yml`. Each matrix job uses its own GitHub Environment, publishes its own image to GHCR, and deploys the digest it built. For private images, give the workflow token access to the package.

```yaml
name: Deploy monorepo

on:
  workflow_dispatch:
    inputs:
      app:
        description: App to deploy
        type: choice
        required: true
        options: [storefront, back-office, '*']
      environment:
        description: Deployment environment
        type: choice
        required: true
        options: [staging, production]

permissions:
  contents: read
  packages: write

jobs:
  select:
    runs-on: ubuntu-latest
    outputs:
      apps: ${{ steps.targets.outputs.apps }}
    steps:
      - name: Select deployment targets
        id: targets
        uses: uncoverthefuture-org/actions@v1.16.0
        with:
          subaction: select-deploy-targets
          params_json: |
            {
              "app": ${{ toJSON(inputs.app) }},
              "environment": ${{ toJSON(inputs.environment) }},
              "apps": [
                {"id": "storefront", "context": "apps/storefront"},
                {"id": "back-office", "context": "apps/back-office", "environments": ["staging"]}
              ]
            }

  deploy:
    needs: select
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false
      matrix:
        app: ${{ fromJSON(needs.select.outputs.apps) }}
    environment: ${{ format('{0}-{1}', matrix.app.id, inputs.environment) }}
    concurrency:
      group: ${{ format('deploy-{0}-{1}', matrix.app.id, inputs.environment) }}
      cancel-in-progress: false
    steps:
      - name: Build and push
        id: image
        uses: uncoverthefuture-org/actions@v1.16.0
        with:
          subaction: build-and-push
          params_json: |
            {
              "source_ref": ${{ toJSON(github.sha) }},
              "image_name": ${{ toJSON(format('{0}-{1}', github.repository, matrix.app.id)) }},
              "env_name": ${{ toJSON(inputs.environment) }},
              "image_tag": ${{ toJSON(format('{0}-{1}', inputs.environment, github.sha)) }},
              "build_context": ${{ toJSON(matrix.app.context) }},
              "build_args": ${{ toJSON(vars.BUILD_ARGS) }}
            }

      - name: Deploy the built image
        uses: uncoverthefuture-org/actions@v1.16.0
        with:
          subaction: ssh-container-deploy
          params_json: |
            {
              "image_name": ${{ toJSON(format('{0}-{1}', github.repository, matrix.app.id)) }},
              "image_tag": ${{ toJSON(steps.image.outputs.image_tag) }},
              "image_digest": ${{ toJSON(steps.image.outputs.image_digest) }},
              "require_image_digest": true,
              "registry_login": true,
              "env_name": ${{ toJSON(inputs.environment) }},
              "app_slug": ${{ toJSON(matrix.app.id) }},
              "container_name": ${{ toJSON(format('{0}-{1}', matrix.app.id, inputs.environment)) }},
              "domain": ${{ toJSON(vars.DOMAIN) }},
              "container_port": ${{ toJSON(vars.CONTAINER_PORT) }},
              "ssh_host": ${{ toJSON(secrets.SERVER_HOST) }},
              "ssh_user": ${{ toJSON(secrets.SERVER_USER) }},
              "ssh_key": ${{ toJSON(secrets.SERVER_SSH_KEY) }}
            }
```
