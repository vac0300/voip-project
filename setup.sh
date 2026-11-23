#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
if [[ $EUID -eq 0 ]]; then SUDO=(); else SUDO=(sudo); fi
compose() {
  if "${SUDO[@]}" docker compose version >/dev/null 2>&1; then
    "${SUDO[@]}" docker compose "$@"
  else
    "${SUDO[@]}" docker-compose "$@"
  fi
}
case ${1:-help} in
  install)
    "${SUDO[@]}" apt-get update
    "${SUDO[@]}" apt-get install -y ca-certificates curl openssl python3 tcpdump git iproute2
    if ! command -v docker >/dev/null; then
      "${SUDO[@]}" apt-get install -y docker.io docker-compose
    elif ! "${SUDO[@]}" docker compose version >/dev/null 2>&1 && ! command -v docker-compose >/dev/null; then
      echo 'Je potrebné doinštalovať Docker Compose pre existujúcu inštaláciu Dockeru.'; exit 1
    fi
    "${SUDO[@]}" systemctl enable --now docker
    "${SUDO[@]}" docker load -i "peer-calls.tar.gz"
    "${SUDO[@]}" docker pull nginx:alpine
    echo 'Inštalácia dokončená. Ďalší krok: bash setup.sh start IPv6 ROZHRANIE'
    ;;
  start)
    if [[ $# == 3 ]]; then
      IP=$(python3 - "$2" <<'PY'
import ipaddress,sys
x=ipaddress.IPv6Address(sys.argv[1])
if x.is_link_local or x.is_loopback or x.is_unspecified or x.is_multicast or x.ipv4_mapped or '%' in str(x):
    raise SystemExit('Je potrebná priamo dosiahnuteľná ULA alebo globálna IPv6 adresa bez zóny.')
print(x.compressed)
PY
)
      IFACE=$3
      [[ $IFACE =~ ^[a-zA-Z0-9_.:-]+$ ]] || { echo 'Neplatné rozhranie.'; exit 2; }
      ip -j -6 addr show dev "$IFACE" | python3 -c 'import json,sys,ipaddress; a=json.load(sys.stdin); target=ipaddress.IPv6Address(sys.argv[1]); sys.exit(0 if any(ipaddress.IPv6Address(i["local"])==target and "tentative" not in i.get("flags",[]) and not i.get("tentative",False) for d in a for i in d.get("addr_info",[]) if i.get("family")=="inet6") else 1)' "$IP" || { echo "IPv6 $IP nie je pripravená na $IFACE. Kontrola: ip -br -6 addr."; exit 2; }
    elif [[ $# == 1 && -f .env ]]; then
      IP=$(sed -n 's/^SERVER_IPV6=//p' .env); IFACE=$(sed -n 's/^LAB_IFACE=//p' .env)
    else
      echo 'Použitie: bash setup.sh start <ipv6_addr> <interface>'; exit 2
    fi
    if [[ ! -s .local/tls/server.crt || ! -s .local/tls/server.key || ! -s .local/tls/ca.crt || $(cat .local/tls/server-ip 2>/dev/null || true) != "$IP" ]] || ! openssl x509 -checkend 86400 -noout -in .local/tls/server.crt >/dev/null 2>&1; then
      bash scripts/cert.sh "$IP"
    fi
    printf 'SERVER_IPV6=%s\nLAB_IFACE=%s\n' "$IP" "$IFACE" > .env
    mkdir -p .local
    cat > .local/nginx.conf <<NGINX
server {
    listen [$IP]:8080;
    server_name _;
    root /usr/share/nginx/html;
    index index.html;
    location / { try_files \$uri \$uri/ =404; }
}
NGINX
    compose up -d --force-recreate
    compose ps
    printf '\nMesh: https://[%s]:3000\nSFU: https://[%s]:3001\nWeb: http://[%s]:8080\n' "$IP" "$IP" "$IP"
    printf 'Na klientov sa prenáša iba .local/tls/ca.crt a importuje sa ako dôveryhodná CA.\n'
    ;;
  check)
    compose ps
    IP=$(sed -n 's/^SERVER_IPV6=//p' .env)
    for port in 3000 3001; do
      curl -6 --noproxy '*' --cacert .local/tls/ca.crt -fsS --retry 5 --retry-connrefused --max-time 10 "https://[$IP]:$port/" -o /dev/null
      echo "IPv6 HTTPS port $port OK"
    done
    curl -6 --noproxy '*' -fsS --max-time 10 "http://[$IP]:8080/" -o /dev/null
    echo 'Web OK (kontrola HTTP, nie médií).'
    ;;
  stop) compose down ;;
  status) compose ps ;;
  logs) compose logs --tail=100 "${@:2}" ;;
  *) echo 'bash setup.sh install | start [IPv6 ROZHRANIE] | check | status | logs [mesh|sfu|web] | stop' ;;
esac
