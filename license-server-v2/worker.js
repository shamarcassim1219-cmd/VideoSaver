// Vidro license server - Cloudflare Workers + D1 (free). Single file.
// Bindings: DB (D1).  Secrets: ADMIN_PASSWORD, SIGNING_KEY (private JWK json)
//
// v2.1: keys can last from 1 HOUR upwards, "recovery codes" for customers who reset/changed
// their phone, and the database tables are created / upgraded automatically on first request.

const MIN = 60000;
const DAY = 86400000;
const MAX_MIN = 3650 * 1440;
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

function rand(n) {
  const b = crypto.getRandomValues(new Uint8Array(n));
  let s = "";
  for (const x of b) s += ALPHA[x % 32];
  return s;
}
const genKey = () => "VID-" + rand(16).match(/.{4}/g).join("-");
const REQ_TTL = 7 * DAY;
const num8 = () => { const b = crypto.getRandomValues(new Uint32Array(1))[0] % 100000000; return String(b).padStart(8, "0"); };
const digits = (c) => String(c || "").replace(/\D/g, "");
const genRecovery = () => { const s = rand(8); return "REC-" + s.slice(0, 4) + "-" + s.slice(4); };

// ---- database: create / upgrade automatically (no manual SQL needed) ----
let schemaReady;
function ensureSchema(DB) {
  if (!schemaReady) {
    schemaReady = (async () => {
      await DB.batch([
        DB.prepare("CREATE TABLE IF NOT EXISTS licenses (license_key TEXT PRIMARY KEY, note TEXT NOT NULL DEFAULT '', days INTEGER NOT NULL DEFAULT 30, max_devices INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL, activated_at INTEGER, expires_at INTEGER, revoked INTEGER NOT NULL DEFAULT 0, duration_min INTEGER)"),
        DB.prepare("CREATE TABLE IF NOT EXISTS devices (license_key TEXT NOT NULL, device TEXT NOT NULL, first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL, PRIMARY KEY (license_key, device))"),
        DB.prepare("CREATE TABLE IF NOT EXISTS requests (code TEXT PRIMARY KEY, license_key TEXT NOT NULL, device TEXT NOT NULL, created_at INTEGER NOT NULL)"),
        DB.prepare("CREATE TABLE IF NOT EXISTS recovery (code TEXT PRIMARY KEY, license_key TEXT NOT NULL, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, used_at INTEGER, used_device TEXT)"),
      ]);
      const cols = (await DB.prepare("PRAGMA table_info(licenses)").all()).results.map((r) => r.name);
      if (!cols.includes("duration_min")) {
        try { await DB.prepare("ALTER TABLE licenses ADD COLUMN duration_min INTEGER").run(); } catch { /* raced */ }
      }
    })().catch((e) => { schemaReady = null; throw e; });
  }
  return schemaReady;
}

// Validity of a key in minutes (0 = lifetime). Old rows only have `days`.
const durMin = (r) => (r.duration_min != null ? r.duration_min : (r.days || 0) * 1440);

