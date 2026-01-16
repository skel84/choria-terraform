#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! command -v tofu >/dev/null 2>&1; then
  echo "tofu is required on PATH" >&2
  exit 1
fi

PYTHON_BIN=""
if command -v python >/dev/null 2>&1; then
  PYTHON_BIN="python"
elif command -v python3 >/dev/null 2>&1; then
  PYTHON_BIN="python3"
else
  echo "python or python3 is required on PATH" >&2
  exit 1
fi

OUTPUT_JSON="$(tofu -chdir="${ROOT}" output -json)"
MGMT_HOST="$(echo "${OUTPUT_JSON}" | "${PYTHON_BIN}" -c 'import json,sys; data=json.load(sys.stdin); print(data["mgmt_public_ipv4"]["value"])')"
SERVERS="$("${PYTHON_BIN}" -c 'import json,sys; data=json.load(sys.stdin); print(" ".join(data["server_public_ipv4"]["value"].values()))' <<<"${OUTPUT_JSON}")"

if [[ -z "${MGMT_HOST}" || -z "${SERVERS}" ]]; then
  echo "Failed to determine mgmt/servers from tofu output" >&2
  exit 1
fi

SSH_KEY="${SSH_KEY:-${ROOT}/generated/ssh/id_ed25519}"
if [[ ! -f "${SSH_KEY}" ]]; then
  echo "SSH key not found at ${SSH_KEY}" >&2
  exit 1
fi

TAG_DEFAULT="${HOIST_TAG:-1.28}"
WAIT_SECONDS="${WAIT_SECONDS:-90}"

echo "Building CCM..."
GOOS=linux GOARCH=amd64 go build -C "${ROOT}/../ccm" -o /tmp/ccm ./cmd

echo "Building choria CLI..."
GOOS=linux GOARCH=amd64 go build -C "${ROOT}/../go-choria" -o /tmp/choria .

echo "Deploying choria CLI to mgmt..."
scp -i "${SSH_KEY}" /tmp/choria root@"${MGMT_HOST}":/usr/local/bin/choria

echo "Deploying CCM to managed servers..."
for host in ${SERVERS}; do
  ssh -i "${SSH_KEY}" root@"${host}" 'systemctl stop ccm-agent.service || true'
  scp -i "${SSH_KEY}" /tmp/ccm root@"${host}":/usr/local/bin/ccm
  ssh -i "${SSH_KEY}" root@"${host}" 'cp /usr/local/bin/ccm /usr/bin/ccm'
done

echo "Building manifest bundle..."
tar -C "${ROOT}/../ccm-hoist" -czf /tmp/ccm-hoist.tgz manifest.yaml resources.jet templates

echo "Refreshing mgmt login..."
"${ROOT}/scripts/mgmt-login.sh" --host "${MGMT_HOST}"

echo "Uploading bundle + data to broker object store..."
scp -i "${SSH_KEY}" /tmp/ccm-hoist.tgz root@"${MGMT_HOST}":/root/ccm-hoist.tgz
cat > /tmp/hoist-data.yaml <<EOF
data:
  hoist:
    containers:
      nginx:
        image_tag: "${TAG_DEFAULT}"
EOF
scp -i "${SSH_KEY}" /tmp/hoist-data.yaml root@"${MGMT_HOST}":/root/hoist-data.yaml

ssh -i "${SSH_KEY}" root@"${MGMT_HOST}" 'set -euo pipefail
CHORIA_CONFIG="/root/.config/choria/client.conf"
choria broker object add CCM_MANIFESTS --replicas 1 --choria-config "${CHORIA_CONFIG}" || true
choria broker object add CCM_DATA --replicas 1 --choria-config "${CHORIA_CONFIG}" || true
choria broker object put CCM_MANIFESTS /root/ccm-hoist.tgz --name ccm-hoist.tgz --force --choria-config "${CHORIA_CONFIG}"
choria broker object put CCM_DATA /root/hoist-data.yaml --name hoist-data.yaml --force --choria-config "${CHORIA_CONFIG}"
'

echo "Fetching client credentials + broker CA..."
TMPDIR="$(mktemp -d)"
trap 'rm -rf "${TMPDIR}"' EXIT
scp -i "${SSH_KEY}" root@"${MGMT_HOST}":/root/.config/choria/client.jwt "${TMPDIR}/client.jwt"
scp -i "${SSH_KEY}" root@"${MGMT_HOST}":/root/.config/choria/client.key "${TMPDIR}/client.key"
scp -i "${SSH_KEY}" root@"${MGMT_HOST}":/etc/choria/credentials/broker/public.crt "${TMPDIR}/broker-public.crt"

cat > "${TMPDIR}/config.yaml" <<EOF
interval: 1m
health_check_interval: 30s
manifests:
  - obj://CCM_MANIFESTS/ccm-hoist.tgz
log_level: info
nats_servers: "tls://broker.choria.local:4222"
choria_token_file: /etc/choria/ccm/client.jwt
choria_seed_file: /etc/choria/ccm/client.key
nats_tls_ca: /etc/choria/ccm/broker-public.crt
cache_dir: /etc/choria/ccm/source
monitor_port: 0

external_data_url: obj://CCM_DATA/hoist-data.yaml
EOF

echo "Configuring CCM agents..."
for host in ${SERVERS}; do
  ssh -i "${SSH_KEY}" root@"${host}" 'install -d -m 0700 /etc/choria/ccm'
  scp -i "${SSH_KEY}" "${TMPDIR}/client.jwt" root@"${host}":/etc/choria/ccm/client.jwt
  scp -i "${SSH_KEY}" "${TMPDIR}/client.key" root@"${host}":/etc/choria/ccm/client.key
  scp -i "${SSH_KEY}" "${TMPDIR}/broker-public.crt" root@"${host}":/etc/choria/ccm/broker-public.crt
  scp -i "${SSH_KEY}" "${TMPDIR}/config.yaml" root@"${host}":/etc/choria/ccm/config.yaml
  ssh -i "${SSH_KEY}" root@"${host}" 'chmod 600 /etc/choria/ccm/client.jwt /etc/choria/ccm/client.key /etc/choria/ccm/broker-public.crt'
  ssh -i "${SSH_KEY}" root@"${host}" 'systemctl daemon-reload; systemctl enable --now ccm-agent.service'
done

echo "Waiting ${WAIT_SECONDS}s for scheduled apply..."
sleep "${WAIT_SECONDS}"

echo "Checking hoist env tags:"
for host in ${SERVERS}; do
  echo "--- ${host}"
  ssh -i "${SSH_KEY}" root@"${host}" 'grep -n "TAG_DEFAULT" /etc/choria/machine/hoist_nginx/env.sh || true'
done
