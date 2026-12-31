---
id: feature-craft-planner
type: specification
status: approved
last_verified: 2026-12-31
---

# Feature Spec: Weekly Craft & Trade Planner

A GoblinBank tab and pure-Lua engine that combines cached character recipes, optional `Auctionator` weekday scan history, live WoW: Forever NPC vendor prices, and GoblinBank's realized ledger into a **Mon → Sun buy-mats / sell-output schedule** per tracked recipe.

## 1. Companion Addons & Constraints

All calculation logic MUST live in pure Lua 5.1 under `Core/` (zero WoW frame calls or direct `time()` reads per [CONSTRAINTS.md](../../CONSTRAINTS.md)). GoblinBank MUST keep **zero hard dependencies**; add companion price sources under `## OptionalDeps` in [GoblinBank.toc](../../GoblinBank.toc).

| Addon (`OptionalDeps`) | Role in Planner | Behavior When Absent |
| :--- | :--- | :--- |
| `Auctionator` *(Primary)* | Reads `AUCTIONATOR_PRICE_DATABASE` (`h`, `l`, `a`, `m`) for `Mon`–`Sun` price bands and posted supply. | Falls back to `PriceAdapters` (`Aux` → `TSM` → `Vendor`) with a `"No weekday history"` badge. |
| `aux-addon` *(Fallback)* | Current unit price fallback via [PriceAdapters.lua](../../Core/PriceAdapters.lua). | Falls through to `TradeSkillMaster` or `Vendor`. |
| `TradeSkillMaster` *(Fallback)* | Current `DBMarket` fallback via [PriceAdapters.lua](../../Core/PriceAdapters.lua). | Falls through to `Vendor` or `0`. |

## 2. Architecture & Data Flow

```mermaid
flowchart LR
  AH["AUCTIONATOR_PRICE_DATABASE"] --> Hist["Core/AuctionatorHistory.lua"]
  TS["TradeSkill & Merchant Events"] --> Prof["Collectors/ProfessionCollector.lua"]
  Prof --> DB["GoblinBankDB.realms[key]"]
  Assets["AssetCollector (Owned Counts)"] --> DB
  Ledger["Realized Ledger (ah_sale / ah_deposit)"] --> Engine["Core/CraftPlanner.lua"]
  Hist --> Engine
  DB --> Engine
  PA["Core/PriceAdapters.lua"] --> Engine
  Engine --> UI["UI/PlannerTab.lua (MainFrame 700x480)"]
```

## 3. Data Model (`GoblinBankDB.realms[key]`)

Extend `Storage.GetRealmDB` with four backward-compatible tables (all default to `{}`):

```lua
realmDB.recipes = {
  -- Keyed by characterName -> outputItemID -> recipe record
  ["CrafterAlt"] = {
    [15997] = {
      name = "Thorium Shells",
      profession = "Engineering",
      yield = 200,
      reagents = {
        { itemID = 12359, name = "Thorium Bar", qty = 2 },
        { itemID = 15992, name = "Dense Blasting Powder", qty = 1 },
      },
      scannedAt = 1767180000,
    },
  },
}

realmDB.vendorPrices = {
  -- Populated passively on MERCHANT_SHOW when numAvailable == -1 (unlimited WoW: Forever stock)
  [18256] = { name = "Imbued Vial", buyPrice = 300, unlimited = true, scannedAt = 1767180000 },
}

realmDB.conversions = {
  -- User-added virtual quest/vendor conversions (merged over built-in defaults)
  [18042] = { sourceItemID = 15997, ratio = 1, label = "Quest: Thorium Shells -> Arrows" },
}

realmDB.planner = {
  activeItemID = 18042,        -- Currently displayed tracked item
  historyWindow = 60,          -- 30 | 60 | 0 (All)
  tracked = {
    [18042] = {
      weeklyTarget = 100000,   -- Desired output item count (nil = auto-suggest)
      reagentModes = {         -- Per-reagent source override: "craft" | "ah" | "vendor"
        [15992] = "craft",
      },
      manualVendorPrices = {}, -- Optional per-item manual vendor price override (copper)
    },
  },
}
```

## 4. Core Calculation Rules

