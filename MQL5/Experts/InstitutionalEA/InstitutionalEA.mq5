//+------------------------------------------------------------------+
//|                                              InstitutionalEA.mq5  |
//|        Main orchestrator: wires every subsystem into one EA.      |
//|                                                                   |
//|  v1.7.0: scalp lane (S2/S3/S4), dual COrderExecutor              |
//|  v1.8.0: IchimokuSignal + SignalScorer (InpSignalMode 0-3)        |
//|  v1.8.1: single M15 Ichimoku, SignalDecisionLog, TradeLog         |
//|  v1.8.2: SessionTradeAllowance — adaptive per-session trade limit  |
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
#include <InstitutionalEA/Signal/TrendStrategy.mqh>
#include <InstitutionalEA/Signal/IchimokuSignal.mqh>
#include <InstitutionalEA/Signal/SignalScorer.mqh>
#include <InstitutionalEA/TradeManagement/TradeManager.mqh>
#include <InstitutionalEA/TradeManagement/PositionRegistry.mqh>
#include <InstitutionalEA/Execution/OrderExecutor.mqh>
#include <InstitutionalEA/Execution/TradeTransactionHandler.mqh>
#include <InstitutionalEA/Logging/Logger.mqh>
#include <InstitutionalEA/Logging/Dashboard.mqh>
#include <InstitutionalEA/Logging/SignalDecisionLog.mqh>
#include <InstitutionalEA/Logging/TradeLog.mqh>
#include <InstitutionalEA/Session/SessionTradeAllowance.mqh>
#include <InstitutionalEA/Scalp/ScalpManager.mqh>
#include <InstitutionalEA/Scalp/ScalpSizing.mqh>

//--- subsystems
CLogger                  g_log;
CDashboard               g_dash;
CSignalDecisionLog       g_signalLog;
CTradeLog                g_tradeLog;
CSessionTradeAllowance   g_allowance;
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
CIchimokuSignal          g_ichimoku;
CSignalScorer            g_scorer;
CTradeManager            g_mgr;
COrderExecutor           g_exec;
CTradeTransactionHandler g_txn;
CPositionRegistry        g_registry;

//--- scalp lane (v1.7.0)
CScalpManager            g_scalpManager;
CScalpSizing             g_scalpSizing;
COrderExecutor           g_scalpExecLondon;
COrderExecutor           g_scalpExecNewYork;

int    g_atrHandle  = INVALID_HANDLE;
string g_lastSignal = "none";
string g_tradeComment = "";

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
string CurrentSessionTag()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   const int hour = dt.hour;
   if(hour >= 13 && hour < 16) return "LDN_NY";
   if(hour >= 7  && hour < 13) return "LDN";
   if(hour >= 16 && hour < 22) return "NY";
   return "ASIAN";
}

//+------------------------------------------------------------------+
double CurrentATR()
{
   if(g_atrHandle == INVALID_HANDLE) return 0.0;
   double b[];
   if(CopyBuffer(g_atrHandle, 0, 0, 1, b) < 1) return 0.0;
   return b[0];
}

//+------------------------------------------------------------------+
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
void ManageOpenPositions(const string symbol)
{
   g_registry.PruneClosed();
   const double atrPrice = CurrentATR();
   const double point    = SymbolInfoDouble(symbol, SYMBOL_POINT);

   // --- Main lane ---
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;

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
         {
            g_registry.SetBeDone(t);
            g_tradeLog.LogSLModify(t, a.newSL, InpSignalMode);
         }

      // Profit lock event detection — log when SL moves into profit territory
      if(a.modifySL && c.type > 0 && a.newSL > c.entry)
         g_tradeLog.LogProfitLock(t, a.newSL - c.entry, a.newSL, InpSignalMode);
      else if(a.modifySL && c.type < 0 && a.newSL < c.entry)
         g_tradeLog.LogProfitLock(t, c.entry - a.newSL, a.newSL, InpSignalMode);
   }

   // --- Scalp lane management ---
   // NOTE: deliberately NOT gated on InpScalpEnable — if scalp is disabled
   // mid-session while positions are still open, those tickets must continue
   // to be managed (time-stop, BE, exits) until they close naturally.
   // Only TryScalpEntry() checks InpScalpEnable for NEW entries.
   // The magic number filter below ensures only real scalp tickets are touched.
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      const long magic = PositionGetInteger(POSITION_MAGIC);
      const bool isLondonTicket  = (magic == InpScalpMagicBase + 1);
      const bool isNewYorkTicket = (magic == InpScalpMagicBase + 2);
      if(!isLondonTicket && !isNewYorkTicket) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;

         COrderExecutor *execForTicket = isLondonTicket ? GetPointer(g_scalpExecLondon)
                                                         : GetPointer(g_scalpExecNewYork);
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
         c.atr           = 0.0;
         c.point         = point;
         c.partialDone   = rec.partialDone;
         c.beDone        = rec.beDone;

         const int secondsOpen = (int)(TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME));
         const STradeAction sa = g_scalpManager.EvaluateManage(c, secondsOpen);

         if(sa.closePortion)
            if(execForTicket.ClosePartial(t, sa.closeVolume))
               g_registry.SetPartialDone(t);

         if(sa.modifySL)
            if(execForTicket.ModifyStop(t, sa.newSL))
            {
               g_registry.SetBeDone(t);
               g_tradeLog.LogSLModify(t, sa.newSL, InpSignalMode);
            }
   }
}

