//+------------------------------------------------------------------+
//| ScalpBreakoutSignal.mqh                                            |
//| InstitutionalEA - Scalp lane entry signal (S3)                    |
//| REBUILT v1.7.0 - logic unchanged from original design, only the    |
//| shared-types dependency changed (now pulls ENUM_SCALP_SESSION/      |
//| ENUM_SCALP_SIGNAL from the rebuilt, minimal ScalpTypes.mqh rather    |
//| than defining them locally - single source of truth across S2/S3/  |
//| S4 files).                                                         |
//|                                                                    |
//| Strategy: session-open breakout.                                  |
//|  1. Define an opening range = high/low of price action during the |
//|     first InpScalpRangeMinutes (locked: 15) minutes AFTER a       |
//|     configured session bell (London and/or NY, both supported).   |
//|  2. Once the range window has closed, watch for price breaking     |
//|     above range-high (long) or below range-low (short).           |
//|  3. Only take the breakout if its direction agrees with the        |
//|     existing higher-timeframe TrendFilter bias (locked decision -  |
//|     counter-trend breakouts are filtered out).                    |
//|  4. One-shot per session: once a breakout has been traded for a    |
//|     given session instance, do not re-arm until the NEXT session's |
//|     range window.                                                  |
//|                                                                    |
//| This module is pure decision logic - it does not place orders.     |
//| ScalpManager (S4) calls this each tick and acts on the result.     |
//|                                                                    |
//| Unit-testable: session boundaries, range tracking and trend bias   |
//| are all passed in as explicit values so synthetic time/price       |
//| sequences can drive tests without a live terminal clock.           |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SCALP_BREAKOUT_SIGNAL_MQH
#define INSTITUTIONALEA_SCALP_BREAKOUT_SIGNAL_MQH

#include "ScalpTypes.mqh"

//+------------------------------------------------------------------+
//| Per-session tracking state. One instance per configured session   |
//| (London, NY). ScalpManager owns two of these.                     |
//+------------------------------------------------------------------+
struct ScalpSessionState
{
   ENUM_SCALP_SESSION session;
   datetime           rangeStart;     // bell time, server time, for the current/most recent session instance
   datetime           rangeEnd;       // rangeStart + InpScalpRangeMinutes
   bool               rangeBuilt;     // true once rangeEnd has passed and range is finalized
   double             rangeHigh;
   double             rangeLow;
   bool               armedForSession;// true if this session instance has not yet produced a trade
   datetime           lastSessionDate;// date (truncated) of the session instance currently tracked,
                                       // used to detect "new day, reset everything"

   void Clear()
   {
      session         = SCALP_SESSION_NONE;
      rangeStart      = 0;
      rangeEnd        = 0;
      rangeBuilt      = false;
      rangeHigh       = 0.0;
      rangeLow        = DBL_MAX;
      armedForSession = true;
      lastSessionDate = 0;
   }
};

//+------------------------------------------------------------------+
//| CScalpBreakoutSignal                                               |
//+------------------------------------------------------------------+
class CScalpBreakoutSignal
{
private:
   bool   m_enableLondon;
   bool   m_enableNewYork;
   int    m_londonHour;     // server-time hour of London bell
   int    m_londonMinute;
   int    m_newYorkHour;    // server-time hour of NY bell
   int    m_newYorkMinute;
   int    m_rangeMinutes;   // locked: 15

   ScalpSessionState m_london;
   ScalpSessionState m_newYork;

   //-----------------------------------------------------------------
   datetime DateOnly(const datetime t) const
   {
      return t - (t % 86400);
   }

   //-----------------------------------------------------------------
   datetime BellTimeForDay(const datetime day, const int hour, const int minute) const
   {
      return day + hour * 3600 + minute * 60;
   }

   //-----------------------------------------------------------------
   // Roll a session's state forward to the correct "current instance"
   // for 'now'. If 'now' has crossed into a new day relative to what
   // we were tracking, reset range-building and re-arm the session.
   //-----------------------------------------------------------------
   void RollSessionState(ScalpSessionState &st, const datetime now,
                          const int bellHour, const int bellMinute)
   {
      datetime today    = DateOnly(now);
      datetime bellToday = BellTimeForDay(today, bellHour, bellMinute);

      if(st.lastSessionDate != today)
      {
         st.lastSessionDate = today;
         st.rangeStart       = bellToday;
         st.rangeEnd         = bellToday + m_rangeMinutes * 60;
         st.rangeBuilt       = false;
         st.rangeHigh        = 0.0;
         st.rangeLow         = DBL_MAX;
         st.armedForSession  = true;
      }
   }

public:
   void Init(const bool enableLondon, const bool enableNewYork,
             const int londonHour, const int londonMinute,
             const int newYorkHour, const int newYorkMinute,
             const int rangeMinutes)
   {
      m_enableLondon  = enableLondon;
      m_enableNewYork = enableNewYork;
      m_londonHour    = londonHour;
      m_londonMinute  = londonMinute;
      m_newYorkHour   = newYorkHour;
      m_newYorkMinute = newYorkMinute;
      m_rangeMinutes  = rangeMinutes;

      m_london.Clear();
      m_london.session = SCALP_SESSION_LONDON;
      m_newYork.Clear();
      m_newYork.session = SCALP_SESSION_NEWYORK;
   }

