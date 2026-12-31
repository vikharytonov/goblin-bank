# GoblinBank — V1 Task List

**Plan:** [tasks/plan.md](plan.md) | **Spec:** [SPEC.md](../SPEC.md) | **Constraints:** [CONSTRAINTS.md](../CONSTRAINTS.md)

> **Agent Execution Rule:** For every task below, follow **TDD (`Red -> Green`) → `./scripts/test.sh` & `./scripts/lint.sh` → Code Review against `SPEC.md` & `CONSTRAINTS.md` → Conventional Commit → check `[x]`**.

---

## Phase 1: Foundation & Test Harness

### Task 1: Docker Lua 5.1 Test/Lint Runner & Pure-Lua Test Harness
**Description:** Create the lightweight Docker image (`lua5.1` + `luacheck`), `.luacheckrc` configured for Lua 5.1 and WoW Classic globals, shell wrappers `scripts/test.sh` and `scripts/lint.sh`, and a zero-dependency pure-Lua test runner (`tests/run_tests.lua`) supporting test discovery, assertions (`assertEqual`, `assertTableEqual`, `assertThrows`), and non-zero exit on failure.

**Acceptance criteria:**
- [x] `docker build -t goblin-bank-test .` succeeds and includes `lua5.1` and `luacheck`.
- [x] `./scripts/test.sh` executes `tests/run_tests.lua` inside Docker (supporting optional single-file argument) and exits non-zero when an assertion fails.
- [x] `./scripts/lint.sh` runs `luacheck` with `.luacheckrc` (`std = "lua51"`) and exits `0` with `0` warnings.

**Verification:**
- [x] Build succeeds: `docker build -t goblin-bank-test .`
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** None

**Files likely touched:**
- `Dockerfile`
- `.luacheckrc`
- `scripts/test.sh`
- `scripts/lint.sh`
- `tests/run_tests.lua`

**Estimated scope:** Medium (5 files)

---

### Task 2: Addon Manifest, Namespace, Copper Formatter & Local Install Script
**Description:** Scaffold `GoblinBank.toc` (`## Interface: 16001`, `## SavedVariables: GoblinBankDB`), `Core/Namespace.lua` (category taxonomy constants and DB schema version), `Core/Money.lua` (signed copper-to-gold/silver/copper formatting and safe integer math), unit tests, and `scripts/install-local.sh` to symlink the repo into `_forever_/Interface/AddOns/GoblinBank`.

**Acceptance criteria:**
- [x] `GoblinBank.toc` declares `## Interface: 16001`, `## SavedVariables: GoblinBankDB`, and lists Core files in dependency order.
- [x] `Core/Money.lua` formats `0`, positive, negative, and large copper values (`>= 100000000c`) accurately without floating-point drift.
- [x] `scripts/install-local.sh` auto-detects `_forever_/Interface/AddOns` or accepts a custom path and creates/updates the `GoblinBank` symlink safely without deleting non-symlink directories.

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_money.lua`
- [x] Lint passes: `./scripts/lint.sh`
- [x] Manual check: `./scripts/install-local.sh --dry-run` prints the detected `_forever_/Interface/AddOns/GoblinBank` target path.

**Dependencies:** Task 1

**Files likely touched:**
- `GoblinBank.toc`
- `Core/Namespace.lua`
- `Core/Money.lua`
- `tests/test_money.lua`
- `scripts/install-local.sh`

**Estimated scope:** Medium (5 files)

---

### Task 3: SavedVariables Storage & Realm/Faction Scoping
**Description:** Implement `Core/Storage.lua` to initialize `GoblinBankDB` (schema v1), resolve or create `(realm, faction)` buckets, register/update characters, and apply default settings (`retentionDays = 90`, `showMinimap = true`, `minimapAngle = 220`) without overwriting existing saved data.

**Acceptance criteria:**
- [x] `Storage.Init(rawDB)` creates missing top-level tables and defaults while preserving existing user values.
- [x] `Storage.GetRealmDB(db, realm, faction)` isolates `"RealmName-Horde"` and `"RealmName-Alliance"` cleanly.
- [x] `Storage.EnsureCharacter(realmDB, charName, class, nowTs)` registers new alts and updates `lastSeen` without clobbering existing `money` or `assets`.

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_storage.lua`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** Task 2

**Files likely touched:**
- `Core/Storage.lua`
- `tests/test_storage.lua`
- `GoblinBank.toc` (add `Core/Storage.lua`)

**Estimated scope:** Small (2-3 files)

---

