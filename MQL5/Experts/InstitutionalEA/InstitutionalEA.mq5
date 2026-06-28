//+------------------------------------------------------------------+
//|                                              InstitutionalEA.mq5  |
//|        Main orchestrator: wires every subsystem into one EA.      |
//|                                                                   |
//|  OnTick pipeline (architecture order):                            |
//|    1. Update account/risk state                                   |
//|    2. Update market-quality state (filters -> MarketState)        |
//|    3. Safety gate: if HARD-locked, flatten everything and stop    |
//|    4. Manage open positions (partial / break-even / trail)        |
//|    5. New entry: permission -> signal -> size -> execute          |
//|       5a. Trend/range (main lane) - evaluated FIRST                |
//|       5b. Scalp (session-open breakout) - evaluated SECOND,        |
//|           shares the same risk budget (see ExposureTracker's       |
//|           CombinedSymbolRiskMoney/Percent) - first-come-first-      |
//|           served by design                                         |
//|    6. Render dashboard                                            |
//|                                                                   |
//|  Scope: trades the CHART symbol. Multi-symbol portfolio mode is a |
//|  later extension; the modules already support it.                 |
//|                                                                   |
//|  v1.7.0: added the scalp lane (S2 exits, S3 session-open breakout  |
//|  signal, S4 orchestration via ScalpManager, ScalpSizing for         |
//|  position sizing). Scalp tickets use TWO dedicated magic numbers    |
//|  (InpScalpMagicBase+1 = London, +2 = NewYork) via two dedicated     |
//|  COrderExecutor instances, kept fully separate from the main        |
//|  lane's TradeManager/OrderExecutor. Master switch: InpScalpEnable   |
//|  (default false) gates every scalp entry point independently. A     |
//|  HARD risk lock flattens BOTH lanes, consistent with RiskState       |
//|  being one account-wide circuit breaker, not a per-lane one.         |
//+------------------------------------------------------------------+
#property copyright "InstitutionalEA"
#property version   "1.00"
#property strict

#include <InstitutionalEA/Config/Inputs.mqh>
#include <InstitutionalEA/Risk/RiskState.mqh>
#include <InstitutionalEA/Risk/PositionSizing.mqh>
#include <InstitutionalEA/Risk/ExposureTracker.mqh>
#include <InstitutionalEA/Market/MarketState.mqh>
#include <InstitutionalEA/Market/VolatilityFilter.mqh>
#include <InstitutionalEA/Market/SpreadFilter.mqh>
#include <InstitutionalEA/Market/SlippageMonitor.mqh>
#include <InstitutionalEA/Session/SessionState.mqh>
#include <InstitutionalEA/Permission/PermissionLayer.mqh>
#include <InstitutionalEA/Signal/MyStrategy.mqh>
#include <InstitutionalEA/TradeManagement/TradeManager.mqh>
#include <InstitutionalEA/TradeManagement/PositionRegistry.mqh>
#include <InstitutionalEA/Execution/OrderExecutor.mqh>
#include <InstitutionalEA/Execution/TradeTransactionHandler.mqh>
#include <InstitutionalEA/Logging/Logger.mqh>
#include <InstitutionalEA/Logging/Dashboard.mqh>
#include <InstitutionalEA/Scalp/ScalpManager.mqh>
#include <InstitutionalEA/Scalp/ScalpSizing.mqh>

//--- subsystems
CLogger                  g_log;
CDashboard               g_dash;
CRiskState               g_risk;
CExposureTracker         g_exposure;
CPositionSizing          g_sizing;
CVolatilityFilter        g_vol;
CSpreadFilter            g_spread;
CSlippageMonitor         g_slip;
CMarketState             g_market;
CSessionState            g_session;
CPermissionLayer         g_perm;
CMyStrategy              g_strategy;
CTradeManager            g_mgr;
COrderExecutor           g_exec;
CTradeTransactionHandler g_txn;
CPositionRegistry        g_registry;

//--- scalp lane subsystems (v1.7.0)
CScalpManager             g_scalpManager;
CScalpSizing              g_scalpSizing;
COrderExecutor            g_scalpExecLondon;   // magic = InpScalpMagicBase + 1
COrderExecutor            g_scalpExecNewYork;  // magic = InpScalpMagicBase + 2

