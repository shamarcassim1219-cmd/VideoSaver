const API = "http://127.0.0.1:8765";
const $ = (id) => document.getElementById(id);
let tabUrl = "";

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

async function poll(id) {
  for (;;) {
    try {
      const r = await fetch(`${API}/status?id=${id}`);
      const j = await r.json();
      if (j.state === "running") say(j.text || "Downloading…");
      else if (j.state === "done") { say("✔ Done\n" + (j.file || ""), "ok"); $("go").disabled = false; return; }
      else { say("✖ " + (j.text || "Failed"), "err"); $("go").disabled = false; return; }
    } catch (e) {
      say("Lost connection to the helper.", "err"); $("go").disabled = false; return;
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
    if (!r.ok) throw new Error(j.error || r.status);
    poll(j.id);
  } catch (e) {
    say("Helper is not running or refused the request.\nStart it with:  python helper.py\n(" + e.message + ")", "err");
    $("go").disabled = false;
  }
}

(async () => {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  tabUrl = (tab && tab.url) || "";
  if (isYoutubeVideo(tabUrl)) {
    $("title").textContent = (tab.title || tabUrl).replace(/ - YouTube$/, "");
    $("go").disabled = false;
  } else {
    $("title").textContent = "Open a YouTube video first.";
  }
  $("go").addEventListener("click", start);
})();
