const host=location.hostname.includes(':') && !location.hostname.startsWith('[')?`[${location.hostname}]`:location.hostname;
if (host && /^https?:$/.test(location.protocol)) {
  for(const [id,p] of [['mesh',3000],['sfu',3001]]) document.getElementById(id).href=`https://${host}:${p}/`;
}
const el=(tag,txt)=>{const e=document.createElement(tag);if(txt!==undefined)e.textContent=txt;return e;};
const fmt=n=>n.toFixed(3).replace('.',',');
async function load(){
  try{
    const r=await fetch('evidence/results.json',{cache:'no-store'});if(!r.ok)throw Error('Výsledky nie sú dostupné');const d=await r.json();
    const dest=document.getElementById('results');const frag=document.createDocumentFragment();
    frag.append(el('p',`Dĺžka merania: ${d.seconds} s. Dátový tok: Mbit/s (RTP-like UDP datagramy).`));
    const box=el('div');box.className='scroll';const table=el('table');const thead=el('thead'), head=el('tr'), tbody=el('tbody');
    for(const t of ['Režim','Klient','Upload (Mbit/s)','Download (Mbit/s)'])head.append(el('th',t));thead.append(head);table.append(thead,tbody);
    const label=v=>Object.keys(d.addresses).find(k=>d.addresses[k]===v)||v;
    const avg={};let pass=true;
    for(const mode of ['mesh','sfu']){
      const rows=d.modes[mode];avg[mode]={up:rows.reduce((s,x)=>s+x.upload_mbps,0)/rows.length,down:rows.reduce((s,x)=>s+x.download_mbps,0)/rows.length};
      for(const x of rows){const row=el('tr');for(const t of [mode.toUpperCase(),label(x.client),fmt(x.upload_mbps),fmt(x.download_mbps)])row.append(el('td',t));tbody.append(row);pass=pass&&x.consistent;}
    }
    box.append(table);frag.append(box);
    const drop=avg.mesh.up>0?(1-avg.sfu.up/avg.mesh.up)*100:null;
    const summary=el('div');summary.className='summary';
    for(const [label,value] of [['Priemerný upload Mesh',fmt(avg.mesh.up)+' Mbit/s'],['Priemerný upload SFU',fmt(avg.sfu.up)+' Mbit/s'],['Pokles uploadu',drop===null?'—':drop.toFixed(2).replace('.',',')+' %']]){const card=el('div');card.append(el('span',label),el('strong',value));summary.append(card);}frag.append(summary);
    const bars=el('div');bars.className='bars';const max=Math.max(avg.mesh.up,avg.sfu.up,avg.mesh.down,avg.sfu.down,0.001);
    for(const [label,val,mode] of [['Mesh – upload',avg.mesh.up,'mesh'],['SFU – upload',avg.sfu.up,'sfu'],['Mesh – download',avg.mesh.down,'mesh'],['SFU – download',avg.sfu.down,'sfu']]){const line=el('div');line.className='bar-row';const track=el('div');track.className='track';const bar=el('div');bar.className='bar '+mode;bar.style.width=(val/max*100)+'%';track.append(bar);line.append(el('span',label),track,el('strong',fmt(val)));bars.append(line);}frag.append(el('h3','Priemerný dátový tok na klienta (Mbit/s)'),bars);
    const det=el('details');det.append(el('summary','Podrobné smery mediálnych tokov'));const dt=el('table'),dh=el('tr');for(const x of ['Režim / capture','Smer','Pakety','Mbit/s'])dh.append(el('th',x));dt.append(dh);for(const mode of ['mesh','sfu'])for(const x of d.modes[mode])for(const y of x.links){const tr=el('tr');for(const v of [mode.toUpperCase()+' / '+label(x.client),label(y.src)+' → '+label(y.dst),String(y.packets),fmt(y.mbps)])tr.append(el('td',v));dt.append(tr);}const sc=el('div');sc.className='scroll';sc.append(dt);det.append(sc);frag.append(det);
    frag.append(el('p',`Priemerný download: Mesh ${fmt(avg.mesh.down)} Mbit/s, SFU ${fmt(avg.sfu.down)} Mbit/s. ${pass?'Všetky zachytené cesty zodpovedajú očakávaniu.':'Niektoré cesty nezodpovedajú očakávaniu.'}`));
    dest.replaceChildren(frag);
    document.getElementById('conclusion').textContent=`V meraní bol priemerný upload klienta ${fmt(avg.mesh.up)} Mbit/s pri Mesh a ${fmt(avg.sfu.up)} Mbit/s pri SFU.${drop===null?'':` Relatívny pokles uploadu predstavoval ${drop.toFixed(2).replace('.',',')} %.`} ${pass?'Zachytené IPv6 mediálne cesty zodpovedajú topológiám.':'Nie všetky zachytené cesty zodpovedajú topológiám.'}`;
  }catch(e){console.warn('Zobrazená je statická verzia výsledkov:',e);}
  try{const r=await fetch('evidence/links.json',{cache:'no-store'});if(!r.ok)return;const d=await r.json();if(typeof d.git==='string' && /^https?:\/\//i.test(d.git)){const a=el('a',d.git.replace(/^https?:\/\/github\.com\//i,''));a.href=d.git;document.getElementById('git').replaceChildren('Git repozitár projektu: ',a);}}catch(e){console.warn('Odkazy nie sú dostupné:',e);}
}
if (/^https?:$/.test(location.protocol)) load();
