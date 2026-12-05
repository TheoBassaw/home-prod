# home-prod — Design Document

## Overview
Git-driven, GitOps-managed bare-metal Kubernetes homelab. Talos Linux hosts are
provisioned declaratively; everything above the OS is reconciled by Flux.

## Repo layout
```
.                          root just/mise/fnox
└── compute-cluster/       the Kubernetes cluster
    ├── talos/             Talos machine configs (topf)
    └── kubernetes/        apps, components, bootstrap-secrets
```
Root `.justfile` at the moment delegates to `compute-cluster/mod.just`.

## Toolchain (`.mise.toml`)
- **topf**: declarative Talos config generator + bootstrap
- **just**: task runner (`just bootstrap` = full install)
- **fnox**: secret injection backed by `pass`
- **flate**: renders HelmReleases from OCIRepositories
- **kubectl, talosctl, yq, vals, uv, sofka**

## Provisioning — Talos (`compute-cluster/talos/`)
- `topf.yaml`: 3 control-plane nodes with SecureBoot enabled
- `schematic.yaml`: system extensions `drbd`, `i915`, `xe`, `intel-ucode`
- `secrets.yaml`: cluster CA / etcd / k8s certs and bootstrap tokens pulled from `pass`
- `installation.yaml`: configs shared across nodes
- Dual-stack throughout

## GitOps — Flux (`compute-cluster/kubernetes/`)
Directory roles:
- `apps/` — workloads, one directory per app
- `bootstrap-secrets/` — bootstrap Secret templates
- `components/` — reusable kustomize components

Flux: `apps/flux-system/flux-operator/fluxinstance.yaml` syncs from
`oci://ghcr.io/theobassaw/home-prod:latest` and points to
`./compute-cluster/kubernetes/apps`.

App pattern: each app directory contains `kustomization.yaml` +
`ocirepository.yaml` (chart source, pinned tag) + `helmrelease.yaml`
(`chartRef`).

## Bootstrap flow (`compute-cluster/kubernetes/mod.just`)
`wait` (API up) → `crds` (`flate build hr --only-crds`) → `namespaces` →
`bootstrap-secrets` (`fnox exec -- envsubst | kubectl apply`) → `cni`
(Cilium + BGP) → `flux` (Flux Operator) → `reconciliation` (apply the
FluxInstance).

## Platform components by namespace
- **kube-system**: Cilium, descheduler, intel-gpu-resource-driver,
  metrics-server, reloader, snapshot-controller, spegel.
- **network-system**: cert-manager, Envoy Gateway, external-dns.
- **storage-system**: CloudNative-PG and `kopiur` for PVC backups.
- **piraeus-system**: Piraeus with StorageClasses `piraeus-local`
  (1 replica) and `piraeus-replicated` (2 replicas).
- **security-system**: Authentik, External Secrets Operator, Tuppr (Talos upgrades).
- **openbao-system**: OpenBao for secrets store
- **observability-system**: VictoriaMetrics k8s stack, Grafana Operator
- **flux-system**: Flux Operator + Tofu controller.

## Storage design
- Piraeus volumes are encrypted at rest with LINSTOR's LUKS layer.
- TrueNAS provides bulk storage via SMB.
- Backups: CloudNative-PG/barman and `kopiur` write to Backblaze B2.

## Networking design
- Talos advertises pod CIDRs and LB VIPs from Cilium BGP via it's own native bgp
- L2 VIP for the control plane
- North-south traffic enters via Envoy Gateway; DNS via external-dns; TLS issued
  by cert-manager.

## Secrets design
`pass` is for bootstrap and break-glass secrets;
OpenBao is the runtime secret store, and External Secrets Operator syncs values
into Kubernetes.

The bootstrap values kept in `pass` are: Talos secrets, the OpenBao seal key
and break-glass admin, the OpenBao database S3 credentials, and the LINSTOR
master passphrase. The kubernetes bootstrap Secrets live in `bootstrap-secrets/`.
They are applied directly by `just compute-cluster kubernetes bootstrap-secrets`.

External Secrets Operator reads from OpenBao and creates Kubernetes Secrets.

## CI/CD
Workflow triggered on `main`: build a signed OCI artifact → Flux pulls
tag `latest` → reconciles each namespace Kustomization
