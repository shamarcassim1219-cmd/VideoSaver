import fs from 'node:fs'; import path from 'node:path'; import crypto from 'node:crypto'
// The extra servers, tried with pretend bots: moving, cuts, crashes, restarts. A number that runs twice, or with an old login, fails.
const B=new URL('../../server/bot/',import.meta.url).href
const { startWorker } = await import(B+'worker.js'); const { createNodes } = await import(B+'nodes.js')
const R='/tmp/nodes-test'; fs.rmSync(R,{recursive:true,force:true})
const sleep=(ms)=>new Promise(r=>setTimeout(r,ms)); let bad=0; const ok=(w,c)=>{ if(!c)bad++; console.log((c?'ok    ':'WRONG ')+w) }
// ---- a pretend WhatsApp: one number twice at the same time = remembered
const running=new Map(); let twice=0, starts=0; const old=[]
const bot=(place,root)=>(n,h={})=>{
  const dir=path.join(root,n), me={ status:'reconnecting', settings:{ a:true, off:['x'], mode:'public', big:[1] }, sock:null, code:null }
  const set=running.get(n)||new Set(); running.set(n,set); set.add(me); starts++; if(set.size>1){twice++; console.log('TWICE',n,place)}
  const creds=JSON.parse(fs.readFileSync(path.join(dir,'creds.json'))); if(creds.gen!==(gen.get(n)||0)) old.push([n,creds.gen,gen.get(n)])
  let dead=false
  const t=setTimeout(()=>{ if(dead||place==='D')return; me.status='connected'; me.sock={user:{id:n+':1@s',name:'N'+n},sendMessage:async(j,m)=>({j,m,place})}; h.onStatus?.('connected') },40)
  const end=()=>{dead=true;clearTimeout(t);set.delete(me)}
  const step=()=>{ const g=(gen.get(n)||0)+1; gen.set(n,g); fs.writeFileSync(path.join(dir,'creds.json.tmp'),JSON.stringify({registered:true,gen:g})); fs.renameSync(path.join(dir,'creds.json.tmp'),path.join(dir,'creds.json')) }
  Object.assign(me,{ place, stop:end, uptime:()=>'1m', chats:()=>[{jid:'a',place}], step, makeKey:(k)=>fs.writeFileSync(path.join(dir,k),'k'), delKey:(k)=>fs.rmSync(path.join(dir,k)),
    logout:async()=>{ end(); fs.rmSync(dir,{recursive:true,force:true}); h.onStatus?.('logged_out'); return true }, kick:()=>{ setTimeout(()=>{end(); fs.rmSync(dir,{recursive:true,force:true}); h.onStatus?.('logged_out')},5); return 1 },
    waitChange:(ms,gone)=>new Promise(r=>{const x=setTimeout(()=>r(false),ms); gone?.(()=>{me.left=1;clearTimeout(x);r(false)})}), left:0, wasLeft:()=>me.left, media:async()=>({buf:Buffer.from('hello'),mime:'x'}), boom:async()=>{throw Object.assign(new Error('too_big'),{code:413})}, set:async(k,v)=>{me.settings[k]=v}, off:(k)=>h.toolOff(k), vcall:{list:(m)=>({m,place})} })
  return me }
const gen=new Map()
const key=crypto.randomBytes(24).toString('hex'), LEASE=1500
const wdir=R+'/w/sessions', w2dir=R+'/w2/sessions'
let W=startWorker({createBot:bot('W',wdir),dir:wdir,key,port:18790,lease:LEASE})
const mdir=R+'/m/sessions'; fs.mkdirSync(mdir,{recursive:true})
const sessions=new Map(), linked=(n)=>{try{return JSON.parse(fs.readFileSync(path.join(mdir,n,'creds.json'))).registered===true}catch{return false}}
const status=[], fcm=[]; let N=null, lostN=0
const here=bot('M',mdir)
const start=(n)=>{ const f=N?.start(n); if(f){sessions.set(n,f);return f} const s=here(n,{onStatus:(x)=>{ if(x==='logged_out')sessions.delete(n) },toolOff:()=>''}); sessions.set(n,s); return s }
const mk=()=>createNodes({ dataDir:R+'/m',sessionsDir:mdir,sessions,startHere:(n)=>{if(linked(n))start(n)},isLinked:linked,ctxOf:()=>({off:{spy:'pro'}}),planOf:()=>({active:true}),global:()=>({vcallMax:3}),
  onStatus:(n,s)=>{status.push([n,s]); if(s==='logged_out')sessions.delete(n)},onFcm:(t,d)=>fcm.push([t,d]),onGone:(n)=>fs.rmSync(path.join(mdir,n),{recursive:true,force:true}),mayMove:()=>true,onLost:(x,m)=>{lostN+=m},
  times:{beat:100,lease:LEASE,take:LEASE+500,settle:600,move:20,quiet:100,balance:60,first:1500} })
