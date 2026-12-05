# home-prod

Bare-metal, GitOps-managed Home Production. Talos Linux nodes are provisioned
declaratively and everything above the OS is reconciled by Flux.

## Clusters and storage

- **compute-cluster** — the Kubernetes cluster
- **storage** (TrueNAS) — bulk data, served over SMB

## Tooling

GitHub Actions, Kubernetes, Flux, and Terraform.

## Repository layout

```text
.
├── .mise.toml                  # tool versions, env, shell aliases
├── .justfile                   # root task entrypoint
├── .github/workflows/          # CI: build + sign OCI artifact
├── compute-cluster/
│   ├── talos/                  # Talos machine configs (topf)
│   └── kubernetes/
│       ├── apps/               # workloads, one directory per app
│       ├── ks/                 # Flux entrypoints, one per namespace
│       ├── bootstrap-secrets/  # bootstrap Secret templates
│       └── components/         # reusable kustomize components
└── docs/                       # design documents
```

## Secrets

`pass` is for bootstrap and break-glass secrets;
OpenBao is the runtime secret store, and External Secrets Operator syncs values
into Kubernetes.

The bootstrap values kept in `pass` are: Talos secrets, the OpenBao seal key
and break-glass admin, the OpenBao database S3 credentials, and the LINSTOR
master passphrase. The kubernetes bootstrap Secrets live in `bootstrap-secrets/`.
They are applied directly by `just compute-cluster kubernetes bootstrap-secrets`.

Required `pass` entries are declared in the `fnox.toml` files
(`compute-cluster/talos/`, `compute-cluster/kubernetes/`).

Before the first bootstrap, create the OpenBao bootstrap entries:

```sh
openssl rand -base64 32 | tr -d '\n' |
  pass insert -m home-prod/compute-cluster/kubernetes/openbao-system/OPENBAO_SEAL_KEY
openssl rand -base64 24 | tr -d '\n' |
  pass insert -m home-prod/compute-cluster/kubernetes/openbao-system/OPENBAO_ADMIN_PASSWORD
```

Also create the LINSTOR master passphrase:

```sh
openssl rand -base64 48 | tr -d '\n' |
  pass insert -m home-prod/compute-cluster/kubernetes/piraeus-system/LINSTOR_MASTER_PASSPHRASE
```

### Manual OpenBao inputs

On a fresh cluster, enter the Cloudflare and Mikrotik secrets to bring up external access:

```sh
kubectl -n openbao-system port-forward svc/openbao-active 8200:8200
```

Open `https://127.0.0.1:8200/ui/` and log in as `break-glass`, then create:

- `kv/network-system/cloudflare-api-token` with key `api-token`
- `kv/network-system/mikrotik-credentials` with `MIKROTIK_USERNAME` and
  `MIKROTIK_PASSWORD`

## Bootstrap

```sh
mise install
just bootstrap
```

The bootstrap waits for the K8S API → CRDs → namespaces → bootstrap secrets →
Cilium → Flux → reconciliation. After that, Flux manages the cluster.

Individual phases:

```sh
just compute-cluster talos        # apply Talos configs, kubeconfig, talosconfig
just compute-cluster kubernetes   # CRDs → namespaces → bootstrap-secrets → CNI → Flux
```

## GitOps / CI

On every push to `main`, CI pushes the repo as a signed OCI artifact.
The cluster's `FluxInstance` pulls `oci://ghcr.io/theobassaw/home-prod:latest`
and reconciles each namespace.

## Documentation

- [Compute cluster design](docs/design.md)

## Acknowledgements

Inspired by:

- https://github.com/khuedoan/homelab
- https://github.com/BeryJu/infrastructure
- https://github.com/onedr0p/home-ops