int    g_atrHandle = INVALID_HANDLE;
string g_lastSignal = "none";
string g_tradeComment = "";   // InpTradeComment + trail-mode tag, built in OnInit

//+------------------------------------------------------------------+
//| Short tag for the active trailing mode, appended to order        |
//| comments so each trade records which exit logic placed it.       |
//+------------------------------------------------------------------+
string TrailModeTag(const ENUM_TRAIL_MODE m)
{
   switch(m)
   {
      case TRAIL_ATR:       return "ATR";
      case TRAIL_STRUCTURE: return "STR";
      case TRAIL_BOTH:      return "BOTH";
   }
   return "TR";
}

//+------------------------------------------------------------------+
double CurrentATR()
{
   if(g_atrHandle == INVALID_HANDLE) return 0.0;
   double b[];
   if(CopyBuffer(g_atrHandle, 0, 0, 1, b) < 1) return 0.0;
   return b[0];
}

int CountOurPositions(const string symbol)
{
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
      n++;
   }
   return n;
}

//+------------------------------------------------------------------+
//| Manage open positions: partial / break-even / trail              |
//+------------------------------------------------------------------+
void ManageOpenPositions(const string symbol)
{
   g_registry.PruneClosed();
   const double atrPrice = CurrentATR();
   const double point    = SymbolInfoDouble(symbol, SYMBOL_POINT);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;

      // fetch (or back-fill) the registry record
      SPositionRecord rec;
      if(!g_registry.Get(t, rec))
      {
         const double entry = PositionGetDouble(POSITION_PRICE_OPEN);
         const double sl    = PositionGetDouble(POSITION_SL);
         const double risk  = MathAbs(entry - sl);
         if(risk <= 0.0) continue; // can't manage without a known risk
         g_registry.Register(t, risk, PositionGetDouble(POSITION_VOLUME));
         g_registry.Get(t, rec);
      }

      STradeContext c;
      c.ticket        = t;
      c.symbol        = symbol;
      const int ptype = (int)PositionGetInteger(POSITION_TYPE);
      c.type          = (ptype == POSITION_TYPE_BUY) ? +1 : -1;
      c.entry         = PositionGetDouble(POSITION_PRICE_OPEN);
      c.initialRisk   = rec.initialRisk;
      c.currentPrice  = (c.type > 0) ? SymbolInfoDouble(symbol, SYMBOL_BID)
                                     : SymbolInfoDouble(symbol, SYMBOL_ASK);
      c.currentSL     = PositionGetDouble(POSITION_SL);
      c.initialVolume = rec.initialVolume;
      c.currentVolume = PositionGetDouble(POSITION_VOLUME);
      c.atr           = atrPrice;
      c.point         = point;
      c.partialDone   = rec.partialDone;
      c.beDone        = rec.beDone;

      const STradeAction a = g_mgr.Evaluate(c);

      if(a.closePortion)
         if(g_exec.ClosePartial(t, a.closeVolume))
            g_registry.SetPartialDone(t);

      if(a.modifySL)
         if(g_exec.ModifyStop(t, a.newSL))
            g_registry.SetBeDone(t);
   }

   // --- Scalp lane: manage open scalp tickets (separate magic range) ---
   // Same STradeContext-building pattern as above, but filtered to the
   // scalp magic numbers and evaluated via ScalpManager/ScalpExits
   // (fixed-TP/time-stop/breakeven only - no trailing/partial/profit-lock,
   // by design). Routes each ticket's action through the executor that
   // matches its session (London vs NewYork), since each was opened by
   // a different COrderExecutor instance carrying a different magic.
   if(InpScalpEnable)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         const long magic = PositionGetInteger(POSITION_MAGIC);
         const bool isLondonTicket  = (magic == InpScalpMagicBase + 1);
         const bool isNewYorkTicket = (magic == InpScalpMagicBase + 2);
         if(!isLondonTicket && !isNewYorkTicket) continue;
         if(PositionGetString(POSITION_SYMBOL) != symbol) continue;

         // pick the matching executor for this ticket's session
         COrderExecutor *execForTicket = isLondonTicket ? GetPointer(g_scalpExecLondon)
                                                         : GetPointer(g_scalpExecNewYork);

         // fetch (or back-fill) the registry record - SAME registry,
         // shared with the trend/range lane, since PositionRegistry is
         // keyed by ticket number and tickets are globally unique
         SPositionRecord rec;
         if(!g_registry.Get(t, rec))
         {
            const double entry = PositionGetDouble(POSITION_PRICE_OPEN);
            const double sl    = PositionGetDouble(POSITION_SL);
            const double risk  = MathAbs(entry - sl);
            if(risk <= 0.0) continue;
            g_registry.Register(t, risk, PositionGetDouble(POSITION_VOLUME));
            g_registry.Get(t, rec);
         }

         STradeContext c;
         c.ticket        = t;
         c.symbol        = symbol;
         const int ptype = (int)PositionGetInteger(POSITION_TYPE);
         c.type          = (ptype == POSITION_TYPE_BUY) ? +1 : -1;
         c.entry         = PositionGetDouble(POSITION_PRICE_OPEN);
         c.initialRisk   = rec.initialRisk;
         c.currentPrice  = (c.type > 0) ? SymbolInfoDouble(symbol, SYMBOL_BID)
                                        : SymbolInfoDouble(symbol, SYMBOL_ASK);
         c.currentSL     = PositionGetDouble(POSITION_SL);
         c.initialVolume = rec.initialVolume;
         c.currentVolume = PositionGetDouble(POSITION_VOLUME);
         c.atr           = 0.0;  // scalp exits don't use ATR (fixed-TP/time-stop/BE only)
         c.point         = point;
         c.partialDone   = rec.partialDone; // unused by scalp (no partials) but kept for struct completeness
         c.beDone        = rec.beDone;

         const int secondsOpen = (int)(TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME));

         const STradeAction sa = g_scalpManager.EvaluateManage(c, secondsOpen);

         if(sa.closePortion)
            if(execForTicket.ClosePartial(t, sa.closeVolume))
               g_registry.SetPartialDone(t); // full close in practice (scalp closeVolume = full currentVolume)

         if(sa.modifySL)
            if(execForTicket.ModifyStop(t, sa.newSL))
               g_registry.SetBeDone(t);
      }
   }
}

