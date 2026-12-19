const ADMIN_HTML = String.raw`<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>VideoSaver Licenses</title>
<style>
  :root { --bg:#f5f6f8; --card:#fff; --tx:#1b1f24; --mut:#667; --pri:#1565c0; --bad:#b00020; --ok:#1b7f3b; --bd:#dde1e6; }
  @media (prefers-color-scheme: dark) {
    :root { --bg:#14171a; --card:#1e2227; --tx:#e8eaed; --mut:#9aa3ad; --pri:#4d8fe0; --bad:#ff6b81; --ok:#4cd07d; --bd:#2f353c; }
  }
  * { box-sizing: border-box; }
  body { margin:0; background:var(--bg); color:var(--tx); font:15px system-ui,sans-serif; }
  main { max-width: 980px; margin: 0 auto; padding: 16px; }
  h1 { font-size: 20px; margin: 8px 0 16px; }
  .card { background:var(--card); border:1px solid var(--bd); border-radius:10px; padding:14px; margin-bottom:16px; }
  label { display:block; font-size:12px; color:var(--mut); margin-bottom:3px; }
  input, select { width:100%; padding:9px; border:1px solid var(--bd); border-radius:6px; background:var(--bg); color:var(--tx); font:inherit; }
  .row { display:grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap:10px; align-items:end; }
  button { padding:9px 12px; border:0; border-radius:6px; background:var(--pri); color:#fff; font:inherit; cursor:pointer; }
  button.g { background:transparent; color:var(--pri); border:1px solid var(--bd); padding:5px 8px; font-size:13px; }
  button.d { color:var(--bad); }
  .tw { overflow-x:auto; }
  table { width:100%; border-collapse:collapse; font-size:13.5px; }
  th, td { text-align:left; padding:8px 6px; border-bottom:1px solid var(--bd); vertical-align:middle; white-space:nowrap; }
  code { font:13px ui-monospace,monospace; }
  .tag { padding:2px 8px; border-radius:10px; font-size:12px; border:1px solid currentColor; }
  .ok { color:var(--ok); } .bad { color:var(--bad); } .mut { color:var(--mut); }
  .acts { display:flex; gap:5px; flex-wrap:wrap; }
  #err { color:var(--bad); min-height:1.2em; margin-top:8px; }
  #new { white-space:pre-wrap; font:14px ui-monospace,monospace; }
</style>
</head>
<body>
<main>
  <h1>🔑 VideoSaver Licenses</h1>

  <div id="login" class="card">
    <label for="pw">Admin password</label>
    <div class="row"><input id="pw" type="password" autocomplete="current-password"><button id="loginBtn">Log in</button></div>
    <div id="err"></div>
  </div>

  <div id="app" hidden>
    <div class="card">
      <div class="row">
        <div><label>Note (customer name)</label><input id="note" maxlength="80"></div>
        <div><label>Valid for (days, 0 = lifetime)</label><input id="days" type="number" min="0" value="30"></div>
        <div><label>Max devices</label><input id="dev" type="number" min="1" value="1"></div>
        <div><label>How many keys</label><input id="cnt" type="number" min="1" max="50" value="1"></div>
        <div><button id="gen">Generate</button></div>
      </div>
      <div id="new"></div>
    </div>

    <div class="card">
      <div class="tw">
        <table>
          <thead><tr><th>Key</th><th>Note</th><th>Status</th><th>Expires</th><th>Devices</th><th></th></tr></thead>
          <tbody id="rows"></tbody>
        </table>
      </div>
      <div id="empty" class="mut" hidden>No keys yet.</div>
    </div>
    <button class="g" id="logout">Log out</button>
  </div>
</main>
<script>
var $ = function (id) { return document.getElementById(id); };
var pw = '';
try { pw = sessionStorage.getItem('vs_pw') || ''; } catch (e) {}

function api(path, body) {
  return fetch('/admin/api/' + path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + pw },
    body: JSON.stringify(body || {})
  }).then(function (r) {
    if (r.status === 401) { logout(true); throw new Error('Wrong password'); }
    return r.json().then(function (j) { if (!r.ok) throw new Error(j.error || r.status); return j; });
  });
}

function fmt(ms) { return ms ? new Date(ms).toLocaleString() : '-'; }

function status(l) {
  var now = Date.now();
  if (l.revoked) return ['Expired by admin', 'bad'];
  if (l.expires_at && now > l.expires_at) return ['Expired', 'bad'];
  if (!l.activated_at) return ['Not used yet', 'mut'];
  return ['Active', 'ok'];
}

function btn(text, cls, fn) {
  var b = document.createElement('button');
  b.className = 'g ' + (cls || '');
  b.textContent = text;
  b.onclick = fn;
  return b;
}

function td(tr, content) {
  var c = document.createElement('td');
  if (content instanceof Node) c.appendChild(content); else c.textContent = content;
  tr.appendChild(c);
  return c;
}

function render(list) {
  var body = $('rows');
  body.textContent = '';
  $('empty').hidden = list.length > 0;
  list.forEach(function (l) {
    var tr = document.createElement('tr');
    var code = document.createElement('code');
    code.textContent = l.license_key;
    td(tr, code);
    td(tr, l.note || '');
    var st = status(l);
    var tag = document.createElement('span');
    tag.className = 'tag ' + st[1];
    tag.textContent = st[0];
    td(tr, tag);
    td(tr, l.days === 0 ? 'Lifetime' : (l.expires_at ? fmt(l.expires_at) : l.days + ' days after first use'));
    td(tr, l.devices + ' / ' + l.max_devices);
    var acts = document.createElement('div');
    acts.className = 'acts';
    acts.appendChild(btn('Copy', '', function () {
      navigator.clipboard.writeText(l.license_key).catch(function () {});
    }));
    if (l.revoked) acts.appendChild(btn('Restore', '', function () { act('restore', l.license_key); }));
    else acts.appendChild(btn('Expire now', 'd', function () { act('revoke', l.license_key); }));
    acts.appendChild(btn('+30 days', '', function () { act('extend', l.license_key, { days: 30 }); }));
    acts.appendChild(btn('Reset devices', '', function () {
      if (confirm('Remove all registered devices of this key?')) act('reset', l.license_key);
    }));
    acts.appendChild(btn('Delete', 'd', function () {
      if (confirm('Delete this key permanently?')) act('delete', l.license_key);
    }));
    td(tr, acts);
    body.appendChild(tr);
  });
}

function act(name, key, extra) {
  var b = { license_key: key };
  for (var k in (extra || {})) b[k] = extra[k];
  api(name, b).then(load).catch(function (e) { alert(e.message); });
}

function load() {
  return api('list').then(function (j) { render(j.licenses); });
}

function show(on) { $('login').hidden = on; $('app').hidden = !on; }

function logout(silent) {
  pw = '';
  try { sessionStorage.removeItem('vs_pw'); } catch (e) {}
  show(false);
  if (silent === true) $('err').textContent = 'Wrong password';
}

$('loginBtn').onclick = function () {
  pw = $('pw').value;
  $('err').textContent = '';
  load().then(function () {
    try { sessionStorage.setItem('vs_pw', pw); } catch (e) {}
    show(true);
  }).catch(function (e) { $('err').textContent = e.message; });
};
$('pw').onkeydown = function (e) { if (e.key === 'Enter') $('loginBtn').onclick(); };
$('logout').onclick = function () { logout(); };

$('gen').onclick = function () {
  api('create', {
    note: $('note').value,
    days: parseInt($('days').value, 10) || 0,
    max_devices: parseInt($('dev').value, 10) || 1,
    count: parseInt($('cnt').value, 10) || 1
  }).then(function (j) {
    $('new').textContent = 'New key(s):\n' + j.keys.join('\n');
    return load();
  }).catch(function (e) { alert(e.message); });
};

if (pw) { load().then(function () { show(true); }).catch(function () { show(false); }); }
</script>
</body>
</html>
`;

