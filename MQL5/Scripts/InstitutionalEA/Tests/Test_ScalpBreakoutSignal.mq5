//+------------------------------------------------------------------+
//| Test_ScalpBreakoutSignal.mq5                                       |
//| InstitutionalEA - synthetic unit tests for ScalpBreakoutSignal(S3)|
//| Run as a Script. Drives the class with a fabricated time/price    |
//| sequence so no live session timing is required to validate logic. |
//+------------------------------------------------------------------+
#property script_show_inputs
#include <InstitutionalEA/Scalp/ScalpBreakoutSignal.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string name, const bool condition)
{
   if(condition) { g_pass++; Print("PASS: ", name); }
   else          { g_fail++; Print("FAIL: ", name); }
}

// Helper: build a datetime for a synthetic "day" at a given H:M, so tests
// don't depend on the actual current date.
datetime SynthDay(const int dayOffset, const int hour, const int minute)
{
   datetime base = D'2026.01.05 00:00:00'; // arbitrary fixed Monday
   return base + dayOffset * 86400 + hour * 3600 + minute * 60;
}

void OnStart()
{
   g_pass = 0; g_fail = 0;

   //--- Case 1: Range builds correctly over 15 minutes, then locks -------
   {
      CScalpBreakoutSignal sig;
      // London only, bell at 09:00 server time, 15-minute range window
      sig.Init(true, false, 9, 0, 13, 30, 15);

      // Feed ticks across the range window: 09:00 to 09:15
      sig.UpdateRange(SynthDay(0, 9, 0),  2000.00, 2000.10);
      sig.UpdateRange(SynthDay(0, 9, 5),  2002.00, 2002.10); // new high
      sig.UpdateRange(SynthDay(0, 9, 10), 1998.00, 1998.10); // new low
      sig.UpdateRange(SynthDay(0, 9, 14), 2001.00, 2001.10);

      Check("Case1: range not yet built before window closes",
            !sig.IsRangeBuilt(SCALP_SESSION_LONDON));

      // Push time past the 15-minute window
      sig.UpdateRange(SynthDay(0, 9, 16), 2001.50, 2001.60);

      Check("Case1: range built after window closes", sig.IsRangeBuilt(SCALP_SESSION_LONDON));
      Check("Case1: range high captured correctly",
            MathAbs(sig.GetRangeHigh(SCALP_SESSION_LONDON) - 2002.05) < 0.01);
      Check("Case1: range low captured correctly",
            MathAbs(sig.GetRangeLow(SCALP_SESSION_LONDON) - 1998.05) < 0.01);
   }

   //--- Case 2: Long breakout fires when price > range high AND trend up --
   {
      CScalpBreakoutSignal sig;
      sig.Init(true, false, 9, 0, 13, 30, 15);
      sig.UpdateRange(SynthDay(1, 9, 0), 2000.00, 2000.10);
      sig.UpdateRange(SynthDay(1, 9, 10), 2002.00, 2002.10);
      sig.UpdateRange(SynthDay(1, 9, 16), 2002.00, 2002.10); // close range, high=2002.10

      ENUM_SCALP_SESSION firedSession;
      ENUM_SCALP_SIGNAL result = sig.EvaluateSignal(SynthDay(1, 9, 20), 2003.00, 2003.10,
                                                     true, false, firedSession);
      Check("Case2: long breakout fires above range high with bullish trend",
            result == SCALP_SIGNAL_LONG);
      Check("Case2: fired session is London", firedSession == SCALP_SESSION_LONDON);
   }

   //--- Case 3: Breakout in correct direction but AGAINST trend -> filtered out
   {
      CScalpBreakoutSignal sig;
      sig.Init(true, false, 9, 0, 13, 30, 15);
      sig.UpdateRange(SynthDay(2, 9, 0), 2000.00, 2000.10);
      sig.UpdateRange(SynthDay(2, 9, 10), 2002.00, 2002.10);
      sig.UpdateRange(SynthDay(2, 9, 16), 2002.00, 2002.10);

      ENUM_SCALP_SESSION firedSession;
      // Price breaks above range high, but higher-TF trend is bearish (not bullish)
      ENUM_SCALP_SIGNAL result = sig.EvaluateSignal(SynthDay(2, 9, 20), 2003.00, 2003.10,
                                                     false, true, firedSession);
      Check("Case3: long breakout filtered out when trend is bearish",
            result == SCALP_SIGNAL_NONE);
   }

   //--- Case 4: Short breakout fires when price < range low AND trend down -
   {
      CScalpBreakoutSignal sig;
      sig.Init(true, false, 9, 0, 13, 30, 15);
      sig.UpdateRange(SynthDay(3, 9, 0), 2000.00, 2000.10);
      sig.UpdateRange(SynthDay(3, 9, 10), 1998.00, 1998.10);
      sig.UpdateRange(SynthDay(3, 9, 16), 1998.00, 1998.10); // close range, low=1998.00

      ENUM_SCALP_SESSION firedSession;
      ENUM_SCALP_SIGNAL result = sig.EvaluateSignal(SynthDay(3, 9, 20), 1996.90, 1997.00,
                                                     false, true, firedSession);
      Check("Case4: short breakout fires below range low with bearish trend",
            result == SCALP_SIGNAL_SHORT);
   }

   //--- Case 5: One-shot per session - after MarkSessionConsumed, no re-fire
   {
      CScalpBreakoutSignal sig;
      sig.Init(true, false, 9, 0, 13, 30, 15);
      sig.UpdateRange(SynthDay(4, 9, 0), 2000.00, 2000.10);
      sig.UpdateRange(SynthDay(4, 9, 10), 2002.00, 2002.10);
      sig.UpdateRange(SynthDay(4, 9, 16), 2002.00, 2002.10);

      ENUM_SCALP_SESSION firedSession;
      ENUM_SCALP_SIGNAL first = sig.EvaluateSignal(SynthDay(4, 9, 20), 2003.00, 2003.10,
                                                    true, false, firedSession);
      Check("Case5: first breakout fires", first == SCALP_SIGNAL_LONG);

      sig.MarkSessionConsumed(SCALP_SESSION_LONDON);

      ENUM_SCALP_SIGNAL second = sig.EvaluateSignal(SynthDay(4, 9, 25), 2004.00, 2004.10,
                                                     true, false, firedSession);
      Check("Case5: no re-fire after MarkSessionConsumed same session",
            second == SCALP_SIGNAL_NONE);
   }

   //--- Case 6: New day resets the session (re-arms + rebuilds range) ------
   {
      CScalpBreakoutSignal sig;
      sig.Init(true, false, 9, 0, 13, 30, 15);
      sig.UpdateRange(SynthDay(5, 9, 0), 2000.00, 2000.10);
      sig.UpdateRange(SynthDay(5, 9, 10), 2002.00, 2002.10);
      sig.UpdateRange(SynthDay(5, 9, 16), 2002.00, 2002.10);
      sig.MarkSessionConsumed(SCALP_SESSION_LONDON);

      // Next day: feed a fresh range window
      sig.UpdateRange(SynthDay(6, 9, 0), 2010.00, 2010.10);
      sig.UpdateRange(SynthDay(6, 9, 10), 2012.00, 2012.10);
      sig.UpdateRange(SynthDay(6, 9, 16), 2012.00, 2012.10);

      ENUM_SCALP_SESSION firedSession;
      ENUM_SCALP_SIGNAL result = sig.EvaluateSignal(SynthDay(6, 9, 20), 2013.00, 2013.10,
                                                     true, false, firedSession);
      Check("Case6: new day re-arms session and uses fresh range", result == SCALP_SIGNAL_LONG);
   }

   //--- Case 7: Disabled session never fires ------------------------------
   {
      CScalpBreakoutSignal sig;
      sig.Init(false, true, 9, 0, 13, 30, 15); // London disabled, NY enabled
      sig.UpdateRange(SynthDay(7, 9, 0), 2000.00, 2000.10);
      sig.UpdateRange(SynthDay(7, 9, 10), 2002.00, 2002.10);
      sig.UpdateRange(SynthDay(7, 9, 16), 2002.00, 2002.10);

      ENUM_SCALP_SESSION firedSession;
      ENUM_SCALP_SIGNAL result = sig.EvaluateSignal(SynthDay(7, 9, 20), 2003.00, 2003.10,
                                                     true, false, firedSession);
      Check("Case7: disabled London session does not fire even on valid breakout",
            result == SCALP_SIGNAL_NONE);
   }

   //--- Case 8: No clear trend (both flags false) -> no breakout taken -----
   {
      CScalpBreakoutSignal sig;
      sig.Init(true, false, 9, 0, 13, 30, 15);
      sig.UpdateRange(SynthDay(8, 9, 0), 2000.00, 2000.10);
      sig.UpdateRange(SynthDay(8, 9, 10), 2002.00, 2002.10);
      sig.UpdateRange(SynthDay(8, 9, 16), 2002.00, 2002.10);

      ENUM_SCALP_SESSION firedSession;
      ENUM_SCALP_SIGNAL result = sig.EvaluateSignal(SynthDay(8, 9, 20), 2003.00, 2003.10,
                                                     false, false, firedSession); // no clear trend
      Check("Case8: ambiguous/no trend bias takes no breakout", result == SCALP_SIGNAL_NONE);
   }

   Print(StringFormat("=== ScalpBreakoutSignal tests complete: %d passed, %d failed ===", g_pass, g_fail));
}
