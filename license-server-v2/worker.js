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
        DB.prepare("CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY AUTOINCREMENT, ticket_id TEXT NOT NULL, sender TEXT NOT NULL, text TEXT NOT NULL DEFAULT '', image TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL)"),
        DB.prepare("CREATE TABLE IF NOT EXISTS tickets (id TEXT PRIMARY KEY, license_key TEXT NOT NULL DEFAULT '', device TEXT NOT NULL, category TEXT NOT NULL, message TEXT NOT NULL DEFAULT '', contact TEXT NOT NULL DEFAULT '', info TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'open', reply TEXT NOT NULL DEFAULT '', replied_at INTEGER)"),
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

// ---- support chat (app <-> admin) ----
const CATS = ["device", "key", "renew", "payment", "other"];
const CAT_NAME = { device: "Changed or reset phone", key: "Key not working", renew: "Key expired or renew", payment: "Payment or buying a key", other: "Other" };
const MAX_IMG = 400000; // base64 characters (~300 KB); the app shrinks photos before sending
const cleanImg = (v) => { v = String(v || ""); return v.length <= MAX_IMG && /^[A-Za-z0-9+/=]*$/.test(v) ? v : ""; };

async function readBody(req) { try { return await req.json(); } catch { return null; } }

async function limitOk(DB, dev, image) {
  const since = Date.now() - DAY;
  const n = await first(DB, "SELECT COUNT(*) AS n FROM messages m JOIN tickets t ON t.id = m.ticket_id WHERE t.device = ? AND m.sender = 'user' AND m.created_at > ?", dev, since);
  if (n.n >= 60) return false;
  if (image) {
    const p = await first(DB, "SELECT COUNT(*) AS n FROM messages m JOIN tickets t ON t.id = m.ticket_id WHERE t.device = ? AND m.sender = 'user' AND m.image != '' AND m.created_at > ?", dev, since);
    if (p.n >= 8) return false;
  }
  return true;
}

function telegram(env, ctx, cat, key, contact, text, hasImg) {
  if (!(env.TELEGRAM_BOT_TOKEN && env.TELEGRAM_CHAT_ID && ctx && ctx.waitUntil)) return;
  const body = "New Vidro support message\n" + CAT_NAME[cat] + "\nKey: " + (key || "-") + "\nContact: " + (contact || "-") +
    (text ? "\n\n" + text : "") + (hasImg ? "\n[photo attached]" : "") + "\n\nOpen the admin panel to reply.";
  ctx.waitUntil(fetch("https://api.telegram.org/bot" + env.TELEGRAM_BOT_TOKEN + "/sendMessage", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ chat_id: env.TELEGRAM_CHAT_ID, text: body }),
  }).catch(() => {}));
}

// first message of a new request (or one more message when the phone already has an open request)
async function support(req, env, ctx) {
  const DB = env.DB;
  const b = await readBody(req);
  if (!b) return J({ ok: false, error: "Bad request" }, 400);
  const dev = String(b.device || "").slice(0, 80);
  if (!dev) return J({ ok: false, error: "Missing device" }, 400);
  await ensureSchema(DB);
  const cat = CATS.includes(b.category) ? b.category : "other";
  let msg = String(b.message || "").trim().slice(0, 1000);
  const img = cleanImg(b.image);
  if (!msg && !img && cat !== "device") return J({ ok: false, error: "Please write a short message." });
  if (!msg && !img) msg = "I changed or reset my phone.";
  if (!(await limitOk(DB, dev, img))) return J({ ok: false, error: "Too many messages today. Please try again tomorrow." });
  const key = norm(b.key).slice(0, 40);
  const contact = String(b.contact || "").trim().slice(0, 40);
  const i = (b.info && typeof b.info === "object") ? b.info : {};
  const info = JSON.stringify({
    model: String(i.model || "").slice(0, 60), android: String(i.android || "").slice(0, 10),
    app: String(i.app || "").slice(0, 16), code: String(i.code || "").slice(0, 16),
    err: String(i.err || "").slice(0, 160), req: String(i.req || "").slice(0, 12),
  });
  const now = Date.now();
  let t = await first(DB, "SELECT * FROM tickets WHERE device = ? AND status = 'open' ORDER BY created_at DESC LIMIT 1", dev);
  if (!t) {
    const id = rand(6);
    await run(DB, "INSERT INTO tickets (id, license_key, device, category, message, contact, info, created_at, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'open')",
      id, key, dev, cat, msg, contact, info, now);
    t = { id, category: cat, license_key: key, contact };
  }
  await run(DB, "INSERT INTO messages (ticket_id, sender, text, image, created_at) VALUES (?, 'user', ?, ?, ?)", t.id, msg, img, now);
  telegram(env, ctx, t.category, t.license_key, t.contact, msg, !!img);
  return J({ ok: true, id: t.id });
}

