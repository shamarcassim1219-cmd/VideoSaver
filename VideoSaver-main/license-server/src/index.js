import ADMIN_HTML from "./admin_html.js";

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