### 4.1 Weekday Aggregation (`Core/AuctionatorHistory.lua`)
1. Resolve `AUCTIONATOR_PRICE_DATABASE[realmKey][tostring(itemID)]` (support `"Realm"` and `"Realm-Faction"` keys).
2. Filter day indices (`days since 2020-01-01`) to the selected rolling window (`30d`, `60d`, or `All`) relative to injected `nowTs`.
3. Map each day index to weekday `1..7` (`Mon`..`Sun`, where `2020-01-01` = Wednesday).
4. Per weekday, collect all valid positive `h` and `l` values (deduplicated per day when equal) and compute:
   - `lowest = min(points)`, `median = median(points)`, `highest = max(points)`, `avgPosted = mean(a)`, `n = count(distinct days)`.
5. Flag any weekday with `n < 2` as `lowConfidence = true`.

### 4.2 Recursive BOM Expansion & Source Rules (`Core/CraftPlanner.lua`)
1. **Virtual Conversion First:** If the tracked `outputItemID` matches a conversion (`built-in` or `realmDB.conversions`), resolve its `sourceItemID` and scale crafts by `ceil(weeklyTarget / (recipe.yield * ratio))`.
2. **Cross-Alt Expansion:** For each reagent, search all `realmDB.recipes` across realm alts (guard against cycles via visited set).
3. **Unlimited Vendor Rule:** If a reagent exists in `realmDB.vendorPrices` with `unlimited == true` (or manual vendor override), default its source to `"vendor"`, advise **Buy from Vendor** at `buyPrice`, and omit it from AH buy-day scheduling.
4. **Craft vs. Buy Guard:** When an intermediate reagent is craftable on any alt, compute both `craftCost` (sum of child raw medians) and `ahCost` (intermediate median). Default to `"craft"` when cheaper; if the user selects `"ah"` and `ahCost > craftCost`, emit a warning showing exact copper/ROI loss.
5. **Gross Plan + Owned Badge:** Always compute buy quantities for the full weekly target (never subtract owned stock from buy advice). Attach `ownedCount` summed from `AssetCollector` (`bags + bank + mail`) across all realm alts for display only.

### 4.3 Deposit Drag, Net Revenue & ROI
- **Pack Cost:** `sum(leafReagentQty * unitBuyPrice)` using each reagent's weighted planned buy median (or vendor price).
- **Realized Deposit Drag:** If `realmDB.ledger` has `ah_sale` and `ah_deposit` entries for `outputItemID`, compute empirical `lostDepositPerUnit = max(0, sum(ah_deposit) - sum(refunded_deposits)) / totalSoldUnits` (and display realized net profit per pack). Otherwise default `expectedLostDeposits = 0` (`"Est. 1-cycle"`) and show 12h/24h/48h deposit cost per batch (`15% / 30% / 60%` of `vendorSellPrice * batchQty`).
- **Net Output Revenue:** `floor(actualOutputQty * weightedSellMedian * 0.95) - expectedLostDeposits`.
- **Net Profit & ROI:** `netRevenue - totalMatCost` and `(netProfit / totalMatCost) * 100` (guard `0` denominator).

### 4.4 Supply-Aware `Mon` → `Sun` Schedule
| Phase | Allocation Rule |
| :--- | :--- |
| **Buy Days (Per AH Reagent)** | Rank weekdays by lowest `median` (tie-break by highest `avgPosted`). Allocate weekly mat quantity across top 2–3 cheapest days capped at each day's `avgPosted` (max buy price = day `median`). Fall back to `40% / 40% / 20%` split when supply data is missing or total cap < target. |
| **Sell Days (Output Item)** | Rank weekdays by highest `median` weighted by ledger daily sell velocity (or `avgPosted` fallback). Mark the weekly lowest-median day as `Hold`. Allocate output across top 2–3 peak days in deposit-safe batches (`min(dayTarget, max(recipeYield, avgDailySold))`). |
| **Auto-Suggested Weekly Target** | When `weeklyTarget == nil`, default to `max(recipeYield, roundToYield(realizedWeeklySold or (avgPosted * 0.5)))`. |

## 5. EARS Requirements

