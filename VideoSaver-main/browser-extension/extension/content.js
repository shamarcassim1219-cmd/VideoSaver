// Adds a small "Download" button on the YouTube watch page that opens the same flow as the popup.
(function () {
  const API = "http://127.0.0.1:8765";
  const ID = "videosaver-btn";

  function isVideoPage() {
    return location.pathname === "/watch" || location.pathname.startsWith("/shorts/");
  }

  async function run(btn) {
    const old = btn.textContent;
    btn.disabled = true;
    btn.textContent = "Starting…";
    try {
      const r = await fetch(`${API}/download`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ url: location.href, quality: "best" })
      });
      const j = await r.json();
      if (!r.ok) {
        btn.textContent = j.license ? "🔒 Enter key in the extension icon" : "✖ " + (j.error || r.status);
        setTimeout(() => { btn.textContent = old; btn.disabled = false; }, 4000);
        return;
      }
      for (;;) {
        const s = await (await fetch(`${API}/status?id=${j.id}`)).json();
        if (s.state === "running") btn.textContent = s.text || "Downloading…";
        else { btn.textContent = s.state === "done" ? "✔ Saved" : "✖ " + (s.text || "Failed"); break; }
        await new Promise((res) => setTimeout(res, 1000));
      }
    } catch (e) {
      btn.textContent = "✖ Helper not running";
    }
    setTimeout(() => { btn.textContent = old; btn.disabled = false; }, 4000);
  }

  function ensure() {
    const existing = document.getElementById(ID);
    if (!isVideoPage()) { if (existing) existing.remove(); return; }
    if (existing) return;
    const btn = document.createElement("button");
    btn.id = ID;
    btn.textContent = "⬇ Download";
    btn.style.cssText =
      "position:fixed;right:16px;bottom:16px;z-index:2147483647;padding:10px 14px;" +
      "background:#1565c0;color:#fff;border:0;border-radius:8px;font:600 14px system-ui;" +
      "cursor:pointer;box-shadow:0 2px 8px rgba(0,0,0,.4)";
    btn.addEventListener("click", () => run(btn));
    document.body.appendChild(btn);
  }

  ensure();
  // YouTube navigates without reloading the page
  window.addEventListener("yt-navigate-finish", ensure);
  setInterval(ensure, 2000);
})();
