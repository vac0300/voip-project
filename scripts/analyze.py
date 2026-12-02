#!/usr/bin/env python3
"""Analyze per-client captures. RTP-like UDP classification, not decryption."""
import argparse, csv, ipaddress, json, shutil, subprocess
from collections import Counter
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / 'web' / 'evidence'
FIELDS = ['ipv6.src','ipv6.dst','ip.src','ip.dst','udp.length','udp.payload']

def classify(payload):
    try:
        raw = bytes.fromhex(payload.replace(':',''))
    except ValueError:
        return False
    # RFC 7983: RTP/RTCP first byte 128..191; RFC 5761 demux excludes RTCP.
    return len(raw) >= 12 and 128 <= raw[0] <= 191 and not 192 <= raw[1] <= 223

def summarize(lines, label, addresses, seconds):
    counts = Counter(); packets = Counter(); ipv4 = 0; unknown = 0
    reverse = {str(v): k for k,v in addresses.items()}
    for line in lines:
        a6,b6,a4,b4,length,payload = (line.rstrip('\r\n').split('\t') + ['']*6)[:6]
        if not classify(payload): continue
        if a4 or b4:
            ipv4 += 1
            continue
        try:
            src = reverse.get(str(ipaddress.IPv6Address(a6)))
            dst = reverse.get(str(ipaddress.IPv6Address(b6)))
            n = int(length)
        except ValueError:
            unknown += 1; continue
        if not src or not dst or src == dst or label not in (src,dst):
            unknown += 1; continue
        counts[src,dst] += n
        packets[src,dst] += 1
    links = [{'src':s,'dst':d,'packets':packets[s,d],'udp_bytes':n,'mbps':round(n*8/seconds/1e6,6)} for (s,d),n in sorted(counts.items())]
    return {'client':label,'links':links,'upload_mbps':round(sum(v for (s,d),v in counts.items() if s==label)*8/seconds/1e6,6),'download_mbps':round(sum(v for (s,d),v in counts.items() if d==label)*8/seconds/1e6,6),'ipv4_rtp_like_packets':ipv4,'unknown_rtp_like_packets':unknown}

def expected(mode,label):
    others = set('ABC')-{label} if mode=='mesh' else {'S'}
    return {(label,x) for x in others}|{(x,label) for x in others}

def analyze(mode,label,path,addresses,seconds):
    args=['tshark','-n','-r',str(path),'-Y','udp','-T','fields','-E','separator=/t','-E','occurrence=f']
    for field in FIELDS: args += ['-e',field]
    result=subprocess.run(args,check=True,text=True,capture_output=True)
    row=summarize(result.stdout.splitlines(),label,addresses,seconds)
    observed={(x['src'],x['dst']) for x in row['links']}
    row['missing_links']=[f'{s}→{d}' for s,d in sorted(expected(mode,label)-observed)]
    row['unexpected_links']=[f'{s}→{d}' for s,d in sorted(observed-expected(mode,label))]
    row['capture']=path.name
    row['consistent']=(not row['missing_links'] and not row['unexpected_links'] and not row['ipv4_rtp_like_packets'] and not row['unknown_rtp_like_packets'])
    return row

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('addresses',type=Path); parser.add_argument('--seconds',type=int,default=60)
    ns=parser.parse_args()
    if ns.seconds<=0: parser.error('Dĺžka musí byť kladná.')
    if not shutil.which('tshark'): parser.error('Je potrebné nainštalovať tshark: sudo apt install tshark')
    data=json.loads(ns.addresses.read_text())
    if set(data)!=set('ABCS'): parser.error('JSON musí obsahovať A, B, C, S.')
    addresses={k:ipaddress.IPv6Address(v) for k,v in data.items()}
    if len(set(addresses.values()))!=4: parser.error('IPv6 adresy musia byť rôzne.')
    report={'seconds':ns.seconds,'unit':'Mbit/s (UDP datagrams, RTP-like packets)','addresses':{k:str(v) for k,v in addresses.items()},'modes':{}}
    for mode in ('mesh','sfu'):
        results=[]
        for label in 'ABC':
            path=EVIDENCE/f'{mode}_{label}.pcap'
            if not path.is_file(): parser.error(f'Chýba {path.name}. Sú potrebné záznamy zo všetkých troch klientov.')
            results.append(analyze(mode,label,path,addresses,ns.seconds))
        report['modes'][mode]=results
    EVIDENCE.mkdir(exist_ok=True,parents=True)
    for rows in report['modes'].values():
        for row in rows:
            row['client']=str(addresses[row['client']])
            for link in row['links']:
                for key in ('src','dst'):
                    link[key]=str(addresses[link[key]])
    (EVIDENCE/'results.json').write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n')
    with (EVIDENCE/'results.csv').open('w',newline='') as f:
        writer=csv.writer(f); writer.writerow(['mode','client','upload_mbps','download_mbps','ipv4_rtp_like_packets','unknown_rtp_like_packets','consistent'])
        for mode,rows in report['modes'].items():
            for row in rows:
                writer.writerow([mode,row['client'],row['upload_mbps'],row['download_mbps'],row['ipv4_rtp_like_packets'],row['unknown_rtp_like_packets'],row['consistent']])
                print(f"{mode:4} {row['client']}: up {row['upload_mbps']:.3f}, down {row['download_mbps']:.3f} Mbit/s; " + ('topológia zodpovedá' if row['consistent'] else 'výsledok vyžaduje kontrolu'))
    print('Výstupy: web/evidence/results.json a results.csv. Na úplné overenie sú potrebné aj vybrané ICE páry a funkčné video.')

if __name__=='__main__': main()
