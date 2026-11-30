# VoIP I – Opensource VoIP videokonference

Semestrálny projekt FEI VŠB–TU Ostrava, téma č. 6. Porovnanie topológií Mesh a SFU pri troch účastníkoch cez IPv6 pomocou open-source aplikácie Peer Calls. Server je pripravený pre Debian 13 a Docker Compose. Webová dokumentácia je v priečinku `web/`.

## 1. Príprava siete

Na meranie sú potrebné server S a traja klienti A, B, C s prehliadačom a navzájom dosiahnuteľnými IPv6 adresami. Klienti môžu byť samostatné počítače alebo virtuálne stroje. Tri okná na jednom počítači nie sú vhodné na porovnanie sieťovej prevádzky troch uzlov.

| Zariadenie | IPv6 adresa |
|---|---|
| Server S | `<ip_adresa>` |
| Klient A | `<ip_adresa>` |
| Klient B | `<ip_adresa>` |
| Klient C | `<ip_adresa>` |

Každý výskyt `<ip_adresa>` predstavuje adresu príslušného zariadenia; adresy musia byť rôzne. Skutočné adresy použité pri priloženom meraní sú zachované v `addresses.json`, aby bolo možné výsledky znovu vypočítať. Zápis `<rozhranie>` sa nahrádza názvom sieťového rozhrania (v dodanej konfigurácii servera `eth0`).

```bash
ip -br link
ip -br -6 addr
```

Ak sa vytvára vlastná izolovaná sieť, možno prideliť IPv6 adresu s príslušným prefixom (napríklad /64). Existujúca školská konfigurácia sa nemá meniť bez súhlasu správcu. Nasledujúce príkazy obsahujú zástupné hodnoty, ktoré je potrebné pred vykonaním nahradiť:

```bash
sudo ip link set '<rozhranie>' up
sudo ip -6 addr add '<ip_adresa>/64' dev '<rozhranie>'
ping -6 -c 3 '<ip_adresa>'
```

IPv6 smerovanie musí umožňovať spojenia medzi všetkými uzlami. Firewall musí povoliť TCP 3000, 3001 a 8080 na serveri, UDP 40000–40100 pre SFU a dynamické UDP porty medzi klientmi pre Mesh. ICMPv6 je potrebný okrem iného na Neighbor Discovery. Samotné otvorenie stránky cez IPv6 nezaručuje použitie IPv6 pre médiá; rozhodujú vybrané ICE páry.

## 2. Inštalácia a spustenie servera

Po rozbalení archívu v koreňovom priečinku projektu:

```bash
bash setup.sh install
```

Skript nainštaluje potrebné balíky, Docker a Compose (ak Docker ešte nie je dostupný). Predkompilovaný obraz Peer Calls sa načíta z priloženého `peer-calls.tar.gz` pomocou `docker load`. Obraz `nginx:alpine` sa stiahne z registra, preto je potrebné internetové pripojenie. Kompilácia aplikácie nie je potrebná. Dodaný obraz je určený pre Linux amd64 a označený tagom `ghcr.io/peer-calls/peer-calls:latest`; nejde o sťahovanie aktuálneho obrazu Peer Calls pri každom spustení.

```bash
bash setup.sh start '<ip_adresa>' '<rozhranie>'
bash setup.sh check
```

Serverová IPv6 adresa sa zadáva bez prefixu a hranatých zátvoriek. Skript uloží nastavenia do `.env`, pripraví TLS certifikáty a konfiguráciu nginx a spustí všetky tri služby.

| Služba | URL |
|---|---|
| Mesh | `https://[<ip_adresa>]:3000` |
| SFU | `https://[<ip_adresa>]:3001` |
| Webová dokumentácia | `http://[<ip_adresa>]:8080` |

Ďalšie spustenie môže využiť uložené nastavenia:

```bash
bash setup.sh start
bash setup.sh status
bash setup.sh logs mesh
bash setup.sh logs sfu
bash setup.sh stop
```

`check` overuje dostupnosť HTTPS a HTTP, nie funkčný prenos zvuku a videa. Pri zmene adresy alebo rozhrania je potrebné znovu vykonať `start` s oboma argumentmi.

## 3. Konfigurácia Peer Calls

Rozhodujúcim súborom je `compose.yaml`. Obidva režimy používajú rovnaký lokálny obraz a hostiteľskú sieť (`network_mode: host`). Signalizácia prebieha cez WebSocket zabezpečený TLS. Obe služby používajú STUN `stun:stun.nextcloud.com:443`; TURN server nie je nakonfigurovaný. Dosiahnuteľnosť externého STUN servera závisí od siete. Mesh prenáša médiá medzi klientmi; SFU prijíma a preposiela médiá na serveri.

