# Spec: GoblinBank — V1

## Objective

Build **GoblinBank**, a standalone, zero-dependency **WoW: Forever** (`## Interface: 16001`) in-game banking addon styled with native Blizzard Classic frames. It answers four questions at a glance:

1. **Where does my gold come from, and where does it go?** Account-wide (per realm + faction) income and expense breakdown by category, with per-character filtering.
2. **Which specific items are my "gold mines" or "money sinks"?** Category drill-down showing item-level inflows and outflows.
3. **Am I growing richer over time?** A native in-game progress chart of liquid gold and total net worth over time.
4. **What sellable assets do I currently hold?** Account-wide snapshot of sellable items across bags, bank, mail, and active auctions, valued via installed AH addons (`Auctionator`, `Aux`, `TSM`) with NPC vendor fallback.

### Functional Requirements (EARS)

- **FR-01 (Copper Reconciliation):** `WHEN` a character's copper balance changes (`PLAYER_MONEY`), the addon `SHALL` record a ledger entry whose `amount` equals the exact delta, falling back to category `other_in` or `other_out` if no specific source hook matched, so `startingBalance + sum(deltas) == currentBalance` always holds.
- **FR-02 (Alt-to-Alt Net-Zeroing + Postage Split):** `WHEN` a character mails gold to another known character on the same `(realm, faction)`, the addon `SHALL` classify the gold amount as `transfer_out` (sender) and `transfer_in` (recipient) excluded from account Income/Expense totals, `AND SHALL` record the mail postage fee separately as a real `mail_postage` expense.
- **FR-03 (Source Attribution):** `WHEN` gold changes during Auction House, Vendor, Repair, Mail/COD, Trade, Quest, Loot, Taxi, Trainer, or Respec interactions, the addon `SHALL` tag the entry with its category and, where available, `itemID`, `itemName`, `quantity`, and `counterparty`.
- **FR-04 (Category & Item Drill-Down):** `WHEN` the user selects a time period (`Today`, `7d`, `30d`, `All`) and clicks any Income or Expense category, the addon `SHALL` display an item/source breakdown sorted by total copper impact.
- **FR-05 (Progress Chart):** `WHEN` the user opens the `Overview` tab, the addon `SHALL` render a native-frame progress chart of daily liquid gold and total net worth (liquid + sellable assets) over the selected window.
- **FR-06 (Sellable Assets Snapshot & Valuation):** `WHEN` a character logs in or opens bags, bank, mailbox, or auctions, the addon `SHALL` update that character's sellable-item snapshot (excluding soulbound and quest items) and value each item via the adapter chain: `Auctionator` → `Aux` → `TSM` → NPC vendor sell price.
- **FR-07 (Retention & Rollup):** `WHEN` a character logs in or the user triggers pruning, the addon `SHALL` aggregate raw transactions older than `retentionDays` (default `90`, configurable) into permanent `dailyRollups` and remove pruned raw entries without altering long-term chart totals.
- **FR-08 (Native UI & Entry Points):** The addon `SHALL` use native Blizzard Classic UI frames (`BasicFrameTemplateWithInset` / parchment styling) and open via both a draggable zero-dep minimap button and `/gbank` / `/goblinbank` slash commands.

## Tech Stack

- **Game Runtime:** World of Warcraft: Forever (`_forever_`), `## Interface: 16001`, Lua 5.1, Blizzard Classic FrameXML API.
- **Dependencies:** Zero external Lua libraries (no Ace3, no LibStub, no LibDBIcon).
- **Offline Testing & Linting:** Dockerized `lua5.1` (exact WoW Lua version) + `luacheck` static analyzer + zero-dependency Lua unit test runner (`tests/run_tests.lua`).

## Commands

```bash
# Build local Lua 5.1 + luacheck test image (once)
docker build -t goblin-bank-test .

# Run full unit + collector state-machine test suite
./scripts/test.sh

# Run a single test file
./scripts/test.sh tests/test_ledger.lua

# Static analysis (globals, unused vars, Lua 5.1 compliance)
./scripts/lint.sh

# Link repo into local WoW: Forever AddOns folder for in-game testing
./scripts/install-local.sh
```

## Project Structure

Pure Lua domain logic (`Core/`) is strictly decoupled from WoW event/UI APIs so every financial calculation can be unit-tested offline.

