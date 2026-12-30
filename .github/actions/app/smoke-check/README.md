# Public HTTPS smoke check

Use `subaction: smoke-check` as a separate workflow step after a successful
deployment. The action sends a GET from the runner, verifies the TLS
certificate, and compares the response with `expected_status`, which defaults
to `200`. A mismatch or a request failure fails the step. The request has a
15-second timeout and follows no redirects.

```yaml
- name: Check the deployed endpoint
  if: steps.rollout.outputs.superseded == 'false'
  uses: uncoverthefuture-org/actions@v1
  with:
    subaction: smoke-check
    url: https://api.example.com/status
    expected_status: '200'
    auth_header: ${{ secrets.SMOKE_AUTH_HEADER }}
```

This example assumes the Uncover deploy step has `id: rollout`. For another
deployment tool, use that tool’s success or skip condition.

Omit `auth_header` for a public endpoint. For a protected endpoint, store the
full header, such as `Authorization: Bearer <token>`, in a GitHub secret.
The action passes that header to curl through standard input. Configure the
endpoint and expected status as separate workflow inputs.

SSH deployments can also use the [built-in smoke check](../ssh-container-deploy/README.md#check-a-public-https-endpoint-after-rollout).
