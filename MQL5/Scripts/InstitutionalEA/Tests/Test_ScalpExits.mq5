//+------------------------------------------------------------------+
//| Test_ScalpExits.mq5                                                |
//| InstitutionalEA - synthetic unit tests for ScalpExits (S2)        |
//| REBUILT v1.7.0 - builds STradeContext values directly (from        |
//| TradeManagement\TradeTypes.mqh) rather than separate scalp-only    |
//| parameters, matching the rebuilt ScalpExits.mqh signature.         |
//| Run as a Script (drag onto any chart). Prints PASS/FAIL per case   |
//| and a final tally, matching the project's existing test style.    |
//+------------------------------------------------------------------+
#property script_show_inputs
#include <InstitutionalEA/Scalp/ScalpExits.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string name, const bool condition)
{
   if(condition) { g_pass++; Print("PASS: ", name); }
   else          { g_fail++; Print("FAIL: ", name); }
}

// Helper: build a default STradeContext with sane fill-ins, overridden
// per-case below for the fields each test actually exercises.
STradeContext MakeContext(const int type, const double entry, const double currentPrice,
                           const double initialRisk, const double currentSL,
                           const bool beDone, const double point)
{
   STradeContext c;
   c.ticket         = 1;
   c.symbol         = "XAUUSD";
   c.type           = type;
   c.entry          = entry;
   c.initialRisk    = initialRisk;
   c.currentPrice   = currentPrice;
   c.currentSL      = currentSL;
   c.initialVolume  = 0.03;
   c.currentVolume  = 0.03;
   c.atr            = 0.0;
   c.point          = point;
   c.partialDone    = false;
   c.beDone         = beDone;
   return c;
}

void OnStart()
{
   g_pass = 0; g_fail = 0;
   double point = 0.01; // synthetic XAUUSD-like point size

   CScalpExits exits;
   // time-stop=30min, BE trigger=0.3R, BE buffer=20 points
   exits.Init(30, 0.3, 20);

   //--- Case 1: Long trade, not yet profitable, time-stop elapsed -> force close
   {
      STradeContext c = MakeContext(1, 2000.00, 1999.50, 5.00, 1995.00, false, point);
      STradeAction a = exits.EvaluateScalpExit(c, 31 * 60); // 31 min elapsed
      Check("Case1: time-stop fires (closePortion) when not profitable & elapsed",
            a.closePortion == true);
      Check("Case1: time-stop closes full remaining volume",
            MathAbs(a.closeVolume - c.currentVolume) < 0.0001);
   }

   //--- Case 2: Long trade, profitable, time-stop elapsed -> let it ride
   {
      STradeContext c = MakeContext(1, 2000.00, 2001.00, 5.00, 1995.00, false, point);
      STradeAction a = exits.EvaluateScalpExit(c, 31 * 60);
      Check("Case2: time-stop does NOT fire when profitable, even past elapsed time",
            a.closePortion == false);
   }

   //--- Case 3: Long trade, mid-trade, below BE trigger, before time-stop -> no action
   {
      STradeContext c = MakeContext(1, 2000.00, 2000.50, 5.00, 1995.00, false, point);
      STradeAction a = exits.EvaluateScalpExit(c, 10 * 60);
      // R = 0.50/5.00 = 0.10, below BE trigger of 0.3
      Check("Case3: no SL move and no close mid-trade below BE trigger",
            a.modifySL == false && a.closePortion == false);
   }

   //--- Case 4: Long trade reaches BE trigger (0.3R) -> move SL to breakeven
   {
      STradeContext c = MakeContext(1, 2000.00, 2001.60, 5.00, 1995.00, false, point);
      STradeAction a = exits.EvaluateScalpExit(c, 5 * 60);
      // R = 1.60/5.00 = 0.32 >= 0.3 trigger
      double expectedSL = 2000.00 + 20 * point; // entry + buffer
      Check("Case4: BE fires (modifySL) at/above trigger R for long", a.modifySL == true);
      Check("Case4: BE new_sl = entry + buffer", MathAbs(a.newSL - expectedSL) < 0.0001);
   }

   //--- Case 5: Long trade already at BE (beDone=true) -> should not re-fire
   {
      STradeContext c = MakeContext(1, 2000.00, 2001.60, 5.00, 2000.20, true, point); // beDone=true
      STradeAction a = exits.EvaluateScalpExit(c, 5 * 60);
      Check("Case5: BE does not re-fire once beDone is already true", a.modifySL == false);
   }

   //--- Case 6: Short trade, BE trigger logic mirrors long correctly -------
   {
      STradeContext c = MakeContext(-1, 2000.00, 1998.40, 5.00, 2005.00, false, point);
      STradeAction a = exits.EvaluateScalpExit(c, 5 * 60);
      // R = (2000.00-1998.40)/5.00 = 0.32 >= 0.3 trigger
      double expectedSL = 2000.00 - 20 * point;
      Check("Case6: BE fires for short at trigger R", a.modifySL == true);
      Check("Case6: short BE new_sl = entry - buffer", MathAbs(a.newSL - expectedSL) < 0.0001);
   }

   //--- Case 7: Short trade, time-stop, not profitable -> force close ------
   {
      STradeContext c = MakeContext(-1, 2000.00, 2000.80, 5.00, 2005.00, false, point);
      // price above entry = losing for a short; past 30min time-stop
      STradeAction a = exits.EvaluateScalpExit(c, 35 * 60);
      Check("Case7: short time-stop fires when losing & elapsed", a.closePortion == true);
   }

   //--- Case 8: Invalid risk distance handled defensively, no garbage action
   {
      STradeContext c = MakeContext(1, 2000.00, 2001.00, 0.0, 1995.00, false, point);
      STradeAction a = exits.EvaluateScalpExit(c, 60);
      Check("Case8: zero risk distance produces no action, not a crash",
            a.modifySL == false && a.closePortion == false);
   }

   //--- Case 9: BE never loosens an already-tighter SL (ratchet guarantee) -
   {
      // currentSL is ALREADY better than what BE would compute -> no change
      double alreadyTightSL = 2000.50; // tighter than entry(2000)+buffer(0.20) = 2000.20
      STradeContext c = MakeContext(1, 2000.00, 2001.60, 5.00, alreadyTightSL, false, point);
      STradeAction a = exits.EvaluateScalpExit(c, 5 * 60);
      Check("Case9: BE does not loosen an already-tighter SL", a.modifySL == false);
   }

   Print(StringFormat("=== ScalpExits tests complete: %d passed, %d failed ===", g_pass, g_fail));
}
