#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST=""

usage() {
  cat <<USAGE
Usage: $0 [--host <public-ip>]

Defaults to the OpenTofu output mgmt_public_ipv4 if --host is not set.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host)
      HOST="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ -z "${HOST}" ]]; then
  if command -v tofu >/dev/null 2>&1; then
    if command -v python >/dev/null 2>&1; then
      HOST=$(tofu -chdir="${ROOT}" output -json 2>/dev/null | \
        python -c 'import json,sys; data=json.load(sys.stdin); print(data["mgmt_public_ipv4"]["value"])' 2>/dev/null || true)
    elif command -v python3 >/dev/null 2>&1; then
      HOST=$(tofu -chdir="${ROOT}" output -json 2>/dev/null | \
        python3 -c 'import json,sys; data=json.load(sys.stdin); print(data["mgmt_public_ipv4"]["value"])' 2>/dev/null || true)
    fi
  fi
fi

if [[ -z "${HOST}" ]]; then
  echo "Could not determine mgmt_public_ipv4. Use --host <public-ip>." >&2
  exit 1
fi

SSH_KEY="${SSH_KEY:-${ROOT}/generated/ssh/id_ed25519}"
if [[ ! -f "${SSH_KEY}" ]]; then
  echo "SSH key not found at ${SSH_KEY}." >&2
  exit 1
fi

make -C "${ROOT}/tools" linux-amd64

scp -i "${SSH_KEY}" "${ROOT}/tools/choria-login-helper-linux-amd64" \
  root@"${HOST}":/usr/local/bin/choria-login-helper

ssh -i "${SSH_KEY}" root@"${HOST}" 'cat > /usr/local/bin/choria-mgmt-login.sh <<"EOS"
#!/usr/bin/env bash
set -euo pipefail

CHORIA_IMAGE="${CHORIA_IMAGE:-registry.choria.io/choria-nightly/choria:nightly}"
CHORIA_USER="${CHORIA_USER:-admin}"
CHORIA_PASS="${CHORIA_PASS:-secret}"
CHORIA_AAA_URL="${CHORIA_AAA_URL:-https://aaa.choria.local:8080/choria/v1/login}"
CONFIG_DIR="/root/.config/choria"

mkdir -p "${CONFIG_DIR}"

if [[ ! -f "${CONFIG_DIR}/client.key" ]]; then
  podman run --rm --user 0:0 -v "${CONFIG_DIR}:/work" "${CHORIA_IMAGE}" jwt keys /work/client.key
fi

/usr/local/bin/choria-login-helper \
  -seed "${CONFIG_DIR}/client.key" \
  -token "${CONFIG_DIR}/client.jwt" \
  -user "${CHORIA_USER}" \
  -pass "${CHORIA_PASS}" \
  -url "${CHORIA_AAA_URL}" \
  -insecure

HOST_CONFIG_DIR="/home/choria/.config/choria"
install -d -m 0700 "${HOST_CONFIG_DIR}"
cp "${CONFIG_DIR}/client.jwt" "${HOST_CONFIG_DIR}/client.jwt"
cp "${CONFIG_DIR}/client.key" "${HOST_CONFIG_DIR}/client.key"
chmod 600 "${HOST_CONFIG_DIR}/client.jwt" "${HOST_CONFIG_DIR}/client.key"

cat > "${CONFIG_DIR}/client.conf" <<"CONF"
loglevel = warn
plugin.choria.discovery.broadcast.windowed_timeout = true
plugin.choria.middleware_hosts = broker.choria.local:4222
plugin.choria.security.request_signer.service = true
plugin.choria.use_srv = false
plugin.choria.network.system.user = system
plugin.choria.network.system.password = system

plugin.security.provider = choria
plugin.security.choria.token_file = /home/choria/.config/choria/client.jwt
plugin.security.choria.seed_file = /home/choria/.config/choria/client.key

plugin.choria.services.registry.cache = /home/choria/.config/choria/registry
CONF

podman run --rm --user 0:0 -e USER=choria \
  -v "${CONFIG_DIR}:/home/choria/.config/choria" \
  -v /etc/hosts:/etc/hosts:ro \
  "${CHORIA_IMAGE}" ping --config /home/choria/.config/choria/client.conf
EOS

chmod +x /usr/local/bin/choria-login-helper /usr/local/bin/choria-mgmt-login.sh
/usr/local/bin/choria-mgmt-login.sh'
