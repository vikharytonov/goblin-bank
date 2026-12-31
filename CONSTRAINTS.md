# GoblinBank Quality Constraints (`CONSTRAINTS.md`)

Every human contributor and autonomous agent working in this repository MUST uphold these invariants. Lowering any threshold or silencing a check requires explicit human approval.

## 1. Non-Negotiable Invariants
| Dimension | Contract | Enforcement |
| :--- | :--- | :--- |
| **Runtime & Dependencies** | Pure Lua 5.1, `## Interface: 16001` (WoW: Forever), zero external Lua libraries (no Ace3/LibStub/LibDBIcon). | `luacheck` (`std = "lua51"`) + code review |
| **Global Hygiene** | Only `GoblinBankDB` and `SLASH_GOBLINBANK1/2` may touch `_G`. All internal modules use `local _, NS = ...`. | `./scripts/lint.sh` (`0` warnings) |
| **Copper Reconciliation** | Every `PLAYER_MONEY` delta MUST produce a ledger entry; unmatched deltas fall back to `other_in` / `other_out`. `start + sum(deltas) == end` always holds. | Unit & state-machine tests |
| **Alt-Transfer Accounting** | Alt-to-alt mail on same `(realm, faction)` records `transfer_out`/`transfer_in` (excluded from account Income/Expense) AND records postage separately as `mail_postage`. | Unit & state-machine tests |
| **Pure Core Decoupling** | `Core/*` MUST NOT call WoW frame APIs or read wall-clock `time()` directly; inject clock/db/adapters for deterministic testing. | Code review + offline test suite |
| **Test Gate** | `Red -> Green` TDD for `Core/*` and `Collectors/*`. `./scripts/test.sh` exits `0` with `0` skipped tests. | `./scripts/test.sh` |
| **Lint Gate** | `./scripts/lint.sh` exits `0` with `0` warnings and `0` errors. | `./scripts/lint.sh` |
| **Anti-Cheating** | Never disable `luacheck` rules globally, skip/delete failing tests, strip assertions, or ship stubbed functions. | Code review diff check |
| **Privacy & Scope** | Never commit personal `SavedVariables`, character names, or add `wow-ah-scanner` sync/coupling. | `.gitignore` + code review |
| **UI Display Consistency** | Every item name/label in UI MUST display its cropped WoW item icon (`Theme.ResolveItemIcon` / `Theme.FormatItemLabel`); every copper price MUST use colored `g`/`s`/`c` formatting (`Money.FormatColored` / `Money.FormatSignedColored`). | Code review + UI tests |

## 2. Per-Task Agent Workflow (Mandatory)
Every task in `tasks/todo.md` MUST complete this four-step loop before moving to the next task:
1. **Test First (`Red -> Green`):** Write failing unit/state-machine tests for the task's acceptance criteria, then implement the minimal code to pass.
2. **Verify Gates:** Run `./scripts/test.sh` and `./scripts/lint.sh` — both MUST exit `0`.
3. **Code Review:** Run a dedicated review against `SPEC.md`, `CONSTRAINTS.md`, Lua 5.1 correctness, global hygiene, and edge cases. Fix all requested changes and re-verify.
4. **Atomic Commit:** Commit only the task's files using Conventional Commits (`feat(core): ...`, `feat(ui): ...`, `chore(ci): ...`) and mark the task `[x]` in `tasks/todo.md`.
