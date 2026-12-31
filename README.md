# UActions - Local Container Deployment

A lightweight, local container deployment system powered by Podman and Traefik. Can be used locally or deployed to remote servers via SSH.

## Features

- **Local Domain Routing** - Deploy apps to custom local domains (e.g., `tea.sirdavis99.pc`)
- **Automatic Container Management** - Podman containers with automatic builds
- **Traefik Integration** - Built-in reverse proxy with Let's Encrypt support
- **File Watching** - Auto-deploy when you add new artifacts
- **GitHub PR Creation** - Automatically create PRs with Dockerfile
- **Two Modes**: Local (Podman on localhost) or Remote (SSH to server)
- **Lightweight** - Minimal resource usage, designed for local development and CI/CD

## Deployment strategies

The `ssh-container-deploy`, `doctl-container-deploy`, and
`aws-ssm-container-deploy` actions support these `params_json` options:

- `deployment_strategy: "recreate"` (default): replace the running container.
  Add `release_snapshots: "true"` to preserve the image, environment file, and
  launch settings for health-gated deployment and rollback.
- `deployment_strategy: "blue-green"`: automatically enable snapshots, start a
  candidate. Require both its container health check and a successful HTTP
  response on `readiness_path` (default `/`) over the private network before
  switching Traefik traffic. Verify the same path and release identity through
  Traefik after the switch. Restore the previous route if verification fails and
  keep the previous version running as standby.
- `rollback_version: "v1.2.3"` or `"previous"`: restore a successfully activated
  snapshot for the same server, deployment account, app, and environment.
  Enable snapshots or select blue-green when requesting rollback. To roll back
  a digest-pinned deployment by version, pass the release `version` with its
  digest when deploying. Rollback uses the verified local archive rather than
  looking up the version again in the registry.

Managed releases require an image-defined `HEALTHCHECK`. Blue-green also requires
Traefik on the shared Podman network with its dynamic file provider configured;
existing proxies may need a maintenance update using the setup scripts first.
Default persistence requires a systemd user manager; set `quadlet_enabled: "false"`
for ephemeral deployments. Snapshots remain on the server; external volume data
and database changes are not restored. Compose, rolling, and canary are unsupported.

Run the [Podman and Traefik runtime check](tests/releases/verify-blue-green-runtime.sh)
in a disposable Linux environment to verify digest pinning, candidate readiness,
and rollback with the registry offline.

## Public HTTPS smoke check

Use `subaction: smoke-check` to verify the HTTP response of a deployed endpoint
from the GitHub Actions runner. See [Public HTTPS smoke check](.github/actions/app/smoke-check/README.md)
for the inputs and optional authentication.

## Release version checkpoint

Use `subaction: release-checkpoint` to resolve and validate a deployment version
from an explicit input, published release, tag push, or merged release PR.
It rejects unrelated or ambiguous PR context. Existing workflows can keep using
`extract-version` with its original behavior.
Configure `prod_branch` when releases target a branch other than
main or master.

See [Release Checkpoint](.github/actions/app/release-checkpoint/README.md) for
inputs, tag verification, migration details, and workflow examples.

## Publish a draft release

After `build-and-push` succeeds, use `subaction: publish-release` with the
draft's numeric `release_id` and `version`, and the build's `source_revision`
and digest-pinned `image_ref` in `params_json`. The action checks that the
image came from the draft's target commit, records its digest for deployment,
and publishes the release and tag. The job needs `contents: write`.

## Installation

### macOS (Recommended - via Homebrew)

```bash
# Install dependencies first
brew install node podman

# Install UActions via Homebrew
brew install uncver/actions/uactions

# Or tap first, then install
brew tap uncver/actions
brew install uactions
```

### npm (All platforms)

```bash
npm install -g @uncver/actions
```

### npx (Quick test without install)

```bash
npx @uncver/actions init --domain yourdomain.pc
```

### yarn

```bash
yarn global add @uncver/actions
```

## Prerequisites

- **macOS** or **Linux**
- **Podman** installed
  - macOS: `brew install podman`
  - Linux: `sudo apt-get install podman`
- **Node.js** 18+

## Quick Start

### 1. Initialize UActions

```bash
uactions init
```

### 2. Create an Artifact

```bash
mkdir ~/uactions/my-app
cat > ~/uactions/my-app/artifact.json << 'EOF'
{
  "version": "1.0.0",
  "name": "My App",
  "source": {
    "url": "https://github.com/user/repo.git"
  },
  "domain": {
    "subdomain": "myapp"
  }
}
EOF
```

### 3. Deploy

```bash
# Deploy locally
uactions deploy my-app

# Or watch for auto-deployment
uactions watch
```

Your app will be available at `http://myapp.<your-domain>.pc`

## Artifact Configuration

```json
{
  "version": "1.0.0",
  "name": "My Application",
  "source": {
    "url": "https://github.com/user/repo.git",
    "ref": "main"
  },
  "domain": {
    "subdomain": "myapp",
    "public": false
  },
  "container": {
    "port": 8080,
    "dockerfile": "./Dockerfile",
    "memory": "512m",
    "cpu": 0.5
  },
  "deploy": {
    "mode": "local",
    "sshHost": "user@server.com",
    "prepareHost": false
  }
}
```

## Remote Server Deployment

Deploy to remote servers via SSH (similar to the original GitHub Action):

```bash
uactions deploy my-app --remote user@server.com
```

Or configure in artifact.json:

```json
{
  "deploy": {
    "mode": "remote",
    "sshHost": "user@server.com",
    "sshKey": "~/.ssh/id_rsa",
    "prepareHost": true
  }
}
```

## CLI Commands

| Command | Description |
|---------|-------------|
| `uactions init` | Initialize UActions |
| `uactions deploy [name]` | Deploy an artifact |
| `uactions watch` | Auto-deploy on file changes |
| `uactions create <name>` | Create new artifact |
| `uactions list` | List deployments/artifacts |
| `uactions status` | Show system status |

## How It Works

1. **File Watcher** monitors `~/uactions/` for `artifact.json` files
2. When detected:
   - Source is pulled to temp directory
   - Docker image is built
   - Container is started with Traefik labels
   - Domain is added to `/etc/hosts`
3. Traefik routes traffic from `subdomain.your-domain.pc` to the container

## License

MIT
