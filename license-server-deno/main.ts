// Vidro license server - Deno Deploy + Deno KV (free). Single file.
// Env vars (set in Deno Deploy): ADMIN_PASSWORD, SIGNING_KEY (private JWK json)

const DAY = 86400000;
const ALPHA = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const J = (o, s = 200) =>
  new Response(JSON.stringify(o), {
    status: s,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
const norm = (k) => String(k || "").trim().toUpperCase();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function genKey() {
  const b = crypto.getRandomValues(new Uint8Array(16));
  let s = "";
  for (const x of b) s += ALPHA[x % 32];
  return "VID-" + s.match(/.{4}/g).join("-");
}

let sk;
async function sign(str) {
  if (!sk) {
    sk = await crypto.subtle.importKey(
      "jwk", JSON.parse(Deno.env.get("SIGNING_KEY")),
      { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"],
    );
  }
  const sig = new Uint8Array(await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" }, sk, new TextEncoder().encode(str)));
  let s = "";
  for (const x of sig) s += String.fromCharCode(x);
  return btoa(s);
}

async function sha(s) {
  return new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
}
async function isAdmin(req) {
  const pw = Deno.env.get("ADMIN_PASSWORD");
  const h = req.headers.get("authorization") || "";
  if (!pw || !h.startsWith("Bearer ")) return false;
  const a = await sha(h.slice(7)), b = await sha(pw);
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i];
  return d === 0;
}

// read-modify-write with optimistic locking. fn returns new value, or null for "no write"
async function mutate(kv, key, fn) {
  for (let i = 0; i < 6; i++) {
    const e = await kv.get(["lic", key]);
    const v = e.value ? structuredClone(e.value) : null;
    const nv = fn(v);
    if (nv === null) return;
    const r = await kv.atomic().check(e).set(["lic", key], nv).commit();
    if (r.ok) return;
  }
}

async function activate(kv, req) {
  let b;
  try { b = await req.json(); } catch { return J({ ok: false, code: "bad", error: "Bad request" }, 400); }
  const key = norm(b.key);
  const dev = String(b.device || "").slice(0, 80);
  if (!key || !dev) return J({ ok: false, code: "bad", error: "Missing key or device" }, 400);
  const now = Date.now();
  let out = { ok: false, code: "invalid", error: "Invalid license key" };
  await mutate(kv, key, (l) => {
    if (!l) return null;
    if (l.revoked) { out = { ok: false, code: "revoked", error: "This key has been expired by the admin" }; return null; }
    if (l.days > 0 && l.expires == null) { l.activated = now; l.expires = now + l.days * DAY; }
    else if (!l.activated) l.activated = now;
    if (l.expires != null && now > l.expires) { out = { ok: false, code: "expired", error: "This key has expired" }; return null; }
    const d = l.devices[dev];
    if (d) d.last = now;
    else {
      if (Object.keys(l.devices).length >= l.max) {
        out = { ok: false, code: "devices", error: "This key is already used on the maximum number of devices" };
        return null;
      }
      l.devices[dev] = { first: now, last: now };
    }
    out = { ok: true, exp: l.expires || 0 };
    return l;
  });
  if (!out.ok) return J(out);
  const payload = JSON.stringify({ k: key, d: dev, exp: out.exp, t: now });
  return J({ ok: true, payload, sig: await sign(payload) });
}

async function admin(kv, op, req) {
  let b = {};
  try { b = await req.json(); } catch { /* empty */ }
  const key = norm(b.license_key);
  const done = () => J({ ok: true });
  switch (op) {
    case "list": {
      const out = [];
      for await (const e of kv.list({ prefix: ["lic"] })) {
        const l = e.value;
        out.push({ ...l, devices: Object.keys(l.devices || {}).length });
      }
      out.sort((a, c) => c.created - a.created);
      return J({ licenses: out.slice(0, 1000) });
    }
    case "create": {
      const days = Math.max(0, Math.min(3650, parseInt(b.days, 10) || 0));
      const max = Math.max(1, Math.min(100, parseInt(b.max_devices, 10) || 1));
      const count = Math.max(1, Math.min(50, parseInt(b.count, 10) || 1));
      const note = String(b.note || "").slice(0, 80);
      const keys = [];
      for (let i = 0; i < count; i++) {
        const k = genKey();
        await kv.set(["lic", k], {
          key: k, note, days, max, created: Date.now(),
          activated: null, expires: null, revoked: false, devices: {},
        });
        keys.push(k);
      }
      return J({ keys });
    }
    case "revoke": await mutate(kv, key, (l) => { if (!l) return null; l.revoked = true; return l; }); return done();
    case "restore": await mutate(kv, key, (l) => { if (!l) return null; l.revoked = false; return l; }); return done();
    case "reset": await mutate(kv, key, (l) => { if (!l) return null; l.devices = {}; return l; }); return done();
    case "delete": await kv.delete(["lic", key]); return done();
    case "extend": {
      const add = Math.max(1, Math.min(3650, parseInt(b.days, 10) || 0));
      let err = null;
      await mutate(kv, key, (l) => {
        if (!l) { err = "Not found"; return null; }
        if (l.days === 0) { err = "Lifetime key"; return null; }
        if (l.expires == null) l.days += add;
        else l.expires = Math.max(l.expires, Date.now()) + add * DAY;
        return l;
      });
      return err ? J({ error: err }, 400) : done();
    }
    default: return J({ error: "Not found" }, 404);
  }
}

export async function handle(kv, req) {
  const url = new URL(req.url);
  const p = url.pathname;
  if (req.method === "GET" && p === "/admin") {
    return new Response(ADMIN_HTML, {
      headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store",
        "x-frame-options": "DENY", "x-robots-tag": "noindex" },
    });
  }
  if (req.method === "POST" && p === "/api/activate") return activate(kv, req);
  if (req.method === "POST" && p.startsWith("/admin/api/")) {
    if (!(await isAdmin(req))) { await sleep(500); return J({ error: "Unauthorized" }, 401); }
    return admin(kv, p.slice("/admin/api/".length), req);
  }
  if (p === "/") return new Response("Vidro license server");
  return J({ error: "Not found" }, 404);
}

const ADMIN_HTML = `<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Vidro Licenses</title>
<style>
:root{color-scheme:dark}
body{margin:0;font:15px system-ui,sans-serif;background:#0f1115;color:#e8eaed;padding:14px;max-width:760px;margin:auto}
h1{font-size:20px;margin:6px 0 12px}
.card{background:#181b21;border:1px solid #262a33;border-radius:12px;padding:12px;margin-bottom:10px}
input,select,button{font:inherit;border-radius:8px;border:1px solid #333a46;background:#0f1115;color:#e8eaed;padding:9px}
button{background:#2b6cff;border:0;color:#fff;font-weight:600;cursor:pointer}
button.s{background:#262a33;padding:6px 10px;font-weight:500;font-size:13px}
button.d{background:#7a1f2a}
.row{display:flex;gap:8px;flex-wrap:wrap;align-items:center}
.row>*{flex:1;min-width:90px}
.key{font:600 15px ui-monospace,monospace;word-break:break-all}
.b{display:inline-block;padding:2px 8px;border-radius:99px;font-size:12px;font-weight:600}
.ok{background:#143d24;color:#5ee38d}.ex{background:#4a1d22;color:#ff7b86}.un{background:#2b3140;color:#aab4c8}
.m{color:#9aa3b2;font-size:13px;margin:4px 0}
#out{white-space:pre-wrap;font:13px ui-monospace,monospace}
</style></head><body>
<h1>Vidro Licenses</h1>
<div id="login" class="card"><div class="row"><input id="pw" type="password" placeholder="Admin password"><button id="go">Login</button></div><div id="err" class="m"></div></div>
<div id="app" style="display:none">
<div class="card"><div class="row">
<input id="note" placeholder="Note (customer name)">
<select id="days"><option value="7">7 days</option><option value="30" selected>30 days</option><option value="90">90 days</option><option value="365">1 year</option><option value="0">Lifetime</option></select>
<input id="dev" type="number" min="1" value="1" placeholder="Devices">
<input id="cnt" type="number" min="1" max="50" value="1" placeholder="Count">
<button id="mk">Generate</button></div>
<div id="out" class="m"></div></div>
<input id="q" placeholder="Search key / note" style="width:100%;box-sizing:border-box;margin-bottom:10px">
<div id="list"></div></div>
<script>
var PW=sessionStorage.getItem("pw")||"",ALL=[];
function $(i){return document.getElementById(i)}
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return{"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]})}
function api(op,body){return fetch("/admin/api/"+op,{method:"POST",headers:{"Authorization":"Bearer "+PW,"Content-Type":"application/json"},body:JSON.stringify(body||{})}).then(function(r){if(r.status==401)throw new Error("Wrong password");return r.json()})}
function load(){return api("list").then(function(d){ALL=d.licenses;$("login").style.display="none";$("app").style.display="block";sessionStorage.setItem("pw",PW);draw()}).catch(function(e){$("err").textContent=e.message;$("login").style.display="block";$("app").style.display="none"})}
function fmt(t){return new Date(t).toLocaleString()}
function status(l){var n=Date.now();if(l.revoked)return["Expired by admin","ex"];if(l.expires&&n>l.expires)return["Expired","ex"];if(!l.activated)return["Unused","un"];return["Active","ok"]}
function draw(){var q=$("q").value.toLowerCase(),h="";
ALL.filter(function(l){return (l.key+" "+l.note).toLowerCase().indexOf(q)>=0}).forEach(function(l){var s=status(l);
var exp=l.days===0?"Lifetime":(l.expires?"Expires "+fmt(l.expires):l.days+" days from first use");
h+='<div class="card"><div class="key">'+esc(l.key)+'</div><div class="m"><span class="b '+s[1]+'">'+s[0]+'</span> '+esc(l.note)+'</div><div class="m">'+exp+' &middot; Devices '+l.devices+'/'+l.max+'</div><div class="row">'
+'<button class="s" data-a="copy" data-k="'+esc(l.key)+'">Copy</button>'
+(l.revoked?'<button class="s" data-a="restore" data-k="'+esc(l.key)+'">Restore</button>':'<button class="s d" data-a="revoke" data-k="'+esc(l.key)+'">Expire now</button>')
+'<button class="s" data-a="extend" data-k="'+esc(l.key)+'">+30 days</button>'
+'<button class="s" data-a="reset" data-k="'+esc(l.key)+'">Reset devices</button>'
+'<button class="s d" data-a="delete" data-k="'+esc(l.key)+'">Delete</button></div></div>'});
$("list").innerHTML=h||'<div class="m">No keys yet</div>'}
$("go").onclick=function(){PW=$("pw").value;load()};
$("q").oninput=draw;
$("mk").onclick=function(){api("create",{note:$("note").value,days:$("days").value,max_devices:$("dev").value,count:$("cnt").value}).then(function(d){$("out").textContent=d.keys.join(String.fromCharCode(10));load()})};
$("list").onclick=function(e){var a=e.target.getAttribute("data-a"),k=e.target.getAttribute("data-k");if(!a)return;
if(a=="copy"){navigator.clipboard.writeText(k);e.target.textContent="Copied";return}
if((a=="delete"||a=="revoke")&&!confirm(a+" "+k+"?"))return;
api(a,{license_key:k,days:30}).then(load)};
if(PW)load();
</script></body></html>`;

if (typeof Deno !== "undefined" && Deno.serve && !Deno.env.get("VIDRO_TEST")) {
  const kv = await Deno.openKv();
  Deno.serve((req) => handle(kv, req));
}
