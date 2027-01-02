# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project overview

**Inteshar Point** is the Flutter client (UAT/production-targeted) for an Iraqi voucher distribution company. It talks to a Spring Boot + MongoDB backend. The backend source lives at the monorepo sibling `Dev/Inteshar Project/avdp_inteshar_be/src/main/java/...` and is the authoritative reference when the API behaves unexpectedly. The Postman collection is a sketch — trust the Java source over Postman.

---

## Commands

```bash
# Install / update packages
flutter pub get

# Run on a connected device or emulator
flutter run

# Analyze (zero warnings is the bar before declaring a milestone done)
flutter analyze

# Run tests
flutter test

# Run a single test file
flutter test test/widget_test.dart

# Code generation — NOT USED here (models are hand-written; freezed is in pubspec but unused — see Models below). Kept for reference only:
dart run build_runner build -d

# Watch mode for code generation
dart run build_runner watch -d
```

---

## Architecture

### State + routing

- **Riverpod** (`flutter_riverpod`) for all state. Providers are declared at the module level and consumed via `ref.watch` / `ref.read`.
- **GoRouter** (`routerProvider` in `lib/app/router.dart`) with a `refreshListenable` that fires on every `authStateProvider` change. All role-based redirects live in the router's `redirect` callback.
- The signed-in role (`EntityType`) determines which route prefix a user lands on: `/hq/*`, `/agent1/*`, `/agent2/*`, `/store/*`, or `/pos/*`.

### HTTP layer

`ApiClient` (`lib/core/api/api_client.dart`) wraps Dio. The `_AuthInterceptor` injects `Authorization: Bearer <token>` from `SessionStorage` on every request and converts `DioException` into `ApiException`.

**Three distinct response shapes from the backend — handle each differently:**

| Endpoint | Shape | How to parse |
|---|---|---|
| `POST /api/auth/login` | `{ "token": "..." }` (top-level, no envelope) | Read `response.data['token']` directly |
| All other endpoints | `{ "status": int, "message": "...", "data": T }` | Use `ApiClient.unwrap(response, parse)` |
| `GET /api/health/*` | Raw `Map<String,Object>` | Return `response.data` as-is |

### Session storage

`SessionStorage` (`lib/core/storage/session_storage.dart`) is a global singleton (`final sessionStorage = SessionStorage()`). It persists JWT, base URL, entity id, entity type, and phone to `SharedPreferences`. The base URL defaults to `http://localhost:8080` and is user-configurable in-app.

### Feature structure

Each feature under `lib/features/` follows: `data/` (repository) → `application/` (Riverpod controllers) → `presentation/` (pages). There is no use-case layer — one repository per feature is intentional for this demo.

### Models

Models are hand-written with `fromJson`/`toJson`/`copyWith` — **freezed code generation is not currently in use** even though it is in `pubspec.yaml`. Do not add `.freezed.dart`/`.g.dart` imports.

Key model conventions:
- All IDs are `String` (even when numeric on the wire).
- Money/amounts/prices are `String` on the wire; parse to `int` in the UI only.
- `Product` and `AppTransaction` carry `int? version` (Mongo `@Version`). Always round-trip `version` on PUTs — build update payloads from the last server response, not from in-memory copies.
- The transaction class is named `AppTransaction` (not `Transaction`) to avoid conflicts.

---

## Critical backend quirks

1. **Saving an account (`PUT /api/entity/update`) keeps its users as they are**, whether the payload names them without passwords (PROD-150) or leaves them out (`includeUsers: false`, PROD-215: until then that signed all of them out and asked each for a new password). A password in the payload is a NEW one: it signs the user out.

2. **Never PUT a parent again to "restore" a child's link.** The server keeps `childrenIds` itself since August 2026; that old workaround cost the parent's users their passwords.

3. **`DELETE /api/transactions/delete` takes a JSON body** `{ "id": "..." }`, not a query param. All other DELETEs use query params. See `TransactionRepository.delete`.

4. **`GET /api/entity/readwithchildren` returns `Map<Integer, List<Entity>>`** keyed by BFS depth as string integers (`"0"` = root, `"1"` = direct children, `"2"` = grandchildren). Do not assume the keys are parent IDs.

5. **`GET /api/inventory/product/readByEntity?entityId=`** filters on `currentOwner == entityId` only — not the historical `owners` list. Inventory now exposes `/product/readByEntityAndSku`, `/product/summaryByEntity`, `/product/readByEntityValue`, `/product/readFullInventoryValue` — page/aggregate server-side rather than bulk-filtering client-side.

