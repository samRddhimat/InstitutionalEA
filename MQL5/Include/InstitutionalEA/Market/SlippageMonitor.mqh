//+------------------------------------------------------------------+
//|                                              SlippageMonitor.mqh  |
//|        Rolling-window detector of poor execution quality           |
//|                                                                   |
//|  Records fills whose slippage exceeds a threshold and reports a    |
//|  "shock" when too many occur within a time window. RegisterFill    |
//|  takes raw values so it is fully testable with synthetic data.     |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SLIPPAGEMONITOR_MQH
#define INSTITUTIONALEA_SLIPPAGEMONITOR_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

class CSlippageMonitor
{
private:
   datetime m_events[];   // timestamps of bad fills

   void Purge(const datetime now)
   {
      const datetime cutoff = now - InpSlippageWindowSec;
      int write = 0;
      for(int i = 0; i < ArraySize(m_events); i++)
         if(m_events[i] >= cutoff)
            m_events[write++] = m_events[i];
      ArrayResize(m_events, write);
   }

public:
   CSlippageMonitor() { ArrayResize(m_events, 0); }

   //--- record one fill. expected/filled are prices; point is the symbol point.
   //    Logs an event only if |expected-filled| in points >= the threshold.
   void RegisterFill(const double expected, const double filled,
                     const double point, const datetime now)
   {
      if(point <= 0.0) return;
      const double slipPoints = MathAbs(expected - filled) / point;
      if(slipPoints < InpSlippageShockPoints) return;

      const int sz = ArraySize(m_events);
      ArrayResize(m_events, sz + 1);
      m_events[sz] = now;
   }

   //--- true if bad-fill count within the window has reached the limit
   bool HasShock(const datetime now)
   {
      Purge(now);
      return ArraySize(m_events) >= InpSlippageMaxEvents;
   }

   int EventCount(const datetime now)
   {
      Purge(now);
      return ArraySize(m_events);
   }

   void Reset() { ArrayResize(m_events, 0); }
};

#endif // INSTITUTIONALEA_SLIPPAGEMONITOR_MQH
