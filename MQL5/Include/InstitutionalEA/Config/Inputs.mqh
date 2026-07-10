//+------------------------------------------------------------------+
//|                                                       Inputs.mqh  |
//|              Central input parameters for the EA                  |
//|                                                                   |
//|  Single source of truth for every tunable value. Every module     |
//|  reads Inp* globals from here. Nothing else declares inputs.       |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_INPUTS_MQH
#define INSTITUTIONALEA_INPUTS_MQH

//==================================================================
//  Identity
//==================================================================
input long   InpMagicNumber          = 20260620;   // Magic number (EA trade identity)

//==================================================================
//  Risk: position sizing
//==================================================================
input group "=== Risk: position sizing ==="
input double InpRiskPercent          = 1.0;        // Risk per trade (% of equity)
input double InpMaxLotPerTrade        = 50.0;       // Hard maximum lot size (last-resort sanity ceiling)
input double InpMaxNotionalPctEquity  = 150.0;      // Max single-trade notional as % of equity (scales across instruments; 0=off)
input double InpMaxMarginUsagePct     = 10.0;       // Max free margin a single trade may use (%)
input int    InpMinimumStopPoints     = 150;        // Minimum stop distance (points) — prevents tiny stops

//==================================================================
//  Risk: exposure limits
//==================================================================
input group "=== Risk: exposure limits ==="
input double InpMaxSymbolRiskPct      = 2.0;        // Max simultaneous open risk per symbol (%)
input double InpMaxPortfolioRiskPct   = 7.0;        // Max simultaneous open risk across all symbols (%)

//==================================================================
//  Risk: drawdown tiers (measured vs. a PERIODIC peak reference)
//
//  The drawdown reference peak resets every InpDrawdownRefPeriodDays
//  days, so an old equity peak can never lock the account out forever
//  (the all-time-peak version could deadlock: once SOFT blocked new
//  trades, equity couldn't climb back toward the frozen peak, so the
//  lock never released). Each period starts with a fresh reference.
//  The HARD lock still latches permanently within a period (manual
//  reset) as a genuine catastrophe circuit-breaker.
//==================================================================
input group "===Risk: drawdown tiers (measured vs. a PERIODIC peak reference)==="
input double InpDailyLossLimitPct     = 3.0;        // Daily loss lock: block new trades for the day (%)
input double InpWarningDrawdownPct    = 10.0;       // Warning tier: halve risk (%)
input double InpSoftLockDrawdownPct   = 20.0;       // Soft lock: block new trades, keep existing (%)
input double InpHardLockDrawdownPct   = 30.0;       // Hard lock: close all + disable, manual reset (%)
input double InpWarningRiskFactor     = 0.5;        // Risk multiplier while in warning tier
input int    InpDrawdownRefPeriodDays = 7;          // Drawdown reference peak resets every N days (0/1=daily)

//==================================================================
//  Volatility (ATR)
//==================================================================
input group "=== Volatility (ATR) ==="
//input ENUM_TIMEFRAMES InpATRTimeframe = PERIOD_CURRENT; // Timeframe for ATR
input ENUM_TIMEFRAMES InpATRTimeframe = PERIOD_M15; // Timeframe for ATR (fixed - matches InpEntryTF, independent of chart attachment)
input int    InpATRPeriod             = 14;         // ATR period
input double InpStopATRMultiplier     = 2.0;        // Stop distance = ATR * this
input int    InpATR_MA_Period         = 100;        // ATR baseline (rolling average) period
input double InpVolatilityFloorRatio  = 0.5;        // Skip trade if ATR < baseline * this (market compressed)

//==================================================================
//  Market-quality: trigger thresholds (enter COOLDOWN above these)
//==================================================================
input group "=== Market-quality: trigger thresholds (enter COOLDOWN above these) ==="
input double InpMaxSpreadRatio        = 2.5;        // spread / rolling-avg spread above this -> cooldown
input double InpMaxATRRatio           = 2.5;        // ATR / ATR-baseline above this -> cooldown
input double InpMaxCandleRatio        = 3.0;        // current candle range / avg range above this -> cooldown

//==================================================================
//  Market-quality: re-arm thresholds (stricter; clear COOLDOWN below these)
//  The gap between trigger and re-arm is hysteresis -> prevents flapping.
//==================================================================
input group "=== Market-quality: re-arm thresholds ==="
input double InpReArmSpreadRatio      = 1.5;        // spread ratio must fall below this to clear
input double InpReArmATRRatio         = 1.5;        // ATR ratio must fall below this to clear
input double InpReArmCandleRatio      = 2.0;        // candle ratio must fall below this to clear