### Checkpoint 1: After Tasks 1–3
- [x] `docker build -t goblin-bank-test .`, `./scripts/test.sh`, and `./scripts/lint.sh` all exit `0`.
- [x] `./scripts/install-local.sh` links `GoblinBank` into WoW: Forever and `/reload` produces `0` Lua errors.
- [x] Code review completed and commits pushed/verified on clean git history.

---

## Phase 2: Pure-Lua Financial Core

### Task 4: Ledger Recording, Reconciliation & Alt-Transfer Postage Split
**Description:** Implement `Core/Ledger.lua` for recording signed copper transactions, checking whether a counterparty is a known alt on the same `(realm, faction)`, splitting alt-to-alt mail into `transfer_out` + separate `mail_postage` expense, and guaranteeing 100% copper reconciliation with `other_in` / `other_out` fallback.

**Acceptance criteria:**
- [x] `Ledger.RecordDelta(realmDB, charName, delta, context, nowTs)` always records exact non-zero copper delta and falls back to `other_in`/`other_out` when `context` is nil or unknown.
- [x] `Ledger.RecordMailSend(realmDB, charName, recipient, attachedGold, postage, nowTs)` emits `transfer_out` (`-attachedGold`) + `mail_postage` (`-postage`) when `recipient` is a known alt, and `mail_out` + `mail_postage` for external players.
- [x] `Ledger.RecordMailReceive(realmDB, charName, sender, amount, context, nowTs)` emits `transfer_in` when `sender` is a known alt and `ah_sale` / `mail_in` otherwise.

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_ledger.lua`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** Task 3

**Files likely touched:**
- `Core/Ledger.lua`
- `tests/test_ledger.lua`
- `GoblinBank.toc`

**Estimated scope:** Small (2-3 files)

---

### Task 5: Daily Rollups & Configurable Retention Pruning
**Description:** Implement `Core/Rollup.lua` to record daily end-of-day liquid gold and sellable asset totals in `dailyRollups["YYYY-MM-DD"]` and prune raw `ledger` entries older than `retentionDays` (default `90`, `0` = unlimited) while folding pruned entries into permanent daily rollups idempotently.

**Acceptance criteria:**
- [x] `Rollup.Prune(realmDB, retentionDays, nowTs)` removes entries strictly older than `nowTs - retentionDays * 86400` and adds their income/expense/category totals into `dailyRollups[dateKey]`.
- [x] Re-running `Rollup.Prune` is idempotent (never double-counts already-rolled-up entries) and `retentionDays == 0` prunes nothing.
- [x] `Rollup.SnapshotDay(realmDB, nowTs)` computes account-wide `endLiquid` and `endAssets` across all characters for the UTC/server date key.

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_rollup.lua`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** Task 4 (can run in parallel with Tasks 6 & 7)

**Files likely touched:**
- `Core/Rollup.lua`
- `tests/test_rollup.lua`
- `GoblinBank.toc`

**Estimated scope:** Small (2-3 files)

---

### Task 6: Analytics Engine (Periods, Categories, Item Drill-Down & Chart Series)
**Description:** Implement `Core/Analytics.lua` to compute period summaries (`today`, `7d`, `30d`, `all`) across raw `ledger` + `dailyRollups`, category breakdowns (excluding `transfer_in`/`transfer_out` in account-wide mode, including them when inspecting a single character if requested), item-level drill-down ranked by copper impact, and daily progress chart points.

**Acceptance criteria:**
- [x] Account-wide `Analytics.Summarize(realmDB, opts)` excludes `transfer_in`/`transfer_out` from total income/expense while keeping `mail_postage` in expenses.
- [x] `Analytics.DrillDownCategory(realmDB, category, opts)` aggregates by `itemID` (or `itemName`/`counterparty` fallback) and returns rows sorted descending by absolute copper total.
- [x] `Analytics.GetChartSeries(realmDB, period, nowTs)` returns chronologically ordered `{ date, liquid, assets, netWorth }` points merging `dailyRollups` and current balances.

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_analytics.lua`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** Task 4 (can run in parallel with Tasks 5 & 7)

**Files likely touched:**
- `Core/Analytics.lua`
- `tests/test_analytics.lua`
- `GoblinBank.toc`

**Estimated scope:** Small (2-3 files)

---

### Task 7: Multi-Addon Asset Valuation Adapters
**Description:** Implement `Core/PriceAdapters.lua` to value any `itemID` (with `vendorPrice` fallback) through an injectable adapter chain: `Auctionator` (`Auctionator.API.v1.GetAuctionPriceByItemID`) → `Aux` → `TSM` (`TSM_API.GetCustomPriceValue`) → NPC `vendorPrice`, returning `{ unitPrice, source }` (`"AH"` or `"Vendor"` or `"None"`).

**Acceptance criteria:**
- [x] Resolves price strictly in priority order: `Auctionator` → `Aux` → `TSM` → `Vendor`.
- [x] Wraps third-party adapter invocations in `pcall` so missing globals, nil returns, `0` prices, or thrown errors safely fall through to the next adapter.
- [x] `PriceAdapters.ValueAssetMap(assets, resolver)` computes total sellable value across `bags`, `bank`, `mail`, and `auctions`.

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_price_adapters.lua`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** Task 3 (can run in parallel with Tasks 5 & 6)

