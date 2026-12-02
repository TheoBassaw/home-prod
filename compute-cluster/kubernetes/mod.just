set quiet := true
set shell := ['bash', '-euo', 'pipefail', '-c']

[private]
default: wait crds namespaces secrets cni flux reconciliation openbao-seed

# Wait until api server is available
[private]
wait:
  until kubectl wait node --all --for=condition=Ready=False --timeout=10s 2>/dev/null \
    || kubectl wait node --all --for=condition=Ready=True --timeout=10s 2>/dev/null; do \
      echo "API server not yet reachable, retrying in 5 seconds..."; \
      sleep 5; \
  done

# Apply CRDS
crds:
  flate build hr --path apps --only-crds \
    | kubectl apply --server-side --field-manager kubectl --force-conflicts -f -

# Apply Namespaces
namespaces:
  find ./apps -name "namespace.yaml" | while read -r f; do \
    kubectl apply --server-side --field-manager kubectl --force-conflicts -f "$f"; \
  done

# Apply Secrets
secrets:
  find ./secrets -type f | while read -r f; do \
    fnox exec -- envsubst < "$f" | kubectl apply --server-side --field-manager kubectl --force-conflicts -f - ; \
  done

# Apply Cilium
cni:
  flate build hr cilium --path apps --skip-secrets=false \
    | kubectl apply --server-side --field-manager kubectl --force-conflicts -f -

  until kubectl apply -f apps/kube-system/cilium/app/cilium-bgp.yaml; do sleep 1; done

# Apply Flux Operator
flux:
  flate build hr flux-operator --path apps --skip-secrets=false -n flux-system \
    | kubectl apply --server-side --field-manager kubectl --force-conflicts -f -

# Start reconciliation
reconciliation:
  kubectl apply --server-side --field-manager kubectl --force-conflicts -f apps/flux-system/flux-operator/app/fluxinstance.yaml

# Seed OpenBao from pass. Safe to re-run: existing KV paths are skipped.
openbao-seed:
  #!/usr/bin/env bash
  set -euo pipefail
  kubectl -n openbao-system wait --for=condition=Ready pod -l app.kubernetes.io/name=openbao --timeout=5m
  pf_log="$(mktemp)"
  kubectl -n openbao-system port-forward svc/openbao-active 8200:8200 >"$pf_log" 2>&1 &
  pf_pid=$!
  trap 'kill "$pf_pid" 2>/dev/null || true; rm -f "$pf_log"' EXIT

  ready=false
  for _ in $(seq 1 30); do
    if curl -skf https://127.0.0.1:8200/v1/sys/health >/dev/null 2>&1; then
      ready=true
      break
    fi
    sleep 1
  done
  if [[ "$ready" != "true" ]]; then
    echo "OpenBao is not ready; port-forward log:" >&2
    cat "$pf_log" >&2
    exit 1
  fi

  fnox exec -- bash ./scripts/openbao-seed.sh