const nums=Array.from({length:12},(_,i)=>'9477000000'+i)
for(const n of nums){ fs.mkdirSync(path.join(mdir,n,'mcache'),{recursive:true}); fs.writeFileSync(path.join(mdir,n,'creds.json'),JSON.stringify({registered:true,gen:0})); fs.writeFileSync(path.join(mdir,n,'meta.json'),'{"token":"t"}'); fs.writeFileSync(path.join(mdir,n,'mcache','p'),crypto.randomBytes(200000)); gen.set(n,0) }
N=mk(); for(const n of nums) start(n)
const S=(n)=>sessions.get(n), place=(n)=>[...(running.get(n)||[])].map(x=>x.place).join('')
const until=async(f,ms=15000)=>{for(const e=Date.now()+ms;Date.now()<e;await sleep(25)) if(await f()) return true; return false}
await sleep(300); ok('without an extra server all are here',nums.every(n=>place(n)==='M'))
N.add({id:'w1',name:'Big',ip:'1.2.3.4',port:18790,key})
ok('all moved',await until(()=>nums.every(n=>place(n)==='W'&&S(n)?.far==='w1'&&S(n).status==='connected')))
ok('photos came along',nums.every(n=>fs.readFileSync(path.join(wdir,n,'mcache','p')).equals(fs.readFileSync(path.join(mdir,n,'mcache','p')))))
const a=nums[0], s=S(a)
ok('chats',(await s.chats())[0].place==='W'); ok('file',Buffer.isBuffer((await s.media()).buf)&&String((await s.media()).buf)==='hello')
ok('error keeps its name',await s.boom().then(()=>0,e=>e.message==='too_big'&&e.code===413)); ok('part of a part',(await s.vcall.list(5)).m===5); ok('send',(await s.sock.sendMessage('j',{t:1})).place==='W'&&s.sock.user.name==='N'+a)
await s.set('a',false); ok('a switch shows at once',s.settings.a===false); ok('tool shut',await s.off('spy')==='pro')
ok('await on it is safe',(await s)===s); ok('unknown name',await s.nothing().then(()=>0,e=>e.message==='not_running'))
let cancel; const p=s.waitChange(5000,(f)=>{cancel=f}); await sleep(100); cancel(); ok('a wait can be broken off',await p===false); await sleep(50); ok('there too',await s.wasLeft()===1)
await s.step(); await s.step(); await s.makeKey('session-1.json'); await s.makeKey('session-2.json'); await s.delKey('session-1.json')
ok('the copy follows',await until(()=>JSON.parse(fs.readFileSync(path.join(mdir,a,'creds.json'))).gen===2&&fs.existsSync(path.join(mdir,a,'session-2.json'))&&!fs.existsSync(path.join(mdir,a,'session-1.json'))))
ok('meta stays ours',fs.readFileSync(path.join(mdir,a,'meta.json'),'utf8')==='{"token":"t"}')
W.fcm('tok',{x:1}); ok('push comes once',await until(()=>fcm.length===1)); await sleep(400); ok('only once',fcm.length===1)
// off and on
const b=nums[1]; S(b).stop(); sessions.delete(b); ok('switched off there',await until(()=>place(b)==='')); await sleep(400); ok('stays off',place(b)===''); start(b); ok('on again there',await until(()=>place(b)==='W'))
S(b).stop(); sessions.delete(b); start(b); await sleep(700); ok('off and on at once',place(b)==='W')
// logged out from the phone
const c=nums[2]; await S(c).kick(); ok('logged out: gone here too',await until(()=>!sessions.has(c)&&!linked(c)&&!N.isFar(c)&&!fs.existsSync(path.join(wdir,c))))
// links again: new login is here first and is not hurt
fs.mkdirSync(path.join(mdir,c),{recursive:true}); fs.writeFileSync(path.join(mdir,c,'creds.json'),JSON.stringify({registered:true,gen:0})); gen.set(c,0); start(c); ok('new login moves again',await until(()=>place(c)==='W')); 
// unlink in the app
const d=nums[3]; const told=await S(d).logout(); fs.rmSync(path.join(mdir,d),{recursive:true,force:true}); sessions.delete(d); N.forget(d); ok('unlink tells WhatsApp',told===true); await sleep(300); ok('gone everywhere',place(d)===''&&!fs.existsSync(path.join(wdir,d)))
const left=nums.filter(n=>n!==d)
// the main server restarts
for(const n of left) await S(n).step(); await sleep(400)
N.close(); sessions.clear(); N=null; await sleep(300); N=mk(); for(const n of left) if(linked(n)) start(n)
ok('main restart: they go on there',await until(()=>left.every(n=>S(n)?.status==='connected'&&place(n)==='W'))); 
// main away for long: all stop there
N.close(); sessions.clear(); N=null; await sleep(LEASE+1300); ok('main silent: they stop',left.every(n=>place(n)===''))
N=mk(); for(const n of left) start(n); ok('and come back',await until(()=>left.every(n=>place(n)==='W')))
await S(a).step(); await sleep(400)
// worker process restarts
W.close(); await sleep(200); W=startWorker({createBot:bot('W',wdir),dir:wdir,key,port:18790,lease:LEASE}); ok('extra server restarts',await until(()=>left.every(n=>place(n)==='W'&&S(n).status==='connected'))); ok('nobody was called lost',lostN===0)
// it dies
W.close(); const t0=Date.now(); await sleep(LEASE-300); ok('not too early',left.every(n=>place(n)==='')); ok('dead: they start here',await until(()=>left.every(n=>place(n)==='M'))); console.log('      after',Date.now()-t0,'ms, lost',lostN)
for(const n of left) S(n).step()
W=startWorker({createBot:bot('W',wdir),dir:wdir,key,port:18790,lease:LEASE}); ok('back again: they return',await until(()=>left.every(n=>place(n)==='W')))
// the line is cut, both live
const real=N.db().nodes[0].port; N.db().nodes[0].port=1; ok('line cut: here, and not twice',await until(()=>left.every(n=>place(n)==='M'))); N.db().nodes[0].port=real; ok('line back',await until(()=>left.every(n=>place(n)==='W')))
// a second one: shared
const W2=startWorker({createBot:bot('X',w2dir),dir:w2dir,key,port:18791,lease:LEASE}); N.add({id:'w2',name:'Two',ip:'1.2.3.5',port:18791,key})
ok('two share',await until(()=>{const x=left.filter(n=>place(n)==='X').length; return x>=4&&x<=7&&left.every(n=>place(n).length===1&&S(n).far)},25000)); await sleep(800); console.log('     ',JSON.stringify(N.status().nodes.map(x=>[x.name,x.bots,x.connected])))
// taken out in order
N.set({id:'w1',on:false}); ok('taken out: none left there',await until(()=>N.status().nodes[0].bots===0&&left.every(n=>place(n)==='X'),25000)); ok('may go',N.set({id:'w1',remove:true}).ok)
N.set({id:'w2',on:false}); ok('all here again',await until(()=>left.every(n=>place(n)==='M'&&!S(n).far),60000))
ok('its files are deleted there',await until(()=>fs.readdirSync(w2dir).length===0))
const W3=startWorker({createBot:bot('D',R+'/w3/sessions'),dir:R+'/w3/sessions',key,port:18792,lease:LEASE}); N.add({id:'w3',name:'Bad',ip:'1.2.3.6',port:18792,key}); let most=0; ok('one where WhatsApp refuses: only one bot tries, and it comes back',await until(()=>{most=Math.max(most,left.filter(n=>place(n)==='D').length); return N.status().nodes.find(x=>x.id==='w3')?.refused&&left.every(n=>place(n)==='M')},25000)&&most===1)
const r=await fetch('http://127.0.0.1:18791/beat',{method:'POST',body:'x'}); ok('no key, no answer',r.status===401)
ok('never twice',twice===0); ok('never an old login',old.length===0); if(old.length)console.log(old)
console.log(bad?'NODES FAILED '+bad:'NODES PASSED','starts',starts); process.exit(bad?1:0)
