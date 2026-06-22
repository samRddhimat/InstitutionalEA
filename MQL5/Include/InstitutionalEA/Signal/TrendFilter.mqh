//+------------------------------------------------------------------+
//|                                                  TrendFilter.mqh  |
//|        Static helpers: H4 trend direction (EMA200) and ADX.       |
//|                                                                   |
//|  Stateless helpers shared by the regime feed and the trend        |
//|  strategy. They take a cache by reference so handles are reused.  |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRENDFILTER_MQH
#define INSTITUTIONALEA_TRENDFILTER_MQH

#include <InstitutionalEA/Signal/IndicatorCache.mqh>

class CTrendFilter
{
public:
   //--- +1 = price above EMA (up), -1 = below (down), 0 = unknown.
   //    shift 1 = evaluate on the last CLOSED bar (no repaint).
   static int Direction(CIndicatorCache &cache, const string symbol,
                        const ENUM_TIMEFRAMES tf, const int emaPeriod,
                        const int shift = 1)
   {
      const int h = cache.MA(symbol, tf, emaPeriod, MODE_EMA, PRICE_CLOSE);
      const double ema = cache.Value(h, 0, shift);
      if(ema == EMPTY_VALUE) return 0;
      const double close = iClose(symbol, tf, shift);
      if(close <= 0.0) return 0;
      if(close > ema) return +1;
      if(close < ema) return -1;
      return 0;
   }

   //--- ADX main line at a shift. Returns EMPTY_VALUE if unavailable.
   static double ADX(CIndicatorCache &cache, const string symbol,
                     const ENUM_TIMEFRAMES tf, const int period,
                     const int shift = 1)
   {
      const int h = cache.ADX(symbol, tf, period);
      return cache.Value(h, 0, shift);
   }
};

#endif // INSTITUTIONALEA_TRENDFILTER_MQH