```text
goblin-bank/
├── GoblinBank.toc              # Interface: 16001, SavedVariables: GoblinBankDB
├── .luacheckrc                 # Lua 5.1 std + WoW global allowlist
├── Dockerfile                  # Lightweight Lua 5.1 + luacheck test/lint image
├── CONSTRAINTS.md              # Enforced quality bar and anti-cheating contract
├── README.md                   # User install guide (WoW: Forever) + developer workflow
├── Core/
│   ├── Namespace.lua           # Addon table, constants, category enums, DB schema v1
│   ├── Money.lua               # Copper formatting (g/s/c), safe signed math
│   ├── Storage.lua             # SavedVariables init, realm/faction scoping, migrations
│   ├── Ledger.lua              # Transaction recording, alt-transfer detection, postage split
│   ├── Rollup.lua              # Daily balance snapshots, retention pruning, rollup aggregation
│   ├── Analytics.lua           # Period totals, category shares, item drill-down, chart series
│   └── PriceAdapters.lua       # Auctionator -> Aux -> TSM -> Vendor valuation chain
├── Collectors/
│   ├── EventBus.lua            # Thin WoW event/hook dispatcher (injectable for tests)
│   ├── MoneyCollector.lua      # PLAYER_MONEY state machine + source hooks (AH/Mail/Vendor/Trade/etc.)
│   └── AssetCollector.lua      # Passive Bags, Bank, Mail, and Active Auctions snapshotting
├── UI/
│   ├── MinimapButton.lua       # Native draggable minimap icon + tooltip
│   ├── MainFrame.lua           # Classic Blizzard frame, tabs, character & period filters, slash cmds
│   ├── OverviewTab.lua         # Net worth cards, category bars, item drill-down modal/pane
│   ├── ChartWidget.lua         # Native texture-based bar/line progress chart
│   ├── LedgerTab.lua           # Scrollable, filterable, searchable transaction table
│   ├── AssetsTab.lua           # Scrollable sellable-assets inventory table with value source
│   └── SettingsTab.lua         # Retention days, minimap toggle, prune/reset controls
├── tests/
│   ├── run_tests.lua           # Zero-dep Lua 5.1 test runner + assertions
│   ├── wow_mock.lua            # Minimal deterministic WoW API & clock mocks
│   └── test_*.lua              # Unit & state-machine tests per module
├── scripts/
│   ├── test.sh                 # Runs tests/run_tests.lua in Docker (or host lua5.1)
│   ├── lint.sh                 # Runs luacheck in Docker (or host luacheck)
│   └── install-local.sh        # Symlinks repo into _forever_/Interface/AddOns/GoblinBank
├── tasks/
│   ├── plan.md                 # Architecture plan, dependency graph, risks, agent workflow
│   └── todo.md                 # Ordered, agent-ready implementation tasks & checkpoints
└── docs/
    └── intent/goblin-bank.md   # Confirmed statement of intent
```

### Data Model (`GoblinBankDB`, Schema v1)

```lua
GoblinBankDB = {
  schemaVersion = 1,
  settings = {
    retentionDays = 90,          -- 0 = unlimited
    minimapAngle = 220,
    showMinimap = true,
  },
  realms = {
    ["RealmName-Faction"] = {
      characters = {
        ["CharName"] = {
          class = "WARRIOR",
          lastSeen = 1765890000,
          money = 1245030,       -- copper
          assets = {
            bags = {},           -- { [itemID] = { name, count, vendorPrice } }
            bank = {},           -- updated when bank opens
            mail = {},           -- updated when mailbox opens
            auctions = {},       -- updated when AH owner list updates
          },
          assetsValue = 840000,  -- cached valuation in copper
        },
      },
      -- Raw ledger entries (pruned after retentionDays)
      ledger = {
        -- { id, ts, char, amount, cat, itemID, itemName, qty, counterparty, note }
      },
      -- Permanent daily summaries (never pruned)
      dailyRollups = {
        -- ["YYYY-MM-DD"] = {
        --   endLiquid = 1245030,
        --   endAssets = 840000,
        --   byChar = { ["CharName"] = { income = 0, expense = 0, byCat = {} } },
        -- }
      },
    },
  },
}
```

### Category Taxonomy

| Direction | Categories | Included in Account Income/Expense? |
| :--- | :--- | :--- |
| **Income** | `ah_sale`, `vendor_sell`, `loot`, `quest`, `mail_in`, `trade_in`, `other_in` | Yes |
| **Expense** | `ah_buy`, `ah_deposit`, `vendor_buy`, `repair`, `mail_postage`, `mail_out`, `trade_out`, `service`, `other_out` | Yes |
| **Internal** | `transfer_out`, `transfer_in` | No (net-zero account-wide; visible in Ledger & per-character view) |

## Code Style

- **Zero global leaks:** Every file accesses the shared addon table via `local _, NS = ...`. Only `GoblinBankDB` (SavedVariable) and slash-command globals (`SLASH_GOBLINBANK1/2`) may touch `_G`.
- **Lua 5.1 strictness:** No `goto`, no `#` assumptions on sparse tables, explicit `local` declarations, integer copper math only (no floating-point gold arithmetic).
- **Pure-function preference:** Pass `clock` / `db` / `api` dependencies into `Core/*` and `Collectors/*` functions so unit tests never rely on wall-clock time or real WoW frames.

