# Implementation Plan: GoblinBank — V1

**Source spec:** [SPEC.md](../SPEC.md)  
**Quality contract:** [CONSTRAINTS.md](../CONSTRAINTS.md)  
**Task list:** [tasks/todo.md](todo.md)

## Overview

Build **GoblinBank** as a standalone, zero-dependency Lua 5.1 WoW: Forever (`## Interface: 16001`) addon in four bottom-up phases: (1) Dockerized Lua 5.1 test/lint foundation and addon scaffold, (2) pure-Lua financial core (`Ledger`, `Rollup`, `Analytics`, `PriceAdapters`), (3) WoW event/hook collectors (`MoneyCollector`, `AssetCollector`) verified via deterministic event-replay mocks, and (4) native Blizzard Classic UI tabs (`Overview` + chart, `Ledger`, `Assets`, `Settings`) plus minimap button and slash commands.

## Architecture Decisions

- **Pure Core vs. WoW Glue Separation:** `Core/*` contains zero WoW frame or wall-clock calls; all timestamps, databases, and external addon adapters are injected so 100% of accounting math runs offline in Docker (`lua5.1`).
- **100% Copper Reconciliation:** `MoneyCollector` snapshots `GetMoney()` on login and every `PLAYER_MONEY` event. Every non-zero delta MUST produce a ledger entry; if no source context is active, it falls back to `other_in` or `other_out`.
- **Alt-Transfer + Postage Split:** Outgoing mail to a character present in `realmDB.characters` logs `transfer_out` for the attached gold and a separate `mail_postage` expense for the postage delta (`totalDelta - attachedGold`). Incoming mail from a known alt logs `transfer_in`. Account-wide income/expense summaries exclude `transfer_in`/`transfer_out`.
- **Passive Asset Valuation:** `AssetCollector` snapshots bags, bank, mail, and active auctions opportunistically when those containers are accessible, filters out soulbound/quest items, and values items through `Auctionator` → `Aux` → `TSM` → NPC vendor fallback.
- **Native Blizzard Classic UI:** Uses standard `BasicFrameTemplateWithInset` / `UIPanelButtonTemplate` / `FauxScrollFrameTemplate` and native texture primitives for the progress chart — zero external UI libraries.

## Dependency Graph

```text
Task 1 (Docker + Test Runner + luacheck)
  └── Task 2 (TOC + Namespace + Money + install-local.sh)
        └── Task 3 (Storage)
              └── Task 4 (Ledger + Alt-Transfer/Postage)
                    ├── Task 5 (Rollup + Retention Pruning)   [parallel]
                    ├── Task 6 (Analytics + Drill-Down)       [parallel]
                    └── Task 7 (PriceAdapters)                [parallel]
                          │
                          ├── Task 8 (EventBus + MoneyCollector + wow_mock)
                          │     └── Task 9 (AssetCollector)
                          │
                          └── Task 10 (MinimapButton + MainFrame Shell)
                                ├── Task 11 (ChartWidget + OverviewTab) [parallel]
                                ├── Task 12 (LedgerTab + AssetsTab)     [parallel]
                                └── Task 13 (SettingsTab + Final Smoke) [parallel]
```

## Mandatory Per-Task Agent Pipeline

Every task picked up from [tasks/todo.md](todo.md) follows this exact lifecycle:
1. **Branch / Scope Check:** Read the task's acceptance criteria, `SPEC.md` section, and `CONSTRAINTS.md`.
2. **TDD (`Red -> Green`):** Write failing unit/state-machine tests first for `Core/*` and `Collectors/*`; implement the minimal Lua 5.1 code to pass.
3. **Automated Gates:** Run `./scripts/test.sh` and `./scripts/lint.sh` (both must exit `0`, `0` warnings).
4. **Code Review Gate:** Review diff against `SPEC.md` & `CONSTRAINTS.md` (Lua 5.1 strictness, zero global leaks, copper reconciliation, no skipped tests). Fix findings and re-run gates.
5. **Atomic Commit:** Commit using Conventional Commits (`feat(core): ...`, `feat(ui): ...`, `chore(ci): ...`) and check off the task in `tasks/todo.md`.

