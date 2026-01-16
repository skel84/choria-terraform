#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${ROOT}/generated/credentials"
CHORIA_IMAGE="${CHORIA_IMAGE:-registry.choria.io/choria-nightly/choria:nightly}"
FORCE=0

if [[ "${1:-}" == "--force" ]]; then
  FORCE=1
fi

if [[ -f "${OUT}/issuer/issuer.seed" && ${FORCE} -ne 1 ]]; then
  echo "Credentials already exist in ${OUT}. Use --force to regenerate."
  exit 0
fi

ENGINE=""
if command -v podman >/dev/null 2>&1; then
  ENGINE="podman"
elif command -v docker >/dev/null 2>&1; then
  ENGINE="docker"
else
  echo "Neither podman nor docker found in PATH." >&2
  exit 1
fi

rm -rf "${OUT}"
mkdir -p "${OUT}"

"${ENGINE}" run --rm -u 0:0 \
  -v "${OUT}:/work/credentials" \
  --entrypoint /bin/sh \
  "${CHORIA_IMAGE}" -c '
set -e
CREDS=/work/credentials
mkdir -p "$CREDS"/{issuer,aaasvc,server,broker,provisioner,client}

choria jwt keys "$CREDS/issuer/issuer.seed" "$CREDS/issuer/issuer.public"

choria jwt keys "$CREDS/aaasvc/chain-signer.seed" "$CREDS/aaasvc/chain-signer.public"
choria jwt client "$CREDS/aaasvc/chain-signer.jwt" aaa_chain_delegator "$CREDS/issuer/issuer.seed" \
  --public-key "$(cat "$CREDS/aaasvc/chain-signer.public")" \
  --issuer --no-fleet-management --validity 365d

choria jwt keys "$CREDS/aaasvc/request-signer.seed" "$CREDS/aaasvc/request-signer.public"
choria jwt client "$CREDS/aaasvc/request-signer.jwt" aaa_request_signer "$CREDS/issuer/issuer.seed" \
  --public-key "$(cat "$CREDS/aaasvc/request-signer.public")" \
  --no-fleet-management --auth-delegation --validity 365d

choria jwt keys "$CREDS/aaasvc/signer-service.seed" "$CREDS/aaasvc/signer-service.public"
choria jwt server "$CREDS/aaasvc/signer-service.jwt" aaa.choria.local "$(cat "$CREDS/aaasvc/signer-service.public")" \
  "$CREDS/issuer/issuer.seed" --org choria --collectives choria --service

openssl genrsa -out "$CREDS/aaasvc/private.key" 2048
openssl req -new -x509 -sha256 -key "$CREDS/aaasvc/private.key" -out "$CREDS/aaasvc/public.crt" \
  -days 365 -subj "/O=Choria.io/CN=aaa.choria.local" -addext "subjectAltName = DNS:aaa.choria.local"

choria jwt keys "$CREDS/broker/broker.seed" "$CREDS/broker/broker.public"
choria jwt server "$CREDS/broker/broker.jwt" broker.choria.local "$(cat "$CREDS/broker/broker.public")" \
  "$CREDS/issuer/issuer.seed" --org choria --collectives choria --subjects "choria.node_metadata.>"

openssl genrsa -out "$CREDS/broker/private.key" 2048
openssl req -new -x509 -sha256 -key "$CREDS/broker/private.key" -out "$CREDS/broker/public.crt" \
  -days 365 -subj "/O=Choria.io/CN=broker.choria.local" -addext "subjectAltName = DNS:broker.choria.local"

choria jwt prov "$CREDS/server/provisioning.jwt" "$CREDS/issuer/issuer.seed" \
  --token s3cret --urls nats://broker.choria.local:4222 --default --protocol-v2 --insecure --update --validity 365d

choria jwt keys "$CREDS/client/plugin-signer.seed" "$CREDS/client/plugin-signer.public"

choria jwt keys "$CREDS/provisioner/signer.seed" "$CREDS/provisioner/signer.public"
choria jwt client "$CREDS/provisioner/signer.jwt" provisioner_signer "$CREDS/issuer/issuer.seed" \
  --public-key "$(cat "$CREDS/provisioner/signer.public")" --server-provisioner --validity 365d --issuer

chmod 600 "$CREDS"/issuer/issuer.seed
chmod 600 "$CREDS"/aaasvc/*.seed "$CREDS"/aaasvc/*.jwt "$CREDS"/aaasvc/private.key
chmod 600 "$CREDS"/broker/*.seed "$CREDS"/broker/*.jwt "$CREDS"/broker/private.key
chmod 600 "$CREDS"/provisioner/*.seed "$CREDS"/provisioner/*.jwt
chmod 600 "$CREDS"/client/plugin-signer.seed
chmod 600 "$CREDS"/server/provisioning.jwt
'

echo "Credentials generated in ${OUT}"