//+------------------------------------------------------------------+
//| Try to open a new position                                       |
//+------------------------------------------------------------------+
void TryNewEntry(const string symbol, const double equity, const double freeMargin)
{
   const ENUM_SIGNAL sig = g_strategy.GetSignal(symbol);
   if(sig != SIGNAL_BUY && sig != SIGNAL_SELL) return;

   const bool isBuy = (sig == SIGNAL_BUY);
   const ENUM_ORDER_TYPE ot = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

   double stopPts = 0.0;
   string reason  = "";
   const double lot = g_sizing.CalculateLot(symbol, ot, equity, freeMargin,
                                            g_risk.RiskMultiplier(), stopPts, reason);

   if(lot <= 0.0)
   {
      g_lastSignal = SignalToString(sig) + " but no lot (" + reason + ")";
      g_log.Note("ENTRY_SKIP", symbol, g_lastSignal);
      return;
   }

   const double point   = SymbolInfoDouble(symbol, SYMBOL_POINT);
   const double entryPx = isBuy ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                                : SymbolInfoDouble(symbol, SYMBOL_BID);
   const double stopDist = stopPts * point;
   const double sl = isBuy ? (entryPx - stopDist) : (entryPx + stopDist);

   const ulong ticket = g_exec.Open(symbol, isBuy, lot, sl, 0.0, g_tradeComment);
   if(ticket > 0)
   {
      g_registry.Register(ticket, stopDist, lot);
      g_lastSignal = SignalToString(sig) + " filled (" + reason + ")";
   }
}