//==================================================================
//  Market-quality: cooldown durations
//==================================================================
input group "=== Market-quality: cooldown durations ==="
input int    InpCooldownSeconds       = 1800;       // generic shock cooldown (30 min)
input int    InpNewsCooldownSeconds   = 3600;       // news cooldown (60 min)

//==================================================================
//  Market-quality: filter calculation windows
//==================================================================
input group "=== Market-quality: filter calculation windows ==="
input int    InpSpreadAvgPeriod       = 100;        // ticks in the rolling spread average
input int    InpCandleAvgPeriod       = 20;         // bars for the average candle range

//==================================================================
//  Market-quality: slippage monitor
//==================================================================
input group "=== Market-quality: slippage monitor ==="
input double InpSlippageShockPoints   = 50;         // a fill is "bad" if slippage >= this (points)
input int    InpSlippageWindowSec     = 900;        // rolling window for counting bad fills (15 min)
input int    InpSlippageMaxEvents     = 3;          // this many bad fills in the window -> shock

//==================================================================
//  Session / liquidity filter   (ALL TIMES ARE BROKER SERVER TIME)
//  Goal: trade all sessions, but skip known low-liquidity periods.
//  IMPORTANT: broker server time is usually GMT+2/+3, NOT GMT or your
//  local time. Set these hours relative to YOUR broker's clock, then
//  confirm with the Test_SessionState output.
//==================================================================
input group "=== Session / liquidity filter   (ALL TIMES ARE BROKER SERVER TIME) ==="
input bool   InpUseSessionFilter      = true;       // master switch for all session/liquidity rules
input bool   InpBlockLowLiquidity     = true;       // block the daily low-liquidity window
input int    InpLowLiqStartHour       = 21;         // low-liquidity window start hour (server)
input int    InpLowLiqStartMinute     = 0;          // low-liquidity window start minute
input int    InpLowLiqEndHour         = 23;         // low-liquidity window end hour (server, exclusive)
input int    InpLowLiqEndMinute       = 0;          // low-liquidity window end minute
input bool   InpBlockFridayLate       = true;       // stop new trades late Friday
input int    InpFridayCutoffHour      = 20;         // no new trades Friday at/after this hour (server)
input bool   InpBlockSundayOpen       = true;       // skip the thin Sunday re-open
input int    InpSundayOpenHour        = 23;         // no new trades Sunday before this hour (server)

//==================================================================
//  Signal: multi-timeframe context + regime detection
//==================================================================
input group "=== Signal: multi-timeframe context + regime detection ==="
input ENUM_TIMEFRAMES InpTrendTF      = PERIOD_H4;   // higher timeframe: trend context + regime
input ENUM_TIMEFRAMES InpEntryTF      = PERIOD_M15;  // entry timeframe
input int    InpTrendEMAPeriod        = 200;         // EMA period for H4 trend direction
input int    InpRegimeADXPeriod       = 14;          // ADX period for regime detection (on TrendTF)
input double InpRegimeTrendADX        = 25.0;        // ADX >= this -> TREND regime
input double InpRegimeRangeADX        = 20.0;        // ADX <= this -> RANGE regime
//  The gap between the two ADX thresholds is hysteresis: while ADX sits inside
//  it, the regime holds its previous value instead of flip-flopping each bar.

//==================================================================
//  Trend strategy (M15 RSI pullback within H4 EMA200 trend)
//==================================================================
input group "=== Trend strategy (M15 RSI pullback within H4 EMA200 trend) ==="
input int    InpTrendRSIPeriod        = 14;          // RSI period on the entry timeframe
input double InpTrendRSIPullbackLong  = 40.0;        // uptrend: RSI dips below then crosses back above -> BUY
input double InpTrendRSIPullbackShort = 60.0;        // downtrend: RSI rises above then crosses back below -> SELL

//==================================================================
//  Range strategy (M15 Bollinger + RSI mean reversion)
//==================================================================
input group "=== Range strategy (M15 Bollinger + RSI mean reversion) ==="
input int    InpRangeBBPeriod         = 20;          // Bollinger period
input double InpRangeBBDeviation      = 2.0;         // Bollinger standard deviations
input int    InpRangeRSIPeriod        = 14;          // RSI period
input double InpRangeRSIOversold      = 30.0;        // below this + below lower band -> BUY
input double InpRangeRSIOverbought    = 70.0;        // above this + above upper band -> SELL

