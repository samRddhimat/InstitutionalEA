# InstitutionalEA v1.7.0 — Directory Structure (this drop)

This zip contains ONLY new files and patch-instruction documents for the
v1.7.0 scalp lane (S2+S3+S4) + cross-lane exposure drop. It is NOT a full
repo snapshot — merge into your existing D:\Repository\EA tree.

**IMPORTANT**: `ScalpTypes.mqh` and `ScalpSizing.mqh`, described in the
v1.6.0 handoff as already existing/tested, were found MISSING from the
repo (confirmed via empty `git log` for both filenames — never
committed). Both have now been rebuilt. `ScalpTypes.mqh` is deliberately
small, reusing `TradeManagement\TradeTypes.mqh`'s existing
`STradeContext`/`STradeAction` vocabulary. `ScalpSizing.mqh` is a
standalone module (not routed through `PositionSizing.mqh`) that
enforces the shared cross-lane risk cap using REAL MONEY — after
`Risk\ExposureTracker.mqh`'s actual source was reviewed mid-release, the
patch and `ScalpSizing.mqh` were both revised to call a new
`CombinedSymbolRiskMoney()` method that reuses the existing
`OrderCalcProfit`-based formula exactly, rather than an earlier
price-based proxy. One remaining gap: `PositionSizing.mqh`'s own call
site (for the MAIN lane) still needs a manual one-line update — see
CHANGELOG.md "Known gap".

```
(zip root)
│
├── CHANGELOG.md                          [UPDATED — append to existing]
├── MANIFEST.txt                          [UPDATED — this drop's contents]
├── DIRECTORY_STRUCTURE.md                [THIS FILE]
├── PATCH_Inputs.mqh.txt                  [NEW — instructions, not code to drop in]
├── PATCH_ExposureTracker.mqh.txt         [NEW — instructions, not code to drop in]
├── PATCH_InstitutionalEA.mq5.txt         [NEW — instructions, not code to drop in]
│
└── MQL5/
    ├── Include/
    │   └── InstitutionalEA/
    │       └── Scalp/
    │           ├── ScalpTypes.mqh            [NEW — rebuilt, was missing from repo entirely]
    │           ├── ScalpExits.mqh            [NEW — S2: fixed-TP/time-stop/BE, uses STradeContext/STradeAction]
    │           ├── ScalpBreakoutSignal.mqh   [NEW — S3: session-open breakout signal]
    │           ├── ScalpManager.mqh          [NEW — S4: orchestrates S2+S3 per tick]
    │           └── ScalpSizing.mqh           [NEW — standalone sizing, calls ExposureTracker directly]
    │
    └── Scripts/
        └── InstitutionalEA/
            └── Tests/
                ├── Test_ScalpExits.mq5            [NEW — 9 synthetic unit tests, 12 sub-assertions PASSING]
                ├── Test_ScalpBreakoutSignal.mq5   [NEW — 8 synthetic unit tests, 13 sub-assertions PASSING]
                ├── Test_ScalpManager.mq5          [NEW — 6 synthetic unit tests, 15 sub-assertions PASSING]
                └── Test_ScalpSizing.mq5           [NEW — 10 synthetic unit tests, not yet run]
```

## File status legend
- **NEW (full file)** — ScalpTypes.mqh, ScalpExits.mqh, ScalpBreakoutSignal.mqh,
  ScalpManager.mqh, ScalpSizing.mqh, and all four Test_*.mq5 files are
  complete, ready to drop into your junctioned folders and compile.
- **REUSED, NOT MODIFIED** — `TradeManagement\TradeTypes.mqh` (confirmed
  present, pasted by you during this session). ScalpExits.mqh and
  ScalpManager.mqh `#include` it and consume `STradeContext`/
  `STradeAction`/`ProfitR()`/`TighterSL()`/`IsImprovement()` as-is. No
  changes needed to this file.
- **NEW (patch instructions, not a drop-in file)** — the three PATCH_*.txt
  documents are NOT MQL5 source to copy verbatim. They describe exact
  additions/changes needed in THREE EXISTING files I do not have direct
  access to:
    - `MQL5\Include\InstitutionalEA\Config\Inputs.mqh`
    - `MQL5\Include\InstitutionalEA\Risk\ExposureTracker.mqh`
    - `MQL5\Experts\InstitutionalEA\InstitutionalEA.mq5`
  You (or a future session with the real file open) need to apply these
  by hand, matching against your actual existing code structure.

## What is explicitly UNCHANGED in this drop
- `Risk\RiskState.mqh` — no changes; already correctly account-wide.
- `Risk\PositionSizing.mqh` — ONE addition described in the
  ExposureTracker patch notes (consuming the new combined-exposure
  value in its existing MIN() pipeline), but the file itself is not
  reproduced here since I don't have its source.
- `TradeManagement\*` (BreakEven, TrailingStop, StructureTrail,
  ProfitLock, PartialClose, TradeManager) — completely untouched. Scalp
  tickets are managed exclusively via ScalpExits/ScalpManager, a fully
  separate code path, per the magic-number ownership convention.
- `Signal\MyStrategy.mqh`, `TrendStrategy.mqh`, `RangeStrategy.mqh`,
  `RegimeDetector.mqh` — untouched. Scalp's S3 breakout is a new,
  independent ISignalEngine-style source, not a modification of these.
- `Execution\OrderExecutor.mqh`, `TradeTransactionHandler.mqh` — no
  changes needed; ScalpManager produces request structs that your
  EXISTING OrderExecutor functions consume, per the integration
  boundary documented in ScalpManager.mqh's header comment.

## After merging
1. Apply the three PATCH_*.txt changes to your real files.
2. Confirm the five new Scalp\*.mqh files land in
   `MQL5\Include\InstitutionalEA\Scalp\` (this folder is currently EMPTY
   in your repo — confirmed this session).
3. Run the four new Test_*.mq5 scripts (drag onto any chart). The first
   three (ScalpExits, ScalpBreakoutSignal, ScalpManager) are already
   confirmed 40/40 passing against a real compile. Test_ScalpSizing.mq5
   is new and hasn't been run yet — confirm its 10 cases pass too.
4. Before live use, reconcile ScalpSizing.mqh's exposure-to-lots proxy
   formula against PositionSizing.mqh's actual notional calculation
   (see CHANGELOG.md "Known gap") — sizing will work without this, but
   the shared cap will be approximate rather than exact until reconciled.
5. Apply the InstitutionalEA.mq5 OnTick patch (now includes full
   ScalpSizing wiring) and recompile the EA itself.
6. Refresh CHANGELOG.md/MANIFEST.txt if you make any further changes
   beyond what's described here.
