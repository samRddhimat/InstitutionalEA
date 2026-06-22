//+------------------------------------------------------------------+
//|                                          Test_TradeManagement.mq5 |
//|   Drives a synthetic position through its lifecycle and asserts   |
//|   the partial / break-even / trailing sequence and the SL ratchet.|
//|   Fully synthetic - no live feed needed.                          |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/TradeManagement/TradeManager.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string label, const bool condition)
{
   if(condition) { g_pass++; PrintFormat("  PASS  %s", label); }
   else          { g_fail++; PrintFormat("  FAIL  %s", label); }
}

bool Near(const double a, const double b) { return MathAbs(a - b) < 1e-6; }

void OnStart()
{
   Print("================ TradeManagement test ================");

   CTradeManager mgr;
   // partial @1R 50%, BE @1R buffer 20pts, trail start 1R atr*2
   mgr.InitParamsEx(true, 1.0, 50.0, true, 1.0, 20, true, 1.0, 2.0);

   // --- LONG lifecycle ---
   // entry 100, initial stop 98 -> 1R = 2.0 ; atr 1.0 ; point 0.01 (buffer 0.20)
   STradeContext c;
   c.ticket = 1; c.type = +1; c.entry = 100.0; c.initialRisk = 2.0;
   c.initialVolume = 1.0; c.currentVolume = 1.0; c.atr = 1.0; c.point = 0.01;
   c.partialDone = false; c.beDone = false;

   // [1] price 100.5 -> +0.25R : nothing happens
   c.currentPrice = 100.5; c.currentSL = 98.0;
   STradeAction a1 = mgr.Evaluate(c);
   PrintFormat("[1] +0.25R -> close=%s modifySL=%s (%s)",
               (a1.closePortion?"Y":"n"), (a1.modifySL?"Y":"n"), a1.reason);
   Check("no partial early",      !a1.closePortion);
   Check("no SL move early",      !a1.modifySL);

   // [2] price 102 -> +1.0R : partial 50% + BE to 100.20
   c.currentPrice = 102.0; c.currentSL = 98.0;
   STradeAction a2 = mgr.Evaluate(c);
   PrintFormat("[2] +1.0R -> close=%s vol=%.2f modifySL=%s newSL=%.2f (%s)",
               (a2.closePortion?"Y":"n"), a2.closeVolume,
               (a2.modifySL?"Y":"n"), a2.newSL, a2.reason);
   Check("partial fires",         a2.closePortion);
   Check("partial vol 0.50",      Near(a2.closeVolume, 0.50));
   Check("SL moves",              a2.modifySL);
   Check("SL to BE 100.20",       Near(a2.newSL, 100.20));

   // apply: partial done, SL now 100.20, volume halved
   c.partialDone = true; c.beDone = true; c.currentVolume = 0.50; c.currentSL = 100.20;

   // [3] price 103 -> +1.5R : no more partial; trail to 103-2 = 101.00
   c.currentPrice = 103.0;
   STradeAction a3 = mgr.Evaluate(c);
   PrintFormat("[3] +1.5R -> close=%s modifySL=%s newSL=%.2f (%s)",
               (a3.closePortion?"Y":"n"), (a3.modifySL?"Y":"n"), a3.newSL, a3.reason);
   Check("no second partial",     !a3.closePortion);
   Check("trail to 101.00",       a3.modifySL && Near(a3.newSL, 101.00));

   c.currentSL = 101.00;

   // [4] price pulls back to 102.5 : trail would be 100.50 -> NO loosening (ratchet)
   c.currentPrice = 102.5;
   STradeAction a4 = mgr.Evaluate(c);
   PrintFormat("[4] pullback -> modifySL=%s (%s)", (a4.modifySL?"Y":"n"), a4.reason);
   Check("ratchet holds (no loosen)", !a4.modifySL);

   // [5] price 104 -> trail to 102.00 (tighter) -> moves
   c.currentPrice = 104.0;
   STradeAction a5 = mgr.Evaluate(c);
   PrintFormat("[5] +2.0R -> modifySL=%s newSL=%.2f (%s)",
               (a5.modifySL?"Y":"n"), a5.newSL, a5.reason);
   Check("trail tightens to 102.00", a5.modifySL && Near(a5.newSL, 102.00));

   // --- SHORT mirror: entry 100, initial stop 102 -> 1R = 2.0 ---
   Print("-- short mirror --");
   STradeContext s;
   s.ticket = 2; s.type = -1; s.entry = 100.0; s.initialRisk = 2.0;
   s.initialVolume = 1.0; s.currentVolume = 1.0; s.atr = 1.0; s.point = 0.01;
   s.partialDone = false; s.beDone = false;
   s.currentPrice = 98.0; s.currentSL = 102.0;  // +1.0R
   STradeAction sa = mgr.Evaluate(s);
   PrintFormat("[6] short +1.0R -> close=%s vol=%.2f modifySL=%s newSL=%.2f (%s)",
               (sa.closePortion?"Y":"n"), sa.closeVolume,
               (sa.modifySL?"Y":"n"), sa.newSL, sa.reason);
   Check("short partial 0.50",    sa.closePortion && Near(sa.closeVolume, 0.50));
   Check("short BE to 99.80",     sa.modifySL && Near(sa.newSL, 99.80));

   PrintFormat("================ RESULT: %d passed, %d failed ================",
               g_pass, g_fail);
}
