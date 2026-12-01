const API = "http://127.0.0.1:8765";
const $ = (id) => document.getElementById(id);
let tabUrl = "";
let videoOk = false;
let licensed = false;

function say(t, cls) { $("msg").textContent = t; $("msg").className = cls || ""; }

function isYoutubeVideo(u) {
  try {
    const x = new URL(u);
    const h = x.hostname;
    if (h === "youtu.be") return x.pathname.length > 1;
    if (!(h === "youtube.com" || h.endsWith(".youtube.com"))) return false;
    return x.pathname === "/watch" || x.pathname.startsWith("/shorts/") || x.pathname.startsWith("/live/");
  } catch (e) { return false; }
}

function refreshButtons() { $("go").disabled = !(videoOk && licensed); }

function showLicense(l) {
  licensed = !!l.active;
  $("licForm").hidden = licensed;
  const info = $("licInfo");
  info.textContent = "";
  if (licensed) {
    info.className = "ok";
    const exp = l.lifetime ? "lifetime" : l.expires ? "until " + new Date(l.expires).toLocaleDateString() : "";
    info.append("✔ Licensed " + exp);
    const a = document.createElement("a");
    a.textContent = "change key";
    a.onclick = () => { $("licForm").hidden = false; };
    info.append(a);
  } else {
    info.className = "err";
    info.textContent = l.message ? "🔒 " + l.message : "🔒 License required";
  }
  refreshButtons();
}

async function loadLicense() {
  try {
    const r = await fetch(`${API}/license`);
    showLicense(await r.json());
  } catch (e) {
    $("licInfo").className = "err";
    $("licInfo").textContent = "Helper is not running. Start it with:  python helper.py";
    licensed = false;
    refreshButtons();
  }
}

async function activate() {
  const key = $("key").value.trim();
  if (!key) return;
  $("act").disabled = true;
  try {
    const r = await fetch(`${API}/activate`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ key })
    });
    const j = await r.json();
    if (!r.ok) { $("licInfo").className = "err"; $("licInfo").textContent = "✖ " + (j.error || "Rejected"); }
    else { $("key").value = ""; showLicense(j); }
  } catch (e) {
    $("licInfo").className = "err";
    $("licInfo").textContent = "Helper is not running.";
  }
  $("act").disabled = false;
}

async function poll(id) {
  for (;;) {
    try {
      const r = await fetch(`${API}/status?id=${id}`);
      const j = await r.json();
      if (j.state === "running") say(j.text || "Downloading…");
      else if (j.state === "done") { say("✔ Done\n" + (j.file || ""), "ok"); refreshButtons(); return; }
      else { say("✖ " + (j.text || "Failed"), "err"); refreshButtons(); return; }
    } catch (e) {
      say("Lost connection to the helper.", "err"); refreshButtons(); return;
    }
    await new Promise((r) => setTimeout(r, 1000));
  }
}

async function start() {
  $("go").disabled = true;
  say("Starting…");
  try {
    const r = await fetch(`${API}/download`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ url: tabUrl, quality: $("q").value })
    });
    const j = await r.json();
    if (!r.ok) {
      if (j.license) await loadLicense();
      throw new Error(j.error || r.status);
    }
    poll(j.id);
  } catch (e) {
    say("✖ " + e.message, "err");
    refreshButtons();
  }
}

(async () => {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  tabUrl = (tab && tab.url) || "";
  if (isYoutubeVideo(tabUrl)) {
    $("title").textContent = (tab.title || tabUrl).replace(/ - YouTube$/, "");
    videoOk = true;
  } else {
    $("title").textContent = "Open a YouTube video first.";
  }
  $("go").addEventListener("click", start);
  $("act").addEventListener("click", activate);
  $("key").addEventListener("keydown", (e) => { if (e.key === "Enter") activate(); });
  await loadLicense();
})();
