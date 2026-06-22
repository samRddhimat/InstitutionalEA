//+------------------------------------------------------------------+
//|                                             Test_SessionState.mq5 |
//|   Standalone verification of the SessionState time logic.         |
//|   Fully synthetic (server time injected) - no live feed needed.   |
//|                                                                   |
//|   Calendar anchors (verified by day_of_week in the output):       |
//|     2026.01.05 = Monday    2026.01.02 = Friday                    |
//|     2026.01.03 = Saturday  2026.01.04 = Sunday                    |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Session/SessionState.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string label, const bool condition)
{
   if(condition) { g_pass++; PrintFormat("  PASS  %s", label); }
   else          { g_fail++; PrintFormat("  FAIL  %s", label); }
}

void Show(CSessionState &s, const string tag, const datetime t)
{
   MqlDateTime st; TimeToStruct(t, st);
   PrintFormat("  %s dow=%d %02d:%02d -> %s",
               tag, st.day_of_week, st.hour, st.min, s.ReasonString());
}

void OnStart()
{
   Print("================ SessionState test ================");

   CSessionState s;
   // use=true, blockLowLiq=true, lowliq 21:00-23:00, blockFri=true cut 20,
   // blockSun=true open 23
   s.InitParamsEx(true, true, 21, 0, 23, 0, true, 20, true, 23);

   // --- Monday mid-session: OPEN ---
   datetime monOpen = D'2026.01.05 10:00:00';
   s.IsOpen(monOpen); Show(s, "[1] Mon 10:00", monOpen);
   Check("Mon 10:00 OPEN",            s.IsOpen(monOpen));

   // --- low-liquidity window boundaries (start inclusive, end exclusive) ---
   datetime monLowStart = D'2026.01.05 21:00:00';
   s.IsOpen(monLowStart); Show(s, "[2] Mon 21:00", monLowStart);
   Check("Mon 21:00 CLOSED (low-liq)", !s.IsOpen(monLowStart));
   Check("reason LOW_LIQUIDITY",       s.LastReason() == SR_LOW_LIQUIDITY);

   datetime monMid = D'2026.01.05 22:30:00';
   Check("Mon 22:30 CLOSED (low-liq)", !s.IsOpen(monMid));

   datetime monLowEnd = D'2026.01.05 23:00:00';
   s.IsOpen(monLowEnd); Show(s, "[3] Mon 23:00", monLowEnd);
   Check("Mon 23:00 OPEN (end excl.)", s.IsOpen(monLowEnd));

   // --- Friday cutoff ---
   datetime friEarly = D'2026.01.02 19:00:00';
   Check("Fri 19:00 OPEN",            s.IsOpen(friEarly));
   datetime friLate = D'2026.01.02 20:30:00';
   s.IsOpen(friLate); Show(s, "[4] Fri 20:30", friLate);
   Check("Fri 20:30 CLOSED (late)",   !s.IsOpen(friLate));
   Check("reason FRIDAY_LATE",        s.LastReason() == SR_FRIDAY_LATE);

   // --- Saturday always closed ---
   datetime sat = D'2026.01.03 12:00:00';
   s.IsOpen(sat); Show(s, "[5] Sat 12:00", sat);
   Check("Sat CLOSED",                !s.IsOpen(sat));
   Check("reason WEEKEND",            s.LastReason() == SR_WEEKEND);

   // --- Sunday before/after open hour ---
   datetime sunEarly = D'2026.01.04 22:00:00';
   s.IsOpen(sunEarly); Show(s, "[6] Sun 22:00", sunEarly);
   Check("Sun 22:00 CLOSED (early)",  !s.IsOpen(sunEarly));
   Check("reason SUNDAY_EARLY",       s.LastReason() == SR_SUNDAY_EARLY);
   datetime sunOpen = D'2026.01.04 23:30:00';
   s.IsOpen(sunOpen); Show(s, "[7] Sun 23:30", sunOpen);
   Check("Sun 23:30 OPEN",            s.IsOpen(sunOpen));

   // --- master switch off -> always OPEN, even Saturday ---
   CSessionState s2;
   s2.InitParamsEx(false, true, 21, 0, 23, 0, true, 20, true, 23);
   Check("filter off -> Sat OPEN",    s2.IsOpen(sat));

   // --- wrap-around low-liquidity window (23:00 -> 01:00) ---
   CSessionState s3;
   s3.InitParamsEx(true, true, 23, 0, 1, 0, false, 20, false, 23);
   datetime wrapA = D'2026.01.05 23:30:00'; // inside, after start
   datetime wrapB = D'2026.01.05 00:30:00'; // inside, before end (early Monday)
   datetime wrapC = D'2026.01.05 12:00:00'; // outside
   Check("wrap 23:30 CLOSED",         !s3.IsOpen(wrapA));
   Check("wrap 00:30 CLOSED",         !s3.IsOpen(wrapB));
   Check("wrap 12:00 OPEN",           s3.IsOpen(wrapC));

   PrintFormat("================ RESULT: %d passed, %d failed ================",
               g_pass, g_fail);
}
