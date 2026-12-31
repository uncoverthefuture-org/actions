# Uncover Actions

Build container images in GitHub Actions and deploy them to Linux servers with Podman and Traefik. Uncover helps teams ship a single service or several apps from a monorepo using the same workflow. Use the included `uactions` CLI to run projects locally with their own development domains.

## Choose your setup

- [Deploy from GitHub Actions](#quickstart-with-github-actions) to build a container image and ship it to a Linux server.
- [Run locally with UActions](#local-quickstart-with-uactions) to serve a project on your machine at a development domain.

## How deployments work

Your workflow builds an image from the selected commit and publishes it to a registry. Uncover returns the image digest so the deployment pulls the exact image that was built. On the server, Podman runs the container and Traefik routes requests to its domain. GitHub Environments hold target-specific domains, settings, and credentials.

The build and deploy steps can run together or in separate workflows. Use SSH for a Linux host you manage, DigitalOcean for a Droplet, or AWS Systems Manager for a managed instance. [SSH deployment](.github/actions/app/ssh-container-deploy/README.md) · [DigitalOcean deployment](.github/actions/app/doctl-container-deploy/README.md) · [AWS SSM deployment](.github/actions/app/aws-ssm-container-deploy/README.md)

## Quickstart with GitHub Actions

Start with a repository that has a root `Dockerfile` and a Linux host with Podman and Traefik configured for the deployment user. Point your app’s DNS record at the host. In the repository’s `staging` GitHub Environment, add `SERVER_HOST`, `SERVER_USER`, and `SERVER_SSH_KEY` as secrets, plus `DOMAIN` and `CONTAINER_PORT` as variables. Set the port to the one the app listens on inside the container.

Save this as `.github/workflows/deploy.yml` and run **Deploy app** from GitHub Actions. The example publishes to GitHub Container Registry and enables registry login on the host. For a private image, ensure the workflow token has access to the package.

```yaml
name: Deploy app

on:
  workflow_dispatch:

permissions:
  contents: read
  packages: write

jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: staging
    steps:
      - name: Build and push
        id: image
        uses: uncoverthefuture-org/actions@v1.16.0
        with:
          subaction: build-and-push
          params_json: |
            {
              "source_ref": ${{ toJSON(github.sha) }},
              "env_name": "staging",
              "image_tag": ${{ toJSON(github.sha) }}
            }

      - name: Deploy the built image
        uses: uncoverthefuture-org/actions@v1.16.0
        with:
          subaction: ssh-container-deploy
          params_json: |
            {
              "env_name": "staging",
              "image_tag": ${{ toJSON(steps.image.outputs.image_tag) }},
              "image_digest": ${{ toJSON(steps.image.outputs.image_digest) }},
              "require_image_digest": true,
              "registry_login": true,
              "domain": ${{ toJSON(vars.DOMAIN) }},
              "container_port": ${{ toJSON(vars.CONTAINER_PORT) }},
              "ssh_host": ${{ toJSON(secrets.SERVER_HOST) }},
              "ssh_user": ${{ toJSON(secrets.SERVER_USER) }},
              "ssh_key": ${{ toJSON(secrets.SERVER_SSH_KEY) }}
            }
```

See the [build inputs](.github/actions/build/build-and-push/README.md) and [SSH deployment guide](.github/actions/app/ssh-container-deploy/README.md) for custom registries, runtime environment files, and host setup.

## Deploying a monorepo

Give each app its own image name and set `build_context` to its directory. For an app that needs shared files, use the repository root as the context and point `dockerfile` at the app’s build file. Each deploy job can bind to a GitHub Environment such as `storefront-staging` to load that app’s domain, variables, and secrets.

For a workflow that can deploy one app or all eligible apps, use `select-deploy-targets` to produce the GitHub Actions matrix. Each matrix job runs the same build and deploy steps with its own settings. [Complete monorepo workflow](.github/actions/build/build-and-push/README.md#complete-monorepo-workflow)

## Running releases

The default deployment replaces the running container. Use blue-green deployment when you want Uncover to start a candidate, check its health and readiness, and switch Traefik traffic after it is ready. Managed release snapshots let you restore a previous successful deployment. They preserve the image and launch configuration. Application data in external volumes and databases follows its own backup and restore process. [Deployment strategies and rollback](.github/actions/app/ssh-container-deploy/README.md)

For versioned releases, `release-checkpoint` verifies the version to deploy. Use `publish-release` to record the digest built from a draft release’s target commit and publish that draft. After deployment, `smoke-check` can verify the public HTTPS endpoint from the runner. [Release checkpoint](.github/actions/app/release-checkpoint/README.md) · [Release images](.github/actions/build/build-and-push/README.md) · [HTTPS smoke checks](.github/actions/app/smoke-check/README.md)

## Local quickstart with UActions

Use the `uactions` CLI to build a project from a Git repository, run it in Podman, and open it at a local domain through Traefik.

### Install and initialize

On macOS or Linux, install Node.js 18+ and Podman, then install the CLI from npm. On macOS, Homebrew also provides the CLI through `brew install uncver/actions/uactions`. Make sure Podman is running before initializing.

```bash
npm install -g @uncver/actions
uactions init --domain sirdavis99.pc
```

### Create and deploy an app

Replace the sample URL with a Git repository that contains a `Dockerfile`. Set the port to the one your app listens on inside the container.

```bash
uactions create tea --source https://github.com/example/tea.git --domain tea --port 8080
uactions deploy tea
```

With the example settings, open `http://tea.sirdavis99.pc` after deployment. UActions clones the source, builds the image with Podman, and configures local routing.

### Configure the local app

`uactions create` writes `~/uactions/tea/artifact.json`. Edit that file to choose a Git ref, set the local subdomain, or point the build at a different Dockerfile in the source checkout.

```json
{
  "version": "1.0.0",
  "name": "tea",
  "source": {
    "url": "https://github.com/example/tea.git",
    "ref": "main"
  },
  "domain": {
    "subdomain": "tea",
    "public": false
  },
  "container": {
    "port": 8080,
    "dockerfile": "./Dockerfile"
  }
}
```

Run `uactions watch` to deploy when artifact files are added or changed. Use `uactions list` to see your artifacts and `uactions status` to check the local setup.

## License

[MIT](LICENSE)