//+------------------------------------------------------------------+
void TryNewEntry(const string symbol, const double equity, const double freeMargin)
{
   ScoredSignalResult scored = g_scorer.Evaluate(symbol);
   if(scored.signal != SIGNAL_BUY && scored.signal != SIGNAL_SELL)
   {
      g_lastSignal = "no signal (" + scored.reason + ")";
      return;
   }

   // Session trade allowance check (v1.8.2)
   if(!g_allowance.CanTradeMain())
   {
      g_lastSignal = "main lane allowance reached (" +
                     IntegerToString(g_allowance.MainTradesThisSession()) +
                     "/" + IntegerToString(g_allowance.MainAllowance()) + " this session)";
      g_tradeLog.LogNoTrade(g_lastSignal, InpSignalMode);
      return;
   }

   const bool isBuy = (scored.signal == SIGNAL_BUY);
   const ENUM_ORDER_TYPE ot = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

   g_log.Note("SIGNAL", symbol, StringFormat("src=%s score=%d %s",
               scored.source, scored.finalScore, scored.reason));

   double stopPts = 0.0;
   string reason  = "";
   const double lot = g_sizing.CalculateLot(symbol, ot, equity, freeMargin,
                                            g_risk.RiskMultiplier(), stopPts, reason);
   if(lot <= 0.0)
   {
      g_lastSignal = SignalToString(scored.signal) + " but no lot (" + reason + ")";
      g_log.Note("ENTRY_SKIP", symbol, g_lastSignal);
      g_tradeLog.LogNoTrade("signal=" + SignalToString(scored.signal) +
                             " no_lot=" + reason, InpSignalMode);
      return;
   }

   const double point    = SymbolInfoDouble(symbol, SYMBOL_POINT);
   const double entryPx  = isBuy ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                                 : SymbolInfoDouble(symbol, SYMBOL_BID);
   const double stopDist = stopPts * point;
   const double sl       = isBuy ? (entryPx - stopDist) : (entryPx + stopDist);
   const string comment  = g_tradeComment + "|" + CurrentSessionTag() +
                           "|" + scored.source +
                           "|M" + IntegerToString(InpSignalMode);

   const ulong ticket = g_exec.Open(symbol, isBuy, lot, sl, 0.0, comment);
   if(ticket > 0)
   {
      g_registry.Register(ticket, stopDist, lot);
      g_allowance.OnMainEntryFilled();
      g_lastSignal = SignalToString(scored.signal) + " filled (" +
                     scored.source + " score=" + IntegerToString(scored.finalScore) + ")";
      g_tradeLog.LogEntry(ticket, lot, entryPx, sl,
                          isBuy ? "BUY" : "SELL", InpSignalMode);
   }
}

