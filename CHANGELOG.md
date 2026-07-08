# Changelog

## v1.8.0 — Ichimoku signal engine + score-based arbitration

### Added
- **Signal\IchimokuSignal.mqh** — Multi-timeframe Ichimoku Kinko Hyo
  signal engine. Uses M15 for Tenkan/Kijun crossover and Chikou free-
  space detection (entry timing), and H4 for cloud-based direction
  scoring (trend context). All three conditions must be true for a
  signal: TK cross, Chikou in free space, price vs H4 cloud aligned.
  Scoring: 90 = price far (>1%) from cloud edge, 60 = price near (<=1%).
  Conflicting signals (e.g. bullish cross but price below cloud) produce
  no signal. Pure-logic core (EvaluateSignal) is injectable with
  synthetic values for unit testing.

- **Signal\SignalScorer.mqh** — Signal arbitration layer supporting
  four modes via InpSignalMode:
  0 = TrendStrategy only (existing behavior, unchanged)
  1 = IchimokuSignal only
  2 = Both must agree same direction
  3 = Score-based: same direction combines scores; conflict with 90+
      trades that signal; conflict both <90 = no trade.
  TrendStrategy fixed score = 75. Ichimoku scores 60 or 90.

- **New inputs** (7): InpSignalMode, InpIchimokuEntryTF,
  InpIchimokuCloudTF, InpIchimokuTenkan, InpIchimokuKijun,
  InpIchimokuSenkouB, InpIchimokuDisplacement, InpIchimokuNearPct.

- **Unit tests**: Test_IchimokuSignal.mq5 (10 cases covering all
  signal combinations, conflict detection, near/far boundary),
  Test_SignalScorer.mq5 (13 cases covering all 4 modes and conflict
  rules via injectable synthetic signals).

### Design decisions
- InpSignalMode=0 (TrendOnly) is the default — existing behavior is
  completely unchanged unless deliberately switched.
- IchimokuSignal handles its own indicator handles (iIchimoku) and
  releases them in Deinit() — no shared handle management needed.
- SignalScorer takes pointer references to existing CMyStrategy and
  new CIchimokuSignal — no duplication of indicator logic.
- Score-based conflict rule: 90+ overrides regardless of other signal.
  This was explicitly designed for the case where Ichimoku gives a
  strong far-from-cloud signal (90) that should trade even if
  TrendStrategy disagrees.

### Pending
- Backtesting InpSignalMode=1 and InpSignalMode=3 vs baseline mode=0
  over the Jan-Jun 2026 XAUUSD window to validate Ichimoku edge.
- Event-driven scalp lane refinement (scalp currently session-time-
  based; Ichimoku signal can now drive it via SignalScorer in mode 1/3).