// one more message in the open request
async function supportMsg(req, env, ctx) {
  const DB = env.DB;
  const b = await readBody(req);
  const dev = String((b && b.device) || "").slice(0, 80);
  if (!dev) return J({ ok: false, error: "Bad request" }, 400);
  await ensureSchema(DB);
  const text = String(b.text || "").trim().slice(0, 1000);
  const img = cleanImg(b.image);
  if (!text && !img) return J({ ok: false, error: "Write a message first." });
  const t = await first(DB, "SELECT * FROM tickets WHERE device = ? AND status = 'open' ORDER BY created_at DESC LIMIT 1", dev);
  if (!t) return J({ ok: false, code: "closed", error: "This request is closed." });
  if (!(await limitOk(DB, dev, img))) return J({ ok: false, error: "Too many messages today. Please try again tomorrow." });
  await run(DB, "INSERT INTO messages (ticket_id, sender, text, image, created_at) VALUES (?, 'user', ?, ?, ?)", t.id, text, img, Date.now());
  telegram(env, ctx, t.category, t.license_key, t.contact, text, !!img);
  return J({ ok: true });
}

// the conversation of this phone's latest request
async function supportThread(req, env) {
  const b = await readBody(req);
  const dev = String((b && b.device) || "").slice(0, 80);
  if (!dev) return J({ ok: false }, 400);
  await ensureSchema(env.DB);
  const t = await first(env.DB, "SELECT id, status, category, created_at FROM tickets WHERE device = ? ORDER BY created_at DESC LIMIT 1", dev);
  if (!t) return J({ ok: true, ticket: null, messages: [] });
  const { results } = await env.DB.prepare("SELECT id, sender, text, created_at, (image != '') AS img FROM messages WHERE ticket_id = ? ORDER BY id LIMIT 200").bind(t.id).all();
  return J({ ok: true, ticket: t, messages: results.map((m) => ({ id: m.id, sender: m.sender, text: m.text, t: m.created_at, img: !!m.img })) });
}

