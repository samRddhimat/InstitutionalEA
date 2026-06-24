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
//|    6. Render dashboard                                            |
//|                                                                   |
//|  Scope: trades the CHART symbol. Multi-symbol portfolio mode is a |
//|  later extension; the modules already support it.                 |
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

   g_log.Note("INIT", _Symbol, "EA started");
   //Print("init");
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
      g_registry.PruneClosed();
      RenderDashboard(symbol, equity, now);
      return;
   }

   // 4. manage open positions
   if(g_perm.CanManageExisting(g_risk))
      ManageOpenPositions(symbol);

   // 5. new entry
   if(g_perm.CanOpenNewTrade(g_risk, g_market, g_session, now))
      TryNewEntry(symbol, equity, freeMargin);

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
   Print("ticked");
}

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   g_txn.OnTransaction(trans);
}
//+------------------------------------------------------------------+