//+------------------------------------------------------------------+
//| Try to open a new SCALP position (separate signal/sizing path)   |
//| v1.7.0. Sibling to TryNewEntry() - completely independent signal,  |
//| sizing, and execution path, sharing only the risk budget (via      |
//| ExposureTracker's combined methods) and the permission gate.       |
//+------------------------------------------------------------------+
void TryScalpEntry(const string symbol, const double equity, const double freeMargin,
                    const datetime now)
{
   if(!InpScalpEnable) return;

   const double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);

   g_scalpManager.UpdateRange(now, bid, ask);

   // Only evaluate a NEW scalp entry if no scalp position is currently
   // open for this symbol - one ticket at a time, matching the
   // one-shot-per-session design in ScalpBreakoutSignal.
   bool scalpPositionOpen = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      const long magic = PositionGetInteger(POSITION_MAGIC);
      const bool isScalpTicket = (magic == InpScalpMagicBase + 1) ||
                                  (magic == InpScalpMagicBase + 2);
      if(isScalpTicket && PositionGetString(POSITION_SYMBOL) == symbol)
      {
         scalpPositionOpen = true;
         break;
      }
   }
   if(scalpPositionOpen) return;

   // Higher-timeframe trend bias for the breakout-direction filter.
   // Reuses the existing trend signal TrendStrategy already computes -
   // the same call your own OnTick diagnostic block already uses for
   // logging (SignalToString(g_strategy.TrendEval(symbol))).
   const ENUM_SIGNAL trendSig = g_strategy.TrendEval(symbol);
   const bool trendUp   = (trendSig == SIGNAL_BUY);
   const bool trendDown = (trendSig == SIGNAL_SELL);

   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);

   ScalpEntryRequest req = g_scalpManager.EvaluateEntry(now, bid, ask, trendUp, trendDown, point);
   if(!req.hasRequest) return;

   // SIZE - real money, combined cross-lane risk via ExposureTracker.
   // Whichever lane's sizing call runs first in a given OnTick (main
   // lane runs first - see OnTick below) sees less remaining capacity
   // for the other - this IS the first-come-first-served mechanism.
   ScalpSizingMarketInfo mkt;
   mkt.accountEquity = equity;
   mkt.tickValue      = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   mkt.tickSize       = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   mkt.volumeStep     = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   mkt.volumeMin      = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   mkt.volumeMax      = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);

   const double combinedRiskMoney   = g_exposure.CombinedSymbolRiskMoney(
                                          symbol, InpMagicNumber, InpScalpMagicBase);
   const double maxAllowedRiskMoney = equity * (InpMaxSymbolRiskPct / 100.0);

   const ScalpSizingResult sizingResult = g_scalpSizing.CalculateLotSize(
                                              req.entryPriceRef, req.stopLossPrice,
                                              mkt, combinedRiskMoney, maxAllowedRiskMoney);

   g_log.Note("SCALP_SIZE", symbol, sizingResult.reason);

   if(sizingResult.lots <= 0.0)
   {
      g_lastSignal = "SCALP " + string(req.type > 0 ? "BUY" : "SELL") + " but no lot (" +
                     sizingResult.limitingFactor + ")";
      g_log.Note("SCALP_ENTRY_SKIP", symbol, g_lastSignal);
      return;
   }

   // EXECUTE - route to the executor matching this signal's session, so
   // the resulting ticket carries the correct magic number automatically
   // (each executor's CTrade was Init()'d with its own magic - see
   // OnInit). No magic parameter needed on Open() itself.
   COrderExecutor *execForEntry = (req.session == SCALP_SESSION_LONDON)
                                   ? GetPointer(g_scalpExecLondon)
                                   : GetPointer(g_scalpExecNewYork);

   const double originalRisk = MathAbs(req.entryPriceRef - req.stopLossPrice);

   const ulong ticket = execForEntry.Open(symbol, (req.type > 0), sizingResult.lots,
                                           req.stopLossPrice, req.takeProfitPrice,
                                           req.comment);

   if(ticket > 0)
   {
      g_registry.Register(ticket, originalRisk, sizingResult.lots);
      g_scalpManager.OnEntryFilled(req.session);
      g_lastSignal = "SCALP " + string(req.type > 0 ? "BUY" : "SELL") + " filled (" +
                     sizingResult.limitingFactor + ")";
      g_log.Note("SCALP_ENTRY", symbol, g_lastSignal);
   }
}

//+------------------------------------------------------------------+
void RenderDashboard(const string symbol, const double equity, const datetime now)
{
   g_session.IsOpen(now);          // refresh session reason
   g_strategy.RefreshNow(symbol);  // refresh regime for display
   const string perm = g_perm.BlockingGateString(g_risk, g_market, g_session, now);
   g_dash.Render(equity,
                 g_risk.StateString(),
                 g_market.StateString(),
                 g_session.ReasonString(),
                 g_strategy.RegimeString(),
                 g_exposure.PortfolioRiskPercent(InpMagicNumber, equity),
                 CountOurPositions(symbol),
                 perm,
                 g_lastSignal);
}

