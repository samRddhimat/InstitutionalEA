//+------------------------------------------------------------------+
//|                                              Test_MarketState.mq5 |
//|   Standalone verification of the MarketState cooldown machine.    |
//|   Fully synthetic (ratios + time injected) - no live feed needed. |
//|                                                                   |
//|   Run: attach to any chart, read the Experts log.                 |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Market/MarketState.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string label, const bool condition)
{
   if(condition) { g_pass++; PrintFormat("  PASS  %s", label); }
   else          { g_fail++; PrintFormat("  FAIL  %s", label); }
}

// calm metrics helper: atr=1, spread=1, candle=1, no slip, no news
void Calm(CMarketState &ms, const datetime now)
{
   ms.Update(1.0, 1.0, 1.0, false, false, now);
}

void OnStart()
{
   Print("================ MarketState test ================");

   // explicit thresholds: maxATR 2.5, maxSpread 2.5, maxCandle 3.0,
   //                      reArmATR 1.5, reArmSpread 1.5, reArmCandle 2.0,
   //                      cooldown 1800s, news cooldown 3600s
   CMarketState ms;
   ms.InitParams(2.5, 2.5, 3.0, 1.5, 1.5, 2.0, 1800, 3600);

   datetime t = D'2026.01.05 12:00:00';

   // --- start NORMAL ---
   Calm(ms, t);
   Print("[1] calm start -> ", ms.StateString());
   Check("starts NORMAL",            ms.CanEnter());

   // --- ATR spike 3.0 (> 2.5) -> COOLDOWN / VOL_SPIKE ---
   ms.Update(3.0, 1.0, 1.0, false, false, t);
   Print("[2] ATR 3.0 -> ", ms.StateString());
   Check("cooldown entered",         !ms.CanEnter());
   Check("reason VOL_SPIKE",         ms.Reason() == CR_VOL_SPIKE);

   // --- 10 min later, ATR calmed to 1.0 but timer NOT expired -> stay cooldown ---
   t += 600;
   Calm(ms, t);
   Print("[3] +10min, calm, timer live -> ", ms.StateString());
   Check("still cooldown (timer)",   !ms.CanEnter());

   // --- past 30 min total, still calm -> clears to NORMAL ---
   t += 1300; // now 31m40s after the spike
   Calm(ms, t);
   Print("[4] +~31min, calm -> ", ms.StateString());
   Check("cleared to NORMAL",        ms.CanEnter());
   Check("reason cleared",           ms.Reason() == CR_NONE);

   // --- HYSTERESIS: spike again, let timer expire, but hold ratio in the
   //     band between re-arm(1.5) and trigger(2.5). Must NOT clear. ---
   ms.Update(3.0, 1.0, 1.0, false, false, t);   // re-trigger
   Print("[5] re-spike ATR 3.0 -> ", ms.StateString());
   Check("cooldown again",           !ms.CanEnter());

   t += 2000; // well past 30 min
   ms.Update(2.0, 1.0, 1.0, false, false, t);   // 2.0 is between 1.5 and 2.5
   Print("[6] timer expired but ATR 2.0 (in band) -> ", ms.StateString());
   Check("held by hysteresis",       !ms.CanEnter());

   // --- now drop below re-arm 1.5 -> clears ---
   ms.Update(1.4, 1.0, 1.0, false, false, t);
   Print("[7] ATR 1.4 (< re-arm) -> ", ms.StateString());
   Check("clears below re-arm",      ms.CanEnter());

   // --- NEWS uses the longer 60-min cooldown ---
   CMarketState ms2;
   ms2.InitParams(2.5, 2.5, 3.0, 1.5, 1.5, 2.0, 1800, 3600);
   datetime n = D'2026.02.02 13:00:00';
   Calm(ms2, n);
   ms2.Update(1.0, 1.0, 1.0, false, true, n);   // news active
   Print("[8] news active -> ", ms2.StateString());
   Check("cooldown / NEWS",          !ms2.CanEnter() && ms2.Reason() == CR_NEWS);

   n += 2400; // +40 min: past generic 30m but inside news 60m
   Calm(ms2, n);
   Print("[9] +40min (news 60m) -> ", ms2.StateString());
   Check("still cooldown (news 60m)", !ms2.CanEnter());

   n += 1300; // ~+61.7 min total, calm
   Calm(ms2, n);
   Print("[10] +~62min -> ", ms2.StateString());
   Check("news cooldown cleared",    ms2.CanEnter());

   // --- reason priority: news outranks a simultaneous spread anomaly ---
   CMarketState ms3;
   ms3.InitParams(2.5, 2.5, 3.0, 1.5, 1.5, 2.0, 1800, 3600);
   datetime p = D'2026.03.03 09:00:00';
   ms3.Update(1.0, 3.0, 1.0, false, true, p);   // spread spike AND news
   Print("[11] spread 3.0 + news -> ", ms3.StateString());
   Check("news wins priority",       ms3.Reason() == CR_NEWS);

   // --- slippage shock flag triggers cooldown ---
   CMarketState ms4;
   ms4.InitParams(2.5, 2.5, 3.0, 1.5, 1.5, 2.0, 1800, 3600);
   datetime s = D'2026.04.04 09:00:00';
   ms4.Update(1.0, 1.0, 1.0, true, false, s);
   Print("[12] slippage shock -> ", ms4.StateString());
   Check("cooldown / SLIPPAGE",      !ms4.CanEnter() && ms4.Reason() == CR_SLIPPAGE);

   PrintFormat("================ RESULT: %d passed, %d failed ================",
               g_pass, g_fail);
}
