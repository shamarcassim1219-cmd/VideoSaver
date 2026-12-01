// Vidro license server - Cloudflare Workers + D1 (free). Single file.
// Bindings: DB (D1).  Secrets: ADMIN_PASSWORD, SIGNING_KEY (private JWK json)

const DAY = 86400000;
const ALPHA = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const J = (o, s = 200) =>
  new Response(JSON.stringify(o), {
    status: s,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
const norm = (k) => String(k || "").trim().toUpperCase();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const first = (db, sql, ...a) => db.prepare(sql).bind(...a).first();
const run = (db, sql, ...a) => db.prepare(sql).bind(...a).run();

function genKey() {
  const b = crypto.getRandomValues(new Uint8Array(16));
  let s = "";
  for (const x of b) s += ALPHA[x % 32];
  return "VID-" + s.match(/.{4}/g).join("-");
}

let sk, skSrc;
async function sign(env, str) {
  if (!sk || skSrc !== env.SIGNING_KEY) {
    skSrc = env.SIGNING_KEY;
    sk = await crypto.subtle.importKey(
      "jwk", JSON.parse(env.SIGNING_KEY),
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
async function isAdmin(req, env) {
  const h = req.headers.get("authorization") || "";
  if (!env.ADMIN_PASSWORD || !h.startsWith("Bearer ")) return false;
  const a = await sha(h.slice(7)), b = await sha(env.ADMIN_PASSWORD);
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i];
  return d === 0;
}

async function activate(req, env) {
  const DB = env.DB;
  let b;
  try { b = await req.json(); } catch { return J({ ok: false, code: "bad", error: "Bad request" }, 400); }
  const key = norm(b.key);
  const dev = String(b.device || "").slice(0, 80);
  if (!key || !dev) return J({ ok: false, code: "bad", error: "Missing key or device" }, 400);

  const row = await first(DB, "SELECT * FROM licenses WHERE license_key = ?", key);
  if (!row) return J({ ok: false, code: "invalid", error: "Invalid license key" });
  if (row.revoked) return J({ ok: false, code: "revoked", error: "This key has been expired by the admin" });

  const now = Date.now();
  let exp = row.expires_at;
  if (row.days > 0 && exp == null) {
    exp = now + row.days * DAY;
    await run(DB, "UPDATE licenses SET activated_at = ?, expires_at = ? WHERE license_key = ?", now, exp, key);
  } else if (row.activated_at == null) {
    await run(DB, "UPDATE licenses SET activated_at = ? WHERE license_key = ?", now, key);
  }
  if (exp != null && now > exp) return J({ ok: false, code: "expired", error: "This key has expired" });

  const known = await first(DB, "SELECT 1 AS x FROM devices WHERE license_key = ? AND device = ?", key, dev);
  if (known) {
    await run(DB, "UPDATE devices SET last_seen = ? WHERE license_key = ? AND device = ?", now, key, dev);
  } else {
    const c = await first(DB, "SELECT COUNT(*) AS n FROM devices WHERE license_key = ?", key);
    if (c.n >= row.max_devices) {
      return J({ ok: false, code: "devices", error: "This key is already used on the maximum number of devices" });
    }
    await run(DB, "INSERT INTO devices (license_key, device, first_seen, last_seen) VALUES (?, ?, ?, ?)", key, dev, now, now);
  }
  const payload = JSON.stringify({ k: key, d: dev, exp: exp || 0, t: now });
  return J({ ok: true, payload, sig: await sign(env, payload) });
}

async function admin(op, req, env) {
  const DB = env.DB;
  let b = {};
  try { b = await req.json(); } catch { /* empty */ }
  const key = norm(b.license_key);
  const done = () => J({ ok: true });
  switch (op) {
    case "list": {
      const { results } = await DB.prepare(
        "SELECT l.*, (SELECT COUNT(*) FROM devices d WHERE d.license_key = l.license_key) AS devices " +
        "FROM licenses l ORDER BY created_at DESC LIMIT 1000").all();
      return J({
        licenses: results.map((r) => ({
          key: r.license_key, note: r.note, days: r.days, max: r.max_devices, created: r.created_at,
          activated: r.activated_at, expires: r.expires_at, revoked: !!r.revoked, devices: r.devices,
        })),
      });
    }
    case "create": {
      const days = Math.max(0, Math.min(3650, parseInt(b.days, 10) || 0));
      const max = Math.max(1, Math.min(100, parseInt(b.max_devices, 10) || 1));
      const count = Math.max(1, Math.min(50, parseInt(b.count, 10) || 1));
      const note = String(b.note || "").slice(0, 80);
      const keys = [];
      for (let i = 0; i < count; i++) {
        const k = genKey();
        await run(DB, "INSERT INTO licenses (license_key, note, days, max_devices, created_at) VALUES (?, ?, ?, ?, ?)",
          k, note, days, max, Date.now());
        keys.push(k);
      }
      return J({ keys });
    }
    case "revoke": await run(DB, "UPDATE licenses SET revoked = 1 WHERE license_key = ?", key); return done();
    case "restore": await run(DB, "UPDATE licenses SET revoked = 0 WHERE license_key = ?", key); return done();
    case "reset": await run(DB, "DELETE FROM devices WHERE license_key = ?", key); return done();
    case "delete":
      await run(DB, "DELETE FROM devices WHERE license_key = ?", key);
      await run(DB, "DELETE FROM licenses WHERE license_key = ?", key);
      return done();
    case "extend": {
      const add = Math.max(1, Math.min(3650, parseInt(b.days, 10) || 0));
      const row = await first(DB, "SELECT * FROM licenses WHERE license_key = ?", key);
      if (!row) return J({ error: "Not found" }, 404);
      if (row.days === 0) return J({ error: "Lifetime key" }, 400);
      if (row.expires_at == null) await run(DB, "UPDATE licenses SET days = days + ? WHERE license_key = ?", add, key);
      else await run(DB, "UPDATE licenses SET expires_at = ? WHERE license_key = ?",
        Math.max(row.expires_at, Date.now()) + add * DAY, key);
      return done();
    }
    default: return J({ error: "Not found" }, 404);
  }
}

export default {
  async fetch(req, env) {
    const p = new URL(req.url).pathname;
    if (req.method === "GET" && p === "/admin") {
      return new Response(ADMIN_HTML, {
        headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store",
          "x-frame-options": "DENY", "x-robots-tag": "noindex" },
      });
    }
    if (req.method === "POST" && p === "/api/activate") return activate(req, env);
    if (req.method === "POST" && p.startsWith("/admin/api/")) {
      if (!(await isAdmin(req, env))) { await sleep(500); return J({ error: "Unauthorized" }, 401); }
      return admin(p.slice("/admin/api/".length), req, env);
    }
    if (p === "/") return new Response("Vidro license server");
    return J({ error: "Not found" }, 404);
  },
};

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