async function supportClose(req, env) {
  const b = await readBody(req);
  const dev = String((b && b.device) || "").slice(0, 80);
  if (!dev) return J({ ok: false }, 400);
  await ensureSchema(env.DB);
  const t = await first(env.DB, "SELECT id FROM tickets WHERE device = ? AND status = 'open' ORDER BY created_at DESC LIMIT 1", dev);
  if (t) {
    await run(env.DB, "UPDATE tickets SET status = 'done' WHERE id = ?", t.id);
    await run(env.DB, "INSERT INTO messages (ticket_id, sender, text, created_at) VALUES (?, 'sys', 'Closed by the customer', ?)", t.id, Date.now());
  }
  return J({ ok: true });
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
    case "tcount": {
      // waiting = open requests whose last message is from the customer
      const w = await first(DB, "SELECT COUNT(*) AS n FROM tickets t WHERE t.status = 'open' AND (SELECT m.sender FROM messages m WHERE m.ticket_id = t.id AND m.sender != 'sys' ORDER BY m.id DESC LIMIT 1) = 'user'");
      const l = await first(DB, "SELECT COALESCE(MAX(id), 0) AS n FROM messages WHERE sender = 'user'");
      return J({ open: w.n, last: l.n });
    }
    case "tickets": {
      const { results } = await DB.prepare("SELECT * FROM tickets ORDER BY (status = 'open') DESC, created_at DESC LIMIT 100").all();
      const ms = await DB.prepare("SELECT id, ticket_id, sender, text, created_at, (image != '') AS img FROM messages ORDER BY id DESC LIMIT 800").all();
      const w = await first(DB, "SELECT COUNT(*) AS n FROM tickets t WHERE t.status = 'open' AND (SELECT m.sender FROM messages m WHERE m.ticket_id = t.id AND m.sender != 'sys' ORDER BY m.id DESC LIMIT 1) = 'user'");
      const l = await first(DB, "SELECT COALESCE(MAX(id), 0) AS n FROM messages WHERE sender = 'user'");
      return J({ now: Date.now(), open: w.n, last: l.n, tickets: results, messages: ms.results.reverse().map((m) => ({ id: m.id, ticket_id: m.ticket_id, sender: m.sender, text: m.text, created_at: m.created_at, img: !!m.img })) });
    }
    case "mimg": {
      const m = await first(DB, "SELECT image FROM messages WHERE id = ?", parseInt(b.id, 10) || 0);
      return J({ img: m ? m.image : "" });
    }
    case "tdone": {
      const id = String(b.id || "");
      await run(DB, "UPDATE tickets SET status = ? WHERE id = ?", b.reopen ? "open" : "done", id);
      await run(DB, "INSERT INTO messages (ticket_id, sender, text, created_at) VALUES (?, 'sys', ?, ?)", id, b.reopen ? "Reopened by support" : "Closed by support", Date.now());
      return done();
    }
    case "treply": {
      const text = String(b.reply || "").trim().slice(0, 1000);
      if (!text) return J({ error: "Write a reply first" }, 400);
      await run(DB, "INSERT INTO messages (ticket_id, sender, text, created_at) VALUES (?, 'admin', ?, ?)", String(b.id || ""), text, Date.now());
      return done();
    }
    case "tdelete":
      await run(DB, "DELETE FROM messages WHERE ticket_id = ?", String(b.id || ""));
      await run(DB, "DELETE FROM tickets WHERE id = ?", String(b.id || ""));
      return done();
    case "removedev": {
      const dv = String(b.device || "").trim().toLowerCase().slice(0, 80);
      await run(DB, "DELETE FROM devices WHERE license_key = ? AND device = ?", key, dv);
      return done();
    }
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
  async fetch(req, env, ctx) {
    const p = new URL(req.url).pathname;
    try {
      if (req.method === "GET" && p === "/admin") {
        return new Response(ADMIN_HTML, {
          headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store",
            "x-frame-options": "DENY", "x-robots-tag": "noindex" },
        });
      }
      if (req.method === "POST" && p === "/api/activate") return await activate(req, env);
      if (req.method === "POST" && p === "/api/support") return await support(req, env, ctx);
      if (req.method === "POST" && p === "/api/support/msg") return await supportMsg(req, env, ctx);
      if (req.method === "POST" && p === "/api/support/thread") return await supportThread(req, env);
      if (req.method === "POST" && p === "/api/support/close") return await supportClose(req, env);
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
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="color-scheme" content="light dark">
<title>Vidro licenses</title>
<style>
:root{--bg:#eef1ef;--pn:#fff;--ln:#d9dfdc;--tx:#14212b;--mut:#64727c;--in:#f5f7f6;--pri:#0e7c7b;--prit:#fff;--ok:#0e7c7b;--wn:#b87410;--bd:#b3363f;--un:#7b8791;--soft:#e4ebe8}
@media (prefers-color-scheme:dark){:root{--bg:#0f1618;--pn:#172023;--ln:#27343a;--tx:#e6ecea;--mut:#8b9ba3;--in:#101719;--pri:#2fb5b3;--prit:#06201f;--ok:#2fb5b3;--wn:#e3a33d;--bd:#ef7a83;--un:#8b9ba3;--soft:#1f2c30}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--tx);font:15px/1.45 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;padding-top:env(safe-area-inset-top,0px)}
.wrap{max-width:720px;margin:0 auto;padding:0 14px 70px}
header{display:flex;align-items:center;gap:10px;padding:16px 0 12px}
.logo{width:34px;height:34px;border-radius:8px;background:var(--tx);color:var(--bg);display:grid;place-items:center;font-weight:800;font-size:18px}
h1{font-size:18px;margin:0;font-weight:700;letter-spacing:-.01em}header .bt{margin-left:auto}
input,select,textarea,.bt{font:inherit;color:var(--tx);border-radius:8px;border:1px solid var(--ln);background:var(--in);padding:9px 11px;min-width:0}
input:focus,select:focus,textarea:focus,.bt:focus-visible,summary:focus-visible{outline:2px solid var(--pri);outline-offset:1px}
textarea{width:100%;min-height:76px;resize:vertical;font:13px ui-monospace,monospace}
.bt{cursor:pointer;background:var(--pn);font-weight:600;font-size:13px}
.bt.pri{background:var(--pri);border-color:var(--pri);color:var(--prit)}
.bt.bad{color:var(--bd)}
.bt:active{transform:scale(.97)}
.tabs{display:flex;border-bottom:1px solid var(--ln);margin-bottom:12px}
.tab{flex:1;background:none;border:0;border-bottom:3px solid transparent;margin-bottom:-1px;padding:8px 2px 9px;color:var(--mut);font:inherit;font-size:12px;cursor:pointer}
.tab b{display:block;font-size:22px;line-height:1.1;color:var(--tx);font-variant-numeric:tabular-nums}
.tab.on{border-bottom-color:var(--pri);color:var(--tx);font-weight:700}
.bar{display:flex;gap:8px;margin-bottom:12px}.bar input{flex:1}
.pn{background:var(--pn);border:1px solid var(--ln);border-radius:10px;margin-bottom:10px}
.pn>summary{padding:13px 14px;font-weight:700;cursor:pointer;list-style:none;display:flex;justify-content:space-between}
.pn>summary::-webkit-details-marker{display:none}
.pn>summary::after{content:"+";color:var(--mut);font-weight:400;font-size:18px;line-height:1}
.pn[open]>summary::after{content:"\2212"}
.pn>.body{padding:0 14px 14px;border-top:1px solid var(--ln)}
label{display:block;font-size:12px;color:var(--mut);font-weight:600}
label>input,label>select{display:block;width:100%;margin-top:4px;font-weight:400}
.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;margin:12px 0}
.w2{grid-column:span 2}.w3{grid-column:span 3}
.two{display:grid;grid-template-columns:1fr 1.2fr;gap:8px;margin-top:4px}.two>*{margin:0!important}
.chips{display:flex;gap:6px;flex-wrap:wrap;margin-top:12px}
.chip{padding:6px 11px;border-radius:99px;border:1px solid var(--ln);background:var(--in);color:var(--tx);font:inherit;font-size:13px;cursor:pointer}
.chip.on{background:var(--pri);border-color:var(--pri);color:var(--prit)}
.k{--c:var(--un);background:var(--pn);border:1px solid var(--ln);border-left:4px solid var(--c);border-radius:4px 10px 10px 4px;padding:12px 12px 10px;margin-bottom:8px}
.s-ok{--c:var(--ok)}.s-ex{--c:var(--bd)}.s-wn{--c:var(--wn)}.s-un{--c:var(--un)}
.top{display:flex;gap:8px;justify-content:space-between;align-items:flex-start}
.key{font:700 15px ui-monospace,SFMono-Regular,Menlo,monospace;word-break:break-all}
.st{font-size:12px;font-weight:700;color:var(--c);white-space:nowrap;display:flex;align-items:center;gap:5px}
.st::before{content:"";width:7px;height:7px;border-radius:50%;background:var(--c)}
.pg{height:3px;background:var(--soft);border-radius:2px;margin:9px 0 6px;overflow:hidden}
.pg i{display:block;height:100%;background:var(--c)}
.m{color:var(--mut);font-size:13px;margin:4px 0}
.row{display:flex;gap:6px;flex-wrap:wrap;align-items:center;margin-top:10px}
.row select{padding:7px 8px;font-size:13px}
.more{margin-top:10px;border-top:1px dashed var(--ln)}
.more>summary{cursor:pointer;color:var(--mut);font-size:13px;padding:8px 0 0;list-style:none}
.more>summary::-webkit-details-marker{display:none}
.made{margin-top:12px;padding:10px;border-radius:8px;background:var(--in);border:1px dashed var(--ln)}
.made .key{display:flex;justify-content:space-between;gap:8px;align-items:center;margin:4px 0}
.code{font:800 24px ui-monospace,monospace;letter-spacing:.08em;color:var(--pri);margin:6px 0}
pre{white-space:pre-wrap;margin:6px 0;font:13px ui-monospace,monospace;color:var(--mut)}
.dev{font:12px ui-monospace,monospace;color:var(--mut);word-break:break-all;margin:6px 0;display:flex;gap:8px;align-items:center;justify-content:space-between}
#login{padding:16px;margin-top:8px}#login h2{font-size:16px;margin:0 0 10px}
#toast{position:fixed;left:50%;bottom:calc(22px + env(safe-area-inset-bottom,0px));transform:translateX(-50%);background:var(--tx);color:var(--bg);padding:9px 16px;border-radius:8px;font-size:14px;opacity:0;pointer-events:none;transition:opacity .2s;max-width:90%}
#toast.on{opacity:1}
.bdg{display:inline-block;margin-left:8px;min-width:20px;padding:0 6px;border-radius:99px;background:var(--bd);color:#fff;font-size:12px;text-align:center;line-height:20px}
.bub{max-width:88%;width:fit-content;padding:8px 11px;border-radius:12px;margin:6px 0;white-space:pre-wrap;word-break:break-word;font-size:14px}
.bub.user{background:var(--soft);margin-right:auto;border-bottom-left-radius:3px}
.bub.admin{background:var(--pri);color:var(--prit);margin-left:auto;border-bottom-right-radius:3px}
.bub small{display:block;opacity:.7;font-size:11px;margin-top:3px}
.sys{text-align:center;color:var(--mut);font-size:12px;margin:6px 0}
.chat{margin:8px 0;max-height:340px;overflow-y:auto;display:flex;flex-direction:column}
.tm{white-space:pre-wrap;word-break:break-word;margin:8px 0}
a{color:var(--pri)}
[hidden]{display:none!important}
@media (prefers-reduced-motion:reduce){*{transition:none!important}}
@media (max-width:520px){.grid{grid-template-columns:1fr 1fr}.w3{grid-column:span 2}}
</style></head><body><div class="wrap">
<header><div class="logo">V</div><h1>Vidro licenses</h1><button id="logout" class="bt" hidden>Log out</button></header>

<section id="login" class="pn"><h2>Admin login</h2>
<div style="display:flex;gap:8px"><input id="pw" type="password" placeholder="Admin password" style="flex:1"><button id="go" class="bt pri">Log in</button></div>
<div id="err" class="m" style="color:var(--bd)"></div></section>

<div id="app" hidden>
<nav class="tabs" id="tabs"></nav>
<div class="bar"><input id="q" placeholder="Search key or note"><button id="refresh" class="bt">Refresh</button></div>

<details class="pn" id="inboxp"><summary><span>Support inbox<span id="ib" class="bdg" hidden></span></span></summary><div class="body">
<div class="row"><button id="alerts" class="bt">Turn on alerts</button><button id="trefresh" class="bt">Refresh</button></div>
<div class="m">New requests show here with a sound and a number on this tab while the page is open.</div>
<div id="tlist" style="margin-top:8px"></div></div></details>

<details class="pn"><summary>New key</summary><div class="body">
<div class="chips" id="chips"></div>
<div class="grid">
<label class="w2">Duration<div class="two"><input id="amt" type="number" min="1" value="30"><select id="unit"><option value="hour">Hours</option><option value="day" selected>Days</option><option value="lifetime">Lifetime</option></select></div></label>
<label>Phones<input id="dev" type="number" min="1" value="1"></label>
<label class="w2">Customer note<input id="note" placeholder="optional"></label>
<label>How many<input id="cnt" type="number" min="1" max="50" value="1"></label>
</div>
<div class="m" id="hint"></div>
<button id="mk" class="bt pri">Generate key</button>
<div id="made" class="made" hidden></div></div></details>

<details class="pn"><summary>Phone reset support</summary><div class="body">
<div class="m">Paste the 8-digit request code from the customer's app, tap <b>Find customer</b>, then <b>Authorize this phone</b>. They tap Activate in the app and are in. (A Device ID or key works too.)</div>
<textarea id="sup" placeholder="Request code, e.g. 4821 3907"></textarea>
<label style="margin-top:8px">Key (only needed with a Device ID)<input id="supkey" placeholder="VID-XXXX-XXXX-XXXX-XXXX"></label>
<div class="row"><button id="find" class="bt pri">Find customer</button></div>
<div id="supres"></div></div></details>

<div id="list"></div>
</div></div><div id="toast"></div>
<script>
var PW=sessionStorage.getItem("pw")||"",ALL=[],TAB="all",SKEW=0;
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
function timeLine(l){var n=now();if(l.revoked)return "Locked. Customer sees: key expired.";if(!l.mins)return "Lifetime";if(l.expires)return n>l.expires?"Expired "+left(n-l.expires)+" ago":"Ends in "+left(l.expires-n)+" ("+fmt(l.expires)+")";return "Starts at first login, lasts "+dur(l.mins)}
function pct(l){if(!l.mins)return 100;if(!l.expires)return 100;return Math.max(0,Math.min(100,(l.expires-now())/(l.mins*60000)*100))}

function login(ok){$("login").hidden=ok;$("app").hidden=!ok;$("logout").hidden=!ok}
function load(){return api("list").then(function(d){ALL=d.licenses;SKEW=d.now-Date.now();sessionStorage.setItem("pw",PW);login(true);draw();poll()}).catch(function(e){if(/password/i.test(e.message)){$("err").textContent=e.message;login(false)}else toast(e.message)})}

function draw(){
var c={all:ALL.length,active:0,unused:0,expired:0};
ALL.forEach(function(l){var s=status(l)[1];if(s=="ex")c.expired++;else if(s=="un")c.unused++;else c.active++});
$("tabs").innerHTML=[["all","All"],["active","Active"],["unused","Unused"],["expired","Expired"]].map(function(t){return'<button class="tab'+(TAB==t[0]?" on":"")+'" data-tab="'+t[0]+'"><b>'+c[t[0]]+'</b>'+t[1]+'</button>'}).join("");
var q=$("q").value.toLowerCase(),h="";
ALL.filter(function(l){var s=status(l)[1],t=(s=="ex"?"expired":s=="un"?"unused":"active");return(TAB=="all"||TAB==t)&&(l.key+" "+l.note).toLowerCase().indexOf(q)>=0}).forEach(function(l){var s=status(l),k=esc(l.key);
h+='<article class="k s-'+s[1]+'"><div class="top"><div><div class="key">'+k+'</div><div class="m" style="margin:2px 0 0">'+esc(l.note||"No note")+'</div></div><span class="st">'+s[0]+'</span></div>'
+(l.mins&&l.expires?'<div class="pg"><i style="width:'+pct(l)+'%"></i></div>':'<div style="height:8px"></div>')
+'<div class="m" style="margin-top:0">'+timeLine(l)+'</div><div class="m">Phones '+l.devices+' of '+l.max+' &middot; created '+fmt(l.created)+'</div>'
+'<div class="row"><button class="bt" data-a="copy" data-k="'+k+'">Copy key</button>'
+(l.revoked?'<button class="bt pri" data-a="restore" data-k="'+k+'">Restore</button>':'<button class="bt bad" data-a="revoke" data-k="'+k+'">Expire now</button>')
+'<button class="bt" data-a="phones" data-k="'+k+'">Phones</button></div>'
+'<div class="m" id="ph_'+k+'"></div>'
+'<details class="more"><summary>More actions</summary><div class="row">'
+'<button class="bt" data-a="recovery" data-k="'+k+'">Recovery code</button><button class="bt" data-a="reset" data-k="'+k+'">Reset phones</button>'
+(l.mins?'<select id="x_'+k+'"><option value="1h">+1 hour</option><option value="6h">+6 hours</option><option value="12h">+12 hours</option><option value="1d" selected>+1 day</option><option value="7d">+7 days</option><option value="30d">+30 days</option></select><button class="bt" data-a="extend" data-k="'+k+'">Add time</button>':'')
+'<button class="bt bad" data-a="delete" data-k="'+k+'" style="margin-left:auto">Delete</button></div></details></article>'});
$("list").innerHTML=h||'<div class="m">No keys here yet. Open New key to make one.</div>'}

// ----- support inbox -----
var CATN={device:"Changed or reset phone",key:"Key not working",renew:"Key expired or renew",payment:"Payment or buying a key",other:"Other"},TK=[],MS=[],LASTMSG=null,DRAFT={};
function ago(t){var m=Math.max(1,Math.round((now()-t)/60000));if(m<60)return m+"m ago";var h=Math.round(m/60);if(h<48)return h+"h ago";return Math.round(h/24)+"d ago"}
function wa(c){var d=String(c||"").replace(/\D/g,"");if(d.length<9)return "";if(d.charAt(0)=="0"&&d.length==10)d="94"+d.slice(1);return "https://wa.me/"+d}
function badge(n){var b=$("ib");b.textContent=n;b.hidden=!n;document.title=(n?"("+n+") ":"")+"Vidro licenses"}
function ping(){toast("New support message");try{navigator.vibrate&&navigator.vibrate(200)}catch(e){}try{var A=window.AudioContext||window.webkitAudioContext,a=new A(),o=a.createOscillator();o.connect(a.destination);o.frequency.value=880;o.start();setTimeout(function(){o.stop()},180)}catch(e){}try{if(window.Notification&&Notification.permission=="granted")new Notification("Vidro support","New support message")}catch(e){}}
function poll(){if(!PW||$("app").hidden)return;api("tcount").then(function(d){if(LASTMSG!==null&&d.last>LASTMSG){ping();if($("inboxp").open)loadTickets()}LASTMSG=d.last;badge(d.open)}).catch(function(){})}
function loadTickets(){return api("tickets").then(function(d){SKEW=d.now-Date.now();TK=d.tickets;MS=d.messages;LASTMSG=d.last;badge(d.open);drawTickets()}).catch(function(e){toast(e.message)})}
function drawTickets(){var h="";TK.forEach(function(t){var e=$("r_"+t.id);if(e)DRAFT[t.id]=e.value});
TK.forEach(function(t){var inf={};try{inf=JSON.parse(t.info||"{}")}catch(e){}var open=t.status=="open",w=wa(t.contact),id=esc(t.id);
var ms=MS.filter(function(m){return m.ticket_id==t.id}),lastU=null;ms.forEach(function(m){if(m.sender!="sys")lastU=m.sender});
var st=!open?"Closed":(lastU=="user"?"Waiting for you":"Replied"),cls=!open?"s-ok":(lastU=="user"?"s-wn":"s-un");
h+='<article class="k '+cls+'"><div class="top"><div><b>'+esc(CATN[t.category]||t.category)+'</b><div class="m" style="margin:2px 0 0">'+ago(t.created_at)+(t.license_key?' &middot; <span class="key" style="font-size:13px">'+esc(t.license_key)+'</span>':' &middot; no key')+'</div></div><span class="st">'+st+'</span></div>'
+(t.contact?'<div class="m">Contact: '+esc(t.contact)+(w?' &middot; <a href="'+w+'" target="_blank" rel="noopener">WhatsApp</a>':'')+'</div>':'')
+'<div class="m">'+esc([inf.model,inf.android?"Android "+inf.android:"",inf.app?"app "+inf.app:"",inf.code?"error: "+inf.code:"",inf.req?"request "+inf.req:""].filter(Boolean).join(", "))+'</div>'
+'<div class="chat">'+ms.map(function(m){if(m.sender=="sys")return'<div class="sys">'+esc(m.text)+'</div>';return'<div class="bub '+m.sender+'">'+esc(m.text)+(m.img?'<div><button class="bt" data-a="t_img" data-m="'+m.id+'">View photo</button><div id="im_'+m.id+'"></div></div>':'')+'<small>'+ago(m.created_at)+'</small></div>'}).join("")+'</div>'
+(open?'<textarea id="r_'+id+'" placeholder="Write a reply" style="min-height:60px"></textarea><div class="row"><button class="bt pri" data-a="t_send" data-t="'+id+'">Send reply</button>':'<div class="row">')
+(open&&t.license_key&&t.device?'<button class="bt" data-a="t_auth" data-t="'+id+'">Authorize this phone</button>':'')
+(open?'<button class="bt" data-a="t_done" data-t="'+id+'">Close</button>':'<button class="bt" data-a="t_open" data-t="'+id+'">Reopen</button>')
+'<button class="bt bad" data-a="t_del" data-t="'+id+'" style="margin-left:auto">Delete</button></div></article>'});
$("tlist").innerHTML=h||'<div class="m">No support requests yet.</div>';
TK.forEach(function(t){var e=$("r_"+t.id);if(e&&DRAFT[t.id])e.value=DRAFT[t.id];});
Array.prototype.forEach.call(document.querySelectorAll(".chat"),function(c){c.scrollTop=c.scrollHeight})}
$("tlist").onclick=function(e){var b=e.target.closest?e.target.closest("[data-a]"):null;if(!b)return;var a=b.getAttribute("data-a"),id=b.getAttribute("data-t");
function bad(x){toast(x.message)}
if(a=="t_img"){var mid=b.getAttribute("data-m");api("mimg",{id:mid}).then(function(d){$("im_"+mid).innerHTML=d.img?'<img alt="photo" style="max-width:100%;border-radius:8px;margin-top:6px" src="data:image/jpeg;base64,'+d.img+'">':"No photo"}).catch(bad);return}
var t=TK.filter(function(x){return x.id==id})[0];if(!t)return;
if(a=="t_send"){var r=$("r_"+id).value.trim();if(!r)return;api("treply",{id:id,reply:r}).then(function(){DRAFT[id]="";toast("Reply sent");return loadTickets()}).catch(bad);return}
if(a=="t_auth"){api("authorize",{license_key:t.license_key,device:t.device}).then(function(){return api("treply",{id:id,reply:"Your phone is approved. Open Vidro and tap Activate."})}).then(function(){return api("tdone",{id:id})}).then(function(){toast("Phone authorized and customer told");load();return loadTickets()}).catch(bad);return}
if(a=="t_done"||a=="t_open"){api("tdone",{id:id,reopen:a=="t_open"}).then(loadTickets).catch(bad);return}
if(a=="t_del"){if(!confirm("Delete this request and its messages?"))return;api("tdelete",{id:id}).then(loadTickets).catch(bad)}};
$("inboxp").addEventListener("toggle",function(){if(this.open)loadTickets()});
$("trefresh").onclick=loadTickets;
$("alerts").onclick=function(){try{Notification.requestPermission().then(function(p){toast(p=="granted"?"Alerts on while this page is open":"Alerts blocked in browser settings")})}catch(e){toast("Not supported in this browser")}};

// ----- new key form -----
$("chips").innerHTML=PRESETS.map(function(p,i){return'<button class="chip" data-p="'+i+'">'+p[0]+'</button>'}).join("");
function hint(){var u=$("unit").value,a=Number($("amt").value)||0;$("amt").disabled=u=="lifetime";
$("hint").textContent=u=="lifetime"?"Never expires.":(u=="hour"&&a<1?"Minimum is 1 hour.":"Clock starts when the customer first logs in. Lasts "+(a||0)+(u=="hour"?" hour(s).":" day(s).")+"")}
$("chips").onclick=function(e){var i=e.target.getAttribute("data-p");if(i==null)return;var p=PRESETS[i];$("amt").value=p[1]||1;$("unit").value=p[2];hint();Array.prototype.forEach.call($("chips").children,function(c){c.className="chip"+(c.getAttribute("data-p")==i?" on":"")})};
$("amt").oninput=hint;$("unit").onchange=hint;hint();
$("mk").onclick=function(){api("create",{note:$("note").value,amount:$("amt").value,unit:$("unit").value,max_devices:$("dev").value,count:$("cnt").value}).then(function(d){
var h="";d.keys.forEach(function(k){h+='<div class="key"><span>'+esc(k)+'</span><button class="bt" data-a="copy" data-k="'+esc(k)+'">Copy</button></div>'});
if(d.keys.length>1)h+='<div class="row"><button class="bt" data-a="copyall" data-k="'+esc(d.keys.join("\n"))+'">Copy all</button></div>';
$("made").innerHTML=h;$("made").hidden=false;load()}).catch(function(e){toast(e.message)})};

// ----- support -----
function recoveryBox(key,r){var msg="Your Vidro recovery code: "+r.code+"\nOpen the app, paste this code in the box and tap Activate.\nValid until "+fmt(r.expires)+", works once.";
return'<div class="made"><div class="m">Recovery code for <b>'+esc(key)+'</b></div><div class="code">'+esc(r.code)+'</div><pre>'+esc(msg)+'</pre><div class="row"><button class="bt pri" data-a="copyall" data-k="'+esc(msg)+'">Copy reply</button><button class="bt" data-a="copy" data-k="'+esc(r.code)+'">Copy code only</button></div></div>'}
function makeRecovery(key){return api("recovery",{license_key:key,hours:48}).then(function(r){$("supres").innerHTML=recoveryBox(key,r);$("supres").scrollIntoView({behavior:"smooth",block:"center"});toast("Recovery code ready")}).catch(function(e){toast(e.message)})}
function showCustomer(d,dv,code){var l=d.license,s=status(l),reg=dv&&d.devices&&d.devices.some(function(x){return x.device==dv});
var h='<div class="made k s-'+s[1]+'"><div class="top"><div class="key">'+esc(l.key)+'</div><span class="st">'+s[0]+'</span></div><div class="m">'+esc(l.note||"No note")+' &middot; '+timeLine(l)+'</div>'
+'<div class="m">Phones '+l.devices+' of '+l.max+(code?' &middot; request code '+esc(code):(dv?(reg?' &middot; this phone is already registered':' &middot; this phone is NEW (not registered)'):''))+'</div>';
(d.devices||[]).forEach(function(x){h+='<div class="dev">'+esc(x.device)+' &middot; last seen '+fmt(x.last_seen)+'</div>'});
h+='<div class="row">'+((code||(dv&&!reg))?'<button class="bt pri" data-a="authorize" data-k="'+esc(l.key)+'" data-d="'+esc(dv||"")+'" data-c="'+esc(code||"")+'">Authorize this phone</button>':'')+'<button class="bt" data-a="recovery" data-k="'+esc(l.key)+'">Recovery code</button><button class="bt" data-a="reset" data-k="'+esc(l.key)+'">Reset phones</button>'+(l.revoked?'<button class="bt" data-a="restore" data-k="'+esc(l.key)+'">Restore key</button>':'')+'</div></div>';
$("supres").innerHTML=h}
$("find").onclick=function(){var t=$("sup").value;
if(/^\s*\d{4}[\s-]?\d{4}\s*$/.test(t)){api("request",{code:t}).then(function(d){showCustomer(d,d.device,d.code)}).catch(function(e){$("supres").innerHTML='<div class="m" style="color:var(--bd)">'+esc(e.message)+'</div>'});return}
var k=(t.match(/VID(?:-[A-Za-z0-9]{4}){4}/i)||[])[0],dv=(t.match(/\b[0-9a-f]{32}\b/i)||[])[0];
if(!k)k=($("supkey").value.match(/VID(?:-[A-Za-z0-9]{4}){4}/i)||[])[0];
if(!k){$("supres").innerHTML='<div class="m" style="color:var(--bd)">Type the customer key in the Key box (or ask them to send it).</div>';return}
k=k.toUpperCase();
api("info",{license_key:k}).then(function(d){showCustomer(d,dv&&dv.toLowerCase())}).catch(function(e){$("supres").innerHTML='<div class="m" style="color:var(--bd)">'+esc(e.message)+'</div>'})};

// ----- list actions -----
function showPhones(k){return api("info",{license_key:k}).then(function(d){var h="";(d.devices||[]).forEach(function(x){h+='<div class="dev"><span>'+esc(x.device)+'<br>last seen '+fmt(x.last_seen)+'</span><button class="bt bad" data-a="removedev" data-k="'+esc(k)+'" data-d="'+esc(x.device)+'">Sign out</button></div>'});var e=$("ph_"+k);if(e)e.innerHTML=h||"No phones registered yet."}).catch(function(e){toast(e.message)})}
function act(e){var b=e.target.closest?e.target.closest("[data-a]"):null;if(!b)return;var a=b.getAttribute("data-a"),k=b.getAttribute("data-k");
if(a=="copy"||a=="copyall"){copy(k);return}
if(a=="phones"){showPhones(k);return}
if(a=="removedev"){if(!confirm("Sign out this phone? It is locked at its next check."))return;api("removedev",{license_key:k,device:b.getAttribute("data-d")}).then(function(){toast("Phone signed out");return load()}).then(function(){return showPhones(k)}).catch(function(e){toast(e.message)});return}
if(a=="recovery"){makeRecovery(k);return}
if(a=="delete"&&!confirm("Delete "+k+" for good?"))return;
if(a=="revoke"&&!confirm("Expire "+k+" now? The customer is locked out at their next check (within about 15 minutes, or when they reopen the app)."))return;
if(a=="reset"&&!confirm("Remove all registered phones from "+k+"? They are signed out at their next check."))return;
var body={license_key:k};if(a=="authorize"){body.device=b.getAttribute("data-d");body.code=b.getAttribute("data-c")}
if(a=="extend"){var v=$("x_"+k).value;body.amount=parseInt(v,10);body.unit=v.slice(-1)=="h"?"hour":"day"}
api(a,body).then(function(){toast(a=="extend"?"Time added":a=="revoke"?"Key expired":a=="reset"?"Phones cleared":a=="authorize"?"Phone authorized. Customer can Activate now":a=="restore"?"Key restored":"Done");load();if(a=="authorize"&&body.code){$("supres").innerHTML='<div class="made"><b>Done.</b> Phone authorized for '+esc(k)+'. Tell the customer to tap Activate in the app.</div>'}else if((a=="reset"||a=="restore"||a=="authorize")&&$("sup").value)$("find").onclick()}).catch(function(e){toast(e.message)})}
$("list").onclick=act;$("supres").onclick=act;$("made").onclick=act;
$("tabs").onclick=function(e){var b=e.target.closest?e.target.closest("[data-tab]"):null;if(b){TAB=b.getAttribute("data-tab");draw()}};
$("q").oninput=draw;$("refresh").onclick=load;
$("go").onclick=function(){PW=$("pw").value;load()};
$("pw").onkeydown=function(e){if(e.key=="Enter")$("go").onclick()};
$("logout").onclick=function(){sessionStorage.removeItem("pw");PW="";$("pw").value="";login(false)};
if(PW)load();
setInterval(poll,30000);
</script></body></html>`;
