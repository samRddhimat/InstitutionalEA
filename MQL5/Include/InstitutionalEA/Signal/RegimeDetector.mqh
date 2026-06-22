//+------------------------------------------------------------------+
//|                                              RegimeDetector.mqh   |
//|        Market-regime state machine (TREND / RANGE)               |
//|                                                                   |
//|  ONE responsibility: from an ADX reading, decide whether the     |
//|  market is trending or ranging -- with hysteresis so it doesn't  |
//|  flip every bar.                                                  |
//|                                                                   |
//|  ADX >= trendThreshold  -> TREND                                 |
//|  ADX <= rangeThreshold  -> RANGE                                 |
//|  in between             -> hold the previous regime              |
//|                                                                   |
//|  Update() takes the ADX value (live in production, synthetic in  |
//|  tests) so the hysteresis logic is unit-testable with no feed.   |
//|                                                                   |
//|  KNOWN LIMITATION: ADX is a lagging measure. This detector will  |
//|  necessarily confirm regimes late. It is a tunable best-effort,  |
//|  not an oracle -- treat regime switches as approximate.          |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_REGIMEDETECTOR_MQH
#define INSTITUTIONALEA_REGIMEDETECTOR_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

enum ENUM_REGIME
{
   REGIME_UNKNOWN = 0,
   REGIME_TREND   = 1,
   REGIME_RANGE   = 2
};

class CRegimeDetector
{
private:
   double      m_trendTh;
   double      m_rangeTh;
   ENUM_REGIME m_regime;
   double      m_lastADX;

public:
   CRegimeDetector() { m_regime = REGIME_UNKNOWN; m_lastADX = 0.0; InitParams(); }

   //--- pass nothing for Inp* values, or explicit thresholds for testing
   void InitParams(const double trendTh = -1, const double rangeTh = -1)
   {
      m_trendTh = (trendTh < 0) ? InpRegimeTrendADX : trendTh;
      m_rangeTh = (rangeTh < 0) ? InpRegimeRangeADX : rangeTh;
   }

   void Update(const double adx)
   {
      m_lastADX = adx;
      if(adx >= m_trendTh)      m_regime = REGIME_TREND;
      else if(adx <= m_rangeTh) m_regime = REGIME_RANGE;
      // else: ADX is inside the hysteresis band -> keep the previous regime
   }

   ENUM_REGIME Regime()  const { return m_regime; }
   bool        IsTrend() const { return m_regime == REGIME_TREND; }
   bool        IsRange() const { return m_regime == REGIME_RANGE; }
   double      LastADX() const { return m_lastADX; }

   string RegimeString() const
   {
      switch(m_regime)
      {
         case REGIME_TREND: return "TREND";
         case REGIME_RANGE: return "RANGE";
      }
      return "UNKNOWN";
   }

   string StateString() const
   {
      return StringFormat("regime=%s adx=%.1f", RegimeString(), m_lastADX);
   }
};

#endif // INSTITUTIONALEA_REGIMEDETECTOR_MQH
