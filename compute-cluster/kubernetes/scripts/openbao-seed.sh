#!/usr/bin/env bash
set -euo pipefail

BAO_ADDR="${BAO_ADDR:-https://127.0.0.1:8200}"
BAO_USER="${BAO_USER:-break-glass}"
FORCE="${OPENBAO_SEED_FORCE:-false}"

for required in \
  OPENBAO_ADMIN_PASSWORD \
  S3_ACCESS_KEY \
  S3_SECRET_KEY \
  CLOUDFLARE_TOKEN \
  MIKROTIK_USERNAME \
  MIKROTIK_PASSWORD \
  GF_SECURITY_ADMIN_USER \
  GF_SECURITY_ADMIN_PASSWORD \
  AUTHENTIK_BOOTSTRAP_EMAIL \
  AUTHENTIK_BOOTSTRAP_PASSWORD_HASH \
  AUTHENTIK_BOOTSTRAP_TOKEN \
  AUTHENTIK_SECRET_KEY \
  KOPIA_PASSWORD; do
  if [[ -z "${!required:-}" ]]; then
    echo "${required} is not set; run this through fnox" >&2
    exit 1
  fi
done

curl_bao() {
  curl -sk \
    -H "X-Vault-Token: ${token}" \
    -H "Content-Type: application/json" \
    "$@"
}

login_payload="$(jq -n --arg password "${OPENBAO_ADMIN_PASSWORD}" '{password: $password}')"
token="$(curl -sk \
  -H "Content-Type: application/json" \
  -X POST \
  -d "${login_payload}" \
  "${BAO_ADDR}/v1/auth/userpass/login/${BAO_USER}" \
  | jq -r '.auth.client_token // empty')"

if [[ -z "${token}" ]]; then
  echo "failed to log in to OpenBao as ${BAO_USER}" >&2
  exit 1
fi

secret_exists() {
  local path="$1"
  local status
  status="$(curl -sk -o /dev/null -w '%{http_code}' \
    -H "X-Vault-Token: ${token}" \
    "${BAO_ADDR}/v1/kv/data/${path}")"

  case "${status}" in
    200) return 0 ;;
    404) return 1 ;;
    *)
      echo "unexpected HTTP ${status} checking kv/${path}" >&2
      exit 1
      ;;
  esac
}

put_secret() {
  local path="$1"
  shift

  if [[ "${FORCE}" != "true" ]] && secret_exists "${path}"; then
    echo "skip  kv/${path}"
    return 0
  fi

  local data='{}'
  while [[ "$#" -gt 0 ]]; do
    data="$(jq -c --arg key "$1" --arg value "$2" '. + {($key): $value}' <<<"${data}")"
    shift 2
  done

  local payload
  payload="$(jq -n --argjson data "${data}" '{data: $data}')"

  curl_bao -X POST -d "${payload}" "${BAO_ADDR}/v1/kv/data/${path}" >/dev/null
  echo "write kv/${path}"
}

put_secret "shared/s3-credentials" \
  "AWS_ACCESS_KEY_ID" "${S3_ACCESS_KEY}" \
  "AWS_SECRET_ACCESS_KEY" "${S3_SECRET_KEY}"

put_secret "network-system/cloudflare-api-token" \
  "api-token" "${CLOUDFLARE_TOKEN}"

put_secret "network-system/mikrotik-credentials" \
  "MIKROTIK_USERNAME" "${MIKROTIK_USERNAME}" \
  "MIKROTIK_PASSWORD" "${MIKROTIK_PASSWORD}"

put_secret "observability-system/grafana-admin" \
  "GF_SECURITY_ADMIN_USER" "${GF_SECURITY_ADMIN_USER}" \
  "GF_SECURITY_ADMIN_PASSWORD" "${GF_SECURITY_ADMIN_PASSWORD}"

put_secret "security-system/authentik" \
  "AUTHENTIK_BOOTSTRAP_EMAIL" "${AUTHENTIK_BOOTSTRAP_EMAIL}" \
  "AUTHENTIK_BOOTSTRAP_PASSWORD_HASH" "${AUTHENTIK_BOOTSTRAP_PASSWORD_HASH}" \
  "AUTHENTIK_BOOTSTRAP_TOKEN" "${AUTHENTIK_BOOTSTRAP_TOKEN}" \
  "AUTHENTIK_SECRET_KEY" "${AUTHENTIK_SECRET_KEY}"

put_secret "storage-system/kopia" \
  "KOPIA_PASSWORD" "${KOPIA_PASSWORD}"
