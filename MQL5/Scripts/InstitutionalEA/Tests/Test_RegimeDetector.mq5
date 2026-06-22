//+------------------------------------------------------------------+
//|                                           Test_RegimeDetector.mq5 |
//|   Standalone verification of the RegimeDetector hysteresis.       |
//|   Fully synthetic (ADX injected) - no live feed needed.           |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Signal/RegimeDetector.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string label, const bool condition)
{
   if(condition) { g_pass++; PrintFormat("  PASS  %s", label); }
   else          { g_fail++; PrintFormat("  FAIL  %s", label); }
}

void OnStart()
{
   Print("================ RegimeDetector test ================");

   CRegimeDetector rd;
   rd.InitParams(25.0, 20.0); // trend >=25, range <=20, band 20-25

   // --- strong ADX -> TREND ---
   rd.Update(30.0);
   Print("[1] adx 30 -> ", rd.StateString());
   Check("TREND at 30",            rd.IsTrend());

   // --- ADX 22 (inside band) -> holds TREND ---
   rd.Update(22.0);
   Print("[2] adx 22 (band) -> ", rd.StateString());
   Check("holds TREND in band",    rd.IsTrend());

   // --- ADX 18 -> RANGE ---
   rd.Update(18.0);
   Print("[3] adx 18 -> ", rd.StateString());
   Check("RANGE at 18",            rd.IsRange());

   // --- ADX 23 (inside band) -> holds RANGE ---
   rd.Update(23.0);
   Print("[4] adx 23 (band) -> ", rd.StateString());
   Check("holds RANGE in band",    rd.IsRange());

   // --- ADX 26 -> back to TREND ---
   rd.Update(26.0);
   Print("[5] adx 26 -> ", rd.StateString());
   Check("TREND at 26",            rd.IsTrend());

   // --- boundary: exactly 25 -> TREND (>=) ---
   CRegimeDetector b1; b1.InitParams(25.0, 20.0);
   b1.Update(25.0);
   Check("adx exactly 25 -> TREND", b1.IsTrend());

   // --- boundary: exactly 20 -> RANGE (<=) ---
   CRegimeDetector b2; b2.InitParams(25.0, 20.0);
   b2.Update(20.0);
   Check("adx exactly 20 -> RANGE", b2.IsRange());

   // --- starting inside the band from UNKNOWN -> stays UNKNOWN ---
   CRegimeDetector u; u.InitParams(25.0, 20.0);
   u.Update(22.0);
   Print("[6] fresh + adx 22 -> ", u.StateString());
   Check("UNKNOWN holds in band",  u.Regime() == REGIME_UNKNOWN);

   PrintFormat("================ RESULT: %d passed, %d failed ================",
               g_pass, g_fail);
}
