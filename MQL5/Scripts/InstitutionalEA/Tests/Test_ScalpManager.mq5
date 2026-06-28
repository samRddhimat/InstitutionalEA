//+------------------------------------------------------------------+
//| Test_ScalpManager.mq5                                              |
//| InstitutionalEA - synthetic unit tests for ScalpManager (S4)      |
//| REBUILT v1.7.0 - EvaluateEntry now returns 'type' (+1/-1) instead   |
//| of 'isLong' (bool); EvaluateManage now takes an STradeContext and   |
//| returns an STradeAction, matching ScalpExits.mqh's rebuilt          |
//| signature. Validates entry-request construction (SL/TP from range) |
//| and manage-request pass-through, using synthetic inputs only.       |
//+------------------------------------------------------------------+
#property script_show_inputs
#include <InstitutionalEA/Scalp/ScalpManager.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string name, const bool condition)
{
   if(condition) { g_pass++; Print("PASS: ", name); }
   else          { g_fail++; Print("FAIL: ", name); }
}

datetime SynthDay(const int dayOffset, const int hour, const int minute)
{
   datetime base = D'2026.01.05 00:00:00';
   return base + dayOffset * 86400 + hour * 3600 + minute * 60;
}

STradeContext MakeContext(const ulong ticket, const int type, const double entry,
                           const double currentPrice, const double initialRisk,
                           const double currentSL, const bool beDone, const double point)
{
   STradeContext c;
   c.ticket         = ticket;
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
   double point = 0.01;

   CScalpManager mgr;
   // London bell 09:00, NY bell 13:30, 15-min range, TP=1.0R, time-stop=30min,
   // BE@0.3R, BE buffer=20pts, magic base=990000, range SL buffer=10pts
   mgr.Init(true, true, 9, 0, 13, 30, 15,
            1.0, 30, 0.3, 20, 990000, 10);

   //--- Case 1: No signal yet (range not built) -> no entry request -------
   {
      mgr.UpdateRange(SynthDay(0, 9, 5), 2000.00, 2000.10);
      ScalpEntryRequest req = mgr.EvaluateEntry(SynthDay(0, 9, 5), 2000.00, 2000.10,
                                                 true, false, point);
      Check("Case1: no entry request while range still building", !req.hasRequest);
   }

   //--- Case 2: Long breakout produces a correctly-built entry request ----
   {
      CScalpManager mgr2;
      mgr2.Init(true, true, 9, 0, 13, 30, 15, 1.0, 30, 0.3, 20, 990000, 10);

      mgr2.UpdateRange(SynthDay(1, 9, 0),  2000.00, 2000.10);
      mgr2.UpdateRange(SynthDay(1, 9, 10), 2002.00, 2002.10); // range high ~2002.10
      mgr2.UpdateRange(SynthDay(1, 9, 5),  1998.00, 1998.10); // range low (mid ~1998.05)
      mgr2.UpdateRange(SynthDay(1, 9, 16), 2002.00, 2002.10); // close range

      ScalpEntryRequest req = mgr2.EvaluateEntry(SynthDay(1, 9, 20), 2003.00, 2003.10,
                                                  true, false, point);

      Check("Case2: entry request produced on valid long breakout", req.hasRequest);
      Check("Case2: entry type is long (+1)", req.type == 1);
      Check("Case2: entry price ref uses ask", MathAbs(req.entryPriceRef - 2003.10) < 0.0001);

      // Range low is stored as the MID price ((bid+ask)/2) at 09:05:
      // (1998.00 + 1998.10) / 2 = 1998.05. SL = rangeLow - buffer =
      // 1998.05 - (10*0.01) = 1997.95.
      Check("Case2: SL placed below range low minus buffer",
            MathAbs(req.stopLossPrice - 1997.95) < 0.001);

      // TP should be entry + 1.0R where R = entry - SL
      double expectedRisk = req.entryPriceRef - req.stopLossPrice;
      double expectedTP   = req.entryPriceRef + expectedRisk * 1.0;
      Check("Case2: TP computed at 1.0R from entry", MathAbs(req.takeProfitPrice - expectedTP) < 0.01);

      Check("Case2: magic number offset for London session",
            req.magicNumber == 990000 + (int)SCALP_SESSION_LONDON);
      Check("Case2: comment tags London session", StringFind(req.comment, "LDN") >= 0);
   }

   //--- Case 3: After OnEntryFilled, session does not re-fire --------------
   {
      CScalpManager mgr3;
      mgr3.Init(true, true, 9, 0, 13, 30, 15, 1.0, 30, 0.3, 20, 990000, 10);

      mgr3.UpdateRange(SynthDay(2, 9, 0),  2000.00, 2000.10);
      mgr3.UpdateRange(SynthDay(2, 9, 10), 2002.00, 2002.10);
      mgr3.UpdateRange(SynthDay(2, 9, 16), 2002.00, 2002.10);

      ScalpEntryRequest req1 = mgr3.EvaluateEntry(SynthDay(2, 9, 20), 2003.00, 2003.10, true, false, point);
      Check("Case3: first entry fires", req1.hasRequest);

      mgr3.OnEntryFilled(req1.session);

      ScalpEntryRequest req2 = mgr3.EvaluateEntry(SynthDay(2, 9, 25), 2004.00, 2004.10, true, false, point);
      Check("Case3: no second entry after OnEntryFilled for same session", !req2.hasRequest);
   }

   //--- Case 4: EvaluateManage (via STradeContext) passes through time-stop
   {
      STradeContext c = MakeContext(12345, 1, 2000.00, 1999.50, 5.00, 1995.00, false, point);
      STradeAction a = mgr.EvaluateManage(c, 31 * 60); // 31 min elapsed, not profitable
      Check("Case4: manage produces a close action for losing/elapsed ticket", a.closePortion);
   }

   //--- Case 5: EvaluateManage returns no action for a healthy mid-trade ---
   {
      STradeContext c = MakeContext(67890, 1, 2000.00, 2000.50, 5.00, 1995.00, false, point);
      STradeAction a = mgr.EvaluateManage(c, 5 * 60); // small move, below BE trigger
      Check("Case5: no manage action mid-trade below thresholds",
            !a.modifySL && !a.closePortion);
   }

   //--- Case 6: Short breakout produces correctly mirrored entry request ---
   {
      CScalpManager mgr6;
      mgr6.Init(true, true, 9, 0, 13, 30, 15, 1.0, 30, 0.3, 20, 990000, 10);

      mgr6.UpdateRange(SynthDay(3, 9, 0),  2000.00, 2000.10);
      mgr6.UpdateRange(SynthDay(3, 9, 10), 1998.00, 1998.10); // range low (mid ~1998.05)
      mgr6.UpdateRange(SynthDay(3, 9, 16), 1998.00, 1998.10);

      ScalpEntryRequest req = mgr6.EvaluateEntry(SynthDay(3, 9, 20), 1996.90, 1997.00,
                                                  false, true, point); // trend down
      Check("Case6: short entry request produced", req.hasRequest);
      Check("Case6: entry type is short (-1)", req.type == -1);
      Check("Case6: short magic offset for London", req.magicNumber == 990000 + (int)SCALP_SESSION_LONDON);
   }

   Print(StringFormat("=== ScalpManager tests complete: %d passed, %d failed ===", g_pass, g_fail));
}