//==================================================================
//  Trade management: partial close
//==================================================================
input group "=== Trade management: partial close ==="
input bool   InpUsePartialClose       = true;        // enable partial close
input double InpPartialAtR            = 1.0;         // take partial at this R-multiple of profit
input double InpPartialClosePct       = 50.0;        // % of the INITIAL volume to close

//==================================================================
//  Trade management: break-even
//==================================================================
input group "=== Trade management: break-even ==="
input bool   InpUseBreakEven          = true;        // enable break-even move
input double InpBreakEvenAtR          = 1.0;         // move stop to break-even at this R-multiple
input int    InpBreakEvenBufferPoints = 20;          // buffer beyond entry (points) to cover costs

//==================================================================
//  Trade management: trailing stop
//==================================================================
input group "=== Trade management: trailing stop ==="
input bool   InpUseTrailing           = true;        // enable ATR trailing stop
input double InpTrailStartR           = 1.0;         // start trailing at this R-multiple
input double InpTrailATRMult          = 2.0;         // trail distance = ATR * this

//==================================================================
//  Trade management: trailing METHOD (ATR vs support/resistance)
//==================================================================
input group "=== Trade management: trailing METHOD (ATR vs support/resistance) ==="
enum ENUM_TRAIL_MODE { TRAIL_ATR = 0, TRAIL_STRUCTURE = 1, TRAIL_BOTH = 2 };
input ENUM_TRAIL_MODE InpTrailMode    = TRAIL_STRUCTURE; // ATR / support-resistance / tighter-of-both
input int    InpSwingStrength         = 3;           // bars each side that define a swing pivot
input int    InpSwingLookbackBars     = 60;          // how far back to search for the nearest swing
input int    InpStructureBufferPoints = 50;          // buffer beyond the swing level (points)

//==================================================================
//  Trade management: profit-lock (second-stage protective stop)
//
//  Optional. Once profit reaches InpProfitLockTriggerR (which may be
//  BELOW 1R), locks in InpProfitLockKeepPct% of the running profit by
//  tightening the stop. Feeds the same never-loosen ratchet as BE and
//  the trails, so it protects that % of the PEAK profit reached.
//  OFF by default -- existing behaviour is unchanged until enabled.
//  Caveat: locking a large % of a SMALL profit places the stop close
//  to price, so it tends to exit early on noise. A/B test before live.
//==================================================================
input group "=== Trade management: profit-lock (second-stage protective stop) ==="
input bool   InpUseProfitLock         = false;       // enable the second-stage profit-lock
input double InpProfitLockTriggerR    = 0.3;         // arm once profit reaches this R-multiple
input double InpProfitLockKeepPct     = 75.0;        // protect this % of the running profit

//==================================================================
//  Execution
//==================================================================
input group "=== Execution ==="
input int    InpDeviationPoints       = 20;          // max slippage for market orders (points)
input int    InpMaxOrderRetries       = 3;           // retries on requote / price change
input string InpTradeComment          = "InstitutionalEA";    // order comment tag

//==================================================================
//  Logging
//==================================================================
input group "=== Logging ==="
input bool   InpLogToCSV              = true;         // also write events to a CSV file
input string InpCSVPrefix             = "InstitutionalEA";  // log filename prefix (symbol+TF+time appended)
input bool   InpDiagnosticLog         = false;        // log a per-bar DIAG row (why no entry) for debugging
input bool   InpSignalDecisionLog     = false; // Log per-bar signal decisions to CSV (SignalDecisions_*.csv)
input bool   InpTradeLog              = false; // Log full trade lifecycle to tradelog_*.csv (2MB rollover)

//==================================================================
//  SCALP LANE (parallel to the swing system, shared risk brain)
//
//  The scalp lane is a separate fast-cadence path. It has its OWN
//  sizing (capped, so a tiny stop cannot demand a huge lot) and its
//  own exits (fixed TP + time-stop). It still answers to the same
//  RiskState / PermissionLayer as the swing system. Each scalp
//  strategy tags its orders with a distinct magic number derived
//  from InpScalpMagicBase so positions are attributable and exits
//  route correctly on the hedging account.
//==================================================================
input group "=== SCALP LANE (parallel to the swing system, shared risk brain) ==="
input bool   InpScalpEnable           = false;       // master on/off for the whole scalp lane
input string InpScalpSymbol           = "";          // symbol to scalp ("" = current chart symbol)
input ENUM_TIMEFRAMES InpScalpTimeframe = PERIOD_M5;  // fast timeframe for scalp evaluation
input int    InpScalpMaxSpreadPoints  = 30;          // skip scalp entries when spread exceeds this (points)
input long   InpScalpMagicBase        = 990000;      // base magic; each scalp strategy adds an offset

