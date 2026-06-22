//+------------------------------------------------------------------+
//|                                            Test_SignalEngine.mq5  |
//|   Live inspection of the signal engine on the chart's symbol.     |
//|   Prints the H4 regime inputs, the M15 entry indicators, and what |
//|   each strategy + the router would signal RIGHT NOW.              |
//|                                                                   |
//|   This is an integration check, not pass/fail asserts: values     |
//|   depend on live data. Attach to a liquid (or weekend-open)       |
//|   symbol and read the Experts log. Run on both a trending and a   |
//|   ranging chart to see the router switch.                         |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Signal/MyStrategy.mqh>

void OnStart()
{
   const string symbol = _Symbol;
   Print("============ SignalEngine inspection (", symbol, ") ============");

   CIndicatorCache cache;

   // --- regime inputs (H4) ---
   const double adx = CTrendFilter::ADX(cache, symbol, InpTrendTF, InpRegimeADXPeriod, 1);
   const int    dir = CTrendFilter::Direction(cache, symbol, InpTrendTF, InpTrendEMAPeriod, 1);

   CRegimeDetector regime;
   if(adx != EMPTY_VALUE) regime.Update(adx);

   PrintFormat("H4 ADX(%d) = %.1f  -> regime %s (trend>=%.0f, range<=%.0f)",
               InpRegimeADXPeriod, adx, regime.RegimeString(),
               InpRegimeTrendADX, InpRegimeRangeADX);
   PrintFormat("H4 EMA%d direction = %s",
               InpTrendEMAPeriod, (dir > 0 ? "UP (longs only)" :
                                   dir < 0 ? "DOWN (shorts only)" : "FLAT/unknown"));

   // --- M15 trend-mode indicators ---
   const int rsiTrendH = cache.RSI(symbol, InpEntryTF, InpTrendRSIPeriod, PRICE_CLOSE);
   PrintFormat("M15 RSI(%d): bar1=%.1f bar2=%.1f  (pullback long<%.0f, short>%.0f)",
               InpTrendRSIPeriod, cache.Value(rsiTrendH, 0, 1),
               cache.Value(rsiTrendH, 0, 2),
               InpTrendRSIPullbackLong, InpTrendRSIPullbackShort);

   // --- M15 range-mode indicators ---
   const int bbH = cache.Bands(symbol, InpEntryTF, InpRangeBBPeriod, InpRangeBBDeviation, PRICE_CLOSE);
   const int rsiRangeH = cache.RSI(symbol, InpEntryTF, InpRangeRSIPeriod, PRICE_CLOSE);
   PrintFormat("M15 close1=%.5f  BB upper=%.5f lower=%.5f  RSI=%.1f (OS<%.0f, OB>%.0f)",
               iClose(symbol, InpEntryTF, 1),
               cache.Value(bbH, 1, 1), cache.Value(bbH, 2, 1),
               cache.Value(rsiRangeH, 0, 1),
               InpRangeRSIOversold, InpRangeRSIOverbought);

   cache.ReleaseAll();

   // --- what each strategy and the router say right now ---
   CMyStrategy router;
   router.RefreshNow(symbol);
   const ENUM_SIGNAL trendSig  = router.TrendEval(symbol);
   const ENUM_SIGNAL rangeSig  = router.RangeEval(symbol);
   const ENUM_SIGNAL routerSig = (router.Regime() == REGIME_TREND) ? trendSig :
                                 (router.Regime() == REGIME_RANGE) ? rangeSig : SIGNAL_NONE;

   Print("-----------------------------------------------------------");
   PrintFormat("TrendStrategy would signal : %s", SignalToString(trendSig));
   PrintFormat("RangeStrategy would signal : %s", SignalToString(rangeSig));
   PrintFormat("Active regime              : %s", router.RegimeString());
   PrintFormat("ROUTER OUTPUT              : %s", SignalToString(routerSig));
   router.Deinit();

   Print("============ done ============");
   Print("Sanity checks to eyeball:");
   Print("  * regime matches the ADX value vs the 25/20 thresholds.");
   Print("  * in TREND regime the router echoes the TrendStrategy line;");
   Print("    in RANGE regime it echoes the RangeStrategy line.");
   Print("  * a BUY/SELL only appears when its full condition is met;");
   Print("    NONE most of the time is normal and correct.");
}
