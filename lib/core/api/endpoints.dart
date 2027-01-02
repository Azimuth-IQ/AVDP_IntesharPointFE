class Endpoints {
  static const login = '/api/auth/login';
  static const logout = '/api/auth/logout';
  static const changePassword = '/api/auth/change-password';
  // PROD-081: swaps a live session for a fresh one while the app is used.
  static const authRenew = '/api/auth/renew';
  static const authSetPin = '/api/auth/set-pin';
  static const authVerifyPin = '/api/auth/verify-pin';
  // PROD-193: the shop's app stops asking for its PIN (this takes the PIN), and asks again.
  static const posLockOff = '/api/auth/pos-lock/off';
  static const posLockOn = '/api/auth/pos-lock/on';
  // B-054 (A8): public, rate-limited; notifies the shop's parent agent.
  static const authForgotPassword = '/api/auth/forgot-password';

  static const healthGeneral = '/api/health/general';
  static const healthRam = '/api/health/ram';
  static const healthCpu = '/api/health/cpu';
  static const healthStorage = '/api/health/storage';

  static const entityCreate = '/api/entity/create';
  static const entityRead = '/api/entity/read';
  static const entityMe = '/api/entity/me'; // the caller's own entity (B-023)
  static const entityReadAll = '/api/entity/readall';
  // B-023 P1 paged reads: server-side picker search (HQ global, others own
  // subtree) and direct children for the load-on-expand hierarchy tree.
  static const entitySearch = '/api/entity/search';
  static const entityChildren = '/api/entity/children';
  static const entityReadWithChildren = '/api/entity/readwithchildren';
  /// The caller's own ancestor chain as display rows (id/name/type), nearest first.
  /// Replaces reading a parent's whole document just to print its name.
  static const entityChain = '/api/entity/chain';
  static const entityBranding = '/api/entity/branding';

  // POS slider management (HQ-only). The POS itself gets resolved sliders via
  // entityBranding at login — it never calls these.
  static const slider = '/api/slider';
  static const sliderReorder = '/api/slider/reorder';
  static const entityUpdate = '/api/entity/update';
  static const entityDelete = '/api/entity/delete';
  // What still hangs off an account, i.e. what blocks deleting it.
  static const entityDependents = '/api/entity/dependents';
  // Point (STORE/POS) management
  static const entitySetActive = '/api/entity/setActive';
  static const entityResetPassword = '/api/entity/resetPassword';
  // HQ users / supervisors management
  static const entityUsers = '/api/entity/users';
  static const entityUserAdd = '/api/entity/users/add';
  static const entityUserUpdate = '/api/entity/users/update';
  // UX-156: `remove` ARCHIVES the user (retired, restorable) — the path and verb
  // are kept so already-shipped APKs stop destroying accounts the moment the
  // server deploys.
  static const entityUserRemove = '/api/entity/users/remove';
  static const entityUsersArchived = '/api/entity/users/archived';
  static const entityUserRestore = '/api/entity/users/restore';
  static const entityUserResetTotp = '/api/entity/users/resetTotp';
  static const entityPosStats = '/api/entity/posStats';

  static const definitionCreate = '/api/inventory/definition/create';
  static const definitionRead = '/api/inventory/definition/read';
  static const definitionReadAll = '/api/inventory/definition/readall';
  static const definitionUpdate = '/api/inventory/definition/update';
  static const definitionAdoptCode = '/api/inventory/definition/adopt-code'; // PROD-056 HQ recovery
  static const definitionSyncNames = '/api/inventory/definition/sync-names'; // PROD-056 one-off catch-up
  static const definitionDelete = '/api/inventory/definition/delete';
  // PROD-023: a category's own template and/or "follows its company".
  static const definitionTemplate = '/api/inventory/definition/template';
  // B-081: per-agent voucher-definition visibility (HQ-only).
  static const definitionRestrict = '/api/inventory/definition/restrict';
  static const definitionRestrictions = '/api/inventory/definition/restrictions';

  static const productCreate = '/api/inventory/product/create';
  static const productBatch = '/api/inventory/product/batch';
  static const productRead = '/api/inventory/product/read';
  static const productReadByEntity = '/api/inventory/product/readByEntity';
  static const productSummaryByEntity = '/api/inventory/product/summaryByEntity';
  static const productReadByEntityAndSku = '/api/inventory/product/readByEntityAndSku';
  // Draw-on-print (pool model): a POS/sub-agent sells BY SKU, drawing one card from its
  // parent Main Agent's pool and debiting its withdrawal limit. Sellable = the SKUs it can
  // sell; draw = the atomic sale; draw/recover = lost-response idempotency re-fetch.
  static const productSellable = '/api/inventory/product/sellable';
  static const productDraw = '/api/inventory/product/draw';
  static const productDrawRecover = '/api/inventory/product/draw/recover';
  // B-086 bulk sale: pre-flight quote, the batched draw, and whole-batch recovery.
  static const productBulkQuote = '/api/inventory/product/bulk-quote';
  static const productDrawBulk = '/api/inventory/product/draw-bulk';
  static const productDrawRecoverBatch = '/api/inventory/product/draw/recover-batch';
  static const productPrintOperations = '/api/inventory/product/print-operations';
  /// UX-50: the TOTALS for exactly the rows [productPrintOperations] lists —
  /// one server-side $group instead of the client paging the window and adding
  /// it up itself. Same scoping and same filters as the feed.
  static const productPrintOperationsSummary =
      '/api/inventory/product/print-operations/summary';
  /// PROD-207, HQ: the way of one card by its serial number (upload, where it is, who sold it). Never its code.
  static const productTrace = '/api/inventory/product/trace';
  static const productConfirmPrint = '/api/inventory/product/confirmPrint';
  // Correcting a single voucher. These replace the general product/update and
  // product/delete, which are disabled server-side — the row menu used to call
  // update and simply got a 403.
  static const productSetStatus = '/api/inventory/product/setStatus';
  static const productSetPin = '/api/inventory/product/setPin';

  static const transactionCreate = '/api/transactions/create';
  static const transactionRead = '/api/transactions/read';
  static const transactionReadAll = '/api/transactions/readall';
  // B-023 P1: paged list (same tenancy as readall) + dashboard recent-N.
  static const transactionPage = '/api/transactions/page';
  static const transactionRecent = '/api/transactions/recent';
  static const transactionFeed = '/api/transactions/feed';
  static const transactionUpdate = '/api/transactions/update';
  static const transactionDelete = '/api/transactions/delete';

  static const logClient = '/api/logs/client';
  static const logQuery = '/api/logs';
  static const logRead = '/api/logs/read';

  // System Activity (HQ BFF, admin-only)
  static const entitySummary = '/api/entity/summary';
  static const adminOverview = '/api/admin/overview';
  static const adminUsers = '/api/admin/users';

  // App self-update (public GETs)
  static const appLatest = '/api/app/latest';
  static const appCheck = '/api/app/check';
  static const appDownload = '/api/app/download'; // public 302 → latest APK

  // Pricing / virtual balance
  static const companyCreate = '/api/company/create';
  static const companyReadAll = '/api/company/readall';
  static const companyUpdate = '/api/company/update';
  static const companyDelete = '/api/company/delete';
  static const companyTemplate = '/api/company/template'; // PROD-023
  static const companyRestrict = '/api/company/restrict';      // B-058 per-agent restriction
  static const companyRestrictions = '/api/company/restrictions';
  // PROD-037: a telecom company's own uploaded-cards screen, and HQ's management of those accounts.
  static const companyPortalMe = '/api/company-portal/me';
  static const companyPortalUploads = '/api/company-portal/uploads';
  static const companyPortalExported = '/api/company-portal/exported';
  static const companyAccounts = '/api/company-accounts';
  static const companyAccountsActive = '/api/company-accounts/active';
  static const companyAccountsPassword = '/api/company-accounts/password';
  static const companyAccountsActivity = '/api/company-accounts/activity';
  static const pricingCatalog = '/api/pricing/catalog';
  static const pricingSet = '/api/pricing/set';
  static const priceChanges = '/api/price-changes';             // PROD-040 HQ price-change log
  static const pricingSetBulk = '/api/pricing/set-bulk';       // B-059 Excel bulk apply
  static const pricingUnpricedAgents = '/api/pricing/unpriced-agents'; // B-060 HQ oversight
  static const pricingUnlock = '/api/pricing/unlock'; // PROD-026: a Main Agent opens pricing with the code
  static const pricingLock = '/api/pricing/lock';     // PROD-026: the page was left
  static const balance = '/api/balance';
  // Al-Rabiaa's cards (PROD-133, 25 Dec 2026): HQ's wallet there is its inventory; HQ gives main agents amounts of it,
  // opens the API's companies and sets every price. `mine/*` = a main agent reading its own part.
  static const nojoomMe = '/api/nojoom/me';
  static const nojoomMyMoves = '/api/nojoom/mine/moves';
  static const nojoomMyPrices = '/api/nojoom/mine/prices';
  static const nojoomMyReport = '/api/nojoom/mine/report';
  static const nojoomAgents = '/api/nojoom/agents';
  static const nojoomGive = '/api/nojoom/give';
  static const nojoomTakeBack = '/api/nojoom/take-back';
  static const nojoomWhole = '/api/nojoom/whole';
  static const nojoomMoves = '/api/nojoom/moves';
  static const nojoomPrices = '/api/nojoom/prices';
  static const nojoomPriceAccounts = '/api/nojoom/prices/accounts';
  static const nojoomPriceLosses = '/api/nojoom/prices/losses';
  static const nojoomPricesSync = '/api/nojoom/prices/sync';
  static const nojoomCompanies = '/api/nojoom/companies';
  static const nojoomCompanyOpen = '/api/nojoom/companies/open';
  static const nojoomCards = '/api/nojoom/cards';
  static const nojoomPublish = '/api/nojoom/cards/publish';
  static const nojoomCardCompany = '/api/nojoom/cards/company';
  static const nojoomStockFirst = '/api/nojoom/cards/stock-first';
  static const nojoomReport = '/api/nojoom/report';
  // Asiacell's top-ups and bundles (PROD-057) have the calls above and most of those below under their own address: see
  // `Supplier.at`. Only the families of the bundles are theirs alone.
  static const masalGroups = '/api/masal/groups';
  // HQ: the connection to the supplier the live cards are bought from at the moment of sale.
  static const supplierStatus = '/api/supplier/status';
  static const supplierConnection = '/api/supplier/connection';
  static const supplierTest = '/api/supplier/test';
  static const supplierWalletAdd = '/api/supplier/wallet/add';
  static const supplierWalletTakeOff = '/api/supplier/wallet/take-off';
  static const supplierWalletUse = '/api/supplier/wallet/use';
  static const supplierLowBelow = '/api/supplier/low-below';
  static const supplierSync = '/api/supplier/nojoom/sync';
  static const supplierOfferMap = '/api/supplier/offers/map';
  static const supplierOfferUnmap = '/api/supplier/offers/unmap';
  static const supplierOrders = '/api/supplier/orders';
  static const supplierReconcile = '/api/supplier/reconcile';
  static const supplierSimulator = '/api/supplier/simulator';
  static const supplierSimulatorFaults = '/api/supplier/simulator/faults';
  static const supplierSimulatorReset = '/api/supplier/simulator/reset';
  static String supplierOrderResolve(String id) => '/api/supplier/orders/$id/resolve';
  static const supplierStatement = '/api/supplier/statement';
  static const supplierStatementRefresh = '/api/supplier/statement/refresh';
  static const supplierSimulatorRefund = '/api/supplier/simulator/refund';
  static const supplierSimulatorBein = '/api/supplier/simulator/bein';
  static const supplierSimulatorWallet = '/api/supplier/simulator/wallet'; // PROD-133
  // What a shop needs to sell a supplier card (any signed-in account).
  static const liveBeinProvinces = '/api/live/bein-provinces';
  static const liveCheck = '/api/live/check'; // PROD-057: whether the customer's number takes this top-up or bundle
  // PROD-171: a card put on the customer's receiver.
  static const liveActivation = '/api/live/activation';
  static const liveActivationReceiver = '/api/live/activation/receiver';
  static const balanceGrant = '/api/balance/grant';
  static const balanceGrants = '/api/balance/grants';
  /// PROD-137: what each of a list of accounts has left (the rows a page shows), and the credit of the accounts
  /// directly under the caller in one answer — the agent's pages no longer download their whole network.
  static const balanceBulk = '/api/balance/bulk';
  static const balanceChildrenCredit = '/api/balance/children-credit';
  // B-034 take-back: the inverse of a grant.
  static const balanceReclaim = '/api/balance/reclaim';

  // POS-user quota + management
  static const posQuota = '/api/pos-quota';
  static const posQuotaChildren = '/api/pos-quota/children'; // PROD-200
  static const posQuotaGrant = '/api/pos-quota/grant';
  static const posQuotaGrants = '/api/pos-quota/grants';
  static const posQuotaReclaim = '/api/pos-quota/reclaim';
  // HQ network oversight (B-029): all agents' POS-slot rollup
  static const posQuotaNetwork = '/api/pos-quota/network';
  static const posQuotaNetworkSummary = '/api/pos-quota/network/summary';
  static const posQuotaNetworkExport = '/api/pos-quota/network/export'; // PROD-091 (HQ)
  static const posUsersList = '/api/pos-users/list'; // STORE children of a host agent (B-052)
  static const posUsersListPaged = '/api/pos-users/list/page'; // paged variant (B-023 P2)
  static const posUsersOnboard = '/api/pos-users/onboard';
  static const posUsersUpdate = '/api/pos-users/update';
  // C-12: revoke ARCHIVES the shop; these complete the lifecycle.
  static const posUsersRevoke = '/api/pos-users/revoke';
  static const posUsersArchived = '/api/pos-users/archived';
  static const posUsersExport = '/api/pos-users/export';
  static const posUsersActivity = '/api/pos-users/activity'; // PROD-059 «سجل الحركة»
  static const posUsersPurge = '/api/pos-users/purge';
  static const posUsersRestore = '/api/pos-users/restore';
  static const posUsersMove = '/api/pos-users/move'; // PROD-109: HQ moves a shop to another agent
  static const posUsersResetPin = '/api/pos-users/reset-pin';
  static const posUsersResetTotp = '/api/pos-users/reset-totp';
  static const posUsersResetPassword = '/api/pos-users/reset-password';
  // B-054 POS self endpoints (STORE-scoped server-side)
  static const posConfirmLocation = '/api/pos/confirm-location';
  static const posStatement = '/api/pos/statement';
  /// UX-51: the same statement, one page at a time (newest first), carrying the
  /// balances that bracket the page so the running total survives paging. The
  /// unpaged route above is kept server-side for already-shipped APKs only —
  /// this app must not call it.
  static const posStatementPage = '/api/pos/statement/page';

  // Chat / التواصل (B-057) — pairing enforced server-side
  static const chatThreads = '/api/chat/threads';
  static const chatMessages = '/api/chat/messages';
  static const chatSend = '/api/chat/send';
  static const chatRead = '/api/chat/read';

  // Reports (التقارير)
  static const reportsBalances = '/api/reports/balances';
  static const reportsTransfers = '/api/reports/transfers';
  static const reportsSales = '/api/reports/sales';
  static const reportsUploads = '/api/reports/uploads';
  static const reportsUploadBatches = '/api/reports/uploads/batches'; // PROD-045 one row per upload
  static const reportsPrices = '/api/reports/prices'; // PROD-053 prices for the reports, no pricing code
  static const reportsAgentPrices = '/api/reports/prices/agents'; // PROD-205 every agent's prices, for one file

  // Object storage
  static const storageUpload = '/api/storage/upload';

  // Voucher import batches (HQ-only). pause handles resume too via ?paused=.
  static const productBatches = '/api/inventory/batches';
  static const productBatchesMine = '/api/inventory/batches/mine'; // PROD-083: a main agent's own batches
  static const productBatchPause = '/api/inventory/batch/pause';
  static const productBatchDelete = '/api/inventory/batch';
  static const productBatchWithdraw = '/api/inventory/batch/withdraw';
  static const productBatchLock = '/api/inventory/batch/lock'; // PROD-212: whose code the next three ask for
  // C-09: pull a quantity of one SKU back from an agent's warehouse.
  static const productWithdrawStock = '/api/inventory/withdraw';
  // C-19: the second destination for a withdraw — out of the system for good,
  // recoverable by HQ via productRetireRestore.
  static const productTransferStock = '/api/inventory/transfer';
  static const productRetireStock = '/api/inventory/retire';
  static const productRetireRestore = '/api/inventory/retire/restore';
  static const productRetiredLots = '/api/inventory/retired';
  static const productBatchExport = '/api/inventory/batch/export';

  // Broadcast notifications. GET inbox + POST create share the base path;
  // mark-read is POST /api/notifications/{id}/read (built in the repository).
  static const notifications = '/api/notifications';
  static const notificationsSend = '/api/notifications';
  /// What HQ itself sent, newest first (HQ only).
  static const notificationsSent = '/api/notifications/sent';
  /// PROD-208: the bell of a shop: HQ's notices and the balance it received; and "seen up to this moment".
  static const notificationsBell = '/api/notifications/bell';
  static const notificationsSeen = '/api/notifications/seen';

  // Platform settings: the global working-hours toggle is a generic key/value
  // setting; the per-entity window is a targeted patch on the entity.
  static const settingsWorkingHours = '/api/settings/auth.workinghours.enabled';
  /// PROD-006: HQ's switch — may the sign-in screen show the Inteshar brand.
  static const settingsLoginShowInteshar = '/api/settings/branding.login.showInteshar';
  static const settingsWorkingHoursEntity = '/api/entity/workingHours';
  /// B-107: per-tier 2FA requirement. `<TIER>` is an EntityType name.
  ///
  /// The `$` was ESCAPED here, so every call — read and write, for all four
  /// tiers — hit the literal path `auth.totp.required.$tier` and `tier` was
  /// never interpolated. The write succeeded, the read-back returned what had
  /// just been written, and the switch stayed on, so the screen looked correct.
  /// But `SystemSettingHelper.isTotpRequiredFor` looks up
  /// `"auth.totp.required." + tier.name()`, which nothing ever wrote — so the
  /// toggle never required 2FA for anyone, and all four tier switches shared
  /// one key, meaning flipping any one changed what the other three displayed.
  static String settingsTotpRequired(String tier) =>
      '/api/settings/auth.totp.required.$tier';
}
