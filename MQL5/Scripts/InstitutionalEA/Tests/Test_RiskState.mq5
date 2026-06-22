//+------------------------------------------------------------------+
//|                                                Test_RiskState.mq5 |
//|   Standalone verification of the RiskState drawdown machine.      |
//|   Feeds synthetic equity values (no live account needed) and      |
//|   asserts the resulting tier / locks / permissions.               |
//|                                                                   |
//|   Run: attach this script to any chart and check the Experts log. |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Risk/RiskState.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string label, const bool condition)
{
   if(condition) { g_pass++; PrintFormat("  PASS  %s", label); }
   else          { g_fail++; PrintFormat("  FAIL  %s", label); }
}

void OnStart()
{
   Print("================ RiskState test ================");

   CRiskState rs;
   // explicit thresholds: daily 3%, warn 10%, soft 15%, hard 20%, warn factor 0.5
   rs.InitParams(3.0, 10.0, 15.0, 20.0, 0.5);

   datetime day1 = D'2026.01.05 09:00';
   datetime day2 = D'2026.01.06 09:00';
   datetime day3 = D'2026.01.07 09:00';
   datetime day4 = D'2026.01.08 09:00';

   // NOTE: the drawdown-tier progression is spread across SEPARATE days on
   // purpose. Losing 10%+ within a single day would (correctly) also trip the
   // 3% daily-loss lock, which would mask the "WARNING can still open" check.
   // Advancing the day resets the daily reference so we isolate the tier logic.
   // The daily-loss lock itself is exercised separately in [7]/[8] below.

   // --- start at 10,000: NORMAL ---
   rs.Update(10000.0, 10000.0, day1);
   Print("[1] start 10000 -> ", rs.StateString());
   Check("tier NORMAL",            rs.Tier() == DD_NORMAL);
   Check("can open",               rs.CanOpenNewTrade());
   Check("risk mult 1.0",          MathAbs(rs.RiskMultiplier() - 1.0) < 1e-9);

   // --- day 2, 9,000: dd 10% vs HWM -> WARNING, risk halved, still trades ---
   rs.Update(9000.0, 10000.0, day2);
   Print("[2] equity 9000 -> ", rs.StateString());
   Check("tier WARNING",           rs.Tier() == DD_WARNING);
   Check("can still open",         rs.CanOpenNewTrade());
   Check("risk mult 0.5",          MathAbs(rs.RiskMultiplier() - 0.5) < 1e-9);

   // --- day 3, 8,500: dd 15% -> SOFT lock, no new trades, manage ok ---
   rs.Update(8500.0, 10000.0, day3);
   Print("[3] equity 8500 -> ", rs.StateString());
   Check("tier SOFT",              rs.Tier() == DD_SOFT);
   Check("cannot open",            !rs.CanOpenNewTrade());
   Check("can manage existing",    rs.CanManageExisting());
   Check("not close-all yet",      !rs.CanCloseAll());

   // --- day 4, 8,000: dd 20% -> HARD lock, close all, disable ---
   rs.Update(8000.0, 10000.0, day4);
   Print("[4] equity 8000 -> ", rs.StateString());
   Check("tier HARD",              rs.Tier() == DD_HARD);
   Check("cannot open",            !rs.CanOpenNewTrade());
   Check("cannot manage",          !rs.CanManageExisting());
   Check("close-all triggered",    rs.CanCloseAll());

   // --- recover to 9,800 (same day 4): HARD must stay latched (sticky) ---
   rs.Update(9800.0, 10000.0, day4);
   Print("[5] recover 9800 -> ", rs.StateString());
   Check("HARD stays latched",     rs.Tier() == DD_HARD);
   Check("still close-all",        rs.CanCloseAll());

   // --- manual reset clears the latch ---
   rs.Reset(9800.0, day4);
   rs.Update(9800.0, 10000.0, day4);
   Print("[6] after Reset -> ", rs.StateString());
   Check("back to NORMAL",         rs.Tier() == DD_NORMAL);
   Check("can open again",         rs.CanOpenNewTrade());

   // --- daily loss lock: fresh machine, lose 3% in the day ---
   CRiskState rs2;
   rs2.InitParams(3.0, 10.0, 15.0, 20.0, 0.5);
   rs2.Update(10000.0, 10000.0, day1);     // day start = 10000
   rs2.Update(9700.0, 10000.0, day1);      // -3% on the day
   Print("[7] daily -3% -> ", rs2.StateString());
   Check("daily lock on",          rs2.DailyLock());
   Check("cannot open (daily)",    !rs2.CanOpenNewTrade());
   Check("dd tier still NORMAL",   rs2.Tier() == DD_NORMAL); // dd vs HWM is only 3%

   // --- new day resets the daily lock ---
   rs2.Update(9700.0, 10000.0, day2);
   Print("[8] next day -> ", rs2.StateString());
   Check("daily lock cleared",     !rs2.DailyLock());
   Check("can open next day",      rs2.CanOpenNewTrade());

   PrintFormat("================ RESULT: %d passed, %d failed ================",
               g_pass, g_fail);
}
