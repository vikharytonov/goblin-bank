# Statement of Intent: GoblinBank (`goblin-bank`)

**Status:** Confirmed (2026-12-16)  
**Target Client:** World of Warcraft: Forever (`_forever_`, `## Interface: 16001`)  
**Repository:** `/home/vikharitonov/projects/goblin-bank`

- **Outcome:** A standalone, native Blizzard Classic-styled in-game "bank app" addon for WoW: Forever that shows where gold comes from, where it goes, net-worth progress over time, and what sellable assets are held across characters.
- **User:** Personal-first, zero-dependency Lua codebase engineered cleanly enough to open-source on GitHub.
- **Why now:** Need a simple, robust in-game view of real gold flow across alts without bloated accounting suites or external sync pipelines.
- **Success:** Minimap button or slash command opens a Blizzard Classic-framed window showing:
  1. Account-wide cashflow (realm + faction, with per-character filter) where alt-to-alt mail transfers net to zero while postage fees still count as expenses.
  2. Clear Income vs. Expense categories with item-level drill-down to surface top "gold mines" and "money sinks."
  3. Progress chart tracking gold and net-worth trajectory over time.
  4. Sellable Assets view (bags, bank, mail, active auctions) valued via installed AH addons (`Auctionator` / `Aux` / `TSM`) with NPC vendor fallback.
- **Constraint:** Pure Lua 5.1 with zero external library dependencies, native Blizzard Classic UI frames, 100% copper reconciliation (unclassified deltas captured as `Other`), and configurable 90-day detailed ledger retention plus permanent daily rollups.
- **Out of scope:** `wow-ah-scanner` sync/integration, built-in AH market scanning, TSM-style crafting/flipping cost-basis accounting, CurseForge localization packaging, and cross-realm/cross-faction aggregation.
