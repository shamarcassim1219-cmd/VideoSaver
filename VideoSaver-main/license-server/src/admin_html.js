// generated from admin.html
export default String.raw`<!doctype html>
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
