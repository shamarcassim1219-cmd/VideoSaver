import fs from 'node:fs';
const ctx=(gl='LK')=>({client:{clientName:'WEB_REMIX',clientVersion:'1.20261201.01.00',hl:'en',gl}});
async function call(ep,body,gl){const r=await fetch('https://music.youtube.com/youtubei/v1/'+ep+'?prettyPrint=false',{method:'POST',headers:{'content-type':'application/json','user-agent':'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0',origin:'https://music.youtube.com',referer:'https://music.youtube.com/'},body:JSON.stringify({context:ctx(gl),...body})});const t=await r.text();return [r.status,t]}
fs.mkdirSync('out',{recursive:true});
const S='EgWKAQIIAWoMEA4QChADEAQQCRAF',P='EgeKAQQoAEABagwQDhAKEAMQBBAJEAU=';
const jobs={s_song:['search',{query:'bathiya santhush',params:S}],s_all:['search',{query:'bathiya santhush'}],s_si:['search',{query:'sinhala new songs 2026',params:S}],s_pl:['search',{query:'sinhala hits',params:P}],s_ta:['search',{query:'tamil hits 2026',params:P}],s_art:['search',{query:'bathiya santhush',params:'EgWKAQIgAWoMEA4QChADEAQQCRAF'}],
charts:['browse',{browseId:'FEmusic_charts',formData:{selectedValues:['LK']}}],charts_in:['browse',{browseId:'FEmusic_charts',formData:{selectedValues:['IN']}},'IN'],charts_zz:['browse',{browseId:'FEmusic_charts',formData:{selectedValues:['ZZ']}}],home:['browse',{browseId:'FEmusic_home'}],explore:['browse',{browseId:'FEmusic_explore'}],newr:['browse',{browseId:'FEmusic_new_releases'}],sug:['music/get_search_suggestions',{input:'bathi'}]};
let log='';
for(const [k,[e,b,g]] of Object.entries(jobs)){try{const [s,t]=await call(e,b,g);fs.writeFileSync('out/'+k+'.json',t);log+=`${k} ${s} ${t.length}\n`}catch(x){log+=k+' '+x+'\n'}}
const j=JSON.parse(fs.readFileSync('out/s_song.json'));const id=JSON.stringify(j).match(/"videoId":"([\w-]{11})"/)?.[1];log+='first '+id+'\n';
for(const [k,e,b] of [['next','next',{videoId:id,playlistId:'RDAMVM'+id,isAudioOnly:true}]]){const [s,t]=await call(e,b);fs.writeFileSync('out/'+k+'.json',t);log+=`${k} ${s} ${t.length}\n`}
fs.writeFileSync('id.txt',id||'');fs.writeFileSync('out/log.txt',log);
