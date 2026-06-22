//+------------------------------------------------------------------+
//|                                                RangeStrategy.mqh  |
//|        Range mode: M15 Bollinger band touch + RSI confirmation.   |
//|                                                                   |
//|  BUY  when the last closed bar closed BELOW the lower band AND     |
//|       RSI is oversold (two independent stretches agree).          |
//|  SELL when it closed ABOVE the upper band AND RSI is overbought.   |
//|  Evaluated on the last CLOSED bar (no repaint). New-bar gated.    |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_RANGESTRATEGY_MQH
#define INSTITUTIONALEA_RANGESTRATEGY_MQH

#include <InstitutionalEA/Signal/ISignalEngine.mqh>
#include <InstitutionalEA/Signal/IndicatorCache.mqh>
#include <InstitutionalEA/Config/Inputs.mqh>

class CRangeStrategy : public ISignalEngine
{
private:
   CIndicatorCache m_cache;
   datetime        m_lastBar;

   bool IsNewBar(const string symbol)
   {
      const datetime t = iTime(symbol, InpEntryTF, 0);
      if(t != m_lastBar) { m_lastBar = t; return true; }
      return false;
   }

public:
   CRangeStrategy() { m_lastBar = 0; }

   string Name() const override { return "Range(MR Bollinger+RSI)"; }

   ENUM_SIGNAL Evaluate(const string symbol)
   {
      const int bbH = m_cache.Bands(symbol, InpEntryTF, InpRangeBBPeriod,
                                    InpRangeBBDeviation, PRICE_CLOSE);
      const double upper = m_cache.Value(bbH, 1, 1); // buffer 1 = upper
      const double lower = m_cache.Value(bbH, 2, 1); // buffer 2 = lower
      if(upper == EMPTY_VALUE || lower == EMPTY_VALUE) return SIGNAL_NONE;

      const int rsiH = m_cache.RSI(symbol, InpEntryTF, InpRangeRSIPeriod, PRICE_CLOSE);
      const double rsi1 = m_cache.Value(rsiH, 0, 1);
      if(rsi1 == EMPTY_VALUE) return SIGNAL_NONE;

      const double close1 = iClose(symbol, InpEntryTF, 1);
      if(close1 <= 0.0) return SIGNAL_NONE;

      // fade the down-extreme
      if(close1 < lower && rsi1 < InpRangeRSIOversold)
         return SIGNAL_BUY;
      // fade the up-extreme
      if(close1 > upper && rsi1 > InpRangeRSIOverbought)
         return SIGNAL_SELL;

      return SIGNAL_NONE;
   }

   ENUM_SIGNAL GetSignal(const string symbol) override
   {
      if(!IsNewBar(symbol)) return SIGNAL_NONE;
      return Evaluate(symbol);
   }

   void Deinit() override { m_cache.ReleaseAll(); }
};

#endif // INSTITUTIONALEA_RANGESTRATEGY_MQH