## Phase Summary

### Phase 1: Foundation & Test Harness
- Task 1: Docker Lua 5.1 + `luacheck` runner and pure-Lua test framework
- Task 2: Addon manifest (`GoblinBank.toc`), namespace/constants, copper formatter, and `install-local.sh`
- Task 3: `SavedVariables` storage initialization and `(realm, faction)` scoping
- **Checkpoint 1:** Docker test/lint gates green; empty addon loads cleanly in WoW: Forever.

### Phase 2: Pure-Lua Financial Core
- Task 4: Ledger recording, reconciliation, and alt-to-alt transfer + postage split
- Task 5: Daily balance snapshots, retention pruning, and permanent rollups
- Task 6: Analytics engine (periods, category breakdown, item drill-down, chart series)
- Task 7: Multi-addon asset price adapters (`Auctionator` → `Aux` → `TSM` → Vendor)
- **Checkpoint 2:** Full pure-Lua accounting & analytics engine verified offline.

### Phase 3: WoW Event & Asset Collectors
- Task 8: Event bus, WoW API mock harness, and `MoneyCollector` state machine
- Task 9: Passive `AssetCollector` (bags, bank, mail, active auctions, soulbound filter)
- **Checkpoint 3:** Deterministic event-replay tests green; live WoW: Forever transactions record accurately.

### Phase 4: Native Blizzard Classic UI
- Task 10: Native Blizzard Classic main frame shell, tabs, filters, slash commands, and draggable minimap button
- Task 11: `Overview` tab (net worth cards, category bars, item drill-down) + native `ChartWidget`
- Task 12: `Ledger` tab (filterable/searchable feed) + `Assets` tab (sellable inventory table)
- Task 13: `Settings` tab (retention, minimap toggle, prune/reset) + final in-game smoke pass
- **Checkpoint 4:** V1 complete; all automated gates and in-game smoke checks pass.

## Risks and Mitigations

| Risk | Impact | Mitigation |
| :--- | :--- | :--- |
| WoW: Forever (`16001`) mail/AH event timing differs slightly from Classic Era (`1150x`) | High | `PLAYER_MONEY` catch-all guarantees 100% copper reconciliation even if a hook misses; isolate all WoW API calls in `Collectors/EventBus.lua` for easy hotfixing. |
| `SendMail` postage vs. gold attachment fires in a single `PLAYER_MONEY` delta | High | Hook `SendMail(recipient, subject, body)` to capture `GetSendMailMoney()` and `GetSendMailPrice()` before the delta fires, then split into `transfer_out` + `mail_postage`. |
| Soulbound detection on Classic bags requires tooltip scanning or `C_Container` API | Med | Abstract binding checks in `AssetCollector` behind a small helper supporting both `C_Container.GetContainerItemInfo` (isBound) and hidden scanning tooltip fallback. |
| Large `SavedVariables` slowing `/reload` over months of play | Med | Default 90-day raw retention with automatic rollup into `dailyRollups` on login (Task 5). |
| `Auctionator` API nil or uninitialized during early login | Low | Wrap every external adapter call in `pcall` and fall back down the chain to NPC vendor sell price (Task 7). |

## Parallelization Opportunities

- **Safe to parallelize:** Tasks 5, 6, and 7 (disjoint `Core/` + `tests/` files after Task 4); Tasks 11, 12, and 13 (disjoint `UI/*Tab.lua` files after Task 10, coordinating only the 1-line tab registration in `UI/MainFrame.lua`).
- **Must be sequential:** Tasks 1 → 2 → 3 → 4 (foundation chain); Task 8 → Task 9 (shares `tests/wow_mock.lua`).
