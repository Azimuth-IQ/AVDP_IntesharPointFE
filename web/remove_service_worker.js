'use strict';
// PROD-139 — served at the address of Flutter's caching worker (flutter_service_worker.js; see the Dockerfile).
//
// The site used to register a worker there that answered the build files from its own cache, so the first load
// after a release ran the old site. The site no longer registers a worker (web/flutter_bootstrap.js). A browser
// that still has the old one asks for this address on its next visit, finds this file instead, and installs it.
// Its only job is to remove itself:
//   1. take over at once;
//   2. delete the caches the old worker kept;
//   3. unregister;
//   4. reload the tabs the old worker controlled, so they load the site from the server.
// It has no `fetch` handler: while it lives, every request goes to the network.
//
// One reload, not a loop. During a release the old and the new app servers answer side by side for a few minutes:
// a tab reloaded by this file can be handed the OLD start-up file by a server not replaced yet, which registers
// this address again. So the time of a reload is kept (in a cache of its own, the only storage a worker has
// besides IndexedDB), and a second visit to this file within RELOAD_GAP_MS cleans up without reloading — the
// next ordinary load of the page is then clean.
const FLUTTER_CACHES = ['flutter-app-manifest', 'flutter-temp-cache', 'flutter-app-cache'];
const MARK_CACHE = 'inteshar-worker-removed';
const MARK_KEY = '/__worker_removed_at';
const RELOAD_GAP_MS = 5 * 60 * 1000;

async function reloadedRecently() {
  try {
    const mark = await (await caches.open(MARK_CACHE)).match(MARK_KEY);
    const at = mark ? Number(await mark.text()) : 0;
    return at > 0 && Date.now() - at < RELOAD_GAP_MS;
  } catch (e) {
    return false;
  }
}

async function noteReload() {
  try {
    await (await caches.open(MARK_CACHE)).put(MARK_KEY, new Response(String(Date.now())));
  } catch (e) { /* no storage: the gap is not kept, the servers settle within minutes anyway */ }
}

self.addEventListener('install', () => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const again = await reloadedRecently();
    try {
      await Promise.all(FLUTTER_CACHES.map((name) => caches.delete(name)));
    } catch (e) { /* nothing kept */ }
    let tabs = [];
    try {
      await self.clients.claim();
      tabs = await self.clients.matchAll({ type: 'window' });
    } catch (e) { /* no tab to reload */ }
    try {
      await self.registration.unregister();
    } catch (e) { /* already gone */ }
    if (again) return;
    await noteReload();
    for (const tab of tabs) {
      try {
        // The same address again: the page reloads onto the build the server has now.
        await tab.navigate(tab.url);
      } catch (e) { /* the tab went away, or the browser will not let a worker move it: its next load is clean */ }
    }
  })());
});
