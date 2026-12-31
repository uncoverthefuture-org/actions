# Build and Push Docker Image

A composite GitHub Action that builds a Docker image from your repository and pushes it to a container registry. It serves as the standard build step for CI/CD pipelines.

## Features
- **Docker Build**: Builds image using the repository's `Dockerfile`
- **Registry Auth**: Automatically logs in to the registry (default: `ghcr.io`)
- **Metadata**: Generates image tags and labels (supports custom versions)
- **Environment**: Injects build-time secrets/env via BuildKit secrets
- **Caching**: Uses GitHub Actions cache (`type=gha`) for faster builds

## Usage

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - name: Build and Push
        uses: uncoverthefuture-org/actions/.github/actions/build/build-and-push@master
        with:
          registry: ghcr.io
          image_name: my-org/my-app
          version: v1.2.3  # Optional: pin specific version tag
          # OR
          image_tag: ${{ github.sha }} # fallback if version not set
          
          secrets_json: ${{ toJSON(secrets) }}
```

## Inputs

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
| `secrets_json` | JSON string of secrets for build-time env injection | No | |
| `env_name` | Override environment name | No | |

## Outputs

| Output | Description |
|--------|-------------|
| `image_tag` | The tag that was pushed |
| `env_name` | Use environment name |
| `source_revision` | Full checked-out Git commit. Also set on the OCI revision label. |
| `image_digest` | Manifest digest returned by Buildx after the push. |
| `image_ref` | Fully qualified published image reference using `@sha256:…`. |

When promoting a release, pass its tag or commit as `source_ref` and record
`source_revision` and `image_digest` with the release. Pass that saved digest to
the deployment action after approval.

### Save the digest automatically by release version

If the image was built and pushed before the tag existed, call
`register-release-image` after publishing the GitHub release. Pass the release tag
as `version` and the `image_ref` and `source_revision` outputs from
`build-and-push` in `params_json`. This records the existing digest after
verifying the tag points to that commit. The recording job requires
`contents: write`.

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


## Monorepo builds

Pass `build_context`, `dockerfile`, and `build_args` as direct inputs or through the top-level action's `params_json`. For example, set `build_context` to `apps/web` to build `apps/web/Dockerfile` with only `apps/web` as context. To include shared files, set `build_context` to `.` and set `dockerfile` to `apps/web/Dockerfile`. Both paths must stay within the checkout.

Build arguments are public. The existing `app_env` BuildKit secret mount is available for build credentials and is staged outside the Docker context.

To prepare a GitHub Actions matrix, use `subaction: select-deploy-targets` with a payload such as:

```json
{
  "app": "all",
  "environment": "staging",
  "apps": [
    {"id": "web", "context": "apps/web"},
    {"id": "admin", "context": "apps/admin", "environments": ["staging"]}
  ]
}
```

Each app requires a unique `id` and explicit `context`. The `dockerfile` and `environments` fields are optional. When an allowlist is present, only its environment names are eligible. The action returns a compact JSON array in its `apps` output, suitable for `fromJSON` in a downstream job matrix.