//+------------------------------------------------------------------+
//| Build a unique, self-describing log filename:                    |
//|   prefix_SYMBOL_TIMEFRAME_datetime_runid.csv                     |
//+------------------------------------------------------------------+
string BuildLogFileName()
{
   string per = StringSubstr(EnumToString((ENUM_TIMEFRAMES)Period()), 7); // strip "PERIOD_"
   string ts  = TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES);    // modeled period context
   StringReplace(ts, ".", "");
   StringReplace(ts, ":", "");
   StringReplace(ts, " ", "_");
   string runid = IntegerToString((int)(GetTickCount() % 100000));        // per-run uniqueness
   return StringFormat("%s_%s_%s_%s_%s.csv", InpCSVPrefix, _Symbol, per, ts, runid);
}

//+------------------------------------------------------------------+
int OnInit()
{
   const string logFile = BuildLogFileName();
   g_log.Init(InpLogToCSV, logFile);
   if(InpLogToCSV) Print("InstitutionalEA: CSV log -> ", logFile);

   g_risk.InitParams();
   g_market.InitParams();
   g_session.InitParams();
   g_mgr.InitParams();

   // order comment carries the active trailing mode, e.g. "InstitutionalEA|STR",
   // so every trade in the Deals table records which exit logic placed it.
   g_tradeComment = InpTradeComment + "|" + TrailModeTag(InpTrailMode);

   g_exec.Init(InpMagicNumber, InpDeviationPoints, InpMaxOrderRetries,
               GetPointer(g_log), GetPointer(g_slip));
   g_txn.Init(InpMagicNumber, GetPointer(g_log));

   g_atrHandle = iATR(_Symbol, InpATRTimeframe, InpATRPeriod);
   if(g_atrHandle == INVALID_HANDLE)
   {
      Print("InstitutionalEA: failed to create ATR handle");
      return INIT_FAILED;
   }

   if(!g_exec.IsHedgingAccount())
   {
      Print("WARNING: account is NOT hedging. This EA is built for hedging accounts; ",
            "behaviour on a netting account is unsupported.");
      Alert("InstitutionalEA: non-hedging account detected -- see Experts log.");
   }

   // --- Scalp lane initialization (v1.7.0) -------------------------------
   // Two dedicated COrderExecutor instances, one per session, each
   // carrying its own magic number (InpScalpMagicBase+1 = London,
   // InpScalpMagicBase+2 = NewYork). OrderExecutor.mqh itself is
   // unmodified - CTrade stores one magic per instance, so two
   // instances is how scalp gets two magics without touching that file.
   if(InpScalpEnable)
   {
      g_scalpManager.Init(InpScalpEnableLondonOpen, InpScalpEnableNewYorkOpen,
                           InpScalpLondonHour, InpScalpLondonMinute,
                           InpScalpNewYorkHour, InpScalpNewYorkMinute,
                           InpScalpRangeMinutes,
                           InpScalpTakeProfitR, InpScalpTimeStopMinutes,
                           InpScalpBreakEvenAtR, InpScalpBreakEvenBufferPts,
                           InpScalpMagicBase, InpScalpRangeSLBufferPts);

      g_scalpSizing.Init((ENUM_SCALP_SIZE_MODE)InpScalpSizeMode, InpScalpFixedLot,
                          InpScalpRiskPct, InpScalpMaxLot, InpMaxSymbolRiskPct);

      g_scalpExecLondon.Init(InpScalpMagicBase + 1, InpDeviationPoints, InpMaxOrderRetries,
                             GetPointer(g_log), GetPointer(g_slip));
      g_scalpExecNewYork.Init(InpScalpMagicBase + 2, InpDeviationPoints, InpMaxOrderRetries,
                              GetPointer(g_log), GetPointer(g_slip));
   }

   if(InpScalpEnable && InpScalpBreakEvenAtR >= InpScalpTakeProfitR)
   {
      Print("WARNING: InpScalpBreakEvenAtR >= InpScalpTakeProfitR - ",
            "breakeven will rarely trigger before take-profit. Consider ",
            "lowering InpScalpBreakEvenAtR.");
   }

   if(InpScalpEnable && !InpScalpEnableLondonOpen && !InpScalpEnableNewYorkOpen)
   {
      Print("WARNING: InpScalpEnable=true but both session windows are ",
            "disabled - scalp lane will never produce a signal.");
   }

   g_log.Note("INIT", _Symbol, "EA started");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   g_dash.Clear();
   g_strategy.Deinit();
   g_sizing.Deinit();
   g_vol.Deinit();
   if(g_atrHandle != INVALID_HANDLE) IndicatorRelease(g_atrHandle);
   // g_scalpExecLondon / g_scalpExecNewYork own no indicator handles or
   // other resources requiring explicit cleanup - nothing to add here.
   g_log.Note("DEINIT", _Symbol, "EA stopped (reason " + IntegerToString(reason) + ")");
   g_log.Deinit();
}

