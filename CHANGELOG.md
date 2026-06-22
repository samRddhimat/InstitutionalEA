# InstitutionalEA — CHANGELOG

All notable changes to this project. Newest first.
Version scheme: vMAJOR.MINOR — MINOR bumps for features/fixes, MAJOR for
breaking redesigns.

---

## v1.1.0 — Support/Resistance trailing exit  (current)

**Added**
- `Include/InstitutionalEA/TradeManagement/StructureTrail.mqh` — trails the
  stop to the most recent swing low (long) / swing high (short); a break of
  structure lets the stop get hit. Heuristic; tune + backtest.

**Changed**
- `TradeManager.mqh` — trailing is now selectable via `InpTrailMode`
  (ATR / STRUCTURE / BOTH). Both candidates feed the existing never-loosen
  ratchet. Default is STRUCTURE.
- `Inputs.mqh` — added `InpTrailMode`, `InpSwingStrength`,
  `InpSwingLookbackBars`, `InpStructureBufferPoints`.
- `TradeTypes.mqh` — `STradeContext` gained a `symbol` field (structure trail
  needs price history).
- `InstitutionalEA.mq5` — sets `c.symbol` when building the trade context.

**Rollback**: set `InpTrailMode = TRAIL_ATR` to restore the previous trailing
behaviour with no code change.

---

## v1.0.3 — Diagnostics

**Added**
- `InpDiagnosticLog` input + per-bar `DIAG` log row in `OnTick` showing the
  blocking gate, regime, ADX, session/market/risk state, and each strategy's
  signal — used to diagnose "no trades placed".

**Finding**: zero trades on XAUUSD with a $10 deposit was correct behaviour —
the risk engine refused to size a position because the minimum lot would have
exceeded the 1% risk cap. Resolved by using a realistic deposit + M15 timeframe.

---

## v1.0.2 — Logging location & naming

**Changed**
- Log filename is now unique per run: `prefix_SYMBOL_TF_datetime_runid.csv`
  (`InpCSVPrefix` replaces the old fixed `InpCSVFileName`).
- `Logger.Init` briefly gained a `FILE_COMMON` option, then reverted to the
  standard per-agent location after confirming the original worked (the earlier
  "missing file" was a deployment/refresh issue, not a code bug).

---

## v1.0.1 — Compile fixes

**Fixed**
- `STradeContext.ticket` changed from `long` to `ulong` (matches MT5 position
  ticket type; removes a conversion warning).

---

## v1.0.0 — Initial complete EA (Phases 1–7)

First fully assembled, runnable Expert Advisor. Built and unit-tested phase by
phase:

- **Phase 1 — Risk core**: RiskState (drawdown tiers), PositionSizing
  (layered MIN() constraint pipeline), ExposureTracker.
- **Phase 2 — Market quality**: MarketState (COOLDOWN + hysteresis),
  VolatilityFilter, SpreadFilter, SlippageMonitor.
- **Phase 3 — Session + Permission**: SessionState (low-liquidity blocks),
  PermissionLayer (the chokepoint joining all three state machines).
- **Phase 4 — Signal engine**: dual-regime, multi-timeframe — RegimeDetector
  (TREND/RANGE), TrendStrategy (H4 EMA200 + M15 RSI pullback), RangeStrategy
  (M15 Bollinger + RSI), MyStrategy (regime router), IndicatorCache, TrendFilter.
- **Phase 5 — Trade management**: BreakEven, TrailingStop, PartialClose,
  TradeManager (monotonic SL ratchet so the three never fight).
- **Phase 6 — Execution + logging**: OrderExecutor (hedging market orders,
  retries, partials), TradeTransactionHandler, Logger (CSV), Dashboard.
- **Phase 7 — Orchestrator**: InstitutionalEA.mq5 wires everything into
  OnInit/OnTick/OnDeinit/OnTradeTransaction; PositionRegistry tracks per-ticket
  initial risk/volume and management flags.

Project was renamed from "YourEA" to "InstitutionalEA" during this period.

**Deferred (not yet built)**: NewsCalendar (Phase 8 news filter — `newsActive`
is currently always false); BacktestReportParser + walk-forward validation
methodology (Phase 9).