//--- scalp sizing (kept separate from the swing risk-based sizing) ---
input group "=== scalp sizing (kept separate from the swing risk-based sizing) ==="
enum ENUM_SCALP_SIZE_MODE { SCALP_FIXED_LOT = 0, SCALP_RISK_BASED = 1 };
input ENUM_SCALP_SIZE_MODE InpScalpSizeMode = SCALP_FIXED_LOT; // fixed lot (safe default) or risk-based
input double InpScalpFixedLot         = 0.01;        // lot used when SCALP_FIXED_LOT
input double InpScalpRiskPct          = 0.25;        // risk % per scalp when SCALP_RISK_BASED
input double InpScalpMaxLot           = 0.10;        // hard cap on scalp lot size (both modes)

//--- scalp exits (fixed TP + time-stop; no structure trail) ---
input group "=== scalp exits (fixed TP + time-stop; no structure trail) ==="
input double InpScalpTakeProfitR      = 1.0;         // TP as a multiple of the scalp's own risk (R)
input int    InpScalpTimeStopMinutes  = 30;          // force-exit a scalp after N minutes if still open (0=off)


//--- Scalp lane: S2 exits (breakeven) -------------------------------
input group "=== Scalp lane: S2 exits (breakeven) ==="
input double InpScalpBreakEvenAtR      = 0.3;     // Scalp BE trigger, R-multiple (must be < InpScalpTakeProfitR)
input int    InpScalpBreakEvenBufferPts = 20;      // Points beyond entry when scalp BE fires

//--- Scalp lane: S3 session-open breakout signal ---------------------
input group "=== Scalp lane: S3 session-open breakout signal ==="
input bool   InpScalpEnableLondonOpen   = true;    // Trade London session-open breakout
input bool   InpScalpEnableNewYorkOpen  = true;    // Trade New York session-open breakout
input int    InpScalpLondonHour         = 9;        // London bell hour (server time, 0-23)
input int    InpScalpLondonMinute       = 0;        // London bell minute
input int    InpScalpNewYorkHour        = 13;       // New York bell hour (server time, 0-23)
input int    InpScalpNewYorkMinute      = 30;       // New York bell minute
input int    InpScalpRangeMinutes       = 15;       // Opening-range window length, minutes (locked spec)
input double InpScalpRangeSLBufferPts   = 10;       // Buffer beyond range edge for stop-loss placement

//--- Signal engine mode -------------------------------------------
input group "=== Signal engine mode ==="
input int    InpSignalMode           = 0;     // 0=TrendOnly 1=IchimokuOnly 2=BothAgree 3=ScoreBased

//--- Ichimoku parameters -----------------------------------------
input group "=== Ichimoku parameters ==="
input ENUM_TIMEFRAMES InpIchimokuEntryTF  = PERIOD_M15; // Ichimoku entry TF (TK cross + Chikou)
input ENUM_TIMEFRAMES InpIchimokuCloudTF  = PERIOD_H4;  // Ichimoku cloud TF (H4 cloud filter)
input int    InpIchimokuTenkan       = 9;     // Ichimoku Tenkan-sen period
input int    InpIchimokuKijun        = 26;    // Ichimoku Kijun-sen period
input int    InpIchimokuSenkouB      = 52;    // Ichimoku Senkou Span B period
input int    InpIchimokuDisplacement = 26;    // Ichimoku displacement
input double InpIchimokuNearPct      = 0.01;  // Near/far cloud threshold (1% = 0.01)

//--- Session trade allowance (v1.8.2) ----------------------------
input group "=== Session trade allowance ==="
input int    InpMainLaneLosing       = 3;    // Main lane: max trades when session losing
input int    InpMainLaneBase         = 7;    // Main lane: max trades base (neutral session)
input int    InpMainLaneProfitable   = 10;   // Main lane: max trades when session profitable
input int    InpScalpLaneLosing      = 2;    // Scalp lane: max trades when session losing
input int    InpScalpLaneBase        = 5;    // Scalp lane: max trades base (neutral session)
input int    InpScalpLaneProfitable  = 7;    // Scalp lane: max trades when session profitable
input double InpSessionProfitThreshold = 50.0; // Closed P&L threshold to classify session as profitable ($)

#endif // INSTITUTIONALEA_INPUTS_MQH
