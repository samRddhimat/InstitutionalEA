//+------------------------------------------------------------------+
//|                                                 SpreadFilter.mqh  |
//|            Rolling-average spread-ratio calculation                |
//|                                                                   |
//|  Maintains a ring buffer of recent spreads (in points) and        |
//|  reports current / average. Feed it every tick.                   |
//|                                                                   |
//|  Add() takes a spread value so it is testable with synthetic      |
//|  data; CurrentSpreadPoints() reads it live from a symbol.         |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SPREADFILTER_MQH
#define INSTITUTIONALEA_SPREADFILTER_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

class CSpreadFilter
{
private:
   double m_buf[];
   int    m_capacity;
   int    m_count;
   int    m_head;     // next write index
   double m_sum;

public:
   CSpreadFilter() { Init(InpSpreadAvgPeriod); }

   void Init(const int period)
   {
      m_capacity = (period > 0) ? period : 100;
      ArrayResize(m_buf, m_capacity);
      ArrayInitialize(m_buf, 0.0);
      m_count = 0;
      m_head  = 0;
      m_sum   = 0.0;
   }

   //--- current spread of a symbol, in points
   double CurrentSpreadPoints(const string symbol) const
   {
      const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
      if(point <= 0.0) return 0.0;
      const double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
      const double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
      return (ask - bid) / point;
   }

   //--- rolling average over the samples collected so far
   double Average() const
   {
      if(m_count <= 0) return 0.0;
      return m_sum / m_count;
   }

   //--- ratio of a spread value against the current rolling average.
   //    Computed BEFORE the value is added, so it compares to history.
   //    Returns 1.0 (calm) until enough history exists.
   double Ratio(const double spreadPoints) const
   {
      const double avg = Average();
      if(avg <= 0.0) return 1.0;
      return spreadPoints / avg;
   }

   //--- add a spread sample to the ring buffer
   void Add(const double spreadPoints)
   {
      if(m_count < m_capacity)
      {
         m_buf[m_head] = spreadPoints;
         m_sum += spreadPoints;
         m_count++;
      }
      else
      {
         m_sum -= m_buf[m_head];     // evict oldest at this slot
         m_buf[m_head] = spreadPoints;
         m_sum += spreadPoints;
      }
      m_head = (m_head + 1) % m_capacity;
   }

   //--- convenience: compute ratio for a live symbol, then record it.
   double UpdateFromSymbol(const string symbol)
   {
      const double sp = CurrentSpreadPoints(symbol);
      const double r  = Ratio(sp);
      Add(sp);
      return r;
   }
};

#endif // INSTITUTIONALEA_SPREADFILTER_MQH
