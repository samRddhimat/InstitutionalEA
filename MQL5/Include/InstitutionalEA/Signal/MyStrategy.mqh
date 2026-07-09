//+------------------------------------------------------------------+
//|                                                   MyStrategy.mqh  |
//|        Regime router: picks Trend or Range strategy by ADX.       |
//|                                                                   |
//|  Reads ADX on the H4 timeframe, updates the RegimeDetector, and   |
//|  delegates GetSignal to the strategy matching the current regime. |
//|  UNKNOWN regime -> no trade.                                      |
//|                                                                   |
//|  Implements ISignalEngine, so the rest of the EA sees a single    |
//|  signal source and never knows a regime switch is happening.      |
//|                                                                   |
//|  v1.8.1: added DiagEvaluate() pass-through to CTrendStrategy so  |
//|  InstitutionalEA.mq5 can call g_strategy.DiagEvaluate() for      |
//|  SignalDecisionLog without needing direct access to m_trend.      |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_MYSTRATEGY_MQH
#define INSTITUTIONALEA_MYSTRATEGY_MQH
#include <InstitutionalEA/Signal/ISignalEngine.mqh>
#include <InstitutionalEA/Signal/IndicatorCache.mqh>
#include <InstitutionalEA/Signal/TrendFilter.mqh>
#include <InstitutionalEA/Signal/RegimeDetector.mqh>
#include <InstitutionalEA/Signal/TrendStrategy.mqh>
#include <InstitutionalEA/Signal/RangeStrategy.mqh>
#include <InstitutionalEA/Config/Inputs.mqh>
class CMyStrategy : public ISignalEngine
{
private:
   CIndicatorCache m_cache;     // for the H4 ADX feed
   CRegimeDetector m_regime;
   CTrendStrategy  m_trend;
   CRangeStrategy  m_range;
   //--- refresh the regime from the latest H4 ADX (last closed bar)
   void Refresh(const string symbol)
   {
      const double adx = CTrendFilter::ADX(m_cache, symbol, InpTrendTF,
                                           InpRegimeADXPeriod, 1);
      if(adx != EMPTY_VALUE)
         m_regime.Update(adx);
   }
public:
   string Name() const override { return "RegimeRouter"; }
   ENUM_SIGNAL GetSignal(const string symbol) override
   {
      Refresh(symbol);
      if(m_regime.IsTrend()) return m_trend.GetSignal(symbol);
      if(m_regime.IsRange()) return m_range.GetSignal(symbol);
      return SIGNAL_NONE; // UNKNOWN regime
   }
   //--- introspection / inspection (no new-bar gate)
   void          RefreshNow(const string symbol) { Refresh(symbol); }
   ENUM_REGIME   Regime()  const { return m_regime.Regime(); }
   string        RegimeString() const { return m_regime.RegimeString(); }
   double        LastADX() const { return m_regime.LastADX(); }
   ENUM_SIGNAL   TrendEval(const string symbol) { return m_trend.Evaluate(symbol); }
   ENUM_SIGNAL   RangeEval(const string symbol) { return m_range.Evaluate(symbol); }

   // v1.8.1: pass-through to CTrendStrategy::DiagEvaluate() so
   // InstitutionalEA.mq5 can capture raw TrendStrategy indicator
   // values for SignalDecisionLog without direct m_trend access
   STrendDiag    DiagEvaluate(const string symbol) { return m_trend.DiagEvaluate(symbol); }

   void Deinit() override
   {
      m_trend.Deinit();
      m_range.Deinit();
      m_cache.ReleaseAll();
   }
};
#endif // INSTITUTIONALEA_MYSTRATEGY_MQH