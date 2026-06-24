//+------------------------------------------------------------------+
//|                                               Test_ProfitLock.mq5 |
//|   Synthetic test of CProfitLock + its TradeManager integration.   |
//|   No live market needed. Read the Experts log.                    |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/TradeManagement/ProfitLock.mqh>
#include <InstitutionalEA/TradeManagement/TradeManager.mqh>

int g_pass = 0, g_fail = 0;
void Check(const string label, const bool cond)
{
   if(cond) { g_pass++; PrintFormat("  PASS  %s", label); }
   else     { g_fail++; PrintFormat("  FAIL  %s", label); }
}
bool Near(const double a, const double b) { return MathAbs(a - b) < 1e-4; }

STradeContext MakeCtx(const int type, const double entry, const double risk,
                      const double price, const double sl)
{
   STradeContext c;
   c.ticket=1; c.symbol="XAUUSD"; c.type=type; c.entry=entry;
   c.initialRisk=risk; c.currentPrice=price; c.currentSL=sl;
   c.initialVolume=0.05; c.currentVolume=0.05; c.atr=10.0; c.point=0.01;
   c.partialDone=false; c.beDone=false;
   return c;
}

void OnStart()
{
   Print("================ ProfitLock test ================");

   // ---- pure module: the user's exact SELL example -----------------
   // SELL entry 4087.74, risk 19.42 (1R), price 4080.00 -> +0.40R
   // keep 75% -> stop = 4087.74 - 0.75*(7.74) = 4081.935
   STradeContext s = MakeCtx(-1, 4087.74, 19.42, 4080.00, 4107.16);
   Check("[1] SELL lock 75% -> 4081.935",
         Near(CProfitLock::DesiredSL(s, 0.3, 0.75), 4081.935));

   // below trigger -> no change (returns currentSL)
   STradeContext sLow = MakeCtx(-1, 4087.74, 19.42, 4085.00, 4107.16); // +0.14R
   Check("[2] below trigger -> currentSL",
         Near(CProfitLock::DesiredSL(sLow, 0.3, 0.75), 4107.16));

   // keep 100% -> stop sits at current price (locks all profit)
   Check("[3] keep 100% -> price",
         Near(CProfitLock::DesiredSL(s, 0.3, 1.00), 4080.00));

   // keep 0% -> stop sits at entry (pure break-even)
   Check("[4] keep 0% -> entry",
         Near(CProfitLock::DesiredSL(s, 0.3, 0.00), 4087.74));

   // ---- pure module: a LONG ----------------------------------------
   // BUY entry 4000, risk 20, price 4010 -> +0.5R ; keep 80% -> 4008
   STradeContext b = MakeCtx(+1, 4000.0, 20.0, 4010.0, 3980.0);
   Check("[5] BUY lock 80% -> 4008", Near(CProfitLock::DesiredSL(b, 0.3, 0.80), 4008.0));

   STradeContext bLow = MakeCtx(+1, 4000.0, 20.0, 4004.0, 3980.0); // +0.2R
   Check("[6] BUY below trigger -> currentSL",
         Near(CProfitLock::DesiredSL(bLow, 0.3, 0.80), 3980.0));

   // ---- integration through the TradeManager ratchet ---------------
   CTradeManager mgr;

   // profit-lock ON, everything else OFF
   mgr.InitParamsEx(false,1.0,50.0, false,1.0,20, false,1.0,2.0,
                    TRAIL_ATR, 3,60,50, true, 0.3, 75.0);
   STradeAction a1 = mgr.Evaluate(s);
   Check("[7] mgr moves SL to 4081.935", a1.modifySL && Near(a1.newSL, 4081.935));
   Check("[8] reason mentions profit-lock", StringFind(a1.reason, "profit-lock") >= 0);

   // ratchet: an already-tighter stop must NOT be loosened
   STradeContext sTight = MakeCtx(-1, 4087.74, 19.42, 4080.00, 4081.00); // SL already < candidate
   STradeAction a2 = mgr.Evaluate(sTight);
   Check("[9] ratchet won't loosen", !a2.modifySL);

   // OFF by default -> no SL change even while in profit
   CTradeManager mgrOff;
   mgrOff.InitParamsEx(false,1.0,50.0, false,1.0,20, false,1.0,2.0);
   STradeAction a3 = mgrOff.Evaluate(s);
   Check("[10] off by default -> no move", !a3.modifySL);

   // validity guard: keep 150% would put the stop on the wrong side -> rejected
   CTradeManager mgrBad;
   mgrBad.InitParamsEx(false,1.0,50.0, false,1.0,20, false,1.0,2.0,
                       TRAIL_ATR, 3,60,50, true, 0.3, 150.0);
   STradeAction a4 = mgrBad.Evaluate(s);
   Check("[11] invalid (wrong-side) stop rejected", !a4.modifySL);

   PrintFormat("================ RESULT: %d passed, %d failed ================", g_pass, g_fail);
}