const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // 32 chars, no 0/O/1/I
const DAY = 86400000;

const json = (obj, status = 200) =>
  new Response(JSON.stringify(obj), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

function genKey() {
  const b = crypto.getRandomValues(new Uint8Array(16));
  let s = "";
  for (const x of b) s += ALPHABET[x % 32];
  return "VS-" + s.match(/.{4}/g).join("-");
}

const normKey = (k) => String(k || "").trim().toUpperCase();

async function sha256(s) {
  return new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
}

async function safeEqual(a, b) {
  const x = await sha256(a);
  const y = await sha256(b);
  let d = 0;
  for (let i = 0; i < x.length; i++) d |= x[i] ^ y[i];
  return d === 0;
}

async function isAdmin(request, env) {
  if (!env.ADMIN_PASSWORD) return false;
  const h = request.headers.get("Authorization") || "";
  if (!h.startsWith("Bearer ")) return false;
  return safeEqual(h.slice(7), env.ADMIN_PASSWORD);
}

// ---------------------------------------------------------------- client API
async function validate(request, env) {
  let body;
  try { body = await request.json(); } catch { return json({ ok: false, error: "Bad request" }, 400); }
  const key = normKey(body.key);
  const device = String(body.device || "").slice(0, 80);
  if (!key || !device) return json({ ok: false, error: "Missing key or device" }, 400);

  const row = await env.DB.prepare("SELECT * FROM licenses WHERE license_key = ?").bind(key).first();
  if (!row) return json({ ok: false, error: "Invalid license key" });
  if (row.revoked) return json({ ok: false, error: "This key has been expired by the admin" });

  const now = Date.now();
  let expires = row.expires_at;
  if (row.days > 0 && expires == null) {
    // first use: start the clock
    expires = now + row.days * DAY;
    await env.DB.prepare("UPDATE licenses SET activated_at = ?, expires_at = ? WHERE license_key = ?")
      .bind(now, expires, key).run();
  } else if (row.activated_at == null) {
    await env.DB.prepare("UPDATE licenses SET activated_at = ? WHERE license_key = ?").bind(now, key).run();
  }
  if (expires != null && now > expires) return json({ ok: false, error: "This key has expired" });

  const known = await env.DB.prepare("SELECT 1 AS x FROM devices WHERE license_key = ? AND device = ?")
    .bind(key, device).first();
  if (known) {
    await env.DB.prepare("UPDATE devices SET last_seen = ? WHERE license_key = ? AND device = ?")
      .bind(now, key, device).run();
  } else {
    const c = await env.DB.prepare("SELECT COUNT(*) AS n FROM devices WHERE license_key = ?").bind(key).first();
    if (c.n >= row.max_devices) {
      return json({ ok: false, error: "This key is already used on the maximum number of devices" });
    }
    await env.DB.prepare("INSERT INTO devices (license_key, device, first_seen, last_seen) VALUES (?, ?, ?, ?)")
      .bind(key, device, now, now).run();
  }
  return json({ ok: true, expires_at: expires, lifetime: row.days === 0 });
}

// ----------------------------------------------------------------- admin API
async function admin(path, request, env) {
  let b = {};
  try { b = await request.json(); } catch { /* empty body is fine */ }
  const key = normKey(b.license_key);

  switch (path) {
    case "list": {
      const { results } = await env.DB.prepare(
        "SELECT l.*, (SELECT COUNT(*) FROM devices d WHERE d.license_key = l.license_key) AS devices " +
        "FROM licenses l ORDER BY created_at DESC LIMIT 500"
      ).all();
      return json({ licenses: results });
    }
    case "create": {
      const days = Math.max(0, Math.min(3650, parseInt(b.days, 10) || 0));
      const max = Math.max(1, Math.min(100, parseInt(b.max_devices, 10) || 1));
      const count = Math.max(1, Math.min(50, parseInt(b.count, 10) || 1));
      const note = String(b.note || "").slice(0, 80);
      const keys = [];
      for (let i = 0; i < count; i++) {
        const k = genKey();
        await env.DB.prepare(
          "INSERT INTO licenses (license_key, note, days, max_devices, created_at) VALUES (?, ?, ?, ?, ?)"
        ).bind(k, note, days, max, Date.now()).run();
        keys.push(k);
      }
      return json({ keys });
    }
    case "revoke":
      await env.DB.prepare("UPDATE licenses SET revoked = 1 WHERE license_key = ?").bind(key).run();
      return json({ ok: true });
    case "restore":
      await env.DB.prepare("UPDATE licenses SET revoked = 0 WHERE license_key = ?").bind(key).run();
      return json({ ok: true });
    case "extend": {
      const add = Math.max(1, Math.min(3650, parseInt(b.days, 10) || 0)) * DAY;
      const row = await env.DB.prepare("SELECT * FROM licenses WHERE license_key = ?").bind(key).first();
      if (!row) return json({ error: "Not found" }, 404);
      if (row.days === 0) return json({ error: "Lifetime key" }, 400);
      if (row.expires_at == null) {
        await env.DB.prepare("UPDATE licenses SET days = days + ? WHERE license_key = ?")
          .bind(add / DAY, key).run();
      } else {
        // extend from now if already expired, else from the current expiry
        const base = Math.max(row.expires_at, Date.now());
        await env.DB.prepare("UPDATE licenses SET expires_at = ? WHERE license_key = ?")
          .bind(base + add, key).run();
      }
      return json({ ok: true });
    }
    case "reset":
      await env.DB.prepare("DELETE FROM devices WHERE license_key = ?").bind(key).run();
      return json({ ok: true });
    case "delete":
      await env.DB.prepare("DELETE FROM devices WHERE license_key = ?").bind(key).run();
      await env.DB.prepare("DELETE FROM licenses WHERE license_key = ?").bind(key).run();
      return json({ ok: true });
    default:
      return json({ error: "Not found" }, 404);
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const p = url.pathname;

    if (request.method === "GET" && p === "/admin") {
      return new Response(ADMIN_HTML, {
        headers: {
          "Content-Type": "text/html; charset=utf-8",
          "Cache-Control": "no-store",
          "X-Frame-Options": "DENY",
          "X-Robots-Tag": "noindex",
        },
      });
    }
    if (request.method === "POST" && p === "/api/validate") return validate(request, env);

    if (request.method === "POST" && p.startsWith("/admin/api/")) {
      if (!(await isAdmin(request, env))) return json({ error: "Unauthorized" }, 401);
      return admin(p.slice("/admin/api/".length), request, env);
    }
    if (p === "/") return new Response("VideoSaver license server", { status: 200 });
    return json({ error: "Not found" }, 404);
  },
};