//+------------------------------------------------------------------+
void TryScalpEntry(const string symbol, const double equity, const double freeMargin,
                    const datetime now)
{
   if(!InpScalpEnable) return;

   // Session scalp allowance check (v1.8.2)
   if(!g_allowance.CanTradeScalp())
   {
      g_lastSignal = "scalp allowance reached (" +
                     IntegerToString(g_allowance.ScalpTradesThisSession()) +
                     "/" + IntegerToString(g_allowance.ScalpAllowance()) + " this session)";
      return;
   }

   const double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);

   g_scalpManager.UpdateRange(now, bid, ask);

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

   const ENUM_SIGNAL trendSig = g_strategy.TrendEval(symbol);
   const bool trendUp   = (trendSig == SIGNAL_BUY);
   const bool trendDown = (trendSig == SIGNAL_SELL);
   const double point   = SymbolInfoDouble(symbol, SYMBOL_POINT);

   ScalpEntryRequest req = g_scalpManager.EvaluateEntry(now, bid, ask, trendUp, trendDown, point);
   if(!req.hasRequest) return;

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

   COrderExecutor *execForEntry = (req.session == SCALP_SESSION_LONDON)
                                   ? GetPointer(g_scalpExecLondon)
                                   : GetPointer(g_scalpExecNewYork);

   const double originalRisk = MathAbs(req.entryPriceRef - req.stopLossPrice);
   const ulong ticket = execForEntry.Open(symbol, (req.type > 0), sizingResult.lots,
                                           req.stopLossPrice, req.takeProfitPrice,
                                           req.comment + "|SCALP");
   if(ticket > 0)
   {
      g_registry.Register(ticket, originalRisk, sizingResult.lots);
      g_scalpManager.OnEntryFilled(req.session);
      g_allowance.OnScalpEntryFilled();
      g_lastSignal = "SCALP " + string(req.type > 0 ? "BUY" : "SELL") + " filled (" +
                     sizingResult.limitingFactor + ")";
      g_log.Note("SCALP_ENTRY", symbol, g_lastSignal);
      g_tradeLog.LogEntry(ticket, sizingResult.lots, req.entryPriceRef,
                          req.stopLossPrice,
                          req.type > 0 ? "SCALP_BUY" : "SCALP_SELL",
                          InpSignalMode);
   }
}

//+------------------------------------------------------------------+
void RenderDashboard(const string symbol, const double equity, const datetime now)
{
   g_session.IsOpen(now);
   g_strategy.RefreshNow(symbol);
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
string BuildLogFileName()
{
   string per = StringSubstr(EnumToString((ENUM_TIMEFRAMES)Period()), 7);
   string ts  = TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES);
   StringReplace(ts, ".", "");
   StringReplace(ts, ":", "");
   StringReplace(ts, " ", "_");
   string runid = IntegerToString((int)(GetTickCount() % 100000));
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

   g_tradeComment = InpTradeComment + "|" + TrailModeTag(InpTrailMode);

   g_exec.Init(InpMagicNumber, InpDeviationPoints, InpMaxOrderRetries,
               GetPointer(g_log), GetPointer(g_slip));

   // TradeLog init — gated on InpTradeLog input
   g_tradeLog.Init(_Symbol, InpTradeLog);

   // Session trade allowance (v1.8.2)
   g_allowance.Init(InpMainLaneLosing, InpMainLaneBase, InpMainLaneProfitable,
                     InpScalpLaneLosing, InpScalpLaneBase, InpScalpLaneProfitable,
                     InpSessionProfitThreshold);

   // Wire TradeTransactionHandler with TradeLog and registry for exit logging
   g_txn.Init(InpMagicNumber, GetPointer(g_log),
              GetPointer(g_tradeLog), GetPointer(g_allowance),
              InpScalpMagicBase, InpSignalMode);

   g_atrHandle = iATR(_Symbol, InpATRTimeframe, InpATRPeriod);
   if(g_atrHandle == INVALID_HANDLE)
   {
      Print("InstitutionalEA: failed to create ATR handle");
      return INIT_FAILED;
   }

   if(!g_exec.IsHedgingAccount())
   {
      Print("WARNING: account is NOT hedging. This EA is built for hedging accounts.");
      Alert("InstitutionalEA: non-hedging account detected -- see Experts log.");
   }

   // --- Scalp lane (v1.7.0) ---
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

   // --- Ichimoku + SignalScorer (v1.8.0/1.8.1) ---
   if(!g_ichimoku.Init(_Symbol,
                        InpIchimokuEntryTF,
                        InpIchimokuTenkan, InpIchimokuKijun,
                        InpIchimokuSenkouB, InpIchimokuDisplacement,
                        InpIchimokuNearPct))
   {
      Print("WARNING: IchimokuSignal init failed - falling back to TrendStrategy only");
      g_scorer.Init(GetPointer(g_strategy), NULL, 0);
   }
   else
   {
      g_scorer.Init(GetPointer(g_strategy), GetPointer(g_ichimoku), InpSignalMode);
      ChartIndicatorAdd(0, 0, g_ichimoku.GetHandle());
   }

   // --- Signal decision log (v1.8.1) ---
   g_signalLog.Init(_Symbol, InpSignalDecisionLog);

   // --- Validation warnings ---
   if(InpScalpEnable && InpScalpBreakEvenAtR >= InpScalpTakeProfitR)
      Print("WARNING: InpScalpBreakEvenAtR >= InpScalpTakeProfitR");

   if(InpScalpEnable && !InpScalpEnableLondonOpen && !InpScalpEnableNewYorkOpen)
      Print("WARNING: InpScalpEnable=true but both session windows disabled");

   if(InpSignalMode < 0 || InpSignalMode > 3)
      Print("WARNING: InpSignalMode must be 0-3");

   if((InpSignalMode == 1 || InpSignalMode == 2 || InpSignalMode == 3) &&
      (InpIchimokuNearPct <= 0.0 || InpIchimokuNearPct > 0.1))
      Print("WARNING: InpIchimokuNearPct should be between 0.001 and 0.1");

   g_log.Note("INIT", _Symbol, StringFormat("EA started, SignalMode=%d", InpSignalMode));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   g_dash.Clear();
   g_strategy.Deinit();
   g_sizing.Deinit();
   g_vol.Deinit();
   g_ichimoku.Deinit();
   g_signalLog.Deinit();
   g_tradeLog.Deinit();
   if(g_atrHandle != INVALID_HANDLE) IndicatorRelease(g_atrHandle);
   g_log.Note("DEINIT", _Symbol, "EA stopped (reason " + IntegerToString(reason) + ")");
   g_log.Deinit();
}

