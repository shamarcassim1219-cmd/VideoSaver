(function () {
  if (window.__vsInit) return;
  window.__vsInit = true;

  var st = document.createElement('style');
  st.textContent = '.vs-btn{position:absolute;top:6px;left:6px;z-index:1;' +
    'background:rgba(21,101,192,.95);color:#fff;border-radius:50%;width:34px;height:34px;' +
    'font:18px/34px sans-serif;text-align:center;box-shadow:0 1px 4px rgba(0,0,0,.6);' +
    'cursor:pointer;padding:0;margin:0;pointer-events:auto}';
  document.documentElement.appendChild(st);

  function isVid(h) {
    return /^https:\/\/(www\.|m\.)?youtube\.com\/(watch\?|shorts\/)/.test(h);
  }

  function looksLikeThumb(a) {
    if (/thumbnail/i.test(a.className || '')) return true;
    return !!a.querySelector('img, yt-image, yt-img-shadow, ytm-thumbnail-cover, yt-thumbnail-view-model, .yt-core-image');
  }

  function scan() {
    var as = document.querySelectorAll('a[href*="/watch?v="], a[href*="/shorts/"]');
    for (var i = 0; i < as.length; i++) {
      var a = as[i];
      if (a.__vs) continue;
      if (!isVid(a.href)) continue;
      if (a.closest('.html5-video-player, #movie_player')) continue;
      var r = a.getBoundingClientRect();
      if (r.width < 120 || r.height < 60) continue;
      if (!looksLikeThumb(a)) continue;
      a.__vs = 1;
      if (getComputedStyle(a).position === 'static') a.style.position = 'relative';
      // own stacking context: the button stays under YouTube's sticky player / header while scrolling
      a.style.isolation = 'isolate';
      var b = document.createElement('span');
      b.className = 'vs-btn';
      b.textContent = '⬇';
      a.appendChild(b);
    }
  }

  // capture on window so YouTube's own handlers never see the tap (no page navigation)
  window.addEventListener('click', function (e) {
    var t = e.target;
    var b = t && t.closest ? t.closest('.vs-btn') : null;
    if (!b) return;
    e.preventDefault();
    e.stopPropagation();
    e.stopImmediatePropagation();
    var a = b.closest('a');
    if (a && a.href && window.VSAndroid) window.VSAndroid.dl(a.href);
  }, true);

  var tm = null;
  new MutationObserver(function () {
    if (tm) return;
    tm = setTimeout(function () { tm = null; scan(); }, 400);
  }).observe(document.documentElement, { childList: true, subtree: true });
  scan();
  setInterval(scan, 2000);
})();