// Reads {amount, unit:"hour"|"day"|"lifetime"} (or the old {days}). Returns minutes, 0 = lifetime, null = invalid.
function parseDuration(b) {
  if (b.unit === "lifetime") return 0;
  if (b.amount != null && (b.unit === "hour" || b.unit === "day")) {
    const n = Number(b.amount);
    if (!(n > 0)) return null;
    return Math.max(60, Math.min(MAX_MIN, Math.round(n * (b.unit === "hour" ? 60 : 1440))));
  }
  if (b.days != null) {
    const d = parseInt(b.days, 10) || 0;
    return d <= 0 ? 0 : Math.min(3650, d) * 1440;
  }
  return null;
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

// ---- app endpoint ----
async function activate(req, env) {
  const DB = env.DB;
  let b;
  try { b = await req.json(); } catch { return J({ ok: false, code: "bad", error: "Bad request" }, 400); }
  let key = norm(b.key);
  const recCode = norm(b.recovery);
  const dev = String(b.device || "").slice(0, 80);
  if (!dev || (!key && !recCode)) return J({ ok: false, code: "bad", error: "Missing key or device" }, 400);
  await ensureSchema(DB);

  const now = Date.now();
  let rec = null;
  if (recCode) {
    rec = await first(DB, "SELECT * FROM recovery WHERE code = ? AND used_at IS NULL AND expires_at > ?", recCode, now);
    if (!rec) {
      await sleep(400);
      return J({ ok: false, code: "recovery", error: "Recovery code is wrong, already used or expired. Ask support for a new one." });
    }
    key = rec.license_key;
  }

  const row = await first(DB, "SELECT * FROM licenses WHERE license_key = ?", key);
  if (!row) return J({ ok: false, code: "invalid", error: "Invalid license key" });
  if (row.revoked) return J({ ok: false, code: "revoked", error: "This key was expired by the admin. Contact support for a new key." });

  const dur = durMin(row);
  let exp = row.expires_at;
  if (dur > 0 && exp == null) {
    exp = now + dur * MIN;
    await run(DB, "UPDATE licenses SET activated_at = ?, expires_at = ? WHERE license_key = ?", now, exp, key);
  } else if (row.activated_at == null) {
    await run(DB, "UPDATE licenses SET activated_at = ? WHERE license_key = ?", now, key);
  }
  if (exp != null && now > exp) return J({ ok: false, code: "expired", error: "This key has expired. Contact support for a new key." });

  const known = await first(DB, "SELECT 1 AS x FROM devices WHERE license_key = ? AND device = ?", key, dev);
  if (known) {
    await run(DB, "UPDATE devices SET last_seen = ? WHERE license_key = ? AND device = ?", now, key, dev);
  } else {
    // background re-check from a phone that was removed (Reset phones): sign it out, do NOT re-register it
    if (b.recheck === true && !rec) {
      return J({ ok: false, code: "reset", error: "This phone was signed out by the admin. Tap Activate to sign in again." });
    }
    const c = await first(DB, "SELECT COUNT(*) AS n FROM devices WHERE license_key = ?", key);
    if (c.n >= row.max_devices) {
      if (!rec) {
        // give the phone a random 8-digit request code the admin can use to authorize it
        await run(DB, "DELETE FROM requests WHERE created_at < ? OR (license_key = ? AND device = ?)", now - REQ_TTL, key, dev);
        let req = num8();
        for (let i = 0; i < 5; i++) {
          if (!(await first(DB, "SELECT 1 AS x FROM requests WHERE code = ?", req))) break;
          req = num8();
        }
        await run(DB, "INSERT INTO requests (code, license_key, device, created_at) VALUES (?, ?, ?, ?)", req, key, dev, now);
        return J({ ok: false, code: "devices", req, error: "This key is linked to another device. If you reset or changed your phone, contact support." });
      }
      // recovery code: free the least recently used slot for this phone
      await run(DB, "DELETE FROM devices WHERE license_key = ? AND device = (SELECT device FROM devices WHERE license_key = ? ORDER BY last_seen ASC LIMIT 1)", key, key);
    }
    await run(DB, "INSERT INTO devices (license_key, device, first_seen, last_seen) VALUES (?, ?, ?, ?)", key, dev, now, now);
  }
  if (rec) await run(DB, "UPDATE recovery SET used_at = ?, used_device = ? WHERE code = ?", now, dev, rec.code);

  const payload = JSON.stringify({ k: key, d: dev, exp: exp || 0, t: now });
  return J({ ok: true, payload, sig: await sign(env, payload) });
}

// ---- admin endpoints ----
async function admin(op, req, env) {
  const DB = env.DB;
  await ensureSchema(DB);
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
        now: Date.now(),
        licenses: results.map((r) => ({
          key: r.license_key, note: r.note, mins: durMin(r), max: r.max_devices, created: r.created_at,
          activated: r.activated_at, expires: r.expires_at, revoked: !!r.revoked, devices: r.devices,
        })),
      });
    }
    case "info": {
      const r = await first(DB, "SELECT * FROM licenses WHERE license_key = ?", key);
      if (!r) return J({ error: "Key not found" }, 404);
      const { results } = await DB.prepare(
        "SELECT device, first_seen, last_seen FROM devices WHERE license_key = ? ORDER BY last_seen DESC").bind(key).all();
      return J({
        now: Date.now(),
        license: {
          key: r.license_key, note: r.note, mins: durMin(r), max: r.max_devices, created: r.created_at,
          activated: r.activated_at, expires: r.expires_at, revoked: !!r.revoked, devices: results.length,
        },
        devices: results,
      });
    }
    case "create": {
      const mins = parseDuration(b);
      if (mins == null) return J({ error: "Bad duration" }, 400);
      const max = Math.max(1, Math.min(100, parseInt(b.max_devices, 10) || 1));
      const count = Math.max(1, Math.min(50, parseInt(b.count, 10) || 1));
      const note = String(b.note || "").slice(0, 80);
      const keys = [];
      for (let i = 0; i < count; i++) {
        const k = genKey();
        await run(DB,
          "INSERT INTO licenses (license_key, note, days, duration_min, max_devices, created_at) VALUES (?, ?, ?, ?, ?, ?)",
          k, note, Math.ceil(mins / 1440), mins, max, Date.now());
        keys.push(k);
      }
      return J({ keys });
    }
    case "revoke": await run(DB, "UPDATE licenses SET revoked = 1 WHERE license_key = ?", key); return done();
    case "restore": await run(DB, "UPDATE licenses SET revoked = 0 WHERE license_key = ?", key); return done();
    case "reset": await run(DB, "DELETE FROM devices WHERE license_key = ?", key); return done();
    case "delete":
      await run(DB, "DELETE FROM devices WHERE license_key = ?", key);
      await run(DB, "DELETE FROM recovery WHERE license_key = ?", key);
      await run(DB, "DELETE FROM licenses WHERE license_key = ?", key);
      return done();
    case "extend": {
      const add = parseDuration(b);
      if (!add) return J({ error: "Bad duration" }, 400);
      const row = await first(DB, "SELECT * FROM licenses WHERE license_key = ?", key);
      if (!row) return J({ error: "Not found" }, 404);
      const cur = durMin(row);
      if (cur === 0) return J({ error: "Lifetime key" }, 400);
      if (row.expires_at == null) {
        await run(DB, "UPDATE licenses SET duration_min = ?, days = ? WHERE license_key = ?",
          cur + add, Math.ceil((cur + add) / 1440), key);
      } else {
        await run(DB, "UPDATE licenses SET expires_at = ? WHERE license_key = ?",
          Math.max(row.expires_at, Date.now()) + add * MIN, key);
      }
      return done();
    }
    case "request": {
      const rq = await first(DB, "SELECT * FROM requests WHERE code = ? AND created_at > ?", digits(b.code), Date.now() - REQ_TTL);
      if (!rq) return J({ error: "Request code not found or too old. Ask the customer to tap Activate again for a new one." }, 404);
      const r = await first(DB, "SELECT * FROM licenses WHERE license_key = ?", rq.license_key);
      if (!r) return J({ error: "Key not found" }, 404);
      return J({
        now: Date.now(), code: rq.code, device: rq.device,
        license: {
          key: r.license_key, note: r.note, mins: durMin(r), max: r.max_devices, created: r.created_at,
          activated: r.activated_at, expires: r.expires_at, revoked: !!r.revoked,
          devices: (await first(DB, "SELECT COUNT(*) AS n FROM devices WHERE license_key = ?", r.license_key)).n,
        },
      });
    }
    case "authorize": {
      // admin adds a customer's phone to a key (by Device ID, or by the 8-digit request code from the app).
      // Frees the oldest slot if full.
      let dev = String(b.device || "").trim().toLowerCase().slice(0, 80);
      let key = norm(b.license_key);
      if (b.code) {
        const rq = await first(DB, "SELECT * FROM requests WHERE code = ? AND created_at > ?", digits(b.code), Date.now() - REQ_TTL);
        if (!rq) return J({ error: "Request code not found or too old" }, 404);
        dev = rq.device; key = rq.license_key;
      }
      if (!dev) return J({ error: "Device ID missing" }, 400);
      const row = await first(DB, "SELECT * FROM licenses WHERE license_key = ?", key);
      if (!row) return J({ error: "Key not found" }, 404);
      const now = Date.now();
      const known = await first(DB, "SELECT 1 AS x FROM devices WHERE license_key = ? AND device = ?", key, dev);
      if (!known) {
        const c = await first(DB, "SELECT COUNT(*) AS n FROM devices WHERE license_key = ?", key);
        if (c.n >= row.max_devices) {
          await run(DB, "DELETE FROM devices WHERE license_key = ? AND device = (SELECT device FROM devices WHERE license_key = ? ORDER BY last_seen ASC LIMIT 1)", key, key);
        }
        await run(DB, "INSERT INTO devices (license_key, device, first_seen, last_seen) VALUES (?, ?, ?, ?)", key, dev, now, now);
      }
      await run(DB, "DELETE FROM requests WHERE license_key = ? AND device = ?", key, dev);
      return J({ ok: true, key });
    }
    case "recovery": {
      const row = await first(DB, "SELECT license_key FROM licenses WHERE license_key = ?", key);
      if (!row) return J({ error: "Key not found" }, 404);
      const hours = Math.max(1, Math.min(168, parseInt(b.hours, 10) || 48));
      await run(DB, "DELETE FROM recovery WHERE license_key = ? AND used_at IS NULL", key);
      const code = genRecovery(), now = Date.now();
      await run(DB, "INSERT INTO recovery (code, license_key, created_at, expires_at) VALUES (?, ?, ?, ?)",
        code, key, now, now + hours * 3600000);
      return J({ code, expires: now + hours * 3600000 });
    }
    default: return J({ error: "Not found" }, 404);
  }
}

