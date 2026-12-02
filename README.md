# home-prod

Bare-metal, GitOps-managed Home Production. Talos Linux nodes are provisioned
declaratively and everything above the OS is reconciled by Flux.

## Clusters and storage

- **compute-cluster** — the Kubernetes cluster (workload and infrastructure
  apps), and host of critical-data storage (Piraeus RWX/RWO volumes).
- **storage** (TrueNAS) — bulk data, served over S3 or NFS (S3 preferred).

## Tooling

GitHub Actions, Kubernetes, Flux, and Terraform.

## Repository layout

```text
.
├── .mise.toml              # tool versions, env, shell aliases
├── .justfile               # root task entrypoint
├── .github/workflows/      # CI: build + sign OCI artifact
├── compute-cluster/
│   ├── talos/              # Talos machine configs (topf)
│   └── kubernetes/
│       ├── apps/           # workloads, one directory per app
│       ├── ks/             # Flux entrypoints, one per namespace
│       ├── secrets/        # bootstrap Secret templates (pass → OpenBao)
│       └── components/     # reusable kustomize components
└── docs/                   # design documents
```

## Secrets

Secrets never live in git. `pass` is the bootstrap and break-glass source;
OpenBao is the runtime secret store, and External Secrets Operator syncs values
into Kubernetes. Only bootstrap values (Talos, OpenBao unseal/admin, OpenBao
database backup credentials, Cloudflare seed) are rendered with `envsubst`.
Workload secrets are seeded into OpenBao from `pass` by
`just compute-cluster kubernetes openbao-seed`.

Required `pass` entries are declared in the per-scope `fnox.toml` files
(`compute-cluster/talos/`, `compute-cluster/kubernetes/`).

Before the first bootstrap, create the OpenBao bootstrap entries:

```sh
openssl rand -base64 32 | tr -d '\n' |
  pass insert -m home-prod/compute-cluster/kubernetes/openbao-system/OPENBAO_SEAL_KEY
openssl rand -base64 24 | tr -d '\n' |
  pass insert -m home-prod/compute-cluster/kubernetes/openbao-system/OPENBAO_ADMIN_PASSWORD
```

The existing `S3_ACCESS_KEY` and `S3_SECRET_KEY` entries are reused for the
OpenBao database's own Backblaze backups. The rest of the workload secrets are
seeded into OpenBao from `pass`.

## Bootstrap

```sh
mise install
just bootstrap        # == just compute-cluster
```

The bootstrap waits for the K8S API → CRDs → namespaces → bootstrap secrets →
Cilium → Flux → reconciliation → OpenBao seed. After that, Flux manages the
cluster.

Individual phases:

```sh
just compute-cluster talos        # apply Talos configs, kubeconfig, talosconfig
just compute-cluster kubernetes   # CRDs → namespaces → secrets → CNI → Flux → seed
just compute-cluster kubernetes openbao-seed  # idempotent; skips existing KV paths
```

## GitOps / CI

On every push to `main`, CI pushes the repo as a signed OCI artifact
(`flux push artifact` + `cosign sign`, tagged `latest`). The cluster's
`FluxInstance` pulls `oci://ghcr.io/theobassaw/home-prod:latest` and reconciles
each namespace.

## Documentation

- [Compute cluster design](docs/design.md)

## Acknowledgements

Inspired by:

- https://github.com/khuedoan/homelab
- https://github.com/BeryJu/infrastructure
- https://github.com/onedr0p/home-ops
