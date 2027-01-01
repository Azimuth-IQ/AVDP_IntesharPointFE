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

// PROD-185 — on an iPhone a tap on the cursor brings the phone's own menu: Paste, Select, Select All.
//
// Flutter's engine answers every tap on the field that is being typed in by moving it off the page for a tenth of a
// second, so that the page does not jump when the keyboard comes up. The phone closes its menu with that: into a field
// that already had text nothing could be pasted, and nothing could be copied out of it. While the keyboard is up there
// is nothing left to jump, so the engine does not get to hear of that tap. Look at it in an iPhone after a Flutter
// update: type into a field, tap the cursor, the menu must come.
(function () {
  try {
    var view = window.visualViewport;
    if (!view || !(navigator.maxTouchPoints > 0) || !/iPhone|iPad|iPod|Macintosh/.test(navigator.userAgent)) return;
    document.addEventListener('click', function (event) {
      var field = event.target;
      var typedIn = field === document.activeElement && !!field.classList && field.classList.contains('flt-text-editing');
      if (typedIn && view.height * view.scale < window.innerHeight - 120) event.stopImmediatePropagation();
    }, true);
  } catch (e) { /* as before: the menu comes only in an empty field */ }
})();

// PROD-209 — an iPhone gives back the phone number AND the password.
//
// Of the sign-in form Flutter puts only the field that is being typed in on the page; the other one stays there without
// a size. Safari does not count a field without a size: it kept the pair but offered «Fill User Name» only, and the
// password stayed empty. With a size (it stays invisible and no tap reaches it) Safari sees both and fills both. On a Mac
// Flutter does the same by itself. Only an iPhone or iPad knows `-webkit-touch-callout`.
(function () {
  try {
    var look = document.createElement('style');
    look.textContent = '@supports (-webkit-touch-callout: none) {' +
      ' flt-text-editing-host form > input[autocomplete]:not(.flt-text-editing) {' +
      ' width: 60px !important; height: 20px !important; pointer-events: none; } }';
    document.head.appendChild(look);
  } catch (e) { /* the iPhone fills the phone number only, as before */ }
})();

_flutter.loader.load();
