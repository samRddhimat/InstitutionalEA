//+------------------------------------------------------------------+
//|                                          Inspect_SymbolSizing.mq5 |
//|   Attach to ANY chart. Prints, for that symbol:                   |
//|     - live ATR + the 2xATR stop distance                          |
//|     - contract size / tick value / volume rules                   |
//|     - the lot the REAL sizing engine would pick (all caps applied)|
//|     - resulting notional exposure + margin required               |
//|                                                                   |
//|   Use it to sanity-check any new instrument (FX / gold / crypto)  |
//|   before trusting a backtest or going live. Read the Experts log. |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Risk/PositionSizing.mqh>

void OnStart()
{
   const string sym = Symbol();
   Print("============ Symbol sizing inspection: ", sym, " ============");

   //--- broker contract facts -------------------------------------------
   const double point     = SymbolInfoDouble(sym, SYMBOL_POINT);
   const int    digits    = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   const double contract  = SymbolInfoDouble(sym, SYMBOL_TRADE_CONTRACT_SIZE);
   const double tickVal   = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   const double tickSize  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   const double volMin    = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   const double volMax    = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   const double volStep   = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   const double ask       = SymbolInfoDouble(sym, SYMBOL_ASK);
   const string acctCcy   = AccountInfoString(ACCOUNT_CURRENCY);

   PrintFormat("price (ask)       : %.*f", digits, ask);
   PrintFormat("point / digits    : %.*f / %d", digits, point, digits);
   PrintFormat("contract size     : %.2f  (units per 1.0 lot)", contract);
   PrintFormat("tick size / value : %.*f / %.5f %s", digits, tickSize, tickVal, acctCcy);
   PrintFormat("volume min/max/step: %.2f / %.2f / %.2f", volMin, volMax, volStep);

   //--- live ATR (same timeframe/period the engine uses) ----------------
   const int hATR = iATR(sym, InpATRTimeframe, InpATRPeriod);
   double atr = 0.0;
   if(hATR != INVALID_HANDLE)
   {
      double buf[];
      for(int tries = 0; tries < 15 && atr <= 0.0; tries++)
      {
         if(CopyBuffer(hATR, 0, 0, 1, buf) == 1 && buf[0] > 0.0) atr = buf[0];
         else Sleep(300);
      }
   }
   const double atrStop = atr * InpStopATRMultiplier;
   PrintFormat("ATR(%d) on TF=%d   : %.*f  (%s)", InpATRPeriod, (int)InpATRTimeframe,
               digits, atr, (atr>0?"ok":"NOT READY - rerun"));
   PrintFormat("stop = %.1f x ATR  : %.*f  (~%.1f points)",
               InpStopATRMultiplier, digits, atrStop, (point>0? atrStop/point : 0.0));

   //--- ask the REAL engine what it would size --------------------------
   CPositionSizing sizing;
   const double equity     = AccountInfoDouble(ACCOUNT_EQUITY);
   const double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   double stopPoints = 0.0; string reason = "";
   double lot = 0.0;
   for(int tries = 0; tries < 15; tries++)
   {
      lot = sizing.CalculateLot(sym, ORDER_TYPE_BUY, equity, freeMargin, 1.0,
                                stopPoints, reason);
      if(reason != "ATR unavailable") break;
      Sleep(300);
   }

   Print("------------------------------------------------------------");
   PrintFormat("equity / free margin : %.2f / %.2f %s", equity, freeMargin, acctCcy);
   PrintFormat("risk %% per trade     : %.2f%%  ( = %.2f %s at 1R )",
               InpRiskPercent, equity*InpRiskPercent/100.0, acctCcy);
   PrintFormat("engine stop distance : %.1f points (%.*f price)",
               stopPoints, digits, stopPoints*point);
   PrintFormat(">>> ENGINE LOT       : %.2f    (limited by: %s)", lot, reason);

   //--- what that lot means in exposure / margin ------------------------
   if(lot > 0.0)
   {
      double marginPerLot = 0.0;
      OrderCalcMargin(ORDER_TYPE_BUY, sym, 1.0, ask, marginPerLot);
      const double notional = lot * contract * ask;
      const double marginReq = lot * marginPerLot;
      double riskMoney = 0.0;
      // realised risk = lot * lossPerLot ; derive lossPerLot from stop
      if(tickSize > 0.0)
         riskMoney = lot * (stopPoints*point / tickSize) * tickVal;
      PrintFormat("notional exposure    : %.2f %s  (lot x contract x price)", notional, acctCcy);
      PrintFormat("margin required      : %.2f %s", marginReq, acctCcy);
      PrintFormat("approx risk at stop  : %.2f %s  (target was %.2f)",
                  riskMoney, acctCcy, equity*InpRiskPercent/100.0);
   }
   else
   {
      Print("Engine declined to size a trade here (see 'limited by' reason).");
   }
   Print("============================================================");
}