| ID | Requirement |
| :--- | :--- |
| **CP-01** | WHEN a player opens a profession window, `ProfessionCollector` MUST cache known recipes (`itemID`, `name`, `yield`, `reagents`) per character in `GoblinBankDB`, guarding secret values via `NS.IsSecretValue`. |
| **CP-02** | WHEN a player opens an NPC merchant, `ProfessionCollector` MUST cache items with `numAvailable == -1` (unlimited WoW: Forever stock) and exact copper `buyPrice` in `realmDB.vendorPrices`. |
| **CP-03** | WHERE a crafted output converts via quest or vendor (e.g., `Thorium Shells → Thorium Headed Arrows`), the planner MUST support built-in defaults and in-game add/remove custom conversions in `realmDB.conversions`. |
| **CP-04** | WHEN a tracked recipe has craftable intermediates on any realm alt, `CraftPlanner` MUST recursively expand the BOM, support per-reagent `Craft`/`AH`/`Vendor` overrides, and warn when buying an intermediate reduces ROI. |
| **CP-05** | WHERE a reagent has unlimited NPC vendor stock, `CraftPlanner` MUST advise buying from the vendor at vendor price and MUST NOT schedule AH buy days for it. |
| **CP-06** | WHEN computing `Mon`–`Sun` metrics for the selected window (`30d`/`60d`/`All`), `AuctionatorHistory` MUST return `Lowest`, `Median`, `Highest`, `Avg Posted`, and sample count `n`, flagging `n < 2` as low-confidence without throwing Lua errors. |
| **CP-07** | IF `Auctionator` history is missing for an item, THEN `CraftPlanner` MUST fall back to `PriceAdapters.ResolvePrice` and mark the item `"No weekday history"`. |
| **CP-08** | WHEN generating the weekly schedule, `CraftPlanner` MUST output a gross `Mon`–`Sun` buy/sell plan with supply-aware caps (or `40/40/20` fallback), max buy prices, target sell prices, batch sizes, and informational `Owned` counts. |
| **CP-09** | WHEN `GoblinBankDB` ledger history exists for the tracked output, `CraftPlanner` MUST display realized profit per pack and empirical lost-deposit drag alongside projected weekly profit and ROI. |
| **CP-10** | WHEN the user adds, removes, or configures tracked recipes in `UI/PlannerTab.lua`, GoblinBank MUST persist changes in `realmDB.planner` and render cleanly inside the `700×480` `MainFrame`. |

## 6. UI Contract (`UI/PlannerTab.lua`, `700×480`)

| Region | Controls & Displayed Data |
| :--- | :--- |
| **Top Bar** | Tracked recipe dropdown + `[+ Track]` / `[×]` buttons; `Target:` numeric edit box (output count, auto-rounded); Window toggle (`30d` / `60d` / `All`); `[Conversions]` button. |
| **KPI Strip** | 4 compact cards: `Mat Cost`, `Est. Net Revenue`, `Est. Profit & ROI%`, `Realized / Deposit Drag` + warning banner when an intermediate override hurts ROI. |
| **Sub-Tab 1: `Schedule`** | 7-row `Mon`–`Sun` table showing: `Buy Actions` (reagent, qty, `≤ median`, `Owned: X`), `Sell Actions` (output qty, batch size, target range, or `Hold`), and low-confidence (`n < 2`) marker. |
| **Sub-Tab 2: `Market Bands`** | Item selector (Output + each AH reagent) + 7-row `Mon`–`Sun` band table/bars (`Lowest`, `Median`, `Highest`, `Avg Posted`, `n` samples). |
| **Sub-Tab 3: `Reagents`** | Recursive BOM tree with `Source` toggle (`Craft` / `AH` / `Vendor`), unit cost, `Owned` badge, manual vendor price input, and custom conversion add/remove controls. |

## 7. Implementation Slices & Verification Gates

| Task | Files | Verification Gate |
| :--- | :--- | :--- |
| **Task 14** | `Core/AuctionatorHistory.lua`, `Collectors/ProfessionCollector.lua`, `Core/Storage.lua`, `GoblinBank.toc`, `tests/test_auctionator_history.lua`, `tests/test_profession_collector.lua` | `./scripts/test.sh` (`0` failures) + `./scripts/lint.sh` (`0` warnings) |
| **Task 15** | `Core/CraftPlanner.lua`, `tests/test_craft_planner.lua` | Deterministic TDD covering BOM recursion, vendor priority, deposit drag, supply caps, `40/40/20` fallback, `n < 2`, and missing Auctionator. |
| **Task 16** | `UI/PlannerTab.lua`, `UI/MainFrame.lua`, `GoblinBank.toc`, `tests/test_planner_ui.lua` | `./scripts/test.sh`, `./scripts/lint.sh`, and WoW: Forever `/gbank` smoke test (`0` Lua errors). |

## 8. Out of Scope (Deferred to V2)
- Built-in full-AH or targeted AH scanner (rely on `OptionalDeps` mature scanners).
- Combined multi-recipe shopping list aggregation across all tracked items simultaneously.
- Cross-realm or cross-faction arbitrage pricing.
