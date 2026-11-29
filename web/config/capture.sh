#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if [[ $# -lt 3 || $# -gt 4 ]]; then
    echo 'Použitie: bash scripts/capture.sh mesh|sfu A|B|C|S ROZHRANIE [sekundy]' >&2
    exit 2
fi
mode=$1 label=$2 iface=$3 duration=${4:-60}
[[ $mode =~ ^(mesh|sfu)$ && $label =~ ^[ABCS]$ && $duration =~ ^[1-9][0-9]*$ ]] || exit 2
if [[ $mode == mesh && $label == S ]]; then
    echo 'Mesh médiá sa zachytávajú na klientoch A, B alebo C, nie na serveri.' >&2
    exit 2
fi
[[ -f addresses.json ]] || { echo 'Chýba addresses.json. Je potrebné skopírovať addresses.example.json a doplniť reálne IPv6 adresy.' >&2; exit 2; }
filter=$(python3 - "$mode" "$label" <<'PY'
import ipaddress, json, sys
mode, label = sys.argv[1:]
try:
    with open('addresses.json') as f:
        data = json.load(f)
    if set(data) != set('ABCS'):
        raise ValueError('JSON musí obsahovať A, B, C, S.')
    a = {k: str(ipaddress.IPv6Address(v)) for k,v in data.items()}
    if len(set(a.values())) != 4:
        raise ValueError('Adresy musia byť rôzne.')
except (OSError, ValueError, TypeError) as e:
    sys.exit(f'Neplatný addresses.json: {e}')
if mode == 'mesh':
    others = ' or '.join(f'host {a[k]}' for k in 'ABC' if k != label)
    print(f'ip6 and udp and host {a[label]} and ({others})')
else:
    clients = [label] if label != 'S' else list('ABC')
    terms = ' or '.join(f'host {a[k]}' for k in clients)
    print(f'ip6 and udp and ({terms}) and ((src host {a["S"]} and src portrange 40000-40100) or (dst host {a["S"]} and dst portrange 40000-40100))')
PY
)
mkdir -p web/evidence
out="web/evidence/${mode}_${label}.pcap"
[[ ! -e $out ]] || { echo "Súbor $out existuje. Pred ďalším meraním je potrebné súbor premenovať."; exit 1; }
echo "Zachytávam $duration s na $iface. Filter: $filter"
rc=0
if [[ $EUID -eq 0 ]]; then SUDO=(); else SUDO=(sudo); sudo -v; fi
"${SUDO[@]}" timeout --signal=INT --kill-after=5 "$duration" tcpdump -i "$iface" -nn -s 0 -U -w - "$filter" > "$out" || rc=$?
if [[ $rc != 0 && $rc != 124 ]]; then
    rm -f -- "$out"
    exit "$rc"
fi
[[ -s $out ]] || { echo 'Capture chýba.'; exit 1; }
echo "Uložené: $out"
