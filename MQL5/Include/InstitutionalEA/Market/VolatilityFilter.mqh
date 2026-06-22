//+------------------------------------------------------------------+
//|                                             VolatilityFilter.mqh  |
//|        ATR-ratio and candle-expansion-ratio calculations          |
//|                                                                   |
//|  Pure calculators that read live price/indicator data and return  |
//|  the ratios MarketState consumes. No state-machine logic here.    |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_VOLATILITYFILTER_MQH
#define INSTITUTIONALEA_VOLATILITYFILTER_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

class CVolatilityFilter
{
private:
   string m_symbols[];
   int    m_handles[];

   int GetATRHandle(const string symbol)
   {
      for(int i = 0; i < ArraySize(m_symbols); i++)
         if(m_symbols[i] == symbol) return m_handles[i];

      const int h = iATR(symbol, InpATRTimeframe, InpATRPeriod);
      if(h == INVALID_HANDLE) return INVALID_HANDLE;

      const int sz = ArraySize(m_symbols);
      ArrayResize(m_symbols, sz + 1);
      ArrayResize(m_handles, sz + 1);
      m_symbols[sz] = symbol;
      m_handles[sz] = h;
      return h;
   }

public:
   //--- current ATR / rolling ATR baseline. Returns 1.0 (calm) if unavailable.
   double AtrRatio(const string symbol)
   {
      const int h = GetATRHandle(symbol);
      if(h == INVALID_HANDLE) return 1.0;

      const int n = InpATR_MA_Period;
      double buf[];
      if(CopyBuffer(h, 0, 0, n, buf) < n) return 1.0;

      const double current = buf[0];
      double sum = 0.0;
      for(int i = 0; i < n; i++) sum += buf[i];
      const double baseline = sum / n;
      if(baseline <= 0.0) return 1.0;
      return current / baseline;
   }

   //--- current candle range / average range over InpCandleAvgPeriod bars.
   //    Returns 1.0 (calm) if unavailable.
   double CandleExpansionRatio(const string symbol)
   {
      const int n = InpCandleAvgPeriod;
      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      const int copied = CopyRates(symbol, InpATRTimeframe, 0, n + 1, rates);
      if(copied < n + 1) return 1.0;

      const double currentRange = rates[0].high - rates[0].low;
      double sum = 0.0;
      for(int i = 1; i <= n; i++)
         sum += (rates[i].high - rates[i].low);
      const double avgRange = sum / n;
      if(avgRange <= 0.0) return 1.0;
      return currentRange / avgRange;
   }

   void Deinit()
   {
      for(int i = 0; i < ArraySize(m_handles); i++)
         if(m_handles[i] != INVALID_HANDLE)
            IndicatorRelease(m_handles[i]);
      ArrayResize(m_symbols, 0);
      ArrayResize(m_handles, 0);
   }
};

#endif // INSTITUTIONALEA_VOLATILITYFILTER_MQH
