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

The bootstrap values kept in `pass` are: Talos secrets, the OpenBao seal key
and break-glass admin, the OpenBao database S3 credentials, and the LINSTOR
master passphrase. The bootstrap Secrets live in `bootstrap-secrets/`.

The LINSTOR master passphrase and the OpenBao database S3 credentials are
applied directly as bootstrap Secrets from `pass` by
`just compute-cluster kubernetes bootstrap-secrets`. S3 is also mirrored into
OpenBao by a PushSecret. The LINSTOR passphrase is intentionally not mirrored:
Piraeus needs it before OpenBao is available during a rebuild.

Cloudflare and Mikrotik are **OpenBao-only**. They are not in `pass` and have
no bootstrap Secret. Enter them manually through OpenBao’s port-forward on a
fresh cluster; see below. Once Cloudflare is in OpenBao, ESO syncs it to
cert-manager, the wildcard certificate is issued, and the public OpenBao UI
becomes reachable. Use the public UI for later rotations. OpenBao is
authoritative for all remaining workload secrets; its PostgreSQL database is
backed up by CloudNative-PG/Barman. The Kopia password remains in `pass` as an
out-of-band break-glass copy.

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
OpenBao database's own Backblaze backups and are mirrored into OpenBao by the
S3 PushSecret.

### Manual OpenBao inputs

On a fresh cluster, enter Cloudflare and Mikrotik before the public UI exists:

```sh
kubectl -n openbao-system port-forward svc/openbao-active 8200:8200
```

Open `https://127.0.0.1:8200/ui/` and log in as `break-glass`, then create:

- `kv/network-system/cloudflare-api-token` with key `api-token`
- `kv/network-system/mikrotik-credentials` with `MIKROTIK_USERNAME` and
  `MIKROTIK_PASSWORD`

Enter Cloudflare first. Once ESO syncs it to cert-manager, the wildcard
certificate is issued and `bao.paradisenetworkz.com` becomes publicly
reachable. After that, use the public UI for rotations.

The OpenBao PostgreSQL backup includes these values, so a restore avoids the
manual step. If OpenBao is lost without a usable backup, they must be re-entered
manually.

## Bootstrap

```sh
mise install
just bootstrap        # == just compute-cluster
```

The bootstrap waits for the K8S API → CRDs → namespaces → bootstrap secrets →
Cilium → Flux → reconciliation. After that, Flux manages the cluster and the
S3 PushSecret mirrors its bootstrap Secret into OpenBao.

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
