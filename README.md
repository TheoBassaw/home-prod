# home-prod

Bare-metal, GitOps-managed Home Production. Talos Linux nodes are provisioned
declaratively and everything above the OS is reconciled by Flux.

## Clusters and storage

- **compute-cluster** — the Kubernetes cluster (workload and infrastructure
  apps), and host of critical-data storage (Piraeus RWX/RWO volumes).
- **storage** (TrueNAS) — bulk data, served over SMB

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
│       ├── bootstrap-secrets/ # bootstrap Secret templates (pass → OpenBao)
│       └── components/     # reusable kustomize components
└── docs/                   # design documents
```

## Secrets

Secrets never live in git. `pass` is the bootstrap and break-glass source;
OpenBao is the runtime secret store, and External Secrets Operator syncs values
into Kubernetes.

The bootstrap/bridge values kept in `pass` are: Talos secrets, the OpenBao seal
key and break-glass admin, the OpenBao database S3 credentials, Cloudflare,
Mikrotik, and the LINSTOR master passphrase. The bootstrap Secrets live in
`bootstrap-secrets/`.

Cloudflare, Mikrotik, the LINSTOR master passphrase, and the OpenBao database S3
credentials are applied directly as bootstrap Secrets from `pass` by
`just compute-cluster kubernetes bootstrap-secrets`. Cloudflare and Mikrotik are
consumed directly by cert-manager and external-dns; PushSecrets mirror
Cloudflare, Mikrotik, and S3 into OpenBao. OpenBao is authoritative for the
remaining workload secrets; its PostgreSQL database is backed up by
CloudNative-PG/Barman. The Kopia password remains in `pass` as an out-of-band
break-glass copy even though OpenBao is the runtime source.

The LINSTOR passphrase is intentionally not mirrored into OpenBao: Piraeus needs
it before OpenBao is available during a rebuild.

Required `pass` entries are declared in the per-scope `fnox.toml` files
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

The existing `S3_ACCESS_KEY` and `S3_SECRET_KEY` entries are reused for the
OpenBao database's own Backblaze backups. The bootstrap Secrets are the source;
PushSecrets mirror the bridge values into OpenBao, which remains authoritative
for the rest of the workload secrets.

## Bootstrap

```sh
mise install
just bootstrap        # == just compute-cluster
```

The bootstrap waits for the K8S API → CRDs → namespaces → bootstrap secrets →
Cilium → Flux → reconciliation. After that, Flux manages the cluster and
PushSecrets mirror the bridge Secrets into OpenBao.

Individual phases:

```sh
just compute-cluster talos        # apply Talos configs, kubeconfig, talosconfig
just compute-cluster kubernetes   # CRDs → namespaces → bootstrap-secrets → CNI → Flux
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
