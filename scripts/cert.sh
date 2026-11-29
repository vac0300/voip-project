#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
IP=${1:?Použitie: bash scripts/cert.sh IP_SERVERA}
python3 - "$IP" <<'PY'
import ipaddress,sys
ipaddress.IPv6Address(sys.argv[1])
PY
umask 077
mkdir -p .local/tls
cd .local/tls
if [[ ! -s ca.key || ! -s ca.crt ]]; then
  openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 365 \
    -keyout ca.key -out ca.crt -subj '/CN=VoIP laboratory local CA' \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
    -addext 'keyUsage=critical,keyCertSign,cRLSign'
fi
openssl req -new -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=$IP"
printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=IP:%s,IP:::1,DNS:localhost\n' "$IP" > server.ext
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -out server.crt -days 90 -sha256 -extfile server.ext
openssl verify -CAfile ca.crt -verify_ip "$IP" server.crt
printf '%s\n' "$IP" > server-ip
chmod 644 ca.crt server.crt
printf '\nVerejný CA certifikát pre klientov: %s/ca.crt\n' "$PWD"
