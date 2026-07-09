//+------------------------------------------------------------------+
//|                                                TrendStrategy.mqh  |
//|        Trend mode: H4 EMA200 direction + M15 RSI pullback.        |
//|                                                                   |
//|  Longs only when H4 price > EMA200; shorts only when below.       |
//|  Entry fires when M15 RSI pulls back past a level and crosses     |
//|  BACK in the trend direction (resumption), evaluated on the last  |
//|  two CLOSED bars (no repaint). New-bar gated: emits once per bar. |
//|                                                                   |
//|  v1.8.1: added STrendDiag struct and DiagEvaluate() method for   |
//|  SignalDecisionLog — exposes raw indicator values (EMAdir, RSI1,  |
//|  RSI2) alongside the signal result so the logger can record       |
//|  exactly what the strategy read at each decision bar.             |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRENDSTRATEGY_MQH
#define INSTITUTIONALEA_TRENDSTRATEGY_MQH
#include <InstitutionalEA/Signal/ISignalEngine.mqh>
#include <InstitutionalEA/Signal/IndicatorCache.mqh>
#include <InstitutionalEA/Signal/TrendFilter.mqh>
#include <InstitutionalEA/Config/Inputs.mqh>

//+------------------------------------------------------------------+
//| Diagnostic snapshot of all values TrendStrategy reads per bar    |
//| Used by SignalDecisionLog to record what the engine actually saw  |
//+------------------------------------------------------------------+
struct STrendDiag
{
   int         emaDir;          // CTrendFilter::Direction result: +1/0/-1
   double      rsi1;            // RSI at last closed bar
   double      rsi2;            // RSI at prior bar
   double      pullbackLong;    // InpTrendRSIPullbackLong threshold
   double      pullbackShort;   // InpTrendRSIPullbackShort threshold
   ENUM_SIGNAL signal;          // resulting signal

   void Clear()
   {
      emaDir       = 0;
      rsi1         = EMPTY_VALUE;
      rsi2         = EMPTY_VALUE;
      pullbackLong  = 0.0;
      pullbackShort = 0.0;
      signal       = SIGNAL_NONE;
   }
};

class CTrendStrategy : public ISignalEngine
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
   CTrendStrategy() { m_lastBar = 0; }
   string Name() const override { return "Trend(MTF EMA200+RSI pullback)"; }

   //--- raw evaluation without the new-bar gate (used by GetSignal and tests)
   ENUM_SIGNAL Evaluate(const string symbol)
   {
      const int dir = CTrendFilter::Direction(m_cache, symbol, InpTrendTF,
                                               InpTrendEMAPeriod, 1);
      if(dir == 0) return SIGNAL_NONE;
      const int rsiH = m_cache.RSI(symbol, InpEntryTF, InpTrendRSIPeriod, PRICE_CLOSE);
      const double rsi1 = m_cache.Value(rsiH, 0, 1); // last closed bar
      const double rsi2 = m_cache.Value(rsiH, 0, 2); // prior bar
      if(rsi1 == EMPTY_VALUE || rsi2 == EMPTY_VALUE) return SIGNAL_NONE;
      if(dir > 0)
      {
         // uptrend: RSI was below the pullback level, now crossed back above
         if(rsi2 < InpTrendRSIPullbackLong && rsi1 >= InpTrendRSIPullbackLong)
            return SIGNAL_BUY;
      }
      else
      {
         // downtrend: RSI was above the level, now crossed back below
         if(rsi2 > InpTrendRSIPullbackShort && rsi1 <= InpTrendRSIPullbackShort)
            return SIGNAL_SELL;
      }
      return SIGNAL_NONE;
   }

   //-------------------------------------------------------------------
   // DiagEvaluate — same logic as Evaluate() but returns ALL raw values
   // in an STrendDiag struct so SignalDecisionLog can record them.
   // Does NOT apply the new-bar gate — caller controls when this fires.
   // Reuses the same m_cache so no extra indicator reads happen beyond
   // what Evaluate() already triggered this bar.
   //-------------------------------------------------------------------
   STrendDiag DiagEvaluate(const string symbol)
   {
      STrendDiag d;
      d.Clear();
      d.pullbackLong  = InpTrendRSIPullbackLong;
      d.pullbackShort = InpTrendRSIPullbackShort;

      d.emaDir = CTrendFilter::Direction(m_cache, symbol, InpTrendTF,
                                          InpTrendEMAPeriod, 1);
      if(d.emaDir == 0) { d.signal = SIGNAL_NONE; return d; }

      const int rsiH = m_cache.RSI(symbol, InpEntryTF, InpTrendRSIPeriod, PRICE_CLOSE);
      d.rsi1 = m_cache.Value(rsiH, 0, 1);
      d.rsi2 = m_cache.Value(rsiH, 0, 2);

      if(d.rsi1 == EMPTY_VALUE || d.rsi2 == EMPTY_VALUE)
      {
         d.signal = SIGNAL_NONE;
         return d;
      }

      if(d.emaDir > 0)
      {
         if(d.rsi2 < d.pullbackLong && d.rsi1 >= d.pullbackLong)
            d.signal = SIGNAL_BUY;
      }
      else
      {
         if(d.rsi2 > d.pullbackShort && d.rsi1 <= d.pullbackShort)
            d.signal = SIGNAL_SELL;
      }

      return d;
   }

   ENUM_SIGNAL GetSignal(const string symbol) override
   {
      if(!IsNewBar(symbol)) return SIGNAL_NONE;
      return Evaluate(symbol);
   }
   void Deinit() override { m_cache.ReleaseAll(); }
};
#endif // INSTITUTIONALEA_TRENDSTRATEGY_MQH