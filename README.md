# GoblinBank

Standalone, zero-dependency, native Blizzard Classic-styled in-game banking addon for **World of Warcraft: Forever** (`## Interface: 16001`).

Track where your gold comes from, where it goes, your net-worth progress over time, and what sellable assets you hold across alts — all inside WoW.

## Features
- **Account-Wide Cashflow (Realm + Faction):** Aggregates all characters with a per-character filter. Alt-to-alt mail transfers net to zero while postage fees still count as expenses.
- **Category & Item Drill-Down:** Click any Income or Expense category to see which specific items are your biggest "gold mines" or "money sinks."
- **100% Copper Reconciliation:** Every `PLAYER_MONEY` change is captured (unmatched deltas fall back to `Other`).
- **Progress Chart:** Native Blizzard-frame chart tracking daily liquid gold and total net worth over time.
- **Sellable Assets View:** Passive snapshots of bags, bank, mail, and active auctions, valued via installed AH addons (`Auctionator` → `Aux` → `TSM`) with NPC vendor fallback.
- **Bounded History:** Configurable 90-day detailed ledger retention plus permanent daily summary rollups.

## Installation (WoW: Forever)

### Option 1: Manual Install (Windows / macOS / Linux)
1. Download or clone this repository.
2. Copy the folder into your WoW: Forever `AddOns` directory and name the folder **`GoblinBank`** (exact casing must match `GoblinBank.toc`):
   - **Windows:** `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GoblinBank`
   - **macOS:** `/Applications/World of Warcraft/_forever_/Interface/AddOns/GoblinBank`
   - **Linux (Lutris / Wine):** `~/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/GoblinBank`
3. Verify `GoblinBank.toc` sits directly inside `AddOns/GoblinBank/GoblinBank.toc` (not nested in an extra subfolder).
4. Launch WoW: Forever (or run `/reload` if already logged in) and ensure **GoblinBank** is enabled in the AddOns list.

### Option 2: Developer Symlink (Linux / macOS)
Run the helper script from the repository root to symlink directly into your local `_forever_/Interface/AddOns/GoblinBank` folder:

```bash
./scripts/install-local.sh
# Or specify a custom AddOns directory:
./scripts/install-local.sh "/path/to/_forever_/Interface/AddOns"
```

## Usage In-Game
- Click the **GoblinBank** minimap button (drag to reposition) or run `/gbank` or `/goblinbank` (press `ESC` to close).
- Use the header controls to filter by **All Characters** or a single alt, and switch time periods (`Today`, `7d`, `30d`, `All`).
- **Overview Tab:** View Liquid Gold, Sellable Assets, Total Net Worth, and Period Net Cashflow cards, click Income ("Gold Mines") or Expense ("Money Sinks") category bars for item drill-down, and hover the daily net-worth progress chart.
- **Ledger Tab:** Search transactions by item, counterparty, character, note, or category, and filter by direction (`All`, `Income`, `Expense`, `Transfers`) or category.
- **Assets Tab:** Inspect sellable items across `Bags`, `Bank`, `Mail`, and `Auctions` valued via `AH` (`Auctionator`/`Aux`/`TSM`), `Vendor`, or `None`. Visit your bank, mailbox, and auction house once per character to populate initial snapshots.
- **Settings Tab:** Configure detailed ledger retention (`30d`, `90d`, `180d`, `365d`, `Unlimited`), run `Prune Now`, toggle `Show Minimap Button`, or `Reset Realm Data` (confirmation-guarded).

## Development & Testing

Offline tests and linting run in Docker using exact **Lua 5.1** and **`luacheck`**:

```bash
# Build test/lint image once
docker build -t goblin-bank-test .

# Run full unit & state-machine test suite
./scripts/test.sh

# Run static analysis
./scripts/lint.sh
```

See [SPEC.md](SPEC.md), [CONSTRAINTS.md](CONSTRAINTS.md), [tasks/plan.md](tasks/plan.md), and [tasks/todo.md](tasks/todo.md) for architecture and contribution workflow.

## Releasing to CurseForge (GitHub Actions)

Releases are automated via `.github/workflows/release.yml` using `BigWigsMods/packager@v2` and `.pkgmeta` (which strips dev/test files from the packaged `.zip`).

One-time setup:
1. Create the **GoblinBank** project on CurseForge (MIT license, game version WoW: Forever / `16001`) and copy its numeric **Project ID**.
2. Uncomment `## X-Curse-Project-ID:` in `GoblinBank.toc` and set it to your Project ID.
3. Generate a CurseForge API token and add it as a GitHub repository secret named `CF_API_KEY` (`Settings -> Secrets and variables -> Actions`).

To publish a release:
```bash
git tag -a v1.0.0 -m "Release v1.0.0"
git push origin v1.0.0
```

GitHub Actions runs `./scripts/lint.sh` and `./scripts/test.sh`, then packages `GoblinBank` and uploads it to both CurseForge and GitHub Releases.
