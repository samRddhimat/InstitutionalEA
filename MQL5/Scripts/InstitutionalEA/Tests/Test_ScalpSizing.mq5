//+------------------------------------------------------------------+
//| Test_ScalpSizing.mq5                                               |
//| InstitutionalEA - synthetic unit tests for ScalpSizing             |
//| Run as a Script (drag onto any chart). Prints PASS/FAIL per case   |
//| and a final tally, matching the project's existing test style.    |
//+------------------------------------------------------------------+
#property script_show_inputs
#include <InstitutionalEA/Scalp/ScalpSizing.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string name, const bool condition)
{
   if(condition) { g_pass++; Print("PASS: ", name); }
   else          { g_fail++; Print("FAIL: ", name); }
}

ScalpSizingMarketInfo MakeMarket(const double equity, const double tickValue,
                                  const double tickSize, const double volStep,
                                  const double volMin, const double volMax)
{
   ScalpSizingMarketInfo m;
   m.accountEquity = equity;
   m.tickValue     = tickValue;
   m.tickSize      = tickSize;
   m.volumeStep    = volStep;
   m.volumeMin     = volMin;
   m.volumeMax     = volMax;
   return m;
}

void OnStart()
{
   g_pass = 0; g_fail = 0;

   //--- Case 1: Fixed-lot mode returns exactly the fixed lot, no caps hit -
   {
      CScalpSizing sizing;
      // fixed lot=0.05, maxLot=0.1, maxSymbolRiskPct unused in fixed mode
      sizing.Init(SCALP_SIZE_FIXED_LOT, 0.05, 1.0, 0.1, 2.0);

      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);
      // entry=2000, SL=1995 (5.00 distance), no exposure used yet, cap huge
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 0.0, 1000000.0);

      Check("Case1: fixed-lot mode returns the configured fixed lot",
            MathAbs(r.lots - 0.05) < 0.0001);
      Check("Case1: limiting factor is 'mode' (nothing else constrained it)",
            r.limitingFactor == "mode");
   }

   //--- Case 2: Fixed-lot mode, but InpScalpMaxLot caps it lower -----------
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_FIXED_LOT, 0.05, 1.0, 0.03, 2.0); // maxLot=0.03 < fixedLot=0.05
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 0.0, 1000000.0);

      Check("Case2: max_lot caps fixed-lot mode when smaller", MathAbs(r.lots - 0.03) < 0.0001);
      Check("Case2: limiting factor is 'max_lot'", r.limitingFactor == "max_lot");
   }

   //--- Case 3: Risk-pct mode computes a sane lot size from equity/SL -----
   {
      CScalpSizing sizing;
      // riskPct=1.0%, maxLot huge so it doesn't interfere
      sizing.Init(SCALP_SIZE_RISK_PCT, 0.01, 1.0, 50.0, 2.0);

      // equity=10000, risk 1% = $100. SL distance = 5.00 price units.
      // tickSize=0.01, tickValue=1.0 -> ticksInSL = 5.00/0.01 = 500 ticks
      // lossPerLot = 500 * 1.0 = $500/lot. modeBasedLots = 100/500 = 0.20
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 0.0, 1000000.0);

      Check("Case3: risk-pct mode computes expected lot size",
            MathAbs(r.modeBasedLots - 0.20) < 0.001);
   }

   //--- Case 4: Combined exposure cap reduces lot size below mode's request
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_FIXED_LOT, 1.0, 1.0, 50.0, 2.0); // wants 1.0 lot, maxLot huge
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);

      // maxAllowedExposure = 1000 (some unit), combinedSymbolExposure
      // already at 900 (e.g. trend/range opened a position this tick) ->
      // remaining = 100. exposureCapLots = 100 / entryPrice(2000) = 0.05
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 900.0, 1000.0);

      Check("Case4: exposure cap correctly limits below the requested fixed lot",
            r.lots < 1.0);
      Check("Case4: limiting factor is 'exposure_cap'", r.limitingFactor == "exposure_cap");
   }

   //--- Case 5: Combined exposure ALREADY exceeds the cap -> zero capacity
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_FIXED_LOT, 0.05, 1.0, 50.0, 2.0);
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);

      // combinedSymbolExposure (1200) already exceeds maxAllowedExposure (1000)
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 1200.0, 1000.0);

      Check("Case5: zero remaining capacity produces zero lots (first-come-first-served)",
            MathAbs(r.lots - 0.0) < 0.0001);
   }

   //--- Case 6: Rounding down to volume step, never up ----------------------
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_FIXED_LOT, 0.0734, 1.0, 50.0, 2.0); // odd number, step=0.01
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 0.0, 1000000.0);

      // 0.0734 should round DOWN to 0.07, never up to 0.08
      Check("Case6: lot size rounds down to volume step", MathAbs(r.lots - 0.07) < 0.0001);
   }

   //--- Case 7: Below broker minimum volume -> zero, not a clamped-up min --
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_FIXED_LOT, 0.005, 1.0, 50.0, 2.0); // below volMin=0.01
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 0.0, 1000000.0);

      Check("Case7: lot size below broker minimum produces zero (no trade), not clamped up",
            MathAbs(r.lots - 0.0) < 0.0001);
   }

   //--- Case 8: Above broker maximum volume -> clamped to volMax -----------
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_FIXED_LOT, 100.0, 1.0, 1000.0, 2.0); // way above volMax=50
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 0.0, 1000000.0);

      Check("Case8: lot size above broker maximum clamps to volumeMax",
            MathAbs(r.lots - 50.0) < 0.0001);
   }

   //--- Case 9: Invalid SL distance (zero) handled defensively -------------
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_FIXED_LOT, 0.05, 1.0, 50.0, 2.0);
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 2000.00, mkt, 0.0, 1000000.0); // SL == entry

      Check("Case9: zero SL distance produces zero lots, not a crash",
            MathAbs(r.lots - 0.0) < 0.0001);
   }

   //--- Case 10: Risk-pct mode also respects the combined exposure cap -----
   {
      CScalpSizing sizing;
      sizing.Init(SCALP_SIZE_RISK_PCT, 0.01, 5.0, 50.0, 2.0); // 5% risk -> large modeBasedLots
      ScalpSizingMarketInfo mkt = MakeMarket(10000.0, 1.0, 0.01, 0.01, 0.01, 50.0);

      // Large risk-pct request, but exposure cap is tiny
      ScalpSizingResult r = sizing.CalculateLotSize(2000.00, 1995.00, mkt, 990.0, 1000.0);

      Check("Case10: risk-pct mode is also capped by combined exposure",
            r.limitingFactor == "exposure_cap");
   }

   Print(StringFormat("=== ScalpSizing tests complete: %d passed, %d failed ===", g_pass, g_fail));
}