**Files likely touched:**
- `Core/PriceAdapters.lua`
- `tests/test_price_adapters.lua`
- `GoblinBank.toc`

**Estimated scope:** Small (2-3 files)

---

### Checkpoint 2: After Tasks 4–7
- [x] All `Core/*` unit tests pass via `./scripts/test.sh` and `./scripts/lint.sh` exits `0`.
- [x] Verified 100% copper reconciliation, alt-transfer net-zeroing + postage split, 90-day pruning, category drill-down, and price adapter fallback in automated tests.
- [x] All Phase 2 commits reviewed and merged cleanly.

---

## Phase 3: WoW Event & Asset Collectors

### Task 8: Event Bus, WoW Mock Harness & Money Collector State Machine
**Description:** Implement `Collectors/EventBus.lua`, deterministic test mocks in `tests/wow_mock.lua`, and `Collectors/MoneyCollector.lua` to track `PLAYER_MONEY` deltas and attribute them via hooks/events for Auction House (buy, sale invoice, deposit, outbid), Merchant (buy, sell, repair), Mail (send, COD, inbox money, alt transfers + postage), Trade, Quest, Loot, Taxi, Trainer, and Respec, with `other_in`/`other_out` catch-all.

**Acceptance criteria:**
- [x] Deterministic event-replay tests verify every gold source/sink category reconciles to exact copper with zero dropped deltas.
- [x] `SendMail` hook captures attached gold and postage fee cleanly and delegates to `Ledger.RecordMailSend`.
- [x] AH sale inbox mail (`GetInboxInvoiceInfo`) records item name, quantity, net sale copper, and AH cut/deposit metadata accurately.

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_money_collector.lua`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** Tasks 4, 5

**Files likely touched:**
- `Collectors/EventBus.lua`
- `Collectors/MoneyCollector.lua`
- `tests/wow_mock.lua`
- `tests/test_money_collector.lua`
- `GoblinBank.toc`

**Estimated scope:** Medium (5 files)

---

### Task 9: Passive Asset Collector (Bags, Bank, Mail, Active Auctions)
**Description:** Implement `Collectors/AssetCollector.lua` to passively snapshot sellable items on login and container updates (`BAG_UPDATE_DELAYED`, `BANKFRAME_OPENED`, `MAIL_INBOX_UPDATE`, `AUCTION_OWNED_LIST_UPDATE`), exclude soulbound and quest items, recompute cached `assetsValue` via `PriceAdapters`, and update today's `Rollup.SnapshotDay`.

**Acceptance criteria:**
- [x] Bag, bank, mail, and active-auction scans store `{ name, count, vendorPrice }` keyed by `itemID` per character.
- [x] Soulbound items and quest items (`itemClassID == 12` or bound flag) are excluded from sellable assets.
- [x] Re-scanning updates `charDB.assetsValue` and today's `dailyRollups` snapshot without mutating untouched containers (e.g., bank snapshot persists when away from bank).

**Verification:**
- [x] Tests pass: `./scripts/test.sh tests/test_asset_collector.lua`
- [x] Lint passes: `./scripts/lint.sh`

**Dependencies:** Tasks 5, 7, 8

**Files likely touched:**
- `Collectors/AssetCollector.lua`
- `tests/test_asset_collector.lua`
- `GoblinBank.toc`

**Estimated scope:** Small (3 files)

---

### Checkpoint 3: After Tasks 8–9
- [x] Full offline suite (`./scripts/test.sh` & `./scripts/lint.sh`) exits `0`.
- [ ] Manual in-game WoW: Forever smoke check: vendor an item, repair gear, mail gold to an alt, and inspect `GoblinBankDB` after `/reload` — `0` Lua errors and exact copper match.

---

## Phase 4: Native Blizzard Classic UI

### Task 10: Native Blizzard Main Frame Shell, Filters, Slash Commands & Minimap Button
**Description:** Implement `UI/MinimapButton.lua` (zero-dep draggable circular button with tooltip and saved angle) and `UI/MainFrame.lua` (native `BasicFrameTemplateWithInset` window, movable, ESC-closable, character dropdown filter, period selector `Today`/`7d`/`30d`/`All`, 4 tab buttons, and `/gbank` + `/goblinbank` slash commands).

**Acceptance criteria:**
- [x] `/gbank`, `/goblinbank`, and clicking the minimap button toggle the main frame cleanly.
- [x] Dragging the minimap button persists `GoblinBankDB.settings.minimapAngle` across `/reload`.
- [x] Switching tabs, character filter, or period selector notifies the active tab's `Refresh(state)` callback.

**Verification:**
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`
- [x] Manual check: Window opens/closes via `/gbank`, ESC, and minimap button with `0` Lua errors in WoW: Forever.