export default {
  async fetch(req, env) {
    const p = new URL(req.url).pathname;
    try {
      if (req.method === "GET" && p === "/admin") {
        return new Response(ADMIN_HTML, {
          headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store",
            "x-frame-options": "DENY", "x-robots-tag": "noindex" },
        });
      }
      if (req.method === "POST" && p === "/api/activate") return await activate(req, env);
      if (req.method === "POST" && p.startsWith("/admin/api/")) {
        if (!(await isAdmin(req, env))) { await sleep(500); return J({ error: "Unauthorized" }, 401); }
        return await admin(p.slice("/admin/api/".length), req, env);
      }
      if (p === "/") return new Response("Vidro license server");
      return J({ error: "Not found" }, 404);
    } catch (e) {
      // always answer with JSON so the app / admin panel can show a real reason
      return J({ ok: false, code: "server", error: "Server error: " + (e && e.message ? e.message : e) }, 500);
    }
  },
};

// String.raw keeps the backslashes of the regular expressions below. No backticks or dollar-brace inside!
const ADMIN_HTML = String.raw`<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="dark light">
<title>Vidro Licenses</title>
<style>
:root{--bg:#0b0d12;--card:#14171e;--line:#232834;--tx:#e8eaf0;--mut:#8a94a8;--in:#0f1218;--pri:#3d7bff;--okc:#4ade80;--okb:#12301f;--bad:#ff6b78;--badb:#3a1a20;--wrn:#ffb547;--wrnb:#3a2a10;--unc:#aab4c8;--unb:#232834}
@media (prefers-color-scheme:light){:root{--bg:#f3f5f9;--card:#fff;--line:#e0e4ec;--tx:#141821;--mut:#667085;--in:#f6f8fb;--okc:#117a3c;--okb:#dcf5e6;--bad:#c4263a;--badb:#fde4e7;--wrn:#9a5b00;--wrnb:#fff0d6;--unc:#475066;--unb:#e8ecf3}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--tx);font:15px/1.4 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
.wrap{max-width:780px;margin:0 auto;padding:14px 14px 60px}
header{display:flex;align-items:center;gap:12px;margin:6px 0 16px}
.logo{width:42px;height:42px;border-radius:12px;background:linear-gradient(135deg,#3d7bff,#8a4dff);display:grid;place-items:center;font-weight:800;font-size:22px;color:#fff}
h1{font-size:19px;margin:0}h2{font-size:15px;margin:0 0 10px}.sub{margin:0;color:var(--mut);font-size:13px}
header button{margin-left:auto}
.card{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:14px;margin-bottom:12px}
input,select,textarea,button{font:inherit;color:var(--tx);border-radius:10px;border:1px solid var(--line);background:var(--in);padding:10px 12px;min-width:0}
textarea{width:100%;min-height:84px;resize:vertical;font:13px ui-monospace,monospace}
button{cursor:pointer;background:var(--unb);border:0;font-weight:600}
button.pri{background:var(--pri);color:#fff}
button.bad{background:var(--badb);color:var(--bad)}
button.sm{padding:7px 11px;font-size:13px}
button:active{transform:scale(.97)}
label{display:block;font-size:12px;color:var(--mut);font-weight:600}
label>input,label>select{display:block;width:100%;margin-top:4px;font-weight:400;color:var(--tx)}
.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;margin:10px 0}
.grid .w2{grid-column:span 2}.grid .w3{grid-column:span 3}
.two{display:grid;grid-template-columns:1fr 1.2fr;gap:8px;margin-top:4px}.two>*{margin:0!important}
.chips{display:flex;gap:6px;flex-wrap:wrap}
.chip{padding:7px 12px;border-radius:99px;background:var(--unb);font-size:13px;font-weight:600;border:1px solid transparent}
.chip.on{background:var(--pri);color:#fff}
.stats{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;margin-bottom:12px}
.stat{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:10px;text-align:center}
.stat b{display:block;font-size:20px}.stat span{font-size:11px;color:var(--mut);text-transform:uppercase;letter-spacing:.04em}
.bar{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px;align-items:center}
.bar input{flex:1;min-width:140px}
.key{font:700 15px ui-monospace,monospace;word-break:break-all;letter-spacing:.02em}
.top{display:flex;gap:8px;align-items:flex-start;justify-content:space-between}
.b{display:inline-block;padding:3px 10px;border-radius:99px;font-size:12px;font-weight:700;white-space:nowrap}
.ok{background:var(--okb);color:var(--okc)}.ex{background:var(--badb);color:var(--bad)}.un{background:var(--unb);color:var(--unc)}.wn{background:var(--wrnb);color:var(--wrn)}
.m{color:var(--mut);font-size:13px;margin:6px 0}
.row{display:flex;gap:6px;flex-wrap:wrap;align-items:center;margin-top:10px}
.row select{padding:7px 8px;font-size:13px}
.made{margin-top:10px;padding:10px;border-radius:12px;background:var(--in);border:1px dashed var(--line)}
.made .key{display:flex;justify-content:space-between;gap:8px;align-items:center;margin:4px 0}
.code{font:800 24px ui-monospace,monospace;letter-spacing:.08em;color:var(--pri);margin:6px 0}
pre{white-space:pre-wrap;margin:6px 0;font:13px ui-monospace,monospace;color:var(--mut)}
.dev{font:12px ui-monospace,monospace;color:var(--mut);word-break:break-all;margin:3px 0}
#toast{position:fixed;left:50%;bottom:22px;transform:translateX(-50%);background:#000c;color:#fff;padding:9px 16px;border-radius:99px;font-size:14px;opacity:0;pointer-events:none;transition:opacity .2s}
#toast.on{opacity:1}
[hidden]{display:none!important}
@media (max-width:520px){.stats{grid-template-columns:repeat(2,1fr)}.grid{grid-template-columns:1fr 1fr}.grid .w3{grid-column:span 2}}
</style></head><body><div class="wrap">
<header><div class="logo">V</div><div><h1>Vidro Licenses</h1><p class="sub">Admin panel</p></div><button id="logout" class="sm" hidden>Log out</button></header>

<section id="login" class="card"><h2>Admin login</h2>
<div style="display:flex;gap:8px"><input id="pw" type="password" placeholder="Admin password" style="flex:1"><button id="go" class="pri">Login</button></div>
<div id="err" class="m" style="color:var(--bad)"></div></section>

<div id="app" hidden>
<div class="stats" id="stats"></div>

<section class="card"><h2>New key</h2>
<div class="chips" id="chips"></div>
<div class="grid">
<label class="w2">Duration<div class="two"><input id="amt" type="number" min="1" value="30"><select id="unit"><option value="hour">Hours</option><option value="day" selected>Days</option><option value="lifetime">Lifetime</option></select></div></label>
<label>Devices<input id="dev" type="number" min="1" value="1"></label>
<label class="w2">Note (customer)<input id="note" placeholder="optional"></label>
<label>How many<input id="cnt" type="number" min="1" max="50" value="1"></label>
</div>
<div class="m" id="hint"></div>
<button id="mk" class="pri">Generate key</button>
<div id="made" class="made" hidden></div></section>

<section class="card"><h2>Support: phone reset / new phone</h2>
<div class="m">The customer sends the <b>8-digit request code</b> shown in the app. Paste it here and tap <b>Find customer</b>, then <b>Authorize this phone</b>. They tap Activate in the app and are in.<br>(You can also paste a Device ID or a key instead.)</div>
<textarea id="sup" placeholder="8-digit request code, e.g. 4821 3907"></textarea>
<label style="margin-top:8px">Key (only needed with a Device ID)<input id="supkey" placeholder="VID-XXXX-XXXX-XXXX-XXXX"></label>
<div class="row"><button id="find" class="pri">Find customer</button></div>
<div id="supres"></div></section>

<div class="bar" id="tabs"></div>
<div class="bar"><input id="q" placeholder="Search key or note"><button id="refresh" class="sm">Refresh</button></div>
<div id="list"></div>
</div>
</div><div id="toast"></div>
<script>
var PW=sessionStorage.getItem("pw")||"",ALL=[],TAB="all",NOW=Date.now(),SKEW=0;
var PRESETS=[["1 hour",1,"hour"],["3 hours",3,"hour"],["6 hours",6,"hour"],["12 hours",12,"hour"],["1 day",1,"day"],["7 days",7,"day"],["30 days",30,"day"],["90 days",90,"day"],["1 year",365,"day"],["Lifetime",0,"lifetime"]];
function $(i){return document.getElementById(i)}
function esc(s){return String(s==null?"":s).replace(/[&<>"]/g,function(c){return{"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]})}
function toast(t){var e=$("toast");e.textContent=t;e.className="on";clearTimeout(toast.t);toast.t=setTimeout(function(){e.className=""},1800)}
function copy(t){try{navigator.clipboard.writeText(t).then(function(){toast("Copied")},fb)}catch(e){fb()}function fb(){var a=document.createElement("textarea");a.value=t;document.body.appendChild(a);a.select();try{document.execCommand("copy");toast("Copied")}catch(e){}a.remove()}}
function api(op,body){return fetch("/admin/api/"+op,{method:"POST",headers:{"Authorization":"Bearer "+PW,"Content-Type":"application/json"},body:JSON.stringify(body||{})}).then(function(r){if(r.status==401)throw new Error("Wrong password");return r.json()}).then(function(d){if(d.error)throw new Error(d.error);return d})}
function now(){return Date.now()+SKEW}
function fmt(t){return new Date(t).toLocaleString([], {dateStyle:"medium",timeStyle:"short"})}
function left(ms){var m=Math.floor(ms/60000),d=Math.floor(m/1440),h=Math.floor(m%1440/60);m=m%60;if(d>=2)return d+"d "+h+"h";if(d>=1||h>=1)return (d*24+h)+"h "+m+"m";return Math.max(m,1)+"m"}
function dur(mins){if(!mins)return "Lifetime";if(mins%1440===0){var d=mins/1440;return d+(d==1?" day":" days")}var h=Math.round(mins/60);return h+(h==1?" hour":" hours")}
function status(l){var n=now();if(l.revoked)return["Expired by admin","ex"];if(l.expires&&n>l.expires)return["Expired","ex"];if(!l.activated)return["Unused","un"];if(l.expires&&l.expires-n<3600000)return["Ending soon","wn"];return["Active","ok"]}
function timeLine(l){var n=now();if(l.revoked)return"Locked. Customer sees: key expired.";if(!l.mins)return"Lifetime";if(l.expires)return n>l.expires?"Expired "+left(n-l.expires)+" ago":"Ends in "+left(l.expires-n)+" ("+fmt(l.expires)+")";return"Starts at first login, lasts "+dur(l.mins)}

function login(ok){$("login").hidden=ok;$("app").hidden=!ok;$("logout").hidden=!ok}
function load(){return api("list").then(function(d){ALL=d.licenses;SKEW=d.now-Date.now();sessionStorage.setItem("pw",PW);login(true);draw()}).catch(function(e){if(/password/i.test(e.message)){$("err").textContent=e.message;login(false)}else toast(e.message)})}

function draw(){
var n=now(),c={all:ALL.length,active:0,unused:0,expired:0};
ALL.forEach(function(l){var s=status(l)[1];if(s=="ex")c.expired++;else if(s=="un")c.unused++;else c.active++});
$("stats").innerHTML=[["Total",c.all],["Active",c.active],["Unused",c.unused],["Expired",c.expired]].map(function(x){return'<div class="stat"><b>'+x[1]+'</b><span>'+x[0]+'</span></div>'}).join("");
$("tabs").innerHTML=["all","active","unused","expired"].map(function(t){return'<button class="chip'+(TAB==t?" on":"")+'" data-tab="'+t+'">'+t[0].toUpperCase()+t.slice(1)+' ('+c[t]+')</button>'}).join("");
var q=$("q").value.toLowerCase(),h="";
ALL.filter(function(l){var s=status(l)[1],t=(s=="ex"?"expired":s=="un"?"unused":"active");return(TAB=="all"||TAB==t)&&(l.key+" "+l.note).toLowerCase().indexOf(q)>=0}).forEach(function(l){var s=status(l),k=esc(l.key);
h+='<div class="card"><div class="top"><div><div class="key">'+k+'</div><div class="m" style="margin:2px 0 0">'+esc(l.note||"No note")+'</div></div><span class="b '+s[1]+'">'+s[0]+'</span></div>'
+'<div class="m">'+timeLine(l)+'</div><div class="m">Phones '+l.devices+'/'+l.max+' &middot; Created '+fmt(l.created)+'</div>'
+'<div class="row"><button class="sm" data-a="copy" data-k="'+k+'">Copy</button>'
+(l.revoked?'<button class="sm" data-a="restore" data-k="'+k+'">Restore</button>':'<button class="sm bad" data-a="revoke" data-k="'+k+'">Expire now</button>')
+'<button class="sm" data-a="recovery" data-k="'+k+'">Recovery code</button>'
+'<button class="sm" data-a="reset" data-k="'+k+'">Reset phones</button></div>'
+(l.mins?'<div class="row"><select id="x_'+k+'"><option value="1h">+1 hour</option><option value="6h">+6 hours</option><option value="12h">+12 hours</option><option value="1d" selected>+1 day</option><option value="7d">+7 days</option><option value="30d">+30 days</option></select><button class="sm" data-a="extend" data-k="'+k+'">Add time</button><button class="sm bad" data-a="delete" data-k="'+k+'" style="margin-left:auto">Delete</button></div>':'<div class="row"><button class="sm bad" data-a="delete" data-k="'+k+'" style="margin-left:auto">Delete</button></div>')
+'</div>'});
$("list").innerHTML=h||'<div class="m">Nothing here yet</div>'}

// ----- new key form -----
$("chips").innerHTML=PRESETS.map(function(p,i){return'<button class="chip" data-p="'+i+'">'+p[0]+'</button>'}).join("");
function hint(){var u=$("unit").value,a=Number($("amt").value)||0;$("amt").disabled=u=="lifetime";
$("hint").textContent=u=="lifetime"?"Never expires.":(u=="hour"&&a<1?"Minimum is 1 hour.":"Clock starts when the customer first logs in. Lasts "+(a||0)+(u=="hour"?" hour(s).":" day(s)."))}
$("chips").onclick=function(e){var i=e.target.getAttribute("data-p");if(i==null)return;var p=PRESETS[i];$("amt").value=p[1]||1;$("unit").value=p[2];hint();Array.prototype.forEach.call($("chips").children,function(c){c.className="chip"+(c.getAttribute("data-p")==i?" on":"")})};
$("amt").oninput=hint;$("unit").onchange=hint;hint();
$("mk").onclick=function(){api("create",{note:$("note").value,amount:$("amt").value,unit:$("unit").value,max_devices:$("dev").value,count:$("cnt").value}).then(function(d){
var h="";d.keys.forEach(function(k){h+='<div class="key"><span>'+esc(k)+'</span><button class="sm" data-a="copy" data-k="'+esc(k)+'">Copy</button></div>'});
if(d.keys.length>1)h+='<div class="row"><button class="sm" data-a="copyall" data-k="'+esc(d.keys.join("\n"))+'">Copy all</button></div>';
$("made").innerHTML=h;$("made").hidden=false;load()}).catch(function(e){toast(e.message)})};

// ----- support -----
function recoveryBox(key,r){var msg="Your Vidro recovery code: "+r.code+"\nOpen the app, paste this code in the box and tap Activate.\nValid until "+fmt(r.expires)+", works once.";
return'<div class="made"><div class="m">Recovery code for <b>'+esc(key)+'</b></div><div class="code">'+esc(r.code)+'</div><pre>'+esc(msg)+'</pre><div class="row"><button class="sm pri" data-a="copyall" data-k="'+esc(msg)+'">Copy reply</button><button class="sm" data-a="copy" data-k="'+esc(r.code)+'">Copy code only</button></div></div>'}
function makeRecovery(key){return api("recovery",{license_key:key,hours:48}).then(function(r){$("supres").innerHTML=recoveryBox(key,r);$("supres").scrollIntoView({behavior:"smooth",block:"center"});toast("Recovery code ready")}).catch(function(e){toast(e.message)})}
function showCustomer(d,dv,code){var l=d.license,s=status(l),reg=dv&&d.devices&&d.devices.some(function(x){return x.device==dv});
var h='<div class="made"><div class="top"><div class="key">'+esc(l.key)+'</div><span class="b '+s[1]+'">'+s[0]+'</span></div><div class="m">'+esc(l.note||"No note")+' &middot; '+timeLine(l)+'</div>'
+'<div class="m">Phones '+l.devices+'/'+l.max+(code?' &middot; request code '+esc(code):(dv?(reg?' &middot; this phone is already registered':' &middot; this phone is NEW (not registered)'):''))+'</div>';
(d.devices||[]).forEach(function(x){h+='<div class="dev">'+esc(x.device)+' &middot; last seen '+fmt(x.last_seen)+'</div>'});
h+='<div class="row">'+((code||(dv&&!reg))?'<button class="sm pri" data-a="authorize" data-k="'+esc(l.key)+'" data-d="'+esc(dv||"")+'" data-c="'+esc(code||"")+'">Authorize this phone</button>':'')+'<button class="sm" data-a="recovery" data-k="'+esc(l.key)+'">Recovery code</button><button class="sm" data-a="reset" data-k="'+esc(l.key)+'">Reset phones</button>'+(l.revoked?'<button class="sm" data-a="restore" data-k="'+esc(l.key)+'">Restore key</button>':'')+'</div></div>';
$("supres").innerHTML=h}
$("find").onclick=function(){var t=$("sup").value;
if(/^\s*\d{4}[\s-]?\d{4}\s*$/.test(t)){api("request",{code:t}).then(function(d){showCustomer(d,d.device,d.code)}).catch(function(e){$("supres").innerHTML='<div class="m" style="color:var(--bad)">'+esc(e.message)+'</div>'});return}
var k=(t.match(/VID(?:-[A-Za-z0-9]{4}){4}/i)||[])[0],dv=(t.match(/\b[0-9a-f]{32}\b/i)||[])[0];
if(!k)k=($("supkey").value.match(/VID(?:-[A-Za-z0-9]{4}){4}/i)||[])[0];
if(!k){$("supres").innerHTML='<div class="m" style="color:var(--bad)">Type the customer key in the Key box (or ask them to send it).</div>';return}
k=k.toUpperCase();
api("info",{license_key:k}).then(function(d){showCustomer(d,dv&&dv.toLowerCase())}).catch(function(e){$("supres").innerHTML='<div class="m" style="color:var(--bad)">'+esc(e.message)+'</div>'})};

// ----- list actions -----
function act(e){var b=e.target.closest?e.target.closest("[data-a]"):null;if(!b)return;var a=b.getAttribute("data-a"),k=b.getAttribute("data-k");
if(a=="copy"||a=="copyall"){copy(k);return}
if(a=="recovery"){makeRecovery(k);return}
if(a=="delete"&&!confirm("Delete "+k+" for good?"))return;
if(a=="revoke"&&!confirm("Expire "+k+" now? The customer is locked out at their next check (within about 15 minutes, or when they reopen the app)."))return;
if(a=="reset"&&!confirm("Remove all registered phones from "+k+"?"))return;
var body={license_key:k};if(a=="authorize"){body.device=b.getAttribute("data-d");body.code=b.getAttribute("data-c")}
if(a=="extend"){var v=$("x_"+k).value;body.amount=parseInt(v,10);body.unit=v.slice(-1)=="h"?"hour":"day"}
api(a,body).then(function(){toast(a=="extend"?"Time added":a=="revoke"?"Key expired":a=="reset"?"Phones cleared":a=="authorize"?"Phone authorized. Customer can Activate now":a=="restore"?"Key restored":"Done");load();if(a=="authorize"&&body.code){$("supres").innerHTML='<div class="made"><b>Done.</b> Phone authorized for '+esc(k)+'. Tell the customer to tap Activate in the app.</div>'}else if((a=="reset"||a=="restore"||a=="authorize")&&$("sup").value)$("find").onclick()}).catch(function(e){toast(e.message)})}
$("list").onclick=act;$("supres").onclick=act;$("made").onclick=act;
$("tabs").onclick=function(e){var t=e.target.getAttribute("data-tab");if(t){TAB=t;draw()}};
$("q").oninput=draw;$("refresh").onclick=load;
$("go").onclick=function(){PW=$("pw").value;load()};
$("pw").onkeydown=function(e){if(e.key=="Enter")$("go").onclick()};
$("logout").onclick=function(){sessionStorage.removeItem("pw");PW="";$("pw").value="";login(false)};
if(PW)load();
</script></body></html>`;