//+------------------------------------------------------------------+
void OnTick()
{
   const string symbol = _Symbol;

   // need enough history for the indicators
   if(Bars(symbol, InpEntryTF) < 250 || Bars(symbol, InpTrendTF) < 250) return;

   const datetime now        = TimeCurrent();
   const double   equity      = AccountInfoDouble(ACCOUNT_EQUITY);
   const double   balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   const double   freeMargin   = AccountInfoDouble(ACCOUNT_MARGIN_FREE);

   // 1. risk state
   g_risk.Update(equity, balance, now);

   // 2. market-quality state
   const double atrRatio    = g_vol.AtrRatio(symbol);
   const double candleRatio = g_vol.CandleExpansionRatio(symbol);
   const double spreadRatio = g_spread.UpdateFromSymbol(symbol);
   const bool   slipShock   = g_slip.HasShock(now);
   const bool   newsActive  = false; // NewsCalendar deferred (Phase 8)
   g_market.Update(atrRatio, spreadRatio, candleRatio, slipShock, newsActive, now);

   // 3. safety gate: HARD lock -> flatten and stop
   if(g_perm.CanCloseAll(g_risk))
   {
      g_exec.CloseAllOurs();
      // Scalp tickets also get flattened on a HARD lock - consistent
      // with treating RiskState as one account-wide circuit breaker:
      // scalp's open risk already counts toward triggering this lock
      // (via ExposureTracker's combined methods), so its positions must
      // also be cleared when the lock fires, not left open while the
      // main lane alone gets flattened.
      if(InpScalpEnable)
      {
         g_scalpExecLondon.CloseAllOurs();
         g_scalpExecNewYork.CloseAllOurs();
      }
      g_registry.PruneClosed();
      RenderDashboard(symbol, equity, now);
      return;
   }

   // 4. manage open positions
   if(g_perm.CanManageExisting(g_risk))
      ManageOpenPositions(symbol);

   // 5. new entry
   if(g_perm.CanOpenNewTrade(g_risk, g_market, g_session, now))
   {
      // 5a. trend/range (main lane) - evaluated FIRST, so it gets first
      //     claim on shared risk capacity this tick.
      TryNewEntry(symbol, equity, freeMargin);

      // 5b. scalp (session-open breakout) - evaluated SECOND. Its
      //     sizing call reads combined cross-lane exposure AFTER
      //     TryNewEntry's potential fill is already live in
      //     PositionsTotal(), making first-come-first-served real.
      TryScalpEntry(symbol, equity, freeMargin, now);
   }

   // 5b. diagnostic heartbeat (once per entry bar) -- reveals why no trade
   if(InpDiagnosticLog)
   {
      static datetime lastDiagBar = 0;
      const datetime curBar = iTime(symbol, InpEntryTF, 0);
      if(curBar != lastDiagBar)
      {
         lastDiagBar = curBar;
         g_strategy.RefreshNow(symbol);
         const string gate = g_perm.BlockingGateString(g_risk, g_market, g_session, now);
         const string diag = StringFormat(
            "gate=%s canOpen=%s regime=%s adx=%.1f sess=%s mkt=%s risk=%s trendSig=%s rangeSig=%s",
            gate,
            (g_perm.CanOpenNewTrade(g_risk, g_market, g_session, now) ? "Y" : "n"),
            g_strategy.RegimeString(), g_strategy.LastADX(),
            g_session.ReasonString(), g_market.StateString(), g_risk.TierString(),
            SignalToString(g_strategy.TrendEval(symbol)),
            SignalToString(g_strategy.RangeEval(symbol)));
         g_log.Note("DIAG", symbol, diag);
      }
   }

   // 6. dashboard
   RenderDashboard(symbol, equity, now);
}

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   g_txn.OnTransaction(trans);
}
//+------------------------------------------------------------------+