**Dependencies:** Tasks 6, 8, 9

**Files likely touched:**
- `UI/MinimapButton.lua`
- `UI/MainFrame.lua`
- `GoblinBank.toc`

**Estimated scope:** Small (3 files)

---

### Task 11: Overview Tab, Item Drill-Down & Native Progress Chart
**Description:** Implement `UI/ChartWidget.lua` (native WoW texture bar/line chart with Y-axis gold labels and hover tooltips showing date, liquid gold, assets, and net worth) and `UI/OverviewTab.lua` (Liquid Gold / Sellable Assets / Net Worth / Period Net Flow summary cards, Income & Expense category breakdown bars, and click-to-drill-down top items panel).

**Acceptance criteria:**
- [x] Summary cards display formatted gold for Liquid Gold, Sellable Assets, Total Net Worth, and Period Net Cashflow.
- [x] Clicking any Income or Expense category bar opens/updates the item drill-down list sorted by copper impact ("Gold Mines" / "Money Sinks").
- [x] `ChartWidget` renders cleanly with 0, 1, or 90+ data points without division-by-zero or frame overlap.

**Verification:**
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`
- [ ] Manual check: Verify `Overview` cards, category drill-down click, and chart hover tooltip in WoW: Forever.

**Dependencies:** Task 10 (can run in parallel with Tasks 12 & 13)

**Files likely touched:**
- `UI/ChartWidget.lua`
- `UI/OverviewTab.lua`
- `UI/MainFrame.lua`
- `GoblinBank.toc`

**Estimated scope:** Medium (4 files)

---

### Task 12: Ledger Tab & Sellable Assets Tab
**Description:** Implement `UI/LedgerTab.lua` (scrollable transaction feed with category filter, direction filter including Transfers, and live search by item/counterparty) and `UI/AssetsTab.lua` (scrollable sellable inventory table across Bags/Bank/Mail/AH sorted by total market value, displaying owner, location, quantity, unit price, source tag `AH`/`Vendor`, and total value).

**Acceptance criteria:**
- [x] `LedgerTab` renders reverse-chronological transactions using virtualized/reusable row frames (smooth scrolling with 1,000+ rows) and filters cleanly by search text, character, and category.
- [x] `AssetsTab` aggregates sellable items across all characters (or selected character) and clearly labels `AH` vs. `Vendor` valuation source.
- [x] Both tabs handle empty states gracefully with helpful hint text (e.g., "Visit your bank or mailbox to snapshot assets").

**Verification:**
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`
- [ ] Manual check: Scroll, search, and filter both `Ledger` and `Assets` tabs in WoW: Forever with `0` Lua errors.

**Dependencies:** Task 10 (can run in parallel with Tasks 11 & 13)

**Files likely touched:**
- `UI/LedgerTab.lua`
- `UI/AssetsTab.lua`
- `UI/MainFrame.lua`
- `GoblinBank.toc`

**Estimated scope:** Medium (4 files)

---

### Task 13: Settings Tab & Final V1 Polish
**Description:** Implement `UI/SettingsTab.lua` (retention window selector `30 / 90 / 180 / 365 / Unlimited`, minimap button visibility toggle, manual `Prune Now` button with result summary, and confirmation-guarded `Reset Realm Data` button) and verify `README.md` matches final commands and features.

**Acceptance criteria:**
- [x] Changing `retentionDays` persists to `GoblinBankDB.settings.retentionDays` and `Prune Now` invokes `Rollup.Prune` and refreshes all views.
- [x] Toggling `Show Minimap Button` immediately shows/hides the minimap button and persists across `/reload`.
- [x] `Reset Realm Data` requires a Blizzard `StaticPopupDialogs` confirmation before clearing realm data.

