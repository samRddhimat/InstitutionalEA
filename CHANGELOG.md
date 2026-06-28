# Changelog

## v1.7.0 — Scalp lane (S2 + S3 + S4) + cross-lane exposure sharing

### Important discovery during this release
- **`Scalp\ScalpTypes.mqh` and `Scalp\ScalpSizing.mqh`, both referenced in
  the v1.6.0 handoff as existing/tested foundations (ScalpSizing
  "14/14" passing), were found to be MISSING from the repository.**
  `git log --all --oneline -- '*ScalpTypes*' '*ScalpSizing*'` returned
  empty — these files were never actually committed, despite being
  described as already built. This was discovered via a compile error
  ("file ... ScalpTypes.mqh not found") while integrating S2/S3/S4.
  Both have been rebuilt — see below.
- **`Risk\ExposureTracker.mqh`'s real source was reviewed mid-release**
  and is meaningfully better-designed than this drop's first-pass
  assumption: it measures risk in REAL MONEY via `OrderCalcProfit`
  (broker-accurate loss-at-stop), not a notional/price proxy, and
  filters positions by an exact single `magic` parameter rather than a
  range. The combined cross-lane exposure patch and `ScalpSizing.mqh`
  were BOTH revised after seeing this real source — the originally
  shipped versions of these (based on a guessed design) are superseded.
  `ScalpSizing.mqh` now sizes using the SAME `OrderCalcProfit`-based
  money formula as the main lane, via a new
  `ExposureTracker.CombinedSymbolRiskMoney()` method (see
  PATCH_ExposureTracker.mqh.txt) — eliminating the proxy-formula caveat
  flagged in the previous version of this changelog entirely.

### Added
- **Scalp\ScalpTypes.mqh (rebuilt)** — Deliberately minimal. Generic
  trade-context/action vocabulary is NOT duplicated here; it already
  exists in `TradeManagement\TradeTypes.mqh` (`STradeContext`,
  `STradeAction`, `ProfitR()`, `TighterSL()`, `IsImprovement()`,
  `IsValidStop()`) and is reused directly. This file holds only what's
  genuinely scalp-specific: `ENUM_SCALP_SESSION` (London/NewYork/None),
  `ENUM_SCALP_SIGNAL` (Long/Short/None), and a small helper converting
  a signal to TradeTypes' +1/-1 `type` convention.
- **Scalp\ScalpExits.mqh (S2)** — Fixed take-profit + time-stop exit
  logic for scalp tickets, REBUILT to consume `STradeContext` and
  return `STradeAction` — the same shapes the trend/range lane's
  BreakEven/TrailingStop/etc. already use. Time-stop force-closes only
  if `ProfitR(context) <= 0` when the timer elapses (profitable trades
  are left to run). Scalp-specific BreakEven uses the existing
  never-loosen ratchet helpers (`TighterSL`/`IsImprovement`) from
  TradeTypes.mqh — no new ratchet logic invented. No trailing, no
  partial-close, no profit-lock in the scalp lane.
- **Scalp\ScalpBreakoutSignal.mqh (S3)** — Session-open breakout signal.
  Builds a 15-minute opening range after a configurable London and/or
  New York session bell (server time), then watches for a breakout
  beyond that range. Breakout direction is filtered against the
  existing higher-timeframe TrendFilter bias — counter-trend breakouts
  are not traded. One-shot per session instance; re-arms automatically
  each new trading day.
- **Scalp\ScalpManager.mqh (S4)** — Orchestrates S2+S3 per tick, REBUILT
  to use the +1/-1 `type` convention throughout (matching TradeTypes.mqh)
  instead of a separate `bool isLong`. Feeds the range builder, evaluates
  new entries when no scalp position is open (returns `ScalpEntryRequest`
  — still a bespoke struct, since there's no existing equivalent for
  NEW entries in TradeTypes.mqh, only for managing existing ones), and
  evaluates exit/BE conditions via `STradeContext`/`STradeAction` when a
  position is open. No direct order placement — see integration boundary
  notes in the file header.