   //-------------------------------------------------------------------
   // Feed one price sample (called every tick from ScalpManager) so the
   // opening range can be built minute-by-minute as it happens.
   //-------------------------------------------------------------------
   void UpdateRange(const datetime now, const double bid, const double ask)
   {
      double mid = (bid + ask) / 2.0;

      if(m_enableLondon)
      {
         RollSessionState(m_london, now, m_londonHour, m_londonMinute);
         if(now >= m_london.rangeStart && now < m_london.rangeEnd)
         {
            if(mid > m_london.rangeHigh) m_london.rangeHigh = mid;
            if(mid < m_london.rangeLow)  m_london.rangeLow  = mid;
         }
         else if(now >= m_london.rangeEnd)
         {
            m_london.rangeBuilt = true;
         }
      }

      if(m_enableNewYork)
      {
         RollSessionState(m_newYork, now, m_newYorkHour, m_newYorkMinute);
         if(now >= m_newYork.rangeStart && now < m_newYork.rangeEnd)
         {
            if(mid > m_newYork.rangeHigh) m_newYork.rangeHigh = mid;
            if(mid < m_newYork.rangeLow)  m_newYork.rangeLow  = mid;
         }
         else if(now >= m_newYork.rangeEnd)
         {
            m_newYork.rangeBuilt = true;
         }
      }
   }

   //-------------------------------------------------------------------
   // EvaluateSignal
   //   higherTFTrendUp/Down: caller passes these in from the existing
   //   TrendFilter (no direct indicator coupling here). Both false
   //   means "no clear trend" -> no breakout is taken either direction.
   //-------------------------------------------------------------------
   ENUM_SCALP_SIGNAL EvaluateSignal(const datetime now, const double bid, const double ask,
                                     const bool higherTFTrendUp, const bool higherTFTrendDown,
                                     ENUM_SCALP_SESSION &outSession)
   {
      outSession = SCALP_SESSION_NONE;

      if(m_enableLondon)
      {
         ENUM_SCALP_SIGNAL sig = CheckSessionBreakout(m_london, now, bid, ask,
                                                       higherTFTrendUp, higherTFTrendDown);
         if(sig != SCALP_SIGNAL_NONE)
         {
            outSession = SCALP_SESSION_LONDON;
            return sig;
         }
      }

      if(m_enableNewYork)
      {
         ENUM_SCALP_SIGNAL sig = CheckSessionBreakout(m_newYork, now, bid, ask,
                                                       higherTFTrendUp, higherTFTrendDown);
         if(sig != SCALP_SIGNAL_NONE)
         {
            outSession = SCALP_SESSION_NEWYORK;
            return sig;
         }
      }

      return SCALP_SIGNAL_NONE;
   }

   //-------------------------------------------------------------------
   // Call once a trade has been taken for a session instance, so it
   // does not re-arm and fire again until the next session.
   //-------------------------------------------------------------------
   void MarkSessionConsumed(const ENUM_SCALP_SESSION session)
   {
      if(session == SCALP_SESSION_LONDON)  m_london.armedForSession  = false;
      if(session == SCALP_SESSION_NEWYORK) m_newYork.armedForSession = false;
   }

   double GetRangeHigh(const ENUM_SCALP_SESSION s) const
   {
      return (s == SCALP_SESSION_LONDON) ? m_london.rangeHigh : m_newYork.rangeHigh;
   }
   double GetRangeLow(const ENUM_SCALP_SESSION s) const
   {
      return (s == SCALP_SESSION_LONDON) ? m_london.rangeLow : m_newYork.rangeLow;
   }
   bool IsRangeBuilt(const ENUM_SCALP_SESSION s) const
   {
      return (s == SCALP_SESSION_LONDON) ? m_london.rangeBuilt : m_newYork.rangeBuilt;
   }

private:
   ENUM_SCALP_SIGNAL CheckSessionBreakout(const ScalpSessionState &st, const datetime now,
                                           const double bid, const double ask,
                                           const bool trendUp, const bool trendDown)
   {
      if(!st.rangeBuilt) return SCALP_SIGNAL_NONE;
      if(!st.armedForSession) return SCALP_SIGNAL_NONE;
      if(st.rangeLow >= st.rangeHigh) return SCALP_SIGNAL_NONE; // degenerate/no data

      if(ask > st.rangeHigh && trendUp)
         return SCALP_SIGNAL_LONG;

      if(bid < st.rangeLow && trendDown)
         return SCALP_SIGNAL_SHORT;

      return SCALP_SIGNAL_NONE;
   }
};

#endif // INSTITUTIONALEA_SCALP_BREAKOUT_SIGNAL_MQH