**Verification:**
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`
- [ ] Manual check: Full V1 end-to-end smoke test in WoW: Forever (all 4 tabs, alt mail transfer + postage, AH/vendor buy/sell, minimap toggle, `/reload`).

**Dependencies:** Task 10 (can run in parallel with Tasks 11 & 12)

**Files likely touched:**
- `UI/SettingsTab.lua`
- `UI/MainFrame.lua`
- `GoblinBank.toc`
- `README.md`

**Estimated scope:** Small (3-4 files)

---

### Checkpoint 4: V1 Release Complete
- [x] `./scripts/test.sh` and `./scripts/lint.sh` exit `0` with `0` warnings.
- [ ] All 8 Success Criteria in `SPEC.md` verified.
- [x] Clean git history with Conventional Commits for every task; ready to tag `v1.0.0`.

---

## Phase 5: Next Feature — Weekly Craft & Trade Planner

> Approved implementation spec: [`docs/features/craft-planner.md`](../docs/features/craft-planner.md)

### Task 14: Auctionator Weekday History Adapter & Profession/Vendor Collector
**Description:** Add `## OptionalDeps: Auctionator, aux-addon, TradeSkillMaster` to `GoblinBank.toc`, extend `Core/Storage.lua` with `recipes`, `vendorPrices`, `conversions`, and `planner` tables, implement `Core/AuctionatorHistory.lua` (pure Lua 5.1 rolling `30d`/`60d`/`All` weekday `Lowest`/`Median`/`Highest`/`Avg Posted` extractor), and implement `Collectors/ProfessionCollector.lua` (passive TradeSkill recipe cache, passive unlimited-stock `numAvailable == -1` WoW: Forever merchant price capture, and built-in + custom virtual conversion registry).

**Acceptance criteria:**
- [x] `Core/AuctionatorHistory.lua` computes `n`, `lowest`, `median`, `highest`, `avgPosted`, and `lowConfidence` (`n < 2`) for `Mon`–`Sun` across `30d`/`60d`/`All` windows with deterministic unit tests.
- [x] `Collectors/ProfessionCollector.lua` caches known recipes per character, captures unlimited-stock (`numAvailable == -1`) merchant prices with `NS.IsSecretValue` guards, and resolves built-in + custom virtual conversions (`Thorium Shells → Thorium Headed Arrows`).
- [x] Missing Auctionator DB or sparse (`n < 2`) weekday data degrades gracefully without Lua errors.

**Verification:**
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`

---

### Task 15: Weekly Craft Planner Engine (`Core/CraftPlanner.lua`)
**Description:** Implement `Core/CraftPlanner.lua` with recursive cross-alt BOM expansion, unlimited-vendor-first pricing (never scheduling AH buys for unlimited vendor mats), per-reagent `Craft`/`AH`/`Vendor` overrides with ROI-loss warnings, realized ledger deposit-drag + profit calculation, gross weekly plan with `Owned` badges from `AssetCollector`, and supply-aware `Mon`–`Sun` buy/sell schedule generation (`avgPosted` caps with `40/40/20` fallback).

**Acceptance criteria:**
- [x] Expands multi-step recipes across all realm alts (cycle-safe), advises **Buy from Vendor** for unlimited vendor items, and flags overpriced intermediate AH overrides.
- [x] Generates a gross `Mon`–`Sun` buy/sell schedule with supply-aware caps (`40/40/20` fallback), deposit-safe batch sizing, `Owned` badges, and `PriceAdapters` fallback (`"No weekday history"`) when Auctionator is absent.
- [x] Pure Lua 5.1 with injected clock/data adapters and full deterministic TDD suite.

**Verification:**
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`

---

### Task 16: Planner UI Tab (`UI/PlannerTab.lua`)
**Description:** Add a `Planner` tab to `UI/MainFrame.lua` (`700×480`) with a tracked-recipes manager (add/remove/switch multiple tracked items persisted in `realmDB.planner`), weekly output target input (with auto-suggested default), `30d`/`60d`/`All` window toggle, KPI strip, and 3 inner sub-tabs (`Schedule`, `Market Bands`, `Reagents` including custom conversion editor and manual vendor overrides).

**Acceptance criteria:**
- [x] Users can track multiple recipes, switch between them, edit weekly output targets, and manage custom virtual conversions persisted in `GoblinBankDB`.
- [x] Renders `Schedule`, `Market Bands`, and `Reagents` sub-tabs cleanly inside `700×480` with low-confidence (`n < 2`), `"No weekday history"`, `Owned`, and intermediate-warning indicators.
- [x] Zero Lua errors in WoW: Forever and zero `luacheck` warnings.

**Verification:**
- [x] Tests pass: `./scripts/test.sh`
- [x] Lint passes: `./scripts/lint.sh`