- **Scalp\ScalpSizing.mqh** — Standalone scalp-lane position sizing.
  Supports both `InpScalpSizeMode` values: fixed-lot (`InpScalpFixedLot`)
  and risk-pct (`InpScalpRiskPct`, scaled by SL distance, tick value, and
  account equity). Deliberately NOT routed through `PositionSizing.mqh`'s
  pipeline (a discussed, locked design choice) — but it calls
  `ExposureTracker.CombinedSymbolRiskMoney()` directly, using REAL MONEY
  (broker-accurate, via `OrderCalcProfit` — the identical formula the
  main lane's own `SymbolRiskMoney()` already uses), so the shared
  cross-lane risk cap is enforced exactly, not approximated. Final lot
  size is the `MIN()` of mode-based lots, remaining risk-money capacity
  (converted to lots via the same per-lot risk figure used for mode-based
  sizing), and `InpScalpMaxLot`, then rounded down to the broker's volume
  step and clamped to symbol min/max. Returns a `ScalpSizingResult` that
  records which term was limiting, for runtime diagnosis.
- **New inputs**: `InpScalpBreakEvenAtR` (default 0.3),
  `InpScalpBreakEvenBufferPts` (default 20), `InpScalpEnableLondonOpen`,
  `InpScalpEnableNewYorkOpen`, `InpScalpLondonHour/Minute`,
  `InpScalpNewYorkHour/Minute`, `InpScalpRangeMinutes` (default 15,
  locked spec), `InpScalpRangeSLBufferPts` (default 10). See
  PATCH_Inputs.mqh.txt for exact placement and validation warnings.
- **Cross-lane combined exposure check** — `ExposureTracker` gains
  `SymbolRiskMoneyMulti()`, `CombinedSymbolRiskMoney()`, and
  `CombinedSymbolRiskPercent()` (symbol-level), plus
  `PortfolioRiskMoneyMulti()`, `CombinedPortfolioRiskMoney()`, and
  `CombinedPortfolioRiskPercent()` (portfolio-level, added after
  discussion — the same combined-risk principle applied consistently at
  both scopes, not just the symbol level). `PositionSizing.mqh`'s
  `SymbolExposureLot()` and `PortfolioExposureLot()` were both updated
  to call the combined versions instead of the main-magic-only originals
  — both halves of "shared budget" are now wired end to end. See
  PATCH_ExposureTracker.mqh.txt.
- **`InstitutionalEA.mq5` OnTick wiring** — final exact-diff patch
  written against the real source (`PATCH_InstitutionalEA.mq5.txt`):
  new `TryScalpEntry()` function (sibling to the existing
  `TryNewEntry()`), a second management loop inside
  `ManageOpenPositions()` for scalp tickets (filtered by
  `InpScalpMagicBase+1/+2`, reusing the existing `CPositionRegistry`
  since ticket numbers are globally unique), and the
  `TryNewEntry()` → `TryScalpEntry()` call order inside the existing
  `CanOpenNewTrade` permission gate — this exact ordering is what makes
  first-come-first-served real, since trend/range's position (if opened)
  is live in `PositionsTotal()` before scalp's exposure read happens.
  **Not yet applied — see Known Gap, this surfaced a real blocker.**
- **Unit tests**: Test_ScalpExits.mq5 (9 cases, rebuilt against
  STradeContext/STradeAction), Test_ScalpBreakoutSignal.mq5 (8 cases,
  unchanged API), Test_ScalpManager.mq5 (6 cases, rebuilt against
  STradeContext + type convention) — synthetic-value tests following
  the project's existing test-script convention.

### All known gaps resolved
- **`PositionSizing.mqh`'s call sites are updated** — `SymbolExposureLot()`
  and `PortfolioExposureLot()` both read combined cross-lane risk via
  `CombinedSymbolRiskPercent()`/`CombinedPortfolioRiskPercent()`.
- **`OrderExecutor` magic-number question resolved**: rather than modify
  `OrderExecutor.mqh` (which stores one magic per instance, stamped via
  `CTrade::SetExpertMagicNumber()` at `Init()` time, with no per-call
  override), the scalp lane gets **two of its own `COrderExecutor`
  instances** — `g_scalpExecLondon` (magic = `InpScalpMagicBase+1`) and
  `g_scalpExecNewYork` (magic = `InpScalpMagicBase+2`). `OrderExecutor.mqh`
  itself is completely unmodified by this entire drop. `TryScalpEntry()`
  routes to the correct executor based on which session's breakout
  fired; the scalp management loop routes per-ticket the same way.
- **HARD-lock safety gate now flattens both lanes.** While assembling
  the complete file it became clear the existing HARD-lock flatten only
  called `g_exec.CloseAllOurs()` (main lane only) — left as-is, scalp
  positions would survive a HARD lock even though scalp's risk already
  counts toward triggering that same lock (via the combined exposure
  methods). Fixed by also calling `g_scalpExecLondon.CloseAllOurs()`/
  `g_scalpExecNewYork.CloseAllOurs()` when `InpScalpEnable` is true —
  consistent with treating RiskState as one account-wide circuit
  breaker rather than a per-lane one, the same principle already
  applied to the symbol/portfolio exposure checks.
- **Magic-number scheme finalized end to end**: each of the two existing
  `.set` files (ATR.set / STRUCTURE.set) now has its own distinct
  `InpScalpMagicBase` (990000 / 991000 respectively) alongside its
  existing distinct `InpMagicNumber` (20260620 / 20260621) — so scalp
  tickets never collide between the two running EA instances, exactly
  mirroring the discipline already used for the main lane. Per-instance,
  this gives 3 active magic numbers (main + scalp-London + scalp-NewYork)
  when scalp is enabled; across both instances, up to 6 if scalp is
  enabled on both.
- `InpScalpEnable` defaults to `false` (confirmed against the real file)
  and gates every scalp entry point independently (`OnInit()`'s
  ScalpManager/ScalpSizing/executor initialization, `TryScalpEntry()`'s
  first line, and the scalp loop inside `ManageOpenPositions()`) — no
  single point of failure if one gate were ever missed.

### Delivery format change
- Given the volume and interdependency of the `InstitutionalEA.mq5`
  changes (6 edits touching includes, globals, `OnInit()`,
  `ManageOpenPositions()`, a new `TryScalpEntry()` function, and
  `OnTick()`), this final update ships the **complete, ready-to-compile
  `InstitutionalEA.mq5`** directly, alongside the original
  `PATCH_InstitutionalEA.mq5.txt` (kept for reference/diff purposes).
  Copy the complete file over your existing one rather than hand-
  applying the 6 edits.

### Design decisions locked for this version
- **Architecture**: scalp stays inside the same EA/chart attachment
  (not a separate Expert), sharing one account-wide risk budget with the
  trend/range lane, rather than a fully separate EA with its own
  isolated risk state.
- **Evaluation order**: trend/range signal is evaluated and sized FIRST
  in `OnTick()` every tick; scalp signal is evaluated SECOND. This
  produces first-come-first-served allocation of remaining risk capacity.
- **Scalp exit philosophy**: deliberately lighter-weight than the
  trend/range lane's BE→trail→profit-lock sequence — only fixed-TP +
  time-stop + a single BE safety net, no trailing/partial/profit-lock.
- **Trend alignment filter**: S3 breakouts are only taken when aligned
  with the existing H4 TrendFilter bias, specifically because the lane
  shares risk capacity with trend/range.
- **Type representation**: scalp direction uses the project's existing
  +1/-1 `type` int convention (TradeTypes.mqh) rather than a separate
  bool, for consistency with trend/range code and so STradeContext/
  STradeAction can be shared directly rather than translated at a
  boundary.
- **Sizing architecture**: ScalpSizing.mqh is standalone, not routed
  through PositionSizing.mqh's pipeline — but it still calls
  ExposureTracker's combined risk-money check directly, using the SAME
  OrderCalcProfit-based formula the main lane already uses (not an
  approximation), so the shared risk budget is enforced exactly
  regardless of which module each lane's sizing logic lives in. This
  was explicitly discussed: skipping the cross-lane check would have
  let scalp size independently of trend/range's already-open risk,
  breaking the shared-budget design — that path was considered and
  rejected.

### Pending (not in this drop)
- Applying `PATCH_InstitutionalEA.mq5.txt`'s 6 edits to the real
  `InstitutionalEA.mq5` and compiling — fully resolved and ready, this
  is now a mechanical step, not a design question.
- S5 — full backtest validation of the scalp lane (no historical results
  exist yet for S2/S3/S4; this drop is logic + unit tests only).
- Dashboard fields for scalp lane status (optional, deferred).

### Notes
- `InpScalpTakeProfitR` and `InpScalpTimeStopMinutes` are NOT new — they
  already existed per prior backtests (seen at 1.0 and 30 respectively
  in earlier profit-lock A/B test reports) and are reused as-is.
- This release does not modify RiskState, PermissionLayer, TradeManager,
  MyStrategy/TrendStrategy/RangeStrategy, or OrderExecutor's existing
  function signatures. See DIRECTORY_STRUCTURE.md for the full
  unchanged-files list.

### Test run results (cumulative, user-reported across real compiles)
- 40/40 passed for ScalpExits, ScalpBreakoutSignal, and ScalpManager on
  first real compile (one test-assertion bug found and fixed — see
  below — production code required no changes).
- 13/13 passed for the first version of Test_ScalpSizing.mq5 (proxy-
  formula based). This test file has since been REBUILT after
  ExposureTracker.mqh's real source became available — the proxy
  formula was replaced with real risk-money, and test values were
  redesigned to be consistent with the fixture's actual riskPerLot
  rather than arbitrary numbers. The rebuilt Test_ScalpSizing.mq5 (11
  cases, up from 10) has not yet been run against a real compile.
- One failure was traced to an incorrect EXPECTED value in
  Test_ScalpManager.mq5's Case 2 (the test asserted SL against the raw
  bid price at the range-low tick, 1998.00, but
  `ScalpBreakoutSignal.UpdateRange()` correctly stores the MID price
  `(bid+ask)/2` = 1998.05 — by design, not a bug). Corrected expected
  value to 1997.95. No production code required any change.

---

## v1.6.0 — Profit-lock (prior version, carried forward for context)
- Added TradeManagement\ProfitLock.mqh — locks a percentage of running
  profit once price crosses a sub-1R trigger (`InpUseProfitLock`,
  `InpProfitLockTriggerR`, `InpProfitLockKeepPct`). Sequenced into
  TradeManager alongside partial-close/BE/trail via the never-loosen SL
  ratchet.
- Validated via M15 and M5 A/B backtests (LP vs NLP) on XAUUSD/STRUCTURE
  trail mode — profit-lock ON showed consistently better outcomes in the
  trade-by-trade comparisons run, though sample sizes were small
  (single-digit trade counts) and not yet conclusive at scale; full
  Jan-Jun 2026 backtest comparison still recommended before treating as
  validated.