| Premenná | Mesh | SFU |
|---|---|---|
| `PEERCALLS_NETWORK_TYPE` | `mesh` | `sfu` |
| `PEERCALLS_BIND_PORT` | `3000` | `3001` |
| `PEERCALLS_ICE_SERVER_URLS` | `stun:stun.nextcloud.com:443` | `stun:stun.nextcloud.com:443` |
| `PEERCALLS_NETWORK_SFU_PROTOCOLS` | – | `udp6` |
| `PEERCALLS_NETWORK_SFU_INTERFACES` | – | `${LAB_IFACE}` |
| `PEERCALLS_NETWORK_SFU_UDP_PORT_MIN` / `MAX` | – | `40000` / `40100` |

Spoločné nastavenia zahŕňajú `PEERCALLS_BIND_HOST=${SERVER_IPV6}`, TLS certifikát a kľúč v `/tls/` a pamäťové úložisko `memory`. Dokumentáciu poskytuje nginx cez TCP 8080.

## 4. HTTPS certifikáty a klienti

`setup.sh start` automaticky vytvorí lokálnu certifikačnú autoritu a serverový certifikát so SAN pre IPv6 adresu, ak potrebné súbory chýbajú alebo certifikát nie je platný pre zadanú adresu. Súbory sa ukladajú do `.local/tls/`. Na klientov sa prenáša výhradne verejný certifikát `ca.crt`, nie `ca.key` ani `server.key`. Pri novovytvorenej CA je potrebný nový import na klientskych zariadeniach.

- Firefox: Nastavenia → Súkromie a bezpečnosť → Certifikáty → Zobraziť certifikáty → Autority → Importovať.
- Chrome/Chromium: nastavenia certifikátov, import do príslušného úložiska dôveryhodných autorít. V Linuxe môže byť potrebné aj systémové úložisko:

```bash
sudo install -m 644 ca.crt /usr/local/share/ca-certificates/voip-lab.crt
sudo update-ca-certificates
```

HTTPS možno overiť príkazom:

```bash
curl -6 --noproxy '*' --cacert ca.crt 'https://[<ip_adresa>]:3000/'
```

Prehliadač musí dôverovať certifikátu a mať povolený prístup ku kamere a mikrofónu. Pri problémoch s mDNS ICE kandidátmi možno v samostatnom testovacom profile Firefoxu overiť nastavenie `media.peerconnection.ice.obfuscate_host_addresses=false`. Toto nastavenie sprístupňuje lokálne IP adresy v ICE; je vhodné len v dôveryhodnom laboratóriu a po meraní sa má obnoviť. TLS overovanie sa nevypína. Na spravovaných zariadeniach je potrebné povolenie správcu.

## 5. Živá ukážka

**Mesh:** na klientovi A sa otvorí port 3000, vytvorí sa miestnosť a rovnaký odkaz sa otvorí na B a C. Každý účastník má prijímať obraz a zvuk od ostatných dvoch. V `about:webrtc` (Firefox) alebo `chrome://webrtc-internals` (Chrome) sa dajú overiť vybrané ICE páry. Očakávané mediálne cesty sú A–B, A–C a B–C.

**SFU:** po ukončení Mesh hovoru sa rovnaký postup zopakuje na porte 3001. Mediálne cesty majú viesť medzi klientmi a serverom S, nie priamo medzi klientmi. SFU používa UDP/IPv6 a porty 40000–40100 na serveri. Pri problémoch je vhodné skontrolovať ICE páry, prístup ku kamere, firewall a logy kontajnera.

## 6. Zachytávanie a meranie

Na porovnateľné meranie sa použijú traja klienti, rovnaké nastavenia kamery a mikrofónu, rovnaký čas a podobná aktivita. Po ustálení hovoru sa na každom klientovi súčasne zachytáva 30 sekúnd prevádzky. Na klientoch je potrebný `tcpdump`, Python 3, Bash, sudo a coreutils; Docker sa nevyžaduje. Súbor `addresses.json` musí obsahovať skutočné IPv6 adresy A, B, C a S bez prefixu.

```bash
sudo apt install tcpdump python3
# Na príslušných klientoch A, B a C:
bash scripts/capture.sh mesh A '<rozhranie>' 30
bash scripts/capture.sh mesh B '<rozhranie>' 30
bash scripts/capture.sh mesh C '<rozhranie>' 30
# Po ukončení Mesh hovoru a spustení SFU:
bash scripts/capture.sh sfu A '<rozhranie>' 30
bash scripts/capture.sh sfu B '<rozhranie>' 30
bash scripts/capture.sh sfu C '<rozhranie>' 30
```

Skript `capture.sh` používa BPF filter: pri Mesh iba IPv6 UDP medzi zvoleným klientom a ostatnými klientmi; pri SFU IPv6 UDP medzi klientom a serverom s portom servera v rozsahu 40000–40100. Voliteľne možno zachytiť SFU na serveri (`sfu S`). Pred novým meraním je potrebné existujúce PCAP súbory odložiť, pretože skript ich neprepisuje. Šesť klientskych súborov sa následne zhromaždí v `web/evidence/`.