```lua
local _, NS = ...
local Ledger = {}
NS.Ledger = Ledger

function Ledger.Record(realmDB, entry)
  assert(type(entry.amount) == "number" and entry.amount ~= 0, "amount must be non-zero copper")
  local id = (realmDB.nextId or 0) + 1
  realmDB.nextId = id
  entry.id = id
  realmDB.ledger[#realmDB.ledger + 1] = entry
  return entry
end
```

## Testing Strategy

- **Unit Tests (`tests/test_*.lua`):** Mandatory TDD (`Red -> Green`) for all `Core/*` modules:
  - `Money.lua`: formatting (`0c`, negative copper, large gold values, boundary cases).
  - `Ledger.lua`: copper reconciliation, alt-to-alt mail net-zeroing + postage split, COD mail, AH cut/deposit attribution, fallback to `other_in`/`other_out`.
  - `Rollup.lua`: exact 90-day boundary pruning, idempotent re-pruning, preserving daily liquid/asset totals across rollups.
  - `Analytics.lua`: period filtering (`Today`/`7d`/`30d`/`All`), category shares, top gold-mine/money-sink item drill-down, per-character vs. account-wide transfer exclusion.
  - `PriceAdapters.lua`: adapter priority (`Auctionator` → `Aux` → `TSM` → `Vendor`), nil/error resilience when addons are absent or throw.
- **Collector State-Machine Tests (`tests/test_money_collector.lua`, `tests/test_asset_collector.lua`):** Replay deterministic WoW event sequences via `tests/wow_mock.lua` (e.g., `MERCHANT_SHOW` + `RepairAllItems` + `PLAYER_MONEY`; `SendMail` to alt + `PLAYER_MONEY`; `TakeInboxMoney` on AH sale invoice + `PLAYER_MONEY`; soulbound filtering on bag scan).
- **Static Analysis:** `luacheck` must exit `0` with `0` warnings on every task commit.
- **In-Game Smoke Checklist:** Manual verification in WoW: Forever after UI milestones (reload cleanly with `0` Lua errors, minimap drag persists, `/gbank` opens, live vendor/mail/AH transaction appears immediately).

## Boundaries

- **Always:**
  - Run `lua5.1 tests/run_tests.lua` and `luacheck` before every commit.
  - Follow `Red -> Green` TDD for domain logic and collector state machines.
  - Keep `Core/*` free of direct Blizzard frame or global API calls.
  - Enforce 100% copper reconciliation (never drop a `PLAYER_MONEY` delta).
- **Ask first:**
  - Changing `GoblinBankDB` schema version or saved-variable key names after V1 data exists.
  - Adding any external Lua library or build tool dependency.
  - Modifying the category taxonomy or alt-transfer net-zeroing rules.
- **Never:**
  - Sync with or depend on `wow-ah-scanner`.
  - Perform automated AH scanning or protected Blizzard API calls (combat taint).
  - Suppress `luacheck` warnings globally or skip/delete failing tests to get green.
  - Commit personal `SavedVariables` dumps or character names.

## Success Criteria

1. `lua5.1 tests/run_tests.lua` and `luacheck` pass with `0` failures and `0` warnings.
2. Addon loads cleanly in WoW: Forever (`## Interface: 16001`) with `0` Lua errors on login and `/reload`.
3. Every gold change in-game (AH buy/sell/deposit, vendor buy/sell, repair, quest, loot, trade, taxi/trainer, external mail, alt mail) reconciles to the exact copper.
4. Mailing gold between two alts on the same realm/faction nets to `0c` in account-wide Income/Expense while recording the exact postage fee under `mail_postage`.
5. Clicking any category in `Overview` displays the ranked item/source drill-down for the selected period.
6. `Overview` renders a legible native-frame progress chart of liquid gold and net worth over time.
7. `Assets` lists sellable items across bags, bank, mail, and active auctions with live `Auctionator` valuation (and vendor fallback when unpriced).
8. Pruning entries older than `retentionDays` reduces `ledger` size while keeping `dailyRollups` and chart history intact.

## Out of Scope (Deferred to V2+)

- **Built-in AH market scanner:** Deferred; V1 reads prices from installed AH addons (`Auctionator`/`Aux`/`TSM`) to stay lightweight.
- **Flipping / crafting cost-basis P&L (FIFO/LIFO inventory accounting):** Deferred; V1 focuses on cashflow + current asset value.
- **CurseForge packaging & multi-locale string tables:** Deferred; V1 is English-only and GitHub-ready.
- **Cross-realm / cross-faction aggregation:** Deferred; V1 scopes cleanly to `(realm, faction)`.
- **CSV / JSON export copy-box:** Deferred; easy V2 addition if desired.

## Open Questions

None — all V1 architectural and tooling decisions are resolved:
1. **Offline Lua runner:** Docker image (`Dockerfile` with `lua5.1` + `luacheck`, wrapped by `scripts/test.sh` and `scripts/lint.sh`).
2. **Repo setup & install docs:** Initialized with `git init`, `CONSTRAINTS.md`, and `README.md` installation instructions for WoW: Forever.