6. **`TransactionProcessor` does not filter by `ProductStatus`** when picking products to move. Always pre-flight check client-side that the source has ≥ `amount` `AVAILABLE` units of each SKU before submitting a transaction.

7. **Voucher PINs — rule for the whole project (the owner, 24 Dec 2026, PROD-167): the PIN of an unsold card is never on a screen or in a file, HQ included.** It arrives only in the answer to the shop's sale (`draw`, `draw-bulk`), and later in `draw/recover` for the shop that sold it (its «التقارير»: reprint, copy). Every other answer has `pin: null`. The upload preview draws dots (`maskedPin`); the result file of an upload and the TXT list of a batch carry no PIN. `prod_167_unsold_pin_never_shown_test.dart` lists the only files that may touch `.pin`; adding one needs the owner's word. The sale flips `AVAILABLE→PRINTED` server-side in one step; `sendForPrinting` is the old one, unused. The legacy `PUT /api/inventory/product/update` print-update path is disabled in the controller; reveal == consumption (one tap, no resell).

8. **A session ends after 2 hours unused and renews itself while used** (PROD-106, 16 Dec: `SessionRenewal` renews once the token is 20 min old and every request sends `X-Session-Idle: 1`, which gets the 2-hour token; apps without it get 7 days — PROD-081). Only POS accounts (the shop's login on the app) keep one sign-in; every website account (HQ, agents, shop owners, companies) may be signed in on several devices (PROD-106, final rule 16 Dec). The print check runs once after an app update and then only while it fails (PROD-113). «تذكّر رقم الهاتف وكلمة السر» starts ticked in the installed app. On a 401, clear session and redirect to `/login`. A network failure while opening the app does NOT end the session — it opens from the saved account (`last_me_v1`).

9. **Public (no JWT): `/api/auth/login`, `POST /api/logs/client`, `GET /api/app/latest`, `GET /api/app/check`.** Health endpoints, entity-create, everything else requires a JWT. A clean MongoDB has no users, so the app cannot bootstrap itself — see "Seeding a fresh backend" below.

10. **Transaction processor polls every 1 s.** Poll `GET /transactions/read?id=` every 1.5–2 s, cap at 30 s. Show `processMessage` verbatim on `FAILED` rows.

---

## Seeding a fresh backend

A clean MongoDB has no users, making login impossible. Seed the root admin directly via `mongosh` once:

```js
use avdp;
const BCRYPT_PASSWORD = "$2a$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy";
db.entities.replaceOne(
  { _id: "inteshar-1" },
  {
    _id: "inteshar-1",
    meta: { name: "Inteshar", slogan: "lead the way, sir ...", description: "leading company in voucher distribution", logoUrl: "", backgroundUrl: "", sliderImagesUrl: [] },
    parent: "", type: "INTESHAR", childrenIds: [], productsIds: [],
    users: [{ id: "u-1", phone: "07701234567", password: BCRYPT_PASSWORD, role: "ADMIN" }]
  },
  { upsert: true }
);
```

Login (this local-seed example): `07701234567` / `password`. (The UAT HQ admin is `07705371953`; its password is held by the owner, never written down here — see the root CLAUDE.md.) Everything else can be built from inside the app using the "Seed demo" button (visible on the HQ dashboard when fewer than two entities exist).

MongoDB dev URI: `mongodb://admin:password@localhost:27017/avdp?authSource=admin`

---

## HQ's users: sections and buttons (PROD-204)

- HQ chooses for each of its users which sections of the menu and which buttons inside them are open («المستخدمون /
  المشرفون»). `lib/core/auth/hq_sections.dart` lists them; the server's `Auth/Services/HqSections.java` holds the same
  list, same keys, same order, with the requests behind each line, and it decides: what isn't open answers 403 with
  `HQ_SECTION`.
- **A new HQ page or button needs its line on both sides** and asks `ref.shows('<key>')` before it is drawn
  (`mayChange(supplier, part)` on the suppliers' pages). `prod_204_hq_sections_test.dart` compares the two lists,
  `prod_204_hq_buttons_test.dart` opens every page with and without each button.
- `effectiveHqOptions == null` = everything (full access, agents, shops).

---

## Website builds reach the browser by themselves (PROD-139)

- **No service worker.** `web/flutter_bootstrap.js` is our own start-up file and registers none; the build files are
  served `no-cache` (`nginx.conf`), so one load is always the newest build. Flutter's default worker answered
  `flutter_bootstrap.js` and `main.dart.js` from its cache first: the first load after a release ran the OLD site.
  Do not go back to the default bootstrap or `--pwa-strategy=offline-first`.
- `web/remove_service_worker.js` is copied by the `Dockerfile` to the worker's old address
  (`flutter_service_worker.js`). Its only job is to remove the old worker from a browser that still has it (empty the
  caches, unregister, reload its tabs). Keep it: a browser may come back months later.
- **The icon font has its checksum in its address (PROD-155).** Each build makes a new `MaterialIcons-Regular.otf` with
  only the icons it uses, under the same name; browsers kept the old one for 7 days and drew new icons blank. The
  `Dockerfile` runs `tool/stamp_web_fonts.sh`, and `/assets/` is served `no-cache`.
- **A picture from another site** is read first and, when that site refuses, shown as a web element
  (`net_picture_provider_web.dart`). Flutter places web elements from the left edge and expects a left-to-right page, so
  `web/index.html` says no `dir` and has no rule about Flutter's layers: one such rule left the page white on every
  iPhone (PROD-180).
- **Every website build is stamped** by CI (`uat.yml`, `prod.yml`): `--dart-define=WEB_BUILD=<run number>` and the
  same number in `build/web/build.json`. `lib/features/update/` (`web_release_controller.dart`, `web_release_gate.dart`)
  compares the two: at the sign-in page the site reloads by itself; on any other page it shows a strip with «تحديث»
  and never reloads on its own. A build that is not stamped (local run, tests, the Android app) does none of this.
- The request log names the build: `X-App-Version: 1.0.0+1 web.<run number>`.

## Text fields on an iPhone (PROD-185, PROD-209)

- `web/flutter_bootstrap.js` repairs two things of Flutter's engine, in an iPhone or iPad only: a tap on the cursor
  brings the phone's menu (Paste, Select), and the field of the sign-in form that is not being typed in gets a size.
  Safari does not count a field without one and then fills the phone number only. After a Flutter update look at both
  in an iPhone (simulated or real); the tests only see that the lines are there and that the engine still names its
  parts that way.
- The sign-in hands phone and password over ONCE, when it is complete (`finishAutofillContext` on `LoginDone`), and one
  `AutofillGroup` stands around the six digits too. Safari forgets a pair as soon as something is typed into another
  field: handed over before the digits, agents and HQ were never asked to keep it.
- The website never stores a password itself; only the Android app does, encrypted (PROD-080).
- A field with dots that isn't the account's password (the shop's PIN) says `pinAutofill` and calls `forgetTypedPin()` when its
  page goes (PROD-214): Safari offers the kept password in every field with dots, and one tap put its digits into the new PIN.
- Arabic letters in `IntesharType.mono` come from our own `CodecPro` (PROD-210). Without it «د.ع» beside a price is
  empty squares until Google's font server answers.

## Sharing a sold card (PROD-195, PROD-213)

- Everything that opens the phone's share window goes through `lib/core/utils/share_text.dart`. A sold card uses
  `shareOrCopy(text, picture: …)`: the picture with the text under it. **On an iPhone the picture goes alone and the text
  waits on the clipboard** (WhatsApp there drops the picture when it gets both), and the picture has to be ready before the
  tap: Safari opens the window only right after one.
- The picture (`card_picture.dart`) is drawn on the shop's own device and never goes to our server. `pictureOfSoldCard`
  fills it from HQ's template; `CardPicture` holds finished texts and never touches `.pin` (PROD-167).
- What happened is said inside the open sheet (`PosNote`): a message from `showOk`/`showError` stands behind the sheet,
  where nobody sees it.

## How a session ends, and where the shop's notices come from

- A session that ends by itself (401, two hours unused, closed elsewhere) is announced with `endSession` and the
  server's reason once the stored session is erased (`lib/core/api/session_invalidation.dart`); the sign-in page opens
  and says why (PROD-182). Do not announce it another way: a page was left standing without an account.
- **The two PIN pages are doors, not places (PROD-214).** In a browser «back» opens any address the app has shown, also one
  whose work is done: the page for a first PIN came back after the PIN was saved and refused every new one. Both have a
  `redirect` in the router (session open → the shop's home; a first PIN only after the server said there is none) and
  are never the page to come back to (`return_to.dart`). A new page that may stand only once needs the same.
- The number on the shop's bell rides on the balance the home page already reads once a minute (`unreadNotices`,
  PROD-208). No page may add a call per shop per minute of its own (PROD-186).
- An app update is saved in the app's own folder and its obstacles are named (`UpdateObstacle`, PROD-143).

---

## Role-based navigation

| `EntityType` | Home route | Available sections |
|---|---|---|
| `INTESHAR` | `/hq/home` | System Activity (`/hq/home` landing), Hierarchy, Catalog/Templates, Companies, Main/Sub agents, Inventory, Batch add, Transactions |
| `AGENT1` | `/agent1/home` | Hierarchy, Inventory, Transactions, Pricing (`/agent1/pricing`) |
| `AGENT2` | `/agent2/home` | Hierarchy, Inventory, Transactions |
| `STORE` | `/store/home` | Inventory, Transactions, POS terminals |
| `USER` on `STORE` | `/pos/home` | POS voucher picker, Printer |

A `USER`-role login on a `STORE` entity is treated as a POS session (`isPosUser = true` in `AuthAuthenticated`). There is no backend `POS` entity type — the POS slot is a client-side filter over the store's `AVAILABLE` products where `currentOwner == storeId`.

---

## Printing (CR-06 — one byte stream, many transports)

**The receipt is built once and every transport sends those exact bytes.** That is the
whole design; do not add a path that re-renders content instead of sending bytes.

- `escpos_builder.dart` is the **single source of bytes** (58 mm, `esc_pos_utils_plus`).
  `buildVoucherPrintJob()` returns a `PrintJob` = ESC/POS bytes **+** a plain-text twin
  that ONLY the lossy vendor-intent path may use. Callers build one job and never branch
  on the terminal's brand.
- **PROD-124 (19 Dec): the picture has two forms of the same pixels.** `PrintJob.bytes` = strips cut in white
  space, for a printer on a link (Bluetooth, USB, network); `PrintJob.serviceBytes` = ONE picture, for the built-in
  print services (Sunmi, ROVOO/Centerm). A receipt is `ESC a 1`, `GS v 0` commands back to back, the paper feed —
  **never call `Generator.imageRaster`/`text` straight into a receipt**: the library puts `FS .` before each one and
  the ROVOO prints it as an empty line (white stripes through the receipt). Use `escPosRaster` (`receipt_raster.dart`).
- `PrinterService` (`lib/core/printing/printer_service.dart`, provider
  `printerServiceProvider`) owns the connection; its `send(PrintJob)` is the only code
  that knows how bytes reach paper. `PrintQueue` serializes jobs.
- Transports, in detection order (`PrinterTransport`):
  1. **Sunmi** inner head — `IWoyouService` AIDL `sendRAWData` (`sunmi_printer.dart`).
     **The only path confirmed on real hardware (Sunmi V2, Android 7.1). Do not regress it.**
  2. **Bluetooth Classic SPP** — `transports/spp_printer.dart` → `SppPrinterChannel.kt`
     (RFCOMM `00001101-0000-1000-8000-00805F9B34FB`). **`flutter_blue_plus` is BLE/GATT
     ONLY** — it has no `createRfcommSocket` — while nearly every ESC/POS thermal printer
     is Classic. That mismatch, not the UI, is why external printers never connected.
  3. **USB (OTG)** — `transports/usb_printer.dart` → `UsbPrinterChannel.kt`.
  4. **Network TCP :9100** — `transports/network_printer.dart`, pure Dart, conditional
     import so the web build still compiles.
  5. **Vendor `ACTION_SEND` intent** (Rovo/BLD) — last resort, `isApproximate == true`;
     the UI must say its output differs. It cannot accept bytes at all.
- **Auto-connect** (`auto_connect.dart`, pure + tested): Sunmi → remembered
  transport+address → **exactly one** plausible candidate. Two candidates and nothing
  remembered ⇒ connect to NOTHING and set `PrinterStatus.needsChoice`. Only printer-class
  or printer-named devices are candidates, so a paired headset is never adopted. The
  vendor intent is never persisted, or it would outrank a real printer paired later.
- The remembered target is persisted as JSON (`last_printer_target`); the pre-CR-06
  `last_printer_id` MAC is still read back as a BLE target so existing shops keep theirs.
- Bonded **Classic** devices and BLE scan results are **different lists** — never merge
  them in the UI.
- Android 12+ needs runtime `BLUETOOTH_SCAN`/`BLUETOOTH_CONNECT`; Android only (every
  transport degrades to empty/unsupported elsewhere).

---

## Shared widgets

- `AppScaffold` — navigation rail (tablet) / bottom nav (phone) per role; takes a `role` string matching `EntityType.name`.
- `EmptyState` — use on every list page when the list is empty.
- `ErrorState` — use on every `AsyncValue.error` path with a retry button.
- `RoleBadge` — colored chip showing entity type.
