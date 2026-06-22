//+------------------------------------------------------------------+
//|                                          Test_PositionSizing.mq5  |
//|   Exercises the position-sizing pipeline on the chart's symbol.   |
//|   Uses live symbol data (price, ATR, margin-per-lot, volume rules)|
//|   but SYNTHETIC equity AND free margin, so each constraint can be |
//|   driven independently and observed in isolation.                 |
//|                                                                   |
//|   Run: attach to a liquid (or weekend-open) symbol chart and read |
//|   the Experts log. Prints chosen lot + binding constraint per     |
//|   case; you eyeball them against the expectations printed at end. |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Risk/PositionSizing.mqh>

void RunCase(CPositionSizing &sizer, const string symbol,
             const ENUM_ORDER_TYPE type, const double equity,
             const double freeMargin, const double riskMult)
{
   double stopPts = 0.0;
   string reason  = "";
   const double lot = sizer.CalculateLot(symbol, type, equity, freeMargin,
                                         riskMult, stopPts, reason);

   PrintFormat("  eq=%-9.0f freeMgn=%-9.0f rMult=%.2f  ->  lot=%.2f  stop=%.0f pts  [%s]",
               equity, freeMargin, riskMult, lot, stopPts, reason);
}

void OnStart()
{
   const string symbol = _Symbol;
   Print("============ PositionSizing test (", symbol, ") ============");
   PrintFormat("RiskPercent=%.2f%%  MaxLot=%.2f  MinStopPts=%d  MaxMarginUse=%.1f%%",
               InpRiskPercent, InpMaxLotPerTrade, InpMinimumStopPoints,
               InpMaxMarginUsagePct);

   CPositionSizing sizer;

   // Free margin is set = equity here (a fair proxy: at the moment of opening
   // the first trade, free margin ~ equity). This keeps risk and margin
   // consistent, so we can see the risk-based path before any cap binds.

   Print("-- risk-based regime (low equity): lot should scale ~linearly --");
   RunCase(sizer, symbol, ORDER_TYPE_BUY, 1000.0,  1000.0,  1.0); // baseline
   RunCase(sizer, symbol, ORDER_TYPE_BUY, 2000.0,  2000.0,  1.0); // ~2x baseline lot

   Print("-- warning tier (0.5x) at low equity: ~HALF the 1000 baseline lot --");
   RunCase(sizer, symbol, ORDER_TYPE_BUY, 1000.0,  1000.0,  0.5);

   Print("-- max-lot cap: huge equity + ample margin -> clamps to MaxLotPerTrade --");
   RunCase(sizer, symbol, ORDER_TYPE_BUY, 1000000.0, 1000000.0, 1.0);

   Print("-- margin cap: huge equity but TINY free margin -> margin binds --");
   RunCase(sizer, symbol, ORDER_TYPE_BUY, 1000000.0, 300.0,     1.0);

   Print("-- sell side sanity (should match the buy baseline) --");
   RunCase(sizer, symbol, ORDER_TYPE_SELL, 1000.0,  1000.0,  1.0);

   sizer.Deinit();
   Print("============ done ============");
   Print("Expectations to eyeball:");
   Print("  * 2000 lot ~= 2x the 1000 lot, both [risk-based].");
   Print("  * warning 1000 lot ~= HALF the normal 1000 lot, [risk-based].");
   Print("  * 1M + ample margin -> [max-lot cap] at MaxLotPerTrade (0.50).");
   Print("  * 1M + tiny margin  -> [margin cap] (small lot or below-min veto).");
   Print("  * stop points always >= InpMinimumStopPoints (150).");
   Print("  NOTE: symbol/portfolio exposure caps need OPEN positions to bind,");
   Print("        so they don't appear here - validated later in integration.");
}
