{{flutter_js}}
{{flutter_build_config}}

// PROD-139 — the site no longer keeps a copy of itself in the browser.
//
// Flutter's default start-up registers a service worker that answers this file and main.dart.js from its own
// cache first. After a release that made the first load run the OLD site (the second load got the new one), and
// an agent kept slow pages a fix had already removed. The build files are served `no-cache` (nginx.conf), so
// without the worker every load asks the server and one load is enough.
//
// A browser that still has the old worker is cleaned up from two sides:
//   - the worker's address now serves remove_service_worker.js, which empties the cache, unregisters and
//     reloads the tabs it controlled (the browser picks it up on its next visit);
//   - the lines below remove any registration and cache that are still around when this file does run.
(function () {
  try {
    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.getRegistrations().then(function (registrations) {
        registrations.forEach(function (registration) { registration.unregister(); });
      }).catch(function () {});
    }
    if ('caches' in window) {
      ['flutter-app-manifest', 'flutter-temp-cache', 'flutter-app-cache'].forEach(function (name) {
        caches.delete(name).catch(function () {});
      });
    }
  } catch (e) { /* an old or locked-down browser: nothing to clean */ }
})();

_flutter.loader.load();