Tento filter nezachytáva IPv4 ani TCP signalizáciu, preto nulový počet IPv4 paketov v dodaných výsledkoch sám osebe nevylučuje IPv4 fallback. Na nezávislé overenie je potrebný širší capture oboch IP rodín a kontrola vybraných ICE párov. Vo Wiresharku možno využiť filtre:

| Účel | Display filter |
|---|---|
| IPv6 UDP | `ipv6 && udp` |
| SFU UDP | `ipv6 && udp && ((udp.srcport >= 40000 && udp.srcport <= 40100) || (udp.dstport >= 40000 && udp.dstport <= 40100))` |
| IPv4 UDP (širší capture) | `ip && udp` |
| Mesh signalizácia (širší capture) | `ipv6 && tcp.port == 3000` |
| SFU signalizácia (širší capture) | `ipv6 && tcp.port == 3001` |

Šifrovaný SRTP nemusí byť automaticky rozpoznaný ako RTP. Zachytávanie sa vykonáva len s povolením účastníkov a správcu siete. PCAP obsahuje reálne sieťové metadáta, ktoré je potrebné skontrolovať pred zverejnením.

## 7. Analýza výsledkov

```bash
sudo apt install tshark
python3 scripts/analyze.py addresses.json --seconds 30
```

Pri novom meraní s inými adresami sa upraví `addresses.json`; pri opakovanej analýze dodaných PCAP je potrebné zachovať pôvodné adresy. Skript spracuje šesť klientskych záznamov pomocou TShark a vyexportuje `web/evidence/results.json` a `results.csv`. Výsledky sa načítavajú do webovej dokumentácie. Dátový tok sa vypočíta zo súčtu dĺžok UDP datagramov klasifikovaných podľa RTP-like hlavičky: `R = 8 × B / (t × 10^6)` Mbit/s. Zahŕňa UDP hlavičku, nie IPv6 ani ethernetovú réžiu. Ide o heuristický odhad SRTP prevádzky, nie dešifrované médiá ani čistý bitrate kodeku.

V dodanom 30-sekundovom meraní je priemerný upload klienta v Mesh 4,454 Mbit/s a v SFU 1,984 Mbit/s (pokles o 55,46 %). Priemerný download je 4,455, resp. 3,978 Mbit/s. Všetky zaznamenané RTP-like cesty zodpovedajú očakávaným topológiám. Presný pomer nemusí byť 2:1 vplyvom adaptívneho bitrate, obsahu a réžie. Meranie nehodnotí latenciu, jitter, stratu ani kvalitu obrazu. Podrobné výsledky a odkazy na PCAP sú na webe.

## 8. Dôkazový balíček a odovzdanie

- V archíve sú reálne PCAP záznamy všetkých troch klientov v oboch režimoch, CSV a JSON. Tieto súbory zostávajú v `web/evidence/`.
- Git repozitár projektu: https://github.com/vac0300/voip-project. Odkaz je uvedený aj na webovej stránke a v `web/evidence/links.json`. Podľa zadania sa vyžaduje postupná história commitov z týždňov 10–13 a 2–3-minútové demo video.
- Video má ukázať funkčný Mesh a SFU s tromi účastníkmi, vybrané ICE páry, zachytené toky a výsledky. Prípadné exporty ICE možno pripojiť k dôkazom. Lokálny nginx nie je automaticky dostupný mimo laboratória.
- `.gitignore` vylučuje `.local/`, `.env`, PCAP a video. Pred zdieľaním záznamov je potrebné preveriť ich obsah; odkazy musia byť dostupné vyučujúcemu. Privátne TLS kľúče sa nezverejňujú.

## 9. Prezentácia a obhajoba

Odporúčané rozdelenie 10 minút: 1 min cieľ, 1 min topológie, 1 min konfigurácia, 2 min Mesh, 2 min SFU, 2 min meranie a 1 min záver. Obhajoba trvá najviac 6 minút. Hlavné témy: ICE, STUN, SRTP, rozdiel signalizácie a médií, dôvod nižšieho uploadu SFU, host networking, dôkaz IPv6 a obmedzenia zvoleného capture filtra.

## 10. Referencie

- https://github.com/peer-calls/peer-calls
- https://webrtc.org/
- https://www.rfc-editor.org/rfc/rfc8445.html (ICE)
- https://www.rfc-editor.org/rfc/rfc8489.html (STUN)
- https://www.rfc-editor.org/rfc/rfc8835.html (WebRTC transport)
- https://www.rfc-editor.org/rfc/rfc7983.html (demultiplexing)
- https://www.rfc-editor.org/rfc/rfc5761.html (RTP/RTCP multiplexing)
- https://docs.docker.com/engine/network/drivers/host/
- https://www.wireshark.org/docs/man-pages/tshark.html