//+------------------------------------------------------------------+
void OnTick()
{
   const string symbol = _Symbol;
   if(Bars(symbol, InpEntryTF) < 250 || Bars(symbol, InpTrendTF) < 250) return;

   const datetime now       = TimeCurrent();
   const double   equity     = AccountInfoDouble(ACCOUNT_EQUITY);
   const double   balance    = AccountInfoDouble(ACCOUNT_BALANCE);
   const double   freeMargin  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);

   // 1. risk state
   g_risk.Update(equity, balance, now);

   // Session allowance update — detects boundary crossings, resets counters
   g_allowance.Update();

   // 2. market-quality state
   const double atrRatio    = g_vol.AtrRatio(symbol);
   const double candleRatio = g_vol.CandleExpansionRatio(symbol);
   const double spreadRatio = g_spread.UpdateFromSymbol(symbol);
   const bool   slipShock   = g_slip.HasShock(now);
   const bool   newsActive  = false;
   g_market.Update(atrRatio, spreadRatio, candleRatio, slipShock, newsActive, now);

   // 3. safety gate: HARD lock -> flatten both lanes
   if(g_perm.CanCloseAll(g_risk))
   {
      g_exec.CloseAllOurs();
      // Always attempt scalp flatten regardless of InpScalpEnable current value
      // — if scalp was enabled at startup, executors are initialized and may
      // have open tickets even if the flag was flipped off mid-session
      g_scalpExecLondon.CloseAllOurs();
      g_scalpExecNewYork.CloseAllOurs();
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
      TryNewEntry(symbol, equity, freeMargin);
      TryScalpEntry(symbol, equity, freeMargin, now);
   }
   else
   {
      // Log why no trade was attempted (once per bar)
      const string gateReason = g_perm.BlockingGateString(g_risk, g_market, g_session, now);
      g_tradeLog.LogNoTrade("gate=" + gateReason, InpSignalMode);
   }

   // diagnostic heartbeat (once per entry bar)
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
            "gate=%s canOpen=%s regime=%s adx=%.1f sess=%s mkt=%s risk=%s trendSig=%s rangeSig=%s sigMode=%d",
            gate,
            (g_perm.CanOpenNewTrade(g_risk, g_market, g_session, now) ? "Y" : "n"),
            g_strategy.RegimeString(), g_strategy.LastADX(),
            g_session.ReasonString(), g_market.StateString(), g_risk.TierString(),
            SignalToString(g_strategy.TrendEval(symbol)),
            SignalToString(g_strategy.RangeEval(symbol)),
            InpSignalMode);
         g_log.Note("DIAG", symbol, diag);

         // Signal decision log
         if(InpSignalDecisionLog)
         {
            STrendDiag trendDiag = g_strategy.DiagEvaluate(symbol);
            IchimokuValues ichiVals;
            IchimokuSignalResult ichiRes = g_ichimoku.GetScoredSignalWithValues(symbol, ichiVals);
            ScoredSignalResult scoredRes = g_scorer.Evaluate(symbol);

            g_signalLog.Evaluate(symbol, now,
                                  trendDiag.emaDir, trendDiag.rsi1, trendDiag.rsi2,
                                  trendDiag.signal,
                                  ichiVals, ichiRes, scoredRes,
                                  InpSignalMode);
         }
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