# Overview

Bare-metal, GitOps-managed Home Production. Talos Linux nodes are provisioned
declaratively and everything above the OS is reconciled by Flux.

## Tooling

GitHub Actions, Kubernetes, Flux, and Terraform.

## Repository layout

```text
.
├── .mise.toml                  # tool versions, env, shell aliases & tasks
├── .github/workflows/          # CI: build + sign OCI artifact
├── talos/                      # Talos machine configs (topf)
├── kubernetes/
│       ├── apps/               # workloads, one directory per app
│       ├── components/         # reusable kustomize components
│       ├── fluxinstance.yaml   # Flux entry point
```

## Secrets

`pass` is for bootstrap and break-glass secrets;
OpenBao is the runtime secret store, and External Secrets Operator syncs values
into Kubernetes. Required `pass` entries are declared in the `.fnox.toml`.

Before the first bootstrap, create the OpenBao bootstrap entries:

```sh
openssl rand -base64 32 | tr -d '\n' |
  pass insert -m home-prod/OPENBAO_SEAL_KEY
openssl rand -base64 24 | tr -d '\n' |
  pass insert -m home-prod/OPENBAO_ADMIN_PASSWORD
```

On a first bootstrap OpenBao cluster, run this command before flux deploys OpenBao, so self-initialization doesn't fail:

```sh
fnox exec -- kubectl create secret generic openbao-admin-credentials -n openbao-system \
  --from-literal=OPENBAO_ADMIN_PASSWORD=${OPENBAO_ADMIN_PASSWORD} \
  --save-config --dry-run=client -o yaml | kubectl apply -f -
```

Add the environment variable to the helm chart as well:
```yaml
server:
  extraSecretEnvironmentVars:
    - envName: OPENBAO_ADMIN_PASSWORD
      secretName: openbao-admin-credentials
      secretKey: OPENBAO_ADMIN_PASSWORD
      optional: true
```

Running this command is not needed on subsequent cluster bootstraps.
Remove the environment variable at the end, to not cause
CreateContainerConfigError with future bootstraps.

## Bootstrap

```sh
mise install
mise cluster-bootstrap
```

The bootstrap waits for the K8S API → CRDs → namespaces → bootstrap secrets →
Cilium → Flux → reconciliation. After that, Flux manages the cluster.

## GitOps / CI

On every push to `main`, CI pushes the repo as a signed OCI artifact.
The cluster's `FluxInstance` pulls `oci://ghcr.io/theobassaw/home-prod:latest`
and reconciles each namespace.

## Acknowledgements

Inspired by:
- https://github.com/onedr0p/home-ops
