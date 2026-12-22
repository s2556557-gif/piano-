/* =====================================================================
   琴譜館 OpusNote — Progressive Web App Service Worker (Offline Engine)
   • Pre-caches entire app shell (HTML, CSS, JS, dual notation engines, icons)
   • Automatically caches every opened .mxl score for offline playback
   • Supports bulk "下載全部 45 首全譜離線包" via postMessage
   ===================================================================== */

const SHELL_CACHE = "opusnote-shell-v3";
const SCORES_CACHE = "opusnote-scores-v1";

const SHELL_ASSETS = [
  "./",
  "./index.html",
  "./styles.css",
  "./manifest.webmanifest",
  "./vendor/abcjs-audio.css",
  "./vendor/abcjs-basic-min.js",
  "./vendor/jszip.min.js",
  "./vendor/opensheetmusicdisplay.min.js",
  "./js/mxl-engine.js",
  "./js/piano-synth.js",
  "./js/midi-parser.js",
  "./js/musicxml-parser.js",
  "./js/scores.js",
  "./js/app.js",
  "./icons/icon-192.png",
  "./icons/icon-512.png",
  "./icons/icon-maskable-512.png",
  "./icons/apple-touch-icon.png"
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(SHELL_CACHE).then(async (cache) => {
      // Cache individually so one optional asset never breaks install
      await Promise.allSettled(
        SHELL_ASSETS.map((url) =>
          cache.add(new Request(url, { cache: "reload" })).catch(() => {})
        )
      );
    }).then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys
          .filter((k) => k !== SHELL_CACHE && k !== SCORES_CACHE)
          .map((k) => caches.delete(k))
      )
    ).then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET") return;

  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;

  // Live search API always hits network
  if (url.pathname.startsWith("/api/")) {
    event.respondWith(
      fetch(req).catch(() =>
        new Response(
          JSON.stringify({ offline: true, results: [] }),
          { status: 503, headers: { "Content-Type": "application/json; charset=utf-8" } }
        )
      )
    );
    return;
  }

  // MusicXML (.mxl / .xml) scores -> Cache-first with background save
  if (/\/scores\/.*\.(mxl|xml|musicxml|mid|abc)$/i.test(url.pathname)) {
    event.respondWith(
      caches.open(SCORES_CACHE).then(async (cache) => {
        const cached = await cache.match(req);
        if (cached) return cached;
        const fresh = await fetch(req);
        if (fresh && fresh.ok) {
          cache.put(req, fresh.clone()).catch(() => {});
        }
        return fresh;
      })
    );
    return;
  }

  // HTML navigation -> Network-first so updates arrive, fallback to cached shell offline
  if (req.mode === "navigate" || url.pathname === "/" || url.pathname.endsWith("/index.html")) {
    event.respondWith(
      fetch(req)
        .then((res) => {
          if (res && res.ok) {
            const copy = res.clone();
            caches.open(SHELL_CACHE).then((c) => c.put("./index.html", copy)).catch(() => {});
          }
          return res;
        })
        .catch(() => caches.match("./index.html").then((r) => r || caches.match("./")))
    );
    return;
  }

  // Static app shell -> Stale-while-revalidate (instant offline load + silent refresh)
  event.respondWith(
    caches.open(SHELL_CACHE).then(async (cache) => {
      const cached = await cache.match(req);
      const netPromise = fetch(req)
        .then((res) => {
          if (res && res.ok) cache.put(req, res.clone()).catch(() => {});
          return res;
        })
        .catch(() => cached);
      return cached || netPromise;
    })
  );
});

// Bulk offline score caching & status query messages from app UI
self.addEventListener("message", async (event) => {
  const data = event.data || {};
  const reply = (payload) => {
    if (event.source && event.source.postMessage) {
      event.source.postMessage(payload);
    }
  };

  if (data.type === "GET_CACHE_STATUS") {
    const cache = await caches.open(SCORES_CACHE);
    const keys = await cache.keys();
    reply({ type: "CACHE_STATUS", cachedCount: keys.length });
    return;
  }

  if (data.type === "CACHE_ALL_SCORES" && Array.isArray(data.urls)) {
    const cache = await caches.open(SCORES_CACHE);
    const total = data.urls.length;
    let done = 0;
    let ok = 0;
    for (const u of data.urls) {
      try {
        const already = await cache.match(u);
        if (already) {
          ok++;
        } else {
          const res = await fetch(u);
          if (res && res.ok) {
            await cache.put(u, res);
            ok++;
          }
        }
      } catch (_) {}
      done++;
      reply({ type: "CACHE_PROGRESS", done, total, ok });
    }
    reply({ type: "CACHE_COMPLETE", done, total, ok });
    return;
  }

  if (data.type === "CLEAR_SCORES_CACHE") {
    await caches.delete(SCORES_CACHE);
    reply({ type: "CACHE_STATUS", cachedCount: 0 });
  }
});
